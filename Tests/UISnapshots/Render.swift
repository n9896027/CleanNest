import AppKit
import SwiftUI
import CleanNestCore
@testable import CleanNest

struct Node {
    let role: String
    let name: String
    let value: String
    let frame: CGRect
    var text: String { name + " " + value }
}

// SwiftUI's AX nodes implement AppKit's selectors without formally conforming to
// NSAccessibilityProtocol. Query only the current process, never the system-wide AX tree.
@MainActor
func nodes(_ item: NSObject, window: NSWindow, depth: Int = 0) -> [Node] {
    precondition(depth < 60)
    func read(_ key: String) -> Any? {
        let selector = "accessibility" + key
        return item.responds(to: NSSelectorFromString(selector)) ? item.value(forKey: selector) : nil
    }
    let role = read("Role") as? String ?? ""
    if role == "AXScrollBar" { return [] }
    var result = [Node]()
    if let rect = (read("Frame") as? NSValue)?.rectValue {
        var name = read("Label") as? String ?? read("Title") as? String ?? ""
        // Native popups can associate a separate static text node as the title.
        if name.isEmpty, role == "AXPopUpButton",
           let title = read("TitleUIElement") as? NSObject,
           title.responds(to: NSSelectorFromString("accessibilityValue")) {
            name = title.value(forKey: "accessibilityValue") as? String ?? ""
        }
        let value = read("Value") as? String ?? ""
        result.append(Node(role: role, name: name, value: value, frame: window.convertFromScreen(rect)))
    }
    for child in read("Children") as? [NSObject] ?? [] {
        result += nodes(child, window: window, depth: depth + 1)
    }
    return result
}

struct Measurement: Encodable {
    let id: String
    var errors: [String] = []
    var saturatedAccent = 0
    var peak = 0
    var first = ""
    var mean = 0.0
    var contrast: Double?
    var controls = 0
    var frames = 0
    var minX: CGFloat?
    var maxX: CGFloat?
    var risk: [String] = []

    mutating func check(_ valid: Bool, _ reason: String) {
        if !valid { errors.append(reason) }
    }

    mutating func geometry(_ rect: CGRect, _ name: String, in box: CGRect) {
        frames += 1
        if rect.minX.isFinite { minX = min(minX ?? rect.minX, rect.minX) }
        if rect.maxX.isFinite { maxX = max(maxX ?? rect.maxX, rect.maxX) }
        check(rect.size.width > 0 && rect.size.height > 0 && rect.minY.isFinite && rect.maxY.isFinite &&
              rect.minX >= box.minX && rect.maxX <= box.maxX, "\(name) \(rect)")
    }
}

@MainActor
struct Suite {
    let language: String
    let dark: Bool
    let size: CGSize

    func render(_ name: String, _ view: AnyView, _ expected: [String], store: AppStore) throws {
        let id = "\(name)/\(language)/\(dark ? "dark" : "light")/\(Int(size.width))"
        var row = Measurement(id: id)
        let page = pages.contains { $0.0 == name }
        let hud = name.hasPrefix("hud-")
        let root = view.frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(CNTheme.stage)
            .environmentObject(store)
            .environment(LiveSurfaceGate(observeSystem: false))
            .environment(SurfaceInteractionState())
            .environment(\.locale, Locale(identifier: language))
            .environment(\.colorScheme, dark ? .dark : .light)
            .transaction { $0.disablesAnimations = true }
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        let box = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: box, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame = box
        window.contentView = host
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.045))
        host.layoutSubtreeIfNeeded()
        row.check(!window.isVisible && host.bounds == box, "offscreen viewport \(host.bounds)")
        window.display()
        CATransaction.flush()
        let context = CGContext(data: nil, width: Int(size.width) * 2, height: Int(size.height) * 2,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.translateBy(x: 0, y: size.height * 2)
        context.scaleBy(x: 2, y: -2)
        host.layer!.render(in: context)
        guard let image = context.makeImage() else { throw CocoaError(.coderInvalidValue) }
        if let directory = ProcessInfo.processInfo.environment["SNAPSHOT_OUTPUT"] {
            let file = URL(fileURLWithPath: directory)
                .appendingPathComponent(id.replacingOccurrences(of: "/", with: "-") + ".png")
            guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            else { throw CocoaError(.coderInvalidValue) }
            try png.write(to: file)
        }
        let bitmap = Bitmap(image, size: size)
        (row.saturatedAccent, row.first, row.peak, row.mean) = bitmap.scan()
        row.check(dark ? row.mean < 0.45 : row.mean > 0.55, "theme mismatch")
        let tree = nodes(host, window: window)
        let allText = tree.map(\.text).joined(separator: "\n")
        for token in expected {
            row.check(!token.isEmpty && allText.contains(token), "missing AX \(token)")
        }
        let controls = tree.filter { ["AXButton", "AXCheckBox", "AXPopUpButton"].contains($0.role) }
        row.controls = controls.count
        if name == "pro" {
            row.check(controls.contains {
                $0.role == "AXCheckBox" && $0.name == CNL10n.string("桌面遥测胶囊")
            }, "missing native switch or forwarded label")
            let headerNames = Set([
                CNL10n.string("许可状态"),
                CNL10n.string("管理许可"),
                CNL10n.string("刷新遥测")
            ])
            let headerActions = controls.filter {
                $0.role == "AXButton" && headerNames.contains($0.name)
            }
            row.check(headerActions.count == 2, "missing Pro header actions")
            for action in headerActions {
                row.geometry(action.frame, "Pro header action", in: box)
                row.check(box.contains(action.frame), "Pro header action clipped")
                row.check(!action.name.contains("…") && !action.name.contains("..."),
                          "Pro header action truncated")
            }
        }
        for button in controls where box.intersects(button.frame) &&
            button.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            row.errors.append("unnamed \(button.role) \(button.frame)")
        }
        // A conservative single-line risk signal, not a claim of visible truncation.
        for node in tree where node.role == "AXStaticText" && node.name.isEmpty && node.value.count >= 18 &&
            node.frame.height <= 18 && box.contains(node.frame) && !node.value.contains("\n") {
            let width = (node.value as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 10)]).width
            if width > node.frame.width * 1.10 {
                row.risk.append("\(node.value.prefix(50)) [\(Int(width))/\(Int(node.frame.width))pt]")
            }
        }
        if page {
            // AX uses bottom-left coordinates (larger Y = nearer the top of the window).
            let titles = tree.filter { $0.role == "AXStaticText" && $0.value == expected[0] && $0.frame.maxY >= box.height * 0.50 }
            row.check(!titles.isEmpty, "no detail heading \(expected[0])")
            if let title = titles.max(by: { $0.frame.height < $1.frame.height }) {
                row.geometry(title.frame, "heading", in: box)
                row.check(box.contains(title.frame), "heading clipped")
                row.contrast = bitmap.contrast(title.frame)
                row.check(row.contrast! >= 4.5, "low title contrast")
            }
            // The optical glass navigation system replaces the fixed 232pt left sidebar with the bottom-center FloatingPillNav (6 workspaces).
            let navFont = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
            let bottomControls = controls.filter { $0.frame.midY < 96 && $0.frame.width > 40 }
            let floatingNav = FloatingPillNav.orderedWorkspaces.compactMap { ws -> (PrimaryWorkspace, Node)? in
                guard let btn = bottomControls.first(where: { $0.name == ws.displayName }) else { return nil }
                return (ws, btn)
            }
            row.check(floatingNav.count == 6, "floating pill nav collapsed (\(floatingNav.count))")
            for (ws, button) in floatingNav {
                row.geometry(button.frame, "floating-nav", in: box)
                let label = FloatingPillNav.shortLabel(for: ws)
                let textW = (label as NSString).size(withAttributes: [.font: navFont]).width
                row.check(button.frame.width >= ceil(textW) + 32, "floating-nav tab \(ws.rawValue) cramped (\(button.frame.width) < \(ceil(textW) + 32))")
            }
            for scroll in tree where scroll.role == "AXScrollArea" &&
                (scroll.frame.intersects(box) || scroll.frame.isEmpty || !scroll.frame.origin.x.isFinite ||
                 !scroll.frame.origin.y.isFinite) {
                row.geometry(scroll.frame, "scroll", in: box)
            }
        } else if hud {
            let panel = CGRect(x: box.midX - 222, y: box.midY - 32, width: 444, height: 64)
            row.check(controls.count == 2, "capsule buttons")
            for button in controls { row.geometry(button.frame, "capsule", in: panel) }
            row.check(bitmap.ink(panel, dark: dark) > 100, "blank capsule")
        } else if name == "update-prompt" {
            let panel = CGRect(x: box.midX - 270, y: box.midY - 230, width: 540, height: 460)
            row.check(controls.count >= 3, "update prompt actions")
            for button in controls { row.geometry(button.frame, "update-prompt", in: panel) }
            row.check(bitmap.ink(panel, dark: dark) > 100, "blank update prompt")
        }
        row.check(row.frames > 0, "no measured frames")
        print("RESULT", String(decoding: try JSONEncoder().encode(row), as: UTF8.self))
        fflush(stdout)
    }

    private final class ProbeInMemoryDefaults: UserDefaults, @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [String: Any] = [:]
        override init?(suiteName suitename: String?) { super.init(suiteName: nil) }
        convenience init() { self.init(suiteName: nil)! }
        override func object(forKey defaultName: String) -> Any? {
            lock.lock(); defer { lock.unlock() }; return storage[defaultName]
        }
        override func set(_ value: Any?, forKey defaultName: String) {
            lock.lock(); defer { lock.unlock() }
            if let value { storage[defaultName] = value } else { storage.removeValue(forKey: defaultName) }
        }
        override func removeObject(forKey defaultName: String) {
            lock.lock(); defer { lock.unlock() }; storage.removeValue(forKey: defaultName)
        }
        override func bool(forKey defaultName: String) -> Bool {
            (object(forKey: defaultName) as? Bool) ?? (object(forKey: defaultName) as? NSNumber)?.boolValue ?? false
        }
        override func integer(forKey defaultName: String) -> Int {
            (object(forKey: defaultName) as? Int) ?? (object(forKey: defaultName) as? NSNumber)?.intValue ?? 0
        }
        override func double(forKey defaultName: String) -> Double {
            (object(forKey: defaultName) as? Double) ?? (object(forKey: defaultName) as? NSNumber)?.doubleValue ?? 0
        }
        override func string(forKey defaultName: String) -> String? { object(forKey: defaultName) as? String }
        override func data(forKey defaultName: String) -> Data? { object(forKey: defaultName) as? Data }
        override func stringArray(forKey defaultName: String) -> [String]? { object(forKey: defaultName) as? [String] }
        override func removePersistentDomain(forName domainName: String) {
            lock.lock(); defer { lock.unlock() }; storage.removeAll()
        }
        override func synchronize() -> Bool { true }
    }

    /// `.cosmic` cool-cyan forbidden-zone scan (dark only: the Cosmic skin is always dark).
    func runCosmicCoolLeak() {
        CosmicCoolLeakSuite(language: language).run {
            let store = AppStore(settings: ProbeInMemoryDefaults(), demoModeOverride: true, startBackgroundTasks: false)
            store.suppressNextAutomaticScanForHistory = true
            return store
        }
    }

    func run() throws {
        func fixture() -> AppStore {
            let defaults = ProbeInMemoryDefaults()
            let store = AppStore(settings: defaults, demoModeOverride: true, startBackgroundTasks: false)
            store.suppressNextAutomaticScanForHistory = true
            store.appearancePreference = dark ? .dark : .light
            precondition(store.demoMode && store.systemSnapshot != nil && !store.cleanupCandidates.isEmpty)
            return store
        }
        for (name, item, title) in pages {
            try autoreleasepool {
                let store = fixture()
                defer { store.shutdownForTermination() }
                store.selection = item
                if item == .agentWorkspace { store.selectedAgentWorkspaceProvider = .codex }
                if item == .portRadar { store.processesAndPortsMode = .ports }
                if item == .status { freezeTelemetry(store) }
                if item == .activity { freezeOperationIDs(store) }
                let heading = item == .agentWorkspace ? CNL10n.format("%@ 占用详情", "Codex") : CNL10n.string(title)
                var tokens = [heading]
                if name == "models" { tokens.append(CNL10n.string("使用中保护")) }
                try render(name, AnyView(RootView()), tokens, store: store)
            }
        }
        for mode in [CapsuleThermalState.Mode.idle, .escort, .critical] {
            try autoreleasepool {
                let store = fixture()
                defer { store.shutdownForTermination() }
                let (view, tokens) = capsule(mode, store: store)
                try render("hud-\(mode)", view, tokens, store: store)
            }
        }
        try autoreleasepool {
            let store = fixture()
            defer { store.shutdownForTermination() }
            let (view, tokens) = updatePrompt(store)
            try render("update-prompt", view, tokens, store: store)
        }
    }
}

@main
struct Probe {
    @MainActor static func main() throws {
        let home = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath()
        let temp = URL(fileURLWithPath: "/private/tmp").resolvingSymlinksInPath()
        precondition(home.path.hasPrefix(temp.path + "/cleannest-ui-") &&
                     ProcessInfo.processInfo.environment["CLEANNEST_DEMO"] == "1")
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        // AppKit exposes this AX switch through Objective-C but not its Swift interface.
        precondition(NSApp.responds(to: NSSelectorFromString("setAccessibilityEnhancedUserInterface:")))
        NSApp.setValue(true, forKey: "accessibilityEnhancedUserInterface")
        let language = Bundle.main.preferredLocalizations[0]
        precondition(["en": "Overview", "zh-Hant": "總覽", "zh-Hans": "总览"][language] == CNL10n.string("总览"))
        precondition(Set(pages.map { $0.1.canonicalTabItem }) == Set(SidebarItem.allCases.map(\.canonicalTabItem)))
        precondition(Bitmap.saturatedAccent(128, 0, 255) && Bitmap.saturatedAccent(180, 0, 220) && !Bitmap.saturatedAccent(70, 0, 220))
        precondition(!Bitmap.saturatedAccent(75, 75, 100) && !Bitmap.saturatedAccent(0, 1, 255))
        precondition(!Bitmap.saturatedAccent(9, 9, 13) && !Bitmap.saturatedAccent(20, 10, 40) && Bitmap.saturatedAccent(22, 10, 43))
        let swatch = Bitmap.saturatedAccentControl().scan()
        print("CONTROL", swatch.count, swatch.peak, swatch.first)
        let unit = CGRect(x: 0, y: 0, width: 10, height: 10)
        var probe = Measurement(id: "negative controls")
        probe.geometry(.zero, "collapsed", in: unit)
        probe.geometry(unit.offsetBy(dx: 0.5, dy: 0), "overflow", in: unit)
        probe.geometry(unit.offsetBy(dx: .nan, dy: 0), "nonfinite", in: unit)
        precondition(probe.errors.count == 3)
        for dark in [false, true] {
            NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            for size in [CGSize(width: 900, height: 668), CGSize(width: 1440, height: 900)] {
                try Suite(language: language, dark: dark, size: size).run()
            }
        }
        precondition(CosmicCoolLeak.isCool(56, 189, 248) && CosmicCoolLeak.isCool(125, 211, 252) &&
                     !CosmicCoolLeak.isCool(223, 168, 127) && !CosmicCoolLeak.isCool(244, 220, 188) &&
                     !CosmicCoolLeak.isCool(10, 8, 6) && !CosmicCoolLeak.isCool(150, 160, 170))
        let cosmicControl = CosmicCoolLeak.control()
        print("COSMICCONTROL", cosmicControl.hits, cosmicControl.total)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        Suite(language: language, dark: true, size: CGSize(width: 1440, height: 900)).runCosmicCoolLeak()
    }
}
