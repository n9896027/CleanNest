import Foundation
import CleanNestCore

enum SidebarItem: String, CaseIterable, Identifiable {
    case overview = "总览"
    case cleanup = "清理空间"
    case applications = "应用卸载"
    case analyze = "磁盘浏览"
    case status = "系统状态"
    case maintenance = "系统维护"
    case agentWorkspace = "Agent 工作区"
    case models = "本地模型"
    case evolution = "清理习惯"
    case activity = "活动记录"
    case settings = "设置"

    var id: String { rawValue }
    var displayName: String { CNL10n.string(rawValue) }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .cleanup: return "sparkles"
        case .applications: return "app.dashed"
        case .analyze: return "chart.pie"
        case .status: return "waveform.path.ecg"
        case .maintenance: return "wrench.and.screwdriver"
        case .agentWorkspace: return "folder.badge.gearshape"
        case .models: return "rectangle.stack.badge.play"
        case .evolution: return "sparkles.rectangle.stack"
        case .activity: return "clock.arrow.circlepath"
        case .settings: return "gearshape"
        }
    }

    static let spaceItems: [SidebarItem] = [.cleanup, .applications, .analyze]
    static let workshopItems: [SidebarItem] = [.status, .maintenance, .agentWorkspace, .models, .evolution]
    /// Ordered top-to-bottom as shown in SidebarView for ⌘1–⌘9 navigation.
    static let keyboardShortcutOrder: [SidebarItem] = [
        .overview,
        .cleanup,
        .applications,
        .analyze,
        .agentWorkspace,
        .models,
        .evolution,
        .status,
        .maintenance
    ]

    var shortcutNumber: Int? {
        Self.keyboardShortcutOrder.firstIndex(of: self).map { $0 + 1 }
    }

    var lifecycleSurface: CleanNestSurface {
        switch self {
        case .overview: return .overview
        case .cleanup: return .cleanup
        case .applications: return .applications
        case .analyze: return .disk
        case .status: return .systemStatus
        case .maintenance: return .maintenance
        case .agentWorkspace: return .agentWorkspace
        case .models: return .localModels
        case .evolution: return .learning
        case .activity: return .activity
        case .settings: return .settings
        }
    }
}

enum OperationPhase: Equatable {
    case idle
    case checking
    case scanning(String)
    case executing(String)
    case success(String)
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
        case .scanning(let value), .executing(let value), .success(let value), .failed(let value): return value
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

