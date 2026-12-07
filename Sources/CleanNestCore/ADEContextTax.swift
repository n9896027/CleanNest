import CryptoKit
import Darwin
import Foundation

// MARK: - Limits & Constants

/// Hardcoded safety and budget constants for `ADEContextTaxScanner`.
public struct ADEContextTaxLimits: Equatable, Sendable {
    public static let maximumPromptFileBytes: Int64 = 1_048_576
    public static let maximumFrontmatterProbeBytes = 16_384
    public static let maximumSkillHashBytes: Int64 = 1_048_576
    public static let maximumSkillsPerRoot = 512
    public static let maximumBots = 64
    public static let memoryByteBudget: Int64 = 6_144
    public static let memoryEntryBudget = 25
    public static let frontmatterByteBudget = 1_024

    public static let tokenMethod = "ascii_div4_plus_non_ascii_scalars"

    public init() {}
}

// MARK: - Public DTOs

public enum ADEHarness: String, Codable, CaseIterable, Hashable, Sendable {
    case claudeCode
    case codex
    case gemini
    case pi
    case orcaBot
}

public enum ADEPromptRole: String, Codable, Hashable, Sendable {
    case globalInstructions
    case botSoul
    case botMemory
}

public enum ADEFindingReason: String, Codable, Hashable, Sendable {
    case exceedsReadLimit
    case unreadable
    case notRegularFile
    case deniedByPrivacyPolicy
    case unterminatedFrontmatter
    case memoryOverByteBudget
    case memoryOverEntryBudget
    case frontmatterOverBudget
    case brokenLink
    case linkOutOfScope
}

public struct ADEPromptFileTax: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let harness: ADEHarness
    public let role: ADEPromptRole
    public let ownerName: String?
    public let path: String
    public let byteCount: Int64
    public let lineCount: Int?
    public let approximateTokens: Int?
    public let memoryEntryCount: Int?
    public let evidence: AuditEvidenceLevel
    public let reasons: [ADEFindingReason]

    public init(
        id: String,
        harness: ADEHarness,
        role: ADEPromptRole,
        ownerName: String?,
        path: String,
        byteCount: Int64,
        lineCount: Int?,
        approximateTokens: Int?,
        memoryEntryCount: Int?,
        evidence: AuditEvidenceLevel,
        reasons: [ADEFindingReason]
    ) {
        self.id = id
        self.harness = harness
        self.role = role
        self.ownerName = ownerName
        self.path = path
        self.byteCount = max(0, byteCount)
        self.lineCount = lineCount
        self.approximateTokens = approximateTokens
        self.memoryEntryCount = memoryEntryCount
        self.evidence = evidence
        self.reasons = reasons
    }
}

public enum ADESkillInstallForm: String, Codable, Hashable, Sendable {
    case symlink
    case hardCopy
}

public enum ADESkillSyncState: String, Codable, Hashable, Sendable {
    case single
    case linkedInSync
    case duplicateHardCopyInSync
    case driftedHardCopy
    case divergentCopies
    case brokenOrOutOfScopeLink
}

public struct ADESkillTax: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let rootName: String
    public let directoryName: String
    public let displayName: String
    public let path: String
    public let installForm: ADESkillInstallForm
    public let frontmatterBytes: Int?
    public let skillFileBytes: Int64?
    public let sha256Prefix: String?
    public let syncState: ADESkillSyncState
    public let evidence: AuditEvidenceLevel
    public let reasons: [ADEFindingReason]

    public init(
        id: String,
        rootName: String,
        directoryName: String,
        displayName: String,
        path: String,
        installForm: ADESkillInstallForm,
        frontmatterBytes: Int?,
        skillFileBytes: Int64?,
        sha256Prefix: String?,
        syncState: ADESkillSyncState,
        evidence: AuditEvidenceLevel,
        reasons: [ADEFindingReason]
    ) {
        self.id = id
        self.rootName = rootName
        self.directoryName = directoryName
        self.displayName = displayName
        self.path = path
        self.installForm = installForm
        self.frontmatterBytes = frontmatterBytes
        self.skillFileBytes = skillFileBytes
        self.sha256Prefix = sha256Prefix
        self.syncState = syncState
        self.evidence = evidence
        self.reasons = reasons
    }
}

public struct ADESkillRootSummary: Codable, Hashable, Identifiable, Sendable {
    public var id: String { rootName }
    public let rootName: String
    public let exists: Bool
    public let skillCount: Int
    public let frontmatterBytes: Int64

    public init(
        rootName: String,
        exists: Bool,
        skillCount: Int,
        frontmatterBytes: Int64
    ) {
        self.rootName = rootName
        self.exists = exists
        self.skillCount = max(0, skillCount)
        self.frontmatterBytes = max(0, frontmatterBytes)
    }
}

public struct ADEContextTaxReport: Codable, Equatable, Sendable {
    public let capturedAt: Date
    public let promptFiles: [ADEPromptFileTax]
    public let skills: [ADESkillTax]
    public let residentPromptBytes: Int64
    public let residentFrontmatterBytes: Int64
    public let approximateResidentTokens: Int
    public let tokenMethod: String
    public let isPartial: Bool
    public let unreadableCount: Int
    public let skillRoots: [ADESkillRootSummary]

    public init(
        capturedAt: Date,
        promptFiles: [ADEPromptFileTax],
        skills: [ADESkillTax],
        residentPromptBytes: Int64,
        residentFrontmatterBytes: Int64,
        approximateResidentTokens: Int,
        tokenMethod: String = ADEContextTaxLimits.tokenMethod,
        isPartial: Bool,
        unreadableCount: Int,
        skillRoots: [ADESkillRootSummary] = []
    ) {
        self.capturedAt = capturedAt
        self.promptFiles = promptFiles
        self.skills = skills
        self.residentPromptBytes = max(0, residentPromptBytes)
        self.residentFrontmatterBytes = max(0, residentFrontmatterBytes)
        self.approximateResidentTokens = max(0, approximateResidentTokens)
        self.tokenMethod = tokenMethod
        self.isPartial = isPartial
        self.unreadableCount = max(0, unreadableCount)
        self.skillRoots = skillRoots
    }
}

// MARK: - Bounded File Reader (Sole File Open Entrypoint)

internal enum ADEFileReadOutcome: Equatable, Sendable {
    case read(bytesSeen: Int64, fileBytes: Int64)
    case absent
    case denied
    case outOfScope
    case unreadable(Int32)
    case notRegularFile
    case oversized(Int64)
}

internal enum ADEBoundedFileReader {
    private static let chunkBytes = 65_536

    /// Sole file opening entrypoint for ADE context-tax scanning:
    /// 1. Validates `url.lastPathComponent` against `allowedLeafNames`.
    /// 2. Enforces `PrivacyPathDenylist` on both raw and resolved paths.
    /// 3. Enforces component-level containment inside `realHome`.
    /// 4. Requires `lstat` regular file + `open(O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)`
    ///    + `fstat` regular file & identical `(st_dev, st_ino)`.
    /// 5. Streams in 64 KiB manually allocated chunks cleared with `memset_s` before deallocation.
    static func scan(
        _ url: URL,
        allowedLeafNames: Set<String>,
        realHome: String,
        limit: Int64,
        consume: (UnsafeRawBufferPointer) -> Void
    ) -> ADEFileReadOutcome {
        let leafName = url.lastPathComponent
        guard allowedLeafNames.contains(leafName) else {
            return .denied
        }

        if PrivacyPathDenylist.isDenied(url) {
            return .denied
        }

        let parentPath = url.deletingLastPathComponent().path
        let realParent: String
        switch resolveRealPath(parentPath) {
        case .resolved(let resolved):
            realParent = resolved
        case .absent:
            return .absent
        case .notFollowable:
            return .notRegularFile
        case .unreadable(let err):
            return .unreadable(err)
        }

        let resolvedPath = realParent == "/" ? "/\(leafName)" : "\(realParent)/\(leafName)"
        let resolvedURL = URL(fileURLWithPath: resolvedPath)

        if PrivacyPathDenylist.isDenied(resolvedURL) {
            return .denied
        }
        guard isPathWithinBoundary(resolvedPath, boundary: realHome) else {
            return .outOfScope
        }

        var lst = stat()
        let lstatRes = resolvedPath.withCString { Darwin.lstat($0, &lst) }
        if lstatRes != 0 {
            let err = errno
            if err == ENOENT || err == ENOTDIR {
                return .absent
            }
            return .unreadable(err)
        }

        guard (lst.st_mode & S_IFMT) == S_IFREG else {
            return .notRegularFile
        }

        let fd = resolvedPath.withCString { cPath in
            Darwin.open(cPath, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        }
        if fd < 0 {
            let err = errno
            if err == ELOOP {
                return .notRegularFile
            }
            if err == ENOENT || err == ENOTDIR {
                return .absent
            }
            return .unreadable(err)
        }
        defer { Darwin.close(fd) }

        var fst = stat()
        if Darwin.fstat(fd, &fst) != 0 {
            return .unreadable(errno)
        }
        guard (fst.st_mode & S_IFMT) == S_IFREG,
              fst.st_dev == lst.st_dev,
              fst.st_ino == lst.st_ino else {
            return .notRegularFile
        }

        let fileBytes = max(0, Int64(fst.st_size))
        if fileBytes > limit {
            return .oversized(fileBytes)
        }

        let buffer = UnsafeMutableRawPointer.allocate(byteCount: chunkBytes, alignment: 1)
        defer {
            _ = Darwin.memset_s(buffer, chunkBytes, 0, chunkBytes)
            buffer.deallocate()
        }

        var bytesSeen: Int64 = 0
        while true {
            let remainingAllowance = limit - bytesSeen
            // Allow reading up to `remainingAllowance + 1` bytes to detect live growth beyond `limit`.
            let maxReadNow = Int(min(Int64(chunkBytes), max(Int64(1), remainingAllowance + 1)))
            let n = Darwin.read(fd, buffer, maxReadNow)
            if n > 0 {
                let count = Int64(n)
                bytesSeen += count
                if bytesSeen > limit {
                    return .oversized(max(fileBytes, bytesSeen))
                }
                consume(UnsafeRawBufferPointer(start: buffer, count: Int(n)))
            } else if n == 0 {
                return .read(bytesSeen: bytesSeen, fileBytes: max(fileBytes, bytesSeen))
            } else {
                let err = errno
                if err == EINTR {
                    continue
                }
                return .unreadable(err)
            }
        }
    }

    private enum RealPathResult {
        case resolved(String)
        case absent
        case notFollowable
        case unreadable(Int32)
    }

    private static func resolveRealPath(_ path: String) -> RealPathResult {
        guard let cResolved = path.withCString({ Darwin.realpath($0, nil) }) else {
            let err = errno
            if err == ENOENT || err == ENOTDIR {
                return .absent
            }
            if err == ELOOP {
                return .notFollowable
            }
            return .unreadable(err)
        }
        defer { Darwin.free(cResolved) }
        return .resolved(stripTrailingSlash(String(cString: cResolved)))
    }

    internal static func isPathWithinBoundary(_ candidate: String, boundary: String) -> Bool {
        let normCandidate = stripTrailingSlash(candidate)
        let normBoundary = stripTrailingSlash(boundary)
        if normBoundary == "/" {
            return normCandidate.hasPrefix("/")
        }
        return normCandidate == normBoundary || normCandidate.hasPrefix(normBoundary + "/")
    }

    internal static func stripTrailingSlash(_ path: String) -> String {
        var result = path
        while result.count > 1, result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }
}

// MARK: - Scanner

/// Strictly read-only scanner for always-loaded agent instruction files,
/// Orca bot SOUL/MEMORY budgets, skill frontmatter budgets, and cross-root skill drift.
public struct ADEContextTaxScanner: Sendable {
    private static let globalInstructionSpecs: [(harness: ADEHarness, relativePath: String, leafName: String)] = [
        (.claudeCode, ".claude/CLAUDE.md", "CLAUDE.md"),
        (.codex, ".codex/AGENTS.md", "AGENTS.md"),
        (.gemini, ".gemini/GEMINI.md", "GEMINI.md"),
        (.pi, ".pi/agent/AGENTS.md", "AGENTS.md")
    ]

    private static let skillRootSpecs: [(rootName: String, relativePath: String)] = [
        ("mirasim", ".mirasim/skills"),
        ("agents", ".agents/skills"),
        ("claude", ".claude/skills"),
        ("codex", ".codex/skills")
    ]

    private static let maximumSymlinkHops = 16

    public let homeDirectory: URL
    private let now: @Sendable () -> Date

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.now = now
    }

    public func scan() async -> ADEContextTaxReport {
        if Task.isCancelled {
            return ADEContextTaxReport(
                capturedAt: now(),
                promptFiles: [],
                skills: [],
                residentPromptBytes: 0,
                residentFrontmatterBytes: 0,
                approximateResidentTokens: 0,
                tokenMethod: ADEContextTaxLimits.tokenMethod,
                isPartial: true,
                unreadableCount: 0,
                skillRoots: Self.skillRootSpecs.map {
                    ADESkillRootSummary(rootName: $0.rootName, exists: false, skillCount: 0, frontmatterBytes: 0)
                }
            )
        }

        let realHome = Self.resolveRealHomePath(homeDirectory)
        var promptFiles: [ADEPromptFileTax] = []
        var isPartial = false
        var unreadableCount = 0

        // 1. Scan 4 global harness instruction files.
        for spec in Self.globalInstructionSpecs {
            if Task.isCancelled {
                isPartial = true
                break
            }
            let fileURL = homeDirectory.appendingPathComponent(spec.relativePath, isDirectory: false)
            if let entry = scanPromptFile(
                url: fileURL,
                allowedLeafNames: [spec.leafName],
                harness: spec.harness,
                role: .globalInstructions,
                ownerName: nil,
                realHome: realHome,
                unreadableCount: &unreadableCount
            ) {
                promptFiles.append(entry)
            }
        }

        // 2. Scan Orca bots SOUL.md & MEMORY.md.
        if !Task.isCancelled {
            let botsPartial = scanOrcaBots(
                realHome: realHome,
                promptFiles: &promptFiles,
                unreadableCount: &unreadableCount
            )
            if botsPartial {
                isPartial = true
            }
        } else {
            isPartial = true
        }

        // 3. Scan 4 skill roots & compute cross-root sync states.
        var rawSkillEntries: [RawSkillScanEntry] = []
        var rootExistence: [String: Bool] = [:]
        for spec in Self.skillRootSpecs {
            rootExistence[spec.rootName] = false
        }

        if !Task.isCancelled {
            let skillsPartial = scanSkillRoots(
                realHome: realHome,
                rawEntries: &rawSkillEntries,
                rootExistence: &rootExistence,
                unreadableCount: &unreadableCount
            )
            if skillsPartial {
                isPartial = true
            }
        } else {
            isPartial = true
        }

        if unreadableCount > 0 {
            isPartial = true
        }

        let finalizedSkills = Self.resolveSkillSyncStates(rawSkillEntries)

        // Build per-root summaries in canonical fixed order.
        var skillCountByRoot: [String: Int] = [:]
        var frontmatterBytesByRoot: [String: Int64] = [:]
        var verifiedFrontmatterTokens = 0

        for (skill, frontmatterTokens) in finalizedSkills {
            skillCountByRoot[skill.rootName, default: 0] += 1
            if skill.evidence == .verified, let fmBytes = skill.frontmatterBytes {
                frontmatterBytesByRoot[skill.rootName, default: 0] += Int64(fmBytes)
                verifiedFrontmatterTokens += frontmatterTokens ?? 0
            }
        }

        let skillRoots: [ADESkillRootSummary] = Self.skillRootSpecs.map { spec in
            let exists = rootExistence[spec.rootName] ?? false
            return ADESkillRootSummary(
                rootName: spec.rootName,
                exists: exists,
                skillCount: skillCountByRoot[spec.rootName] ?? 0,
                frontmatterBytes: frontmatterBytesByRoot[spec.rootName] ?? 0
            )
        }

        let skills = finalizedSkills.map(\.skill)

        var residentPromptBytes: Int64 = 0
        var verifiedPromptTokens = 0
        for prompt in promptFiles where prompt.evidence == .verified {
            residentPromptBytes += prompt.byteCount
            verifiedPromptTokens += prompt.approximateTokens ?? 0
        }

        let residentFrontmatterBytes = skillRoots.reduce(Int64(0)) { $0 + $1.frontmatterBytes }
        let approximateResidentTokens = verifiedPromptTokens + verifiedFrontmatterTokens

        return ADEContextTaxReport(
            capturedAt: now(),
            promptFiles: promptFiles,
            skills: skills,
            residentPromptBytes: residentPromptBytes,
            residentFrontmatterBytes: residentFrontmatterBytes,
            approximateResidentTokens: approximateResidentTokens,
            tokenMethod: ADEContextTaxLimits.tokenMethod,
            isPartial: isPartial,
            unreadableCount: unreadableCount,
            skillRoots: skillRoots
        )
    }

    // MARK: - Prompt File Scanning

    private func scanPromptFile(
        url: URL,
        allowedLeafNames: Set<String>,
        harness: ADEHarness,
        role: ADEPromptRole,
        ownerName: String?,
        realHome: String,
        unreadableCount: inout Int
    ) -> ADEPromptFileTax? {
        let id: String
        if let ownerName {
            id = "\(harness.rawValue)/\(role.rawValue)/\(ownerName)"
        } else {
            id = "\(harness.rawValue)/\(role.rawValue)"
        }

        var counter = StreamingPromptCounter(countMemoryEntries: role == .botMemory)
        let outcome = ADEBoundedFileReader.scan(
            url,
            allowedLeafNames: allowedLeafNames,
            realHome: realHome,
            limit: ADEContextTaxLimits.maximumPromptFileBytes
        ) { chunk in
            counter.consume(chunk)
        }

        switch outcome {
        case .absent:
            return nil

        case .read(let bytesSeen, _):
            var reasons: [ADEFindingReason] = []
            if role == .botMemory {
                if bytesSeen > ADEContextTaxLimits.memoryByteBudget {
                    reasons.append(.memoryOverByteBudget)
                }
                if counter.memoryEntryCount > ADEContextTaxLimits.memoryEntryBudget {
                    reasons.append(.memoryOverEntryBudget)
                }
            }
            return ADEPromptFileTax(
                id: id,
                harness: harness,
                role: role,
                ownerName: ownerName,
                path: url.path,
                byteCount: bytesSeen,
                lineCount: counter.lineCount,
                approximateTokens: counter.approximateTokens,
                memoryEntryCount: role == .botMemory ? counter.memoryEntryCount : nil,
                evidence: .verified,
                reasons: reasons
            )

        case .oversized(let fileBytes):
            return ADEPromptFileTax(
                id: id,
                harness: harness,
                role: role,
                ownerName: ownerName,
                path: url.path,
                byteCount: fileBytes,
                lineCount: nil,
                approximateTokens: nil,
                memoryEntryCount: nil,
                evidence: .uncertain,
                reasons: [.exceedsReadLimit]
            )

        case .unreadable:
            unreadableCount += 1
            return ADEPromptFileTax(
                id: id,
                harness: harness,
                role: role,
                ownerName: ownerName,
                path: url.path,
                byteCount: Self.lstatSizeOrZero(atPath: url.path),
                lineCount: nil,
                approximateTokens: nil,
                memoryEntryCount: nil,
                evidence: .uncertain,
                reasons: [.unreadable]
            )

        case .notRegularFile:
            return ADEPromptFileTax(
                id: id,
                harness: harness,
                role: role,
                ownerName: ownerName,
                path: url.path,
                byteCount: 0,
                lineCount: nil,
                approximateTokens: nil,
                memoryEntryCount: nil,
                evidence: .uncertain,
                reasons: [.notRegularFile]
            )

        case .denied:
            return ADEPromptFileTax(
                id: id,
                harness: harness,
                role: role,
                ownerName: ownerName,
                path: url.path,
                byteCount: 0,
                lineCount: nil,
                approximateTokens: nil,
                memoryEntryCount: nil,
                evidence: .uncertain,
                reasons: [.deniedByPrivacyPolicy]
            )

        case .outOfScope:
            return ADEPromptFileTax(
                id: id,
                harness: harness,
                role: role,
                ownerName: ownerName,
                path: url.path,
                byteCount: 0,
                lineCount: nil,
                approximateTokens: nil,
                memoryEntryCount: nil,
                evidence: .uncertain,
                reasons: [.linkOutOfScope]
            )
        }
    }

    // MARK: - Orca Bots Scanning

    private func scanOrcaBots(
        realHome: String,
        promptFiles: inout [ADEPromptFileTax],
        unreadableCount: inout Int
    ) -> Bool {
        let orcaDirPath = homeDirectory.appendingPathComponent(".orca", isDirectory: true).path
        switch Self.resolveScopedDirectory(atPath: orcaDirPath, realHome: realHome) {
        case .validDirectory:
            break
        case .unreadable:
            unreadableCount += 1
            return true
        case .absent, .denied, .broken, .outOfScope:
            return false
        }

        let botsDirURL = homeDirectory.appendingPathComponent(".orca/bots", isDirectory: true)
        let realBotsPath: String
        switch Self.resolveScopedDirectory(atPath: botsDirURL.path, realHome: realHome) {
        case .validDirectory(let resolved):
            realBotsPath = resolved
        case .unreadable:
            unreadableCount += 1
            return true
        case .absent, .denied, .broken, .outOfScope:
            return false
        }

        let children: [String]
        switch Self.listDirectNonHiddenChildren(atPath: realBotsPath) {
        case .entries(let names):
            children = names
        case .absent:
            return false
        case .unreadable:
            unreadableCount += 1
            return true
        }

        var isPartial = false
        var validBotNames: [String] = []
        for childName in children {
            if Task.isCancelled {
                return true
            }
            let childPath = realBotsPath == "/" ? "/\(childName)" : "\(realBotsPath)/\(childName)"
            switch Self.resolveScopedDirectory(atPath: childPath, realHome: realHome) {
            case .validDirectory:
                validBotNames.append(childName)
            case .unreadable:
                unreadableCount += 1
                isPartial = true
            case .absent, .denied, .broken, .outOfScope:
                break
            }
        }

        validBotNames.sort()
        if validBotNames.count > ADEContextTaxLimits.maximumBots {
            isPartial = true
            validBotNames = Array(validBotNames.prefix(ADEContextTaxLimits.maximumBots))
        }

        for botName in validBotNames {
            if Task.isCancelled {
                return true
            }
            let sanitizedOwner = Self.sanitizeDisplayText(botName, maximumLength: 80)
            let botDirURL = botsDirURL.appendingPathComponent(botName, isDirectory: true)

            let soulURL = botDirURL.appendingPathComponent("SOUL.md", isDirectory: false)
            if let soulTax = scanPromptFile(
                url: soulURL,
                allowedLeafNames: ["SOUL.md"],
                harness: .orcaBot,
                role: .botSoul,
                ownerName: sanitizedOwner,
                realHome: realHome,
                unreadableCount: &unreadableCount
            ) {
                promptFiles.append(soulTax)
            }

            let memoryURL = botDirURL.appendingPathComponent("MEMORY.md", isDirectory: false)
            if let memoryTax = scanPromptFile(
                url: memoryURL,
                allowedLeafNames: ["MEMORY.md"],
                harness: .orcaBot,
                role: .botMemory,
                ownerName: sanitizedOwner,
                realHome: realHome,
                unreadableCount: &unreadableCount
            ) {
                promptFiles.append(memoryTax)
            }
        }

        return isPartial
    }

    // MARK: - Skill Roots Scanning

    private struct RawSkillScanEntry {
        let rootName: String
        let directoryName: String
        let displayName: String
        let path: String
        let installForm: ADESkillInstallForm
        let resolvedDirectoryPath: String?
        let isBrokenOrOutOfScopeLink: Bool
        let frontmatterBytes: Int?
        let frontmatterTokens: Int?
        let skillFileBytes: Int64?
        let sha256Prefix: String?
        let baseEvidence: AuditEvidenceLevel
        let reasons: [ADEFindingReason]
    }

    private func scanSkillRoots(
        realHome: String,
        rawEntries: inout [RawSkillScanEntry],
        rootExistence: inout [String: Bool],
        unreadableCount: inout Int
    ) -> Bool {
        var isPartial = false

        for spec in Self.skillRootSpecs {
            if Task.isCancelled {
                return true
            }
            let rootURL = homeDirectory.appendingPathComponent(spec.relativePath, isDirectory: true)
            let realRootPath: String
            switch Self.resolveScopedDirectory(atPath: rootURL.path, realHome: realHome) {
            case .validDirectory(let resolved):
                realRootPath = resolved
            case .unreadable:
                rootExistence[spec.rootName] = false
                unreadableCount += 1
                isPartial = true
                continue
            case .absent, .denied, .broken, .outOfScope:
                rootExistence[spec.rootName] = false
                continue
            }

            rootExistence[spec.rootName] = true
            let childNames: [String]
            switch Self.listDirectNonHiddenChildren(atPath: realRootPath) {
            case .entries(let names):
                childNames = names
            case .absent:
                continue
            case .unreadable:
                unreadableCount += 1
                isPartial = true
                continue
            }

            var candidateEntries: [(name: String, installForm: ADESkillInstallForm, childPath: String)] = []
            for name in childNames {
                let childPath = realRootPath == "/" ? "/\(name)" : "\(realRootPath)/\(name)"
                var st = stat()
                if childPath.withCString({ Darwin.lstat($0, &st) }) != 0 {
                    let err = errno
                    if err != ENOENT && err != ENOTDIR {
                        unreadableCount += 1
                        isPartial = true
                    }
                    continue
                }
                let fileType = st.st_mode & S_IFMT
                if fileType == S_IFDIR {
                    candidateEntries.append((name: name, installForm: .hardCopy, childPath: childPath))
                } else if fileType == S_IFLNK {
                    candidateEntries.append((name: name, installForm: .symlink, childPath: childPath))
                }
                // Regular files and other entry types directly under a skill root are ignored.
            }

            candidateEntries.sort { $0.name < $1.name }
            if candidateEntries.count > ADEContextTaxLimits.maximumSkillsPerRoot {
                isPartial = true
                candidateEntries = Array(candidateEntries.prefix(ADEContextTaxLimits.maximumSkillsPerRoot))
            }

            for candidate in candidateEntries {
                if Task.isCancelled {
                    return true
                }

                let logicalSkillDirURL = rootURL.appendingPathComponent(candidate.name, isDirectory: true)
                let logicalSkillFileURL = logicalSkillDirURL.appendingPathComponent("SKILL.md", isDirectory: false)
                let fallbackDisplayName = Self.sanitizeDisplayText(candidate.name, maximumLength: 80)

                if candidate.installForm == .symlink {
                    switch Self.resolveScopedDirectory(atPath: candidate.childPath, realHome: realHome) {
                    case .denied:
                        rawEntries.append(
                            RawSkillScanEntry(
                                rootName: spec.rootName,
                                directoryName: candidate.name,
                                displayName: fallbackDisplayName,
                                path: logicalSkillFileURL.path,
                                installForm: .symlink,
                                resolvedDirectoryPath: nil,
                                isBrokenOrOutOfScopeLink: true,
                                frontmatterBytes: nil,
                                frontmatterTokens: nil,
                                skillFileBytes: nil,
                                sha256Prefix: nil,
                                baseEvidence: .uncertain,
                                reasons: [.deniedByPrivacyPolicy]
                            )
                        )
                        continue

                    case .broken, .absent:
                        rawEntries.append(
                            RawSkillScanEntry(
                                rootName: spec.rootName,
                                directoryName: candidate.name,
                                displayName: fallbackDisplayName,
                                path: logicalSkillFileURL.path,
                                installForm: .symlink,
                                resolvedDirectoryPath: nil,
                                isBrokenOrOutOfScopeLink: true,
                                frontmatterBytes: nil,
                                frontmatterTokens: nil,
                                skillFileBytes: nil,
                                sha256Prefix: nil,
                                baseEvidence: .uncertain,
                                reasons: [.brokenLink]
                            )
                        )
                        continue

                    case .unreadable:
                        unreadableCount += 1
                        isPartial = true
                        rawEntries.append(
                            RawSkillScanEntry(
                                rootName: spec.rootName,
                                directoryName: candidate.name,
                                displayName: fallbackDisplayName,
                                path: logicalSkillFileURL.path,
                                installForm: .symlink,
                                resolvedDirectoryPath: nil,
                                isBrokenOrOutOfScopeLink: false,
                                frontmatterBytes: nil,
                                frontmatterTokens: nil,
                                skillFileBytes: nil,
                                sha256Prefix: nil,
                                baseEvidence: .uncertain,
                                reasons: [.unreadable]
                            )
                        )
                        continue

                    case .outOfScope:
                        rawEntries.append(
                            RawSkillScanEntry(
                                rootName: spec.rootName,
                                directoryName: candidate.name,
                                displayName: fallbackDisplayName,
                                path: logicalSkillFileURL.path,
                                installForm: .symlink,
                                resolvedDirectoryPath: nil,
                                isBrokenOrOutOfScopeLink: true,
                                frontmatterBytes: nil,
                                frontmatterTokens: nil,
                                skillFileBytes: nil,
                                sha256Prefix: nil,
                                baseEvidence: .uncertain,
                                reasons: [.linkOutOfScope]
                            )
                        )
                        continue

                    case .validDirectory(let resolvedDirPath):
                        if let entry = scanSingleSkillFile(
                            rootName: spec.rootName,
                            directoryName: candidate.name,
                            logicalSkillFileURL: logicalSkillFileURL,
                            installForm: .symlink,
                            resolvedDirectoryPath: ADEBoundedFileReader.stripTrailingSlash(resolvedDirPath),
                            realHome: realHome,
                            unreadableCount: &unreadableCount
                        ) {
                            rawEntries.append(entry)
                        }
                    }
                } else {
                    if Self.isComponentDeniedByPolicy(candidate.name)
                        || PrivacyPathDenylist.isDenied(URL(fileURLWithPath: candidate.childPath)) {
                        rawEntries.append(
                            RawSkillScanEntry(
                                rootName: spec.rootName,
                                directoryName: candidate.name,
                                displayName: fallbackDisplayName,
                                path: logicalSkillFileURL.path,
                                installForm: .hardCopy,
                                resolvedDirectoryPath: nil,
                                isBrokenOrOutOfScopeLink: false,
                                frontmatterBytes: nil,
                                frontmatterTokens: nil,
                                skillFileBytes: nil,
                                sha256Prefix: nil,
                                baseEvidence: .uncertain,
                                reasons: [.deniedByPrivacyPolicy]
                            )
                        )
                        continue
                    }

                    if let entry = scanSingleSkillFile(
                        rootName: spec.rootName,
                        directoryName: candidate.name,
                        logicalSkillFileURL: logicalSkillFileURL,
                        installForm: .hardCopy,
                        resolvedDirectoryPath: ADEBoundedFileReader.stripTrailingSlash(candidate.childPath),
                        realHome: realHome,
                        unreadableCount: &unreadableCount
                    ) {
                        rawEntries.append(entry)
                    }
                }
            }
        }

        return isPartial
    }

    private func scanSingleSkillFile(
        rootName: String,
        directoryName: String,
        logicalSkillFileURL: URL,
        installForm: ADESkillInstallForm,
        resolvedDirectoryPath: String,
        realHome: String,
        unreadableCount: inout Int
    ) -> RawSkillScanEntry? {
        let fallbackDisplayName = Self.sanitizeDisplayText(directoryName, maximumLength: 80)
        let probeCapacity = ADEContextTaxLimits.maximumFrontmatterProbeBytes
        let probeBuffer = UnsafeMutableRawPointer.allocate(byteCount: probeCapacity, alignment: 1)
        defer {
            _ = Darwin.memset_s(probeBuffer, probeCapacity, 0, probeCapacity)
            probeBuffer.deallocate()
        }

        var probeLength = 0
        var hasher = SHA256()

        let outcome = ADEBoundedFileReader.scan(
            logicalSkillFileURL,
            allowedLeafNames: ["SKILL.md"],
            realHome: realHome,
            limit: ADEContextTaxLimits.maximumSkillHashBytes
        ) { chunk in
            hasher.update(bufferPointer: chunk)
            if probeLength < probeCapacity, let base = chunk.baseAddress {
                let copyCount = min(chunk.count, probeCapacity - probeLength)
                if copyCount > 0 {
                    (probeBuffer + probeLength).copyMemory(from: base, byteCount: copyCount)
                    probeLength += copyCount
                }
            }
        }

        switch outcome {
        case .absent:
            return nil

        case .read(let bytesSeen, _):
            let digest = hasher.finalize()
            let sha256Prefix = Self.hexPrefix12(digest)
            let probeView = UnsafeRawBufferPointer(start: probeBuffer, count: probeLength)
            let fmResult = Self.parseFrontmatter(
                probeView,
                fallbackDisplayName: fallbackDisplayName
            )

            switch fmResult {
            case .none:
                return RawSkillScanEntry(
                    rootName: rootName,
                    directoryName: directoryName,
                    displayName: fallbackDisplayName,
                    path: logicalSkillFileURL.path,
                    installForm: installForm,
                    resolvedDirectoryPath: resolvedDirectoryPath,
                    isBrokenOrOutOfScopeLink: false,
                    frontmatterBytes: 0,
                    frontmatterTokens: 0,
                    skillFileBytes: bytesSeen,
                    sha256Prefix: sha256Prefix,
                    baseEvidence: .verified,
                    reasons: []
                )

            case .valid(let bytes, let tokens, let displayName):
                var reasons: [ADEFindingReason] = []
                if bytes > ADEContextTaxLimits.frontmatterByteBudget {
                    reasons.append(.frontmatterOverBudget)
                }
                return RawSkillScanEntry(
                    rootName: rootName,
                    directoryName: directoryName,
                    displayName: displayName,
                    path: logicalSkillFileURL.path,
                    installForm: installForm,
                    resolvedDirectoryPath: resolvedDirectoryPath,
                    isBrokenOrOutOfScopeLink: false,
                    frontmatterBytes: bytes,
                    frontmatterTokens: tokens,
                    skillFileBytes: bytesSeen,
                    sha256Prefix: sha256Prefix,
                    baseEvidence: .verified,
                    reasons: reasons
                )

            case .unterminated:
                return RawSkillScanEntry(
                    rootName: rootName,
                    directoryName: directoryName,
                    displayName: fallbackDisplayName,
                    path: logicalSkillFileURL.path,
                    installForm: installForm,
                    resolvedDirectoryPath: resolvedDirectoryPath,
                    isBrokenOrOutOfScopeLink: false,
                    frontmatterBytes: nil,
                    frontmatterTokens: nil,
                    skillFileBytes: bytesSeen,
                    sha256Prefix: sha256Prefix,
                    baseEvidence: .uncertain,
                    reasons: [.unterminatedFrontmatter]
                )
            }

        case .oversized(let fileBytes):
            return RawSkillScanEntry(
                rootName: rootName,
                directoryName: directoryName,
                displayName: fallbackDisplayName,
                path: logicalSkillFileURL.path,
                installForm: installForm,
                resolvedDirectoryPath: resolvedDirectoryPath,
                isBrokenOrOutOfScopeLink: false,
                frontmatterBytes: nil,
                frontmatterTokens: nil,
                skillFileBytes: fileBytes,
                sha256Prefix: nil,
                baseEvidence: .uncertain,
                reasons: [.exceedsReadLimit]
            )

        case .unreadable:
            unreadableCount += 1
            return RawSkillScanEntry(
                rootName: rootName,
                directoryName: directoryName,
                displayName: fallbackDisplayName,
                path: logicalSkillFileURL.path,
                installForm: installForm,
                resolvedDirectoryPath: resolvedDirectoryPath,
                isBrokenOrOutOfScopeLink: false,
                frontmatterBytes: nil,
                frontmatterTokens: nil,
                skillFileBytes: nil,
                sha256Prefix: nil,
                baseEvidence: .uncertain,
                reasons: [.unreadable]
            )

        case .notRegularFile:
            return RawSkillScanEntry(
                rootName: rootName,
                directoryName: directoryName,
                displayName: fallbackDisplayName,
                path: logicalSkillFileURL.path,
                installForm: installForm,
                resolvedDirectoryPath: resolvedDirectoryPath,
                isBrokenOrOutOfScopeLink: false,
                frontmatterBytes: nil,
                frontmatterTokens: nil,
                skillFileBytes: nil,
                sha256Prefix: nil,
                baseEvidence: .uncertain,
                reasons: [.notRegularFile]
            )

        case .denied:
            return RawSkillScanEntry(
                rootName: rootName,
                directoryName: directoryName,
                displayName: fallbackDisplayName,
                path: logicalSkillFileURL.path,
                installForm: installForm,
                resolvedDirectoryPath: resolvedDirectoryPath,
                isBrokenOrOutOfScopeLink: false,
                frontmatterBytes: nil,
                frontmatterTokens: nil,
                skillFileBytes: nil,
                sha256Prefix: nil,
                baseEvidence: .uncertain,
                reasons: [.deniedByPrivacyPolicy]
            )

        case .outOfScope:
            return RawSkillScanEntry(
                rootName: rootName,
                directoryName: directoryName,
                displayName: fallbackDisplayName,
                path: logicalSkillFileURL.path,
                installForm: installForm,
                resolvedDirectoryPath: resolvedDirectoryPath,
                isBrokenOrOutOfScopeLink: false,
                frontmatterBytes: nil,
                frontmatterTokens: nil,
                skillFileBytes: nil,
                sha256Prefix: nil,
                baseEvidence: .uncertain,
                reasons: [.linkOutOfScope]
            )
        }
    }

    // MARK: - Sync State Grouping

    private static func resolveSkillSyncStates(
        _ entries: [RawSkillScanEntry]
    ) -> [(skill: ADESkillTax, frontmatterTokens: Int?)] {
        var indicesByDirectoryName: [String: [Int]] = [:]
        for (index, entry) in entries.enumerated() {
            indicesByDirectoryName[entry.directoryName, default: []].append(index)
        }

        var syncStates = Array(repeating: ADESkillSyncState.single, count: entries.count)
        var evidences = entries.map(\.baseEvidence)

        for (_, groupIndices) in indicesByDirectoryName {
            var usableIndices: [Int] = []
            for idx in groupIndices {
                if entries[idx].isBrokenOrOutOfScopeLink {
                    syncStates[idx] = .brokenOrOutOfScopeLink
                    evidences[idx] = .uncertain
                } else {
                    usableIndices.append(idx)
                }
            }

            if usableIndices.count <= 1 {
                for idx in usableIndices {
                    syncStates[idx] = .single
                }
                continue
            }

            let symlinkIndices = usableIndices.filter { entries[$0].installForm == .symlink }
            let hardCopyIndices = usableIndices.filter { entries[$0].installForm == .hardCopy }

            if hardCopyIndices.isEmpty {
                let allSymlinksValid = symlinkIndices.allSatisfy { idx in
                    let p = entries[idx].resolvedDirectoryPath
                    let h = entries[idx].sha256Prefix
                    return (p?.isEmpty == false) && (h?.isEmpty == false)
                }
                let targets = Set(symlinkIndices.compactMap { entries[$0].resolvedDirectoryPath })
                let hashes = Set(symlinkIndices.compactMap { entries[$0].sha256Prefix })
                if allSymlinksValid && targets.count == 1 && hashes.count == 1 {
                    for idx in symlinkIndices {
                        syncStates[idx] = .linkedInSync
                    }
                } else {
                    for idx in symlinkIndices {
                        syncStates[idx] = .divergentCopies
                        evidences[idx] = .uncertain
                    }
                }
            } else if !symlinkIndices.isEmpty {
                let allSymlinksValid = symlinkIndices.allSatisfy { idx in
                    let p = entries[idx].resolvedDirectoryPath
                    let h = entries[idx].sha256Prefix
                    return (p?.isEmpty == false) && (h?.isEmpty == false)
                }
                let targets = Set(symlinkIndices.compactMap { entries[$0].resolvedDirectoryPath })
                let canonicalHashes = Set(symlinkIndices.compactMap { entries[$0].sha256Prefix })

                if allSymlinksValid,
                   targets.count == 1,
                   canonicalHashes.count == 1,
                   let canonicalTarget = targets.first,
                   let canonicalHash = canonicalHashes.first {
                    for idx in symlinkIndices {
                        syncStates[idx] = .linkedInSync
                    }
                    for idx in hardCopyIndices {
                        let resolvedDir = entries[idx].resolvedDirectoryPath
                        if resolvedDir == canonicalTarget {
                            // Canonical real source directory targeted by symlinks is itself linked in sync.
                            if entries[idx].sha256Prefix == canonicalHash {
                                syncStates[idx] = .linkedInSync
                            } else {
                                syncStates[idx] = .divergentCopies
                                evidences[idx] = .uncertain
                            }
                        } else if let copyHash = entries[idx].sha256Prefix, !copyHash.isEmpty {
                            // Separate hard copy at a different canonical path.
                            syncStates[idx] = (copyHash == canonicalHash)
                                ? .duplicateHardCopyInSync
                                : .driftedHardCopy
                        } else {
                            syncStates[idx] = .divergentCopies
                            evidences[idx] = .uncertain
                        }
                    }
                } else {
                    for idx in usableIndices {
                        syncStates[idx] = .divergentCopies
                        evidences[idx] = .uncertain
                    }
                }
            } else {
                // All usable entries are hard copies.
                let allHaveHashes = hardCopyIndices.allSatisfy {
                    entries[$0].sha256Prefix?.isEmpty == false
                }
                let uniqueHashes = Set(hardCopyIndices.compactMap { entries[$0].sha256Prefix })
                if allHaveHashes && uniqueHashes.count == 1 {
                    for idx in hardCopyIndices {
                        syncStates[idx] = .duplicateHardCopyInSync
                    }
                } else {
                    for idx in hardCopyIndices {
                        syncStates[idx] = .divergentCopies
                        evidences[idx] = .uncertain
                    }
                }
            }
        }

        return entries.enumerated().map { idx, raw in
            let skill = ADESkillTax(
                id: "\(raw.rootName)/\(raw.directoryName)",
                rootName: raw.rootName,
                directoryName: raw.directoryName,
                displayName: raw.displayName,
                path: raw.path,
                installForm: raw.installForm,
                frontmatterBytes: raw.frontmatterBytes,
                skillFileBytes: raw.skillFileBytes,
                sha256Prefix: raw.sha256Prefix,
                syncState: syncStates[idx],
                evidence: evidences[idx],
                reasons: raw.reasons
            )
            return (skill: skill, frontmatterTokens: raw.frontmatterTokens)
        }
    }

    // MARK: - Streaming Prompt Byte Counter

    private struct StreamingPromptCounter {
        private enum MemoryLineState {
            case fileStartBOM(matched: Int)
            case lineStart
            case sawLeadingDash
            case inLine
        }

        let countMemoryEntries: Bool
        private(set) var totalBytes: Int64 = 0
        private(set) var asciiBytes: Int64 = 0
        private(set) var nonAsciiScalars: Int64 = 0
        private(set) var newlineCount: Int = 0
        private(set) var lastByteWasNewline: Bool = false
        private(set) var memoryEntryCount: Int = 0
        private var memoryState: MemoryLineState = .fileStartBOM(matched: 0)

        init(countMemoryEntries: Bool) {
            self.countMemoryEntries = countMemoryEntries
        }

        var lineCount: Int {
            if totalBytes == 0 {
                return 0
            }
            return lastByteWasNewline ? newlineCount : (newlineCount + 1)
        }

        var approximateTokens: Int {
            let asciiPart = (asciiBytes + 3) / 4
            return Int(asciiPart + nonAsciiScalars)
        }

        mutating func consume(_ buffer: UnsafeRawBufferPointer) {
            let bytes = buffer.bindMemory(to: UInt8.self)
            for byte in bytes {
                totalBytes += 1
                if byte < 0x80 {
                    asciiBytes += 1
                } else if byte >= 0xC0 {
                    nonAsciiScalars += 1
                }

                if byte == 0x0A {
                    newlineCount += 1
                    lastByteWasNewline = true
                } else {
                    lastByteWasNewline = false
                }

                if countMemoryEntries {
                    advanceMemoryState(with: byte)
                }
            }
        }

        private mutating func advanceMemoryState(with byte: UInt8) {
            switch memoryState {
            case .fileStartBOM(let matched):
                if matched == 0 && byte == 0xEF {
                    memoryState = .fileStartBOM(matched: 1)
                    return
                } else if matched == 1 && byte == 0xBB {
                    memoryState = .fileStartBOM(matched: 2)
                    return
                } else if matched == 2 && byte == 0xBF {
                    memoryState = .lineStart
                    return
                } else if matched > 0 {
                    // Not a valid BOM; non-ASCII byte cannot be `'-'`.
                    memoryState = (byte == 0x0A) ? .lineStart : .inLine
                    return
                }
                // `matched == 0` and not 0xEF: fall through to `.lineStart`.
                if byte == 0x2D {
                    memoryState = .sawLeadingDash
                } else if byte == 0x0A {
                    memoryState = .lineStart
                } else {
                    memoryState = .inLine
                }

            case .lineStart:
                if byte == 0x2D {
                    memoryState = .sawLeadingDash
                } else if byte == 0x0A {
                    memoryState = .lineStart
                } else {
                    memoryState = .inLine
                }

            case .sawLeadingDash:
                if byte == 0x20 {
                    memoryEntryCount += 1
                    memoryState = .inLine
                } else if byte == 0x0A {
                    memoryState = .lineStart
                } else {
                    memoryState = .inLine
                }

            case .inLine:
                if byte == 0x0A {
                    memoryState = .lineStart
                }
            }
        }
    }

    // MARK: - Byte-Level Frontmatter Parser

    private enum FrontmatterParseResult {
        case none
        case valid(bytes: Int, tokens: Int, displayName: String)
        case unterminated
    }

    private static func parseFrontmatter(
        _ buffer: UnsafeRawBufferPointer,
        fallbackDisplayName: String
    ) -> FrontmatterParseResult {
        let bytes = buffer.bindMemory(to: UInt8.self)
        let count = bytes.count
        guard count > 0 else {
            return .none
        }

        // Skip optional UTF-8 BOM (EF BB BF).
        var index = 0
        if count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF {
            index = 3
        }
        guard index < count else {
            return .none
        }

        let frontmatterStart = index

        // Read first line and require exact `---` (ignoring trailing `\r`).
        let (firstContentEnd, firstLineEnd) = nextLineBounds(in: bytes, from: index)
        guard isExactDelimiter(bytes, start: index, end: firstContentEnd, byte: 0x2D) else {
            return .none
        }

        index = firstLineEnd
        var extractedName: String?

        while index < count {
            let lineStart = index
            let (contentEnd, lineEnd) = nextLineBounds(in: bytes, from: lineStart)

            // Closing delimiter: exact `---` (0x2D) or `...` (0x2E).
            if isExactDelimiter(bytes, start: lineStart, end: contentEnd, byte: 0x2D)
                || isExactDelimiter(bytes, start: lineStart, end: contentEnd, byte: 0x2E) {
                let fmByteLength = lineEnd - frontmatterStart
                let fmTokens = approximateTokensForSlice(bytes, start: frontmatterStart, end: lineEnd)
                let finalName = extractedName ?? fallbackDisplayName
                return .valid(bytes: fmByteLength, tokens: fmTokens, displayName: finalName)
            }

            // Extract first top-level `name:` scalar within frontmatter only.
            if extractedName == nil,
               let parsed = extractTopLevelNameScalar(bytes, start: lineStart, end: contentEnd) {
                extractedName = parsed
            }

            index = lineEnd
        }

        return .unterminated
    }

    /// Returns `(contentEnd, nextLineStart)` where `contentEnd` strips optional `\r` and `\n`.
    private static func nextLineBounds(
        in bytes: UnsafeBufferPointer<UInt8>,
        from start: Int
    ) -> (contentEnd: Int, lineEnd: Int) {
        let count = bytes.count
        var i = start
        while i < count, bytes[i] != 0x0A {
            i += 1
        }
        let lineEnd = (i < count) ? (i + 1) : count
        var contentEnd = i
        if contentEnd > start, bytes[contentEnd - 1] == 0x0D {
            contentEnd -= 1
        }
        return (contentEnd, lineEnd)
    }

    private static func isExactDelimiter(
        _ bytes: UnsafeBufferPointer<UInt8>,
        start: Int,
        end: Int,
        byte expected: UInt8
    ) -> Bool {
        guard end - start == 3 else { return false }
        return bytes[start] == expected
            && bytes[start + 1] == expected
            && bytes[start + 2] == expected
    }

    private static func extractTopLevelNameScalar(
        _ bytes: UnsafeBufferPointer<UInt8>,
        start: Int,
        end: Int
    ) -> String? {
        // Must start at column 0 with `name:` (0x6E, 0x61, 0x6D, 0x65, 0x3A).
        guard end - start >= 5,
              bytes[start] == 0x6E,
              bytes[start + 1] == 0x61,
              bytes[start + 2] == 0x6D,
              bytes[start + 3] == 0x65,
              bytes[start + 4] == 0x3A else {
            return nil
        }

        let valueStart = start + 5
        guard valueStart < end else { return nil }

        let slice = UnsafeBufferPointer(rebasing: bytes[valueStart..<end])
        let rawValue = String(decoding: slice, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawValue.isEmpty else { return nil }

        let unquoted: String
        if rawValue.count >= 2,
           ((rawValue.hasPrefix("\"") && rawValue.hasSuffix("\""))
            || (rawValue.hasPrefix("'") && rawValue.hasSuffix("'"))) {
            unquoted = String(rawValue.dropFirst().dropLast())
                .trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            unquoted = rawValue
        }

        let sanitized = sanitizeDisplayText(unquoted, maximumLength: 80)
        return sanitized.isEmpty ? nil : sanitized
    }

    private static func approximateTokensForSlice(
        _ bytes: UnsafeBufferPointer<UInt8>,
        start: Int,
        end: Int
    ) -> Int {
        var ascii: Int64 = 0
        var nonAscii: Int64 = 0
        var i = start
        while i < end {
            let b = bytes[i]
            if b < 0x80 {
                ascii += 1
            } else if b >= 0xC0 {
                nonAscii += 1
            }
            i += 1
        }
        return Int((ascii + 3) / 4 + nonAscii)
    }

    // MARK: - Bounded Stepwise Directory Symlink Resolution

    private enum ScopedDirectoryResolution {
        case validDirectory(String)
        case absent
        case unreadable(Int32)
        case denied
        case broken
        case outOfScope
    }

    private enum DirectoryListResult {
        case entries([String])
        case absent
        case unreadable(Int32)
    }

    /// Resolves a directory path or symlink stepwise (max 16 hops, aligned with `PrivacyPathDenylist`):
    /// - Reuses `PrivacyPathDenylist` as the sole privacy denylist truth source at every hop.
    /// - Distinguishes `.absent` (`ENOENT` with no symlink hop) from `.unreadable` (`EACCES`/`EPERM`),
    ///   `.denied`, `.broken` (dangling/cycles/>16 hops/non-dir), and `.outOfScope`.
    /// - Verifies final real directory is within `realHome` (component boundary) and passes `PrivacyPathDenylist`.
    private static func resolveScopedDirectory(
        atPath rawPath: String,
        realHome: String
    ) -> ScopedDirectoryResolution {
        let initialPath = rawPath.hasPrefix("/") ? rawPath : URL(fileURLWithPath: rawPath).standardizedFileURL.path
        var pending = initialPath.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        if pending.contains(where: isComponentDeniedByPolicy) {
            return .denied
        }

        var resolved: [String] = []
        var symlinkHops = 0
        var steps = 0

        while !pending.isEmpty {
            steps += 1
            if steps > 4_096 {
                return .broken
            }

            let component = pending.removeFirst()
            if component.isEmpty || component == "." {
                continue
            }
            if isComponentDeniedByPolicy(component) {
                return .denied
            }
            if component == ".." {
                if !resolved.isEmpty {
                    resolved.removeLast()
                }
                continue
            }

            let candidatePath = resolved.isEmpty ? "/\(component)" : "/\(resolved.joined(separator: "/"))/\(component)"
            var st = stat()
            let lstatRes = candidatePath.withCString { Darwin.lstat($0, &st) }
            if lstatRes != 0 {
                let err = errno
                if err == ENOENT || err == ENOTDIR {
                    return symlinkHops > 0 ? .broken : .absent
                }
                if err == ELOOP {
                    return .broken
                }
                return .unreadable(err)
            }

            let fileType = st.st_mode & S_IFMT
            if fileType == S_IFLNK {
                symlinkHops += 1
                if symlinkHops > maximumSymlinkHops {
                    return .broken
                }
                guard let target = readSymbolicLink(atPath: candidatePath) else {
                    let err = errno
                    if err == EACCES || err == EPERM {
                        return .unreadable(err)
                    }
                    return .broken
                }
                let targetComponents = target.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
                if targetComponents.contains(where: isComponentDeniedByPolicy) {
                    return .denied
                }
                if target.hasPrefix("/") {
                    resolved.removeAll(keepingCapacity: true)
                }
                pending.insert(contentsOf: targetComponents, at: 0)
                continue
            }

            resolved.append(component)
        }

        let finalPath = resolved.isEmpty ? "/" : "/" + resolved.joined(separator: "/")
        if resolved.contains(where: isComponentDeniedByPolicy)
            || PrivacyPathDenylist.isDenied(URL(fileURLWithPath: finalPath)) {
            return .denied
        }

        var finalStat = stat()
        if finalPath.withCString({ Darwin.lstat($0, &finalStat) }) != 0 {
            let err = errno
            if err == ENOENT || err == ENOTDIR {
                return symlinkHops > 0 ? .broken : .absent
            }
            return .unreadable(err)
        }
        guard (finalStat.st_mode & S_IFMT) == S_IFDIR else {
            return .broken
        }

        guard ADEBoundedFileReader.isPathWithinBoundary(finalPath, boundary: realHome) else {
            return .outOfScope
        }

        return .validDirectory(finalPath)
    }

    /// Delegates single-component lexical denylist checks to `PrivacyPathDenylist`
    /// without duplicating any denylist ruleset in this file.
    private static func isComponentDeniedByPolicy(_ component: String) -> Bool {
        if component.isEmpty || component == "/" || component == "." || component == ".." {
            return false
        }
        return PrivacyPathDenylist.isDenied(
            URL(fileURLWithPath: "/__cleannest_lexical_check__/\(component)")
        )
    }

    private static func readSymbolicLink(atPath path: String) -> String? {
        let bufferSize = Int(PATH_MAX) + 1
        var buffer = [CChar](repeating: 0, count: bufferSize)
        let length = path.withCString { cPath in
            buffer.withUnsafeMutableBufferPointer { ptr -> ssize_t in
                guard let base = ptr.baseAddress else { return -1 }
                return Darwin.readlink(cPath, base, bufferSize - 1)
            }
        }
        guard length >= 0, length < bufferSize else {
            return nil
        }
        buffer[length] = 0
        return String(cString: buffer)
    }

    private static func listDirectNonHiddenChildren(atPath dirPath: String) -> DirectoryListResult {
        guard let dir = dirPath.withCString({ Darwin.opendir($0) }) else {
            let err = errno
            if err == ENOENT || err == ENOTDIR {
                return .absent
            }
            return .unreadable(err)
        }
        defer { Darwin.closedir(dir) }

        var names: [String] = []
        while let direntPtr = Darwin.readdir(dir) {
            let nameLength = Int(direntPtr.pointee.d_namlen)
            let name: String = withUnsafeBytes(of: direntPtr.pointee.d_name) { rawBuffer in
                let bounded = min(max(0, nameLength), rawBuffer.count)
                return String(decoding: rawBuffer.prefix(bounded), as: UTF8.self)
            }
            if name.isEmpty || name.hasPrefix(".") {
                continue
            }
            names.append(name)
        }
        return .entries(names)
    }

    private static func resolveRealHomePath(_ url: URL) -> String {
        if let cResolved = url.path.withCString({ Darwin.realpath($0, nil) }) {
            defer { Darwin.free(cResolved) }
            return ADEBoundedFileReader.stripTrailingSlash(String(cString: cResolved))
        }
        return ADEBoundedFileReader.stripTrailingSlash(url.resolvingSymlinksInPath().standardizedFileURL.path)
    }

    private static func lstatSizeOrZero(atPath path: String) -> Int64 {
        var st = stat()
        guard path.withCString({ Darwin.lstat($0, &st) }) == 0 else {
            return 0
        }
        return max(0, Int64(st.st_size))
    }

    private static func hexPrefix12(_ digest: SHA256.Digest) -> String {
        let hexChars: [Character] = Array("0123456789abcdef")
        var result = String()
        result.reserveCapacity(12)
        for byte in digest.prefix(6) {
            result.append(hexChars[Int(byte >> 4)])
            result.append(hexChars[Int(byte & 0x0F)])
        }
        return result
    }

    internal static func sanitizeDisplayText(_ raw: String, maximumLength: Int) -> String {
        var cleaned = String()
        cleaned.reserveCapacity(min(raw.count, maximumLength))
        for scalar in raw.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F {
                continue
            }
            if CharacterSet.controlCharacters.contains(scalar) {
                continue
            }
            cleaned.unicodeScalars.append(scalar)
        }
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= maximumLength {
            return trimmed
        }
        return String(trimmed.prefix(maximumLength))
    }
}
