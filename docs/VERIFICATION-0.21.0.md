# CleanNest 0.21.0 (Build 87) Pre-Release Verification Dossier

- **Version / Build**: `0.21.0` (`87`) unified across all five distribution manifests (`Resources/Info.plist`, `Resources/CleanNestLoginItem-Info.plist`, `Resources/CleanNestScanner-Info.plist`, `Resources/CleanNestWidgets-Info.plist`, `Resources/CleanNestThermalHelper-Info.plist`) and `CleanNestVersion` (`Sources/CleanNestCore/Formatting.swift`).
- **Verification URL Contract**: `https://github.com/n9896027/CleanNest/blob/v0.21.0/docs/VERIFICATION-0.21.0.md`
- **License**: Dual-track distribution — repository source code under `GPL-3.0` (with Contributor License Agreement in `CLA.md`); optional offline `CN1` commercial license (`Founding Pro` / `Team Pack`) verified locally via Ed25519 with zero network calls unlocks Pro Workbench execution actions, on-demand thermal autopilot/fan-curve writes, and persistent `Aurora` optical glass skin selection. All free scanning, cleanup, uninstall, Agent Worktree / local model slimming, read-only thermal telemetry, menu bar, and desktop lightweight cards remain 100% unlocked on `Classic`.
- **Release Scope**:
  1. **Single-Skeleton Dual-Skin Architecture (`CNVisualSkin` × `AppAppearancePreference`) & Fail-Closed Offline `CN1` Gate**: Introduces orthogonal `CNVisualSkin` (`.classic` high-contrast flat solid surfaces vs `.aurora` Obsidian Night / Warm Porcelain optical glass) across System / Light / Dark appearances, reactive 5-host environment propagation (`RootView`, `MenuBarMonitorPopover`, `LocalModelMenuBarPopover`, `DesktopWidgetHUD`, `ProFloatingHUD`), strictly in-memory unlicensed Aurora try-on preview (32pt non-modal preview banner, zero `UserDefaults` persistence), and a one-time non-modal notice for legacy pre-`0.21.0` unlicensed upgrades.
  2. **Strict Zero-Metal Hard Gate on `Classic`**: Refactors `CNMetalShaderCatalog` to strict lazy initialization with read-only diagnostic flag `hasInitializedMetalDevice`; under `Classic`, `MTLCreateSystemDefaultDevice()` is never called, `CNShaders.metallib` is never loaded, `LiveSurfaceGate` locks to `.frozen` (`0.00 FPS`), and `HealthCore` renders a crisp static 2D 60-tick dual-ring precision gauge. Exiting Aurora try-on unmounts `MTKView` and returns immediately to `0.00 FPS`.
  3. **Closure of Four `v0.20.0` Follow-Ups**:
     - Localized `AppStore.builtInEngineStatusText` (`"Built-in engine ready"` in English, `0` CJK characters on English Overview `THERMAL POWER`).
     - Refined English Overview ring subtitle to `"%d candidates · read-only, confirm first"` with `.minimumScaleFactor(0.82)` and `.allowsTightening(true)` across `HealthCore` and `ProModelVaultLensView` (`0` ellipsis truncation across `zh-Hans`, `en`, `zh-Hant`).
     - Added strictly in-memory `EphemeralSnapshotDefaults` plus `setFrameAutosaveName("")` / `isRestorable = false` window guards so snapshot, demo, and benchmark runs produce **0 bytes** of write-through to host `com.zone.cleannest` preferences (`defaults export` SHA-256 identical pre/post).
     - Refreshed `docs/images/readme/` gallery screenshots with `v0.21.0` dual-skin 2x Retina captures.
     - Polished `FloatingPillNav` (`.fixedSize(horizontal: true, vertical: false)` + `Text(verbatim:)` eliminating CJK tab truncation across all 6 tabs), expanded `MenuBarMonitorPopover` default height to `736pt` (`792pt` with update banner) with clean divider spacing so all 6 default monitor cards through Fan render with full bottom borders and zero peeking clip above the footer bar, and localized the Overview details disclosure bar (`"详情 · 执行台账与诊断"` / `"詳情 · 執行台賬與診斷"` / `"DETAILS · LEDGER & DIAGNOSTICS"`) while compacting Overview spacing when a top notice banner is visible.
  4. **Protected Updater & Installer Surface Preserved (`0 diff`)**: `Sources/CleanNest/AppUpdate*.swift`, `Sources/CleanNest/UpdateCheckView.swift`, and `scripts/installer/` have `0` lines changed relative to `origin/main` (`4d4af036d04b8ca289120f54702c57b5a4532475`).
- **Verification Date**: `2026-12-25`
- **Signing / Distribution Tier in This Dossier**: Local Release RC1 build (`CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release`), `CNShaders.metallib` compilation and bundle seal verification, real-window 2x Retina composite verification, and 7-mode 60-second isolated power/FPS/footprint benchmarks. Remote GitHub Actions CI, formal Developer ID signing, Apple notarization/stapling, Git tag/push, and public `.pkg`/R2/Homebrew/site distribution are **not executed** in this local RC1 stage.

---

## 1. Deterministic Pre-Release Local Gates

| Gate | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| Protected updater/installer diff check | `git diff origin/main -- 'Sources/CleanNest/AppUpdate*.swift' Sources/CleanNest/UpdateCheckView.swift scripts/installer/` | `static` | **PASS** (`0` lines changed) |
| Full XCTest suite + `UserDefaults` leak guard | `defaults domains` before/after `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` | `unit-test` | **PASS** (`1,146` executed, `2` conditionally skipped, `0` failures in `218.27s`; `589 -> 589` domains, `0` newly added; includes 7 new `DualSkinArchitectureTests` covering fail-closed gate, in-memory try-on, one-time upgrade notice, zero-Metal Classic lock, `EphemeralSnapshotDefaults`, and trilingual `FloatingPillNav` zero-truncation width guard) |
| Cross-module self-test | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` | `unit-test` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| Dual-path strict trilingual audit | `swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` and `Sources/CleanNestCore --strict-source` | `static` | **PASS** (`catalog_entries=7028`, `zh-Hans=7028`, `en=7028`, `zh-Hant=7028`; `Sources/CleanNest` `103` files, `Sources/CleanNestCore` `122` files; `source_static_missing=0`, `source_dynamic_requires_review=0`) |
| Static accessibility audit | Compiled and executed `Tools/AccessibilityAudit.swift` | `static` | **PASS** (`Scanned 90 files: Button=570 Canvas=4 Chart=3 Menu=4 Picker=14 Slider=2 Stepper=5 Toggle=41`; `0` findings) |
| Strict offscreen UI rendering matrix | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer python3 Tools/check-ui.py --strict` | `mock + local-runtime` | **PASS** (`216` renders across `zh-Hans`/`zh-Hant`/`en`, `1,878` key frames including 6-tab `FloatingPillNav` width assertions, `168` title contrast checks with min contrast `15.99`, `12` negative controls rejected, `0` HSV-positive renders, `0` render errors, `0` text risks, `0` static findings, `0` failures) |
| Offline release fixtures | `python3 Tests/ReleaseFixtures/offline.py` | `static + unit-test` | **PASS** (`gates OK`, `livecheck OK`, `archive OK`, `mirror OK`, `codesign_requirement OK`, `metallib OK`) |
| Release RC1 bundle seal & CLI contract | `CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release` + `codesign --verify --deep --strict` + `Contents/Helpers/cleannest version --json` | `local-runtime` | **PASS** (`valid on disk`, `satisfies its Designated Requirement`; CLI returned `{"build":"87","product":"CleanNest","read_only":true,"version":"0.21.0"}`; `CNShaders.metallib` SHA-256 `159a343559af2a23fd7c461b85c3f843761b772a3cb152e607f3e2ee199a696a`) |
| Real-window 2x Retina composite matrix & `cfprefsd` zero write-through | 12 real-window + transparent `NSPanel` captures (`2880×1800` 2x) with pixel/HSV/alpha/OCR audit + `defaults export com.zone.cleannest - \| shasum -a 256` before/after | `local-runtime` | **PASS** (`12/12` PNGs verified `2880×1800`, `0` HSV purple hits across all 12 images, `0` corner alpha / zero rectangular fog box on all transparent `NSPanel` captures, `0` CJK / `0` ellipsis on English Overview OCR, host `com.zone.cleannest` SHA-256 unchanged byte-for-byte) |

---

## 2. Independent 60-Second Seven-Mode Dual-Skin Power, FPS & Footprint Benchmarks (Release RC1 Build 87)

Measured on isolated Release RC1 binary (`/tmp/cleannest-v0210-rc1/CleanNest-v0210-RC1.app/Contents/MacOS/CleanNest`) with isolated `HOME`/`CFFIXED_USER_HOME`/`TMPDIR`, `MallocSpaceEfficient=1`, and in-memory `EphemeralSnapshotDefaults` (host `com.zone.cleannest` SHA-256 identical pre/post: `f4ea2927dbbc562f4e8dd1ffd40ec8b3624812d148f98d809f2c43c08bf7fb9c`). Installed `/Applications/CleanNest.app` (`0.20.0` / Build `86`) remained untouched.

| Mode | Skin | Duration | Measured FPS | `metalDeviceInitialized` | Avg CPU | Steady End Footprint | Verification Highlights | Budget & Result |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1. Menu bar resident idle (`--menubar-only`) | `classic` | `60.70s` | `0.00 FPS` | `false` | `0.000%` | `20.00 MiB` (avg RSS `82.56 MiB`) | `renderedFrameDelta=0` | `< 0.30%` CPU, `< 50 MiB` — **PASS** |
| 2. Desktop three lightweight cards (`desktop-widgets-visible`) | `classic` | `60.00s` | `0.00 FPS` | `false` | `0.036%` | `22.50 MiB` (max `41.69 MiB`) | `onscreenPanelCount=3`, `renderedFrameDelta=0` | `>= 3` panels, `0.00 FPS`, zero Metal — **PASS** |
| 3. Desktop telemetry capsule (`capsule-visible`) | `classic` | `60.00s` | `0.00 FPS` | `false` | `0.072%` | `18.83 MiB` (max `38.06 MiB`) | `onscreenPanelCount=1`, `renderedFrameDelta=0` | `>= 1` panel, `0.00 FPS`, zero Metal — **PASS** |
| 4. Main window Overview foreground idle (`classic-overview-idle`) | `classic` | `60.00s` | `0.00 FPS` | `false` | `0.062%` | `36.97 MiB` (max `307.22 MiB`) | `lastFrameNonBlank=true`, `renderedFrameDelta=0` | `0.00 FPS`, zero Metal, `< 0.30%` CPU — **PASS** |
| 5. Main window Overview foreground live (`mtkview-live`) | `aurora` | `60.00s` | `20.68 FPS` | `true` | `2.116%` | `226.28 MiB` (max `519.11 MiB`) | `renderedFrameDelta=1,241`, `metalShaderLoaded=true`, `lastFrameNonBlank=true` | `< 3.0%` CPU, live Metal — **PASS** |
| 6. Main window Overview resigned frozen post-2s grace (`mtkview-frozen`) | `aurora` | `60.00s` | `0.00 FPS` | `true` | `0.075%` | `65.94 MiB` (max `521.06 MiB`) | `resignGraceVerified=true`, `renderedFrameDelta=0`, `lastFrameNonBlank=true` | `0.00 FPS`, `< 0.20%` CPU — **PASS** |
| 7. Aurora try-on exit back to Classic (`aurora-tryon-exit-to-classic`) | `aurora -> classic` | `60.00s` | `0.00 FPS` | `true` (warm-up) | `0.061%` | `44.52 MiB` (down from `~226 MiB`) | `preExitRenderedFrames=34`, post-exit `renderedFrameDelta=0`, `resignGraceVerified=true` | Immediate `0.00 FPS` on exit — **PASS** |

---

## 3. Explicitly Unexecuted / Deferred Items (Stage 2 Release Only)

| Boundary Item | Status | Notes |
| --- | --- | --- |
| Remote GitHub Actions CI, `git push`, Pull Request, Git Tag | **Not executed** | Local RC1 freeze only; branch `feat/v0.21.0-dual-skin` stays local |
| Formal Developer ID signing, Apple notarization, stapling, Universal 2 `.pkg` distribution, R2 mirror, Homebrew tap, website deployment | **Not executed** | Deferred to Stage 2 signed release pipeline; local ad-hoc RC1 validates layout, Metal shader sealing, dual-skin runtime, and power budgets, not Apple notarization trust |
| Live `.pkg` upgrade over `/Applications/CleanNest.app` (`0.20.0` / Build `86`) | **Not executed** | Active `/Applications/CleanNest.app` was preserved untouched (`mtime` and version verified unchanged) |
| Manual VoiceOver / full-keyboard walkthrough, 48-hour wall-clock soak, physical Intel Mac / fanless Mac matrix | **Not executed** | Automated rendering and 60-second isolated benchmarks do not replace multi-day physical hardware soak testing |
