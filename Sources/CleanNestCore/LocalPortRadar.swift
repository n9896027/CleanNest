import Darwin
import Foundation

/// Address family observed on a native Darwin listening TCP socket.
public enum LocalPortAddressFamily: String, CaseIterable, Codable, Hashable, Sendable {
    case ipv4
    case ipv6
    case dualStack

    public var displayName: String {
        switch self {
        case .ipv4: return "IPv4"
        case .ipv6: return "IPv6"
        case .dualStack: return "IPv4/IPv6"
        }
    }
}

/// Reachability classification for a listening socket's local bind address.
public enum LocalPortBindingScope: Equatable, Hashable, Codable, Sendable {
    case loopback
    case allInterfaces
    case specificInterface(String)

    public var isLoopback: Bool {
        if case .loopback = self { return true }
        return false
    }

    public var isExposedToLAN: Bool {
        !isLoopback
    }

    public var exposure: LocalModelExposure {
        isLoopback ? .localOnly : .localNetwork
    }

    public var displayName: String {
        switch self {
        case .loopback:
            return "仅本机回环"
        case .allInterfaces:
            return "所有网卡（局域网暴露）"
        case .specificInterface(let address):
            return CoreText.format("指定网卡 %@", "\(address)")
        }
    }

    /// Classifies an IPv4, IPv6, IPv4-mapped IPv6, wildcard, or localhost string
    /// using binary `inet_pton` parsing (endian-safe on both Apple Silicon and Intel).
    public static func classify(address rawAddress: String) -> LocalPortBindingScope {
        let trimmed = CleanNestText.stripControlCharacters(
            rawAddress.trimmingCharacters(in: .whitespacesAndNewlines)[...]
        )
        let unwrapped: String
        if trimmed.hasPrefix("["), trimmed.hasSuffix("]"), trimmed.count >= 2 {
            unwrapped = String(trimmed.dropFirst().dropLast())
        } else {
            unwrapped = trimmed
        }

        if unwrapped.isEmpty || unwrapped == "*" {
            return .allInterfaces
        }

        let lowered = unwrapped.lowercased()
        if lowered == "localhost" {
            return .loopback
        }

        // Strip IPv6 zone identifier (e.g. "fe80::1%en0") for address parsing,
        // while preserving the full identifier if reported as a specific interface.
        let addressForParsing: String
        if let zoneIndex = unwrapped.firstIndex(of: "%") {
            addressForParsing = String(unwrapped[..<zoneIndex])
        } else {
            addressForParsing = unwrapped
        }

        var addr4 = in_addr()
        if addressForParsing.withCString({ inet_pton(AF_INET, $0, &addr4) }) == 1 {
            if addr4.s_addr == 0 {
                return .allInterfaces
            }
            let firstOctet = withUnsafeBytes(of: addr4) { $0[0] }
            if firstOctet == 127 {
                return .loopback
            }
            return .specificInterface(unwrapped)
        }

        var addr6 = in6_addr()
        if addressForParsing.withCString({ inet_pton(AF_INET6, $0, &addr6) }) == 1 {
            return withUnsafeBytes(of: addr6) { bytes -> LocalPortBindingScope in
                guard bytes.count == 16 else { return .specificInterface(unwrapped) }
                let allZero = bytes.allSatisfy { $0 == 0 }
                if allZero {
                    return .allInterfaces
                }
                let isLoopback6 = bytes[0..<15].allSatisfy { $0 == 0 } && bytes[15] == 1
                if isLoopback6 {
                    return .loopback
                }
                // IPv4-mapped IPv6 (::ffff:a.b.c.d)
                let isIPv4Mapped = bytes[0..<10].allSatisfy { $0 == 0 }
                    && bytes[10] == 0xff
                    && bytes[11] == 0xff
                if isIPv4Mapped {
                    if bytes[12] == 0 && bytes[13] == 0 && bytes[14] == 0 && bytes[15] == 0 {
                        return .allInterfaces
                    }
                    if bytes[12] == 127 {
                        return .loopback
                    }
                }
                return .specificInterface(unwrapped)
            }
        }

        return .specificInterface(unwrapped)
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case address
    }

    private enum Kind: String, Codable {
        case loopback
        case allInterfaces
        case specificInterface
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(Kind.self, forKey: .kind)
        switch kind {
        case .loopback:
            self = .loopback
        case .allInterfaces:
            self = .allInterfaces
        case .specificInterface:
            let address = try container.decode(String.self, forKey: .address)
            self = .specificInterface(address)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .loopback:
            try container.encode(Kind.loopback, forKey: .kind)
        case .allInterfaces:
            try container.encode(Kind.allInterfaces, forKey: .kind)
        case .specificInterface(let address):
            try container.encode(Kind.specificInterface, forKey: .kind)
            try container.encode(address, forKey: .address)
        }
    }
}

/// Curated catalog of common local developer and model server ports.
public enum LocalPortCatalog {
    public static let commonDevPorts: Set<Int> = [
        3_000, 3_001, 4_321, 5_173, 5_174, 8_000, 8_080, 8_888, 11_434, 1_234
    ]

    public static func isCommonDevPort(_ port: Int) -> Bool {
        commonDevPorts.contains(port)
    }

    public static func serviceHint(for port: Int) -> String? {
        switch port {
        case 3_000: return "Next.js / React / Dev Server"
        case 3_001: return "Secondary Web Dev Server"
        case 4_321: return "Astro Dev Server"
        case 5_173: return "Vite Dev Server"
        case 5_174: return "Vite Secondary Server"
        case 8_000: return "FastAPI / Django / MLX Server"
        case 8_080: return "HTTP Proxy / Backend API"
        case 8_888: return "Jupyter / Local Tooling"
        case 11_434: return "Ollama API"
        case 1_234: return "LM Studio API"
        default: return nil
        }
    }
}

/// Home-directory redactor ensuring MCP and CLI outputs never leak the user's home path.
public enum LocalPortPathRedactor {
    public static func redact(
        _ rawPath: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        maximumLength: Int = 512
    ) -> String {
        let cleaned = CleanNestText.stripControlCharacters(
            rawPath.trimmingCharacters(in: .whitespacesAndNewlines)[...]
        )
        guard !cleaned.isEmpty else { return "" }

        let standardizedHome = homeDirectory.standardizedFileURL.path
        let resolvedHome = homeDirectory.standardizedFileURL.resolvingSymlinksInPath().path
        var homeVariants = Set<String>([standardizedHome, resolvedHome])
        for candidate in [standardizedHome, resolvedHome] {
            if candidate.hasPrefix("/private/") {
                homeVariants.insert(String(candidate.dropFirst("/private".count)))
            } else if candidate.hasPrefix("/var/") || candidate == "/var"
                || candidate.hasPrefix("/tmp/") || candidate == "/tmp" {
                homeVariants.insert("/private" + candidate)
            }
        }

        var result = cleaned
        for variant in homeVariants.sorted(by: { $0.count > $1.count }) where !variant.isEmpty && variant != "/" {
            let trimmedVariant = variant.hasSuffix("/") ? String(variant.dropLast()) : variant
            if result == trimmedVariant {
                result = "~"
                break
            }
            if result.hasPrefix(trimmedVariant + "/") {
                result = "~" + String(result.dropFirst(trimmedVariant.count))
                break
            }
        }

        return String(result.prefix(max(1, maximumLength)))
    }
}

/// Git repository or Git worktree reverse-attributed from a process's working directory.
public struct GitCheckoutAttribution: Equatable, Hashable, Codable, Sendable {
    public let repoName: String
    public let branchName: String?
    public let isDetachedHead: Bool
    public let rootPath: String
    public let redactedRootPath: String
    public let isWorktree: Bool
    public let worktreeName: String?
    public let primaryRepoPath: String?
    public let agentHint: String?

    public init(
        repoName: String,
        branchName: String?,
        rootPath: String,
        redactedRootPath: String? = nil,
        isWorktree: Bool,
        worktreeName: String? = nil,
        primaryRepoPath: String? = nil,
        agentHint: String? = nil,
        isDetachedHead: Bool = false
    ) {
        self.repoName = CleanNestText.stripControlCharacters(repoName[...])
        self.branchName = branchName.flatMap { value in
            let cleaned = CleanNestText.stripControlCharacters(
                value.trimmingCharacters(in: .whitespacesAndNewlines)[...]
            )
            return cleaned.isEmpty ? nil : cleaned
        }
        self.isDetachedHead = isDetachedHead
        self.rootPath = rootPath
        self.redactedRootPath = redactedRootPath ?? LocalPortPathRedactor.redact(rootPath)
        self.isWorktree = isWorktree
        self.worktreeName = worktreeName.flatMap { value in
            let cleaned = CleanNestText.stripControlCharacters(
                value.trimmingCharacters(in: .whitespacesAndNewlines)[...]
            )
            return cleaned.isEmpty ? nil : cleaned
        }
        self.primaryRepoPath = primaryRepoPath
        self.agentHint = agentHint
    }

    public var displayBranchLabel: String? {
        guard let branchName else { return nil }
        return isDetachedHead ? "detached@\(branchName)" : branchName
    }

    public var displaySummary: String {
        var parts: [String] = [repoName]
        if isWorktree, let worktreeName {
            parts.append("[\(worktreeName)]")
        }
        if let displayBranchLabel {
            parts.append("· \(displayBranchLabel)")
        }
        if let agentHint {
            parts.append("(\(agentHint))")
        }
        return parts.joined(separator: " ")
    }

    public func redactedForExternalExport(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> GitCheckoutAttribution {
        let safeRoot = LocalPortPathRedactor.redact(rootPath, homeDirectory: homeDirectory)
        let safePrimary = primaryRepoPath.map {
            LocalPortPathRedactor.redact($0, homeDirectory: homeDirectory)
        }
        return GitCheckoutAttribution(
            repoName: repoName,
            branchName: branchName,
            rootPath: safeRoot,
            redactedRootPath: safeRoot,
            isWorktree: isWorktree,
            worktreeName: worktreeName,
            primaryRepoPath: safePrimary,
            agentHint: agentHint,
            isDetachedHead: isDetachedHead
        )
    }
}

/// Filter chips shared across GUI, CLI, and MCP port radar views.
public enum LocalPortRadarFilter: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case all
    case commonDevPorts
    case gitWorktrees
    case lanExposed

    public var id: String { rawValue }
}

/// Single listening TCP endpoint discovered natively from Darwin kernel process descriptors.
public struct ListeningPortEntry: Identifiable, Equatable, Hashable, Codable, Sendable {
    public let id: String
    public let port: Int
    public let bindAddress: String
    public let addressFamily: LocalPortAddressFamily
    public let bindingScope: LocalPortBindingScope
    public let pid: Int32
    public let parentPID: Int32
    public let processName: String
    public let executablePath: String?
    public let redactedExecutablePath: String?
    public let ownerUserID: UInt32
    public let startSeconds: UInt64
    public let startMicroseconds: UInt64
    public let workingDirectory: String?
    public let redactedWorkingDirectory: String?
    public let gitAttribution: GitCheckoutAttribution?
    public let isCommonDevPort: Bool
    public let serviceHint: String?
    public let isExposedToLAN: Bool

    public init(
        port: Int,
        bindAddress: String,
        addressFamily: LocalPortAddressFamily,
        bindingScope: LocalPortBindingScope? = nil,
        pid: Int32,
        parentPID: Int32 = 0,
        processName: String,
        executablePath: String? = nil,
        redactedExecutablePath: String? = nil,
        ownerUserID: UInt32 = UInt32(getuid()),
        startSeconds: UInt64 = 0,
        startMicroseconds: UInt64 = 0,
        workingDirectory: String? = nil,
        redactedWorkingDirectory: String? = nil,
        gitAttribution: GitCheckoutAttribution? = nil,
        isCommonDevPort: Bool? = nil,
        serviceHint: String? = nil,
        isExposedToLAN: Bool? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) {
        let resolvedScope = bindingScope ?? LocalPortBindingScope.classify(address: bindAddress)
        let cleanedProcessName = CleanNestText.stripControlCharacters(
            processName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(128)
        )
        let safeProcessName = cleanedProcessName.isEmpty ? CoreText.format("进程 %@", "\(pid)") : cleanedProcessName

        self.id = "\(pid):\(port):\(addressFamily.rawValue):\(bindAddress)"
        self.port = port
        self.bindAddress = bindAddress
        self.addressFamily = addressFamily
        self.bindingScope = resolvedScope
        self.pid = pid
        self.parentPID = parentPID
        self.processName = safeProcessName
        self.executablePath = executablePath
        self.redactedExecutablePath = redactedExecutablePath ?? executablePath.map {
            LocalPortPathRedactor.redact($0, homeDirectory: homeDirectory)
        }
        self.ownerUserID = ownerUserID
        self.startSeconds = startSeconds
        self.startMicroseconds = startMicroseconds
        self.workingDirectory = workingDirectory
        self.redactedWorkingDirectory = redactedWorkingDirectory ?? workingDirectory.map {
            LocalPortPathRedactor.redact($0, homeDirectory: homeDirectory)
        }
        self.gitAttribution = gitAttribution
        self.isCommonDevPort = isCommonDevPort ?? LocalPortCatalog.isCommonDevPort(port)
        self.serviceHint = serviceHint ?? LocalPortCatalog.serviceHint(for: port)
        self.isExposedToLAN = isExposedToLAN ?? resolvedScope.isExposedToLAN
    }

    public var exposure: LocalModelExposure {
        bindingScope.exposure
    }

    public var isGitWorktree: Bool {
        gitAttribution?.isWorktree == true
    }

    public var listener: LocalModelListener {
        LocalModelListener(host: bindAddress, port: port)
    }

    public var displayAddress: String {
        if bindAddress.contains(":"), !bindAddress.hasPrefix("[") {
            return "[\(bindAddress)]:\(port)"
        }
        return "\(bindAddress):\(port)"
    }

    /// Loopback host:port string, strictly `nil` when bound to LAN or wildcard interfaces.
    public var loopbackAddress: String? {
        guard bindingScope.isLoopback else { return nil }
        let normalized = bindAddress.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if normalized.lowercased() == "localhost" {
            return "127.0.0.1:\(port)"
        }
        if normalized.contains(":") {
            return "[\(normalized)]:\(port)"
        }
        return "\(normalized):\(port)"
    }

    /// Copyable loopback HTTP URL, strictly `nil` when bound to LAN or wildcard interfaces.
    public var loopbackURLString: String? {
        guard let loopbackAddress else { return nil }
        return "http://\(loopbackAddress)"
    }

    public var processIdentityKey: ProcessIdentityKey {
        ProcessIdentityKey(
            pid: pid,
            startSeconds: startSeconds,
            startMicroseconds: startMicroseconds
        )
    }

    public func redactedForExternalExport(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> ListeningPortEntry {
        let safeExec = executablePath.map {
            LocalPortPathRedactor.redact($0, homeDirectory: homeDirectory)
        }
        let safeCwd = workingDirectory.map {
            LocalPortPathRedactor.redact($0, homeDirectory: homeDirectory)
        }
        return ListeningPortEntry(
            port: port,
            bindAddress: bindAddress,
            addressFamily: addressFamily,
            bindingScope: bindingScope,
            pid: pid,
            parentPID: parentPID,
            processName: processName,
            executablePath: safeExec,
            redactedExecutablePath: safeExec,
            ownerUserID: ownerUserID,
            startSeconds: startSeconds,
            startMicroseconds: startMicroseconds,
            workingDirectory: safeCwd,
            redactedWorkingDirectory: safeCwd,
            gitAttribution: gitAttribution?.redactedForExternalExport(homeDirectory: homeDirectory),
            isCommonDevPort: isCommonDevPort,
            serviceHint: serviceHint,
            isExposedToLAN: isExposedToLAN,
            homeDirectory: homeDirectory
        )
    }
}

/// Group of multiple distinct processes sharing or shadowing the same listening TCP port.
public struct PortConflictGroup: Identifiable, Equatable, Hashable, Codable, Sendable {
    public let port: Int
    public let entries: [ListeningPortEntry]
    public let distinctProcessIDs: [Int32]
    public let involvesMultipleWorktrees: Bool
    public let hasMixedExposure: Bool
    public let summary: String

    public var id: Int { port }
    public var isCommonDevPort: Bool { LocalPortCatalog.isCommonDevPort(port) }
    public var processCount: Int { distinctProcessIDs.count }

    public init(
        port: Int,
        entries: [ListeningPortEntry],
        distinctProcessIDs: [Int32]? = nil,
        involvesMultipleWorktrees: Bool? = nil,
        hasMixedExposure: Bool? = nil,
        summary: String? = nil
    ) {
        let sortedEntries = entries.sorted { lhs, rhs in
            if lhs.pid != rhs.pid { return lhs.pid < rhs.pid }
            if lhs.bindAddress != rhs.bindAddress { return lhs.bindAddress < rhs.bindAddress }
            return lhs.addressFamily.rawValue < rhs.addressFamily.rawValue
        }
        let pids = distinctProcessIDs ?? Array(Set(sortedEntries.map(\.pid))).sorted()
        let distinctRoots = Set(sortedEntries.compactMap { $0.gitAttribution?.rootPath })
        let multiWorktree = involvesMultipleWorktrees ?? (distinctRoots.count > 1)
        let hasLoopback = sortedEntries.contains { !$0.isExposedToLAN }
        let hasLAN = sortedEntries.contains { $0.isExposedToLAN }
        let mixed = hasMixedExposure ?? (hasLoopback && hasLAN)

        self.port = port
        self.entries = sortedEntries
        self.distinctProcessIDs = pids
        self.involvesMultipleWorktrees = multiWorktree
        self.hasMixedExposure = mixed
        if let summary {
            self.summary = summary
        } else if multiWorktree {
            self.summary = CoreText.format("端口 %@ 同时被 %@ 个进程监听（涉及 %@ 个 Git 工作区）", "\(port)", "\(pids.count)", "\(distinctRoots.count)")
        } else if mixed {
            self.summary = CoreText.format("端口 %@ 同时存在回环与局域网监听（%@ 个进程）", "\(port)", "\(pids.count)")
        } else {
            self.summary = CoreText.format("端口 %@ 同时被 %@ 个进程监听", "\(port)", "\(pids.count)")
        }
    }

    /// Detects ports listened on by 2 or more distinct PIDs (e.g. IPv4/IPv6 localhost shadowing
    /// across processes or `SO_REUSEPORT` multi-process bindings). A single PID listening on both
    /// `127.0.0.1` and `::1` on the same port is normal dual-stack behavior and is not a conflict.
    public static func detect(from entries: [ListeningPortEntry]) -> [PortConflictGroup] {
        let grouped = Dictionary(grouping: entries, by: \.port)
        return grouped.compactMap { port, groupEntries -> PortConflictGroup? in
            let distinctPIDs = Array(Set(groupEntries.map(\.pid))).sorted()
            guard distinctPIDs.count >= 2 else { return nil }
            return PortConflictGroup(
                port: port,
                entries: groupEntries,
                distinctProcessIDs: distinctPIDs
            )
        }
        .sorted { $0.port < $1.port }
    }
}

/// Complete point-in-time snapshot produced by `LocalPortRadarScanner`.
public struct LocalPortRadarSnapshot: Equatable, Codable, Sendable {
    public let capturedAt: Date
    public let entries: [ListeningPortEntry]
    public let conflictGroups: [PortConflictGroup]
    public let inspectedProcessCount: Int
    public let diagnostic: String

    public init(
        capturedAt: Date = Date(),
        entries: [ListeningPortEntry],
        conflictGroups: [PortConflictGroup]? = nil,
        inspectedProcessCount: Int = 0,
        diagnostic: String
    ) {
        let sortedEntries = entries.sorted { lhs, rhs in
            if lhs.port != rhs.port { return lhs.port < rhs.port }
            if lhs.pid != rhs.pid { return lhs.pid < rhs.pid }
            if lhs.bindAddress != rhs.bindAddress { return lhs.bindAddress < rhs.bindAddress }
            return lhs.addressFamily.rawValue < rhs.addressFamily.rawValue
        }
        self.capturedAt = capturedAt
        self.entries = sortedEntries
        self.conflictGroups = conflictGroups ?? PortConflictGroup.detect(from: sortedEntries)
        self.inspectedProcessCount = max(0, inspectedProcessCount)
        self.diagnostic = diagnostic
    }

    public static let empty = LocalPortRadarSnapshot(
        capturedAt: .distantPast,
        entries: [],
        conflictGroups: [],
        inspectedProcessCount: 0,
        diagnostic: "尚未扫描本机监听端口"
    )

    public var commonDevPortEntries: [ListeningPortEntry] {
        entries.filter(\.isCommonDevPort)
    }

    public var gitWorktreeEntries: [ListeningPortEntry] {
        entries.filter(\.isGitWorktree)
    }

    public var lanExposedEntries: [ListeningPortEntry] {
        entries.filter(\.isExposedToLAN)
    }

    public var commonDevPortCount: Int { commonDevPortEntries.count }
    public var gitWorktreeCount: Int { gitWorktreeEntries.count }
    public var lanExposedCount: Int { lanExposedEntries.count }
    public var conflictCount: Int { conflictGroups.count }
    public var uniquePortCount: Int { Set(entries.map(\.port)).count }

    public func filteredEntries(
        by filter: LocalPortRadarFilter,
        port: Int? = nil
    ) -> [ListeningPortEntry] {
        entries.filter { entry in
            if let port, entry.port != port {
                return false
            }
            switch filter {
            case .all:
                return true
            case .commonDevPorts:
                return entry.isCommonDevPort
            case .gitWorktrees:
                return entry.isGitWorktree
            case .lanExposed:
                return entry.isExposedToLAN
            }
        }
    }

    public func redactedForExternalExport(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> LocalPortRadarSnapshot {
        let redactedEntries = entries.map {
            $0.redactedForExternalExport(homeDirectory: homeDirectory)
        }
        return LocalPortRadarSnapshot(
            capturedAt: capturedAt,
            entries: redactedEntries,
            conflictGroups: PortConflictGroup.detect(from: redactedEntries),
            inspectedProcessCount: inspectedProcessCount,
            diagnostic: diagnostic
        )
    }
}

/// Resolves a process's working directory to its enclosing Git repository or Git worktree
/// by walking upward at most `maxParentLevels` (default 8) without crossing `/` or
/// following symlinks out of bounds.
public struct GitWorktreeResolver: Sendable {
    public static let defaultMaxParentLevels = 8
    private static let maxMetadataFileBytes = 4_096

    public let maxParentLevels: Int
    public let homeDirectory: URL

    public init(
        maxParentLevels: Int = GitWorktreeResolver.defaultMaxParentLevels,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) {
        self.maxParentLevels = max(0, maxParentLevels)
        self.homeDirectory = homeDirectory.standardizedFileURL
    }

    public static func resolve(
        workingDirectory rawPath: String?,
        maxParentLevels: Int = GitWorktreeResolver.defaultMaxParentLevels,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> GitCheckoutAttribution? {
        GitWorktreeResolver(
            maxParentLevels: maxParentLevels,
            homeDirectory: homeDirectory
        ).resolve(workingDirectory: rawPath)
    }

    public func resolve(workingDirectory rawPath: String?) -> GitCheckoutAttribution? {
        guard let rawPath else { return nil }
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/"),
              !trimmed.contains("\0"),
              trimmed != "/" else {
            return nil
        }

        let startPath = lexicalNormalize(trimmed)
        guard startPath != "/",
              let startStat = lstatInfo(atPath: startPath),
              isDirectory(startStat) else {
            // Reject missing paths, non-directories, and symlinked cwd entries.
            return nil
        }

        let startDevice = startStat.st_dev
        var current = startPath

        for _ in 0...maxParentLevels {
            guard current != "/" else { break }
            guard let dirStat = lstatInfo(atPath: current),
                  isDirectory(dirStat),
                  dirStat.st_dev == startDevice else {
                // Stop if we hit a symlinked directory, unreadable directory, or mount boundary.
                break
            }

            let dotGitPath = current + "/.git"
            if let dotGitStat = lstatInfo(atPath: dotGitPath) {
                if isSymlink(dotGitStat) {
                    // Fail closed: never follow a symlinked `.git` out of bounds.
                    return nil
                }
                if isDirectory(dotGitStat) {
                    return resolvePrimaryCheckout(
                        checkoutRoot: current,
                        dotGitDirectory: dotGitPath,
                        workingDirectory: startPath
                    )
                }
                if isRegularFile(dotGitStat) {
                    return resolveGitFileCheckout(
                        checkoutRoot: current,
                        dotGitFile: dotGitPath,
                        workingDirectory: startPath
                    )
                }
            }

            let parent = parentDirectory(of: current)
            if parent == current || parent == "/" {
                break
            }
            current = parent
        }

        return nil
    }

    public static func parseHEADContents(_ contents: String) -> (branchName: String?, isDetachedHead: Bool) {
        guard let firstLine = contents
            .split(whereSeparator: \.isNewline)
            .map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
            .first(where: { !$0.isEmpty }) else {
            return (nil, false)
        }

        let lowercased = firstLine.lowercased()
        if lowercased.hasPrefix("ref:") {
            let refValue = firstLine.dropFirst(4).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !refValue.isEmpty else { return (nil, false) }
            if refValue.hasPrefix("refs/heads/") {
                let branch = String(refValue.dropFirst("refs/heads/".count))
                return (branch.isEmpty ? nil : branch, false)
            }
            if refValue.hasPrefix("refs/") {
                let trimmedRef = String(refValue.dropFirst("refs/".count))
                return (trimmedRef.isEmpty ? nil : trimmedRef, false)
            }
            return (refValue, false)
        }

        // Detached HEAD commit hash (SHA-1 40 hex chars or SHA-256 64 hex chars, or abbreviated >= 7 hex chars).
        if (7...64).contains(firstLine.count),
           firstLine.unicodeScalars.allSatisfy({ Self.isASCIIHexDigit($0) }) {
            return (String(firstLine.prefix(7)).lowercased(), true)
        }

        return (nil, false)
    }

    public static func parseGitDirPointer(
        _ contents: String,
        relativeTo checkoutRoot: String
    ) -> String? {
        guard let firstLine = contents
            .split(whereSeparator: \.isNewline)
            .map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
            .first(where: { !$0.isEmpty }) else {
            return nil
        }

        guard firstLine.lowercased().hasPrefix("gitdir:") else { return nil }
        let rawTarget = firstLine.dropFirst("gitdir:".count)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawTarget.isEmpty,
              !rawTarget.contains("\0"),
              rawTarget.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
            return nil
        }

        let resolved: String
        if rawTarget.hasPrefix("/") {
            resolved = URL(fileURLWithPath: rawTarget).standardizedFileURL.path
        } else {
            let baseURL = URL(fileURLWithPath: checkoutRoot, isDirectory: true)
            resolved = URL(fileURLWithPath: rawTarget, relativeTo: baseURL).standardizedFileURL.path
        }

        guard resolved.hasPrefix("/"), resolved != "/" else { return nil }
        return resolved
    }

    public static func detectAgentHint(forPaths paths: [String]) -> String? {
        let componentSets = paths.map { path -> [String] in
            URL(fileURLWithPath: path).pathComponents.map { $0.lowercased() }
        }

        // Prioritize explicit Agent workspaces before generic `.worktrees`.
        for components in componentSets {
            if components.contains(".codex") { return "Codex" }
            if components.contains(".claude") { return "Claude Code" }
            if components.contains(".t3") { return "T3 Code" }
            if components.contains(".cursor") { return "Cursor" }
        }

        for components in componentSets {
            if components.contains(".worktrees") { return "Worktrees" }
        }

        return nil
    }

    private func resolvePrimaryCheckout(
        checkoutRoot: String,
        dotGitDirectory: String,
        workingDirectory: String
    ) -> GitCheckoutAttribution {
        let headContents = readBoundedRegularFile(atPath: dotGitDirectory + "/HEAD")
        let parsedHead: (branchName: String?, isDetachedHead: Bool) = headContents.map(Self.parseHEADContents)
            ?? (branchName: nil, isDetachedHead: false)
        let repoName = URL(fileURLWithPath: checkoutRoot).lastPathComponent
        let agentHint = Self.detectAgentHint(forPaths: [checkoutRoot, workingDirectory])

        return GitCheckoutAttribution(
            repoName: repoName,
            branchName: parsedHead.branchName,
            rootPath: checkoutRoot,
            redactedRootPath: LocalPortPathRedactor.redact(checkoutRoot, homeDirectory: homeDirectory),
            isWorktree: false,
            worktreeName: nil,
            primaryRepoPath: checkoutRoot,
            agentHint: agentHint,
            isDetachedHead: parsedHead.isDetachedHead
        )
    }

    private func resolveGitFileCheckout(
        checkoutRoot: String,
        dotGitFile: String,
        workingDirectory: String
    ) -> GitCheckoutAttribution? {
        guard let pointerContents = readBoundedRegularFile(atPath: dotGitFile),
              let gitDir = Self.parseGitDirPointer(pointerContents, relativeTo: checkoutRoot) else {
            return nil
        }

        // Verify gitdir is an actual directory (never a symlink) before reading HEAD.
        guard let gitDirStat = lstatInfo(atPath: gitDir),
              isDirectory(gitDirStat) else {
            return nil
        }

        let headContents = readBoundedRegularFile(atPath: gitDir + "/HEAD")
        let parsedHead: (branchName: String?, isDetachedHead: Bool) = headContents.map(Self.parseHEADContents)
            ?? (branchName: nil, isDetachedHead: false)
        let checkoutBasename = URL(fileURLWithPath: checkoutRoot).lastPathComponent

        if let worktreeInfo = extractWorktreeInfo(fromGitDir: gitDir, checkoutBasename: checkoutBasename) {
            let agentHint = Self.detectAgentHint(
                forPaths: [checkoutRoot, workingDirectory, gitDir]
            )
            return GitCheckoutAttribution(
                repoName: worktreeInfo.repoName,
                branchName: parsedHead.branchName,
                rootPath: checkoutRoot,
                redactedRootPath: LocalPortPathRedactor.redact(checkoutRoot, homeDirectory: homeDirectory),
                isWorktree: true,
                worktreeName: worktreeInfo.worktreeName,
                primaryRepoPath: worktreeInfo.primaryRepoPath,
                agentHint: agentHint,
                isDetachedHead: parsedHead.isDetachedHead
            )
        }

        // Non-worktree `.git` file (e.g., git submodule or `--separate-git-dir`).
        let agentHint = Self.detectAgentHint(forPaths: [checkoutRoot, workingDirectory])
        return GitCheckoutAttribution(
            repoName: checkoutBasename,
            branchName: parsedHead.branchName,
            rootPath: checkoutRoot,
            redactedRootPath: LocalPortPathRedactor.redact(checkoutRoot, homeDirectory: homeDirectory),
            isWorktree: false,
            worktreeName: nil,
            primaryRepoPath: checkoutRoot,
            agentHint: agentHint,
            isDetachedHead: parsedHead.isDetachedHead
        )
    }

    private struct WorktreePathInfo {
        let repoName: String
        let worktreeName: String
        let primaryRepoPath: String
    }

    private func extractWorktreeInfo(
        fromGitDir gitDir: String,
        checkoutBasename: String
    ) -> WorktreePathInfo? {
        let components = URL(fileURLWithPath: gitDir).pathComponents
        if let worktreesIndex = components.lastIndex(of: "worktrees"),
           worktreesIndex >= 1,
           worktreesIndex + 1 < components.count {
            let worktreeComponents = components[(worktreesIndex + 1)...]
            let worktreeName = worktreeComponents.joined(separator: "/")
            let commonDirComponents = Array(components[..<worktreesIndex])
            let commonGitDir = rebuildPath(from: commonDirComponents)
            if let commonStat = lstatInfo(atPath: commonGitDir), isDirectory(commonStat) {
                let (repoName, primaryRepoPath) = deriveRepoIdentity(
                    fromCommonGitDir: commonGitDir,
                    fallbackName: checkoutBasename
                )
                return WorktreePathInfo(
                    repoName: repoName,
                    worktreeName: worktreeName,
                    primaryRepoPath: primaryRepoPath
                )
            }
        }

        // Fallback: check `<gitdir>/commondir` (standard Git worktree metadata file).
        if let commonRel = readBoundedRegularFile(atPath: gitDir + "/commondir")?
            .split(whereSeparator: \.isNewline)
            .first
            .map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }),
           !commonRel.isEmpty {
            let baseURL = URL(fileURLWithPath: gitDir, isDirectory: true)
            let commonGitDir = URL(fileURLWithPath: commonRel, relativeTo: baseURL)
                .standardizedFileURL.path
            if let commonStat = lstatInfo(atPath: commonGitDir), isDirectory(commonStat) {
                let (repoName, primaryRepoPath) = deriveRepoIdentity(
                    fromCommonGitDir: commonGitDir,
                    fallbackName: checkoutBasename
                )
                let worktreeName = URL(fileURLWithPath: gitDir).lastPathComponent
                return WorktreePathInfo(
                    repoName: repoName,
                    worktreeName: worktreeName.isEmpty ? checkoutBasename : worktreeName,
                    primaryRepoPath: primaryRepoPath
                )
            }
        }

        return nil
    }

    private func deriveRepoIdentity(
        fromCommonGitDir commonGitDir: String,
        fallbackName: String
    ) -> (repoName: String, primaryRepoPath: String) {
        let url = URL(fileURLWithPath: commonGitDir)
        let lastComponent = url.lastPathComponent
        if lastComponent == ".git" {
            let parent = url.deletingLastPathComponent().path
            let parentName = URL(fileURLWithPath: parent).lastPathComponent
            let name = (parentName.isEmpty || parentName == "/") ? fallbackName : parentName
            return (name, parent)
        }
        if lastComponent.hasSuffix(".git"), lastComponent.count > 4 {
            let bareName = String(lastComponent.dropLast(4))
            return (bareName, commonGitDir)
        }
        let name = (lastComponent.isEmpty || lastComponent == "/") ? fallbackName : lastComponent
        return (name, commonGitDir)
    }

    private func readBoundedRegularFile(atPath path: String) -> String? {
        let fd = path.withCString { Darwin.open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK) }
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }

        var info = stat()
        guard fstat(fd, &info) == 0,
              isRegularFile(info),
              info.st_size >= 0,
              info.st_size <= Self.maxMetadataFileBytes else {
            return nil
        }

        let targetBytes = min(Int(info.st_size), Self.maxMetadataFileBytes)
        if targetBytes == 0 { return "" }

        var buffer = [UInt8](repeating: 0, count: targetBytes)
        var totalRead = 0
        while totalRead < targetBytes {
            let count = buffer.withUnsafeMutableBytes { rawBuffer -> Int in
                guard let base = rawBuffer.baseAddress else { return -1 }
                return Darwin.read(fd, base.advanced(by: totalRead), targetBytes - totalRead)
            }
            if count > 0 {
                totalRead += count
            } else if count == 0 {
                break
            } else if errno == EINTR {
                continue
            } else {
                return nil
            }
        }

        return String(decoding: buffer.prefix(totalRead), as: UTF8.self)
    }

    private func lstatInfo(atPath path: String) -> stat? {
        var info = stat()
        let result = path.withCString { Darwin.lstat($0, &info) }
        return result == 0 ? info : nil
    }

    private func isDirectory(_ info: stat) -> Bool {
        (info.st_mode & S_IFMT) == S_IFDIR
    }

    private func isRegularFile(_ info: stat) -> Bool {
        (info.st_mode & S_IFMT) == S_IFREG
    }

    private func isSymlink(_ info: stat) -> Bool {
        (info.st_mode & S_IFMT) == S_IFLNK
    }

    private func lexicalNormalize(_ path: String) -> String {
        var normalized = path
        while normalized.count > 1 && normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        return normalized
    }

    private func parentDirectory(of path: String) -> String {
        guard path != "/" else { return "/" }
        guard let lastSlash = path.lastIndex(of: "/") else { return "/" }
        if lastSlash == path.startIndex {
            return "/"
        }
        return String(path[..<lastSlash])
    }

    private func rebuildPath(from components: [String]) -> String {
        guard !components.isEmpty else { return "/" }
        var result = ""
        for component in components {
            if component == "/" {
                if result.isEmpty { result = "/" }
            } else if result == "/" {
                result += component
            } else if result.isEmpty {
                result = "/" + component
            } else {
                result += "/" + component
            }
        }
        return result.isEmpty ? "/" : result
    }

    private static func isASCIIHexDigit(_ scalar: UnicodeScalar) -> Bool {
        let value = scalar.value
        return (48...57).contains(value)      // 0-9
            || (65...70).contains(value)      // A-F
            || (97...102).contains(value)     // a-f
    }
}

/// Pure native Darwin TCP listening port and Git worktree scanner.
/// Never spawns external `lsof`, `ps`, or `git` subprocesses.
public struct LocalPortRadarScanner: Sendable {
    public struct RawListeningSocket: Equatable, Hashable, Sendable {
        public let port: Int
        public let bindAddress: String
        public let addressFamily: LocalPortAddressFamily

        public init(
            port: Int,
            bindAddress: String,
            addressFamily: LocalPortAddressFamily
        ) {
            self.port = port
            self.bindAddress = bindAddress
            self.addressFamily = addressFamily
        }
    }

    /// Lightweight count-only summary of current TCP `LISTEN` sockets, skipping
    /// executable-path, working-directory, and Git worktree filesystem lookups.
    public struct ListeningPortSummary: Equatable, Sendable {
        public let capturedAt: Date
        public let uniquePortCount: Int
        public let endpointCount: Int
        public let lanExposedCount: Int

        public init(
            capturedAt: Date = Date(),
            uniquePortCount: Int,
            endpointCount: Int = 0,
            lanExposedCount: Int = 0
        ) {
            self.capturedAt = capturedAt
            self.uniquePortCount = max(0, uniquePortCount)
            self.endpointCount = max(0, endpointCount)
            self.lanExposedCount = max(0, lanExposedCount)
        }
    }

    private let homeDirectory: URL
    private let gitResolver: GitWorktreeResolver

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        maxGitParentLevels: Int = GitWorktreeResolver.defaultMaxParentLevels
    ) {
        let standardizedHome = homeDirectory.standardizedFileURL
        self.homeDirectory = standardizedHome
        self.gitResolver = GitWorktreeResolver(
            maxParentLevels: maxGitParentLevels,
            homeDirectory: standardizedHome
        )
    }

    /// Runs native Darwin port discovery asynchronously off `MainActor`.
    public func scanAsync(currentUserOnly: Bool = true) async -> LocalPortRadarSnapshot {
        let scanner = self
        return await Task.detached(priority: .utility) {
            scanner.scan(currentUserOnly: currentUserOnly)
        }.value
    }

    /// Runs a lightweight socket-only listening port summary probe off `MainActor`.
    /// Produces the exact same `uniquePortCount` and `lanExposedCount` as `scanAsync`
    /// without reading process paths, working directories, or `.git` metadata.
    public func scanListeningSummaryAsync(currentUserOnly: Bool = true) async -> ListeningPortSummary {
        let scanner = self
        return await Task.detached(priority: .utility) {
            scanner.scanListeningSummary(currentUserOnly: currentUserOnly)
        }.value
    }

    /// Synchronously counts unique listening TCP ports and LAN-exposed endpoints
    /// for the current user without performing working-directory or Git lookups.
    public func scanListeningSummary(currentUserOnly: Bool = true) -> ListeningPortSummary {
        let targetUID = UInt32(getuid())
        let pids = Self.allProcessIDs()
        var uniquePorts = Set<Int>()
        var endpointCount = 0
        var lanExposedCount = 0

        for pid in pids where pid > 0 {
            guard let bsd = Self.bsdInfo(pid: pid) else { continue }
            let ownerUID = UInt32(bsd.pbi_uid)
            if currentUserOnly, ownerUID != targetUID {
                continue
            }

            let sockets = Self.listeningSockets(forPID: pid)
            guard !sockets.isEmpty else { continue }

            for socket in sockets {
                uniquePorts.insert(socket.port)
                endpointCount += 1
                if LocalPortBindingScope.classify(address: socket.bindAddress).isExposedToLAN {
                    lanExposedCount += 1
                }
            }
        }

        return ListeningPortSummary(
            capturedAt: Date(),
            uniquePortCount: uniquePorts.count,
            endpointCount: endpointCount,
            lanExposedCount: lanExposedCount
        )
    }

    /// Synchronously enumerates current-user listening TCP sockets and reverse-attributes
    /// each process's working directory to its Git repository or worktree.
    public func scan(currentUserOnly: Bool = true) -> LocalPortRadarSnapshot {
        let targetUID = UInt32(getuid())
        let pids = Self.allProcessIDs()
        var inspectedProcessCount = 0
        var entries: [ListeningPortEntry] = []
        var gitCache: [String: GitCheckoutAttribution?] = [:]

        for pid in pids where pid > 0 {
            guard let bsd = Self.bsdInfo(pid: pid) else { continue }
            let ownerUID = UInt32(bsd.pbi_uid)
            if currentUserOnly, ownerUID != targetUID {
                continue
            }
            inspectedProcessCount += 1

            let sockets = Self.listeningSockets(forPID: pid)
            guard !sockets.isEmpty else { continue }

            let executablePath = Self.executablePath(pid: pid)
            let processName = Self.processName(pid: pid, executablePath: executablePath)
            let workingDirectory = Self.workingDirectory(forPID: pid)

            let attribution: GitCheckoutAttribution?
            if let workingDirectory {
                if let cached = gitCache[workingDirectory] {
                    attribution = cached
                } else {
                    let resolved = gitResolver.resolve(workingDirectory: workingDirectory)
                    gitCache[workingDirectory] = resolved
                    attribution = resolved
                }
            } else {
                attribution = nil
            }

            let parentPID = Int32(bitPattern: bsd.pbi_ppid)
            for socket in sockets {
                entries.append(
                    ListeningPortEntry(
                        port: socket.port,
                        bindAddress: socket.bindAddress,
                        addressFamily: socket.addressFamily,
                        pid: pid,
                        parentPID: parentPID,
                        processName: processName,
                        executablePath: executablePath,
                        ownerUserID: ownerUID,
                        startSeconds: bsd.pbi_start_tvsec,
                        startMicroseconds: bsd.pbi_start_tvusec,
                        workingDirectory: workingDirectory,
                        gitAttribution: attribution,
                        homeDirectory: homeDirectory
                    )
                )
            }
        }

        return Self.buildSnapshot(
            from: entries,
            inspectedProcessCount: inspectedProcessCount
        )
    }

    /// Builds a normalized snapshot with deterministic ordering, conflict grouping,
    /// and summary diagnostics.
    public static func buildSnapshot(
        from entries: [ListeningPortEntry],
        inspectedProcessCount: Int = 0,
        capturedAt: Date = Date()
    ) -> LocalPortRadarSnapshot {
        let conflicts = PortConflictGroup.detect(from: entries)
        let diagnostic = makeDiagnostic(entries: entries, conflicts: conflicts)
        return LocalPortRadarSnapshot(
            capturedAt: capturedAt,
            entries: entries,
            conflictGroups: conflicts,
            inspectedProcessCount: inspectedProcessCount,
            diagnostic: diagnostic
        )
    }

    /// Reads the current working directory (`pvi_cdir.vip_path`) of a process via
    /// `proc_pidinfo(PROC_PIDVNODEPATHINFO)` using bounded safe C-string decoding.
    public static func workingDirectory(forPID pid: Int32) -> String? {
        guard pid > 0 else { return nil }
        var vnodeInfo = proc_vnodepathinfo()
        let expectedSize = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        let copied = withUnsafeMutablePointer(to: &vnodeInfo) { pointer in
            proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, pointer, expectedSize)
        }
        guard copied == expectedSize else { return nil }
        return decodeFixedCString(vnodeInfo.pvi_cdir.vip_path)
    }

    /// Enumerates all TCP sockets in `TSI_S_LISTEN` state owned by `pid` using
    /// `PROC_PIDLISTFDS` + `PROC_PIDFDSOCKETINFO` (IPv4 and IPv6).
    public static func listeningSockets(forPID pid: Int32) -> [RawListeningSocket] {
        guard pid > 0 else { return [] }

        let estimatedBytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard estimatedBytes > 0 else { return [] }

        let fdStride = MemoryLayout<proc_fdinfo>.stride
        guard fdStride > 0 else { return [] }

        let estimatedCount = Int(estimatedBytes) / fdStride
        let maxFDs = 65_536
        let capacity = min(max(estimatedCount + 32, 32), maxFDs)
        var fdBuffer = [proc_fdinfo](repeating: proc_fdinfo(), count: capacity)

        let bytesReturned = fdBuffer.withUnsafeMutableBytes { rawBytes -> Int32 in
            guard let baseAddress = rawBytes.baseAddress else { return -1 }
            return proc_pidinfo(pid, PROC_PIDLISTFDS, 0, baseAddress, Int32(rawBytes.count))
        }
        guard bytesReturned > 0 else { return [] }

        let fdCount = min(Int(bytesReturned) / fdStride, capacity)
        var seen = Set<RawListeningSocket>()
        var sockets: [RawListeningSocket] = []

        for index in 0..<fdCount {
            let descriptor = fdBuffer[index]
            guard descriptor.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) else { continue }

            var socketInfo = socket_fdinfo()
            let expectedSize = Int32(MemoryLayout<socket_fdinfo>.size)
            let copied = withUnsafeMutablePointer(to: &socketInfo) { pointer in
                proc_pidfdinfo(pid, descriptor.proc_fd, PROC_PIDFDSOCKETINFO, pointer, expectedSize)
            }
            guard copied == expectedSize else { continue }

            let psi = socketInfo.psi
            guard psi.soi_kind == Int32(SOCKINFO_TCP) else { continue }

            let tcp = psi.soi_proto.pri_tcp
            guard tcp.tcpsi_state == TSI_S_LISTEN else { continue }

            let ini = tcp.tcpsi_ini
            let port = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: ini.insi_lport)))
            guard (1...65_535).contains(port) else { continue }

            guard let (address, addressFamily) = extractLocalAddress(
                family: psi.soi_family,
                inSockInfo: ini
            ) else { continue }

            let socket = RawListeningSocket(
                port: port,
                bindAddress: address,
                addressFamily: addressFamily
            )
            if seen.insert(socket).inserted {
                sockets.append(socket)
            }
        }

        return sockets
    }

    private static func extractLocalAddress(
        family: Int32,
        inSockInfo ini: in_sockinfo
    ) -> (address: String, addressFamily: LocalPortAddressFamily)? {
        let hasIPv4 = (ini.insi_vflag & UInt8(INI_IPV4)) != 0
        let hasIPv6 = (ini.insi_vflag & UInt8(INI_IPV6)) != 0

        if family == AF_INET6 || (hasIPv6 && family != AF_INET) {
            var addr6 = ini.insi_laddr.ina_6
            var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            let formatted = withUnsafePointer(to: &addr6) { pointer in
                inet_ntop(AF_INET6, pointer, &buffer, socklen_t(buffer.count))
            }
            guard formatted != nil else { return nil }
            let address = String(cString: buffer)
            let resolvedFamily: LocalPortAddressFamily = (hasIPv4 && hasIPv6) ? .dualStack : .ipv6
            return (address, resolvedFamily)
        }

        if family == AF_INET || hasIPv4 {
            var addr4 = ini.insi_laddr.ina_46.i46a_addr4
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            let formatted = withUnsafePointer(to: &addr4) { pointer in
                inet_ntop(AF_INET, pointer, &buffer, socklen_t(buffer.count))
            }
            guard formatted != nil else { return nil }
            return (String(cString: buffer), .ipv4)
        }

        return nil
    }

    static func allProcessIDs() -> [Int32] {
        let estimatedCount = proc_listallpids(nil, 0)
        guard estimatedCount > 0 else { return [] }

        var capacity = max(Int(estimatedCount) + 64, 256)
        let maximumCapacity = 65_536
        while capacity <= maximumCapacity {
            var buffer = [pid_t](repeating: 0, count: capacity)
            let returnedCount = buffer.withUnsafeMutableBytes { bytes in
                proc_listallpids(bytes.baseAddress, Int32(bytes.count))
            }
            guard returnedCount >= 0 else { return [] }
            if Int(returnedCount) < capacity || capacity == maximumCapacity {
                let validCount = min(Int(returnedCount), capacity)
                var pids: [Int32] = []
                pids.reserveCapacity(validCount)
                for index in 0..<validCount where buffer[index] > 0 {
                    pids.append(Int32(buffer[index]))
                }
                return pids
            }
            capacity = min(capacity * 2, maximumCapacity)
        }
        return []
    }

    static func bsdInfo(pid: Int32) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let expectedSize = Int32(MemoryLayout<proc_bsdinfo>.size)
        let copied = withUnsafeMutablePointer(to: &info) { pointer in
            proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, pointer, expectedSize)
        }
        guard copied == expectedSize, info.pbi_pid == UInt32(bitPattern: pid) else { return nil }
        return info
    }

    static func executablePath(pid: Int32) -> String? {
        withUnsafeTemporaryAllocation(of: CChar.self, capacity: Int(MAXPATHLEN) * 4) { buffer in
            guard let baseAddress = buffer.baseAddress else { return nil }
            let length = proc_pidpath(pid, baseAddress, UInt32(buffer.count))
            guard length > 0 else { return nil }
            baseAddress[min(Int(length), buffer.count - 1)] = 0
            let decoded = String(cString: baseAddress)
            return decoded.isEmpty ? nil : decoded
        }
    }

    static func processName(pid: Int32, executablePath: String?) -> String {
        let reportedName: String? = withUnsafeTemporaryAllocation(of: CChar.self, capacity: 1_024) { buffer in
            guard let baseAddress = buffer.baseAddress else { return nil }
            let length = proc_name(pid, baseAddress, UInt32(buffer.count))
            guard length > 0 else { return nil }
            baseAddress[min(Int(length), buffer.count - 1)] = 0
            let trimmed = String(cString: baseAddress).trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        let execBasename: String? = executablePath.flatMap { path in
            let last = URL(fileURLWithPath: path).lastPathComponent
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return last.isEmpty ? nil : last
        }

        if let reportedName {
            if let execBasename,
               execBasename.count > reportedName.count,
               execBasename.hasPrefix(reportedName) {
                return CleanNestText.stripControlCharacters(execBasename.prefix(128))
            }
            return CleanNestText.stripControlCharacters(reportedName.prefix(128))
        }
        if let execBasename {
            return CleanNestText.stripControlCharacters(execBasename.prefix(128))
        }
        return CoreText.format("进程 %@", "\(pid)")
    }

    private static func decodeFixedCString<T>(_ tuple: T) -> String? {
        withUnsafeBytes(of: tuple) { rawBuffer -> String? in
            let bytes = rawBuffer.bindMemory(to: UInt8.self)
            let length = bytes.firstIndex(of: 0) ?? bytes.count
            guard length > 0 else { return nil }
            let decoded = String(decoding: bytes.prefix(length), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return decoded.isEmpty ? nil : decoded
        }
    }

    private static func makeDiagnostic(
        entries: [ListeningPortEntry],
        conflicts: [PortConflictGroup]
    ) -> String {
        guard !entries.isEmpty else {
            return "当前用户进程未发现正在监听的 TCP 端口。"
        }
        let lanCount = entries.filter(\.isExposedToLAN).count
        let worktreeCount = entries.filter(\.isGitWorktree).count
        var fragments: [String] = [CoreText.format("发现 %@ 条 TCP 监听", "\(entries.count)")]
        if worktreeCount > 0 {
            fragments.append(CoreText.format("%@ 条来自 Git Worktree", "\(worktreeCount)"))
        }
        if lanCount > 0 {
            fragments.append(CoreText.format("%@ 条暴露于局域网", "\(lanCount)"))
        }
        if !conflicts.isEmpty {
            fragments.append(CoreText.format("%@ 个端口存在多进程共用", "\(conflicts.count)"))
        }
        return fragments.joined(separator: "，") + "。"
    }
}
