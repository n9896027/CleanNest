import AppKit
import SwiftUI
import CleanNestCore
@testable import CleanNest

/// `.cosmic` warm-obsidian skin cool-cyan forbidden zone.
///
/// A sample is a leak when H ∈ [175°, 230°], S > 0.32 and V > 0.28. Only opaque samples
/// (alpha ≥ 0.90, i.e. real panel / window pixels) are counted, so transparent desktop
/// wallpaper around an NSPanel can never pass or fail the gate.
enum CosmicCoolLeak {
    static func isCool(_ r: Int, _ g: Int, _ b: Int) -> Bool {
        let mx = max(r, g, b), mn = min(r, g, b)
        guard mx > 0, mx > mn else { return false }
        let delta = Double(mx - mn)
        guard Double(mx) > 0.28 * 255, delta / Double(mx) > 0.32 else { return false }
        var hue: Double
        if mx == r {
            hue = 60 * (Double(g - b) / delta)
        } else if mx == g {
            hue = 60 * (Double(b - r) / delta + 2)
        } else {
            hue = 60 * (Double(r - g) / delta + 4)
        }
        if hue < 0 { hue += 360 }
        return hue >= 175 && hue <= 230
    }

    static func scan(_ image: CGImage) -> (hits: Int, total: Int, first: String) {
        let width = image.width, height = image.height
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                    CGBitmapInfo.byteOrder32Big.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self),
                                        count: width * height * 4)
        var hits = 0, total = 0
        var first = ""
        for i in 0..<(width * height) {
            let p = 4 * i
            let a = Int(bytes[p + 3])
            guard a >= 230 else { continue }
            total += 1
            let r = min(255, Int(bytes[p]) * 255 / a)
            let g = min(255, Int(bytes[p + 1]) * 255 / a)
            let b = min(255, Int(bytes[p + 2]) * 255 / a)
            if isCool(r, g, b) {
                if hits == 0 { first = "\(i % width),\(i / width) rgb(\(r),\(g),\(b))" }
                hits += 1
            }
        }
        return (hits, total, first)
    }

    /// Synthetic glacial-cyan (#38BDF8) block on warm obsidian: proves the scanner rejects a real leak.
    static func control() -> (hits: Int, total: Int, first: String) {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        func fill(_ rgb: [CGFloat], inset: CGFloat) {
            context.setFillColor(CGColor(colorSpace: space, components: rgb.map { $0 / 255 } + [1])!)
            context.fill(CGRect(x: 0, y: 0, width: 16, height: 16).insetBy(dx: inset, dy: inset))
        }
        fill([10, 8, 6], inset: 0)
        fill([56, 189, 248], inset: 6)
        return scan(context.makeImage()!)
    }
}

/// Offscreen `.cosmic` surfaces that carry no cinematic plate pixels: menu bar popovers,
/// desktop NSPanel cards, the telemetry capsule, the overview console and settings.
@MainActor
struct CosmicCoolLeakSuite {
    let language: String

    private func image(_ name: String, _ view: AnyView, size: CGSize, store: AppStore) -> CGImage? {
        let root = view
            .frame(width: size.width, height: size.height)
            .environmentObject(store)
            .environment(LiveSurfaceGate(observeSystem: false))
            .environment(SurfaceInteractionState())
            .environment(\.cnVisualSkin, .cosmic)
            .environment(\.locale, Locale(identifier: language))
            .environment(\.colorScheme, .dark)
            .transaction { $0.disablesAnimations = true }
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        let box = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: box, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        defer { window.contentView = nil; window.close() }
        window.appearance = NSAppearance(named: .darkAqua)
        host.frame = box
        window.contentView = host
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.045))
        host.layoutSubtreeIfNeeded()
        window.display()
        CATransaction.flush()
        let context = CGContext(data: nil, width: Int(size.width) * 2, height: Int(size.height) * 2,
                                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.translateBy(x: 0, y: size.height * 2)
        context.scaleBy(x: 2, y: -2)
        host.layer?.render(in: context)
        let result = context.makeImage()
        if let directory = ProcessInfo.processInfo.environment["SNAPSHOT_OUTPUT"], let result {
            let file = URL(fileURLWithPath: directory).appendingPathComponent("cosmic-\(name)-\(language).png")
            if let destination = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil) {
                CGImageDestinationAddImage(destination, result, nil)
                CGImageDestinationFinalize(destination)
            }
        }
        return result
    }

    private func report(_ name: String, _ image: CGImage?) {
        guard let image else {
            print("COSMIC", #"{"id":"\#(name)/\#(language)","hits":-1,"total":0,"first":"render failed"}"#)
            return
        }
        let result = CosmicCoolLeak.scan(image)
        let payload: [String: Any] = ["id": "\(name)/\(language)", "hits": result.hits,
                                      "total": result.total, "first": result.first]
        let data = try! JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        print("COSMIC", String(decoding: data, as: UTF8.self))
    }

    func run(fixture: () -> AppStore) {
        func cosmicStore() -> AppStore {
            let store = fixture()
            store.appearancePreference = .dark
            store.forcedVisualSkinOverride = .cosmic
            precondition(store.effectiveVisualSkin == .cosmic && CNThemeSkinContext.isCosmic)
            return store
        }
        let obsidian = CNSurfaceTokens.cosmicObsidianGlass
        autoreleasepool {
            let store = cosmicStore()
            defer { store.shutdownForTermination() }
            report("menubar-monitor", image("menubar-monitor", AnyView(
                MenuBarMonitorPopover(viewModel: MenuBarPopoverViewModel(), onClosePopover: {})
            ), size: CGSize(width: 400, height: 736), store: store))
        }
        autoreleasepool {
            let store = cosmicStore()
            defer { store.shutdownForTermination() }
            report("menubar-model", image("menubar-model", AnyView(LocalModelMenuBarPopover()),
                                          size: CGSize(width: 380, height: 306), store: store))
        }
        for kind in DesktopWidgetCardKind.allCases {
            autoreleasepool {
                let store = cosmicStore()
                defer { store.shutdownForTermination() }
                let surface = DesktopWidgetHUDCardSurface(
                    kind: kind,
                    snapshot: store.currentWidgetPreviewSnapshot(),
                    diskTotalBytes: store.diskTotalBytes,
                    onOpenDestination: { _ in },
                    onOpenSpaceAdvisor: {}
                )
                .padding(DesktopWidgetCardKind.shadowOutset)
                report("widget-\(kind)", image("widget-\(kind)", AnyView(surface), size: kind.panelSize, store: store))
            }
        }
        autoreleasepool {
            let store = cosmicStore()
            defer { store.shutdownForTermination() }
            let (view, _) = capsule(.idle, store: store)
            report("capsule", image("capsule", view, size: CGSize(width: 444, height: 64), store: store))
        }
        autoreleasepool {
            let store = cosmicStore()
            defer { store.shutdownForTermination() }
            store.selection = .overview
            report("overview", image("overview", AnyView(OverviewView().background(obsidian)),
                                     size: CGSize(width: 1440, height: 900), store: store))
        }
        autoreleasepool {
            let store = cosmicStore()
            defer { store.shutdownForTermination() }
            store.selection = .settings
            report("settings", image("settings", AnyView(SettingsView().background(obsidian)),
                                     size: CGSize(width: 1440, height: 900), store: store))
        }
        CNThemeSkinContext.activate(.aurora)
    }
}
