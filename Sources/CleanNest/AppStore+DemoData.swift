import AppKit
import Combine
import Darwin
import Foundation
import ServiceManagement
import CleanNestCore
import CleanNestMutation


@MainActor
extension AppStore {
    static let demoHome = URL(fileURLWithPath: "/Users/demo", isDirectory: true)

    func seedDemoAgentWorkspace(home: URL) {
        let now = Date()
        func candidate(
            provider: AgentWorkspaceProvider,
            kind: AgentArtifactKind,
            relativePath: String,
            bytes: Int64,
            fileID: UInt64
        ) -> AgentWorkspaceActionCandidate {
            AgentWorkspaceActionCandidate(
                id: "demo:\(provider.rawValue):\(kind.rawValue):\(fileID)",
                provider: provider,
                kind: kind,
                path: home.appendingPathComponent(relativePath).path,
                identity: AgentWorkspaceFileIdentity(
                    deviceID: 1,
                    fileID: fileID,
                    ownerUserID: UInt32(getuid()),
                    logicalBytes: bytes,
                    allocatedBytes: bytes,
                    modificationSeconds: Int64(now.addingTimeInterval(-7_200).timeIntervalSince1970),
                    modificationNanoseconds: 0
                ),
                scannedAt: now
            )
        }
        func artifact(
            provider: AgentWorkspaceProvider,
            kind: AgentArtifactKind,
            path: String,
            bytes: Int64,
            files: Int,
            active: Int = 0,
            recent: Int = 0,
            old: Int = 0,
            preview: Int64 = 0,
            largest: Int64,
            disposition: AgentArtifactDisposition,
            protections: [String] = [],
            candidates: [AgentWorkspaceActionCandidate] = []
        ) -> AgentWorkspaceArtifact {
            AgentWorkspaceArtifact(
                id: "\(provider.rawValue):\(kind.rawValue)",
                provider: provider,
                kind: kind,
                sourcePaths: [home.appendingPathComponent(path).path],
                allocatedBytes: bytes,
                logicalBytes: bytes,
                fileCount: files,
                directoryCount: max(1, files / 8),
                activeFileCount: active,
                recentlyModifiedFileCount: recent,
                oldFileCount: old,
                previewBytes: preview,
                largestFileBytes: largest,
                largestFilePath: home.appendingPathComponent(path).appendingPathComponent("example.jsonl").path,
                latestModificationDate: now.addingTimeInterval(recent > 0 ? -80 : -5 * 86_400),
                disposition: disposition,
                protectionReasons: protections,
                isComplete: true,
                diagnostic: nil,
                actionCandidates: candidates
            )
        }

        let codex = AgentWorkspaceAgentSnapshot(
            provider: .codex,
            detected: true,
            artifacts: [
                artifact(
                    provider: .codex,
                    kind: .logs,
                    path: ".codex/logs",
                    bytes: 184_000_000,
                    files: 312,
                    old: 210,
                    preview: 172_000_000,
                    largest: 72_000_000,
                    disposition: .regenerable,
                    candidates: [
                        candidate(provider: .codex, kind: .logs, relativePath: ".codex/logs/agent-2026-07.log", bytes: 72_000_000, fileID: 11),
                        candidate(provider: .codex, kind: .logs, relativePath: ".codex/logs/tool-output.log", bytes: 46_000_000, fileID: 12)
                    ]
                ),
                artifact(
                    provider: .codex,
                    kind: .activeSessions,
                    path: ".codex/sessions",
                    bytes: 13_548_000_000,
                    files: 903,
                    active: 3,
                    recent: 7,
                    old: 368,
                    preview: 2_362_000_000,
                    largest: 655_000_000,
                    disposition: .protected,
                    protections: ["3 个会话文件正被 Codex 打开", "近 15 分钟仍有写入"]
                ),
                artifact(
                    provider: .codex,
                    kind: .backups,
                    path: ".codex/backups",
                    bytes: 1_746_000_000,
                    files: 44,
                    old: 18,
                    preview: 740_000_000,
                    largest: 210_000_000,
                    disposition: .review
                ),
                artifact(
                    provider: .codex,
                    kind: .generatedMedia,
                    path: ".codex/generated_images",
                    bytes: 424_000_000,
                    files: 86,
                    old: 21,
                    preview: 118_000_000,
                    largest: 38_000_000,
                    disposition: .review
                ),
                artifact(
                    provider: .codex,
                    kind: .stateAndIndexes,
                    path: ".codex/state_5.sqlite",
                    bytes: 162_000_000,
                    files: 19,
                    active: 4,
                    recent: 4,
                    largest: 92_000_000,
                    disposition: .protected,
                    protections: ["状态数据库正在使用", "直接删除会造成索引不一致"]
                )
            ]
        )
        let claude = AgentWorkspaceAgentSnapshot(
            provider: .claude,
            detected: true,
            artifacts: [
                artifact(
                    provider: .claude,
                    kind: .virtualMachines,
                    path: "Library/Application Support/Claude/vm_bundles",
                    bytes: 7_451_000_000,
                    files: 2_190,
                    largest: 1_180_000_000,
                    disposition: .keep,
                    protections: ["这是 Claude 的隔离运行环境，删除后可能需要重新下载"]
                ),
                artifact(
                    provider: .claude,
                    kind: .backups,
                    path: "Library/Application Support/Claude/cache-backup-20260605_002356",
                    bytes: 1_461_000_000,
                    files: 6_840,
                    old: 6_840,
                    preview: 1_461_000_000,
                    largest: 164_000_000,
                    disposition: .review
                ),
                artifact(
                    provider: .claude,
                    kind: .caches,
                    path: "Library/Application Support/Claude/Cache",
                    bytes: 552_000_000,
                    files: 4_620,
                    old: 2_410,
                    preview: 504_000_000,
                    largest: 58_000_000,
                    disposition: .regenerable,
                    candidates: [
                        candidate(provider: .claude, kind: .caches, relativePath: "Library/Application Support/Claude/Cache/data_0", bytes: 58_000_000, fileID: 21),
                        candidate(provider: .claude, kind: .caches, relativePath: "Library/Application Support/Claude/Cache/data_1", bytes: 41_000_000, fileID: 22),
                        candidate(provider: .claude, kind: .caches, relativePath: "Library/Application Support/Claude/Cache/data_2", bytes: 29_000_000, fileID: 23)
                    ]
                ),
                artifact(
                    provider: .claude,
                    kind: .activeSessions,
                    path: ".claude/projects",
                    bytes: 318_000_000,
                    files: 412,
                    active: 1,
                    recent: 3,
                    old: 94,
                    preview: 82_000_000,
                    largest: 71_000_000,
                    disposition: .protected,
                    protections: ["1 个会话文件正被 Claude 打开"]
                )
            ]
        )
        agentWorkspaceSnapshot = AgentWorkspaceSnapshot(
            capturedAt: now,
            previousCapturedAt: now.addingTimeInterval(-3600),
            agents: [codex, claude],
            alerts: [
                AgentWorkspaceAlert(
                    id: "codex:large-file",
                    level: .warning,
                    provider: .codex,
                    title: "Codex 出现超大单文件",
                    detail: "会话与工具输出中最大文件约 655 MB；已确认当前活跃会话并锁定。"
                ),
                AgentWorkspaceAlert(
                    id: "codex:active",
                    level: .info,
                    provider: .codex,
                    title: "Codex 存在正在使用的文件",
                    detail: "已确认 7 个文件被本机进程打开，相关项目不会进入回收执行。"
                )
            ],
            openFileProbeSucceeded: true,
            diagnostic: "演示模式：只展示合成的 Agent 元数据，不读取本机文件。"
        )
        agentWorkspacePhase = .ready
        agentWorkspaceDiagnostic = agentWorkspaceSnapshot?.diagnostic ?? "演示 Agent 工作区已就绪"
        let demoRecoveryID = UUID(uuidString: "77F8C956-52D0-41E0-A5EF-A41E5FB33D01")!
        let demoRecoveryItems = Array(claude.artifacts.flatMap(\.actionCandidates).prefix(2)).enumerated().map {
            AgentWorkspaceRecoveryItem(
                candidate: $0.element,
                archiveRelativePath: "staging/00000\($0.offset)",
                pendingFileName: "00000\($0.offset)"
            )
        }
        agentWorkspaceRecoveryRecords = [AgentWorkspaceRecoveryRecord(
            id: demoRecoveryID,
            createdAt: now.addingTimeInterval(-2_800),
            completedAt: now.addingTimeInterval(-2_760),
            status: .available,
            items: demoRecoveryItems,
            originalAllocatedBytes: 99_000_000,
            originalLogicalBytes: 99_000_000,
            archiveAllocatedBytes: 18_000_000,
            removedOriginalBytes: 99_000_000,
            apfsFreeBefore: 147_900_000_000,
            apfsFreeAfter: 147_978_000_000,
            diagnostic: "演示记录：备份已校验，可恢复。"
        )]
        var demoGraphNodes = AgentWorkspaceProvider.allCases.map { provider in
            AgentDependencyNode(
                id: "agent:\(provider.rawValue)",
                provider: provider,
                kind: .agent,
                title: provider.displayName,
                detail: provider == .xiaoyunque ? "仅检测·规则待验证" : "已验证只读适配",
                state: provider == .codex ? .running
                    : provider == .xiaoyunque ? .unverified
                    : [.claude, .kimi, .workBuddy, .openClaw].contains(provider) ? .detected : .notDetected
            )
        }
        demoGraphNodes += [
            AgentDependencyNode(id: "process:4242", provider: .codex, kind: .process, title: "Codex · PID 4242", detail: "内存 286 MB", state: .running),
            AgentDependencyNode(id: "data:codex", provider: .codex, kind: .data, title: "7 类本机数据", detail: "15.3 GB", state: .detected),
            AgentDependencyNode(id: "data:claude", provider: .claude, kind: .data, title: "4 类本机数据", detail: "9.8 GB", state: .detected),
            AgentDependencyNode(id: "app:kimi", provider: .kimi, kind: .application, title: "Kimi", detail: "com.moonshot.kimichat", state: .detected),
            AgentDependencyNode(id: "app:workbuddy", provider: .workBuddy, kind: .application, title: "WorkBuddy", detail: "com.workbuddy.workbuddy", state: .detected),
            AgentDependencyNode(id: "supervisor:openclaw", provider: .openClaw, kind: .supervisor, title: "ai.openclaw.gateway", detail: "用户 launchd 服务", state: .running),
            AgentDependencyNode(id: "model:qwen", provider: nil, kind: .localModel, title: "Qwen3-32B-Instruct-8bit", detail: "oMLX", state: .running)
        ]
        agentDependencyGraph = AgentDependencyGraphSnapshot(
            capturedAt: now,
            nodes: demoGraphNodes,
            edges: [
                AgentDependencyEdge(sourceID: "agent:codex", destinationID: "process:4242", relation: .runsAs, evidence: .exactProcess),
                AgentDependencyEdge(sourceID: "agent:codex", destinationID: "data:codex", relation: .storesDataIn, evidence: .verifiedDataRoot),
                AgentDependencyEdge(sourceID: "agent:claude", destinationID: "data:claude", relation: .storesDataIn, evidence: .verifiedDataRoot),
                AgentDependencyEdge(sourceID: "agent:kimi", destinationID: "app:kimi", relation: .installedAs, evidence: .exactBundleIdentifier),
                AgentDependencyEdge(sourceID: "agent:workBuddy", destinationID: "app:workbuddy", relation: .installedAs, evidence: .exactBundleIdentifier),
                AgentDependencyEdge(sourceID: "agent:openClaw", destinationID: "supervisor:openclaw", relation: .keptAliveBy, evidence: .launchdLabel),
                AgentDependencyEdge(sourceID: "process:4242", destinationID: "model:qwen", relation: .connectsToModel, evidence: .establishedTCPConnection)
            ],
            diagnostic: "演示模式：1 条 Agent 到本地模型关系由已建立 TCP 连接确认。"
        )
        nativeDeveloperStorageSnapshot = NativeDeveloperStorageSnapshot(
            capturedAt: now,
            entries: [
                NativeDeveloperStorageEntry(
                    tool: .gitWorktree,
                    state: .needsSelection,
                    executablePath: "/usr/bin/git",
                    summary: "选择单个 Git 仓库或包含多个仓库的工作目录后再预演",
                    detail: "不会遍历整台 Mac 猜测仓库。",
                    supportsNativeCleanup: true,
                    cleanupRisk: "只清理 Git 判定失效的管理记录。"
                ),
                NativeDeveloperStorageEntry(
                    tool: .uv,
                    state: .ready,
                    executablePath: "/Users/demo/.local/bin/uv",
                    scopePath: "/Users/demo/.cache/uv",
                    summary: "uv 报告缓存占用 3.42 GiB",
                    detail: "uv cache prune 只移除悬空构建与归档对象。",
                    preview: "~/.cache/uv · 3.42 GiB",
                    supportsNativeCleanup: true,
                    cleanupRisk: "只调用 uv cache prune，不传 --force。"
                ),
                NativeDeveloperStorageEntry(
                    tool: .pnpm,
                    state: .ready,
                    executablePath: "/opt/homebrew/bin/pnpm",
                    scopePath: "/Users/demo/Library/pnpm/store/v3",
                    summary: "pnpm 共享仓库当前分配 6.18 GB",
                    detail: "prune 只移除无项目引用的孤儿包。",
                    preview: "~/Library/pnpm/store/v3",
                    supportsNativeCleanup: true,
                    cleanupRisk: "显示占用不等于全部可释放物理块。"
                ),
                NativeDeveloperStorageEntry(
                    tool: .xcodeSimulator,
                    state: .ready,
                    executablePath: "/Applications/Xcode.app/Contents/Developer/usr/bin/simctl",
                    summary: "发现 2 台已关机的不可用模拟器（数据目录约 4.2 GB）",
                    detail: "可用模拟器不在清理范围内。",
                    preview: "iPhone 14 Pro (iOS-16-4) · Shutdown · 2.3 GB",
                    supportsNativeCleanup: true,
                    cleanupRisk: "只清理 unavailable 旧设备。"
                ),
                NativeDeveloperStorageEntry(
                    tool: .xcodeSimRuntime,
                    state: .ready,
                    executablePath: "/usr/bin/xcrun",
                    summary: "已发现 2 个模拟器运行时（共 15.8 GB，其中 1 个可在 Xcode 移除 · 7.9 GB）",
                    detail: "只读审计来自 xcrun simctl runtime list -j；系统级运行时镜像由 macOS Cryptex / Xcode 管理，请前往 Xcode → 设置 → Components（旧版为 Platforms）移除。",
                    preview: "iOS 18.2 (22C150) · 7.9 GB · Ready · 可在 Xcode 移除\niOS 17.5 (21F79) · 7.9 GB · Ready · 可在 Xcode 移除",
                    supportsNativeCleanup: false,
                    cleanupRisk: "模拟器运行时镜像受系统级权限保护，CleanNest 绝不执行提权删除或触碰 /Library/Developer/CoreSimulator/Images，仅提供只读审计与 Xcode 设置指引。"
                ),
                NativeDeveloperStorageEntry(
                    tool: .docker,
                    state: .ready,
                    executablePath: "/usr/local/bin/docker",
                    summary: "Docker 磁盘账本已读取",
                    detail: "4.8 GB 可回收；官方没有 system prune dry-run，保持只读。",
                    preview: "Images 12.4 GB · Reclaimable 3.1 GB\nBuild cache 2.2 GB · Reclaimable 1.7 GB",
                    supportsNativeCleanup: false,
                    cleanupRisk: "不会删除停止容器、网络或镜像。"
                ),
                NativeDeveloperStorageEntry(
                    tool: .huggingFace,
                    state: .ready,
                    executablePath: "/Users/demo/.local/bin/hf",
                    summary: "hf cache prune dry-run 已完成",
                    detail: "2 个未引用修订，预计 1.26 GB。",
                    preview: "Dry run: 2 revisions · 1.26 GB",
                    supportsNativeCleanup: true,
                    cleanupRisk: "移除后可能需要重新下载。"
                ),
                NativeDeveloperStorageEntry(
                    tool: .npm,
                    state: .ready,
                    executablePath: "/opt/homebrew/bin/npm",
                    scopePath: "/Users/demo/.npm",
                    summary: "npm 已返回当前缓存位置",
                    detail: "没有内容级只读预演，使用备份优先通道。",
                    supportsNativeCleanup: false,
                    cleanupRisk: "不调用 cache clean --force。"
                ),
                NativeDeveloperStorageEntry(
                    tool: .pip,
                    state: .ready,
                    executablePath: "/opt/homebrew/bin/python3",
                    summary: "pip 缓存账本已读取",
                    detail: "734 MB · 128 个文件；purge 没有 dry-run。",
                    supportsNativeCleanup: false,
                    cleanupRisk: "保持只读。"
                )
            ]
        )
        localModelStorageLedger = LocalModelStorageLedgerSnapshot(
            capturedAt: now,
            entries: [
                LocalModelStorageEntry(
                    id: "mlx:demo-qwen",
                    source: .mlxDirectory,
                    format: .safetensors,
                    displayName: "Qwen3-32B-Instruct-8bit",
                    displayLocation: "~/Models/MLX/Qwen3-32B-Instruct-8bit",
                    logicalBytes: 28_400_000_000,
                    exclusiveBytes: 28_400_000_000,
                    quantization: "8-bit",
                    modifiedAt: now.addingTimeInterval(-86_400 * 5),
                    lockReasons: [LocalModelStorageLockReason(kind: .runningRuntime, detail: "oMLX 正在使用（Qwen3-32B-Instruct-8bit）")],
                    canRemoveWithOllamaCLI: false
                ),
                LocalModelStorageEntry(
                    id: "ollama:qwen2.5-coder:7b",
                    source: .ollama,
                    format: .ollamaManifest,
                    displayName: "qwen2.5-coder:7b",
                    ollamaTag: "qwen2.5-coder:7b",
                    manifestDigest: String(repeating: "a", count: 64),
                    displayLocation: "~/.ollama/models/manifests/registry.ollama.ai/library/qwen2.5-coder/7b",
                    logicalBytes: 4_520_000_000,
                    exclusiveBytes: 4_520_000_000,
                    sharedBytes: 0,
                    sharedLayerCount: 0,
                    quantization: "Q4",
                    modifiedAt: now.addingTimeInterval(-86_400 * 18),
                    lockReasons: [],
                    canRemoveWithOllamaCLI: true
                )
            ],
            orphanBlobs: [],
            issues: [],
            ollamaGraphIsComplete: true,
            totalPhysicalBytes: DemoTelemetryTruth.memoryTotalBytes,
            cacheReview: .init(
                orphanedHubBlobs: [.init(displayLocation: "blobs/ab/42/…", allocatedBytes: 120_000_000)],
                retiredKVDirectories: [.init(displayLocation: "kv-cache/4b617d31", allocatedBytes: 80_000_000)],
                duplicateFamilies: [.init(key: "Speech", locations: ["~/Library/Application Support/Audio", "~/Models/Audio"])],
                protectedBytes: 28_400_000_000
            )
        )
    }

    func seedDemoData() {
        let now = Date()
        let demoHealthState = ProcessInfo.processInfo.environment["CLEANNEST_DEMO_HEALTH"]
        let demoShowsCriticalHealth = demoHealthState == "critical"
        let demoShowsWarningHealth = demoHealthState == "warning"
        let demoThermalMode = ProcessInfo.processInfo.environment["CLEANNEST_DEMO_THERMAL"]
        let demoFanless = demoThermalMode == "fanless"
        let demoProThermal = demoThermalMode == "pro"
        let home = Self.demoHome
        diskRoot = Self.startupDiskRoot
        fullDiskAccessProbeResult = .accessible
        fullDiskAccessProbeCompletedAt = Date()
        localAIEnabled = true
        systemSnapshot = SystemSnapshot(
            host: "MacBook Pro",
            healthScore: 92,
            cpuUsage: DemoTelemetryTruth.cpuPercent,
            logicalCPUCount: 12,
            memoryUsedBytes: DemoTelemetryTruth.memoryUsedBytes,
            memoryTotalBytes: DemoTelemetryTruth.memoryTotalBytes,
            memoryUsedPercent: DemoTelemetryTruth.memoryUsedPercent,
            memoryAvailableBytes: DemoTelemetryTruth.memoryTotalBytes - DemoTelemetryTruth.memoryUsedBytes,
            memoryCachedBytes: 8_100_000_000,
            memoryCompressedBytes: 2_300_000_000,
            memorySwapUsedBytes: 640_000_000,
            memorySwapTotalBytes: 4_000_000_000,
            memoryPressureLevel: .normal,
            processCount: 612,
            diskUsedPercent: 68,
            diskFreeBytes: DemoTelemetryTruth.diskFreeBytes,
            batteryLevel: 78,
            batteryStatus: "充电中",
            temperatureCelsius: DemoTelemetryTruth.cpuCelsius,
            temperatureSource: "CPU 温度",
            uptime: "3 天 12 小时"
        )
        batteryProbeResult = BatteryProbeResult(
            availability: .present,
            level: 78,
            status: "充电中",
            detail: "演示数据：内置电池正在以 12.4 W 充电。"
        )
        memoryProcesses = [
            MemoryProcessSnapshot(
                pid: 4_201,
                parentPID: 1,
                name: "oMLX",
                applicationName: "oMLX",
                executablePath: "/Applications/oMLX.app/Contents/MacOS/oMLX",
                physicalFootprintBytes: 7_420_000_000,
                residentBytes: 7_180_000_000,
                cpuPercent: 46.8,
                ownerUserID: UInt32(getuid()),
                startSeconds: 1_774_000_001,
                startMicroseconds: 120_000,
                purpose: "本机模型服务，为 CleanNest 和其他客户端提供推理。",
                terminationImpact: "退出后，正在进行的本机 AI 分析会中断，但不会删除模型文件。",
                protectionReason: nil
            ),
            MemoryProcessSnapshot(
                pid: 4_520,
                parentPID: 1,
                name: "Figma",
                applicationName: "Figma",
                executablePath: "/Applications/Figma.app/Contents/MacOS/Figma",
                physicalFootprintBytes: 1_360_000_000,
                residentBytes: 1_210_000_000,
                cpuPercent: 14.2,
                ownerUserID: UInt32(getuid()),
                startSeconds: 1_774_000_101,
                startMicroseconds: 80_000,
                purpose: "正在运行的 Figma 桌面应用。",
                terminationImpact: "退出后应用会关闭，未保存的本地编辑可能丢失。",
                protectionReason: nil
            ),
            MemoryProcessSnapshot(
                pid: 188,
                parentPID: 1,
                name: "WindowServer",
                applicationName: nil,
                executablePath: "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer",
                physicalFootprintBytes: 940_000_000,
                residentBytes: 880_000_000,
                cpuPercent: 8.4,
                ownerUserID: 0,
                startSeconds: 1_773_990_000,
                startMicroseconds: 0,
                purpose: "macOS 窗口与显示服务。",
                terminationImpact: "受系统保护，不提供结束操作。",
                protectionReason: "系统进程"
            )
        ]
        if let systemSnapshot {
            memoryAnalysis = MemoryAnalyzer.analyze(snapshot: systemSnapshot, processes: memoryProcesses)
        }
        // Single demo telemetry truth: the latest sample of every history equals `DemoTelemetryTruth`,
        // so menu bar, main window, desktop panels and the live monitor never disagree in one capture batch.
        metricHistory = (0..<60).map { offset in
            let rel = Double(offset - 59)
            return MetricSample(
                sampledAt: Date().addingTimeInterval(TimeInterval(offset - 59) * 60),
                healthScore: offset == 59 ? 92 : 88 + offset % 5,
                cpuUsage: DemoTelemetryTruth.cpuPercent + Foundation.sin(rel / 4.2) * 6.5 + Foundation.sin(rel / 1.7) * 1.6,
                memoryUsedPercent: DemoTelemetryTruth.memoryUsedPercent + Foundation.sin(rel / 9.0) * 1.8,
                memoryPressureLevel: .normal,
                memoryUsedBytes: DemoTelemetryTruth.memoryUsedBytes,
                memoryAvailableBytes: DemoTelemetryTruth.memoryTotalBytes - DemoTelemetryTruth.memoryUsedBytes,
                memoryCompressedBytes: 2_300_000_000,
                memorySwapUsedBytes: 640_000_000,
                diskUsedPercent: 68,
                diskFreeBytes: DemoTelemetryTruth.diskFreeBytes,
                batteryLevel: 78,
                temperatureCelsius: DemoTelemetryTruth.cpuCelsius + Foundation.sin(rel / 5.0) * 2.4,
                processCount: 612
            )
        }
        metricsSamplingIsActive = true
        metricsDiagnostic = "演示模式：每 60 秒本机采样；保留 30 天，不上传。"
        nativeMonitorIsActive = true
        nativeMonitorDiagnostic = "演示模式：合成菜单栏指标，不读取本机硬件。"
        nativeMonitorHistory = (0..<40).map { offset in
            // `rel` reaches exactly 0 on the newest sample so every waveform lands on the shared truth value.
            let rel = Double(offset - 39)
            let phase = rel / 5
            let organic = Foundation.sin(phase) + 0.35 * Foundation.sin(phase * 2.3 + 0.6) - 0.35 * Foundation.sin(0.6)
            return NativeMonitorSample(
                sampledAt: Date().addingTimeInterval(TimeInterval(offset - 39) * 2),
                cpuUsage: DemoTelemetryTruth.cpuPercent + organic * 8.5,
                memoryUsedPercent: DemoTelemetryTruth.memoryUsedPercent + Foundation.sin(phase * 0.7) * 2.2,
                memoryUsedBytes: DemoTelemetryTruth.memoryUsedBytes,
                memoryTotalBytes: DemoTelemetryTruth.memoryTotalBytes,
                memoryPressureLevel: .normal,
                diskUsedPercent: 68,
                diskFreeBytes: DemoTelemetryTruth.diskFreeBytes,
                networkDownloadBytesPerSecond: max(0, DemoTelemetryTruth.networkDownloadBytesPerSecond + Foundation.sin(phase * 1.6) * 1_200_000),
                networkUploadBytesPerSecond: max(0, DemoTelemetryTruth.networkUploadBytesPerSecond + Foundation.sin(phase * 1.2) * 120_000),
                networkInterfaceName: "en0",
                gpuUsage: DemoTelemetryTruth.gpuPercent + Foundation.sin(phase * 0.9) * 11,
                gpuRendererUsage: 18,
                gpuTilerUsage: 12,
                temperatureCelsius: demoShowsCriticalHealth
                    ? 97 + Foundation.sin(phase * 0.5)
                    : (demoShowsWarningHealth ? 87 + Foundation.sin(phase * 0.5) : (demoProThermal ? 73.8 + Foundation.sin(phase * 0.8) * 1.1 : DemoTelemetryTruth.cpuCelsius + Foundation.sin(phase * 0.8) * 1.4)),
                temperatureSource: "演示 CPU 核心",
                batteryTemperatureCelsius: demoProThermal ? 34.1 : 32.6,
                batteryTemperatureSource: "演示电池传感器",
                fanRPM: demoFanless ? nil : (demoShowsCriticalHealth
                    ? 5_800 + Foundation.sin(phase) * 80
                    : (demoShowsWarningHealth ? 4_900 + Foundation.sin(phase) * 80 : (demoProThermal ? 3_680 + Foundation.sin(phase * 0.8) * 70 + Foundation.sin(phase * 2.1) * 18 : DemoTelemetryTruth.fanRPM + Foundation.sin(phase * 0.8) * 46 + Foundation.sin(phase * 2.1) * 12))),
                fanCount: demoFanless ? 0 : 2,
                fanSpeedsRPM: demoFanless ? [] : (demoProThermal ? [3_680, 4_290] : [1_890, 1_820]),
                fanLoadPercent: demoFanless ? nil : (demoShowsCriticalHealth
                    ? 96 + Foundation.sin(phase)
                    : (demoShowsWarningHealth ? 88 + Foundation.sin(phase) : (demoProThermal ? 62 : 31))),
                fanLimits: demoFanless ? [] : [
                    ThermalFanHardwareLimit(index: 0, minRPM: 1_200, maxRPM: 5_200),
                    ThermalFanHardwareLimit(index: 1, minRPM: 1_500, maxRPM: 6_000)
                ],
                batteryLevel: 78,
                batteryStatus: "充电中",
                batteryIsCharging: true,
                thermalState: demoShowsCriticalHealth
                    ? .critical
                    : ((demoShowsWarningHealth || demoProThermal) ? .fair : .nominal),
                powerFlow: SystemPowerFlowSnapshot(
                    systemLoadWatts: demoProThermal ? 44.8 : 28.4,
                    systemLoadSource: "demo",
                    adapterInputWatts: demoProThermal ? 62.5 : 46,
                    adapterInputSource: "demo",
                    batteryNetWatts: demoProThermal ? 8.2 : 12.4,
                    batteryNetSource: "demo",
                    adapterConnected: true
                ),
                clusterFrequencies: CPUClusterFrequencySnapshot(
                    source: "demo",
                    clusters: [
                        CPUClusterFrequencyReading(
                            role: .efficiency,
                            name: "ECPU",
                            currentHertz: 1_280_000_000,
                            maximumHertz: 2_400_000_000,
                            activeStateCount: 8
                        ),
                        CPUClusterFrequencyReading(
                            role: .performance,
                            name: "PCPU",
                            currentHertz: 3_620_000_000,
                            maximumHertz: 4_050_000_000,
                            activeStateCount: 16
                        )
                    ]
                )
            )
        }
        nativeMonitorSample = nativeMonitorHistory.last
        var thermalBuffer = ThermalTimeSeriesBuffer()
        let thermalOrigin = now.addingTimeInterval(-12 * 60)
        // Deterministic, workload-shaped thermal trajectory (idle baseline -> inference burst -> stepped plateau -> cooldown -> secondary compile spike).
        let cpuProfile: [Double] = demoProThermal
            ? [55.2, 55.8, 57.1, 61.4, 66.8, 71.5, 75.2, 77.6, 78.9, 77.4, 78.3, 79.1, 76.8, 73.5, 71.2, 70.6, 72.9, 75.4, 76.1, 74.8, 73.9, 74.6, 75.2, 74.4, 73.8]
            : [48.6, 49.1, 49.8, 52.4, 56.2, 59.5, 61.8, 60.4, 58.9, 57.2, 54.6, 53.1, 52.4, 53.8, 57.6, 60.2, 61.1, 59.4, 56.8, 55.2, 54.5, 55.9, 57.1, 56.4, 55.8]
        let gpuProfile: [Double] = demoProThermal
            ? [46.5, 47.0, 48.2, 52.8, 57.6, 61.9, 64.8, 66.2, 65.4, 64.1, 65.7, 66.5, 63.9, 60.4, 58.8, 58.1, 60.5, 62.8, 63.4, 61.9, 60.7, 61.4, 62.1, 61.2, 60.6]
            : [40.2, 40.5, 41.1, 43.2, 45.8, 48.1, 49.4, 48.6, 47.2, 45.9, 44.3, 43.1, 42.6, 43.4, 46.1, 48.0, 48.7, 47.5, 45.6, 44.4, 43.9, 44.8, 45.7, 45.1, 44.6]
        let nvmeProfile: [Double] = demoProThermal
            ? [38.4, 38.6, 39.0, 39.8, 41.1, 42.3, 43.0, 43.4, 43.2, 42.8, 43.1, 43.5, 42.9, 42.1, 41.6, 41.4, 41.9, 42.4, 42.6, 42.2, 41.9, 42.0, 42.3, 42.1, 41.9]
            : [36.2, 36.3, 36.5, 37.0, 37.8, 38.6, 39.2, 39.0, 38.7, 38.2, 37.8, 37.5, 37.3, 37.6, 38.3, 38.9, 39.1, 38.8, 38.2, 37.9, 37.7, 37.9, 38.2, 38.0, 37.8]
        let batteryProfile: [Double] = demoProThermal
            ? [32.3, 32.4, 32.5, 32.7, 32.9, 33.2, 33.5, 33.7, 33.9, 34.0, 34.1, 34.2, 34.1, 34.0, 33.9, 33.9, 34.0, 34.1, 34.2, 34.1, 34.0, 34.0, 34.1, 34.1, 34.0]
            : [31.8, 31.8, 31.9, 32.0, 32.1, 32.3, 32.5, 32.6, 32.6, 32.5, 32.4, 32.3, 32.3, 32.4, 32.5, 32.7, 32.8, 32.7, 32.6, 32.5, 32.5, 32.5, 32.6, 32.6, 32.5]
        let fanProfile: [Double] = demoProThermal
            ? [1_680, 1_720, 1_840, 2_260, 2_820, 3_340, 3_680, 3_860, 3_920, 3_810, 3_880, 3_960, 3_780, 3_520, 3_380, 3_340, 3_560, 3_720, 3_790, 3_690, 3_620, 3_660, 3_710, 3_690, 3_680]
            : [1_520, 1_540, 1_580, 1_720, 1_960, 2_180, 2_310, 2_240, 2_120, 1_980, 1_810, 1_720, 1_680, 1_760, 2_010, 2_190, 2_250, 2_140, 1_960, 1_850, 1_810, 1_870, 1_940, 1_910, 1_890]

        func interpolate(_ profile: [Double], progress: Double) -> Double {
            guard profile.count > 1 else { return profile.first ?? 0 }
            let clamped = min(1, max(0, progress))
            let scaled = clamped * Double(profile.count - 1)
            let lower = Int(scaled.rounded(.down))
            let upper = min(profile.count - 1, lower + 1)
            let t = scaled - Double(lower)
            // Smoothstep easing for organic thermal inertia.
            let smooth = t * t * (3 - 2 * t)
            return profile[lower] + (profile[upper] - profile[lower]) * smooth
        }

        let totalSpan = max(1, now.timeIntervalSince(thermalOrigin))
        var thermalCursor = thermalOrigin
        var sampleIndex = 0
        while thermalCursor <= now {
            let progress = thermalCursor.timeIntervalSince(thermalOrigin) / totalSpan
            // Newest bucket carries zero jitter so the chart endpoint equals the shared demo truth.
            let microJitter = progress >= 0.999 ? 0 : Double(((sampleIndex * 17 + 5) % 7) - 3) * 0.08
            thermalBuffer.record(
                ThermalSeriesSample(
                    cpuCelsius: interpolate(cpuProfile, progress: progress) + microJitter * 1.4,
                    gpuCelsius: interpolate(gpuProfile, progress: progress) - microJitter * 1.1,
                    nvmeCelsius: interpolate(nvmeProfile, progress: progress) + microJitter * 0.4,
                    batteryCelsius: interpolate(batteryProfile, progress: progress),
                    fanRPM: demoFanless ? nil : interpolate(fanProfile, progress: progress) + microJitter * 35,
                    thermalState: demoShowsCriticalHealth
                        ? .critical
                        : ((demoShowsWarningHealth || demoProThermal) ? .fair : .nominal)
                ),
                at: thermalCursor
            )
            sampleIndex += 1
            thermalCursor = thermalCursor.addingTimeInterval(ThermalTimeSeriesBuffer.bucketSeconds)
        }
        demoThermalBuffer = thermalBuffer
        thermalSeriesWindow = .tenMinutes
        thermalSeriesSlice = thermalBuffer.slice(window: .tenMinutes, now: now)
        // Presentation only. Demo mode does not store a credential or register a helper.
        if demoThermalMode == "pro" {
            thermalLicenseTierKey = "创始专业版"
            thermalLicenseSuffix = "••••K4P2"
            thermalLicenseSeats = 3
            thermalHelperStatusKey = "已启用"
            thermalAutopilotEnabled = true
            thermalEscortActive = true
            thermalFansLinked = true
            thermalManualPercent = 62
            thermalLeaseDeadline = now.addingTimeInterval(12 * 60)
            thermalCurveChoiceRaw = ThermalCurveChoice.strong.rawValue
        }
        if demoFanless {
            thermalFanless = true
            thermalHelperStatusKey = "未注册"
        }
        systemAlertTimeline = SystemAlertTimeline()
        for sample in nativeMonitorHistory {
            systemAlertTimeline.record(
                sample: sample,
                thresholds: menuBarConfiguration.alertThresholds
            )
        }
        systemAlertEvents = systemAlertTimeline.events
        diskTotalBytes = 494_000_000_000
        diskFreeBytes = DemoTelemetryTruth.diskFreeBytes
        seedDemoAgentWorkspace(home: home)

        let demoDuplicateModifiedAt = Date().addingTimeInterval(-3_900_000)
        let demoRetainedModifiedAt = Date().addingTimeInterval(-4_200_000)
        let demoRetainedURL = home.appendingPathComponent("Movies/访谈原片.mov")
        let demoRetainedIdentity = CleanupFileIdentity(
            deviceID: 1,
            fileID: 8001,
            logicalBytes: 2_640_000_000,
            modifiedAt: demoRetainedModifiedAt
        )
        cleanupCandidates = [
            CleanupCandidate(name: "DerivedData", url: home.appendingPathComponent("Library/Developer/Xcode/DerivedData/Demo"), kind: .developer, allocatedBytes: 4_820_000_000, modifiedAt: Date().addingTimeInterval(-1_900_000), isRecommended: true, detail: "Xcode 会在需要时重新生成"),
            CleanupCandidate(name: "Homebrew 下载缓存", url: home.appendingPathComponent("Library/Caches/Homebrew/downloads"), kind: .packageManager, allocatedBytes: 2_360_000_000, modifiedAt: Date().addingTimeInterval(-1_200_000), isRecommended: true, detail: "安装包可重新下载"),
            CleanupCandidate(name: "DesignTool.dmg", url: home.appendingPathComponent("Downloads/DesignTool.dmg"), kind: .installer, allocatedBytes: 1_430_000_000, modifiedAt: Date().addingTimeInterval(-2_800_000), isRecommended: false, detail: "下载的安装介质 · 个人文件，默认不勾选"),
            CleanupCandidate(name: CleanupScanner.npmCacheDisplayName, url: home.appendingPathComponent(".npm/_cacache/content-v2"), kind: .packageManager, allocatedBytes: 890_000_000, modifiedAt: Date().addingTimeInterval(-3 * 86_400), isRecommended: false, detail: CleanupScanner.npmCacheDetail),
            CleanupCandidate(name: "旧诊断日志", url: home.appendingPathComponent("Library/Logs/DiagnosticReports"), kind: .logs, allocatedBytes: 124_000_000, modifiedAt: Date().addingTimeInterval(-7_800_000), isRecommended: false, detail: "排查问题时可能有用"),
            CleanupCandidate(name: "素材归档.zip", url: home.appendingPathComponent("Downloads/素材归档.zip"), kind: .archive, allocatedBytes: 760_000_000, modifiedAt: Date().addingTimeInterval(-1_600_000), isRecommended: false, detail: "普通 ZIP 资料归档；不能仅凭扩展名判断可删除"),
            CleanupCandidate(name: "ScreenShot_2026-08-24_191515.png", url: home.appendingPathComponent("Desktop/ScreenShot_2026-08-24_191515.png"), kind: .screenshot, allocatedBytes: 12_600_000, modifiedAt: Date().addingTimeInterval(-259_200), isRecommended: false, detail: "截图文件 · 个人文件，默认不勾选"),
            CleanupCandidate(name: "截屏2026-08-20 10.18.42.png", url: home.appendingPathComponent("Pictures/截屏2026-08-20 10.18.42.png"), kind: .screenshot, allocatedBytes: 8_400_000, modifiedAt: Date().addingTimeInterval(-604_800), isRecommended: false, detail: "截图文件 · 个人文件，默认不勾选"),
            CleanupCandidate(name: "访谈原片.mov", url: demoRetainedURL, kind: .video, allocatedBytes: 2_640_000_000, modifiedAt: demoRetainedModifiedAt, isRecommended: false, detail: "较大的视频文件 · 来自影片 · 仅供手动复核", fileIdentity: demoRetainedIdentity),
            CleanupCandidate(
                name: "访谈原片 副本.mov",
                url: home.appendingPathComponent("Downloads/访谈原片 副本.mov"),
                kind: .duplicate,
                allocatedBytes: 2_640_000_000,
                modifiedAt: demoDuplicateModifiedAt,
                isRecommended: false,
                detail: "与“访谈原片.mov”字节完全相同；执行前会重新核验 SHA-256",
                fileIdentity: CleanupFileIdentity(
                    deviceID: 1,
                    fileID: 8002,
                    logicalBytes: 2_640_000_000,
                    modifiedAt: demoDuplicateModifiedAt
                ),
                duplicateEvidence: DuplicateFileEvidence(
                    groupID: "demo-video-group",
                    contentSHA256: String(repeating: "a", count: 64),
                    retainedURL: demoRetainedURL,
                    retainedIdentity: demoRetainedIdentity,
                    groupFileCount: 2
                )
            ),
            CleanupCandidate(
                name: "active-swift-app · .build",
                url: home.appendingPathComponent("Developer/active-swift-app/.build"),
                kind: .projectArtifact,
                allocatedBytes: 1_920_000_000,
                modifiedAt: Date().addingTimeInterval(-20 * 86_400),
                isRecommended: false,
                detail: "Swift 构建产物（匹配 Package.swift） · 活跃分支近期有提交",
                projectArtifactEvidence: ProjectArtifactEvidence(
                    workspaceRoot: home.appendingPathComponent("Developer"),
                    projectRoot: home.appendingPathComponent("Developer/active-swift-app"),
                    projectName: "active-swift-app",
                    ecosystem: .swift,
                    manifestFilename: "Package.swift",
                    artifactDirectoryName: ".build",
                    newestSourceModifiedAt: Date().addingTimeInterval(-20 * 86_400),
                    inactiveDays: 20,
                    gitStatus: .clean,
                    isGitWorktree: false,
                    lastCommitAt: Date().addingTimeInterval(-3 * 86_400),
                    activityTier: .hot,
                    tierReasons: [.recentCommit]
                )
            ),
            CleanupCandidate(
                name: "legacy-rust-cli · target",
                url: home.appendingPathComponent("Developer/legacy-rust-cli/target"),
                kind: .projectArtifact,
                allocatedBytes: 2_840_000_000,
                modifiedAt: Date().addingTimeInterval(-52 * 86_400),
                isRecommended: false,
                detail: "Rust 构建产物（匹配 Cargo.toml） · 源码 52 天未变动",
                projectArtifactEvidence: ProjectArtifactEvidence(
                    workspaceRoot: home.appendingPathComponent("Developer"),
                    projectRoot: home.appendingPathComponent("Developer/legacy-rust-cli"),
                    projectName: "legacy-rust-cli",
                    ecosystem: .rust,
                    manifestFilename: "Cargo.toml",
                    artifactDirectoryName: "target",
                    newestSourceModifiedAt: Date().addingTimeInterval(-52 * 86_400),
                    inactiveDays: 52,
                    gitStatus: .clean,
                    isGitWorktree: false,
                    lastCommitAt: Date().addingTimeInterval(-58 * 86_400),
                    activityTier: .dormant,
                    tierReasons: [.commitOlderThanThreshold, .sourceOlderThanThreshold, .gitClean]
                )
            ),
            CleanupCandidate(
                name: "untracked-py-demo · .venv",
                url: home.appendingPathComponent("Developer/untracked-py-demo/.venv"),
                kind: .projectArtifact,
                allocatedBytes: 640_000_000,
                modifiedAt: Date().addingTimeInterval(-41 * 86_400),
                isRecommended: false,
                detail: "Python 虚拟环境（匹配 pyproject.toml） · 未检测到 Git 仓库",
                projectArtifactEvidence: ProjectArtifactEvidence(
                    workspaceRoot: home.appendingPathComponent("Developer"),
                    projectRoot: home.appendingPathComponent("Developer/untracked-py-demo"),
                    projectName: "untracked-py-demo",
                    ecosystem: .python,
                    manifestFilename: "pyproject.toml",
                    artifactDirectoryName: ".venv",
                    newestSourceModifiedAt: Date().addingTimeInterval(-41 * 86_400),
                    inactiveDays: 41,
                    gitStatus: .notGitRepository,
                    isGitWorktree: false,
                    lastCommitAt: nil,
                    activityTier: .unknown,
                    tierReasons: [.notGitRepository]
                )
            ),
            CleanupCandidate(
                name: "sample-web-archive · node_modules",
                url: home.appendingPathComponent("Developer/sample-web-archive/node_modules"),
                kind: .projectArtifact,
                allocatedBytes: 1_360_000_000,
                modifiedAt: Date().addingTimeInterval(-47 * 86_400),
                isRecommended: false,
                detail: "Node.js 构建产物（匹配 package.json） · 源码 47 天未变动",
                projectArtifactEvidence: ProjectArtifactEvidence(
                    workspaceRoot: home.appendingPathComponent("Developer"),
                    projectRoot: home.appendingPathComponent("Developer/sample-web-archive"),
                    projectName: "sample-web-archive",
                    ecosystem: .node,
                    manifestFilename: "package.json",
                    artifactDirectoryName: "node_modules",
                    newestSourceModifiedAt: Date().addingTimeInterval(-47 * 86_400),
                    inactiveDays: 47,
                    gitStatus: .clean,
                    isGitWorktree: false,
                    lastCommitAt: Date().addingTimeInterval(-49 * 86_400),
                    activityTier: .dormant,
                    tierReasons: [.commitOlderThanThreshold, .sourceOlderThanThreshold, .gitClean]
                )
            )
        ]
        cleanupProtectedHotArtifacts = [
            ProjectArtifactHotNotice(
                id: "demo-hot-swift-app",
                projectName: "active-swift-app",
                artifactDirectoryName: ".build",
                allocatedBytes: 1_920_000_000,
                reasons: [.recentCommit, .recentSourceChange],
                lastCommitAt: Date().addingTimeInterval(-3 * 86_400)
            ),
            ProjectArtifactHotNotice(
                id: "demo-hot-web-kit",
                projectName: "sample-frontend",
                artifactDirectoryName: ".next",
                allocatedBytes: 1_140_000_000,
                reasons: [.gitDirty],
                lastCommitAt: Date().addingTimeInterval(-1 * 86_400)
            )
        ]
        cleanupScanInsights = CleanupScanInsights(
            examinedFileCount: 1_284,
            installerCount: 1,
            archiveCount: 1,
            imageCount: 2,
            videoCount: 1,
            duplicateGroupCount: 1,
            duplicateFileCount: 1,
            duplicateBytes: 2_640_000_000,
            skippedCloudItemCount: 2,
            skippedSymbolicLinkCount: 3,
            skippedPackageCount: 7,
            skippedDepthLimitCount: 4
        )
        cleanupScanIncludedMediaAndDuplicates = true
        selectedCleanupIDs = Set(cleanupCandidates.filter(\.isRecommended).map(\.id))
        cleanupHasScanned = true
        let demoScanCompletedAt = Date().addingTimeInterval(-45)
        cleanupScanCompletedAt = demoScanCompletedAt
        cleanupScanSession = CleanupScanSession(
            requestID: "demo-cleanup-session",
            startedAt: demoScanCompletedAt.addingTimeInterval(-2.4),
            completedAt: demoScanCompletedAt,
            elapsedSeconds: 2.4,
            roots: [
                CleanupScanRootEvidence(name: "桌面", pathHint: "~/Desktop", status: .checked),
                CleanupScanRootEvidence(name: "下载", pathHint: "~/Downloads", status: .checked),
                CleanupScanRootEvidence(name: "图片", pathHint: "~/Pictures", status: .checked),
                CleanupScanRootEvidence(name: "影片", pathHint: "~/Movies", status: .checked),
                CleanupScanRootEvidence(name: "音乐", pathHint: "~/Music", status: .checked),
                CleanupScanRootEvidence(name: "文稿", pathHint: "~/Documents", status: .checked),
                CleanupScanRootEvidence(name: "Xcode DerivedData", pathHint: "~/Library/Developer/Xcode/DerivedData", status: .checked),
                CleanupScanRootEvidence(name: "Homebrew 缓存", pathHint: "~/Library/Caches/Homebrew", status: .checked)
            ],
            insights: cleanupScanInsights,
            candidates: cleanupCandidates
        )
        let demoModelID = "Qwen2.5-Coder-14B-MLX"
        let demoModelPath = "/Users/demo/Models/MLX/Qwen2.5-Coder-14B-MLX"
        localAIEndpoint = "http://127.0.0.1:8080/v1"
        localAIModelPath = demoModelPath
        localAIExecutablePath = home.appendingPathComponent(".mlx-env/bin/mlx_lm.server").path
        localAIAvailableModels = [
            LocalModelDescriptor(
                path: demoModelPath,
                canonicalPath: demoModelPath,
                displayName: demoModelID,
                architecture: "Qwen2ForCausalLM",
                modelType: "qwen2",
                quantization: "4-bit",
                weightBytes: 14_600_000_000,
                serviceAliases: [demoModelID]
            )
        ]
        localAIModelCatalogDiagnostic = "演示模式：1 个合成模型，不读取本机模型目录。"
        localAIServiceModelID = demoModelID
        localAIAvailableServiceModelIDs = [demoModelID]
        localAIDefaultServiceModelID = demoModelID
        localAIServiceState = .ready(modelID: demoModelID)
        localAIProbeLatencyMilliseconds = 18
        localAIBenchmarkResult = LocalAIBenchmarkResult(
            modelID: demoModelID,
            firstTokenMilliseconds: 412,
            totalMilliseconds: 680,
            outputTokens: 2,
            outputCharacters: 2
        )
        localAIBenchmarkPhase = .completed
        localAIDiagnostic = "演示模式：本机模型已连接"
        let demoSupervisor = LocalModelSupervisorSnapshot(
            label: "com.cleannest.demo.omlx",
            domain: "gui/\(getuid())",
            kind: .userLaunchAgent,
            sourcePath: "/Users/demo/Library/LaunchAgents/com.cleannest.demo.omlx.plist",
            sourceDeviceID: 1,
            sourceFileID: 9_001,
            programName: "omlx",
            keepAlive: true,
            runAtLoad: true,
            isLoaded: true,
            isDisabled: false,
            processID: 4_242,
            isOwnedByCurrentUser: true,
            platform: .omlx
        )
        let demoRuntime = LocalModelRuntimeInstance(
            id: "omlx:4242:8080",
            platform: .omlx,
            phase: .runningHealthy,
            modelIDs: [demoModelID, "Qwen2.5-3B-Instruct-MLX"],
            defaultModelID: demoModelID,
            process: LocalModelProcessSnapshot(
                pid: 4_242,
                commandName: "omlx-demo-server",
                executablePath: "/opt/homebrew/bin/omlx",
                residentMemoryBytes: 15_400_000_000,
                startedAt: now.addingTimeInterval(-4_200),
                ownerUserID: UInt32(getuid())
            ),
            supervisor: demoSupervisor,
            listeners: [LocalModelListener(host: "127.0.0.1", port: 8_080)],
            exposure: .localOnly,
            localNetworkAddresses: [],
            evidence: [.process, .supervisor, .listener, .platformAPI, .userConfiguration],
            diagnostic: "模型 API 已确认，并发现会自动拉起的用户守护。",
            engineMemoryBytes: 14_600_000_000,
            clients: [
                LocalModelClientConnection(
                    processID: 5_080,
                    commandName: "Local Agent",
                    endpoint: LocalModelListener(host: "127.0.0.1", port: 53_456)
                )
            ],
            issues: [
                LocalModelRuntimeIssue(
                    kind: .automaticRestart,
                    title: "关闭 PID 后可能自动重启",
                    detail: "演示 LaunchAgent 使用 KeepAlive 和登录时启动。",
                    isWarning: true
                ),
                LocalModelRuntimeIssue(
                    kind: .activeClients,
                    title: "有客户端正在连接",
                    detail: "当前观察到本机 Agent 的已建立 TCP 连接；关闭服务会中断请求。",
                    isWarning: true
                )
            ]
        )
        localModelRuntimeSnapshot = LocalModelRuntimeSnapshot(
            capturedAt: now,
            instances: [demoRuntime],
            diagnostic: "演示模式：已确认 1 个本地模型服务。"
        )
        // Seed the two synthetic model IDs before the first HUD subscription.
        // The queued refresh then sees an equal cache and emits no change.
        cachedActiveLocalModelDescriptors = ActiveLocalModelMatcher.descriptors(from: localModelRuntimeSnapshot)
        localModelDiscoveryPhase = .runningHealthy
        localModelRuntimeDiagnostic = localModelRuntimeSnapshot.diagnostic
        localModelRuntimeTransitions = [
            LocalModelRuntimeTransition(
                date: now.addingTimeInterval(-75),
                kind: .processReplaced,
                runtimeID: demoRuntime.id,
                title: "模型服务出现新进程",
                detail: "oMLX 由演示 LaunchAgent 重新拉起；当前 PID 4242。"
            )
        ]
        cleanupAIAnalysis = CleanupAIAnalysis(
            modelID: demoModelID,
            summary: "主要空间来自可重新生成的开发与包管理器缓存；安装包和诊断日志仍建议逐项确认。",
            advice: [
                CleanupAIAdvice(candidateID: cleanupCandidates[0].id, verdict: .reclaimable, risk: .low, priority: 1, reason: "超过三周未修改，Xcode 会在下次构建时按需重建。"),
                CleanupAIAdvice(candidateID: cleanupCandidates[1].id, verdict: .reclaimable, risk: .low, priority: 1, reason: "属于可重新下载的安装缓存，体积较大。"),
                CleanupAIAdvice(candidateID: cleanupCandidates[2].id, verdict: .review, risk: .medium, priority: 2, reason: "删除前应确认不再需要离线重装这个版本。"),
                CleanupAIAdvice(candidateID: cleanupCandidates[3].id, verdict: .review, risk: .medium, priority: 2, reason: "可重新生成，但下一次安装依赖会增加下载时间。"),
                CleanupAIAdvice(candidateID: cleanupCandidates[4].id, verdict: .keep, risk: .high, priority: 3, reason: "近期若在排查崩溃问题，这些诊断日志可能仍有价值。")
            ],
            cautions: ["AI 只分析元数据；最终处理仍以你的勾选和安全规则为准。"],
            requestedCount: cleanupCandidates.count
        )
        cleanupAIPhase = .completed
        evolutionMemory.proposeCleanupPreference(
            for: cleanupCandidates[0],
            preference: .preferCleanup,
            reason: "你明确提出以后优先复核这个项目。"
        )
        if let proposal = evolutionMemory.ruleProposal(for: cleanupCandidates[0]) {
            evolutionMemory.enableRuleProposal(id: proposal.id)
        }
        evolutionMemory.proposeCleanupPreference(
            for: cleanupCandidates[4],
            preference: .preferKeep,
            reason: "你明确提出以后优先保留这个项目。"
        )
        evolutionMemory.recordModelFeedback(
            modelID: demoModelID,
            displayName: demoModelID,
            helpful: true,
            scope: "磁盘解读"
        )

        applications = [
            InstalledApplication(name: "Arc", bundleIdentifier: "company.thebrowser.Browser", version: "1.102", url: URL(fileURLWithPath: "/Applications/Arc.app"), allocatedBytes: 690_000_000, modifiedAt: Date().addingTimeInterval(-86_400)),
            InstalledApplication(name: "Figma", bundleIdentifier: "com.figma.Desktop", version: "126.4", url: URL(fileURLWithPath: "/Applications/Figma.app"), allocatedBytes: 440_000_000, modifiedAt: Date().addingTimeInterval(-172_800)),
            InstalledApplication(name: "Visual Studio Code", bundleIdentifier: "com.microsoft.VSCode", version: "1.109", url: URL(fileURLWithPath: "/Applications/Visual Studio Code.app"), allocatedBytes: 620_000_000, modifiedAt: Date().addingTimeInterval(-43_200)),
            InstalledApplication(name: "Xcode", bundleIdentifier: "com.apple.dt.Xcode", version: "26.4", url: URL(fileURLWithPath: "/Applications/Xcode.app"), allocatedBytes: 11_800_000_000, modifiedAt: Date().addingTimeInterval(-604_800))
        ]
        selectedApplication = applications[1]
        selectedApplicationLeftovers = [
            CleanupCandidate(name: "com.figma.Desktop", url: home.appendingPathComponent("Library/Caches/com.figma.Desktop"), kind: .leftover, allocatedBytes: 310_000_000, modifiedAt: Date().addingTimeInterval(-172_800), isRecommended: true, detail: "按 Bundle ID 精确匹配"),
            CleanupCandidate(name: "com.figma.Desktop.plist", url: home.appendingPathComponent("Library/Preferences/com.figma.Desktop.plist"), kind: .leftover, allocatedBytes: 42_000, modifiedAt: Date().addingTimeInterval(-172_800), isRecommended: true, detail: "偏好设置")
        ]
        let demoDependencyIdentity = ApplicationDependencyIdentity(
            deviceID: 1,
            fileID: 8_201,
            ownerUserID: 501,
            itemType: .directory,
            modifiedAt: now.addingTimeInterval(-172_800)
        )
        let demoApplicationURL = applications[1].url
        let demoDependencyNodes = [
            ApplicationDependencyNode(
                name: "Figma",
                url: demoApplicationURL,
                kind: .applicationBundle,
                ownership: .applicationOwned,
                action: .applicationBundle,
                allocatedBytes: 440_000_000,
                evidence: ["Bundle ID：com.figma.Desktop", "稳定路径：/Applications/Figma.app"],
                identity: nil
            ),
            ApplicationDependencyNode(
                name: "com.figma.Desktop",
                url: home.appendingPathComponent("Library/Caches/com.figma.Desktop"),
                kind: .relatedFile,
                ownership: .applicationOwned,
                action: .removeAfterApplication,
                allocatedBytes: 310_000_000,
                evidence: ["Bundle ID 精确匹配：com.figma.Desktop", "App 本体进入废纸篓后才处理"],
                identity: demoDependencyIdentity
            ),
            ApplicationDependencyNode(
                name: "com.figma.Desktop.plist",
                url: home.appendingPathComponent("Library/Preferences/com.figma.Desktop.plist"),
                kind: .relatedFile,
                ownership: .applicationOwned,
                action: .removeAfterApplication,
                allocatedBytes: 42_000,
                evidence: ["Bundle ID 精确匹配：com.figma.Desktop"],
                identity: ApplicationDependencyIdentity(
                    deviceID: 1,
                    fileID: 8_202,
                    ownerUserID: 501,
                    itemType: .regularFile,
                    modifiedAt: now.addingTimeInterval(-172_800)
                )
            ),
            ApplicationDependencyNode(
                name: "FigmaAgent.app",
                url: demoApplicationURL.appendingPathComponent("Contents/Library/LoginItems/FigmaAgent.app"),
                kind: .loginItem,
                ownership: .applicationOwned,
                action: .includedInApplication,
                allocatedBytes: 12_000_000,
                evidence: ["位于 App 包内；随 App 本体一起进入废纸篓"],
                identity: nil
            ),
            ApplicationDependencyNode(
                name: "com.figma.Desktop.agent.plist",
                url: home.appendingPathComponent("Library/LaunchAgents/com.figma.Desktop.agent.plist"),
                kind: .userDaemon,
                ownership: .applicationOwned,
                action: .readOnly,
                allocatedBytes: 4_096,
                evidence: ["launchd 标签与 Bundle ID 匹配", "KeepAlive 会在退出后尝试重启；配置保持只读"],
                identity: nil
            ),
            ApplicationDependencyNode(
                name: "group.com.figma.shared",
                url: home.appendingPathComponent("Library/Group Containers/group.com.figma.shared"),
                kind: .sharedContainer,
                ownership: .sharedGroup,
                action: .readOnly,
                allocatedBytes: 84_000_000,
                evidence: ["代码签名声明共享组：group.com.figma.shared", "可能被同一开发者的其他 App 使用"],
                identity: nil
            ),
            ApplicationDependencyNode(
                name: "com.figma.Desktop",
                url: home.appendingPathComponent("Library/Containers/com.figma.Desktop"),
                kind: .managedContainer,
                ownership: .systemManaged,
                action: .readOnly,
                allocatedBytes: 46_000_000,
                evidence: ["Bundle ID 精确匹配", "容器生命周期由 macOS 管理，CleanNest 只读"],
                identity: nil
            )
        ]
        selectedApplicationDependencyGraph = ApplicationDependencyGraph(
            applicationID: applications[1].id,
            capturedAt: now,
            codeSignature: ApplicationCodeSignatureEvidence(
                status: .valid,
                signingIdentifier: "com.figma.Desktop",
                teamIdentifier: "T8RA8NE3B7",
                applicationGroups: ["group.com.figma.shared"],
                diagnostic: "演示数据：macOS 代码签名校验通过。"
            ),
            registration: ApplicationRegistrationEvidence(
                bundleIdentifier: "com.figma.Desktop",
                registeredURLs: [demoApplicationURL],
                scannedPathIsRegistered: true,
                diagnostic: "演示数据：Launch Services 已登记当前扫描路径。"
            ),
            nodes: demoDependencyNodes,
            diagnostic: "演示数据：确认 2 个可单独处理项目；其余依赖保持随本体或只读。"
        )
        selectedApplicationDependencyIDs = Set(
            selectedApplicationDependencyGraph?.separatelyRemovableNodes.map(\.id) ?? []
        )
        applicationsHaveScanned = true

        let completeTraversal = FileTreeTraversalEvidence(
            rootWasReadable: true,
            visitedEntryCount: 180_000,
            regularFileCount: 154_000,
            unreadableEntryCount: 0,
            crossVolumeEntryCount: 0,
            symbolicLinkCount: 120,
            reachedEntryLimit: false,
            entryLimit: 500_000
        )
        let limitedTraversal = FileTreeTraversalEvidence(
            rootWasReadable: true,
            visitedEntryCount: 500_000,
            regularFileCount: 436_000,
            unreadableEntryCount: 7,
            crossVolumeEntryCount: 0,
            symbolicLinkCount: 310,
            reachedEntryLimit: true,
            entryLimit: 500_000
        )
        diskReport = DiskReport(
            root: Self.startupDiskRoot,
            entries: [
                DiskEntry(name: "Users", url: URL(fileURLWithPath: "/Users"), bytes: 247_800_000_000, isDirectory: true, modifiedAt: now.addingTimeInterval(-86_400 * 3), traversal: limitedTraversal),
                DiskEntry(name: "Applications", url: URL(fileURLWithPath: "/Applications"), bytes: 44_000_000_000, isDirectory: true, modifiedAt: now.addingTimeInterval(-86_400 * 45), traversal: completeTraversal),
                DiskEntry(name: "System", url: URL(fileURLWithPath: "/System"), bytes: 19_600_000_000, isDirectory: true, modifiedAt: now.addingTimeInterval(-86_400 * 140), traversal: completeTraversal),
                DiskEntry(name: "Library", url: URL(fileURLWithPath: "/Library"), bytes: 3_040_000_000, isDirectory: true, modifiedAt: now.addingTimeInterval(-86_400 * 410), traversal: completeTraversal)
            ],
            largeFiles: [
                DiskEntry(name: "Docker.raw", url: home.appendingPathComponent("Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"), bytes: 31_600_000_000, isDirectory: false, modifiedAt: now.addingTimeInterval(-86_400 * 12)),
                DiskEntry(name: "Qwen3.8-27B-Q8.safetensors", url: home.appendingPathComponent("Models/MLX/Qwen3-32B-Instruct-8bit/model.safetensors"), bytes: 14_200_000_000, isDirectory: false, modifiedAt: now.addingTimeInterval(-86_400 * 48)),
                DiskEntry(name: "Xcode_16_Beta.xip", url: home.appendingPathComponent("Downloads/Xcode_16_Beta.xip"), bytes: 8_420_000_000, isDirectory: false, modifiedAt: now.addingTimeInterval(-86_400 * 145)),
                DiskEntry(name: "Archive_2024_Media.zip", url: home.appendingPathComponent("Documents/Archive_2024_Media.zip"), bytes: 3_150_000_000, isDirectory: false, modifiedAt: now.addingTimeInterval(-86_400 * 420))
            ],
            totalBytes: 314_440_000_000,
            totalFiles: 898_000
        )
        diskHasScanned = true
        diskScanCacheHitCount = 3
        diskScanScannedCount = 2
        diskScanElapsedSeconds = 0.42
        diskScanCompletedAt = Date()
        diskVolumeSnapshot = DiskVolumeSnapshot(
            selectedRoot: Self.startupDiskRoot,
            volumeRoot: Self.startupDiskRoot,
            volumeName: "Macintosh HD",
            totalBytes: 994_662_584_320,
            availableBytes: 126_067_089_408,
            availableForImportantUsageBytes: 153_501_903_568,
            selectedRootIsVolumeRoot: true
        )
        diskScanCoverage = DiskScanCoverage.summarize(
            entries: diskReport?.entries ?? [],
            rootEnumerationErrorCount: 0,
            hiddenTopLevelEntryCount: 5,
            unboundedTraversal: false
        )
        if let diskReport {
            diskEvidenceReport = DiskEvidenceReport(
                rootHint: "/",
                entries: diskReport.entries.map { entry in
                    let policy = DiskAISafetyPolicy.policy(for: entry.url, homeDirectory: home)
                    let purpose: String
                    let provenance: String
                    let regeneration: String
                    switch entry.name {
                    case "Downloads":
                        purpose = "浏览器、聊天工具和其他 App 下载到本机的文件。"
                        provenance = "来自用户主动下载或应用导出的内容。"
                        regeneration = "其中可能有可重新下载的安装包，也可能有唯一文件，必须逐项确认。"
                    case "Documents":
                        purpose = "用户创建或保存的文档与项目文件。"
                        provenance = "主要来自用户编辑、保存或同步。"
                        regeneration = "通常不可自动重建，默认保留。"
                    case "Movies", "Pictures":
                        purpose = "用户的视频、照片、截图或创作素材。"
                        provenance = "来自拍摄、导入、下载或创作。"
                        regeneration = "通常不可自动重建，默认保留。"
                    default:
                        purpose = "应用设置、数据库、模型、缓存与系统支持数据的混合目录。"
                        provenance = "由 macOS 和已安装应用共同产生。"
                        regeneration = "不能整体清理；应继续下钻并按所属应用管理。"
                    }
                    return DiskEvidenceEntry(
                        id: DiskEvidenceIndexer.fingerprint(for: entry.url),
                        name: entry.name,
                        relativeHint: "/\(entry.name)",
                        allocatedBytes: entry.bytes,
                        isDirectory: entry.isDirectory,
                        observedFileCount: 0,
                        observedBytes: 0,
                        scanWasLimited: false,
                        latestModificationDate: nil,
                        ageDistribution: DiskEvidenceAgeDistribution(),
                        typeDistribution: [],
                        category: policy.category,
                        cleanupBoundary: policy.boundary,
                        minimumRisk: policy.minimumRisk,
                        purpose: purpose,
                        likelyOwner: nil,
                        provenance: provenance,
                        regeneration: regeneration,
                        growthBytes: nil
                    )
                }
            )
        }
        if let entries = diskReport?.entries {
            diskAIAnalysis = DiskAIAnalysis(
                modelID: demoModelID,
                summary: "基于目录名称、层级和体积推断，主要空间来自个人文件与应用数据；这些顶层目录都不适合直接整体清理，应继续进入查看。",
                advice: [
                    DiskAIAdvice(entryID: entries[0].id, category: .userContent, confidence: .high, verdict: .keep, risk: .high, priority: 1, suggestion: .inspectFurther, explanation: "Users 包含多个用户主目录；应继续进入，不要把总量当成可清理空间。"),
                    DiskAIAdvice(entryID: entries[1].id, category: .appSupportData, confidence: .high, verdict: .review, risk: .medium, priority: 2, suggestion: .inspectFurther, explanation: "Applications 主要是 App 本体；应通过应用卸载页管理，不应从磁盘浏览整体处理。"),
                    DiskAIAdvice(entryID: entries[2].id, category: .systemData, confidence: .high, verdict: .keep, risk: .high, priority: 3, suggestion: .keep, explanation: "System 由 macOS 管理，保持只读。"),
                    DiskAIAdvice(entryID: entries[3].id, category: .systemData, confidence: .medium, verdict: .keep, risk: .high, priority: 3, suggestion: .inspectFurther, explanation: "Library 混合系统与全局应用数据，应继续下钻确认来源。")
                ],
                cautions: ["演示结果只依据元数据，不代表读取过文件内容，也不会产生任何清理动作。"],
                requestedCount: entries.count,
                coveredBytes: entries.reduce(0) { $0 + $1.bytes },
                deepSampledCount: 0
            )
            diskAIPhase = .completed
        }
        activities = [
            ActivityEntry(
                date: Date().addingTimeInterval(-7_200),
                title: "清理空间",
                detail: "14 项已移到废纸篓，可在清空前恢复。",
                outcome: .success,
                affectedItems: 14,
                bytes: 3_820_000_000,
                category: .cleanup,
                cleanupResult: CleanupActivityResult(
                    candidateBytes: 4_120_000_000,
                    trashedBytes: 3_820_000_000,
                    apfsFreeBytesDelta: 1_200_000
                ),
                executionID: "demo-cleanup-exec-01"
            ),
            ActivityEntry(date: Date().addingTimeInterval(-86_400), title: "卸载 Sample App", detail: "App 与精确匹配的相关文件已移到废纸篓。", outcome: .success, affectedItems: 3, bytes: 430_000_000, category: .applicationUninstall),
            ActivityEntry(date: Date().addingTimeInterval(-172_800), title: "重建快速预览缓存", detail: "系统维护任务已完成。", outcome: .success, affectedItems: 1)
        ]
        let demoLedgerCandidate = CleanupCandidate(
            name: "DerivedData (Legacy)",
            url: home.appendingPathComponent("Library/Developer/Xcode/DerivedData/Legacy"),
            kind: .developer,
            allocatedBytes: 3_820_000_000,
            modifiedAt: now.addingTimeInterval(-2_400_000),
            isRecommended: true,
            detail: "Xcode 会在需要时重新生成"
        )
        let demoLedgerRecord = CleanupExecutionRecord(
            id: "demo-cleanup-exec-01",
            candidates: [demoLedgerCandidate],
            freeBytesBefore: 148_000_000_000,
            now: now.addingTimeInterval(-7_200)
        ).applying(
            outcomes: [
                TrashOutcome(
                    source: demoLedgerCandidate.url,
                    trashedURL: nil,
                    errorDescription: nil,
                    technicalDescription: nil
                )
            ],
            trashDirectory: home.appendingPathComponent(".Trash", isDirectory: true),
            freeBytesAfter: 148_001_200_000,
            now: now.addingTimeInterval(-7_195)
        )
        cleanupExecutionLedger = CleanupExecutionLedgerSnapshot(records: [demoLedgerRecord])
        maintenanceEvidence = Dictionary(
            uniqueKeysWithValues: MaintenanceAction.allCases.map { action in
                let evidence = action == .quickLook
                    ? MaintenanceDiagnosticPolicy.assess(
                        action: action,
                        readOnlyProbeSucceeded: true,
                        checkedAt: now.addingTimeInterval(-240)
                    )
                    : MaintenanceDiagnosticPolicy.assess(
                        action: action,
                        processIDs: [4101],
                        readOnlyProbeSucceeded: true,
                        checkedAt: now.addingTimeInterval(-240)
                    )
                return (action, evidence)
            }
        )
        if let before = maintenanceEvidence[.finder] {
            let after = MaintenanceDiagnosticPolicy.assess(
                action: .finder,
                processIDs: [4202],
                readOnlyProbeSucceeded: true,
                checkedAt: now.addingTimeInterval(-180)
            )
            maintenanceHistory = [
                MaintenanceDiagnosticPolicy.verify(
                    action: .finder,
                    startedAt: now.addingTimeInterval(-183),
                    before: before,
                    after: after,
                    commandSucceeded: true,
                    finishedAt: now.addingTimeInterval(-180)
                )
            ]
        }
        seedDemoRuntimeControlPlane(home: home, now: now)
    }

    private func seedDemoRuntimeControlPlane(home: URL, now: Date) {
        let uid = UInt32(getuid())
        let demoHost = AgentProcessNode(
            pid: 2410,
            parentPID: 1,
            ownerUserID: uid,
            startSeconds: UInt64(now.addingTimeInterval(-14_400).timeIntervalSince1970),
            name: "Claude",
            displayName: "Claude Desktop",
            executablePath: "/Applications/Claude.app/Contents/MacOS/Claude",
            role: .agentHost,
            disposition: .activeAttached,
            matchedSignature: "host:claude",
            redactedCommandSummary: "Claude",
            physicalFootprintBytes: 840_000_000,
            cpuPercent: 1.4,
            ageSeconds: 14_400,
            anchorHostPID: 2410,
            anchorHostName: "Claude Desktop",
            reason: "桌面 Agent 宿主正在运行。",
            terminationImpact: "宿主应用进程受保护，禁止通过孤儿回收器结束。"
        )
        let demoActiveMCP = AgentProcessNode(
            pid: 2688,
            parentPID: 2410,
            ownerUserID: uid,
            startSeconds: UInt64(now.addingTimeInterval(-14_350).timeIntervalSince1970),
            name: "node",
            displayName: "@modelcontextprotocol/server-filesystem",
            executablePath: "/opt/homebrew/bin/node",
            role: .mcpServer,
            disposition: .activeAttached,
            matchedSignature: "mcp:@modelcontextprotocol",
            packageHint: "@modelcontextprotocol/server-filesystem",
            redactedCommandSummary: "node @modelcontextprotocol/server-filesystem ~/Projects",
            physicalFootprintBytes: 148_000_000,
            cpuPercent: 0.2,
            ageSeconds: 14_350,
            hasActiveParentPipe: true,
            anchorHostPID: 2410,
            anchorHostName: "Claude Desktop",
            ancestorChain: [
                AgentProcessAncestor(pid: 2410, name: "Claude Desktop", isKnownHost: true)
            ],
            reason: "已挂载到活跃宿主 Claude Desktop (PID 2410)。",
            terminationImpact: "结束会中断宿主当前 MCP 工具调用，保持锁定。"
        )
        let demoManagedDaemon = AgentProcessNode(
            pid: 1120,
            parentPID: 1,
            ownerUserID: uid,
            startSeconds: UInt64(now.addingTimeInterval(-86_400).timeIntervalSince1970),
            name: "omlx",
            displayName: "oMLX Server",
            executablePath: "/opt/homebrew/bin/omlx",
            role: .agentWorker,
            disposition: .managedService,
            matchedSignature: "daemon:omlx",
            redactedCommandSummary: "omlx serve --port 8080",
            physicalFootprintBytes: 6_400_000_000,
            cpuPercent: 0.4,
            ageSeconds: 86_400,
            launchAgentLabel: "com.jundot.omlx.server",
            reason: "由用户 LaunchAgent com.jundot.omlx.server 托管。",
            terminationImpact: "请前往本地模型中心或守护服务管理，不通过孤儿回收器结束。"
        )
        let demoOrphanMCP = AgentProcessNode(
            pid: 9412,
            parentPID: 1,
            ownerUserID: uid,
            startSeconds: UInt64(now.addingTimeInterval(-5_400).timeIntervalSince1970),
            name: "node",
            displayName: "@playwright/mcp",
            executablePath: "/opt/homebrew/bin/node",
            role: .mcpServer,
            disposition: .orphanedCandidate,
            matchedSignature: "mcp:playwright-mcp",
            packageHint: "@playwright/mcp",
            redactedCommandSummary: "npx @playwright/mcp --headless",
            physicalFootprintBytes: 412_000_000,
            cpuPercent: 0.0,
            ageSeconds: 5_400,
            reason: "原父进程已退出（ppid=1），无控制终端与活跃父管道，已孤立运行超过 15 分钟。",
            terminationImpact: "发送 SIGTERM 回收残留无头浏览器 MCP 服务，不影响当前活跃宿主。"
        )
        agentProcessTopology = AgentProcessTopologySnapshot(
            capturedAt: now,
            nodes: [demoOrphanMCP, demoHost, demoActiveMCP, demoManagedDaemon],
            hostGroups: [
                AgentProcessTopologyGroup(
                    id: "host:2410",
                    title: "Claude Desktop",
                    hostPID: 2410,
                    hostName: "Claude Desktop",
                    disposition: .activeAttached,
                    nodes: [demoHost, demoActiveMCP]
                )
            ],
            totalScannedProcessCount: 382,
            launchAgentQuerySucceeded: true,
            diagnostic: "演示数据：模拟活跃挂载、受管守护与孤儿候选三态进程。"
        )

        let demoWorktreeAttr = GitCheckoutAttribution(
            repoName: "CleanNest",
            branchName: "agent/0.13.0-runtime-control-plane",
            rootPath: home.appendingPathComponent("Projects/.worktrees/CleanNest-0.13.0").path,
            isWorktree: true,
            worktreeName: "CleanNest-0.13.0",
            primaryRepoPath: home.appendingPathComponent("Projects/CleanNest").path,
            agentHint: "T3 Code"
        )
        let demoMainAttr = GitCheckoutAttribution(
            repoName: "docs-site",
            branchName: "main",
            rootPath: home.appendingPathComponent("Projects/docs-site").path,
            isWorktree: false
        )
        localPortRadar = LocalPortRadarSnapshot(
            capturedAt: now,
            entries: [
                ListeningPortEntry(
                    port: 5_173,
                    bindAddress: "127.0.0.1",
                    addressFamily: .ipv4,
                    pid: 6120,
                    processName: "node",
                    executablePath: "/opt/homebrew/bin/node",
                    workingDirectory: home.appendingPathComponent("Projects/.worktrees/CleanNest-0.13.0").path,
                    gitAttribution: demoWorktreeAttr
                ),
                ListeningPortEntry(
                    port: 8_080,
                    bindAddress: "0.0.0.0",
                    addressFamily: .ipv4,
                    pid: 1120,
                    processName: "omlx",
                    executablePath: "/opt/homebrew/bin/omlx",
                    workingDirectory: home.appendingPathComponent("Projects/docs-site").path,
                    gitAttribution: demoMainAttr
                ),
                ListeningPortEntry(
                    port: 11_434,
                    bindAddress: "127.0.0.1",
                    addressFamily: .ipv4,
                    pid: 1940,
                    processName: "ollama",
                    executablePath: "/usr/local/bin/ollama"
                )
            ],
            inspectedProcessCount: 382,
            diagnostic: "演示数据：模拟回环开发端口、Worktree 归属与局域网暴露提醒。"
        )

        let giB: Int64 = DemoTelemetryTruth.giB
        // Same sandbox that defines `DemoTelemetryTruth.memoryUsedBytes`, so the desktop memory card,
        // the live monitor and the main window agree on one used-memory figure.
        let sandbox = DemoTelemetryTruth.memorySandbox(capturedAt: now)
        unifiedMemorySandbox = sandbox

        let demoIncident = IncidentSnapshot(
            capturedAt: now.addingTimeInterval(-1_620),
            trigger: .memoryPressureEscalation,
            triggerSummary: "内存压力曾升至警告 · Swap 4.8 GB",
            totalPhysicalBytes: 64 * giB,
            memoryBreakdown: IncidentMemoryBreakdown(sandbox: sandbox),
            memoryPressureLevel: .warning,
            swapUsedBytes: 5 * giB,
            swapDelta5MinBytes: 4 * giB,
            cpuTemperatureCelsius: 84.2,
            thermalState: .fair,
            fanRPM: 2_640,
            topCulprits: [
                IncidentCulpritProcess(displayName: "oMLX", pid: 1120, category: .localModelRuntime, physicalFootprintBytes: 11 * giB, cpuPercent: 18.4),
                IncidentCulpritProcess(displayName: "Xcode", pid: 7001, category: .generalApps, physicalFootprintBytes: 9 * giB, cpuPercent: 64.2),
                IncidentCulpritProcess(displayName: "OrbStack", pid: 5100, category: .containersAndVMs, physicalFootprintBytes: 6 * giB, cpuPercent: 11.5)
            ],
            activeModelNames: ["Qwen3.5-9B-4bit"],
            orphanMCPCount: 1
        )
        incidentSnapshots = [demoIncident]
        hasLoadedIncidentSnapshots = true
        incidentFlightRecorderDiagnostic = "演示数据：显示 1 条脱敏异常黑匣子样本。"

        let longevity = HardwareLongevitySnapshot(
            capturedAt: now,
            battery: BatteryLongevitySnapshot(
                availability: .present,
                cycleCount: 112,
                designCapacityMAh: 8_693,
                maxCapacityMAh: 8_240,
                healthPercent: 94.8,
                voltageMillivolts: 12_480,
                amperageMilliamps: 980,
                powerWatts: 12.4,
                isExternalConnected: true,
                isCharging: true,
                temperatureCelsius: 32.7,
                sourceDetail: "IOKit AppleSmartBattery（演示样本）"
            ),
            storage: StorageLongevitySnapshot(
                status: .verified,
                mediaName: "APPLE SSD AP1024Z",
                percentageUsed: 4,
                dataReadBytes: 48_000_000_000_000,
                dataWrittenBytes: 31_000_000_000_000,
                sourceDetail: "IOKit NVMe + diskutil S.M.A.R.T.（演示样本）"
            )
        )
        hardwareLongevity = longevity
        macDevDoctorReport = MacDevDoctorReport(
            capturedAt: now,
            hardwareLongevity: longevity,
            architectureAudit: ArchitectureAuditSummary(
                hostIsAppleSilicon: true,
                scannedApplicationCount: 84,
                scannedCLIBinaryCount: 216,
                appleSiliconNativeCount: 242,
                universal2Count: 56,
                intelOnlyApps: [
                    BinaryArchitectureFinding(
                        name: "LegacyAudioTool",
                        path: "/Applications/LegacyAudioTool.app",
                        bundleIdentifier: "com.example.legacyaudiotool",
                        source: .applicationBundle,
                        architecture: .intelOnly
                    )
                ],
                intelOnlyCLIBinaries: [],
                runningRosettaProcesses: [],
                cliBinaryScanTruncated: false
            ),
            launchAgents: [
                LaunchAgentAuditEntry(
                    label: "com.example.removed-updater",
                    plistPath: home.appendingPathComponent("Library/LaunchAgents/com.example.removed-updater.plist").path,
                    scope: .userAgent,
                    status: .orphanedBrokenPlist,
                    programPath: "/Applications/RemovedApp.app/Contents/MacOS/Updater",
                    programExists: false,
                    runAtLoad: true,
                    keepAlive: false,
                    detail: "目标程序与所属 App 均已不存在，仅残留用户 LaunchAgent 配置。"
                ),
                LaunchAgentAuditEntry(
                    label: "com.jundot.omlx.server",
                    plistPath: home.appendingPathComponent("Library/LaunchAgents/com.jundot.omlx.server.plist").path,
                    scope: .userAgent,
                    status: .healthy,
                    programPath: "/opt/homebrew/bin/omlx",
                    programExists: true,
                    runAtLoad: true,
                    keepAlive: true,
                    detail: "目标可执行文件存在且有效。"
                ),
                LaunchAgentAuditEntry(
                    label: "com.apple.example.system-agent",
                    plistPath: "/Library/LaunchAgents/com.apple.example.system-agent.plist",
                    scope: .systemAgent,
                    status: .healthy,
                    programPath: "/Library/Application Support/Example/Agent",
                    programExists: true,
                    runAtLoad: true,
                    keepAlive: false,
                    detail: "系统级 LaunchAgent（始终保持 100% 只读）。"
                )
            ],
            toolchainHealth: ToolchainHealthCheck(
                hostIsAppleSilicon: true,
                isXcodeCLTInstalled: true,
                xcodeCLTPath: "/Library/Developer/CommandLineTools",
                pathEntries: ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"],
                hasAppleSiliconPathOrderConflict: false,
                pathOrderDetail: nil,
                commandShadows: [
                    PathShadowFinding(
                        command: "python3",
                        activePath: "/opt/homebrew/bin/python3",
                        shadowedPaths: ["/usr/bin/python3"],
                        isSuspiciousOrder: false,
                        detail: "优先命中 Apple Silicon Homebrew 版本。"
                    )
                ],
                brokenSymlinks: []
            ),
            healthScore: 91,
            recommendations: [
                "发现 1 款老款 Intel 版软件，可看看官网有没有苹果芯片新版（运行更省电流畅）。",
                "发现 1 个软件卸载后残留的开机自启项，勾选后可一键移入废纸篓（随时能恢复）。"
            ],
            launchAgentDeepAudit: LaunchAgentDeepAuditReport(
                capturedAt: now,
                findings: [
                    LaunchAgentDeepFinding(
                        id: "demo-deep-dangling-1",
                        kind: .danglingScheduledJob,
                        label: "com.example.nightly-sync",
                        plistPath: home.appendingPathComponent("Library/LaunchAgents/com.example.nightly-sync.plist").path,
                        startInterval: 3_600,
                        targetPath: home.appendingPathComponent("Scripts/nightly-sync.sh").path,
                        evidence: .verified,
                        reasons: [.scriptMissing]
                    ),
                    LaunchAgentDeepFinding(
                        id: "demo-deep-dangling-2",
                        kind: .danglingScheduledJob,
                        label: "com.example.external-backup",
                        plistPath: home.appendingPathComponent("Library/LaunchAgents/com.example.external-backup.plist").path,
                        startInterval: 86_400,
                        targetPath: "/Volumes/ArchiveDisk/backup.sh",
                        evidence: .uncertain,
                        reasons: [.pathOnDetachableVolume]
                    ),
                    LaunchAgentDeepFinding(
                        id: "demo-deep-exit127-1",
                        kind: .runtimeGhostExit127,
                        label: "com.example.old-indexer",
                        plistPath: home.appendingPathComponent("Library/LaunchAgents/com.example.old-indexer.plist").path,
                        targetPath: "/usr/local/bin/old-indexer",
                        evidence: .verified,
                        reasons: [.exit127WithMissingTarget]
                    ),
                    LaunchAgentDeepFinding(
                        id: "demo-deep-residue-1",
                        kind: .rootResidueFile,
                        label: nil,
                        plistPath: home.appendingPathComponent("Library/LaunchAgents/com.example.worker.plist.bak").path,
                        fileBytes: 2_048,
                        modifiedAt: now.addingTimeInterval(-32 * 86_400),
                        evidence: .verified,
                        reasons: [.backupSuffix]
                    ),
                    LaunchAgentDeepFinding(
                        id: "demo-deep-cold-1",
                        kind: .disabledSupervisorColdWeights,
                        label: "com.example.local-llm-daemon",
                        plistPath: home.appendingPathComponent("Library/LaunchAgents/com.example.local-llm-daemon.plist").path,
                        coldWeights: DisabledSupervisorColdWeightLink(
                            supervisorLabel: "com.example.local-llm-daemon",
                            platform: .ollama,
                            isDisabled: true,
                            isLoaded: false,
                            modelEntryIDs: ["ollama:demo-14b-q4"],
                            exclusiveBytes: 8_400_000_000,
                            weightsLocked: false
                        ),
                        evidence: .verified,
                        reasons: [.argumentPathUnderModelRoot]
                    )
                ],
                launchctlAvailable: true,
                isPartial: false
            )
        )

        adeContextTaxReport = ADEContextTaxReport(
            capturedAt: now,
            promptFiles: [
                ADEPromptFileTax(
                    id: "demo-claude-global",
                    harness: .claudeCode,
                    role: .globalInstructions,
                    ownerName: nil,
                    path: home.appendingPathComponent(".claude/CLAUDE.md").path,
                    byteCount: 11_420,
                    lineCount: 248,
                    approximateTokens: 3_420,
                    memoryEntryCount: nil,
                    evidence: .verified,
                    reasons: []
                ),
                ADEPromptFileTax(
                    id: "demo-codex-global",
                    harness: .codex,
                    role: .globalInstructions,
                    ownerName: nil,
                    path: home.appendingPathComponent(".codex/AGENTS.md").path,
                    byteCount: 8_960,
                    lineCount: 194,
                    approximateTokens: 2_710,
                    memoryEntryCount: nil,
                    evidence: .verified,
                    reasons: []
                ),
                ADEPromptFileTax(
                    id: "demo-gemini-global",
                    harness: .gemini,
                    role: .globalInstructions,
                    ownerName: nil,
                    path: home.appendingPathComponent(".gemini/GEMINI.md").path,
                    byteCount: 5_180,
                    lineCount: 112,
                    approximateTokens: 1_590,
                    memoryEntryCount: nil,
                    evidence: .verified,
                    reasons: []
                ),
                ADEPromptFileTax(
                    id: "demo-orca-memory",
                    harness: .orcaBot,
                    role: .botMemory,
                    ownerName: "demo-reviewer",
                    path: home.appendingPathComponent(".orca/bots/demo-reviewer/MEMORY.md").path,
                    byteCount: 8_320,
                    lineCount: 186,
                    approximateTokens: 2_680,
                    memoryEntryCount: 31,
                    evidence: .verified,
                    reasons: [.memoryOverByteBudget, .memoryOverEntryBudget]
                )
            ],
            skills: [
                ADESkillTax(
                    id: "demo-skill-oversized",
                    rootName: "claude",
                    directoryName: "sample-audit",
                    displayName: "sample-audit",
                    path: home.appendingPathComponent(".claude/skills/sample-audit/SKILL.md").path,
                    installForm: .hardCopy,
                    frontmatterBytes: 1_640,
                    skillFileBytes: 9_800,
                    sha256Prefix: "a1b2c3d4e5f6",
                    syncState: .driftedHardCopy,
                    evidence: .verified,
                    reasons: [.frontmatterOverBudget]
                ),
                ADESkillTax(
                    id: "demo-skill-broken-link",
                    rootName: "agents",
                    directoryName: "stale-helper",
                    displayName: "stale-helper",
                    path: home.appendingPathComponent(".agents/skills/stale-helper/SKILL.md").path,
                    installForm: .symlink,
                    frontmatterBytes: nil,
                    skillFileBytes: nil,
                    sha256Prefix: nil,
                    syncState: .brokenOrOutOfScopeLink,
                    evidence: .uncertain,
                    reasons: [.brokenLink]
                )
            ],
            residentPromptBytes: 33_880,
            residentFrontmatterBytes: 7_020,
            approximateResidentTokens: 10_400,
            isPartial: false,
            unreadableCount: 0,
            skillRoots: [
                ADESkillRootSummary(rootName: "mirasim", exists: false, skillCount: 0, frontmatterBytes: 0),
                ADESkillRootSummary(rootName: "agents", exists: true, skillCount: 6, frontmatterBytes: 2_480),
                ADESkillRootSummary(rootName: "claude", exists: true, skillCount: 9, frontmatterBytes: 4_540),
                ADESkillRootSummary(rootName: "codex", exists: false, skillCount: 0, frontmatterBytes: 0)
            ]
        )
        automationPrecheckReport = AutomationPrecheckReport(
            capturedAt: now,
            availability: .available,
            findings: [
                AutomationPrecheckFinding(
                    id: "demo-auto-pr-watch",
                    displayName: "Hourly PR Review Triage",
                    minimumIntervalSeconds: 3_600,
                    state: .missingPrecheck
                ),
                AutomationPrecheckFinding(
                    id: "demo-auto-ci-watch",
                    displayName: "Half-Hourly CI Failure Digest",
                    minimumIntervalSeconds: 1_800,
                    state: .missingPrecheck
                ),
                AutomationPrecheckFinding(
                    id: "demo-auto-nightly",
                    displayName: "Nightly Dependency Audit",
                    minimumIntervalSeconds: 86_400,
                    state: .notApplicable
                ),
                AutomationPrecheckFinding(
                    id: "demo-auto-custom",
                    displayName: "Custom Release Watch",
                    minimumIntervalSeconds: nil,
                    state: .uncertain,
                    reasons: [.unrecognizedSchedule]
                )
            ]
        )
        ciWorkflowAuditReport = CIWorkflowAuditReport(
            capturedAt: now,
            status: .complete,
            repositories: [
                CIRepositoryAudit(
                    id: home.appendingPathComponent("Developer/sample-app").path,
                    repositoryPath: home.appendingPathComponent("Developer/sample-app").path,
                    workflowCount: 3,
                    findings: [
                        CIWorkflowFinding(
                            id: "demo-ci-1",
                            workflowFileName: "ci.yml",
                            kind: .missingPathFilter,
                            costClass: .macOSRunner,
                            triggers: ["pull_request", "push"],
                            evidence: .verified
                        ),
                        CIWorkflowFinding(
                            id: "demo-ci-2",
                            workflowFileName: "release-check.yml",
                            kind: .missingConcurrencyCancel,
                            costClass: .macOSRunner,
                            triggers: ["pull_request"],
                            evidence: .verified
                        )
                    ]
                ),
                CIRepositoryAudit(
                    id: home.appendingPathComponent("Developer/sample-cli").path,
                    repositoryPath: home.appendingPathComponent("Developer/sample-cli").path,
                    workflowCount: 1,
                    findings: [
                        CIWorkflowFinding(
                            id: "demo-ci-3",
                            workflowFileName: "test.yml",
                            kind: .missingPathFilter,
                            costClass: .standardRunner,
                            triggers: ["pull_request"],
                            evidence: .verified
                        )
                    ]
                )
            ],
            scannedRepositoryCount: 2,
            scannedWorkflowCount: 4
        )
        adeInsightPhase = .ready

        hiddenSpaceTrapSnapshot = HiddenSpaceTrapSnapshot(
            capturedAt: now,
            codeSignCloneGroups: [
                CodeSignCloneTrapGroup(
                    id: "/private/var/folders/demo/X/com.google.Chrome.code_sign_clone",
                    bundleIdentifier: "com.google.Chrome",
                    appDisplayName: "Google Chrome",
                    containerPath: "/private/var/folders/demo/X/com.google.Chrome.code_sign_clone",
                    totalCloneCount: 18,
                    staleClonePaths: (1...17).map { "/private/var/folders/demo/X/com.google.Chrome.code_sign_clone/code_sign_clone.\($0)" },
                    reclaimableBytes: 27_400_000_000,
                    oldestModifiedAt: now.addingTimeInterval(-10 * 86_400),
                    latestModifiedAt: now.addingTimeInterval(-2 * 86_400)
                )
            ],
            projectBuildCaches: [
                ProjectBuildCacheTrapItem(
                    id: home.appendingPathComponent("Documents/ai-quest/.turbo/cache").path,
                    projectName: "ai-quest",
                    projectPath: home.appendingPathComponent("Documents/ai-quest").path,
                    cachePath: home.appendingPathComponent("Documents/ai-quest/.turbo/cache").path,
                    kind: .turborepoCache,
                    allocatedBytes: 34_800_000_000,
                    lastModifiedAt: now.addingTimeInterval(-45 * 86_400)
                )
            ],
            orphanedAppSupportItems: [
                OrphanedAppSupportTrapItem(
                    id: home.appendingPathComponent("Library/Application Support/com.netease.yysls.launcher").path,
                    folderName: "com.netease.yysls.launcher",
                    displayName: "《燕云十六声》游戏启动器数据包",
                    directoryPath: home.appendingPathComponent("Library/Application Support/com.netease.yysls.launcher").path,
                    allocatedBytes: 68_500_000_000,
                    lastModifiedAt: now.addingTimeInterval(-95 * 86_400),
                    isConfirmedUninstalled: true
                )
            ],
            trashEvidence: TrashPendingSpaceEvidence(
                measuredTrashBytes: 18_600_000_000,
                measuredItemCount: 4,
                recentCleanNestMovedBytes: 18_600_000_000,
                trashIsTCCRestricted: false
            )
        )

        latestWidgetSnapshot = CleanNestWidgetSnapshot(
            generatedAt: now,
            sandbox: sandbox,
            activeLocalModelNames: ["Qwen3.5-9B-4bit"],
            apfsAvailableBytes: diskFreeBytes,
            reclaimableCandidateBytes: cleanupPotentialBytes,
            orphanMCPCount: 1,
            listeningPortCount: 3,
            latestIncident: demoIncident
        )
        runtimeGuardSummary.record(portRadar: localPortRadar)
        runtimeGuardSummary.record(processTopology: agentProcessTopology)
        hasLoadedWidgetSnapshot = true
        widgetSnapshotDiagnostic = "演示模式：展示合成脱敏小组件快照。"

        cliSymlinkState = .linkedToCurrentApp(
            symlinkPath: "~/.local/bin/cleannest",
            targetPath: "/Applications/CleanNest.app/Contents/Helpers/cleannest",
            inPATH: true
        )
        mcpClientStatuses = ManagedMCPClientKind.allCases.map { client in
            MCPClientStatusSummary(
                client: client,
                configPath: client.relativeConfigDisplayPath,
                state: client == .claudeDesktop || client == .codex || client == .windsurf
                    ? .registeredCurrent(
                        commandPath: "/Applications/CleanNest.app/Contents/MacOS/CleanNestMCP",
                        siblingServerCount: 2
                    )
                    : .notRegistered(configExists: true, clientDetected: true, siblingServerCount: 1)
            )
        }

        containerSimulatorSnapshot = ContainerSimulatorSnapshot(
            capturedAt: now,
            virtualDisks: [
                ContainerVirtualDiskFootprint(
                    engine: .orbStack,
                    path: "~/.orbstack/data",
                    exists: true,
                    allocatedBytes: 14_820_000_000,
                    logicalBytes: 64_000_000_000,
                    fileCount: 42
                ),
                ContainerVirtualDiskFootprint(
                    engine: .dockerDesktop,
                    path: "~/Library/Containers/com.docker.docker/Data/vms",
                    exists: true,
                    allocatedBytes: 9_640_000_000,
                    logicalBytes: 68_719_476_736,
                    fileCount: 18,
                    lastModifiedAt: now.addingTimeInterval(-86_400 * 96),
                    isEngineRunning: false,
                    forensicClues: ["虚拟磁盘文件：Docker.raw"]
                ),
                ContainerVirtualDiskFootprint(
                    engine: .podmanMachine,
                    path: "~/.local/share/containers/podman/machine",
                    exists: true,
                    allocatedBytes: 4_180_000_000,
                    logicalBytes: 34_359_738_368,
                    fileCount: 12,
                    lastModifiedAt: now.addingTimeInterval(-86_400 * 142),
                    isEngineRunning: false,
                    forensicClues: ["环境目录：podman-machine-default"]
                ),
                ContainerVirtualDiskFootprint(
                    engine: .colima,
                    path: "~/.colima",
                    exists: false,
                    allocatedBytes: 0,
                    logicalBytes: 0,
                    fileCount: 0
                ),
                ContainerVirtualDiskFootprint(
                    engine: .lima,
                    path: "~/.lima",
                    exists: false,
                    allocatedBytes: 0,
                    logicalBytes: 0,
                    fileCount: 0
                ),
                ContainerVirtualDiskFootprint(
                    engine: .appleContainer,
                    path: "~/Library/Application Support/com.apple.container",
                    exists: false,
                    allocatedBytes: 0,
                    logicalBytes: 0,
                    fileCount: 0
                )
            ],
            dockerDaemon: DockerDaemonAudit(
                status: .running,
                executablePath: "/Applications/OrbStack.app/Contents/MacOS/xbin/docker",
                categories: [
                    DockerStorageCategory(
                        kind: "Images",
                        totalCount: 14,
                        activeCount: 4,
                        sizeText: "11.8GB",
                        reclaimableText: "1.94GB (16%)",
                        estimatedReclaimableBytes: 1_940_000_000,
                        isReadOnlyProtected: false
                    ),
                    DockerStorageCategory(
                        kind: "Containers",
                        totalCount: 6,
                        activeCount: 3,
                        sizeText: "412MB",
                        reclaimableText: "84MB (20%)",
                        estimatedReclaimableBytes: 84_000_000,
                        isReadOnlyProtected: true
                    ),
                    DockerStorageCategory(
                        kind: "Local Volumes",
                        totalCount: 9,
                        activeCount: 5,
                        sizeText: "6.42GB",
                        reclaimableText: "0B (0%)",
                        estimatedReclaimableBytes: 0,
                        isReadOnlyProtected: true
                    ),
                    DockerStorageCategory(
                        kind: "Build Cache",
                        totalCount: 48,
                        activeCount: 0,
                        sizeText: "3.68GB",
                        reclaimableText: "3.68GB",
                        estimatedReclaimableBytes: 3_680_000_000,
                        isReadOnlyProtected: false
                    )
                ],
                danglingImageCount: 5,
                danglingImageBytes: 1_940_000_000,
                buildCacheReclaimableBytes: 3_680_000_000,
                runningContainerCount: 3,
                diagnostic: "已连接容器守护进程；数据卷（Volumes）与运行中容器全程硬编码只读保护。"
            ),
            simulator: SimulatorDeepAudit(
                simctlExecutablePath: "/Applications/Xcode.app/Contents/Developer/usr/bin/simctl",
                totalDeviceCount: 11,
                bootedDeviceCount: 0,
                unavailableDeviceCount: 3,
                unavailableShutdownCount: 3,
                unavailableBytes: 4_860_000_000,
                availableDevicesBytes: 8_120_000_000,
                coreSimulatorCachePath: "~/Library/Developer/CoreSimulator/Caches",
                coreSimulatorCacheBytes: 2_740_000_000,
                topDevices: [
                    SimulatorDeviceRecord(
                        id: "D170A81E-1001",
                        name: "iPhone 16 Pro",
                        runtimeDisplayName: "iOS 18 2",
                        state: "Shutdown",
                        isAvailable: true,
                        dataBytes: 3_420_000_000,
                        dataPath: "~/Library/Developer/CoreSimulator/Devices/D170A81E"
                    ),
                    SimulatorDeviceRecord(
                        id: "98B4C201-1002",
                        name: "iPhone 14 Pro",
                        runtimeDisplayName: "iOS 16 4",
                        state: "Shutdown",
                        isAvailable: false,
                        dataBytes: 2_580_000_000,
                        dataPath: "~/Library/Developer/CoreSimulator/Devices/98B4C201"
                    ),
                    SimulatorDeviceRecord(
                        id: "74E1F902-1003",
                        name: "iPad Pro (11-inch)",
                        runtimeDisplayName: "iOS 17 2",
                        state: "Shutdown",
                        isAvailable: false,
                        dataBytes: 2_280_000_000,
                        dataPath: "~/Library/Developer/CoreSimulator/Devices/74E1F902"
                    ),
                    SimulatorDeviceRecord(
                        id: "52C9A440-1004",
                        name: "iPhone 16",
                        runtimeDisplayName: "iOS 18 2",
                        state: "Shutdown",
                        isAvailable: true,
                        dataBytes: 1_960_000_000,
                        dataPath: "~/Library/Developer/CoreSimulator/Devices/52C9A440"
                    )
                ],
                runtimes: [
                    SimulatorRuntimeRecord(
                        id: "com.apple.CoreSimulator.SimRuntime.iOS-18-2",
                        runtimeIdentifier: "com.apple.CoreSimulator.SimRuntime.iOS-18-2",
                        platformName: "iOS",
                        version: "18.2",
                        build: "22C150",
                        sizeBytes: 8_420_000_000,
                        state: "Ready",
                        deletable: true,
                        lastUsedAt: now.addingTimeInterval(-86_400 * 18)
                    ),
                    SimulatorRuntimeRecord(
                        id: "com.apple.CoreSimulator.SimRuntime.iOS-17-5",
                        runtimeIdentifier: "com.apple.CoreSimulator.SimRuntime.iOS-17-5",
                        platformName: "iOS",
                        version: "17.5",
                        build: "21F79",
                        sizeBytes: 7_890_000_000,
                        state: "Ready",
                        deletable: true,
                        lastUsedAt: now.addingTimeInterval(-86_400 * 84)
                    )
                ],
                runtimeTotalBytes: 16_310_000_000,
                runtimeDeletableBytes: 16_310_000_000,
                diagnostic: "已审计 11 台模拟器设备与 2 个系统运行时；当前 0 台处于运行中。"
            )
        )
        let workspaces = ["Atlas", "Beacon", "Echo"].map { home.appendingPathComponent($0, isDirectory: true) }
        worktreeArtifacts = [
            ("target", 0, 5_400_000_000), ("node_modules", 0, 880_000_000),
            ("dist", 0, 130_000_000), ("target", 1, 4_600_000_000),
            ("out", 1, 94_000_000), ("node_modules", 1, 720_000_000),
            (".venv", 0, 480_000_000), (".venv", 1, 380_000_000), ("target", 2, 3_200_000_000)
        ].map { kind, i, bytes in
            WorktreeArtifact(worktree: workspaces[i], directory: workspaces[i].appendingPathComponent(kind, isDirectory: true),
                             allocatedBytes: Int64(bytes))
        }
        toolchainRevisions = [1255, 1234, 1228].map { version in
            ToolchainRevision(directory: home.appendingPathComponent("chromium-\(version)", isDirectory: true),
                              family: "chromium", revision: version, allocatedBytes: 380_000_000,
                              disposition: version == 1255 ? .keepLatest : .recommended)
        }
        storageScanCompleted = true
        recomputeSpaceSavingAdvisorReport()
        seedDemoProCockpit(home: home, now: now)
    }

    private func seedDemoProCockpit(home: URL, now: Date) {
        let env = ProcessInfo.processInfo.environment
        let requestedTier = env["CLEANNEST_DEMO_PRO_TIER"]?.lowercased()
        let demoThermalMode = env["CLEANNEST_DEMO_THERMAL"]?.lowercased()

        if requestedTier == "team_pack" || requestedTier == "team" {
            thermalLicenseTierKey = "团队席位"
            thermalLicenseSuffix = "T8M4"
            thermalLicenseSeats = 10
            thermalHelperStatusKey = "已启用"
            thermalAutopilotEnabled = true
            thermalEscortActive = true
        } else if requestedTier == "founding_pro" || requestedTier == "pro" || demoThermalMode == "pro" {
            thermalLicenseTierKey = "创始专业版"
            thermalLicenseSuffix = "K4P2"
            thermalLicenseSeats = 3
            thermalHelperStatusKey = "已启用"
            thermalAutopilotEnabled = true
            thermalEscortActive = true
        } else {
            thermalLicenseTierKey = "未激活"
            thermalLicenseSuffix = ""
            thermalLicenseSeats = 0
        }
        syncProLicenseOverviewFromThermalState()

        proBandwidthChannelAvailable = true
        proBandwidthSnapshot = MemoryBandwidthSnapshot(
            capturedAt: now,
            source: "ioreport_amc_delta",
            sampleIntervalSeconds: 2.5,
            readGBps: 248.6,
            writeGBps: 94.2,
            totalGBps: 342.8,
            theoreticalPeakGBps: 546.0,
            utilizationPercent: 62.8,
            activeModelEstimates: [
                ModelBandwidthEstimate(
                    modelIdentifier: "Qwen3.5-32B-Q4",
                    runtimeID: "omlx:local",
                    estimatedWeightBytes: 18_400_000_000,
                    theoreticalPeakTokensPerSecond: 23.7,
                    observedBandwidthUtilizationPercent: 62.8
                ),
                ModelBandwidthEstimate(
                    modelIdentifier: "DeepSeek-R1-Distill-14B-Q4",
                    runtimeID: "ollama:local",
                    estimatedWeightBytes: 8_200_000_000,
                    theoreticalPeakTokensPerSecond: 53.3,
                    observedBandwidthUtilizationPercent: 62.8
                )
            ]
        )

        proWiredVRAMGuard = WiredVRAMGuardProbe.evaluate(
            totalPhysicalBytes: 64 * WiredVRAMGuardProbe.giB,
            currentWiredLimitMB: nil
        )

        let demoOrphans: [AgentProcessNode] = [
            AgentProcessNode(
                pid: 48210,
                parentPID: 1,
                ownerUserID: UInt32(getuid()),
                startSeconds: UInt64(max(0, Int64(now.timeIntervalSince1970) - 18_400)),
                name: "node",
                displayName: "playwright-mcp-server",
                executablePath: "/opt/homebrew/bin/node",
                role: .mcpServer,
                disposition: .orphanedCandidate,
                matchedSignature: "playwright-mcp",
                redactedCommandSummary: "node ~/.npm/_npx/playwright-mcp/server.js --headless",
                physicalFootprintBytes: 1_420_000_000,
                cpuPercent: 1.8,
                ageSeconds: 18_400,
                reason: "父级 AI 编辑器已退出，但无头 MCP 服务与渲染器仍驻留内存。",
                terminationImpact: "温和退出后释放约 1.42 GB 统一内存，不影响已保存代码。"
            ),
            AgentProcessNode(
                pid: 48394,
                parentPID: 1,
                ownerUserID: UInt32(getuid()),
                startSeconds: UInt64(max(0, Int64(now.timeIntervalSince1970) - 14_200)),
                name: "chrome-headless-shell",
                displayName: "chromium-headless-shell",
                executablePath: "~/Library/Caches/ms-playwright/chromium/chrome-headless-shell",
                role: .headlessBrowser,
                disposition: .orphanedCandidate,
                matchedSignature: "chrome-headless-shell",
                redactedCommandSummary: "chrome-headless-shell --remote-debugging-port=9222",
                physicalFootprintBytes: 1_180_000_000,
                cpuPercent: 0.9,
                ageSeconds: 14_200,
                reason: "上次自动化任务遗留的无头浏览器孤儿进程。",
                terminationImpact: "温和退出后释放约 1.18 GB 统一内存。"
            )
        ]

        let demoApps: [LLMTurboBackgroundAppCandidate] = [
            LLMTurboBackgroundAppCandidate(
                bundleIdentifier: "com.figma.Desktop",
                displayName: "Figma",
                bundleURL: URL(fileURLWithPath: "/Applications/Figma.app"),
                pid: 21044,
                physicalFootprintBytes: 4_850_000_000
            ),
            LLMTurboBackgroundAppCandidate(
                bundleIdentifier: "com.tinyspeck.slackmacgap",
                displayName: "Slack",
                bundleURL: URL(fileURLWithPath: "/Applications/Slack.app"),
                pid: 21108,
                physicalFootprintBytes: 2_640_000_000
            ),
            LLMTurboBackgroundAppCandidate(
                bundleIdentifier: "com.microsoft.VSCode",
                displayName: "Visual Studio Code",
                bundleURL: URL(fileURLWithPath: "/Applications/Visual Studio Code.app"),
                pid: 21490,
                physicalFootprintBytes: 3_420_000_000
            ),
            LLMTurboBackgroundAppCandidate(
                bundleIdentifier: "com.spotify.client",
                displayName: "Spotify",
                bundleURL: URL(fileURLWithPath: "/Applications/Spotify.app"),
                pid: 21802,
                physicalFootprintBytes: 1_120_000_000
            )
        ]

        // Demo / snapshot truth only: never fall back (`??`) to a sandbox the host sampler may have
        // captured, so real host memory can never leak into demo screenshots.
        let demoSandbox = DemoTelemetryTruth.memorySandbox(capturedAt: now)
        unifiedMemorySandbox = demoSandbox

        let plan = LLMTurboPlanner.buildPlan(
            memorySnapshot: demoSandbox,
            activeModels: activeLocalModelDescriptors,
            orphanCandidates: demoOrphans,
            backgroundAppCandidates: demoApps,
            capturedAt: now
        )
        proTurboPlan = plan
        proSelectedOrphanIDs = Set(plan.eligibleOrphanProcesses.map { $0.id })
        proSelectedBackgroundAppIDs = Set(plan.eligibleBackgroundApps.prefix(3).map { $0.id })
        proTurboLinkThermalEscort = true

        proTurboJournal = proLicenseOverview.isProUnlocked
            ? TurboSessionJournal(
                createdAt: now.addingTimeInterval(-1_620),
                terminatedApps: [
                    TurboSessionJournalEntry(
                        bundleIdentifier: "com.figma.Desktop",
                        displayName: "Figma",
                        bundlePath: "/Applications/Figma.app",
                        physicalFootprintBytes: 4_850_000_000
                    ),
                    TurboSessionJournalEntry(
                        bundleIdentifier: "com.tinyspeck.slackmacgap",
                        displayName: "Slack",
                        bundlePath: "/Applications/Slack.app",
                        physicalFootprintBytes: 2_640_000_000
                    )
                ]
            )
            : nil

        let hfRoot = home.appendingPathComponent(".cache/huggingface/hub").path
        let ollamaRoot = home.appendingPathComponent(".ollama/models").path
        let lmStudioRoot = home.appendingPathComponent(".lmstudio/models").path
        let mlxRoot = home.appendingPathComponent(".omlx/models").path

        let hfNode = SpaceLensNode(
            name: "HuggingFace Hub",
            path: hfRoot,
            isDirectory: true,
            logicalBytes: 86_400_000_000,
            exclusivePhysicalBytes: 68_200_000_000,
            sharedBlockBytes: 18_200_000_000,
            fileCount: 412,
            isTimeMachineExcluded: true,
            children: [
                SpaceLensNode(
                    name: "Qwen3.5-32B-MLX-4bit",
                    path: "\(hfRoot)/models--Qwen--Qwen3.5-32B-MLX-4bit",
                    isDirectory: true,
                    logicalBytes: 34_800_000_000,
                    exclusivePhysicalBytes: 21_400_000_000,
                    sharedBlockBytes: 13_400_000_000,
                    fileCount: 84,
                    isTimeMachineExcluded: true
                ),
                SpaceLensNode(
                    name: "DeepSeek-R1-Distill-32B",
                    path: "\(hfRoot)/models--deepseek-ai--DeepSeek-R1-32B",
                    isDirectory: true,
                    logicalBytes: 29_600_000_000,
                    exclusivePhysicalBytes: 24_800_000_000,
                    sharedBlockBytes: 4_800_000_000,
                    fileCount: 96,
                    isTimeMachineExcluded: true
                ),
                SpaceLensNode(
                    name: "Gemma-3-27B-it-Q4",
                    path: "\(hfRoot)/models--google--gemma-3-27b-it",
                    isDirectory: true,
                    logicalBytes: 22_000_000_000,
                    exclusivePhysicalBytes: 22_000_000_000,
                    sharedBlockBytes: 0,
                    fileCount: 68,
                    isTimeMachineExcluded: true
                )
            ]
        )

        let ollamaNode = SpaceLensNode(
            name: "Ollama Blobs",
            path: ollamaRoot,
            isDirectory: true,
            logicalBytes: 48_900_000_000,
            exclusivePhysicalBytes: 41_500_000_000,
            sharedBlockBytes: 7_400_000_000,
            fileCount: 64,
            isTimeMachineExcluded: false,
            children: [
                SpaceLensNode(
                    name: "sha256-qwen32b-q4km.gguf",
                    path: "\(ollamaRoot)/blobs/sha256-qwen32b-q4km",
                    isDirectory: false,
                    logicalBytes: 19_800_000_000,
                    exclusivePhysicalBytes: 19_800_000_000,
                    sharedBlockBytes: 0,
                    fileCount: 1,
                    isTimeMachineExcluded: false
                ),
                SpaceLensNode(
                    name: "sha256-llama33-70b-q3.gguf",
                    path: "\(ollamaRoot)/blobs/sha256-llama33-70b-q3",
                    isDirectory: false,
                    logicalBytes: 21_700_000_000,
                    exclusivePhysicalBytes: 21_700_000_000,
                    sharedBlockBytes: 0,
                    fileCount: 1,
                    isTimeMachineExcluded: false
                )
            ]
        )

        let lmStudioNode = SpaceLensNode(
            name: "LM Studio Vault",
            path: lmStudioRoot,
            isDirectory: true,
            logicalBytes: 39_600_000_000,
            exclusivePhysicalBytes: 39_600_000_000,
            sharedBlockBytes: 0,
            fileCount: 52,
            isTimeMachineExcluded: false,
            children: [
                SpaceLensNode(
                    name: "Qwen3.5-32B-Q4_K_M.gguf",
                    path: "\(lmStudioRoot)/Qwen/Qwen3.5-32B-Q4_K_M.gguf",
                    isDirectory: false,
                    logicalBytes: 19_800_000_000,
                    exclusivePhysicalBytes: 19_800_000_000,
                    sharedBlockBytes: 0,
                    fileCount: 1,
                    isTimeMachineExcluded: false
                ),
                SpaceLensNode(
                    name: "Mistral-Small-24B-Q6_K.gguf",
                    path: "\(lmStudioRoot)/Mistral/Mistral-Small-24B-Q6_K.gguf",
                    isDirectory: false,
                    logicalBytes: 19_800_000_000,
                    exclusivePhysicalBytes: 19_800_000_000,
                    sharedBlockBytes: 0,
                    fileCount: 1,
                    isTimeMachineExcluded: false
                )
            ]
        )

        let mlxNode = SpaceLensNode(
            name: "oMLX Local Models",
            path: mlxRoot,
            isDirectory: true,
            logicalBytes: 26_400_000_000,
            exclusivePhysicalBytes: 15_200_000_000,
            sharedBlockBytes: 11_200_000_000,
            fileCount: 128,
            isTimeMachineExcluded: true,
            children: [
                SpaceLensNode(
                    name: "Qwen3.5-9B-4bit",
                    path: "\(mlxRoot)/Qwen3.5-9B-4bit",
                    isDirectory: true,
                    logicalBytes: 11_200_000_000,
                    exclusivePhysicalBytes: 0,
                    sharedBlockBytes: 11_200_000_000,
                    fileCount: 38,
                    isTimeMachineExcluded: true
                ),
                SpaceLensNode(
                    name: "Devstral-24B-MLX-4bit",
                    path: "\(mlxRoot)/Devstral-24B-MLX-4bit",
                    isDirectory: true,
                    logicalBytes: 15_200_000_000,
                    exclusivePhysicalBytes: 15_200_000_000,
                    sharedBlockBytes: 0,
                    fileCount: 44,
                    isTimeMachineExcluded: true
                )
            ]
        )

        let duplicateGroups: [ModelDuplicateCandidateGroup] = [
            ModelDuplicateCandidateGroup(
                deviceID: 1,
                fileSizeBytes: 19_800_000_000,
                quickFingerprint: "e4f29a81c04b77d2",
                files: [
                    ModelDuplicateCandidateFile(
                        path: "\(ollamaRoot)/blobs/sha256-qwen32b-q4km",
                        fileName: "Qwen3.5-32B-Q4_K_M.gguf (Ollama)",
                        logicalBytes: 19_800_000_000,
                        allocatedBytes: 19_800_000_000,
                        mayShareBlocks: false,
                        deviceID: 1,
                        inode: 10042,
                        modificationDate: now.addingTimeInterval(-86_400 * 6)
                    ),
                    ModelDuplicateCandidateFile(
                        path: "\(lmStudioRoot)/Qwen/Qwen3.5-32B-Q4_K_M.gguf",
                        fileName: "Qwen3.5-32B-Q4_K_M.gguf (LM Studio)",
                        logicalBytes: 19_800_000_000,
                        allocatedBytes: 19_800_000_000,
                        mayShareBlocks: false,
                        deviceID: 1,
                        inode: 10918,
                        modificationDate: now.addingTimeInterval(-86_400 * 4)
                    )
                ],
                estimatedReclaimablePhysicalBytes: 19_800_000_000
            ),
            ModelDuplicateCandidateGroup(
                deviceID: 1,
                fileSizeBytes: 8_400_000_000,
                quickFingerprint: "91ac08f53d102ee4",
                files: [
                    ModelDuplicateCandidateFile(
                        path: "\(hfRoot)/models--Qwen--Qwen3.5-32B-MLX-4bit/model-00001-of-00004.safetensors",
                        fileName: "model-00001-of-00004.safetensors (HF)",
                        logicalBytes: 8_400_000_000,
                        allocatedBytes: 8_400_000_000,
                        mayShareBlocks: false,
                        deviceID: 1,
                        inode: 20411,
                        modificationDate: now.addingTimeInterval(-86_400 * 11)
                    ),
                    ModelDuplicateCandidateFile(
                        path: "\(mlxRoot)/Devstral-24B-MLX-4bit/model-00001-of-00004.safetensors",
                        fileName: "model-00001-of-00004.safetensors (oMLX)",
                        logicalBytes: 8_400_000_000,
                        allocatedBytes: 8_400_000_000,
                        mayShareBlocks: false,
                        deviceID: 1,
                        inode: 20884,
                        modificationDate: now.addingTimeInterval(-86_400 * 9)
                    )
                ],
                estimatedReclaimablePhysicalBytes: 8_400_000_000
            )
        ]

        let stalePartials: [ModelStalePartialArtifact] = [
            ModelStalePartialArtifact(
                path: "\(hfRoot)/models--meta-llama--Llama-3.3-70B/model-00012.safetensors.incomplete",
                fileName: "model-00012.safetensors.incomplete",
                logicalBytes: 4_320_000_000,
                allocatedBytes: 4_320_000_000,
                modificationDate: now.addingTimeInterval(-86_400 * 17),
                ageSeconds: 86_400 * 17
            )
        ]

        proModelVaultReport = AIModelVaultScanReport(
            capturedAt: now,
            scannedRoots: [hfRoot, ollamaRoot, lmStudioRoot, mlxRoot],
            totalLogicalBytes: 201_300_000_000,
            totalExclusivePhysicalBytes: 164_500_000_000,
            totalSharedBlockBytes: 36_800_000_000,
            totalFileCount: 656,
            rootNodes: [hfNode, ollamaNode, lmStudioNode, mlxNode],
            duplicateGroups: duplicateGroups,
            stalePartialArtifacts: stalePartials,
            truncatedByLimit: false
        )

        proAutopilotEnabled = proLicenseOverview.isProUnlocked
        proAutopilotMode = .trashColdBuildCaches
        proAutopilotDiskThresholdPercent = 18
        proAutopilotRetentionDays = 14
        proAutopilotOrphanReapEnabled = true
        proAutopilotThermalPreset = .strong
        proAutopilotADEDriftTolerance = 5

        proAppliedTeamPolicy = ProTeamPolicyPack(
            policyName: "AI-Platform-MacStudio-Baseline",
            diskFreeThresholdPercent: 18,
            coldBuildCacheRetentionDays: 14,
            orphanAgentAutoReapEnabled: true,
            defaultThermalPreset: .strong,
            adeRuleDriftTolerance: 5
        )

        proValueLedger = ProValueLedgerSnapshot(
            updatedAt: now.addingTimeInterval(-1_800),
            cumulativeCoWDeduplicatedBytes: 46_800_000_000,
            cumulativeAutopilotTrashedBytes: 28_400_000_000,
            cumulativeOrphansReapedCount: 47,
            cumulativeThermalSteadySeconds: 51_840,
            cumulativeTurboSessionsCount: 19,
            cumulativeTurboReclaimedBytes: 164_200_000_000,
            recentAutopilotRuns: [
                ProAutopilotRunSummary(
                    ranAt: now.addingTimeInterval(-3_600 * 2),
                    mode: ProAutopilotMode.trashColdBuildCaches.rawValue,
                    diskFreePercent: 16.4,
                    trashedItemCount: 4,
                    trashedBytes: 6_840_000_000,
                    reapedOrphanCount: 2,
                    summary: "自动巡航完成：已将 4 处超期冷构建缓存（6.84 GB）安全移入废纸篓并记入可恢复账本，温和收割孤儿进程 2 个。"
                ),
                ProAutopilotRunSummary(
                    ranAt: now.addingTimeInterval(-3_600 * 26),
                    mode: ProAutopilotMode.dryRunAlert.rawValue,
                    diskFreePercent: 21.8,
                    trashedItemCount: 0,
                    trashedBytes: 0,
                    reapedOrphanCount: 0,
                    summary: "自动巡航正常：磁盘可用率 21.8% 高于策略阈值 18%（仅提醒，未改动文件）。"
                )
            ]
        )

        seedDemoAgentAutopilot(home: home, now: now)
    }

    func seedDemoAgentAutopilot(home: URL, now: Date) {
        agentAutopilotBrokerRunning = true
        proPreferenceLedger = ProPreferenceLedger(
            updatedAt: now.addingTimeInterval(-900),
            protectedPathPrefixes: [
                home.appendingPathComponent("Projects/active-research-monorepo").path
            ],
            protectedModelFamilies: ["qwen3.5-35b-a3b"],
            protectedGitRepoRoots: [
                home.appendingPathComponent("Workspaces/core-engine-main").path
            ],
            retentionDaysByDomain: [
                ProAutopilotDomain.coldAgentSession.rawValue: 21
            ],
            authorizedTier0Domains: [
                .deadMLXKVCache,
                .orphanModelBlob,
                .codeSignClone
            ]
        )
        deferredCleanupQueueItems = [
            DeferredCleanupQueueItem(
                id: "defer_demo_chrome_clone",
                transactionID: "txn_demo_20261231_01",
                planID: "plan_demo_tier1_01",
                domain: .codeSignClone,
                path: home.appendingPathComponent("Library/Caches/com.google.Chrome/code_sign_clone_old").path,
                displayName: CNL10n.string("Google Chrome 签名临时克隆副本"),
                allocatedBytes: 793_400_000,
                expectedDeviceID: 1,
                expectedInode: 901_201,
                expectedMtimeSeconds: Int64(now.addingTimeInterval(-14_400).timeIntervalSince1970),
                expectedMtimeNanoseconds: 0,
                blockingProcessName: "Google Chrome",
                blockingPID: 4218,
                blockingBundleIdentifier: "com.google.Chrome",
                createdAt: now.addingTimeInterval(-1_200),
                ttlSeconds: 7 * 86_400,
                status: .queued,
                updatedAt: now.addingTimeInterval(-1_200)
            ),
            DeferredCleanupQueueItem(
                id: "defer_demo_playwright_cache",
                transactionID: "txn_demo_20261231_02",
                planID: nil,
                domain: .regenerableCache,
                path: home.appendingPathComponent("Library/Caches/ms-playwright/chromium-1240").path,
                displayName: CNL10n.string("Playwright 旧版 Chromium 浏览器缓存"),
                allocatedBytes: 394_000_000,
                expectedDeviceID: 1,
                expectedInode: 901_202,
                expectedMtimeSeconds: Int64(now.addingTimeInterval(-86_400 * 6).timeIntervalSince1970),
                expectedMtimeNanoseconds: 0,
                blockingProcessName: "Cursor Helper",
                blockingPID: 5892,
                blockingBundleIdentifier: "com.todesktop.230313mzl4w4u92",
                createdAt: now.addingTimeInterval(-5_400),
                ttlSeconds: 7 * 86_400,
                status: .queued,
                updatedAt: now.addingTimeInterval(-5_400)
            )
        ]
        let demoBundledSkillPath = "/Applications/CleanNest.app/Contents/Resources/AgentSkills/cleannest-autopilot"
        agentAutopilotSkillStatuses = [
            AgentAutopilotSkillTargetStatus(
                target: .codex,
                displayPath: AgentAutopilotSkillTargetKind.codex.relativeDirectoryDisplayPath,
                state: .linkedToCurrentApp(
                    symlinkPath: home.appendingPathComponent(".codex/skills/cleannest-autopilot").path,
                    targetPath: demoBundledSkillPath
                )
            ),
            AgentAutopilotSkillTargetStatus(
                target: .claude,
                displayPath: AgentAutopilotSkillTargetKind.claude.relativeDirectoryDisplayPath,
                state: .linkedToCurrentApp(
                    symlinkPath: home.appendingPathComponent(".claude/skills/cleannest-autopilot").path,
                    targetPath: demoBundledSkillPath
                )
            ),
            AgentAutopilotSkillTargetStatus(
                target: .sharedAgents,
                displayPath: AgentAutopilotSkillTargetKind.sharedAgents.relativeDirectoryDisplayPath,
                state: .notInstalled(
                    symlinkPath: home.appendingPathComponent(".agents/skills/cleannest-autopilot").path,
                    parentDetected: true
                )
            ),
            AgentAutopilotSkillTargetStatus(
                target: .antigravity,
                displayPath: AgentAutopilotSkillTargetKind.antigravity.relativeDirectoryDisplayPath,
                state: .notInstalled(
                    symlinkPath: home.appendingPathComponent(".gemini/antigravity/skills/cleannest-autopilot").path,
                    parentDetected: true
                )
            )
        ]
        pendingAgentOptimizationPlans = []
        activeAgentApprovalPlanID = nil
    }

    static func makeDemoPendingAgentOptimizationPlan(
        home: URL? = nil,
        now: Date = Date()
    ) -> PendingAgentOptimizationPlan {
        let home = home ?? AppStore.demoHome
        return PendingAgentOptimizationPlan(
            id: "plan_demo_tier1_20261231",
            snapshotID: "snap_demo_9a7c4e12",
            goalSummary: CNL10n.string("为即将启动的 32B 本地推理腾出 55 GB 空间，保留当前主力模型并优先走可回滚废纸篓"),
            createdAt: now.addingTimeInterval(-120),
            updatedAt: now.addingTimeInterval(-120),
            status: .pendingUserConfirmation,
            items: [
                PendingAgentOptimizationItem(
                    id: "item_demo_dormant_llama",
                    candidateToken: "cand_model_112233445566778899aabbcc",
                    domain: .dormantModelWeight,
                    consequence: .moveToTrash,
                    displayName: "Llama-3.3-70B-Instruct-4bit",
                    displayLocation: "~/.cache/huggingface/hub/models--mlx-community--Llama-3.3-70B-Instruct-4bit",
                    targetPath: home.appendingPathComponent(".cache/huggingface/hub/models--mlx-community--Llama-3.3-70B-Instruct-4bit").path,
                    modelFamilyKey: "llama-3.3-70b-instruct",
                    estimatedBytes: 41_200_000_000,
                    executionMode: .now,
                    rationale: CNL10n.string("最近 19 天未加载，且你上周已切换至 Qwen3.5-35B-A3B 作为主力推理模型；移入废纸篓后仍可随时一键原位还原。"),
                    expectedDeviceID: 1,
                    expectedInode: 441_001,
                    expectedMtimeSeconds: Int64(now.addingTimeInterval(-86_400 * 19).timeIntervalSince1970),
                    expectedMtimeNanoseconds: 0
                ),
                PendingAgentOptimizationItem(
                    id: "item_demo_merged_worktree",
                    candidateToken: "cand_worktree_aabbccddeeff001122334455",
                    domain: .staleWorktree,
                    consequence: .moveToTrash,
                    displayName: "feature/legacy-pipeline/.build",
                    displayLocation: "~/Workspaces/feature-legacy-pipeline/.build",
                    targetPath: home.appendingPathComponent("Workspaces/feature-legacy-pipeline/.build").path,
                    estimatedBytes: 6_840_000_000,
                    executionMode: .deferUntilUnlocked,
                    rationale: CNL10n.string("该功能分支 PR 已于 6 天前合入主干且工作区干净，但当前仍有构建索引器持有句柄，批准后将在进程退出后自动移入废纸篓。"),
                    expectedDeviceID: 1,
                    expectedInode: 441_002,
                    expectedMtimeSeconds: Int64(now.addingTimeInterval(-86_400 * 6).timeIntervalSince1970),
                    expectedMtimeNanoseconds: 0,
                    activeLocks: [
                        ProCandidateActiveLock(
                            processName: "sourcekit-lsp",
                            processID: 6120,
                            bundleIdentifier: nil,
                            openHandleCount: 3
                        )
                    ]
                ),
                PendingAgentOptimizationItem(
                    id: "item_demo_old_sim",
                    candidateToken: "cand_sim_ffeeddccbbaa998877665544",
                    domain: .simulatorRuntime,
                    consequence: .reDownloadRequired,
                    displayName: "iOS 17.4 Simulator Runtime",
                    displayLocation: "/Library/Developer/CoreSimulator/Images/iOS_17_4.dmg",
                    targetPath: nil,
                    estimatedBytes: 7_620_000_000,
                    executionMode: .now,
                    rationale: CNL10n.string("本机当前活跃工程均面向 iOS 18 SDK，该旧版模拟器镜像已 45 天未使用；移除后若未来需要回归需从 Xcode 重新下载。")
                )
            ]
        )
    }
}

/// Single source of truth for synthetic demo / snapshot telemetry.
///
/// Every demo surface (menu bar strip, main window, desktop NSPanel cards, live monitor popover,
/// thermal panel) derives its *current* reading from these values so one capture batch never shows
/// contradictory numbers (e.g. CPU 18% vs 41%, 42°C vs 57.8°C).
enum DemoTelemetryTruth {
    static let cpuPercent: Double = 24
    static let giB: Int64 = 1_073_741_824
    /// One demo machine: 64 GB unified memory (matches the memory sandbox, incidents and VRAM guard).
    static let memoryTotalBytes: Int64 = 64 * giB

    static func memorySandbox(capturedAt: Date) -> UnifiedMemorySandboxSnapshot {
        UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: memoryTotalBytes,
            wiredBytes: 6 * giB,
            compressedBytes: 3 * giB,
            processes: [
                MemorySandboxProcessInput(pid: 1120, name: "omlx", applicationName: "oMLX", physicalFootprintBytes: 11 * giB),
                MemorySandboxProcessInput(pid: 2410, name: "Claude", applicationName: "Claude", physicalFootprintBytes: 4 * giB),
                MemorySandboxProcessInput(pid: 5100, name: "OrbStack", applicationName: "OrbStack", physicalFootprintBytes: 6 * giB),
                MemorySandboxProcessInput(pid: 7001, name: "Xcode", applicationName: "Xcode", physicalFootprintBytes: 9 * giB)
            ],
            localModelPIDs: [1120],
            agentPIDs: [2410],
            swapUsedBytes: 1 * giB,
            swapTotalBytes: 8 * giB,
            pressureLevel: .normal,
            capturedAt: capturedAt
        )
    }

    /// Used unified memory, derived from the demo memory sandbox (single truth for every surface).
    static let memoryUsedBytes: Int64 = memorySandbox(capturedAt: Date(timeIntervalSince1970: 0)).totalUsedBytes
    static let memoryUsedPercent: Double = Double(memoryUsedBytes) / Double(memoryTotalBytes) * 100
    /// Matches the final bucket of the nominal thermal trajectory (`cpuProfile.last`).
    static let cpuCelsius: Double = 55.8
    static let gpuPercent: Double = 22
    /// Matches `fanProfile.last` and `fanSpeedsRPM[0]`.
    static let fanRPM: Double = 1_890
    static let networkDownloadBytesPerSecond: Double = 1_900_000
    static let networkUploadBytesPerSecond: Double = 180_000
    /// APFS free space on the startup volume (distinct from "reclaimable cleanup candidates").
    static let diskFreeBytes: Int64 = 148_000_000_000
}
