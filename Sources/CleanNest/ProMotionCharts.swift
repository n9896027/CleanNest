import AppKit
import CleanNestCore
import SwiftUI

final class BudgetCache: ObservableObject {
    private var last: ModelLoadBudgetReport?
    func report(_ input: ModelLoadBudgetInput) -> ModelLoadBudgetReport {
        if let last, last.input == input { return last }
        let report = ModelLoadBudgetPlanner.evaluate(input)
        last = report
        return report
    }
}

struct BudgetLevel: Equatable {
    var water: Double
    let lower, upper: Double
    let risk: ModelLoadFeasibility

    static func rows(_ report: ModelLoadBudgetReport) -> [Self] {
        let extent = report.options.flatMap { [$0.projectedAvailableBytes, $0.estimatedRequiredMaxBytes] }
            .compactMap { $0 }.max() ?? 0
        guard extent > 0 else { return [] }
        return report.options.compactMap { option in
            guard let available = option.projectedAvailableBytes, let min = option.estimatedRequiredMinBytes,
                  let max = option.estimatedRequiredMaxBytes else { return nil }
            return Self(water: Double(available) / Double(extent), lower: Double(min) / Double(extent),
                        upper: Double(max) / Double(extent), risk: option.feasibility)
        }
    }

    static func changes(_ old: [Self], _ new: [Self], _ size: CGSize, _ scale: CGFloat) -> Bool {
        guard old.count == new.count else { return false }
        return zip(old, new).contains { a, b in
            a.risk != b.risk || max(abs(a.water-b.water), abs(a.lower-b.lower), abs(a.upper-b.upper)) * size.width * scale >= 1
        }
    }

    static func mix(_ old: [Self], _ new: [Self], _ progress: Double) -> [Self] {
        guard old.count == new.count else { return new }
        let t = MotionCircuitBreaker.damped(progress)
        return zip(old, new).map { a, b in
            var row = b
            row.water = a.water + (b.water - a.water) * t
            return row
        }
    }
}

struct BudgetChart: View {
    let report: ModelLoadBudgetReport
    var body: some View {
        let preparation = MotionPreparation { BudgetLevel.rows(report) }
        let rows = preparation.value
        if rows.count == 4 {
            VStack(alignment: .leading, spacing: 5) {
                Text(CNL10n.string("实色为预计可用量，斜纹为装载需求范围，四行共用零点和刻度。"))
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(report.options) { option in
                            Text(CNL10n.string(option.titleKey)).frame(height: 25)
                        }
                    }
                    MotionCanvas(unit: .budget, value: rows, preparationMilliseconds: preparation.milliseconds,
                                 animate: BudgetLevel.changes, mix: BudgetLevel.mix) {
                        ctx, size, old, target, p in
                        for (i, row) in BudgetLevel.mix(old, target, p).enumerated() {
                            let y = CGFloat(i) * 25 + 5
                            let w = size.width
                            ctx.setFillColor(NSColor.secondaryLabelColor.withAlphaComponent(0.13).cgColor)
                            ctx.fill(CGRect(x: 0, y: y, width: w, height: 15))
                            let ink: NSColor = row.risk == .likelyFits ? .systemTeal :
                                (row.risk == .tightMargin ? .systemOrange : .systemRed)
                            ctx.setFillColor(ink.cgColor)
                            ctx.fill(CGRect(x: 0, y: y + 4, width: w * row.water, height: 7))
                            let band = CGRect(x: row.lower*w, y: y, width: (row.upper-row.lower)*w, height: 15)
                            ctx.saveGState()
                            ctx.clip(to: band)
                            ctx.setStrokeColor(NSColor.labelColor.cgColor)
                            for x in stride(from: band.minX - 15, to: band.maxX, by: 5) {
                                ctx.move(to: CGPoint(x: x, y: y+15))
                                ctx.addLine(to: CGPoint(x: x+15, y: y))
                            }
                            ctx.strokePath()
                            ctx.restoreGState()
                        }
                    }
                    .frame(height: 100)
                    .accessibilityHidden(true)
                    VStack(alignment: .trailing, spacing: 0) {
                        ForEach(report.options) { option in
                            Text(option.projectedAvailableBytes.map { CleanNestFormatting.memoryBytes($0) } ?? "—")
                                .frame(height: 25)
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(report.options.map { row in
                    CNL10n.format("%@，可用 %@，需求 %@ 至 %@", CNL10n.string(row.titleKey),
                        CleanNestFormatting.memoryBytes(row.projectedAvailableBytes ?? 0),
                        CleanNestFormatting.memoryBytes(row.estimatedRequiredMinBytes ?? 0),
                        CleanNestFormatting.memoryBytes(row.estimatedRequiredMaxBytes ?? 0))
                }.joined(separator: " · "))
            }.font(.caption.monospacedDigit())
        }
    }
}

struct ContentionChart: View {
    let history: ContentionHistory
    private struct Row: Equatable {
        let id: String
        let label: String
        let values: [Int64?]
    }
    private struct Plot: Equatable {
        let connections: Set<String>
        let rows: [Row]
        let maximum: Int64
    }
    var body: some View {
        let points = history.points
        if let current = points.last {
            let preparation = MotionPreparation {
                let sessions = points.map { $0.attributedSessions + $0.unknownAttributionSessions }
                let names = Dictionary(sessions.flatMap { $0 }.map {
                    ($0.id, $0.isUnknownAttribution ? CNL10n.string("归属未知") : [$0.hostName, $0.worktreeLabel].compactMap { $0 }.joined(separator: " / "))
                }, uniquingKeysWith: { a, _ in a })
                let rows = names.keys.sorted().map { key in
                    Row(id: key, label: names[key] ?? key,
                        values: sessions.map { $0.first(where: { $0.id == key })?.privateMemoryBytes })
                }
                let maximum = rows.flatMap(\.values).compactMap { $0 }.max() ?? 0
                return Plot(connections: current.connections, rows: rows, maximum: max(1, maximum))
            }
            let plot = preparation.value
            let rows = plot.rows
            if !rows.isEmpty {
                HStack {
                    Text(CNL10n.string("同时观察到 · 独立内存"))
                    Spacer()
                    Text(points[0].sampledAt, style: .time)
                    Text("–")
                    Text(current.sampledAt, style: .time)
                }
                .font(.caption.monospacedDigit())
                HStack {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(rows, id: \.id) { row in
                            Text(row.label).lineLimit(1).frame(height: 21)
                                .accessibilityValue(zip(points, row.values).map { point, value in
                                    point.sampledAt.formatted(date: .omitted, time: .standard) + " " +
                                        (value.map { CleanNestFormatting.memoryBytes($0) } ?? "—")
                                }.joined(separator: " · "))
                        }
                    }.frame(maxWidth: 180, alignment: .leading)
                    MotionCanvas(unit: .contention, value: plot, preparationMilliseconds: preparation.milliseconds,
                                 animate: { a, b, _, _ in
                        a.connections != b.connections
                    }) { ctx, size, _, plot, p in
                        let dx = size.width / 20
                        for (i, row) in plot.rows.enumerated() {
                            for (j, value) in row.values.enumerated() {
                                guard let value else { continue }
                                let x = (Double(j) + 0.5) * dx, y = Double(i)*21 + 10.5
                                let r = 2 + 4 * sqrt(Double(value)/Double(plot.maximum))
                                ctx.setFillColor(NSColor.systemTeal.cgColor)
                                ctx.fillEllipse(in: CGRect(x: x-r, y: y-r, width: 2*r, height: 2*r))
                                if j == row.values.count-1 && p < 1 {
                                    ctx.setStrokeColor(NSColor.labelColor.withAlphaComponent(1-p).cgColor)
                                    ctx.strokeEllipse(in: CGRect(x: x-8, y: y-8, width: 16, height: 16))
                                }
                            }
                        }
                    }.frame(height: CGFloat(rows.count)*21).accessibilityHidden(true)
                }.font(.caption)
            }
            ForEach(current.sharedServices) { service in
                HStack {
                    Text(service.endpoint)
                    Spacer()
                    Text(CleanNestFormatting.memoryBytes(service.physicalMemoryBytes))
                }.font(.caption.monospacedDigit())
            }
            if current.totalDeduplicatedMemoryBytes > 0 {
                let unknown = current.unknownAttributionSessions.reduce(Int64(0)) { $0 + $1.privateMemoryBytes }
                Text(CNL10n.format("未知归属占比 %.1f%%", Double(unknown)*100 / Double(current.totalDeduplicatedMemoryBytes)))
                    .font(.caption.monospacedDigit())
            }
        }
    }
}

struct LoadChart: View {
    let baseline: SustainedLoadWindow?
    let candidate: SustainedLoadWindow?
    let fanless: Bool

    struct Track: Equatable {
        let unit: String
        let duration: Double
        let series: [[CGPoint]]
        let curves: [[LoadSegment]]
        let low, high, span: Double
        let summary: String

        init(_ key: KeyPath<SustainedLoadSamplePoint, Double?>, _ unit: String, _ duration: Double,
             _ windows: [SustainedLoadWindow]) {
            self.unit = unit
            self.duration = duration
            span = windows.map(\.durationSeconds).max() ?? 0
            curves = windows.map { LoadSegment.segments($0.samples, metric: key) }
            let dots: [[CGPoint]] = windows.map { window in
                window.samples.compactMap { sample in
                    guard let value = sample[keyPath: key], let origin = window.samples.first?.timestamp else { return nil }
                    return CGPoint(x: sample.timestamp.timeIntervalSince(origin), y: value)
                }
            }
            series = dots
            let values = dots.flatMap { $0.map(\.y) }
            low = values.min() ?? 0
            high = values.max() ?? 0
            summary = zip(dots, windows).map { samples, window in
                guard !samples.isEmpty else { return "—" }
                let ys = samples.map(\.y)
                return CNL10n.format("均值 %.2f · 极差 %.2f · 缺测 %d", ys.reduce(0,+)/Double(ys.count),
                                    (ys.max() ?? 0) - (ys.min() ?? 0), window.samples.count - ys.count)
            }.joined(separator: " → ")
        }
    }

    private var tracks: [Track] {
        guard let baseline, let candidate,
              case .comparable = SustainedLoadComparator.compare(baseline: baseline, candidate: candidate,
                                                                  isFanless: fanless) else { return [] }
        let windows = [baseline, candidate]
        var result = [Track(\.frequencyGHz, "GHz", 120, windows), Track(\.watts, "W", 120, windows),
                      Track(\.temperatureCelsius, "°C", 180, windows)]
        if !fanless { result.append(Track(\.observedRPM, "RPM", 220, windows)) }
        return result
    }

    var body: some View {
        let preparation = MotionPreparation { tracks }
        let rows = preparation.value
        VStack(alignment: .leading, spacing: 4) {
            Text(CNL10n.string("空心为基线，实心为对比。按相对时间对齐，缺测处断线。"))
                .font(.caption).foregroundStyle(.secondary)
            MotionCanvas(unit: .load, value: rows, preparationMilliseconds: preparation.milliseconds,
                         animate: { _, target, _, _ in !target.isEmpty }) {
                ctx, size, _, rows, progress in
                for (i, row) in rows.enumerated() {
                    let y = CGFloat(i) * 56 + 6
                    let width = max(0, size.width - 12)
                    func map(_ point: CGPoint) -> CGPoint {
                        CGPoint(x: 6 + width * point.x / row.span,
                                y: y + (row.high > row.low ? 44 * (row.high-point.y)/(row.high-row.low) : 22))
                    }
                    ctx.saveGState()
                    ctx.clip(to: CGRect(x: 0, y: y-5, width: size.width * MotionCircuitBreaker.damped(progress*240/row.duration), height: 54))
                    ctx.setLineWidth(1.6)
                    for s in 0..<2 {
                        let ink: NSColor = s == 0 ? .secondaryLabelColor : .systemTeal
                        ctx.setStrokeColor(ink.cgColor)
                        ctx.setFillColor(ink.cgColor)
                        for segment in row.curves[s] {
                            ctx.move(to: map(segment.start))
                            ctx.addCurve(to: map(segment.end), control1: map(segment.control1), control2: map(segment.control2))
                        }
                        ctx.strokePath()
                        for dot in row.series[s] {
                            let c = map(dot)
                            if s == 0 { ctx.strokeEllipse(in: CGRect(x: c.x-4, y: c.y-4, width: 8, height: 8)) }
                            else { ctx.fillEllipse(in: CGRect(x: c.x-2.5, y: c.y-2.5, width: 5, height: 5)) }
                        }
                    }
                    ctx.restoreGState()
                }
            }
            .frame(height: max(2, CGFloat(rows.count)*56))
            .overlay(alignment: .leading) {
                VStack(alignment: .trailing, spacing: 0) {
                    ForEach(rows, id: \.unit) { row in
                        Text(row.unit).frame(height: 56)
                    }
                }.offset(x: -42)
            }
            .padding(.leading, 46)
            .accessibilityHidden(true)
            ForEach(rows, id: \.unit) { row in
                Text(verbatim: row.unit + "   " + row.summary)
            }
        }.font(.caption.monospacedDigit())
    }
}

struct VolumeBranch: View {
    let receipt: VolumeReceipt?
    let eligible, blocked: Int
    private struct Branch: Equatable {
        let receipt: VolumeReceipt?
        let preview, stops: Int
    }
    var body: some View {
        let preparation = MotionPreparation { Branch(receipt: receipt, preview: eligible, stops: blocked) }
        let branch = preparation.value
        MotionCanvas(unit: .volume, value: branch, preparationMilliseconds: preparation.milliseconds,
                     animate: { old, new, _, _ in
            new.receipt != nil && old.receipt != new.receipt
        }) { ctx, size, _, event, p in
            let preview = event.preview, stops = event.stops
            let success = event.receipt != nil && preview > 0
            guard success || preview + stops > 0 else { return }
            let allowed = success || preview > 0
            let ink: NSColor = success ? .systemGreen : (allowed ? .systemTeal : .systemOrange)
            ctx.setStrokeColor(ink.cgColor)
            ctx.setLineWidth(2)
            if !success && allowed { ctx.setLineDash(phase: 0, lengths: [5,4]) }
            let w = max(size.width - 12, 0)
            ctx.clip(to: CGRect(x: 0, y: 0, width: size.width * p, height: size.height))
            ctx.strokeEllipse(in: CGRect(x: 1, y: 16, width: 8, height: 8))
            ctx.move(to: CGPoint(x: 9, y: 20))
            ctx.addLine(to: CGPoint(x: w*0.45, y: 20))
            if allowed {
                for y: CGFloat in [7,33] {
                    ctx.move(to: CGPoint(x: w*0.45, y: 20))
                    ctx.addCurve(to: CGPoint(x: w, y: y), control1: CGPoint(x: w*0.65, y: 20), control2: CGPoint(x: w*0.55, y: y))
                    ctx.strokeEllipse(in: CGRect(x: w, y: y-4, width: 8, height: 8))
                }
            } else {
                ctx.move(to: CGPoint(x: w*0.45, y: 12))
                ctx.addLine(to: CGPoint(x: w*0.45, y: 28))
            }
            ctx.strokePath()
        }.frame(height: 40).accessibilityHidden(true)
        if receipt == nil && eligible > 0 {
            Text(CNL10n.string("虚线为同卷共享预演，原件保留。")).font(.caption)
        }
        if let receipt {
            Text(CNL10n.format("已验证共享 %d 个副本 · 卷可用差 %@", receipt.copies,
                receipt.delta.map { CleanNestDisplayPath.signedByteDelta($0) } ?? "—"))
                .font(.caption.monospacedDigit())
        }
    }
}
