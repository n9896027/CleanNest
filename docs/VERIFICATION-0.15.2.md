# CleanNest 0.15.2 (Build 77) Pre-Release Verification Dossier

- **Version / Build**: `0.15.2` (`77`) across all four distribution manifests (`Resources/Info.plist`, `Resources/CleanNestLoginItem-Info.plist`, `Resources/CleanNestScanner-Info.plist`, `Resources/CleanNestWidgets-Info.plist`) and `CleanNestVersion` (`Sources/CleanNestCore/Formatting.swift`)
- **License**: `GPL-3.0` (with Contributor License Agreement in `CLA.md`)
- **Release Scope**: **GUI Pre-AppKit CLI Fail-Fast Guard & Active Local AI Runtime Correlation** — pre-AppKit exact-allowlist `exit(64)` guard for `CleanNest.app/Contents/MacOS/CleanNest` sharing `CleanNestCLIParser.supportedVerbs` (#56), Doctor for Orca companion ecosystem documentation in Chinese/English READMEs (#57), and unified `ActiveLocalModelMatcher` + `LocalModelRuntimeDiscovery` correlation across GUI Space Advisor, `cleannest advisor` CLI, and `cleannest.space_advisor_report` / `cleannest.local_models` MCP tools (#58), plus 6-language README and core documentation reconciliation
- **Verification Date**: `2026-12-11`
- **Signing / Distribution Tier in This Dossier**: Local ad-hoc (`CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release`). Remote GitHub Actions CI, formal Developer ID Universal 2 signing, Apple notarization/stapling, and public distribution are **未执行** at this local pre-release seal.

---

## 1. Deterministic Pre-Release Local Gates

| Gate | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| Debug build | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build` | `static` | **PASS** (`exit 0`) |
| Full unit test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` | `unit-test` | **PASS** (`719` executed, `2` conditionally skipped, `0` failures) |
| 3-locale strict source audit | `swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` | `static` | **PASS** (`catalog_entries=4606`, `zh-Hans=4606`, `en=4606`, `zh-Hant=4606`, `source_static_missing=0`, `source_dynamic_requires_review=0`) |
| Cross-module self-test | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` | `unit-test` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| Local ad-hoc release bundle | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release` | `local-runtime` | **PASS** (`build/CleanNest.app` + `CleanNestScanner.xpc` + `CleanNestLoginItem.app` + `Helpers/cleannest` + `MacOS/CleanNestMCP` all pass `codesign --verify`; `CleanNestWidgets.appex` skipped without Developer ID provisioning profiles) |

---

## 2. Review Gate 1 — Core Release Invariants vs. XCTest Coverage

All security, isolation, and behavioral invariants introduced or reinforced in `v0.15.2` (alongside the full `v0.15.1` security suite) are directly proven in the `719`-test run (`0` failures):

| Invariant | Definition | Proving Test Suites & Representative Cases | Evidence Tier | Status |
| --- | --- | --- | --- | --- |
| **G1 Pre-AppKit Exact CLI Fail-Fast** | `GUILaunchArgumentGuard` runs before AppKit/SwiftUI initialization, shares `CleanNestCLIParser.supportedVerbs`, rejects known CLI verbs and CLI flags (`--help`, `-h`, `--version`, `-v`, `--json`) with `exit(64)` (`EX_USAGE`), prints redirection to `/Applications/CleanNest.app/Contents/Helpers/cleannest` on `stderr`, and keeps `stdout` empty | `GUILaunchArgumentGuardTests` (`testRejectsAllTenKnownCLIVerbsIndividually`, `testRejectsCLIVerbsWithSubargumentsAndLeadingSystemTokens`, `testRejectsAllFiveCommonCLIFlags`, `testRejectsCommonCLIFlagsEvenAfterSystemOrGUIFlags`, `testCleanNestBinaryFailsFastWithExit64ForCLIVerbsAndFlags`) | `static + unit-test` | **PASS** |
| **G2 Legitimate GUI Launch Preservation** | Empty arguments, `--menubar-only`, LaunchServices `-psn_*` tokens, and AppKit/Cocoa single-dash key-value arguments (`-AppleLanguages`, etc.) pass through without false rejection | `GUILaunchArgumentGuardTests` (`testAllowsEmptyAndExecutableOnlyArguments`, `testAllowsLegitimateGUILaunchAndCocoaSystemArguments`, `testAllowsOptionValuesThatCoincidentallyMatchCLIVerbs`, `testAllowsSimilarNonWhitelistTokensAndFilePaths`) | `static + unit-test` | **PASS** |
| **G3 Physical Read-Only Binary Isolation** | Read-only `Helpers/cleannest` CLI and `MacOS/CleanNestMCP` stdio binaries never link `CleanNestMutation`; only GUI (`MacOS/CleanNest`) and test targets depend on mutation code | `Package.swift` target dependency graph, `CleanNestCLITests` (`testParserSupportsAllReadOnlyCommandsAndRejectsDestructiveVerbs`), `MCPServerTests` (`testModernDiscoveryAndToolListExposeAll17ReadOnlyTools`, `testAll17ToolsReturnRedactedReadOnlyStructuredPayloads`); bundled binary `otool -L` + `nm -gU` / `strings` verification in §5.1 | `static + unit-test + local-runtime` | **PASS** |
| **G4 Active Local AI Runtime Exclusion** | Active local inference models (MLX Serve, oMLX, MLX-LM, Ollama, LM Studio, llama.cpp, OpenAI-compatible servers) in `.runningHealthy` / `.runningUnverified` state are excluded from dormant recommendations and reclaimable byte totals across GUI, CLI `advisor`, and MCP `space_advisor_report` / `local_models` | `SpaceSavingAdvisorTests` (`testActiveMLXServeExactPathExcludesRunningModelAndDeductsReclaimableBytes`, `testActiveLocalModelNormalizedIdentifiersAcrossMLXServeHuggingFaceOllamaLMStudioAndVLLM`, `testCLIAndMCPAdvisorJSONExcludeActiveLocalModelConsistently`, `testLiveCLIAndMCPAdvisorWireActiveRuntimeCorrelationEndToEnd`) | `static + unit-test` | **PASS** |
| **G5 Canonical Path, Ancestor, & Cross-Engine Guards** | Symlink canonicalization uses strict path component boundaries; collection roots and ancestor directories never match nested models; sibling quantizations and prefix-similar models are never falsely excluded; stopped/failed runtimes preserve reclaimable accounting; Ollama and file-backed model identifiers are source-isolated | `SpaceSavingAdvisorTests` (`testActiveLocalModelSymlinkResolutionMatchesCanonicalDirectory`, `testSimilarPrefixesSiblingQuantizationsAndCollectionRootsDoNotFalseExcludeDormantModels`, `testNoActiveModelsAndStoppedRuntimesFallbackPreservesReclaimableModels`, `testLocalModelStorageInspectorLocksOnlyExactActiveMLXServeModelAndNotPrefixSibling`, `testCrossRuntimeIdentifierSourceIsolationPreventsCrossEngineFalseLocks`, `testCollectionRootAncestorsNeverMatchNestedModels`); `LocalModelRuntimeDiscoveryTests` (`testProcessParserExtractsSingleModelPathsWithoutTreatingCollectionRootFlagsAsActive`, `testLocalModelRuntimeInstanceDecodesLegacyJSONWithoutModelPathsKey`) | `static + unit-test` | **PASS** |
| **G6 Version & Manifest Consistency** | All four distribution `Info.plist` files and `CleanNestVersion` match `0.15.2` / Build `77` | `MCPServerTests` (`testVersionMatchesDistributionPropertyLists`) | `static + unit-test` | **PASS** |

---

## 3. Review Gate 2 — Agent Skill (`skills/cleannest/`) vs. 17 MCP Tools, 9 CLI Subcommands & GUI Guard

| Audit Item | Expected Contract | Verified Against Source & Skill Files | Evidence Tier | Status |
| --- | --- | --- | --- | --- |
| MCP read-only tool count | `17` | `Sources/CleanNestCore/MCPServer.swift` exposes exactly 17 read-only tools (`cleannest.local_models` and `cleannest.space_advisor_report` now wire live `LocalModelRuntimeDiscovery` + `ActiveLocalModelMatcher`); matches `skills/cleannest/SKILL.md` and `docs/MCP.md` (live bundled `CleanNestMCP` `tools/list = 17` verified in §5.1) | `static + unit-test` | **PASS** |
| CLI functional subcommand count | `9` (`status`, `ports`, `orphans`, `doctor`, `containers`, `advisor`, `ade`, `scan`, `version`, plus `help`) | Verified in `Sources/CleanNestCore/CleanNestCLIEngine.swift` (`CleanNestCLIParser.supportedVerbs` shared with `GUILaunchArgumentGuard.cliVerbs`), `CleanNestCLITests.swift`, and `skills/cleannest/SKILL.md` | `static + unit-test` | **PASS** |
| GUI binary invocation guidance | Never invoke `Contents/MacOS/CleanNest` as a CLI; accurately states `0.15.2` pre-AppKit `exit(64)` fail-fast behavior on `stderr` with empty `stdout` and redirection to `Contents/Helpers/cleannest` | Reconciled across `skills/cleannest/SKILL.md` (§2), `skills/cleannest/rules/safety-and-usage.md` (§5), and `skills/cleannest/evals/evals.json` (eval `#8`) | `static` | **PASS** |
| `SKILL.md` frontmatter budget | `<= 1,024` bytes | Measured at **`506` bytes** (`<= 1,024` bytes) and enforced by `MCPServerTests.testRepositoryCleanNestSkillFrontmatterStaysWithinOneKilobyteBudget` | `static + unit-test` | **PASS** |

---

## 4. Review Gate 3 — Core Docs, 6-Language READMEs & Changelog Reconciliation Against Source

| Document | Reconciled Facts & Numbers | Evidence Tier | Status |
| --- | --- | --- | --- |
| `CHANGELOG.md` | Adds `[0.15.2] - 2026-12-11` (Build `77`) covering `#56` GUI pre-AppKit CLI fail-fast guard, `#57` Doctor for Orca companion section, `#58` active local AI runtime model exclusion, doc/README sync, and honest local verification scope (`719` tests, `4,606` keys) | `static` | **PASS** |
| `ROADMAP.md` | Archives `0.15.1` and `0.15.2` delivered milestones while retaining unimplemented follow-up items honestly under near-term focus | `static` | **PASS** |
| `docs/ARCHITECTURE.md` | Documents `GUILaunchArgumentGuard` pre-AppKit allowlist boundary, physical exclusion of `CleanNestMutation` from CLI/MCP, and `ActiveLocalModelMatcher` + `LocalModelRuntimeDiscovery` single-source correlation rules | `static` | **PASS** |
| `docs/THREAT_MODEL.md` | Adds attack surfaces and mitigations for accidental CLI invocation of the GUI binary and false-dormant / cross-engine local model matching boundaries | `static` | **PASS** |
| `docs/MCP.md` | Updates `cleannest.local_models` and `cleannest.space_advisor_report` descriptions to reflect live active local runtime correlation while preserving all 17 read-only tool contracts | `static` | **PASS** |
| `docs/LOCALIZATION-STATUS.md` | Updated to `0.15.2 (Build 77)` (`2026-12-11`) with **`4,606`** catalog keys (`zh-Hans = 4,606`, `en = 4,606`, `zh-Hant = 4,606`, `source_static_missing = 0`, `source_dynamic_requires_review = 0`) and **`719`** executed XCTests (`0` failures, `2` conditionally skipped) | `static + unit-test` | **PASS** |
| 6-language `README*.md` (`README.md`, `README.en.md`, `README.zh-TW.md`, `README.ja.md`, `README.es.md`, `README.ko.md`) | Synchronized to `v0.15.2` (Build `77`), `CleanNest-0.15.2-77.pkg` / `.zip`, `719` automated XCTests, `4,606` trilingual catalog keys, and `docs/VERIFICATION-0.15.2.md` links in the same release branch | `static` | **PASS** |

---

## 5. Review Gate 4 — Bundled `local-runtime` Artifact Probes & Explicitly Unexecuted Boundaries

### 5.1 Executed Bundled `local-runtime` Artifact Probes

| Verification Item | Scope & Observed Output | Evidence Tier | Result |
| --- | --- | --- | --- |
| Built bundle version & CLI version contract (`0.15.2` / `77`) | `build/CleanNest.app/Contents/Helpers/cleannest version --json` returned `{"build":"77","product":"CleanNest","read_only":true,"version":"0.15.2"}` (`exit 0`); `cleannest version` returned `CleanNest 0.15.2 (Build 77)` | `local-runtime` | **PASS** |
| Bundled GUI binary CLI fail-fast guard (`--version`) | `build/CleanNest.app/Contents/MacOS/CleanNest --version` exited immediately with code **`64`** (`EX_USAGE`), `stdout` length **`0` bytes**, and `stderr` printing `Error: CleanNest.app/Contents/MacOS/CleanNest is the GUI application binary and does not accept CLI argument '--version'.` redirecting to `/Applications/CleanNest.app/Contents/Helpers/cleannest` | `local-runtime` | **PASS** |
| Zero `CleanNestMutation` linkage in bundled CLI & MCP | `otool -L` on `build/CleanNest.app/Contents/Helpers/cleannest` and `build/CleanNest.app/Contents/MacOS/CleanNestMCP` lists only macOS system frameworks and Swift runtime libraries; `nm -gU` and `strings` searches for `CleanNestMutation` returned **`0` matches** in both `Helpers/cleannest` and `MacOS/CleanNestMCP` (positive control `MacOS/CleanNest` GUI binary: `468` `nm -gU` symbols, `1` string match) | `local-runtime` | **PASS** |
| Bundled `CleanNestMCP` stdio smoke | Single-batch JSON-RPC (`initialize` + `notifications/initialized` + `tools/list` + `tools/call cleannest.server_status`) against `build/CleanNest.app/Contents/MacOS/CleanNestMCP`: `exit 0`, `stderr` length `0` bytes, `3` ordered responses, `tools/list` count = `17`, `server_status.version = "0.15.2"`, `server_status.tool_count = 17` | `local-runtime` | **PASS** |

### 5.2 Explicitly Unexecuted / Deferred Items (No Claimed Coverage)

| Boundary Item | Status | Notes |
| --- | --- | --- |
| Remote GitHub Actions CI (`ci.yml`, `codeql.yml`, dependency review) | **未执行** | Not yet executed for the local `release/0.15.2` branch; will run once the seal PR is pushed and opened on GitHub |
| Formal Developer ID Universal 2 signing, Apple notarization, stapling, `CleanNestWidgets.appex` embedding & Gatekeeper install verification | **未执行** | Deferred until `release/0.15.2` is merged into `main` and authorized signing/notarization runs via `scripts/verify-release-candidate.sh` and `scripts/build-installer.sh` |
| Manual packaged `build/CleanNest.app` full-state GUI click walkthrough | **未执行** | Automated XCTests (`719`), `CleanNestSelfTest`, and bundled CLI/MCP/fail-fast probes do not substitute for full interactive GUI state-matrix clicking |
| Real-machine keyboard Tab focus ring & VoiceOver accessibility walkthrough | **未执行** | Accessibility metadata remains covered by static checks and unit tests, but live macOS keyboard/VoiceOver walkthrough was not executed during this automated seal |
| 48-hour uninterrupted real-machine soak & physical Intel Mac / clean macOS 14 installation | **未执行** | Tracked in `ROADMAP.md` as ongoing hardware/distribution verification boundaries |

---

## 6. Review Gate 5 — Recorded Release Decisions & Handoff Gates

| Decision / Gate | Final `v0.15.2` State | Reference |
| --- | --- | --- |
| GUI CLI guard exit contract & single verb source of truth | Rejects `CleanNestCLIParser.supportedVerbs` and CLI flags (`--help`, `-h`, `--version`, `-v`, `--json`) before AppKit init with `exit(64)`, `stderr` hint to `/Applications/CleanNest.app/Contents/Helpers/cleannest`, and empty `stdout`; preserves `--menubar-only`, `-psn_*`, and Cocoa single-dash options | `Sources/CleanNestCore/GUILaunchArgumentGuard.swift` & `Sources/CleanNest/CleanNestApp.swift` |
| Active local model protection scope | Excludes only active running runtimes (`.runningHealthy` / `.runningUnverified`) with canonical symlink path boundaries, collection-root/ancestor blocking, normalized exact identifier matching, and cross-engine isolation across GUI, CLI, and MCP | `Sources/CleanNestCore/ActiveLocalModelMatcher.swift` & `Sources/CleanNestCore/SpaceSavingAdvisor.swift` |
| Single-PR release & 6-language README consolidation | Version metadata, core docs, verification dossier, and all 6 `README*.md` files are sealed together on `release/0.15.2` to avoid a secondary post-release README sync PR | `release/0.15.2` atomic commits |
| Unimplemented `ROADMAP.md` follow-up items | Four remaining UI/CI polish items from earlier backlog were intentionally not altered in `v0.15.2` and remain explicitly tracked under near-term follow-ups in `ROADMAP.md` | `ROADMAP.md` |
