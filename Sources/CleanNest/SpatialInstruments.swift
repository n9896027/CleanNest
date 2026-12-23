import SwiftUI
import CleanNestCore

struct InstrumentLabel: Equatable {
    let title: String
    let value: String
    let detail: String
    let reading: InstrumentScene.Reading
    var shield = false
    var spoken: String { [title, value, detail].filter { !$0.isEmpty }.joined(separator: ", ") }

    static func gib(_ bytes: Int64?) -> String {
        guard let bytes else { return "—" }
        return String(format: "%.2f GiB", Double(bytes) / 1_073_741_824)
    }

    static func thermal(_ temperature: Double?, _ watts: Double?, _ rpm: Double?) -> Self {
        func number(_ value: Double?, _ unit: String) -> String {
            guard let value, value.isFinite else { return "—" }
            return String(format: unit, value)
        }
        return .init(title: CNL10n.string("散热与功耗"), value: number(temperature, "%.1f °C"),
                     detail: number(watts, "%.1f W") + "  ·  " + number(rpm, "%.0f RPM"),
                     reading: .init(amount: 0, finish: (temperature ?? 0) >= 90 ? .brick : .bronze))
    }
}

private struct PlateRegion: Shape {
    let scene: InstrumentScene
    let index: Int
    func path(in rect: CGRect) -> Path {
        guard let plate = InstrumentMesh(size: rect.size, scene: scene).plates.first(where: { $0.index == index })
        else { return Path() }
        var shape = Path(InstrumentOptics.path(plate.outline()))
        let a = plate.outline(), b = plate.outline(drop: plate.thickness)
        for i in a.indices {
            let next = (i + 1) % a.count
            if a[i].x > a[next].x {
                shape.addPath(Path(InstrumentOptics.path([a[i], a[next], b[next], b[i]])))
            }
        }
        return shape
    }
}

struct InstrumentPanel: View {
    let title: String
    let style: InstrumentScene.Style
    let rows: [InstrumentLabel]
    var generation = 0
    var inspected: Int?
    var route: ((Int) -> Void)?
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focused: Int?
    @State private var hovered: Int?
    @State private var angle = 0.0
    private var selected: Int? { hovered ?? focused ?? inspected }
    private var dark: Bool { scheme == .dark }
    private var ink: Color { dark ? Color.white : Color(red: 0.14, green: 0.13, blue: 0.11) }
    private var secondary: Color {
        dark ? Color(red: 0.83, green: 0.80, blue: 0.74) : Color(red: 0.32, green: 0.29, blue: 0.24)
    }

    private func stageReadings() -> [InstrumentScene.Reading] {
        guard style == .relief, !rows.isEmpty else { return rows.map(\.reading) }
        var result = rows.map(\.reading)
        let seed = result
        while result.count < 4 {
            let source = seed[result.count % seed.count]
            result.append(.init(amount: max(1, source.amount * 0.22), finish: source.finish,
                                protectedFraction: source.protectedFraction))
        }
        return result
    }

    var body: some View {
        let scene = InstrumentScene(style: style, dark: dark, readings: stageReadings(),
                                    selected: selected, parallax: angle, generation: generation)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: style == .storage ? "square.3.layers.3d" : "cpu")
                    .accessibilityHidden(true)
                Text(title).font(.system(size: 17, weight: .semibold))
                Spacer(minLength: 0)
                HStack(spacing: 3) {
                    ForEach(0..<4) { i in
                        Rectangle().frame(width: 11, height: 2).opacity(selected == i ? 1 : 0.25)
                    }
                }
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 20).padding(.top, 17)
            HStack(spacing: 6) {
                MotionCanvas(unit: style == .storage ? .overview : .volume, value: scene, requiresFocus: true,
                             animate: { a, b, _, _ in
                                 a.selected != b.selected || a.parallax != b.parallax || a.generation != b.generation
                             }, mix: InstrumentScene.mix, paint: InstrumentOptics.render)
                    .accessibilityHidden(true)
                    .overlay { hitRegions(scene) }
                    .frame(minWidth: 155, maxWidth: .infinity)
                VStack(spacing: 0) {
                    ForEach(rows.indices, id: \.self) { i in
                        Group {
                            if let route {
                                Button { route(i) } label: { label(rows[i], i) }
                                    .buttonStyle(.plain)
                                    .focused($focused, equals: i)
                                    .accessibilityLabel(rows[i].spoken)
                            } else {
                                label(rows[i], i)
                                    .focusable()
                                    .focused($focused, equals: i)
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel(rows[i].spoken)
                            }
                        }
                        .frame(maxHeight: .infinity)
                        .onHover { active in inspect(i, active: active) }
                    }
                }
                .padding(.vertical, 28)
                .frame(minWidth: 210, idealWidth: 320, maxWidth: 428)
            }
            .frame(height: style == .storage ? 344 : 310)
            .padding(.horizontal, 16)
        }
        .foregroundStyle(ink)
        .background {
            let colors = dark ? [0x1B1A18, 0x131210] : [0xF5F2EB, 0xEFECE4]
            RoundedRectangle(cornerRadius: 22)
                .fill(LinearGradient(colors: colors.map { Color(cgColor: InstrumentOptics.color($0)) },
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(secondary.opacity(0.28), lineWidth: 0.8))
                .overlay(RoundedRectangle(cornerRadius: 20).inset(by: 2).strokeBorder(.white.opacity(dark ? 0.09 : 0.78)))
        }
        .transaction { $0.disablesAnimations = true }
    }

    private func inspect(_ i: Int, active: Bool) {
        if active { hovered = i }
        else if hovered == i { hovered = nil }
    }

    private func hitRegions(_ scene: InstrumentScene) -> some View {
        GeometryReader { proxy in
            let bounds = CGRect(origin: .zero, size: proxy.size)
            let order = InstrumentMesh(size: bounds.size, scene: scene).plates.reversed().map(\.index)
            let find: (CGPoint) -> Int? = { point in
                order.first { PlateRegion(scene: scene, index: $0).path(in: bounds).contains(point) }
            }
            Color.clear.contentShape(Rectangle())
                .onTapGesture { point in
                    if let index = find(point) { route?(index) }
                }
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        hovered = find(point)
                        let delta = (point.x - bounds.midX) / max(1, bounds.midX)
                        angle = min(3, max(-3, (3 * delta).rounded()))
                    case .ended:
                        hovered = nil
                        angle = 0
                    }
                }
        }
        .accessibilityHidden(true)
    }

    private func label(_ row: InstrumentLabel, _ index: Int) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    if row.shield {
                        Image(systemName: "shield.fill").font(.system(size: 11))
                            .foregroundStyle(Color(cgColor: InstrumentOptics.color(dark ? 0xD4B483 : 0x805826)))
                            .accessibilityHidden(true)
                    }
                    Text(row.title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1).truncationMode(.middle)
                }
                Text(row.value)
                    .font(.system(size: 17, weight: .medium, design: .rounded)).monospacedDigit()
                if !row.detail.isEmpty {
                    Text(row.detail).font(.system(size: 11, weight: .medium)).monospacedDigit()
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(secondary)
                }
            }
            Spacer(minLength: 0)
            if route != nil {
                Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold))
                    .frame(width: 25, height: 25)
                    .background(secondary.opacity(0.10), in: Circle())
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(secondary.opacity(selected == index ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
    }
}

struct StorageWaferStage: View {
    @EnvironmentObject var store: AppStore
    var inspected: Int?
    private var report: StorageSlimmingReport? { store.spaceAdvisorReport?.storageSlimming }

    static func rows(_ stage: SpatialStorageStageSnapshot?) -> [InstrumentLabel] {
        let categories: [SpatialStorageStageSnapshot.Category] = [.regularCaches, .worktreeBuilds, .localModels, .toolchains]
        let names = [CNL10n.string("系统与常规缓存"), CNL10n.string("工作树构建缓存"),
                     CNL10n.string("本地模型"), CNL10n.string("工具链版本")]
        return categories.enumerated().map { index, category in
            let layers = stage?.layers.filter { $0.category == category } ?? []
            let bytes = layers.reduce(Int64(0)) { $0 + $1.allocatedBytes }
            let safe = layers.reduce(Int64(0)) { $0 + $1.reclaimableBytes }
            let protected = layers.reduce(Int64(0)) { $0 + $1.protectedBytes }
            var details = [String]()
            if category != .localModels { details.append(CNL10n.format("可回收 %@", CleanNestFormatting.bytes(safe))) }
            if category == .localModels || protected > 0 {
                details.append(CNL10n.format("使用中 %@", CleanNestFormatting.bytes(protected)))
            }
            let ratio = bytes == 0 ? 0 : Double(protected) / Double(bytes)
            return .init(title: names[index], value: stage == nil ? "—" : CleanNestFormatting.bytes(bytes),
                         detail: stage == nil ? CNL10n.string("等待扫描") : details.joined(separator: " · "),
                         reading: .init(amount: Double(bytes), finish: safe > 0 ? .emerald : .titanium,
                                        protectedFraction: ratio), shield: protected > 0)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            InstrumentPanel(title: CNL10n.string("存储分层"), style: .storage, rows: Self.rows(report?.stage),
                            generation: report?.stage.allocatedBytes.hashValue ?? 0, inspected: inspected) { index in
                switch index {
                case 0: store.selection = .cleanup
                case 1: store.openWorktreeReview()
                case 2: store.selection = .models
                default: store.selection = .spaceAdvisor
                }
            }
            HStack {
                if let count = report?.prescriptions.count, count > 0 {
                    Button {
                        store.selection = .spaceAdvisor
                    } label: {
                        Label(CNL10n.format("%d 条配置建议", count), systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                }
                Spacer()
                Button {
                    Task { await store.runSpaceSavingAdvisorScan() }
                } label: {
                    Label(CNL10n.string("扫描存储分层"), systemImage: "arrow.clockwise")
                }
                .disabled(store.spaceAdvisorIsRunning || store.isWorking)
            }
        }
    }
}
