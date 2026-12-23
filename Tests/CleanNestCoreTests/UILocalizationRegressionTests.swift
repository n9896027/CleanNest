import CleanNestCore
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
    private static let conversionPrefix = #"%(?:[1-9][0-9]*\$)?[-+ #0']*"#
    private static let field = #"(?:[0-9]+|\*(?:[1-9][0-9]*\$)?)"#
    private static let conversionType = #"(?:hh|ll|[hlqztjL])?[@diuoxXfFeEgGaAcCsSpnDUO]"#
    private static let format = try! NSRegularExpression(
        pattern: #"%%|\#(conversionPrefix)(?:\#(field)(?:\.\#(field)?)?|\.\#(field))"# + conversionType
            + #"|(?<=[0-9A-Za-z])%(?=\s|[;,.](?:\s|$))"#
            + #"|\#(conversionPrefix)\.?"# + conversionType)

    private func signature(_ text: String) -> [String] {
        let string = text as NSString
        let range = NSRange(location: 0, length: string.length)
        let matches = Self.format.matches(in: text, range: range)
        var tokens = matches.map { string.substring(with: $0.range) }.filter { $0 != "%" }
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

    func testSpaceFlagAfterAlphanumericPreservesWidthPrecisionAndType() {
        let contract = signature("宽度X% 5.2f")
        XCTAssertEqual(contract, ["% 5.2f"])
        XCTAssertEqual(signature("WidthX% 5.2f"), contract)
        XCTAssertNotEqual(signature("WidthX% 5.1f"), contract)
        XCTAssertNotEqual(signature("WidthX% 5d"), contract)
        XCTAssertEqual(signature("Width9% .2f"), ["% .2f"])
        XCTAssertEqual(signature("Width9% 5d"), ["% 5d"])
        XCTAssertEqual(signature("100% read-only"), [])
        XCTAssertEqual(signature("100% done, WidthX% 5.2f %%"), ["% 5.2f", "%%"])
    }

    func testDynamicWidthAndPrecisionPreserveArgumentPositionsAndType() {
        for specifier in ["%*f", "%.*f", "% *f", "% .*f", "% *.*f", "%*1$.*2$f",
                          "% *1$.*2$f", "%3$ *1$.*2$f", "% *1$.2f", "% 5.*2$f"] {
            XCTAssertEqual(signature("宽度X" + specifier), [specifier])
            XCTAssertEqual(signature("Width9" + specifier), [specifier])
        }
        let contract = signature("宽度X% *.*f")
        XCTAssertEqual(signature("WidthX% *.*f"), contract)
        XCTAssertNotEqual(signature("WidthX"), contract)
        XCTAssertNotEqual(signature("WidthX% *.*d"), contract)
        XCTAssertNotEqual(signature("X% *1$.*2$f"), signature("X% *2$.*1$f"))
        XCTAssertEqual(signature("100% read-only"), [])
        XCTAssertEqual(signature("100% done, X% *.*f %%"), ["% *.*f", "%%"])
    }

    func testStrictSourceAuditPreservesDynamicWidthAndPrecision() async throws {
        try await checkAudit("宽度X% *.*f", "WidthX% *.*f", exitCode: 0)
        try await checkAudit("宽度X% *.*f", "WidthX", exitCode: 1)
        try await checkAudit("宽度X% *.*f", "WidthX% *.*d", exitCode: 1)
        try await checkAudit("宽度X% *1$.*2$f", "WidthX% *2$.*1$f", exitCode: 1)
    }

    func testStrictSourceAuditDistinguishesSpaceFlagFromProse() async throws {
        try await checkAudit("宽度X% 5.2f", "WidthX% 5.2f", exitCode: 0)
        try await checkAudit("宽度X% 5.2f", "WidthX% 5.1f", exitCode: 1)
        try await checkAudit("宽度X% 5.2f", "WidthX% 5d", exitCode: 1)
        try await checkAudit("进度100% 只读", "100% read-only", exitCode: 0)
    }

    private func checkAudit(_ key: String, _ english: String, exitCode: Int32) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let catalog = root.appendingPathComponent("fixture.xcstrings")
        let source = root.appendingPathComponent("fixture.swift")
        let tool = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Tools/LocalizationAudit.swift")
        let translations = ["zh-Hans": key, "zh-Hant": key, "en": english]
        let units = translations.mapValues { ["stringUnit": ["state": "translated", "value": $0]] }
        let input: [String: Any] = ["sourceLanguage": "zh-Hans", "strings": [key: ["localizations": units]]]
        try JSONSerialization.data(withJSONObject: input).write(to: catalog)
        try "let t = \"\(key)\"".write(to: source, atomically: true, encoding: .utf8)
        let result = try await CommandRunner().run(
            executable: URL(fileURLWithPath: "/usr/bin/swift"),
            arguments: [tool.path, catalog.path, source.path, "--strict-source"], timeout: 60)
        let detail = "\(english): " + result.standardOutput + result.standardError
        XCTAssertEqual(result.exitCode, exitCode, detail)
        if exitCode == 0 {
            XCTAssertTrue(result.standardOutput.contains("source_files_scanned=1"), detail)
        } else {
            XCTAssertTrue(result.standardError.contains("format specifiers differ in en localization for key: \(key)"), detail)
        }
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
