import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import CleanNestCore

final class ADEContextTaxTests: XCTestCase {
    private var sandboxRoot: URL!
    private var fakeHome: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        sandboxRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-ADEContextTax-\(UUID().uuidString)", isDirectory: true)
        fakeHome = sandboxRoot.appendingPathComponent("user", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeHome, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let sandboxRoot {
            restorePermissionsRecursively(at: sandboxRoot)
            try? FileManager.default.removeItem(at: sandboxRoot)
        }
        try super.tearDownWithError()
    }

    // MARK: - 1. Global Harnesses, Token Formula, Bots & Canary Zero-Leak

    func testPromptFilesTokenFormulaAndCanaryZeroLeak() async throws {
        let canary = "CANARY_PROMPT_BODY_DO_NOT_LEAK_7c1e"

        // Pure ASCII: 13 bytes -> ceil(13/4) = 4 tokens, 2 lines
        let asciiText = "hello\nworld!\n"
        try writeFixture(relativePath: ".claude/CLAUDE.md", content: asciiText)

        // Pure Chinese: 4 CJK chars = 12 UTF-8 bytes, 0 ASCII, 4 non-ASCII scalars -> 4 tokens, 1 line
        let chineseText = "你好世界"
        try writeFixture(relativePath: ".codex/AGENTS.md", content: chineseText)

        // Mixed ASCII + Chinese + canary:
        // "abc中文\n" + canary -> ASCII bytes = 3 + 1 + canary.utf8.count, non-ASCII scalars = 2
        let mixedText = "abc中文\n\(canary)"
        try writeFixture(relativePath: ".gemini/GEMINI.md", content: mixedText)

        // Pi global instruction
        try writeFixture(relativePath: ".pi/agent/AGENTS.md", content: "pi rules\n")

        // Orca bot SOUL.md + MEMORY.md (with canary)
        try writeFixture(relativePath: ".orca/bots/alpha-bot/SOUL.md", content: "Soul: \(canary)\n")
        try writeFixture(relativePath: ".orca/bots/alpha-bot/MEMORY.md", content: "- first entry\n- second entry\n")

        let beforeSnapshot = try snapshotDirectoryTree(at: sandboxRoot)

        let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
        let scanner = ADEContextTaxScanner(homeDirectory: fakeHome, now: { fixedDate })
        let report = await scanner.scan()

        let afterSnapshot = try snapshotDirectoryTree(at: sandboxRoot)
        XCTAssertEqual(beforeSnapshot, afterSnapshot, "Scanner must be 100% read-only")

        XCTAssertEqual(report.capturedAt, fixedDate)
        XCTAssertEqual(report.tokenMethod, "ascii_div4_plus_non_ascii_scalars")
        XCTAssertFalse(report.isPartial)
        XCTAssertEqual(report.unreadableCount, 0)
        XCTAssertEqual(report.promptFiles.count, 6)

        let byID = Dictionary(uniqueKeysWithValues: report.promptFiles.map { ($0.id, $0) })

        let claude = try XCTUnwrap(byID["claudeCode/globalInstructions"])
        XCTAssertEqual(claude.byteCount, 13)
        XCTAssertEqual(claude.lineCount, 2)
        XCTAssertEqual(claude.approximateTokens, 4)
        XCTAssertEqual(claude.evidence, .verified)
        XCTAssertTrue(claude.reasons.isEmpty)

        let codex = try XCTUnwrap(byID["codex/globalInstructions"])
        XCTAssertEqual(codex.byteCount, 12)
        XCTAssertEqual(codex.lineCount, 1)
        XCTAssertEqual(codex.approximateTokens, 4)
        XCTAssertEqual(codex.evidence, .verified)

        let gemini = try XCTUnwrap(byID["gemini/globalInstructions"])
        let expectedMixedAscii = 3 + 1 + canary.utf8.count
        let expectedMixedTokens = (expectedMixedAscii + 3) / 4 + 2
        XCTAssertEqual(gemini.byteCount, Int64(mixedText.utf8.count))
        XCTAssertEqual(gemini.lineCount, 2)
        XCTAssertEqual(gemini.approximateTokens, expectedMixedTokens)
        XCTAssertEqual(gemini.evidence, .verified)

        let pi = try XCTUnwrap(byID["pi/globalInstructions"])
        XCTAssertEqual(pi.byteCount, 9)
        XCTAssertEqual(pi.lineCount, 1)
        XCTAssertEqual(pi.approximateTokens, 3)

        let soul = try XCTUnwrap(byID["orcaBot/botSoul/alpha-bot"])
        XCTAssertEqual(soul.ownerName, "alpha-bot")
        XCTAssertNil(soul.memoryEntryCount)
        XCTAssertEqual(soul.evidence, .verified)

        let memory = try XCTUnwrap(byID["orcaBot/botMemory/alpha-bot"])
        XCTAssertEqual(memory.ownerName, "alpha-bot")
        XCTAssertEqual(memory.memoryEntryCount, 2)
        XCTAssertEqual(memory.evidence, .verified)
        XCTAssertTrue(memory.reasons.isEmpty)

        let encoded = try String(decoding: JSONEncoder().encode(report), as: UTF8.self)
        XCTAssertFalse(encoded.contains(canary), "Prompt body canary must never leak into report JSON")
    }

    // MARK: - 2. >1 MiB File Limit & MEMORY.md Budget Boundaries

    func testOversizedPromptFileAndMemoryBudgetBoundaries() async throws {
        // 1 MiB + 1 byte file
        let oversizedSize = Int(ADEContextTaxLimits.maximumPromptFileBytes) + 1
        let oversizedData = Data(repeating: UInt8(ascii: "a"), count: oversizedSize)
        try writeFixtureData(relativePath: ".claude/CLAUDE.md", data: oversizedData)

        // Exact byte budget boundary: 6144 bytes -> no alert
        let exactBytes = Data(repeating: UInt8(ascii: "x"), count: 6_144)
        try writeFixtureData(relativePath: ".orca/bots/bot-exact-bytes/MEMORY.md", data: exactBytes)

        // Over byte budget boundary: 6145 bytes -> .memoryOverByteBudget
        let overBytes = Data(repeating: UInt8(ascii: "x"), count: 6_145)
        try writeFixtureData(relativePath: ".orca/bots/bot-over-bytes/MEMORY.md", data: overBytes)

        // Exact entry budget boundary: 25 "- " entries -> no alert
        let exactEntries = (1...25).map { "- item \($0)" }.joined(separator: "\n") + "\n"
        try writeFixture(relativePath: ".orca/bots/bot-exact-entries/MEMORY.md", content: exactEntries)

        // Over entry budget boundary: 26 "- " entries (with UTF-8 BOM) -> .memoryOverEntryBudget
        let overEntries = "\u{FEFF}" + (1...26).map { "- item \($0)" }.joined(separator: "\n") + "\n"
        try writeFixture(relativePath: ".orca/bots/bot-over-entries/MEMORY.md", content: overEntries)

        let report = await ADEContextTaxScanner(homeDirectory: fakeHome).scan()
        let byID = Dictionary(uniqueKeysWithValues: report.promptFiles.map { ($0.id, $0) })

        let claude = try XCTUnwrap(byID["claudeCode/globalInstructions"])
        XCTAssertEqual(claude.byteCount, Int64(oversizedSize))
        XCTAssertNil(claude.lineCount)
        XCTAssertNil(claude.approximateTokens)
        XCTAssertEqual(claude.evidence, .uncertain)
        XCTAssertEqual(claude.reasons, [.exceedsReadLimit])

        let memExactBytes = try XCTUnwrap(byID["orcaBot/botMemory/bot-exact-bytes"])
        XCTAssertEqual(memExactBytes.byteCount, 6_144)
        XCTAssertEqual(memExactBytes.memoryEntryCount, 0)
        XCTAssertTrue(memExactBytes.reasons.isEmpty)

        let memOverBytes = try XCTUnwrap(byID["orcaBot/botMemory/bot-over-bytes"])
        XCTAssertEqual(memOverBytes.byteCount, 6_145)
        XCTAssertEqual(memOverBytes.reasons, [.memoryOverByteBudget])

        let memExactEntries = try XCTUnwrap(byID["orcaBot/botMemory/bot-exact-entries"])
        XCTAssertEqual(memExactEntries.memoryEntryCount, 25)
        XCTAssertTrue(memExactEntries.reasons.isEmpty)

        let memOverEntries = try XCTUnwrap(byID["orcaBot/botMemory/bot-over-entries"])
        XCTAssertEqual(memOverEntries.memoryEntryCount, 26)
        XCTAssertEqual(memOverEntries.reasons, [.memoryOverEntryBudget])

        // Oversized uncertain file must NOT be included in residentPromptBytes.
        let expectedResident = memExactBytes.byteCount + memOverBytes.byteCount
            + memExactEntries.byteCount + memOverEntries.byteCount
        XCTAssertEqual(report.residentPromptBytes, expectedResident)
    }

    // MARK: - 3. Privacy Denylist, Sibling Prefix Boundary, O_NOFOLLOW Leaf & Unread Payload

    func testPrivacyDenylistScopeBoundaryLeafSymlinkAndPayloadIsolation() async throws {
        let canary = "CANARY_PROMPT_BODY_DO_NOT_LEAK_7c1e"
        let claudeSkills = fakeHome.appendingPathComponent(".claude/skills", isDirectory: true)
        try FileManager.default.createDirectory(at: claudeSkills, withIntermediateDirectories: true)

        // Denied targets inside home
        let sshDir = fakeHome.appendingPathComponent(".ssh/skill-target", isDirectory: true)
        let envDir = fakeHome.appendingPathComponent(".env.local/skill-target", isDirectory: true)
        let vaultDir = fakeHome.appendingPathComponent("my-vault/skill-target", isDirectory: true)
        for dir in [sshDir, envDir, vaultDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data("---\nname: \(canary)\n---\n".utf8).write(to: dir.appendingPathComponent("SKILL.md"))
        }

        // Out-of-scope external directory
        let outsideDir = sandboxRoot.appendingPathComponent("external/example-skill", isDirectory: true)
        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)
        try Data("---\nname: \(canary)\n---\n".utf8).write(to: outsideDir.appendingPathComponent("SKILL.md"))

        // Sibling prefix trap: fakeHome is `.../user`; sibling is `.../user2/skill`
        let siblingTrapDir = sandboxRoot.appendingPathComponent("user2/skill", isDirectory: true)
        try FileManager.default.createDirectory(at: siblingTrapDir, withIntermediateDirectories: true)
        try Data("---\nname: \(canary)\n---\n".utf8).write(to: siblingTrapDir.appendingPathComponent("SKILL.md"))

        // Broken dangling link
        let danglingTarget = fakeHome.appendingPathComponent("does-not-exist/skill")

        try FileManager.default.createSymbolicLink(
            at: claudeSkills.appendingPathComponent("link-ssh"),
            withDestinationURL: sshDir
        )
        try FileManager.default.createSymbolicLink(
            at: claudeSkills.appendingPathComponent("link-env"),
            withDestinationURL: envDir
        )
        try FileManager.default.createSymbolicLink(
            at: claudeSkills.appendingPathComponent("link-vault"),
            withDestinationURL: vaultDir
        )
        try FileManager.default.createSymbolicLink(
            at: claudeSkills.appendingPathComponent("link-outside"),
            withDestinationURL: outsideDir
        )
        try FileManager.default.createSymbolicLink(
            at: claudeSkills.appendingPathComponent("link-sibling-prefix"),
            withDestinationURL: siblingTrapDir
        )
        try FileManager.default.createSymbolicLink(
            at: claudeSkills.appendingPathComponent("link-dangling"),
            withDestinationURL: danglingTarget
        )

        // Valid skill directory whose leaf SKILL.md is itself a symlink -> rejected with .notRegularFile
        let leafSymlinkSkillDir = claudeSkills.appendingPathComponent("leaf-symlink-skill", isDirectory: true)
        try FileManager.default.createDirectory(at: leafSymlinkSkillDir, withIntermediateDirectories: true)
        let innocentTarget = fakeHome.appendingPathComponent("other-doc.md")
        try Data("---\nname: \(canary)\n---\n".utf8).write(to: innocentTarget)
        try FileManager.default.createSymbolicLink(
            at: leafSymlinkSkillDir.appendingPathComponent("SKILL.md"),
            withDestinationURL: innocentTarget
        )

        // Valid skill with chmod 000 payload.secret inside directory: scanner must NEVER open payload.secret
        let cleanSkillDir = claudeSkills.appendingPathComponent("payload-isolated-skill", isDirectory: true)
        try FileManager.default.createDirectory(at: cleanSkillDir, withIntermediateDirectories: true)
        try Data("---\nname: Clean Skill\n---\nbody\n".utf8)
            .write(to: cleanSkillDir.appendingPathComponent("SKILL.md"))
        let payloadSecret = cleanSkillDir.appendingPathComponent("payload.secret")
        try Data("secret-payload-\(canary)".utf8).write(to: payloadSecret)
        XCTAssertEqual(Darwin.chmod(payloadSecret.path, 0o000), 0)

        let beforeSnapshot = try snapshotDirectoryTree(at: sandboxRoot)
        let report = await ADEContextTaxScanner(homeDirectory: fakeHome).scan()
        let afterSnapshot = try snapshotDirectoryTree(at: sandboxRoot)
        XCTAssertEqual(beforeSnapshot, afterSnapshot)

        let byID = Dictionary(uniqueKeysWithValues: report.skills.map { ($0.id, $0) })

        for deniedName in ["link-ssh", "link-env", "link-vault"] {
            let entry = try XCTUnwrap(byID["claude/\(deniedName)"])
            XCTAssertEqual(entry.installForm, .symlink)
            XCTAssertEqual(entry.syncState, .brokenOrOutOfScopeLink)
            XCTAssertEqual(entry.evidence, .uncertain)
            XCTAssertEqual(entry.reasons, [.deniedByPrivacyPolicy])
            XCTAssertNil(entry.frontmatterBytes)
            XCTAssertNil(entry.skillFileBytes)
            XCTAssertNil(entry.sha256Prefix)
        }

        for outName in ["link-outside", "link-sibling-prefix"] {
            let entry = try XCTUnwrap(byID["claude/\(outName)"])
            XCTAssertEqual(entry.installForm, .symlink)
            XCTAssertEqual(entry.syncState, .brokenOrOutOfScopeLink)
            XCTAssertEqual(entry.evidence, .uncertain)
            XCTAssertEqual(entry.reasons, [.linkOutOfScope])
            XCTAssertNil(entry.frontmatterBytes)
        }

        let dangling = try XCTUnwrap(byID["claude/link-dangling"])
        XCTAssertEqual(dangling.syncState, .brokenOrOutOfScopeLink)
        XCTAssertEqual(dangling.evidence, .uncertain)
        XCTAssertEqual(dangling.reasons, [.brokenLink])

        let leafLink = try XCTUnwrap(byID["claude/leaf-symlink-skill"])
        XCTAssertEqual(leafLink.evidence, .uncertain)
        XCTAssertEqual(leafLink.reasons, [.notRegularFile])
        XCTAssertNil(leafLink.frontmatterBytes)

        let cleanSkill = try XCTUnwrap(byID["claude/payload-isolated-skill"])
        XCTAssertEqual(cleanSkill.displayName, "Clean Skill")
        XCTAssertEqual(cleanSkill.evidence, .verified)
        XCTAssertTrue(cleanSkill.reasons.isEmpty)
        XCTAssertEqual(report.unreadableCount, 0)

        let encoded = try String(decoding: JSONEncoder().encode(report), as: UTF8.self)
        XCTAssertFalse(encoded.contains(canary))
    }

    // MARK: - 4. Six Frontmatter Cases

    func testAllSixFrontmatterCases() async throws {
        // 1) Standard frontmatter + body containing `---` divider
        let standardFM = "---\nname: \"Example Standard\"\ndescription: short\n---\n"
        let standardBody = "Intro\n---\nSecond section\n---\n"
        try writeFixture(
            relativePath: ".agents/skills/fm-standard/SKILL.md",
            content: standardFM + standardBody
        )

        // 2) No frontmatter
        try writeFixture(
            relativePath: ".agents/skills/fm-none/SKILL.md",
            content: "# Heading Only\n---\nbody\n"
        )

        // 3) Unterminated frontmatter (>16 KiB without closing delimiter)
        let unterminated = "---\nname: huge\ndesc: " + String(repeating: "a", count: 17_000) + "\n---\n"
        try writeFixture(
            relativePath: ".agents/skills/fm-unterminated/SKILL.md",
            content: unterminated
        )

        // 4) CRLF line endings + oversized > 1024 bytes frontmatter
        let crlfFM = "---\r\nname: 'CRLF Skill'\r\ndesc: " + String(repeating: "b", count: 1_020) + "\r\n---\r\n"
        try writeFixture(
            relativePath: ".agents/skills/fm-crlf/SKILL.md",
            content: crlfFM + "body\r\n"
        )

        // 5) UTF-8 BOM prefix + `...` closing delimiter
        let bomFM = "---\nname: BOM Skill\n...\n"
        try writeFixture(
            relativePath: ".agents/skills/fm-bom/SKILL.md",
            content: "\u{FEFF}" + bomFM + "body\n"
        )

        // 6) Body horizontal rule `---` after valid frontmatter does not inflate frontmatter size
        let hrFM = "---\nname: HR Skill\n---\n"
        let hrBody = "line1\n---\nline2\n---\n"
        try writeFixture(
            relativePath: ".agents/skills/fm-body-hr/SKILL.md",
            content: hrFM + hrBody
        )

        let report = await ADEContextTaxScanner(homeDirectory: fakeHome).scan()
        let byID = Dictionary(uniqueKeysWithValues: report.skills.map { ($0.id, $0) })

        let s1 = try XCTUnwrap(byID["agents/fm-standard"])
        XCTAssertEqual(s1.displayName, "Example Standard")
        XCTAssertEqual(s1.frontmatterBytes, standardFM.utf8.count)
        XCTAssertEqual(s1.evidence, .verified)
        XCTAssertTrue(s1.reasons.isEmpty)

        let s2 = try XCTUnwrap(byID["agents/fm-none"])
        XCTAssertEqual(s2.displayName, "fm-none")
        XCTAssertEqual(s2.frontmatterBytes, 0)
        XCTAssertEqual(s2.evidence, .verified)

        let s3 = try XCTUnwrap(byID["agents/fm-unterminated"])
        XCTAssertNil(s3.frontmatterBytes)
        XCTAssertEqual(s3.evidence, .uncertain)
        XCTAssertEqual(s3.reasons, [.unterminatedFrontmatter])

        let s4 = try XCTUnwrap(byID["agents/fm-crlf"])
        XCTAssertEqual(s4.displayName, "CRLF Skill")
        XCTAssertEqual(s4.frontmatterBytes, crlfFM.utf8.count)
        XCTAssertEqual(s4.evidence, .verified)
        XCTAssertEqual(s4.reasons, [.frontmatterOverBudget])

        let s5 = try XCTUnwrap(byID["agents/fm-bom"])
        XCTAssertEqual(s5.displayName, "BOM Skill")
        XCTAssertEqual(s5.frontmatterBytes, bomFM.utf8.count)
        XCTAssertEqual(s5.evidence, .verified)

        let s6 = try XCTUnwrap(byID["agents/fm-body-hr"])
        XCTAssertEqual(s6.displayName, "HR Skill")
        XCTAssertEqual(s6.frontmatterBytes, hrFM.utf8.count)
        XCTAssertEqual(s6.evidence, .verified)
    }

    // MARK: - 5. All Six ADESkillSyncState Truth Table Rows

    func testAllSixSkillSyncStates() async throws {
        let canonicalStore = fakeHome.appendingPathComponent("skill-sources", isDirectory: true)
        let mirasim = fakeHome.appendingPathComponent(".mirasim/skills", isDirectory: true)
        let agents = fakeHome.appendingPathComponent(".agents/skills", isDirectory: true)
        let claude = fakeHome.appendingPathComponent(".claude/skills", isDirectory: true)
        let codex = fakeHome.appendingPathComponent(".codex/skills", isDirectory: true)
        for dir in [canonicalStore, mirasim, agents, claude, codex] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        // 1) single: only in claude
        try writeFixture(relativePath: ".claude/skills/only-one/SKILL.md", content: "---\nname: Only One\n---\n")

        // 2) linkedInSync: agents + claude both symlink to same canonical directory
        let linkedSrc = canonicalStore.appendingPathComponent("linked-skill", isDirectory: true)
        try FileManager.default.createDirectory(at: linkedSrc, withIntermediateDirectories: true)
        try Data("---\nname: Linked\n---\nv1\n".utf8).write(to: linkedSrc.appendingPathComponent("SKILL.md"))
        try FileManager.default.createSymbolicLink(at: agents.appendingPathComponent("linked-skill"), withDestinationURL: linkedSrc)
        try FileManager.default.createSymbolicLink(at: claude.appendingPathComponent("linked-skill"), withDestinationURL: linkedSrc)

        // 3) driftedHardCopy + linkedInSync + duplicateHardCopyInSync in same group:
        //    agents -> symlink to src; claude -> identical hard copy; codex -> modified hard copy
        let mixedSrc = canonicalStore.appendingPathComponent("mixed-skill", isDirectory: true)
        try FileManager.default.createDirectory(at: mixedSrc, withIntermediateDirectories: true)
        let mixedCanonicalContent = "---\nname: Mixed\n---\ncanonical\n"
        try Data(mixedCanonicalContent.utf8).write(to: mixedSrc.appendingPathComponent("SKILL.md"))
        try FileManager.default.createSymbolicLink(at: agents.appendingPathComponent("mixed-skill"), withDestinationURL: mixedSrc)
        try writeFixture(relativePath: ".claude/skills/mixed-skill/SKILL.md", content: mixedCanonicalContent)
        try writeFixture(relativePath: ".codex/skills/mixed-skill/SKILL.md", content: "---\nname: Mixed\n---\ndrifted\n")

        // 4) duplicateHardCopyInSync (all hard copies with identical hash)
        let dupContent = "---\nname: Dup\n---\nsame\n"
        try writeFixture(relativePath: ".claude/skills/dup-hard/SKILL.md", content: dupContent)
        try writeFixture(relativePath: ".codex/skills/dup-hard/SKILL.md", content: dupContent)

        // 5) divergentCopies (all hard copies with differing hashes)
        try writeFixture(relativePath: ".claude/skills/div-hard/SKILL.md", content: "---\nname: Div\n---\ncopy A\n")
        try writeFixture(relativePath: ".codex/skills/div-hard/SKILL.md", content: "---\nname: Div\n---\ncopy B\n")

        // 6) brokenOrOutOfScopeLink
        try FileManager.default.createSymbolicLink(
            at: mirasim.appendingPathComponent("broken-skill"),
            withDestinationURL: fakeHome.appendingPathComponent("missing-target")
        )

        let report = await ADEContextTaxScanner(homeDirectory: fakeHome).scan()
        let byID = Dictionary(uniqueKeysWithValues: report.skills.map { ($0.id, $0) })

        XCTAssertEqual(byID["claude/only-one"]?.syncState, .single)
        XCTAssertEqual(byID["claude/only-one"]?.evidence, .verified)

        XCTAssertEqual(byID["agents/linked-skill"]?.syncState, .linkedInSync)
        XCTAssertEqual(byID["claude/linked-skill"]?.syncState, .linkedInSync)
        XCTAssertEqual(byID["agents/linked-skill"]?.evidence, .verified)

        XCTAssertEqual(byID["agents/mixed-skill"]?.syncState, .linkedInSync)
        XCTAssertEqual(byID["claude/mixed-skill"]?.syncState, .duplicateHardCopyInSync)
        XCTAssertEqual(byID["claude/mixed-skill"]?.evidence, .verified)
        XCTAssertEqual(byID["codex/mixed-skill"]?.syncState, .driftedHardCopy)
        XCTAssertEqual(byID["codex/mixed-skill"]?.evidence, .verified)
        XCTAssertNotEqual(byID["agents/mixed-skill"]?.sha256Prefix, byID["codex/mixed-skill"]?.sha256Prefix)

        XCTAssertEqual(byID["claude/dup-hard"]?.syncState, .duplicateHardCopyInSync)
        XCTAssertEqual(byID["codex/dup-hard"]?.syncState, .duplicateHardCopyInSync)
        XCTAssertEqual(byID["claude/dup-hard"]?.evidence, .verified)

        XCTAssertEqual(byID["claude/div-hard"]?.syncState, .divergentCopies)
        XCTAssertEqual(byID["codex/div-hard"]?.syncState, .divergentCopies)
        XCTAssertEqual(byID["claude/div-hard"]?.evidence, .uncertain)
        XCTAssertEqual(byID["codex/div-hard"]?.evidence, .uncertain)

        XCTAssertEqual(byID["mirasim/broken-skill"]?.syncState, .brokenOrOutOfScopeLink)
        XCTAssertEqual(byID["mirasim/broken-skill"]?.evidence, .uncertain)

        // Verify fixed 4-root summary order
        XCTAssertEqual(report.skillRoots.map(\.rootName), ["mirasim", "agents", "claude", "codex"])
        XCTAssertTrue(report.skillRoots.allSatisfy(\.exists))
    }

    // MARK: - 6. Canonical Real Source Dir + Symlink Sync, Separate Copies, Unreadable/Divergent Symlinks & 16-Hop Cap

    func testCanonicalRealSourceDirWithSymlinksAndDivergentEdgeCases() async throws {
        let mirasim = fakeHome.appendingPathComponent(".mirasim/skills", isDirectory: true)
        let agents = fakeHome.appendingPathComponent(".agents/skills", isDirectory: true)
        let claude = fakeHome.appendingPathComponent(".claude/skills", isDirectory: true)
        let codex = fakeHome.appendingPathComponent(".codex/skills", isDirectory: true)
        for dir in [mirasim, agents, claude, codex] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        // 1) Real source directory under `.agents/skills/origin-only` + symlink from `.claude/skills/origin-only`
        //    -> BOTH must be `.linkedInSync` (never `.duplicateHardCopyInSync`!).
        let originOnlyDir = agents.appendingPathComponent("origin-only", isDirectory: true)
        try FileManager.default.createDirectory(at: originOnlyDir, withIntermediateDirectories: true)
        try Data("---\nname: Origin Only\n---\nbody\n".utf8).write(to: originOnlyDir.appendingPathComponent("SKILL.md"))
        try FileManager.default.createSymbolicLink(
            at: claude.appendingPathComponent("origin-only"),
            withDestinationURL: originOnlyDir
        )

        // 2) Real source dir `.agents/skills/origin-mixed` + symlink `.claude/skills/origin-mixed`
        //    + identical separate hard copy `.codex/skills/origin-mixed`
        //    + drifted separate hard copy `.mirasim/skills/origin-mixed`
        let originMixedDir = agents.appendingPathComponent("origin-mixed", isDirectory: true)
        try FileManager.default.createDirectory(at: originMixedDir, withIntermediateDirectories: true)
        let originContent = "---\nname: Origin Mixed\n---\ncanonical\n"
        try Data(originContent.utf8).write(to: originMixedDir.appendingPathComponent("SKILL.md"))
        try FileManager.default.createSymbolicLink(
            at: claude.appendingPathComponent("origin-mixed"),
            withDestinationURL: originMixedDir
        )
        try writeFixture(relativePath: ".codex/skills/origin-mixed/SKILL.md", content: originContent)
        try writeFixture(relativePath: ".mirasim/skills/origin-mixed/SKILL.md", content: "---\nname: Origin Mixed\n---\ndrifted\n")

        // 3) Symlinks pointing to two different real targets -> `.divergentCopies` + `.uncertain`
        let targetA = fakeHome.appendingPathComponent("store-a/split-skill", isDirectory: true)
        let targetB = fakeHome.appendingPathComponent("store-b/split-skill", isDirectory: true)
        for dir in [targetA, targetB] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data("---\nname: Split\n---\nsame\n".utf8).write(to: dir.appendingPathComponent("SKILL.md"))
        }
        try FileManager.default.createSymbolicLink(at: agents.appendingPathComponent("split-skill"), withDestinationURL: targetA)
        try FileManager.default.createSymbolicLink(at: claude.appendingPathComponent("split-skill"), withDestinationURL: targetB)

        // 3b) Unreadable target SKILL.md via symlink alongside readable real dir -> must NOT be falsely marked `.linkedInSync`
        let unreadableTargetDir = fakeHome.appendingPathComponent("store-unreadable/locked-skill", isDirectory: true)
        try FileManager.default.createDirectory(at: unreadableTargetDir, withIntermediateDirectories: true)
        let unreadableTargetFile = unreadableTargetDir.appendingPathComponent("SKILL.md")
        try Data("---\nname: Locked\n---\nbody\n".utf8).write(to: unreadableTargetFile)
        XCTAssertEqual(Darwin.chmod(unreadableTargetFile.path, 0o000), 0)
        try FileManager.default.createSymbolicLink(
            at: agents.appendingPathComponent("locked-skill"),
            withDestinationURL: unreadableTargetDir
        )
        try writeFixture(relativePath: ".claude/skills/locked-skill/SKILL.md", content: "---\nname: Locked\n---\nbody\n")

        // 4) Symlink chain exceeding 16 hops (17 hops) -> fail-closed `.brokenOrOutOfScopeLink`
        let realTarget = fakeHome.appendingPathComponent("hops/real-skill", isDirectory: true)
        try FileManager.default.createDirectory(at: realTarget, withIntermediateDirectories: true)
        try Data("---\nname: Deep Hop\n---\nbody\n".utf8).write(to: realTarget.appendingPathComponent("SKILL.md"))
        var prevTarget = realTarget
        for hop in 1...16 {
            let link = fakeHome.appendingPathComponent("hops/hop-\(hop)")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: prevTarget)
            prevTarget = link
        }
        try FileManager.default.createSymbolicLink(
            at: claude.appendingPathComponent("hop17-skill"),
            withDestinationURL: prevTarget
        )

        let report = await ADEContextTaxScanner(homeDirectory: fakeHome).scan()
        let byID = Dictionary(uniqueKeysWithValues: report.skills.map { ($0.id, $0) })

        XCTAssertEqual(byID["agents/origin-only"]?.syncState, .linkedInSync)
        XCTAssertEqual(byID["claude/origin-only"]?.syncState, .linkedInSync)
        XCTAssertEqual(byID["agents/origin-only"]?.evidence, .verified)
        XCTAssertEqual(byID["claude/origin-only"]?.evidence, .verified)

        XCTAssertEqual(byID["agents/origin-mixed"]?.syncState, .linkedInSync)
        XCTAssertEqual(byID["claude/origin-mixed"]?.syncState, .linkedInSync)
        XCTAssertEqual(byID["codex/origin-mixed"]?.syncState, .duplicateHardCopyInSync)
        XCTAssertEqual(byID["mirasim/origin-mixed"]?.syncState, .driftedHardCopy)

        XCTAssertEqual(byID["agents/split-skill"]?.syncState, .divergentCopies)
        XCTAssertEqual(byID["claude/split-skill"]?.syncState, .divergentCopies)
        XCTAssertEqual(byID["agents/split-skill"]?.evidence, .uncertain)

        XCTAssertEqual(byID["agents/locked-skill"]?.syncState, .divergentCopies)
        XCTAssertEqual(byID["agents/locked-skill"]?.evidence, .uncertain)
        XCTAssertEqual(byID["agents/locked-skill"]?.reasons, [.unreadable])
        XCTAssertEqual(byID["claude/locked-skill"]?.syncState, .divergentCopies)
        XCTAssertEqual(byID["claude/locked-skill"]?.evidence, .uncertain)
        XCTAssertTrue(report.isPartial)
        XCTAssertGreaterThanOrEqual(report.unreadableCount, 1)

        XCTAssertEqual(byID["claude/hop17-skill"]?.syncState, .brokenOrOutOfScopeLink)
        XCTAssertEqual(byID["claude/hop17-skill"]?.evidence, .uncertain)
        XCTAssertEqual(byID["claude/hop17-skill"]?.reasons, [.brokenLink])
    }

    // MARK: - 7. FIFO Non-Blocking, EACCES Partial/Unreadable, Bots/Skills Quotas & Cancellation

    func testFIFONamedPipeDoesNotBlockAndEACCESUpdatesUnreadableAndPartial() async throws {
        // FIFO as global instruction file `.claude/CLAUDE.md` -> must not block, reported `.notRegularFile`.
        let claudeDir = fakeHome.appendingPathComponent(".claude", isDirectory: true)
        try FileManager.default.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        let fifoPath = claudeDir.appendingPathComponent("CLAUDE.md").path
        XCTAssertEqual(fifoPath.withCString { Darwin.mkfifo($0, 0o600) }, 0)

        let fifoReport = await ADEContextTaxScanner(homeDirectory: fakeHome).scan()
        let fifoEntry = try XCTUnwrap(fifoReport.promptFiles.first { $0.id == "claudeCode/globalInstructions" })
        XCTAssertEqual(fifoEntry.evidence, .uncertain)
        XCTAssertEqual(fifoEntry.reasons, [.notRegularFile])

        // chmod 000 prompt file -> unreadableCount >= 1 and isPartial == true.
        try writeFixture(relativePath: ".codex/AGENTS.md", content: "secret rules\n")
        let lockedFile = fakeHome.appendingPathComponent(".codex/AGENTS.md")
        XCTAssertEqual(Darwin.chmod(lockedFile.path, 0o000), 0)

        // chmod 000 directory `.orca/bots` and `.claude/skills` -> unreadableCount incremented and isPartial == true.
        let lockedBots = fakeHome.appendingPathComponent(".orca/bots", isDirectory: true)
        let lockedSkills = fakeHome.appendingPathComponent(".claude/skills", isDirectory: true)
        try FileManager.default.createDirectory(at: lockedBots, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: lockedSkills, withIntermediateDirectories: true)
        XCTAssertEqual(Darwin.chmod(lockedBots.path, 0o000), 0)
        XCTAssertEqual(Darwin.chmod(lockedSkills.path, 0o000), 0)

        let eaccesReport = await ADEContextTaxScanner(homeDirectory: fakeHome).scan()
        XCTAssertTrue(eaccesReport.isPartial)
        XCTAssertGreaterThanOrEqual(eaccesReport.unreadableCount, 3)
        let codexEntry = try XCTUnwrap(eaccesReport.promptFiles.first { $0.id == "codex/globalInstructions" })
        XCTAssertEqual(codexEntry.reasons, [.unreadable])
        XCTAssertEqual(codexEntry.evidence, .uncertain)
    }

    func testBotsAndSkillsQuotaTruncationAndTaskCancellation() async throws {
        // 1) >64 bots -> capped at 64, isPartial == true
        for i in 1...66 {
            let botName = String(format: "bot-%03d", i)
            try writeFixture(relativePath: ".orca/bots/\(botName)/SOUL.md", content: "soul \(i)\n")
        }

        // 2) >512 skills in one root -> capped at 512, isPartial == true
        let agentsSkills = fakeHome.appendingPathComponent(".agents/skills", isDirectory: true)
        try FileManager.default.createDirectory(at: agentsSkills, withIntermediateDirectories: true)
        let skillBytes = Data("---\nname: S\n---\n".utf8)
        for i in 1...514 {
            let dir = agentsSkills.appendingPathComponent(String(format: "skill-%04d", i), isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try skillBytes.write(to: dir.appendingPathComponent("SKILL.md"))
        }

        let report = await ADEContextTaxScanner(homeDirectory: fakeHome).scan()
        XCTAssertTrue(report.isPartial)
        let botSouls = report.promptFiles.filter { $0.role == .botSoul }
        XCTAssertEqual(botSouls.count, ADEContextTaxLimits.maximumBots)
        XCTAssertEqual(report.skills.count, ADEContextTaxLimits.maximumSkillsPerRoot)

        // 3) Task cancellation aborts promptly with isPartial == true
        let homeURL = try XCTUnwrap(fakeHome)
        let cancelledTask = Task { () -> ADEContextTaxReport in
            withUnsafeCurrentTask { $0?.cancel() }
            return await ADEContextTaxScanner(homeDirectory: homeURL).scan()
        }
        let cancelledReport = await cancelledTask.value
        XCTAssertTrue(cancelledReport.isPartial)
        XCTAssertTrue(cancelledReport.promptFiles.isEmpty)
        XCTAssertTrue(cancelledReport.skills.isEmpty)
    }

    // MARK: - Helpers

    private func writeFixture(relativePath: String, content: String) throws {
        try writeFixtureData(relativePath: relativePath, data: Data(content.utf8))
    }

    private func writeFixtureData(relativePath: String, data: Data) throws {
        let fileURL = fakeHome.appendingPathComponent(relativePath, isDirectory: false)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: fileURL)
    }

    private struct TreeEntrySnapshot: Equatable {
        let relativePath: String
        let fileType: mode_t
        let permissions: mode_t
        let size: Int64
        let sha256: String?
    }

    private func snapshotDirectoryTree(at root: URL) throws -> [TreeEntrySnapshot] {
        var snapshots: [TreeEntrySnapshot] = []
        let basePath = root.standardizedFileURL.path

        func walk(_ dirPath: String) throws {
            guard let dir = dirPath.withCString({ Darwin.opendir($0) }) else { return }
            defer { Darwin.closedir(dir) }

            var names: [String] = []
            while let ptr = Darwin.readdir(dir) {
                let len = Int(ptr.pointee.d_namlen)
                let name = withUnsafeBytes(of: ptr.pointee.d_name) { buf in
                    String(decoding: buf.prefix(min(max(0, len), buf.count)), as: UTF8.self)
                }
                if name == "." || name == ".." { continue }
                names.append(name)
            }
            names.sort()

            for name in names {
                let fullPath = "\(dirPath)/\(name)"
                let relPath = String(fullPath.dropFirst(basePath.count))
                var st = stat()
                guard fullPath.withCString({ Darwin.lstat($0, &st) }) == 0 else { continue }
                let type = st.st_mode & S_IFMT
                let perms = st.st_mode & 0o7777
                var hash: String?
                if type == S_IFREG && (perms & 0o400) != 0 {
                    if let data = try? Data(contentsOf: URL(fileURLWithPath: fullPath)) {
                        hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                    }
                }
                snapshots.append(
                    TreeEntrySnapshot(
                        relativePath: relPath,
                        fileType: type,
                        permissions: perms,
                        size: Int64(st.st_size),
                        sha256: hash
                    )
                )
                if type == S_IFDIR {
                    try walk(fullPath)
                }
            }
        }

        try walk(basePath)
        return snapshots
    }

    private func restorePermissionsRecursively(at root: URL) {
        var st = stat()
        if root.path.withCString({ Darwin.lstat($0, &st) }) == 0,
           (st.st_mode & S_IFMT) == S_IFDIR {
            _ = Darwin.chmod(root.path, 0o755)
        }
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: nil
        ) else {
            return
        }
        for child in children {
            var childStat = stat()
            if child.path.withCString({ Darwin.lstat($0, &childStat) }) == 0 {
                let type = childStat.st_mode & S_IFMT
                if type == S_IFDIR {
                    restorePermissionsRecursively(at: child)
                } else if type != S_IFLNK {
                    _ = Darwin.chmod(child.path, 0o644)
                }
            }
        }
    }
}
