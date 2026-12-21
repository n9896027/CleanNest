# CleanNest 0.18.0 (Build 81) Pre-Release Verification Dossier

- **Version / Build**: `0.18.0` (`81`) across all five distribution manifests (`Resources/Info.plist`, `Resources/CleanNestLoginItem-Info.plist`, `Resources/CleanNestScanner-Info.plist`, `Resources/CleanNestWidgets-Info.plist`, `Resources/CleanNestThermalHelper-Info.plist`) and `CleanNestVersion` (`Sources/CleanNestCore/Formatting.swift`)
- **License**: Dual-track distribution — repository source code under `GPL-3.0` (with Contributor License Agreement in `CLA.md`); optional offline `CN1` commercial license (`Founding Pro` / `Team Pack`) verified locally via Ed25519 with zero network calls unlocks Pro Workbench execution actions and on-demand fan-curve/thermal autopilot writes
- **Release Scope**: Unified **6-workspace / 13-destination** navigation architecture (Home, elevated **Pro Workbench (`⌘6`)** right below Home, Storage, Runtime, System, and consolidated **6-section Settings (`⌘,`)**) with 100% backwards-compatible legacy route/shortcut/snapshot resolution; three merged task workspaces (**Cleanup Space** combining Recommended / All Items / Cleanup Preferences with draft preservation, **Processes & Ports** combining background processes and port-to-worktree radar with a shared inspector, and **Diagnostics & Repair** combining Dev Doctor and System Repair while moving hardware lifetime tables to System Status); **Developer Tools** unifying Containers & Simulators with native tool caches; flattened side-by-side AI Assistants and Disk System Data inspectors; precise `⌘K` exact-route command palette; unified **History & Recovery** ledger; and **Pro Workbench** promotion integrating thermal controls alongside four deterministic analytical/planning capabilities (**Model Load Budget**, **Multi-Assistant Concurrency Audit**, **Sustained Load Comparison**, and **Same-Volume Model Space Plan**)
- **Verification Date**: `2026-12-21`
- **Signing / Distribution Tier in This Dossier**: Local ad-hoc (`CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release`). Remote GitHub Actions CI, formal Developer ID (`NC33STD88A`) Universal 2 signing, Apple notarization/stapling, and public distribution are **未执行** at this local pre-release seal.

---

## 1. Deterministic Pre-Release Local Gates

| Gate | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| Release build (`arm64`) | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build -c release --arch arm64` | `static` | **PASS** (`exit 0`, `0` errors across `CleanNest`, `CleanNestCLI`, `CleanNestMCP`, `CleanNestThermalHelper`, `CleanNestScanner`, `CleanNestLoginItem`, `CleanNestWidgets`, `CleanNestSelfTest`) |
| Intel `x86_64` release build | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build -c release --triple x86_64-apple-macosx14.0` | `static` | **PASS** (`exit 0`, `0` errors across all targets) |
| Full unit test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` | `unit-test` | **PASS** (`917` executed, `2` conditionally skipped, `0` failures). Includes `Release018NavigationAndCapabilitiesTests` (`13` tests covering 6 workspaces / 13 destinations / 6 settings sections, live APFS/in-use/lstat-drift/read-only-ledger space plan probes, trilingual catalog completeness with zero CJK leak in English across all 4 Pro engines, legacy `thermal`/`nativetools` snapshot routing, in-place history frame updates, and resident-model/measured-delta load budget), updated `FeatureNavigationTests`, `NavigationAndToolCatalogContractTests`, `ExecutionAndSafetyContractTests`, `UnifiedHistoryLedgerContractTests`, `TelemetryAndThermalContractTests`, `SpaceGovernanceContractTests`, and `ProSuiteEngineTests` |
| Cross-module self-test | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` | `unit-test` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| 3-locale strict source audit | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` and `Sources/CleanNestCore/ProCapabilityEngines.swift --strict-source` | `static` | **PASS** (`catalog_entries=5454`, `zh-Hans=5454`, `en=5454`, `zh-Hant=5454`, `source_static_missing=0`, `source_dynamic_requires_review=0` on both UI and Pro engine sources) |
| Local ad-hoc release bundle | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release` | `local-runtime` | **PASS** (`build/CleanNest.app`, `CleanNestScanner.xpc`, `CleanNestLoginItem.app`, `Helpers/cleannest`, `MacOS/CleanNestMCP`, `Helpers/CleanNestThermalHelper` pass `codesign --verify`; `CleanNestWidgets.appex` skipped without Developer ID provisioning profiles) |
| Thermal helper bundle layout | `source Scripts/check-thermal-helper-bundle.sh && verify_thermal_helper_layout build/CleanNest.app` | `local-runtime` | **PASS** (`exit 0`) |
| Menu-bar-only resident footprint | `./Scripts/measure-idle-footprint.sh --bundle build/CleanNest.app --menubar-only --samples 6 --interval 10 --enforce-budget` | `local-runtime` | **PASS `< 50 MiB`** (`ri_phys_footprint`: start `42,129 KB` / `41.1 MiB`, steady end `34,273 KB` / `33.5 MiB`, peak `42,129 KB` / `41.1 MiB`) |

---

## 2. Architecture, Safety & Honest Boundary Invariants Verified

| Invariant | Definition | Proving Coverage | Evidence Tier | Status |
| --- | --- | --- | --- | --- |
| **Navigation & Legacy Reachability** | 6 workspaces / 13 destinations / 6 settings sections cover every legacy page, settings section, `⌘1`–`⌘6`/`⌘,` shortcut, and `⌘K` exact route (strictly read-only navigation, never mutates on Return) | `NavigationContracts`, `FeatureNavigation`, `NavigationAndToolCatalogContractTests`, `FeatureNavigationTests`, `Release018NavigationAndCapabilitiesTests` | `unit-test` | **PASS** |
| **Frozen Plan & Draft Preservation** | Switching Cleanup Space modes (`Recommended` / `All Items` / `Preferences`) preserves manual draft selections, separates clearing filters from clearing selections, deduplicates candidates by physical identity, and executes only frozen confirmation plans | `SpaceGovernanceContracts`, `MergedWorkspaceViews`, `Release018NavigationAndCapabilitiesTests` | `unit-test` | **PASS** |
| **Model Load Budget Honesty** | Compares four strategies (keep current / shorter context / lower concurrency / quit selected apps) with explicit intervals; missing model parameters honestly report unable-to-estimate instead of guaranteeing load success; predicted deltas stay separate from measured results | `ModelLoadBudgetPlanner`, `ProCapabilitiesViews`, `Release018NavigationAndCapabilitiesTests` | `unit-test` | **PASS** |
| **Multi-Assistant Deduplication** | Correlates assistants by host, worktree, listening port, and timestamp; counts shared local model servers exactly once; labels unattributed processes honestly as unknown; never reads conversations or auto-terminates active tasks | `MultiAssistantConcurrencyAuditor`, `ProCapabilitiesViews`, `Release018NavigationAndCapabilitiesTests` | `unit-test` | **PASS** |
| **Sustained Load Comparability** | Compares equal-duration windows on the same workload; marks missing sensors, mismatched workloads, or sampling gaps as non-comparable; never fabricates token throughput from clock frequency | `SustainedLoadComparator`, `ProCapabilitiesViews`, `Release018NavigationAndCapabilitiesTests` | `unit-test` | **PASS** |
| **Same-Volume Space Plan Fail-Closed** | Plans multi-group duplicate model consolidation strictly within a single APFS volume; halts Fail-Closed on non-APFS, cross-volume, active/occupied, modified file, or unwritable ledger states; checkpoint receipts stay readable forever without license renewal | `SameVolumeModelSpacePlanner`, `ProCapabilitiesViews`, `Release018NavigationAndCapabilitiesTests` | `unit-test` | **PASS** |
| **Read-Only CLI / MCP Isolation** | `Helpers/cleannest` and `MacOS/CleanNestMCP` link zero write or thermal-control symbols (`CleanNestMutation`, `CleanNestThermalContract`, `SMCFanControl`, `ThermalHelperClient`) | `nm -gU` / `strings` probes, `MCPServerTests`, `CleanNestCLITests` | `unit-test + local-runtime` | **PASS** |

---

## 3. Bundled Artifact Probes & Demo Render Checks

### 3.1 Executed Local Probes

| Verification Item | Observed Output | Evidence Tier | Result |
| --- | --- | --- | --- |
| Built CLI version | `build/CleanNest.app/Contents/Helpers/cleannest version --json` returned `{"build":"81","product":"CleanNest","read_only":true,"version":"0.18.0"}`; plain output: `CleanNest 0.18.0 (Build 81)` | `local-runtime` | **PASS** |
| GUI `--version` fail-fast | `build/CleanNest.app/Contents/MacOS/CleanNest --version` exited `64`, `stdout` `0` bytes, `stderr` redirects to `/Applications/CleanNest.app/Contents/Helpers/cleannest` | `local-runtime` | **PASS** |
| Zero write-symbol linkage | `nm -gU` and `strings` matches for `CleanNestMutation`, `CleanNestThermalContract`, `SMCFanControl`, `ThermalHelperClient` are `0` / `0` on both `Helpers/cleannest` and `MacOS/CleanNestMCP` (positive control `MacOS/CleanNest`: `1,472` / `24`) | `local-runtime` | **PASS** |
| Bundled `CleanNestMCP` stdio smoke | `initialize` + `notifications/initialized` + `tools/list` + `tools/call cleannest.server_status`: `exit 0`, `stderr` `0` bytes, `3` responses, `tools_count=17`, `server_status = {"version": "0.18.0", "build": "81", "tool_count": 17, "read_only": true}` | `local-runtime` | **PASS** |
| Menu-bar-only physical footprint | `./Scripts/measure-idle-footprint.sh --bundle build/CleanNest.app --menubar-only --samples 6 --interval 10 --enforce-budget`: 6 kernel `ri_phys_footprint` samples at `0/10/20/31/41/52 s` = `42,129` / `34,369` / `34,337` / `34,369` / `34,273` / `34,273 KB`. Steady end `34,273 KB` (`33.5 MiB`), peak `42,129 KB` (`41.1 MiB`), well below `50 MiB` (`51,200 KB`) | `local-runtime` | **PASS `< 50 MiB`** |
| Light / dark demo renders | `CLEANNEST_DEMO=1` Retina PNG renders (`2560×1600`) verified externally in `/tmp` and cleaned after check: `overview-light` (`3,169,108 B`), `overview-dark` (`1,651,473 B`), `pro-light` (`3,124,987 B`), `pro-dark` (`1,739,717 B`), `cleanup-light` (`2,749,100 B`), `settings-dark` (`1,281,923 B`) | `mock + local-runtime` | **RENDERED & VERIFIED** |

### 3.2 Explicitly Unexecuted / Deferred Items

| Boundary Item | Status | Notes |
| --- | --- | --- |
| Remote GitHub Actions CI | **未执行** | Local seal only; nothing was pushed and no PR was opened |
| Formal Developer ID (`NC33STD88A`) Universal 2 signing, Apple notarization, stapling, `verify_thermal_helper_bundle` & `CleanNestWidgets.appex` embedding | **未执行** | Ad-hoc signing validates bundle layout and entitlements, not Apple distribution trust |
| Live privileged `SMAppService.daemon` install + real hardware SMC fan-speed write & live `NSSavePanel` / `NSOpenPanel` walkthrough | **未执行** | Requires formal Developer ID signed bundle and physical interactive walkthrough |
| Exhaustive manual GUI state matrix, live keyboard Tab focus & VoiceOver walkthrough across all 3 locales | **未执行** | Demo renders verify layout generation, not a full manual accessibility walkthrough |
| 48-hour wall-clock soak, physical Intel Mac, battery-less/fanless hardware, clean macOS 14 install | **未执行** | Unchanged hardware acceptance boundaries |
