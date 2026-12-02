import AppKit
import Darwin
import Foundation
import Quartz
import QuickLookThumbnailing
import SwiftUI
import CleanNestCore

@MainActor
enum ApplicationIconCache {
    private struct IconEntry {
        let deviceID: UInt64
        let fileID: UInt64
        let modifiedSeconds: Int
        let modifiedNanoseconds: Int
        let image: NSImage
    }

    private static var iconsByPath: [String: IconEntry] = [:]
    private static var bundleURLByIdentifier: [String: URL?] = [:]

    static func invalidate() {
        iconsByPath.removeAll(keepingCapacity: true)
        bundleURLByIdentifier.removeAll(keepingCapacity: true)
    }

    static func applicationURL(forBundleIdentifier identifier: String) -> URL? {
        if let cached = bundleURLByIdentifier[identifier] {
            if let url = cached, FileManager.default.fileExists(atPath: url.path) {
                return url
            }
            if cached == nil {
                return nil
            }
        }
        let resolved = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)
        if bundleURLByIdentifier.count >= 512 {
            bundleURLByIdentifier.removeAll(keepingCapacity: true)
        }
        bundleURLByIdentifier[identifier] = resolved
        return resolved
    }

    static func icon(forPath path: String) -> NSImage {
        var info = stat()
        let hasStat = path.withCString { stat($0, &info) } == 0
        if hasStat, let cached = iconsByPath[path],
           cached.deviceID == UInt64(bitPattern: Int64(info.st_dev)),
           cached.fileID == UInt64(info.st_ino),
           cached.modifiedSeconds == info.st_mtimespec.tv_sec,
           cached.modifiedNanoseconds == info.st_mtimespec.tv_nsec {
            return cached.image
        }

        let image = NSWorkspace.shared.icon(forFile: path)
        if hasStat {
            if iconsByPath.count >= 512 {
                iconsByPath.removeAll(keepingCapacity: true)
            }
            iconsByPath[path] = IconEntry(
                deviceID: UInt64(bitPattern: Int64(info.st_dev)),
                fileID: UInt64(info.st_ino),
                modifiedSeconds: info.st_mtimespec.tv_sec,
                modifiedNanoseconds: info.st_mtimespec.tv_nsec,
                image: image
            )
        }
        return image
    }
}

enum CleanNestDisplayPath {
    static let currentHomePath: String = FileManager.default.homeDirectoryForCurrentUser.path

    static func abbreviatingCurrentHome(_ path: String) -> String {
        if path == currentHomePath { return "~" }
        if path.hasPrefix(currentHomePath + "/") {
            return "~" + path.dropFirst(currentHomePath.count)
        }
        return path
    }

    static func signedByteDelta(_ bytes: Int64) -> String {
        if bytes > 0 { return "+" + CleanNestFormatting.bytes(bytes) }
        if bytes < 0 {
            let magnitude = bytes == Int64.min ? Int64.max : -bytes
            return "−" + CleanNestFormatting.bytes(magnitude)
        }
        return "0 B"
    }
}

/// Manages macOS native `QLPreviewPanel` strictly in read-only mode, gated by
/// `FilePreviewSafetyPolicy` so non-downloaded iCloud placeholders never trigger
/// implicit downloads.
@MainActor
final class QuickLookPreviewController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    final class PreviewItem: NSObject, QLPreviewItem {
        let previewItemURL: URL?
        let previewItemTitle: String?

        init(url: URL, title: String) {
            self.previewItemURL = url
            self.previewItemTitle = title
        }
    }

    static let shared = QuickLookPreviewController()

    private var items: [PreviewItem] = []
    private var ownerID: UUID?
    private var windowCloseObserver: NSObjectProtocol?

    var hasActiveItems: Bool { !items.isEmpty }

    static var isPreviewPanelVisible: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && (QLPreviewPanel.shared()?.isVisible == true)
    }

    private override init() {
        super.init()
        windowCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let closedWindow = notification.object as? NSWindow,
                  !(closedWindow is QLPreviewPanel) else { return }
            Task { @MainActor [weak self] in
                self?.dismiss()
            }
        }
    }

    @discardableResult
    func togglePreview(url: URL, title: String? = nil, ownerID: UUID) -> Bool {
        guard case .allowed(let safeURL) = FilePreviewSafetyPolicy.evaluate(url: url) else {
            return false
        }
        if QLPreviewPanel.sharedPreviewPanelExists(),
           let panel = QLPreviewPanel.shared(),
           panel.isVisible,
           items.first?.previewItemURL == safeURL {
            dismiss()
            return true
        }
        return present(safeURL: safeURL, title: title ?? safeURL.lastPathComponent, ownerID: ownerID)
    }

    @discardableResult
    func preview(url: URL, title: String? = nil, ownerID: UUID) -> Bool {
        guard case .allowed(let safeURL) = FilePreviewSafetyPolicy.evaluate(url: url) else {
            return false
        }
        return present(safeURL: safeURL, title: title ?? safeURL.lastPathComponent, ownerID: ownerID)
    }

    private func present(safeURL: URL, title: String, ownerID: UUID) -> Bool {
        items = [PreviewItem(url: safeURL, title: title)]
        self.ownerID = ownerID
        guard let panel = QLPreviewPanel.shared() else { return false }
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.currentPreviewItemIndex = 0
        if !panel.isVisible {
            panel.makeKeyAndOrderFront(nil)
        }
        return true
    }

    func attach(to panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
    }

    func detach(from panel: QLPreviewPanel) {
        if panel.dataSource === self {
            panel.dataSource = nil
        }
        if panel.delegate === self {
            panel.delegate = nil
        }
        items.removeAll(keepingCapacity: false)
        ownerID = nil
    }

    func dismiss(ownerID: UUID? = nil) {
        if let ownerID, self.ownerID != ownerID { return }
        if QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared() {
            if panel.isVisible {
                panel.orderOut(nil)
            }
            if panel.dataSource === self {
                panel.dataSource = nil
            }
            if panel.delegate === self {
                panel.delegate = nil
            }
        }
        items.removeAll(keepingCapacity: false)
        self.ownerID = nil
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { items.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        MainActor.assumeIsolated {
            guard items.indices.contains(index) else { return nil }
            return items[index]
        }
    }
}

/// Strictly bounded lazy thumbnail cache for images, videos, and PDFs.
/// Every request is pre-screened by `FilePreviewSafetyPolicy` so non-downloaded
/// iCloud placeholders are skipped without triggering hidden downloads.
@MainActor
final class FileThumbnailCache {
    static let shared = FileThumbnailCache()

    private let cache: NSCache<NSString, NSImage>

    private init() {
        let storage = NSCache<NSString, NSImage>()
        storage.countLimit = 96
        storage.totalCostLimit = 8 * 1_024 * 1_024
        self.cache = storage
    }

    func invalidate() {
        cache.removeAllObjects()
    }

    func thumbnail(
        for url: URL,
        pointSize: CGFloat,
        scale: CGFloat
    ) async -> NSImage? {
        guard FilePreviewSafetyPolicy.supportsRichThumbnail(for: url) else { return nil }
        let safeScale = max(1, min(3, scale))
        let roundedSize = max(16, min(160, Int(pointSize.rounded())))

        let probeResult = await Task.detached(priority: .utility) { () -> (url: URL, cacheKey: String)? in
            guard case .allowed(let safeURL) = FilePreviewSafetyPolicy.evaluate(url: url) else {
                return nil
            }
            var info = stat()
            guard safeURL.path.withCString({ Darwin.lstat($0, &info) }) == 0 else {
                return nil
            }
            let key = "\(safeURL.path)|\(info.st_dev)|\(info.st_ino)|\(info.st_mtimespec.tv_sec)|\(info.st_mtimespec.tv_nsec)|\(roundedSize)|\(Int(safeScale))"
            return (safeURL, key)
        }.value

        guard !Task.isCancelled, let probeResult else { return nil }
        let cacheKey = probeResult.cacheKey as NSString
        if let cached = cache.object(forKey: cacheKey) {
            return cached
        }

        let request = QLThumbnailGenerator.Request(
            fileAt: probeResult.url,
            size: CGSize(width: CGFloat(roundedSize), height: CGFloat(roundedSize)),
            scale: safeScale,
            representationTypes: .thumbnail
        )

        let generated: NSImage? = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
                    continuation.resume(returning: representation?.nsImage)
                }
            }
        } onCancel: {
            QLThumbnailGenerator.shared.cancel(request)
        }

        guard !Task.isCancelled, let image = generated else { return nil }
        let estimatedCost = Self.estimatedByteCost(of: image, fallbackDimension: roundedSize * Int(safeScale))
        cache.setObject(image, forKey: cacheKey, cost: estimatedCost)
        return image
    }

    private static func estimatedByteCost(of image: NSImage, fallbackDimension: Int) -> Int {
        if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return max(1, cgImage.bytesPerRow * cgImage.height)
        }
        return max(1, fallbackDimension * fallbackDimension * 4)
    }
}

struct LazyFileThumbnailView: View {
    @Environment(\.displayScale) private var displayScale
    let url: URL
    let fallbackSymbol: String
    var tint: Color = CNTheme.accent
    var size: CGFloat = 34
    var cornerRadius: CGFloat = 8

    @State private var thumbnail: NSImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Group {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipped()
                    .clipShape(shape)
                    .contentShape(shape)
                    .overlay(
                        shape
                            .stroke(Color.primary.opacity(0.10), lineWidth: 0.6)
                    )
            } else {
                CNIconTile(symbol: fallbackSymbol, tint: tint, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .contentShape(shape)
        .task(id: url) {
            thumbnail = nil
            thumbnail = await FileThumbnailCache.shared.thumbnail(
                for: url,
                pointSize: size,
                scale: displayScale
            )
        }
    }
}

@MainActor
private final class QuickLookSpaceMonitorCoordinator: ObservableObject {
    var targetURL: URL?
    var targetTitle: String?
    var isEnabled = true
    let ownerID = UUID()
    private var monitor: Any?

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isEnabled else { return event }
            guard event.keyCode == 49 else { return event }
            let relevantModifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard relevantModifiers.isEmpty else { return event }
            guard let keyWindow = NSApp.keyWindow, event.window === keyWindow else { return event }
            guard keyWindow.attachedSheet == nil, keyWindow.sheetParent == nil, NSApp.modalWindow == nil else {
                return event
            }
            if keyWindow.firstResponder is NSTextView { return event }
            if let inputClient = keyWindow.firstResponder as? NSTextInputClient, inputClient.hasMarkedText() {
                return event
            }
            guard let url = self.targetURL else { return event }
            if QuickLookPreviewController.shared.togglePreview(
                url: url,
                title: self.targetTitle,
                ownerID: self.ownerID
            ) {
                return nil
            }
            return event
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        QuickLookPreviewController.shared.dismiss(ownerID: ownerID)
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}

private struct QuickLookSpaceHandlerModifier: ViewModifier {
    let url: URL?
    let title: String?
    let isEnabled: Bool
    @StateObject private var coordinator = QuickLookSpaceMonitorCoordinator()

    func body(content: Content) -> some View {
        content
            .onAppear {
                coordinator.targetURL = url
                coordinator.targetTitle = title
                coordinator.isEnabled = isEnabled
                coordinator.start()
            }
            .onChange(of: url) { _, newValue in
                coordinator.targetURL = newValue
            }
            .onChange(of: title) { _, newValue in
                coordinator.targetTitle = newValue
            }
            .onChange(of: isEnabled) { _, newValue in
                coordinator.isEnabled = newValue
            }
            .onDisappear {
                coordinator.stop()
            }
    }
}

extension View {
    func quickLookSpaceHandler(
        url: URL?,
        title: String? = nil,
        isEnabled: Bool = true
    ) -> some View {
        modifier(QuickLookSpaceHandlerModifier(url: url, title: title, isEnabled: isEnabled))
    }
}
