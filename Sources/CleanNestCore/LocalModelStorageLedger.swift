import Darwin
import Foundation

public enum LocalModelStorageSource: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case ollama
    case huggingFace
    case lmStudio
    case mlxDirectory

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ollama: return "Ollama"
        case .huggingFace: return "Hugging Face"
        case .lmStudio: return "LM Studio"
        case .mlxDirectory: return "MLX 本地目录"
        }
    }
}

public enum LocalModelStorageFormat: String, CaseIterable, Codable, Hashable, Sendable {
    case ollamaManifest
    case safetensors
    case gguf
    case speech

    public var displayName: String {
        switch self {
        case .ollamaManifest: return "Ollama 清单与分层"
        case .safetensors: return "Safetensors / MLX"
        case .gguf: return "GGUF"
        case .speech: return CoreText.format("语音模型")
        }
    }
}

public enum LocalModelStorageLockKind: String, Codable, Hashable, Sendable {
    case runningRuntime
    case configuredInCleanNest
    case configurationReference
    case incompleteReferenceGraph
}

public struct LocalModelStorageLockReason: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let kind: LocalModelStorageLockKind
    public let detail: String

    public var id: String { "\(kind.rawValue)|\(detail)" }

    public init(kind: LocalModelStorageLockKind, detail: String) {
        self.kind = kind
        self.detail = detail
    }
}

public enum LocalModelStorageSortOrder: String, CaseIterable, Codable, Identifiable, Sendable {
    case exclusiveBytes = "独占体积"
    case logicalBytes = "逻辑体积"
    case modifiedAt = "最近修改"

    public var id: String { rawValue }
}

public enum LocalModelStorageSourceFilter: String, CaseIterable, Codable, Identifiable, Sendable {
    case all
    case ollama
    case huggingFace
    case lmStudio
    case mlxDirectory

    public var id: String { rawValue }

    public var source: LocalModelStorageSource? {
        switch self {
        case .all: return nil
        case .ollama: return .ollama
        case .huggingFace: return .huggingFace
        case .lmStudio: return .lmStudio
        case .mlxDirectory: return .mlxDirectory
        }
    }

    public var displayName: String {
        switch self {
        case .all: return "全部来源"
        case .ollama: return "Ollama"
        case .huggingFace: return "Hugging Face"
        case .lmStudio: return "LM Studio"
        case .mlxDirectory: return "MLX"
        }
    }
}

public struct LocalModelStorageQuery: Equatable, Sendable {
    public var searchText: String
    public var sourceFilter: LocalModelStorageSourceFilter
    public var sortOrder: LocalModelStorageSortOrder

    public init(
        searchText: String = "",
        sourceFilter: LocalModelStorageSourceFilter = .all,
        sortOrder: LocalModelStorageSortOrder = .exclusiveBytes
    ) {
        self.searchText = searchText
        self.sourceFilter = sourceFilter
        self.sortOrder = sortOrder
    }

    public func apply(to entries: [LocalModelStorageEntry]) -> [LocalModelStorageEntry] {
        let trimmedQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = entries.filter { entry in
            if let requiredSource = sourceFilter.source, entry.source != requiredSource {
                return false
            }
            guard !trimmedQuery.isEmpty else { return true }
            if entry.displayName.localizedCaseInsensitiveContains(trimmedQuery) { return true }
            if entry.displayLocation.localizedCaseInsensitiveContains(trimmedQuery) { return true }
            if entry.source.displayName.localizedCaseInsensitiveContains(trimmedQuery) { return true }
            if entry.format.displayName.localizedCaseInsensitiveContains(trimmedQuery) { return true }
            if let quant = entry.quantization, quant.localizedCaseInsensitiveContains(trimmedQuery) { return true }
            if let tag = entry.ollamaTag, tag.localizedCaseInsensitiveContains(trimmedQuery) { return true }
            if let repoID = entry.huggingFaceRepoID, repoID.localizedCaseInsensitiveContains(trimmedQuery) { return true }
            return false
        }

        return filtered.sorted { lhs, rhs in
            switch sortOrder {
            case .exclusiveBytes:
                if lhs.exclusiveBytes != rhs.exclusiveBytes {
                    return lhs.exclusiveBytes > rhs.exclusiveBytes
                }
                if lhs.logicalBytes != rhs.logicalBytes {
                    return lhs.logicalBytes > rhs.logicalBytes
                }
            case .logicalBytes:
                if lhs.logicalBytes != rhs.logicalBytes {
                    return lhs.logicalBytes > rhs.logicalBytes
                }
                if lhs.exclusiveBytes != rhs.exclusiveBytes {
                    return lhs.exclusiveBytes > rhs.exclusiveBytes
                }
            case .modifiedAt:
                switch (lhs.modifiedAt, rhs.modifiedAt) {
                case let (l?, r?):
                    if l != r { return l > r }
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    break
                }
                if lhs.exclusiveBytes != rhs.exclusiveBytes {
                    return lhs.exclusiveBytes > rhs.exclusiveBytes
                }
            }
            let cmp = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            if cmp != .orderedSame { return cmp == .orderedAscending }
            return lhs.id < rhs.id
        }
    }
}

public enum OllamaPartialBlobTriageStatus: Equatable, Sendable {
    case eligibleForTrash
    case graphIncomplete
    case notPartialDownload
    case missingTimestamp
    case tooRecent(remainingHours: Int)
    case missingIdentityOrPath
}

public struct LocalModelStorageEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let source: LocalModelStorageSource
    public let format: LocalModelStorageFormat
    public let displayName: String
    public let ollamaTag: String?
    public let huggingFaceRepoID: String?
    public let manifestDigest: String?
    public let displayLocation: String
    public let locationPath: String?
    public let logicalBytes: Int64
    public let exclusiveBytes: Int64
    public let sharedBytes: Int64
    public let sharedLayerCount: Int
    public let quantization: String?
    public let modifiedAt: Date?
    public let lockReasons: [LocalModelStorageLockReason]
    public let canRemoveWithOllamaCLI: Bool

    public init(
        id: String,
        source: LocalModelStorageSource,
        format: LocalModelStorageFormat,
        displayName: String,
        ollamaTag: String? = nil,
        huggingFaceRepoID: String? = nil,
        manifestDigest: String? = nil,
        displayLocation: String,
        locationPath: String? = nil,
        logicalBytes: Int64,
        exclusiveBytes: Int64,
        sharedBytes: Int64 = 0,
        sharedLayerCount: Int = 0,
        quantization: String? = nil,
        modifiedAt: Date? = nil,
        lockReasons: [LocalModelStorageLockReason] = [],
        canRemoveWithOllamaCLI: Bool = false
    ) {
        self.id = id
        self.source = source
        self.format = format
        self.displayName = displayName
        self.ollamaTag = ollamaTag
        self.huggingFaceRepoID = huggingFaceRepoID
        self.manifestDigest = manifestDigest
        self.displayLocation = displayLocation
        self.locationPath = locationPath
        self.logicalBytes = max(0, logicalBytes)
        self.exclusiveBytes = max(0, exclusiveBytes)
        self.sharedBytes = max(0, sharedBytes)
        self.sharedLayerCount = max(0, sharedLayerCount)
        self.quantization = quantization
        self.modifiedAt = modifiedAt
        self.lockReasons = lockReasons
        self.canRemoveWithOllamaCLI = canRemoveWithOllamaCLI
    }

    public var isLocked: Bool { !lockReasons.isEmpty }

    public var canRemoveWithHuggingFaceCLI: Bool {
        guard source == .huggingFace,
              !isLocked,
              let repoID = huggingFaceRepoID else {
            return false
        }
        return LocalModelStorageInspector.isValidHuggingFaceRepoID(repoID)
    }

    public func redactedForPersistence() -> Self {
        Self(
            id: id,
            source: source,
            format: format,
            displayName: displayName,
            ollamaTag: ollamaTag,
            huggingFaceRepoID: huggingFaceRepoID,
            manifestDigest: manifestDigest,
            displayLocation: displayLocation,
            locationPath: nil,
            logicalBytes: logicalBytes,
            exclusiveBytes: exclusiveBytes,
            sharedBytes: sharedBytes,
            sharedLayerCount: sharedLayerCount,
            quantization: quantization,
            modifiedAt: modifiedAt,
            lockReasons: lockReasons,
            canRemoveWithOllamaCLI: canRemoveWithOllamaCLI
        )
    }

    public func replacingLockReasons(
        _ lockReasons: [LocalModelStorageLockReason],
        canRemoveWithOllamaCLI proposedRemoval: Bool? = nil
    ) -> Self {
        let proposed = proposedRemoval ?? canRemoveWithOllamaCLI
        return Self(
            id: id,
            source: source,
            format: format,
            displayName: displayName,
            ollamaTag: ollamaTag,
            huggingFaceRepoID: huggingFaceRepoID,
            manifestDigest: manifestDigest,
            displayLocation: displayLocation,
            locationPath: locationPath,
            logicalBytes: logicalBytes,
            exclusiveBytes: exclusiveBytes,
            sharedBytes: sharedBytes,
            sharedLayerCount: sharedLayerCount,
            quantization: quantization,
            modifiedAt: modifiedAt,
            lockReasons: lockReasons,
            canRemoveWithOllamaCLI: lockReasons.isEmpty && proposed
        )
    }
}

public struct LocalModelOrphanBlob: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let fileName: String
    public let displayLocation: String
    public let filePath: String?
    public let allocatedBytes: Int64
    public let modifiedAt: Date?
    public let isPartialDownload: Bool
    public let fileIdentity: CleanupFileIdentity?

    public init(
        fileName: String,
        displayLocation: String,
        filePath: String? = nil,
        allocatedBytes: Int64,
        modifiedAt: Date? = nil,
        isPartialDownload: Bool,
        fileIdentity: CleanupFileIdentity? = nil
    ) {
        id = fileName
        self.fileName = fileName
        self.displayLocation = displayLocation
        self.filePath = filePath
        self.allocatedBytes = max(0, allocatedBytes)
        self.modifiedAt = modifiedAt
        self.isPartialDownload = isPartialDownload
        self.fileIdentity = fileIdentity
    }

    public func redactedForPersistence() -> Self {
        Self(
            fileName: fileName,
            displayLocation: displayLocation,
            filePath: nil,
            allocatedBytes: allocatedBytes,
            modifiedAt: modifiedAt,
            isPartialDownload: isPartialDownload,
            fileIdentity: nil
        )
    }
}

public struct LocalModelStorageIssue: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let displayLocation: String
    public let message: String

    public init(displayLocation: String, message: String) {
        self.displayLocation = displayLocation
        self.message = message
        id = "\(displayLocation)|\(message)"
    }
}

public struct LocalModelStorageLedgerSnapshot: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let capturedAt: Date
    public let entries: [LocalModelStorageEntry]
    public let orphanBlobs: [LocalModelOrphanBlob]
    public let issues: [LocalModelStorageIssue]
    public let ollamaGraphIsComplete: Bool
    public let totalPhysicalBytes: Int64
    public let cacheReview: LocalModelCacheReview?

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        capturedAt: Date = Date(),
        entries: [LocalModelStorageEntry],
        orphanBlobs: [LocalModelOrphanBlob] = [],
        issues: [LocalModelStorageIssue] = [],
        ollamaGraphIsComplete: Bool = true,
        totalPhysicalBytes: Int64,
        cacheReview: LocalModelCacheReview? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.capturedAt = capturedAt
        self.entries = entries
        self.orphanBlobs = ollamaGraphIsComplete ? orphanBlobs : []
        self.issues = issues
        self.ollamaGraphIsComplete = ollamaGraphIsComplete
        self.cacheReview = cacheReview
        self.totalPhysicalBytes = max(0, totalPhysicalBytes)
    }

    public static let empty = LocalModelStorageLedgerSnapshot(
        capturedAt: .distantPast,
        entries: [],
        orphanBlobs: [],
        issues: [],
        ollamaGraphIsComplete: true,
        totalPhysicalBytes: 0
    )

    public var orphanBlobBytes: Int64 {
        orphanBlobs.reduce(0) { $0 + $1.allocatedBytes }
    }

    public var unlockedExclusiveBytes: Int64 {
        entries.filter { !$0.isLocked }.reduce(0) { $0 + $1.exclusiveBytes }
    }

    public var lockedEntryCount: Int {
        entries.filter(\.isLocked).count
    }

    public func redactedForPersistence() -> Self {
        Self(
            schemaVersion: schemaVersion,
            capturedAt: capturedAt,
            entries: entries.map { $0.redactedForPersistence() },
            orphanBlobs: orphanBlobs.map { $0.redactedForPersistence() },
            issues: issues,
            ollamaGraphIsComplete: ollamaGraphIsComplete,
            totalPhysicalBytes: totalPhysicalBytes
        )
    }

    /// Replaces only `.runningRuntime` locks using a bounded live runtime snapshot.
    /// Configured and reference locks stay as stored. Disk sizes are not rescanned.
    /// Persisted entries usually have no absolute path, so matching uses the display
    /// name, Ollama tag, Hugging Face repo id, and a location path when one is still present.
    public func correlatingLiveRunningRuntimes(
        _ runtimeSnapshot: LocalModelRuntimeSnapshot,
        homeDirectory: URL
    ) -> Self {
        Self(
            schemaVersion: schemaVersion,
            capturedAt: capturedAt,
            entries: entries.map { entry in
                let newLocks = Self.mergedRunningRuntimeLocks(
                    entry: entry,
                    runtimeSnapshot: runtimeSnapshot,
                    homeDirectory: homeDirectory
                )
                return entry.replacingLockReasons(
                    newLocks,
                    canRemoveWithOllamaCLI: Self.canRemoveOllamaEntryWithCLI(
                        entry: entry,
                        lockReasons: newLocks,
                        ollamaGraphIsComplete: ollamaGraphIsComplete
                    )
                )
            },
            orphanBlobs: orphanBlobs,
            issues: issues,
            ollamaGraphIsComplete: ollamaGraphIsComplete,
            totalPhysicalBytes: totalPhysicalBytes
        )
    }

    private static func mergedRunningRuntimeLocks(
        entry: LocalModelStorageEntry,
        runtimeSnapshot: LocalModelRuntimeSnapshot,
        homeDirectory: URL
    ) -> [LocalModelStorageLockReason] {
        var reasons = entry.lockReasons.filter { $0.kind != .runningRuntime }
        for runtime in runtimeSnapshot.instances
        where runtime.phase == .runningHealthy || runtime.phase == .runningUnverified {
            let descriptors = ActiveLocalModelMatcher.descriptors(
                from: runtime,
                homeDirectory: homeDirectory
            )
            if let matched = ActiveLocalModelMatcher.firstMatchingDescriptor(
                for: entry,
                against: descriptors,
                homeDirectory: homeDirectory
            ) {
                reasons.append(LocalModelStorageLockReason(
                    kind: .runningRuntime,
                    detail: CoreText.format("%@ 正在使用（%@）", "\(runtime.platform.displayName)", "\(matched.displayIdentifier)")
                ))
            } else if entry.source == .ollama,
                      runtime.platform == .ollama,
                      descriptors.isEmpty,
                      runtime.phase == .runningUnverified,
                      !runtime.issues.contains(where: { $0.kind == .noLoadedModel }) {
                reasons.append(LocalModelStorageLockReason(
                    kind: .runningRuntime,
                    detail: "Ollama 进程运行中且当前载入模型尚未确认"
                ))
            }
        }
        return reasons
    }

    private static func canRemoveOllamaEntryWithCLI(
        entry: LocalModelStorageEntry,
        lockReasons: [LocalModelStorageLockReason],
        ollamaGraphIsComplete: Bool
    ) -> Bool {
        guard entry.source == .ollama else { return false }
        let validTag = entry.ollamaTag.map(LocalModelStorageInspector.isValidOllamaModelTag) == true
        return validTag && lockReasons.isEmpty && ollamaGraphIsComplete
    }
}

public enum LocalModelLedgerPersistence {
    public static func save(_ snapshot: LocalModelStorageLedgerSnapshot, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(snapshot.redactedForPersistence())
        try data.write(to: url, options: [.atomic])
    }

    public static func load(from url: URL) throws -> LocalModelStorageLedgerSnapshot? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        guard data.count <= 2 * 1_048_576 else {
            throw CocoaError(.fileReadTooLarge)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let snapshot = try decoder.decode(LocalModelStorageLedgerSnapshot.self, from: data)
        guard snapshot.schemaVersion == LocalModelStorageLedgerSnapshot.currentSchemaVersion else {
            return nil
        }
        return snapshot
    }
}

/// Read-only disk ledger across Ollama, Hugging Face Hub, LM Studio GGUF, and
/// standalone MLX model directories. It deduplicates physical APFS inodes across
/// all scanned roots and resolves Ollama manifest-to-blob sharing without mutating
/// or touching any model file.
public struct LocalModelStorageInspector: Sendable {
    private typealias FileIdentityKey = StorageFileID

    private struct Inventory {
        var bytes: [StorageFileID: Int64] = [:]
        var membership: [String: Set<StorageFileID>] = [:]
        var hubOrphans: [StorageFileID: LocalModelCacheReview.Item] = [:]
        var staleHubBlobs: [StorageFileID: LocalModelCacheReview.Item] = [:]
    }

    private struct PhysicalFileRecord {
        let identity: FileIdentityKey
        let allocatedBytes: Int64
        let logicalBytes: Int64
        let modifiedAt: Date?
    }

    private struct ParsedOllamaManifest {
        let manifestURL: URL
        let tag: String
        let manifestDigest: String
        let manifestAllocatedBytes: Int64
        let modifiedAt: Date?
        let referencedBlobNames: [String]
        let declaredLogicalBytes: Int64
        let quantization: String?
    }

    public let maximumManifests: Int
    public let maximumVisitedEntries: Int
    public let maximumManifestBytes: Int

    public init(
        maximumManifests: Int = 512,
        maximumVisitedEntries: Int = 25_000,
        maximumManifestBytes: Int = 1_048_576
    ) {
        self.maximumManifests = max(1, min(maximumManifests, 2_048))
        self.maximumVisitedEntries = max(64, min(maximumVisitedEntries, 100_000))
        self.maximumManifestBytes = max(4_096, min(maximumManifestBytes, 8 * 1_048_576))
    }

    public static let partialBlobMinimumInactiveSeconds: TimeInterval = 24 * 60 * 60

    public static func isValidOllamaModelTag(_ rawTag: String) -> Bool {
        let tag = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tag.isEmpty,
              tag.count <= 200,
              !tag.hasPrefix("-"),
              !tag.hasPrefix("/"),
              !tag.hasSuffix("/"),
              !tag.contains(".."),
              !tag.contains("//") else {
            return false
        }
        guard let first = tag.unicodeScalars.first,
              CharacterSet.alphanumerics.contains(first) else {
            return false
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._:/-")
        return tag.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    /// Strictly validates a Hugging Face `<owner>/<repo>` repository identifier
    /// before passing `model/<owner>/<repo>` to `hf cache rm`.
    public static func isValidHuggingFaceRepoID(_ rawID: String) -> Bool {
        let repoID = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard repoID == rawID,
              repoID.count >= 3,
              repoID.count <= 200,
              !repoID.contains(".."),
              !repoID.contains("//") else {
            return false
        }
        let parts = repoID.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        for part in parts {
            guard !part.isEmpty,
                  part.count <= 100,
                  let first = part.unicodeScalars.first,
                  first.isASCII && CharacterSet.alphanumerics.contains(first),
                  !part.hasSuffix(".") else {
                return false
            }
            guard part.unicodeScalars.allSatisfy({ $0.isASCII && allowed.contains($0) }) else {
                return false
            }
        }
        return true
    }

    public static func huggingFaceCacheTarget(forRepoID repoID: String) -> String? {
        guard isValidHuggingFaceRepoID(repoID) else { return nil }
        return "model/\(repoID)"
    }

    /// Strict filename validation for Ollama interrupted download partial blobs:
    /// `sha256-<64 lowercase hex>-partial` with an optional bounded ASCII suffix
    /// (e.g. `-0`). Rejects paths, traversal, and completed non-partial blobs.
    public static func isStrictOllamaPartialBlobFileName(_ fileName: String) -> Bool {
        guard fileName.hasPrefix("sha256-"),
              !fileName.contains("/"),
              !fileName.contains("..") else {
            return false
        }
        let afterPrefix = fileName.dropFirst("sha256-".count)
        guard afterPrefix.count >= 64 + "-partial".count else { return false }
        let hexPart = afterPrefix.prefix(64)
        guard hexPart.allSatisfy({ ("0"..."9").contains($0) || ("a"..."f").contains($0) }) else {
            return false
        }
        let suffix = afterPrefix.dropFirst(64)
        guard suffix.hasPrefix("-partial") else { return false }
        let trailing = suffix.dropFirst("-partial".count)
        if trailing.isEmpty { return true }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        return trailing.count <= 32 && trailing.unicodeScalars.allSatisfy { $0.isASCII && allowed.contains($0) }
    }

    public static func evaluatePartialBlobEligibility(
        _ blob: LocalModelOrphanBlob,
        ollamaGraphIsComplete: Bool,
        now: Date = Date()
    ) -> OllamaPartialBlobTriageStatus {
        guard ollamaGraphIsComplete else { return .graphIncomplete }
        guard blob.isPartialDownload,
              isStrictOllamaPartialBlobFileName(blob.fileName) else {
            return .notPartialDownload
        }
        guard blob.filePath != nil, blob.fileIdentity != nil else {
            return .missingIdentityOrPath
        }
        guard let modifiedAt = blob.modifiedAt else {
            return .missingTimestamp
        }
        let elapsed = now.timeIntervalSince(modifiedAt)
        guard elapsed >= partialBlobMinimumInactiveSeconds else {
            let remaining = max(1, Int(ceil((partialBlobMinimumInactiveSeconds - max(0, elapsed)) / 3_600)))
            return .tooRecent(remainingHours: remaining)
        }
        return .eligibleForTrash
    }

    public func inspect(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        runtimeSnapshot: LocalModelRuntimeSnapshot = .empty,
        configuredModelPath: String = "",
        configuredServiceModelID: String = "",
        additionalMLXPaths: [String] = [],
        configurationRoots customConfigurationRoots: [URL]? = nil,
        processCommands: [String] = [],
        openFilePaths: [String] = [],
        kvCacheRoot: URL? = nil,
        associatedKVHashes: Set<String> = [],
        now: Date = Date()
    ) -> LocalModelStorageLedgerSnapshot {
        let home = homeDirectory.standardizedFileURL
        guard let homeStat = Self.lstatInfo(at: home.path),
              (homeStat.st_mode & S_IFMT) == S_IFDIR else {
            return LocalModelStorageLedgerSnapshot(
                entries: [],
                orphanBlobs: [],
                issues: [LocalModelStorageIssue(displayLocation: "~", message: "用户主目录不可读或不是安全目录。")],
                ollamaGraphIsComplete: false,
                totalPhysicalBytes: 0
            )
        }
        let homeDevice = homeStat.st_dev

        let configReports = loadConfigurationReports(
            home: home,
            customRoots: customConfigurationRoots
        )

        var inventory = Inventory()
        var entries: [LocalModelStorageEntry] = []
        var orphanBlobs: [LocalModelOrphanBlob] = []
        var issues: [LocalModelStorageIssue] = []
        var visitedEntries = 0

        let ollamaOutcome = inspectOllama(
            home: home,
            homeDevice: homeDevice,
            runtimeSnapshot: runtimeSnapshot,
            configuredModelPath: configuredModelPath,
            configuredServiceModelID: configuredServiceModelID,
            configReports: configReports,
            visitedEntries: &visitedEntries,
            inventory: &inventory,
            issues: &issues
        )
        entries.append(contentsOf: ollamaOutcome.entries)
        orphanBlobs.append(contentsOf: ollamaOutcome.orphanBlobs)

        let hfEntries = inspectHuggingFace(
            home: home,
            homeDevice: homeDevice,
            runtimeSnapshot: runtimeSnapshot,
            configuredModelPath: configuredModelPath,
            configuredServiceModelID: configuredServiceModelID,
            configReports: configReports,
            openFilePaths: openFilePaths,
            now: now,
            visitedEntries: &visitedEntries,
            inventory: &inventory,
            issues: &issues
        )
        entries.append(contentsOf: hfEntries)

        let lmStudioEntries = inspectLMStudio(
            home: home,
            homeDevice: homeDevice,
            runtimeSnapshot: runtimeSnapshot,
            configuredModelPath: configuredModelPath,
            configuredServiceModelID: configuredServiceModelID,
            configReports: configReports,
            visitedEntries: &visitedEntries,
            inventory: &inventory,
            issues: &issues
        )
        entries.append(contentsOf: lmStudioEntries)

        let mlxEntries = inspectStandaloneMLX(
            home: home,
            homeDevice: homeDevice,
            additionalPaths: additionalMLXPaths,
            runtimeSnapshot: runtimeSnapshot,
            configuredModelPath: configuredModelPath,
            configuredServiceModelID: configuredServiceModelID,
            configReports: configReports,
            visitedEntries: &visitedEntries,
            inventory: &inventory,
            issues: &issues
        )
        entries.append(contentsOf: mlxEntries)

        entries += speechModels(home: home, inventory: &inventory)
        var references = LocalModelReferences(home: home, commands: processCommands)
        references.arguments += openFilePaths.filter { $0.contains("/kv-cache/") }
        let openWeights = openFilePaths.filter {
            $0.contains("/models--") || $0.hasSuffix(".gguf") || $0.hasSuffix(".safetensors")
        }
        var protectedIDs = Set<StorageFileID>()
        for index in entries.indices {
            let entry = entries[index]
            let open = entry.locationPath.map { path in
                IdleStorageProbe.containsOpenFile(openWeights, under: URL(fileURLWithPath: path, isDirectory: true))
            } ?? false
            if entry.shield == nil, open || references.matches(entry, home: home) {
                entries[index] = entry.replacingLockReasons(entry.lockReasons + [
                    .init(kind: .configurationReference, detail: CoreText.format("模型正在使用或已配置为常驻"))
                ])
            }
            if entries[index].shield != nil {
                protectedIDs.formUnion(inventory.membership[entry.id] ?? [])
            }
        }
        let retired = retiredKV(
            root: kvCacheRoot ?? home.appendingPathComponent(".mlx-serve/kv-cache", isDirectory: true),
            associated: associatedKVHashes, references: references, now: now, inventory: &inventory
        )
        let orphans = inventory.hubOrphans.compactMap { id, item in
            protectedIDs.contains(id) ? nil : item
        }.sorted { $0.displayLocation < $1.displayLocation }
        let staleBlobs = inventory.staleHubBlobs.compactMap { id, item in
            protectedIDs.contains(id) ? nil : item
        }.sorted { $0.displayLocation < $1.displayLocation }
        let review = LocalModelCacheReview(
            orphanedHubBlobs: orphans,
            staleRevisionHubBlobs: staleBlobs,
            retiredKVDirectories: retired,
            duplicateFamilies: LocalModelCacheReview.families(entries),
            protectedBytes: protectedIDs.reduce(0) { $0 + (inventory.bytes[$1] ?? 0) }
        )
        let sortedEntries = entries.sorted { lhs, rhs in
            if lhs.logicalBytes != rhs.logicalBytes {
                return lhs.logicalBytes > rhs.logicalBytes
            }
            if lhs.exclusiveBytes != rhs.exclusiveBytes {
                return lhs.exclusiveBytes > rhs.exclusiveBytes
            }
            let order = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }

        let totalPhysical = inventory.bytes.values.reduce(0, +)
        return LocalModelStorageLedgerSnapshot(
            entries: sortedEntries,
            orphanBlobs: orphanBlobs.sorted { $0.allocatedBytes > $1.allocatedBytes },
            issues: issues,
            ollamaGraphIsComplete: ollamaOutcome.isComplete,
            totalPhysicalBytes: totalPhysical,
            cacheReview: review
        )
    }

    private func speechModels(home: URL, inventory: inout Inventory) -> [LocalModelStorageEntry] {
        let root = home.appendingPathComponent("Library/Application Support/orca/speech-models", isDirectory: true)
        guard IdleStorageProbe.validRoot(root) else { return [] }
        var groups: [String: Set<StorageFileID>] = [:]
        var remaining = maximumVisitedEntries
        _ = IdleStorageProbe.walk(root, remaining: &remaining) { url, info in
            if info.st_mode & S_IFMT == S_IFREG,
               let name = url.path.dropFirst(root.path.count + 1).split(separator: "/").first {
                let id = StorageFileID(info)
                groups[String(name), default: []].insert(id)
                inventory.bytes[id] = Int64(info.st_blocks) * 512
            }
            return .descend
        }
        return groups.keys.sorted().compactMap { name in
            guard let files = groups[name], !name.hasPrefix(".") else { return nil }
            let path = root.appendingPathComponent(name, isDirectory: false).path
            let id = "speech:\(name)"
            inventory.membership[id] = files
            let size = files.reduce(Int64(0)) { $0 + (inventory.bytes[$1] ?? 0) }
            return LocalModelStorageEntry(
                id: id, source: .mlxDirectory, format: .speech,
                displayName: name, displayLocation: redact(path, home: home), locationPath: path,
                logicalBytes: size, exclusiveBytes: size,
                lockReasons: [.init(kind: .configurationReference, detail: CoreText.format("桌面应用内置语音模型"))],
                canRemoveWithOllamaCLI: false
            )
        }
    }

    private func retiredKV(
        root: URL, associated: Set<String>, references: LocalModelReferences,
        now: Date, inventory: inout Inventory
    ) -> [LocalModelCacheReview.Item] {
        guard IdleStorageProbe.validRoot(root),
              let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return [] }
        let cutoff = now.addingTimeInterval(-24 * 3_600)
        var remaining = maximumVisitedEntries
        var results: [LocalModelCacheReview.Item] = []
        for name in names.sorted() where (8...128).contains(name.count) && name.allSatisfy(\.isHexDigit) {
            let directory = root.appendingPathComponent(name, isDirectory: true)
            guard let base = IdleStorageProbe.info(directory), base.st_mode & S_IFMT == S_IFDIR,
                  IdleStorageProbe.modified(base) <= cutoff, !associated.contains(name),
                  !IdleStorageProbe.containsOpenFile(references.arguments, under: directory) else { continue }
            var files: [StorageFileID: Int64] = [:]
            let complete = IdleStorageProbe.walk(directory, remaining: &remaining) { url, info in
                guard IdleStorageProbe.modified(info) <= cutoff,
                      !IdleStorageProbe.isBuildLock(url.lastPathComponent) else { return .stop }
                switch info.st_mode & S_IFMT {
                case S_IFDIR: return .descend
                case S_IFREG:
                    guard info.st_nlink == 1 else { return .stop }
                    files[StorageFileID(info)] = Int64(info.st_blocks) * 512
                    return .skip
                default: return .stop
                }
            }
            guard complete, !files.isEmpty else { continue }
            inventory.bytes.merge(files) { first, _ in first }
            results.append(.init(displayLocation: "kv-cache/\(name)", allocatedBytes: files.values.reduce(0, +)))
        }
        return results
    }

    private func loadConfigurationReports(
        home: URL,
        customRoots: [URL]?
    ) -> [ModelConfigurationReferenceReport] {
        let inspector = ModelConfigurationReferenceInspector(
            maximumConfigurations: 24,
            maximumBytesPerConfiguration: 512 * 1_024,
            maximumVisitedEntries: 1_200
        )
        let roots = customRoots ?? [
            home.appendingPathComponent(".omlx", isDirectory: true),
            home.appendingPathComponent(".lmstudio", isDirectory: true),
            home.appendingPathComponent(".codex", isDirectory: true),
            home.appendingPathComponent(".claude", isDirectory: true)
        ]
        return roots.compactMap { root in
            guard CleanupScanRootInspector.isSafeDirectory(root) else { return nil }
            return inspector.inspect(root: root)
        }
    }

    private enum SubdirectoryStatus {
        case safe
        case missing
        case unsafe(String)
    }

    private func inspectOllama(
        home: URL,
        homeDevice: Int32,
        runtimeSnapshot: LocalModelRuntimeSnapshot,
        configuredModelPath: String,
        configuredServiceModelID: String,
        configReports: [ModelConfigurationReferenceReport],
        visitedEntries: inout Int,
        inventory: inout Inventory,
        issues: inout [LocalModelStorageIssue]
    ) -> (entries: [LocalModelStorageEntry], orphanBlobs: [LocalModelOrphanBlob], isComplete: Bool) {
        let modelsRoot = home.appendingPathComponent(".ollama/models", isDirectory: true)
        switch verifySafeSubdirectory(relativePath: ".ollama/models", home: home, expectedDevice: homeDevice) {
        case .missing:
            return ([], [], true)
        case .unsafe(let issueMessage):
            issues.append(LocalModelStorageIssue(displayLocation: "~/.ollama/models", message: issueMessage))
            return ([], [], false)
        case .safe:
            break
        }

        let manifestsRoot = modelsRoot.appendingPathComponent("manifests", isDirectory: true)
        let blobsRoot = modelsRoot.appendingPathComponent("blobs", isDirectory: true)
        var graphComplete = true

        var blobsByName: [String: PhysicalFileRecord] = [:]
        switch verifySafeSubdirectory(relativePath: ".ollama/models/blobs", home: home, expectedDevice: homeDevice) {
        case .missing:
            break
        case .unsafe(let message):
            issues.append(LocalModelStorageIssue(displayLocation: "~/.ollama/models/blobs", message: message))
            graphComplete = false
        case .safe:
            if let children = try? FileManager.default.contentsOfDirectory(
                at: blobsRoot,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) {
                for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                    visitedEntries += 1
                    if visitedEntries > maximumVisitedEntries {
                        issues.append(LocalModelStorageIssue(
                            displayLocation: "~/.ollama/models/blobs",
                            message: "Ollama 权重块扫描达到条目上限；孤儿块识别已失败关闭。"
                        ))
                        graphComplete = false
                        break
                    }
                    guard let record = Self.regularFileRecord(at: child, expectedDevice: homeDevice) else {
                        issues.append(LocalModelStorageIssue(
                            displayLocation: redact(child.path, home: home),
                            message: "发现非常规文件、跨卷项或符号链接，未计入可清理孤儿块。"
                        ))
                        graphComplete = false
                        continue
                    }
                    blobsByName[child.lastPathComponent] = record
                    inventory.bytes[record.identity] = record.allocatedBytes
                }
            } else {
                issues.append(LocalModelStorageIssue(
                    displayLocation: "~/.ollama/models/blobs",
                    message: "无法枚举 Ollama blobs 目录。"
                ))
                graphComplete = false
            }
        }

        var parsedManifests: [ParsedOllamaManifest] = []
        switch verifySafeSubdirectory(relativePath: ".ollama/models/manifests", home: home, expectedDevice: homeDevice) {
        case .missing:
            break
        case .unsafe(let message):
            issues.append(LocalModelStorageIssue(displayLocation: "~/.ollama/models/manifests", message: message))
            graphComplete = false
        case .safe:
            let manifestFiles = collectRegularFiles(
                under: manifestsRoot,
                home: home,
                expectedDevice: homeDevice,
                maximumDepth: 6,
                visitedEntries: &visitedEntries,
                isComplete: &graphComplete,
                issues: &issues
            )
            for fileURL in manifestFiles {
                if parsedManifests.count >= maximumManifests {
                    issues.append(LocalModelStorageIssue(
                        displayLocation: "~/.ollama/models/manifests",
                        message: "Ollama 清单数量超过上限；引用图未完整建立。"
                    ))
                    graphComplete = false
                    break
                }
                guard let record = Self.regularFileRecord(at: fileURL, expectedDevice: homeDevice) else {
                    graphComplete = false
                    continue
                }
                inventory.bytes[record.identity] = record.allocatedBytes
                guard record.logicalBytes <= Int64(maximumManifestBytes),
                      let data = try? Data(contentsOf: fileURL, options: [.mappedIfSafe]) else {
                    issues.append(LocalModelStorageIssue(
                        displayLocation: redact(fileURL.path, home: home),
                        message: "Ollama 清单无法读取或超过体积上限；已失败关闭。"
                    ))
                    graphComplete = false
                    continue
                }
                guard let parsed = Self.parseOllamaManifest(
                    data: data,
                    manifestURL: fileURL,
                    manifestsRoot: manifestsRoot,
                    allocatedBytes: record.allocatedBytes,
                    modifiedAt: record.modifiedAt
                ) else {
                    issues.append(LocalModelStorageIssue(
                        displayLocation: redact(fileURL.path, home: home),
                        message: "Ollama 清单 JSON 结构无效或标签不安全；已失败关闭。"
                    ))
                    graphComplete = false
                    continue
                }
                inventory.membership["ollama:\(parsed.tag)", default: []].insert(record.identity)
                parsedManifests.append(parsed)
            }
        }

        var blobReferenceCounts: [String: Int] = [:]
        for manifest in parsedManifests {
            for blobName in Set(manifest.referencedBlobNames) {
                blobReferenceCounts[blobName, default: 0] += 1
            }
        }

        let entries: [LocalModelStorageEntry] = parsedManifests.map { manifest in
            let uniqueBlobs = Array(Set(manifest.referencedBlobNames))
            var exclusive: Int64 = manifest.manifestAllocatedBytes
            var shared: Int64 = 0
            var physicalPresent: Int64 = 0
            var sharedCount = 0
            for blobName in uniqueBlobs {
                if let id = blobsByName[blobName]?.identity {
                    inventory.membership["ollama:\(manifest.tag)", default: []].insert(id)
                }
                let bytes = blobsByName[blobName]?.allocatedBytes ?? 0
                physicalPresent += bytes
                if (blobReferenceCounts[blobName] ?? 0) > 1 {
                    shared += bytes
                    sharedCount += 1
                } else {
                    exclusive += bytes
                }
            }
            let logical = max(physicalPresent, manifest.declaredLogicalBytes)
            var locks = lockReasons(
                source: .ollama,
                displayName: manifest.tag,
                ollamaTag: manifest.tag,
                candidatePaths: [manifest.manifestURL.path],
                aliases: Self.ollamaAliases(for: manifest.tag),
                runtimeSnapshot: runtimeSnapshot,
                configuredModelPath: configuredModelPath,
                configuredServiceModelID: configuredServiceModelID,
                configReports: configReports,
                home: home
            )
            if !graphComplete {
                locks.append(LocalModelStorageLockReason(
                    kind: .incompleteReferenceGraph,
                    detail: "Ollama 清单引用图不完整，已锁定移除操作"
                ))
            }
            let validTag = Self.isValidOllamaModelTag(manifest.tag)
            return LocalModelStorageEntry(
                id: "ollama:\(manifest.tag)",
                source: .ollama,
                format: .ollamaManifest,
                displayName: manifest.tag,
                ollamaTag: validTag ? manifest.tag : nil,
                manifestDigest: manifest.manifestDigest,
                displayLocation: redact(manifest.manifestURL.path, home: home),
                locationPath: manifest.manifestURL.path,
                logicalBytes: logical,
                exclusiveBytes: exclusive,
                sharedBytes: shared,
                sharedLayerCount: sharedCount,
                quantization: manifest.quantization,
                modifiedAt: manifest.modifiedAt,
                lockReasons: locks,
                canRemoveWithOllamaCLI: validTag && locks.isEmpty && graphComplete
            )
        }

        let orphans: [LocalModelOrphanBlob]
        if graphComplete {
            orphans = blobsByName.compactMap { name, record in
                guard blobReferenceCounts[name] == nil else { return nil }
                let blobURL = blobsRoot.appendingPathComponent(name, isDirectory: false)
                let blobPath = blobURL.path
                let identity = try? CleanupFileIdentity.capture(at: blobURL)
                return LocalModelOrphanBlob(
                    fileName: name,
                    displayLocation: redact(blobPath, home: home),
                    filePath: blobPath,
                    allocatedBytes: record.allocatedBytes,
                    modifiedAt: record.modifiedAt,
                    isPartialDownload: Self.isStrictOllamaPartialBlobFileName(name),
                    fileIdentity: identity
                )
            }
        } else {
            orphans = []
        }

        return (entries, orphans, graphComplete)
    }

    private func inspectHuggingFace(
        home: URL,
        homeDevice: Int32,
        runtimeSnapshot: LocalModelRuntimeSnapshot,
        configuredModelPath: String,
        configuredServiceModelID: String,
        configReports: [ModelConfigurationReferenceReport],
        openFilePaths: [String],
        now: Date,
        visitedEntries: inout Int,
        inventory: inout Inventory,
        issues: inout [LocalModelStorageIssue]
    ) -> [LocalModelStorageEntry] {
        switch verifySafeSubdirectory(
            relativePath: ".cache/huggingface/hub",
            home: home,
            expectedDevice: homeDevice
        ) {
        case .missing:
            return []
        case .unsafe(let message):
            issues.append(LocalModelStorageIssue(displayLocation: "~/.cache/huggingface/hub", message: message))
            return []
        case .safe:
            break
        }
        let hubRoot = home.appendingPathComponent(".cache/huggingface/hub", isDirectory: true)
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: hubRoot,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let normalizedOpenPaths = Set(openFilePaths.map { CleanNestPath.fastNormalized($0) })
        let staleRevisionCutoff = now.addingTimeInterval(-14 * 86_400)
        let incompleteCutoff = now.addingTimeInterval(-24 * 3_600)

        var results: [LocalModelStorageEntry] = []
        for repoURL in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let folderName = repoURL.lastPathComponent
            guard folderName.hasPrefix("models--") else { continue }
            guard let info = Self.lstatInfo(at: repoURL.path),
                  (info.st_mode & S_IFMT) == S_IFDIR,
                  info.st_dev == homeDevice else {
                continue
            }
            var remaining = max(0, maximumVisitedEntries - visitedEntries)
            let graph = HuggingFaceSnapshotGraph(root: repoURL, remaining: &remaining)
            visitedEntries = maximumVisitedEntries - remaining
            var repoInodes: [FileIdentityKey: Int64] = [:]
            var latestModified: Date?
            var complete = graph.complete
            var sawGGUF = graph.hasGGUF
            var unreferenced: [StorageFileID: LocalModelCacheReview.Item] = [:]
            var staleRevisionExclusive: [StorageFileID: LocalModelCacheReview.Item] = [:]
            let hasActiveRef = !graph.activeRevisions.isEmpty && !graph.activeReferenced.isEmpty
            for name in graph.files.keys.sorted() {
                let fileURL = repoURL.appendingPathComponent(name, isDirectory: false)
                guard let record = Self.regularFileRecord(at: fileURL, expectedDevice: homeDevice),
                      record.identity == graph.files[name] else { complete = false; continue }
                repoInodes[record.identity] = record.allocatedBytes
                inventory.bytes[record.identity] = record.allocatedBytes
                if name.hasPrefix("blobs/") {
                    let normalizedBlobPath = CleanNestPath.fastNormalized(fileURL.path)
                    let isOpen = normalizedOpenPaths.contains(normalizedBlobPath)
                    let rawStat = IdleStorageProbe.info(fileURL)
                    let isExclusiveLink = rawStat?.st_nlink == 1
                    let lastTouch: Date? = rawStat.map { st in
                        let mtime = Date(
                            timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec)
                                + TimeInterval(st.st_mtimespec.tv_nsec) / 1_000_000_000
                        )
                        let atime = Date(
                            timeIntervalSince1970: TimeInterval(st.st_atimespec.tv_sec)
                                + TimeInterval(st.st_atimespec.tv_nsec) / 1_000_000_000
                        )
                        return max(mtime, atime)
                    } ?? record.modifiedAt
                    if !isOpen, isExclusiveLink {
                        if !graph.referenced.contains(record.identity) {
                            let isIncomplete = name.hasSuffix(".incomplete")
                            if !isIncomplete || (lastTouch.map { $0 <= incompleteCutoff } ?? false) {
                                unreferenced[record.identity] = .init(
                                    displayLocation: redact(fileURL.path, home: home),
                                    allocatedBytes: record.allocatedBytes
                                )
                            }
                        } else if hasActiveRef,
                                  !graph.activeReferenced.contains(record.identity),
                                  let lastTouch,
                                  lastTouch <= staleRevisionCutoff {
                            staleRevisionExclusive[record.identity] = .init(
                                displayLocation: redact(fileURL.path, home: home),
                                allocatedBytes: record.allocatedBytes
                            )
                        }
                    }
                }
                if fileURL.pathExtension.lowercased() == "gguf" { sawGGUF = true }
                if let mod = record.modifiedAt, latestModified == nil || mod > latestModified! {
                    latestModified = mod
                }
            }
            let repoBytes = repoInodes.values.reduce(0, +)
            guard repoBytes > 0 else { continue }
            inventory.membership["hf:\(folderName)"] = Set(repoInodes.keys)
            let repoAlias = Self.huggingFaceAlias(fromFolderName: folderName)
            let snapshotPaths = graph.snapshots
            let quantization = graph.configuration.flatMap(Self.detectQuantization)
            var locks = lockReasons(
                source: .huggingFace,
                displayName: repoAlias,
                ollamaTag: nil,
                candidatePaths: [repoURL.path] + snapshotPaths,
                aliases: [repoAlias, folderName] + snapshotPaths,
                runtimeSnapshot: runtimeSnapshot,
                configuredModelPath: configuredModelPath,
                configuredServiceModelID: configuredServiceModelID,
                configReports: configReports,
                home: home
            )
            if complete {
                inventory.hubOrphans.merge(unreferenced) { first, _ in first }
                inventory.staleHubBlobs.merge(staleRevisionExclusive) { first, _ in first }
            } else {
                let detail = CoreText.format("快照引用不完整，已暂停孤立文件建议")
                issues.append(.init(displayLocation: redact(repoURL.path, home: home), message: detail))
                locks.append(.init(kind: .incompleteReferenceGraph, detail: detail))
            }
            results.append(LocalModelStorageEntry(
                id: "hf:\(folderName)",
                source: .huggingFace,
                format: sawGGUF ? .gguf : .safetensors,
                displayName: repoAlias,
                huggingFaceRepoID: Self.isValidHuggingFaceRepoID(repoAlias) ? repoAlias : nil,
                displayLocation: redact(repoURL.path, home: home),
                locationPath: repoURL.path,
                logicalBytes: repoBytes,
                exclusiveBytes: repoBytes,
                quantization: quantization,
                modifiedAt: latestModified,
                lockReasons: locks,
                canRemoveWithOllamaCLI: false
            ))
        }
        return results
    }

    private func inspectLMStudio(
        home: URL,
        homeDevice: Int32,
        runtimeSnapshot: LocalModelRuntimeSnapshot,
        configuredModelPath: String,
        configuredServiceModelID: String,
        configReports: [ModelConfigurationReferenceReport],
        visitedEntries: inout Int,
        inventory: inout Inventory,
        issues: inout [LocalModelStorageIssue]
    ) -> [LocalModelStorageEntry] {
        switch verifySafeSubdirectory(
            relativePath: ".lmstudio/models",
            home: home,
            expectedDevice: homeDevice
        ) {
        case .missing:
            return []
        case .unsafe(let message):
            issues.append(LocalModelStorageIssue(displayLocation: "~/.lmstudio/models", message: message))
            return []
        case .safe:
            break
        }
        let lmRoot = home.appendingPathComponent(".lmstudio/models", isDirectory: true)
        let canonicalLMRootPath = lmRoot.resolvingSymlinksInPath().path
        var complete = true
        let files = collectRegularFiles(
            under: lmRoot,
            home: home,
            expectedDevice: homeDevice,
            maximumDepth: 6,
            visitedEntries: &visitedEntries,
            isComplete: &complete,
            issues: &issues
        )
        var groupedGGUF: [URL: [URL]] = [:]
        for fileURL in files where fileURL.pathExtension.lowercased() == "gguf" {
            groupedGGUF[fileURL.deletingLastPathComponent(), default: []].append(fileURL)
        }

        var results: [LocalModelStorageEntry] = []
        for (modelDir, ggufFiles) in groupedGGUF.sorted(by: { $0.key.path < $1.key.path }) {
            var dirInodes: [FileIdentityKey: Int64] = [:]
            var latestModified: Date?
            for fileURL in ggufFiles {
                guard let record = Self.regularFileRecord(at: fileURL, expectedDevice: homeDevice) else { continue }
                dirInodes[record.identity] = record.allocatedBytes
                inventory.bytes[record.identity] = record.allocatedBytes
                if let mod = record.modifiedAt, latestModified == nil || mod > latestModified! {
                    latestModified = mod
                }
            }
            let bytes = dirInodes.values.reduce(0, +)
            guard bytes > 0 else { continue }
            let canonicalModelDirPath = Self.comparablePath(modelDir.path)
            let canonicalLMRoot = Self.comparablePath(canonicalLMRootPath)
            let relative: String
            if canonicalModelDirPath.hasPrefix(canonicalLMRoot + "/") {
                relative = String(canonicalModelDirPath.dropFirst(canonicalLMRoot.count + 1))
            } else {
                relative = modelDir.path.replacingOccurrences(of: lmRoot.path + "/", with: "")
            }
            let primaryFile = ggufFiles.sorted { $0.lastPathComponent < $1.lastPathComponent }.first!
            let quant = Self.ggufQuantizationHint(fileName: primaryFile.deletingPathExtension().lastPathComponent)
            let aliases = [
                relative,
                modelDir.lastPathComponent,
                primaryFile.deletingPathExtension().lastPathComponent,
                modelDir.path,
                primaryFile.path
            ]
            let locks = lockReasons(
                source: .lmStudio,
                displayName: relative,
                ollamaTag: nil,
                candidatePaths: [modelDir.path] + ggufFiles.map(\.path),
                aliases: aliases,
                runtimeSnapshot: runtimeSnapshot,
                configuredModelPath: configuredModelPath,
                configuredServiceModelID: configuredServiceModelID,
                configReports: configReports,
                home: home
            )
            inventory.membership["lmstudio:\(relative)"] = Set(dirInodes.keys)
            results.append(LocalModelStorageEntry(
                id: "lmstudio:\(relative)",
                source: .lmStudio,
                format: .gguf,
                displayName: relative,
                displayLocation: redact(modelDir.path, home: home),
                locationPath: modelDir.path,
                logicalBytes: bytes,
                exclusiveBytes: bytes,
                quantization: quant,
                modifiedAt: latestModified,
                lockReasons: locks,
                canRemoveWithOllamaCLI: false
            ))
        }
        return results
    }

    private func inspectStandaloneMLX(
        home: URL,
        homeDevice: Int32,
        additionalPaths: [String],
        runtimeSnapshot: LocalModelRuntimeSnapshot,
        configuredModelPath: String,
        configuredServiceModelID: String,
        configReports: [ModelConfigurationReferenceReport],
        visitedEntries: inout Int,
        inventory: inout Inventory,
        issues: inout [LocalModelStorageIssue]
    ) -> [LocalModelStorageEntry] {
        let roots = [
            home.appendingPathComponent("Models/MLX", isDirectory: true),
            home.appendingPathComponent("mlx-models", isDirectory: true),
            home.appendingPathComponent(".mlx-serve/models", isDirectory: true),
            home.appendingPathComponent(".mlx/models", isDirectory: true),
            home.appendingPathComponent(".omlx/models", isDirectory: true),
            home.appendingPathComponent(".cache/mlx", isDirectory: true),
            home.appendingPathComponent(".cache/modelscope/hub", isDirectory: true)
        ]
        let hfHubPrefix = home.appendingPathComponent(".cache/huggingface/hub", isDirectory: true).path + "/"
        let catalog = LocalModelCatalog()
        let discovered = catalog.discover(
            homeDirectory: home,
            additionalPaths: additionalPaths,
            roots: roots
        )

        var results: [LocalModelStorageEntry] = []
        var capturedCanonicalPaths = Set<String>()
        for descriptor in discovered {
            if descriptor.canonicalPath.hasPrefix(hfHubPrefix) {
                continue
            }
            let modelURL = URL(fileURLWithPath: descriptor.canonicalPath, isDirectory: true)
            guard let info = Self.lstatInfo(at: modelURL.path),
                  (info.st_mode & S_IFMT) == S_IFDIR,
                  info.st_dev == homeDevice else {
                continue
            }
            capturedCanonicalPaths.insert(descriptor.canonicalPath)
            var complete = true
            let files = collectRegularFiles(
                under: modelURL,
                home: home,
                expectedDevice: homeDevice,
                maximumDepth: 3,
                visitedEntries: &visitedEntries,
                isComplete: &complete,
                issues: &issues
            )
            var dirInodes: [FileIdentityKey: Int64] = [:]
            var latestModified: Date?
            for fileURL in files {
                guard let record = Self.regularFileRecord(at: fileURL, expectedDevice: homeDevice) else { continue }
                dirInodes[record.identity] = record.allocatedBytes
                inventory.bytes[record.identity] = record.allocatedBytes
                if let mod = record.modifiedAt, latestModified == nil || mod > latestModified! {
                    latestModified = mod
                }
            }
            let physicalBytes = dirInodes.values.reduce(0, +)
            let effectiveBytes = max(physicalBytes, descriptor.weightBytes)
            guard effectiveBytes > 0 else { continue }
            let locks = lockReasons(
                source: .mlxDirectory,
                displayName: descriptor.displayName,
                ollamaTag: nil,
                candidatePaths: [descriptor.path, descriptor.canonicalPath],
                aliases: descriptor.serviceAliases,
                runtimeSnapshot: runtimeSnapshot,
                configuredModelPath: configuredModelPath,
                configuredServiceModelID: configuredServiceModelID,
                configReports: configReports,
                home: home
            )
            inventory.membership["mlx:\(descriptor.canonicalPath)"] = Set(dirInodes.keys)
            results.append(LocalModelStorageEntry(
                id: "mlx:\(descriptor.canonicalPath)",
                source: .mlxDirectory,
                format: .safetensors,
                displayName: descriptor.displayName,
                displayLocation: redact(descriptor.canonicalPath, home: home),
                locationPath: descriptor.canonicalPath,
                logicalBytes: effectiveBytes,
                exclusiveBytes: physicalBytes,
                quantization: descriptor.quantization,
                modifiedAt: latestModified,
                lockReasons: locks,
                canRemoveWithOllamaCLI: false
            ))
        }

        // Fallback pass: catch standalone / partial / multimodal weight folders (>= 100 MB of .safetensors / .gguf)
        // inside MLX / ModelScope roots even if LocalModelCatalog skipped them for text-generation inference.
        for root in roots {
            guard let rootStat = Self.lstatInfo(at: root.path),
                  (rootStat.st_mode & S_IFMT) == S_IFDIR,
                  rootStat.st_dev == homeDevice else { continue }
            let children = (try? FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )) ?? []
            var candidateDirs: [(url: URL, displayName: String)] = []
            for child in children {
                guard let childStat = Self.lstatInfo(at: child.path),
                      (childStat.st_mode & S_IFMT) == S_IFDIR,
                      childStat.st_dev == homeDevice else { continue }
                let directItems = (try? FileManager.default.contentsOfDirectory(
                    at: child,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                )) ?? []
                let hasDirectWeights = directItems.contains { item in
                    let ext = item.pathExtension.lowercased()
                    return ext == "safetensors" || ext == "gguf"
                }
                if hasDirectWeights {
                    candidateDirs.append((child, child.lastPathComponent))
                } else {
                    for sub in directItems {
                        guard let subStat = Self.lstatInfo(at: sub.path),
                              (subStat.st_mode & S_IFMT) == S_IFDIR,
                              subStat.st_dev == homeDevice else { continue }
                        candidateDirs.append((sub, "\(child.lastPathComponent)/\(sub.lastPathComponent)"))
                    }
                }
            }
            for (child, modelDisplayName) in candidateDirs {
                let canonical = child.standardizedFileURL.resolvingSymlinksInPath().path
                guard !capturedCanonicalPaths.contains(canonical),
                      !capturedCanonicalPaths.contains(where: { $0.hasPrefix(canonical + "/") || canonical.hasPrefix($0 + "/") }) else { continue }
                var complete = true
                let files = collectRegularFiles(
                    under: child,
                    home: home,
                    expectedDevice: homeDevice,
                    maximumDepth: 2,
                    visitedEntries: &visitedEntries,
                    isComplete: &complete,
                    issues: &issues
                )
                let hasWeights = files.contains { url in
                    let ext = url.pathExtension.lowercased()
                    return ext == "safetensors" || ext == "gguf"
                }
                guard hasWeights else { continue }
                var dirInodes: [FileIdentityKey: Int64] = [:]
                var latestModified: Date?
                var hasGGUF = false
                for fileURL in files {
                    if fileURL.pathExtension.lowercased() == "gguf" { hasGGUF = true }
                    guard let record = Self.regularFileRecord(at: fileURL, expectedDevice: homeDevice) else { continue }
                    dirInodes[record.identity] = record.allocatedBytes
                    if let mod = record.modifiedAt, latestModified == nil || mod > latestModified! {
                        latestModified = mod
                    }
                }
                let physicalBytes = dirInodes.values.reduce(0, +)
                guard physicalBytes >= 100_000_000 || modelDisplayName.lowercased().contains("whisper") else { continue }
                for (k, v) in dirInodes { inventory.bytes[k] = v }
                capturedCanonicalPaths.insert(canonical)
                let locks = lockReasons(
                    source: .mlxDirectory,
                    displayName: modelDisplayName,
                    ollamaTag: nil,
                    candidatePaths: [child.path, canonical],
                    aliases: [modelDisplayName, child.lastPathComponent, canonical],
                    runtimeSnapshot: runtimeSnapshot,
                    configuredModelPath: configuredModelPath,
                    configuredServiceModelID: configuredServiceModelID,
                    configReports: configReports,
                    home: home
                )
                inventory.membership["mlx:\(canonical)"] = Set(dirInodes.keys)
                results.append(LocalModelStorageEntry(
                    id: "mlx:\(canonical)",
                    source: .mlxDirectory,
                    format: hasGGUF ? .gguf : .safetensors,
                    displayName: modelDisplayName,
                    displayLocation: redact(canonical, home: home),
                    locationPath: canonical,
                    logicalBytes: physicalBytes,
                    exclusiveBytes: physicalBytes,
                    quantization: nil,
                    modifiedAt: latestModified,
                    lockReasons: locks,
                    canRemoveWithOllamaCLI: false
                ))
            }
        }
        return results
    }

    private func lockReasons(
        source: LocalModelStorageSource,
        displayName: String,
        ollamaTag: String?,
        candidatePaths: [String],
        aliases: [String],
        runtimeSnapshot: LocalModelRuntimeSnapshot,
        configuredModelPath: String,
        configuredServiceModelID: String,
        configReports: [ModelConfigurationReferenceReport],
        home: URL
    ) -> [LocalModelStorageLockReason] {
        var reasons: [LocalModelStorageLockReason] = []
        let normalizedAliases = Set(aliases.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
        let normalizedPaths = Set(candidatePaths.flatMap {
            let url = URL(fileURLWithPath: $0)
            return [
                url.standardizedFileURL.path,
                url.resolvingSymlinksInPath().path,
                Self.comparablePath(url.standardizedFileURL.path)
            ]
        })

        for runtime in runtimeSnapshot.instances where runtime.phase == .runningHealthy || runtime.phase == .runningUnverified {
            let descriptors = ActiveLocalModelMatcher.descriptors(from: runtime, homeDirectory: home)
            if let matchedDescriptor = ActiveLocalModelMatcher.firstMatchingDescriptor(
                source: source,
                displayName: displayName,
                ollamaTag: ollamaTag,
                huggingFaceRepoID: source == .huggingFace && Self.isValidHuggingFaceRepoID(displayName) ? displayName : nil,
                candidatePaths: candidatePaths,
                aliases: aliases,
                against: descriptors,
                homeDirectory: home
            ) {
                reasons.append(LocalModelStorageLockReason(
                    kind: .runningRuntime,
                    detail: CoreText.format("%@ 正在使用（%@）", "\(runtime.platform.displayName)", "\(matchedDescriptor.displayIdentifier)")
                ))
            } else if source == .ollama,
                      runtime.platform == .ollama,
                      descriptors.isEmpty,
                      runtime.phase == .runningUnverified,
                      !runtime.issues.contains(where: { $0.kind == .noLoadedModel }) {
                reasons.append(LocalModelStorageLockReason(
                    kind: .runningRuntime,
                    detail: "Ollama 进程运行中且当前载入模型尚未确认"
                ))
            }
        }

        let trimmedConfigPath = configuredModelPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedConfigPath.isEmpty {
            let standardized = URL(fileURLWithPath: trimmedConfigPath).standardizedFileURL.path
            if normalizedPaths.contains(standardized)
                || normalizedPaths.contains(where: { standardized.hasPrefix($0 + "/") || $0.hasPrefix(standardized + "/") }) {
                reasons.append(LocalModelStorageLockReason(
                    kind: .configuredInCleanNest,
                    detail: "已在 CleanNest 本机 AI 启动配置中选定"
                ))
            }
        }

        let trimmedServiceModel = configuredServiceModelID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedServiceModel.isEmpty {
            let lowered = trimmedServiceModel.lowercased()
            if normalizedAliases.contains(lowered)
                || (ollamaTag != nil && Self.ollamaIdentifiersMatch(ollamaTag!, trimmedServiceModel)) {
                reasons.append(LocalModelStorageLockReason(
                    kind: .configuredInCleanNest,
                    detail: "已在 CleanNest 本机 AI 模型短 ID 中配置"
                ))
            }
        }

        for report in configReports {
            for reference in report.references {
                if let resolvedURL = reference.resolvedURL {
                    let resolvedCandidates = [
                        resolvedURL.standardizedFileURL.path,
                        resolvedURL.resolvingSymlinksInPath().path,
                        Self.comparablePath(resolvedURL.standardizedFileURL.path)
                    ]
                    if resolvedCandidates.contains(where: { resolved in
                        normalizedPaths.contains(where: { resolved == $0 || resolved.hasPrefix($0 + "/") || $0.hasPrefix(resolved + "/") })
                    }) {
                        reasons.append(LocalModelStorageLockReason(
                            kind: .configurationReference,
                            detail: CoreText.format("被配置引用（%@）", "\(redact(reference.configurationURL.path, home: home))")
                        ))
                        break
                    }
                }
                let rawLowered = reference.rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !rawLowered.isEmpty,
                   normalizedAliases.contains(rawLowered)
                    || (ollamaTag != nil && Self.ollamaIdentifiersMatch(ollamaTag!, reference.rawValue)) {
                    reasons.append(LocalModelStorageLockReason(
                        kind: .configurationReference,
                        detail: CoreText.format("被配置引用（%@）", "\(redact(reference.configurationURL.path, home: home))")
                    ))
                    break
                }
            }
        }

        return reasons.cnUniqued(on: \.id)
    }

    private func verifySafeSubdirectory(
        relativePath: String,
        home: URL,
        expectedDevice: Int32
    ) -> SubdirectoryStatus {
        var current = home
        for component in relativePath.split(separator: "/") {
            current.appendPathComponent(String(component), isDirectory: true)
            guard let info = Self.lstatInfo(at: current.path) else {
                if errno == ENOENT || errno == ENOTDIR {
                    return .missing
                }
                return .unsafe("目录元数据无法读取，已跳过。")
            }
            let mode = info.st_mode & S_IFMT
            if mode == S_IFLNK {
                return .unsafe("检测到符号链接目录，出于边界安全未跟随。")
            }
            if info.st_dev != expectedDevice {
                return .unsafe("目录跨出主卷设备边界，已跳过。")
            }
            if mode != S_IFDIR {
                return .unsafe("目标路径不是目录，已跳过。")
            }
        }
        return .safe
    }

    private func collectRegularFiles(
        under root: URL,
        home: URL,
        expectedDevice: Int32,
        maximumDepth: Int,
        visitedEntries: inout Int,
        isComplete: inout Bool,
        issues: inout [LocalModelStorageIssue]
    ) -> [URL] {
        var files: [URL] = []
        var queue: [(url: URL, depth: Int)] = [(root, 0)]
        var cursor = 0

        while cursor < queue.count {
            let current = queue[cursor]
            cursor += 1

            guard let children = try? FileManager.default.contentsOfDirectory(
                at: current.url,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else {
                isComplete = false
                issues.append(LocalModelStorageIssue(
                    displayLocation: redact(current.url.path, home: home),
                    message: "子目录无法枚举，账本标记为不完整。"
                ))
                continue
            }

            for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                visitedEntries += 1
                if visitedEntries > maximumVisitedEntries {
                    isComplete = false
                    issues.append(LocalModelStorageIssue(
                        displayLocation: redact(root.path, home: home),
                        message: "模型目录扫描达到有界上限。"
                    ))
                    return files
                }
                guard let info = Self.lstatInfo(at: child.path) else {
                    isComplete = false
                    continue
                }
                if info.st_dev != expectedDevice {
                    isComplete = false
                    continue
                }
                let mode = info.st_mode & S_IFMT
                if mode == S_IFLNK {
                    isComplete = false
                    issues.append(LocalModelStorageIssue(
                        displayLocation: redact(child.path, home: home),
                        message: "跳过符号链接条目。"
                    ))
                    continue
                }
                if mode == S_IFREG {
                    files.append(child)
                } else if mode == S_IFDIR, current.depth < maximumDepth {
                    queue.append((child, current.depth + 1))
                }
            }
        }
        return files
    }

    private static func comparablePath(_ rawPath: String) -> String {
        if rawPath.hasPrefix("/private/var/") || rawPath == "/private/var"
            || rawPath.hasPrefix("/private/tmp/") || rawPath == "/private/tmp" {
            return String(rawPath.dropFirst("/private".count))
        }
        return rawPath
    }

    private func redact(_ path: String, home: URL) -> String {
        let baseCandidates = [
            home.path,
            home.standardizedFileURL.path,
            home.resolvingSymlinksInPath().path
        ]
        var candidates = baseCandidates
        for item in baseCandidates {
            if item.hasPrefix("/private/") {
                candidates.append(String(item.dropFirst("/private".count)))
            } else if item.hasPrefix("/var/") || item == "/var" || item.hasPrefix("/tmp/") || item == "/tmp" {
                candidates.append("/private" + item)
            }
        }
        for candidateHome in Set(candidates).sorted(by: { $0.count > $1.count }) where !candidateHome.isEmpty {
            if path == candidateHome { return "~" }
            if path.hasPrefix(candidateHome + "/") {
                return "~/" + path.dropFirst(candidateHome.count + 1)
            }
        }
        return path
    }

    private static func lstatInfo(at path: String) -> stat? {
        var info = stat()
        guard path.withCString({ lstat($0, &info) }) == 0 else { return nil }
        return info
    }

    private static func regularFileRecord(at url: URL, expectedDevice: Int32) -> PhysicalFileRecord? {
        guard let info = lstatInfo(at: url.path),
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_dev == expectedDevice else {
            return nil
        }
        let logicalBytes = max(0, Int64(info.st_size))
        let blockAllocated = max(0, Int64(info.st_blocks) * 512)
        let allocatedBytes = blockAllocated > 0 ? blockAllocated : logicalBytes
        let modifiedSeconds = Double(info.st_mtimespec.tv_sec)
            + (Double(info.st_mtimespec.tv_nsec) / 1_000_000_000)
        return PhysicalFileRecord(
            identity: StorageFileID(info),
            allocatedBytes: allocatedBytes,
            logicalBytes: logicalBytes,
            modifiedAt: Date(timeIntervalSince1970: modifiedSeconds)
        )
    }

    private static func parseOllamaManifest(
        data: Data,
        manifestURL: URL,
        manifestsRoot: URL,
        allocatedBytes: Int64,
        modifiedAt: Date?
    ) -> ParsedOllamaManifest? {
        let canonicalManifestPath = Self.comparablePath(manifestURL.resolvingSymlinksInPath().path)
        let canonicalRootPrefix = Self.comparablePath(manifestsRoot.resolvingSymlinksInPath().path) + "/"
        let fallbackRootPrefix = manifestsRoot.path + "/"
        let relative: String
        if canonicalManifestPath.hasPrefix(canonicalRootPrefix) {
            relative = String(canonicalManifestPath.dropFirst(canonicalRootPrefix.count))
        } else if manifestURL.path.hasPrefix(fallbackRootPrefix) {
            relative = String(manifestURL.path.dropFirst(fallbackRootPrefix.count))
        } else {
            return nil
        }
        let parts = relative.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 3,
              parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            return nil
        }
        let host = parts[0]
        let tagVersion = parts.last!
        let middle = parts.dropFirst().dropLast()
        let modelPath: String
        if host == "registry.ollama.ai" {
            if middle.count == 2, middle.first == "library" {
                modelPath = middle.last!
            } else {
                modelPath = middle.joined(separator: "/")
            }
        } else {
            modelPath = ([host] + middle).joined(separator: "/")
        }
        let tag = "\(modelPath):\(tagVersion)"
        guard isValidOllamaModelTag(tag) else { return nil }

        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let layers = object["layers"] as? [[String: Any]] else {
            return nil
        }

        var blobNames: [String] = []
        var declaredBytes: Int64 = 0

        if let config = object["config"] as? [String: Any],
           let configDigest = config["digest"] as? String {
            guard let blobName = ollamaBlobFileName(fromDigest: configDigest) else { return nil }
            blobNames.append(blobName)
            if let size = (config["size"] as? NSNumber)?.int64Value, size > 0 {
                declaredBytes += size
            }
        }

        for layer in layers {
            guard let digest = layer["digest"] as? String,
                  let blobName = ollamaBlobFileName(fromDigest: digest) else {
                return nil
            }
            blobNames.append(blobName)
            if let size = (layer["size"] as? NSNumber)?.int64Value, size > 0 {
                declaredBytes += size
            }
        }

        guard !blobNames.isEmpty else { return nil }

        return ParsedOllamaManifest(
            manifestURL: manifestURL,
            tag: tag,
            manifestDigest: CleanNestHex.sha256(data),
            manifestAllocatedBytes: allocatedBytes,
            modifiedAt: modifiedAt,
            referencedBlobNames: blobNames,
            declaredLogicalBytes: declaredBytes,
            quantization: ollamaQuantizationHint(tagVersion: tagVersion)
        )
    }

    private static func ollamaBlobFileName(fromDigest rawDigest: String) -> String? {
        let parts = rawDigest.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
              parts[0] == "sha256",
              parts[1].count == 64,
              parts[1].allSatisfy(\.isHexDigit) else {
            return nil
        }
        return "sha256-\(parts[1].lowercased())"
    }

    private static func ollamaAliases(for tag: String) -> [String] {
        var aliases = [tag]
        if tag.lowercased().hasSuffix(":latest") {
            aliases.append(String(tag.dropLast(":latest".count)))
        }
        return aliases
    }

    private static func ollamaIdentifiersMatch(_ canonicalTag: String, _ candidate: String) -> Bool {
        let lhs = canonicalTag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var rhs = candidate.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lhs.isEmpty, !rhs.isEmpty else { return false }
        if !rhs.contains(":") {
            rhs += ":latest"
        }
        if rhs.hasPrefix("registry.ollama.ai/library/") {
            rhs = String(rhs.dropFirst("registry.ollama.ai/library/".count))
        } else if rhs.hasPrefix("library/") {
            rhs = String(rhs.dropFirst("library/".count))
        }
        return lhs == rhs
    }

    private static func ollamaQuantizationHint(tagVersion: String) -> String? {
        let tokens = tagVersion.uppercased().split(whereSeparator: { $0 == "-" || $0 == "." })
        return tokens.first { token in
            isQuantizationToken(token)
        }.map(String.init)
    }

    private static func huggingFaceAlias(fromFolderName folderName: String) -> String {
        let raw = String(folderName.dropFirst("models--".count))
        let parts = raw.components(separatedBy: "--").filter { !$0.isEmpty }
        return parts.count >= 2 ? parts.joined(separator: "/") : raw
    }

    private static func detectQuantization(at configURL: URL) -> String? {
        guard let size = try? configURL.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size > 0, size <= 2 * 1_048_576,
              let data = try? Data(contentsOf: configURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let q = (json["quantization_config"] as? [String: Any]) ?? (json["quantization"] as? [String: Any])
        if let bits = (q?["bits"] as? NSNumber)?.intValue {
            return "\(bits)-bit"
        }
        if let method = q?["quant_method"] as? String, !method.isEmpty {
            return method
        }
        return nil
    }

    private static func ggufQuantizationHint(fileName: String) -> String? {
        let tokens = fileName.uppercased().split(whereSeparator: { $0 == "-" || $0 == "." })
        return tokens.first { token in
            isQuantizationToken(token)
        }.map(String.init)
    }

    private static func isQuantizationToken(_ token: Substring) -> Bool {
        if ["F16", "FP16", "BF16", "F32", "FP8"].contains(token) {
            return true
        }
        if token.hasPrefix("Q"), let second = token.dropFirst().first, second.isNumber {
            return true
        }
        if token.hasPrefix("IQ"), let third = token.dropFirst(2).first, third.isNumber {
            return true
        }
        return false
    }
}
