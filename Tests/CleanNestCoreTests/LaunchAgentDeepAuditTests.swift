import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import CleanNestCore

final class LaunchAgentDeepAuditTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-LaunchAgentDeepAuditTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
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

        // Pre-cancelled Task returns `isPartial == true`
        let userAgents = try makeUserAgentsDir()
        let auditor = LaunchAgentDeepAuditor(
            homeDirectory: tempRoot,
            userLaunchAgentsDirectory: userAgents,
            serviceRowsProvider: { [] }
        )

        let task = Task<LaunchAgentDeepAuditReport, Never> {
            await auditor.audit(entries: [], supervisors: nil, modelLedger: nil)
        }
        task.cancel()
        let cancelledReport = await task.value
        XCTAssertTrue(cancelledReport.isPartial || cancelledReport.findings.isEmpty)

        // Deterministic pre-cancelled check inside an already-cancelled task
        let deterministicCancelled = await withTaskGroup(of: LaunchAgentDeepAuditReport.self) { group in
            group.cancelAll()
            group.addTask {
                await auditor.audit(entries: [], supervisors: nil, modelLedger: nil)
            }
            return await group.next()!
        }
        XCTAssertTrue(deterministicCancelled.isPartial)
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
