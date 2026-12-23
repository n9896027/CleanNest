import Foundation
import CleanNestCore

enum PrimaryWorkspace: String, CaseIterable, Identifiable {
    case home = "首页"
    case pro = "Pro 工作台"
    case storage = "空间"
    case runtime = "运行"
    case system = "系统"
    case settings = "设置"

    var id: String { rawValue }
    var displayName: String {
        CNL10n.string(rawValue)
    }

    var subtitle: String {
        switch self {
        case .home: return CNL10n.string("总览与记录恢复")
        case .pro: return CNL10n.string("性能温控、模型空间与自动管理")
        case .storage: return CNL10n.string("清理、磁盘、应用卸载与开发工具")
        case .runtime: return CNL10n.string("进程与端口、本地模型与 AI 助手")
        case .system: return CNL10n.string("系统状态、电脑体检与修复")
        case .settings: return CNL10n.string("偏好、常驻与连接设置")
        }
    }

    var symbol: String {
        switch self {
        case .home: return "gauge.with.dots.needle.67percent"
        case .pro: return "dial.high"
        case .storage: return "internaldrive"
        case .runtime: return "cpu"
        case .system: return "heart.text.square"
        case .settings: return "gearshape"
        }
    }

    /// Canonical routable pages displayed inside each workspace (13 destinations across 6 workspaces).
    var subItems: [SidebarItem] {
        switch self {
        case .home:
            return [.overview, .activity]
        case .pro:
            return [.proCockpit]
        case .storage:
            return [.cleanup, .analyze, .applications, .containersAndSimulators]
        case .runtime:
            return [.runtimeProcesses, .models, .agentWorkspace]
        case .system:
            return [.status, .devDoctor]
        case .settings:
            return [.settings]
        }
    }

    var defaultSubItem: SidebarItem {
        subItems.first ?? .overview
    }

    /// Ordered sidebar primary workspaces (excluding bottom-pinned settings).
    static let primaryWorkspaces: [PrimaryWorkspace] = [
        .home,
        .pro,
        .storage,
        .runtime,
        .system
    ]

    /// Stable keyboard shortcut number decoupled from sidebar display ordering:
    /// ⌘1 Overview (Home), ⌘2 Runtime, ⌘3 Storage, ⌘4 System, ⌘5 History & Recovery, ⌘6 Pro Workbench, ⌘, Settings.
    var shortcutNumber: Int? {
        switch self {
        case .home: return 1
        case .runtime: return 2
        case .storage: return 3
        case .system: return 4
        case .pro: return 6
        case .settings: return nil
        }
    }

    var shortcutHintText: String {
        if let number = shortcutNumber {
            return "⌘\(number)"
        }
        return self == .settings ? "⌘," : ""
    }

    var targetWorkspace: CleanNestTargetWorkspace {
        switch self {
        case .home: return .home
        case .pro: return .proWorkbench
        case .storage: return .storage
        case .runtime: return .runtime
        case .system: return .system
        case .settings: return .settings
        }
    }

    init(targetWorkspace: CleanNestTargetWorkspace) {
        switch targetWorkspace {
        case .home: self = .home
        case .proWorkbench: self = .pro
        case .storage: self = .storage
        case .runtime: self = .runtime
        case .system: self = .system
        case .settings: self = .settings
        }
    }
}

enum ProCockpitSection: String, CaseIterable, Identifiable {
    case turboAndTelemetry = "turbo"
    case modelVaultLens = "vault"
    case autopilotGuard = "autopilot"
    case rigCardAndPolicy = "card"

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .turboAndTelemetry: return "性能与温控"
        case .modelVaultLens: return "模型空间"
        case .autopilotGuard: return "自动管理"
        case .rigCardAndPolicy: return "报告与团队"
        }
    }

    var symbol: String {
        switch self {
        case .turboAndTelemetry: return "speedometer"
        case .modelVaultLens: return "circle.hexagongrid"
        case .autopilotGuard: return "shield.checkered"
        case .rigCardAndPolicy: return "doc.text.magnifyingglass"
        }
    }

    var workbenchSegment: ProWorkbenchSegment {
        switch self {
        case .turboAndTelemetry: return .performanceAndCooling
        case .modelVaultLens: return .modelStorage
        case .autopilotGuard: return .automation
        case .rigCardAndPolicy: return .reportsAndTeam
        }
    }

    init(workbenchSegment: ProWorkbenchSegment) {
        switch workbenchSegment {
        case .performanceAndCooling: self = .turboAndTelemetry
        case .modelStorage: self = .modelVaultLens
        case .automation: self = .autopilotGuard
        case .reportsAndTeam: self = .rigCardAndPolicy
        }
    }
}

enum SidebarItem: String, CaseIterable, Identifiable {
    case overview = "总览"
    case runtimeProcesses = "孤儿与进程树"
    case portRadar = "端口与 Worktree"
    case cleanup = "清理空间"
    case spaceAdvisor = "省空间推荐"
    case containersAndSimulators = "容器与模拟器"
    case applications = "应用卸载"
    case analyze = "磁盘浏览"
    case devDoctor = "新机与开发体检"
    case status = "系统状态"
    case maintenance = "系统维护"
    case agentWorkspace = "Agent 工作区"
    case models = "本地模型"
    case evolution = "清理习惯"
    case activity = "活动记录"
    case desktopWidgets = "桌面小组件"
    case proCockpit = "Pro 驾驶舱"
    case settings = "设置"

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .runtimeProcesses: return CNL10n.string("进程与端口")
        case .portRadar: return CNL10n.string("端口与分支")
        case .containersAndSimulators: return CNL10n.string("开发工具")
        case .devDoctor: return CNL10n.string("体检与修复")
        case .maintenance: return CNL10n.string("系统修复")
        case .agentWorkspace: return CNL10n.string("AI 助手")
        case .activity: return CNL10n.string("记录与恢复")
        case .evolution: return CNL10n.string("清理偏好")
        case .proCockpit: return CNL10n.string("Pro 工作台")
        default: return CNL10n.string(rawValue)
        }
    }

    /// Maps all 18 legacy and canonical SidebarItems into the 6 target workspaces.
    var workspace: PrimaryWorkspace {
        switch self {
        case .overview, .activity:
            return .home
        case .proCockpit:
            return .pro
        case .cleanup, .spaceAdvisor, .evolution, .analyze, .applications, .containersAndSimulators:
            return .storage
        case .runtimeProcesses, .portRadar, .models, .agentWorkspace:
            return .runtime
        case .status, .devDoctor, .maintenance:
            return .system
        case .settings, .desktopWidgets:
            return .settings
        }
    }

    /// Canonical sub-tab item represented by this route in the 13-destination navigation tree.
    var canonicalTabItem: SidebarItem {
        switch self {
        case .spaceAdvisor, .evolution:
            return .cleanup
        case .portRadar:
            return .runtimeProcesses
        case .maintenance:
            return .devDoctor
        case .desktopWidgets:
            return .settings
        default:
            return self
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .runtimeProcesses: return "point.3.connected.trianglepath.dotted"
        case .portRadar: return "dot.radiowaves.left.and.right"
        case .cleanup: return "sparkles"
        case .spaceAdvisor: return "sparkles.rectangle.stack"
        case .containersAndSimulators: return "wrench.and.screwdriver"
        case .applications: return "app.dashed"
        case .analyze: return "chart.pie"
        case .devDoctor: return "stethoscope"
        case .status: return "waveform.path.ecg"
        case .maintenance: return "wrench.and.screwdriver"
        case .agentWorkspace: return "folder.badge.gearshape"
        case .models: return "rectangle.stack.badge.play"
        case .evolution: return "slider.horizontal.3"
        case .activity: return "clock.arrow.circlepath"
        case .desktopWidgets: return "rectangle.3.group"
        case .proCockpit: return "dial.high"
        case .settings: return "gearshape"
        }
    }

    static let spaceItems: [SidebarItem] = [.cleanup, .analyze, .applications, .containersAndSimulators]
    static let workshopItems: [SidebarItem] = [.runtimeProcesses, .models, .agentWorkspace, .status, .devDoctor]

    var lifecycleSurface: CleanNestSurface {
        switch self {
        case .overview: return .overview
        case .runtimeProcesses: return .runtimeProcesses
        case .portRadar: return .portRadar
        case .cleanup: return .cleanup
        case .spaceAdvisor: return .spaceAdvisor
        case .containersAndSimulators: return .containersAndSimulators
        case .applications: return .applications
        case .analyze: return .disk
        case .devDoctor: return .devDoctor
        case .status: return .systemStatus
        case .maintenance: return .maintenance
        case .agentWorkspace: return .agentWorkspace
        case .models: return .localModels
        case .evolution: return .learning
        case .activity: return .activity
        case .desktopWidgets: return .desktopWidgets
        case .proCockpit: return .proCockpit
        case .settings: return .settings
        }
    }

    var targetRoute: NavigationRoute {
        NavigationRouteResolver.resolve(legacySurface: lifecycleSurface)
    }

    init(surface: CleanNestSurface) {
        switch surface {
        case .overview: self = .overview
        case .runtimeProcesses: self = .runtimeProcesses
        case .portRadar: self = .portRadar
        case .cleanup: self = .cleanup
        case .spaceAdvisor: self = .spaceAdvisor
        case .containersAndSimulators: self = .containersAndSimulators
        case .applications: self = .applications
        case .disk: self = .analyze
        case .devDoctor: self = .devDoctor
        case .systemStatus: self = .status
        case .maintenance: self = .maintenance
        case .agentWorkspace: self = .agentWorkspace
        case .localModels: self = .models
        case .learning: self = .evolution
        case .activity: self = .activity
        case .desktopWidgets: self = .desktopWidgets
        case .proCockpit: self = .proCockpit
        case .settings: self = .settings
        }
    }
}

enum OperationPhase: Equatable {
    case idle
    case checking
    case scanning(String)
    case executing(String)
    case success(String)
    case warning(String)
    case failed(String)

    var isBusy: Bool {
        switch self {
        case .checking, .scanning, .executing: return true
        default: return false
        }
    }

    var message: String? {
        switch self {
        case .idle: return nil
        case .checking: return "正在检查本地引擎…"
        case .scanning(let value), .executing(let value), .success(let value), .warning(let value), .failed(let value): return value
        }
    }
}

enum LocalAIServiceState: Equatable {
    case disabled
    case unchecked
    case checking
    case starting
    case stopping
    case ready(modelID: String)
    case unavailable(String)

    var isBusy: Bool {
        switch self {
        case .checking, .starting, .stopping: return true
        default: return false
        }
    }
}

enum CleanupAIPhase: Equatable {
    case idle
    case analyzing
    case completed
    case failed(String)

    var isBusy: Bool { self == .analyzing }
}

enum DiskAIPhase: Equatable {
    case idle
    case collecting
    case analyzing
    case completed
    case failed(String)

    var isBusy: Bool {
        switch self {
        case .collecting, .analyzing: return true
        default: return false
        }
    }
}

enum LocalAIBenchmarkPhase: Equatable {
    case idle
    case running
    case completed
    case failed(String)

    var isRunning: Bool { self == .running }
}

enum AgentWorkspaceScanPhase: Equatable {
    case idle
    case scanning
    case ready
    case failed(String)

    var isScanning: Bool { self == .scanning }
}

enum AgentWorkspaceRecoveryPhase: Equatable {
    case idle
    case creatingBackup
    case restoring(UUID)
    case failed(String)

    var isBusy: Bool {
        switch self {
        case .creatingBackup, .restoring: return true
        case .idle, .failed: return false
        }
    }
}

enum MaintenanceCenterStage: Equatable {
    case idle
    case diagnosing(MaintenanceAction)
    case ready(MaintenanceEvidence)
    case executing(MaintenanceAction)
    case verifying(MaintenanceAction)
    case finished(MaintenanceRunRecord)
}
