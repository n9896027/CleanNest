import Foundation
import XCTest

/// Static source-code gate guaranteeing zero un-gated continuous animations across `Sources/CleanNest`:
/// 1. Zero raw `.repeatForever` anywhere in SwiftUI views.
/// 2. Every `TimelineView(.animation...)` must explicitly carry a `paused:` parameter bound to gating state.
/// 3. `Sources/CleanNest/Shaders/CNShaders.metal` declares `[[stitchable]]` `healthField`.
final class ContinuousAnimationGateTests: XCTestCase {
    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // CleanNestCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
    }

    private func swiftSourceFiles(under directory: URL) throws -> [URL] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var files: [URL] = []
        for case let url as URL in enumerator {
            if url.pathExtension == "swift" {
                files.append(url)
            }
        }
        return files.sorted { $0.path < $1.path }
    }

    /// Strips `//` line comments and `/* ... */` block comments so comments don't cause false positives.
    private func stripComments(from source: String) -> String {
        var result = ""
        result.reserveCapacity(source.count)
        let chars = Array(source)
        var i = 0
        var inString = false
        while i < chars.count {
            if inString {
                let c = chars[i]
                result.append(c)
                if c == "\\" && i + 1 < chars.count {
                    i += 1
                    result.append(chars[i])
                } else if c == "\"" {
                    inString = false
                }
                i += 1
                continue
            }
            if chars[i] == "\"" {
                inString = true
                result.append(chars[i])
                i += 1
                continue
            }
            if chars[i] == "/" && i + 1 < chars.count && chars[i + 1] == "/" {
                while i < chars.count && chars[i] != "\n" {
                    i += 1
                }
                continue
            }
            if chars[i] == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
                i += 2
                while i + 1 < chars.count && !(chars[i] == "*" && chars[i + 1] == "/") {
                    if chars[i] == "\n" { result.append("\n") }
                    i += 1
                }
                i += 2
                continue
            }
            result.append(chars[i])
            i += 1
        }
        return result
    }

    func testZeroBareRepeatForeverInAppSources() throws {
        let appDir = repositoryRoot.appendingPathComponent("Sources/CleanNest")
        let files = try swiftSourceFiles(under: appDir)
        XCTAssertFalse(files.isEmpty, "Expected CleanNest Swift sources")

        var violations: [String] = []
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            let cleaned = stripComments(from: source)
            for (lineIndex, line) in cleaned.components(separatedBy: .newlines).enumerated() {
                if line.contains(".repeatForever") {
                    let rel = file.path.replacingOccurrences(of: repositoryRoot.path + "/", with: "")
                    violations.append("\(rel):\(lineIndex + 1): \(line.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
        XCTAssertTrue(
            violations.isEmpty,
            "Found ungated .repeatForever calls:\n" + violations.joined(separator: "\n")
        )
    }

    func testEveryAnimationTimelineViewDeclaresPausedGate() throws {
        let appDir = repositoryRoot.appendingPathComponent("Sources/CleanNest")
        let files = try swiftSourceFiles(under: appDir)
        var violations: [String] = []

        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            let cleaned = stripComments(from: source)
            var searchStart = cleaned.startIndex
            while let range = cleaned.range(of: "TimelineView", range: searchStart..<cleaned.endIndex) {
                // Inspect the invocation header window up to the opening closure `{`.
                let tail = cleaned[range.lowerBound...]
                let headerEnd = tail.firstIndex(of: "{") ?? tail.endIndex
                let header = String(tail[..<headerEnd])
                if header.contains(".animation") && !header.contains("paused:") {
                    let lineNum = cleaned[..<range.lowerBound].filter { $0 == "\n" }.count + 1
                    let rel = file.path.replacingOccurrences(of: repositoryRoot.path + "/", with: "")
                    violations.append("\(rel):\(lineNum): \(header.replacingOccurrences(of: "\n", with: " "))")
                }
                searchStart = range.upperBound
            }
        }

        XCTAssertTrue(
            violations.isEmpty,
            "Found TimelineView(.animation) missing explicit `paused:` LiveSurfaceGate parameter:\n"
                + violations.joined(separator: "\n")
        )
    }

    func testMetalShaderDeclaresStitchableHealthField() throws {
        let shaderURL = repositoryRoot.appendingPathComponent("Sources/CleanNest/Shaders/CNShaders.metal")
        XCTAssertTrue(FileManager.default.fileExists(atPath: shaderURL.path))
        let content = try String(contentsOf: shaderURL, encoding: .utf8)
        XCTAssertTrue(content.contains("[[stitchable]]"), "CNShaders.metal must export a SwiftUI [[stitchable]] function")
        XCTAssertTrue(content.contains("healthField"), "CNShaders.metal must define healthField")
        XCTAssertTrue(content.contains("healthFieldVertex"), "CNShaders.metal must export native MTKView vertex entry")
        XCTAssertTrue(content.contains("healthFieldFragment"), "CNShaders.metal must export native MTKView fragment entry")
    }

    func testEveryMTKViewDeclaresPausedAndSetNeedsDisplayGate() throws {
        let appDir = repositoryRoot.appendingPathComponent("Sources/CleanNest")
        let files = try swiftSourceFiles(under: appDir)
        var mtkFilesChecked = 0
        var violations: [String] = []

        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            let cleaned = stripComments(from: source)
            guard cleaned.contains("MTKView") else { continue }
            mtkFilesChecked += 1
            if !cleaned.contains("isPaused") || !cleaned.contains("enableSetNeedsDisplay") {
                let rel = file.path.replacingOccurrences(of: repositoryRoot.path + "/", with: "")
                violations.append("\(rel): MTKView must gate both `isPaused` and `enableSetNeedsDisplay` via LiveSurfaceGate")
            }
        }

        XCTAssertGreaterThan(mtkFilesChecked, 0, "Expected at least one native MTKView surface")
        XCTAssertTrue(violations.isEmpty, violations.joined(separator: "\n"))
    }
}
