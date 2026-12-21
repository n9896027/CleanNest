import Foundation
import CleanNestCore

enum PrimaryWorkspace: String, CaseIterable, Identifiable {
    case cockpit = "驾驶舱"
    case runtime = "运行控制"
    case storage = "空间治理"
    case health = "体检与状态"
    case ledger = "账本与习惯"
    case pro = "Pro 驾驶舱"
    case settings = "设置"

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .ledger: return CNL10n.string("记录与习惯")
        default: return CNL10n.string(rawValue)
        }
    }

    var subtitle: String {
        switch self {
        case .cockpit: return CNL10n.string("总览与电脑余量")
        case .runtime: return CNL10n.string("后台残留、端口与 AI")
        case .storage: return CNL10n.string("清理、省空间、虚拟盘与大文件")
        case .health: return CNL10n.string("体检、状态与系统维护")
        case .ledger: return CNL10n.string("操作记录与小组件")
        case .pro: return CNL10n.string("算力腾退、无损去重、巡航与战绩卡")
        case .settings: return CNL10n.string("偏好与连接设置")
        }
    }

    var symbol: String {
        switch self {
        case .cockpit: return "gauge.with.dots.needle.67percent"
        case .runtime: return "cpu"
        case .storage: return "internaldrive"
        case .health: return "heart.text.square"
        case .ledger: return "clock.arrow.circlepath"
        case .pro: return "dial.high"
        case .settings: return "gearshape"
        }
    }

    var subItems: [SidebarItem] {
        switch self {
        case .cockpit:
            return [.overview]
        case .runtime:
            return [.runtimeProcesses, .portRadar, .models, .agentWorkspace]
        case .storage:
            return [.cleanup, .spaceAdvisor, .containersAndSimulators, .analyze, .applications]
        case .health:
            return [.devDoctor, .status, .maintenance]
        case .ledger:
            return [.activity, .evolution, .desktopWidgets]
        case .pro:
            return [.proCockpit]
        case .settings:
            return [.settings]
        }
    }

    var defaultSubItem: SidebarItem {
        subItems.first ?? .overview
    }

    /// Top 6 primary workspaces mapped to ⌘1–⌘6.
    static let primaryWorkspaces: [PrimaryWorkspace] = [
        .cockpit,
        .runtime,
        .storage,
        .health,
        .ledger,
        .pro
    ]

    var shortcutNumber: Int? {
        Self.primaryWorkspaces.firstIndex(of: self).map { $0 + 1 }
    }

    var shortcutHintText: String {
        if let number = shortcutNumber {
            return "⌘\(number)"
        }
        return self == .settings ? "⌘," : ""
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
        case .turboAndTelemetry: return "算力腾退与遥测"
        case .modelVaultLens: return "模型金库与透镜"
        case .autopilotGuard: return "无人巡航与熔断"
        case .rigCardAndPolicy: return "战绩名片与策略"
        }
    }

    var symbol: String {
        switch self {
        case .turboAndTelemetry: return "speedometer"
        case .modelVaultLens: return "circle.hexagongrid"
        case .autopilotGuard: return "shield.checkered"
        case .rigCardAndPolicy: return "rectangle.inset.filled.and.person.filled"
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
        case .runtimeProcesses: return CNL10n.string("AI 后台残留")
        case .portRadar: return CNL10n.string("预览端口与分支")
        case .containersAndSimulators: return CNL10n.string("容器与虚拟手机")
        case .devDoctor: return CNL10n.string("电脑与环境体检")
        case .agentWorkspace: return CNL10n.string("AI 助手工作区")
        default: return CNL10n.string(rawValue)
        }
    }

    var workspace: PrimaryWorkspace {
        switch self {
        case .overview:
            return .cockpit
        case .runtimeProcesses, .portRadar, .models, .agentWorkspace:
            return .runtime
        case .cleanup, .spaceAdvisor, .containersAndSimulators, .analyze, .applications:
            return .storage
        case .devDoctor, .status, .maintenance:
            return .health
        case .activity, .evolution, .desktopWidgets:
            return .ledger
        case .proCockpit:
            return .pro
        case .settings:
            return .settings
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .runtimeProcesses: return "point.3.connected.trianglepath.dotted"
        case .portRadar: return "dot.radiowaves.left.and.right"
        case .cleanup: return "sparkles"
        case .spaceAdvisor: return "sparkles.rectangle.stack"
        case .containersAndSimulators: return "shippingbox"
        case .applications: return "app.dashed"
        case .analyze: return "chart.pie"
        case .devDoctor: return "stethoscope"
        case .status: return "waveform.path.ecg"
        case .maintenance: return "wrench.and.screwdriver"
        case .agentWorkspace: return "folder.badge.gearshape"
        case .models: return "rectangle.stack.badge.play"
        case .evolution: return "sparkles.rectangle.stack"
        case .activity: return "clock.arrow.circlepath"
        case .desktopWidgets: return "rectangle.3.group"
        case .proCockpit: return "dial.high"
        case .settings: return "gearshape"
        }
    }

    static let spaceItems: [SidebarItem] = [.cleanup, .spaceAdvisor, .containersAndSimulators, .analyze, .applications]
    static let workshopItems: [SidebarItem] = [.runtimeProcesses, .portRadar, .models, .agentWorkspace, .devDoctor, .status, .maintenance, .evolution]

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
