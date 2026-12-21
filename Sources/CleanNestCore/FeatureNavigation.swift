import Foundation

/// Navigation only: results never execute a cleanup, stop, or settings write.
public struct FeatureDestination: Identifiable, Equatable, Sendable {
    public let id: String
    public let page: String
    public let title: String
    public let detail: String
    public let symbol: String
    public let keywords: String
    public let settingsSection: CleanNestSettingsSection?
    public let proSegment: ProWorkbenchSegment?
    public let cleanupSegment: CleanupSpaceSegment?
    public let developerToolsSegment: DeveloperToolsSegment?
    public let scrollAnchor: String?
    public let badgeText: String?

    public init(
        id: String,
        page: String,
        title: String,
        detail: String,
        symbol: String,
        keywords: String,
        settingsSection: CleanNestSettingsSection?,
        proSegment: ProWorkbenchSegment? = nil,
        cleanupSegment: CleanupSpaceSegment? = nil,
        developerToolsSegment: DeveloperToolsSegment? = nil,
        scrollAnchor: String? = nil,
        badgeText: String? = nil
    ) {
        self.id = id
        self.page = page
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.keywords = keywords
        self.settingsSection = settingsSection
        self.proSegment = proSegment
        self.cleanupSegment = cleanupSegment
        self.developerToolsSegment = developerToolsSegment
        self.scrollAnchor = scrollAnchor
        self.badgeText = badgeText
    }

    public var resolvedRoute: NavigationRoute {
        if let proSegment {
            return NavigationRoute(
                destination: .proWorkbench,
                segment: .pro(proSegment),
                focus: scrollAnchor.map { .scrollAnchor($0) },
                origin: .commandPalette
            )
        }
        if let cleanupSegment {
            return NavigationRoute(
                destination: .cleanupSpace,
                segment: .cleanup(cleanupSegment),
                origin: .commandPalette
            )
        }
        if let developerToolsSegment {
            return NavigationRoute(
                destination: .developerTools,
                segment: .developerTools(developerToolsSegment),
                origin: .commandPalette
            )
        }
        return NavigationRouteResolver.resolve(
            legacyPageRawValue: page,
            settingsSection: settingsSection,
            origin: .commandPalette
        ) ?? NavigationRoute(destination: .overview, origin: .commandPalette)
    }
}

public enum FeatureDirectory {
    public static let destinations: [FeatureDestination] = [
        .init(id: "overview", page: "总览", title: "总览", detail: "首页 · 查看磁盘与内存余量、最紧急提醒和常用入口", symbol: "square.grid.2x2", keywords: "overview home cockpit 首页 驾驶舱 内存沙盘 zonglan", settingsSection: nil, badgeText: "只读"),
        .init(id: "activity", page: "活动记录", title: "记录与恢复", detail: "首页 · 查看清理账本、维护凭据、自动管理回执与放回操作", symbol: "clock.arrow.circlepath", keywords: "activity history log record recovery ledger 历史 日志 统计 记录 恢复 账本 放回", settingsSection: nil, badgeText: "只读"),
        .init(id: "pro-performance", page: "Pro 驾驶舱", title: "Pro · 性能与温控", detail: "Pro 工作台 · 模型装载预算、内存腾退预演、热功耗与 SMC 风扇控制", symbol: "speedometer", keywords: "pro cockpit llm turbo performance cooling thermal fan curve vram bandwidth budget 专业版 算力腾退 温控 风扇 曲线 模型装载预算 持续负载 性能", settingsSection: nil, proSegment: .performanceAndCooling, badgeText: "Pro"),
        .init(id: "pro-model-storage", page: "Pro 驾驶舱", title: "Pro · 模型空间与重复权重", detail: "Pro 工作台 · 同卷重复权重组预演、APFS 共享块去重与同卷空间计划", symbol: "circle.hexagongrid", keywords: "pro vault duplicate weights cow clonefile dedup lens model storage 重复权重 模型去重 模型空间 金库 透镜 共享块 同卷", settingsSection: nil, proSegment: .modelStorage, scrollAnchor: "pro-model-vault-duplicates", badgeText: "Pro"),
        .init(id: "pro-automation", page: "Pro 驾驶舱", title: "Pro · 自动管理", detail: "Pro 工作台 · 磁盘清理与后台进程独立策略预演、停用与执行记录", symbol: "shield.checkered", keywords: "pro autopilot automation guard policy 无人巡航 自动管理 熔断 策略", settingsSection: nil, proSegment: .automation, badgeText: "Pro"),
        .init(id: "pro-reports-team", page: "Pro 驾驶舱", title: "Pro · 报告与团队策略", detail: "Pro 工作台 · 7 日变化摘要、团队策略差异对照与导出图片", symbol: "doc.text.magnifyingglass", keywords: "pro rig card weekly report team policy diff 团队策略 策略对照 周报 报告 战绩名片 战绩卡", settingsSection: nil, proSegment: .reportsAndTeam, scrollAnchor: "pro-weekly-report-and-policy", badgeText: "Pro"),
        .init(id: "cleanup", page: "清理空间", title: "清理空间", detail: "空间 · 推荐与全部项目同页切换，先放废纸篓可恢复", symbol: "sparkles", keywords: "clean cache dmg zip screenshot duplicate qingli cold hot dormant rebuildable 清理垃圾 下载 图片 视频 音频 重复 重复文件 冷缓存 热缓存 休眠 可重建", settingsSection: nil, cleanupSegment: .allItems),
        .init(id: "space-advisor", page: "省空间推荐", title: "清理空间 · 推荐", detail: "空间 · 按七维扫描查看清理建议、受保护项与人工判断项", symbol: "sparkles.rectangle.stack", keywords: "space advisor save storage disk reclaim cold hot dormant rebuildable 省空间 节省 硬盘 瘦身 推荐 查看清理建议 一键省空间 冷缓存 热缓存 休眠 可重建", settingsSection: nil, cleanupSegment: .recommended),
        .init(id: "habits", page: "清理习惯", title: "清理空间 · 清理偏好", detail: "空间 · 管理保留偏好、试用规则与模型建议反馈（只改排序）", symbol: "slider.horizontal.3", keywords: "learning evolution preferences rules 清理习惯 清理偏好 学习 规则", settingsSection: nil, cleanupSegment: .preferences),
        .init(id: "disk", page: "磁盘浏览", title: "磁盘浏览", detail: "空间 · 按目录、应用、用途、大文件与系统数据查看占用去向", symbol: "chart.pie", keywords: "disk storage system data docker xcode pip npm 空间 硬盘 系统数据", settingsSection: nil, badgeText: "只读"),
        .init(id: "applications", page: "应用卸载", title: "应用卸载", detail: "空间 · 卸载不再使用的软件并核对私有与共享残留", symbol: "app.dashed", keywords: "uninstall apps leftover residue xiezai 删除软件 应用卸载 卸载残留", settingsSection: nil),
        .init(id: "containers", page: "容器与模拟器", title: "开发工具 · 容器与模拟器", detail: "空间 · 检查 Docker 虚拟盘与 Xcode 模拟器镜像占用", symbol: "shippingbox", keywords: "docker orbstack colima lima container vm buildkit simulator simctl dyld 容器 虚拟磁盘 镜像 模拟器 虚拟手机 开发工具", settingsSection: nil, developerToolsSegment: .containers),
        .init(id: "dev-tool-caches", page: "容器与模拟器", title: "开发工具 · 工具缓存", detail: "空间 · Git Worktree、uv、pnpm 等包管理器原生预演与缓存清理", symbol: "wrench.and.screwdriver", keywords: "dev tools native cache homebrew uv pnpm npm pip git worktree 配环境工具 工具缓存 开发工具", settingsSection: nil, developerToolsSegment: .toolCaches),
        .init(id: "runtime-processes", page: "孤儿与进程树", title: "进程与端口 · 后台进程", detail: "运行 · 按宿主区分后台进程、工作中与受管服务", symbol: "point.3.connected.trianglepath.dotted", keywords: "orphan mcp agent process tree reap playwright headless 孤儿 进程树 僵尸 回收 无头浏览器 运行控制 AI后台残留 后台进程", settingsSection: nil),
        .init(id: "port-radar", page: "端口与 Worktree", title: "进程与端口 · 端口与分支", detail: "运行 · 查清 3000/5173/8080 端口归属分支与局域网暴露", symbol: "dot.radiowaves.left.and.right", keywords: "port listen tcp socket git worktree localhost 3000 5173 8000 8080 11434 端口 监听 冲突 分支 局域网 雷达 预览端口", settingsSection: nil, badgeText: "只读"),
        .init(id: "models", page: "本地模型", title: "本地模型", detail: "运行 · 发现并管理本地模型运行服务、连接测速与磁盘模型文件", symbol: "rectangle.stack.badge.play", keywords: "mlx omlx ollama lm studio qwen gemma runtime server 模型服务 本地模型 运行中心 端口 停止 启动", settingsSection: nil),
        .init(id: "agents", page: "Agent 工作区", title: "AI 助手", detail: "运行 · 按助手查看占用、可选范围、活跃锁与恢复点", symbol: "folder.badge.gearshape", keywords: "codex claude pi kimi hermes openclaw agent workbuddy trae ade context tax token prompt skill drift ci preflight 恢复 备份 编程助手 AI助手 工作区 上下文用量 上下文税 技能漂移 自动化预检 CI 浪费", settingsSection: nil),
        .init(id: "status", page: "系统状态", title: "系统状态", detail: "系统 · 实时监测、内存进程、趋势与告警、设备硬件寿命", symbol: "waveform.path.ecg", keywords: "cpu gpu ram memory fan temperature battery network monitor device hardware 内存 温度 风扇 电池 网络 异常快照 黑匣子 设备信息", settingsSection: nil, badgeText: "只读"),
        .init(id: "dev-doctor", page: "新机与开发体检", title: "体检与修复 · 电脑体检", detail: "系统 · 检查老旧转译软件、失效启动项与命令行环境", symbol: "stethoscope", keywords: "doctor rosetta intel arm64 mach-o launchagent plist path symlink deep audit 127 电脑体检 新机体检 深度体检 架构 断链 启动项", settingsSection: nil, badgeText: "只读"),
        .init(id: "maintenance", page: "系统维护", title: "体检与修复 · 系统修复", detail: "系统 · 先只读预检再独立确认，修复预览、访达或程序坞异常", symbol: "wrench.and.screwdriver", keywords: "repair maintenance fix controlcenter quicklook finder dock 重启 维护 系统修复 快速查看 控制中心", settingsSection: nil),
        .init(id: "settings", page: "设置", title: "设置", detail: "设置 · 常规与更新、菜单栏与桌面、扫描与隐私、AI 分析与命令行", symbol: "gearshape", keywords: "settings preferences language update version about license reset 设置 语言 常规 偏好", settingsSection: nil, badgeText: "设置"),
        .init(id: "settings-general", page: "设置", title: "设置 · 常规与更新", detail: "设置 · 外观、连接摘要、许可与温控交还入口、更新与恢复默认", symbol: "gearshape.2", keywords: "settings preferences language update version about license reset 设置 语言 常规 更新 关于 许可 恢复默认", settingsSection: .general, badgeText: "设置"),
        .init(id: "settings-menubar-desktop", page: "设置", title: "设置 · 菜单栏与桌面", detail: "设置 · 菜单栏指标、独立模型图标、桌面卡片与系统小组件", symbol: "menubar.rectangle", keywords: "menubar alerts threshold widget desktop hud panel card widgetkit 菜单栏 状态栏 告警 阈值 桌面卡片 桌面小组件 小组件 轻卡片 模型图标", settingsSection: .menuBar, badgeText: "设置"),
        .init(id: "settings-privacy", page: "设置", title: "设置 · 扫描与隐私", detail: "设置 · 完全磁盘访问检测、扫描范围与媒体开关", symbol: "lock.shield", keywords: "privacy permission access 权限 授权 完全磁盘 扫描范围 隐私", settingsSection: .scanAndPrivacy, badgeText: "设置"),
        .init(id: "settings-ai", page: "设置", title: "设置 · AI 分析", detail: "设置 · 选择分析模型、连接检测与手动服务地址", symbol: "brain.head.profile", keywords: "AI endpoint api connection omlx analysis model 模型 地址 端口 连接测试 AI分析 本机AI", settingsSection: .localAI, badgeText: "设置"),
        .init(id: "settings-history", page: "设置", title: "设置 · 历史数据", detail: "设置 · 采样保留期限、指标存储与异常快照管理", symbol: "clock", keywords: "retention storage history incident 历史 保留 异常快照 历史数据", settingsSection: .historyAndStorage, badgeText: "设置"),
        .init(id: "settings-cli-mcp", page: "设置", title: "设置 · 命令行与 MCP", detail: "设置 · 只读命令行 cleannest 与 AI 客户端 MCP 接入", symbol: "terminal", keywords: "advanced mcp cli cleannest terminal json 高级 客户端 命令行", settingsSection: .advanced, badgeText: "设置")
    ]

    public static func search(_ query: String) -> [FeatureDestination] {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !terms.isEmpty else { return destinations }
        let phrase = terms.joined(separator: " ")
        func relevance(_ item: FeatureDestination) -> Int {
            if item.title.localizedCaseInsensitiveCompare(phrase) == .orderedSame { return 0 }
            let isSubpage = item.title.contains(" · ")
            if item.title.localizedStandardContains(phrase) { return isSubpage ? 2 : 1 }
            if terms.allSatisfy({ item.title.localizedStandardContains($0) }) { return isSubpage ? 3 : 2 }
            if item.detail.localizedStandardContains(phrase) { return 4 }
            return 5
        }
        return destinations.enumerated().filter { _, item in
            let text = [item.title, item.detail, item.keywords].joined(separator: " ")
            return terms.allSatisfy { text.localizedStandardContains($0) }
        }.sorted { lhs, rhs in
            let a = relevance(lhs.element), b = relevance(rhs.element)
            return a == b ? lhs.offset < rhs.offset : a < b
        }.map(\.element)
    }
}

/// Bounded per-window history. Revisiting the current page is not a new entry;
/// a new visit after Back discards only forward navigation, never app data.
public struct PageNavigationHistory: Equatable, Sendable {
    public private(set) var pages: [String]
    public private(set) var index: Int
    public var current: String { pages[index] }
    public var canGoBack: Bool { index > 0 }
    public var canGoForward: Bool { index + 1 < pages.count }

    public init(initial: String) { pages = [initial]; index = 0 }

    public mutating func visit(_ page: String) {
        guard page != current else { return }
        pages = Array(pages.prefix(index + 1))
        pages.append(page)
        if pages.count > 40 { pages.removeFirst(pages.count - 40) }
        index = pages.count - 1
    }

    public mutating func back() -> String? {
        guard canGoBack else { return nil }
        index -= 1
        return current
    }

    public mutating func forward() -> String? {
        guard canGoForward else { return nil }
        index += 1
        return current
    }
}

/// Strictly read-only categories searchable in the ⌘K command palette.
public enum CommandPaletteEntityKind: String, CaseIterable, Codable, Equatable, Sendable {
    case featurePage
    case installedApplication
    case localModelEntry
    case detectedAgent
    case systemDataCategory

    public var displayName: String {
        switch self {
        case .featurePage: return "功能与设置"
        case .installedApplication: return "已安装 App"
        case .localModelEntry: return "模型文件"
        case .detectedAgent: return "AI 助手"
        case .systemDataCategory: return "系统数据"
        }
    }

    var tieBreakOrder: Int {
        switch self {
        case .featurePage: return 0
        case .installedApplication: return 1
        case .localModelEntry: return 2
        case .detectedAgent: return 3
        case .systemDataCategory: return 4
        }
    }
}

/// Read-only navigation destination. None of these cases execute deletion,
/// uninstall, cleanup, or service start/stop actions.
public enum CommandPaletteTarget: Equatable, Sendable {
    case featurePage(page: String, settingsSection: CleanNestSettingsSection?)
    case exactRoute(NavigationRoute)
    case installedApplication(applicationID: String)
    case localModelEntry(entryID: String, displayName: String)
    case detectedAgent(provider: AgentWorkspaceProvider)
    case systemDataCategory(locationID: String, queryText: String)

    /// Invariant: command palette targets are strictly read-only navigation.
    public var isReadOnlyNavigation: Bool { true }

    public var resolvedRoute: NavigationRoute {
        switch self {
        case .exactRoute(let route):
            return route
        default:
            return NavigationRouteResolver.resolve(commandPaletteTarget: self, origin: .commandPalette)
        }
    }
}

public struct CommandPaletteItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let kind: CommandPaletteEntityKind
    public let title: String
    public let subtitle: String
    public let trailingBadge: String?
    public let symbol: String
    public let keywords: String
    public let sortBytes: Int64
    public let target: CommandPaletteTarget

    public var isReadOnlyNavigation: Bool { target.isReadOnlyNavigation }

    public init(
        id: String,
        kind: CommandPaletteEntityKind,
        title: String,
        subtitle: String,
        trailingBadge: String? = nil,
        symbol: String,
        keywords: String,
        sortBytes: Int64 = 0,
        target: CommandPaletteTarget
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.trailingBadge = trailingBadge
        self.symbol = symbol
        self.keywords = keywords
        self.sortBytes = sortBytes
        self.target = target
    }
}

/// Snapshot of already-loaded in-memory entities for zero-I/O ⌘K search.
public struct CommandPaletteEntityIndex: Equatable, Sendable {
    public struct AgentEntry: Equatable, Sendable {
        public let provider: AgentWorkspaceProvider
        public let allocatedBytes: Int64

        public init(provider: AgentWorkspaceProvider, allocatedBytes: Int64) {
            self.provider = provider
            self.allocatedBytes = max(0, allocatedBytes)
        }
    }

    public let applications: [InstalledApplication]
    public let localModelEntries: [LocalModelStorageEntry]
    public let detectedAgents: [AgentWorkspaceAgentSnapshot]
    public let cachedAgentSummary: AgentWorkspaceSummary?
    public let systemDataItems: [SystemDataItem]

    /// Uses live detected agents when present; falls back to lightweight in-memory
    /// `cachedAgentSummary` (zero disk I/O) after heavy workspace details are released.
    public var effectiveAgentEntries: [AgentEntry] {
        var seen = Set<AgentWorkspaceProvider>()
        let liveDetected = detectedAgents.filter(\.detected)
        if !liveDetected.isEmpty {
            return liveDetected.compactMap { agent in
                guard seen.insert(agent.provider).inserted else { return nil }
                return AgentEntry(provider: agent.provider, allocatedBytes: agent.allocatedBytes)
            }
        }
        guard let cachedAgentSummary else { return [] }
        return cachedAgentSummary.providers.compactMap { summary in
            guard seen.insert(summary.provider).inserted else { return nil }
            return AgentEntry(provider: summary.provider, allocatedBytes: summary.allocatedBytes)
        }
    }

    public var loadedEntityCount: Int {
        applications.count + localModelEntries.count + effectiveAgentEntries.count + systemDataItems.count
    }

    public var isEmpty: Bool { loadedEntityCount == 0 }

    public init(
        applications: [InstalledApplication] = [],
        localModelEntries: [LocalModelStorageEntry] = [],
        detectedAgents: [AgentWorkspaceAgentSnapshot] = [],
        cachedAgentSummary: AgentWorkspaceSummary? = nil,
        systemDataItems: [SystemDataItem] = []
    ) {
        self.applications = applications
        self.localModelEntries = localModelEntries
        self.detectedAgents = detectedAgents
        self.cachedAgentSummary = cachedAgentSummary
        self.systemDataItems = systemDataItems
    }
}

public enum CommandPaletteKeyAction: Equatable, Sendable {
    case moveUp
    case moveDown
    case confirm
}

public enum CommandPaletteKeyPolicy {
    public static let upArrowKeyCode: UInt16 = 126
    public static let downArrowKeyCode: UInt16 = 125
    public static let returnKeyCode: UInt16 = 36
    public static let keypadEnterKeyCode: UInt16 = 76

    /// Decides whether a keyDown event should drive ⌘K palette navigation.
    /// Passes events through to AppKit/IME whenever the event is outside the active key window,
    /// has modifier keys held, or the focused text field has active IME marked text (CJK composition).
    public static func action(
        keyCode: UInt16,
        hasBlockingModifiers: Bool,
        isKeyWindow: Bool,
        hasMarkedText: Bool
    ) -> CommandPaletteKeyAction? {
        guard isKeyWindow, !hasBlockingModifiers, !hasMarkedText else {
            return nil
        }
        switch keyCode {
        case upArrowKeyCode:
            return .moveUp
        case downArrowKeyCode:
            return .moveDown
        case returnKeyCode, keypadEnterKeyCode:
            return .confirm
        default:
            return nil
        }
    }
}

public enum CommandPaletteSelection {
    public static func clamped(_ index: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return max(0, min(count - 1, index))
    }

    public static func move(current: Int, delta: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return max(0, min(count - 1, current + delta))
    }

    /// Moves selection within an ordered list of row IDs.
    /// When `currentID` is `nil` or no longer present (e.g. after a fresh scan completes),
    /// moving down picks the first row and moving up picks the last row.
    public static func moveID(currentID: String?, delta: Int, in ids: [String]) -> String? {
        guard !ids.isEmpty else { return nil }
        if let currentID, let currentIndex = ids.firstIndex(of: currentID) {
            let nextIndex = move(current: currentIndex, delta: delta, count: ids.count)
            return ids[nextIndex]
        }
        return delta >= 0 ? ids.first : ids.last
    }
}

public enum CommandPaletteSearch {
    public static func search(
        _ query: String,
        index: CommandPaletteEntityIndex = CommandPaletteEntityIndex(),
        maxEntityResultsPerKind: Int = 8
    ) -> [CommandPaletteItem] {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let featureItems = FeatureDirectory.destinations.map { destination in
            let target: CommandPaletteTarget
            if destination.proSegment != nil
                || destination.cleanupSegment != nil
                || destination.developerToolsSegment != nil
                || destination.scrollAnchor != nil {
                target = .exactRoute(destination.resolvedRoute)
            } else {
                target = .featurePage(page: destination.page, settingsSection: destination.settingsSection)
            }
            return CommandPaletteItem(
                id: "feature:\(destination.id)",
                kind: .featurePage,
                title: destination.title,
                subtitle: destination.detail,
                trailingBadge: destination.badgeText,
                symbol: destination.symbol,
                keywords: destination.keywords,
                sortBytes: 0,
                target: target
            )
        }
        guard !terms.isEmpty else {
            return featureItems
        }

        let phrase = terms.joined(separator: " ")

        func relevance(_ item: CommandPaletteItem) -> Int {
            if item.title.localizedCaseInsensitiveCompare(phrase) == .orderedSame { return 0 }
            if item.title.range(of: phrase, options: [.caseInsensitive, .anchored, .diacriticInsensitive]) != nil {
                return 1
            }
            if item.title.localizedStandardContains(phrase) { return 2 }
            if terms.allSatisfy({ item.title.localizedStandardContains($0) }) { return 3 }
            if item.subtitle.localizedStandardContains(phrase) { return 4 }
            return 5
        }

        func matches(_ item: CommandPaletteItem) -> Bool {
            let haystack = [item.title, item.subtitle, item.keywords].joined(separator: " ")
            return terms.allSatisfy { haystack.localizedStandardContains($0) }
        }

        let appItems: [CommandPaletteItem] = index.applications.map { app in
            let bundleSubtitle = app.bundleIdentifier ?? app.url.lastPathComponent
            return CommandPaletteItem(
                id: "app:\(app.id)",
                kind: .installedApplication,
                title: app.name,
                subtitle: bundleSubtitle,
                trailingBadge: CleanNestFormatting.bytes(app.allocatedBytes),
                symbol: "app.dashed",
                keywords: [app.name, bundleSubtitle, app.url.path, "app application 应用 卸载"].joined(separator: " "),
                sortBytes: app.allocatedBytes,
                target: .installedApplication(applicationID: app.id)
            )
        }

        let modelItems: [CommandPaletteItem] = index.localModelEntries.map { entry in
            let quantPart = entry.quantization.map { " · \($0)" } ?? ""
            let subtitle = "\(entry.source.displayName)\(quantPart)"
            let displayBytes = entry.exclusiveBytes > 0 ? entry.exclusiveBytes : entry.logicalBytes
            return CommandPaletteItem(
                id: "model:\(entry.id)",
                kind: .localModelEntry,
                title: entry.displayName,
                subtitle: subtitle,
                trailingBadge: CleanNestFormatting.bytes(displayBytes),
                symbol: "cube.transparent",
                keywords: [
                    entry.displayName,
                    entry.source.displayName,
                    entry.format.displayName,
                    entry.quantization ?? "",
                    entry.ollamaTag ?? "",
                    entry.huggingFaceRepoID ?? "",
                    entry.displayLocation,
                    "model weight llm 本地模型"
                ].joined(separator: " "),
                sortBytes: displayBytes,
                target: .localModelEntry(entryID: entry.id, displayName: entry.displayName)
            )
        }

        let agentItems: [CommandPaletteItem] = index.effectiveAgentEntries.map { agent in
            CommandPaletteItem(
                id: "agent:\(agent.provider.rawValue)",
                kind: .detectedAgent,
                title: agent.provider.displayName,
                subtitle: "Agent 工作区",
                trailingBadge: CleanNestFormatting.bytes(agent.allocatedBytes),
                symbol: "folder.badge.gearshape",
                keywords: [
                    agent.provider.displayName,
                    agent.provider.rawValue,
                    "agent workspace 编程助手"
                ].joined(separator: " "),
                sortBytes: agent.allocatedBytes,
                target: .detectedAgent(provider: agent.provider)
            )
        }

        let systemDataItems: [CommandPaletteItem] = index.systemDataItems.map { item in
            let badge = item.allocatedBytes.map(CleanNestFormatting.bytes) ?? item.status.label
            return CommandPaletteItem(
                id: "sysdata:\(item.id)",
                kind: .systemDataCategory,
                title: item.location.name,
                subtitle: "\(item.location.owner) · \(item.location.relativePath)",
                trailingBadge: badge,
                symbol: "internaldrive",
                keywords: [
                    item.location.name,
                    item.location.owner,
                    item.location.relativePath,
                    item.location.purpose,
                    "system data 系统数据"
                ].joined(separator: " "),
                sortBytes: item.allocatedBytes ?? 0,
                target: .systemDataCategory(locationID: item.id, queryText: item.location.name)
            )
        }

        func ranked(_ source: [CommandPaletteItem], limit: Int?) -> [(item: CommandPaletteItem, score: Int, offset: Int)] {
            let filtered = source.enumerated()
                .filter { matches($0.element) }
                .map { (item: $0.element, score: relevance($0.element), offset: $0.offset) }
                .sorted { lhs, rhs in
                    if lhs.score != rhs.score { return lhs.score < rhs.score }
                    if lhs.item.sortBytes != rhs.item.sortBytes { return lhs.item.sortBytes > rhs.item.sortBytes }
                    if lhs.item.title != rhs.item.title {
                        return lhs.item.title.localizedCaseInsensitiveCompare(rhs.item.title) == .orderedAscending
                    }
                    return lhs.offset < rhs.offset
                }
            if let limit {
                return Array(filtered.prefix(limit))
            }
            return filtered
        }

        let combined = ranked(featureItems, limit: nil)
            + ranked(appItems, limit: maxEntityResultsPerKind)
            + ranked(modelItems, limit: maxEntityResultsPerKind)
            + ranked(agentItems, limit: maxEntityResultsPerKind)
            + ranked(systemDataItems, limit: maxEntityResultsPerKind)

        return combined.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score < rhs.score }
            if lhs.item.kind.tieBreakOrder != rhs.item.kind.tieBreakOrder {
                return lhs.item.kind.tieBreakOrder < rhs.item.kind.tieBreakOrder
            }
            if lhs.item.sortBytes != rhs.item.sortBytes {
                return lhs.item.sortBytes > rhs.item.sortBytes
            }
            return lhs.offset < rhs.offset
        }.map(\.item)
    }
}
