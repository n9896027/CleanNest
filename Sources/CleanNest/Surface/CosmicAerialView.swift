import AppKit
import Foundation
import Metal
import MetalKit
import QuartzCore
import SwiftUI
import simd

/// Pro `.cosmic` Cosmic Sovereign host: real `NSWindow` -> native Retina `MTKView` -> `CosmicAerialEngine`.
///
/// - Drawable size is capped at the plate's native `2560x1600` (`min(viewport * backingScale, 2560x1600)`,
///   aspect preserved) so Retina windows never render more pixels than the master plate carries.
/// - Dirty-driven draw: `CNMetalFrameHub` asks `needsDraw()` first; no drawable is acquired and no command
///   buffer is created unless a new video frame is due or viewport / ripple changed.
/// - `LiveSurfaceGate` freezes playback (0.00 FPS); after 3 s frozen the engine latches the last frame into a
///   1280x800 private texture, destroys the `AVAssetReader` and flushes the texture cache.
/// - `dismantleNSView` tears down the reader loop and every decoded buffer immediately.
struct CosmicAerialBackdropView: NSViewRepresentable {
    let viewportSize: CGSize
    let isPaused: Bool
    let targetFPS: Int
    let stageDim: Float
    let cursorNormalized: CGPoint?
    let rippleProgress: Float
    let rippleActive: Bool
    let syntheticSimTime: Double?

    func makeCoordinator() -> CosmicAerialCoordinator {
        CosmicAerialCoordinator()
    }

    func makeNSView(context: Context) -> CosmicAerialHostView {
        let host = CosmicAerialHostView(
            frame: CGRect(origin: .zero, size: viewportSize),
            device: CNMetalShaderCatalog.device
        )
        host.configureLayer(viewportSize: viewportSize)
        if let layer = host.metalLayer {
            context.coordinator.attach(metalLayer: layer)
        }
        apply(coordinator: context.coordinator, host: host)
        return host
    }

    func updateNSView(_ host: CosmicAerialHostView, context: Context) {
        host.configureLayer(viewportSize: viewportSize)
        apply(coordinator: context.coordinator, host: host)
    }

    static func dismantleNSView(_ host: CosmicAerialHostView, coordinator: CosmicAerialCoordinator) {
        coordinator.detach()
        host.isPaused = true
        host.enableSetNeedsDisplay = true
        host.releaseDrawables()
    }

    private func apply(coordinator: CosmicAerialCoordinator, host: CosmicAerialHostView) {
        coordinator.update(
            viewportSize: viewportSize,
            isPaused: isPaused,
            targetFPS: targetFPS,
            stageDim: stageDim,
            cursorNormalized: cursorNormalized,
            rippleProgress: rippleProgress,
            rippleActive: rippleActive,
            syntheticSimTime: syntheticSimTime
        )
    }
}

@MainActor
final class CosmicAerialHostView: MTKView {
    nonisolated static let maxDrawableSize = CGSize(width: 2560, height: 1600)

    var metalLayer: CAMetalLayer? {
        layer as? CAMetalLayer
    }

    override init(frame frameRect: NSRect, device: MTLDevice?) {
        super.init(frame: frameRect, device: device)
        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        autoResizeDrawable = false
        isPaused = true
        enableSetNeedsDisplay = true
        wantsLayer = true
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// `min(viewport * backingScale, 2560x1600)` with aspect preserved.
    nonisolated static func cappedDrawableSize(viewport: CGSize, backingScale: CGFloat) -> CGSize {
        let w = max(1.0, viewport.width)
        let h = max(1.0, viewport.height)
        let scale = min(max(1.0, backingScale), maxDrawableSize.width / w, maxDrawableSize.height / h)
        return CGSize(width: max(1, (w * scale).rounded()), height: max(1, (h * scale).rounded()))
    }

    func configureLayer(viewportSize: CGSize) {
        isPaused = true
        enableSetNeedsDisplay = true
        // Compute composite writes directly to `drawable.texture` (requires `.shaderWrite`), avoiding
        // the ~265 MiB AGX Render Tiler Context on Apple Silicon.
        framebufferOnly = false
        guard let layer = metalLayer else { return }
        layer.device = CNMetalShaderCatalog.device
        layer.pixelFormat = .bgra8Unorm
        layer.framebufferOnly = false
        layer.maximumDrawableCount = 2
        layer.isOpaque = true
        let backing = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let desired = Self.cappedDrawableSize(viewport: viewportSize, backingScale: backing)
        if layer.drawableSize != desired {
            layer.drawableSize = desired
        }
        let contentsScale = min(2.0, max(1.0, backing))
        if layer.contentsScale != contentsScale {
            layer.contentsScale = contentsScale
        }
    }
}

final class CosmicAerialCoordinator: @unchecked Sendable {
    static let deepFreezeDelay: TimeInterval = 3.0

    private let clientID = UUID()

    // Protected exclusively by `CNMetalFrameHub.shared` serial queue.
    private weak var metalLayer: CAMetalLayer?
    private var commandQueue: MTLCommandQueue?
    private var engine: CosmicAerialEngine?
    private var viewportSize: CGSize = CGSize(width: 1280, height: 800)
    private var stageDim: Float = 1.0
    private var cursorParallax: SIMD2<Float> = .zero
    private var rippleProgress: Float = 0.0
    private var rippleActive: Bool = false
    private var syntheticSimTime: Double?
    private var accumulatedTime: Double = 0.0
    private var lastFrameTimestamp: CFTimeInterval?
    private var isFrozen: Bool = true
    private var freezeGeneration = 0
    private var paramsDirty = true
    private var hasRenderedAtLeastOneFrame: Bool = false
    private var observedTerminalPlate = false

    @MainActor
    func attach(metalLayer: CAMetalLayer) {
        // Bundled 1600p plate resolves synchronously (no hashing on the main actor).
        guard let device = CNMetalShaderCatalog.device,
              let queue = CNMetalShaderCatalog.commandQueue,
              let library = CNMetalShaderCatalog.metalLibrary,
              let plate = CosmicPlateCatalog.resolveActivePlate(slot: .gargantuaStage, preferredTier: .bundled1600p),
              let engine = CosmicAerialEngine(
                  device: device,
                  library: library,
                  plate: plate,
                  stateQueue: { CNMetalFrameHub.shared.performLocked($0) }
              ) else {
            return
        }
        let clientID = self.clientID
        // Async still / warm-up became drawable while frozen: present exactly one frame (hub queue).
        engine.sourceReadyHandler = { [weak self] in
            guard let self, self.isFrozen else { return }
            self.paramsDirty = true
            CNMetalFrameHub.shared.renderOnce(id: clientID, presentsWithTransaction: false, synchronous: false)
        }
        engine.beginAsyncWarmup(atLoopTime: 0.0)
        // Reserved 4K tier: SHA-256 verification runs on a background utility queue (fail-closed, offline).
        CosmicPlateCatalog.resolveVerifiedOnDemand4KAsync(
            slot: .gargantuaStage,
            cacheDirectory: CosmicPlateCatalog.defaultOnDemandCacheDirectory(),
            expectedSHA256: nil
        ) { _ in
            // No signed 4K manifest ships in v0.22.0: result intentionally unused (stays on bundled 1600p).
        }
        CNMetalFrameHub.shared.performLocked({
            self.metalLayer = metalLayer
            self.engine = engine
            self.commandQueue = queue
        }, synchronous: true)
        CNMetalFrameHub.shared.register(
            id: clientID,
            commandQueue: queue,
            targetFPS: 0,
            isActive: false,
            needsDraw: { [weak self] in
                self?.needsDraw() ?? false
            }
        ) { [weak self] cb, _ in
            self?.encode(commandBuffer: cb)
        }
    }

    func detach() {
        CNMetalFrameHub.shared.unregister(id: clientID)
        CNMetalFrameHub.shared.performLocked({
            self.engine?.dismantle()
            self.engine = nil
            self.metalLayer = nil
            self.lastFrameTimestamp = nil
            self.isFrozen = true
            self.freezeGeneration += 1
        }, synchronous: true)
    }

    /// Cursor motion never shifts or tilts the backdrop UV window.
    static func resolvedCursorParallax(cursorNormalized: CGPoint?, isPaused: Bool) -> SIMD2<Float> {
        _ = cursorNormalized
        _ = isPaused
        return .zero
    }

    @MainActor
    func update(
        viewportSize: CGSize,
        isPaused: Bool,
        targetFPS: Int,
        stageDim: Float,
        cursorNormalized: CGPoint?,
        rippleProgress: Float,
        rippleActive: Bool,
        syntheticSimTime: Double?
    ) {
        let isSynthetic = (syntheticSimTime != nil)
        let targetParallax = Self.resolvedCursorParallax(cursorNormalized: cursorNormalized, isPaused: isPaused)

        var triggerSingleDraw = false
        var shouldBeActive = false
        var resolvedFPS = 0
        CNMetalFrameHub.shared.performLocked({
            let changed = (self.viewportSize != viewportSize)
                || (abs(self.stageDim - stageDim) > 0.01)
                || (self.syntheticSimTime != syntheticSimTime)
                || (self.rippleActive != rippleActive)
                || (abs(self.rippleProgress - rippleProgress) > 0.005)

            self.viewportSize = viewportSize
            self.stageDim = stageDim
            self.cursorParallax = targetParallax
            self.rippleProgress = rippleProgress
            self.rippleActive = rippleActive
            self.syntheticSimTime = syntheticSimTime
            if changed { self.paramsDirty = true }

            if isSynthetic {
                self.engine?.pauseLivePlayback()
                self.lastFrameTimestamp = nil
                self.isFrozen = true
                triggerSingleDraw = (!self.hasRenderedAtLeastOneFrame || changed)
                return
            }

            if isPaused || targetFPS <= 0 {
                if !self.isFrozen {
                    self.engine?.pauseLivePlayback()
                    if let last = self.lastFrameTimestamp {
                        self.accumulatedTime += min(0.05, max(0, CACurrentMediaTime() - last))
                    }
                    self.lastFrameTimestamp = nil
                    self.isFrozen = true
                    self.scheduleDeepFreezeLocked()
                } else if !self.hasRenderedAtLeastOneFrame {
                    self.scheduleDeepFreezeLocked()
                }
                triggerSingleDraw = (!self.hasRenderedAtLeastOneFrame || changed)
            } else {
                if self.isFrozen {
                    self.isFrozen = false
                    self.freezeGeneration += 1
                    self.lastFrameTimestamp = CACurrentMediaTime()
                    self.paramsDirty = true
                }
                self.engine?.resumeLivePlayback()
                shouldBeActive = true
                resolvedFPS = min(60, targetFPS)
            }
        }, synchronous: true)

        CNMetalFrameHub.shared.update(id: clientID, targetFPS: resolvedFPS, isActive: shouldBeActive)
        if triggerSingleDraw {
            CNMetalFrameHub.shared.renderOnce(
                id: clientID,
                presentsWithTransaction: isSynthetic,
                synchronous: isSynthetic
            )
        }
    }

    /// Hub-queue only. Frozen > 3 s => latch + destroy reader + flush texture cache.
    private func scheduleDeepFreezeLocked() {
        freezeGeneration += 1
        let gen = freezeGeneration
        CNMetalFrameHub.shared.performLocked(after: Self.deepFreezeDelay) { [weak self] in
            guard let self, self.freezeGeneration == gen, self.isFrozen, self.syntheticSimTime == nil else { return }
            self.engine?.deepFreeze(commandQueue: self.commandQueue)
        }
    }

    /// Dirty-driven gate evaluated by `CNMetalFrameHub` before it creates a command buffer.
    private func needsDraw() -> Bool {
        guard let engine, !isFrozen, syntheticSimTime == nil else { return false }
        if engine.isPlateTerminallyFailed && !observedTerminalPlate {
            // Terminal plate: present the held source / warm vignette exactly once, then stay idle.
            observedTerminalPlate = true
            paramsDirty = true
        }
        let newFrame = engine.pollNewFrame(now: CACurrentMediaTime())
        guard newFrame || paramsDirty || rippleActive else { return false }
        return engine.hasDrawableSource
    }

    private func encode(commandBuffer: MTLCommandBuffer) -> MTLDrawable? {
        guard let layer = metalLayer, let engine else { return nil }
        if syntheticSimTime == nil && !engine.hasDrawableSource {
            // No source yet: enable the warm safe vignette now and decode the still off the hub queue.
            engine.primeStillFrame()
        }
        guard syntheticSimTime != nil || engine.hasDrawableSource, let drawable = layer.nextDrawable() else {
            return nil
        }
        let timeSec: Double
        if let synthetic = syntheticSimTime {
            timeSec = synthetic
        } else {
            if !isFrozen {
                let now = CACurrentMediaTime()
                let dt = lastFrameTimestamp.map { min(0.05, max(0.002, now - $0)) } ?? (1.0 / 60.0)
                accumulatedTime += dt
                lastFrameTimestamp = now
            }
            timeSec = accumulatedTime
        }
        let params = CosmicAerialEngine.EncodeParameters(
            viewportSizePoints: viewportSize,
            syntheticSimTime: syntheticSimTime,
            cursorParallax: cursorParallax,
            rippleProgress: rippleProgress,
            rippleActive: rippleActive,
            stageDim: stageDim,
            exposure: 1.0,
            timeSeconds: Float(timeSec.truncatingRemainder(dividingBy: 600.0)),
            isFrozen: isFrozen
        )
        guard engine.encode(commandBuffer: commandBuffer, target: drawable.texture, params: params) else {
            return nil
        }
        paramsDirty = false
        hasRenderedAtLeastOneFrame = true
        CNMetalShaderCatalog.incrementRenderedFrameCount()
        CNMetalShaderCatalog.incrementBackdropRenderedFrameCount()
        return drawable
    }
}
