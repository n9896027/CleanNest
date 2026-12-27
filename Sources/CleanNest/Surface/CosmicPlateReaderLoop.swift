import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

/// Process-wide decoder lifecycle + live-surface diagnostics for the Pro `.cosmic` video plate.
///
/// - `everInitializedVideoDecoder`: sticky, flips to `true` the first time any `AVAssetReader`
///   decode session is created (stays `false` forever on `.classic` / `.aurora`).
/// - `activeVideoDecoderCount`: number of currently alive decode sessions. Drops back to `0` after
///   `dismantle()`, deep freeze (> 3 s) and try-on exit.
/// - GPU probe fields are populated only when `isProbeEnabled` (benchmark / self-check mode): the
///   engine reads back a `64x40` GPU downsample of the real `CAMetalLayer` drawable once per second.
enum CosmicAerialDiagnostics {
    struct Snapshot: Equatable, Sendable {
        var everInitializedVideoDecoder: Bool
        var activeVideoDecoderCount: Int
        var liveYUVBindCount: Int
        var uniqueFrameHashChanges: Int
        var probeCount: Int
        var latchedSourceMode: String
        var lastFrameNonBlank: Bool?
        var meanLuminance: Double?
        var nonDarkPixelRatio: Double?
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var state = Snapshot(
        everInitializedVideoDecoder: false,
        activeVideoDecoderCount: 0,
        liveYUVBindCount: 0,
        uniqueFrameHashChanges: 0,
        probeCount: 0,
        latchedSourceMode: "none",
        lastFrameNonBlank: nil,
        meanLuminance: nil,
        nonDarkPixelRatio: nil
    )
    nonisolated(unsafe) private static var lastProbeHash: UInt64?
    nonisolated(unsafe) private static var probeEnabledOverride = false

    /// Enabled by `LiveSurfaceBenchmarkRunner` or `CLEANNEST_COSMIC_PROBE=1`. Off in normal use.
    static var isProbeEnabled: Bool {
        get {
            lock.withLock { probeEnabledOverride }
                || ProcessInfo.processInfo.environment["CLEANNEST_COSMIC_PROBE"] == "1"
        }
        set { lock.withLock { probeEnabledOverride = newValue } }
    }

    static var snapshot: Snapshot { lock.withLock { state } }

    static func markDecoderSessionStarted() {
        lock.withLock {
            state.everInitializedVideoDecoder = true
            state.activeVideoDecoderCount += 1
        }
    }

    static func markDecoderSessionEnded() {
        lock.withLock { state.activeVideoDecoderCount = max(0, state.activeVideoDecoderCount - 1) }
    }

    static func recordLiveYUVBind() {
        lock.withLock { state.liveYUVBindCount += 1 }
    }

    static func recordSourceMode(_ mode: String) {
        lock.withLock { state.latchedSourceMode = mode }
    }

    static func recordProbe(hash: UInt64, meanLuminance: Double, nonDarkRatio: Double) {
        lock.withLock {
            state.probeCount += 1
            if let last = lastProbeHash, last != hash {
                state.uniqueFrameHashChanges += 1
            }
            lastProbeHash = hash
            state.meanLuminance = meanLuminance
            state.nonDarkPixelRatio = nonDarkRatio
            // Deep-space OLED plates are mostly #000000: a frame is non-blank when a meaningful share of
            // pixels carries the accretion disk (not when the *mean* clears a UI-style threshold).
            state.lastFrameNonBlank = nonDarkRatio > 0.02 && meanLuminance > 0.01
        }
    }
}

/// Self-driven, ring-buffered `AVAssetReader` decode loop for a seamless `T_loop` video plate.
///
/// - Output: `kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange` + Metal compatible IOSurface buffers,
///   `alwaysCopiesSampleData = false` (zero CPU pixel copy), at most `capacity` (2–3) decoded frames.
/// - Frames are stamped on an unwrapped media timeline (`loopIndex * T_loop + pts`), so the consumer can
///   drive selection from a monotonic clock without ever seeing a `12.0 s -> 0.0 s` discontinuity.
/// - When the decode head reaches `T_loop - prerollLead` the next loop's reader is created on the decode
///   queue and its first frame pre-read, so the wrap swap costs zero milliseconds on the render path.
/// - Terminal failure fuse: an empty (zero-frame), truncated or corrupt plate can never spin the decode
///   queue. Consecutive empty loops (`>= 2`), reader failures (`>= 3`) or decode errors (`>= 16`) without a
///   single decoded frame latch `isTerminallyFailed`, tear down the `VTDecompressionSession` and every
///   `AVAssetReader`, and short-circuit `start` / `dequeueFrame` / fill scheduling for the loop's lifetime.
///   The counters survive `start()` resyncs (only a decoded frame resets them), so a consumer that keeps
///   resyncing cannot reset the fuse.
final class CosmicPlateReaderLoop: @unchecked Sendable {
    /// Fuse thresholds (see type documentation).
    static let terminalEmptyLoopThreshold = 2
    static let terminalReaderFailureThreshold = 3
    static let terminalDecodeErrorThreshold = 16

    /// Read-only failure diagnostics.
    struct FailureDiagnostics: Equatable, Sendable {
        var isTerminallyFailed: Bool
        var consecutiveEmptyLoops: Int
        var consecutiveReaderFailures: Int
        var consecutiveDecodeErrors: Int
        var totalDecodeErrors: Int
        var droppedFrameCount: Int
        var droppedOutOfOrderFrames: Int
        var fillPassCount: Int
    }

    private final class TrackBox: @unchecked Sendable {
        var track: AVAssetTrack?
        var rate: Double?
        var formatDesc: CMFormatDescription?
    }

    struct Frame {
        let pixelBuffer: CVPixelBuffer
        let mediaTime: Double
        let loopIndex: Int
    }

    static let pixelFormat: OSType = kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
    static var outputSettings: [String: Any] {
        [
            kCVPixelBufferPixelFormatTypeKey as String: pixelFormat,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()
        ]
    }

    let url: URL
    let loopPeriod: Double
    let capacity: Int
    let prerollLead: Double

    /// Optional decompression-session builder hook (used by tests to inject half-init failures).
    /// Returns `.some(nil)` to force failure without falling back to the real factory.
    internal var decompressionSessionFactory: ((CMFormatDescription) -> VTDecompressionSession?)?

    private let asset: AVURLAsset
    private let decodeQueue = DispatchQueue(label: "com.zone.cleannest.cosmic.plate-reader", qos: .userInitiated)
    private let lock = NSLock()

    // Decode-queue owned state.
    private var track: AVAssetTrack?
    private var formatDescription: CMFormatDescription?
    private var vtSession: VTDecompressionSession?
    private var reader: AVAssetReader?
    private var output: AVAssetReaderTrackOutput?
    private var readerLoopIndex = 0
    private var startFilterPTS = 0.0
    private var nextReader: AVAssetReader?
    private var nextOutput: AVAssetReaderTrackOutput?
    private var sessionCount = 0
    /// Start PTS used when the current reader has to be rebuilt (failed start / failed swap).
    private var pendingStartPTS = 0.0
    /// Frames decoded by the current reader (an `AVAssetReader` that completes with zero is an empty loop).
    private var framesDecodedThisReader = 0

    // Lock-protected state.
    private var ring: [Frame] = []
    private var generation = 0
    private var fillScheduled = false
    private var running = false
    private var cachedFrameRate: Double = 30.0
    private var wrapCount = 0
    /// Media time of the newest frame handed to the consumer (PTS regression guard), reset by `start`.
    private var lastDeliveredMediaTime = -Double.infinity
    private var failure = FailureDiagnostics(
        isTerminallyFailed: false,
        consecutiveEmptyLoops: 0,
        consecutiveReaderFailures: 0,
        consecutiveDecodeErrors: 0,
        totalDecodeErrors: 0,
        droppedFrameCount: 0,
        droppedOutOfOrderFrames: 0,
        fillPassCount: 0
    )

    init(url: URL, loopPeriod: Double = CosmicPlateCatalog.loopPeriod, capacity: Int = 2, prerollLead: Double = 0.4) {
        self.url = url
        self.loopPeriod = loopPeriod
        self.capacity = max(2, min(3, capacity))
        self.prerollLead = prerollLead
        self.asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
    }

    deinit {
        if let s = vtSession {
            VTDecompressionSessionWaitForAsynchronousFrames(s)
            VTDecompressionSessionInvalidate(s)
            vtSession = nil
        }
        let r = reader, nr = nextReader
        r?.cancelReading()
        nr?.cancelReading()
        let sessions = sessionCount
        for _ in 0..<sessions { CosmicAerialDiagnostics.markDecoderSessionEnded() }
    }

    /// Nominal plate frame rate (30 for the bundled 1600p plate).
    var nominalFrameRate: Double { lock.withLock { cachedFrameRate } }
    var isRunning: Bool { lock.withLock { running } }
    var bufferedFrameCount: Int { lock.withLock { ring.count } }
    /// Number of seamless `T_loop -> 0` reader swaps performed so far.
    var loopWrapCount: Int { lock.withLock { wrapCount } }
    /// `true` once the terminal failure fuse tripped (empty / truncated / corrupt plate). Sticky.
    var isTerminallyFailed: Bool { lock.withLock { failure.isTerminallyFailed } }
    /// Read-only decode / reader failure counters.
    var failureDiagnostics: FailureDiagnostics { lock.withLock { failure } }
    /// Decode sessions (`AVAssetReader`s) currently owned by this loop. Hops onto the decode queue.
    var activeSessionCount: Int { decodeQueue.sync { sessionCount } }

    /// Starts (or restarts) decoding so the first produced frame is the one presented at `mediaTime`.
    func start(atMediaTime mediaTime: Double) {
        let gen: Int? = lock.withLock {
            // Terminal plates never restart (no resync storms on a corrupt / empty asset).
            guard !failure.isTerminallyFailed else { return nil }
            generation += 1
            running = true
            ring.removeAll(keepingCapacity: true)
            lastDeliveredMediaTime = -Double.infinity
            fillScheduled = true
            return generation
        }
        guard let gen else { return }
        decodeQueue.async { [self] in
            guard isCurrent(gen) else { return }
            tearDownReadersOnQueue()
            let safe = max(0.0, mediaTime)
            let loopIdx = Int(floor(safe / loopPeriod))
            let local = safe - Double(loopIdx) * loopPeriod
            readerLoopIndex = loopIdx
            if loadTrackIfNeeded() {
                let fps = nominalFrameRate
                let frameStart = min(floor(local * fps), loopPeriod * fps - 1) / fps
                pendingStartPTS = frameStart
                startFilterPTS = frameStart - 0.5 / fps
                if let pair = makeReader(startPTS: frameStart) {
                    reader = pair.0
                    output = pair.1
                    framesDecodedThisReader = 0
                } else if registerReaderFailureOnQueue() {
                    return
                }
            } else {
                pendingStartPTS = 0.0
                startFilterPTS = -1.0
                if registerReaderFailureOnQueue() { return }
            }
            // `fillOnQueue` rebuilds a missing reader (bounded by the reader-failure fuse).
            fillOnQueue(gen)
        }
    }

    /// Stops decoding, cancels readers and releases every decoded buffer.
    func stop(synchronously: Bool = false) {
        let gen: Int = lock.withLock {
            generation += 1
            running = false
            ring.removeAll()
            fillScheduled = false
            return generation
        }
        let work = { [self] in
            let stillLatest = lock.withLock { gen == generation }
            if stillLatest { tearDownReadersOnQueue() }
        }
        if synchronously { decodeQueue.sync(execute: work) } else { decodeQueue.async(execute: work) }
    }

    /// Returns the newest decoded frame with `mediaTime <= targetMediaTime + tolerance`, discarding older
    /// ones, or `nil` if no newer frame is available yet. Never blocks.
    func dequeueFrame(upTo targetMediaTime: Double, tolerance: Double) -> Frame? {
        var latest: Frame?
        var needsFill = false
        var gen = 0
        lock.withLock {
            guard !failure.isTerminallyFailed else { return }
            while let f = ring.first, f.mediaTime <= targetMediaTime + tolerance {
                latest = ring.removeFirst()
            }
            if let latest { lastDeliveredMediaTime = max(lastDeliveredMediaTime, latest.mediaTime) }
            if running && ring.count < capacity && !fillScheduled {
                fillScheduled = true
                needsFill = true
                gen = generation
            }
        }
        if needsFill {
            decodeQueue.async { [self] in fillOnQueue(gen) }
        }
        return latest
    }

    /// Media time of the oldest buffered frame (if any).
    var headMediaTime: Double? { lock.withLock { ring.first?.mediaTime } }

    /// Synchronously decodes exactly the frame presented at `seconds` (wrapped into the loop).
    /// Used for deterministic snapshots; never touches the live ring.
    func decodeSingleFrame(atLoopTime seconds: Double, timeout: TimeInterval = 5.0) -> CVPixelBuffer? {
        if isTerminallyFailed { return nil }
        let deadline = Date().addingTimeInterval(max(0.05, timeout))
        return decodeQueue.sync { [self] () -> CVPixelBuffer? in
            guard Date() < deadline,
                  loadTrackIfNeeded(timeout: max(0.05, deadline.timeIntervalSinceNow)),
                  let fmt = formatDescription else { return nil }
            let fps = nominalFrameRate
            let wrapped = CosmicPlateCatalog.wrapLoopTime(seconds)
            let frameIdx = min((wrapped * fps).rounded(), loopPeriod * fps - 1)
            let pts = frameIdx / fps
            guard let pair = makeReader(startPTS: max(0.0, pts - 0.25 / fps)) else {
                return nil
            }
            defer {
                endSession(pair.0)
            }
            let sessionOpt: VTDecompressionSession?
            if let factory = decompressionSessionFactory {
                sessionOpt = factory(fmt)
            } else {
                sessionOpt = makeDecompressionSession(formatDescription: fmt)
            }
            guard let sess = sessionOpt else {
                return nil
            }
            defer {
                VTDecompressionSessionWaitForAsynchronousFrames(sess)
                VTDecompressionSessionInvalidate(sess)
            }
            var result: CVPixelBuffer?
            var guardCount = 0
            while guardCount < 240, Date() < deadline, let sb = pair.1.copyNextSampleBuffer() {
                autoreleasepool {
                    guardCount += 1
                    let t = CMSampleBufferGetPresentationTimeStamp(sb).seconds
                    if case .frame(let pb) = decodeCompressedSample(sb, session: sess), t + 0.5 / fps >= pts {
                        result = pb
                    }
                }
                if result != nil { break }
            }
            return result
        }
    }

    // MARK: - Decode queue internals

    private func isCurrent(_ gen: Int) -> Bool {
        lock.withLock { gen == generation && running }
    }

    private func loadTrackIfNeeded(timeout: TimeInterval = 5.0) -> Bool {
        if track != nil && formatDescription != nil { return true }
        let deadline = DispatchTime.now() + max(0.05, timeout)
        let sema = DispatchSemaphore(value: 0)
        let box = TrackBox()
        asset.loadTracks(withMediaType: .video) { tracks, _ in
            box.track = tracks?.first
            sema.signal()
        }
        _ = sema.wait(timeout: deadline)
        guard let t = box.track else { return false }
        track = t
        let metaSema = DispatchSemaphore(value: 0)
        Task.detached {
            box.rate = (try? await t.load(.nominalFrameRate)).map(Double.init)
            box.formatDesc = (try? await t.load(.formatDescriptions))?.first
            metaSema.signal()
        }
        _ = metaSema.wait(timeout: deadline)
        if let raw = box.rate, raw.isFinite, raw >= 1 {
            // Snap 29.97/59.94-style rounding noise of integer-rate plates to the exact integer rate.
            let fps = abs(raw - raw.rounded()) < 0.05 ? raw.rounded() : raw
            lock.withLock { cachedFrameRate = fps }
        }
        formatDescription = box.formatDesc
        return formatDescription != nil
    }

    private func makeDecompressionSession(formatDescription: CMFormatDescription) -> VTDecompressionSession? {
        var sess: VTDecompressionSession?
        let status = VTDecompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            formatDescription: formatDescription,
            decoderSpecification: nil,
            imageBufferAttributes: Self.outputSettings as CFDictionary,
            outputCallback: nil,
            decompressionSessionOut: &sess
        )
        guard status == noErr, let s = sess else { return nil }
        VTSessionSetProperty(s, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        return s
    }

    enum DecodeOutcome {
        /// Sample buffer carried no media sample (marker / attachment-only buffer): neutral.
        case marker
        case frame(CVPixelBuffer)
        /// Decoder reported `kVTDecodeInfo_FrameDropped`.
        case dropped
        /// `VTDecompressionSessionDecodeFrame` / callback status != `noErr`, or no image produced.
        case error(OSStatus)
    }

    /// Synchronous decode (no `_EnableAsynchronousDecompression` flag: the callback runs before return).
    private func decodeCompressedSample(_ sb: CMSampleBuffer, session: VTDecompressionSession) -> DecodeOutcome {
        guard CMSampleBufferGetNumSamples(sb) > 0, CMSampleBufferGetTotalSampleSize(sb) > 0 else {
            return .marker
        }
        var outputPB: CVPixelBuffer?
        var callbackStatus: OSStatus = noErr
        var callbackFlags: VTDecodeInfoFlags = []
        var flagsOut: VTDecodeInfoFlags = []
        let status = VTDecompressionSessionDecodeFrame(
            session,
            sampleBuffer: sb,
            flags: [],
            infoFlagsOut: &flagsOut
        ) { decodeStatus, infoFlags, imageBuffer, _, _ in
            callbackStatus = decodeStatus
            callbackFlags = infoFlags
            if decodeStatus == noErr, let pb = imageBuffer {
                outputPB = pb
            }
        }
        if status != noErr { return .error(status) }
        if callbackStatus != noErr { return .error(callbackStatus) }
        if flagsOut.contains(.frameDropped) || callbackFlags.contains(.frameDropped) { return .dropped }
        guard let pb = outputPB else { return .error(OSStatus(kVTVideoDecoderBadDataErr)) }
        return .frame(pb)
    }

    private func makeReader(startPTS: Double) -> (AVAssetReader, AVAssetReaderTrackOutput)? {
        guard let track, let r = try? AVAssetReader(asset: asset) else { return nil }
        // nil outputSettings delivers compressed hvc1 packets directly to VTDecompressionSession (zero converter threads).
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        out.alwaysCopiesSampleData = false
        guard r.canAdd(out) else { return nil }
        r.add(out)
        let start = CMTime(seconds: max(0.0, startPTS), preferredTimescale: 60_000)
        r.timeRange = CMTimeRange(start: start, duration: .positiveInfinity)
        guard r.startReading() else { return nil }
        sessionCount += 1
        CosmicAerialDiagnostics.markDecoderSessionStarted()
        return (r, out)
    }

    private func endSession(_ r: AVAssetReader?) {
        guard let r else { return }
        r.cancelReading()
        sessionCount = max(0, sessionCount - 1)
        CosmicAerialDiagnostics.markDecoderSessionEnded()
    }

    private func tearDownReadersOnQueue() {
        if let s = vtSession {
            VTDecompressionSessionWaitForAsynchronousFrames(s)
            VTDecompressionSessionInvalidate(s)
            vtSession = nil
        }
        endSession(reader)
        endSession(nextReader)
        reader = nil
        output = nil
        nextReader = nil
        nextOutput = nil
    }

    private func prepareNextLoopReaderOnQueue() {
        guard nextReader == nil, let pair = makeReader(startPTS: 0.0) else { return }
        nextReader = pair.0
        nextOutput = pair.1
    }

    private func append(_ pb: CVPixelBuffer, pts: Double, loopIndex: Int, gen: Int) -> Bool {
        guard pts.isFinite else { return false }
        let frame = Frame(pixelBuffer: pb, mediaTime: Double(loopIndex) * loopPeriod + pts, loopIndex: loopIndex)
        return lock.withLock {
            // Never resurrect frames into a ring that was cleared by a newer start()/stop().
            guard gen == generation, running, !failure.isTerminallyFailed else { return false }
            let inserted = Self.insertOrdered(frame, into: &ring, lastDeliveredMediaTime: lastDeliveredMediaTime)
            if !inserted { failure.droppedOutOfOrderFrames += 1 }
            return inserted
        }
    }

    /// PTS-monotonic ring insertion: frames are kept in ascending `mediaTime`; a frame whose timestamp is
    /// not newer than the last delivered frame (timestamp regression) or duplicates a buffered one is dropped.
    static func insertOrdered(_ frame: Frame, into ring: inout [Frame], lastDeliveredMediaTime: Double) -> Bool {
        let t = frame.mediaTime
        guard t.isFinite, t > lastDeliveredMediaTime + 1e-6 else { return false }
        if let last = ring.last, t > last.mediaTime + 1e-6 {
            ring.append(frame)
            return true
        }
        if ring.contains(where: { abs($0.mediaTime - t) <= 1e-6 }) { return false }
        let idx = ring.firstIndex(where: { $0.mediaTime > t }) ?? ring.count
        ring.insert(frame, at: idx)
        return true
    }

    private func ensureSession() -> VTDecompressionSession? {
        if let s = vtSession { return s }
        guard let fmt = formatDescription, let s = makeDecompressionSession(formatDescription: fmt) else { return nil }
        vtSession = s
        return s
    }

    // MARK: - Terminal failure fuse (decode queue)

    private func resetFailureStreaksOnQueue() {
        lock.withLock {
            failure.consecutiveEmptyLoops = 0
            failure.consecutiveReaderFailures = 0
            failure.consecutiveDecodeErrors = 0
        }
    }

    /// Returns `true` when the fuse tripped (caller must stop immediately).
    private func registerReaderFailureOnQueue() -> Bool {
        let trip: Bool = lock.withLock {
            failure.consecutiveReaderFailures += 1
            return failure.consecutiveReaderFailures >= Self.terminalReaderFailureThreshold
        }
        if trip { enterTerminalFailureOnQueue() }
        return trip
    }

    private func registerEmptyLoopOnQueue() -> Bool {
        let trip: Bool = lock.withLock {
            failure.consecutiveEmptyLoops += 1
            return failure.consecutiveEmptyLoops >= Self.terminalEmptyLoopThreshold
        }
        if trip { enterTerminalFailureOnQueue() }
        return trip
    }

    private func registerDecodeErrorOnQueue(dropped: Bool) -> Bool {
        let trip: Bool = lock.withLock {
            failure.consecutiveDecodeErrors += 1
            if dropped { failure.droppedFrameCount += 1 } else { failure.totalDecodeErrors += 1 }
            return failure.consecutiveDecodeErrors >= Self.terminalDecodeErrorThreshold
        }
        if trip { enterTerminalFailureOnQueue() }
        return trip
    }

    /// Latches the terminal state and destroys the VT session + every reader (`activeVideoDecoderCount -> 0`).
    private func enterTerminalFailureOnQueue() {
        lock.withLock {
            failure.isTerminallyFailed = true
            running = false
            generation += 1
            fillScheduled = false
            ring.removeAll()
        }
        tearDownReadersOnQueue()
    }

    // MARK: - Fill loop (decode queue)

    private enum PassOutcome {
        case frame
        case neutral
        case decodeError(dropped: Bool)
        case endOfStream
    }

    private func fillOnQueue(_ gen: Int) {
        defer { lock.withLock { if gen == generation { fillScheduled = false } } }
        lock.withLock { failure.fillPassCount += 1 }
        while isCurrent(gen) {
            let count = lock.withLock { ring.count }
            if count >= capacity { break }
            if reader == nil || output == nil {
                // Reader lost (failed start / failed swap): rebuild, bounded by the reader-failure fuse.
                guard loadTrackIfNeeded(), let pair = makeReader(startPTS: pendingStartPTS) else {
                    if registerReaderFailureOnQueue() { return }
                    continue
                }
                reader = pair.0
                output = pair.1
                framesDecodedThisReader = 0
            }
            guard let out = output, let r = reader else { break }
            guard let sess = ensureSession() else {
                if registerReaderFailureOnQueue() { return }
                endSession(r)
                reader = nil
                output = nil
                continue
            }
            let outcome: PassOutcome = autoreleasepool {
                guard let sb = out.copyNextSampleBuffer() else { return .endOfStream }
                let pts = CMSampleBufferGetPresentationTimeStamp(sb).seconds
                if pts >= loopPeriod - prerollLead && nextReader == nil {
                    prepareNextLoopReaderOnQueue()
                }
                // Always feed reference packets before startFilterPTS through VT so subsequent P-frames stay clean.
                switch decodeCompressedSample(sb, session: sess) {
                case .marker:
                    return .neutral
                case .frame(let pb):
                    if pts >= startFilterPTS {
                        _ = append(pb, pts: pts, loopIndex: readerLoopIndex, gen: gen)
                    }
                    return .frame
                case .dropped:
                    return .decodeError(dropped: true)
                case .error:
                    return .decodeError(dropped: false)
                }
            }
            switch outcome {
            case .frame:
                framesDecodedThisReader += 1
                resetFailureStreaksOnQueue()
            case .neutral:
                break
            case .decodeError(let dropped):
                if registerDecodeErrorOnQueue(dropped: dropped) { return }
            case .endOfStream:
                if r.status == .failed {
                    if registerReaderFailureOnQueue() { return }
                } else if framesDecodedThisReader == 0 {
                    if registerEmptyLoopOnQueue() { return }
                }
                // End of loop: swap readers while reusing the same live VTDecompressionSession.
                endSession(r)
                reader = nil
                output = nil
                readerLoopIndex += 1
                startFilterPTS = -1.0
                pendingStartPTS = 0.0
                framesDecodedThisReader = 0
                if nextReader == nil { prepareNextLoopReaderOnQueue() }
                if let nr = nextReader, let no = nextOutput {
                    reader = nr
                    output = no
                    nextReader = nil
                    nextOutput = nil
                    lock.withLock { wrapCount += 1 }
                }
            }
        }
    }
}
