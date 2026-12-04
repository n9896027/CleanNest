import Foundation

public enum SpaceSavingTier: String, CaseIterable, Codable, Identifiable, Sendable {
    case safeRebuildable
    case reviewableAssets
    case accountingDisclosure

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .safeRebuildable:
            return "低风险可即刻释放"
        case .reviewableAssets:
            return "按需精简的大体积资产"
        case .accountingDisclosure:
            return "系统可回收与稀疏盘真相"
        }
    }

    public var subtitle: String {
        switch self {
        case .safeRebuildable:
            return "均为可自动重建的缓存、悬空构建层或失效模拟器，不影响源码、会话与数据库卷。"
        case .reviewableAssets:
            return "占用往往达数 GB 至数十 GB，属于闲置模型、大型应用或归档备份，建议核对后按需瘦身。"
        case .accountingDisclosure:
            return "解释 Finder 可用空间与真实 APFS 物理块差额，避免盲目误删有效数据。"
        }
    }
}

public enum SpaceSavingDestination: String, Codable, Equatable, Hashable, Sendable {
    case cleanupRecommended
    case cleanupAllReview
    case containersAndSimulators
    case developerNativeTools
    case agentWorkspace
    case localModels
    case largeApplications
    case diskAnalyzerHome
    case diskAnalyzerVolume
    case systemDataSheet
}

public struct SpaceSavingRecommendation: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let tier: SpaceSavingTier
    public let badge: String
    public let title: String
    public let contextLabel: String?
    public let summary: String
    public let estimatedBytes: Int64
    public let itemCount: Int
    public let actionTitle: String
    public let destination: SpaceSavingDestination

    public init(
        id: String,
        tier: SpaceSavingTier,
        badge: String,
        title: String,
        contextLabel: String? = nil,
        summary: String,
        estimatedBytes: Int64,
        itemCount: Int = 0,
        actionTitle: String,
        destination: SpaceSavingDestination
    ) {
        self.id = id
        self.tier = tier
        self.badge = badge
        self.title = title
        self.contextLabel = contextLabel
        self.summary = summary
        self.estimatedBytes = max(0, estimatedBytes)
        self.itemCount = max(0, itemCount)
        self.actionTitle = actionTitle
        self.destination = destination
    }
}

public struct SpaceSavingAdvisorReport: Codable, Equatable, Sendable {
    public let generatedAt: Date
    public let volumeTotalBytes: Int64
    public let volumeUsedBytes: Int64
    public let volumeAvailableBytes: Int64
    public let apfsPurgeableBytes: Int64
    public let safeImmediateBytes: Int64
    public let reviewableAssetBytes: Int64
    public let readyNativeToolCount: Int
    public let recommendations: [SpaceSavingRecommendation]

    public init(
        generatedAt: Date = Date(),
        volumeTotalBytes: Int64,
        volumeUsedBytes: Int64,
        volumeAvailableBytes: Int64,
        apfsPurgeableBytes: Int64,
        safeImmediateBytes: Int64,
        reviewableAssetBytes: Int64,
        readyNativeToolCount: Int,
        recommendations: [SpaceSavingRecommendation]
    ) {
        self.generatedAt = generatedAt
        self.volumeTotalBytes = max(0, volumeTotalBytes)
        self.volumeUsedBytes = max(0, volumeUsedBytes)
        self.volumeAvailableBytes = max(0, volumeAvailableBytes)
        self.apfsPurgeableBytes = max(0, apfsPurgeableBytes)
        self.safeImmediateBytes = max(0, safeImmediateBytes)
        self.reviewableAssetBytes = max(0, reviewableAssetBytes)
        self.readyNativeToolCount = max(0, readyNativeToolCount)
        self.recommendations = recommendations
    }

    public var totalActionableBytes: Int64 {
        safeImmediateBytes + reviewableAssetBytes
    }

    public var usedFraction: Double {
        guard volumeTotalBytes > 0 else { return 0 }
        return min(1, max(0, Double(volumeUsedBytes) / Double(volumeTotalBytes)))
    }

    public var projectedAvailableBytesAfterSafeCleanup: Int64 {
        guard volumeTotalBytes > 0 else { return volumeAvailableBytes + safeImmediateBytes }
        return min(volumeTotalBytes, volumeAvailableBytes + safeImmediateBytes)
    }

    public func recommendations(for tier: SpaceSavingTier) -> [SpaceSavingRecommendation] {
        recommendations.filter { $0.tier == tier }
    }
}

public enum SpaceSavingAdvisor {
    private static let coveredSystemDataLocationIDs: Set<String> = [
        "docker", "orbstack", "colima", "lima",
        "ollama", "huggingface", "lmstudio",
        "simulators", "claude-vm",
        "xcode-build", "xcode-archives", "user-logs", "npm", "pip"
    ]

    public static func evaluate(
        volume: DiskVolumeSnapshot?,
        cleanupCandidates: [CleanupCandidate],
        containerSnapshot: ContainerSimulatorSnapshot?,
        nativeTools: NativeDeveloperStorageSnapshot?,
        agentSnapshot: AgentWorkspaceSnapshot?,
        modelLedger: LocalModelStorageLedgerSnapshot?,
        applications: [InstalledApplication],
        systemData: SystemDataReport?,
        diskReport: DiskReport?,
        now: Date = Date()
    ) -> SpaceSavingAdvisorReport {
        var recommendations: [SpaceSavingRecommendation] = []
        var safeImmediateBytes: Int64 = 0
        var reviewableAssetBytes: Int64 = 0

        // 1. Cleanup candidates (split strictly into recommended vs manual review)
        let recommendedCleanup = cleanupCandidates.filter(\.isRecommended)
        let recommendedCleanupBytes = recommendedCleanup.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
        if !recommendedCleanup.isEmpty, recommendedCleanupBytes > 0 {
            safeImmediateBytes += recommendedCleanupBytes
            recommendations.append(
                SpaceSavingRecommendation(
                    id: "cleanup-recommended",
                    tier: .safeRebuildable,
                    badge: "CACHE",
                    title: "清理推荐开发与系统缓存",
                    summary: "包含静置构建产物、过期缓存与旧日志，默认移入 macOS 废纸篓并记录恢复账本。",
                    estimatedBytes: recommendedCleanupBytes,
                    itemCount: recommendedCleanup.count,
                    actionTitle: "一键预选推荐项",
                    destination: .cleanupRecommended
                )
            )
        }

        let reviewCleanup = cleanupCandidates.filter { !$0.isRecommended }
        let reviewCleanupBytes = reviewCleanup.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
        if !reviewCleanup.isEmpty, reviewCleanupBytes >= 50_000_000 {
            reviewableAssetBytes += reviewCleanupBytes
            recommendations.append(
                SpaceSavingRecommendation(
                    id: "cleanup-review",
                    tier: .reviewableAssets,
                    badge: "REVIEW",
                    title: "复核下载安装包、归档与重复文件",
                    summary: "含下载目录旧安装包、Xcode 发布归档或重复文件，需由你逐项确认后再移入废纸篓。",
                    estimatedBytes: reviewCleanupBytes,
                    itemCount: reviewCleanup.count,
                    actionTitle: "前往逐项复核",
                    destination: .cleanupAllReview
                )
            )
        }

        // 2. Container BuildKit / dangling layers & Xcode Simulators
        if let containerSnapshot {
            let dockerSafeBytes = max(0, containerSnapshot.dockerDaemon.buildCacheReclaimableBytes)
                + max(0, containerSnapshot.dockerDaemon.danglingImageBytes)
            let simSafeBytes = max(0, containerSnapshot.simulator.unavailableBytes)
                + (containerSnapshot.simulator.bootedDeviceCount == 0
                    ? max(0, containerSnapshot.simulator.coreSimulatorCacheBytes)
                    : 0)
            let combinedSafeContainerSim = dockerSafeBytes + simSafeBytes
            if combinedSafeContainerSim > 0 {
                safeImmediateBytes += combinedSafeContainerSim
                var itemCount = containerSnapshot.dockerDaemon.danglingImageCount
                    + containerSnapshot.simulator.unavailableShutdownCount
                if containerSnapshot.dockerDaemon.buildCacheReclaimableBytes > 0 { itemCount += 1 }
                if containerSnapshot.simulator.bootedDeviceCount == 0,
                   containerSnapshot.simulator.coreSimulatorCacheBytes > 0 {
                    itemCount += 1
                }
                recommendations.append(
                    SpaceSavingRecommendation(
                        id: "containers-simulators-safe",
                        tier: .safeRebuildable,
                        badge: "CONTAINER",
                        title: "回收容器悬空层与旧版模拟器缓存",
                        summary: "数据卷（Volumes）与运行中容器 100% 硬只读锁定；仅清理 BuildKit 悬空缓存、<none> 镜像层、失效旧模拟器及共享 dyld 缓存。",
                        estimatedBytes: combinedSafeContainerSim,
                        itemCount: max(1, itemCount),
                        actionTitle: "管理容器与模拟器",
                        destination: .containersAndSimulators
                    )
                )
            }

            if containerSnapshot.simulator.runtimeDeletableBytes >= 500_000_000 {
                reviewableAssetBytes += containerSnapshot.simulator.runtimeDeletableBytes
                recommendations.append(
                    SpaceSavingRecommendation(
                        id: "simulator-runtimes",
                        tier: .reviewableAssets,
                        badge: "SIMULATOR",
                        title: "检查可精简的 Xcode 系统级模拟器运行时",
                        summary: "多版本 iOS / watchOS / tvOS Cryptex 运行时镜像体积较大；若无需调试旧系统版本，可在 Xcode 或容器页核对。",
                        estimatedBytes: containerSnapshot.simulator.runtimeDeletableBytes,
                        itemCount: containerSnapshot.simulator.runtimes.filter(\.deletable).count,
                        actionTitle: "查看模拟器运行时",
                        destination: .containersAndSimulators
                    )
                )
            }

            let activeDisks = containerSnapshot.virtualDisks.filter { $0.exists && $0.allocatedBytes >= 500_000_000 }
            let totalVMAllocated = activeDisks.reduce(Int64(0)) { $0 + $1.allocatedBytes }
            if totalVMAllocated > 0 {
                recommendations.append(
                    SpaceSavingRecommendation(
                        id: "container-vm-disclosure",
                        tier: .accountingDisclosure,
                        badge: "VM DISK",
                        title: "容器虚拟磁盘真实物理占用对账",
                        summary: "Docker Desktop / OrbStack / Apple Container 等虚拟盘按 APFS 物理块实占统计（内含数据库卷与基础镜像，切勿直接删除整个虚拟盘文件）。",
                        estimatedBytes: totalVMAllocated,
                        itemCount: activeDisks.count,
                        actionTitle: "查看虚拟盘对账",
                        destination: .containersAndSimulators
                    )
                )
            }
        }

        // 3. Native Developer CLI Tools (Homebrew, uv, pnpm, Hugging Face prune)
        let readyTools = (nativeTools?.entries ?? []).filter {
            $0.state == .ready && $0.supportsNativeCleanup && $0.tool != .xcodeSimulator
        }
        if !readyTools.isEmpty {
            let names = readyTools.map(\.tool.displayName).joined(separator: " / ")
            recommendations.append(
                SpaceSavingRecommendation(
                    id: "native-dev-tools",
                    tier: .safeRebuildable,
                    badge: "BREW · CLI",
                    title: "执行原生开发工具官方预演瘦身",
                    contextLabel: names,
                    summary: "调用 Homebrew（brew cleanup -s）、uv、pnpm 等官方子命令回收历史旧包副本，保留当前已安装环境。",
                    estimatedBytes: 0,
                    itemCount: readyTools.count,
                    actionTitle: "打开原生工具瘦身",
                    destination: .developerNativeTools
                )
            )
        }

        // 4. AI Agent Workspace regenerable caches & reviewable backups
        if let agentSnapshot {
            var agentRegenerableBytes: Int64 = 0
            var agentRegenerableCount = 0
            var agentReviewBytes: Int64 = 0
            var agentReviewCount = 0

            for agent in agentSnapshot.detectedAgents {
                for artifact in agent.artifacts {
                    switch artifact.disposition {
                    case .regenerable:
                        let reclaim = artifact.previewBytes > 0 ? artifact.previewBytes : artifact.allocatedBytes
                        if reclaim > 0 {
                            agentRegenerableBytes += reclaim
                            agentRegenerableCount += 1
                        }
                    case .review:
                        let reclaim = artifact.previewBytes > 0 ? artifact.previewBytes : artifact.allocatedBytes
                        if reclaim > 0 {
                            agentReviewBytes += reclaim
                            agentReviewCount += 1
                        }
                    case .protected, .keep, .unknown:
                        break
                    }
                }
            }

            if agentRegenerableBytes >= 20_000_000 {
                safeImmediateBytes += agentRegenerableBytes
                recommendations.append(
                    SpaceSavingRecommendation(
                        id: "agent-regenerable",
                        tier: .safeRebuildable,
                        badge: "AGENT",
                        title: "回收 AI Agent 可再生缓存与旧日志",
                        summary: "仅包含已退出活跃占用的 Agent 缓存与临时输出；活跃会话、记忆库与凭据全程只读保护。",
                        estimatedBytes: agentRegenerableBytes,
                        itemCount: agentRegenerableCount,
                        actionTitle: "前往 Agent 工作区",
                        destination: .agentWorkspace
                    )
                )
            }

            if agentReviewBytes >= 100_000_000 {
                reviewableAssetBytes += agentReviewBytes
                recommendations.append(
                    SpaceSavingRecommendation(
                        id: "agent-review",
                        tier: .reviewableAssets,
                        badge: "AGENT",
                        title: "复核 AI Agent 历史备份与生成媒体",
                        summary: "包含历史升级备份目录或本地生成图片视频资产，支持备份优先处置与恢复。",
                        estimatedBytes: agentReviewBytes,
                        itemCount: agentReviewCount,
                        actionTitle: "复核 Agent 账本",
                        destination: .agentWorkspace
                    )
                )
            }
        }

        // 5. Local LLM weights & orphan blobs (using deduplicated exclusiveBytes)
        if let modelLedger {
            let orphanBlobBytes = modelLedger.orphanBlobs.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
            if orphanBlobBytes > 0 {
                safeImmediateBytes += orphanBlobBytes
                recommendations.append(
                    SpaceSavingRecommendation(
                        id: "model-orphan-blobs",
                        tier: .safeRebuildable,
                        badge: "LLM BLOB",
                        title: "清理中断下载或无引用的孤儿模型分片",
                        summary: "这些分片未被任何 Ollama 清单或模型配置引用，移入废纸篓不影响现有可用模型。",
                        estimatedBytes: orphanBlobBytes,
                        itemCount: modelLedger.orphanBlobs.count,
                        actionTitle: "清理孤儿分片",
                        destination: .localModels
                    )
                )
            }

            let unlockedModels = modelLedger.entries.filter { $0.lockReasons.isEmpty && $0.exclusiveBytes >= 200_000_000 }
            let unlockedExclusiveBytes = unlockedModels.reduce(Int64(0)) { $0 + max(0, $1.exclusiveBytes) }
            if unlockedExclusiveBytes > 0 {
                reviewableAssetBytes += unlockedExclusiveBytes
                recommendations.append(
                    SpaceSavingRecommendation(
                        id: "model-dormant-weights",
                        tier: .reviewableAssets,
                        badge: "LLM",
                        title: "精简未在运行的闲置本地大模型权重",
                        summary: "已按硬链接与 APFS 克隆扣除共享层，仅统计移除后真正可释放的独占物理空间。",
                        estimatedBytes: unlockedExclusiveBytes,
                        itemCount: unlockedModels.count,
                        actionTitle: "管理本地模型",
                        destination: .localModels
                    )
                )
            }
        }

        // 6. Large installed applications (>= 1 GB non-system apps)
        let largeApps = applications.filter { app in
            guard app.allocatedBytes >= 1_000_000_000 else { return false }
            let path = app.url.standardizedFileURL.path
            guard !path.hasPrefix("/System/") else { return false }
            if let bundleID = app.bundleIdentifier, bundleID == "com.zone.cleannest" || bundleID.hasPrefix("com.apple.") {
                return false
            }
            return true
        }.sorted { $0.allocatedBytes > $1.allocatedBytes }

        if !largeApps.isEmpty {
            let largeAppsBytes = largeApps.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
            reviewableAssetBytes += largeAppsBytes
            recommendations.append(
                SpaceSavingRecommendation(
                    id: "large-applications",
                    tier: .reviewableAssets,
                    badge: "APP",
                    title: "复核 1 GB 以上大型应用与关联残留",
                    summary: "列出本机占用最大的非系统应用（如大型 IDE、创意套件或游戏），支持连同孤儿缓存一并移入废纸篓。",
                    estimatedBytes: largeAppsBytes,
                    itemCount: largeApps.count,
                    actionTitle: "按体积查看应用",
                    destination: .largeApplications
                )
            )
        }

        // 7. Additional uncovered System Data items (iOS backups, Android SDK, Rust Cargo, Gradle, Maven, etc.)
        if let systemData {
            let extraItems = systemData.items.filter { item in
                guard item.status == .measured,
                      let bytes = item.allocatedBytes,
                      bytes >= 500_000_000,
                      !coveredSystemDataLocationIDs.contains(item.location.id) else {
                    return false
                }
                return true
            }
            let extraBytes = extraItems.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes ?? 0) }
            if extraBytes > 0 {
                reviewableAssetBytes += extraBytes
                recommendations.append(
                    SpaceSavingRecommendation(
                        id: "system-data-extra",
                        tier: .reviewableAssets,
                        badge: "SYS DATA",
                        title: "检查设备备份与语言工具链仓库（Cargo / Gradle / 手机备份等）",
                        summary: "这些目录往往隐藏在系统数据中占用数 GB，建议对照用途说明通过对应包管理器或 Finder 精简。",
                        estimatedBytes: extraBytes,
                        itemCount: extraItems.count,
                        actionTitle: "打开系统数据清单",
                        destination: .systemDataSheet
                    )
                )
            }
        }

        // 8. Disk Browse top directory / deep folder locator
        if let diskReport, let largest = diskReport.entries.first, largest.bytes >= 1_000_000_000 {
            recommendations.append(
                SpaceSavingRecommendation(
                    id: "disk-top-directory",
                    tier: .accountingDisclosure,
                    badge: "TREEMAP",
                    title: "定位当前最大目录与超大单文件",
                    contextLabel: largest.name,
                    summary: "在磁盘浏览中按文件夹层级与超大单文件下钻，直观找出个人大项目、视频素材或隐藏大目录。",
                    estimatedBytes: largest.bytes,
                    itemCount: diskReport.entries.count,
                    actionTitle: "打开磁盘浏览",
                    destination: .diskAnalyzerHome
                )
            )
        } else {
            recommendations.append(
                SpaceSavingRecommendation(
                    id: "disk-analyze-home-entry",
                    tier: .accountingDisclosure,
                    badge: "TREEMAP",
                    title: "免授权扫描个人主目录与大文件分布",
                    summary: "无需先开启完全磁盘访问权限，一键透视主目录与启动卷的大文件夹、文件类型与长期未动大文件。",
                    estimatedBytes: 0,
                    itemCount: 0,
                    actionTitle: "分析个人主目录",
                    destination: .diskAnalyzerHome
                )
            )
        }

        // 9. APFS purgeable space disclosure
        let totalBytes = volume?.totalBytes ?? 0
        let availableBytes = volume?.availableBytes ?? 0
        let usedBytes = volume?.usedBytes ?? max(0, totalBytes - availableBytes)
        let purgeableBytes = volume?.purgeableDisclosure?.purgeableDeltaBytes ?? 0
        if purgeableBytes >= 1_000_000_000 {
            recommendations.append(
                SpaceSavingRecommendation(
                    id: "apfs-purgeable-disclosure",
                    tier: .accountingDisclosure,
                    badge: "APFS",
                    title: "macOS 系统另估可自动回收空间（Time Machine 本地快照与系统缓存）",
                    summary: "当需要写入大文件时 macOS 会自动按需回收其中一部分，这解释了为何 Finder 显示的可用空间高于物理空闲块。",
                    estimatedBytes: purgeableBytes,
                    itemCount: 1,
                    actionTitle: "对账整盘空间",
                    destination: .diskAnalyzerVolume
                )
            )
        }

        recommendations.sort { lhs, rhs in
            let tierOrder: (SpaceSavingTier) -> Int = { tier in
                switch tier {
                case .safeRebuildable: return 0
                case .reviewableAssets: return 1
                case .accountingDisclosure: return 2
                }
            }
            let lt = tierOrder(lhs.tier)
            let rt = tierOrder(rhs.tier)
            if lt != rt { return lt < rt }
            if lhs.estimatedBytes != rhs.estimatedBytes {
                return lhs.estimatedBytes > rhs.estimatedBytes
            }
            return lhs.id < rhs.id
        }

        let _ = now
        return SpaceSavingAdvisorReport(
            generatedAt: now,
            volumeTotalBytes: totalBytes,
            volumeUsedBytes: usedBytes,
            volumeAvailableBytes: availableBytes,
            apfsPurgeableBytes: purgeableBytes,
            safeImmediateBytes: safeImmediateBytes,
            reviewableAssetBytes: reviewableAssetBytes,
            readyNativeToolCount: readyTools.count,
            recommendations: recommendations
        )
    }
}
