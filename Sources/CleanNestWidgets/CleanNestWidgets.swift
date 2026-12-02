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
            reclaimableCandidateBytes: 6_400_000_000,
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
    static let cyan = Color(red: 0.024, green: 0.714, blue: 0.831)    // #06B6D4 Optical Cyan
    static let mint = Color(red: 0.220, green: 0.741, blue: 0.973)    // #38BDF8 Glacial Cyan
    static let violet = Color(red: 0.310, green: 0.275, blue: 0.898)  // #4F46E5 Ultramarine
    static let accent = Color(red: 0.145, green: 0.388, blue: 0.922)  // #2563EB Electric Cobalt
    static let warning = Color(red: 0.851, green: 0.467, blue: 0.024) // #D97706 Signal Amber
    static let success = Color(red: 0.145, green: 0.388, blue: 0.922) // #2563EB Electric Cobalt
    static let danger = Color(red: 0.863, green: 0.149, blue: 0.149)  // #DC2626 Precision Red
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
                    .fill(Color.secondary.opacity(0.18))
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
        .frame(height: 8)
    }

    private func computeSegments(totalWidth: CGFloat) -> [Segment] {
        guard summary.totalPhysicalBytes > 0,
              totalWidth.isFinite,
              !totalWidth.isNaN,
              totalWidth >= 2 else {
            return []
        }
        let buckets: [(MemorySandboxBucketKind, Int64, Color)] = [
            (.kernelWiredAndCompressed, summary.kernelWiredAndCompressedBytes, WidgetPalette.violet),
            (.localModelRuntime, summary.localModelRuntimeBytes, WidgetPalette.cyan),
            (.agentAndMCPStack, summary.agentAndMCPBytes, WidgetPalette.accent),
            (.containersAndVMs, summary.containersAndVMsBytes, WidgetPalette.warning),
            (.generalApps, summary.generalAppsBytes, WidgetPalette.mint)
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

    private var mem: WidgetMemorySandboxSummary {
        entry.snapshot.memorySandbox
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "memorychip")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WidgetPalette.cyan)
                Text("AI Memory & Models")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                if let tier = mem.highestComfortableTier {
                    Text(tier.displayName)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(WidgetPalette.success)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(CleanNestFormatting.percent(mem.usedPercent))
                    .font(.system(size: 23, weight: .semibold))
                    .tracking(-0.4)
                    .monospacedDigit()
                Text("Headroom \(CleanNestFormatting.memoryBytes(entry.snapshot.safeModelHeadroomBytes))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            WidgetSandboxBar(summary: mem)

            Spacer(minLength: 0)

            if entry.snapshot.activeLocalModelNames.isEmpty {
                Text("No active local models")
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
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

private struct SpaceWorkspaceWidgetView: View {
    let entry: CleanNestWidgetTimelineEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "internaldrive")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WidgetPalette.mint)
                Text("Space & Workspace")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer()
            }

            Text(
                entry.snapshot.apfsAvailableBytes > 0
                    ? CleanNestFormatting.bytes(entry.snapshot.apfsAvailableBytes)
                    : "—"
            )
            .font(.system(size: 23, weight: .semibold))
            .tracking(-0.4)
            .monospacedDigit()

            Text("APFS available · Candidates \(CleanNestFormatting.bytes(entry.snapshot.reclaimableCandidateBytes))")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(2)

            Spacer(minLength: 0)

            Text(entry.date, style: .time)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .padding(2)
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

private struct RuntimeGuardWidgetView: View {
    let entry: CleanNestWidgetTimelineEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WidgetPalette.violet)
                Text("Runtime Guard")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer()
            }

            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Orphan MCP")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("\(entry.snapshot.orphanMCPCount)")
                        .font(.system(size: 21, weight: .semibold))
                        .tracking(-0.35)
                        .monospacedDigit()
                        .foregroundStyle(entry.snapshot.orphanMCPCount > 0 ? WidgetPalette.warning : WidgetPalette.success)
                }

                Divider().frame(height: 26)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Ports")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("\(entry.snapshot.listeningPortCount)")
                        .font(.system(size: 21, weight: .semibold))
                        .tracking(-0.35)
                        .monospacedDigit()
                }
                Spacer()
            }

            Spacer(minLength: 0)

            if let summary = entry.snapshot.latestIncidentSummary {
                Text(summary)
                    .font(.caption2)
                    .foregroundStyle(WidgetPalette.warning)
                    .lineLimit(1)
            } else {
                Text("Flight Recorder: nominal")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(2)
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct CleanNestMemoryModelsWidget: Widget {
    let kind = "com.zone.cleannest.widgets.memory-models"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CleanNestWidgetTimelineProvider()) { entry in
            MemoryModelsWidgetView(entry: entry)
        }
        .configurationDisplayName("CleanNest AI Memory")
        .description("Unified memory 5-bucket sandbox, local model headroom, and loaded models.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct CleanNestSpaceWorkspaceWidget: Widget {
    let kind = "com.zone.cleannest.widgets.space-workspace"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CleanNestWidgetTimelineProvider()) { entry in
            SpaceWorkspaceWidgetView(entry: entry)
        }
        .configurationDisplayName("CleanNest Storage")
        .description("APFS real available storage and scanned cleanup candidates.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct CleanNestRuntimeGuardWidget: Widget {
    let kind = "com.zone.cleannest.widgets.runtime-guard"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CleanNestWidgetTimelineProvider()) { entry in
            RuntimeGuardWidgetView(entry: entry)
        }
        .configurationDisplayName("CleanNest Runtime Guard")
        .description("Orphaned MCP count, local listening ports, and flight recorder status.")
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
