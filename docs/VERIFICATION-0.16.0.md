# CleanNest 0.16.0 (Build 79) Pre-Release Verification Dossier

- **Version / Build**: `0.16.0` (`79`) across all five distribution manifests (`Resources/Info.plist`, `Resources/CleanNestLoginItem-Info.plist`, `Resources/CleanNestScanner-Info.plist`, `Resources/CleanNestWidgets-Info.plist`, `Resources/CleanNestThermalHelper-Info.plist`) and `CleanNestVersion` (`Sources/CleanNestCore/Formatting.swift`)
- **License**: Dual-track distribution — repository source code under `GPL-3.0` (with Contributor License Agreement in `CLA.md`); optional offline `CN1` commercial license (`Founding Pro` / `Team Pack`) verified locally via Ed25519 with zero network calls unlocks on-demand fan-curve and thermal autopilot writes
- **Release Scope**: On-demand privileged `CleanNestThermalHelper` (`SMAppService.daemon`, not registered by default), offline `CN1` Ed25519 licensing (verified in both App and daemon), `ThermalRecoveryJournal` crash-restart recovery, SMC read-back restore confirmation, AI thermal autopilot, quiet/balanced/strong/custom multi-point curves, linked/independent clamped fan sliders, 15m/30m/1h watchdog leases, fanless fail-closed posture, plus consolidated CLI/MCP cluster telemetry, ADE compatibility, and `< 50 MiB` silent menu-bar footprint enforcement
- **Verification Date**: `2026-12-18`
- **Signing / Distribution Tier in This Dossier**: Local ad-hoc (`CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release`). Remote GitHub Actions CI, formal Developer ID (`NC33STD88A`) Universal 2 signing, Apple notarization/stapling, and public distribution are **未执行** at this local pre-release seal.

---

## 1. Deterministic Pre-Release Local Gates

| Gate | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| Release build (`arm64`) | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build -c release --arch arm64` | `static` | **PASS** (`exit 0`, `0` errors, `0` warnings) |
| Release build (`x86_64`) | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build -c release --triple x86_64-apple-macosx14.0` | `static` | **PASS** (`exit 0`, `0` errors, `0` warnings) |
| Full unit test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` | `unit-test` | **PASS** (`799` executed, `2` conditionally skipped, `0` failures). Includes all five thermal/licensing security verification suites (`ThermalHelperSafetyTests`, `CN1LicenseTests`, `ThermalAutopilotTests`, crash recovery, menu-bar disable symmetric hand-back, nil/zero `fanCount` install gating, and read-back restore tests) plus CLI/MCP/telemetry regression suites |
| Cross-module self-test | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` | `unit-test` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| 3-locale strict source audit | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` | `static` | **PASS** (`catalog_entries=4763`, `zh-Hans=4763`, `en=4763`, `zh-Hant=4763`, `source_static_missing=0`, `source_dynamic_requires_review=0`) |
| Local ad-hoc release bundle | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release` | `local-runtime` | **PASS** (`build/CleanNest.app`, `CleanNestScanner.xpc`, `CleanNestLoginItem.app`, `Helpers/cleannest`, `MacOS/CleanNestMCP`, `Helpers/CleanNestThermalHelper` pass `codesign --verify`; `CleanNestWidgets.appex` skipped without Developer ID provisioning profiles) |
| Thermal helper bundle layout & entitlements | `source scripts/check-thermal-helper-bundle.sh && verify_thermal_helper_layout build/CleanNest.app && verify_thermal_helper_entitlements ...` | `local-runtime` | **PASS** (`com.zone.cleannest.thermal-helper.plist` mode `644`, `KeepAlive.SuccessfulExit=false`, `CleanNestThermalHelper` mode `755`, embedded `__info_plist`, zero helper entitlements, clean app entitlements) |
| Menu-bar-only resident footprint | `scripts/measure-idle-footprint.sh --bundle build/CleanNest.app --menubar-only --samples 6 --interval 10 --enforce-budget` | `local-runtime` | **PASS `< 50 MiB`** (`ri_phys_footprint`: start `36,081 KB` / `35.2 MiB`, steady end `32,001 KB` / `31.3 MiB`, peak `36,081 KB` / `35.2 MiB`) |

---

## 2. Security & Recovery Contract Verification

| Invariant | Definition | Proving Coverage | Evidence Tier | Status |
| --- | --- | --- | --- | --- |
| **S1 On-demand daemon & layout** | `CleanNestThermalHelper` is never registered on app launch; `LaunchDaemon` plist pins `KeepAlive.SuccessfulExit = false` and `BundleProgram = Contents/Helpers/CleanNestThermalHelper` | `scripts/check-thermal-helper-bundle.sh`, `ThermalHelperSafetyTests` | `unit-test + local-runtime` | **PASS** |
| **S2 Mutual `NC33STD88A` trust** | Production builds verify Apple anchor, exact Bundle ID, and Team ID `NC33STD88A` on both XPC peers; missing/other team or identifier-only rules are rejected | `ThermalHelperPeerTrust`, `ThermalHelperTrust`, `ThermalHelperSafetyTests` | `unit-test` | **PASS** |
| **S3 Daemon-side `CN1` auth** | Every `apply` and `renew` write request carries the normalized `CN1` credential and is independently verified by the daemon via Ed25519 + strict RFC 8259 (rejects duplicate keys, non-canonical integers, unknown temporal claims); `handBack` and uninstall remain unconditional | `CN1LicenseVerifier`, `CN1LicenseTests`, `ThermalHelperSafetyTests` | `unit-test` | **PASS** |
| **S4 Crash journal & read-back restore** | Writes persist `ThermalRecoveryJournal` before mutating SMC; daemon startup recovers stale manual state immediately; hand-back verifies automatic control via SMC read-back and retries until confirmed; enabled helper refuses silent unregister without confirmed hand-back | `ThermalRecoveryJournal`, `SMCFanControl`, `ThermalHelperSession`, `ThermalControlCoordinator`, `ThermalHelperSafetyTests` | `unit-test` | **PASS** |
| **S5 Fanless fail-closed & clamping** | Machines with `fanCount == 0` hide all fan-write controls and helper installation; multi-fan writes clamp strictly within hardware `minRPM...maxRPM` (`> 0 RPM`) and obey `15m` / `30m` / `1h` leases | `ThermalControlCurve`, `ThermalControlCoordinator`, `ThermalSettingsSection`, `ThermalHelperSafetyTests` | `unit-test + static` | **PASS** |
| **S6 Zero-FPS & read-only isolation** | Hidden/occluded windows or Reduce Motion halt optical animations and periodic lease countdown ticks (`0 FPS`); read-only CLI and MCP binaries never link `CleanNestMutation` or `CleanNestThermalContract` | `ThermalPowerPanel`, `ThermalSettingsSection`, `ThermalPowerPresentationTests`, bundled `otool`/`nm`/`strings` probes | `unit-test + local-runtime` | **PASS** |

---

## 3. Bundled Artifact Probes & Footprint Evidence

### 3.1 Executed Local Probes

| Verification Item | Observed Output | Evidence Tier | Result |
| --- | --- | --- | --- |
| Built CLI version | `build/CleanNest.app/Contents/Helpers/cleannest version --json` returned `{"build":"79","product":"CleanNest","read_only":true,"version":"0.16.0"}`; plain output: `CleanNest 0.16.0 (Build 79)` | `local-runtime` | **PASS** |
| GUI `--version` fail-fast | `build/CleanNest.app/Contents/MacOS/CleanNest --version` exited `64`, `stdout` `0` bytes, `stderr` redirects to `/Applications/CleanNest.app/Contents/Helpers/cleannest` | `local-runtime` | **PASS** |
| Zero write-symbol linkage | `otool -L` on `Helpers/cleannest` and `MacOS/CleanNestMCP` lists system frameworks and Swift runtime libraries only; `nm -gU` and `strings` matches for `CleanNestMutation`, `CleanNestThermalContract`, `SMCFanControl`, `ThermalHelperClient` are `0` / `0` on both binaries (positive control `MacOS/CleanNest`: `21` matches) | `local-runtime` | **PASS** |
| Bundled `CleanNestMCP` stdio smoke | `initialize` + `notifications/initialized` + `tools/list` + `tools/call cleannest.server_status`: `exit 0`, `stderr` `0` bytes, `3` responses, `tools/list` count `17`, `server_status.version = "0.16.0"`, `build = "79"`, `tool_count = 17` | `local-runtime` | **PASS** |
| Menu-bar-only physical footprint | `scripts/measure-idle-footprint.sh --bundle build/CleanNest.app --menubar-only --samples 6 --interval 10 --enforce-budget`: 6 kernel `ri_phys_footprint` samples at `0/11/21/32/42/53 s` = `36,081` / `32,129` / `32,001` / `32,113` / `32,001` / `32,001 KB`. Steady end `32,001 KB` (`31.3 MiB`), peak `36,081 KB` (`35.2 MiB`), well below `50 MiB` (`51,200 KB`) | `local-runtime` | **PASS `< 50 MiB`** |
| Light / dark UI captures | Four `2x` Retina demo captures exported locally outside the repo (`CLEANNEST_DEMO=1`, covering light read-only thermal panel, dark Pro autopilot panel, light Pro thermal settings, and dark fanless fail-closed settings) | `mock + local-runtime` | **CAPTURED** |

### 3.2 Explicitly Unexecuted / Deferred Items

| Boundary Item | Status | Notes |
| --- | --- | --- |
| Remote GitHub Actions CI | **未执行** | Local seal only; nothing was pushed and no PR was opened |
| Formal Developer ID (`NC33STD88A`) Universal 2 signing, Apple notarization, stapling, `verify_thermal_helper_bundle` & `CleanNestWidgets.appex` embedding | **未执行** | Ad-hoc signing validates bundle layout and entitlements, not Apple distribution trust |
| Live privileged `SMAppService.daemon` install + real hardware SMC fan-speed write & physical hand-back | **未执行** | Requires formal Developer ID signed bundle and physical fanned Mac approval in System Settings |
| Exhaustive manual GUI state matrix, live keyboard Tab focus & VoiceOver walkthrough | **未执行** | Demo screenshots are visual checkpoints, not a full accessibility walkthrough |
| 48-hour wall-clock soak, physical Intel Mac, battery-less/fanless hardware, clean macOS 14 install | **未执行** | Unchanged hardware acceptance boundaries |
