# CleanNest 0.18.1 (Build 82) Pre-Release Verification Dossier

- **Version / Build**: `0.18.1` (`82`) across all five distribution manifests (`Resources/Info.plist`, `Resources/CleanNestLoginItem-Info.plist`, `Resources/CleanNestScanner-Info.plist`, `Resources/CleanNestWidgets-Info.plist`, `Resources/CleanNestThermalHelper-Info.plist`) and `CleanNestVersion` (`Sources/CleanNestCore/Formatting.swift`)
- **License**: Dual-track distribution — repository source code under `GPL-3.0` (with Contributor License Agreement in `CLA.md`); optional offline `CN1` commercial license (`Founding Pro` / `Team Pack`) verified locally via Ed25519 with zero network calls unlocks Pro Workbench execution actions and on-demand fan-curve/thermal autopilot writes
- **Release Scope**:
  1. **Floating Telemetry Capsule HUD Hotfix (P0)**: Eliminates the main-thread 100%+ CPU self-excited redraw loop in `v0.18.0` by removing redundant `@Published` broadcasting on `AppStore.telemetryVisibilityCoordinator`, adding equality short-circuiting in `TelemetrySurfaceVisibilityCoordinator.setVisibility(_:for:)` and `AppStore.updateTelemetrySurfaceVisibility(_:for:)`, deduplicating unchanged `(visible, occlusion)` broadcasts inside `ThermalHostProbe.ProbeView` without unconditional `updateNSView` rescheduling, and moving `activeLocalModelDescriptors` computation off `View.body` onto a background task with equality-deduplicated in-memory caching.
  2. **Graceful Upgrade Relaunch Closure**: Preserves notarized `.pkg` distribution while locking `BundleIsRelocatable=false` (`scripts/installer/component.plist`), adding an aggregated 15-category active write-operation exit/installer mutex (`hasActiveDestructiveOrWriteOperation`), idempotent `shutdownForTermination()` with `SIGTERM` `DispatchSourceSignal` handling and `applicationShouldTerminate(_:)` confirmation, atomic `0600` `O_NOFOLLOW` short-lived `relaunch-intent.json` beacons (30-minute TTL), build-number comparison within identical semantic versions, stale `.pkg`/beacon cleanup on up-to-date launch/check, a lightweight silent menu bar update banner for `--menubar-only`, and hardened `0755` `preinstall`/`postinstall` scripts that gracefully stop `/Applications/CleanNest.app`, refresh `CleanNestThermalHelper`, and relaunch as the console user in the original mode without ever popping the GUI on silent CLI installs.
- **V0.19 Phase 2 Motion Gate**: Remains **locked** (no Phase 2 motion expansion unlocked in `0.18.1`).
- **Verification Date**: `2026-12-22`
- **Signing / Distribution Tier in This Dossier**: Local ad-hoc (`CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release`) plus unsigned `.pkg` structure verification. Remote GitHub Actions CI, formal Developer ID (`NC33STD88A`) Universal 2 signing, Apple notarization/stapling, and public distribution are **未执行** at this local pre-release seal.

---

## 1. Deterministic Pre-Release Local Gates

| Gate | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| Release build (`arm64`) | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build -c release --arch arm64` | `static` | **PASS** (`exit 0`, `0` errors across all targets in `166.83s`) |
| Intel `x86_64` release build | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build -c release --triple x86_64-apple-macosx14.0` | `static` | **PASS** (`exit 0`, `0` errors across all targets in `163.45s`) |
| Full unit test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` | `unit-test` | **PASS** (`935` executed, `2` conditionally skipped, `0` failures). Includes new `FloatingHUDPerformanceRegressionTests` (`4` tests), `UpgradeLifecycleClosureTests` (`7` tests), `InstallerScriptsSandboxTests` (`7` tests), and updated `ReleaseScriptTests` (`5` tests validating `--component-plist`, `--scripts`, and expanded `relocatable="false"`) |
| Cross-module self-test | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` | `unit-test` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| 3-locale strict source audit | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` and `Sources/CleanNestCore/ProCapabilityEngines.swift --strict-source` | `static` | **PASS** (`catalog_entries=5460`, `zh-Hans=5460`, `en=5460`, `zh-Hant=5460`, `source_static_missing=0`, `source_dynamic_requires_review=0`, `en_cjk_leaks=0`) |
| Local ad-hoc release bundle | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release` | `local-runtime` | **PASS** (`build/CleanNest.app`, `CleanNestScanner.xpc`, `CleanNestLoginItem.app`, `Helpers/cleannest`, `MacOS/CleanNestMCP`, `Helpers/CleanNestThermalHelper` pass `codesign --verify`) |
| Thermal helper bundle layout | `source scripts/check-thermal-helper-bundle.sh && verify_thermal_helper_layout build/CleanNest.app` | `local-runtime` | **PASS** (`exit 0`) |
| Menu-bar-only resident footprint | `./scripts/measure-idle-footprint.sh --bundle build/CleanNest.app --menubar-only --samples 6 --interval 10 --enforce-budget` | `local-runtime` | **PASS `< 50 MiB`** (`ri_phys_footprint`: start/peak `39,169 KB` / `38.3 MiB`, steady end `34,737 KB` / `33.9 MiB`) |
| Live floating capsule HUD CPU & `sample` probe | Launch release `build/CleanNest.app/Contents/MacOS/CleanNest -proFloatingHUDEnabled YES`, verify `layer=3` onscreen capsule (`312×60`), quiet settle 18s + `sample <PID> 3` + `SIGTERM` exit check | `local-runtime` | **PASS** (18s cumulative CPU delta `0.28s` = `1.56%` avg; `sample` main thread `2,468 / 2,469` (`99.96%`) idle in `mach_msg2_trap`; `0` hits for `ProFloatingCapsuleHUDView`, `ThermalHostProbe`, `updateTelemetrySurfaceVisibility`, `ActiveLocalModelMatcher`, `resolvingSymlinksInPath`; `SIGTERM` exited cleanly within `0.4s`) |
| Unsigned `.pkg` expansion & script contract | `pkgbuild --component-plist scripts/installer/component.plist --scripts ...` + `productbuild` + `pkgutil --expand` (temporary directory cleaned after check) | `local-runtime` | **PASS** (`PackageInfo` contains `relocatable="false"` and `install-location="/Applications"`; `Scripts/preinstall` (`0755`, `6,324 B`) and `Scripts/postinstall` (`0755`, `13,800 B`) match repository sources byte-for-byte) |

---

## 2. Architecture, Security & Upgrade Lifecycle Invariants Verified

| Invariant | Definition | Proving Coverage | Evidence Tier | Status |
| --- | --- | --- | --- | --- |
| **HUD Zero Self-Excited Redraw** | Repeated identical `updateTelemetrySurfaceVisibility` calls emit `0` `objectWillChange` events; `ThermalHostProbe.ProbeView` deduplicates unchanged `(visible, occlusion)` tuples and never reschedules on unchanged `updateNSView`; `activeLocalModelDescriptors` reads O(1) memory cache updated asynchronously with equality dedup | `FloatingHUDPerformanceRegressionTests`, live `ps` + `sample` probe | `unit-test + local-runtime` | **PASS** |
| **15-Category Write-Op Guard** | `hasActiveDestructiveOrWriteOperation` blocks installer launch and prompts on manual quit during active cleanup, restore, eject, Pro actions, background autopilot writes, space advisor actions, local model storage/start-stop, incomplete uninstall, container/simulator actions, agent recovery/native dev cleanup, system maintenance, orphan/process/broken-item cleanup, and in-flight thermal writes; never blocks idle, saved turbo journals, completed uninstalls, steady fan curves, or updater states | `UpgradeLifecycleClosureTests` | `unit-test` | **PASS** |
| **Fail-Closed Relaunch Beacon & Build Check** | `relaunch-intent.json` is written atomically inside `0700` `Updates` with `O_NOFOLLOW | O_EXCL` (`0600`), 30-minute TTL validation, symlink rejection, and cleanup on `NSWorkspace.open` failure or up-to-date launch/check; `AppUpdatePolicy` compares numeric build within identical semver while remaining backward-compatible when build is absent | `UpgradeLifecycleClosureTests`, `AppUpdateTests` | `unit-test` | **PASS** |
| **Installer Script Privilege & Symlink Safety** | Root-executed `preinstall`/`postinstall` hardcode `/Applications/CleanNest.app` and `root`-owned `0700` state paths, never `source`/`eval` state files, never dereference user directories as `root` (beacon validation drops privileges to console user using native `/usr/bin/plutil` + `stat`), preserve `window` vs `--menubar-only` relaunch mode, refresh `CleanNestThermalHelper` via `launchctl kill SIGTERM`, and never pop GUI on silent CLI installs | `InstallerScriptsSandboxTests`, `ReleaseScriptTests`, `pkgutil --expand` | `unit-test + local-runtime` | **PASS** |
| **Built CLI & GUI Contract** | `Helpers/cleannest version --json` returns `{"build":"82","product":"CleanNest","read_only":true,"version":"0.18.1"}`; `MacOS/CleanNest --version` exits `64` with `0` bytes on `stdout` | Direct bundle execution | `local-runtime` | **PASS** |

---

## 3. Explicitly Unexecuted / Deferred Items

| Boundary Item | Status | Notes |
| --- | --- | --- |
| Remote GitHub Actions CI & Pull Request | **未执行** | Local freeze only; nothing pushed and no PR created prior to independent read-only review |
| Formal Developer ID (`NC33STD88A`) Universal 2 signing, Apple notarization, stapling, `verify_thermal_helper_bundle` & `CleanNestWidgets.appex` embedding | **未执行** | Ad-hoc signing and unsigned `.pkg` expansion validate bundle/installer structure, not Apple notarization trust |
| Root-privileged live `installer -pkg` end-to-end upgrade over `/Applications/CleanNest.app` with active `CleanNestThermalHelper` SMC hand-back | **未执行** | Verified offline via non-root sandbox tests and `pkgutil --expand`; live root `.pkg` upgrade requires signed/notarized installer |
| 48-hour wall-clock soak, physical Intel Mac, battery-less/fanless hardware, clean macOS 14 install | **未执行** | Unchanged hardware acceptance boundaries |
