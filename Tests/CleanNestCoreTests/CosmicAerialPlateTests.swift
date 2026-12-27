import AVFoundation
import AppKit
import CleanNestCore
import CoreGraphics
import CoreMedia
import CoreVideo
import CryptoKit
import Foundation
import Metal
import SwiftUI
import XCTest
@testable import CleanNest

final class CosmicAerialPlateTests: XCTestCase {
    private static func repoRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static func extractCGImage(asset: AVURLAsset, timeSeconds: Double) throws -> CGImage {
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = .zero
        gen.maximumSize = CGSize(width: 2560, height: 1600)
        // Use exact 30 fps rational CMTime to prevent Double(12 - 1/30) truncating from frame 359 to 358.
        let cmTime = CMTime(value: Int64((timeSeconds * 30.0).rounded()), timescale: 30)
        var actual = CMTime.zero
        return try gen.copyCGImage(at: cmTime, actualTime: &actual)
    }

    private static func rgbBytes(from image: CGImage) -> [UInt8] {
        let w = image.width
        let h = image.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        buf.withUnsafeMutableBytes { raw in
            let ctx = CGContext(
                data: raw.baseAddress,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return buf
    }

    private static func rmseRGB(_ a: [UInt8], _ b: [UInt8]) -> Double {
        precondition(a.count == b.count)
        let pxCount = a.count / 4
        var sumSq = 0.0
        for i in stride(from: 0, to: a.count, by: 4) {
            let dr = Double(a[i]) - Double(b[i])
            let dg = Double(a[i + 1]) - Double(b[i + 1])
            let db = Double(a[i + 2]) - Double(b[i + 2])
            sumSq += dr * dr + dg * dg + db * db
        }
        return Foundation.sqrt(sumSq / Double(pxCount * 3))
    }

    func testBundled1600pPlateResolutionAndSizeBudget() throws {
        let url = CosmicPlateCatalog.resolveBundled1600pURL(sourceFallbackRoot: Self.repoRoot())
        XCTAssertNotNil(url, "Bundled 1600p Gargantua plate must be locatable in repo or bundle")
        let plateURL = try XCTUnwrap(url)
        let size = try XCTUnwrap(CosmicPlateCatalog.fileSize(of: plateURL))
        let minBytes: Int64 = 1 * 1024 * 1024
        let maxBytes: Int64 = 35 * 1024 * 1024
        XCTAssertGreaterThanOrEqual(size, minBytes, "1600p HEVC plate should be >= 1 MB non-stub asset (got \(size) bytes)")
        XCTAssertLessThanOrEqual(size, maxBytes, "1600p HEVC plate must stay <= 35 MB (got \(size) bytes)")
        let summary = CosmicPlateCatalog.statusSummary(sourceFallbackRoot: Self.repoRoot())
        XCTAssertEqual(summary.formattedBundledSize, "33.6 MB", "Bundled plate UI size label must match macOS decimal 33.6 MB")
    }

    func testBundled1600pTrackMetadataAndHVC1Tag() async throws {
        let plateURL = try XCTUnwrap(CosmicPlateCatalog.resolveBundled1600pURL(sourceFallbackRoot: Self.repoRoot()))
        let asset = AVURLAsset(url: plateURL)
        let duration = try await asset.load(.duration)
        let durSec = CMTimeGetSeconds(duration)
        XCTAssertEqual(durSec, 12.0, accuracy: 0.2, "Loop duration must be ~12.0s")

        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first, "Plate must contain a video track")
        let natSize = try await track.load(.naturalSize)
        let fps = try await track.load(.nominalFrameRate)
        let formats = try await track.load(.formatDescriptions)

        XCTAssertEqual(Int(natSize.width.rounded()), 2560)
        XCTAssertEqual(Int(natSize.height.rounded()), 1600)
        XCTAssertEqual(Double(fps), 30.0, accuracy: 1.0)

        let fmt = try XCTUnwrap(formats.first)
        let subType = CMFormatDescriptionGetMediaSubType(fmt)
        let fourCC = String(
            bytes: [
                UInt8((subType >> 24) & 0xff),
                UInt8((subType >> 16) & 0xff),
                UInt8((subType >> 8) & 0xff),
                UInt8(subType & 0xff)
            ],
            encoding: .ascii
        )
        XCTAssertEqual(fourCC, "hvc1", "macOS VideoToolbox hardware decoding requires hvc1 FourCC tag")
    }

    func testBundled1600pSeamlessLoopBoundaryRMSE() throws {
        let plateURL = try XCTUnwrap(CosmicPlateCatalog.resolveBundled1600pURL(sourceFallbackRoot: Self.repoRoot()))
        let asset = AVURLAsset(url: plateURL, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let img0 = try Self.extractCGImage(asset: asset, timeSeconds: 0.0)
        let img1 = try Self.extractCGImage(asset: asset, timeSeconds: 1.0 / 30.0)
        let imgLast = try Self.extractCGImage(asset: asset, timeSeconds: 12.0 - 1.0 / 30.0)

        let b0 = Self.rgbBytes(from: img0)
        let b1 = Self.rgbBytes(from: img1)
        let bLast = Self.rgbBytes(from: imgLast)

        let stepRMSE = Self.rmseRGB(b0, b1)
        let seamRMSE = Self.rmseRGB(bLast, b0)
        XCTAssertLessThanOrEqual(
            seamRMSE,
            max(stepRMSE * 2.0, 2.5),
            "Seam RMSE (\(seamRMSE)) must match frame step RMSE (\(stepRMSE))"
        )
    }

    func testBT709VideoRangeBlackDecodeIsPureZero() throws {
        // Exact coefficients matching `CNShaders.metal` cosmicAerialFragment 10-bit video range decode.
        let yRaw: Double = (64.0 * 64.0) / 65535.0
        let cRaw: Double = 32768.0 / 65535.0
        let y = max(0.0, (yRaw - 0.06250095) * 1.1689319)
        let cb = (cRaw - 0.50000763) * 1.1428397
        let cr = (cRaw - 0.50000763) * 1.1428397
        let r = max(0.0, y + 1.5748 * cr)
        let g = max(0.0, y - 0.1873 * cb - 0.4681 * cr)
        let b = max(0.0, y + 1.8556 * cb)
        XCTAssertEqual(r, 0.0, accuracy: 1e-4)
        XCTAssertEqual(g, 0.0, accuracy: 1e-4)
        XCTAssertEqual(b, 0.0, accuracy: 1e-4)

        // Verify top 8% zenith deep-space band in the encoded plate stays pure OLED black (< 1.0 / 255).
        let plateURL = try XCTUnwrap(CosmicPlateCatalog.resolveBundled1600pURL(sourceFallbackRoot: Self.repoRoot()))
        let asset = AVURLAsset(url: plateURL, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let img0 = try Self.extractCGImage(asset: asset, timeSeconds: 0.0)
        let bytes = Self.rgbBytes(from: img0)
        let w = img0.width
        let topRows = max(1, Int(Double(img0.height) * 0.08))
        var lumSum = 0.0
        var count = 0
        for row in 0..<topRows {
            for col in 0..<w {
                let idx = (row * w + col) * 4
                lumSum += 0.2126 * Double(bytes[idx]) + 0.7152 * Double(bytes[idx + 1]) + 0.0722 * Double(bytes[idx + 2])
                count += 1
            }
        }
        let meanLum = lumSum / Double(max(1, count))
        XCTAssertLessThan(meanLum, 1.0, "Top 8% OLED zenith band must decode to near-zero black (got \(meanLum))")
    }

    func testOnDemand4KFailClosedFallback() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest4KFailClosed-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let root = Self.repoRoot()
        let fakeSHA = String(repeating: "a", count: 64)

        // 1. Missing file -> fails closed to bundled 1600p.
        let rMissing = try XCTUnwrap(CosmicPlateCatalog.resolveActivePlate(
            preferredTier: .onDemand4K,
            cacheDirectory: tmpDir,
            expected4KSHA256: fakeSHA,
            sourceFallbackRoot: root
        ))
        XCTAssertEqual(rMissing.activeTier, .bundled1600p)
        XCTAssertFalse(rMissing.isVerified4K)

        // 2. Undersized corrupt file (< 1 MB) -> fails closed.
        let target4K = tmpDir.appendingPathComponent(CosmicPlateSlot.gargantuaStage.onDemand4KFilename)
        try Data(repeating: 0x11, count: 1024).write(to: target4K)
        let smallSHA = try XCTUnwrap(CosmicPlateCatalog.sha256Hex(of: target4K))
        let rSmall = try XCTUnwrap(CosmicPlateCatalog.resolveActivePlate(
            preferredTier: .onDemand4K,
            cacheDirectory: tmpDir,
            expected4KSHA256: smallSHA,
            sourceFallbackRoot: root
        ))
        XCTAssertEqual(rSmall.activeTier, .bundled1600p)

        // 3. Oversized file (> 1 MB) with mismatched digest -> fails closed.
        let largeData = Data(repeating: 0x42, count: 1_100_000)
        try largeData.write(to: target4K)
        let rMismatch = try XCTUnwrap(CosmicPlateCatalog.resolveActivePlate(
            preferredTier: .onDemand4K,
            cacheDirectory: tmpDir,
            expected4KSHA256: fakeSHA,
            sourceFallbackRoot: root
        ))
        XCTAssertEqual(rMismatch.activeTier, .bundled1600p)

        // 4. Verified file (> 1 MB) with matching SHA-256 -> activates .onDemand4K offline.
        let goodSHA = SHA256.hash(data: largeData).map { String(format: "%02x", $0) }.joined()
        let rGood = try XCTUnwrap(CosmicPlateCatalog.resolveActivePlate(
            preferredTier: .onDemand4K,
            cacheDirectory: tmpDir,
            expected4KSHA256: goodSHA,
            sourceFallbackRoot: root
        ))
        XCTAssertEqual(rGood.activeTier, .onDemand4K)
        XCTAssertTrue(rGood.isVerified4K)
    }

    func testFocalAspectFillAndSafeInsetBounds() {
        let anchor = CosmicPlateCatalog.focalAnchorNormalized
        // Wide / native windows: aspect-fill strictly inside the plate.
        for sz in [CGSize(width: 1440, height: 900), CGSize(width: 2560, height: 1080)] {
            let tf = CosmicPlateCatalog.focalAspectFillTransform(viewportSize: sz)
            XCTAssertGreaterThanOrEqual(tf.offset.x, -1e-5)
            XCTAssertGreaterThanOrEqual(tf.offset.y, -1e-5)
            XCTAssertLessThanOrEqual(tf.offset.x + tf.scale.x, 1.0001)
            XCTAssertLessThanOrEqual(tf.offset.y + tf.scale.y, 1.0001)
            XCTAssertGreaterThanOrEqual(Float(anchor.x), tf.offset.x)
            XCTAssertLessThanOrEqual(Float(anchor.x), tf.offset.x + tf.scale.x)
            XCTAssertGreaterThanOrEqual(Float(anchor.y), tf.offset.y)
            XCTAssertLessThanOrEqual(Float(anchor.y), tf.offset.y + tf.scale.y)
        }
        // Narrow 960x720: width-first proportional scaling keeps the full disk span (no wing crop) and the
        // black hole at 23-26% of the window width (plate shadow width ~24.3% of plate width).
        let narrow = CosmicPlateCatalog.focalAspectFillTransform(viewportSize: CGSize(width: 960, height: 720))
        XCTAssertGreaterThanOrEqual(narrow.scale.x, 0.94)
        XCTAssertLessThanOrEqual(narrow.offset.x + narrow.scale.x, 1.0001)
        let bhFraction = 0.243 / Double(narrow.scale.x)
        XCTAssertGreaterThanOrEqual(bhFraction, 0.23)
        XCTAssertLessThanOrEqual(bhFraction, 0.26)
        let focusY = (Float(anchor.y) - narrow.offset.y) / narrow.scale.y
        XCTAssertEqual(focusY, Float(anchor.y), accuracy: 0.01)

        let wideInset = CosmicSovereignConsoleView.focalSafeInset(for: CGSize(width: 1440, height: 900))
        let narrowInset = CosmicSovereignConsoleView.focalSafeInset(for: CGSize(width: 960, height: 720))
        XCTAssertEqual(wideInset.leading, 22, accuracy: 0.1)
        XCTAssertEqual(wideInset.bottom, 84, accuracy: 0.1)
        XCTAssertEqual(narrowInset.leading, 16, accuracy: 0.1)
        XCTAssertEqual(narrowInset.bottom, 76, accuracy: 0.1)
        XCTAssertLessThan(narrowInset.leading, wideInset.leading)
        XCTAssertLessThan(narrowInset.bottom, wideInset.bottom)
    }

    func testLoopTimeWrappingAndClassicZeroDecoderFlagContract() {
        XCTAssertEqual(CosmicPlateCatalog.wrapLoopTime(0.0), 0.0, accuracy: 1e-6)
        XCTAssertEqual(CosmicPlateCatalog.wrapLoopTime(12.0), 0.0, accuracy: 1e-6)
        XCTAssertEqual(CosmicPlateCatalog.wrapLoopTime(-0.5), 11.5, accuracy: 1e-6)
        XCTAssertEqual(CosmicPlateCatalog.wrapLoopTime(25.25), 1.25, accuracy: 1e-6)
        XCTAssertEqual(CosmicPlateCatalog.wrapLoopTime(.nan), 0.0, accuracy: 1e-6)
        // Strictly read-only queries must not crash or trigger decoder init.
        _ = CosmicAerialEngine.hasInitializedVideoDecoder
        _ = CosmicAerialEngine.everInitializedVideoDecoder
        XCTAssertGreaterThanOrEqual(CosmicAerialEngine.activeVideoDecoderCount, 0)
    }

    // MARK: - AVAssetReader ring loop

    private static func lumaChecksum(_ pb: CVPixelBuffer) -> UInt64 {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(pb, 0) else { return 0 }
        let bpr = CVPixelBufferGetBytesPerRowOfPlane(pb, 0)
        let h = CVPixelBufferGetHeightOfPlane(pb, 0)
        let ptr = base.assumingMemoryBound(to: UInt8.self)
        var hash: UInt64 = 0xcbf29ce484222325
        for row in stride(from: 0, to: h, by: 7) {
            for col in stride(from: 0, to: bpr, by: 13) {
                hash ^= UInt64(ptr[row * bpr + col])
                hash = hash &* 0x100000001b3
            }
        }
        return hash
    }

    private func waitForFrames(_ loop: CosmicPlateReaderLoop, upTo media: Double, timeout: TimeInterval) -> [CosmicPlateReaderLoop.Frame] {
        var frames: [CosmicPlateReaderLoop.Frame] = []
        let deadline = Date().addingTimeInterval(timeout)
        var target = media
        while Date() < deadline {
            if let f = loop.dequeueFrame(upTo: target, tolerance: 0.001) {
                frames.append(f)
                if f.mediaTime >= media - 1e-6 { break }
            } else {
                Thread.sleep(forTimeInterval: 0.004)
            }
            target = media
        }
        return frames
    }

    func testReaderLoopDecodesMetalCompatible10BitAndWrapsSeamlessly() throws {
        let plateURL = try XCTUnwrap(CosmicPlateCatalog.resolveBundled1600pURL(sourceFallbackRoot: Self.repoRoot()))
        let loop = CosmicPlateReaderLoop(url: plateURL, loopPeriod: 12.0, capacity: 2, prerollLead: 0.4)
        loop.start(atMediaTime: 11.70)
        // Consume one frame at a time across the 12.0 s boundary.
        var collected: [CosmicPlateReaderLoop.Frame] = []
        let deadline = Date().addingTimeInterval(20)
        var step = 0
        while Date() < deadline, collected.last.map({ $0.mediaTime < 12.25 }) ?? true {
            let target = (collected.first?.mediaTime ?? 11.70) + Double(step) / 30.0
            if let f = loop.dequeueFrame(upTo: target, tolerance: 0.25 / 30.0) {
                collected.append(f)
                step += 1
            } else {
                Thread.sleep(forTimeInterval: 0.003)
            }
        }
        XCTAssertLessThanOrEqual(loop.bufferedFrameCount, 2, "Ring must hold at most 2 decoded frames")
        XCTAssertGreaterThanOrEqual(collected.count, 12)
        let first = try XCTUnwrap(collected.first)
        XCTAssertEqual(CVPixelBufferGetPixelFormatType(first.pixelBuffer), kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
        XCTAssertNotNil(CVPixelBufferGetIOSurface(first.pixelBuffer), "Zero-copy path requires IOSurface-backed buffers")
        XCTAssertEqual(CVPixelBufferGetWidth(first.pixelBuffer), 2560)
        XCTAssertEqual(CVPixelBufferGetHeight(first.pixelBuffer), 1600)
        // Strictly monotonic unwrapped media timeline with uniform 1/30 s steps across the wrap.
        for (a, b) in zip(collected, collected.dropFirst()) {
            XCTAssertEqual(b.mediaTime - a.mediaTime, 1.0 / 30.0, accuracy: 0.002, "No dup/skip at \(a.mediaTime)")
        }
        XCTAssertTrue(collected.contains { $0.loopIndex == 1 && abs($0.mediaTime - 12.0) < 0.002 }, "Wrapped first frame must be stamped 12.0 s")
        XCTAssertGreaterThanOrEqual(loop.loopWrapCount, 1)
        loop.stop(synchronously: true)
    }

    func testReaderLoopReleaseDropsActiveDecoderCount() throws {
        let plateURL = try XCTUnwrap(CosmicPlateCatalog.resolveBundled1600pURL(sourceFallbackRoot: Self.repoRoot()))
        let baseline = CosmicAerialDiagnostics.snapshot.activeVideoDecoderCount
        let loop = CosmicPlateReaderLoop(url: plateURL)
        loop.start(atMediaTime: 2.0)
        let frames = waitForFrames(loop, upTo: 2.03, timeout: 10)
        XCTAssertFalse(frames.isEmpty)
        XCTAssertGreaterThan(CosmicAerialDiagnostics.snapshot.activeVideoDecoderCount, baseline)
        XCTAssertTrue(CosmicAerialDiagnostics.snapshot.everInitializedVideoDecoder)
        loop.stop(synchronously: true)
        XCTAssertEqual(loop.bufferedFrameCount, 0)
        XCTAssertEqual(CosmicAerialDiagnostics.snapshot.activeVideoDecoderCount, baseline, "stop() must destroy every AVAssetReader session")
    }

    func testDeterministicSingleFrameDecodeAndRealMotion() throws {
        let plateURL = try XCTUnwrap(CosmicPlateCatalog.resolveBundled1600pURL(sourceFallbackRoot: Self.repoRoot()))
        let baseline = CosmicAerialDiagnostics.snapshot.activeVideoDecoderCount
        let loop = CosmicPlateReaderLoop(url: plateURL)
        let a = try XCTUnwrap(loop.decodeSingleFrame(atLoopTime: 4.0))
        let b = try XCTUnwrap(loop.decodeSingleFrame(atLoopTime: 16.0))   // wraps to 4.0
        let c = try XCTUnwrap(loop.decodeSingleFrame(atLoopTime: 5.0))
        XCTAssertEqual(Self.lumaChecksum(a), Self.lumaChecksum(b), "Same loop time must decode the identical frame")
        XCTAssertNotEqual(Self.lumaChecksum(a), Self.lumaChecksum(c), "Plate must really move between 4.0 s and 5.0 s")
        XCTAssertEqual(CosmicAerialDiagnostics.snapshot.activeVideoDecoderCount, baseline, "One-shot snapshot readers must be released")
    }

    func testBundledPlatePerSecondMotionHasNoStallValley() throws {
        let plateURL = try XCTUnwrap(CosmicPlateCatalog.resolveBundled1600pURL(sourceFallbackRoot: Self.repoRoot()))
        let asset = AVURLAsset(url: plateURL, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        var minRMSE = Double.greatestFiniteMagnitude
        // Sample 1 s steps spread over the loop, including the 11 s -> 12 s (== 0 s) wrap.
        for second in [0, 3, 5, 7, 9, 11] {
            let a = Self.rgbBytes(from: try Self.extractCGImage(asset: asset, timeSeconds: Double(second)))
            let b = Self.rgbBytes(from: try Self.extractCGImage(asset: asset, timeSeconds: Double((second + 1) % 12)))
            minRMSE = min(minRMSE, Self.rmseRGB(a, b))
        }
        XCTAssertGreaterThanOrEqual(minRMSE, 3.5, "Every sampled 1 s step must visibly move (min RMSE \(minRMSE))")
    }

    func testDrawableSizeIsCappedAtNativePlate() {
        let wide = CosmicAerialHostView.cappedDrawableSize(viewport: CGSize(width: 1440, height: 900), backingScale: 2.0)
        XCTAssertEqual(wide.width, 2560, accuracy: 0.5)
        XCTAssertEqual(wide.height, 1600, accuracy: 0.5)
        let narrow = CosmicAerialHostView.cappedDrawableSize(viewport: CGSize(width: 960, height: 720), backingScale: 2.0)
        XCTAssertEqual(narrow.width, 1920, accuracy: 0.5)
        XCTAssertEqual(narrow.height, 1440, accuracy: 0.5)
        let bench = CosmicAerialHostView.cappedDrawableSize(viewport: CGSize(width: 1280, height: 800), backingScale: 2.0)
        XCTAssertLessThanOrEqual(bench.width, 2560)
        XCTAssertLessThanOrEqual(bench.height, 1600)
    }

    // MARK: - Terminal failure fuse, PTS monotonic ring, no B-frames

    /// Writes `ftyp + moov` of the bundled plate followed by `payload` as the `mdat` body (sample tables
    /// still describe the original 360 samples, so payload bytes beyond EOF are a truncated plate).
    private static func makeDerivedPlate(named name: String, payload: (Data) -> Data) throws -> URL {
        let plateURL = try XCTUnwrap(CosmicPlateCatalog.resolveBundled1600pURL(sourceFallbackRoot: repoRoot()))
        let data = try Data(contentsOf: plateURL)
        var offset = 0
        var mdatOffset: Int?
        while offset + 8 <= data.count {
            let size = data[offset..<offset + 4].reduce(0) { ($0 << 8) | Int($1) }
            let type = String(bytes: data[offset + 4..<offset + 8], encoding: .ascii)
            if type == "mdat" { mdatOffset = offset; break }
            guard size >= 8 else { break }
            offset += size
        }
        let mdat = try XCTUnwrap(mdatOffset, "Bundled plate must be a faststart mp4 (moov before mdat)")
        let body = payload(data.subdata(in: (mdat + 8)..<data.count))
        var out = data.subdata(in: 0..<mdat)
        let boxSize = UInt32(8 + body.count)
        out.append(contentsOf: [UInt8(boxSize >> 24), UInt8((boxSize >> 16) & 0xff), UInt8((boxSize >> 8) & 0xff), UInt8(boxSize & 0xff)])
        out.append(contentsOf: Array("mdat".utf8))
        out.append(body)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestPlateFuse-\(name)-\(UUID().uuidString).mp4")
        try out.write(to: url)
        return url
    }

    private static func processCPUSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1e6
            + Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1e6
    }

    /// Drives the loop like `CosmicAerialEngine` does (60 Hz dequeue + 1 s resync) and returns the time it
    /// took to trip the terminal fuse, or `nil` after `timeout`.
    private func driveUntilTerminal(_ loop: CosmicPlateReaderLoop, timeout: TimeInterval) -> TimeInterval? {
        let t0 = Date()
        loop.start(atMediaTime: 0.0)
        var lastResync = Date()
        while Date().timeIntervalSince(t0) < timeout {
            if loop.isTerminallyFailed { return Date().timeIntervalSince(t0) }
            _ = loop.dequeueFrame(upTo: Date().timeIntervalSince(t0), tolerance: 0.01)
            if Date().timeIntervalSince(lastResync) > 1.0 {
                lastResync = Date()
                loop.start(atMediaTime: Date().timeIntervalSince(t0))
            }
            Thread.sleep(forTimeInterval: 1.0 / 60.0)
        }
        return loop.isTerminallyFailed ? Date().timeIntervalSince(t0) : nil
    }

    private func assertTerminalAndIdle(_ loop: CosmicPlateReaderLoop, baseline: Int, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(loop.isTerminallyFailed, file: file, line: line)
        XCTAssertFalse(loop.isRunning, file: file, line: line)
        XCTAssertEqual(loop.bufferedFrameCount, 0, file: file, line: line)
        XCTAssertEqual(loop.activeSessionCount, 0, "Terminal fuse must destroy every AVAssetReader / VT session", file: file, line: line)
        XCTAssertEqual(CosmicAerialDiagnostics.snapshot.activeVideoDecoderCount, baseline, file: file, line: line)
        if baseline == 0 {
            XCTAssertEqual(CosmicAerialEngine.activeVideoDecoderCount, 0, file: file, line: line)
        }
        // Zero busy-wait: keep polling like a 60 Hz host for 0.5 s; no fill pass may be scheduled.
        let passes = loop.failureDiagnostics.fillPassCount
        let cpu0 = Self.processCPUSeconds()
        let wall0 = Date()
        for _ in 0..<30 {
            XCTAssertNil(loop.dequeueFrame(upTo: 1_000, tolerance: 1), file: file, line: line)
            loop.start(atMediaTime: 0)   // resync attempts must short-circuit
            Thread.sleep(forTimeInterval: 1.0 / 60.0)
        }
        let wall = Date().timeIntervalSince(wall0)
        let cpu = Self.processCPUSeconds() - cpu0
        XCTAssertEqual(loop.failureDiagnostics.fillPassCount, passes, "No decode work after the fuse tripped", file: file, line: line)
        XCTAssertFalse(loop.isRunning, file: file, line: line)
        XCTAssertNil(loop.decodeSingleFrame(atLoopTime: 1.0), file: file, line: line)
        XCTAssertLessThan(cpu, wall * 0.5, "CPU must not busy-wait after the fuse (cpu \(cpu)s over \(wall)s)", file: file, line: line)
    }

    func testZeroFramePlateContainerTripsTerminalFuseWithinTwoSeconds() throws {
        let baseline = CosmicAerialDiagnostics.snapshot.activeVideoDecoderCount

        // (a) Hollow container: full moov (360 sample entries) + empty mdat -> every loop yields zero frames.
        let hollow = try Self.makeDerivedPlate(named: "hollow") { _ in Data() }
        defer { try? FileManager.default.removeItem(at: hollow) }
        let loopA = CosmicPlateReaderLoop(url: hollow)
        let elapsedA = try XCTUnwrap(driveUntilTerminal(loopA, timeout: 2.0), "Hollow plate must trip the fuse within 2.0 s")
        XCTAssertLessThanOrEqual(elapsedA, 2.0)
        let diagA = loopA.failureDiagnostics
        XCTAssertTrue(
            diagA.consecutiveEmptyLoops >= CosmicPlateReaderLoop.terminalEmptyLoopThreshold
                || diagA.consecutiveReaderFailures >= CosmicPlateReaderLoop.terminalReaderFailureThreshold,
            "Fuse must trip on empty loops or reader failures (\(diagA))"
        )
        assertTerminalAndIdle(loopA, baseline: baseline)

        // (b) Zero-track mp4 container (no video track at all).
        let empty = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestPlateFuse-zero-track-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: empty) }
        let movie = AVMutableMovie()
        try movie.writeHeader(to: empty, fileType: .mp4, options: .addMovieHeaderToDestination)
        let loopB = CosmicPlateReaderLoop(url: empty)
        let elapsedB = try XCTUnwrap(driveUntilTerminal(loopB, timeout: 2.0), "Zero-track plate must trip the fuse within 2.0 s")
        XCTAssertLessThanOrEqual(elapsedB, 2.0)
        XCTAssertGreaterThanOrEqual(loopB.failureDiagnostics.consecutiveReaderFailures, CosmicPlateReaderLoop.terminalReaderFailureThreshold)
        assertTerminalAndIdle(loopB, baseline: baseline)
    }

    func testTruncatedCorruptPayloadTripsTerminalFuseWithinTwoSeconds() throws {
        let baseline = CosmicAerialDiagnostics.snapshot.activeVideoDecoderCount
        // Deterministic garbage in place of the compressed HEVC slices, truncated to 2 MiB of the 33.6 MB (32.05 MiB) bundled plate.
        let corrupt = try Self.makeDerivedPlate(named: "corrupt") { original in
            var rng: UInt64 = 0x9E37_79B9_7F4A_7C15
            var bytes = [UInt8](repeating: 0, count: min(original.count, 2 * 1024 * 1024))
            for i in bytes.indices {
                rng ^= rng << 13
                rng ^= rng >> 7
                rng ^= rng << 17
                bytes[i] = UInt8(truncatingIfNeeded: rng)
            }
            return Data(bytes)
        }
        defer { try? FileManager.default.removeItem(at: corrupt) }
        let loop = CosmicPlateReaderLoop(url: corrupt)
        let elapsed = try XCTUnwrap(driveUntilTerminal(loop, timeout: 2.0), "Corrupt plate must trip the fuse within 2.0 s")
        XCTAssertLessThanOrEqual(elapsed, 2.0)
        let diag = loop.failureDiagnostics
        XCTAssertGreaterThan(diag.totalDecodeErrors + diag.droppedFrameCount, 0, "Corrupt slices must be counted as decode errors")
        XCTAssertTrue(
            diag.consecutiveReaderFailures >= CosmicPlateReaderLoop.terminalReaderFailureThreshold
                || diag.consecutiveDecodeErrors >= CosmicPlateReaderLoop.terminalDecodeErrorThreshold,
            "Fuse must trip on reader failures or decode errors (\(diag))"
        )
        assertTerminalAndIdle(loop, baseline: baseline)
    }

    func testHealthyPlateNeverTripsFuseAndKeepsCountersAtZero() throws {
        let plateURL = try XCTUnwrap(CosmicPlateCatalog.resolveBundled1600pURL(sourceFallbackRoot: Self.repoRoot()))
        let loop = CosmicPlateReaderLoop(url: plateURL)
        loop.start(atMediaTime: 3.0)
        let frames = waitForFrames(loop, upTo: 3.3, timeout: 10)
        XCTAssertFalse(frames.isEmpty)
        let diag = loop.failureDiagnostics
        XCTAssertFalse(diag.isTerminallyFailed)
        XCTAssertEqual(diag.totalDecodeErrors, 0)
        XCTAssertEqual(diag.droppedFrameCount, 0)
        XCTAssertEqual(diag.consecutiveDecodeErrors, 0)
        XCTAssertEqual(diag.consecutiveReaderFailures, 0)
        XCTAssertEqual(diag.consecutiveEmptyLoops, 0)
        loop.stop(synchronously: true)
        XCTAssertEqual(loop.activeSessionCount, 0)
    }

    func testBundledPlateHasNoBFrameReorderAndStrictlyMonotonicPTS() async throws {
        let plateURL = try XCTUnwrap(CosmicPlateCatalog.resolveBundled1600pURL(sourceFallbackRoot: Self.repoRoot()))
        let asset = AVURLAsset(url: plateURL, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        output.alwaysCopiesSampleData = false
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var pts: [Double] = []
        var reordered = 0
        while let sb = output.copyNextSampleBuffer() {
            guard CMSampleBufferGetNumSamples(sb) > 0 else { continue }
            let p = CMSampleBufferGetPresentationTimeStamp(sb)
            let d = CMSampleBufferGetDecodeTimeStamp(sb)
            // has_b_frames == 0: decode order == presentation order (DTS equals PTS when present).
            if d.isValid && d.isNumeric && abs(d.seconds - p.seconds) > 1e-6 { reordered += 1 }
            pts.append(p.seconds)
        }
        XCTAssertEqual(reader.status, .completed)
        XCTAssertEqual(pts.count, 360, "12.0 s x 30 fps plate must carry exactly 360 packets")
        XCTAssertEqual(reordered, 0, "Plate must contain no B-frame reordering (has_b_frames == 0)")
        for (a, b) in zip(pts, pts.dropFirst()) {
            XCTAssertGreaterThan(b, a, "Packet PTS must be strictly increasing (\(a) -> \(b))")
            XCTAssertEqual(b - a, 1.0 / 30.0, accuracy: 0.001)
        }
    }

    func testRingInsertionIsPTSMonotonicAndDropsRegressions() throws {
        var pbOut: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, 4, 4, kCVPixelFormatType_32BGRA, nil, &pbOut)
        let pb = try XCTUnwrap(pbOut)
        func frame(_ t: Double) -> CosmicPlateReaderLoop.Frame {
            CosmicPlateReaderLoop.Frame(pixelBuffer: pb, mediaTime: t, loopIndex: t.isFinite ? Int(t / 12.0) : 0)
        }
        var ring: [CosmicPlateReaderLoop.Frame] = []
        XCTAssertTrue(CosmicPlateReaderLoop.insertOrdered(frame(1.0), into: &ring, lastDeliveredMediaTime: -.infinity))
        XCTAssertTrue(CosmicPlateReaderLoop.insertOrdered(frame(1.0 + 2.0 / 30.0), into: &ring, lastDeliveredMediaTime: -.infinity))
        // Out-of-order (earlier) frame is inserted in PTS order, not appended.
        XCTAssertTrue(CosmicPlateReaderLoop.insertOrdered(frame(1.0 + 1.0 / 30.0), into: &ring, lastDeliveredMediaTime: -.infinity))
        XCTAssertEqual(ring.map(\.mediaTime), [1.0, 1.0 + 1.0 / 30.0, 1.0 + 2.0 / 30.0])
        // Duplicate timestamp is rejected.
        XCTAssertFalse(CosmicPlateReaderLoop.insertOrdered(frame(1.0 + 1.0 / 30.0), into: &ring, lastDeliveredMediaTime: -.infinity))
        // Timestamp regression behind the last delivered frame is rejected.
        XCTAssertFalse(CosmicPlateReaderLoop.insertOrdered(frame(0.9), into: &ring, lastDeliveredMediaTime: 0.95))
        XCTAssertFalse(CosmicPlateReaderLoop.insertOrdered(frame(.nan), into: &ring, lastDeliveredMediaTime: -.infinity))
        XCTAssertEqual(ring.count, 3)
        for (a, b) in zip(ring, ring.dropFirst()) { XCTAssertLessThan(a.mediaTime, b.mediaTime) }
    }

    func testWarmSafeVignetteIsWarmAndNeverCool() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("No Metal device") }
        let tex = try XCTUnwrap(CosmicAerialEngine.makeWarmVignetteTexture(device: device))
        var bytes = [UInt8](repeating: 0, count: tex.width * tex.height * 4)
        tex.getBytes(&bytes, bytesPerRow: tex.width * 4, from: MTLRegionMake2D(0, 0, tex.width, tex.height), mipmapLevel: 0)
        var maxR: UInt8 = 0
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let b = bytes[i], g = bytes[i + 1], r = bytes[i + 2]
            XCTAssertGreaterThanOrEqual(r, g)
            XCTAssertGreaterThanOrEqual(g, b)
            maxR = max(maxR, r)
        }
        XCTAssertGreaterThan(maxR, 0, "Vignette must not be a flat flash-black frame")
        XCTAssertLessThanOrEqual(maxR, 16, "Vignette must stay a deep obsidian base")
    }

    // MARK: - Skin-scoped lens + demo presentation truth

    func testLiquidGlassLensRefractsOnlyOnFreeAurora() {
        var evaluations = 0
        func probe() -> Bool { evaluations += 1; return true }

        XCTAssertFalse(CNLiquidGlassLensModifier.appliesRefraction(skin: .classic, reduceTransparency: false, shaderAvailable: probe()))
        XCTAssertEqual(evaluations, 0, "Classic must never evaluate shaderAvailable")
        XCTAssertFalse(CNLiquidGlassLensModifier.appliesRefraction(skin: .cosmic, reduceTransparency: false, shaderAvailable: probe()))
        XCTAssertEqual(evaluations, 0, "Cosmic must never evaluate shaderAvailable")
        XCTAssertFalse(CNLiquidGlassLensModifier.appliesRefraction(skin: .aurora, reduceTransparency: true, shaderAvailable: probe()))
        XCTAssertEqual(evaluations, 0, "Reduce Transparency must short-circuit shaderAvailable")
        XCTAssertTrue(CNLiquidGlassLensModifier.appliesRefraction(skin: .aurora, reduceTransparency: false, shaderAvailable: probe()))
        XCTAssertEqual(evaluations, 1, "Free default Aurora must evaluate shaderAvailable")
        XCTAssertFalse(CNLiquidGlassLensModifier.appliesRefraction(skin: .aurora, reduceTransparency: false, shaderAvailable: false))
    }

    @MainActor
    func testClassicControlsNeverAccessSwiftUIShaderLibrary() {
        let store = AppStore(settings: EphemeralSnapshotDefaults(), demoModeOverride: true, startBackgroundTasks: false)
        defer { store.shutdownForTermination() }
        let gate = LiveSurfaceGate()
        gate.setClassicSkinStatic(true)
        let surface = SurfaceInteractionState()
        surface.islandOverride = .scanning(progress: 0.45, examinedCount: 12, currentPath: "/tmp")

        @MainActor
        func renderHost(skin: CNVisualSkin) -> Int {
            let before = CNMetalShaderCatalog._swiftUIShaderLibraryAccessCount
            let root = VStack(spacing: 12) {
                Button("Primary") {}
                    .cnPrimaryAuroraButton(size: .regular)
                HoldToConfirmButton(title: "Hold", onConfirmed: {})
                ActivityIsland()
            }
            .environmentObject(store)
            .environment(\.cnVisualSkin, skin)
            .environment(gate)
            .environment(surface)
            .frame(width: 480, height: 260)

            let hosting = NSHostingView(rootView: root)
            hosting.frame = NSRect(x: 0, y: 0, width: 480, height: 260)
            hosting.layoutSubtreeIfNeeded()
            hosting.displayIfNeeded()
            if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
                hosting.cacheDisplay(in: hosting.bounds, to: rep)
            }
            return CNMetalShaderCatalog._swiftUIShaderLibraryAccessCount - before
        }

        XCTAssertEqual(renderHost(skin: .classic), 0, "Classic buttons and scanning island must never touch SwiftUI shader library")
        XCTAssertEqual(renderHost(skin: .cosmic), 0, "Cosmic buttons and scanning island must never touch SwiftUI shader library")
        // Verify Aurora triggers the shader lookup via the non-initializing helper contract without flipping
        // CNMetalShaderCatalog.hasInitializedMetalDevice before DualSkinArchitectureTests runs in the same process.
        var auroraProbes = 0
        XCTAssertTrue(
            CNLiquidGlassLensModifier.appliesRefraction(
                skin: .aurora,
                reduceTransparency: false,
                shaderAvailable: { auroraProbes += 1; return true }()
            )
        )
        XCTAssertEqual(auroraProbes, 1, "Control case: Aurora must evaluate shaderAvailable")
    }

    private static func relativeLuminance(of color: Color, scheme: ColorScheme) -> Double {
        let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)!
        var resolved = NSColor.black
        appearance.performAsCurrentDrawingAppearance {
            resolved = NSColor(color).usingColorSpace(.sRGB) ?? NSColor.black
        }
        func linear(_ c: CGFloat) -> Double {
            let v = Double(max(0, min(1, c)))
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(resolved.redComponent)
            + 0.7152 * linear(resolved.greenComponent)
            + 0.0722 * linear(resolved.blueComponent)
    }

    private static func contrastRatio(_ fg: Color, against bg: Color, scheme: ColorScheme) -> Double {
        let l1 = relativeLuminance(of: fg, scheme: scheme)
        let l2 = relativeLuminance(of: bg, scheme: scheme)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    @MainActor
    func testCosmicFloatingPanelsForceDarkAquaAndHighContrastUnderLightPreference() {
        let defaults = EphemeralSnapshotDefaults()
        let store = AppStore(settings: defaults, demoModeOverride: true, startBackgroundTasks: false)
        defer { store.shutdownForTermination() }
        store.appearancePreference = .light

        // Case 1: free user cosmic try-on under .light preference
        store.startCosmicPreview()
        XCTAssertEqual(store.effectiveVisualSkin, .cosmic)
        XCTAssertEqual(CNSurfaceTokens.resolvedNSAppearance(for: .light, skin: .cosmic)?.name, .darkAqua)
        XCTAssertEqual(CNSurfaceTokens.resolvedColorScheme(for: .light, skin: .cosmic), .dark)
        XCTAssertEqual(CNSurfaceTokens.resolvedEffectiveColorScheme(.light, skin: .cosmic), .dark)

        let widgetController = DesktopWidgetHUDController()
        let widgetPanels = widgetController.mountAllPanelsForBenchmark(store: store)
        XCTAssertEqual(widgetPanels.count, 3)
        for panel in widgetPanels {
            XCTAssertEqual(panel.appearance?.name, .darkAqua, "Cosmic widget panel must stay darkAqua under .light preference")
        }
        widgetController.unmountBenchmarkPanels()

        let capsuleController = ProFloatingHUDController(defaults: EphemeralSnapshotDefaults())
        let capsulePanel = capsuleController.mountPanelForBenchmark(store: store)
        XCTAssertEqual(capsulePanel?.appearance?.name, .darkAqua, "Cosmic capsule panel must stay darkAqua under .light preference")
        capsuleController.unmountBenchmarkPanel()

        // Case 2: unlocked Pro selecting .cosmic under .light preference
        store.exitCosmicPreview()
        XCTAssertEqual(CNSurfaceTokens.resolvedNSAppearance(for: .light, skin: .aurora)?.name, .aqua)
        XCTAssertEqual(CNSurfaceTokens.resolvedNSAppearance(for: .light, skin: .classic)?.name, .aqua)
        store.proLicenseOverview = ProLicenseOverview(
            tier: .foundingPro, seats: 3, maskedLicenseID: "CN1.•••••LIGHT", issuedAt: Date()
        )
        store.preferredVisualSkin = .cosmic
        let proWidgets = widgetController.mountAllPanelsForBenchmark(store: store)
        XCTAssertEqual(proWidgets.count, 3)
        for panel in proWidgets {
            XCTAssertEqual(panel.appearance?.name, .darkAqua)
        }
        widgetController.unmountBenchmarkPanels()

        let proCapsule = capsuleController.mountPanelForBenchmark(store: store)
        XCTAssertEqual(proCapsule?.appearance?.name, .darkAqua)
        capsuleController.unmountBenchmarkPanel()

        // WCAG contrast of cosmic primary & secondary ink on dark obsidian backing resolved under .light input.
        let effectiveScheme = CNSurfaceTokens.resolvedEffectiveColorScheme(.light, skin: .cosmic)
        let primaryContrast = Self.contrastRatio(
            CNSurfaceTokens.primaryInk(for: effectiveScheme),
            against: CNSurfaceTokens.cosmicObsidianGlass,
            scheme: effectiveScheme
        )
        let secondaryContrast = Self.contrastRatio(
            CNSurfaceTokens.secondaryInk(for: effectiveScheme),
            against: CNSurfaceTokens.cosmicObsidianGlass,
            scheme: effectiveScheme
        )
        XCTAssertGreaterThanOrEqual(primaryContrast, 7.0, "Cosmic primary ink contrast \(primaryContrast) must be >= 7.0")
        XCTAssertGreaterThanOrEqual(secondaryContrast, 7.0, "Cosmic secondary ink contrast \(secondaryContrast) must be >= 7.0")
    }

    func testDecodeSingleFrameReleasesReaderWhenDecompressionSessionFails() throws {
        let plateURL = try XCTUnwrap(CosmicPlateCatalog.resolveBundled1600pURL(sourceFallbackRoot: Self.repoRoot()))
        let baseline = CosmicAerialDiagnostics.snapshot.activeVideoDecoderCount
        let loop = CosmicPlateReaderLoop(url: plateURL)
        loop.decompressionSessionFactory = { _ in nil }
        let frame = loop.decodeSingleFrame(atLoopTime: 1.0)
        XCTAssertNil(frame)
        XCTAssertEqual(loop.activeSessionCount, 0, "Reader session must be ended when VTDecompressionSession creation fails")
        XCTAssertEqual(CosmicAerialDiagnostics.snapshot.activeVideoDecoderCount, baseline, "Global activeVideoDecoderCount must not leak")
    }

    func testAuroraLensShaderShipsInMetalSource() throws {
        let src = try String(contentsOf: Self.repoRoot().appendingPathComponent("Sources/CleanNest/Shaders/CNShaders.metal"), encoding: .utf8)
        XCTAssertTrue(src.contains("[[stitchable]] half4 liquidGlassLensAurora("))
        let tokens = try String(contentsOf: Self.repoRoot().appendingPathComponent("Sources/CleanNest/Surface/CNSurfaceTokens.swift"), encoding: .utf8)
        XCTAssertTrue(tokens.contains("name: \"liquidGlassLensAurora\""))
    }

    func testDemoWidgetFooterUsesRelativeTimeAndNeverHostClock() {
        XCTAssertTrue(DesktopWidgetHUDCardSurface.usesRelativeUpdateFooter(environment: ["CLEANNEST_DEMO": "1"]))
        XCTAssertTrue(DesktopWidgetHUDCardSurface.usesRelativeUpdateFooter(environment: ["CLEANNEST_SNAPSHOT": "/tmp/x.png"]))
        XCTAssertFalse(DesktopWidgetHUDCardSurface.usesRelativeUpdateFooter(environment: [:]))
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let relative = DesktopWidgetHUDCardSurface.updateFooterText(generatedAt: date, relative: true)
        XCTAssertFalse(relative.contains(DesktopWidgetHUDCardSurface.clockText(date)))
        let absolute = DesktopWidgetHUDCardSurface.updateFooterText(generatedAt: date, relative: false)
        XCTAssertTrue(absolute.contains(DesktopWidgetHUDCardSurface.clockText(date)))
    }
}
