import Foundation
import XCTest

final class UILocalizationRegressionTests: XCTestCase {
    private struct Catalog: Decodable {
        struct Entry: Decodable {
            struct Translation: Decodable {
                struct Unit: Decodable { let value: String }
                let stringUnit: Unit
            }
            let localizations: [String: Translation]
        }
        let sourceLanguage: String
        let strings: [String: Entry]
    }

    private func translations() throws -> [(key: String, values: [String: String])] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Localizable.xcstrings")
        let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
        XCTAssertEqual(catalog.sourceLanguage, "zh-Hans")
        XCTAssertGreaterThan(catalog.strings.count, 6000)
        return try catalog.strings.map { key, entry in
            var values = entry.localizations.mapValues { $0.stringUnit.value }
            // Match Tools/LocalizationExporter.swift's fallback for the source language only.
            values["zh-Hans"] = values["zh-Hans"] ?? key
            for lang in ["en", "zh-Hans", "zh-Hant"] {
                let value = try XCTUnwrap(values[lang], "\(lang) \(key)")
                XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(lang) \(key)")
            }
            return (key, values)
        }
    }

    // Compare the entire ordered printf contract, including positions, width, precision,
    // length modifiers and literal %%. Bare percent signs in prose are not format inputs.
    private static let format = try! NSRegularExpression(
        pattern: #"%(%|(?:\d+\$)?[-+#0']*(?:\d+|\*)?(?:\.(?:\d+|\*))?(?:hh|ll|[hlqztjL])?[@diuoxXfFeEgGaAcCsSpnDUO])"#)

    private func signature(_ text: String) -> [String] {
        let string = text as NSString
        let range = NSRange(location: 0, length: string.length)
        let matches = Self.format.matches(in: text, range: range)
        var tokens = matches.map { string.substring(with: $0.range) }
        if !tokens.isEmpty {
            let tail = Self.format.stringByReplacingMatches(in: text, range: range, withTemplate: "")
            if tail.contains("%") { tokens.append("invalid %") }
        }
        return tokens
    }

    func testPrintfContractsAcrossAllThreeLanguages() throws {
        let entries = try translations()
        var formatted = 0
        for (key, values) in entries {
            let contract = signature(key)
            if !contract.isEmpty { formatted += 1 }
            XCTAssertFalse(contract.contains("invalid %"), key)
            for lang in ["en", "zh-Hans", "zh-Hant"] {
                XCTAssertEqual(signature(values[lang]!), contract, "\(lang) \(key)")
            }
        }
        XCTAssertGreaterThan(formatted, 1000)
        print("catalog keys \(entries.count), formatted \(formatted)")
    }

    func testFormatNegativeControls() {
        for bad in ["%d %@", "%@ %lld", "%@ %d %", "%@ %d %%", "%@ %d %n", "%@"] {
            XCTAssertNotEqual(signature("%@ %d"), signature(bad))
        }
        XCTAssertNotEqual(signature("%1$@ %2$@"), signature("%1$@ %1$@"))
        XCTAssertNotEqual(signature("%.2f%%"), signature("%.1f%%"))
        XCTAssertEqual(signature("100% Read-Only"), [])
    }

    func testLongestUICopyExpansion() throws {
        // Triple-quoted LLM prompts are not UI labels. They still participate in the format test.
        let ui = try translations().filter { !$0.key.hasPrefix("\"\"\"") }
        for (lang, maximum, expansion) in [("zh-Hans", 240, 1.15), ("zh-Hant", 245, 1.2), ("en", 410, 4.5)] {
            let ranked = ui.sorted { $0.values[lang]!.count > $1.values[lang]!.count }
            let longest = try XCTUnwrap(ranked.first)
            let length = longest.values[lang]!.count
            XCTAssertLessThanOrEqual(length, maximum, "\(lang) \(longest.key)")
            let longKeys = ranked.filter { $0.key.count >= 80 }
            XCTAssertGreaterThan(longKeys.count, 50)
            let ratios = longKeys.map { Double($0.values[lang]!.count) / Double($0.key.count) }
            for (entry, ratio) in zip(longKeys, ratios) {
                XCTAssertLessThanOrEqual(ratio, expansion, "\(lang) \(entry.key)")
                XCTAssertGreaterThan(ratio, 0.5, "\(lang) \(entry.key)")
            }
            print("\(lang) longest \(length) / \(longest.key.count), max ratio \(ratios.max()!), \(longest.key.prefix(32))")
        }
    }
}
