import AppKit

// A deterministic 1x sRGB sample grid, with (0,0) at the top left, even on Retina displays.
struct Bitmap {
    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init(_ image: CGImage, size: CGSize) {
        width = Int(size.width)
        height = Int(size.height)
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                CGBitmapInfo.byteOrder32Big.rawValue)!
        context.draw(image, in: CGRect(origin: .zero, size: size))
        bytes = Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self), count: height * width * 4))
    }

    static func saturatedAccent(_ r: Int, _ g: Int, _ b: Int) -> Bool {
        // In [260,310], green is minimal. On the blue side H=240+60*(R-G)/delta,
        // on the red side H=360-60*(B-G)/delta. Avoid floating point at both endpoints.
        guard g <= r, g <= b else { return false }
        let peak = max(r, b)
        // V >= 0.16 excludes near-black charcoal.
        // S > 0.55 strictly rejects garish solid-purple panels/text while permitting
        // restrained Obsidian Night Aurora translucent optical accents (#818CF8 / #A78BFA, S <= 0.45).
        return peak * 100 >= 16 * 255 && (peak - g) * 20 > peak * 11 &&
            (r - g) * 3 >= (b - g) && (b - g) * 6 >= (r - g) * 5
    }

    func scan() -> (count: Int, first: String, peak: Int, mean: Double) {
        var hits = 0, peak = 0, total = 0
        var first = ""
        for i in 0..<(width * height) {
            let p = 4 * i
            let r = Int(bytes[p]), g = Int(bytes[p+1]), b = Int(bytes[p+2])
            precondition(bytes[p+3] == 255, "transparent snapshot")
            total += r + g + b
            if Self.saturatedAccent(r, g, b) {
                if hits == 0 { first = "\(i % width),\(i / width) rgb(\(r),\(g),\(b))" }
                peak = max(peak, r, b)
                hits += 1
            }
        }
        return (hits, first, peak, Double(total) / Double(765 * height * width))
    }

    // Draw at the same 2× scale as the real host. The charcoal surround is
    // below the V threshold. Only the central 4×4 samples should register.
    static func saturatedAccentControl() -> Bitmap {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8,
                                bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        func fill(_ rgb: [CGFloat], inset: CGFloat) {
            context.setFillColor(CGColor(colorSpace: space, components: rgb.map { $0 / 255 } + [1])!)
            context.fill(CGRect(x: 0, y: 0, width: 16, height: 16).insetBy(dx: inset, dy: inset))
        }
        fill([9, 9, 13], inset: 0)
        fill([148, 0, 211], inset: 4)
        return Bitmap(context.makeImage()!, size: CGSize(width: 8, height: 8))
    }

    func ink(_ frame: CGRect, dark: Bool) -> Int {
        guard CGRect(x: 0, y: 0, width: width, height: height).contains(frame) else { return 0 }
        var count = 0
        for y in Int(frame.minY)..<Int(frame.maxY) {
            for x in Int(frame.minX)..<Int(frame.maxX) {
                let i = ((height - y - 1) * width + x) * 4
                let rgb = Int(bytes[i]) + Int(bytes[i+1]) + Int(bytes[i+2])
                if dark ? rgb > 250 : rgb < 610 { count += 1 }
            }
        }
        return count
    }

    private static let linear: [Double] = (0...255).map {
        let x = Double($0) / 255
        return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
    }

    // AX uses bottom-left points. Estimate solid glyph colour and surrounding background
    // inside the actual title rectangle, excluding isolated extremes and antialiased edges.
    func contrast(_ frame: CGRect) -> Double {
        var values: [Double] = []
        let rect = frame.integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard !rect.isEmpty else { return 0 }
        for y in Int(rect.minY)..<Int(rect.maxY) {
            for x in Int(rect.minX)..<Int(rect.maxX) {
                let p = ((height - y - 1) * width + x) * 4
                let l = Self.linear
                values.append(0.2126 * l[Int(bytes[p])] + 0.7152 * l[Int(bytes[p+1])] + 0.0722 * l[Int(bytes[p+2])])
            }
        }
        values.sort()
        let trim = values.count / 100
        return (values[values.count - 1 - trim] + 0.05) / (values[trim] + 0.05)
    }
}
