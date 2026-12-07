# CleanNest 0.15.1 (Build 76) Pre-Release Verification Dossier

- **Version / Build**: `0.15.1` (`76`) across all distribution manifests (`Resources/Info.plist`, `Resources/CleanNestLoginItem-Info.plist`, `Resources/CleanNestScanner-Info.plist`, `Resources/CleanNestWidgets-Info.plist`) and `CleanNestVersion` (`Sources/CleanNestCore/Formatting.swift`)
- **License**: `GPL-3.0` (with Contributor License Agreement in `CLA.md`)
- **Release Scope**: **ADE Efficiency & Context Governance** — privacy denylist & byte-level launchd plist allowlist reader (Wave 1), LaunchAgent 4-category read-only deep audit (Wave 2A), ADE context tax / Orca automation precheck template / local CI workflow audit (Wave 2B), 17 read-only MCP tools & `cleannest ade` CLI with skill & doc alignment (Wave 2C), project build artifact hot/dormant tiering & preflight git guards (Wave 3A), 3-locale embedded UI across existing workspaces (Wave 3B), and fail-closed docs-only Ubuntu CI fast lane (Wave 4A)
- **Verification Date**: `2026-12-08`
- **Signing / Distribution Tier in This Dossier**: Local ad-hoc (`CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release`). Formal Developer ID Universal 2 signing, Apple notarization/stapling, and public distribution are **未执行** at this pre-release gate.

---

## 1. Deterministic Pre-Release Local Gates (5 + 1)

| Gate | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| Debug build | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build` | `local-runtime` | **PASS** (`exit 0`) |
| Strict concurrency check | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build -Xswiftc -strict-concurrency=complete` | `static` | **PASS** (`exit 0`, zero new concurrency warnings in 0.15.1 targets) |
| Full unit test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` | `local-runtime` | **PASS** (`698` executed, `2` conditionally skipped, `0` failures) |
| 3-locale strict source audit | `swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` | `static` | **PASS** (`catalog_entries=4606`, `zh-Hans=4606`, `en=4606`, `zh-Hant=4606`, `source_static_missing=0`, `source_dynamic_requires_review=0`) |
| Cross-module self-test | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` | `local-runtime` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| Local ad-hoc release bundle | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release` | `local-runtime` | **PASS** (`build/CleanNest.app` + `CleanNestScanner.xpc` + `CleanNestLoginItem.app` + `Helpers/cleannest` + `CleanNestMCP` all pass `codesign --verify`; `CleanNestWidgets.appex` skipped without Developer ID provisioning profiles) |

---

## 2. Review Gate 1 — Six Security Invariants (`I1–I6`) vs. XCTest Coverage

All six invariants from the v0.15.1 design contract are directly proven by passing test suites in the `698`-test run (`0` failures):

| Invariant | Definition | Proving Test Suites & Representative Cases | Evidence Tier | Status |
| --- | --- | --- | --- | --- |
| **I1 Read-Only Core** | New scanners perform only `lstat`, bounded reads, direct directory listing, and fixed-path read-only subprocesses; zero disk writes or cache creation | `LaunchAgentDeepAuditTests` (`testRule3RootResidueFilesSymlinkSafetyAndDirectoryChecksumsUnchanged`, `testReleaseGuardGate4SubprocessBoundsAndBoundedReadCapAndCancellation`); `AutomationPrecheckAdvisorTests` (`testFingerprintGateTemplateSanitizesStateKeyAndPerformsZeroDiskWrites`); `MCPServerTests` (`testModernDiscoveryAndToolListExposeAll17ReadOnlyTools`) | `local-runtime` | **PASS** |
| **I2 Zero Credential Residency** | 512 KiB bounded plist buffer cleared via `memset_s`; non-allowlisted keys including `EnvironmentVariables` structurally skipped without decoding; prompt/workflow/automation secrets never enter DTO/JSON/output | `LaunchdPlistAllowlistReaderTests` (`testXMLAndBinaryPlistsNeverMaterializeEnvironmentVariablesOrSkippedArguments`, `testMacDevDoctorEntryAndReportJSONNeverContainEnvironmentVariablesCanary`); `ADEContextTaxTests` (`testPromptFilesTokenFormulaAndCanaryZeroLeak`); `AutomationPrecheckAdvisorTests` (`testFixedOrcaPathAndThreeJSONEnvelopesWithCanaryZeroLeak`, `testEnabledNilHourlyByHourPrecheckWithoutCommandAndInPlaceRedaction`); `CIWorkflowAuditTests` (`testEnvAndRunByteLevelSkippingPreventsLeakAndFalseAnchorsAndHonorsCancellation`) | `local-runtime` | **PASS** |
| **I3 Hardcoded Pre-Open Path Denylist** | `PrivacyPathDenylist` runs before open on canonical symlink-resolved paths (up to 32 hops, fail-closed), blocking `.env*`, `.secrets`, `.ssh`, `.gnupg`, `.aws`, and case-insensitive `vault` components | `PrivacyPathDenylistTests` (`testDeniesDotEnvFamilyAndCaseVariants`, `testDeniesSecretDirectoriesAndCaseVariants`, `testDeniesVaultComponentsCaseInsensitively`, `testDeniesSymlinksResolvingIntoDeniedPaths`, `testFailsClosedOnSymlinkCycle`, `testDeniesMissingSSHLeafUnreadableSecretsDirectoryAndSymlinkHopLimit32`); `ADEContextTaxTests` (`testPrivacyDenylistScopeBoundaryLeafSymlinkAndPayloadIsolation`); `LaunchAgentDeepAuditTests` (`testP2_1Rule2AndRule4PrivacyPathDenylistEnforcement`); `CIWorkflowAuditTests` (`testSymlinkWorkflowAndDeniedSubdirectoryAreNotRead`) | `local-runtime` | **PASS** |
| **I4 Trash-First & No Expanded Cleanup Eligibility** | Deep audit findings carry no cleanup eligibility; `canSafelyMoveToTrash` and `healthScore` invariants remain unchanged; dormant caches keep `isRecommended == false` | `LaunchAgentDeepAuditTests` (`testReleaseGuardGate2HealthScoreAndRecommendationsUnchangedWithDeepAuditFindings`); `LaunchAgentTrashSafetyTests` (all existing cases pass unchanged); `SpaceSavingAdvisorTests` (`testDormantProjectArtifactsAddOnceToReviewableAndNeverSafeImmediate`, `testProtectedHotArtifactsSurfaceReadOnlySummaryWithoutInflatingActionableTotals`, `testHotIntermediateProjectArtifactExcludedFromSafeImmediateAndReviewableBytes`); `CleanupPresentationTests` (`testHotAndUnknownProjectArtifactsCannotEnterEffectiveSelectionOrBasket`) | `local-runtime` | **PASS** |
| **I5 No Cross-Tier Evidence Inflation** | `uncertain` findings never expose cleanup controls, never inflate reclaimable byte totals, and fail closed on ambiguous/unreadable inputs | `LaunchAgentDeepAuditTests` (`testRule1RuntimeGhostExit127EvidenceTiersAndExclusions`, `testP1_3Rule4SupervisorStillLoadedDowngradesToUncertainAndEmitsReason`); `ADEContextTaxTests` (`testOversizedPromptFileAndMemoryBudgetBoundaries`); `AutomationPrecheckAdvisorTests` (`testRRuleIntervalAndCronStepOverflowFailClosedToUncertain`); `CIWorkflowAuditTests` (`testUncertainCasesProduceUncertainEvidence`, `testAmbiguousOnSectionWithWorkflowDispatchReturnsUncertainAndGlobsDoNotFalsePositive`); `ProjectArtifactScannerTests` (`testTierClassifierTruthTableAndBoundaryConditions`) | `local-runtime` | **PASS** |
| **I6 Active Protection Unrelaxed** | Existing open-file (`lsof`), Git dirty, Worktree, and identity locks remain intact; dormant tiering only adds stricter requirements after existing locks pass, plus fresh preflight checks before Trash execution | `ProjectArtifactScannerTests` (existing baseline cases `testManifestPairingAcrossAllEcosystemsAndUnanchoredRejection` through `testScannerWorkerTransportsWorkspaceArtifactsAcrossXPCContract` pass unchanged, plus `testScannerPartitionsHotNoticesDormantIntermediateBandAndUnknownTiers`, `testDefaultReadOnlyGitProbesOnRealRepositoriesAndFsmonitorCanaryBlocked`, `testMultiBranchRealGitRepoClassifiesHotWhenNonHeadBranchHasRecentCommit`); `CleanupActivityPreflightTests` (`testProjectArtifactPreflightRejectsWhenRepoBecomesDirtyAfterScan`, `testDefaultGitProbesRejectDormantCandidateAfterNewCleanCommit`, `testPreflightRejectsHotIntermediateBandCleanWorktreeCandidate`, `testPreflightRejectsNonGitUnknownCandidateWhenSourceBecomesHotAfterScan`) | `local-runtime` | **PASS** |

---

## 3. Review Gate 2 — Agent Skill (`skills/cleannest/`) vs. 17 MCP Tools & 9 CLI Subcommands

| Audit Item | Expected Contract | Verified Against Source & Skill Files | Evidence Tier | Status |
| --- | --- | --- | --- | --- |
| MCP read-only tool count | `17` | `Sources/CleanNestCore/MCPServer.swift` exposes exactly 17 tools (`server_status`, `latest_snapshot`, `metric_history`, `top_processes`, `disk_evidence`, `cleanup_preview`, `activity_log`, `local_models`, `system_data_summary`, `agent_process_tree`, `listening_ports`, `memory_sandbox`, `dev_doctor`, `container_simulator_audit`, `space_advisor_report`, `ade_context_tax`, `ci_workflow_audit`); matches `skills/cleannest/SKILL.md` and `skills/cleannest/rules/safety-and-usage.md` | `static` + `local-runtime` | **PASS** |
| New MCP tool names & bounds | `cleannest.ade_context_tax` & `cleannest.ci_workflow_audit` (`limit`: int `1..50`, default `20`, `additionalProperties: false`) | Verified in `MCPServer.swift`, `MCPServerTests.swift`, `docs/MCP.md`, and `skills/cleannest/SKILL.md` | `static` + `local-runtime` | **PASS** |
| CLI functional subcommand count | `9` (`status`, `ports`, `orphans`, `doctor`, `containers`, `advisor`, `ade`, `scan`, `version`, plus `help`) | Verified in `Sources/CleanNestCore/CleanNestCLIEngine.swift` (`CleanNestCLICommand`), `CleanNestCLITests.swift`, `skills/cleannest/SKILL.md`, and `skills/cleannest/rules/safety-and-usage.md` | `static` + `local-runtime` | **PASS** |
| `cleannest ade` usage & fail-closed flags | `cleannest ade [--json]` only; unknown flags fail closed with exit `64` | Verified via `CleanNestCLITests` and live `build/CleanNest.app/Contents/Helpers/cleannest ade --fix` (`exit 64`) | `local-runtime` | **PASS** |
| Safety wording in skill rules | Read-only boundary; byte-based token estimates; Orca automation precheck is CLI/App-only (never in MCP); never invoke GUI binary as CLI | Verified in `skills/cleannest/rules/safety-and-usage.md` (§1, §2, §5) | `static` | **PASS** |
| `SKILL.md` frontmatter budget | Mentions context tax & CI waste, total frontmatter `<= 1,024` bytes | Measured at **`506` bytes** (`<= 1,024` bytes) and enforced by `MCPServerTests.testRepositoryCleanNestSkillFrontmatterStaysWithinOneKilobyteBudget` | `static` + `local-runtime` | **PASS** |
| Skill evaluation coverage | Includes context-tax query and read-only automation-cleanup refusal | `skills/cleannest/evals/evals.json` contains 8 evals including `#6` (`cleannest.ade_context_tax` + byte-based token estimate), `#7` (read-only boundary + CLI/App-only automation precheck template refusal of `ade --fix`), and `#8` (`Contents/Helpers/cleannest` vs. GUI binary deadlock guard) | `static` | **PASS** |

---

## 4. Review Gate 3 — Four Core Docs & Changelog Reconciliation Against Source

| Document | Reconciled Facts & Numbers | Evidence Tier | Status |
| --- | --- | --- | --- |
| `docs/MCP.md` | Lists `17` read-only stdio tools matching `MCPServer.swift`; documents `cleannest.ade_context_tax`, `cleannest.ci_workflow_audit` (`limit 1..50`, default `20`), redacted `launch_agent_deep_audit` inside `cleannest.dev_doctor`, byte-based token estimate formula (`ascii_div4_plus_non_ascii_scalars`), exclusion of Orca CLI from MCP, and metadata trust boundary | `static` | **PASS** |
| `docs/ARCHITECTURE.md` | Documents that ADE/CI/automation scanners run as direct read-only Core scans from main App/CLI without crossing `CleanNestScanner.xpc`; details `LaunchdPlistAllowlistReader` `I2` guarantees (512 KiB bounded buffer + `memset_s` zeroing + structural skip of `EnvironmentVariables` without decoding + zero leak to DTO/logs/caches/XPC/MCP/CLI); records all six invariants `I1–I6` and hot/dormant tiering | `static` | **PASS** |
| `docs/THREAT_MODEL.md` | Documents attack surfaces and mitigations for malformed plist/`SKILL.md` parsers, malicious local Git repositories (`-c core.fsmonitor=false -c core.hooksPath=/dev/null --no-optional-locks`, 2s timeout, canonical boundary checks), `PrivacyPathDenylist` 32-hop fail-closed resolution, Orca CLI trust checks + in-place `prompt` redaction, and pure read-only template generation (never claiming automatic precheck configuration) | `static` | **PASS** |
| `docs/LOCALIZATION-STATUS.md` | Updated to `0.15.1 (Build 76)` with **`4,606`** catalog keys (`zh-Hans = 4,606`, `en = 4,606`, `zh-Hant = 4,606`, `source_static_missing = 0`, `source_dynamic_requires_review = 0`) and **`698`** executed XCTests (`0` failures, `2` skipped); retains explicit release gate requiring manual 900 px / keyboard / VoiceOver verification | `static` + `local-runtime` | **PASS** |
| `CHANGELOG.md` | Adds `[0.15.1] - 2026-12-08` (Build `76`) strictly enforcing read-only wording (“可查看 / 只读盘点”), byte-based token estimate wording (“按字节估算”), template-only automation & `launchctl bootout` copy-only wording, and accurate verification boundaries | `static` | **PASS** |

---

## 5. Review Gate 4 — `local-runtime` Live Probes, Recovery Chains, CI Fast-Lane Probes & Unexecuted Boundaries

### 5.1 Executed `local-runtime` & Remote CI Probes

| Verification Item | Scope & Artifact / Run Reference | Evidence Tier | Result |
| --- | --- | --- | --- |
| Built bundle version & CLI version contract (`0.15.1` / `76`) | `plutil -p build/CleanNest.app/Contents/Info.plist` (`CFBundleShortVersionString = "0.15.1"`, `CFBundleVersion = "76"`); `build/CleanNest.app/Contents/Helpers/cleannest version` (`CleanNest 0.15.1 (Build 76)`); `cleannest version --json` (`read_only: true`) | `local-runtime` | **PASS** |
| Live `cleannest ade --json` home-path redaction & fail-closed flags | Executed `build/CleanNest.app/Contents/Helpers/cleannest ade --json` against real host home directory: top-level keys `["automation_precheck", "ci_workflows", "context_tax"]`, zero raw home-directory path leaks (`home_leaked = False`), `automation_precheck.availability = "available"`, `ci_workflows.status = "no_authorized_workspace"`; `cleannest ade --fix` exited `64` | `local-runtime` | **PASS** |
| Live `CleanNestMCP` single-batch stdio smoke | Sent batched JSON-RPC frames (`initialize` + `notifications/initialized` + `tools/list` + `tools/call cleannest.server_status`) to `build/CleanNest.app/Contents/MacOS/CleanNestMCP`: 3 ordered JSON-RPC responses, `stderr` empty (`0` bytes), `tools/list` count = `17`, `server_status.version = "0.15.1"`, `server_status.tool_count = 17` | `local-runtime` | **PASS** |
| Cold-cache Trash + `CleanupExecutionLedger` restore chain (frozen Wave 3B+4A head `0f3cb2bf`) | Isolated sandbox repo scan → dormant confirmation → Trash move → ledger entry → restore (`tier=dormant`, `status=restored`, sandbox cleaned afterward); zero source/test logic changed between `0f3cb2bf` and `0.15.1` release prep except version constants | `local-runtime` | **PASS** |
| Preflight auto-skip on new Git commit before confirmation (frozen head `0f3cb2bf`) | Created a new clean commit after scan and before execution; preflight skipped deletion cleanly (`skipped=1`, `reason=preflight(gitActivityChanged(...))`) | `local-runtime` | **PASS** |
| Clipboard write/restore (`pbpaste`) & late-arrival / `Task.detached` cancel propagation (frozen head `0f3cb2bf`) | Verified 1,327-byte precheck template & `launchctl bootout gui/$(id -u)/com.example.old-indexer` clipboard writes (restored original clipboard afterward) and confirmed `innerCancelled=true` on outer task cancellation | `local-runtime` | **PASS** |
| Trilingual × dual-material × 900 px narrow-window screenshots (frozen head `0f3cb2bf`) | Captured and visually inspected 30 screenshots (`en` / `zh-Hans` / `zh-Hant` × `light` / `dark` × `agents` / `doctor` / `space` / `cleanup` / `cleanup_tiers`) confirming zero truncation on section buttons/capsules and side-by-side `.hot` / `.dormant` / `.unknown` tier rendering | `local-runtime` | **PASS** |
| Remote GitHub Actions docs-only Ubuntu fast-lane probe | `PR #53` workflow run [`47896392747`](https://github.com/n9896027/CleanNest/actions/runs/47896392747) (docs-only fast lane completed in ~12s with all required check names intact) and `PR #52` workflow run [`47896345301`](https://github.com/n9896027/CleanNest/actions/runs/47896345301) (code-change reverse verification running full macOS lane) | `remote-ci` | **PASS** (probe verified) |

### 5.2 Explicitly Unexecuted Items (No Claimed Coverage)

| Boundary Item | Status | Notes |
| --- | --- | --- |
| Manual row-by-row UI state matrix exhaustion | **未执行** | Automated tests and 30 narrow-window screenshots do not substitute for full interactive manual walkthrough across every state transition |
| Real-machine keyboard Tab focus ring & VoiceOver spoken walkthrough | **未执行** | Accessibility metadata is implemented and unit-tested (`static`), but live macOS VoiceOver/keyboard regression has not been executed on `0.15.1` |
| Formal Developer ID Universal 2 signing, Apple notarization, stapling, `CleanNestWidgets.appex` embedding & Gatekeeper install verification | **未执行** | Intentionally deferred until release-guard local review approves `release/0.15.1` and maintainer authorizes release signing via `scripts/verify-release-candidate.sh` / `scripts/build-installer.sh` |
| 48-hour uninterrupted real-machine soak & physical Intel Mac / clean macOS 14 install | **未执行** | Tracked in `ROADMAP.md` as post-release/distribution verification boundaries |

---

## 6. Review Gate 5 — Recorded Decisions on §0.3 Open Items

| §0.3 Item | Final `v0.15.1` Decision | Implementation Reference |
| --- | --- | --- |
| Exact path of private data vault | Enforce component-level case-insensitive `vault` denylist fallback inside hardcoded `PrivacyPathDenylist` (non-configurable, evaluated after canonical symlink resolution up to 32 hops, fail-closed) | `Sources/CleanNestCore/PrivacyPathDenylist.swift` & `Tests/CleanNestCoreTests/PrivacyPathDenylistTests.swift` |
| Allowing main App / CLI to invoke Orca CLI for automation listing | **Allowed** with strict boundaries: hardcoded absolute path `/Applications/Orca.app/Contents/Resources/bin/orca`, step-by-step `openat(O_NOFOLLOW)` ownership/permission checks + `SecStaticCodeCheckValidity` sealed-resource verification, read-only `automations list --json`, `3s` timeout / `1 MiB` cap, in-place `prompt` erasure; **explicitly excluded from `CleanNestMCP`** | `Sources/CleanNestCore/AutomationPrecheckAdvisor.swift` & `Tests/CleanNestCoreTests/AutomationPrecheckAdvisorTests.swift` |
| Whether `CodeQL` advances to Phase B (branch protection change) | **Stays at Phase A** in `v0.15.1`; `.github/workflows/codeql.yml` and `main` branch protection rules remain completely untouched | `.github/workflows/ci.yml` only (`codeql.yml` diff is empty) |
| Whether exit-code `127` runtime ghost offers a “Copy uninstall command” button | **Yes — copy text only**, strictly limited to verified `.runtimeGhostExit127` entries passing `LocalModelSupervisorControlPolicy.isSafeLabel`; CleanNest never executes `launchctl bootout` on the user's behalf | `Sources/CleanNest/LaunchAgentDeepAuditSection.swift` & `Sources/CleanNest/AppStore+ADE.swift` |
