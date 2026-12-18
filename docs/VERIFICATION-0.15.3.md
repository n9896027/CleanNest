# CleanNest 0.15.3 (Build 78) Pre-Release Verification Dossier

- **Version / Build**: `0.15.3` (`78`) across all four distribution manifests (`Resources/Info.plist`, `Resources/CleanNestLoginItem-Info.plist`, `Resources/CleanNestScanner-Info.plist`, `Resources/CleanNestWidgets-Info.plist`) and `CleanNestVersion` (`Sources/CleanNestCore/Formatting.swift`)
- **License**: `GPL-3.0` (with Contributor License Agreement in `CLA.md`)
- **Release Scope**: **Read-only optical thermal power, cluster frequency, and aligned temperature history** — main-window panel plus menu-bar summary for system load, adapter input, signed battery power, valid CPU-cluster frequencies, thermal state, and CPU / GPU / NVMe / battery / fan history. Continuous animation runs only while the host window is visible and Reduce Motion is off. No fan-speed control, paywall, or unimplemented button.
- **Verification Date**: `2026-12-18`
- **Signing / Distribution Tier in This Dossier**: Local ad-hoc (`CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release`). Remote GitHub Actions CI, formal Developer ID Universal 2 signing, Apple notarization/stapling, and public distribution are **未执行** at this local pre-release seal.

---

## 1. Deterministic Pre-Release Local Gates

| Gate | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| Debug build (arm64) | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build` | `static` | **PASS** (`exit 0`, `0` `warning:` lines), including after the idle-window edit |
| x86_64 compile check | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build --arch x86_64` | `static` | **PASS with one toolchain notice** (`exit 0`). The only `warning:` is from the SDK: x86_64 is deprecated for deployment target macOS 27.3. No Swift source warning. The ad-hoc app bundle itself is a non-fat `arm64` binary. |
| Full unit test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` | `unit-test` | **PASS** (`748` executed, `2` conditionally skipped, `0` failures). The two skips are `AgentDesktopProductTests.testOfficialDesktopSamplesUseProductionSignatureValidation` and `LocalModelRuntimeIntegrationTests.testOptInInstalledOllamaEmptyServiceLifecycle`. `ThermalPowerPresentationTests` contributed `7` passing tests. |
| 3-locale strict source audit | `swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` | `static` | **PASS** (`catalog_entries=4648`, `zh-Hans=4648`, `en=4648`, `zh-Hant=4648`, `source_static_missing=0`, `source_dynamic_requires_review=0`) |
| Cross-module self-test | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` | `unit-test` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| Local ad-hoc release bundle | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release` | `local-runtime` | **PASS** (`build/CleanNest.app`, `CleanNestScanner.xpc`, `CleanNestLoginItem.app`, `Helpers/cleannest`, `MacOS/CleanNestMCP` pass `codesign --verify`; `CleanNestWidgets.appex` skipped without Developer ID provisioning profiles) |
| Menu-bar-only resident footprint | `scripts/measure-idle-footprint.sh --bundle build/CleanNest.app --menubar-only` plus `proc_pid_rusage` `ri_phys_footprint` | `local-runtime` | **PASS `< 50 MB`**. End `31,729 KB` (`31.0 MB`). See §5.1. `MemoryBudgetCapture`'s `220 MB` cold budget is a different bar. |

---

## 2. Review Gate 1 — Thermal Presentation vs. XCTest Coverage

| Invariant | Definition | Proving Test | Evidence Tier | Status |
| --- | --- | --- | --- | --- |
| **T1 Motion gate** | Continuous animation is allowed only when the host window is visible, occlusion contains `.visible`, and Reduce Motion is off | `ThermalPowerPresentationTests.testMotionRunsOnlyWhileTheHostIsVisibleAndMotionIsAllowed`, `testRippleStaysFixedWhenAnimationIsOff` | `unit-test` | **PASS** |
| **T2 Power routes** | Charging, discharging, adapter supply, and unavailable stay distinct. Non-finite or out-of-range watts are omitted | `testPowerRoutesAndFailClosedWattText` | `unit-test` | **PASS** |
| **T3 Frequency fail-closed** | Missing, non-positive, or sub-megahertz cluster readings are not rendered as `0.00 GHz` | `testFrequencyTextNeverInventsAZeroGigahertzReading` | `unit-test` | **PASS** |
| **T4 Attribution** | The read-only strip appears only when thermal pressure or cluster high load coincides with an active local inference | `testAttributionRequiresAnActiveLocalInferenceLoad` | `unit-test` | **PASS** |
| **T5 Chart honesty** | Sleep gaps stay broken, fanless machines do not plot `0 RPM`, and fewer than three buckets stay in the collecting state | `testChartKeepsGapsFanlessMachinesAndSparseSamplesHonest` | `unit-test` | **PASS** |
| **T6 Menu-bar pill** | A missing core temperature is omitted rather than shown as a fake zero | `testMenuBarPillOmitsMissingCoreTemperature` | `unit-test` | **PASS** |
| **T7 Prior isolation and version** | Read-only CLI / MCP still do not link `CleanNestMutation`. Version manifests match `0.15.3` / `78` | `MCPServerTests`, `CleanNestCLITests`, bundled `otool` / `nm` in §5.1 | `unit-test + local-runtime` | **PASS** |

The `748`-test run also executed the existing `v0.15.2` suites (`0` failures). This dossier does not reopen those designs.

---

## 3. Review Gate 2 — What This Seal Does Not Add

| Audit Item | Expected Contract | Observed | Status |
| --- | --- | --- | --- |
| MCP read-only tool count | `17`, unchanged | Bundled `tools/list` count = `17`; `server_status.tool_count = 17` | **PASS** |
| CLI functional subcommand count | `9`, unchanged | Not expanded in this seal | **PASS** |
| Fan control, paywall, or fake buttons | Absent | The thermal panel is read-only text, marks, and a chart. No speed slider and no locked control | **PASS** |
| New UI copy outside the catalog | `0` missing static or dynamic source strings | Strict audit in §1 | **PASS** |

---

## 4. Review Gate 3 — Docs and 6-Language READMEs

| Document | Reconciled Facts | Evidence Tier | Status |
| --- | --- | --- | --- |
| `CHANGELOG.md` | Adds `[0.15.3] - 2026-12-18` (Build `78`) and records the menu-bar footprint under `50 MB` | `static` | **PASS** |
| `ROADMAP.md` | Archives the `0.15.3` read-only thermal panel. The `0.14.7` "约 47 MB" line is unchanged. The menu-bar footprint follow-up is closed at `31.0 MB` | `static` | **PASS** |
| `docs/LOCALIZATION-STATUS.md` | Updated to `4,648` keys and `748` executed tests | `static` | **PASS** |
| 6-language `README*.md` (`README.md`, `README.en.md`, `README.zh-TW.md`, `README.ja.md`, `README.es.md`, `README.ko.md`) | Current version, test count, catalog size, and the read-only thermal panel. There is no separate `README.zh-CN.md`; `README.md` is the Simplified Chinese readme | `static` | **PASS** |

---

## 5. Review Gate 4 — Bundled Artifact Probes and the Footprint Gate

### 5.1 Executed Probes

| Verification Item | Scope & Observed Output | Evidence Tier | Result |
| --- | --- | --- | --- |
| Built bundle version | `build/CleanNest.app/Contents/Helpers/cleannest version --json` returned `{"build":"78","product":"CleanNest","read_only":true,"version":"0.15.3"}`. Plain `cleannest version` returned `CleanNest 0.15.3 (Build 78)` | `local-runtime` | **PASS** |
| GUI `--version` fail-fast | `build/CleanNest.app/Contents/MacOS/CleanNest --version` exited `64`, `stdout` length `0` bytes, `stderr` redirects to `/Applications/CleanNest.app/Contents/Helpers/cleannest` | `local-runtime` | **PASS** |
| Zero `CleanNestMutation` linkage | `otool -L` on `Helpers/cleannest` and `MacOS/CleanNestMCP` lists system frameworks and Swift runtime libraries only. `nm -gU` and `strings` matches for `CleanNestMutation`: `0` / `0` on both read-only binaries. Positive control `MacOS/CleanNest`: `468` `nm -gU` symbols and `1` string match | `local-runtime` | **PASS** |
| Bundled `CleanNestMCP` stdio smoke | `initialize` + `notifications/initialized` + `tools/list` + `tools/call cleannest.server_status`: `exit 0`, `stderr` `0` bytes, `3` responses, `tools/list` count `17`, `server_status.version = "0.15.3"`, `build = "78"`, `tool_count = 17` | `local-runtime` | **PASS** |
| Menu-bar-only physical footprint | `footprint(1)` and `vmmap -summary` do not return on this machine (timed out against `sleep`, the installed app, and this bundle), so the unmodified script wrote only its TSV header. The kernel counter that script prints as phys footprint, `proc_pid_rusage` `ri_phys_footprint`, on `build/CleanNest.app --menubar-only`: `31,793` / `30,961` / `30,960` / `31,088` / `31,120` / `31,729 KB` at about 8/18/28/38/48/58 s. End `31,729 KB` (`31.0 MB`); minimum `30,960 KB` (`30.2 MB`). `libIOReport` was not mapped while the window and popover stayed closed. Before free small-zone pages were returned, `MALLOC_SMALL` dirty was `38,784 KB` with `14.4 MB` in use | `local-runtime` | **PASS `< 50 MB`** |

Light and dark captures of the new panel, plus the menu-bar summary, were taken from the local app with `CLEANNEST_DEMO=1` and were not committed.

### 5.2 Explicitly Unexecuted / Deferred Items

| Boundary Item | Status | Notes |
| --- | --- | --- |
| Remote GitHub Actions CI | **未执行** | This seal is local only. Nothing was pushed |
| Formal Developer ID signing, notarization, stapling, widget embedding | **未执行** | `CleanNestWidgets.appex` was skipped. No provisioning profiles were supplied |
| Full manual GUI state matrix, keyboard focus, VoiceOver | **未执行** | Demo screenshots of the new panel are not a walkthrough |
| 48-hour soak, physical Intel Mac, clean macOS 14 install | **未执行** | Unchanged hardware boundaries |
| `--menubar-only` physical footprint `< 50 MB` | **通过** | End `31,729 KB` (`31.0 MB`) via `ri_phys_footprint`. `footprint(1)` itself did not return on this machine |

---

## 6. Review Gate 5 — Recorded Decisions

| Decision | Final `v0.15.3` State | Reference |
| --- | --- | --- |
| Read-only thermal surface | Power, cluster frequency, thermal state, and history are display-only. Unavailable sensors stay blank | `Sources/CleanNestCore/ThermalPowerPresentation.swift`, `Sources/CleanNest/ThermalPowerPanel.swift` |
| Animation | Timeline-driven ring and ripple exist only while the host is visible and Reduce Motion is off. `--menubar-only` does not treat the initial key window as a request to mount the workspace | `ThermalMotionPolicy`, `CleanNestApp` |
| Footprint target | Silent `--menubar-only` stays under `50 MB`: cluster sampling waits for the window or popover, and the process re-execs once so libmalloc returns free small-zone pages. The measured end value is `31.0 MB` | This dossier §5.1 |
