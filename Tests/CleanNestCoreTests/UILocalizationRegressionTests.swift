import Foundation
import XCTest

final class UILocalizationRegressionTests: XCTestCase {
    private struct Catalog: Decodable {
        struct Entry: Decodable {
            struct Translation: Decodable {
                struct Unit: Decodable {
                    let state: String
                    let value: String
                }
                let stringUnit: Unit
            }
            let localizations: [String: Translation]
        }
        let sourceLanguage: String
        let strings: [String: Entry]
    }

    private func loadCatalog() throws -> Catalog {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Localizable.xcstrings")
        return try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
    }

    private func translations() throws -> [(key: String, values: [String: String])] {
        let catalog = try loadCatalog()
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

    func testExplicitTranslatedUnitsBeforeExporterFallback() throws {
        let catalog = try loadCatalog()
        for (key, entry) in catalog.strings {
            for lang in ["en", "zh-Hans", "zh-Hant"] {
                let unit = try XCTUnwrap(entry.localizations[lang]?.stringUnit, "\(lang) \(key)")
                XCTAssertEqual(unit.state, "translated", "\(lang) \(key)")
                XCTAssertFalse(unit.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(lang) \(key)")
            }
        }
    }

    func testHiddenMenuBarPickerTitlesHaveDistinctAccessibleNames() throws {
        let catalog = try loadCatalog()
        let keys = ["组合方式", "排版", "磁盘读数", "刷新频率", "温度单位", "网络口径", "选择网络接口"]
        for lang in ["en", "zh-Hans", "zh-Hant"] {
            let titles = try keys.map { key in
                try XCTUnwrap(catalog.strings[key]?.localizations[lang]?.stringUnit.value)
            }
            XCTAssertEqual(Set(titles).count, keys.count, lang)
        }
    }

    func testUpdateBannerPreservesTagAndBuildAndDistinguishesInstallReadiness() throws {
        let catalog = try loadCatalog()
        for lang in ["en", "zh-Hans", "zh-Hant"] {
            func localized(_ key: String) throws -> String {
                try XCTUnwrap(catalog.strings[key]?.localizations[lang]?.stringUnit.value, "\(lang) \(key)")
            }
            let version = String(format: try localized("%@（构建 %@）"), "v0.18.1", "82")
            let title = String(format: try localized("发现新版本 %@"), version)
            XCTAssertTrue(title.contains("v0.18.1") && title.contains("82"), title)
            XCTAssertFalse(title.contains("%@"), title)
            let copy = try ["查看版本说明和更新选项", "安装包已验证，可以安装", "查看更新"].map(localized)
            XCTAssertEqual(Set(copy).count, 3, lang)
            XCTAssertFalse((copy + [title]).contains { $0.contains("\n") }, lang)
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
