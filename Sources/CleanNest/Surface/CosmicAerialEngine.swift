import AVFoundation
import AppKit
import CoreGraphics
import CoreVideo
import Foundation
import Metal
import QuartzCore
import simd

/// Uniforms matching `CosmicAerialUniforms` in `CNShaders.metal`.
struct CosmicAerialUniforms {
    var viewport: SIMD4<Float>          // xy = drawable px, zw = 1 / size
    var uvTransform: SIMD4<Float>       // xy = focal scale, zw = offset (top-down plate UV)
    var parallaxRipple: SIMD4<Float>    // xy = reserved (0, 0), z = ripple progress (0..1), w = ripple active (0/1)
    var colorParams: SIMD4<Float>       // x = stageDim, y = exposure, z = timeSeconds, w = sourceMode (0=YCbCr10 TV, 1=RGBA)
    var bhFocus: SIMD4<Float>           // xy = BH center in viewport UV (0..1 top-down), z = isFrozen, w = isSnapshot
}

/// Zero-copy Apple Aerial-style hybrid video + Metal engine for Pro `.cosmic`.
///
/// - Live playback: a self-driven `AVAssetReader` ring (`CosmicPlateReaderLoop`, 2–3 slots,
///   `kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange`, `alwaysCopiesSampleData = false`) bridged through
///   `CVMetalTextureCacheCreateTextureFromImage` with zero CPU pixel copy. No `AVPlayer` / `AVPlayerLooper`.
/// - Clock: monotonic `CACurrentMediaTime()` playhead with one-frame-per-tick discipline (no 30/60 beat
///   dup/skip), wrapped seamlessly by the reader loop's pre-initialised next reader at `T_loop - 0.4 s`
///   (`prerollLead = 0.4`).
/// - Dirty-driven draw: `pollNewFrame(now:)` reports whether a new video frame is due; the host only
///   acquires a drawable / commits a command buffer when a frame, viewport or ripple changed.
/// - GPU lifetime: every command buffer's completion handler retains the exact `CVMetalTexture` /
///   `CVPixelBuffer` / `MTLTexture` set it samples; the texture cache is flushed every 30 binds.
/// - Deep freeze (> 3 s frozen): the last frame is blitted into a `1280x800` private `BGRA8Unorm`
///   latch, the reader is destroyed and the texture cache flushed. Resume shows the latch while the
///   reader is rebuilt in the background.
/// - Warm-up: `AVAssetImageGenerator` (max `1280x800`) runs asynchronously off the main actor and is
///   released (`warmupTexture = nil`, `imageGenerator = nil`) as soon as the first live YUV frame binds.
/// - Frozen before the first frame: `primeStillFrame` never blocks the frame-hub queue. It returns at once
///   (the warm-obsidian safe vignette is drawn) and decodes the still on a background queue (`<= 1.0 s`),
///   then atomically binds it and asks the host for one redraw via `sourceReadyHandler`.
/// - Terminal plate failure (`CosmicPlateReaderLoop.isTerminallyFailed`): no resync, no decode retries;
///   the engine keeps the last bound frame / `latchedRGBA` / warm-up, or the static warm vignette.
final class CosmicAerialEngine: @unchecked Sendable {
    /// Sticky diagnostic flag (never initializes AVFoundation or VideoToolbox when read).
    static var everInitializedVideoDecoder: Bool { CosmicAerialDiagnostics.snapshot.everInitializedVideoDecoder }
    /// Currently alive decode sessions (0 on `.classic`, after `dismantle()` and after deep freeze).
    static var activeVideoDecoderCount: Int { CosmicAerialDiagnostics.snapshot.activeVideoDecoderCount }
    /// Back-compat alias of `everInitializedVideoDecoder`.
    static var hasInitializedVideoDecoder: Bool { everInitializedVideoDecoder }

    static let latchSize = (width: 1280, height: 800)
    static let probeSize = (width: 64, height: 40)

    let device: MTLDevice
    let targetPixelFormat: MTLPixelFormat
    let activePlate: CosmicPlateResolution

    private let compositePSO: MTLComputePipelineState
    private let latchPSO: MTLComputePipelineState?
    private let probePSO: MTLComputePipelineState?
    private var textureCache: CVMetalTextureCache?
    private let loop: CosmicPlateReaderLoop
    private let stateQueue: (@escaping () -> Void) -> Void

    // Live / snapshot YUV frame currently bound.
    private var currentPixelBuffer: CVPixelBuffer?
    private var currentYCV: CVMetalTexture?
    private var currentCbCrCV: CVMetalTexture?
    private var currentYTex: MTLTexture?
    private var currentCbCrTex: MTLTexture?
    private var currentFrameMediaTime: Double = -1.0
    private var shownFrameIndex: Int = -1
    private var hasLiveFrame = false
    private var bindsSinceFlush = 0

    // RGBA fallbacks.
    private var latchedRGBATex: MTLTexture?
    private var warmupTexture: MTLTexture?
    private var imageGenerator: AVAssetImageGenerator?
    /// Static warm-obsidian vignette (`160x100`), used only while a still is being primed or after a
    /// terminal plate failure with no other source. Never cool, never pure flash-black.
    private var safeFallbackTexture: MTLTexture?
    private var showsSafeFallback = false
    private var stillPrimeInFlight = false
    /// Hub-queue callback fired when an asynchronously produced source (still / warm-up) became drawable.
    var sourceReadyHandler: (() -> Void)?

    // Clock.
    private var playheadAccum: Double = 0.0
    private var playStartHost: CFTimeInterval?
    private var isPlaying = false
    private(set) var isDeepFrozen = false
    private var lastResyncHost: CFTimeInterval = 0

    // Snapshot cache.
    private var snapshotTime: Double = -1.0

    // GPU probe.
    private var lastProbeHost: CFTimeInterval = 0
    private var probeBuffer: MTLBuffer?

    init?(
        device: MTLDevice,
        library: MTLLibrary,
        plate: CosmicPlateResolution,
        targetPixelFormat: MTLPixelFormat = .bgra8Unorm,
        stateQueue: @escaping (@escaping () -> Void) -> Void
    ) {
        self.device = device
        self.targetPixelFormat = targetPixelFormat
        self.activePlate = plate
        self.stateQueue = stateQueue
        self.loop = CosmicPlateReaderLoop(url: plate.url, loopPeriod: CosmicPlateCatalog.loopPeriod, capacity: 2, prerollLead: 0.4)

        guard let cf = library.makeFunction(name: "cosmicAerialCompute"),
              let pso = try? device.makeComputePipelineState(function: cf) else {
            return nil
        }
        self.compositePSO = pso

        if let lf = library.makeFunction(name: "cosmicAerialLatchCompute") {
            self.latchPSO = try? device.makeComputePipelineState(function: lf)
        } else {
            self.latchPSO = nil
        }
        if let pf = library.makeFunction(name: "cosmicAerialProbeDownsample") {
            self.probePSO = try? device.makeComputePipelineState(function: pf)
        } else {
            self.probePSO = nil
        }

        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache)
        self.textureCache = cache
    }

    deinit {
        loop.stop(synchronously: false)
    }

    // MARK: - Warm-up (asynchronous, off the main actor)

    /// Kicks off a background `1280x800` warm-up frame. Never blocks the caller.
    func beginAsyncWarmup(atLoopTime seconds: Double = 0.0) {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: activePlate.url))
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = .zero
        gen.maximumSize = CGSize(width: Self.latchSize.width, height: Self.latchSize.height)
        imageGenerator = gen
        let time = CMTime(seconds: CosmicPlateCatalog.wrapLoopTime(seconds), preferredTimescale: 600)
        let device = self.device
        gen.generateCGImageAsynchronously(for: time) { [weak self] image, _, _ in
            guard let image, let tex = Self.makeRGBATexture(from: image, device: device) else { return }
            self?.stateQueue { [weak self] in
                guard let self, !self.hasLiveFrame, self.latchedRGBATex == nil, self.imageGenerator != nil else { return }
                let hadSource = self.currentYTex != nil
                self.warmupTexture = tex
                CosmicAerialDiagnostics.recordSourceMode("warmupRGBA")
                if !hadSource { self.sourceReadyHandler?() }
            }
        }
    }

    // MARK: - Playback control (frame-hub queue)

    private var fps: Double { max(1.0, loop.nominalFrameRate) }

    private func playhead(_ now: CFTimeInterval) -> Double {
        playheadAccum + (playStartHost.map { max(0.0, now - $0) } ?? 0.0)
    }

    func resumeLivePlayback(now: CFTimeInterval = CACurrentMediaTime()) {
        guard !isPlaying else { return }
        if hasLiveFrame, shownFrameIndex >= 0 {
            playheadAccum = Double(shownFrameIndex) / fps
        }
        isPlaying = true
        playStartHost = now
        if !loop.isRunning || isDeepFrozen {
            isDeepFrozen = false
            loop.start(atMediaTime: playheadAccum)
        }
    }

    func pauseLivePlayback(now: CFTimeInterval = CACurrentMediaTime()) {
        guard isPlaying else { return }
        playheadAccum = hasLiveFrame && shownFrameIndex >= 0 ? Double(shownFrameIndex) / fps : playhead(now)
        playStartHost = nil
        isPlaying = false
    }

    /// Frozen for > 3 s: latch the last frame into a 1280x800 private BGRA8 texture, destroy the reader,
    /// release every decoded buffer and flush the texture cache.
    func deepFreeze(commandQueue: MTLCommandQueue?) {
        guard !isPlaying, !isDeepFrozen else { return }
        if let y = currentYTex, let c = currentCbCrTex, let latchPSO, let commandQueue {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm,
                width: Self.latchSize.width,
                height: Self.latchSize.height,
                mipmapped: false
            )
            d.usage = [.shaderWrite, .shaderRead]
            d.storageMode = .private
            if let latch = device.makeTexture(descriptor: d),
               let cb = commandQueue.makeCommandBuffer(),
               let enc = cb.makeComputeCommandEncoder() {
                enc.label = "CleanNest.CosmicAerial.Latch"
                enc.setComputePipelineState(latchPSO)
                enc.setTexture(y, index: 0)
                enc.setTexture(c, index: 1)
                enc.setTexture(latch, index: 2)
                enc.dispatchThreads(
                    MTLSize(width: Self.latchSize.width, height: Self.latchSize.height, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)
                )
                enc.endEncoding()
                cb.commit()
                cb.waitUntilCompleted()
                latchedRGBATex = latch
            }
        } else if latchedRGBATex == nil {
            latchedRGBATex = warmupTexture
        }
        releaseYUV()
        loop.stop(synchronously: true)
        warmupTexture = nil
        imageGenerator = nil
        hasLiveFrame = false
        isDeepFrozen = true
        snapshotTime = -1.0
        if let cache = textureCache { CVMetalTextureCacheFlush(cache, 0) }
        CosmicAerialDiagnostics.recordSourceMode(latchedRGBATex != nil ? "latchedRGBA" : "none")
    }

    func dismantle() {
        sourceReadyHandler = nil
        stillPrimeInFlight = false
        showsSafeFallback = false
        safeFallbackTexture = nil
        isPlaying = false
        playStartHost = nil
        loop.stop(synchronously: true)
        releaseYUV()
        latchedRGBATex = nil
        warmupTexture = nil
        imageGenerator = nil
        hasLiveFrame = false
        probeBuffer = nil
        snapshotTime = -1.0
        if let cache = textureCache { CVMetalTextureCacheFlush(cache, 0) }
    }

    private func releaseYUV() {
        currentPixelBuffer = nil
        currentYCV = nil
        currentCbCrCV = nil
        currentYTex = nil
        currentCbCrTex = nil
    }

    /// `true` once any texture (live YUV, latch, warm-up or the safe warm vignette) can be drawn.
    var hasDrawableSource: Bool {
        currentYTex != nil || latchedRGBATex != nil || warmupTexture != nil || usesSafeFallback
    }

    /// `true` when the reader loop tripped its terminal failure fuse (empty / truncated / corrupt plate).
    var isPlateTerminallyFailed: Bool { loop.isTerminallyFailed }

    /// Read-only reader-loop failure counters (diagnostics / tests).
    var plateFailureDiagnostics: CosmicPlateReaderLoop.FailureDiagnostics { loop.failureDiagnostics }

    private var usesSafeFallback: Bool {
        showsSafeFallback || loop.isTerminallyFailed
    }

    /// Frozen before the first live frame: returns immediately (the warm safe vignette becomes drawable) and
    /// decodes one still at the playhead on a background queue with a `1.0 s` budget. The hub queue is never
    /// blocked. Does not count as a live bind.
    func primeStillFrame() {
        guard currentYTex == nil, latchedRGBATex == nil else { return }
        showsSafeFallback = true
        guard !stillPrimeInFlight, !loop.isTerminallyFailed else { return }
        stillPrimeInFlight = true
        let loop = self.loop
        let seconds = playheadAccum
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let pb = loop.decodeSingleFrame(atLoopTime: seconds, timeout: Self.stillPrimeTimeout)
            self?.stateQueue { [weak self] in
                guard let self else { return }
                self.stillPrimeInFlight = false
                guard let pb, self.currentYTex == nil, self.latchedRGBATex == nil, self.bindYUV(pb) else { return }
                CosmicAerialDiagnostics.recordSourceMode("stillYUV")
                self.sourceReadyHandler?()
            }
        }
    }

    static let stillPrimeTimeout: TimeInterval = 1.0

    /// Advances the monotonic playhead and binds a new decoded frame if one is due.
    /// Returns `true` only when a *new* video frame was bound (dirty-driven draw).
    func pollNewFrame(now: CFTimeInterval) -> Bool {
        guard isPlaying, !isDeepFrozen else { return false }
        // Terminal plate: hold the current source (or the warm vignette) with zero decode / resync work.
        if loop.isTerminallyFailed { return false }
        let f = fps
        let target = playhead(now) * f
        var desired: Int
        if shownFrameIndex < 0 || !hasLiveFrame {
            desired = max(0, Int(target.rounded(.down)))
        } else {
            let d = target - Double(shownFrameIndex)
            if d < 0.75 {
                return false
            } else if d < 1.75 {
                desired = shownFrameIndex + 1
            } else {
                desired = Int(target.rounded(.down))
            }
        }
        let desiredMedia = Double(desired) / f
        if let frame = loop.dequeueFrame(upTo: desiredMedia, tolerance: 0.3 / f) {
            if bindLive(frame.pixelBuffer) {
                currentFrameMediaTime = frame.mediaTime
                shownFrameIndex = Int((frame.mediaTime * f).rounded())
                return true
            }
            return false
        }
        // Starvation / drift guard: rebuild the reader at the playhead when the ring cannot catch up.
        if now - lastResyncHost > 1.0 {
            let head = loop.headMediaTime
            let behind = hasLiveFrame && head == nil && (desiredMedia - currentFrameMediaTime) > 0.6
            let ahead = (head ?? -1.0) > desiredMedia + 1.0
            if behind || ahead {
                lastResyncHost = now
                loop.start(atMediaTime: desiredMedia)
            }
        }
        return false
    }

    private func bindYUV(_ pixelBuffer: CVPixelBuffer) -> Bool {
        guard let cache = textureCache else { return false }
        let fmt = CVPixelBufferGetPixelFormatType(pixelBuffer)
        guard fmt == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, CVPixelBufferGetPlaneCount(pixelBuffer) == 2 else {
            return false
        }
        let yW = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
        let yH = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
        let cW = CVPixelBufferGetWidthOfPlane(pixelBuffer, 1)
        let cH = CVPixelBufferGetHeightOfPlane(pixelBuffer, 1)
        var yCV: CVMetalTexture?
        var cCV: CVMetalTexture?
        let sY = CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, pixelBuffer, nil, .r16Unorm, yW, yH, 0, &yCV)
        let sC = CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, pixelBuffer, nil, .rg16Unorm, cW, cH, 1, &cCV)
        guard sY == kCVReturnSuccess, sC == kCVReturnSuccess,
              let yRef = yCV, let cRef = cCV,
              let yTex = CVMetalTextureGetTexture(yRef),
              let cTex = CVMetalTextureGetTexture(cRef) else {
            return false
        }
        // Previous refs stay alive inside in-flight command buffers' completion handlers.
        currentPixelBuffer = pixelBuffer
        currentYCV = yRef
        currentCbCrCV = cRef
        currentYTex = yTex
        currentCbCrTex = cTex
        bindsSinceFlush += 1
        if bindsSinceFlush >= 30 {
            bindsSinceFlush = 0
            CVMetalTextureCacheFlush(cache, 0)
        }
        return true
    }

    private func bindLive(_ pixelBuffer: CVPixelBuffer) -> Bool {
        guard bindYUV(pixelBuffer) else { return false }
        CosmicAerialDiagnostics.recordLiveYUVBind()
        if !hasLiveFrame {
            hasLiveFrame = true
            // First live YUV frame bound: drop every RGBA fallback immediately.
            warmupTexture = nil
            imageGenerator = nil
            latchedRGBATex = nil
            showsSafeFallback = false
            safeFallbackTexture = nil
            CosmicAerialDiagnostics.recordSourceMode("liveYUV")
        }
        return true
    }

    // MARK: - Encode

    struct EncodeParameters {
        var viewportSizePoints: CGSize
        var syntheticSimTime: Double?
        var cursorParallax: SIMD2<Float>
        var rippleProgress: Float
        var rippleActive: Bool
        var stageDim: Float
        var exposure: Float
        var timeSeconds: Float
        var isFrozen: Bool
    }

    /// Encodes the hybrid plate composite. Returns `false` when no source texture exists yet.
    @discardableResult
    func encode(commandBuffer: MTLCommandBuffer, target: MTLTexture, params: EncodeParameters) -> Bool {
        let isSnapshot = (params.syntheticSimTime != nil)
        if let simTime = params.syntheticSimTime {
            let wrapped = CosmicPlateCatalog.wrapLoopTime(simTime)
            if abs(wrapped - snapshotTime) > 0.0005 || currentYTex == nil {
                if let pb = loop.decodeSingleFrame(atLoopTime: wrapped), bindYUV(pb) {
                    snapshotTime = wrapped
                    CosmicAerialDiagnostics.recordSourceMode("snapshotYUV")
                }
            }
        }

        let sourceMode: Float
        let yTexture: MTLTexture?
        let cTexture: MTLTexture?
        let rgbaTexture: MTLTexture?
        if let y = currentYTex, let c = currentCbCrTex {
            sourceMode = 0.0
            yTexture = y
            cTexture = c
            rgbaTexture = y
        } else if let rgba = latchedRGBATex ?? warmupTexture {
            sourceMode = 1.0
            yTexture = rgba
            cTexture = rgba
            rgbaTexture = rgba
        } else if usesSafeFallback, let rgba = safeFallback() {
            sourceMode = 1.0
            yTexture = rgba
            cTexture = rgba
            rgbaTexture = rgba
        } else {
            return false
        }

        let tf = CosmicPlateCatalog.focalAspectFillTransform(viewportSize: params.viewportSizePoints)
        let focusInViewX = (Float(CosmicPlateCatalog.focalAnchorNormalized.x) - tf.offset.x) / max(0.001, tf.scale.x)
        let focusInViewY = (Float(CosmicPlateCatalog.focalAnchorNormalized.y) - tf.offset.y) / max(0.001, tf.scale.y)

        let w = Float(max(1, target.width))
        let h = Float(max(1, target.height))
        var uniforms = CosmicAerialUniforms(
            viewport: SIMD4<Float>(w, h, 1.0 / w, 1.0 / h),
            uvTransform: SIMD4<Float>(tf.scale.x, tf.scale.y, tf.offset.x, tf.offset.y),
            parallaxRipple: SIMD4<Float>(
                0.0,
                0.0,
                params.rippleProgress,
                params.rippleActive ? 1.0 : 0.0
            ),
            colorParams: SIMD4<Float>(params.stageDim, params.exposure, params.timeSeconds, sourceMode),
            bhFocus: SIMD4<Float>(focusInViewX, focusInViewY, params.isFrozen ? 1.0 : 0.0, isSnapshot ? 1.0 : 0.0)
        )

        guard let enc = commandBuffer.makeComputeCommandEncoder() else { return false }
        enc.label = "CleanNest.CosmicAerial.Composite"
        enc.setComputePipelineState(compositePSO)
        enc.setBytes(&uniforms, length: MemoryLayout<CosmicAerialUniforms>.stride, index: 0)
        enc.setTexture(yTexture, index: 0)
        enc.setTexture(cTexture, index: 1)
        enc.setTexture(rgbaTexture, index: 2)
        enc.setTexture(target, index: 3)
        enc.dispatchThreads(
            MTLSize(width: target.width, height: target.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)
        )
        enc.endEncoding()

        // Keep the exact resources sampled by this frame alive until the GPU finished reading them
        // (command buffers are created with unretained references by `CNMetalFrameHub`).
        let retained = FrameResources(
            pixelBuffer: sourceMode == 0.0 ? currentPixelBuffer : nil,
            yCV: sourceMode == 0.0 ? currentYCV : nil,
            cCV: sourceMode == 0.0 ? currentCbCrCV : nil,
            textures: [yTexture, cTexture, rgbaTexture].compactMap { $0 }
        )
        commandBuffer.addCompletedHandler { _ in
            withExtendedLifetime(retained) {}
        }

        if !isSnapshot { encodeProbeIfDue(commandBuffer: commandBuffer, target: target) }
        return true
    }

    private final class FrameResources: @unchecked Sendable {
        let pixelBuffer: CVPixelBuffer?
        let yCV: CVMetalTexture?
        let cCV: CVMetalTexture?
        let textures: [MTLTexture]
        init(pixelBuffer: CVPixelBuffer?, yCV: CVMetalTexture?, cCV: CVMetalTexture?, textures: [MTLTexture]) {
            self.pixelBuffer = pixelBuffer
            self.yCV = yCV
            self.cCV = cCV
            self.textures = textures
        }
    }

    // MARK: - GPU probe (benchmark / self-check only)

    private func encodeProbeIfDue(commandBuffer: MTLCommandBuffer, target: MTLTexture) {
        guard CosmicAerialDiagnostics.isProbeEnabled,
              let probePSO,
              target.usage.contains(.shaderRead) else { return }
        let now = CACurrentMediaTime()
        guard now - lastProbeHost >= 1.0 else { return }
        lastProbeHost = now
        let count = Self.probeSize.width * Self.probeSize.height
        if probeBuffer == nil {
            probeBuffer = device.makeBuffer(length: count * 4, options: .storageModeShared)
        }
        guard let buffer = probeBuffer, let enc = commandBuffer.makeComputeCommandEncoder() else { return }
        enc.label = "CleanNest.CosmicAerial.Probe"
        enc.setComputePipelineState(probePSO)
        enc.setTexture(target, index: 0)
        enc.setBuffer(buffer, offset: 0, index: 0)
        enc.dispatchThreads(
            MTLSize(width: Self.probeSize.width, height: Self.probeSize.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1)
        )
        enc.endEncoding()
        let targetRef = FrameResources(pixelBuffer: nil, yCV: nil, cCV: nil, textures: [target])
        commandBuffer.addCompletedHandler { _ in
            withExtendedLifetime(targetRef) {}
            let ptr = buffer.contents().bindMemory(to: UInt8.self, capacity: count * 4)
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            var lumSum = 0.0
            var nonDark = 0
            for i in 0..<count {
                let b = Double(ptr[i * 4 + 0]) / 255.0
                let g = Double(ptr[i * 4 + 1]) / 255.0
                let r = Double(ptr[i * 4 + 2]) / 255.0
                let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                lumSum += lum
                if lum > 0.05 { nonDark += 1 }
                for k in 0..<3 {
                    hash ^= UInt64(ptr[i * 4 + k])
                    hash = hash &* 0x0000_0100_0000_01b3
                }
            }
            CosmicAerialDiagnostics.recordProbe(
                hash: hash,
                meanLuminance: lumSum / Double(count),
                nonDarkRatio: Double(nonDark) / Double(count)
            )
        }
    }

    // MARK: - Helpers

    private func safeFallback() -> MTLTexture? {
        if let safeFallbackTexture { return safeFallbackTexture }
        let tex = Self.makeWarmVignetteTexture(device: device)
        safeFallbackTexture = tex
        return tex
    }

    /// `160x100` warm-obsidian radial vignette (centre `#0E0905`, edges `#000000`): R >= G >= B everywhere,
    /// so it can never introduce a cool cast, and it is never a hard flash-black frame.
    static func makeWarmVignetteTexture(device: MTLDevice) -> MTLTexture? {
        let w = 160
        let h = 100
        var raw = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let dx = (Double(x) + 0.5) / Double(w) - 0.5
                let dy = ((Double(y) + 0.5) / Double(h) - 0.475) * 1.6
                let r = min(1.0, (dx * dx + dy * dy).squareRoot() / 0.62)
                let k = pow(1.0 - r, 1.6)
                let i = (y * w + x) * 4
                raw[i + 0] = UInt8((5.0 * k).rounded())    // B
                raw[i + 1] = UInt8((9.0 * k).rounded())    // G
                raw[i + 2] = UInt8((14.0 * k).rounded())   // R
                raw[i + 3] = 255
            }
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: raw, bytesPerRow: w * 4)
        return tex
    }

    private static func makeRGBATexture(from image: CGImage, device: MTLDevice) -> MTLTexture? {
        let w = image.width
        let h = image.height
        let bpr = w * 4
        var raw = [UInt8](repeating: 0, count: bpr * h)
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let ok: Bool = raw.withUnsafeMutableBytes { ptr in
            guard let ctx = CGContext(
                data: ptr.baseAddress,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: bpr,
                space: srgb,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: raw, bytesPerRow: bpr)
        return tex
    }
}
