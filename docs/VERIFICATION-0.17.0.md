# CleanNest 0.17.0 (Build 80) Pre-Release Verification Dossier

- **Version / Build**: `0.17.0` (`80`) across all five distribution manifests (`Resources/Info.plist`, `Resources/CleanNestLoginItem-Info.plist`, `Resources/CleanNestScanner-Info.plist`, `Resources/CleanNestWidgets-Info.plist`, `Resources/CleanNestThermalHelper-Info.plist`) and `CleanNestVersion` (`Sources/CleanNestCore/Formatting.swift`)
- **License**: Dual-track distribution — repository source code under `GPL-3.0` (with Contributor License Agreement in `CLA.md`); optional offline `CN1` commercial license (`Founding Pro` / `Team Pack`) verified locally via Ed25519 with zero network calls unlocks Pro Cockpit execution actions and on-demand fan-curve/thermal autopilot writes
- **Release Scope**: Independent primary **Pro Cockpit (`⌘6`)** with live preview-before-unlock local telemetry and inline offline `CN1` activation; **LLM Turbo** memory reclamation (`3B–120B` fit projection, orphan agent & idle GUI app selection, crash-safe `0600` journal, and unconditional license-free session restore); zero-privilege Apple Silicon DRAM bandwidth probe (`SiliconBandwidthProbe`), read-only `iogpu.wired_limit_mb` brick guardrail, and always-on-top floating holographic capsule HUD (`ProFloatingHUDController`, destroyed at `0 FPS` when off); interactive **APFS Radial Space Lens** with lossless `clonefile(2)` streaming SHA-256 model weight deduplication (`APFSModelCoWDeduplicator`) and user-mode Time Machine directory exclusion; **Unattended Autopilot & Circuit Breaker** (low-frequency hourly check, reversible Trash-first cold cache policy, orphan reaping); **16:9 privacy-redacted AI Rig Card** (`2×` Retina PNG export & clipboard copy), 7-day ADE/storage weekly report export, **Team Policy Pack** compliance audit (`Team Pack`-gated batch apply), menu-bar Pro tactical strip, and defense-in-depth hardening
- **Verification Date**: `2026-12-20`
- **Signing / Distribution Tier in This Dossier**: Local ad-hoc (`CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release`). Remote GitHub Actions CI, formal Developer ID (`NC33STD88A`) Universal 2 signing, Apple notarization/stapling, and public distribution are **未执行** at this local pre-release seal.

---

## 1. Deterministic Pre-Release Local Gates

| Gate | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| Release build (`arm64`) | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build -c release --arch arm64` | `static` | **PASS** (`exit 0`, `0` errors, `0` warnings) |
| Intel `x86_64` test-build | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build --arch x86_64 --build-tests` | `static` | **PASS** (`exit 0`, `0` errors; single toolchain deprecation note for `x86_64` on SDK macOS 27.3) |
| Full unit test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` | `unit-test` | **PASS** (`865` executed, `2` conditionally skipped, `0` failures). Includes `ProSuiteEngineTests` (`33` tests covering offline `CN1` gating, APFS `clonefile(2)` + dual `lstat` TOCTOU + `modelID`-only active model protection, unconditional Turbo restore + `WorkspaceAppLaunchDriver` symlink/Bundle ID validation, `ProPrivacyRedactor` compressed IPv6 & short-hostname JSON schema safety, localized Team Policy compliance formatting & humanized weekly report tokens/hours, `WiredVRAMGuardProbe`, `SiliconBandwidthProbe`, `ProAutopilotAndPolicyService`, and `ProValueLedgerStore`) plus updated `AppLifecyclePolicyTests` and `FeatureNavigationTests` |
| Cross-module self-test | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` | `unit-test` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| 3-locale strict source audit | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` | `static` | **PASS** (`catalog_entries=5041`, `zh-Hans=5041`, `en=5041`, `zh-Hant=5041`, `source_static_missing=0`, `source_dynamic_requires_review=0`) |
| Local ad-hoc release bundle | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release` | `local-runtime` | **PASS** (`build/CleanNest.app`, `CleanNestScanner.xpc`, `CleanNestLoginItem.app`, `Helpers/cleannest`, `MacOS/CleanNestMCP`, `Helpers/CleanNestThermalHelper` pass `codesign --verify`; `CleanNestWidgets.appex` skipped without Developer ID provisioning profiles) |
| Thermal helper bundle layout & entitlements | `source scripts/check-thermal-helper-bundle.sh && verify_thermal_helper_layout build/CleanNest.app && verify_thermal_helper_entitlements ...` | `local-runtime` | **PASS** (`com.zone.cleannest.thermal-helper.plist` mode `644`, `KeepAlive.SuccessfulExit=false`, `CleanNestThermalHelper` mode `755`, embedded `__info_plist`, zero helper entitlements, clean app entitlements) |
| Menu-bar-only resident footprint | `scripts/measure-idle-footprint.sh --bundle build/CleanNest.app --menubar-only --samples 6 --interval 10 --enforce-budget` | `local-runtime` | **PASS `< 50 MiB`** (`ri_phys_footprint`: start `35,649 KB` / `34.8 MiB`, steady end `31,425 KB` / `30.7 MiB`, peak `35,649 KB` / `34.8 MiB`) |

---

## 2. Security, Privacy & Recovery Invariants Verified

| Invariant | Definition | Proving Coverage | Evidence Tier | Status |
| --- | --- | --- | --- | --- |
| **P1 Offline `CN1` & Tier Separation** | Cold-start `bootstrap()` loads local `ProLicenseGate` and `ProValueLedgerStore` in `< 1 ms` with zero network/XPC; `Founding Pro` unlocks all single-machine Pro actions while rejecting `Team Pack`-only batch policy apply; inline Pro Cockpit activation stays bidirectionally synced with Settings | `ProLicenseGate`, `AppStore+ProCockpit`, `AppStore+ThermalLicense`, `ProSuiteEngineTests` | `unit-test + local-runtime` | **PASS** |
| **P2 Unconditional Turbo Restore & Bundle Guard** | LLM Turbo persists a `0600` `O_NOFOLLOW` restore journal before graceful `NSRunningApplication.terminate()`, refuses protected/active inference apps, never requires a license to restore, and verifies non-symlink `lstat` + exact `CFBundleIdentifier` before relaunch | `LLMTurboCoordinator`, `WorkspaceAppLaunchDriver`, `ProSuiteEngineTests` | `unit-test` | **PASS** |
| **P3 Lossless APFS `clonefile(2)` & Active-Model Guard** | Enforces same APFS volume, `st_nlink == 1`, `>= 1 MiB`, quiescent `mtime`, active model path + `modelID`-only protection, full 1 MiB streaming SHA-256 equality, `fchmodat(0o0777, AT_SYMLINK_NOFOLLOW)`, and pre-rename dual `lstat` TOCTOU recheck on both canonical and duplicate files | `APFSModelCoWDeduplicator`, `AIModelVaultScanner`, `ProSuiteEngineTests` | `unit-test` | **PASS** |
| **P4 Reversible Autopilot & Zero-Leak Exports** | Unattended Autopilot recycles only allowlisted expired cold build caches via user-scoped `TrashService` (`optedInWorkspaceRoots`) and logs to `CleanupExecutionLedger`; `ProPrivacyRedactor` redacts user paths, hostnames, IPv4, multi-segment compressed IPv6 (`fd00::1:2`), and tokens prior to JSON encoding so short hostnames cannot corrupt JSON keys | `ProAutopilotAndPolicyService`, `ProPrivacyRedactor`, `ProWeeklyReportBuilder`, `ProSuiteEngineTests` | `unit-test` | **PASS** |
| **P5 Zero-FPS, Cache Release & Read-Only Isolation** | `--menubar-only` never pre-scans the model vault or constructs the floating HUD; leaving `.proCockpit` or hiding the main window releases heavy space-lens/plan caches and calls `relieveAllocatorPressure()`; `Canvas` lens and HUD obey `ThermalHostProbe` + `ThermalMotionPolicy.shouldAnimate`; `Helpers/cleannest` and `MacOS/CleanNestMCP` contain zero write symbols | `AppLifecyclePolicy`, `AppLifecyclePolicyTests`, `ProModelVaultLensView`, `ProFloatingHUD`, `nm`/`strings` probes | `unit-test + local-runtime` | **PASS** |

---

## 3. Bundled Artifact Probes & Visual Review Evidence

### 3.1 Executed Local Probes

| Verification Item | Observed Output | Evidence Tier | Result |
| --- | --- | --- | --- |
| Built CLI version | `build/CleanNest.app/Contents/Helpers/cleannest version --json` returned `{"build":"80","product":"CleanNest","read_only":true,"version":"0.17.0"}`; plain output: `CleanNest 0.17.0 (Build 80)` | `local-runtime` | **PASS** |
| GUI `--version` fail-fast | `build/CleanNest.app/Contents/MacOS/CleanNest --version` exited `64`, `stdout` `0` bytes, `stderr` redirects to `/Applications/CleanNest.app/Contents/Helpers/cleannest` | `local-runtime` | **PASS** |
| Zero write-symbol linkage | `nm -gU` and `strings` matches for `CleanNestMutation`, `CleanNestThermalContract`, `SMCFanControl`, `ThermalHelperClient` are `0` / `0` on both `Helpers/cleannest` and `MacOS/CleanNestMCP` (positive control `MacOS/CleanNest`: `1,475` / `24`) | `local-runtime` | **PASS** |
| Bundled `CleanNestMCP` stdio smoke | `initialize` + `notifications/initialized` + `tools/list` + `tools/call cleannest.server_status`: `exit 0`, `stderr` `0` bytes, `3` responses, `tools/list` count `17`, `server_status.version = "0.17.0"`, `build = "80"`, `tool_count = 17` | `local-runtime` | **PASS** |
| Menu-bar-only physical footprint | `scripts/measure-idle-footprint.sh --bundle build/CleanNest.app --menubar-only --samples 6 --interval 10 --enforce-budget`: 6 kernel `ri_phys_footprint` samples at `0/10/21/31/41/52 s` = `35,649` / `31,585` / `31,505` / `31,569` / `31,489` / `31,425 KB`. Steady end `31,425 KB` (`30.7 MiB`), peak `35,649 KB` (`34.8 MiB`), well below `50 MiB` (`51,200 KB`) | `local-runtime` | **PASS `< 50 MiB`** |
| Light / dark UI captures | Round-3 `2×` Retina demo captures (`2720×1800`, `CLEANNEST_DEMO=1`) exported locally outside the repo covering light unlicensed live preview (`CN1.` placeholder contrast), dark APFS radial model vault lens + copy-on-write legend, scrolled duplicate-weights card & redacted duplicate copy paths (`CLEANNEST_SNAPSHOT_PRO_TAB=vault_duplicates`, zero clipping), light Autopilot integer-tick watermark & Toggle contrast, dark strict 16:9 AI Rig Card (same-dimension power detail & tightened footer rhythm), and light 7-day weekly report + localized Team Policy Pack compliance view (`CLEANNEST_SNAPSHOT_PRO_TAB=report_policy`) | `mock + local-runtime` | **CAPTURED & REVIEWED** |

### 3.2 Explicitly Unexecuted / Deferred Items

| Boundary Item | Status | Notes |
| --- | --- | --- |
| Remote GitHub Actions CI | **未执行** | Local seal only; nothing was pushed and no PR was opened |
| Formal Developer ID (`NC33STD88A`) Universal 2 signing, Apple notarization, stapling, `verify_thermal_helper_bundle` & `CleanNestWidgets.appex` embedding | **未执行** | Ad-hoc signing validates bundle layout and entitlements, not Apple distribution trust |
| Live privileged `SMAppService.daemon` install + real hardware SMC fan-speed write & live `NSSavePanel` / `NSOpenPanel` walkthrough | **未执行** | Requires formal Developer ID signed bundle and physical interactive walkthrough |
| Exhaustive manual GUI state matrix, live keyboard Tab focus & VoiceOver walkthrough across all 3 locales | **未执行** | Demo screenshots are visual checkpoints, not a full accessibility walkthrough |
| 48-hour wall-clock soak, physical Intel Mac, battery-less/fanless hardware, clean macOS 14 install | **未执行** | Unchanged hardware acceptance boundaries |
