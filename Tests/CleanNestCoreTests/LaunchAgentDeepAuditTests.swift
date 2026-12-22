import CryptoKit
import Darwin
import Foundation
import os
import XCTest
@testable import CleanNestCore

final class LaunchAgentDeepAuditTests: XCTestCase {
    private var tempRoot: URL!
    // The DEBUG reader hook is process-wide. Background inventory scans may
    // read unrelated plists while the auditor is suspended at an await.
    @TaskLocal private static var observingAudit = false

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-LaunchAgentDeepAuditTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        #if DEBUG
        LaunchdPlistAllowlistReader.materializationObserver = nil
        #endif
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try super.tearDownWithError()
    }

    // MARK: - Helpers

    private func writePlist(_ dict: [String: Any], to url: URL) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try data.write(to: url, options: .atomic)
    }

    private func makeUserAgentsDir() throws -> URL {
        let dir = tempRoot.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeExecutable(at url: URL, contents: String = "#!/bin/sh\necho ok\n") throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: Int16(0o755))],
            ofItemAtPath: url.path
        )
    }

    /// Captures a deterministic snapshot of direct children in `directory` using `lstat` / `readlink`
    /// (without following symlinks) to prove Invariant I1 (read-only).
    private func snapshotDirectoryChecksums(at directory: URL) throws -> [String: String] {
        var result: [String: String] = [:]
        guard let dir = directory.path.withCString({ Darwin.opendir($0) }) else {
            return result
        }
        defer { Darwin.closedir(dir) }

        while let entry = Darwin.readdir(dir) {
            let nameLen = Int(entry.pointee.d_namlen)
            let name: String = withUnsafeBytes(of: entry.pointee.d_name) { rawBuf in
                String(decoding: rawBuf.prefix(min(nameLen, rawBuf.count)), as: UTF8.self)
            }
            if name == "." || name == ".." { continue }

            let childPath = directory.appendingPathComponent(name).path
            var st = stat()
            guard childPath.withCString({ Darwin.lstat($0, &st) }) == 0 else { continue }
            let type = st.st_mode & S_IFMT

            if type == S_IFLNK {
                var linkBuf = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
                let len = childPath.withCString { cPath in
                    linkBuf.withUnsafeMutableBufferPointer { ptr in
                        Darwin.readlink(cPath, ptr.baseAddress, Int(PATH_MAX))
                    }
                }
                let target = len >= 0 ? String(cString: linkBuf) : "<unreadable>"
                result[name] = "symlink:\(target)"
            } else if type == S_IFREG {
                if let data = try? Data(contentsOf: URL(fileURLWithPath: childPath)) {
                    let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                    result[name] = "file:\(st.st_size):\(digest)"
                } else {
                    result[name] = "file-unreadable:\(st.st_size):\(st.st_mode)"
                }
            } else {
                result[name] = "other:\(type):\(st.st_size)"
            }
        }
        return result
    }

    private func makeMockHardware() -> HardwareLongevitySnapshot {
        HardwareLongevitySnapshot(
            capturedAt: Date(timeIntervalSince1970: 1_750_000_000),
            battery: BatteryLongevitySnapshot(
                availability: .noInternalBattery,
                cycleCount: nil,
                designCapacityMAh: nil,
                maxCapacityMAh: nil,
                healthPercent: nil,
                voltageMillivolts: nil,
                amperageMilliamps: nil,
                powerWatts: nil,
                isExternalConnected: nil,
                isCharging: nil,
                temperatureCelsius: nil,
                sourceDetail: "Mock"
            ),
            storage: StorageLongevitySnapshot(
                status: .verified,
                mediaName: "APPLE SSD",
                percentageUsed: nil,
                dataReadBytes: nil,
                dataWrittenBytes: nil,
                sourceDetail: "Mock"
            )
        )
    }

    // MARK: - Rule 1: Runtime Ghost Exit 127

    func testRule1RuntimeGhostExit127EvidenceTiersAndExclusions() async throws {
        let userAgents = try makeUserAgentsDir()
        let existingExe = tempRoot.appendingPathComponent("bin/live-tool")
        try makeExecutable(at: existingExe)
        let missingExePath = tempRoot.appendingPathComponent("bin/removed-tool").path

        let missingPlist = userAgents.appendingPathComponent("com.example.missing.plist")
        let presentPlist = userAgents.appendingPathComponent("com.example.present.plist")
        let volumePlist = userAgents.appendingPathComponent("com.example.volume.plist")

        let entries: [LaunchAgentAuditEntry] = [
            LaunchAgentAuditEntry(
                label: "com.example.missing",
                plistPath: missingPlist.path,
                scope: .userAgent,
                status: .orphanedBrokenPlist,
                programPath: missingExePath,
                programExists: false,
                runAtLoad: true,
                keepAlive: false,
                detail: "missing target"
            ),
            LaunchAgentAuditEntry(
                label: "com.example.present",
                plistPath: presentPlist.path,
                scope: .userAgent,
                status: .healthy,
                programPath: existingExe.path,
                programExists: true,
                runAtLoad: true,
                keepAlive: false,
                detail: "present target"
            ),
            LaunchAgentAuditEntry(
                label: "com.example.volume",
                plistPath: volumePlist.path,
                scope: .userAgent,
                status: .orphanedBrokenPlist,
                programPath: "/Volumes/DetachedDrive/bin/tool",
                programExists: false,
                runAtLoad: true,
                keepAlive: false,
                detail: "detachable volume target"
            )
        ]

        let rows: [LaunchdServiceRow] = [
            // 1. Missing target -> verified
            LaunchdServiceRow(label: "com.example.missing", processID: nil, lastExit: .exited(code: 127)),
            // 2. Present target -> uncertain
            LaunchdServiceRow(label: "com.example.present", processID: nil, lastExit: .exited(code: 127)),
            // 3. No plist in scanned directories (e.g. SMAppService) -> uncertain
            LaunchdServiceRow(label: "com.example.appbundle", processID: nil, lastExit: .exited(code: 127)),
            // 4. Target on /Volumes -> uncertain (I5)
            LaunchdServiceRow(label: "com.example.volume", processID: nil, lastExit: .exited(code: 127)),
            // Exclusions:
            LaunchdServiceRow(label: "com.apple.system.helper", processID: nil, lastExit: .exited(code: 127)),
            LaunchdServiceRow(label: "application.com.example.App.1234", processID: nil, lastExit: .exited(code: 127)),
            LaunchdServiceRow(label: "com.example.running", processID: 4321, lastExit: .exited(code: 127)),
            LaunchdServiceRow(label: "com.example.exit1", processID: nil, lastExit: .exited(code: 1)),
            LaunchdServiceRow(label: "com.example.exit78", processID: nil, lastExit: .exited(code: 78)),
            LaunchdServiceRow(label: "com.example.sig9", processID: nil, lastExit: .signaled(signal: 9)),
            LaunchdServiceRow(label: "com.example.unknown", processID: nil, lastExit: .unknown)
        ]

        let auditor = LaunchAgentDeepAuditor(
            homeDirectory: tempRoot,
            userLaunchAgentsDirectory: userAgents,
            serviceRowsProvider: { rows }
        )

        let report = await auditor.audit(entries: entries, supervisors: nil, modelLedger: nil)
        XCTAssertTrue(report.launchctlAvailable)
        XCTAssertFalse(report.isPartial)

        let ghostFindings = report.findings.filter { $0.kind == .runtimeGhostExit127 }
        XCTAssertEqual(ghostFindings.count, 4)

        let missingFinding = try XCTUnwrap(ghostFindings.first { $0.label == "com.example.missing" })
        XCTAssertEqual(missingFinding.evidence, .verified)
        XCTAssertEqual(missingFinding.reasons, [.exit127WithMissingTarget])
        XCTAssertEqual(missingFinding.relatedEntryID, missingPlist.path)
        XCTAssertEqual(missingFinding.plistPath, missingPlist.path)
        XCTAssertEqual(missingFinding.lastExit, .exited(code: 127))

        let presentFinding = try XCTUnwrap(ghostFindings.first { $0.label == "com.example.present" })
        XCTAssertEqual(presentFinding.evidence, .uncertain)
        XCTAssertEqual(presentFinding.reasons, [.exit127TargetPresent])
        XCTAssertEqual(presentFinding.relatedEntryID, presentPlist.path)
        XCTAssertEqual(presentFinding.plistPath, presentPlist.path)

        let noPlistFinding = try XCTUnwrap(ghostFindings.first { $0.label == "com.example.appbundle" })
        XCTAssertEqual(noPlistFinding.evidence, .uncertain)
        XCTAssertEqual(noPlistFinding.reasons, [.plistNotFoundInScannedDirectories])
        XCTAssertNil(noPlistFinding.relatedEntryID)
        XCTAssertNil(noPlistFinding.plistPath)

        let volumeFinding = try XCTUnwrap(ghostFindings.first { $0.label == "com.example.volume" })
        XCTAssertEqual(volumeFinding.evidence, .uncertain)
        XCTAssertTrue(volumeFinding.reasons.contains(.pathOnDetachableVolume))
    }

    // MARK: - Rule 2: Dangling Scheduled Jobs

    func testRule2DanglingScheduledJobsEvidenceAndInterpreterScripts() async throws {
        let userAgents = try makeUserAgentsDir()

        // 1. StartInterval + missing absolute binary -> verified (.programMissing)
        let missingBinPlist = userAgents.appendingPathComponent("com.example.missing-bin.plist")
        let missingBinPath = tempRoot.appendingPathComponent("bin/deleted-worker").path
        try writePlist(
            [
                "Label": "com.example.missing-bin",
                "ProgramArguments": [missingBinPath],
                "StartInterval": 300
            ],
            to: missingBinPlist
        )

        // 2. StartCalendarInterval + /Volumes/... -> uncertain (.pathOnDetachableVolume)
        let volumePlist = userAgents.appendingPathComponent("com.example.vol-job.plist")
        try writePlist(
            [
                "Label": "com.example.vol-job",
                "Program": "/Volumes/OfflineBackupDisk/scripts/sync",
                "StartCalendarInterval": ["Hour": 3, "Minute": 0]
            ],
            to: volumePlist
        )

        // 3. RunAtLoad + tilde/relative path -> uncertain (.pathNotAbsolute)
        let tildePlist = userAgents.appendingPathComponent("com.example.tilde-job.plist")
        try writePlist(
            [
                "Label": "com.example.tilde-job",
                "Program": "~/bin/not-expanded",
                "RunAtLoad": true
            ],
            to: tildePlist
        )

        // 4. StartInterval + unreadable 000 parent directory -> uncertain (.parentUnreadable)
        let lockedDir = tempRoot.appendingPathComponent("locked-parent", isDirectory: true)
        try FileManager.default.createDirectory(at: lockedDir, withIntermediateDirectories: true)
        let unreadableTarget = lockedDir.appendingPathComponent("secret-worker").path
        try FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: Int16(0o000))],
            ofItemAtPath: lockedDir.path
        )
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: NSNumber(value: Int16(0o755))],
                ofItemAtPath: lockedDir.path
            )
        }

        let unreadablePlist = userAgents.appendingPathComponent("com.example.unreadable-parent.plist")
        try writePlist(
            [
                "Label": "com.example.unreadable-parent",
                "Program": unreadableTarget,
                "StartInterval": 60
            ],
            to: unreadablePlist
        )

        // 5. Interpreter (/bin/sh) exists + missing absolute script -> verified (.scriptMissing)
        //    AND existing LaunchAgentAuditEntry MUST remain healthy & canSafelyMoveToTrash == false!
        let missingScriptPath = tempRoot.appendingPathComponent("scripts/deleted-job.sh").path
        let danglingScriptPlist = userAgents.appendingPathComponent("com.example.dangling-script.plist")
        try writePlist(
            [
                "Label": "com.example.dangling-script",
                "ProgramArguments": ["/bin/sh", missingScriptPath],
                "StartInterval": 900
            ],
            to: danglingScriptPlist
        )

        // 6. Interpreter (/bin/sh) + relative script path -> uncertain (.pathNotAbsolute)
        let relativeScriptPlist = userAgents.appendingPathComponent("com.example.relative-script.plist")
        try writePlist(
            [
                "Label": "com.example.relative-script",
                "ProgramArguments": ["/bin/sh", "./scripts/job.sh"],
                "RunAtLoad": true
            ],
            to: relativeScriptPlist
        )

        // 7. Legitimate `/bin/sh -c "echo ok"` -> MUST NOT false-positive
        let inlineShellPlist = userAgents.appendingPathComponent("com.example.inline-shell.plist")
        try writePlist(
            [
                "Label": "com.example.inline-shell",
                "ProgramArguments": ["/bin/sh", "-c", "echo ok"],
                "StartInterval": 120
            ],
            to: inlineShellPlist
        )

        // 8. Legitimate `/usr/bin/env node` -> MUST NOT false-positive
        let envBareCommandPlist = userAgents.appendingPathComponent("com.example.env-node.plist")
        try writePlist(
            [
                "Label": "com.example.env-node",
                "ProgramArguments": ["/usr/bin/env", "node", "--version"],
                "RunAtLoad": true
            ],
            to: envBareCommandPlist
        )

        // 9. Existing script -> MUST NOT false-positive
        let liveScript = tempRoot.appendingPathComponent("scripts/live-job.sh")
        try makeExecutable(at: liveScript)
        let healthyScriptPlist = userAgents.appendingPathComponent("com.example.live-script.plist")
        try writePlist(
            [
                "Label": "com.example.live-script",
                "ProgramArguments": ["/bin/zsh", liveScript.path],
                "StartInterval": 300
            ],
            to: healthyScriptPlist
        )

        // 10. Non-scheduled plist (no StartInterval, no StartCalendarInterval, RunAtLoad false) -> skipped
        let unscheduledPlist = userAgents.appendingPathComponent("com.example.unscheduled.plist")
        try writePlist(
            [
                "Label": "com.example.unscheduled",
                "Program": tempRoot.appendingPathComponent("bin/also-missing").path,
                "RunAtLoad": false
            ],
            to: unscheduledPlist
        )

        let entries = MacDevDoctorScanner.scanLaunchAgentsDirectory(
            userAgents,
            scope: .userAgent,
            homeDirectory: tempRoot,
            inspectCodeSigning: false
        )

        // Assert Gate 1 / I4 invariant BEFORE and AFTER deep audit:
        let scriptEntry = try XCTUnwrap(entries.first { $0.label == "com.example.dangling-script" })
        XCTAssertEqual(scriptEntry.status, .healthy)
        XCTAssertFalse(scriptEntry.canSafelyMoveToTrash)

        let auditor = LaunchAgentDeepAuditor(
            homeDirectory: tempRoot,
            userLaunchAgentsDirectory: userAgents,
            serviceRowsProvider: { [] }
        )

        let report = await auditor.audit(entries: entries, supervisors: nil, modelLedger: nil)
        let danglingFindings = report.findings.filter { $0.kind == .danglingScheduledJob }

        let byLabel = Dictionary(uniqueKeysWithValues: danglingFindings.compactMap { finding in
            finding.label.map { ($0, finding) }
        })

        XCTAssertEqual(byLabel.count, 6)

        let f1 = try XCTUnwrap(byLabel["com.example.missing-bin"])
        XCTAssertEqual(f1.evidence, .verified)
        XCTAssertEqual(f1.reasons, [.programMissing])
        XCTAssertEqual(f1.startInterval, 300)
        XCTAssertEqual(f1.targetPath, missingBinPath)

        let f2 = try XCTUnwrap(byLabel["com.example.vol-job"])
        XCTAssertEqual(f2.evidence, .uncertain)
        XCTAssertEqual(f2.reasons, [.pathOnDetachableVolume])

        let f3 = try XCTUnwrap(byLabel["com.example.tilde-job"])
        XCTAssertEqual(f3.evidence, .uncertain)
        XCTAssertEqual(f3.reasons, [.pathNotAbsolute])

        let f4 = try XCTUnwrap(byLabel["com.example.unreadable-parent"])
        XCTAssertEqual(f4.evidence, .uncertain)
        XCTAssertEqual(f4.reasons, [.parentUnreadable])

        let f5 = try XCTUnwrap(byLabel["com.example.dangling-script"])
        XCTAssertEqual(f5.evidence, .verified)
        XCTAssertEqual(f5.reasons, [.scriptMissing])
        XCTAssertEqual(f5.relatedEntryID, scriptEntry.id)
        XCTAssertEqual(f5.targetPath, missingScriptPath)
        // Re-confirm existing entry trash eligibility was never expanded.
        XCTAssertFalse(scriptEntry.canSafelyMoveToTrash)

        let f6 = try XCTUnwrap(byLabel["com.example.relative-script"])
        XCTAssertEqual(f6.evidence, .uncertain)
        XCTAssertEqual(f6.reasons, [.pathNotAbsolute])

        // No false positives
        XCTAssertNil(byLabel["com.example.inline-shell"])
        XCTAssertNil(byLabel["com.example.env-node"])
        XCTAssertNil(byLabel["com.example.live-script"])
        XCTAssertNil(byLabel["com.example.unscheduled"])
    }

    // MARK: - Rule 3: Root Residue Files & Symlink / Read-Only Invariance

    func testRule3RootResidueFilesSymlinkSafetyAndDirectoryChecksumsUnchanged() async throws {
        let userAgents = try makeUserAgentsDir()

        // Regular backup residue files
        let bakFile = userAgents.appendingPathComponent("com.example.agent.plist.bak")
        let disabledFile = userAgents.appendingPathComponent("com.example.agent.plist.disabled")
        let customSuffixFile = userAgents.appendingPathComponent("com.example.agent.plist.20260101")
        let tildeFile = userAgents.appendingPathComponent("com.example.agent.plist~")
        try Data("backup-1".utf8).write(to: bakFile)
        try Data("backup-2".utf8).write(to: disabledFile)
        try Data("backup-3".utf8).write(to: customSuffixFile)
        try Data("backup-4".utf8).write(to: tildeFile)

        // Ignored .DS_Store
        try Data([0x00, 0x01, 0x02]).write(to: userAgents.appendingPathComponent(".DS_Store"))

        // Unloaded soak plist & loaded soak plist
        let unloadedSoak = userAgents.appendingPathComponent("com.example.soak.bench.plist")
        let loadedSoak = userAgents.appendingPathComponent("com.example.soak-active.plist")
        try writePlist(["Label": "com.example.soak.bench", "Program": "/bin/echo"], to: unloadedSoak)
        try writePlist(["Label": "com.example.soak-active", "Program": "/bin/echo"], to: loadedSoak)

        // Normal regular plist (not soak, not backup)
        let normalPlist = userAgents.appendingPathComponent("com.example.normal.plist")
        try writePlist(["Label": "com.example.normal", "Program": "/bin/echo"], to: normalPlist)

        // Canary unreadable file outside LaunchAgents targeted by a symlink inside LaunchAgents
        let canaryTarget = tempRoot.appendingPathComponent("unreadable-canary.secret")
        try Data("CANARY-NEVER-OPEN".utf8).write(to: canaryTarget)
        try FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: Int16(0o000))],
            ofItemAtPath: canaryTarget.path
        )
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: NSNumber(value: Int16(0o644))],
                ofItemAtPath: canaryTarget.path
            )
        }

        let symlinkBackup = userAgents.appendingPathComponent("com.example.link.plist.bak")
        try FileManager.default.createSymbolicLink(at: symlinkBackup, withDestinationURL: canaryTarget)

        let symlinkSoak = userAgents.appendingPathComponent("com.example.soak_link.plist")
        try FileManager.default.createSymbolicLink(at: symlinkSoak, withDestinationURL: canaryTarget)

        let checksumsBefore = try snapshotDirectoryChecksums(at: userAgents)

        // Pass 1: launchctl available with `com.example.soak-active` loaded
        let auditorWithLaunchctl = LaunchAgentDeepAuditor(
            homeDirectory: tempRoot,
            userLaunchAgentsDirectory: userAgents,
            serviceRowsProvider: {
                [LaunchdServiceRow(label: "com.example.soak-active", processID: nil, lastExit: .exited(code: 0))]
            }
        )
        let report1 = await auditorWithLaunchctl.audit(entries: [], supervisors: nil, modelLedger: nil)
        XCTAssertTrue(report1.launchctlAvailable)

        let residueFindings = report1.findings.filter { $0.kind == .rootResidueFile }
        let byPath = Dictionary(uniqueKeysWithValues: residueFindings.compactMap { finding in
            finding.plistPath.map { ($0, finding) }
        })

        // Every rootResidueFile must be `.uncertain`
        for finding in residueFindings {
            XCTAssertEqual(finding.evidence, .uncertain)
            XCTAssertNotNil(finding.fileBytes)
            XCTAssertNotNil(finding.modifiedAt)
        }

        XCTAssertEqual(byPath[bakFile.path]?.reasons, [.backupSuffix])
        XCTAssertEqual(byPath[disabledFile.path]?.reasons, [.backupSuffix])
        XCTAssertEqual(byPath[customSuffixFile.path]?.reasons, [.backupSuffix])
        XCTAssertEqual(byPath[tildeFile.path]?.reasons, [.backupSuffix])
        XCTAssertEqual(byPath[unloadedSoak.path]?.reasons, [.soakNamedNotLoaded])

        // Loaded soak plist, normal plist, and .DS_Store must NOT be reported
        XCTAssertNil(byPath[loadedSoak.path])
        XCTAssertNil(byPath[normalPlist.path])
        XCTAssertNil(byPath[userAgents.appendingPathComponent(".DS_Store").path])

        // Symlinks must be flagged with `.symlinkNotFollowed` and never followed
        XCTAssertEqual(byPath[symlinkBackup.path]?.reasons, [.backupSuffix, .symlinkNotFollowed])
        XCTAssertEqual(byPath[symlinkSoak.path]?.reasons, [.soakNamedNotLoaded, .symlinkNotFollowed])

        // Pass 2: launchctl unavailable (`nil`) -> soak plists MUST NOT be reported, backups still reported
        let auditorNoLaunchctl = LaunchAgentDeepAuditor(
            homeDirectory: tempRoot,
            userLaunchAgentsDirectory: userAgents,
            serviceRowsProvider: { nil }
        )
        let report2 = await auditorNoLaunchctl.audit(entries: [], supervisors: nil, modelLedger: nil)
        XCTAssertFalse(report2.launchctlAvailable)
        let residueNoLaunchctl = report2.findings.filter { $0.kind == .rootResidueFile }
        XCTAssertFalse(residueNoLaunchctl.contains { $0.reasons.contains(.soakNamedNotLoaded) })
        XCTAssertEqual(residueNoLaunchctl.count, 5) // 4 regular backups + 1 symlink backup

        // Invariant I1: directory contents and checksums are byte-for-byte identical before vs after
        let checksumsAfter = try snapshotDirectoryChecksums(at: userAgents)
        XCTAssertEqual(checksumsBefore, checksumsAfter)
    }

    // MARK: - Rule 4: Disabled Supervisor Cold Weights

    func testRule4DisabledSupervisorColdWeightsVerifiedPlatformOnlyLockedAndActive() async throws {
        let userAgents = try makeUserAgentsDir()

        let modelDirA = tempRoot.appendingPathComponent("models/qwen-7b", isDirectory: true)
        let modelDirB = tempRoot.appendingPathComponent("models/qwen-7b-extra", isDirectory: true)
        let lockedModelDir = tempRoot.appendingPathComponent("models/llama-locked", isDirectory: true)
        try FileManager.default.createDirectory(at: modelDirA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: modelDirB, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: lockedModelDir, withIntermediateDirectories: true)

        // Plist 1: disabled MLX supervisor referencing modelDirA via --model=<path>/weights.safetensors
        let verifiedPlist = userAgents.appendingPathComponent("com.example.mlx-disabled.plist")
        try writePlist(
            [
                "Label": "com.example.mlx-disabled",
                "ProgramArguments": [
                    "/usr/bin/python3",
                    "-m",
                    "mlx_lm.server",
                    "--model=\(modelDirA.path)/weights.safetensors"
                ]
            ],
            to: verifiedPlist
        )

        // Plist 2: disabled supervisor referencing lockedModelDir
        let lockedPlist = userAgents.appendingPathComponent("com.example.mlx-locked.plist")
        try writePlist(
            [
                "Label": "com.example.mlx-locked",
                "ProgramArguments": ["/opt/bin/omlx", "--model", lockedModelDir.path]
            ],
            to: lockedPlist
        )

        // Plist 3: disabled Ollama supervisor with no absolute model path -> platform-only match
        let platformOnlyPlist = userAgents.appendingPathComponent("com.example.ollama-disabled.plist")
        try writePlist(
            [
                "Label": "com.example.ollama-disabled",
                "ProgramArguments": ["/usr/local/bin/ollama", "serve"]
            ],
            to: platformOnlyPlist
        )

        let supervisors = LocalModelSupervisorInventory(
            supervisors: [
                LocalModelSupervisorSnapshot(
                    label: "com.example.mlx-disabled",
                    domain: "gui/501",
                    kind: .userLaunchAgent,
                    sourcePath: verifiedPlist.path,
                    programName: "python3",
                    keepAlive: true,
                    runAtLoad: true,
                    isLoaded: false,
                    isDisabled: true,
                    processID: nil,
                    isOwnedByCurrentUser: true,
                    platform: .mlxLM,
                    managedProcessID: nil
                ),
                LocalModelSupervisorSnapshot(
                    label: "com.example.mlx-locked",
                    domain: "gui/501",
                    kind: .userLaunchAgent,
                    sourcePath: lockedPlist.path,
                    programName: "omlx",
                    keepAlive: true,
                    runAtLoad: true,
                    isLoaded: false,
                    isDisabled: true,
                    processID: nil,
                    isOwnedByCurrentUser: true,
                    platform: .omlx,
                    managedProcessID: nil
                ),
                LocalModelSupervisorSnapshot(
                    label: "com.example.ollama-disabled",
                    domain: "gui/501",
                    kind: .userLaunchAgent,
                    sourcePath: platformOnlyPlist.path,
                    programName: "ollama",
                    keepAlive: false,
                    runAtLoad: false,
                    isLoaded: false,
                    isDisabled: true,
                    processID: nil,
                    isOwnedByCurrentUser: true,
                    platform: .ollama,
                    managedProcessID: nil
                ),
                // Active running supervisor -> MUST NOT be reported
                LocalModelSupervisorSnapshot(
                    label: "com.example.mlx-running",
                    domain: "gui/501",
                    kind: .userLaunchAgent,
                    sourcePath: verifiedPlist.path,
                    programName: "python3",
                    keepAlive: true,
                    runAtLoad: true,
                    isLoaded: true,
                    isDisabled: false,
                    processID: 9999,
                    isOwnedByCurrentUser: true,
                    platform: .mlxLM,
                    managedProcessID: 9999
                ),
                // Disabled flag set, but managedProcessID still active -> MUST NOT be reported
                LocalModelSupervisorSnapshot(
                    label: "com.example.mlx-wrapper-running",
                    domain: "gui/501",
                    kind: .userLaunchAgent,
                    sourcePath: verifiedPlist.path,
                    programName: "python3",
                    keepAlive: false,
                    runAtLoad: false,
                    isLoaded: false,
                    isDisabled: true,
                    processID: nil,
                    isOwnedByCurrentUser: true,
                    platform: .mlxLM,
                    managedProcessID: 8888
                )
            ],
            commandFailed: false
        )

        let ledger = LocalModelStorageLedgerSnapshot(
            entries: [
                LocalModelStorageEntry(
                    id: "mlx:qwen-7b",
                    source: .mlxDirectory,
                    format: .safetensors,
                    displayName: "Qwen 7B",
                    displayLocation: "~/models/qwen-7b",
                    locationPath: modelDirA.path,
                    logicalBytes: 5_000_000_000,
                    exclusiveBytes: 4_200_000_000,
                    sharedBytes: 800_000_000
                ),
                // Prefix boundary guard: `qwen-7b-extra` must NOT match `qwen-7b`
                LocalModelStorageEntry(
                    id: "mlx:qwen-7b-extra",
                    source: .mlxDirectory,
                    format: .safetensors,
                    displayName: "Qwen 7B Extra",
                    displayLocation: "~/models/qwen-7b-extra",
                    locationPath: modelDirB.path,
                    logicalBytes: 3_000_000_000,
                    exclusiveBytes: 3_000_000_000
                ),
                LocalModelStorageEntry(
                    id: "mlx:llama-locked",
                    source: .mlxDirectory,
                    format: .safetensors,
                    displayName: "Llama Locked",
                    displayLocation: "~/models/llama-locked",
                    locationPath: lockedModelDir.path,
                    logicalBytes: 6_000_000_000,
                    exclusiveBytes: 6_000_000_000,
                    lockReasons: [
                        LocalModelStorageLockReason(kind: .configuredInCleanNest, detail: "configured")
                    ]
                ),
                LocalModelStorageEntry(
                    id: "ollama:llama3:latest",
                    source: .ollama,
                    format: .ollamaManifest,
                    displayName: "llama3:latest",
                    ollamaTag: "llama3:latest",
                    displayLocation: "~/.ollama/models",
                    locationPath: nil,
                    logicalBytes: 4_500_000_000,
                    exclusiveBytes: 3_500_000_000,
                    sharedBytes: 1_000_000_000
                )
            ],
            totalPhysicalBytes: 16_700_000_000
        )

        let auditor = LaunchAgentDeepAuditor(
            homeDirectory: tempRoot,
            userLaunchAgentsDirectory: userAgents,
            serviceRowsProvider: { [] }
        )

        let report = await auditor.audit(entries: [], supervisors: supervisors, modelLedger: ledger)
        let coldFindings = report.findings.filter { $0.kind == .disabledSupervisorColdWeights }
        XCTAssertEqual(coldFindings.count, 3)

        let byLabel = Dictionary(uniqueKeysWithValues: coldFindings.compactMap { finding in
            finding.label.map { ($0, finding) }
        })

        // 1. Path match + unlocked -> verified, exact exclusiveBytes (excludes shared & prefix-sibling)
        let verified = try XCTUnwrap(byLabel["com.example.mlx-disabled"])
        XCTAssertEqual(verified.evidence, .verified)
        XCTAssertEqual(verified.reasons, [.argumentPathUnderModelRoot])
        let verifiedLink = try XCTUnwrap(verified.coldWeights)
        XCTAssertEqual(verifiedLink.modelEntryIDs, ["mlx:qwen-7b"])
        XCTAssertEqual(verifiedLink.exclusiveBytes, 4_200_000_000)
        XCTAssertFalse(verifiedLink.weightsLocked)

        // 2. Path match + locked -> uncertain, weightsLocked == true
        let locked = try XCTUnwrap(byLabel["com.example.mlx-locked"])
        XCTAssertEqual(locked.evidence, .uncertain)
        XCTAssertEqual(locked.reasons, [.argumentPathUnderModelRoot, .weightsLocked])
        let lockedLink = try XCTUnwrap(locked.coldWeights)
        XCTAssertEqual(lockedLink.modelEntryIDs, ["mlx:llama-locked"])
        XCTAssertEqual(lockedLink.exclusiveBytes, 6_000_000_000)
        XCTAssertTrue(lockedLink.weightsLocked)

        // 3. Platform-only match -> uncertain (.platformOnlyMatch)
        let platformOnly = try XCTUnwrap(byLabel["com.example.ollama-disabled"])
        XCTAssertEqual(platformOnly.evidence, .uncertain)
        XCTAssertEqual(platformOnly.reasons, [.platformOnlyMatch])
        let platformLink = try XCTUnwrap(platformOnly.coldWeights)
        XCTAssertEqual(platformLink.modelEntryIDs, ["ollama:llama3:latest"])
        XCTAssertEqual(platformLink.exclusiveBytes, 3_500_000_000)
        XCTAssertFalse(platformLink.weightsLocked)

        // 4. Running supervisors excluded
        XCTAssertNil(byLabel["com.example.mlx-running"])
        XCTAssertNil(byLabel["com.example.mlx-wrapper-running"])
    }

    // MARK: - Release-Guard Gates 1–4

    func testReleaseGuardGate2HealthScoreAndRecommendationsUnchangedWithDeepAuditFindings() async throws {
        let userAgents = try makeUserAgentsDir()
        let systemAgents = tempRoot.appendingPathComponent("SystemLaunchAgents", isDirectory: true)
        try FileManager.default.createDirectory(at: systemAgents, withIntermediateDirectories: true)

        // Add residue files + dangling script plist that trigger deep audit findings
        try Data("bak".utf8).write(to: userAgents.appendingPathComponent("com.example.leftover.plist.bak"))
        let scriptPlist = userAgents.appendingPathComponent("com.example.script.plist")
        try writePlist(
            [
                "Label": "com.example.script",
                "ProgramArguments": ["/bin/sh", tempRoot.appendingPathComponent("missing/run.sh").path],
                "StartInterval": 60
            ],
            to: scriptPlist
        )

        let config = MacDevDoctorScanner.Configuration(
            homeDirectory: tempRoot,
            applicationDirectories: [],
            cliBinaryDirectories: [],
            userLaunchAgentsDirectory: userAgents,
            systemLaunchAgentsDirectory: systemAgents,
            brokenSymlinkDirectories: [],
            pathEnvironment: "/opt/homebrew/bin:/usr/bin",
            auditedCommands: [],
            hostIsAppleSilicon: true,
            inspectCodeSigning: false
        )
        let hardware = makeMockHardware()

        let emptyDeepAuditor = LaunchAgentDeepAuditor(
            homeDirectory: tempRoot,
            userLaunchAgentsDirectory: tempRoot.appendingPathComponent("EmptyAgents", isDirectory: true),
            serviceRowsProvider: { [] }
        )
        let richDeepAuditor = LaunchAgentDeepAuditor(
            homeDirectory: tempRoot,
            userLaunchAgentsDirectory: userAgents,
            serviceRowsProvider: {
                [
                    LaunchdServiceRow(label: "com.example.ghost127", processID: nil, lastExit: .exited(code: 127)),
                    LaunchdServiceRow(label: "com.example.script", processID: nil, lastExit: .exited(code: 127))
                ]
            }
        )

        let scannerWithoutFindings = MacDevDoctorScanner(
            configuration: config,
            hardwareLongevityProvider: { hardware },
            rosettaProcessProvider: { [] },
            xcodeSelectExecutor: { (0, "/usr/bin\n") },
            launchAgentDeepAuditor: emptyDeepAuditor
        )
        let scannerWithFindings = MacDevDoctorScanner(
            configuration: config,
            hardwareLongevityProvider: { hardware },
            rosettaProcessProvider: { [] },
            xcodeSelectExecutor: { (0, "/usr/bin\n") },
            launchAgentDeepAuditor: richDeepAuditor
        )

        let baselineReport = await scannerWithoutFindings.scan()
        let deepReport = await scannerWithFindings.scan()

        XCTAssertGreaterThanOrEqual(deepReport.launchAgentDeepAudit?.findings.count ?? 0, 3)
        // Gate 2: Identical healthScore and recommendations regardless of deep audit findings
        XCTAssertEqual(deepReport.healthScore, baselineReport.healthScore)
        XCTAssertEqual(deepReport.recommendations, baselineReport.recommendations)

        // Gate 1: No LaunchAgentAuditEntry gains Trash eligibility from deep audit findings
        XCTAssertTrue(deepReport.orphanedUserLaunchAgents.isEmpty)
        for entry in deepReport.launchAgents {
            XCTAssertEqual(
                entry.canSafelyMoveToTrash,
                entry.scope == .userAgent && entry.status == .orphanedBrokenPlist
            )
        }
    }

    func testReleaseGuardGate3LegacyMacDevDoctorReportJSONDecodesWithNilDeepAudit() throws {
        let report = MacDevDoctorReport(
            capturedAt: Date(timeIntervalSince1970: 1_750_000_000),
            hardwareLongevity: makeMockHardware(),
            architectureAudit: ArchitectureAuditSummary(
                hostIsAppleSilicon: true,
                scannedApplicationCount: 0,
                scannedCLIBinaryCount: 0,
                appleSiliconNativeCount: 0,
                universal2Count: 0,
                intelOnlyApps: [],
                intelOnlyCLIBinaries: [],
                runningRosettaProcesses: [],
                cliBinaryScanTruncated: false
            ),
            launchAgents: [],
            toolchainHealth: ToolchainHealthCheck(
                hostIsAppleSilicon: true,
                isXcodeCLTInstalled: true,
                xcodeCLTPath: "/Library/Developer/CommandLineTools",
                pathEntries: ["/opt/homebrew/bin", "/usr/bin"],
                hasAppleSiliconPathOrderConflict: false,
                pathOrderDetail: nil,
                commandShadows: [],
                brokenSymlinks: []
            ),
            healthScore: 100,
            recommendations: [],
            launchAgentDeepAudit: LaunchAgentDeepAuditReport(
                capturedAt: Date(timeIntervalSince1970: 1_750_000_000),
                findings: [
                    LaunchAgentDeepFinding(
                        id: "runtimeGhostExit127|com.example.ghost",
                        kind: .runtimeGhostExit127,
                        label: "com.example.ghost",
                        lastExit: .exited(code: 127),
                        evidence: .uncertain,
                        reasons: [.plistNotFoundInScannedDirectories]
                    )
                ],
                launchctlAvailable: true,
                isPartial: false
            )
        )

        // Round-trip with `launchAgentDeepAudit` present
        let encoded = try JSONEncoder().encode(report)
        let roundTripped = try JSONDecoder().decode(MacDevDoctorReport.self, from: encoded)
        XCTAssertEqual(roundTripped, report)

        // Strip `launchAgentDeepAudit` key to simulate a legacy v0.15.0 payload
        var jsonObject = try XCTUnwrap(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        jsonObject.removeValue(forKey: "launchAgentDeepAudit")
        let legacyData = try JSONSerialization.data(withJSONObject: jsonObject)

        let decodedLegacy = try JSONDecoder().decode(MacDevDoctorReport.self, from: legacyData)
        XCTAssertNil(decodedLegacy.launchAgentDeepAudit)
        XCTAssertEqual(decodedLegacy.healthScore, 100)
        XCTAssertEqual(decodedLegacy.launchAgents, [])
    }

    func testReleaseGuardGate4SubprocessBoundsAndBoundedReadCapAndCancellation() async throws {
        // Verify fixed subprocess constants
        XCTAssertEqual(LaunchAgentDeepAuditor.launchctlExecutableURL.path, "/bin/launchctl")
        XCTAssertEqual(LaunchAgentDeepAuditor.launchctlArguments, ["list"])
        XCTAssertEqual(LaunchAgentDeepAuditor.defaultLaunchctlTimeout, 3.0)
        XCTAssertEqual(LaunchAgentDeepAuditor.maximumLaunchctlStdoutBytes, 1_048_576)

        // Exact cap succeeds, cap + 1 byte fails closed without unbounded buffering
        let exactLimit = 4_096
        XCTAssertEqual(
            try readViaPipe(byteCount: exactLimit, maximumBytes: exactLimit),
            .ok(Data(repeating: 0x61, count: exactLimit))
        )
        XCTAssertEqual(
            try readViaPipe(byteCount: exactLimit + 1, maximumBytes: exactLimit),
            .exceededLimit
        )

        // Deterministic pre-cancelled check inside an already-cancelled task
        let userAgents = try makeUserAgentsDir()
        let auditor = LaunchAgentDeepAuditor(
            homeDirectory: tempRoot,
            userLaunchAgentsDirectory: userAgents,
            serviceRowsProvider: { [] }
        )
        let deterministicCancelled = await withTaskGroup(of: LaunchAgentDeepAuditReport.self) { group in
            group.cancelAll()
            group.addTask {
                await auditor.audit(entries: [], supervisors: nil, modelLedger: nil)
            }
            return await group.next()!
        }
        XCTAssertTrue(deterministicCancelled.isPartial)

        // Deterministic mid-loop cancellation during Rule 2 iteration (no tautological assertion)
        let midCancelEntries: [LaunchAgentAuditEntry] = try (0..<6).map { index in
            let plistURL = userAgents.appendingPathComponent("com.example.midcancel.\(index).plist")
            try writePlist(
                [
                    "Label": "com.example.midcancel.\(index)",
                    "Program": tempRoot.appendingPathComponent("missing/bin-\(index)").path,
                    "StartInterval": 60
                ],
                to: plistURL
            )
            return LaunchAgentAuditEntry(
                label: "com.example.midcancel.\(index)",
                plistPath: plistURL.path,
                scope: .userAgent,
                status: .orphanedBrokenPlist,
                programPath: tempRoot.appendingPathComponent("missing/bin-\(index)").path,
                programExists: false,
                runAtLoad: false,
                keepAlive: false,
                detail: "mid-cancel test"
            )
        }

        struct MidCancelState {
            var task: Task<LaunchAgentDeepAuditReport, Never>?
            var didCancel = false
        }
        let midCancelState = OSAllocatedUnfairLock<MidCancelState>(initialState: MidCancelState())
        let (readyStream, readyContinuation) = AsyncStream<Void>.makeStream()
        let gatedAuditor = LaunchAgentDeepAuditor(
            homeDirectory: tempRoot,
            userLaunchAgentsDirectory: userAgents,
            serviceRowsProvider: {
                for await _ in readyStream {
                    break
                }
                return []
            }
        )
        #if DEBUG
        LaunchdPlistAllowlistReader.materializationObserver = { _ in
            guard Self.observingAudit else { return }
            let taskToCancel: Task<LaunchAgentDeepAuditReport, Never>? = midCancelState.withLock { state in
                guard let task = state.task, !state.didCancel else { return nil }
                state.didCancel = true
                return task
            }
            taskToCancel?.cancel()
        }
        defer { LaunchdPlistAllowlistReader.materializationObserver = nil }
        #endif

        let midLoopTask = Task<LaunchAgentDeepAuditReport, Never> {
            await Self.$observingAudit.withValue(true) {
                await gatedAuditor.audit(entries: midCancelEntries, supervisors: nil, modelLedger: nil)
            }
        }
        midCancelState.withLock { $0.task = midLoopTask }
        readyContinuation.yield(())
        readyContinuation.finish()
        let midCancelledReport = await midLoopTask.value
        #if DEBUG
        XCTAssertTrue(midCancelledReport.isPartial)
        XCTAssertLessThan(midCancelledReport.findings.count, midCancelEntries.count)
        #else
        _ = midCancelledReport
        #endif
    }

    // MARK: - P1-1 & P2-2: Path Normalization, Symlink Ancestors, and Dangling Primary Target Symlinks

    func testP1_1AndP2_2PathNormalizationSymlinkAncestorsAndDanglingTargets() async throws {
        // 1. `//Volumes/...` normalization bypass -> `.uncertain(.pathOnDetachableVolume)`
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence("//Volumes/OfflineDisk/bin/tool"),
            .uncertain(.pathOnDetachableVolume)
        )
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence("/./Volumes///OfflineDisk/bin/tool"),
            .uncertain(.pathOnDetachableVolume)
        )
        XCTAssertTrue(LaunchAgentDeepAuditor.isOnDetachableVolume("//Volumes"))
        XCTAssertTrue(LaunchAgentDeepAuditor.isOnDetachableVolume("/./Volumes/."))
        XCTAssertFalse(LaunchAgentDeepAuditor.isOnDetachableVolume("/VolumesExtra/bin/tool"))

        // Symlink ancestor pointing directly to `/Volumes` root -> `.uncertain(.pathOnDetachableVolume)`
        let volumesRootLink = tempRoot.appendingPathComponent("volumes-root-link")
        try FileManager.default.createSymbolicLink(atPath: volumesRootLink.path, withDestinationPath: "/Volumes")
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence(
                volumesRootLink.appendingPathComponent("UnmountedCleanNestTestDisk/bin/tool").path
            ),
            .uncertain(.pathOnDetachableVolume)
        )

        // 2. `..` traversal components -> fail closed `.uncertain(.pathNotAbsolute)`
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence("/a/../Volumes/OfflineDisk/bin/tool"),
            .uncertain(.pathNotAbsolute)
        )
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence("/tmp/../nonexistent/tool"),
            .uncertain(.pathNotAbsolute)
        )

        // 3. Symlink ancestor pointing to unmounted `/Volumes/...` -> `.uncertain(.pathOnDetachableVolume)`
        let volumeDirLink = tempRoot.appendingPathComponent("vol-ancestor-link")
        try FileManager.default.createSymbolicLink(
            atPath: volumeDirLink.path,
            withDestinationPath: "/Volumes/UnmountedCleanNestTestDisk"
        )
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence(volumeDirLink.appendingPathComponent("bin/tool").path),
            .uncertain(.pathOnDetachableVolume)
        )

        // 4. Symlink ancestor pointing to 000 unreadable directory -> `.uncertain(.parentUnreadable)`
        let lockedDir = tempRoot.appendingPathComponent("locked-target-dir", isDirectory: true)
        try FileManager.default.createDirectory(at: lockedDir, withIntermediateDirectories: true)
        try FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: Int16(0o000))],
            ofItemAtPath: lockedDir.path
        )
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: NSNumber(value: Int16(0o755))],
                ofItemAtPath: lockedDir.path
            )
        }
        let lockedDirLink = tempRoot.appendingPathComponent("locked-dir-link")
        try FileManager.default.createSymbolicLink(at: lockedDirLink, withDestinationURL: lockedDir)
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence(lockedDirLink.appendingPathComponent("missing-tool").path),
            .uncertain(.parentUnreadable)
        )

        // Also verify execute-only (0111) directory via symlink ancestor (reaches `resolveSymlinkDirectoryAncestor` access check)
        let execOnlyDir = tempRoot.appendingPathComponent("exec-only-dir", isDirectory: true)
        try FileManager.default.createDirectory(at: execOnlyDir, withIntermediateDirectories: true)
        try FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: Int16(0o111))],
            ofItemAtPath: execOnlyDir.path
        )
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: NSNumber(value: Int16(0o755))],
                ofItemAtPath: execOnlyDir.path
            )
        }
        let execOnlyDirLink = tempRoot.appendingPathComponent("exec-only-link")
        try FileManager.default.createSymbolicLink(at: execOnlyDirLink, withDestinationURL: execOnlyDir)
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence(execOnlyDirLink.appendingPathComponent("missing-tool").path),
            .uncertain(.parentUnreadable)
        )

        // 5. Dangling symlink ancestor -> `.uncertain(.parentUnreadable)` (never `.missingVerified`)
        let danglingDirLink = tempRoot.appendingPathComponent("dangling-ancestor-link")
        try FileManager.default.createSymbolicLink(
            atPath: danglingDirLink.path,
            withDestinationPath: tempRoot.appendingPathComponent("does-not-exist-dir").path
        )
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence(danglingDirLink.appendingPathComponent("sub/tool").path),
            .uncertain(.parentUnreadable)
        )

        // 6. Symlink ancestor pointing to a regular file -> `.uncertain(.parentUnreadable)` (never `.missingVerified`)
        let regularFile = tempRoot.appendingPathComponent("regular-file.txt")
        try Data("hello".utf8).write(to: regularFile)
        let fileTargetLink = tempRoot.appendingPathComponent("file-ancestor-link")
        try FileManager.default.createSymbolicLink(at: fileTargetLink, withDestinationURL: regularFile)
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence(fileTargetLink.appendingPathComponent("tool").path),
            .uncertain(.parentUnreadable)
        )

        // 7. Symlink ancestor pointing to a real readable local directory -> `.missingVerified`
        let realReadableDir = tempRoot.appendingPathComponent("real-readable-dir", isDirectory: true)
        try FileManager.default.createDirectory(at: realReadableDir, withIntermediateDirectories: true)
        let readableDirLink = tempRoot.appendingPathComponent("readable-dir-link")
        try FileManager.default.createSymbolicLink(at: readableDirLink, withDestinationURL: realReadableDir)
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence(readableDirLink.appendingPathComponent("missing-tool").path),
            .missingVerified
        )

        // 8. Real regular file (`S_IFREG`) ancestor blocking a subpath -> `.missingVerified`
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence(regularFile.appendingPathComponent("cannot-exist").path),
            .missingVerified
        )

        // 9. P2-2: Primary target is itself a dangling symlink -> fail closed `.uncertain(.symlinkNotFollowed)` (never `.verified`)
        let danglingPrimaryTarget = tempRoot.appendingPathComponent("dangling-primary-bin")
        try FileManager.default.createSymbolicLink(
            atPath: danglingPrimaryTarget.path,
            withDestinationPath: tempRoot.appendingPathComponent("missing-real-binary").path
        )
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence(danglingPrimaryTarget.path),
            .uncertain(.symlinkNotFollowed)
        )

        // Primary target symlink pointing to unmounted `/Volumes/...` -> `.uncertain(.pathOnDetachableVolume)`
        let volumePrimaryLink = tempRoot.appendingPathComponent("volume-primary-bin")
        try FileManager.default.createSymbolicLink(
            atPath: volumePrimaryLink.path,
            withDestinationPath: "/Volumes/UnmountedCleanNestTestDisk/bin/tool"
        )
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence(volumePrimaryLink.path),
            .uncertain(.pathOnDetachableVolume)
        )

        // Primary target symlink pointing to an existing regular file -> `.exists`
        let liveBinary = tempRoot.appendingPathComponent("bin/live-binary")
        try makeExecutable(at: liveBinary)
        let livePrimaryLink = tempRoot.appendingPathComponent("live-primary-link")
        try FileManager.default.createSymbolicLink(at: livePrimaryLink, withDestinationURL: liveBinary)
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence(livePrimaryLink.path),
            .exists
        )

        // End-to-end verification in Rule 2 + Rule 1 that dangling primary symlink & symlink ancestors stay `.uncertain`
        let userAgents = try makeUserAgentsDir()
        let danglingTargetPlist = userAgents.appendingPathComponent("com.example.dangling-primary.plist")
        try writePlist(
            [
                "Label": "com.example.dangling-primary",
                "Program": danglingPrimaryTarget.path,
                "StartInterval": 60
            ],
            to: danglingTargetPlist
        )
        let danglingAncestorPlist = userAgents.appendingPathComponent("com.example.dangling-ancestor.plist")
        try writePlist(
            [
                "Label": "com.example.dangling-ancestor",
                "Program": danglingDirLink.appendingPathComponent("worker").path,
                "StartInterval": 60
            ],
            to: danglingAncestorPlist
        )
        let goodLinkAncestorPlist = userAgents.appendingPathComponent("com.example.good-link-ancestor.plist")
        try writePlist(
            [
                "Label": "com.example.good-link-ancestor",
                "Program": readableDirLink.appendingPathComponent("missing-worker").path,
                "StartInterval": 60
            ],
            to: goodLinkAncestorPlist
        )
        let regBlockerPlist = userAgents.appendingPathComponent("com.example.reg-blocker.plist")
        try writePlist(
            [
                "Label": "com.example.reg-blocker",
                "Program": regularFile.appendingPathComponent("impossible").path,
                "StartInterval": 60
            ],
            to: regBlockerPlist
        )

        let entries = MacDevDoctorScanner.scanLaunchAgentsDirectory(
            userAgents,
            scope: .userAgent,
            homeDirectory: tempRoot,
            inspectCodeSigning: false
        )
        let auditor = LaunchAgentDeepAuditor(
            homeDirectory: tempRoot,
            userLaunchAgentsDirectory: userAgents,
            serviceRowsProvider: {
                [LaunchdServiceRow(label: "com.example.dangling-primary", processID: nil, lastExit: .exited(code: 127))]
            }
        )
        let report = await auditor.audit(entries: entries, supervisors: nil, modelLedger: nil)

        let r1 = try XCTUnwrap(report.findings.first { $0.kind == .runtimeGhostExit127 && $0.label == "com.example.dangling-primary" })
        XCTAssertEqual(r1.evidence, .uncertain)
        XCTAssertEqual(r1.reasons, [.exit127WithMissingTarget, .symlinkNotFollowed])

        let r2ByLabel = Dictionary(uniqueKeysWithValues: report.findings
            .filter { $0.kind == .danglingScheduledJob }
            .compactMap { f in f.label.map { ($0, f) } }
        )
        XCTAssertEqual(r2ByLabel["com.example.dangling-primary"]?.evidence, .uncertain)
        XCTAssertEqual(r2ByLabel["com.example.dangling-primary"]?.reasons, [.symlinkNotFollowed])

        XCTAssertEqual(r2ByLabel["com.example.dangling-ancestor"]?.evidence, .uncertain)
        XCTAssertEqual(r2ByLabel["com.example.dangling-ancestor"]?.reasons, [.parentUnreadable])

        XCTAssertEqual(r2ByLabel["com.example.good-link-ancestor"]?.evidence, .verified)
        XCTAssertEqual(r2ByLabel["com.example.good-link-ancestor"]?.reasons, [.programMissing])

        XCTAssertEqual(r2ByLabel["com.example.reg-blocker"]?.evidence, .verified)
        XCTAssertEqual(r2ByLabel["com.example.reg-blocker"]?.reasons, [.programMissing])
    }

    // MARK: - P1-2: Real Bounded Subprocess Regression Tests (posix_spawn + self-managed waitpid)

    func testP1_2BoundedSubprocessRealProcessBoundaries() async throws {
        // 0. Sanity: normal exit 0 captures stdout
        let okOutcome = await LaunchAgentDeepAuditor.runBoundedSubprocess(
            executablePath: "/bin/echo",
            arguments: ["cleannest-ok"],
            timeout: 3.0,
            maximumStdoutBytes: 1_024
        )
        XCTAssertEqual(okOutcome, .succeeded(Data("cleannest-ok\n".utf8)))

        // 1. Timeout + ignoring SIGTERM (`trap "" TERM; sleep 10`) -> SIGTERM -> SIGKILL convergence
        let sigkillStart = ContinuousClock.now
        let timedOutOutcome = await LaunchAgentDeepAuditor.runBoundedSubprocess(
            executablePath: "/bin/sh",
            arguments: ["-c", "trap '' TERM; sleep 10"],
            timeout: 0.25,
            maximumStdoutBytes: 1_048_576
        )
        let sigkillElapsed = sigkillStart.duration(to: .now)
        XCTAssertEqual(timedOutOutcome, .timedOut)
        XCTAssertLessThan(sigkillElapsed, .seconds(4))

        // 2. Output > 1 MiB (`/usr/bin/yes`) -> truncated fail-closed & safely terminated/reaped
        let overflowStart = ContinuousClock.now
        let overflowOutcome = await LaunchAgentDeepAuditor.runBoundedSubprocess(
            executablePath: "/usr/bin/yes",
            arguments: [],
            timeout: 5.0,
            maximumStdoutBytes: LaunchAgentDeepAuditor.maximumLaunchctlStdoutBytes
        )
        let overflowElapsed = overflowStart.duration(to: .now)
        XCTAssertEqual(overflowOutcome, .exceededOutputLimit)
        XCTAssertLessThan(overflowElapsed, .seconds(4))

        // 3. Non-zero exit code (`/usr/bin/false`)
        let nonZeroOutcome = await LaunchAgentDeepAuditor.runBoundedSubprocess(
            executablePath: "/usr/bin/false",
            arguments: [],
            timeout: 3.0,
            maximumStdoutBytes: 1_024
        )
        XCTAssertEqual(nonZeroOutcome, .nonZeroExit(1))

        // 4. Missing binary (`ENOENT`)
        let missingOutcome = await LaunchAgentDeepAuditor.runBoundedSubprocess(
            executablePath: "/nonexistent/cleannest-missing-binary-\(UUID().uuidString)",
            arguments: [],
            timeout: 3.0,
            maximumStdoutBytes: 1_024
        )
        XCTAssertEqual(missingOutcome, .unavailable)

        // 5. Mid-flight `Task.cancel()` immediately terminates running child & returns `.cancelled`
        let cancelStart = ContinuousClock.now
        let runningTask = Task {
            await LaunchAgentDeepAuditor.runBoundedSubprocess(
                executablePath: "/bin/sh",
                arguments: ["-c", "sleep 10"],
                timeout: 10.0,
                maximumStdoutBytes: 1_024
            )
        }
        try await Task.sleep(for: .milliseconds(150))
        runningTask.cancel()
        let cancelOutcome = await runningTask.value
        let cancelElapsed = cancelStart.duration(to: .now)
        XCTAssertEqual(cancelOutcome, .cancelled)
        XCTAssertLessThan(cancelElapsed, .seconds(4))
    }

    // MARK: - P1-3: Rule 4 `.supervisorStillLoaded` Reason & Uncertain Downgrade

    func testP1_3Rule4SupervisorStillLoadedDowngradesToUncertainAndEmitsReason() async throws {
        let userAgents = try makeUserAgentsDir()
        let modelDir = tempRoot.appendingPathComponent("models/still-loaded-mlx", isDirectory: true)
        try FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)

        let pathMatchedPlist = userAgents.appendingPathComponent("com.example.mlx-disabled-loaded.plist")
        try writePlist(
            [
                "Label": "com.example.mlx-disabled-loaded",
                "ProgramArguments": ["/opt/bin/mlx", "--model", modelDir.path]
            ],
            to: pathMatchedPlist
        )

        let pathUnloadedPlist = userAgents.appendingPathComponent("com.example.mlx-disabled-unloaded.plist")
        try writePlist(
            [
                "Label": "com.example.mlx-disabled-unloaded",
                "ProgramArguments": ["/opt/bin/mlx", "--model", modelDir.path]
            ],
            to: pathUnloadedPlist
        )

        let platformMatchedPlist = userAgents.appendingPathComponent("com.example.ollama-disabled-loaded.plist")
        try writePlist(
            [
                "Label": "com.example.ollama-disabled-loaded",
                "ProgramArguments": ["/usr/local/bin/ollama", "serve"]
            ],
            to: platformMatchedPlist
        )

        let supervisors = LocalModelSupervisorInventory(
            supervisors: [
                // Path-matched + isDisabled && isLoaded + unlocked -> MUST downgrade to `.uncertain` + `.supervisorStillLoaded`
                LocalModelSupervisorSnapshot(
                    label: "com.example.mlx-disabled-loaded",
                    domain: "gui/501",
                    kind: .userLaunchAgent,
                    sourcePath: pathMatchedPlist.path,
                    programName: "mlx",
                    keepAlive: false,
                    runAtLoad: false,
                    isLoaded: true,
                    isDisabled: true,
                    processID: nil,
                    isOwnedByCurrentUser: true,
                    platform: .mlxLM,
                    managedProcessID: nil
                ),
                // Path-matched + isDisabled && !isLoaded + unlocked -> MUST remain `.verified` without `.supervisorStillLoaded`
                LocalModelSupervisorSnapshot(
                    label: "com.example.mlx-disabled-unloaded",
                    domain: "gui/501",
                    kind: .userLaunchAgent,
                    sourcePath: pathUnloadedPlist.path,
                    programName: "mlx",
                    keepAlive: false,
                    runAtLoad: false,
                    isLoaded: false,
                    isDisabled: true,
                    processID: nil,
                    isOwnedByCurrentUser: true,
                    platform: .mlxLM,
                    managedProcessID: nil
                ),
                // Platform-matched + isDisabled && isLoaded -> `.uncertain` + `[.platformOnlyMatch, .supervisorStillLoaded]`
                LocalModelSupervisorSnapshot(
                    label: "com.example.ollama-disabled-loaded",
                    domain: "gui/501",
                    kind: .userLaunchAgent,
                    sourcePath: platformMatchedPlist.path,
                    programName: "ollama",
                    keepAlive: false,
                    runAtLoad: false,
                    isLoaded: true,
                    isDisabled: true,
                    processID: nil,
                    isOwnedByCurrentUser: true,
                    platform: .ollama,
                    managedProcessID: nil
                )
            ],
            commandFailed: false
        )

        let ledger = LocalModelStorageLedgerSnapshot(
            entries: [
                LocalModelStorageEntry(
                    id: "mlx:still-loaded",
                    source: .mlxDirectory,
                    format: .safetensors,
                    displayName: "Still Loaded MLX",
                    displayLocation: "~/models/still-loaded-mlx",
                    locationPath: modelDir.path,
                    logicalBytes: 2_000_000_000,
                    exclusiveBytes: 2_000_000_000
                ),
                LocalModelStorageEntry(
                    id: "ollama:qwen:latest",
                    source: .ollama,
                    format: .ollamaManifest,
                    displayName: "qwen:latest",
                    ollamaTag: "qwen:latest",
                    displayLocation: "~/.ollama/models",
                    locationPath: nil,
                    logicalBytes: 3_000_000_000,
                    exclusiveBytes: 3_000_000_000
                )
            ],
            totalPhysicalBytes: 5_000_000_000
        )

        let auditor = LaunchAgentDeepAuditor(
            homeDirectory: tempRoot,
            userLaunchAgentsDirectory: userAgents,
            serviceRowsProvider: { [] }
        )
        let report = await auditor.audit(entries: [], supervisors: supervisors, modelLedger: ledger)
        let byLabel = Dictionary(uniqueKeysWithValues: report.findings
            .filter { $0.kind == .disabledSupervisorColdWeights }
            .compactMap { f in f.label.map { ($0, f) } }
        )

        let pathLoaded = try XCTUnwrap(byLabel["com.example.mlx-disabled-loaded"])
        XCTAssertEqual(pathLoaded.evidence, .uncertain)
        XCTAssertEqual(pathLoaded.reasons, [.argumentPathUnderModelRoot, .supervisorStillLoaded])
        XCTAssertEqual(pathLoaded.coldWeights?.isLoaded, true)

        let pathUnloaded = try XCTUnwrap(byLabel["com.example.mlx-disabled-unloaded"])
        XCTAssertEqual(pathUnloaded.evidence, .verified)
        XCTAssertEqual(pathUnloaded.reasons, [.argumentPathUnderModelRoot])
        XCTAssertEqual(pathUnloaded.coldWeights?.isLoaded, false)

        let platformLoaded = try XCTUnwrap(byLabel["com.example.ollama-disabled-loaded"])
        XCTAssertEqual(platformLoaded.evidence, .uncertain)
        XCTAssertEqual(platformLoaded.reasons, [.platformOnlyMatch, .supervisorStillLoaded])
        XCTAssertEqual(platformLoaded.coldWeights?.isLoaded, true)
    }

    // MARK: - P2-1: PrivacyPathDenylist Negative Tests, Zero-Materialization & ExclusiveBytes Dedup

    func testP2_1Rule2AndRule4PrivacyPathDenylistEnforcement() async throws {
        let userAgents = try makeUserAgentsDir()
        let secretsDir = tempRoot.appendingPathComponent(".secrets", isDirectory: true)
        try FileManager.default.createDirectory(at: secretsDir, withIntermediateDirectories: true)

        let modelDir = tempRoot.appendingPathComponent("models/denied-test-model", isDirectory: true)
        try FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)

        let canaryToken = "CANARY_DENIED_PLIST_SECRET_77b1"

        // Rule 2 denied plist inside `.secrets`
        let deniedRule2Plist = secretsDir.appendingPathComponent("com.example.denied-r2.plist")
        try writePlist(
            [
                "Label": "com.example.denied-r2",
                "Program": tempRoot.appendingPathComponent("missing/denied-bin").path,
                "StartInterval": 60,
                "EnvironmentVariables": ["TOKEN": canaryToken]
            ],
            to: deniedRule2Plist
        )

        // Rule 4 denied supervisor plist inside `.secrets` referencing `modelDir`
        let deniedRule4Plist = secretsDir.appendingPathComponent("com.example.denied-r4.plist")
        try writePlist(
            [
                "Label": "com.example.denied-r4",
                "ProgramArguments": ["/opt/bin/mlx", "--model", modelDir.path, canaryToken]
            ],
            to: deniedRule4Plist
        )

        let captured = OSAllocatedUnfairLock<[String]>(initialState: [])
        #if DEBUG
        LaunchdPlistAllowlistReader.materializationObserver = { text in
            guard Self.observingAudit else { return }
            captured.withLock { $0.append(text) }
        }
        defer { LaunchdPlistAllowlistReader.materializationObserver = nil }
        #endif

        let deniedEntry = LaunchAgentAuditEntry(
            label: "com.example.denied-r2",
            plistPath: deniedRule2Plist.path,
            scope: .userAgent,
            status: .orphanedBrokenPlist,
            programPath: tempRoot.appendingPathComponent("missing/denied-bin").path,
            programExists: false,
            runAtLoad: true,
            keepAlive: false,
            detail: "denied"
        )

        let supervisors = LocalModelSupervisorInventory(
            supervisors: [
                LocalModelSupervisorSnapshot(
                    label: "com.example.denied-r4",
                    domain: "gui/501",
                    kind: .userLaunchAgent,
                    sourcePath: deniedRule4Plist.path,
                    programName: "mlx",
                    keepAlive: false,
                    runAtLoad: false,
                    isLoaded: false,
                    isDisabled: true,
                    processID: nil,
                    isOwnedByCurrentUser: true,
                    platform: .mlxLM,
                    managedProcessID: nil
                )
            ],
            commandFailed: false
        )

        let ledger = LocalModelStorageLedgerSnapshot(
            entries: [
                LocalModelStorageEntry(
                    id: "mlx:denied-test-model",
                    source: .mlxDirectory,
                    format: .safetensors,
                    displayName: "Denied Test Model",
                    displayLocation: "~/models/denied-test-model",
                    locationPath: modelDir.path,
                    logicalBytes: 1_500_000_000,
                    exclusiveBytes: 1_500_000_000
                )
            ],
            totalPhysicalBytes: 1_500_000_000
        )

        let auditor = LaunchAgentDeepAuditor(
            homeDirectory: tempRoot,
            userLaunchAgentsDirectory: userAgents,
            serviceRowsProvider: { [] }
        )

        let report = await Self.$observingAudit.withValue(true) {
            await auditor.audit(entries: [deniedEntry], supervisors: supervisors, modelLedger: ledger)
        }

        // Rule 2 MUST skip denied plist completely
        XCTAssertTrue(report.findings.filter { $0.kind == .danglingScheduledJob }.isEmpty)

        // Rule 4 MUST NOT read denied plist -> cannot promote to path-matched `.verified`;
        // falls back to platform-only `.uncertain` without ever reading the denied plist.
        let r4Finding = try XCTUnwrap(report.findings.first { $0.kind == .disabledSupervisorColdWeights })
        XCTAssertEqual(r4Finding.evidence, .uncertain)
        XCTAssertEqual(r4Finding.reasons, [.platformOnlyMatch])

        // Neither denied plist was read or materialized
        let materialized = captured.withLock { $0 }
        XCTAssertTrue(materialized.isEmpty, "Denied plists must never be opened or materialized: \(materialized)")
    }

    func testP2_1Rule2TwoStageZeroUnexpectedMaterialization() async throws {
        let userAgents = try makeUserAgentsDir()

        let envCanary = "CANARY_ENV_SECRET_44d9"
        let canaryUnscheduledArg1 = "--secret=CANARY_UNSCHEDULED_ARG1_44d9"
        let canaryNonInterpreterArg1 = "--api-key=CANARY_NON_INTERPRETER_ARG1_44d9"
        let canaryArg2Secret = "--token=CANARY_ARG2_SECRET_44d9"

        let customBinary = tempRoot.appendingPathComponent("bin/custom-daemon")
        try makeExecutable(at: customBinary)

        // 1. Unscheduled interpreter plist (no StartInterval / StartCalendarInterval / RunAtLoad=false):
        //    Stage 1 skips it and MUST NOT enter Stage 2, so non-path argv[1] is never materialized.
        let unscheduledPlist = userAgents.appendingPathComponent("com.example.unscheduled-canary.plist")
        try writePlist(
            [
                "Label": "com.example.unscheduled-canary",
                "ProgramArguments": ["/bin/sh", canaryUnscheduledArg1, canaryArg2Secret],
                "RunAtLoad": false,
                "EnvironmentVariables": ["API_SECRET": envCanary]
            ],
            to: unscheduledPlist
        )

        // 2. Scheduled non-interpreter plist (not one of the 8 fixed interpreters):
        //    MUST NOT enter Stage 2, so non-path argv[1] and argv[2] are never materialized.
        let nonInterpreterPlist = userAgents.appendingPathComponent("com.example.non-interpreter-canary.plist")
        try writePlist(
            [
                "Label": "com.example.non-interpreter-canary",
                "ProgramArguments": [customBinary.path, canaryNonInterpreterArg1, canaryArg2Secret],
                "StartInterval": 120,
                "EnvironmentVariables": ["API_SECRET": envCanary]
            ],
            to: nonInterpreterPlist
        )

        // 3. Scheduled interpreter plist (`/bin/sh`) with `-c` flag in argv[1] and secret in argv[2] & env:
        //    Stage 2 reads at most argv[0..1]; argv[2] and env secret MUST NEVER materialize.
        let interpreterPlist = userAgents.appendingPathComponent("com.example.interpreter-canary.plist")
        try writePlist(
            [
                "Label": "com.example.interpreter-canary",
                "ProgramArguments": ["/bin/sh", "-c", canaryArg2Secret],
                "StartInterval": 120,
                "EnvironmentVariables": ["API_SECRET": envCanary]
            ],
            to: interpreterPlist
        )

        let entries: [LaunchAgentAuditEntry] = [unscheduledPlist, nonInterpreterPlist, interpreterPlist].map { url in
            LaunchAgentAuditEntry(
                label: url.deletingPathExtension().lastPathComponent,
                plistPath: url.path,
                scope: .userAgent,
                status: .healthy,
                programPath: "/bin/sh",
                programExists: true,
                runAtLoad: true,
                keepAlive: false,
                detail: "canary"
            )
        }

        let captured = OSAllocatedUnfairLock<[String]>(initialState: [])
        #if DEBUG
        LaunchdPlistAllowlistReader.materializationObserver = { text in
            guard Self.observingAudit else { return }
            captured.withLock { $0.append(text) }
        }
        defer { LaunchdPlistAllowlistReader.materializationObserver = nil }
        #endif

        let auditor = LaunchAgentDeepAuditor(
            homeDirectory: tempRoot,
            userLaunchAgentsDirectory: userAgents,
            serviceRowsProvider: { [] }
        )
        let report = await Self.$observingAudit.withValue(true) {
            await auditor.audit(entries: entries, supervisors: nil, modelLedger: nil)
        }
        XCTAssertTrue(report.findings.filter { $0.kind == .danglingScheduledJob }.isEmpty)

        #if DEBUG
        let materialized = captured.withLock { $0 }
        XCTAssertFalse(materialized.isEmpty, "Allowlisted fields must be observed")
        for text in materialized {
            XCTAssertFalse(text.contains(envCanary), "Leaked env secret: \(text)")
            XCTAssertFalse(text.contains(canaryUnscheduledArg1), "Unscheduled plist entered stage 2: \(text)")
            XCTAssertFalse(text.contains(canaryNonInterpreterArg1), "Non-interpreter entered stage 2: \(text)")
            XCTAssertFalse(text.contains(canaryArg2Secret), "Leaked argv[2] secret: \(text)")
        }
        #endif
    }

    func testP2_1Rule4DuplicatePathAndDuplicateEntryIDExclusiveBytesDeduplication() async throws {
        let userAgents = try makeUserAgentsDir()
        let modelDir = tempRoot.appendingPathComponent("models/shared-qwen", isDirectory: true)
        try FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)

        // Single supervisor referencing the SAME model directory multiple times via ProgramArguments & WorkingDirectory
        let multiPathPlist = userAgents.appendingPathComponent("com.example.mlx-multipath.plist")
        try writePlist(
            [
                "Label": "com.example.mlx-multipath",
                "ProgramArguments": [
                    "/usr/bin/python3",
                    "-m",
                    "mlx_lm.server",
                    "--model=\(modelDir.path)/weights.safetensors",
                    "--tokenizer=\(modelDir.path)/tokenizer.json",
                    modelDir.path
                ],
                "WorkingDirectory": modelDir.path
            ],
            to: multiPathPlist
        )

        // Second supervisor referencing the same model directory
        let secondSupervisorPlist = userAgents.appendingPathComponent("com.example.mlx-second.plist")
        try writePlist(
            [
                "Label": "com.example.mlx-second",
                "ProgramArguments": ["/opt/bin/omlx", "--model", modelDir.path]
            ],
            to: secondSupervisorPlist
        )

        let supervisors = LocalModelSupervisorInventory(
            supervisors: [
                LocalModelSupervisorSnapshot(
                    label: "com.example.mlx-multipath",
                    domain: "gui/501",
                    kind: .userLaunchAgent,
                    sourcePath: multiPathPlist.path,
                    programName: "python3",
                    keepAlive: false,
                    runAtLoad: false,
                    isLoaded: false,
                    isDisabled: true,
                    processID: nil,
                    isOwnedByCurrentUser: true,
                    platform: .mlxLM,
                    managedProcessID: nil
                ),
                LocalModelSupervisorSnapshot(
                    label: "com.example.mlx-second",
                    domain: "gui/501",
                    kind: .userLaunchAgent,
                    sourcePath: secondSupervisorPlist.path,
                    programName: "omlx",
                    keepAlive: false,
                    runAtLoad: false,
                    isLoaded: false,
                    isDisabled: true,
                    processID: nil,
                    isOwnedByCurrentUser: true,
                    platform: .omlx,
                    managedProcessID: nil
                )
            ],
            commandFailed: false
        )

        // Even if the ledger contains duplicate rows with the same `entry.id`, `exclusiveBytes` must not double-count.
        let duplicateEntry = LocalModelStorageEntry(
            id: "mlx:shared-qwen",
            source: .mlxDirectory,
            format: .safetensors,
            displayName: "Shared Qwen",
            displayLocation: "~/models/shared-qwen",
            locationPath: modelDir.path,
            logicalBytes: 4_000_000_000,
            exclusiveBytes: 3_200_000_000,
            sharedBytes: 800_000_000
        )
        let ledger = LocalModelStorageLedgerSnapshot(
            entries: [duplicateEntry, duplicateEntry],
            totalPhysicalBytes: 4_000_000_000
        )

        let auditor = LaunchAgentDeepAuditor(
            homeDirectory: tempRoot,
            userLaunchAgentsDirectory: userAgents,
            serviceRowsProvider: { [] }
        )
        let report = await auditor.audit(entries: [], supervisors: supervisors, modelLedger: ledger)
        let coldFindings = report.findings.filter { $0.kind == .disabledSupervisorColdWeights }
        XCTAssertEqual(coldFindings.count, 2)

        for finding in coldFindings {
            let link = try XCTUnwrap(finding.coldWeights)
            XCTAssertEqual(link.modelEntryIDs, ["mlx:shared-qwen"])
            XCTAssertEqual(link.exclusiveBytes, 3_200_000_000)
            XCTAssertEqual(finding.evidence, .verified)
        }
        XCTAssertEqual(
            Set(coldFindings.flatMap { $0.coldWeights?.modelEntryIDs ?? [] }),
            Set(["mlx:shared-qwen"])
        )
    }

    func testSymlinkCyclesExcessiveHopsAndRelativeSymlinkTargetsFailClosedAndRespectRootBoundary() throws {
        // 1. Lexical root-boundary clamping in `resolveRelativeSymlinkTarget`.
        XCTAssertEqual(
            LaunchAgentDeepAuditor.resolveRelativeSymlinkTarget("../../../etc/hosts", relativeToSymlinkPath: "/a"),
            "/etc/hosts"
        )
        XCTAssertEqual(
            LaunchAgentDeepAuditor.resolveRelativeSymlinkTarget("..", relativeToSymlinkPath: "/"),
            "/"
        )
        XCTAssertEqual(
            LaunchAgentDeepAuditor.resolveRelativeSymlinkTarget("../bin/tool", relativeToSymlinkPath: "/opt//sub/link"),
            "/opt/bin/tool"
        )
        XCTAssertEqual(
            LaunchAgentDeepAuditor.resolveRelativeSymlinkTarget("", relativeToSymlinkPath: "/opt/link"),
            "/opt"
        )

        // 2. Symlink cycle (`cycleA -> cycleB`, `cycleB -> cycleA`) fails closed (`.uncertain`), never `.missingVerified`.
        let cycleA = tempRoot.appendingPathComponent("cycle-a")
        let cycleB = tempRoot.appendingPathComponent("cycle-b")
        try FileManager.default.createSymbolicLink(at: cycleA, withDestinationURL: cycleB)
        try FileManager.default.createSymbolicLink(at: cycleB, withDestinationURL: cycleA)
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence(cycleA.path),
            .uncertain(.symlinkNotFollowed)
        )
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence(cycleA.appendingPathComponent("nested/bin").path),
            .uncertain(.parentUnreadable)
        )

        // 3. Symlink chain boundary aligned with `maximumSymlinkResolutionHops` (16):
        // exact 16 hops resolves to `.exists`, while 17 hops fails closed as `.uncertain(.symlinkNotFollowed)`.
        let chainDir = tempRoot.appendingPathComponent("long-chain", isDirectory: true)
        try FileManager.default.createDirectory(at: chainDir, withIntermediateDirectories: true)
        let realTarget = chainDir.appendingPathComponent("real-bin")
        try makeExecutable(at: realTarget)
        var prev = realTarget
        for idx in 1...17 {
            let link = chainDir.appendingPathComponent("link-\(idx)")
            try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: prev.lastPathComponent)
            prev = link
        }
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence(chainDir.appendingPathComponent("link-16").path),
            .exists
        )
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence(chainDir.appendingPathComponent("link-17").path),
            .uncertain(.symlinkNotFollowed)
        )

        // 4. Relative symlink targets: valid relative symlink -> `.exists`; dangling relative symlink -> `.uncertain(.symlinkNotFollowed)`.
        let relDir = tempRoot.appendingPathComponent("rel/sub", isDirectory: true)
        try FileManager.default.createDirectory(at: relDir, withIntermediateDirectories: true)
        let relBin = tempRoot.appendingPathComponent("rel/target-bin")
        try makeExecutable(at: relBin)
        let relGoodLink = relDir.appendingPathComponent("good-rel-link")
        try FileManager.default.createSymbolicLink(atPath: relGoodLink.path, withDestinationPath: "../target-bin")
        XCTAssertEqual(LaunchAgentDeepAuditor.checkTargetExistence(relGoodLink.path), .exists)

        let relDanglingLink = relDir.appendingPathComponent("dangling-rel-link")
        try FileManager.default.createSymbolicLink(atPath: relDanglingLink.path, withDestinationPath: "../missing-bin")
        XCTAssertEqual(
            LaunchAgentDeepAuditor.checkTargetExistence(relDanglingLink.path),
            .uncertain(.symlinkNotFollowed)
        )
    }

    private func readViaPipe(byteCount: Int, maximumBytes: Int) throws -> LaunchAgentDeepAuditor.BoundedReadResult {
        var fds: [Int32] = [0, 0]
        XCTAssertEqual(Darwin.pipe(&fds), 0)
        let readFD = fds[0]
        let writeFD = fds[1]
        defer { Darwin.close(readFD) }

        let payload = Data(repeating: 0x61, count: byteCount)
        let writer = DispatchQueue(label: "CleanNest.LaunchAgentDeepAuditTests.PipeWriter")
        writer.async {
            payload.withUnsafeBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return }
                var offset = 0
                while offset < byteCount {
                    let written = Darwin.write(writeFD, base.advanced(by: offset), byteCount - offset)
                    if written <= 0 { break }
                    offset += written
                }
            }
            Darwin.close(writeFD)
        }

        return LaunchAgentDeepAuditor.readBoundedBytes(
            fromFileDescriptor: readFD,
            maximumBytes: maximumBytes
        )
    }
}
