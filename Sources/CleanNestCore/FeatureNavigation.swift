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

    public var resolvedRoute: NavigationRoute {
        NavigationRouteResolver.resolve(
            legacyPageRawValue: page,
            settingsSection: settingsSection,
            origin: .commandPalette
        ) ?? NavigationRoute(destination: .overview, origin: .commandPalette)
    }
}

public enum FeatureDirectory {
    public static let destinations: [FeatureDestination] = [
        .init(id: "overview", page: "总览", title: "总览", detail: "一眼看清电脑空间、内存余量和需要留意的提醒", symbol: "square.grid.2x2", keywords: "overview home cockpit 首页 驾驶舱 内存沙盘 zonglan", settingsSection: nil),
        .init(id: "runtime-processes", page: "孤儿与进程树", title: "AI 后台残留检查", detail: "关掉 AI 或编辑器后忘退出的后台工具与浏览器残留，一键清理腾内存", symbol: "point.3.connected.trianglepath.dotted", keywords: "orphan mcp agent process tree reap playwright headless 孤儿 进程树 僵尸 回收 无头浏览器 运行控制 后台残留", settingsSection: nil),
        .init(id: "port-radar", page: "端口与 Worktree", title: "预览端口与项目分支", detail: "查清 3000/5173/8080 预览网页是哪个 AI 分支启动的，以及同 Wi-Fi 是否可见", symbol: "dot.radiowaves.left.and.right", keywords: "port listen tcp socket git worktree localhost 3000 5173 8000 8080 11434 端口 监听 冲突 分支 局域网 雷达 预览", settingsSection: nil),
        .init(id: "cleanup", page: "清理空间", title: "清理空间", detail: "缓存、旧安装包、截图、视频与重复文件（先放废纸篓）", symbol: "sparkles", keywords: "clean cache dmg zip screenshot duplicate qingli cold hot dormant rebuildable 清理垃圾 下载 图片 视频 音频 重复 冷缓存 热缓存 休眠 可重建", settingsSection: nil),
        .init(id: "containers", page: "容器与模拟器", title: "容器与虚拟手机", detail: "看清 Docker 虚拟硬盘和 Xcode 虚拟 iPhone 系统包占了多少空间，一键清理", symbol: "shippingbox", keywords: "docker orbstack colima lima container vm buildkit simulator simctl dyld 容器 虚拟磁盘 镜像 模拟器 稀疏 虚拟手机", settingsSection: nil),
        .init(id: "applications", page: "应用卸载", title: "应用卸载", detail: "卸载不再使用的软件，顺带清掉它留下的残留文件", symbol: "app.dashed", keywords: "uninstall apps xiezai 删除软件", settingsSection: nil),
        .init(id: "disk", page: "磁盘浏览", title: "磁盘浏览", detail: "免复杂授权，按文件夹大小直接找出是谁吃光了硬盘", symbol: "chart.pie", keywords: "disk storage system data docker xcode pip npm 空间 硬盘 c盘", settingsSection: nil),
        .init(id: "dev-doctor", page: "新机与开发体检", title: "电脑与环境体检", detail: "检查拖慢电脑的老旧软件、卸载残留的开机自启项，以及电池和硬盘健康度", symbol: "stethoscope", keywords: "doctor rosetta intel arm64 mach-o launchagent plist path symlink battery smart ssd deep audit 127 ghost residue cold weight 体检 新机 架构 电池 寿命 断链 深度体检 失效定时任务 退出码 残余 冷权重", settingsSection: nil),
        .init(id: "status", page: "系统状态", title: "系统状态", detail: "实时温度风扇、吃内存大户排行、设备信息与异常告警记录", symbol: "waveform.path.ecg", keywords: "cpu gpu ram memory fan temperature battery network monitor 内存 温度 风扇 电池 网络 黑匣子", settingsSection: nil),
        .init(id: "space-advisor", page: "省空间推荐", title: "省空间一键诊断", detail: "用大白话帮你回忆以前 AI 和开发留下的大文件是干啥的，能清的本页一键搞定", symbol: "sparkles.rectangle.stack", keywords: "space advisor save storage disk reclaim cold hot dormant rebuildable 省空间 节省 硬盘 瘦身 推荐 一键扫描 释放 冷缓存 热缓存 休眠 可重建", settingsSection: nil),
        .init(id: "maintenance", page: "系统维护", title: "系统维护", detail: "先诊断再确认，处理空格预览卡死、访达、程序坞或控制中心显示异常", symbol: "wrench.and.screwdriver", keywords: "repair maintenance fix controlcenter 重启 维护 图标 快速查看 控制中心", settingsSection: nil),
        .init(id: "agents", page: "Agent 工作区", title: "AI 助手工作区", detail: "看看装过的各款 AI 编程助手占了多少空间，保留聊天和账号安全瘦身", symbol: "folder.badge.gearshape", keywords: "codex claude pi kimi hermes openclaw agent workbuddy trae ade context tax token prompt skill drift frontmatter automation precheck ci workflow 恢复 备份 编程助手 AI助手 上下文税 技能漂移 自动化预检 CI 浪费 效能", settingsSection: nil),
        .init(id: "models", page: "本地模型", title: "本地模型", detail: "发现、启停模型服务并查看守护进程", symbol: "rectangle.stack.badge.play", keywords: "mlx omlx ollama lm studio qwen gemma 模型 服务 内网 端口 停止 启动", settingsSection: nil),
        .init(id: "habits", page: "清理习惯", title: "清理习惯", detail: "管理保留偏好与待确认建议", symbol: "sparkles.rectangle.stack", keywords: "learning evolution preferences rules 习惯 学习 规则", settingsSection: nil),
        .init(id: "activity", page: "活动记录", title: "活动记录", detail: "操作结果、累计统计和失败详情", symbol: "clock.arrow.circlepath", keywords: "activity history log record 历史 日志 统计 记录", settingsSection: nil),
        .init(id: "desktop-widgets", page: "桌面小组件", title: "桌面小组件", detail: "配置桌面轻卡片 HUD、快照刷新与 WidgetKit 状态", symbol: "rectangle.3.group", keywords: "widget desktop hud panel card widgetkit 小组件 桌面 轻卡片 悬浮", settingsSection: nil),
        .init(id: "pro-cockpit", page: "Pro 驾驶舱", title: "Pro 驾驶舱", detail: "LLM Turbo 算力腾退、APFS 模型无损去重、无人巡航、AI 战绩名片与团队策略", symbol: "bolt.shield", keywords: "pro cockpit llm turbo silicon bandwidth vram model vault cow clonefile dedup lens autopilot rig card weekly report team policy cn1 专业版 驾驶舱 算力腾退 带宽 空间透镜 模型去重 无人巡航 战绩卡 团队策略 离线许可", settingsSection: nil),
        .init(id: "settings", page: "设置", title: "设置", detail: "连接、扫描范围、语言与应用设置", symbol: "gearshape", keywords: "settings preferences language 设置 语言", settingsSection: nil),
        .init(id: "permissions", page: "设置", title: "文件访问与扫描范围", detail: "设置 · 访问检测、媒体和重复文件开关", symbol: "lock.shield", keywords: "privacy permission access 权限 授权 完全磁盘 扫描范围 隐私", settingsSection: .scanAndPrivacy),
        .init(id: "menubar", page: "设置", title: "菜单栏与告警", detail: "设置 · 指标、刷新频率与异常阈值", symbol: "menubar.rectangle", keywords: "menubar alerts threshold 菜单栏 状态栏 告警 阈值", settingsSection: .menuBar),
        .init(id: "ai", page: "设置", title: "AI 连接设置", detail: "设置 · 本机模型地址、模型名和连接测试", symbol: "brain.head.profile", keywords: "AI endpoint api connection omlx 连接测试 地址 端口 id", settingsSection: .localAI),
        .init(id: "history-settings", page: "设置", title: "历史与存储设置", detail: "设置 · 采样保留期限与记录管理", symbol: "clock", keywords: "retention storage history 历史 保留 清空", settingsSection: .historyAndStorage),
        .init(id: "mcp", page: "设置", title: "只读 CLI 与 MCP", detail: "设置 · 命令行工具 cleannest 与 AI 客户端只读接口", symbol: "terminal", keywords: "advanced mcp cli cleannest terminal json 高级 客户端 命令行", settingsSection: .advanced),
        .init(id: "about", page: "设置", title: "关于与更新", detail: "设置 · 当前版本和检查更新", symbol: "info.circle", keywords: "update version about release 更新 版本 升级", settingsSection: .about),
        .init(id: "thermal", page: "设置", title: "温控与许可", detail: "设置 · 离线许可、风扇曲线与热护航", symbol: "fan", keywords: "thermal fan curve license autopilot rpm 温控 风扇 许可 曲线 转速 热护航", settingsSection: .thermal)
    ]

    public static func search(_ query: String) -> [FeatureDestination] {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !terms.isEmpty else { return destinations }
        let phrase = terms.joined(separator: " ")
        func relevance(_ item: FeatureDestination) -> Int {
            if item.title.localizedCaseInsensitiveCompare(phrase) == .orderedSame { return 0 }
            if item.title.localizedStandardContains(phrase) { return 1 }
            if terms.allSatisfy({ item.title.localizedStandardContains($0) }) { return 2 }
            if item.detail.localizedStandardContains(phrase) { return 3 }
            return 4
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
        case .featurePage: return "功能页面"
        case .installedApplication: return "已安装 App"
        case .localModelEntry: return "本地模型"
        case .detectedAgent: return "Agent 工作区"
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
    case installedApplication(applicationID: String)
    case localModelEntry(entryID: String, displayName: String)
    case detectedAgent(provider: AgentWorkspaceProvider)
    case systemDataCategory(locationID: String, queryText: String)

    /// Invariant: command palette targets are strictly read-only navigation.
    public var isReadOnlyNavigation: Bool { true }

    public var resolvedRoute: NavigationRoute {
        NavigationRouteResolver.resolve(commandPaletteTarget: self, origin: .commandPalette)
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
            CommandPaletteItem(
                id: "feature:\(destination.id)",
                kind: .featurePage,
                title: destination.title,
                subtitle: destination.detail,
                trailingBadge: nil,
                symbol: destination.symbol,
                keywords: destination.keywords,
                sortBytes: 0,
                target: .featurePage(page: destination.page, settingsSection: destination.settingsSection)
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
