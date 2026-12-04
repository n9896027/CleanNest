import Foundation
import SwiftUI
import WidgetKit
import CleanNestCore

struct CleanNestWidgetTimelineEntry: TimelineEntry {
    let date: Date
    let snapshot: CleanNestWidgetSnapshot
    let isPlaceholder: Bool

    static let placeholder: CleanNestWidgetTimelineEntry = {
        let gib = UnifiedMemorySandboxCalculator.giB
        let summary = WidgetMemorySandboxSummary(
            totalPhysicalBytes: 36 * gib,
            kernelWiredAndCompressedBytes: 6 * gib,
            localModelRuntimeBytes: 8 * gib,
            agentAndMCPBytes: 2 * gib,
            containersAndVMsBytes: 1 * gib,
            generalAppsBytes: 4 * gib,
            highestComfortableTier: .q4_14B
        )
        let snapshot = CleanNestWidgetSnapshot(
            generatedAt: Date(),
            memorySandbox: summary,
            activeLocalModelNames: ["Qwen3-14B-4bit"],
            safeModelHeadroomBytes: 9 * gib,
            apfsAvailableBytes: 248_000_000_000,
            reclaimableCandidateBytes: 16_400_000_000,
            orphanMCPCount: 0,
            listeningPortCount: 3,
            latestIncidentSummary: nil,
            latestIncidentAt: nil,
            pressureLevel: .normal
        )
        return CleanNestWidgetTimelineEntry(date: Date(), snapshot: snapshot, isPlaceholder: true)
    }()

    static let empty: CleanNestWidgetTimelineEntry = {
        let summary = WidgetMemorySandboxSummary(
            totalPhysicalBytes: 0,
            kernelWiredAndCompressedBytes: 0,
            localModelRuntimeBytes: 0,
            agentAndMCPBytes: 0,
            containersAndVMsBytes: 0,
            generalAppsBytes: 0,
            highestComfortableTier: nil
        )
        let snapshot = CleanNestWidgetSnapshot(
            generatedAt: Date(),
            memorySandbox: summary,
            activeLocalModelNames: [],
            safeModelHeadroomBytes: 0,
            apfsAvailableBytes: 0,
            reclaimableCandidateBytes: 0,
            orphanMCPCount: 0,
            listeningPortCount: 0,
            latestIncidentSummary: nil,
            latestIncidentAt: nil,
            pressureLevel: .unknown
        )
        return CleanNestWidgetTimelineEntry(date: Date(), snapshot: snapshot, isPlaceholder: false)
    }()
}

struct CleanNestWidgetTimelineProvider: TimelineProvider {
    private static func makeStore() -> WidgetSnapshotStore {
        let appGroupID = (Bundle.main.object(forInfoDictionaryKey: "CleanNestWidgetAppGroup") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let appGroupID,
           !appGroupID.isEmpty,
           let groupContainer = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            let groupSnapshotURL = groupContainer.appendingPathComponent("widget-snapshot.json", isDirectory: false)
            return WidgetSnapshotStore(
                primaryURL: groupSnapshotURL,
                appGroupMirrorURL: CleanNestDataPaths.widgetSnapshot()
            )
        }
        return WidgetSnapshotStore(primaryURL: CleanNestDataPaths.widgetSnapshot())
    }

    private func loadEntry() -> CleanNestWidgetTimelineEntry {
        if let snapshot = try? Self.makeStore().load() {
            return CleanNestWidgetTimelineEntry(
                date: snapshot.generatedAt,
                snapshot: snapshot,
                isPlaceholder: false
            )
        }
        return .empty
    }

    func placeholder(in context: Context) -> CleanNestWidgetTimelineEntry {
        .placeholder
    }

    func getSnapshot(
        in context: Context,
        completion: @escaping (CleanNestWidgetTimelineEntry) -> Void
    ) {
        if context.isPreview {
            completion(.placeholder)
            return
        }
        completion(loadEntry())
    }

    func getTimeline(
        in context: Context,
        completion: @escaping (Timeline<CleanNestWidgetTimelineEntry>) -> Void
    ) {
        let entry = loadEntry()
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: Date())
            ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

private enum WidgetPalette {
    static let cyan = Color(red: 0.220, green: 0.741, blue: 0.973)     // Glacial Cyan
    static let mint = Color(red: 0.255, green: 0.655, blue: 0.780)     // Celadon Ice
    static let violet = Color(red: 0.725, green: 0.545, blue: 0.969)   // Opal Lavender
    static let coral = Color(red: 0.969, green: 0.533, blue: 0.443)    // Thin-Film Coral
    static let accent = Color(red: 0.212, green: 0.549, blue: 0.796)   // Celadon Cobalt
    static let warning = Color(red: 0.945, green: 0.635, blue: 0.118)  // Kiln Amber

    @ViewBuilder
    static func containerBackdrop(isDark: Bool) -> some View {
        if isDark {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.055, green: 0.067, blue: 0.102),
                        Color(red: 0.031, green: 0.039, blue: 0.063)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [cyan.opacity(0.12), .clear],
                    center: .topLeading,
                    startRadius: 4,
                    endRadius: 160
                )
            }
        } else {
            ZStack {
                LinearGradient(
                    colors: [
                        Color.white,
                        Color(red: 0.984, green: 0.976, blue: 0.965),
                        Color(red: 0.949, green: 0.937, blue: 0.914)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                RadialGradient(
                    colors: [Color(red: 0.988, green: 0.847, blue: 0.886).opacity(0.32), .clear],
                    center: .topLeading,
                    startRadius: 4,
                    endRadius: 150
                )
                RadialGradient(
                    colors: [Color(red: 0.784, green: 0.933, blue: 0.976).opacity(0.34), .clear],
                    center: .bottomTrailing,
                    startRadius: 4,
                    endRadius: 150
                )
            }
        }
    }
}

private struct WidgetSandboxBar: View {
    let summary: WidgetMemorySandboxSummary

    private struct Segment: Identifiable {
        let id: MemorySandboxBucketKind
        let width: CGFloat
        let color: Color
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let segments = computeSegments(totalWidth: width)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.secondary.opacity(0.16))
                HStack(spacing: 1.5) {
                    ForEach(segments) { segment in
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(segment.color)
                            .frame(width: segment.width)
                    }
                }
                .clipShape(Capsule())
            }
        }
        .frame(height: 7.5)
    }

    private func computeSegments(totalWidth: CGFloat) -> [Segment] {
        guard summary.totalPhysicalBytes > 0,
              totalWidth.isFinite,
              !totalWidth.isNaN,
              totalWidth >= 2 else {
            return []
        }
        let buckets: [(MemorySandboxBucketKind, Int64, Color)] = [
            (.kernelWiredAndCompressed, summary.kernelWiredAndCompressedBytes, WidgetPalette.cyan),
            (.localModelRuntime, summary.localModelRuntimeBytes, WidgetPalette.violet),
            (.agentAndMCPStack, summary.agentAndMCPBytes, WidgetPalette.mint),
            (.containersAndVMs, summary.containersAndVMsBytes, WidgetPalette.warning),
            (.generalApps, summary.generalAppsBytes, WidgetPalette.accent)
        ]
        var result: [Segment] = []
        var consumed: CGFloat = 0
        for (kind, bytes, color) in buckets where bytes > 0 {
            let ratio = Double(bytes) / Double(summary.totalPhysicalBytes)
            guard ratio.isFinite, ratio > 0 else { continue }
            let raw = totalWidth * CGFloat(min(1, ratio))
            guard raw.isFinite, raw >= 1.5 else { continue }
            let clamped = min(raw, max(0, totalWidth - consumed))
            guard clamped >= 1.5 else { continue }
            result.append(Segment(id: kind, width: clamped, color: color))
            consumed += clamped
        }
        return result
    }
}

private struct MemoryModelsWidgetView: View {
    let entry: CleanNestWidgetTimelineEntry
    @Environment(\.colorScheme) private var colorScheme

    private var mem: WidgetMemorySandboxSummary {
        entry.snapshot.memorySandbox
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "memorychip")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WidgetPalette.cyan)
                Text("AI 内存与模型")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                if let tier = mem.highestComfortableTier {
                    Text(tier.displayName)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(WidgetPalette.cyan)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(CleanNestFormatting.percent(mem.usedPercent))
                    .font(.system(size: 24, weight: .light))
                    .tracking(-0.6)
                    .monospacedDigit()
                Text("余量 \(CleanNestFormatting.memoryBytes(entry.snapshot.safeModelHeadroomBytes))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            WidgetSandboxBar(summary: mem)

            Spacer(minLength: 0)

            if entry.snapshot.activeLocalModelNames.isEmpty {
                Text("当前未检出驻留本地模型")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text(entry.snapshot.activeLocalModelNames.joined(separator: " · "))
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(2)
        .containerBackground(for: .widget) {
            WidgetPalette.containerBackdrop(isDark: colorScheme == .dark)
        }
    }
}

private struct SpaceWorkspaceWidgetView: View {
    let entry: CleanNestWidgetTimelineEntry
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "internaldrive")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WidgetPalette.mint)
                Text("可用空间与减负")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer()
            }

            Text(
                entry.snapshot.apfsAvailableBytes > 0
                    ? CleanNestFormatting.bytes(entry.snapshot.apfsAvailableBytes)
                    : "—"
            )
            .font(.system(size: 24, weight: .light))
            .tracking(-0.6)
            .monospacedDigit()

            Text("APFS 可用 · 可减负候选 \(CleanNestFormatting.bytes(entry.snapshot.reclaimableCandidateBytes))")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(2)

            Spacer(minLength: 0)

            Text(entry.date, style: .time)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .padding(2)
        .containerBackground(for: .widget) {
            WidgetPalette.containerBackdrop(isDark: colorScheme == .dark)
        }
    }
}

private struct RuntimeGuardWidgetView: View {
    let entry: CleanNestWidgetTimelineEntry
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WidgetPalette.violet)
                Text("运行守卫")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer()
            }

            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("孤儿 MCP")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("\(entry.snapshot.orphanMCPCount)")
                        .font(.system(size: 22, weight: .light))
                        .tracking(-0.4)
                        .monospacedDigit()
                        .foregroundStyle(entry.snapshot.orphanMCPCount > 0 ? WidgetPalette.warning : WidgetPalette.cyan)
                }

                Divider().frame(height: 26)

                VStack(alignment: .leading, spacing: 2) {
                    Text("监听端口")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("\(entry.snapshot.listeningPortCount)")
                        .font(.system(size: 22, weight: .light))
                        .tracking(-0.4)
                        .monospacedDigit()
                }
                Spacer()
            }

            Spacer(minLength: 0)

            if let summary = entry.snapshot.latestIncidentSummary {
                Text(IncidentSummaryNormalizer.humanized(summary))
                    .font(.caption2)
                    .foregroundStyle(WidgetPalette.warning)
                    .lineLimit(1)
            } else {
                Text("运行平稳 · 无异常抓拍")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(2)
        .containerBackground(for: .widget) {
            WidgetPalette.containerBackdrop(isDark: colorScheme == .dark)
        }
    }
}

struct CleanNestMemoryModelsWidget: Widget {
    let kind = "com.zone.cleannest.widgets.memory-models"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CleanNestWidgetTimelineProvider()) { entry in
            MemoryModelsWidgetView(entry: entry)
        }
        .configurationDisplayName("CleanNest AI 内存与模型")
        .description("统一内存五维占比、安全装载余量与当前驻留本地模型。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct CleanNestSpaceWorkspaceWidget: Widget {
    let kind = "com.zone.cleannest.widgets.space-workspace"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CleanNestWidgetTimelineProvider()) { entry in
            SpaceWorkspaceWidgetView(entry: entry)
        }
        .configurationDisplayName("CleanNest 可用空间与减负")
        .description("APFS 实时可用容量与可释放省空间候选。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct CleanNestRuntimeGuardWidget: Widget {
    let kind = "com.zone.cleannest.widgets.runtime-guard"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CleanNestWidgetTimelineProvider()) { entry in
            RuntimeGuardWidgetView(entry: entry)
        }
        .configurationDisplayName("CleanNest 运行守卫")
        .description("孤儿 MCP 进程计数、本机监听端口与黑匣子健康状态。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct CleanNestWidgetBundle: WidgetBundle {
    var body: some Widget {
        CleanNestMemoryModelsWidget()
        CleanNestSpaceWorkspaceWidget()
        CleanNestRuntimeGuardWidget()
    }
}
