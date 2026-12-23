import Foundation

public struct SpaceSavingPrescription: Codable, Equatable, Sendable {
    public enum Tool: String, Codable, Sendable { case cargo, uv, pnpm }
    public let tool: Tool
    public let configuration: String
    public let snippet: String
    public let guidance: String
    public let worktreeCount: Int
    /// Observed bytes outside the largest copy. Reuse depends on package,
    /// target and volume compatibility. This is not immediately reclaimable.
    public let potentialAvoidedBytes: Int64
}

public extension SpaceSavingAdvisor {
    static func prescriptions(for artifacts: [WorktreeArtifact]) -> [SpaceSavingPrescription] {
        var cards: [SpaceSavingPrescription] = []
        func suggest(
            _ tool: SpaceSavingPrescription.Tool, kinds: Set<String>,
            configuration: String, snippet: String, guidance: String
        ) {
            let groups = Dictionary(grouping: artifacts.filter { kinds.contains($0.kind) }, by: \.worktree)
            guard groups.count >= 2 else { return }
            let sizes = groups.values.map { items in items.reduce(Int64(0)) { $0 + $1.allocatedBytes } }
            let total = sizes.reduce(0, +)
            if tool == .cargo && groups.count < 3 && total < 10 * 1_073_741_824 { return }
            cards.append(.init(tool: tool, configuration: configuration, snippet: snippet,
                               guidance: guidance, worktreeCount: groups.count,
                               potentialAvoidedBytes: max(0, total - (sizes.max() ?? 0))))
        }
        suggest(.cargo, kinds: ["target"], configuration: "~/.cargo/config.toml",
                snippet: "[build]\ntarget-dir = \"~/.cache/cargo-target\"",
                guidance: CoreText.format("共享构建目录可复用兼容的 Rust 依赖，同时构建可能需要等待。"))
        suggest(.uv, kinds: ["__pycache__", ".pytest_cache", ".venv", "venv"], configuration: "uv.toml",
                snippet: "link-mode = \"clone\"",
                guidance: CoreText.format("在同一 APFS 卷上克隆依赖，减少多个 Python 环境的重复写入。"))
        suggest(.pnpm, kinds: ["node_modules"], configuration: ".npmrc",
                snippet: "package-import-method = clone-or-copy",
                guidance: CoreText.format("优先从同一 APFS 卷的存储区克隆依赖，不支持时复制。"))
        return cards
    }
}

/// Construct once with the scan results. Layer count is bounded by the
/// category and tier enums, independent of the number of paths scanned.
public struct SpatialStorageStageSnapshot: Codable, Equatable, Sendable {
    public enum Category: String, Codable, Sendable {
        case regularCaches, worktreeBuilds, localModels, toolchains
    }

    public struct Layer: Codable, Equatable, Sendable {
        public let category: Category
        public let tier: SpaceSavingTier
        public let allocatedBytes: Int64
        public let reclaimableBytes: Int64
        public let protectedBytes: Int64
        public let prescriptionCount: Int
        public let destination: SpaceSavingDestination
    }

    public let allocatedBytes: Int64
    public let reclaimableBytes: Int64
    public let protectedBytes: Int64
    public let prescriptionCount: Int
    public let layers: [Layer]

    public init(
        regularCaches: [CleanupCandidate], artifacts: [WorktreeArtifact], models: LocalModelStorageLedgerSnapshot,
        revisions: [ToolchainRevision], prescriptionCount: Int
    ) {
        var result: [Layer] = []
        func append(
            _ category: Category, _ tier: SpaceSavingTier, _ bytes: Int64,
            protected: Int64 = 0, cards: Int = 0, destination: SpaceSavingDestination
        ) {
            result.append(.init(category: category, tier: tier, allocatedBytes: bytes,
                                reclaimableBytes: tier == .safeRebuildable ? bytes : 0,
                                protectedBytes: min(bytes, protected), prescriptionCount: cards, destination: destination))
        }
        func normalized(_ url: URL) -> String {
            IdleStorageProbe.systemPath(url.standardizedFileURL.path)
        }
        let specialized = Set(artifacts.map { normalized($0.directory) } + revisions.map { normalized($0.directory) })
        var seenRegularPaths = Set<String>()
        let regularCandidates = regularCaches.filter { candidate in
            guard [.developer, .appCache, .logs, .packageManager].contains(candidate.kind) else { return false }
            let path = normalized(candidate.url)
            guard seenRegularPaths.insert(path).inserted else { return false }
            return !specialized.contains { scoped in
                path == scoped || path.hasPrefix(scoped + "/") || scoped.hasPrefix(path + "/")
            }
        }
        let regular = regularCandidates.filter { candidate in
            let path = normalized(candidate.url)
            return !regularCandidates.contains { other in
                let otherPath = normalized(other.url)
                return otherPath != path && otherPath.hasPrefix(path + "/")
            }
        }
        for tier in [SpaceSavingTier.safeRebuildable, .reviewableAssets] {
            let bytes = regular.filter { $0.isRecommended == (tier == .safeRebuildable) }
                .reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
            append(.regularCaches, tier, bytes,
                   destination: tier == .safeRebuildable ? .cleanupRecommended : .cleanupAllReview)
        }
        for tier in SpaceSavingTier.allCases {
            let bytes = artifacts.filter { $0.tier == tier }.reduce(Int64(0)) { $0 + $1.allocatedBytes }
            append(.worktreeBuilds, tier, bytes, cards: tier == .safeRebuildable ? prescriptionCount : 0,
                   destination: .agentWorkspace)
        }
        let inUse = min(models.totalPhysicalBytes, models.cacheReview?.protectedBytes ??
            models.entries.filter { $0.shield != nil }.reduce(Int64(0)) { $0 + $1.exclusiveBytes })
        append(.localModels, .reviewableAssets, models.totalPhysicalBytes - inUse, destination: .localModels)
        append(.localModels, .accountingDisclosure, inUse, protected: inUse, destination: .localModels)
        for tier in [SpaceSavingTier.safeRebuildable, .accountingDisclosure] {
            let entries = revisions.filter { $0.tier == tier }
            append(.toolchains, tier, entries.reduce(Int64(0)) { $0 + $1.allocatedBytes },
                   protected: entries.filter { $0.disposition == .active }.reduce(Int64(0)) { $0 + $1.allocatedBytes },
                   destination: .developerNativeTools)
        }
        layers = result
        allocatedBytes = result.reduce(0) { $0 + $1.allocatedBytes }
        reclaimableBytes = result.reduce(0) { $0 + $1.reclaimableBytes }
        protectedBytes = result.reduce(0) { $0 + $1.protectedBytes }
        self.prescriptionCount = prescriptionCount
    }
}

public struct StorageSlimmingReport: Codable, Equatable, Sendable {
    public let artifacts: [WorktreeArtifact]
    public let models: LocalModelStorageLedgerSnapshot
    public let revisions: [ToolchainRevision]
    public let prescriptions: [SpaceSavingPrescription]
    public let stage: SpatialStorageStageSnapshot

    public init(
        regularCaches: [CleanupCandidate], artifacts: [WorktreeArtifact],
        models: LocalModelStorageLedgerSnapshot, revisions: [ToolchainRevision]
    ) {
        self.artifacts = artifacts
        self.models = models
        self.revisions = revisions
        prescriptions = SpaceSavingAdvisor.prescriptions(for: artifacts)
        stage = SpatialStorageStageSnapshot(regularCaches: regularCaches, artifacts: artifacts,
                                            models: models, revisions: revisions, prescriptionCount: prescriptions.count)
    }
}
