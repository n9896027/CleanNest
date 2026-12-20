import Foundation

public enum CleanNestSurface: String, CaseIterable, Codable, Sendable {
    case overview
    case runtimeProcesses
    case portRadar
    case cleanup
    case spaceAdvisor
    case containersAndSimulators
    case applications
    case disk
    case devDoctor
    case systemStatus
    case maintenance
    case agentWorkspace
    case localModels
    case learning
    case activity
    case desktopWidgets
    case proCockpit
    case settings
}

public enum CleanNestWorkload: String, CaseIterable, Codable, Hashable, Sendable {
    case nativeMenuBarMonitor
    case metricsStorage
    case metricHistory
    case processInspection
    case fullDiskAccessProbe
    case localModelCatalog
    case localModelRuntimeDiscovery
    case localAIProbe
    case agentWorkspaceScan
    case agentDependencyGraph
    case nativeDeveloperStorage
    case agentProcessTopology
    case localPortRadar
    case unifiedMemorySandbox
    case macDevDoctor
    case hardwareLongevity
    case containerSimulatorAudit
    case proCockpitTelemetry
}

public enum CleanNestSettingsSection: String, CaseIterable, Identifiable, Codable, Sendable {
    case general
    case menuBar
    case scanAndPrivacy
    case localAI
    case historyAndStorage
    case advanced
    case thermal
    case about

    public var id: String { rawValue }
}

/// Centralizes which work is allowed at launch and which work is page-scoped.
/// The GUI executes this policy; tests can therefore prevent a heavy scanner
/// from quietly returning to the cold-start path.
public enum AppLifecyclePolicy {
    public static func bootstrapWorkloads(
        menuBarMonitoringEnabled: Bool,
        localModelMenuBarEnabled: Bool
    ) -> Set<CleanNestWorkload> {
        var workloads: Set<CleanNestWorkload> = [.metricsStorage]
        if menuBarMonitoringEnabled { workloads.insert(.nativeMenuBarMonitor) }
        if localModelMenuBarEnabled { workloads.insert(.localModelRuntimeDiscovery) }
        return workloads
    }

    public static func foregroundWorkloads(for surface: CleanNestSurface) -> Set<CleanNestWorkload> {
        switch surface {
        case .overview, .maintenance, .learning, .activity, .desktopWidgets:
            return []
        case .runtimeProcesses:
            return [.agentProcessTopology]
        case .portRadar:
            return [.localPortRadar]
        case .devDoctor:
            return [.macDevDoctor, .hardwareLongevity]
        case .containersAndSimulators:
            return [.containerSimulatorAudit]
        case .cleanup, .spaceAdvisor, .applications, .disk:
            return [.fullDiskAccessProbe]
        case .systemStatus:
            return [.metricHistory, .processInspection]
        case .agentWorkspace:
            return [.agentWorkspaceScan, .agentDependencyGraph, .nativeDeveloperStorage]
        case .localModels:
            return [.localModelCatalog, .localModelRuntimeDiscovery, .localAIProbe]
        case .proCockpit:
            return [.proCockpitTelemetry]
        case .settings:
            return []
        }
    }

    public static func foregroundWorkloads(
        forSettingsSection section: CleanNestSettingsSection
    ) -> Set<CleanNestWorkload> {
        switch section {
        case .scanAndPrivacy:
            return [.fullDiskAccessProbe]
        case .localAI:
            return [.localModelCatalog, .localModelRuntimeDiscovery, .localAIProbe]
        case .general, .menuBar, .historyAndStorage, .advanced, .thermal, .about:
            return []
        }
    }

    public static func releasesHeavyPresentationData(whenLeaving surface: CleanNestSurface) -> Bool {
        switch surface {
        case .agentWorkspace, .systemStatus, .runtimeProcesses, .portRadar, .proCockpit:
            return true
        default:
            return false
        }
    }
}
