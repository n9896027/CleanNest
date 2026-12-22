import Darwin
import Foundation
import Security

public enum MachOArchitectureClass: String, Codable, Equatable, Hashable, Sendable {
    case appleSiliconNative
    case universal2
    case intelOnly
    case nonMachOOrScript
    case unreadable
}

public enum BinaryAuditSource: String, Codable, Equatable, Hashable, Sendable {
    case applicationBundle
    case cliBinary
}

public struct BinaryArchitectureFinding: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let path: String
    public let bundleIdentifier: String?
    public let source: BinaryAuditSource
    public let architecture: MachOArchitectureClass

    public init(
        id: String? = nil,
        name: String,
        path: String,
        bundleIdentifier: String? = nil,
        source: BinaryAuditSource,
        architecture: MachOArchitectureClass
    ) {
        self.id = id ?? path
        self.name = name
        self.path = path
        self.bundleIdentifier = bundleIdentifier
        self.source = source
        self.architecture = architecture
    }
}

public struct RosettaProcessFinding: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let pid: Int32
    public let name: String
    public let executablePath: String?
    /// macOS built-in translation services under `/System/Library` or `/usr/libexec`.
    /// These are not user-installed third-party Intel apps and must not reduce the health score.
    public let isSystemBuiltinTranslation: Bool

    public init(
        pid: Int32,
        name: String,
        executablePath: String?,
        isSystemBuiltinTranslation: Bool? = nil
    ) {
        self.pid = pid
        self.name = name
        self.executablePath = executablePath
        self.id = "\(pid):\(executablePath ?? name)"
        self.isSystemBuiltinTranslation = isSystemBuiltinTranslation
            ?? Self.isSystemBuiltinTranslationPath(executablePath)
    }

    /// True when the executable lives in a macOS system translation directory.
    /// Component boundaries are required so `/System/LibraryFoo` does not match.
    public static func isSystemBuiltinTranslationPath(_ path: String?) -> Bool {
        guard let path else { return false }
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard trimmed.hasPrefix("/") else { return false }
        let standardized = URL(fileURLWithPath: trimmed).standardizedFileURL.path
        return hasDirectoryPrefix(standardized, "/System/Library")
            || hasDirectoryPrefix(standardized, "/usr/libexec")
    }

    private static func hasDirectoryPrefix(_ path: String, _ root: String) -> Bool {
        path == root || path.hasPrefix(root + "/")
    }
}

public struct ArchitectureAuditSummary: Codable, Equatable, Sendable {
    public let hostIsAppleSilicon: Bool
    public let scannedApplicationCount: Int
    public let scannedCLIBinaryCount: Int
    public let appleSiliconNativeCount: Int
    public let universal2Count: Int
    public let intelOnlyApps: [BinaryArchitectureFinding]
    public let intelOnlyCLIBinaries: [BinaryArchitectureFinding]
    public let runningRosettaProcesses: [RosettaProcessFinding]
    public let cliBinaryScanTruncated: Bool

    public init(
        hostIsAppleSilicon: Bool,
        scannedApplicationCount: Int,
        scannedCLIBinaryCount: Int,
        appleSiliconNativeCount: Int,
        universal2Count: Int,
        intelOnlyApps: [BinaryArchitectureFinding],
        intelOnlyCLIBinaries: [BinaryArchitectureFinding],
        runningRosettaProcesses: [RosettaProcessFinding],
        cliBinaryScanTruncated: Bool
    ) {
        self.hostIsAppleSilicon = hostIsAppleSilicon
        self.scannedApplicationCount = max(0, scannedApplicationCount)
        self.scannedCLIBinaryCount = max(0, scannedCLIBinaryCount)
        self.appleSiliconNativeCount = max(0, appleSiliconNativeCount)
        self.universal2Count = max(0, universal2Count)
        self.intelOnlyApps = intelOnlyApps
        self.intelOnlyCLIBinaries = intelOnlyCLIBinaries
        self.runningRosettaProcesses = runningRosettaProcesses
        self.cliBinaryScanTruncated = cliBinaryScanTruncated
    }

    /// Translated processes that are not macOS built-in services.
    public var thirdPartyRosettaProcesses: [RosettaProcessFinding] {
        runningRosettaProcesses.filter { !$0.isSystemBuiltinTranslation }
    }

    /// Built-in macOS translation services, such as system XPC scanners.
    public var systemBuiltinRosettaProcesses: [RosettaProcessFinding] {
        runningRosettaProcesses.filter(\.isSystemBuiltinTranslation)
    }
}

/// Zero-subprocess Mach-O 4 KB header parser and Rosetta process detector.
public enum MachOHeaderInspector {
    public static let headerReadLimit = 4096
    public static let maximumFatArchEntries = 32
    public static let defaultCLIBinaryLimit = 500

    public static let mhMagic64: UInt32 = 0xfeed_facf
    public static let mhCigam64: UInt32 = 0xcffa_edfe
    public static let mhMagic32: UInt32 = 0xfeed_face
    public static let mhCigam32: UInt32 = 0xcefa_edfe

    public static let fatMagic: UInt32 = 0xcafe_babe
    public static let fatCigam: UInt32 = 0xbeba_feca
    public static let fatMagic64: UInt32 = 0xcafe_babf
    public static let fatCigam64: UInt32 = 0xbfba_feca

    public static let cpuTypeARM64: UInt32 = 0x0100_000C
    public static let cpuTypeX86_64: UInt32 = 0x0100_0007
    public static let cpuTypeI386: UInt32 = 0x0000_0007

    private static let translatedProcessFlag: Int32 = 0x0002_0000 // P_TRANSLATED
    private static let maximumInfoPlistBytes: Int64 = 1_048_576

    public static func isHostAppleSilicon() -> Bool {
        #if arch(arm64)
        return true
        #else
        var translated: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0) == 0, translated == 1 {
            return true
        }
        var arm64Capable: Int32 = 0
        size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.optional.arm64", &arm64Capable, &size, nil, 0) == 0, arm64Capable == 1 {
            return true
        }
        return false
        #endif
    }

    /// Pure parser for the first 4 KB of a Mach-O thin or universal fat binary.
    public static func inspect(data: Data) -> MachOArchitectureClass {
        guard data.count >= 8,
              let rawLE = readUInt32LE(data, at: 0),
              let rawBE = readUInt32BE(data, at: 0) else {
            return .nonMachOOrScript
        }

        // Thin 64-bit / 32-bit Mach-O headers
        switch rawLE {
        case mhMagic64, mhMagic32:
            guard let cpuType = readUInt32LE(data, at: 4) else { return .nonMachOOrScript }
            return classifySingleCPUType(cpuType)
        case mhCigam64, mhCigam32:
            guard let cpuType = readUInt32BE(data, at: 4) else { return .nonMachOOrScript }
            return classifySingleCPUType(cpuType)
        default:
            break
        }

        // Fat (Universal) Mach-O headers (32-bit and 64-bit fat_arch tables)
        switch rawBE {
        case fatMagic:
            return parseFatHeader(data: data, isBigEndian: true, entryStride: 20)
        case fatCigam:
            return parseFatHeader(data: data, isBigEndian: false, entryStride: 20)
        case fatMagic64:
            return parseFatHeader(data: data, isBigEndian: true, entryStride: 32)
        case fatCigam64:
            return parseFatHeader(data: data, isBigEndian: false, entryStride: 32)
        default:
            return .nonMachOOrScript
        }
    }

    /// Reads at most 4096 bytes from `url` (following symlinks to regular files)
    /// and classifies its Mach-O architecture without launching subprocesses.
    public static func inspect(fileAt url: URL) -> MachOArchitectureClass {
        let path = url.standardizedFileURL.path
        var info = stat()
        guard path.withCString({ stat($0, &info) }) == 0 else {
            return .unreadable
        }
        guard (info.st_mode & S_IFMT) == S_IFREG else {
            return .nonMachOOrScript
        }
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let header = try handle.read(upToCount: headerReadLimit) ?? Data()
            return inspect(data: header)
        } catch {
            return .unreadable
        }
    }

    public static func scanApplications(
        in directories: [URL],
        fileManager: FileManager = .default
    ) -> [BinaryArchitectureFinding] {
        var findings: [BinaryArchitectureFinding] = []
        var seenPaths = Set<String>()

        for directory in directories {
            let standardizedDir = directory.standardizedFileURL
            guard let children = try? fileManager.contentsOfDirectory(
                at: standardizedDir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            let sortedChildren = children.sorted {
                $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }
            for child in sortedChildren {
                guard child.pathExtension.lowercased() == "app" else { continue }
                let standardizedApp = standardizedDir
                    .appendingPathComponent(child.lastPathComponent, isDirectory: true)
                    .standardizedFileURL
                guard seenPaths.insert(standardizedApp.path).inserted else { continue }

                var info = stat()
                guard standardizedApp.path.withCString({ lstat($0, &info) }) == 0,
                      (info.st_mode & S_IFMT) == S_IFDIR else {
                    continue
                }

                let plistURL = standardizedApp.appendingPathComponent("Contents/Info.plist", isDirectory: false)
                guard let plist = readBoundedPlistDictionary(at: plistURL, maxBytes: maximumInfoPlistBytes),
                      let executableName = nonEmptyTrimmedString(plist["CFBundleExecutable"]),
                      !executableName.contains("/"),
                      executableName != "..",
                      executableName != "." else {
                    continue
                }

                let executableURL = standardizedApp
                    .appendingPathComponent("Contents/MacOS", isDirectory: true)
                    .appendingPathComponent(executableName, isDirectory: false)
                let architecture = inspect(fileAt: executableURL)
                let displayName = nonEmptyTrimmedString(plist["CFBundleDisplayName"])
                    ?? nonEmptyTrimmedString(plist["CFBundleName"])
                    ?? standardizedApp.deletingPathExtension().lastPathComponent
                let bundleID = nonEmptyTrimmedString(plist["CFBundleIdentifier"])

                findings.append(
                    BinaryArchitectureFinding(
                        id: standardizedApp.path,
                        name: displayName,
                        path: standardizedApp.path,
                        bundleIdentifier: bundleID,
                        source: .applicationBundle,
                        architecture: architecture
                    )
                )
            }
        }
        return findings
    }

    public static func scanCLIBinaries(
        in directories: [URL],
        limit: Int = defaultCLIBinaryLimit,
        fileManager: FileManager = .default
    ) -> (findings: [BinaryArchitectureFinding], truncated: Bool) {
        let effectiveLimit = max(0, limit)
        guard effectiveLimit > 0 else { return ([], false) }

        var findings: [BinaryArchitectureFinding] = []
        var seenPaths = Set<String>()
        var truncated = false

        outer: for directory in directories {
            let standardizedDir = directory.standardizedFileURL
            guard let children = try? fileManager.contentsOfDirectory(
                at: standardizedDir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            let sortedChildren = children.sorted {
                $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }
            for entryURL in sortedChildren {
                let standardized = standardizedDir
                    .appendingPathComponent(entryURL.lastPathComponent, isDirectory: false)
                    .standardizedFileURL
                guard seenPaths.insert(standardized.path).inserted else { continue }

                var info = stat()
                // Follow symlinks into Homebrew Cellar / versioned toolchains; skip dirs & broken links.
                guard standardized.path.withCString({ stat($0, &info) }) == 0,
                      (info.st_mode & S_IFMT) == S_IFREG else {
                    continue
                }

                if findings.count >= effectiveLimit {
                    truncated = true
                    break outer
                }

                let architecture = inspect(fileAt: standardized)
                findings.append(
                    BinaryArchitectureFinding(
                        id: standardized.path,
                        name: standardized.lastPathComponent,
                        path: standardized.path,
                        bundleIdentifier: nil,
                        source: .cliBinary,
                        architecture: architecture
                    )
                )
            }
        }
        return (findings, truncated)
    }

    /// Reads the kernel process table via `sysctl(CTL_KERN, KERN_PROC, KERN_PROC_ALL)`
    /// and returns active processes carrying the `P_TRANSLATED` Rosetta 2 flag.
    public static func detectRunningRosettaProcesses() -> [RosettaProcessFinding] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var bufferSize = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &bufferSize, nil, 0) == 0,
              bufferSize > 0 else {
            return []
        }

        let stride = MemoryLayout<kinfo_proc>.stride
        guard stride > 0 else { return [] }

        var processes: [kinfo_proc] = []
        var actualBytes = 0
        for _ in 0..<3 {
            let estimatedCount = max((bufferSize / stride) + 32, 64)
            var candidate = [kinfo_proc](repeating: kinfo_proc(), count: estimatedCount)
            var requestedBytes = estimatedCount * stride
            let result = candidate.withUnsafeMutableBytes { rawBuffer in
                sysctl(&mib, UInt32(mib.count), rawBuffer.baseAddress, &requestedBytes, nil, 0)
            }
            if result == 0 {
                processes = candidate
                actualBytes = requestedBytes
                break
            }
            if errno == ENOMEM {
                bufferSize = max(requestedBytes, estimatedCount * stride * 2)
                continue
            }
            return []
        }

        let count = min(actualBytes / stride, processes.count)
        guard count > 0 else { return [] }

        var findings: [RosettaProcessFinding] = []
        for index in 0..<count {
            let proc = processes[index]
            let pid = proc.kp_proc.p_pid
            guard pid > 0, (proc.kp_proc.p_flag & translatedProcessFlag) != 0 else {
                continue
            }
            let execPath = processExecutablePath(pid: pid)
            let commName = processCommandName(proc.kp_proc.p_comm)
            let displayName: String
            if let execPath, !execPath.isEmpty {
                let base = URL(fileURLWithPath: execPath).lastPathComponent
                displayName = base.isEmpty ? (commName ?? "pid-\(pid)") : base
            } else {
                displayName = commName ?? "pid-\(pid)"
            }
            findings.append(
                RosettaProcessFinding(
                    pid: pid,
                    name: displayName,
                    executablePath: execPath
                )
            )
        }
        return findings.sorted {
            if $0.name != $1.name {
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            return $0.pid < $1.pid
        }
    }

    // MARK: - Private Binary & Process Helpers

    private static func classifySingleCPUType(_ cpuType: UInt32) -> MachOArchitectureClass {
        switch cpuType {
        case cpuTypeARM64:
            return .appleSiliconNative
        case cpuTypeX86_64, cpuTypeI386:
            return .intelOnly
        default:
            return .nonMachOOrScript
        }
    }

    private static func parseFatHeader(
        data: Data,
        isBigEndian: Bool,
        entryStride: Int
    ) -> MachOArchitectureClass {
        guard let rawCount = isBigEndian ? readUInt32BE(data, at: 4) : readUInt32LE(data, at: 4),
              rawCount >= 1,
              rawCount <= UInt32(maximumFatArchEntries) else {
            return .nonMachOOrScript
        }

        var hasARM64 = false
        var hasIntel = false
        let count = Int(rawCount)

        for index in 0..<count {
            let offset = 8 + index * entryStride
            guard offset + 4 <= data.count else { break }
            guard let cpuType = isBigEndian ? readUInt32BE(data, at: offset) : readUInt32LE(data, at: offset) else {
                break
            }
            if cpuType == cpuTypeARM64 {
                hasARM64 = true
            } else if cpuType == cpuTypeX86_64 || cpuType == cpuTypeI386 {
                hasIntel = true
            }
        }

        if hasARM64 && hasIntel {
            return .universal2
        }
        if hasARM64 {
            return .appleSiliconNative
        }
        if hasIntel {
            return .intelOnly
        }
        return .nonMachOOrScript
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= data.count else { return nil }
        let start = data.startIndex + offset
        let b0 = UInt32(data[start])
        let b1 = UInt32(data[start + 1]) << 8
        let b2 = UInt32(data[start + 2]) << 16
        let b3 = UInt32(data[start + 3]) << 24
        return b0 | b1 | b2 | b3
    }

    private static func readUInt32BE(_ data: Data, at offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= data.count else { return nil }
        let start = data.startIndex + offset
        let b0 = UInt32(data[start]) << 24
        let b1 = UInt32(data[start + 1]) << 16
        let b2 = UInt32(data[start + 2]) << 8
        let b3 = UInt32(data[start + 3])
        return b0 | b1 | b2 | b3
    }

    private static func processExecutablePath(pid: Int32) -> String? {
        withUnsafeTemporaryAllocation(of: CChar.self, capacity: Int(MAXPATHLEN) * 4) { buffer in
            guard let baseAddress = buffer.baseAddress else { return nil }
            let length = proc_pidpath(pid, baseAddress, UInt32(buffer.count))
            guard length > 0 else { return nil }
            baseAddress[min(Int(length), buffer.count - 1)] = 0
            let path = String(cString: baseAddress)
            return path.isEmpty ? nil : path
        }
    }

    private static func processCommandName<T>(_ tuple: T) -> String? {
        withUnsafeBytes(of: tuple) { rawBuffer in
            let bytes = rawBuffer.prefix { $0 != 0 }
            guard !bytes.isEmpty else { return nil }
            let name = String(decoding: bytes, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : name
        }
    }

    fileprivate static func readBoundedPlistDictionary(
        at url: URL,
        maxBytes: Int64
    ) -> [String: Any]? {
        var info = stat()
        guard url.path.withCString({ lstat($0, &info) }) == 0,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size > 0,
              Int64(info.st_size) <= maxBytes else {
            return nil
        }
        guard let data = try? Data(contentsOf: url),
              let object = try? PropertyListSerialization.propertyList(
                  from: data,
                  options: [],
                  format: nil
              ),
              let dict = object as? [String: Any] else {
            return nil
        }
        return dict
    }

    fileprivate static func nonEmptyTrimmedString(_ value: Any?) -> String? {
        guard let text = value as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// MARK: - LaunchAgents Read-Only Audit

public enum LaunchAgentAuditScope: String, Codable, Equatable, Hashable, Sendable {
    case userAgent
    case systemAgent
}

public enum LaunchAgentAuditStatus: String, Codable, Equatable, Hashable, Sendable {
    case healthy
    case orphanedBrokenPlist
    case invalidPlist
}

public struct LaunchAgentAuditEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let label: String
    public let plistPath: String
    public let scope: LaunchAgentAuditScope
    public let status: LaunchAgentAuditStatus
    public let programPath: String?
    public let programExists: Bool
    public let runAtLoad: Bool
    public let keepAlive: Bool
    public let signingTeamID: String?
    public let canSafelyMoveToTrash: Bool
    public let detail: String
    public let fileIdentity: CleanupFileIdentity?

    public init(
        id: String? = nil,
        label: String,
        plistPath: String,
        scope: LaunchAgentAuditScope,
        status: LaunchAgentAuditStatus,
        programPath: String?,
        programExists: Bool,
        runAtLoad: Bool,
        keepAlive: Bool,
        signingTeamID: String? = nil,
        detail: String,
        fileIdentity: CleanupFileIdentity? = nil
    ) {
        self.id = id ?? plistPath
        self.label = label
        self.plistPath = plistPath
        self.scope = scope
        self.status = status
        self.programPath = programPath
        self.programExists = programExists
        self.runAtLoad = runAtLoad
        self.keepAlive = keepAlive
        self.signingTeamID = signingTeamID
        self.canSafelyMoveToTrash = (scope == .userAgent && status == .orphanedBrokenPlist)
        self.detail = detail
        self.fileIdentity = fileIdentity
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case label
        case plistPath
        case scope
        case status
        case programPath
        case programExists
        case runAtLoad
        case keepAlive
        case signingTeamID
        case canSafelyMoveToTrash
        case detail
        case fileIdentity
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let scope = try container.decode(LaunchAgentAuditScope.self, forKey: .scope)
        let status = try container.decode(LaunchAgentAuditStatus.self, forKey: .status)
        let plistPath = try container.decode(String.self, forKey: .plistPath)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? plistPath
        self.label = try container.decode(String.self, forKey: .label)
        self.plistPath = plistPath
        self.scope = scope
        self.status = status
        self.programPath = try container.decodeIfPresent(String.self, forKey: .programPath)
        self.programExists = try container.decode(Bool.self, forKey: .programExists)
        self.runAtLoad = try container.decode(Bool.self, forKey: .runAtLoad)
        self.keepAlive = try container.decode(Bool.self, forKey: .keepAlive)
        self.signingTeamID = try container.decodeIfPresent(String.self, forKey: .signingTeamID)
        // Always enforce invariant on decode so system agents or healthy plists can never be marked trashable.
        self.canSafelyMoveToTrash = (scope == .userAgent && status == .orphanedBrokenPlist)
        self.detail = try container.decode(String.self, forKey: .detail)
        self.fileIdentity = try container.decodeIfPresent(CleanupFileIdentity.self, forKey: .fileIdentity)
    }
}

// MARK: - Toolchain & PATH Doctor DTOs

public struct PathShadowFinding: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let command: String
    public let activePath: String
    public let shadowedPaths: [String]
    public let allPaths: [String]
    public let isSuspiciousOrder: Bool
    public let detail: String

    public init(
        command: String,
        activePath: String,
        shadowedPaths: [String],
        isSuspiciousOrder: Bool,
        detail: String
    ) {
        self.id = command
        self.command = command
        self.activePath = activePath
        self.shadowedPaths = shadowedPaths
        self.allPaths = [activePath] + shadowedPaths
        self.isSuspiciousOrder = isSuspiciousOrder
        self.detail = detail
    }
}

public struct BrokenSymlinkFinding: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let directory: String
    public let symlinkPath: String
    public let targetPath: String
    public let reason: String
    public let canSafelyMoveToTrash: Bool
    public let symlinkIdentity: CleanupExecutionIdentity?

    public init(
        directory: String,
        symlinkPath: String,
        targetPath: String,
        reason: String,
        canSafelyMoveToTrash: Bool = false,
        symlinkIdentity: CleanupExecutionIdentity? = nil
    ) {
        self.id = symlinkPath
        self.directory = directory
        self.symlinkPath = symlinkPath
        self.targetPath = targetPath
        self.reason = reason
        self.canSafelyMoveToTrash = canSafelyMoveToTrash
        self.symlinkIdentity = symlinkIdentity
    }
}

public struct ToolchainHealthCheck: Codable, Equatable, Sendable {
    public let hostIsAppleSilicon: Bool
    public let isXcodeCLTInstalled: Bool
    public let xcodeCLTPath: String?
    public let pathEntries: [String]
    public let hasAppleSiliconPathOrderConflict: Bool
    public let pathOrderDetail: String?
    public let commandShadows: [PathShadowFinding]
    public let brokenSymlinks: [BrokenSymlinkFinding]

    public var issueCount: Int {
        var total = 0
        if !isXcodeCLTInstalled { total += 1 }
        if hasAppleSiliconPathOrderConflict { total += 1 }
        total += commandShadows.filter(\.isSuspiciousOrder).count
        total += brokenSymlinks.count
        return total
    }

    public init(
        hostIsAppleSilicon: Bool,
        isXcodeCLTInstalled: Bool,
        xcodeCLTPath: String?,
        pathEntries: [String],
        hasAppleSiliconPathOrderConflict: Bool,
        pathOrderDetail: String?,
        commandShadows: [PathShadowFinding],
        brokenSymlinks: [BrokenSymlinkFinding]
    ) {
        self.hostIsAppleSilicon = hostIsAppleSilicon
        self.isXcodeCLTInstalled = isXcodeCLTInstalled
        self.xcodeCLTPath = xcodeCLTPath
        self.pathEntries = pathEntries
        self.hasAppleSiliconPathOrderConflict = hasAppleSiliconPathOrderConflict
        self.pathOrderDetail = pathOrderDetail
        self.commandShadows = commandShadows
        self.brokenSymlinks = brokenSymlinks
    }
}

public struct MacDevDoctorReport: Codable, Equatable, Sendable {
    public let capturedAt: Date
    public let hardwareLongevity: HardwareLongevitySnapshot
    public let architectureAudit: ArchitectureAuditSummary
    public let launchAgents: [LaunchAgentAuditEntry]
    public let toolchainHealth: ToolchainHealthCheck
    public let healthScore: Int
    public let recommendations: [String]
    public let launchAgentDeepAudit: LaunchAgentDeepAuditReport?

    public var orphanedUserLaunchAgents: [LaunchAgentAuditEntry] {
        launchAgents.filter(\.canSafelyMoveToTrash)
    }

    public var orphanedSystemLaunchAgents: [LaunchAgentAuditEntry] {
        launchAgents.filter { $0.scope == .systemAgent && $0.status == .orphanedBrokenPlist }
    }

    public var invalidLaunchAgents: [LaunchAgentAuditEntry] {
        launchAgents.filter { $0.status == .invalidPlist }
    }

    public init(
        capturedAt: Date = Date(),
        hardwareLongevity: HardwareLongevitySnapshot,
        architectureAudit: ArchitectureAuditSummary,
        launchAgents: [LaunchAgentAuditEntry],
        toolchainHealth: ToolchainHealthCheck,
        healthScore: Int,
        recommendations: [String],
        launchAgentDeepAudit: LaunchAgentDeepAuditReport? = nil
    ) {
        self.capturedAt = capturedAt
        self.hardwareLongevity = hardwareLongevity
        self.architectureAudit = architectureAudit
        self.launchAgents = launchAgents
        self.toolchainHealth = toolchainHealth
        self.healthScore = min(100, max(0, healthScore))
        self.recommendations = recommendations
        self.launchAgentDeepAudit = launchAgentDeepAudit
    }
}

// MARK: - MacDevDoctorScanner

public struct MacDevDoctorScanner: Sendable {
    public static let defaultAuditedCommands: [String] = [
        "git", "python3", "node", "npm", "pnpm", "uv", "cargo", "go"
    ]
    public static let maximumLaunchAgentPlistBytes: Int64 = 512 * 1024
    public static let maximumSymlinkEntriesPerDirectory = 5_000
    public static let defaultXcodeSelectTimeout: TimeInterval = 3.0

    public typealias HardwareLongevityProvider = @Sendable () async -> HardwareLongevitySnapshot
    public typealias RosettaProcessProvider = @Sendable () -> [RosettaProcessFinding]
    public typealias XcodeSelectExecutor = @Sendable () async -> (exitCode: Int32, output: String)?

    public struct Configuration: Sendable {
        public let homeDirectory: URL
        public let applicationDirectories: [URL]
        public let cliBinaryDirectories: [URL]
        public let userLaunchAgentsDirectory: URL
        public let systemLaunchAgentsDirectory: URL
        public let brokenSymlinkDirectories: [URL]
        public let pathEnvironment: String
        public let auditedCommands: [String]
        public let maximumCLIBinaries: Int
        public let maximumLaunchAgentPlistBytes: Int64
        public let hostIsAppleSilicon: Bool
        public let inspectCodeSigning: Bool

        public init(
            homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
            applicationDirectories: [URL]? = nil,
            cliBinaryDirectories: [URL]? = nil,
            userLaunchAgentsDirectory: URL? = nil,
            systemLaunchAgentsDirectory: URL = URL(fileURLWithPath: "/Library/LaunchAgents", isDirectory: true),
            brokenSymlinkDirectories: [URL]? = nil,
            pathEnvironment: String? = nil,
            auditedCommands: [String] = MacDevDoctorScanner.defaultAuditedCommands,
            maximumCLIBinaries: Int = MachOHeaderInspector.defaultCLIBinaryLimit,
            maximumLaunchAgentPlistBytes: Int64 = MacDevDoctorScanner.maximumLaunchAgentPlistBytes,
            hostIsAppleSilicon: Bool = MachOHeaderInspector.isHostAppleSilicon(),
            inspectCodeSigning: Bool = true
        ) {
            let home = homeDirectory.standardizedFileURL
            self.homeDirectory = home
            self.applicationDirectories = (applicationDirectories ?? [
                URL(fileURLWithPath: "/Applications", isDirectory: true),
                home.appendingPathComponent("Applications", isDirectory: true)
            ]).map(\.standardizedFileURL)
            self.cliBinaryDirectories = (cliBinaryDirectories ?? [
                URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true),
                URL(fileURLWithPath: "/usr/local/bin", isDirectory: true),
                home.appendingPathComponent(".local/bin", isDirectory: true)
            ]).map(\.standardizedFileURL)
            self.userLaunchAgentsDirectory = (
                userLaunchAgentsDirectory ?? home.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            ).standardizedFileURL
            self.systemLaunchAgentsDirectory = systemLaunchAgentsDirectory.standardizedFileURL
            self.brokenSymlinkDirectories = (brokenSymlinkDirectories ?? [
                URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true),
                home.appendingPathComponent(".local/bin", isDirectory: true)
            ]).map(\.standardizedFileURL)
            self.pathEnvironment = pathEnvironment ?? ProcessInfo.processInfo.environment["PATH"] ?? ""
            self.auditedCommands = auditedCommands
            self.maximumCLIBinaries = max(1, maximumCLIBinaries)
            self.maximumLaunchAgentPlistBytes = max(1024, maximumLaunchAgentPlistBytes)
            self.hostIsAppleSilicon = hostIsAppleSilicon
            self.inspectCodeSigning = inspectCodeSigning
        }
    }

    public let configuration: Configuration
    private let hardwareLongevityProvider: HardwareLongevityProvider
    private let rosettaProcessProvider: RosettaProcessProvider
    private let xcodeSelectExecutor: XcodeSelectExecutor
    private let launchAgentDeepAuditor: LaunchAgentDeepAuditor

    public init(
        configuration: Configuration = Configuration(),
        hardwareLongevityProvider: HardwareLongevityProvider? = nil,
        rosettaProcessProvider: RosettaProcessProvider? = nil,
        xcodeSelectExecutor: XcodeSelectExecutor? = nil,
        launchAgentDeepAuditor: LaunchAgentDeepAuditor? = nil
    ) {
        self.configuration = configuration
        self.hardwareLongevityProvider = hardwareLongevityProvider ?? {
            await HardwareLongevityProbe.sample()
        }
        self.rosettaProcessProvider = rosettaProcessProvider ?? {
            MachOHeaderInspector.detectRunningRosettaProcesses()
        }
        self.xcodeSelectExecutor = xcodeSelectExecutor ?? {
            let executable = URL(fileURLWithPath: "/usr/bin/xcode-select")
            do {
                let result = try await CommandRunner().run(
                    executable: executable,
                    arguments: ["-p"],
                    timeout: MacDevDoctorScanner.defaultXcodeSelectTimeout
                )
                return (result.exitCode, result.standardOutput)
            } catch {
                return nil
            }
        }
        self.launchAgentDeepAuditor = launchAgentDeepAuditor ?? LaunchAgentDeepAuditor(
            homeDirectory: configuration.homeDirectory,
            userLaunchAgentsDirectory: configuration.userLaunchAgentsDirectory
        )
    }

    /// Runs the full read-only Mac Dev Doctor audit off `MainActor`.
    public func scan() async -> MacDevDoctorReport {
        async let hardware = hardwareLongevityProvider()
        async let architecture = Task.detached(priority: .utility) { [self] in
            self.auditArchitectures()
        }.value
        async let launchAgents = Task.detached(priority: .utility) { [self] in
            self.auditLaunchAgents()
        }.value
        async let toolchain = auditToolchain()

        let resolvedHardware = await hardware
        let resolvedArchitecture = await architecture
        let resolvedLaunchAgents = await launchAgents
        let resolvedToolchain = await toolchain
        let resolvedDeepAudit = await launchAgentDeepAuditor.audit(
            entries: resolvedLaunchAgents,
            supervisors: nil,
            modelLedger: nil
        )

        let score = Self.computeHealthScore(
            hardware: resolvedHardware,
            architecture: resolvedArchitecture,
            launchAgents: resolvedLaunchAgents,
            toolchain: resolvedToolchain
        )
        let recommendations = Self.buildRecommendations(
            hardware: resolvedHardware,
            architecture: resolvedArchitecture,
            launchAgents: resolvedLaunchAgents,
            toolchain: resolvedToolchain
        )

        return MacDevDoctorReport(
            capturedAt: Date(),
            hardwareLongevity: resolvedHardware,
            architectureAudit: resolvedArchitecture,
            launchAgents: resolvedLaunchAgents,
            toolchainHealth: resolvedToolchain,
            healthScore: score,
            recommendations: recommendations,
            launchAgentDeepAudit: resolvedDeepAudit
        )
    }

    public func auditArchitectures() -> ArchitectureAuditSummary {
        let appFindings = MachOHeaderInspector.scanApplications(in: configuration.applicationDirectories)
        let cliResult = MachOHeaderInspector.scanCLIBinaries(
            in: configuration.cliBinaryDirectories,
            limit: configuration.maximumCLIBinaries
        )
        let rosettaProcesses = rosettaProcessProvider()

        let allFindings = appFindings + cliResult.findings
        let nativeCount = allFindings.filter { $0.architecture == .appleSiliconNative }.count
        let universalCount = allFindings.filter { $0.architecture == .universal2 }.count
        let intelApps = appFindings.filter { $0.architecture == .intelOnly }
        let intelCLI = cliResult.findings.filter { $0.architecture == .intelOnly }

        return ArchitectureAuditSummary(
            hostIsAppleSilicon: configuration.hostIsAppleSilicon,
            scannedApplicationCount: appFindings.count,
            scannedCLIBinaryCount: cliResult.findings.count,
            appleSiliconNativeCount: nativeCount,
            universal2Count: universalCount,
            intelOnlyApps: intelApps,
            intelOnlyCLIBinaries: intelCLI,
            runningRosettaProcesses: rosettaProcesses,
            cliBinaryScanTruncated: cliResult.truncated
        )
    }

    public func auditLaunchAgents() -> [LaunchAgentAuditEntry] {
        var entries: [LaunchAgentAuditEntry] = []
        entries.append(
            contentsOf: Self.scanLaunchAgentsDirectory(
                configuration.userLaunchAgentsDirectory,
                scope: .userAgent,
                homeDirectory: configuration.homeDirectory,
                maximumFileBytes: configuration.maximumLaunchAgentPlistBytes,
                inspectCodeSigning: configuration.inspectCodeSigning
            )
        )
        entries.append(
            contentsOf: Self.scanLaunchAgentsDirectory(
                configuration.systemLaunchAgentsDirectory,
                scope: .systemAgent,
                homeDirectory: configuration.homeDirectory,
                maximumFileBytes: configuration.maximumLaunchAgentPlistBytes,
                inspectCodeSigning: configuration.inspectCodeSigning
            )
        )
        return entries.sorted { lhs, rhs in
            if lhs.status != rhs.status {
                return statusSortRank(lhs.status) < statusSortRank(rhs.status)
            }
            if lhs.scope != rhs.scope {
                return lhs.scope == .userAgent && rhs.scope == .systemAgent
            }
            return lhs.label.localizedStandardCompare(rhs.label) == .orderedAscending
        }
    }

    public func auditToolchain() async -> ToolchainHealthCheck {
        let xcodeResult = await xcodeSelectExecutor()
        let config = configuration
        return await Task.detached(priority: .utility) {
            let trimmedCLTPath: String?
            let cltInstalled: Bool
            if let xcodeResult,
               xcodeResult.exitCode == 0 {
                let candidate = xcodeResult.output.trimmingCharacters(in: .whitespacesAndNewlines)
                var isDir: ObjCBool = false
                if !candidate.isEmpty,
                   FileManager.default.fileExists(atPath: candidate, isDirectory: &isDir),
                   isDir.boolValue {
                    trimmedCLTPath = candidate
                    cltInstalled = true
                } else {
                    trimmedCLTPath = candidate.isEmpty ? nil : candidate
                    cltInstalled = false
                }
            } else {
                trimmedCLTPath = nil
                cltInstalled = false
            }

            let pathEntries = Self.normalizedPathEntries(
                from: config.pathEnvironment,
                homeDirectory: config.homeDirectory
            )
            let pathConflict = Self.detectAppleSiliconPathOrderConflict(
                pathEntries: pathEntries,
                hostIsAppleSilicon: config.hostIsAppleSilicon
            )
            let pathOrderDetail: String? = pathConflict
                ? "当前 Apple Silicon 环境的 PATH 中 /usr/local/bin 排在 /opt/homebrew/bin 之前，可能优先命中旧 Intel 工具链。"
                : nil

            let shadows = Self.findCommandShadows(
                commands: config.auditedCommands,
                pathEnvironment: config.pathEnvironment,
                homeDirectory: config.homeDirectory,
                hostIsAppleSilicon: config.hostIsAppleSilicon
            )
            let brokenSymlinks = Self.findBrokenSymlinks(
                in: config.brokenSymlinkDirectories,
                maximumEntriesPerDirectory: Self.maximumSymlinkEntriesPerDirectory,
                homeDirectory: config.homeDirectory
            )

            return ToolchainHealthCheck(
                hostIsAppleSilicon: config.hostIsAppleSilicon,
                isXcodeCLTInstalled: cltInstalled,
                xcodeCLTPath: trimmedCLTPath,
                pathEntries: pathEntries,
                hasAppleSiliconPathOrderConflict: pathConflict,
                pathOrderDetail: pathOrderDetail,
                commandShadows: shadows,
                brokenSymlinks: brokenSymlinks
            )
        }.value
    }

    // MARK: - Pure Testable Static Helpers

    public static func scanLaunchAgentsDirectory(
        _ directory: URL,
        scope: LaunchAgentAuditScope,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        maximumFileBytes: Int64 = maximumLaunchAgentPlistBytes,
        inspectCodeSigning: Bool = true,
        fileManager: FileManager = .default
    ) -> [LaunchAgentAuditEntry] {
        let standardizedDir = directory.standardizedFileURL
        guard let children = try? fileManager.contentsOfDirectory(
            at: standardizedDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let sortedChildren = children.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        var results: [LaunchAgentAuditEntry] = []
        for child in sortedChildren {
            guard child.pathExtension.lowercased() == "plist" else { continue }
            let url = standardizedDir.appendingPathComponent(child.lastPathComponent, isDirectory: false)
            if let entry = inspectLaunchAgentPlist(
                at: url,
                scope: scope,
                homeDirectory: homeDirectory,
                maximumFileBytes: maximumFileBytes,
                inspectCodeSigning: inspectCodeSigning,
                fileManager: fileManager
            ) {
                results.append(entry)
            }
        }
        return results
    }

    /// Strictly read-only single LaunchAgent `.plist` auditor.
    /// Skips symbolic links (`returns nil`) and enforces the 512 KB file cap.
    public static func inspectLaunchAgentPlist(
        at url: URL,
        scope: LaunchAgentAuditScope,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        maximumFileBytes: Int64 = maximumLaunchAgentPlistBytes,
        inspectCodeSigning: Bool = true,
        fileManager: FileManager = .default
    ) -> LaunchAgentAuditEntry? {
        let standardized = url.standardizedFileURL
        guard standardized.pathExtension.lowercased() == "plist" else { return nil }

        var info = stat()
        guard standardized.path.withCString({ lstat($0, &info) }) == 0 else {
            return nil
        }
        let fileType = info.st_mode & S_IFMT
        // Skip symlinks and non-regular files completely.
        guard fileType == S_IFREG else {
            return nil
        }

        let modifiedAt = Date(
            timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)
                + TimeInterval(info.st_mtimespec.tv_nsec) / 1_000_000_000
        )
        let fileIdentity = CleanupFileIdentity(
            deviceID: UInt64(info.st_dev),
            fileID: UInt64(info.st_ino),
            logicalBytes: max(0, Int64(info.st_size)),
            modifiedAt: modifiedAt
        )
        let fallbackLabel = standardized.deletingPathExtension().lastPathComponent

        if info.st_size <= 0 || Int64(info.st_size) > maximumFileBytes {
            return LaunchAgentAuditEntry(
                label: fallbackLabel,
                plistPath: standardized.path,
                scope: scope,
                status: .invalidPlist,
                programPath: nil,
                programExists: false,
                runAtLoad: false,
                keepAlive: false,
                signingTeamID: nil,
                detail: CoreText.format("Plist 文件为空或超过 %@ KB 安全读取上限，保持只读。", "\(maximumFileBytes / 1024)"),
                fileIdentity: fileIdentity
            )
        }

        let fields: LaunchdPlistAllowlistedFields
        switch LaunchdPlistAllowlistReader.read(
            at: standardized,
            maximumFileBytes: maximumFileBytes,
            argumentPolicy: .executableAndScriptPath
        ) {
        case .success(let parsed):
            fields = parsed
        case .failure(.emptyOrOversized):
            return LaunchAgentAuditEntry(
                label: fallbackLabel,
                plistPath: standardized.path,
                scope: scope,
                status: .invalidPlist,
                programPath: nil,
                programExists: false,
                runAtLoad: false,
                keepAlive: false,
                signingTeamID: nil,
                detail: CoreText.format("Plist 文件为空或超过 %@ KB 安全读取上限，保持只读。", "\(maximumFileBytes / 1024)"),
                fileIdentity: fileIdentity
            )
        case .failure:
            return LaunchAgentAuditEntry(
                label: fallbackLabel,
                plistPath: standardized.path,
                scope: scope,
                status: .invalidPlist,
                programPath: nil,
                programExists: false,
                runAtLoad: false,
                keepAlive: false,
                signingTeamID: nil,
                detail: "无法解析该 LaunchAgent plist，保持只读不自动处理。",
                fileIdentity: fileIdentity
            )
        }

        let label = MachOHeaderInspector.nonEmptyTrimmedString(fields.label) ?? fallbackLabel
        let runAtLoad = fields.runAtLoad
        let keepAlive = fields.keepAlive

        let rawProgram: String? = {
            if let direct = MachOHeaderInspector.nonEmptyTrimmedString(fields.program) {
                return direct
            }
            if let first = MachOHeaderInspector.nonEmptyTrimmedString(fields.programArguments.first) {
                return first
            }
            return nil
        }()

        guard let rawProgram else {
            if let bundleProgram = MachOHeaderInspector.nonEmptyTrimmedString(fields.bundleProgram) {
                return LaunchAgentAuditEntry(
                    label: label,
                    plistPath: standardized.path,
                    scope: scope,
                    status: .healthy,
                    programPath: bundleProgram,
                    programExists: true,
                    runAtLoad: runAtLoad,
                    keepAlive: keepAlive,
                    signingTeamID: nil,
                    detail: "通过 BundleProgram 声明的应用内受管代理，保持只读。",
                    fileIdentity: fileIdentity
                )
            }
            return LaunchAgentAuditEntry(
                label: label,
                plistPath: standardized.path,
                scope: scope,
                status: .invalidPlist,
                programPath: nil,
                programExists: false,
                runAtLoad: runAtLoad,
                keepAlive: keepAlive,
                signingTeamID: nil,
                detail: "Plist 未声明 Program 或 ProgramArguments 可执行入口，保持只读。",
                fileIdentity: fileIdentity
            )
        }

        let expandedProgram = expandHomePrefix(rawProgram, homeDirectory: homeDirectory)
        guard expandedProgram.hasPrefix("/") else {
            let resolvedBare = resolveBareCommandInStandardDirectories(
                expandedProgram,
                fileManager: fileManager
            )
            if let resolvedBare {
                let teamID = inspectCodeSigning
                    ? signingTeamIdentifier(at: URL(fileURLWithPath: resolvedBare))
                    : nil
                return LaunchAgentAuditEntry(
                    label: label,
                    plistPath: standardized.path,
                    scope: scope,
                    status: .healthy,
                    programPath: resolvedBare,
                    programExists: true,
                    runAtLoad: runAtLoad,
                    keepAlive: keepAlive,
                    signingTeamID: teamID,
                    detail: "目标命令可在系统标准目录找到。",
                    fileIdentity: fileIdentity
                )
            }
            return LaunchAgentAuditEntry(
                label: label,
                plistPath: standardized.path,
                scope: scope,
                status: .invalidPlist,
                programPath: rawProgram,
                programExists: false,
                runAtLoad: runAtLoad,
                keepAlive: keepAlive,
                signingTeamID: nil,
                detail: "启动目标不是绝对路径且未能验证归属，保持只读。",
                fileIdentity: fileIdentity
            )
        }

        let exists = fileManager.fileExists(atPath: expandedProgram)
        if exists {
            let targetURL = URL(fileURLWithPath: expandedProgram)
            var teamID: String?
            if inspectCodeSigning {
                teamID = signingTeamIdentifier(at: targetURL)
                if teamID == nil, let enclosingApp = enclosingAppBundlePath(for: expandedProgram) {
                    teamID = signingTeamIdentifier(at: URL(fileURLWithPath: enclosingApp))
                }
            }
            let detail = scope == .systemAgent
                ? "系统级 LaunchAgent 目标程序存在（只读）。"
                : "用户级 LaunchAgent 目标程序存在。"
            return LaunchAgentAuditEntry(
                label: label,
                plistPath: standardized.path,
                scope: scope,
                status: .healthy,
                programPath: expandedProgram,
                programExists: true,
                runAtLoad: runAtLoad,
                keepAlive: keepAlive,
                signingTeamID: teamID,
                detail: detail,
                fileIdentity: fileIdentity
            )
        }

        // Fail-closed: if the program lives inside a `.app` bundle that is STILL
        // installed on disk, do not mark the plist as safely removable orphan.
        if let enclosingApp = enclosingAppBundlePath(for: expandedProgram),
           fileManager.fileExists(atPath: enclosingApp) {
            return LaunchAgentAuditEntry(
                label: label,
                plistPath: standardized.path,
                scope: scope,
                status: .invalidPlist,
                programPath: expandedProgram,
                programExists: false,
                runAtLoad: runAtLoad,
                keepAlive: keepAlive,
                signingTeamID: inspectCodeSigning
                    ? signingTeamIdentifier(at: URL(fileURLWithPath: enclosingApp))
                    : nil,
                detail: "所属应用仍存在，但声明的入口可执行文件缺失，保持只读供手动核查。",
                fileIdentity: fileIdentity
            )
        }

        let orphanDetail: String
        switch scope {
        case .userAgent:
            orphanDetail = "目标可执行文件及所属应用已不存在，可经确认后安全移入废纸篓。"
        case .systemAgent:
            orphanDetail = "目标可执行文件已不存在；位于 /Library/LaunchAgents，保持 100% 只读。"
        }

        return LaunchAgentAuditEntry(
            label: label,
            plistPath: standardized.path,
            scope: scope,
            status: .orphanedBrokenPlist,
            programPath: expandedProgram,
            programExists: false,
            runAtLoad: runAtLoad,
            keepAlive: keepAlive,
            signingTeamID: nil,
            detail: orphanDetail,
            fileIdentity: fileIdentity
        )
    }

    public static func normalizedPathEntries(
        from pathEnvironment: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [String] {
        var entries: [String] = []
        var seen = Set<String>()
        for rawSegment in pathEnvironment.split(separator: ":") {
            let trimmed = String(rawSegment).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let expanded = expandHomePrefix(trimmed, homeDirectory: homeDirectory)
            let normalized = URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL.path
            if seen.insert(normalized).inserted {
                entries.append(normalized)
            }
        }
        return entries
    }

    public static func detectAppleSiliconPathOrderConflict(
        pathEntries: [String],
        hostIsAppleSilicon: Bool
    ) -> Bool {
        guard hostIsAppleSilicon else { return false }
        guard let usrLocalIndex = pathEntries.firstIndex(of: "/usr/local/bin"),
              let homebrewIndex = pathEntries.firstIndex(of: "/opt/homebrew/bin") else {
            return false
        }
        return usrLocalIndex < homebrewIndex
    }

    public static func findCommandShadows(
        commands: [String] = defaultAuditedCommands,
        pathEnvironment: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        hostIsAppleSilicon: Bool = MachOHeaderInspector.isHostAppleSilicon()
    ) -> [PathShadowFinding] {
        let directories = normalizedPathEntries(from: pathEnvironment, homeDirectory: homeDirectory)
        guard !directories.isEmpty else { return [] }

        var findings: [PathShadowFinding] = []
        for command in commands {
            let cleanCommand = command.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanCommand.isEmpty, !cleanCommand.contains("/") else { continue }

            var matchedPaths: [String] = []
            var seenCanonicalTargets = Set<String>()

            for dir in directories {
                let candidateURL = URL(fileURLWithPath: dir, isDirectory: true)
                    .appendingPathComponent(cleanCommand, isDirectory: false)
                let candidatePath = candidateURL.path
                var info = stat()
                guard candidatePath.withCString({ stat($0, &info) }) == 0,
                      (info.st_mode & S_IFMT) == S_IFREG,
                      access(candidatePath, X_OK) == 0 else {
                    continue
                }
                let canonical = candidateURL.resolvingSymlinksInPath().standardizedFileURL.path
                if seenCanonicalTargets.insert(canonical).inserted {
                    matchedPaths.append(candidatePath)
                }
            }

            guard matchedPaths.count >= 2, let activePath = matchedPaths.first else {
                continue
            }
            let shadowedPaths = Array(matchedPaths.dropFirst())
            let suspicious = isSuspiciousCommandShadow(
                activePath: activePath,
                shadowedPaths: shadowedPaths,
                hostIsAppleSilicon: hostIsAppleSilicon
            )
            let detail = suspicious
                ? CoreText.format("%@ 当前命中的 %@ 遮蔽了更优工具链路径 %@。", "\(cleanCommand)", "\(activePath)", "\(shadowedPaths.joined(separator: "、"))")
                : CoreText.format("%@ 在 PATH 中存在 %@ 个可执行版本，当前生效：%@。", "\(cleanCommand)", "\(matchedPaths.count)", "\(activePath)")

            findings.append(
                PathShadowFinding(
                    command: cleanCommand,
                    activePath: activePath,
                    shadowedPaths: shadowedPaths,
                    isSuspiciousOrder: suspicious,
                    detail: detail
                )
            )
        }
        return findings
    }

    public static func findBrokenSymlinks(
        in directories: [URL],
        maximumEntriesPerDirectory: Int = maximumSymlinkEntriesPerDirectory,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        allowedTrashDirectories: [URL]? = nil,
        fileManager: FileManager = .default
    ) -> [BrokenSymlinkFinding] {
        let cap = max(1, maximumEntriesPerDirectory)
        let policy = SafePathPolicy(homeDirectory: homeDirectory)
        var findings: [BrokenSymlinkFinding] = []
        var seenLinks = Set<String>()

        for directory in directories {
            let standardizedDir = directory.standardizedFileURL
            let dirAllowsTrash = policy.isUserWritableBrokenSymlinkDirectory(
                standardizedDir,
                allowedDirectories: allowedTrashDirectories
            )
            guard let children = try? fileManager.contentsOfDirectory(
                at: standardizedDir,
                includingPropertiesForKeys: nil,
                options: []
            ) else {
                continue
            }
            let sortedChildren = children.sorted {
                $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }
            for entry in sortedChildren.prefix(cap) {
                let linkURL = standardizedDir
                    .appendingPathComponent(entry.lastPathComponent, isDirectory: false)
                    .standardizedFileURL
                let linkPath = linkURL.path
                guard seenLinks.insert(linkPath).inserted else { continue }

                var linkInfo = stat()
                guard linkPath.withCString({ lstat($0, &linkInfo) }) == 0,
                      (linkInfo.st_mode & S_IFMT) == S_IFLNK else {
                    continue
                }

                var targetInfo = stat()
                if linkPath.withCString({ stat($0, &targetInfo) }) != 0 {
                    let err = errno
                    guard err == ENOENT || err == ENOTDIR || err == ELOOP else { continue }
                    let rawTarget = (try? fileManager.destinationOfSymbolicLink(atPath: linkPath)) ?? "<unknown>"
                    let reason: String
                    switch err {
                    case ELOOP:
                        reason = "符号链接形成循环引用。"
                    case ENOTDIR:
                        reason = "符号链接目标路径中存在非目录组件。"
                    default:
                        reason = "符号链接指向的目标已不存在。"
                    }
                    let identity = try? CleanupExecutionIdentity.captureSymbolicLink(at: linkURL)
                    findings.append(
                        BrokenSymlinkFinding(
                            directory: standardizedDir.path,
                            symlinkPath: linkPath,
                            targetPath: rawTarget,
                            reason: reason,
                            canSafelyMoveToTrash: dirAllowsTrash && identity != nil,
                            symlinkIdentity: identity
                        )
                    )
                }
            }
        }
        return findings
    }

    public static func computeHealthScore(
        hardware: HardwareLongevitySnapshot,
        architecture: ArchitectureAuditSummary,
        launchAgents: [LaunchAgentAuditEntry],
        toolchain: ToolchainHealthCheck
    ) -> Int {
        var score = 100

        if hardware.storage.status == .failing {
            score -= 35
        }
        if hardware.battery.availability == .present,
           let health = hardware.battery.healthPercent {
            if health < 70 {
                score -= 15
            } else if health < 80 {
                score -= 10
            }
        }

        if !toolchain.isXcodeCLTInstalled {
            score -= 15
        }
        if toolchain.hasAppleSiliconPathOrderConflict {
            score -= 10
        }

        let suspiciousShadowCount = toolchain.commandShadows.filter(\.isSuspiciousOrder).count
        score -= min(12, suspiciousShadowCount * 3)
        score -= min(10, toolchain.brokenSymlinks.count * 2)

        let orphanedCount = launchAgents.filter { $0.status == .orphanedBrokenPlist }.count
        score -= min(15, orphanedCount * 3)

        if architecture.hostIsAppleSilicon {
            let thirdPartyCount = architecture.thirdPartyRosettaProcesses.count
            score -= min(8, thirdPartyCount * 2)
            let intelCount = architecture.intelOnlyApps.count + architecture.intelOnlyCLIBinaries.count
            score -= min(5, intelCount)
        }

        return min(100, max(0, score))
    }

    public static func buildRecommendations(
        hardware: HardwareLongevitySnapshot,
        architecture: ArchitectureAuditSummary,
        launchAgents: [LaunchAgentAuditEntry],
        toolchain: ToolchainHealthCheck
    ) -> [String] {
        var items: [String] = []

        if hardware.storage.status == .failing {
            items.append("内置硬盘健康指标异常，请立即备份重要文件并联系 Apple 官方售后检测。")
        }
        if hardware.battery.availability == .present,
           let health = hardware.battery.healthPercent,
           health < 80 {
            items.append(String(format: "电池最大容量已降至 %.1f%%，续航可能明显缩短，建议留意电池保养或售后更换。", health))
        }
        if !toolchain.isXcodeCLTInstalled {
            items.append("尚未安装苹果基础开发工具包（AI 跑代码常会用到），可在终端执行 xcode-select --install 一键安装。")
        }
        if toolchain.hasAppleSiliconPathOrderConflict {
            items.append("环境变量里旧目录 /usr/local/bin 排在新目录 /opt/homebrew/bin 前面，可能优先用到老款 Intel 工具，建议让 AI 帮你调换顺序。")
        }
        let suspiciousShadows = toolchain.commandShadows.filter(\.isSuspiciousOrder)
        if !suspiciousShadows.isEmpty {
            let names = suspiciousShadows.map(\.command).joined(separator: "、")
            items.append(CoreText.format("工具 %@ 当前默认命中了老版本路径，如果 AI 运行报错可让它帮你切回新版。", "\(names)"))
        }
        if !toolchain.brokenSymlinks.isEmpty {
            items.append(CoreText.format("发现 %@ 个指向已删软件的残留快捷链接（平时不影响使用），可在访达查看或执行 brew cleanup 顺手清理。", "\(toolchain.brokenSymlinks.count)"))
        }
        let orphanedUserCount = launchAgents.filter(\.canSafelyMoveToTrash).count
        if orphanedUserCount > 0 {
            items.append(CoreText.format("发现 %@ 个软件卸载后忘删的开机自启残留项，可在 CleanNest 开机自启列表中勾选后移入废纸篓（清空前随时能放回）。", "\(orphanedUserCount)"))
        }
        let orphanedSystemCount = launchAgents.filter {
            $0.scope == .systemAgent && $0.status == .orphanedBrokenPlist
        }.count
        if orphanedSystemCount > 0 {
            items.append(CoreText.format("系统目录里有 %@ 个旧软件留下的开机自启项（已设为只读保护，不影响日常使用）。", "\(orphanedSystemCount)"))
        }
        if architecture.hostIsAppleSilicon {
            let thirdParty = architecture.thirdPartyRosettaProcesses
            let systemBuiltins = architecture.systemBuiltinRosettaProcesses
            if !thirdParty.isEmpty {
                let names = thirdParty.prefix(3).map(\.name).joined(separator: "、")
                items.append(CoreText.format("当前有 %@ 个第三方程序正靠兼容模式转译运行（%@），换成苹果芯片新版会更省电流畅。", "\(thirdParty.count)", "\(names)"))
            } else if !systemBuiltins.isEmpty {
                items.append(CoreText.format("检测到 %@ 个 macOS 系统内置转译服务正在运行。它们不是需要更换的第三方软件，不计入健康分。", "\(systemBuiltins.count)"))
            }
        }
        return items
    }

    // MARK: - Private Helpers

    private func statusSortRank(_ status: LaunchAgentAuditStatus) -> Int {
        switch status {
        case .orphanedBrokenPlist: return 0
        case .invalidPlist: return 1
        case .healthy: return 2
        }
    }

    private static func isSuspiciousCommandShadow(
        activePath: String,
        shadowedPaths: [String],
        hostIsAppleSilicon: Bool
    ) -> Bool {
        if hostIsAppleSilicon {
            let activeIsLegacyOrSystem = activePath.hasPrefix("/usr/local/bin/")
                || activePath.hasPrefix("/usr/bin/")
            let shadowsModernARM64Dir = shadowedPaths.contains { path in
                path.hasPrefix("/opt/homebrew/bin/")
                    || path.contains("/.local/bin/")
                    || path.contains("/.cargo/bin/")
            }
            if activeIsLegacyOrSystem && shadowsModernARM64Dir {
                return true
            }

            let activeArch = MachOHeaderInspector.inspect(fileAt: URL(fileURLWithPath: activePath))
            if activeArch == .intelOnly {
                let shadowsNativeOrUniversal = shadowedPaths.contains { path in
                    let arch = MachOHeaderInspector.inspect(fileAt: URL(fileURLWithPath: path))
                    return arch == .appleSiliconNative || arch == .universal2
                }
                if shadowsNativeOrUniversal {
                    return true
                }
            }
        }
        return false
    }

    private static func expandHomePrefix(_ path: String, homeDirectory: URL) -> String {
        if path == "~" {
            return homeDirectory.path
        }
        if path.hasPrefix("~/") {
            let suffix = String(path.dropFirst(2))
            return homeDirectory.appendingPathComponent(suffix).path
        }
        return path
    }

    private static func resolveBareCommandInStandardDirectories(
        _ command: String,
        fileManager: FileManager
    ) -> String? {
        guard !command.contains("/") else { return nil }
        let standardDirs = [
            "/usr/bin", "/bin", "/usr/sbin", "/sbin",
            "/opt/homebrew/bin", "/usr/local/bin"
        ]
        for dir in standardDirs {
            let candidate = "\(dir)/\(command)"
            if fileManager.fileExists(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    private static func enclosingAppBundlePath(for path: String) -> String? {
        let components = URL(fileURLWithPath: path).standardizedFileURL.pathComponents
        var built: [String] = []
        for component in components {
            built.append(component)
            if component.lowercased().hasSuffix(".app") {
                return NSString.path(withComponents: built)
            }
        }
        return nil
    }

    private static func signingTeamIdentifier(at url: URL) -> String? {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(
            url as CFURL,
            SecCSFlags(rawValue: 0),
            &staticCode
        ) == errSecSuccess,
              let staticCode else {
            return nil
        }

        var info: CFDictionary?
        guard SecCodeCopySigningInformation(
            staticCode,
            SecCSFlags(rawValue: kSecCSSigningInformation),
            &info
        ) == errSecSuccess,
              let dictionary = info as? [String: Any],
              let teamID = dictionary[kSecCodeInfoTeamIdentifier as String] as? String,
              !teamID.isEmpty else {
            return nil
        }
        return teamID
    }
}
