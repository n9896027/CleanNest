import Foundation
import XCTest
@testable import CleanNestCore

final class MacDevDoctorTests: XCTestCase {
    // MARK: - Synthetic Mach-O Header Builders

    private func makeThinMachO64(cpuType: UInt32, bigEndian: Bool = false) -> Data {
        var data = Data()
        if bigEndian {
            appendBE(&data, MachOHeaderInspector.mhMagic64)
            appendBE(&data, cpuType)
        } else {
            appendLE(&data, MachOHeaderInspector.mhMagic64)
            appendLE(&data, cpuType)
        }
        // Pad to 32 bytes (size of mach_header_64)
        data.append(Data(repeating: 0, count: 24))
        return data
    }

    private func makeFatMachO(
        cpuTypes: [UInt32],
        is64Bit: Bool = false,
        bigEndian: Bool = true
    ) -> Data {
        var data = Data()
        let magic: UInt32
        if is64Bit {
            magic = bigEndian ? MachOHeaderInspector.fatMagic64 : MachOHeaderInspector.fatCigam64
        } else {
            magic = bigEndian ? MachOHeaderInspector.fatMagic : MachOHeaderInspector.fatCigam
        }
        appendBE(&data, magic)
        if bigEndian {
            appendBE(&data, UInt32(cpuTypes.count))
        } else {
            appendLE(&data, UInt32(cpuTypes.count))
        }
        let trailingBytes = is64Bit ? 28 : 16
        for cpuType in cpuTypes {
            if bigEndian {
                appendBE(&data, cpuType)
            } else {
                appendLE(&data, cpuType)
            }
            data.append(Data(repeating: 0, count: trailingBytes))
        }
        return data
    }

    private func appendLE(_ data: inout Data, _ value: UInt32) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private func appendBE(_ data: inout Data, _ value: UInt32) {
        var be = value.bigEndian
        withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
    }

    private func makeTemporaryDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-MacDevDoctorTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func writePlist(_ dictionary: [String: Any], to url: URL) throws {
        let data = try PropertyListSerialization.data(
            fromPropertyList: dictionary,
            format: .xml,
            options: 0
        )
        try data.write(to: url, options: .atomic)
    }

    private func createExecutableFile(at url: URL, contents: Data) throws {
        try contents.write(to: url, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: Int16(0o755))],
            ofItemAtPath: url.path
        )
    }

    private func createAppBundle(
        named appName: String,
        bundleID: String,
        executableName: String,
        binaryHeader: Data,
        in directory: URL
    ) throws -> URL {
        let appURL = directory.appendingPathComponent("\(appName).app", isDirectory: true)
        let macOSDir = appURL.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macOSDir, withIntermediateDirectories: true)
        try writePlist(
            [
                "CFBundleName": appName,
                "CFBundleIdentifier": bundleID,
                "CFBundleExecutable": executableName
            ],
            to: appURL.appendingPathComponent("Contents/Info.plist", isDirectory: false)
        )
        try createExecutableFile(
            at: macOSDir.appendingPathComponent(executableName, isDirectory: false),
            contents: binaryHeader
        )
        return appURL
    }

    // MARK: - Mach-O Header Tests

    func testMachOInspectsThinARM64LittleEndianAndByteSwappedHeaders() {
        let arm64LE = makeThinMachO64(cpuType: MachOHeaderInspector.cpuTypeARM64, bigEndian: false)
        let arm64BE = makeThinMachO64(cpuType: MachOHeaderInspector.cpuTypeARM64, bigEndian: true)

        XCTAssertEqual(MachOHeaderInspector.inspect(data: arm64LE), .appleSiliconNative)
        XCTAssertEqual(MachOHeaderInspector.inspect(data: arm64BE), .appleSiliconNative)
    }

    func testMachOInspectsThinX86_64LittleEndianAndByteSwappedHeaders() {
        let x86LE = makeThinMachO64(cpuType: MachOHeaderInspector.cpuTypeX86_64, bigEndian: false)
        let x86BE = makeThinMachO64(cpuType: MachOHeaderInspector.cpuTypeX86_64, bigEndian: true)

        XCTAssertEqual(MachOHeaderInspector.inspect(data: x86LE), .intelOnly)
        XCTAssertEqual(MachOHeaderInspector.inspect(data: x86BE), .intelOnly)
    }

    func testMachOInspectsUniversal2Fat32AndFat64AndSwappedFatHeaders() {
        let fat32Universal = makeFatMachO(
            cpuTypes: [MachOHeaderInspector.cpuTypeX86_64, MachOHeaderInspector.cpuTypeARM64],
            is64Bit: false,
            bigEndian: true
        )
        let fat32Swapped = makeFatMachO(
            cpuTypes: [MachOHeaderInspector.cpuTypeX86_64, MachOHeaderInspector.cpuTypeARM64],
            is64Bit: false,
            bigEndian: false
        )
        let fat64Universal = makeFatMachO(
            cpuTypes: [MachOHeaderInspector.cpuTypeARM64, MachOHeaderInspector.cpuTypeX86_64],
            is64Bit: true,
            bigEndian: true
        )
        let fat64ArmOnly = makeFatMachO(
            cpuTypes: [MachOHeaderInspector.cpuTypeARM64],
            is64Bit: true,
            bigEndian: false
        )
        let fat32IntelOnly = makeFatMachO(
            cpuTypes: [MachOHeaderInspector.cpuTypeX86_64],
            is64Bit: false,
            bigEndian: true
        )

        XCTAssertEqual(MachOHeaderInspector.inspect(data: fat32Universal), .universal2)
        XCTAssertEqual(MachOHeaderInspector.inspect(data: fat32Swapped), .universal2)
        XCTAssertEqual(MachOHeaderInspector.inspect(data: fat64Universal), .universal2)
        XCTAssertEqual(MachOHeaderInspector.inspect(data: fat64ArmOnly), .appleSiliconNative)
        XCTAssertEqual(MachOHeaderInspector.inspect(data: fat32IntelOnly), .intelOnly)
    }

    func testMachOInspectsScriptsJavaClassFilesEmptyAndUnreadablePaths() throws {
        let script = Data("#!/bin/zsh\necho hello\n".utf8)
        XCTAssertEqual(MachOHeaderInspector.inspect(data: script), .nonMachOOrScript)
        XCTAssertEqual(MachOHeaderInspector.inspect(data: Data()), .nonMachOOrScript)
        XCTAssertEqual(MachOHeaderInspector.inspect(data: Data([0xCF, 0xFA, 0xED])), .nonMachOOrScript)

        // Java 17 .class file shares 0xCAFEBABE magic (minor=0, major=61)
        var javaClass = Data()
        appendBE(&javaClass, 0xcafe_babe)
        appendBE(&javaClass, 61)
        javaClass.append(Data(repeating: 0x0A, count: 64))
        XCTAssertEqual(MachOHeaderInspector.inspect(data: javaClass), .nonMachOOrScript)

        let tempDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        XCTAssertEqual(
            MachOHeaderInspector.inspect(fileAt: tempDir.appendingPathComponent("does-not-exist")),
            .unreadable
        )
        XCTAssertEqual(
            MachOHeaderInspector.inspect(fileAt: tempDir),
            .nonMachOOrScript
        )
    }

    func testMachOInspectsRealSystemBinaryWithoutSpawningSubprocess() {
        let result = MachOHeaderInspector.inspect(fileAt: URL(fileURLWithPath: "/bin/ls"))
        XCTAssertTrue(
            result == .universal2 || result == .appleSiliconNative || result == .intelOnly,
            "Expected /bin/ls to parse as a Mach-O binary, got \(result)"
        )
    }

    func testScanApplicationsAndCLIBinariesRespectsLimitAndFollowsCellarSymlinks() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let appsDir = root.appendingPathComponent("Applications", isDirectory: true)
        let cellarDir = root.appendingPathComponent("Cellar", isDirectory: true)
        let binDir = root.appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cellarDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)

        _ = try createAppBundle(
            named: "NativeApp",
            bundleID: "com.example.native",
            executableName: "NativeApp",
            binaryHeader: makeThinMachO64(cpuType: MachOHeaderInspector.cpuTypeARM64),
            in: appsDir
        )
        _ = try createAppBundle(
            named: "UniversalApp",
            bundleID: "com.example.universal",
            executableName: "UniversalApp",
            binaryHeader: makeFatMachO(cpuTypes: [
                MachOHeaderInspector.cpuTypeX86_64,
                MachOHeaderInspector.cpuTypeARM64
            ]),
            in: appsDir
        )
        _ = try createAppBundle(
            named: "LegacyIntelApp",
            bundleID: "com.example.intel",
            executableName: "LegacyIntelApp",
            binaryHeader: makeThinMachO64(cpuType: MachOHeaderInspector.cpuTypeX86_64),
            in: appsDir
        )

        let apps = MachOHeaderInspector.scanApplications(in: [appsDir])
        XCTAssertEqual(apps.count, 3)
        XCTAssertEqual(apps.first { $0.name == "NativeApp" }?.architecture, .appleSiliconNative)
        XCTAssertEqual(apps.first { $0.name == "UniversalApp" }?.architecture, .universal2)
        XCTAssertEqual(apps.first { $0.name == "LegacyIntelApp" }?.architecture, .intelOnly)

        // Symlinked Homebrew-style ARM64 binary + Intel binary + extra binary for truncation check
        let realTool = cellarDir.appendingPathComponent("armtool")
        try createExecutableFile(
            at: realTool,
            contents: makeThinMachO64(cpuType: MachOHeaderInspector.cpuTypeARM64)
        )
        try FileManager.default.createSymbolicLink(
            at: binDir.appendingPathComponent("a-armtool"),
            withDestinationURL: realTool
        )
        try createExecutableFile(
            at: binDir.appendingPathComponent("b-inteltool"),
            contents: makeThinMachO64(cpuType: MachOHeaderInspector.cpuTypeX86_64)
        )
        try createExecutableFile(
            at: binDir.appendingPathComponent("c-script"),
            contents: Data("#!/bin/sh\necho ok\n".utf8)
        )

        let fullScan = MachOHeaderInspector.scanCLIBinaries(in: [binDir], limit: 10)
        XCTAssertFalse(fullScan.truncated)
        XCTAssertEqual(fullScan.findings.count, 3)
        XCTAssertEqual(fullScan.findings[0].architecture, .appleSiliconNative)
        XCTAssertEqual(fullScan.findings[1].architecture, .intelOnly)
        XCTAssertEqual(fullScan.findings[2].architecture, .nonMachOOrScript)

        let cappedScan = MachOHeaderInspector.scanCLIBinaries(in: [binDir], limit: 2)
        XCTAssertTrue(cappedScan.truncated)
        XCTAssertEqual(cappedScan.findings.count, 2)
    }

    // MARK: - LaunchAgents Audit Tests

    func testLaunchAgentAuditClassifiesHealthyOrphanedInvalidAndSkipsSymlinksReadOnly() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let userAgents = root.appendingPathComponent("UserLaunchAgents", isDirectory: true)
        let systemAgents = root.appendingPathComponent("SystemLaunchAgents", isDirectory: true)
        let binDir = root.appendingPathComponent("bin", isDirectory: true)
        let appsDir = root.appendingPathComponent("Applications", isDirectory: true)
        try FileManager.default.createDirectory(at: userAgents, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: systemAgents, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)

        let healthyExe = binDir.appendingPathComponent("healthy-agent")
        try createExecutableFile(at: healthyExe, contents: Data("#!/bin/sh\n".utf8))

        // 1. Healthy user plist with dictionary KeepAlive
        let healthyPlist = userAgents.appendingPathComponent("com.example.healthy.plist")
        try writePlist(
            [
                "Label": "com.example.healthy",
                "ProgramArguments": [healthyExe.path, "--daemon"],
                "RunAtLoad": true,
                "KeepAlive": ["SuccessfulExit": false]
            ],
            to: healthyPlist
        )

        // 2. Orphaned user plist pointing to uninstalled app
        let orphanPlist = userAgents.appendingPathComponent("com.example.orphan.plist")
        try writePlist(
            [
                "Label": "com.example.orphan",
                "Program": root.appendingPathComponent("Applications/DeletedApp.app/Contents/MacOS/DeletedApp").path,
                "RunAtLoad": true
            ],
            to: orphanPlist
        )

        // 3. Broken plist whose owning .app STILL exists on disk (must fail-closed!)
        let stillInstalledApp = appsDir.appendingPathComponent("StillHere.app", isDirectory: true)
        try FileManager.default.createDirectory(at: stillInstalledApp, withIntermediateDirectories: true)
        let appStillPresentPlist = userAgents.appendingPathComponent("com.example.partial.plist")
        try writePlist(
            [
                "Label": "com.example.partial",
                "Program": stillInstalledApp.appendingPathComponent("Contents/MacOS/MissingHelper").path
            ],
            to: appStillPresentPlist
        )

        // 4. Corrupt plist
        let corruptPlist = userAgents.appendingPathComponent("com.example.corrupt.plist")
        try Data("<<not valid xml>>".utf8).write(to: corruptPlist)

        // 5. Oversized plist (> 512 KB cap)
        let oversizedPlist = userAgents.appendingPathComponent("com.example.oversized.plist")
        try Data(repeating: 0x41, count: Int(MacDevDoctorScanner.maximumLaunchAgentPlistBytes) + 128)
            .write(to: oversizedPlist)

        // 6. Symlinked plist (must be skipped!)
        let externalPlist = root.appendingPathComponent("external.plist")
        try writePlist(["Label": "com.example.symlink", "Program": "/nonexistent/bin"], to: externalPlist)
        try FileManager.default.createSymbolicLink(
            at: userAgents.appendingPathComponent("com.example.symlink.plist"),
            withDestinationURL: externalPlist
        )

        // 7. System orphaned plist (MUST remain read-only, canSafelyMoveToTrash == false!)
        let systemOrphanPlist = systemAgents.appendingPathComponent("com.vendor.systemorphan.plist")
        try writePlist(
            [
                "Label": "com.vendor.systemorphan",
                "Program": "/Applications/RemovedVendor.app/Contents/MacOS/Daemon"
            ],
            to: systemOrphanPlist
        )

        let scanner = MacDevDoctorScanner(
            configuration: .init(
                homeDirectory: root,
                applicationDirectories: [appsDir],
                cliBinaryDirectories: [],
                userLaunchAgentsDirectory: userAgents,
                systemLaunchAgentsDirectory: systemAgents,
                brokenSymlinkDirectories: [],
                pathEnvironment: "",
                hostIsAppleSilicon: true,
                inspectCodeSigning: false
            )
        )

        let entries = scanner.auditLaunchAgents()

        // Symlink must be skipped; remaining 6 regular plists are audited.
        XCTAssertEqual(entries.count, 6)
        XCTAssertNil(entries.first { $0.label == "com.example.symlink" })

        let healthy = try XCTUnwrap(entries.first { $0.label == "com.example.healthy" })
        XCTAssertEqual(healthy.scope, .userAgent)
        XCTAssertEqual(healthy.status, .healthy)
        XCTAssertTrue(healthy.programExists)
        XCTAssertTrue(healthy.runAtLoad)
        XCTAssertTrue(healthy.keepAlive)
        XCTAssertFalse(healthy.canSafelyMoveToTrash)

        let orphan = try XCTUnwrap(entries.first { $0.label == "com.example.orphan" })
        XCTAssertEqual(orphan.scope, .userAgent)
        XCTAssertEqual(orphan.status, .orphanedBrokenPlist)
        XCTAssertFalse(orphan.programExists)
        XCTAssertTrue(orphan.canSafelyMoveToTrash)
        XCTAssertNotNil(orphan.fileIdentity)

        let partial = try XCTUnwrap(entries.first { $0.label == "com.example.partial" })
        XCTAssertEqual(partial.status, .invalidPlist)
        XCTAssertFalse(partial.canSafelyMoveToTrash)

        let corrupt = try XCTUnwrap(entries.first { $0.label == "com.example.corrupt" })
        XCTAssertEqual(corrupt.status, .invalidPlist)
        XCTAssertFalse(corrupt.canSafelyMoveToTrash)

        let oversized = try XCTUnwrap(entries.first { $0.label == "com.example.oversized" })
        XCTAssertEqual(oversized.status, .invalidPlist)
        XCTAssertFalse(oversized.canSafelyMoveToTrash)

        let systemOrphan = try XCTUnwrap(entries.first { $0.label == "com.vendor.systemorphan" })
        XCTAssertEqual(systemOrphan.scope, .systemAgent)
        XCTAssertEqual(systemOrphan.status, .orphanedBrokenPlist)
        XCTAssertFalse(systemOrphan.canSafelyMoveToTrash)

        // Verify strictly read-only: every plist file still exists untouched on disk
        XCTAssertTrue(FileManager.default.fileExists(atPath: orphanPlist.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: systemOrphanPlist.path))
    }

    func testLaunchAgentAuditEntryEnforcesTrashInvariantEvenOnTamperedJSON() throws {
        let tamperedJSON = """
        {
          "id": "/Library/LaunchAgents/com.test.sys.plist",
          "label": "com.test.sys",
          "plistPath": "/Library/LaunchAgents/com.test.sys.plist",
          "scope": "systemAgent",
          "status": "orphanedBrokenPlist",
          "programPath": "/Applications/Gone.app/Contents/MacOS/Gone",
          "programExists": false,
          "runAtLoad": true,
          "keepAlive": false,
          "canSafelyMoveToTrash": true,
          "detail": "system agent"
        }
        """
        let decoded = try JSONDecoder().decode(
            LaunchAgentAuditEntry.self,
            from: Data(tamperedJSON.utf8)
        )
        XCTAssertEqual(decoded.scope, .systemAgent)
        XCTAssertEqual(decoded.status, .orphanedBrokenPlist)
        XCTAssertFalse(decoded.canSafelyMoveToTrash)
    }

    // MARK: - PATH Ordering, Command Shadowing & Broken Symlinks Tests

    func testAppleSiliconPathOrderConflictDetection() {
        let conflicted = MacDevDoctorScanner.normalizedPathEntries(
            from: "/usr/local/bin:/opt/homebrew/bin:/usr/bin"
        )
        XCTAssertTrue(
            MacDevDoctorScanner.detectAppleSiliconPathOrderConflict(
                pathEntries: conflicted,
                hostIsAppleSilicon: true
            )
        )
        XCTAssertFalse(
            MacDevDoctorScanner.detectAppleSiliconPathOrderConflict(
                pathEntries: conflicted,
                hostIsAppleSilicon: false
            )
        )

        let healthy = MacDevDoctorScanner.normalizedPathEntries(
            from: "/opt/homebrew/bin:/usr/local/bin:/usr/bin"
        )
        XCTAssertFalse(
            MacDevDoctorScanner.detectAppleSiliconPathOrderConflict(
                pathEntries: healthy,
                hostIsAppleSilicon: true
            )
        )
    }

    func testCommandShadowingDetectsDistinctBinariesAndDeduplicatesIdenticalTargets() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let firstDir = root.appendingPathComponent("first-bin", isDirectory: true)
        let secondDir = root.appendingPathComponent("second-bin", isDirectory: true)
        try FileManager.default.createDirectory(at: firstDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: secondDir, withIntermediateDirectories: true)

        // Intel node shadowing ARM64 node -> true suspicious shadow!
        let intelNode = firstDir.appendingPathComponent("node")
        let armNode = secondDir.appendingPathComponent("node")
        try createExecutableFile(
            at: intelNode,
            contents: makeThinMachO64(cpuType: MachOHeaderInspector.cpuTypeX86_64)
        )
        try createExecutableFile(
            at: armNode,
            contents: makeThinMachO64(cpuType: MachOHeaderInspector.cpuTypeARM64)
        )

        // Two PATH entries pointing to the EXACT SAME git binary via symlink -> NOT a shadow!
        let realGit = firstDir.appendingPathComponent("git")
        try createExecutableFile(at: realGit, contents: Data("#!/bin/sh\n".utf8))
        try FileManager.default.createSymbolicLink(
            at: secondDir.appendingPathComponent("git"),
            withDestinationURL: realGit
        )

        // Single python3 -> NOT a shadow!
        try createExecutableFile(
            at: secondDir.appendingPathComponent("python3"),
            contents: Data("#!/bin/sh\n".utf8)
        )

        let shadows = MacDevDoctorScanner.findCommandShadows(
            commands: ["node", "git", "python3", "cargo"],
            pathEnvironment: "\(firstDir.path):\(secondDir.path)",
            homeDirectory: root,
            hostIsAppleSilicon: true
        )

        XCTAssertEqual(shadows.count, 1)
        let nodeShadow = try XCTUnwrap(shadows.first)
        XCTAssertEqual(nodeShadow.command, "node")
        XCTAssertEqual(nodeShadow.activePath, intelNode.path)
        XCTAssertEqual(nodeShadow.shadowedPaths, [armNode.path])
        XCTAssertTrue(nodeShadow.isSuspiciousOrder)
    }

    func testBrokenSymlinkScannerDetectsDanglingAndCircularLinksReadOnly() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let binDir = root.appendingPathComponent("homebrew-bin", isDirectory: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)

        let liveTarget = root.appendingPathComponent("live-binary")
        try createExecutableFile(at: liveTarget, contents: Data("#!/bin/sh\n".utf8))

        // Valid symlink (must NOT be flagged)
        try FileManager.default.createSymbolicLink(
            at: binDir.appendingPathComponent("good-link"),
            withDestinationURL: liveTarget
        )
        // Regular file (must NOT be flagged)
        try createExecutableFile(
            at: binDir.appendingPathComponent("regular-file"),
            contents: Data("#!/bin/sh\n".utf8)
        )
        // Dangling symlink
        let dangling = binDir.appendingPathComponent("dead-tool")
        try FileManager.default.createSymbolicLink(
            atPath: dangling.path,
            withDestinationPath: "../Cellar/dead-tool/1.0/bin/dead-tool"
        )
        // Self-referencing symlink loop
        let loopLink = binDir.appendingPathComponent("loop-tool")
        try FileManager.default.createSymbolicLink(
            atPath: loopLink.path,
            withDestinationPath: loopLink.path
        )

        let broken = MacDevDoctorScanner.findBrokenSymlinks(in: [binDir])
        XCTAssertEqual(broken.count, 2)

        let deadFinding = try XCTUnwrap(broken.first { $0.symlinkPath == dangling.path })
        XCTAssertEqual(deadFinding.targetPath, "../Cellar/dead-tool/1.0/bin/dead-tool")

        let loopFinding = try XCTUnwrap(broken.first { $0.symlinkPath == loopLink.path })
        XCTAssertTrue(loopFinding.reason.contains("循环"))

        // Read-only verification: links must remain intact
        var info = stat()
        XCTAssertEqual(dangling.path.withCString { lstat($0, &info) }, 0)
        XCTAssertEqual(info.st_mode & S_IFMT, S_IFLNK)
    }

    // MARK: - Full Scanner Integration & Codable Round-Trip

    func testFullMacDevDoctorScanProducesDeterministicScoreRecommendationsAndJSON() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let appsDir = root.appendingPathComponent("Applications", isDirectory: true)
        let userAgents = root.appendingPathComponent("UserLaunchAgents", isDirectory: true)
        let systemAgents = root.appendingPathComponent("SystemLaunchAgents", isDirectory: true)
        let localBin = root.appendingPathComponent(".local/bin", isDirectory: true)
        let cltDir = root.appendingPathComponent("CommandLineTools", isDirectory: true)
        for dir in [appsDir, userAgents, systemAgents, localBin, cltDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        try writePlist(
            [
                "Label": "com.example.staleuser",
                "Program": "/Applications/Uninstalled.app/Contents/MacOS/Uninstalled"
            ],
            to: userAgents.appendingPathComponent("com.example.staleuser.plist")
        )
        try FileManager.default.createSymbolicLink(
            atPath: localBin.appendingPathComponent("broken-cli").path,
            withDestinationPath: "/nonexistent/cli"
        )

        let mockHardware = HardwareLongevitySnapshot(
            capturedAt: Date(timeIntervalSince1970: 1_750_000_000),
            battery: HardwareLongevityProbe.parseBatteryProperties([
                "BatteryInstalled": true,
                "CycleCount": 120,
                "DesignCapacity": 6_000,
                "AppleRawMaxCapacity": 5_400
            ]),
            storage: StorageLongevitySnapshot(
                status: .verified,
                mediaName: "APPLE SSD AP1024Z",
                percentageUsed: nil,
                dataReadBytes: 1_000_000,
                dataWrittenBytes: 500_000,
                sourceDetail: "Mock"
            )
        )

        let scanner = MacDevDoctorScanner(
            configuration: .init(
                homeDirectory: root,
                applicationDirectories: [appsDir],
                cliBinaryDirectories: [localBin],
                userLaunchAgentsDirectory: userAgents,
                systemLaunchAgentsDirectory: systemAgents,
                brokenSymlinkDirectories: [localBin],
                pathEnvironment: "/usr/local/bin:/opt/homebrew/bin:/usr/bin",
                auditedCommands: [],
                hostIsAppleSilicon: true,
                inspectCodeSigning: false
            ),
            hardwareLongevityProvider: { mockHardware },
            rosettaProcessProvider: {
                [RosettaProcessFinding(pid: 4242, name: "legacy-helper", executablePath: "/tmp/legacy-helper")]
            },
            xcodeSelectExecutor: { (0, cltDir.path + "\n") }
        )

        let report = await scanner.scan()
        XCTAssertTrue(report.toolchainHealth.isXcodeCLTInstalled)
        XCTAssertEqual(report.toolchainHealth.xcodeCLTPath, cltDir.path)
        XCTAssertTrue(report.toolchainHealth.hasAppleSiliconPathOrderConflict)
        XCTAssertEqual(report.toolchainHealth.brokenSymlinks.count, 1)
        XCTAssertEqual(report.orphanedUserLaunchAgents.count, 1)
        XCTAssertEqual(report.architectureAudit.runningRosettaProcesses.count, 1)
        // Expected score: 100 - 10 (PATH order) - 2 (1 broken symlink) - 3 (1 orphaned agent) - 2 (1 Rosetta proc) = 83
        XCTAssertEqual(report.healthScore, 83)
        XCTAssertFalse(report.recommendations.isEmpty)

        let encoded = try JSONEncoder().encode(report)
        let decoded = try JSONDecoder().decode(MacDevDoctorReport.self, from: encoded)
        XCTAssertEqual(decoded, report)
    }

    func testRecommendationsContainNoLiteralMarkdownBackticks() {
        let hardware = HardwareLongevitySnapshot(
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
        let architecture = ArchitectureAuditSummary(
            hostIsAppleSilicon: true,
            scannedApplicationCount: 14,
            scannedCLIBinaryCount: 10,
            appleSiliconNativeCount: 10,
            universal2Count: 4,
            intelOnlyApps: [],
            intelOnlyCLIBinaries: [],
            runningRosettaProcesses: [],
            cliBinaryScanTruncated: false
        )
        let toolchain = ToolchainHealthCheck(
            hostIsAppleSilicon: true,
            isXcodeCLTInstalled: false,
            xcodeCLTPath: nil,
            pathEntries: ["/usr/local/bin", "/opt/homebrew/bin", "/usr/bin"],
            hasAppleSiliconPathOrderConflict: true,
            pathOrderDetail: nil,
            commandShadows: [],
            brokenSymlinks: [
                BrokenSymlinkFinding(
                    directory: "/Users/example/.local/bin",
                    symlinkPath: "/Users/example/.local/bin/dead",
                    targetPath: "/missing/tool",
                    reason: "target missing"
                )
            ]
        )

        let recommendations = MacDevDoctorScanner.buildRecommendations(
            hardware: hardware,
            architecture: architecture,
            launchAgents: [],
            toolchain: toolchain
        )

        XCTAssertGreaterThanOrEqual(recommendations.count, 3)
        XCTAssertTrue(recommendations.contains { $0.contains("xcode-select --install") })
        XCTAssertTrue(recommendations.contains { $0.contains("/opt/homebrew/bin") && $0.contains("/usr/local/bin") })
        XCTAssertTrue(recommendations.contains { $0.contains("brew cleanup") })
        for item in recommendations {
            XCTAssertFalse(item.contains("`"), "Unexpected literal Markdown backtick in recommendation: \(item)")
        }
    }

    func testBrokenSymlinkTrashAndLedgerRestoreFailClosedAndPreserveSymlinkWithoutFollowingTarget() async throws {
        let sandbox = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestBrokenSymlinkTrash-\(UUID().uuidString)", isDirectory: true)
        let localBin = sandbox.appendingPathComponent(".local/bin", isDirectory: true)
        let disallowedDir = sandbox.appendingPathComponent("DisallowedBin", isDirectory: true)
        let trashDir = sandbox.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: localBin, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: disallowedDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sandbox) }

        let brokenLink = localBin.appendingPathComponent("stale-cli")
        try FileManager.default.createSymbolicLink(
            atPath: brokenLink.path,
            withDestinationPath: sandbox.appendingPathComponent("removed-target").path
        )

        let disallowedLink = disallowedDir.appendingPathComponent("disallowed-cli")
        try FileManager.default.createSymbolicLink(
            atPath: disallowedLink.path,
            withDestinationPath: sandbox.appendingPathComponent("removed-target-2").path
        )

        let findings = MacDevDoctorScanner.findBrokenSymlinks(
            in: [localBin, disallowedDir],
            homeDirectory: sandbox
        )
        let allowedFinding = try XCTUnwrap(findings.first { $0.symlinkPath == brokenLink.path })
        let disallowedFinding = try XCTUnwrap(findings.first { $0.symlinkPath == disallowedLink.path })
        XCTAssertTrue(allowedFinding.canSafelyMoveToTrash)
        XCTAssertNotNil(allowedFinding.symlinkIdentity)
        XCTAssertFalse(disallowedFinding.canSafelyMoveToTrash)

        let policy = SafePathPolicy(homeDirectory: sandbox)
        let service = TrashService(
            policy: policy,
            applicationRecycler: { _ in nil },
            dependencyRecycler: { _ in nil },
            cleanupRecycler: { source in
                let dest = trashDir.appendingPathComponent(source.lastPathComponent)
                try FileManager.default.moveItem(at: source, to: dest)
                return dest
            }
        )

        // 1. Disallowed directory is refused fail-closed.
        let refusedDisallowed = await service.trashBrokenSymlink(disallowedFinding)
        XCTAssertFalse(refusedDisallowed.succeeded)

        // 2. If target reappears (link is no longer broken), trash refuses fail-closed.
        let reappearingTarget = sandbox.appendingPathComponent("reappearing-target")
        let reappearingLink = localBin.appendingPathComponent("reappearing-cli")
        try FileManager.default.createSymbolicLink(
            atPath: reappearingLink.path,
            withDestinationPath: reappearingTarget.path
        )
        let reappearingFinding = try XCTUnwrap(
            MacDevDoctorScanner.findBrokenSymlinks(in: [localBin], homeDirectory: sandbox)
                .first { $0.symlinkPath == reappearingLink.path }
        )
        try Data("back".utf8).write(to: reappearingTarget)
        let refusedHealed = await service.trashBrokenSymlink(reappearingFinding)
        XCTAssertFalse(refusedHealed.succeeded)

        // 3. Valid broken symlink in ~/.local/bin moves to Trash and restores cleanly via CleanupRestoreService.
        let candidate = CleanupCandidate(
            id: "broken-symlink:\(brokenLink.path)",
            name: brokenLink.lastPathComponent,
            url: brokenLink,
            kind: .leftover,
            allocatedBytes: 0,
            modifiedAt: nil,
            isRecommended: false,
            detail: allowedFinding.reason
        )
        let execution = CleanupExecutionRecord(
            candidates: [candidate],
            freeBytesBefore: 1_000
        )
        let trashOutcome = await service.trashBrokenSymlink(allowedFinding)
        XCTAssertTrue(trashOutcome.succeeded, trashOutcome.errorDescription ?? "")
        let trashedURL = try XCTUnwrap(trashOutcome.trashedURL)

        var sourceStat = stat()
        var trashedStat = stat()
        XCTAssertNotEqual(brokenLink.path.withCString { lstat($0, &sourceStat) }, 0)
        XCTAssertEqual(trashedURL.path.withCString { lstat($0, &trashedStat) }, 0)
        XCTAssertEqual(trashedStat.st_mode & S_IFMT, S_IFLNK)

        let completed = execution.applying(
            outcomes: [trashOutcome],
            trashDirectory: trashDir,
            freeBytesAfter: 1_000
        )
        let movedItem = try XCTUnwrap(completed.items.first)
        XCTAssertEqual(movedItem.status, .movedToTrash)
        XCTAssertEqual(movedItem.liveTrashPresence(), .inTrash)

        let restorer = CleanupRestoreService(
            homeDirectory: sandbox,
            trashDirectory: trashDir
        )
        let restored = restorer.restore(movedItem)
        XCTAssertEqual(restored.status, .restored, restored.errorDescription ?? "")
        var restoredStat = stat()
        XCTAssertEqual(brokenLink.path.withCString { lstat($0, &restoredStat) }, 0)
        XCTAssertEqual(restoredStat.st_mode & S_IFMT, S_IFLNK)

        // 4. Replacing symlink with a regular file before trash must fail closed (`lstat` != S_IFLNK).
        let replacedLink = localBin.appendingPathComponent("replaced-cli")
        try FileManager.default.createSymbolicLink(
            atPath: replacedLink.path,
            withDestinationPath: sandbox.appendingPathComponent("gone-target").path
        )
        let replacedFinding = try XCTUnwrap(
            MacDevDoctorScanner.findBrokenSymlinks(in: [localBin], homeDirectory: sandbox)
                .first { $0.symlinkPath == replacedLink.path }
        )
        try FileManager.default.removeItem(at: replacedLink)
        try Data("not a symlink".utf8).write(to: replacedLink)
        let refusedRegularFile = await service.trashBrokenSymlink(replacedFinding)
        XCTAssertFalse(refusedRegularFile.succeeded)

        // 5. Symlinked parent directory (e.g. ~/.local or /opt/homebrew replaced with symlink)
        // must be refused fail-closed via component-by-component lstat walk.
        let realTargetBin = sandbox.appendingPathComponent("RealExternalBin", isDirectory: true)
        try FileManager.default.createDirectory(at: realTargetBin, withIntermediateDirectories: true)
        let fakeBrewRoot = sandbox.appendingPathComponent("fakeopt", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeBrewRoot, withIntermediateDirectories: true)
        let symlinkedHomebrew = fakeBrewRoot.appendingPathComponent("homebrew", isDirectory: false)
        try FileManager.default.createSymbolicLink(at: symlinkedHomebrew, withDestinationURL: realTargetBin)
        let realNestedBin = realTargetBin.appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: realNestedBin, withIntermediateDirectories: true)
        let symlinkedParentBin = symlinkedHomebrew.appendingPathComponent("bin", isDirectory: true)

        XCTAssertFalse(
            policy.isUserWritableBrokenSymlinkDirectory(
                symlinkedParentBin,
                allowedDirectories: [symlinkedParentBin]
            )
        )
        XCTAssertTrue(
            policy.isUserWritableBrokenSymlinkDirectory(
                realNestedBin,
                allowedDirectories: [realNestedBin]
            )
        )
    }
}
