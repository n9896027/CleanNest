import CryptoKit
import Foundation

/// Resolution / delivery tier for CleanNest Cosmic Sovereign video plates.
enum CosmicPlateTier: String, CaseIterable, Sendable, Identifiable {
    case bundled1600p
    case onDemand4K

    var id: String { rawValue }

    var displayTitleKey: String {
        switch self {
        case .bundled1600p: return "1600p 视网膜内置母片"
        case .onDemand4K: return "4K 超清扩展包"
        }
    }
}

/// Extensible plate slots supporting the active Gargantua stage (`gargantuaStage`) and a reserved overlay slot (`leviathanOverlayM2`).
enum CosmicPlateSlot: String, CaseIterable, Sendable, Identifiable {
    case gargantuaStage
    case leviathanOverlayM2

    var id: String { rawValue }

    var bundledFilename: String {
        switch self {
        case .gargantuaStage: return "cosmic_gargantua_1600p"
        case .leviathanOverlayM2: return "cosmic_leviathan_alpha_1600p"
        }
    }

    var onDemand4KFilename: String {
        switch self {
        case .gargantuaStage: return "cosmic_gargantua_4k.mp4"
        case .leviathanOverlayM2: return "cosmic_leviathan_alpha_4k.mp4"
        }
    }
}

struct CosmicPlateResolution: Equatable, Sendable {
    let slot: CosmicPlateSlot
    let activeTier: CosmicPlateTier
    let url: URL
    let fileSizeBytes: Int64
    let isVerified4K: Bool
}

struct CosmicPlateStatusSummary: Equatable, Sendable {
    let bundled1600pReady: Bool
    let bundled1600pSizeBytes: Int64
    let onDemand4KReady: Bool
    let activeTier: CosmicPlateTier

    var formattedBundledSize: String {
        guard bundled1600pReady, bundled1600pSizeBytes > 0 else { return "—" }
        let mb = Double(bundled1600pSizeBytes) / 1_000_000.0
        return String(format: "%.1f MB", mb)
    }
}

/// Purely offline, fail-closed plate resolver.
/// NEVER initiates background network requests; `.onDemand4K` activates only when a verified local
/// file matching `expectedSHA256` already exists in the configured cache directory.
enum CosmicPlateCatalog {
    static let loopPeriod: TimeInterval = 12.0
    static let bundledMaxBytes: Int64 = 35 * 1024 * 1024
    static let focalAnchorNormalized = CGPoint(x: 0.500, y: 0.475)
    static let nativePlateAspect: CGFloat = 2560.0 / 1600.0
    /// Below this viewport aspect the composite switches to width-first scaling (keeps the full disk span).
    static let widthFirstAspectThreshold: CGFloat = 1.5
    static let bundledSubdirectory = "CosmicPlates"
    private static let verificationQueue = DispatchQueue(label: "com.zone.cleannest.cosmic.plate-verify", qos: .utility)

    static func defaultOnDemandCacheDirectory() -> URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return appSupport
            .appendingPathComponent("CleanNest", isDirectory: true)
            .appendingPathComponent("CosmicPlates", isDirectory: true)
    }

    static func resolveBundled1600pURL(
        slot: CosmicPlateSlot = .gargantuaStage,
        bundle: Bundle = .main,
        sourceFallbackRoot: URL? = nil
    ) -> URL? {
        let fm = FileManager.default
        let fileName = slot.bundledFilename

        if let url = bundle.url(forResource: fileName, withExtension: "mp4", subdirectory: bundledSubdirectory),
           fm.fileExists(atPath: url.path) {
            return url
        }
        if let url = bundle.url(forResource: fileName, withExtension: "mp4"),
           fm.fileExists(atPath: url.path) {
            return url
        }
        if let execDir = bundle.executableURL?.deletingLastPathComponent() {
            let candidates: [URL] = [
                execDir.appendingPathComponent("../Resources/\(bundledSubdirectory)/\(fileName).mp4").standardizedFileURL,
                execDir.appendingPathComponent("\(bundledSubdirectory)/\(fileName).mp4").standardizedFileURL,
                execDir.appendingPathComponent("\(fileName).mp4").standardizedFileURL
            ]
            for candidate in candidates where fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        // Development / `swift test` source tree lookup.
        let rootURL = sourceFallbackRoot ?? URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let devCandidate = rootURL
            .appendingPathComponent("Resources/\(bundledSubdirectory)/\(fileName).mp4")
            .standardizedFileURL
        if fm.fileExists(atPath: devCandidate.path) {
            return devCandidate
        }
        return nil
    }

    /// Resolves `.onDemand4K` strictly from local disk with SHA-256 verification.
    /// Fails closed to `nil` when missing, empty, unreadable, or digest-mismatched.
    ///
    /// Hashes a potentially large file: production callers must use `resolveVerifiedOnDemand4KAsync`
    /// (background utility queue), never the main actor.
    ///
    /// TOCTOU note for the future 4K tier: once a signed manifest ships, verification must run on a
    /// read-only private temporary copy (or a single memory-mapped snapshot) and playback must open that
    /// same verified copy, so the file cannot be swapped between hash check and `AVAssetReader` open.
    static func resolveOnDemand4KURL(
        slot: CosmicPlateSlot = .gargantuaStage,
        cacheDirectory: URL?,
        expectedSHA256: String?
    ) -> URL? {
        guard let cacheDirectory,
              let expected = expectedSHA256?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              expected.count == 64 else {
            return nil
        }
        let candidate = cacheDirectory.appendingPathComponent(slot.onDemand4KFilename, isDirectory: false)
        guard FileManager.default.fileExists(atPath: candidate.path),
              let size = fileSize(of: candidate),
              size > 1_024 * 1024 else {
            return nil
        }
        guard let actual = sha256Hex(of: candidate), actual == expected else {
            return nil
        }
        return candidate
    }

    /// Off-main-actor 4K verification (fail-closed, zero network). `completion` runs on the utility queue.
    static func resolveVerifiedOnDemand4KAsync(
        slot: CosmicPlateSlot = .gargantuaStage,
        cacheDirectory: URL?,
        expectedSHA256: String?,
        completion: @escaping @Sendable (URL?) -> Void
    ) {
        guard let expected = expectedSHA256, !expected.isEmpty else {
            completion(nil)
            return
        }
        verificationQueue.async {
            completion(resolveOnDemand4KURL(slot: slot, cacheDirectory: cacheDirectory, expectedSHA256: expected))
        }
    }

    /// Resolves the best available verified plate, failing closed to `.bundled1600p`.
    static func resolveActivePlate(
        slot: CosmicPlateSlot = .gargantuaStage,
        preferredTier: CosmicPlateTier = .bundled1600p,
        cacheDirectory: URL? = nil,
        expected4KSHA256: String? = nil,
        bundle: Bundle = .main,
        sourceFallbackRoot: URL? = nil
    ) -> CosmicPlateResolution? {
        if preferredTier == .onDemand4K,
           let url4K = resolveOnDemand4KURL(
               slot: slot,
               cacheDirectory: cacheDirectory,
               expectedSHA256: expected4KSHA256
           ),
           let size = fileSize(of: url4K) {
            return CosmicPlateResolution(
                slot: slot,
                activeTier: .onDemand4K,
                url: url4K,
                fileSizeBytes: size,
                isVerified4K: true
            )
        }
        guard let bundledURL = resolveBundled1600pURL(
            slot: slot,
            bundle: bundle,
            sourceFallbackRoot: sourceFallbackRoot
        ),
              let size = fileSize(of: bundledURL),
              size > 0 else {
            return nil
        }
        return CosmicPlateResolution(
            slot: slot,
            activeTier: .bundled1600p,
            url: bundledURL,
            fileSizeBytes: size,
            isVerified4K: false
        )
    }

    static func statusSummary(
        slot: CosmicPlateSlot = .gargantuaStage,
        cacheDirectory: URL? = defaultOnDemandCacheDirectory(),
        expected4KSHA256: String? = nil,
        bundle: Bundle = .main,
        sourceFallbackRoot: URL? = nil
    ) -> CosmicPlateStatusSummary {
        let bundledURL = resolveBundled1600pURL(slot: slot, bundle: bundle, sourceFallbackRoot: sourceFallbackRoot)
        let bundledSize = bundledURL.flatMap { fileSize(of: $0) } ?? 0
        let url4K = resolveOnDemand4KURL(
            slot: slot,
            cacheDirectory: cacheDirectory,
            expectedSHA256: expected4KSHA256
        )
        let has4K = (url4K != nil)
        return CosmicPlateStatusSummary(
            bundled1600pReady: bundledURL != nil && bundledSize > 0,
            bundled1600pSizeBytes: bundledSize,
            onDemand4KReady: has4K,
            activeTier: has4K ? .onDemand4K : .bundled1600p
        )
    }

    static func wrapLoopTime(_ t: Double) -> Double {
        guard t.isFinite else { return 0.0 }
        var w = t.truncatingRemainder(dividingBy: loopPeriod)
        if w < 0 { w += loopPeriod }
        return w
    }

    /// Computes the focal plate UV window `(scaleX, scaleY, offsetX, offsetY)` (top-down normalized).
    ///
    /// - Wide / native windows (`aspect >= 1.5`): aspect-fill around the focal anchor, protecting the
    ///   OLED zenith band.
    /// - Narrow windows (`aspect < 1.5`, e.g. `960x720`): width-first proportional scaling so the black hole
    ///   keeps ~23–26% of the window width and the disk wings fade out naturally inside the frame; the plate
    ///   is overscanned vertically (zenith black above, mirrored-darkened dust below) instead of cropping
    ///   the disk wings.
    static func focalAspectFillTransform(
        viewportSize: CGSize,
        plateAspect: CGFloat = nativePlateAspect,
        focalAnchor: CGPoint = focalAnchorNormalized,
        parallaxMargin: CGFloat = 0.0
    ) -> (scale: SIMD2<Float>, offset: SIMD2<Float>) {
        let safeW = max(1.0, viewportSize.width)
        let safeH = max(1.0, viewportSize.height)
        let viewAspect = safeW / safeH
        let insetScale = max(0.90, 1.0 - parallaxMargin * 2.0)

        if viewAspect < widthFirstAspectThreshold {
            let sx = insetScale
            let sy = sx * plateAspect / viewAspect
            let ox = min(max(0.0, 1.0 - sx), max(0.0, focalAnchor.x - sx * focalAnchor.x))
            let oy = focalAnchor.y - sy * focalAnchor.y
            return (
                scale: SIMD2<Float>(Float(sx), Float(sy)),
                offset: SIMD2<Float>(Float(ox), Float(oy))
            )
        }

        let baseScaleX: CGFloat
        let baseScaleY: CGFloat
        if viewAspect < plateAspect {
            baseScaleX = viewAspect / plateAspect
            baseScaleY = 1.0
        } else {
            // Wider viewport crops top/bottom while protecting zenith sky band.
            baseScaleX = 1.0
            baseScaleY = plateAspect / viewAspect
        }
        let sx = baseScaleX * insetScale
        let sy = baseScaleY * insetScale

        // Keep the BH focal point at the same relative spot, clamped inside [0, 1-s].
        let desiredOx = focalAnchor.x - sx * focalAnchor.x
        let desiredOy = focalAnchor.y - sy * focalAnchor.y
        let maxOx = max(0.0, 1.0 - sx)
        let maxOy = max(0.0, 1.0 - sy)
        let ox = min(maxOx, max(0.0, desiredOx))
        let oy = min(maxOy, max(0.0, desiredOy))
        return (
            scale: SIMD2<Float>(Float(sx), Float(sy)),
            offset: SIMD2<Float>(Float(ox), Float(oy))
        )
    }

    static func fileSize(of url: URL) -> Int64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let num = attrs[.size] as? NSNumber else {
            return nil
        }
        return num.int64Value
    }

    static func sha256Hex(of url: URL) -> String? {
        guard let stream = InputStream(url: url) else { return nil }
        stream.open()
        defer { stream.close() }
        var hasher = SHA256()
        let bufferSize = 64 * 1024
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: bufferSize)
            if read < 0 { return nil }
            if read == 0 { break }
            hasher.update(data: buffer[..<read])
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
