import AppKit
import SwiftUI
import CleanNestCore
@testable import CleanNest

// Each fixture is a separate navigation entry, HUD capsule state, or standalone update prompt.
// Keep titles independent of the implementation so a misrouted page cannot pass.
let pages: [(String, SidebarItem, String)] = [
    ("overview", .overview, "总览"),
    ("cleanup", .cleanup, "清理空间"),
    ("disk", .analyze, "磁盘浏览"),
    ("applications", .applications, "应用卸载"),
    ("containers", .containersAndSimulators, "容器与模拟器"),
    ("processes", .runtimeProcesses, "AI 后台残留程序检查"),
    ("ports", .portRadar, "本地预览端口与项目分支"),
    ("models", .models, "本地模型"),
    ("assistants", .agentWorkspace, "AI 助手"),
    ("status", .status, "系统状态"),
    ("doctor", .devDoctor, "电脑与环境健康体检"),
    ("activity", .activity, "记录与恢复"),
    ("settings", .settings, "设置"),
    ("pro", .proCockpit, "Pro 工作台")
]

private let instant = Date(timeIntervalSince1970: 1_700_000_000)

// ActivityView prints the first eight characters of each operation ID. Preserve
// the production demo mix and relative dates, but give those rows stable glyphs.
@MainActor
func freezeOperationIDs(_ store: AppStore) {
    func id(_ index: Int) -> UUID {
        UUID(uuidString: String(format: "%08X-0000-4000-8000-000000000000", index))!
    }
    store.activities = store.activities.enumerated().map { index, row in
        ActivityEntry(id: id(100 + index), date: row.date, title: row.title, detail: row.detail,
                      outcome: row.outcome, affectedItems: row.affectedItems, bytes: row.bytes,
                      category: row.category, cleanupResult: row.cleanupResult, executionID: row.executionID)
    }
    store.maintenanceHistory = store.maintenanceHistory.enumerated().map { index, row in
        MaintenanceRunRecord(id: id(200 + index), action: row.action, startedAt: row.startedAt,
                             finishedAt: row.finishedAt, before: row.before, after: row.after,
                             commandSucceeded: row.commandSucceeded, outcome: row.outcome,
                             reasonCode: row.reasonCode, summary: row.summary, commandSummary: row.commandSummary)
    }
    store.proValueLedger.recentAutopilotRuns = store.proValueLedger.recentAutopilotRuns.enumerated().map { index, row in
        ProAutopilotRunSummary(id: id(300 + index).uuidString, ranAt: row.ranAt, mode: row.mode,
                               diskFreePercent: row.diskFreePercent, trashedItemCount: row.trashedItemCount,
                               trashedBytes: row.trashedBytes, reapedOrphanCount: row.reapedOrphanCount,
                               summary: row.summary, executionRecordID: row.executionRecordID)
    }
}

// The wide status page exposes chart time labels. Anchor its telemetry to the
// same instant on every run rather than rasterizing the wall clock.
@MainActor
func freezeTelemetry(_ store: AppStore) {
    let sample = store.nativeMonitorSample!
    store.nativeMonitorSample = .init(
        sampledAt: instant, cpuUsage: sample.cpuUsage, memoryUsedPercent: sample.memoryUsedPercent,
        memoryUsedBytes: sample.memoryUsedBytes, memoryTotalBytes: sample.memoryTotalBytes,
        memoryPressureLevel: sample.memoryPressureLevel, diskUsedPercent: sample.diskUsedPercent,
        diskFreeBytes: sample.diskFreeBytes, networkDownloadBytesPerSecond: sample.networkDownloadBytesPerSecond,
        networkUploadBytesPerSecond: sample.networkUploadBytesPerSecond, networkInterfaceName: sample.networkInterfaceName,
        gpuUsage: sample.gpuUsage, gpuRendererUsage: sample.gpuRendererUsage, gpuTilerUsage: sample.gpuTilerUsage,
        temperatureCelsius: sample.temperatureCelsius, temperatureSource: sample.temperatureSource,
        batteryTemperatureCelsius: sample.batteryTemperatureCelsius, fanRPM: sample.fanRPM, fanCount: sample.fanCount,
        fanSpeedsRPM: sample.fanSpeedsRPM, fanLoadPercent: sample.fanLoadPercent, fanLimits: sample.fanLimits,
        thermalState: sample.thermalState, powerFlow: sample.powerFlow, clusterFrequencies: sample.clusterFrequencies)
    var buffer = ThermalTimeSeriesBuffer()
    let buckets = store.thermalSeriesSlice.buckets
    for (i, bucket) in buckets.enumerated() {
        buffer.record(.init(cpuCelsius: bucket.cpuCelsiusMean, gpuCelsius: bucket.gpuCelsiusMean,
                            nvmeCelsius: bucket.nvmeCelsiusMean, batteryCelsius: bucket.batteryCelsiusMean,
                            fanRPM: bucket.fanRPMMean, thermalState: bucket.thermalState),
                      at: instant.addingTimeInterval(Double(i + 1 - buckets.count) * ThermalTimeSeriesBuffer.bucketSeconds))
    }
    store.demoThermalBuffer = buffer
    store.thermalSeriesSlice = buffer.slice(window: .tenMinutes, now: instant)
    precondition(store.thermalSeriesSlice.buckets.count > 100)
}

@MainActor
func capsule(_ mode: CapsuleThermalState.Mode, store: AppStore) -> (AnyView, [String]) {
    store.thermalEscortActive = mode == .escort
    store.thermalAutopilotEnabled = false
    store.nativeMonitorSample = .init(
        sampledAt: instant, cpuUsage: nil, memoryUsedPercent: nil, memoryUsedBytes: nil,
        memoryTotalBytes: nil, memoryPressureLevel: .normal, diskUsedPercent: nil, diskFreeBytes: nil,
        networkDownloadBytesPerSecond: nil, networkUploadBytesPerSecond: nil, networkInterfaceName: nil,
        gpuUsage: nil, gpuRendererUsage: nil, gpuTilerUsage: nil, temperatureCelsius: mode.alarm ? 98 : 52,
        temperatureSource: "demo", fanRPM: nil, fanCount: nil, thermalState: mode.alarm ? .critical : .nominal,
        powerFlow: store.nativeMonitorSample!.powerFlow)
    let model = CapsuleReadoutModel(store)
    precondition(model.value.mode == mode)
    let view = ProFloatingCapsuleHUDView(model: model, onVisibilityChange: { _ in }, onOpenCockpit: {}, onClose: {})
    return (AnyView(view.frame(width: 444, height: 64)),
            [model.value.title, model.value.watts, model.value.secondary, CNL10n.string("关闭桌面遥测胶囊")])
}

@MainActor
func updatePrompt(_ store: AppStore) -> (AnyView, [String]) {
    let package = AppUpdatePackage(
        name: "CleanNest-0.20.0.pkg",
        downloadURL: URL(string: "https://github.com/CleanNest-ai/CleanNest/releases/download/v0.20.0/CleanNest-0.20.0.pkg")!,
        byteCount: 18_400_000,
        sha256: String(repeating: "a", count: 64),
        version: "0.20.0",
        build: "86"
    )
    let release = GitHubReleaseInfo(
        version: SemanticVersion(parsing: "0.20.0")!,
        build: "86",
        tagName: "v0.20.0",
        title: "CleanNest v0.20.0",
        notes: "- Introduced Obsidian Night Aurora & Warm Porcelain multi-layer optical glass interface with native Metal compute HealthCore and LiveSurfaceGate.\n- Retained v0.19.1 standalone update prompts and hardened installer upgrade lifecycle.",
        pageURL: URL(string: "https://github.com/CleanNest-ai/CleanNest/releases/tag/v0.20.0")!,
        publishedAt: Date(timeIntervalSince1970: 1_798_000_000),
        installerPackage: package,
        source: .githubReleases
    )
    store.appUpdateState = .updateAvailable(currentVersion: "0.19.2", release: release)
    let view = UpdateCheckView(onClose: {}).frame(width: 540, height: 460)
    return (AnyView(view), [CNL10n.string("立即更新"), CNL10n.string("稍后提醒"), CNL10n.string("跳过此版本")])
}
