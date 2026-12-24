# CleanNest 0.19.2 (Build 85) Pre-Release Verification Dossier

- **Version / Build**: `0.19.2` (`85`) unified across all five distribution manifests (`Resources/Info.plist`, `Resources/CleanNestLoginItem-Info.plist`, `Resources/CleanNestScanner-Info.plist`, `Resources/CleanNestWidgets-Info.plist`, `Resources/CleanNestThermalHelper-Info.plist`) and `CleanNestVersion` (`Sources/CleanNestCore/Formatting.swift`).
- **Verification URL Contract**: `https://github.com/n9896027/CleanNest/blob/v0.19.2/docs/VERIFICATION-0.19.2.md`
- **License**: Dual-track distribution — repository source code under `GPL-3.0` (with Contributor License Agreement in `CLA.md`); optional offline `CN1` commercial license (`Founding Pro` / `Team Pack`) verified locally via Ed25519 with zero network calls unlocks Pro Workbench execution actions and on-demand fan-curve/thermal autopilot writes.
- **Release Scope**:
  1. **Flat Porcelain & Obsidian Visual Baseline Restored (`v0.18.1`)**: Removes `v0.19.0` pseudo-3D wafer/relief stages (`SpatialLuxury3DEngine`, `SpatialInstruments`, `ProMotionCharts`, `WindowMotion`, `MotionCircuitBreaker`, `MotionSeries`) and custom CoreGraphics frame-loop redraws, restores the flat `#F8F6F1` porcelain / `#08090D` obsidian visual system with native linear `ProgressView` indicators and flat storage relief cards, fixes dark-mode bordered button contrast (`.cnGlassButton()` on macOS 26+), removes remaining blue-violet gradient stops, and prunes 19 orphaned visual localization keys.
  2. **All `v0.19.0` Non-Visual Capabilities Retained**: Local model and Git worktree smart slimming, read-only storage accounting, MCP/rule-pack staging and cross-process transaction security hardening, off-main cleanup ledger serialization, and visibility-only telemetry sampling gates (`WindowVisibilityProbe` / `MotionEnvironment.allowsSampling`).
  3. **All `v0.19.1` Updater & Isolation Fixes Retained**: Hardened `.pkg` `preinstall`/`postinstall` graceful quit and console-user relaunch lifecycle, `0600` `active-write-lock.json` write-operation guard, default-on 24-hour automatic update checks with the standalone `AppUpdateWindowController` prompt (`Update Now` / `Remind Me Later` 24h / `Skip This Version`), and `InMemoryTestDefaults` zero-leak test isolation.
  4. **Installer Scripts Unchanged**: `scripts/installer/scripts/{common.sh,preinstall,postinstall}` and `scripts/build-installer.sh` are byte-identical to `v0.19.1` (`9d570427`); version and build values continue to be read dynamically from `Resources/Info.plist`.
- **Verification Date**: `2026-12-24`
- **Signing / Distribution Tier in This Dossier**: Local Universal 2 (`arm64` + `x86_64`) Release build and ad-hoc bundle verification (`CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release`). Remote GitHub Actions CI, formal Developer ID (`NC33STD88A`) signing, Apple notarization/stapling, and public distribution are **not executed** in this local pre-release freeze.

---

## 1. Deterministic Pre-Release Local Gates

| Gate | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| Static visual & color hygiene | `grep -rnE 'MotionCanvas\|motionMark\|InstrumentOptics\|InstrumentPanel\|StorageWaferStage\|InstrumentScene' Sources` and `grep -rnE '\.purple\|\.indigo\|violet\|repeatForever\(' Sources` | `static` | **PASS** (`0` matches for both assertions; `0` absolute home-directory paths in `git diff 9d570427`) |
| Debug build | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build` | `static` | **PASS** (`exit 0`, `0` errors in `7.93s`) |
| Dual-arch Release build (`arm64` + `x86_64`) | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build -c release --arch arm64 --arch x86_64` | `static` | **PASS** (`exit 0`, `0` errors in `155.95s`; `lipo -archs` verified `x86_64 arm64` across all 7 executables: `CleanNest`, `CleanNestCLI`, `CleanNestMCP`, `CleanNestLoginItem`, `CleanNestScanner`, `CleanNestThermalHelper`, `CleanNestWidgets`) |
| Full XCTest suite + `UserDefaults` leak guard | `defaults domains` snapshot before/after `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` | `unit-test` | **PASS** (`1,120` executed, `2` conditionally skipped, `0` failures in `209.07s`; `0` newly added `defaults domains`) |
| Cross-module self-test | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` | `unit-test` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| Dual-path strict trilingual audit | `swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` and `Sources/CleanNestCore --strict-source` | `static` | **PASS** (`catalog_entries=6955`, `zh-Hans=6955`, `en=6955`, `zh-Hant=6955`; `Sources/CleanNest` scanned `89` files, `Sources/CleanNestCore` scanned `122` files; `source_static_missing=0`, `source_dynamic_requires_review=0`, `en_cjk_leaks=0`) |
| Static accessibility audit | Compiled and executed `Tools/AccessibilityAudit.swift` against Xcode bundled `SwiftSyntax` / `SwiftParser` | `static` | **PASS** (`Scanned 89 files: Button=556 Canvas=4 Chart=2 Menu=4 Picker=29 Slider=2 Stepper=6 Toggle=42`; `0` findings) |
| Strict offscreen UI rendering matrix | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer python3 Tools/check-ui.py --strict` | `mock + local-runtime` | **PASS** (`216` renders across `zh-Hans`/`zh-Hant`/`en`, `2,346` key frames, `168` title contrast checks with min contrast `16.09`, `12` negative controls rejected including visible purple block, `0` HSV-positive renders, `0` render errors, `0` text risks, `0` static findings, `0` failures) |
| Release consistency & offline fixtures | `python3 -I scripts/release_checks.py livecheck` (synthetic `0.19.2`/`85` payload) + `python3 Tests/ReleaseFixtures/offline.py` + 5-plist consistency check | `static + unit-test` | **PASS** (`livecheck` emitted `0.19.2,85`; offline suite passed `gates OK`, `livecheck OK`, `archive OK`, `mirror OK`, `codesign_requirement OK`; all 5 `Info.plist` files match `0.19.2` / `85`) |
| Built CLI & GUI contract | Local ad-hoc Universal 2 `build/CleanNest.app` (`codesign --verify --deep --strict`, `verify_thermal_helper_layout`, `Helpers/cleannest version --json`, `MacOS/CleanNest --version`) | `local-runtime` | **PASS** (`cleannest version --json` returned `{"build":"85","product":"CleanNest","read_only":true,"version":"0.19.2"}`; `MacOS/CleanNest --version` exited `64` with `0` bytes on `stdout`) |

---

## 2. Isolated 60-Second Idle Benchmarks (Local Ad-Hoc Universal 2 Build 85)

Measured on the freshly assembled local ad-hoc Universal 2 `build/CleanNest.app` (`0.19.2` / Build `85`) with an isolated temporary `HOME` / `CFFIXED_USER_HOME` / `TMPDIR`, `-automaticUpdateChecksEnabled NO`, `-ApplePersistenceIgnoreState YES`, a 10-second settle window, and 60 seconds of `proc_pid_rusage(RUSAGE_INFO_V4)` sampling (without modifying or touching the installed `/Applications/CleanNest.app`).

| Mode | Elapsed | Avg CPU (%) | Quiet-Window Start | Quiet-Window Sample Peak | Quiet-Window Steady End | Lifetime Max (`ri_lifetime_max_phys_footprint`) | Slope | Target (`< 0.5%` CPU, `< 50 MiB` max) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Menu bar (`--menubar-only`) | `60.02s` | `0.2034%` | `31.19 MiB` | `31.28 MiB` (`32,033 KB`) | `30.75 MiB` (`31,489 KB`) | `33.86 MiB` (`34,673 KB`) | `-26.2 MiB/h` | **PASS** |
| Desktop three-card (`--menubar-only -desktopWidgetEnabled YES`) | `60.02s` | `0.2287%` | `30.99 MiB` | `31.34 MiB` (`32,097 KB`) | `30.95 MiB` (`31,697 KB`) | `33.39 MiB` (`34,193 KB`) | `-1.9 MiB/h` | **PASS** |
| Floating capsule (`--menubar-only -proFloatingHUDEnabled YES`) | `60.02s` | `0.1661%` | `30.77 MiB` | `31.19 MiB` (`31,937 KB`) | `30.72 MiB` (`31,457 KB`) | `32.72 MiB` (`33,505 KB`) | `-2.8 MiB/h` | **PASS** |

---

## 3. Explicitly Unexecuted / Deferred Items

| Boundary Item | Status | Notes |
| --- | --- | --- |
| Remote GitHub Actions CI, Pull Request & Git Tag | **Not executed** | Local release-sealing freeze only; no branch, tag, or PR has been pushed |
| Formal Developer ID (`NC33STD88A`) Universal 2 signing, Apple notarization, stapling, `CleanNestWidgets.appex` provisioning & public `.pkg` release | **Not executed** | Ad-hoc Universal 2 bundle checks verify layout, architecture, and runtime behavior, not Apple notarization trust |
| Live root `.pkg` upgrade over installed `v0.19.1` (`/Applications/CleanNest.app`) & live auto-update prompt end-to-end download/handoff | **Not executed** | Deferred to the signed/notarized distribution stage; `/Applications/CleanNest.app` remains untouched at `0.19.1` (Build `84`) |
| Manual full-matrix GUI walkthrough, live keyboard / VoiceOver audit, 48-hour wall-clock residency soak, physical Intel hardware, battery-less/fanless Mac, clean macOS 14 install | **Not executed** | Automated rendering (`check-ui.py --strict`) uses isolated demonstration data and does not replace manual accessibility or multi-hour hardware soak testing |
