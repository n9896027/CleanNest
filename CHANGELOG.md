# 更新记录

本项目采用 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/) 的结构，并按语义化版本思路记录用户可见变化。

## [Unreleased]

## [0.23.0] - 2026-12-31

### Added

- **Agent-Native control plane for personal AI collaboration (`22` MCP tools: `17` free read-only + `5` Pro tokenized control tools)**:
  - Preserved all **17** permanently free read-only MCP tools and added **5** Pro tokenized tools (`cleannest.pro_discover_candidates`, `cleannest.pro_submit_plan`, `cleannest.pro_plan_status`, `cleannest.pro_undo_transaction`, `cleannest.pro_manage_preferences`) while keeping `CleanNestMCP` and `CleanNestCLI` strictly free of `CleanNestMutation` linkage.
  - Enforced a zero-path / zero-PID tool schema with regex-validated short-lived HMAC tokens (`^cand_[a-z0-9_]+_[0-9a-f]{24}$`, 15-minute TTL) bound to live `(st_dev, st_ino, mtime_ns, allocated_bytes)` or 5-tuple process identities, transported over a `0700`/`0600` local Unix Domain Socket (`autopilot.sock`) authenticated before the first byte via `LOCAL_PEERCRED` / `LOCAL_PEERPID` / `LOCAL_PEERTOKEN` and kernel `SecCodeCheckValidity` (`Identifier=com.zone.cleannest.mcp`).
  - Added tiered execution gates: opt-in Tier 0 safe domains move directly to the macOS Trash (or defer when locked) and Tier 1 high-impact domains require explicit approval in a native desktop confirmation card displaying each action's AI rationale (`10–280` chars), recovery guarantees, and one-click persistent keep/shield controls; every execution returns three-metric APFS reconciliation receipts (`trashed_allocated_bytes`, `immediate_apfs_free_delta_bytes`, `apfs_purgeable_and_snapshots_note`).
  - Added an exit-triggered deferred cleanup queue (`0600` persistence, 7-day TTL, exclusive claim across concurrent passes, zero polling via `NSWorkspace` / `DispatchSource` process-exit monitoring, re-checking inode and `lsof == 0` after settle delay), a monotonic cross-AI protection shield ledger (MCP can only add shields or raise retention days; weakening requires the CleanNest GUI), and permanently license-exempt transactional in-place Trash undo (`cleannest.pro_undo_transaction`).
  - Expanded guided MCP client onboarding to **10 clients** (Claude Desktop, Cursor, Windsurf, Claude Code, Codex, Gemini CLI, Zed, Antigravity, OpenCode, Orca) with redacted diff previews, `0600` timestamped backups, and TOCTOU verification, alongside **4 skill directory** symlink installers shipping the bundled **`781`-byte** `cleannest-autopilot` `SKILL.md` (`172`-byte frontmatter).
- **Free core perception & MCP protocol calibration**:
  - Upgraded MCP protocol negotiation to support `2026-07-28`, `2025-11-25`, `2025-06-18`, `2025-03-26`, and `2024-11-05` with deterministic `YYYY-MM-DD` date fallback, and added `fresh: boolean` plus automatic `lstat` liveness and TTL freshness validation across snapshot-backed read-only tools (`disk_evidence`, `cleanup_preview`, `local_models`, `system_data_summary`).
  - Added live/dead storage awareness for **7** high-impact AI developer directories (Orca sessions, Codex sessions, retired MLX KV caches, `uv`, `pnpm` store hard-link split, Homebrew installed-formula downloads, and Hugging Face Hub orphaned/stale-revision blobs).
  - Hardened `code_sign_clone` scanning with `lsof` active-lock splitting (fail-closed when open-file inspection fails), propagated orphan classification downward across orphan process trees from orphaned parents/hosts, and aligned `toolchains` protection rules consistently across scanner and advisor modules.

### Changed

- **Unified release version & symmetric signing verification**:
  - Bumped all five distribution manifests (`Resources/Info.plist`, `Resources/CleanNestLoginItem-Info.plist`, `Resources/CleanNestScanner-Info.plist`, `Resources/CleanNestWidgets-Info.plist`, `Resources/CleanNestThermalHelper-Info.plist`) and `CleanNestVersion` (`Sources/CleanNestCore/Formatting.swift`) to **`0.23.0` (Build `89`)**.
  - Pinned `CleanNestMCP` code-signing identifier to `com.zone.cleannest.mcp` in `build.sh` and added symmetric `CleanNestMCP` `codesign` + `Identifier=com.zone.cleannest.mcp` verification across both assembled `.app` bundles and expanded `.pkg` payloads in `scripts/verify-release-candidate.sh` (covered by `Tests/ReleaseFixtures/offline.py`).
  - Refactored deferred-queue cancel-before-execute race coverage in `AgentNativeProSecurityAndExecutionTests` from fixed sleep windows to deterministic `CheckedContinuation` synchronization barriers.

### Retained

- **Protected updater & installer surface unchanged (`0 diff`)**:
  - Preserved `Sources/CleanNest/AppUpdate*.swift`, `Sources/CleanNest/UpdateCheckView.swift`, `scripts/build-installer.sh`, and `scripts/installer/` byte-identical to `v0.22.0`.

### Verification

- Local Build 89 verification executed **1,217 XCTest tests** (`0` failures, `2` conditionally skipped) with **0 newly added `defaults domains`**, including `10/10` consecutive green runs of `AgentNativeProSecurityAndExecutionTests` (`25` tests/run); `swift build` and `-warn-long-expression-type-checking=50` passed with `0` warnings / `0` errors; `CleanNestSelfTest` passed; `python3 Tests/ReleaseFixtures/offline.py` passed (`gates`, `livecheck`, `archive`, `mirror`, `codesign_requirement`, `metallib` + `.app`/`.pkg` `CleanNestMCP` identifier guards); dual-path strict trilingual localization audits (`Sources/CleanNest` 113 files and `Sources/CleanNestCore` 125 files) reported **7,336 catalog entries per language** (`source_static_missing=0`, `source_dynamic_requires_review=0`, `en` CJK leaks `0`); static accessibility audit reported **0 findings** across 94 files; `Tools/check-ui.py --strict` passed **216 renders / 1,852 key frames** (`168` title contrast checks, min `16.21`, `24` Cosmic renders with `0.0000%` cool-cyan share, `0` HSV-positive renders, `0` render errors, `0` text risks, `0` static findings); and local Release Build 89 verified `CleanNestMCP` `Identifier=com.zone.cleannest.mcp`, bundled `SKILL.md` (`781` bytes, `172`-byte frontmatter), `cleannest version --json` (`0.23.0` / `89`), and `CNShaders.metallib` (`100,946` bytes, `PlatformMajor: 14, PlatformMinor: 0`). See `docs/VERIFICATION-0.23.0.md`.

## [0.22.0] - 2026-12-27

### Added

- **Three-tier skin architecture (`Classic` / `Aurora` / `Cosmic Sovereign`) with expanded free default**:
  - Graduated `Aurora` (`#06070B` obsidian night / `#F8F6F1` warm porcelain multi-layer optical glass, previously Pro-only in `0.21.0`) to the **free default** alongside **`Classic`** (flat high-contrast zero-Metal, `0.00 FPS`), letting all users switch freely between `Aurora` and `Classic` while keeping every scanning, cleanup, uninstall, Agent worktree/model slimming, read-only thermal telemetry, menu bar, and desktop card capability 100% unlocked.
  - Introduced the Pro-exclusive third flagship skin **`Cosmic Sovereign`** (unlocked permanently via offline Ed25519 `CN1` license — `$19` Founding Pro / `$79` Team Pack, one-time purchase with zero cloud accounts; unlicensed users can live-preview strictly in memory with zero `UserDefaults` write-through).
- **Hardware zero-copy 1600p 10-bit HEVC cinema plate engine for `Cosmic Sovereign`**:
  - Added the `AVAssetReader` + `VTDecompressionSession` + `CVMetalTextureCache` pure-compute Metal composite pipeline (`CosmicPlateReaderLoop`, `CosmicAerialEngine`, `CosmicAerialView`, `CosmicPlateCatalog`) driving a bundled **`33.6 MB`** (`32.05 MiB` / `33,610,957 bytes`) `2560×1600` `30fps` `10-bit HEVC (hvc1)` B-frame-free seamless 12.0s breaching-whale accretion cinema master (`Resources/CosmicPlates/cosmic_gargantua_1600p.mp4`), with a reserved offline fail-closed 4K expansion slot (`预留` / `Reserved` / `預留`, zero background network calls).
  - Paired the stage with a warm-obsidian minimalist copper-gold glass console that automatically locks desktop floating panels to deep-obsidian high contrast (`16.22:1–18.71:1`) even under macOS Light appearance, while `LiveSurfaceGate` instantaneously freezes background windows to `0.00 FPS` on a latched private frame and destroys the hardware video decoder.
- **Standalone offline reference baking tool & expanded regression coverage**:
  - Added an offline Keplerian accretion-disk Metal reference baking tool for look-development calibration, `CosmicAerialPlateTests` (`24/24` tests covering `hvc1` metadata, B-frame-free monotonic PTS, seamless boundary RMSE, OLED pure-black zenith decode, terminal fuse recovery, and `33.6 MB` UI size formatting), and `HoverParallaxRemovalTests` (`4/4` tests).

### Changed

- **Rock-steady zero-sway hover interactions across all skins**:
  - Removed pointer-driven backdrop UV parallax shift, whole-window `onContinuousHover` tracking, magnetic `FloatingPillNav` icon displacement, and chasing radial neon card sweeps across all skins, replacing them with calm in-place static hover states (`0` horizontal/vertical displacement, `0` 3D tilt).
- **Event-horizon umbra masking & decimal storage formatting**:
  - Masked `interactionStardust` with `umbraMask` in both `cosmicAerialFragment` and `cosmicAerialCompute` (`Sources/CleanNest/Shaders/CNShaders.metal`) so interactive stardust motes never intrude into the pure-black event horizon core.
  - Formatted the bundled cinema plate size using macOS decimal megabytes (`33.6 MB`) in `CosmicPlateCatalog` and updated the offline 4K expansion row badge to trilingual `"预留"` / `"Reserved"` / `"預留"`.

### Retained

- **All protected updater & installer safeguards unchanged (`0 diff`)**:
  - Preserved `Sources/CleanNest/AppUpdate*.swift`, `Sources/CleanNest/UpdateCheckView.swift`, and `scripts/installer/` byte-identical to `v0.21.0`.

### Verification

- Local Build 88 verification executed **1,178 XCTest tests** (`0` failures, `2` conditionally skipped, including `CosmicAerialPlateTests` `24/24`, `DualSkinArchitectureTests` `10/10`, and `HoverParallaxRemovalTests` `4/4`) with **0 newly added `defaults domains`**, `swift build` and `-warn-long-expression-type-checking=50` passed with `0` warnings / `0` errors, `CleanNestSelfTest` passed, dual-path strict localization audits (`Sources/CleanNest` and `Sources/CleanNestCore`) reported **7,137 catalog entries per language** (`source_static_missing=0`, `source_dynamic_requires_review=0`, `en` CJK leaks `0`), static accessibility audit reported **0 findings** across 90 files, `Tools/check-ui.py --strict` passed **216 renders / 1,854 key frames** (`168` title contrast checks, min `16.21`, `24` Cosmic renders with `0.0000%` cool-cyan share, `0` HSV-positive renders, `0` render errors, `0` text risks, `0` static findings, unknown hyphenated route fail-closed `exit(64)`), `Tests/ReleaseFixtures/offline.py` passed, and `CNShaders.metallib` (`100,946` bytes, SHA-256 `421a4fa43aa8318d40272aa9eedee78b60c1dad5b7a854a921b8ea1f2002a0d7`) verified `PlatformMajor: 14, PlatformMinor: 0`.
- Independent 60-second four-mode isolated benchmarks on Build 88 with the locked `33.6 MB` (`32.05 MiB` / `33,610,957 bytes`, SHA-256 `f3673e32b5af8cf7ec1f7902529903771ed3e4fc95d2d985de060fe4227f8cc6`) plate recorded: `Classic` Overview idle **0.041% CPU / 36.00 MiB steady / 0.00 FPS / zero Metal / zero decoder**; `Cosmic Sovereign` live 1600p 10-bit HEVC **3.209% CPU / 30.35 FPS / 226.81 MiB steady / 1,821 live YUV binds**; `Cosmic Sovereign` resigned frozen post-2s grace **0.036% CPU / 0.00 FPS / 64.33 MiB steady / 0 active decoders**; and `Cosmic Sovereign` try-on exit back to `Classic` **0.044% CPU / 0.00 FPS / 38.89 MiB steady / 0 active decoders**, with `0`-byte write-through to host `com.zone.cleannest` preferences. See `docs/VERIFICATION-0.22.0.md`.

## [0.21.0] - 2026-12-25

### Added

- **Single-skeleton dual-skin architecture (`CNVisualSkin` × `AppAppearancePreference`) & fail-closed offline `CN1` gate**:
  - Introduced orthogonal `CNVisualSkin` (`.classic` high-contrast flat solid surfaces vs `.aurora` Obsidian Night Aurora / Warm Porcelain optical glass) across System, Light, and Dark appearances, with reactive live propagation across all five hosts (`RootView`, `MenuBarMonitorPopover`, `LocalModelMenuBarPopover`, `DesktopWidgetHUD`, `ProFloatingHUD`).
  - Made `Classic` the free, zero-compromise default with 100% of existing scanning, cleanup, uninstall, Agent worktree/model slimming, read-only thermal telemetry, menu bar, and desktop card features unlocked; gated persistent `Aurora` selection behind the offline Ed25519 `CN1` license (`Founding Pro` / `Team Pack`, auto-switching on first activation) while allowing unlicensed users to preview `Aurora` live strictly in memory (`isAuroraPreviewActive`, zero `UserDefaults` persistence) with a 32pt non-modal try-on bar.
  - Added a one-time non-modal notice for legacy pre-`0.21.0` unlicensed upgrades distinguishing existing users from fresh installs and licensed Pro users.
- **Strict zero-Metal hard gate on `Classic`**:
  - Refactored `CNMetalShaderCatalog` to strict lazy initialization with read-only diagnostic flag `hasInitializedMetalDevice`; under `Classic`, `MTLCreateSystemDefaultDevice()` is never called, `CNShaders.metallib` is never loaded, `LiveSurfaceGate` locks to `.frozen` (`0.00 FPS`), and `HealthCore` renders a crisp static 2D 60-tick dual-ring gauge. Exiting `Aurora` try-on tears down `MTKView` and returns immediately to `0.00 FPS`.
- **In-memory `EphemeralSnapshotDefaults` preference isolation**:
  - Added strictly in-memory `EphemeralSnapshotDefaults` plus `setFrameAutosaveName("")` / `isRestorable = false` guards so snapshot, demo, and benchmark sessions produce `0` bytes of write-through to host `com.zone.cleannest` preferences.

### Fixed

- **English Overview `THERMAL POWER` CJK leak & ring subtitle breathing room**:
  - Localized `AppStore.builtInEngineStatusText` (`"Built-in engine ready"` in English, `0` CJK characters) and refined the Overview ring subtitle (`"%d candidates · read-only, confirm first"`) with `-0.5pt` optical sizing, horizontal inner breathing margin, and `.allowsTightening(true)` (`0` ellipsis across all three locales).
- **Bottom navigation truncation, menu bar monitor popover alignment & Settings right-alignment**:
  - Fixed CJK `FloatingPillNav` tab truncation via `Text(verbatim:)` + `.fixedSize(horizontal: true, vertical: false)` with trilingual width unit tests and UI snapshot assertions.
  - Expanded `MenuBarMonitorPopover` default height to `736pt` (`792pt` with update banner) with clean post-metrics divider padding so all 6 default metric cards through Fan render with complete bottom borders and zero peeking artifacts.
  - Right-aligned both skin and appearance segmented controls in `SettingsView`'s Appearance card using non-scrolling `CNSegmentedFilterBar` inside `ViewThatFits`, localized the Overview details disclosure bar across all three locales, and refreshed `docs/images/readme/` gallery screenshots.

### Retained

- **All protected updater & installer safeguards unchanged (`0 diff`)**:
  - Preserved `Sources/CleanNest/AppUpdate*.swift`, `Sources/CleanNest/UpdateCheckView.swift`, and `scripts/installer/` byte-identical to `v0.20.0`.

### Verification

- Local Build 87 verification executed **1,148 XCTest tests** (`0` failures, `2` conditionally skipped, including 9 `DualSkinArchitectureTests`) with **0 newly added `defaults domains`**, `CleanNestSelfTest` passed, dual-path strict localization audits (`Sources/CleanNest` and `Sources/CleanNestCore`) reported **7,028 catalog entries per language** (`source_static_missing=0`, `source_dynamic_requires_review=0`, `en_cjk_leaks=0`), static accessibility audit reported **0 findings** across 90 files, `Tools/check-ui.py --strict` passed **216 renders / 1,854 key frames** (`168` title contrast checks, min `15.99`, `0` HSV-positive renders, `0` render errors, `0` text risks, `0` static findings), and `Tests/ReleaseFixtures/offline.py` passed (`0.21.0, 87`).
- Independent 60-second seven-mode dual-skin benchmarks on the isolated Build 87 bundle recorded: `Classic` `--menubar-only` **0.000% CPU / 20.00 MiB steady / 0.00 FPS / zero Metal**; `Classic` desktop three cards (`3` on-screen panels) **0.036% CPU / 22.50 MiB / 0.00 FPS / zero Metal**; `Classic` telemetry capsule (`1` on-screen panel) **0.072% CPU / 18.83 MiB / 0.00 FPS / zero Metal**; `Classic` Overview foreground idle **0.062% CPU / 36.97 MiB / 0.00 FPS / zero Metal**; `Aurora` foreground live **2.116% CPU / 20.68 FPS / 226.28 MiB**; `Aurora` resigned frozen post-2s grace **0.075% CPU / 0.00 FPS / 65.94 MiB**; and try-on exit back to `Classic` **0.061% CPU / 0.00 FPS / 44.52 MiB**, with `0`-byte write-through to host `com.zone.cleannest` preferences. See `docs/VERIFICATION-0.21.0.md`.

## [0.20.0] - 2026-12-24

### Added

- **Obsidian Night Aurora & Warm Porcelain multi-layer optical glass interface**:
  - Introduced the unified `L0` canvas / `L1` optical stage / `L2` floating HUD token and surface system (`CNSurfaceTokens`, `SceneBackdrop`, `SpotlightBorder`, `CNMotion`) across dark Obsidian Night Aurora and light Warm Porcelain themes, with physical top-chrome clearance and zero-overlap pinned sub-tabs across all workspaces.
- **Native Metal `MTKView` Compute Aurora core & `LiveSurfaceGate` freeze gating**:
  - Added pre-compiled Metal compute and render shaders (`Sources/CleanNest/Shaders/CNShaders.metal` compiled into `Contents/Resources/CNShaders.metallib` during Universal 2 bundling and sealed by `codesign`) powering the `HealthCore` overview instrument at ~20 FPS while foreground-active, with seamless Core Animation fallback when Metal is unavailable.
  - Added `LiveSurfaceGate` dual-state motion and GPU power gating: foreground active windows run live, while resigning focus transitions cleanly through a 2-second grace period to a strict `0.00 FPS` frozen state that preserves the last rendered non-blank frame; occlusion, minimization, menu-bar-only mode, Low Power Mode, serious/critical thermal state, and Reduce Motion freeze immediately with zero grace delay.
- **Unified 5-type optical interaction controls & micro-interactions**:
  - Standardized primary, secondary, destructive, pill, and icon controls (`CNOpticalControls`), spring-based floating pill navigation (`FloatingPillNav`), live `ActivityIsland` status pill, liquid `HoldToConfirmButton`, depth-stacked `ToastStack`, and `LiveAreaChart`.
- **Pro diagnostic spotlight stage, APFS optical radial space lens & compact resident HUDs**:
  - Rebuilt the Pro diagnostic spotlight stage and APFS optical radial space lens (`ProModelVaultLensView`, `ProCapabilitiesViews`) for both Obsidian Night Aurora and Warm Porcelain themes.
  - Redesigned dual menu bar popovers (`MenuBarMonitor`, `LocalModelMenuBar`) and desktop three lightweight cards (`DesktopWidgetHUD`) using pure SwiftUI continuous-squircle optical glass to eliminate rectangular `NSPanel` backdrop bleed, and upgraded the desktop telemetry capsule (`ProFloatingHUD`) with dynamic adaptive zero-ellipsis sizing and multi-display clamped non-activating dragging.

### Retained

- **All `v0.19.1` installer upgrade & updater safeguards unchanged (`0 diff`)**:
  - Preserved `Sources/CleanNest/AppStore*.swift`, `scripts/installer/`, `Sources/CleanNestCore/AppUpdate*.swift`, `Sources/CleanNest/UpdateCheckView.swift`, and `Sources/CleanNest/AppUpdateWindowController.swift` byte-identical to `v0.19.2`, keeping hardened `.pkg` graceful quit/relaunch lifecycle, `0600` `active-write-lock.json` write guards, and standalone 24-hour update prompts intact.

### Verification

- Local Build 86 verification executed **1,139 XCTest tests** (`0` failures, `2` conditionally skipped, including `LiveSurfaceGateTests`, `ContinuousAnimationGateTests`, `ProFloatingCapsuleDragTests`, and `ReleaseScriptTests` `CNShaders.metallib` + `.pkg` payload regression) with **0 newly added `defaults domains`**, `CleanNestSelfTest` passed, dual-path strict localization audits (`Sources/CleanNest` and `Sources/CleanNestCore`) reported **7,005 catalog entries per language** (`source_static_missing=0`, `source_dynamic_requires_review=0`, `en_cjk_leaks=0`), static accessibility audit reported **0 findings** across 89 files, and `Tools/check-ui.py --strict` passed **216 renders / 3,246 key frames** (`168` title contrast checks, min `16.21`, `0` HSV-positive renders, `0` render errors, `0` text risks, `0` static findings).
- Universal 2 (`arm64` + `x86_64`) Release build succeeded across all 7 executables (`0` errors); `Contents/Resources/CNShaders.metallib` (`37,289` bytes, compiled with `-mmacosx-version-min=14.0`, verified `MTLB 1.2.7` / `PlatformMajor: 14` via `xcrun metal-readobj`) was verified across assembled `.app`, unpacked `.zip`, `pkgutil --expand-full` `.pkg` payload, and a 1-byte tamper negative control rejected by `codesign --verify --deep --strict`.
- Independent 60-second six-mode benchmarks on the isolated Universal 2 Build 86 bundle recorded: `--menubar-only` **0.1336% CPU / 20.13 MiB steady (21.63 MiB lifetime max, 82.04 MiB RSS) / 0.00 FPS**; desktop three lightweight cards (`onscreenPanelCount=3` verified via `CGWindowListCopyWindowInfo`) **0.058% CPU / 27.45 MiB steady (46.74 MiB max, 100.68 MiB RSS) / 0.00 FPS**; telemetry capsule visible idle (`onscreenPanelCount=1` verified) **0.067% CPU / 19.03 MiB steady (38.25 MiB max, 85.76 MiB RSS) / 0.00 FPS**; telemetry capsule hidden (`onscreenPanelCount=0`) **0.071% CPU / 19.28 MiB steady / 0.00 FPS**; native `MTKView` foreground live **2.274% CPU / 20.68 FPS / 227.16 MiB steady** (non-blank); and native `MTKView` resigned frozen post-2s grace **0.074% CPU / 0.00 FPS / 64.42 MiB steady** (2s grace verified, last frame preserved non-blank). See `docs/VERIFICATION-0.20.0.md`.

## [0.19.2] - 2026-12-24

### Changed

- **Restored lightweight flat porcelain & obsidian visual baseline (`v0.18.1`)**:
  - Removed the `v0.19.0` pseudo-3D wafer/relief stages (`SpatialLuxury3DEngine`, `SpatialInstruments`, `ProMotionCharts`, `WindowMotion`, `MotionCircuitBreaker`, `MotionSeries`) and custom CoreGraphics frame-loop redraws in favor of the lightweight flat porcelain (`#F8F6F1`) and obsidian (`#08090D`) presentation with native linear `ProgressView` indicators and flat storage relief cards, reducing idle memory footprint and redraw overhead.
  - Fixed dark-mode bordered button text contrast (including `.cnGlassButton()` on macOS 26+) and cleared remaining blue-violet gradient stops across allocation bars and chrome surfaces.
  - Pruned 19 orphaned visual localization keys from `Resources/Localizable.xcstrings` and aligned the offscreen UI snapshot suite, accessibility audit, and regression tests with the flat visual system.

### Retained

- **All `v0.19.0` non-visual architecture, security, and low-power improvements**:
  - Local model and Git worktree smart slimming, read-only storage stage accounting, nested toolchain/cache deduplication, and active-model protection.
  - Hardened update verification, rule-pack staging and cross-process transaction recovery, and MCP/CLI security boundaries.
  - Off-main cleanup ledger serialization and lightweight visibility-only telemetry sampling gates (`WindowVisibilityProbe` / `MotionEnvironment.allowsSampling`).
- **All `v0.19.1` installer upgrade and test-isolation fixes**:
  - Hardened `.pkg` `preinstall`/`postinstall` graceful quit and console-user relaunch lifecycle without `sudo -n` assumptions, plus `0600` `active-write-lock.json` coordination to protect active cleanup, uninstall, recovery, and maintenance tasks.
  - Default-on 24-hour automatic update checks with the lazily allocated standalone update prompt window (`AppUpdateWindowController`: **Update Now** / **Remind Me Later** 24h / **Skip This Version**) across main-window, desktop-widget, and `--menubar-only` modes.
  - Strictly in-memory test preference defaults (`InMemoryTestDefaults`) ensuring zero persistent `UserDefaults` domain leaks during test execution.

### Verification

- Local Build 85 verification executed **1,120 XCTest tests** (`0` failures, `2` conditionally skipped) with **0 newly added `defaults domains`**, `CleanNestSelfTest` passed, dual-path strict localization audits (`Sources/CleanNest` and `Sources/CleanNestCore`) reported **6,955 catalog entries per language** (`source_static_missing=0`, `source_dynamic_requires_review=0`, `en_cjk_leaks=0`), static accessibility audit reported **0 findings** across 89 files, and `Tools/check-ui.py --strict` passed **216 renders / 2,346 key frames** (168 title contrast checks, min `16.09`, **0 HSV-positive renders**, **0 render errors**, **0 text risks**, **0 static findings**).
- Universal 2 (`arm64` + `x86_64`) Release build succeeded across all 7 executables (`0` errors). Isolated 60-second quiet-window physical footprint measurements on the local ad-hoc Universal 2 Build 85 bundle recorded **0.2034% CPU / 31.28 MiB sample peak / 30.75 MiB end / 33.86 MiB lifetime max** for `--menubar-only`, **0.2287% CPU / 31.34 MiB sample peak / 30.95 MiB end / 33.39 MiB lifetime max** for desktop three-card mode, and **0.1661% CPU / 31.19 MiB sample peak / 30.72 MiB end / 32.72 MiB lifetime max** for the floating capsule (all strictly `< 0.5%` CPU and `< 50 MiB`). See `docs/VERIFICATION-0.19.2.md`.

## [0.19.1] - 2026-12-23

### Fixed

- **Installer upgrade lifecycle (`PKInstallErrorDomain Code=112`)**:
  - Removed fragile `sudo -n` assumptions from installer `preinstall` and `postinstall` scripts, using native console-session user switching and full `[CleanNest preinstall]` / `[CleanNest postinstall]` logging directly into `/var/log/install.log`.
  - Added layered graceful quit handling in `preinstall` (short AppKit terminate attempt followed by kernel-level `SIGTERM`, plus targeted fallback only when a verified `relaunch-intent.json` matches the live source PID and no active write lock is present) so running older versions—including sessions with an open update modal sheet—exit reliably during upgrade.
  - Added short-lived `active-write-lock.json` coordination between the app and `preinstall` so direct `.pkg` upgrades refuse to interrupt active cleanup, uninstall, recovery, or maintenance work and display a clear user-facing notice.
  - Updated the in-app installer handoff flow to verify the signed package, flush persistent state, open macOS Installer, and gracefully quit the running session automatically after a confirmed launch (`Quit & Open Installer`), while preserving manual `⌘Q` write-operation confirmation guards and dismissing any attached sheets during `SIGTERM` shutdown.
- **Test preference domain isolation**:
  - Replaced persistent `UserDefaults(suiteName:)` test suites with strictly in-memory defaults and proper `AppStore` teardown so running `swift test` and offscreen UI snapshot probes creates zero residual preference domains under `~/Library/Preferences/`.

### Added

- **Mainstream automatic update prompts across all launch modes**:
  - Enabled automatic update manifest checks by default when unset (every 24 hours with a 15-second startup delay and cross-version refresh; silent on transient network errors; never auto-downloads or auto-installs).
  - Replaced the main-window modal `.sheet` updater with a lightweight standalone, lazily allocated update window (`AppUpdateWindowController`, released on close, `0 fps` idle) showing current-to-target version transition, scrollable release highlights, inline download/SHA-256/Developer ID Installer/Gatekeeper verification status, and standard **Update Now**, **Remind Me Later** (24-hour cooldown), and **Skip This Version** actions.
  - Covered main-window, desktop-widget, and `--menubar-only` sessions uniformly: desktop-widget sessions show the standalone prompt when idle (deferring during active write operations), while `--menubar-only` sessions surface a prominent menu bar update banner plus native system notification without prematurely suppressing future prompts.

### Verification

- Local Build 84 verification executed **1,163 XCTest tests** (`0` failures, `2` skipped) with **0 added `defaults domains`**, `CleanNestSelfTest` passed, dual-path strict localization audits reported **6,974 catalog entries per language** (`source_static_missing=0`, `source_dynamic_requires_review=0`), and `Tools/check-ui.py --strict` passed **300 renders / 2,586 key frames** with **0 HSV-positive renders**, **0 render errors**, **0 text risks**, and **0 static accessibility findings**.
- Universal 2 (`arm64` + `x86_64`) signed and notarized `--menubar-only` 60-second quiet-window physical footprint peaked at **32.91 MiB** (`33,697 KB`, end `32.00 MiB`, slope `-51.8 MB/h`, strictly `< 50 MiB`).

## [0.19.0] - 2026-12-23

- Added a native perspective storage stage with orthogonal readouts, bounded interactive lift, brushed-metal optical shading, model protection, worktree cache review, versioned toolchain recommendations, and read-only source-prevention guidance.
- Added nested toolchain metadata handling, parent and child cache de-duplication, and case-insensitive model command matching including shell launch arguments.
- Added offline regression coverage for generated cache metadata, sensitive nested files, shell launch agents, model shields, and overlapping storage paths.

### Verification

- Local Build 83 verification executed **1,155 XCTest tests**, with **2 skipped** and **0 failures**. `CleanNestSelfTest` passed, both strict localization audits reported **6,955 catalog entries per language** with `source_static_missing=0` and `source_dynamic_requires_review=0`, and the strict UI matrix rendered **300 cases** and **2,586 key frames** with **0 HSV-positive renders**, **0 render errors**, **0 text risks**, and **0 static findings**.
- The 60-second quiet-window measurements were **0.1994% CPU / 30.2490 MiB peak** for menu bar, **0.2215% CPU / 43.5463 MiB peak** for desktop three-card, and **0.0487% CPU / 15.9696 MiB peak** for the floating capsule.


## [0.18.1] - 2026-12-22

> 桌面悬浮遥测胶囊低 CPU 热修与更新安装后自动退旧启新闭环版：彻底切断 `v0.18.0` 桌面悬浮遥测胶囊 HUD 主线程自激重绘死循环并异步缓存活跃本地模型描述符；同时在保留公证 `.pkg` 分发的前提下落地「更新安装后自动优雅退旧、刷新温控守护并按原形态降权启新」闭环，补齐 15 类活跃写操作防打断互斥门禁、同语义版本 Build 号比较、残留 `.pkg` 自动清理与 `--menubar-only` 菜单栏静默更新提示入口。全套 5 份清单与内部版本源统一为 `0.18.1`（Build `82`）。

### Fixed

- **切断悬浮遥测胶囊 HUD 主线程 100%+ CPU 自激重绘死循环（P0）**：
  - 为 `TelemetrySurfaceVisibilityCoordinator.setVisibility(_:for:)` 与 `AppStore.updateTelemetrySurfaceVisibility(_:for:)` 增加严格判等短路，并移除 `AppStore.telemetryVisibilityCoordinator` 上无 SwiftUI 视图直接订阅的冗余 `@Published`，状态未变时触发 `0` 次 `objectWillChange`；
  - `ThermalHostProbe.ProbeView` 缓存最近已发布的 `(visible, occlusion)` 状态，状态未变时不重复回调且 `updateNSView` 不再在每次父视图重绘时无条件排队调度；
  - 将 `activeLocalModelDescriptors` 移出 `View.body` 主线程同步触盘路径，改为 `AppStore` 内存缓存并随 `localModelRuntimeSnapshot` 在后台异步计算、判等去重后回写主线程。实机开启悬浮胶囊（`layer=3`，`312×60`）静置 18 秒采样累计 CPU 仅 `0.28s`（均约 `1.56%`），3 秒 `sample` 主线程 `99.96%` 空闲于 `mach_msg2_trap`，热路径符号命中全部归零。

### Added

- **更新安装后自动退旧启新与应用侧安全门禁**：
  - 在 `AppStore` 聚合 15 类活跃写操作/破坏性任务为 `hasActiveDestructiveOrWriteOperation`（排除更新器自身与常驻只读/稳态配置防误拦）：打开安装器前自动拦截并展示三语提示，通过门禁后先刷盘关键状态再写入 `0600` `O_NOFOLLOW` 短效 `relaunch-intent.json`（30 分钟 TTL，打开失败立即清理）；
  - `CleanNestAppDelegate` 补齐 `SIGTERM` `DispatchSourceSignal` 优雅退出与 `applicationShouldTerminate(_:)` 活跃写操作确认护栏，配合幂等 `shutdownForTermination()` 归还 SMC 温控并保存历史状态；
  - `AppUpdatePolicy` 支持同语义版本下的 Build 号比较（缺 Build 时 100% 向后兼容）；启动或检查更新处于最新态时自动安全清理 `~/Library/Caches/CleanNest/Updates/` 下的已安装/过期 `.pkg` 与过期信标；
  - 为 `--menubar-only` 静默常驻模式在菜单栏弹出面板顶部新增轻量三语新版本横幅，解决主窗未挂载时自动更新弹窗被吞的问题。
- **锁定 `/Applications` 防重定位与安全 `preinstall`/`postinstall` 脚本**：
  - `scripts/build-installer.sh` 接入 `scripts/installer/component.plist`（锁定 `BundleIsRelocatable=false`、`BundleHasStrictIdentifier=true`、`BundleOverwriteAction=upgrade`）与 `0755` 的 `preinstall`/`postinstall` 脚本，并内建 `pkgutil --expand` 结构自检；
  - `preinstall` 精确匹配 `/Applications/CleanNest.app/Contents/MacOS/CleanNest` PID 与原运行形态（窗口 / `--menubar-only`）并经 `SIGTERM` 有界等待优雅退出；`postinstall` 刷新运行中的 `CleanNestThermalHelper`，仅在安装前旧进程正在运行或降权以控制台用户身份（不以 `root` 解引用用户目录、原生 `plutil` 校验防 CLT/TCC 弹窗）核验到有效 TTL 信标时，通过 `launchctl asuser` + `sudo -n -u` 降权按原形态启新；首次命令行安装（如 `brew install --cask`）静默不弹窗。

### Verification

- 本机发版前本地门禁（`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`，不冒充远端 CI、正式 Developer ID 签名或 Apple 公证）：`swift build -c release --arch arm64` 与 `swift build -c release --triple x86_64-apple-macosx14.0` 均 **0 错误**；全量 XCTest **935 项执行，0 失败，2 项按条件跳过**；`CleanNestSelfTest` 通过；三语严格源码审计 **5,460** 键（`source_static_missing=0`、`source_dynamic_requires_review=0`、英文 `0` 汉字泄漏）。本地 ad-hoc `./build.sh release`、`verify_thermal_helper_layout`、`Helpers/cleannest version --json`（`0.18.1` / `82` / `read_only: true`）、`MacOS/CleanNest --version`（退出码 `64` / `stdout` `0` B）与无签名 `.pkg` `pkgutil --expand`（`relocatable="false"`、`Scripts/{preinstall,postinstall}` `0755` 字节一致）全部通过；`--menubar-only` 6 轮 `ri_phys_footprint` 实测稳态末值 **33.9 MiB（34,737 KB）**、峰值 **38.3 MiB（39,169 KB）**（`< 50 MiB`）；实机开启悬浮胶囊 HUD 静置 18 秒均 CPU `1.56%`、主线程 `99.96%` 休眠且 `SIGTERM` `0.4s` 内优雅退出。详见 `docs/VERIFICATION-0.18.1.md`。

## [0.18.0] - 2026-12-21

> 架构收敛、Pro 工作台上移整合与四大分析引擎版：将主窗口 18 个分散入口收敛为 **6 工作区 / 13 个可路由页面**（首页 → 常驻 **Pro 工作台 `⌘6`** → 空间 → 运行 → 系统 → 底部 **6 分区设置 `⌘,`**），在 100% 保留旧路由、快捷键与快照兼容的基础上完成三大高频任务合页、子页面扁平化、跨页交互与自然公开命名统一，并在 Pro 工作台整合温控管理与 **模型装载预算、多助手并发排查、持续负载对比、同卷空间计划** 四大确定性新能力。全套 5 份清单与内部版本源统一为 `0.18.0`（Build `81`）。

### Added

- **Pro 工作台上移常驻与四大确定性分析/编排能力**：
  - 将 **Pro 工作台（`⌘6`）** 常驻首页紧下方，顶栏一行展示真实本机机会或运行中任务（无样本时诚实显示「查看可用功能」，绝不虚构数字），离线 `CN1` 许可入口收至右上角按需展开，恢复上次会话与交还系统温控永不依赖购买；
  - **性能与温控**整合原算力腾退与原设置页温控分区，同屏呈现内存腾退计划（明确区分「全部候选」与「本次选择」）、热功耗实时读数、SMC 调速资格、一键交还控制与按需展开的高级风扇曲线（无风扇机型仅提供只读功耗与降负载建议）；
  - **模型装载预算（`ModelLoadBudgetPlanner`）**：按目标模型档位、上下文长度与并发实例数只读对比「保留现状 / 缩短上下文 / 减少并发 / 退出所选应用」四种方案的内存需求区间与缺口，缺模型参数时诚实标示无法估计且实测前后差与预测值分列；
  - **多助手并发排查（`MultiAssistantConcurrencyAuditor`）**：按宿主、Worktree、监听端口与采样时间关联多助手资源账单，共享模型服务只计一次、未知归属不强配、不读对话也不自动中断活跃任务，给出只读错峰建议；
  - **持续负载对比（`SustainedLoadComparator`）**：对比同一工作负载两段等长时间窗内的频率、温度、功耗与波动，缺传感器、负载不一致或采样缺口时明确标示「不可比较」，绝不从频率推算词元吞吐；
  - **同卷空间计划（`SameVolumeModelSpacePlanner`）**：在「模型空间」首屏先列同卷重复权重组与检查点计划（圆环透镜退作选组辅助定位），遇到非 APFS、跨卷、文件变动、占用中或账本不可写立即 Fail-Closed 停止，回执无需续费永久可读。

### Changed & Polished

- **主窗口 6 工作区 / 13 页面与三组合页重组**：
  - **首页（总览 + 记录与恢复）**：总览在压力变化时首行仅置顶最紧急且可处理的一件事（附检测时间戳并按事件标识去重抑制），正常态清爽双卡；「记录与恢复」接入统一历史聚合器串联清理账本、维护凭据、活动与自动管理回执，仅仍有可恢复对象时显示放回按钮；
  - **空间（清理空间 + 磁盘浏览 + 应用卸载 + 开发工具）**：清理空间同页切换「推荐 / 全部项目 / 清理偏好」且切模式保留手选草稿、清空筛选与清空选择分离、附右侧依据检查器；磁盘浏览将系统数据收为顶部可直达范围与并排影响检查器；应用卸载收口已安装与卸载残留并配备固定底栏操作条与确认前清单展开；开发工具整合容器与模拟器及原生工具缓存；
  - **运行（进程与端口 + 本地模型 + AI 助手）**：进程与端口合页联动展示后台进程与监听端口/分支检查器；AI 助手改为并排同屏选范围并展示活跃锁原因与可恢复大小，切换助手自动清空未执行勾选；
  - **系统（系统状态 + 体检与修复）**：系统状态吸收设备硬件寿命详情并支持总览告警一次直达带时间游标的异常快照详情（快照已清理时诚实解释缺失）；体检与修复合入电脑体检与系统修复，先只读预检再独立确认并将 PID 对比写入回执；
  - **设置 8→6 分区收敛与 `⌘K` 精确直达**：收敛为常规与更新、菜单栏与桌面（收拢桌面卡片与独立本地模型状态栏图标，停用保留卡片选择）、扫描与隐私、AI 分析（返回保留未保存输入）、历史数据、命令行与 MCP；`⌘K` 精确路由至全部 13 页面、Pro 四子页与设置六区，回车严格只导航。
- **跨页交互一致、同源右键菜单与三语本地化**：统一全界面公开自然命名与旧词/英文别名搜索，统一「更多操作」菜单与右键上下文菜单同源动作集与禁用原因，磁盘聚合行明确不批量操作整组；English、简体中文、繁體中文 String Catalog 扩展至 **5,454** 键，UI 与 Pro 核心分析引擎双目录严格源码审计零缺失、零待复审。版本号统一为 `0.18.0`（Build `81`）。

### Verification

- 本机发版前本地门禁（`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`，不冒充远端 CI、正式 Developer ID 签名或 Apple 公证）：`swift build -c release --arch arm64` 与 `swift build -c release --triple x86_64-apple-macosx14.0` 均 **0 错误**；全量 XCTest **917 项执行，0 失败，2 项按条件跳过**；`CleanNestSelfTest` 通过；三语严格源码审计 **5,454** 键（UI 与 Pro 分析引擎均 `source_static_missing=0`、`source_dynamic_requires_review=0`）。本地 ad-hoc `./build.sh release` 与 `Scripts/check-thermal-helper-bundle.sh` 校验通过，`Helpers/cleannest version --json` 为 `0.18.0` / `81`，`MacOS/CleanNest --version` 退出码 `64` 且 `stdout` 为 0 字节，CLI/MCP 零写入符号，`CleanNestMCP` 17 工具 stdio 握手通过；`--menubar-only` 6 轮 `ri_phys_footprint` 实测稳态末值 **33.5 MiB（34,273 KB）**、峰值 **41.1 MiB（42,129 KB）**，满足 `< 50 MiB` 门禁。详见 `docs/VERIFICATION-0.18.0.md`。

## [0.17.0] - 2026-12-20

> 旗舰 Pro 驾驶舱与本地 AI 算力加速套件版：新增独立一级工作区 **`Pro 驾驶舱`（`⌘6`）** 与菜单栏快捷战术条，全面集成 Live Preview-Before-Unlock 本机实时预览与内联离线 `CN1` 一键解锁，交付四大硬核板块——**LLM Turbo 算力腾退与全息遥测（含 Apple Silicon DRAM 带宽、内核 Wired VRAM 防砖护栏与悬浮全息胶囊 HUD）**、**APFS 径向空间透镜与模型金库零损 `clonefile(2)` 去重**、**无人值守磁盘水位巡航与孤儿进程熔断**，以及 **16:9 离线脱敏 AI Rig 战绩名片、7 日周报与团队策略包合规对账**。全套 5 份清单与内部版本源统一为 0.17.0（Build 80）。

### Added

- **独立一级 `Pro 驾驶舱`（`⌘6`）、冷启动 `CN1` 即时感知与双入口直达**：
  - `AppStore.bootstrap()` 前置轻量读取本地 `ProLicenseGate` 与 `ProValueLedgerStore`（`< 1 ms`，零网络、零 XPC），并与设置页「温控与许可」100% 双向实时同步；
  - 左侧一级侧栏新增显眼 `Pro 驾驶舱`（`⌘6`）与克制精密 `PRO` / `TEAM` 胶囊铭牌，支持 `⌘K` 全局命令面板检索 Pro / LLM Turbo / 模型去重 / Autopilot / 战绩卡；菜单栏 Popover 顶部新增紧凑 Pro 快捷战术条，右键菜单新增「打开 Pro 驾驶舱」；未激活态 100% 展示本机真实只读数据并内联 `CN1.` 凭证原地解锁输入框。
- **板块 ① · LLM Turbo 算力腾退、Apple Silicon DRAM 带宽与悬浮全息胶囊 HUD**：
  - `LLMTurboPlanner` & `LLMTurboCoordinator` 呈现 `3B–120B` 模型装载档位跃升预测，支持勾选孤儿无头 Agent/MCP 与闲置高内存后台应用优雅腾退，写入 `0600` `O_NOFOLLOW` 会话日志并支持**无条件免许可一键恢复上次会话应用**（重启前 `lstat` 非符号链接与 `CFBundleIdentifier` 强校验），有风扇且已启用温控助手时支持联动切入 AI 热护航强冷曲线；
  - `SiliconBandwidthProbe` 通过零权限动态 `IOReport` 读取实时 DRAM 读写带宽（GB/s）与活跃模型理论带宽天花板（硬件未暴露通道时诚实只读不合成假数值）；`WiredVRAMGuardProbe` 只读评估 `iogpu.wired_limit_mb` 内核防砖保留底线（`max(6 GiB, 15%)`）并提供一键复制调优/还原命令；
  - 新增桌面无边框置顶 **悬浮全息胶囊 HUD（`ProFloatingHUDController`）**，白瓷/黑曜双材质展示实时功耗、带宽/主频、活跃模型与热护航状态，关闭时立即销毁窗口与采样（`0 FPS`）。
- **板块 ② · 模型金库与交互式 APFS 径向空间透镜（`AIModelVaultScanner` & `APFSModelCoWDeduplicator`）**：
  - SwiftUI `Canvas` 绘制白瓷/黑曜双材质多层径向空间透镜，支持点击扇区钻取子目录、点击圆心返回与面包屑导航，真实拆解逻辑体积、独立物理占用与 APFS CoW 共享块，支持目录级用户态 **Time Machine 备份排除**；
  - 针对同卷跨工具重复大模型权重（HF / Ollama / LM Studio / MLX），经全量 1 MiB 流式 SHA-256 校验、活跃模型路径与 `modelID` 双重保护、`fchmodat(0o0777, AT_SYMLINK_NOFOLLOW)` 与替换前双端 `lstat` TOCTOU 复核后执行原子 `clonefile(2)` 零损克隆去重，并同步只读核查中断下载残片。
- **板块 ③ · 无人值守磁盘水位巡航与孤儿进程熔断（`ProAutopilotAndPolicyService`）**：
  - 绑定可持久化策略配置（`5%–40%` 磁盘安全水位滑块、`1–365` 天冷构建缓存保留、干跑预警 / 白名单冷缓存移入废纸篓可恢复、孤儿自动温和熔断），提供低频小时级后台巡航钩子（完成后立即释放局部缓冲并调用 `relieveAllocatorPressure()`）与完整本地审计摘要。
- **板块 ④ · 16:9 离线脱敏 AI Rig 战绩名片、7 日周报与团队策略包**：
  - 支持白瓷/黑曜双材质实时预览 16:9 脱敏 AI Rig 战绩名片，并通过 `@MainActor ImageRenderer(scale: 2.0)` 一键保存高清 PNG 或复制到剪贴板；
  - `ProWeeklyReportBuilder` 与 `ProPrivacyRedactor`（含多尾段压缩 IPv6 如 `fd00::1:2` 与编码前脱敏零破坏 JSON schema key）支持一键导出 Markdown / JSON 周报；支持 5 项配置团队策略包合规对账、JSON 导出及 `Team Pack` 专属一键导入应用。

### Changed & Polished

- **Pro 驾驶舱视觉精修与活跃模型匹配对齐**：高辨识度品牌强调色 Toggle 开关与自定义高反差分段选择器、严格 16:9 双轨遥测 AI Rig 战绩名片、APFS 径向空间透镜扇区高亮外扩与右侧紧凑色标图例联动、5% 整数刻度磁盘水位滑块、每页唯一实心主 CTA 与中性细边框收敛、全界面 `GB / MB` 口径及 `CN1.` 掩码格式统一；`AppStore.activeLocalModelDescriptors` 复用 `CleanNestCore.ActiveLocalModelMatcher` 完整透传并发多 `modelIDs` 与 CLI `modelPaths`。
- **后台零 FPS、大树缓存自动回收与三语本地化**：`ProModelVaultLensView` 与 `ProFloatingHUD` 严格接入 `ThermalHostProbe` + `ThermalMotionPolicy.shouldAnimate(...)`；离开 `Pro 驾驶舱` 或主窗口隐藏时按 `AppLifecyclePolicy` 释放大型空间透镜与计划缓存；English、简体中文、繁體中文 String Catalog 扩展至 **5,041** 键，严格源码审计零缺失、零待复审。版本号统一为 `0.17.0`（Build `80`）。

### Verification

- 本机发版前本地门禁（`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`，不冒充远端 CI、正式 Developer ID 签名或 Apple 公证）：`swift build -c release --arch arm64` **0 错误 0 警告**，`swift build --arch x86_64 --build-tests` **0 错误**；全量 XCTest **866 项执行，0 失败，2 项按条件跳过**（含 `ProSuiteEngineTests` 33 项）；`CleanNestSelfTest` 通过；三语严格源码审计 **5,041** 键（`source_static_missing=0`、`source_dynamic_requires_review=0`）。本地 ad-hoc `./build.sh release` 与 `scripts/check-thermal-helper-bundle.sh` 校验通过，`Helpers/cleannest version --json` 为 `0.17.0` / `80`，`MacOS/CleanNest --version` 退出码 `64` 且 `stdout` 为 0 字节，CLI/MCP 零写入符号，`CleanNestMCP` 17 工具 stdio 握手通过；`--menubar-only` 6 轮 `ri_phys_footprint` 实测稳态末值 **30.7 MiB（31,425 KB）**、峰值 **34.8 MiB（35,649 KB）**，满足 `< 50 MiB` 门禁。详见 `docs/VERIFICATION-0.17.0.md`。

## [0.16.0] - 2026-12-18

> 按需热护航与离线授权版：在只读热功耗与核簇频率的基础上，为主窗口与设置页接入离线 `CN1` 授权、按需安装的独立特权温控助手 `CleanNestThermalHelper`、AI 算力热护航、多档与自定义温控曲线及物理安全交还机制，并同步合入只读 CLI / MCP 核簇遥测、ADE 兼容性与菜单栏静默 `< 50 MiB` 物理内存门禁加固。助手默认不安装，无风扇机型不提供任何写入。全套 7 项签名组件统一为 0.16.0（Build 79）。

### Added

- **离线 `CN1` 许可与按需特权温控助手（`CleanNestThermalContract`、`CleanNestThermalHelper` & `ThermalControlCoordinator`）**：
  - 设置页「温控」提供离线 `CN1` 凭证掩码粘贴与自动空白清洗，本地 Ed25519 验签（严格 RFC 8259 校验，拒绝重复键、非法整数格式与未知生命周期字段），清晰区分格式错误、验签失败与版本不兼容，展示创始专业版（`Founding Pro`）或团队席位（`Team Pack`）、授权席位与脱敏尾号；移除凭证时同步交还系统温控。
  - `CleanNestThermalHelper` 以 `SMAppService.daemon` 按需注册（默认不安装、不随主 App 启动），支持 `未注册` / `已启用` / `需要批准` 状态显示与「登录项与扩展」直达引导；正式签名构建下主 App 与助手按团队 `NC33STD88A` 双向校验代码签名，且 daemon 侧每次写入前独立复验 `CN1` 离线凭证。
  - **崩溃恢复与 SMC 读回确认**：每次手动写入前原子落盘 `ThermalRecoveryJournal`，配合 `LaunchDaemon` `KeepAlive.SuccessfulExit = false`，若进程或助手异常退出重启，启动阶段即主动恢复所有风扇至系统自动控制；交还控制时通过 SMC 读回确认自动模式生效，未确认前保留待恢复标记并持续重试，卸载已启用助手前必须确认交还成功；交还系统温控与卸载入口始终无条件放行。
- **AI 算力热护航、多点自定义曲线与手动钳位控速**：
  - 支持开启「AI 算力热护航」：结合本机推理活动与持续升温自动切入所选强冷曲线，退载冷却后交还 macOS 系统温控，并在主窗口热功耗面板实时展示护航状态与剩余租约。
  - 提供安静、均衡、强冷三档预设与可拖拽/步进调节的多点自定义曲线（2–6 个温度点）；手动滑块按每台风扇真实硬件范围（`minRPM...maxRPM`）严格钳位且绝不停转，支持双风扇联动锁、`15 分钟 / 30 分钟 / 1 小时` 看门狗租约倒计时与一键立即交回 macOS。
- **无风扇 Fail-Closed 与免费只读态**：无风扇机型隐藏全部调速与助手安装入口，仅保留只读监测与硬件说明；未激活许可时保留完整只读热功耗核心、核簇频率、四温与风扇同轴曲线及本机推理升温提示，附克制离线凭证入口。

### Fixed & Hardened

- **只读 CLI / MCP 核簇遥测、ADE 兼容性与静默内存门禁加固**：
  - 修复只读 CLI 与 MCP 的核簇频率/热遥测字段与只读契约边界测试，强化 `ADE` 相关路径与边界兼容；
  - 升级 `scripts/measure-idle-footprint.sh` 在 `--menubar-only` 模式下直接采集核内 `proc_pid_rusage`（`ri_phys_footprint`）并执行 `< 50 MiB` 强制预算校验；休眠前同步关闭热功耗详细采样并主动交还风扇控制。
- **只读 CLI / MCP 零写隔离**：`Helpers/cleannest` 与 `MacOS/CleanNestMCP` 物理不链接 `CleanNestMutation`、`CleanNestThermalContract` 或任何 SMC 写入符号。

### Changed & Polished

- **零 FPS 后台静默与三语本地化**：主窗口或菜单栏面板不可见、被完全遮挡或开启「减弱动态效果」时，光学动画与租约周期刷新全部停止（`0 FPS`）。English、简体中文、繁體中文 String Catalog 扩展至 **4,763** 键，严格源码审计零缺失、零待复审。版本号统一为 `0.16.0`（Build `79`）。

### Verification

- 本机发版前本地门禁（`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`，不冒充远端 CI、正式 Developer ID 签名或 Apple 公证）：`swift build -c release --arch arm64` 与 `swift build -c release --triple x86_64-apple-macosx14.0` 均 **0 错误 0 警告**；全量 XCTest **799 项执行，0 失败，2 项按条件跳过**（含 5 组热控安全、崩溃恢复、监测关闭同步交还、未确认风扇数门控与 `CN1` 协议套件）；`CleanNestSelfTest` 通过；三语严格源码审计 **4,763** 键（`source_static_missing=0`、`source_dynamic_requires_review=0`）。本地 ad-hoc `./build.sh release` 与 `scripts/check-thermal-helper-bundle.sh` 布局/权限校验通过，`Helpers/cleannest version --json` 为 `0.16.0` / `79`，`MacOS/CleanNest --version` 退出码 `64` 且 `stdout` 为 0 字节，CLI/MCP 零写入符号，`CleanNestMCP` 17 工具 stdio 握手通过；`--menubar-only` 6 轮 `ri_phys_footprint` 实测稳态末值 **31.3 MiB（32,001 KB）**、峰值 **35.2 MiB（36,081 KB）**，满足 `< 50 MiB` 门禁。详见 `docs/VERIFICATION-0.16.0.md`。

## [0.15.3] - 2026-12-18

> 只读热功耗与核簇频率版：把整机功率流、Apple Silicon 核簇频率和四路温度 / 只读风扇历史接入主窗口与菜单栏。连续光学动画只在窗口真正可见且未开启减弱动态效果时运行。不提供风扇调速、付费锁或未实现的控件。全套组件统一为 0.15.3（Build 78）。

### Added

- **光学功耗能量核心（`ThermalPowerTelemetry`、`ThermalPowerPresentation` & `ThermalPowerPanel`）**：
  - 主窗口「系统状态 → 实时监测」实时显示整机负载、适配器输入与电池有符号充放电功率，并区分适配器直供、充电中、电池放电与传感器不可用。刻度跟随真实负载，读数使用等宽数字。
  - 在频率读数有效时显示 E-Cluster / P-Cluster / Super Cluster 的实时频率与相对最高频率占比，并用光学涟漪表示 `nominal` / `fair` / `serious` / `critical`。Intel Mac 或 `IOReport` 不可用时隐藏频点，不显示 `0.00 GHz`。
  - 仅当系统处于热压力或核簇高载，且本机存在正在运行的本地推理（MLX、Ollama、llama.cpp 等）时，显示只读归因条。
- **四路温度与只读风扇同轴曲线**：接入 `10m` / `30m` / `1h` 时间窗。CPU、GPU、NVMe 与电池温度和只读风扇转速画在同一时间轴上；无风扇机型标明被动散热，不把 `0 RPM` 当成故障。休眠造成的空桶保持断线，不插值。样本不足时说明仍在采集。
- **菜单栏热功耗速览**：显示整机瓦数、CPU 核心平均温度与热状态。点击后打开主窗口中的对应模块。

### Changed & Polished

- **后台 0 FPS**：能量环与热涟漪的连续动画只在所属窗口或菜单栏面板 `isVisible` 且未被完全遮挡、并且未开启「减弱动态效果」时运行。`--menubar-only` 启动不再因为隐藏主窗口变成 key window 而挂载整份工作区。
- **三语与版本**：`Resources/Localizable.xcstrings` 覆盖 English、简体中文、繁體中文，严格源码审计 `source_static_missing=0`、`source_dynamic_requires_review=0`。版本号统一为 `0.15.3`（Build `78`）。

### Verification

- 本机发版前本地门禁（`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`，不冒充远端 CI、Developer ID 签名或 Apple 公证）：`swift build`（arm64）0 warnings；`swift build --arch x86_64` 完成，仅有一条工具链提示，说明当前部署目标 macOS 27.3 已将 x86_64 标为废弃；全量 XCTest **748 项执行，0 失败，2 项按条件跳过**；`CleanNestSelfTest` 全部检查通过；三语严格源码审计 **4,648** 键。本地 ad-hoc `./build.sh release` 产物核验 `Helpers/cleannest version --json` 为 `0.15.3` / `78`，`MacOS/CleanNest --version` 退出码 `64` 且 `stdout` 为 0 字节，`Helpers/cleannest` 与 `MacOS/CleanNestMCP` 零 `CleanNestMutation` 符号，`CleanNestMCP` 17 工具 stdio 握手通过。
- `--menubar-only` 常驻物理足迹低于 50 MB：主窗口与菜单栏 Popover 都未打开时不初始化核簇探针；进程会重新执行一次，让 libmalloc 交还空闲小块页。本机 `ri_phys_footprint` 六次采样结束值为 **31.0 MB**（31,729 KB，最低 30.2 MB）。`footprint(1)` 在这台机器上没有返回。详见 `docs/VERIFICATION-0.15.3.md`。

## [0.15.2] - 2026-12-11

> 运行态防呆与活跃本地模型保护版：在保持只读 CLI / MCP 物理不链接 `CleanNestMutation` 的前提下，新增 GUI 主程序进入 AppKit / SwiftUI 事件循环前的 CLI 参数精确白名单 `exit(64)` 快速失败守卫；新增 `ActiveLocalModelMatcher` 与 `LocalModelRuntimeDiscovery` 单一真相源，跨 GUI、CLI 与 MCP 统一关联活跃本地推理运行态并排除运行中本地模型的休眠误报；同步中英 README 的 Doctor for Orca 伴生生态联动与反向互链章节，全套组件统一为 0.15.2（Build 77）。

### Added

- **GUI 主入口前移式 CLI 参数精确白名单快速失败守卫（`GUILaunchArgumentGuard` & `CleanNestApp`，#56）**：
  - 在 `CleanNest.app/Contents/MacOS/CleanNest` 进入 AppKit / SwiftUI 事件循环前新增纯函数无副作用的命令行参数预检，与 `CleanNestCLIParser.supportedVerbs` 共享单一 CLI 动词真相源，并覆盖 `--help` / `-h` / `--version` / `-v` / `--json` 常用 CLI 标志。
  - 误将 GUI 主程序当作 CLI 调用时，立即向 `stderr` 输出明确错误提示并指路 `/Applications/CleanNest.app/Contents/Helpers/cleannest`（`stdout` 保持为空），以退出码 `64`（`EX_USAGE`）快速终止，避免终端或外部工具调用进入 `NSApplication` 事件循环阻塞挂起。
  - 精确放行空参数、`--menubar-only`、`-psn_*` 以及 `-AppleLanguages` 等 Cocoa / AppKit 合法单横线键值启动参数，同时保持只读 CLI / MCP 与 `CleanNestMutation` 物理隔离。
- **Doctor for Orca 伴生生态联动说明（`README.md` & `README.en.md`，#57）**：
  - 在中英 README 快速安装区块补充 Doctor for Orca 伴生插件联动边界、只读遥测说明、Deep Link 与 CLI 安装指引及反向互链章节。

### Fixed

- **活跃本地 AI 推理模型休眠误报根治（`ActiveLocalModelMatcher`、`LocalModelRuntimeDiscovery`、`LocalModelStorageLedger`、`SpaceSavingAdvisor`、`CleanNestCLIEngine`、`MCPServer` & `AppStore+SpaceAdvisor`，#58）**：
  - 新增 `ActiveLocalModelMatcher` 与 `LocalModelRuntimeDiscovery` 活跃模型运行态关联单一真相源，统一打通 GUI 空间顾问、只读 CLI `cleannest advisor` 与只读 MCP `cleannest.space_advisor_report` / `cleannest.local_models`（支持 MLX Serve、oMLX、MLX-LM、Ollama、LM Studio、llama.cpp 与 OpenAI 兼容推理服务）。
  - 仅对活跃运行态（`.runningHealthy` / `.runningUnverified`）生效，采用符号链接规范化后的严格路径组件边界、集合根及祖先目录保护、规范化精确模型标识比对与跨引擎存储源隔离，既防止正在运行的本地模型被误判为休眠模型或计入可释放体积，又杜绝前缀碰撞、兄弟量化版本误锁定或已停服实例阻断休眠核算。

### Changed & Polished

- **文档、技能规范与多语 README 同步**：
  - 同步更新 `ROADMAP.md`、`docs/ARCHITECTURE.md`、`docs/THREAT_MODEL.md`、`docs/MCP.md`、`docs/LOCALIZATION-STATUS.md`、`skills/cleannest/`（对齐 GUI 主二进制 `exit(64)` 快速失败现行行为）、全部 6 语 `README*.md` 以及 `docs/VERIFICATION-0.15.2.md`。

### Verification

- 本机发版前本地门禁实测通过（`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`，不冒充远端 CI 或正式 Developer ID 签名与 Apple 公证验收）：`swift build` 通过；全量 XCTest **719 项执行，0 失败，2 项按条件跳过**；`CleanNestSelfTest` 全部检查通过；三语严格源码审计通过（简/英/繁各 **4,606** 键，`source_static_missing=0`、`source_dynamic_requires_review=0`）；本地 ad-hoc `./build.sh release` 产物实测核验 `Helpers/cleannest version --json` 为 `0.15.2`（Build `77`）、`MacOS/CleanNest --version` 以退出码 `64` 快速失败且 `stdout` 为空、以及 `Helpers/cleannest` 与 `MacOS/CleanNestMCP` 零链接 `CleanNestMutation`。详见 `docs/VERIFICATION-0.15.2.md`（未执行项如实标注）。

## [0.15.1] - 2026-12-08

> ADE 效能与上下文治理版：在既有五大工作台与零新增侧栏项的前提下，新增隐私底座（硬编码 `PrivacyPathDenylist` 与字节级 `LaunchdPlistAllowlistReader`）、LaunchAgent 四类深度体检、ADE 上下文税雷达、Orca 自动化空跑预检模板、本地 CI 工作流浪费审计、项目构建产物热冷分层，以及 `.github/workflows/ci.yml` 纯文档 Ubuntu 快车道；只读 MCP 扩展至 **17** 个工具、只读 CLI 新增 `cleannest ade`（共 **9** 个功能子命令），同步三语 `Localizable.xcstrings`（`4,606` 键）；全套组件统一为 0.15.1（Build 76）。

### Added

- **隐私底座与字节级 plist 白名单解析器（`PrivacyPathDenylist`、`LaunchdPlistAllowlistReader`、`LaunchdServiceListParser`）**：
  - 将 `MacDevDoctor`、`AgentProcessTopology` 与 `LocalModelSupervisor` 三处 LaunchAgent plist 读取统一迁移至自写字节级白名单读取器（`512 KiB` 有界缓冲 + 退出前 `memset_s` 原地清零、8 层嵌套上限、固定 POSIX C locale 浮点解析、绝不回退 `PropertyListSerialization`），按结构跳过 `EnvironmentVariables` 与非白名单键而不解码环境变量值，仅记录存在布尔标记。
  - 新增硬编码组件级路径黑名单 `PrivacyPathDenylist`（不可配置、含最多 32 跳软链追踪与失败关闭），在文件打开前统一拦截 `.env*`、`.secrets`、`.ssh`、`.gnupg`、`.aws` 及路径组件含 `vault`（不分大小写）的目标；收敛 `launchctl list` / `launchctl print` 解析为共享纯函数。
- **LaunchAgent 四类只读深度体检（`LaunchAgentDeepAudit` & `LaunchAgentDeepAuditSection`）**：
  - 在「电脑与环境体检」的 LaunchAgents 区域内嵌只读盘点视图，可查看四类异常：**失效定时任务**、**退出码 `127` 运行孤魂**、**`~/Library/LaunchAgents` 目录残余**（仅 `lstat` 不追软链不开正文）以及**停用守护与冷权重**（仅在已验证未锁定且无活跃引用时展示可查看冷权重体积）。
  - 严格遵守证据不跨级与只读边界：不扣减 `healthScore`、不扩大既有 `canSafelyMoveToTrash` 清理资格；退出码 `127` 项仅给出可复制的 `launchctl bootout` 卸载命令文本，不代用户执行；`uncertain` 项不出现任何清理或卸载命令入口（仅提供只读定位）。
- **ADE 效能与上下文只读盘点（`ADEContextTax`、`AutomationPrecheckAdvisor`、`CIWorkflowAudit` & `ADEEfficiencySection`）**：
  - 在「AI 助手工作区」内嵌「效能与上下文」可折叠分区，全部能力均为**可查看 / 只读盘点**，绝不修改任何提示词、技能、自动化或工作流文件：
    - **上下文税雷达**：可查看各 Harness 全局提示词文件（`CLAUDE.md`、`AGENTS.md`、`GEMINI.md`）与 Orca Bot `SOUL.md`/`MEMORY.md` 的字节数、行数及**按字节估算**的近似 Token 数（`ascii_div4_plus_non_ascii_scalars`，非分词器精确结果），并只读盘点技能 `SKILL.md` frontmatter `>1 KB` 超限项与硬拷贝副本漂移状态；仅做 `64 KiB` 分块字节算术并 `memset_s` 清零，不留存或外传正文。
    - **Orca 自动化空跑检测**（仅主 App 与 `cleannest ade` CLI）：通过固定路径 `/Applications/Orca.app/Contents/Resources/bin/orca`（逐级 `openat(O_NOFOLLOW)` 与代码签名密封资源校验、3 秒超时）只读读取自动化清单并在解码前原地词法擦除 `prompt` 等敏感字段，可查看高频（每小时或更快）缺少 `--precheck` 的自动化任务，并**给出可复制的预检脚本模板**供用户自行审阅采用（不修改自动化配置）。
    - **本地 CI 工作流浪费扫描**：仅在用户授权本地工作区内流式扫描 `.github/workflows/*.yml|yaml`（跳过 `env:` 值、对 YAML 锚点等歧义语法 fail-closed 标为 `uncertain`、不联网），可查看缺少路径过滤或并发取消配置的工作流及 macOS runner 成本分级。
- **项目构建产物热冷分层与执行前复核（`Models`、`CleanupScanner`、`SpaceSavingAdvisor`、`SpaceSavingAdvisorCard` & `CleanupView`）**：
  - 在既有 `CleanNestScanner.xpc` 扫描链路追加固定路径 `/usr/bin/git` 只读探针（`-c core.fsmonitor=false -c core.hooksPath=/dev/null --no-optional-locks`、2 秒超时），将项目构建产物划分为 `.hot`（热编译缓存）、`.dormant`（休眠冷缓存）与 `.unknown`（活跃度未知）。
  - **休眠项目冷缓存**默认不预选（`isRecommended == false`）、不计入“立即可安全释放”总额，仅在用户手动确认后移入废纸篓，并在执行前实时复核 Git 活动与打开文件状态（扫描后出现新提交或工作区变脏时自动跳过）、完整支持 `CleanupExecutionLedger` 账本恢复；未达门槛的**活跃仓库热缓存**受保护并仅只读提示，`.hot` 与 `.unknown` 在 Core / Store / View 三层均不可勾选。
- **契约面扩展与工程基础设施（`MCPServer`、`CleanNestCLIEngine`、`skills/cleannest/` & `.github/workflows/ci.yml`）**：
  - 只读 MCP 扩展至 **17** 个工具（新增 `cleannest.ade_context_tax` 与 `cleannest.ci_workflow_audit`，并在 `cleannest.dev_doctor` 中追加脱敏 `launch_agent_deep_audit` 摘要），保持零写入边界且严禁在 MCP 进程内拉起 Orca CLI；内置只读 CLI 新增 `cleannest ade [--json]`（总计 **9** 个功能子命令），所有对外路径统一经 `redact` 脱敏为 `~`，同步对齐 `skills/cleannest/` 技能规范（frontmatter `506` 字节 `<= 1 KB`）。
  - `.github/workflows/ci.yml` 新增 Fail-Closed 纯文档变更 Ubuntu 快车道（保持必过检查名与 `on:` 触发器不变，不触碰 `codeql.yml` 与分支保护）。

### Changed & Polished

- **三语本地化与窄窗口自适应（`Resources/Localizable.xcstrings`、`docs/LOCALIZATION-STATUS.md`、`CleanupView` & `ADEEfficiencySection`）**：
  - 补充简体中文、English、繁體中文三语 `Localizable.xcstrings` 至 **4,606** 键全对齐（`source_static_missing = 0`、`source_dynamic_requires_review = 0`），并优化 900px 窄窗下冷缓存组头按钮与行内胶囊换行防截断。
  - 同步更新 `docs/MCP.md`、`docs/ARCHITECTURE.md`、`docs/THREAT_MODEL.md`、`docs/LOCALIZATION-STATUS.md`、`ROADMAP.md` 与 `docs/VERIFICATION-0.15.1.md`。

### Verification

- 本机发版前本地门禁实测通过（`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`，不冒充正式 Developer ID 签名与 Apple 公证验收）：`swift build` 与 `swift build -Xswiftc -strict-concurrency=complete` 均通过；全量 XCTest **698 项执行，0 失败，2 项按条件跳过**；`CleanNestSelfTest` 全部检查通过；三语严格源码审计通过（简/英/繁各 **4,606** 键，`source_static_missing=0`、`source_dynamic_requires_review=0`）；本地 ad-hoc `./build.sh release` 产物与内置 `cleannest version` 均核验为 `0.15.1 (Build 76)`。人工逐行状态矩阵、真机键盘/VoiceOver 走查及正式 Developer ID 公证分发详见 `docs/VERIFICATION-0.15.1.md`（均如实标注未执行边界）。

## [0.15.0] - 2026-12-07

> 「收敛与可信」工程加固与交互闭环版本（Draft PR 预备态）：不新增任何维护项或高危动作，聚焦收敛并发状态锁、HTTP `206` Range Fail-Closed 校验、WidgetKit 后台节流同步、`launchd` 兜底安全边界与含空格模型路径复核；将「系统维护」现有 4 项与 `ControlCenter` 补齐为零子进程 Darwin 真信号预检、缺失进程安全拉起、逐目标前后 PID 复核账本与稳定英文持久化键无损迁移；完成「省空间推荐」提级归位、体检断链废纸篓恢复闭环与菜单栏端口直达筛选；全套组件统一为 0.15.0（Build 75）。

### Fixed

- **60 秒静默采样并发锁与清理互斥守卫（`SystemStatusPolicy`、`AppStore+Monitoring` & `AppStore+Cleanup`）**：新增 `SystemStatusRefreshPhaseLock`，确保静默采样与取消路径仅在 `!silent` 且匹配 `requestID` 且未被其他任务接管时才复原 `phase = .idle`，绝不覆写在途清理/维护的 busy 状态；为 `trashSelectedCleanup` 补齐 `!isWorking` 互斥守卫。
- **HTTP `206` Range 断点续传 Fail-Closed 校验与跨源/ETag 防护（`AppUpdate` & `AppUpdateClient`）**：`AppUpdateDownloadRangePlanner` 对 206 响应强制解析并核验 `Content-Range`、`totalLength == expectedTotalBytes`、`range.start == requestedOffset` 及落盘前 `actualOffset == offset`；切换下载源或发现 `.part` 记录来源不匹配时主动清理旧 `.part`（杜绝跨源拼接前缀），同源续传校验强 `ETag`（非 `W/`）一致性并在冲突时 Fail-Closed 删除 `.part` 从偏移 0 重试；修正并补全负向单测。
- **XPC 50ms 退出定时器代次守卫与全量维护诊断 `.uncertain` 诚实汇总（`XPCIdleExitCoordinator`、`CleanNestScanner`、`MaintenanceDiagnostic` & `AppStore+Maintenance`）**：引入 `XPCIdleExitCoordinator` 以 `connectionGeneration` 与可取消 `DispatchWorkItem` 防止旧 50ms 退出定时器在新连接接入后误杀扫描服务；`diagnoseAllMaintenance` 同步统计 `.uncertain` 项数，存在无法确认项时以警告态明确提示且绝不误报“未发现明显异常”。
- **WidgetKit 默认关闭桌面 HUD 时的后台节流同步（`WidgetSnapshotStore` & `AppStore+RuntimeControl`）**：新增 `WidgetBackgroundRefreshPolicy`（5 分钟节流），在 `desktopWidgetsEnabled == false` 且存在 `appGroupMirrorURL` 时继续按节流写入脱敏快照并在写盘后触发 `#if canImport(WidgetKit)` 保护下的 `WidgetCenter.shared.reloadAllTimelines()`。
- **`launchd` 兜底父目录逐级 `lstat` 边界与含空格模型路径（`LocalModelSupervisor`、`LocalModelRuntimeDiscovery` & `SafeFileOperations`）**：限制 `decodeLaunchctlService` 仅对 `~/Library/LaunchAgents` 完整真实父目录链（逐级 `lstat` 无软链、同卷）下当前用户普通 `.plist` 赋权，内嵌 `SMAppService` 与软链保持只读；多实例停用时保留已停用守护项以维持重启入口；实时发现改用 `proc_pidpath` 避免含空格可执行路径（如 LM Studio）被 `args=` 截断导致停服复核失败。
- **系统维护取消重入竞态、部分重启判定与 QuickLook 0-helper 诚实降级（`MaintenanceDiagnostic` & `AppStore+Maintenance`）**：引入 `MaintenanceOperationTokenLock` 防止取消后旧任务覆写新任务状态与句柄；`menuBar` 按 `processName` 逐目标核实旧 PID 退出与新 PID 返回，部分换新诚实降级为 `.inconclusive`（`.processPartiallyRecovered`）并点名具体进程；0 个活跃 QuickLook helper 时诚实标注仅完成进程快照采样、未直接测试预览接口响应。

### Changed & Polished

- **「系统维护」现有 4 项 + `ControlCenter` 完整闭环（`Models`、`MaintenanceDiagnostic`、`AppStore+Maintenance`、`AppStore+Lifecycle`、`SystemViews`、`MenuBarMonitor`、`LocalModelMenuBar` & `DesktopWidgetHUD`）**：
  - 缺失目标进程时禁止 `killall`（`Finder` 改 `open -a Finder`，`Dock`/`SystemUIServer`/`ControlCenter` 改用户域 `launchctl kickstart gui/<uid>/...`）；`menuBar` 在 macOS 11+ 纳入 `ControlCenter` 诊断、执行与前后复核，重载后同步协调自身 `NSStatusItem` 与桌面 HUD 可见性。
  - 进页执行零子进程 Darwin `proc_pid_rusage` 预检，采样 Finder / Dock / `SystemUIServer` / `ControlCenter` / QuickLook helpers 与 `mds_stores` 真实 CPU/内存信号；界面接入 `maintenanceStage` 行内进度与取消、结果卡 `recovery` 与 `TechnicalDetailSheet`、40 条前后 PID 复核账本与 `CNCeramicActionButton`，并修正 `⌘K` 中违背先诊断原则的“一键修复”文案。
  - `MaintenanceAction` 与历史记录持久化改为稳定英文 ID 与结构化原因码，支持向后兼容解码迁移旧版中文历史；修复多处确认框、`phase` 与无障碍标签直传中文。
- **信息架构精修、体检断链废纸篓闭环与文档对账（`AppStoreModels`、`WorkspaceContainerViews`、`SpaceSavingAdvisorCard`、`SystemViews`、`MacDevDoctor`、`MacDevDoctorView`、`CleanupExecutionLedger`、`MenuBarMonitor`、`LocalPortRadarView` & `ROADMAP.md`）**：
  - 将「省空间推荐」提级为「空间治理」一级子栏，同步 `⌘K` 与全应用入口，并将「系统状态 → 设备信息」中重复的 `HardwareLongevityCard` 收敛为跳转「电脑与环境体检」的精简入口卡。
  - 为开发体检 `brokenSymlinks` 补齐用户可写目录（`~/.local/bin`、当前用户可写 `/opt/homebrew/bin`，逐级 `lstat` 校验父链无软链）可见项勾选移入废纸篓与 `CleanupExecutionLedger` 恢复闭环（执行前 `lstat` 不跟随软链复核，Fail-Closed；超 20 项支持展开/收起并自动修剪隐藏勾选）。
  - 菜单栏点击端口行直达「端口与 Worktree」并自动带入端口筛选，统一弹窗底部按钮样式；同步 `ROADMAP.md` 对齐 `0.14.6–0.14.9` 实况（含 `CleanNestWidgets.appex`）。

### Verification

- 本机静态与单元测试通过（`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`，不冒充公证真机验收）：全量 XCTest **598 项，0 失败，2 项按条件跳过**；`CleanNestSelfTest` 全部通过；三语言严格源码审计通过（简/英/繁各 **4,441** 键，`source_static_missing=0`、`source_dynamic_requires_review=0`）。待正式发布前补齐真机 `ControlCenter` 重载恢复、签名版 `WidgetKit` 后台刷新与 48 小时公证常驻浸泡验收。

## [0.14.9] - 2026-12-05

> 国内免翻墙双通道更新下载（参考星尘架构并补齐端到端 CDN/R2 分发）+ 本地模型守护进程 / 父进程追踪修复正式版：彻底修复外部 `LaunchAgent` 在 `classifyPlatform` 时因拼接 `label` 前缀导致的 `nil` 漏判及关闭后秒重启问题；上线 `dl.cleannest.si` / `cleannest.si` 静态更新清单与安装包优先直连、自动多源回退及 HTTP `206` Range 流式断点续传（零 GitHub API 60 次/小时限流），同步在官网与 `homebrew-tap` 脚本支持高速镜像源与原子发布编排；全套组件统一为 0.14.9（Build 74）。

### Fixed

- **本地模型守护服务与父进程追踪根治（`LocalModelSupervisor`、`LocalModelRuntimeDiscovery`、`AppStore+LocalModels` & `ExternalLocalModelStopConfirmation`）**：
  - 拆分 `LocalModelSupervisorDiscovery.classifySupervisor(label:program:arguments:)` 三阶段分类器，优先按真实可执行文件与 Shell 包装参数识别 `mlx-serve` / `mlx_lm.server` / `omlx` / `ollama` / `llama-server`，彻底消除原先 `[label, program]` 拼接导致 `com.zone.mlx-serve-flash` 等全部 `LaunchAgent` 漏判（仅发 `SIGTERM` 后被 `KeepAlive` 秒拉起）的缺陷。
  - 新增运行期 `PID` 与 `ppid` 祖先链关联（`managedProcessID`），兼容 `/bin/zsh -lc` 包装脚本与自定义命名 `LaunchAgent`；将 `ps` 采样扩展为兼容 3/4 列的 `pid, ppid, uid, rss`，补充 `.supervisor` 证据标识，并在无 `LaunchAgent` 但存在 `Ollama.app` 等伴随父守护进程时给出明确风险披露与协同退出控制；延长 `launchctl bootout` 后大显存模型退出的宽限轮询，并支持非 `RunAtLoad` 服务的 `kickstart` 重启。
- **国内免翻墙双通道更新、规则同步与 HTTP `206` Range 断点续传（`AppUpdate`、`AppUpdateClient`、`AgentRuleCatalogUpdateClient` & `UpdateCheckView`）**：
  - 将检查更新从单一 `api.github.com`（60 req/hr 限流且国内直连受阻）升级为分级多源 Failover：`https://dl.cleannest.si/releases/latest.json`（6s/8s 超时）→ `https://cleannest.si/releases/latest.json`（6s/8s 超时）→ `https://api.github.com/repos/n9896027/CleanNest/releases/latest`（15s/20s 国际回退）；同步为 `CleanNestAgentRules.zip` 增加官方镜像与官网静态源回退，并支持手动检查在 GitHub 限流冷却期内放行直查官方双镜像，以及镜像遇失效系统代理报错（`URLError`）时自动切换无代理直连重试。
  - 参考 T3 Stardust `electron-updater` Range 续传补丁重构安装包下载器为分块直写磁盘的 `URLSessionDataDelegate` 流式传输，支持同源重试（最多 3 次指数退避）与跨源无缝 HTTP `206` 断点续传，同时保持全链路 HTTPS 主机/路径严格校验（`dl.cleannest.si` 禁止跳转第三方域名）、文件大小上限、整包 SHA-256 校验（失败即删除 `.part`）、`pkgutil --check-signature`（`NC33STD88A`）与 `spctl` 评估；更新弹窗新增明确来源展示与“官网下载页”直达入口。

### Added

- **镜像清单同步与 R2 原子发布编排（`scripts/sync-release-metadata.sh` & `scripts/publish-release-mirror.sh`）**：支持生成通过 `GitHubReleaseParser` 严格校验的 `latest.json`（含 `fallback_download_urls`）、自动联动官网 `content.ts` / `public/releases/` 与 Homebrew Cask 镜像地址，并通过签名与校验和门禁按“版本化资产优先、静态指针 `latest.json` 压轴”的安全顺序同步至 Cloudflare R2。

### Verification

- 全量 XCTest 执行 **581 项，0 失败，2 项按条件跳过**；`CleanNestSelfTest` 全部检查通过；三语言严格源码审计通过（简/英/繁各 **4,381** 键，缺失与待复审均为 `0`）。详见 `docs/VERIFICATION-0.14.9.md`。

## [0.14.8] - 2026-12-05

> 统一内存双计根治 + `mlx-serve` 模型识别修复正式版：修复 Apple Silicon Metal/IOKit `wired` GPU 缓冲与系统 `wire_count` 重复扣减导致的 `100% / 0 KB 安全余量 / 受限` 误报，对齐 macOS 活动监视器内存口径并恢复 `system_snapshot.cachedBytes` 读数；修复上游 `mlx-serve` `/v1/models` `yarn` 序列化多余右花括号（`}}}}`）导致的 JSON 解析失败，支持按 `loaded`/`state`/`bytes_resident` 过滤常驻与未加载模型、按 `ri_phys_footprint` 展示统一内存并在模型上线切换时即时刷新桌面轻卡片与 `WidgetKit` 快照；全套组件统一为 0.14.8（Build 73）。

### Fixed

- **Apple Silicon 统一内存去重与活动监视器口径对齐（`UnifiedMemorySandbox`、`ProcessMemoryInspector`、`NativeSystemMonitor` & `NativeSystemSnapshotBuilder`）**：在 `MemoryProcessSnapshot` / `MemorySandboxProcessInput` 中采集每进程 `ri_wired_size`，从 `vm_statistics64.wire_count` 中扣减已被进程独占持有的用户态 Metal `wired` 页，并以活动监视器 `(internal - purgeable) + wired + compressed` 对齐系统已用与安全余量，不再把文件缓存页或 Metal 共享页双计入已用（`128 GiB Mac16,6` 加载 `70.77 GiB` 模型实测从误报 `100% / 0 KB` 恢复为 `77.65% / 9.41 GiB 可装载 7B/8B Q4`）；同步恢复 `memoryCachedBytes` 输出。
- **`mlx-serve` `/v1/models` 容错解析、驻留过滤与实时快照联动（`LocalModelRuntimeDiscovery`、`LocalAIClient`、`LocalModelsView` & `AppStore+LocalModels`）**：新增栈平衡扫描修复器 `OpenAIModelsResponseParser` 自动剔除多余容器闭合符、识别 `owned_by = "mlx-serve"`、仅将 `loaded != false` 且非 `unloaded` 状态的模型计为活跃驻留，并将 `ri_phys_footprint` 与 `bytes_resident` 接入详情展示及 `refreshLocalModelRuntimes` 即时沙盘刷新链路。

### Verification

- 全量 XCTest 执行 **575 项，0 失败，2 项按条件跳过**；`CleanNestSelfTest` 全部检查通过；三语言严格源码审计通过（简/英/繁各 **4,350** 键，缺失与待复审均为 `0`）。详见 `docs/VERIFICATION-0.14.8.md`。

## [0.14.7] - 2026-12-05

> 后台常驻内存根治（`-88.9%`）+ 官方 `WidgetKit` `.appex` 双端签名合入 + 删除安全门禁 47 项单测扩容 + `System Data` 盲区 v2 与解释率对账 + 第 8 命令 `cleannest advisor` / 第 15 工具 `cleannest.space_advisor_report` + `GPL-3.0` 首版正式发版：彻底消除 `CoreAnimation 282 MB` 离屏渲染缓冲滞留，将后台常驻物理 Footprint 从 `422.0 MB` 压降至 **`47.0 MB`**（`CoreAnimation` 降至 **`3.88 MB`**）；正式内嵌经双端 Developer ID 描述文件与共享 App Group（`group.com.zone.cleannest`）签名的 `CleanNestWidgets.appex`（6/6 组件全 Universal 2）；扩充 `System Data` 目录清单至 30 处并新增整盘解释率对账；App、扫描服务、登录项、CLI、小组件扩展与 MCP 统一为 0.14.7（Build 72）。

### Performance & Stability

- **根治 `CoreAnimation` 离屏纹理滞留与 2 秒全局重绘风暴（`DesignSystem`、`MenuBarMonitor`、`CleanNestApp`、`DesktopWidgetHUD` & `LocalModelMenuBar`）**：将双材质卡片、舞台与胶囊按钮的外层 `.shadow(...)` 全部下沉至 `.background` 内的纯矢量几何底板，消除整树 RGBA16F 离屏合成；为菜单栏宽度诊断引入 `16pt` 分桶去抖与后台静默门禁，切断每 2 秒触发的 `AppStore.objectWillChange` 全局广播；主窗口关闭 2 秒后或 `--menubar-only` 启动时自动卸载 `RootView` 舞台树并执行 `malloc_zone_pressure_relief`；为桌面轻卡片提取独立去重的 `DesktopWidgetHUDViewModel`，并在双菜单栏 `NSPopover` 关闭时立即释放 `contentViewController`。同机实测后台常驻物理 Footprint 从 `422.00 MB` 降至 **`47.00 MB`（-88.9%）**，`CoreAnimation` Dirty 从 `281.70 MB` 降至 **`3.88 MB`（-98.6%）**。详见 `docs/MEMORY-0.14.7.md`。
- **新增常驻内存回归采样门禁脚本（`scripts/measure-idle-footprint.sh`）**：自动采样 `footprint`、`vmmap -summary`（`CoreAnimation` / `Malloc`）、`RSS` 与 `CGWindowList` 窗口计数并支持预算硬门禁校验。

### Added

- **官方 `WidgetKit` 桌面/通知中心小组件正式内嵌分发（`CleanNestWidgets.appex` & `build.sh`）**：接入 Apple Developer Portal（Team `NC33STD88A`）签发的双端 Developer ID Provisioning Profile 与共享 App Group `group.com.zone.cleannest`，在 `build.sh` 暂存签名阶段自动对齐 `application-identifier`、`team-identifier` 与 `application-groups`，快照落盘后自动触发 `WidgetCenter.shared.reloadAllTimelines()`，与零权限 22pt 超椭圆桌面轻卡片 HUD 并行提供双轨小组件体验。
- **`System Data` 盲区 v2（扩充至 30 处）与整盘解释率对账（`SystemDataInventory` & `SystemDataView`）**：新增互不重叠的 `Mail Downloads`、`Messages/Attachments`、iCloud `CloudDocs` 本地同步缓存（硬只读保护并给出 Finder“移除下载项”官方指引）、Safari 沙盒网页缓存与系统级 `/Library/Application Support/com.apple.idleassetsd/Customer` 4K 动态壁纸缓存，并在面板顶部新增「已对账占整盘已用比例」与受保护未授权目录缺口提示。
- **第 8 条只读 CLI 命令与第 15 个只读 MCP 工具（`CleanNestCLIEngine` & `MCPServer`）**：新增 `cleannest advisor [--json]` 与 `cleannest.space_advisor_report`，输出经主目录脱敏的 7 维通俗省空间与隐藏陷阱证据报告，编译期保持零删除符号依赖。
- **`GPL-3.0` 首版正式发版与发版自动化加固（`LICENSE`、`CLA.md`、`SettingsView`、`scripts/sync-release-metadata.sh` & `docs/BENCHMARK-2026-12.md`）**：自本版本起正式以 **GNU GPL v3.0** 协议发布，在「设置 → 关于」新增 `GPL-3.0` 与 `CLA.md` 直达入口并修正 `Info.plist` 版权声明；CI 新增 `--strict-source` 严格三语源码门禁；新增 `scripts/sync-release-metadata.sh` 消除 Homebrew Tap 与官网 SHA-256 手工同步误差；公开 `docs/BENCHMARK-2026-12.md` 评测评分依据与 GitHub API 原始核验快照。

### Security & Testing

- **删除安全门禁与窗口遮挡几何新增 47 项单元测试（全仓达 572 项）**：修复 `SpaceSavingAdvisor` 中推荐清理候选与项目 `.turbo`/`.next` 缓存潜在重叠双计及 `ContainerSimulatorMutator` 中间路径符号链接校验；抽取纯函数 `DesktopWidgetOcclusionGeometry`（精确二维矩形并集面积分解，杜绝多窗口重叠双计）；为 `HiddenSpaceTrapMutator`、`AgentSafeCacheMutator`、`ContainerSimulatorMutator` 补齐符号链接逃逸、`<org>` 共享容器、子树近期 `mtime`、活跃句柄锁与探针失败关闭单测。
- **窗口恢复开关门控修正（`CleanNestApp`）**：仅在快照与演示模式（`CLEANNEST_SNAPSHOT` / `CLEANNEST_DEMO`）下禁用 macOS 窗口状态保存与恢复，保留常规用户的窗口位置记忆。

## [0.14.6] - 2026-12-05

> 桌面轻卡片 HUD 22pt 连续超椭圆毛玻璃重铸 + 全仓状态/本地化/去重深度精修正式版：根治透明桌面 `NSPanel` 直角外框阴影溢出与切出应用时误降 `0.42` 半透明问题，重构为原生 `NSVisualEffectView(.behindWindow)` `22pt` 连续超椭圆（Squircle）蒙版、双材质光学边框与 `CGWindowListCopyWindowInfo` 真实窗口遮挡检测；同步完成黑匣子英文热状态自动归一化治愈、省空间 7 步扫描模型账本联动、嵌套编译缓存与系统数据动态路径去重、`<org>` 组织容器拒删门禁、单主窗口 `⌘W` 重开一致性及 `900pt` 窄窗口布局精修；App、扫描服务、登录项、CLI、小组件扩展与 MCP 统一为 0.14.6（Build 71）。

### Fixed & Polished

- **桌面轻卡片 HUD 超椭圆毛玻璃与真实遮挡感知重铸（`DesktopWidgetHUD` & `CleanNestWidgets`）**：关闭 `NSPanel` 矩形窗口阴影并预留 `12pt` 点击穿透阴影边距，消除深色壁纸下的 `90°` 直角外框伪影；采用 `CALayer.cornerCurve = .continuous` 精确裁剪 `22pt` 超椭圆原生背景毛玻璃（`.hudWindow` / `.popover`），对齐「黑曜薄膜 / 德化白瓷」双材质高光边缘；以 `CGWindowListCopyWindowInfo` 真实上层窗口遮挡率（`>= 12%`）取代 `NSApp.isActive` 判定，桌面露出一律 `100%` 清晰常亮，仅在被窗口覆盖时柔和退让至 `0.56`。
- **黑匣子历史快照归一化与传感器枚举全面中文化（`IncidentFlightRecorder` & `SystemMonitorModels`）**：修复高温快照直接拼接 `NativeThermalState.rawValue` 导致界面出现 `(热状态: nominal)` 的漏翻问题，新增 `IncidentSummaryNormalizer.humanized` 自动治愈本地已落盘历史记录，并补齐 `NativeThermalState`、`MemoryPressureLevel` 与 `NVMeSmartStatus` 本地化展示属性。
- **省空间扫描模型账本联动、嵌套去重与删除边界加固（`AppStore+SpaceAdvisor`、`SpaceSavingAdvisor` & `HiddenSpaceTrapMutator`）**：补齐一键省空间第 5 步 `refreshLocalModelStorageLedger()` 调用；修复 Monorepo 父子 `.turbo`/`.next` 嵌套目录重复计入及仅无可删分片时的无效清理按钮；将 `systemData` 静态排除改为按真实清理候选路径前缀动态去重；为已卸载应用残留清理增加 `<org>` 多应用组织父目录硬拒删与子树最近写入时间（`mtime`）二次复核。
- **单主窗口生命周期、模态外观同步与窄窗口自适应（`CleanNestApp`、`MenuBarMonitor` & `OverviewView`）**：以单实例 `Window("CleanNest", id: "main")` 配合 Dock 重开回调修复 `⌘W` 后重复新建窗口问题；统一菜单栏弹窗与模态确认抽屉的三态外观同步；优化 `900pt` 最小宽度下驾驶舱胶囊与省空间横幅自适应换行。

### Verification and known limits

- 全量 XCTest 执行 **525 项，0 失败，2 项按条件跳过**；`CleanNestSelfTest` 全部检查通过；三语言严格源码审计通过（`Localizable.xcstrings` 简/英/繁各 **4,323** 键，`source_static_missing=0`、`source_dynamic_requires_review=0`）。详见 `docs/VERIFICATION-0.14.6.md`。

## [0.14.5] - 2026-12-04

> 「黑曜薄膜（Obsidian Halo）× 德化珠光白瓷（Dehua Nacre Porcelain）」双材质光学设计系统全面升级版：深色模式确立消光黑曜石底盘与单焦点薄膜干涉边缘光（Thin-Film Edge Light），浅色模式确立温润白瓷厚釉唇口、次表面 Akoya 珠光母贝柔晕与内凹素胎瓷槽；全应用落地 4 套定制光学控件并统一 5 大工作台视觉层级；全套组件统一为 0.14.5（Build 70）。

### Added & Changed

- **双材质光学令牌与单焦点边缘光纪律（`Theme.swift` & `Components.swift`）**：深色模式采用 `#06070B` / `#08090D` 消光黑曜舞台与唯一主卡 `conic-gradient` 薄膜干涉描边（珊瑚琥珀 → 天青 → 珠光紫），次级卡片平时静默、悬停唤醒柔和边缘光；浅色模式采用温润素胎侧栏（`#F4F1EB`）与白釉舞台（`#F8F6F1`），主卡具备 `1.5pt` 纯白厚釉高光唇口、次表面玫瑰香槟/蛋白紫/天青母贝晕彩与暖调瓷胎投影。
- **4 大定制 Halo / 珠光白瓷控件体系**：全量接入 `01 CNHaloToggleStyle`（黑曜薄膜/内凹素胎瓷槽 + 3D 珠光圆球开关）、`02 CNPrismActionButton`（棱镜光环/素胎托槽 + 凸面玉瓷主操作胶囊）、`03 CNSpectrumAllocationBar`（连续光谱进度尺 + 3D 珍珠游标球）与 `04 Rim Card` 单焦点主卡。

## [0.14.4] - 2026-12-04

> 4 大隐蔽吞盘大户深挖直扫与废纸篓待释放提醒版：基于真实开发者 Mac 磁盘案例，新增 `HiddenSpaceTrapScanner` 与 `HiddenSpaceTrapMutator`，将一键省空间升级为 7 步全维诊断，精准识别并安全移入废纸篓清理系统签名克隆死副本、项目内 `.turbo`/`.next` 编译缓存、已卸载游戏/软件残留数据包与独立 `.mlx-serve` 模型目录；全套组件统一为 0.14.4（Build 69）。

### Added

- **4 类隐藏空间陷阱自动检出与受控废纸篓清理（`HiddenSpaceTrapScanner` & `HiddenSpaceTrapMutator`）**：自动扫描 `/private/var/folders/.../XPCServices/*.code_sign_clone` 系统临时签名死副本（静置 `>= 1` 小时且零打开句柄）、工作区 `.turbo` / `.next` / Playwright / `.parcel-cache` 可再生编译缓存（保护源码与 `.git`）、Spotlight 与 `/Applications` 双重核验已卸载且静置 `>= 14` 天的 `~/Library/Application Support` 大型残留目录，以及 `~/.mlx-serve` 独立本地模型权重目录；同时在省空间页顶部披露 `~/.Trash` 待清空体积与一键打开废纸篓入口。

## [0.14.3] - 2026-12-04

> 免授权无弹窗磁盘浏览分析修复 + 6 维一键省空间诊断 + 全应用 Vibe Coder 通俗白话重构版：修复未开启「完全磁盘访问权限」时磁盘浏览对启动卷（`/`）与主目录（`~`）前置整盘拦截导致无法启动分析的缺陷，落地隐私目录前置跳过与授权后缓存自动失效；新增 `SpaceSavingAdvisor` 分层省空间推荐工作台，并将全应用晦涩工程术语全面重写为直白易懂的人话说明（明确告知是什么、为何产生、删后是否影响账号/聊天/代码）；全套组件统一为 0.14.3（Build 68）。

### Added

- **本机 6 维一键省空间扫描与分层推荐（`SpaceSavingAdvisor` & `SpaceSavingAdvisorCard`）**：在「系统状态」新增「省空间推荐」专页与快捷横幅，并同步接入「磁盘浏览」、「总览」与 `⌘K` 搜索；一键串联清理候选、容器悬空层与旧模拟器、Homebrew / uv / pnpm 官方瘦身、闲置本地大模型独占物理块、Agent 可再生缓存与历史备份、1 GB+ 大型应用及 APFS 可回收快照差额，严格物理去重零双计，按「低风险可即刻释放 / 按需精简大资产 / 系统可回收与稀疏盘真相」三级给出具体体积、影响说明与一键跳转操作。

### Fixed

- **磁盘浏览免授权即点即扫与启动竞态修复（`DiskPrivacyPolicy`、`FileTree`、`NativeDiskAnalyzer`、`DiskEvidenceIndexer` & `AppStore+DiskAnalysis`）**：修复无完全磁盘访问权限时点击「开始分析」或从总览点击「浏览磁盘」（未完成权限探针前竞态触发）直接整盘中止的问题；现在启动卷（`/`）、主目录（`~`）与 `~/Library` 均支持免授权直接扫描，遍历前通过 `FTS_SKIP` 与枚举器门禁自动跳过受 macOS 应用数据/隐私保护的子目录（零弹窗、透明披露跳过计数），且后续开启完全磁盘访问后自动失效部分缓存补齐完整体积。

## [0.14.2] - 2026-12-03

> 后台零子进程超低功耗引擎 + 菜单栏一体式光学与运行守卫升级 + 容器/Homebrew/MCP 生态扩面版：基于真机长稳采样实证，为本地模型发现接入 `< 1 ms` 原生 Darwin 端口/进程前置门禁并为异常黑匣子引入两段式惰性边沿判定，彻底消除后台静置期的 `lsof`/`ps` 子进程与 4,096 进程全量轮询；重构菜单栏为远离刘海遮挡的「一体式紧凑条 + 双层光学对比 + 固定槽宽双行网速 + 静息闲置自动折叠 + 按需浮现 `GUARD` 风险守卫角标」，下拉面板内嵌活跃监听端口与 Git Worktree 速览并支持右键快捷菜单与设置页拖拽排序；扩充容器虚拟盘对账至 Podman Machine 与 Apple Container，补齐旧版不可用模拟器逐台预演明细与 Homebrew `brew cleanup --dry-run -s` 原生预演瘦身闭环，并将只读 MCP 受控一键接入扩展至 7 款 AI 客户端（新增 Windsurf、Gemini CLI 与 Zed `context_servers`）；App、扫描服务、登录项、CLI、小组件扩展与 MCP 统一为 0.14.2（Build 65）。

### Added

- **菜单栏一体式光学紧凑条、运行守卫角标与右键交互（`MenuBarMonitor` & `LocalModelMenuBar`）**：默认启用单一 `NSStatusItem` 一体式紧凑条（横向占宽缩减约 38%）与 `1.0 / 0.56` Alpha 双层光学对比；新增固定槽宽双行上下对齐网速、静音停转风扇与空置模型智能静默折叠、`SSD` 剩余容量直显与底部 `1.5pt` 内存压力优先微条；新增平时零占宽、仅在检出孤儿 MCP 或 `0.0.0.0` 局域网暴露端口时浮现的 `GUARD` 角标、下拉面板「运行守卫与活跃端口」速览、跨指标丝滑重锚定、右键快捷菜单及设置页拖拽排序预览条。
- **Podman / Apple Container 对账、旧模拟器预演清单与 Homebrew 原生瘦身（`ContainerSimulatorGovernance` & `NativeDeveloperStorage`）**：容器虚拟磁盘物理块 vs 稀疏逻辑体积对账新增 Podman Machine 与 Apple Container（共 6 类容器栈）；`xcrun simctl delete unavailable` 确认弹窗展示逐台失效设备与体积预演清单；开发工具存储治理新增基于 `brew cleanup --dry-run -s` 的预演与 `brew cleanup -s` 受控执行闭环。
- **只读 MCP 受控一键接入扩展至 7 款客户端（`CLIMCPIntegration`）**：新增支持 Windsurf（`~/.codeium/windsurf/mcp_config.json`）、Gemini CLI（`~/.gemini/settings.json`）与 Zed（`~/.config/zed/settings.json` `context_servers`，含 JSONC 注释文件失败关闭保护）。

### Performance & Fixed

- **后台零子进程静默轮询优化（`LocalModelRuntimeDiscovery` & `IncidentFlightRecorder`）**：引入原生 `proc_pidinfo` + 回环非阻塞探针前置门禁（闲置态 `< 1 ms` 直接返回，零 `lsof`/`ps`/`launchctl` 子进程，零关闭端口 HTTP 请求）并修复后台静默轮询触发 `.discovering` 闪烁及时间戳变动引发的冗余快照重写；为异常黑匣子 60 秒轮询引入内核态 `SystemMemoryProbe` 两段式惰性边沿判定，大幅降低 `--menubar-only` 常驻 CPU 尖峰。
- **本地模型状态栏圆点与读数光学居中修复**：修正 `LocalModelMenuBarController` 状态圆点硬编码左上偏移导致的基线与水平重心歪斜。

## [0.14.0] - 2026-12-03

> 容器虚拟磁盘与 Xcode 模拟器深层治理 + CLI/MCP 受控一键接入助手 + 官方 Homebrew Tap 版：在「空间治理」工作台新增「容器与模拟器」子页，离线直接对账 Docker Desktop / OrbStack / Colima / Lima 虚拟磁盘 APFS 物理块与稀疏逻辑体积差额，提供数据卷（Volumes）100% 硬只读锁下的受控 BuildKit / `<none>` 悬空层清理与带运行态锁定的 Xcode CoreSimulator 旧设备及共享 `dyld` 缓存废纸篓治理；在「设置 → 高级」上线免 `sudo` `~/.local/bin/cleannest` 软链管理与先预览脱敏 Diff + 同目录 `0600` 原配置备份的 Claude Desktop / Cursor / Claude Code / Codex 一键只读 MCP 接入助手；扩展只读 CLI 至 7 项命令（新增 `cleannest containers`）、只读 MCP 至 14 项工具（新增 `cleannest.container_simulator_audit`），接入 `WidgetKit` 双端描述文件自动发现脚本，并同步上线官方 `brew install --cask n9896027/tap/cleannest` 分发；App、扫描服务、登录项、CLI、小组件扩展与 MCP 统一为 0.14.0（Build 63）。

### Added

- **容器虚拟磁盘稀疏对账与受控清理（`ContainerSimulatorGovernance` & `ContainerSimulatorMutator`）**：新增「空间治理 → 容器与模拟器」，无需启动守护进程即可直接核验 Docker Desktop、OrbStack、Colima 与 Lima 虚拟磁盘的真实 APFS 物理分配块（`totalFileAllocatedSizeKey`）与表观稀疏逻辑体积差额；在线时读取 `docker system df` 分类账本，对 `Local Volumes` 与运行中容器实施 100% 硬编码只读锁，仅对 BuildKit 悬空缓存（`docker builder prune -f`）与无标签 `<none>` 悬空镜像层（`docker image prune -f`，绝不传 `-a`）提供二次确认与执行前后 APFS 可用空间复验。
- **Xcode CoreSimulator 深层治理与废纸篓恢复**：只读汇总本机模拟器设备（区分 `Booted` 运行锁、`Available` 只读与 `Unavailable` 旧版设备）、系统级 Cryptex 运行时镜像与 `~/Library/Developer/CoreSimulator/Caches` 共享缓存；只要存在任意 `Booted` 模拟器或缓存目录内检出符号链接即失败关闭拒绝清理，闲置确认后将共享缓存子项安全移入 macOS 废纸篓。
- **应用内 CLI 软链与 AI 客户端只读 MCP 受控一键接入助手（`CLIMCPIntegration`）**：在「设置 → 高级」支持免 `sudo` 一键创建/更新/移除 `~/.local/bin/cleannest`（遇非 CleanNest 同名文件自动失败关闭保护），并支持对 Claude Desktop、Cursor、Claude Code 与 Codex 执行「脱敏 Diff 预览（严禁读取或展示兄弟服务密钥）+ 同目录 `0600` 毫秒级防撞名备份 + `mtime`/体积 TOCTOU 复核」的无损 JSON/TOML 接入与移除。
- **只读 CLI 第 7 命令与只读 MCP 第 14 工具**：新增 `cleannest containers [--json]` 与 `cleannest.container_simulator_audit`，输出全部经主目录路径与设备 UDID 脱敏。
- **`WidgetKit` 双端 Developer ID 描述文件自动发现（`scripts/discover-widget-profiles.sh`）**：自动扫描校验本机 Xcode / MobileDevice 目录下的 `NC33STD88A` 双端未过期描述文件及 App Group 一致性，并在「桌面小组件」页面实时披露 `.appex` 内嵌状态。

### Fixed

- **磁盘扫描异步取消单测确定性收敛（`NativeDiskAnalyzerTests`）**：引入零忙等 `CancellationBarrier` 取代固定休眠竞争窗口，彻底消除高负载 CI Runner 上 `testCancellationPropagatesIntoDetachedScanner` 的偶发调度竞态。

### Verification and known limits

- 全量 XCTest 执行 **504 项，0 失败，2 项按条件跳过**；`CleanNestSelfTest` 全部检查通过；三语言严格源码审计通过（`Localizable.xcstrings` 简/英/繁各 **3,743** 键，`source_static_missing=0`、`source_dynamic_requires_review=0`）。详见 `docs/VERIFICATION-0.14.0.md`。

## [0.13.2] - 2026-12-02

> 钛银光学与深空黑钛棱镜全面焕新版（Titanium Optical & Space Black Obsidian Prism，对齐 `yuan-ui-design` v2.7 与 `0kzh/glisse` 液态玻璃规范）：彻底告别旧版草本绿与泛黄纸底，确立「阳极氧化亮银电光钴蓝（默认浅色）+ 深空黑钛冰川青棱镜（暗色）」双态精密硬件美学；升级 `BrandMark` 与全套 `AppIcon.icns` 为精密光学遥测环徽标，新增 44 刻线 APFS 光栅游标尺、实时硬件遥测胶囊与垂直刻度模型容量标尺，结合 `macOS 26+` 原生 `.glassEffect` / `.buttonStyle(.glass)` 与 `glisse` 斜向高光回退，全量统一 5 大工作台、设置、全域自由拖拽磁吸桌面轻卡片 HUD 与 `⌘K` 命令面板；App、扫描服务、登录项、CLI、小组件扩展与 MCP 统一为 0.13.2（Build 62）。

### Added

- **钛银浅色 / 黑钛深色 / 跟随系统三态外观持久化（`AppAppearancePreference`）**：默认启用冷冽钛银浅色（`#E5EBF3` 外壳 + `#F9FBFF` 光学舞台），支持在侧边栏底栏单点切换或在「设置 → 常规 → 界面外观」分段胶囊中实时切换为深空黑钛棱镜暗色（`#090C13` 底盘 + `#0F1521` 暗舱）或跟随 macOS 系统外观。
- **精密硬件遥测仪表组件与 Apple Liquid Glass 光学层（`CNVernierAllocationBar`、`CNTelemetryTag`、`CNLiquidGlassModifier`）**：驾驶舱新增 44 刻线 APFS 空间光栅游标尺、实时 `Darwin.sysctlbyname` 芯片/机型标识与 `CPU / 温度 / 监听端口` 液态玻璃遥测胶囊；在 `macOS 26+`（`#if compiler(>=6.2)`）启用系统原生 `.glassEffect` 与 `.buttonStyle(.glass)`，并为 `macOS 14–15` 及“降低透明度”提供 `0kzh/glisse` 斜向高光边缘回退。

### Changed

- **全源统一精密光学环品牌徽标（`BrandMark` & `CleanNestIconGenerator`）**：将侧边栏、关于页、状态栏弹窗与 `AppIcon.icns`（16px–1024px 全尺寸）统一升级为阳极氧化钛黑电光钴蓝底盘 + 双轨分段光学遥测弧 + 冰川青发光核心，彻底移除旧版绿叶符号。
- **驾驶舱 `7:5` 精密硬件双主卡与工程矩阵台账（`OverviewView`、`UnifiedMemorySandboxCard`）**：左侧空间主卡整合 44 刻线光栅游标尺、钛黑/钛白阳极氧化主操作按钮（`CNCeramicActionButton`）与液态玻璃次级入口；右侧统一内存沙盘采用电光钴蓝/光学青/超群蓝频谱条与 6 档垂直刻度标尺（`3B–120B`，高亮峰值可装档位）；下半屏升级为带协议徽章（`0.0.0.0`、`TCC`、`< 8KB`、`MCP`、`IOKit`）的无外框双栏矩阵台账。
- **全量 5 大工作台、磁盘空间地图、桌面轻卡片与小组件零绿统一**：重映射磁盘空间地图受保护目录为冷调钛钢灰（消除根目录大面积警示红棕块），升级空间治理底部操作栏为悬浮液态玻璃容器，并通过次级玻璃按钮 `.tint(nil)` 隔离彻底消除控制栏染色污染；`DesktopWidgetHUD` 与 `CleanNestWidgets` 同步切换至电光钴蓝与冰川青光谱。

### Fixed

- **桌面轻卡片 HUD 全域自由拖拽、多屏穿越与磁吸对齐修复（`DesktopWidgetHUD`）**：修复非激活桌面层 `NSPanel`（`canBecomeKey = false`）仅依赖 `isMovableByWindowBackground` 时被 `NSHostingView` 手势与右键菜单吞噬事件、在 Finder/桌面或后台状态下无法直接拖移卡片的根因；在 `DesktopWidgetPanel.sendEvent` 实现 `3.5pt` 阈值事件级屏幕坐标拖拽拦截、`acceptsFirstMouse` 首次点击直通、拖移松手越界取消防误触、兄弟卡片 `7pt` 边缘磁吸对齐（按住 `⌥` 可跳过）及跨多显示器无缝拖放，并同步跟随应用三态外观偏好。
- **深浅双模式与实机快照巡检增强（`SnapshotCapture`）**：支持 `CLEANNEST_SNAPSHOT_LIVE=1`、`CLEANNEST_SNAPSHOT_APPEARANCE=light|dark`（默认 `light`）与 `CLEANNEST_SNAPSHOT_PALETTE=1` 零副作用自动抓拍及模态 Sheet 安全收尾，快照运行期间自动跳过状态栏与桌面轻卡片常驻挂载，不干扰本机已安装运行实例。

## [0.13.0] - 2026-12-02

> 运行控制平面（Runtime Control Plane）大版本：新增孤儿 MCP 与 Agent 进程树实时治理、原生 Socket 本机端口与 Git Worktree 雷达、Apple Silicon 统一内存五维沙盘与异常时刻黑匣子、新机与开发环境深度体检（含 IOKit 电池与 NVMe S.M.A.R.T. 只读探针）、双轨桌面轻卡片 HUD / 条件化官方 `WidgetKit` 扩展、内置只读 `cleannest` CLI 与 MCP 3.0（13 项只读工具），并将一级侧边栏由 11 栏重构为任务导向的 5 大工作台；App、扫描服务、登录项、CLI、小组件扩展与 MCP 统一为 0.13.0（Build 60）。

### Added

- **孤儿 MCP 与 Agent 进程树实时治理（`AgentProcessTopology` & `OrphanProcessReaper`）**：基于原生 BSD/Darwin `proc_listallpids` / `proc_pidinfo` / `proc_pidpath` 与内存态短生命周期 `KERN_PROCARGS2` 分类（经 `CommandArgumentRedactor` 强制脱敏凭据段与主目录路径，永不落盘原始参数与环境变量），沿 `ppid` 祖先链将当前用户 AI/MCP/无头浏览器进程归类为「活跃挂载（锁定保护）」「受管守护（只读跳转）」与需同时满足 5 项白名单/时长（`>= 15 分钟`）条件的「孤儿候选」；新增「运行控制 → 孤儿与进程树」拓扑视图与默认全不勾选、无静默自杀开关的受控回收抽屉。
- **原生零子进程本机端口雷达与 Git Worktree 归属映射（`LocalPortRadar`）**：无需 `lsof` 或 root，直接通过 `PROC_PIDLISTFDS`、`PROC_PIDFDSOCKETINFO` 与 `PROC_PIDVNODEPATHINFO` 枚举当前用户 TCP 监听端口、区分回环（`127.0.0.1`/`::1`）与局域网暴露（`0.0.0.0`/`::`，高亮安全提醒），并自进程 `cwd` 向上最多 8 层解析 `.git` 目录或 Worktree `gitdir:` 指针，自动映射仓库名、Worktree 名、分支与所属 Agent 工作区；支持常用开发端口 / Git Worktree / 局域网暴露过滤及 Finder 定位、复制回环地址与受保护进程退出确认跳转。
- **Apple Silicon 统一内存五维沙盘与异常时刻黑匣子（`UnifiedMemorySandbox` & `IncidentFlightRecorder`）**：在「驾驶舱」嵌入互斥五维内存归因条（内核与压缩内存、本地模型运行时、Agent 与 MCP 栈、容器与虚拟机、常规应用，差额归入空闲与可回收缓存，严格守恒 `<= 100%` 物理内存）与 6 档本地模型安全装载试算器（`3B` / `7B/8B` / `14B` / `32B` / `70B` / `120B Q4`，支持切换「假设先卸载当前驻留模型」对比）；新增边缘触发 + 10 分钟同因冷却的异常时刻黑匣子（内存压力跃迁、5 分钟 Swap 净增 `>= 4 GiB`、CPU 温度 `>= 90.0°C` 或热状态 `.serious`/`.critical`），按 `< 8 KB`/条、FIFO 最多 50 条将脱敏快照落盘至 `incident-snapshots.json`，并在趋势图叠加可点击事件锚点与「设置 → 历史与存储」独立条数展示/清空闭环。
- **新机 / 开发环境深度体检与原生 IOKit 硬件寿命探针（`MacDevDoctor` & `HardwareLongevityProbe`）**：新增原生 `IOKit` `AppleSmartBattery` 电池循环次数、健康度百分比与实时充放电瓦数探针（无内置电池机型诚实返回 `.noInternalBattery`）以及 `IONVMeController` / `IOBlockStorageDriver` 辅以只读 `diskutil info -plist /` 的 NVMe S.M.A.R.T. 与主机累计读写探针（不虚构磨损百分比）；新增零外部子进程 Mach-O 头部 4 KB 架构审计（扫描 `/Applications`、`~/Applications` 与常用 CLI 目录前 500 个二进制及运行中 `P_TRANSLATED` Rosetta 2 进程）、全局 `LaunchAgents` 健康审计（`<= 512 KB` 非软链解析）以及 Xcode CLT、`PATH` 顺序/多版本遮蔽与失效软链只读体检。
- **双轨桌面小组件方案（原生桌面轻卡片 HUD 与可选 `WidgetKit` 扩展）**：新增 `< 4 KB` 脱敏原子快照引擎 `WidgetSnapshotStore`；默认零权限、零 Profile 启用 3 款原生桌面常驻 `NSPanel` 毛玻璃轻卡片（「AI 内存与模型卡」「空间与工作区卡」「运行守卫卡」，支持桌面层级常驻、窗口覆盖自动降透明度、位置锁定与「账本与习惯 → 桌面小组件」实时预览配置）；同步交付 `CleanNestWidgets` 官方 `WidgetKit` 扩展目标及条件化 `.appex` 打包门禁，保持默认与 CI 构建 100% AMFI 启动安全。
- **官方内置只读 `cleannest` CLI 与只读 MCP 3.0**：随 App 内置 100% 只读命令行工具 `Contents/Helpers/cleannest`，支持 `status`、`ports`（`--port` / `--worktrees-only` / `--lan-only`）、`orphans`、`doctor`、`scan --dry-run` 与 `version`，全量支持 `--json` 结构化输出，并在「设置 → 高级」提供路径与软链接入指引；`CleanNestMCP` 同步新增 `cleannest.agent_process_tree`、`cleannest.listening_ports`、`cleannest.memory_sandbox` 与 `cleannest.dev_doctor` 4 项脱敏只读工具（共 **13 项**），与 CLI 共享 `CleanNestCore` DTO。

### Changed

- **一级侧栏「11 栏 → 5 大工作台」信息架构重构**：将平铺侧边栏收敛为任务导向的 5 大工作台——**驾驶舱**（`⌘1`：总览与内存沙盘）、**运行控制**（`⌘2`：孤儿与进程树 / 端口与 Worktree / 本地模型 / Agent 工作区）、**空间治理**（`⌘3`：清理空间 / 磁盘浏览 / 应用卸载，顶栏附只读「系统数据」快捷清单）、**体检与状态**（`⌘4`：新机与开发体检 / 系统状态 / 系统维护）、**账本与习惯**（`⌘5`：活动记录 / 清理习惯 / 桌面小组件）及底部固定**设置**（`⌘,`）；保留 `⌘[` / `⌘]` 历史前进后退、`⌘K` 实体感知命令面板、旧深链与 `CLEANNEST_SNAPSHOT_PAGE` 路由兼容，以及切离运行页面 15 秒自动释放重型快照的内存保护机制。
- **构建与发布验证链升级**：`build.sh`、`scripts/build-installer.sh` 与 `scripts/verify-release-candidate.sh` 统一纳管 `Contents/Helpers/cleannest`（避开大小写不敏感 APFS 卷与 `Contents/MacOS/CleanNest` 路径冲突）的独立签名、版本 JSON 校验与 Universal 2 `lipo -archs` 检查，并在同时提供有效双端 Apple Developer Portal Provisioning Profile（Team `NC33STD88A`）时按由内向外顺序条件化打包签名 `Contents/PlugIns/CleanNestWidgets.appex`。

### Fixed

- **桌面轻卡片、Widget 快照与黑匣子运行守卫计数保活**：引入轻量 `RuntimeGuardSummaryCache` 与纯 Socket 探针 `LocalPortRadarScanner.scanListeningSummaryAsync`，修复离开「运行控制」15 秒释放重型快照后监听端口数与孤儿计数在桌面轻卡片、「桌面小组件」预览、`widget-snapshot.json` 与黑匣子遥测中回落为 `0` 的问题；手动刷新快照立即执行轻量后台探测，关闭桌面轻卡片时零新增后台轮询。
- **TCP 端口徽章与 PID 去除千位分隔符**：在 `LocalPortRadarView`、`RuntimeProcessTreeView` 与 `UnifiedMemorySandboxCard` 中改用 `Text(verbatim:)` 与 `String(pid)` 渲染端口号及进程 PID，消除本地化数字格式化导致的 `:3,773`、`PID 48,658`、`宿主 PID 3,126` 等异常千位逗号，并同步三语词条。
- **磁盘空间图超 16 项回退色与键盘监听隔离**：`DiskTreemapView` 对超出 `DiskEvidence` 16 项上限的子目录回退调用零 I/O `DiskAISafetyPolicy` 分类色（不再硬编码警示红），并为 `DiskLedgerKeyMonitor` 补齐模态 Sheet、`QLPreviewPanel` 与中文输入法 `hasMarkedText()` 防误触保护。
- **桌面轻卡片与键盘、辅助功能改进**：优化半透明桌面轻卡片底层遮罩与深浅色文字/胶囊对比度并将驾驶舱空态黑匣子横幅 CTA 统一导向「趋势时间线」（趋势页无异常时同步呈现待命条）；冷启动首次同步 `widget-snapshot.json` 前先加载磁盘快照并执行单次轻量纯 Socket 端口探针，避免关闭桌面轻卡片时先写入 `listeningPortCount: 0`；移除 `MacDevDoctor` 3 条建议文案中的字面 Markdown 反引号；为驾驶舱与桌面小组件页 3 个开关控件补齐显式 `.accessibilityLabel`。

### Security

- **AMFI 防崩与零新增敏感 TCC 权限**：主应用 `Resources/CleanNest.entitlements` 保持非沙盒且仅保留 `com.apple.security.automation.apple-events`，未在缺少官方双端 Profile 时写入 `app-sandbox` 或 `application-groups`；全版零引入 `ScreenCaptureKit`、`AXUIElement` 或特权 root 辅助进程。
- **孤儿回收四元组 TOCTOU 复核与只读边界**：`OrphanProcessReaper` 在 `SIGTERM` 与二次确认 `SIGKILL` 前均实时重核 `(pid, startSeconds, ownerUserID, executablePath)`、路径 SHA-256 指纹与 `ppid == 1` 不变量，并写入活动审计记录；`cleannest` CLI 与 `CleanNestMCP` 全部 13 项工具均维持编译期与运行期 100% 只读。
- **失效 LaunchAgent 最小权限隔离**：`SafePathPolicy.resolvedOrphanedUserLaunchAgentPlistTarget` 仅允许将 `~/Library/LaunchAgents` 下经身份核验且 `<= 512 KB` 的单个常规失效 `.plist`（拒绝软链、目录与跨卷路径）移入废纸篓并纳入 `CleanupExecutionLedger` 恢复链，系统级 `/Library/LaunchAgents` 永远保持 100% 只读。

### Verification and known limits

- 全量 XCTest 执行 **495 项，0 失败，2 项按条件跳过**（较 `0.12.9` 净增 **90 项**单测，覆盖进程拓扑与孤儿回收、本机端口与 Worktree 雷达、统一内存沙盘、异常黑匣子、硬件寿命探针、开发体检、LaunchAgent 废纸篓安全、Widget 快照存储、CLI 与 MCP 3.0）；`CleanNestSelfTest` 全部检查通过。
- 三语言严格审查通过：`Localizable.xcstrings`、简体中文、English、繁體中文各 **3596** 个非空条目，`source_static_missing=0`、`source_dynamic_requires_review=0`；四份 `Resources/*Info.plist` 与 `CleanNestVersion` 统一为 `0.13.0`（`Build 60`）；`git diff --check` 通过。
- 工作区内 Release 构建（`arm64` thin，签名身份 `Developer ID Application: renkai zhang (NC33STD88A)`，未公证）与 `codesign --verify --deep --strict` 通过；`Contents/Helpers/cleannest` 6 项只读命令（`version`、`status`、`ports`、`orphans`、`doctor`、`scan --dry-run`）实机 JSON 冒烟全绿；本机 Apple M4 Max（`Mac16,6`，128 GB，macOS 27.3）完成两轮实机界面检查（12 张初测截图、17 张复核截图），并验证四项界面与无障碍改进。详见 `docs/VERIFICATION-0.13.0.md`。
- 本分支尚未执行 `x86_64 + arm64` Universal 2 打包、Developer ID Installer 签名与 Apple `notarytool` 公证装订 PKG 流程，未在配置双端 Apple Developer Portal Profile 的签名机上实测官方 `WidgetKit` `.appex` 装机，亦未覆盖 Intel 实体机、无电池台式机/无风扇机型、macOS 14 干净首装及 48 小时连续休眠唤醒耐久压测。

## [0.12.9] - 2026-11-30

> 面向 AI 与开发者工作流的旗舰能力与实机精修版本（经过 5 轮独立真机视觉测试和多维度质量评审，综合评分由 `81.0` 提升至 `92.5 / 100`）：新增 iCloud 安全 Quick Look 预览与懒加载缩略图、按需进程级 CPU% 归因、清单锚定的陈旧项目与 Agent Worktree 构建产物扫描、应用排序/拖放预览与证据门控孤立残留治理、本地模型磁盘工作台、前置磁盘交互空间图与大旧文件透视、Xcode 与现代工具链扩面，以及键盘优先导航与实体感知 `⌘K` 命令面板；App、扫描服务、登录项和 MCP 统一为 0.12.9（Build 59）。

### Added

- **iCloud / `SF_DATALESS` 失败关闭的原生 Quick Look 与受限缓存缩略图**：在安全清理行、详情面板（含重复文件保留副本）与磁盘浏览文件行支持 `Space` 键与行内快速查看，并提供受限内存缓存（`96` 项 / `8 MB`）的 `QLThumbnailGenerator` 缩略图；`FilePreviewSafetyPolicy` 在发起任何预览前先拦截未下载的 iCloud 占位符、`.icloud` 存根、`SF_DATALESS` 文件、符号链接与目录，杜绝触发隐式云端下载。
- **按需进程级 Top CPU% 与内存归因**：基于原生 BSD/Mach `proc_pid_rusage` 与 Mach timebase 实现零外部 CLI、零闲置开销的按需进程级 CPU% 差分采样（仅在打开菜单栏弹窗或系统状态「进程」页签时采样）；菜单栏弹窗新增只读 Top 5 CPU / Top 5 内存 App 归因并可直跳系统状态受保护退出流程，「系统状态 → 进程」支持 CPU% / 内存占用切换与悬停/展开期排序防抖锁定（`ProcessGroupOrderStabilizer`）。
- **显式授权、清单锚定的陈旧项目与 Agent Worktree 构建产物扫描器**：仅扫描用户通过 `NSOpenPanel` 手动添加且通过安全根校验的工作目录（拒绝 `/`、`~`、`/System`、`~/Library` 与符号链接），在独立 XPC `CleanNestScanner` 内有界遍历 9 类清单锚定构建目录（`node_modules`/`.next`/`dist`、`target`、`.build`、`.venv`/`__pycache__`、`build`/`.gradle`），按源码最新 mtime 判定不活跃天数（默认 ≥14 天，可选 7/14/30/60/90 天），只读标记 Git 脏工作区与 Worktree，默认不勾选，确认后走废纸篓优先、inode 重验与 `CleanupExecutionLedger` 恢复链。
- **应用卸载升级与证据门控孤立残留扫描**：集成可选 Spotlight `kMDItemLastUsedDate`（缺失时诚实显示「未知」），支持按名称/体积/上次打开排序与只读 `.app` 拖放依赖地图预览；新增「孤立残留」分栏（`OrphanedLeftoverScanner`），严格限定 `~/Library/{Caches,Saved Application State,HTTPStorages,Preferences}` 精确反向 DNS 目录，执行含递归嵌套 Bundle ID（`.app`/`.appex`/`.xpc`/`.framework`/`.bundle`）、运行进程可执行路径、嵌入 SDK/活跃运行时缓存交叉核验在内的多重过滤，隔离 4 KB 无佐证独立 plist 为只读参考、移除一键全选，并接入 `CleanupExecutionLedger` 一键恢复。
- **本地模型磁盘工作台**：取消原有 24 行展示上限，补齐搜索、来源筛选（全部 / Ollama / Hugging Face / LM Studio / MLX）、排序（独占/逻辑体积/修改时间）与分页；新增离线 `HF_HUB_OFFLINE=1` 下带白名单与锁定复核的单模型 `hf cache rm --dry-run` 预演移除通道，以及在 `ollamaGraphIsComplete == true` 时的闲置 `>=24h` Ollama `-partial*` 孤儿块废纸篓清理与账本恢复。
- **前置磁盘交互空间图、大/旧文件透视与顶层 APFS 可清除空间说明**：将支持「类型 / 陈旧度」双色切换的可折叠 `DiskTreemapView` 前置至磁盘浏览主页（自动折叠 `<6pt` 极小色块为「其他 N 项」避免不可见 AX 覆盖），上线可搜索/按体积与账龄筛选/排序的「大文件与旧文件」透视视图，并在顶层容量卡旁边透明披露 `availableForImportantUsageBytes`（「系统另估可回收，不保证立即释放」）。
- **Xcode 与现代开发工具链扩展覆盖**：`CleanupScanner` 与 `SafePathPolicy` 同步新增 iOS/watchOS/tvOS `DeviceSupport`（30 天）与 SwiftPM/Bun/Yarn 缓存（14 天嵌套 mtime 守卫）；新增结构化 `~/Library/Developer/Xcode/Archives`（`.xcarchive`）手动复核解析（明确提示 dSYM 符号化影响、默认永不勾选）；在 Agent 工作区新增严格只读的 `xcrun simctl runtime list -j` 审计与 Xcode 设置引导单。
- **键盘优先导航与实体感知 `⌘K` 命令面板**：升级 `FeatureSearchView` 支持 `↑`/`↓`/`Return` 选择、中文输入法 IME `hasMarkedText()` 防误触保护与零 I/O 内存实体索引（跨已安装应用、本地模型、已检出/缓存 Agent 与系统数据类目直达只读页面）；绑定 `⌘1–⌘9` 侧栏跳转、磁盘浏览 `⌘↑`/`⇧⌘R`/`↑`/`↓`/`Return`（联动 `ScrollViewReader` 自动滚动）及多页 `⌘F` 搜索聚焦。

### Fixed

- **SafePathPolicy 策略一致性与实机视觉/AX/并发精修**：补齐 `~/.cargo/registry/cache` 在 `SafePathPolicy.cleanupRoots` 的策略对齐并增加自动化规则-根路径一致性测试；修复 `AgentAllocationBar` 宽条溢出、分段选择器泄漏内部标签、总览与活动 AX 裸 UUID/双重句号、`CleanupRow` 目录行无效快速查看按钮及右列对齐抖动、`ApplicationsView` 排序切换触发的 `NSTableView` 重入与 SwiftUI 视图更新期发布告警（安全签名查验移出主线程）、1 小时趋势图最右时间戳裁剪、持久化系统数据 `/RedactedHome/` 路径未还原真实目录、以及 `InlineBanner` 在引导弹窗内被单行截断等问题；全面清除历史「外部引擎」文案并补齐多处 VoiceOver 辅助功能标签。

### Verification and known limits

- 全量 XCTest 执行 **405 项，0 失败，2 项按条件跳过**（较 `0.12.8` 新增 51 项核心与安全回归测试）；`CleanNestSelfTest` 全部检查通过。
- 三语言严格审查通过，`Localizable.xcstrings`、简体中文、English、繁體中文各 **3235** 个非空条目，`source_static_missing=0`、`source_dynamic_requires_review=0`。
- 本机 Apple M4 Max（`Mac16,6`，128 GB，macOS 27.3.0）上完成 6 轮独立真机 Peekaboo Retina 视觉巡检与 5 轮独立质量复评（零崩溃、零回滚，总分 `81.0 → 92.5 / 100`，`P0 = 0`）。详见 `docs/VERIFICATION-0.12.9.md`。
- 本 PR 为候选分支推送，尚未执行 Universal 2 Developer ID 签名与 Apple `notarytool` 公证打包；剩余低优先级优化（磁盘 Treemap 超 16 项回退色与只读 IOKit 硬件健康/LaunchAgents 审计）已记录在验证文档待后续迭代。

## [0.12.8] - 2026-11-30

> 全页面真机硬件与交互体验精修版本：修复 Apple Silicon（含 M4 Max）AppleSMC 静音停转风扇误报不可用、CPU/电池温度传感器读数偏差，重构清理执行账本与恢复交互，并补齐 12 个功能面的信息层级、导航精准度与清理习惯泛化能力；App、扫描服务、登录项和 MCP 统一为 0.12.8（Build 58）。

### Fixed

- **Apple Silicon 风扇静音停转与 CPU / 电池温度传感器修复**：`ReadOnlyAppleSMC` 校验内核调用返回码并允许 `FNum`／`F*Ac` 读取 `0.0`，解决 M4 Max 等机型风扇在静音停转（`0 RPM`）时被误判为「当前硬件未返回有效值 / 暂不可用」的问题；更新 M4 处理器核心温度键（`Te04`–`Te0T`、`Tex0`–`Tex3`）并过滤固件占位底值 `40.0°C`，避免拉低真实 CPU 温度；`AppleSmartBattery` 未返回顶层温度时自动回退至 AppleSMC 电池传感器（`TB0T`/`TB1T`/`TB2T`）；收紧风扇热协同告警阈值（仅在中高负载运转时触发），消除最低转速下的重复噪音告警。
- **清理执行账本与清理流程体验重构**：彻底移除界面与活动副标题中的 36 位裸 UUID，改以自然时间标题（如「今天 03:46 · 12 项 · 1.50 GB」）与按次折叠卡片呈现；逐项实时校验废纸篓文件存活性，已从废纸篓清空的项目不再显示绿色「已移入废纸篓」或失效恢复按钮；新增「全部恢复」「在废纸篓中显示」「刷新废纸篓状态」「清理已清空记录」与单条「移除此记录」，APFS 空间对账细节默认折叠；清理页按状态智能分层（有可恢复/未完成记录置顶展示，纯已清空历史沉底收纳），搜索新增清除按钮与命中分组自动展开，扫描选项变动后提示重新扫描，「查看详情」全面开放给全部候选类别并展示重复文件保留证明。
- **系统状态页设备概况、二进制内存口径、真实 App 图标、趋势与告警治理**：替换「设备信息」Tab 中固定显示 `0% — 参考` 坏环为真实硬件与运行概况卡片（`HostHardwareSummary`：芯片型号、机型标识、macOS 版本、核心与内存、运行时长、热状态与风扇状态）；新增 `CleanNestFormatting.memoryBytes` 二进制内存口径（128 GB 物理内存与进程足迹与 macOS 活动监视器/关于本机一致，不再按十进制显示 `137.44 GB`）；「内存进程」按 `.app` 路径渲染真实系统 App 图标；「趋势与告警」将「资源趋势」置顶于告警时间线之上、修复「持续采样」胶囊被横向压扁、并新增「CPU 温度」趋势切换；告警历史新增按指标筛选、展开全部与「清空记录…」确认操作。
- **Agent 工作区工具账本可达性、客户端路径过滤与首屏层次重构**：修复未完成概览扫描前点击「工具账本」被旧摘要截断导致原生工具不可见的缺陷；`AgentDesktopProductInventory` 仅纳管 `/Applications`、`/System/Applications` 与 `~/Applications` 下的标准安装位置，过滤 `~/Documents/.../samples/` 等样本误检；将 Agent 空间占用概览提前至客户端卡片之前，单副本客户端改显「已验签 · 团队 …」并默认折叠超出 6 款的客户端列表；重新接入规则目录更新/导入/运行关系折叠区、消除历史版本号文案与英文枚举原词。
- **全站实机视觉巡检打磨与导航统一**：修复「应用卸载」空态垂直居中导致的顶部空白、「设置 → 历史与存储」缺失 SF Symbol 图标、「磁盘浏览」右上角 `Menu` 下拉箭头漂移、「清理空间」应用日志分组说明居中对齐、「活动记录」历史条目展示层净化旧版 36 位裸 UUID、「清理习惯」示例文件名去重、「设置 → 菜单栏」2×2 均衡布局与温度单位预览、「设置 → 本机 AI」缺失目录友好名称，以及「本地模型」主页与菜单栏停止态文案精简和紧凑弹窗布局；菜单栏弹窗补齐「其他本机指标」，本地模型停止态启用模板图标；「总览」点「重新扫描」立即切入清理页显示进度，「系统数据」启动即加载持久化快照并真实展示 `claude-code-vm`，维护页新增「全部只读诊断」，全站统一 `CNTheme.contentMaxWidth` 宽屏阅读边界与精准设置分栏跳转。

### Added

- **清理习惯跨文件泛化与待确认记录整理**：`EvolutionMemory` 为安装包、压缩包、截图、图片、视频、音频、重复文件与日志新增同簇（类别、位置、风险、账龄）一致启用规则泛化回退（遇矛盾规则失败关闭、精准路径规则仍优先），让已启用习惯对新扫描文件真正生效；自动控制单簇待确认记录上限并提供「整理待确认记录」一键折叠，保留累计选择次数统计。
- **回归测试与演示覆盖补强**：新增 `RealMachineAudit0128Tests` 12 项回归测试；`SnapshotCapture` 与演示数据补充子页签环境参数与清理账本联动样例。

### Verification and known limits

- 全量 XCTest 执行 **354 项，0 失败，2 项按条件跳过**（含新增 `RealMachineAudit0128Tests` 12 项测试）；`CleanNestSelfTest` 全部检查通过。
- 三语言严格审查通过，`Localizable.xcstrings`、简体中文、English、繁體中文各 **2934** 个非空条目，`source_static_missing=0`、`source_dynamic_requires_review=0`。
- 本机 Apple M4 Max（`Mac16,6`，128 GB，macOS 27.3.0）真机探针与全页面 Retina 实机视觉二次巡检全部通过：风扇显示 `0 RPM · 静音停转`、CPU/电池双温实测准确、内存按二进制口径显示 `128 GB`、13 项视觉与交互问题全部复核清零。详见 `docs/VERIFICATION-0.12.8.md`。

## [0.12.7] - 2026-11-30

> 真机精度与零误报收口版本：基于本机全页面真实环境对账，消除目录截断、文稿工程素材误扫、本地模型假阳性与 Agent 黑盒归类盲区，补齐内核交换空间与进程计数历史采样；App、扫描服务、登录项和 MCP 统一为 0.12.7（Build 57）。

### Fixed

- **清理候选命名完整性与文稿工程隔离**：修复 `CleanupScanner` 对含点号目录（如 `com.apple.*`、`com.openai.codex`）误调 `deletingPathExtension()` 导致同名截断的问题，并正确剥离 `.tar.gz`／`.tar.xz`／`.tar.bz2`／`.app.zip` 复合归档后缀；`DownloadMediaScanner` 遍历「文稿」与「桌面」时自动跳过代码仓库与 Agent 任务工作区（含 `.git`、`Package.swift`、`package.json`、`Cargo.toml`、`pyproject.toml` 等标记）；`ScannerWorker` 自动剔除已由「Agent 工作区」纳管的专属缓存与日志根目录，消除双通道重复提示。
- **系统数据内部符号链接测量口径与 Claude 虚拟机路径更新**：`FileTreeTraversalEvidence` 新增 `externalSymbolicLinkCount`，区分目录内相对软链别名与越界外部软链，避免目录内正常软链无故打断跨次涨跌对比；`SystemDataCatalog` `claude-vm` 同步支持新版 `claude-code-vm` 与旧版 `vm_bundles` 双路径测量。
- **后台采样与历史趋势指标补齐**：`SystemMemoryProbe` 新增 `sysctlbyname("vm.swapusage")` 原生交换区读写，`AppStore` 60 秒后台采样默认纳入轻量 `proc_listallpids` 进程计数，消除 `metrics.sqlite3` 与只读 MCP 快照中 `memory_swap_used_bytes`、`process_count` 长期为空的问题（`healthScore` 继续保持不虚构合成评分）。
- **本地模型假阳性消除与状态栏安静策略**：`LocalModelPlatformAdapterRegistry` 收紧进程识别为可执行程序名与 Python 模块入口（不再因普通 shell／grep／脚本参数含 `ollama` 触发 `runningUnverified`），合并同平台运行态与未启动守护项，消除无模型运行时菜单栏常亮 `!` 告警。
- **原生开发工具账本与内存进程可读性优化**：`uv cache size` 原始字节输出自动格式化为人类可读单位；`hf` CLI 已安装但默认缓存目录未创建时归为 `0 KB` 就绪态而非预演失败；Docker 未启动时友好提示并展示本机虚拟磁盘占用；`ProcessMemoryInspector` 利用 `proc_pidpath` 补全被内核 31 字节截断的辅助进程名，并精确标注 Electron `Renderer`／`GPU`／`Plugin` 辅助职责；`APFSReadOnlyDiagnostics` 将废纸篓有界遍历上限提升至 15 万项并保留未完整时的已测得下界；全局 `⌘R` 补齐「总览」与「本地模型」刷新覆盖。

### Added

- **Agent 真实工作区规则深挖与 Google Antigravity 官方验签**：内置规则升级至 `builtin-2026.11.30.2`；经本机官方样本验签新增 `Antigravity`（`com.google.antigravity`，Team ID `EQHXZ8M8AV`）至已验证客户端；大幅细化 `Codex`（`skill-evaluations`、`visualizations`）、`Kimi`（`daimon-share`、`kimi-claw`、`remote-control`）、`WorkBuddy`（`binaries`、`traces`、`blobs`、`security`）、`Hermes`（`hermes-agent`、`migration`）、`Pi Agent`（`npm`）及 `T3 Code`（`tools`、`scratch`）分类规则，将本机 9 个活跃 Agent 的 `unknown` 未识别体积压降超过 99.7%。
- **多副本应用共享数据保护与更新残留备份识别**：`ApplicationDependencyGraphBuilder` 检测到同一 Bundle ID 存在其他已安装副本（如双开应用）时，自动将共享 `~/Library/*` 目录降级为只读保护；`ApplicationScanner` 与 `SafePathPolicy` 支持识别 `/Applications` 下含完整 `Contents/Info.plist` 的 `.app.backup*`／`.app.old*` 孤儿备份包（隔离 `bundleIdentifier` 以零副作用清理备份本体），并在列表副标题区分同名包文件名；`ReadOnlyMCPServer` 为 `disk_evidence` 补充 `root_exists` 存活性标记，并为 `activity_log` 与「活动记录」页标记 `0.12.0` 前旧版外部引擎记录。

### Verification and known limits

- 全量 XCTest 执行 **342 项，0 失败，2 项按条件跳过**（新增 `RealMachinePrecision0127Tests` 10 项真机回归测试）；`CleanNestSelfTest` 全部检查通过。
- 三语言严格审查通过，`Localizable.xcstrings`、简体中文、English、繁體中文各 **2809** 个非空条目，`source_static_missing=0`、`source_dynamic_requires_review=0`。
- 本机真实开发机环境二次对账通过：清理目录名截断 `83 → 0`、文稿工程误扫 `17 → 0`、Agent 双通道重叠 `3 → 0`、本地模型假阳性清零、9 个 Agent 未识别体积 `~8.25 GB → ~20 MB`。详见 `docs/VERIFICATION-0.12.7.md`。

## [0.12.6] - 2026-11-30

> AI 与现代开发者存储闭环版本：打通本地模型磁盘账本、现代工具链原生治理、主流 AI IDE 规则库与只读 MCP 2.0；App、扫描服务、登录项和 MCP 统一为 0.12.6（Build 56）。

### Added

- **全平台本地模型磁盘账本（`LocalModelStorageLedger`）**：在原有 MLX 目录发现之外，新增跨 Ollama（`~/.ollama/models/manifests` 与 `blobs` 引用图）、Hugging Face Hub（`~/.cache/huggingface/hub`）、LM Studio GGUF（`~/.lmstudio/models`）与本地 MLX 目录的只读 inode 去重账本；精确区分单模型独占空间、跨模型共享层与中断下载孤儿块，串联运行态与 `ModelConfigurationReferenceInspector` 配置引用双锁，并对闲置无锁 Ollama 模型提供执行前重验签的官方 `ollama rm` 受控移除通道。
- **现代开发与 AI 工具链存储治理扩面**：`NativeDeveloperStorage` 新增 `uv`（`uv cache dir/size` 与离线 `uv cache prune`）、`pnpm`（共享仓库测量与 `pnpm store prune`，明确硬链接共享边界）、Xcode 不可用模拟器（`simctl list devices unavailable -j` 关机态核验与 `simctl delete unavailable`），并将 Git worktree 预演升级为支持包含多个子仓库的工作目录扫描；`CleanupScanner` 新增受账龄与 `lsof` 活跃预检保护的 Playwright 浏览器缓存、Cargo 下载缓存与 CocoaPods 缓存；「系统数据」清单支持一键直跳原生工具预演。
- **主流 AI IDE 与本机样本规则扩充**：内置规则升级至 `builtin-2026.11.30.1`；新增 `Cursor`、`Windsurf` 与 `T3 Code · Antigravity`（`~/.t3`、`~/.gemini`、`~/.mirasim`）只读工作区适配；经本机真实样本 Developer ID 与密封核验新增 `Amazon Quick`（`com.amazon.QuickWork.mac`，Team ID `94KV3E626L`）至已验证客户端，并将缺少 Apple 分发信任或本机完整样本的 `T3 Stardust`（本机 adhoc）、`Cursor`、`Windsurf` 列入待核验独立客户端（零猜测 Team ID，变更权限仍硬编码限定于 Codex／Claude）。
- **内置只读 MCP 2.0 与一键接入片段**：`CleanNestMCP` 新增 `cleannest.local_models` 与 `cleannest.system_data_summary` 两项脱敏只读工具（共 9 项）；「设置 → 高级」支持按 Claude Desktop / Cursor / Windsurf、Claude Code CLI、Codex（`config.toml`）及 Antigravity / T3 Code 一键复制接入配置，不主动改写外部配置文件。

### Security

- Ollama 清单解析如遇损坏 JSON、跨卷项、符号链接或扫描上限即触发失败关闭（`ollamaGraphIsComplete = false`），自动清空孤儿块判定并锁定移除按钮，杜绝误删共享底层 `blobs`。
- `ollama rm` 标签入参执行严格字符白名单与前缀校验，阻断选项注入与路径穿越；执行前实时重跑运行态探测与清单 SHA-256 校验。

### Verification and known limits

- 全量 XCTest 执行 **332 项，0 失败，2 项按条件跳过**（新增本地模型磁盘账本、现代开发工具链治理、AI IDE 规则边界与 MCP 2.0 共 10 项测试）；`CleanNestSelfTest` 全部检查通过。
- 三语言严格审查通过，`Localizable.xcstrings`、简体中文、English、繁體中文各 **2807** 个非空条目，`source_static_missing=0`、`source_dynamic_requires_review=0`。
- 工作区内 Release 构建通过，`CleanNest.app`、`CleanNestLoginItem.app`、`CleanNestScanner.xpc` 与 `CleanNestMCP` 实测均为 **0.12.6（Build 56）**，SPDX SBOM 与 `codesign --verify --deep --strict` 校验通过；尚未生成 Developer ID 签名与 Apple 公证的正式 Universal 2 PKG。详见 `docs/VERIFICATION-0.12.6.md`。

## [0.12.5] - 2026-11-30

> 纯代码架构与运行期性能优化版本，不做功能、界面交互、文案或安全边界调整；App、扫描服务、登录项和 MCP 统一为 0.12.5（Build 55）。

### Changed

- **状态层模块化拆分**：将原 6570 行单文件 `AppStore.swift` 按职责拆分为 `AppStoreModels.swift`、精简核心 `AppStore.swift` 及 10 个领域扩展文件（生命周期、Agent 工作区、本地模型、系统监测、清理、应用卸载、磁盘分析、系统维护、设置与更新、习惯与活动、演示数据），保持公开状态与交互行为零变更。
- **采样、IPC 与系统探测减负**：缓存 `mach_host_self()` 端口与系统页大小，消除高频采样下的 Mach send-right 累积；`ProcessMemoryInspector.topProcesses` 改为轻量内存排序后再解析前 N 个进程路径与 Bundle 信息；`NativeSystemMonitor` 复用 `SCDynamicStore`（物理网卡聚合模式下按需惰性读取）并缓存 `AppleSMC` `keyInfo` 与处理器温度键；菜单栏快捷键改为仅随配置变更同步，状态栏文本/双层图标增加签名去重以跳过无变化重绘。
- **扫描、活跃文件复核与哈希热路径优化**：新增零分配 `CleanNestHex.sha256`、快速规范路径 `CleanNestPath.fastNormalized` 与线程局部 `ByteCountFormatter`；`CleanupActivityPreflight` 引入排序路径二分索引，将批量清理与复核从 $O(N \times M)$ 降至 $O((N + M)\log N)$；`ZIPCentralDirectoryInspector` 改为零拷贝 `withUnsafeBytes` 读取，`CleanupFileIdentity` 合并为单次 `lstat`，`TreemapLayout` 消除切片拷贝，扩展名分类表与正则/格式化器改为静态复用。
- **SwiftUI 重绘抑制与 O(1) 视图索引**：`OverviewView` 用等值摘要隔离 2 秒采样全页刷新，`SettingsView` 与 `SystemViews` 按当前可见分栏门控实时样本流；`APFSDiagnosticsCard` 将最多 40 个文件的稀疏检查移出渲染计算属性；`DiskAnalyzeView`、`CleanupView`、`ActivityView` 合并重复过滤/分组遍历；`AppStore` 为 AI 建议、磁盘证据和内存进程分组建立 `didSet` 索引缓存，并复用基于 `stat` 校验的 `ApplicationIconCache`。

### Verification and known limits

- 全量 XCTest 执行 **322 项，0 失败，2 项按条件跳过，0 编译告警**（新增 4 项性能原语与活跃复核二分索引等价性回归测试）；`CleanNestSelfTest` 全部检查通过。
- 三语言严格审查通过，`Localizable.xcstrings`、简体中文、English、繁體中文各 **2733** 个非空条目，`source_static_missing=0`、`source_dynamic_requires_review=0`。
- 工作区内 Release 构建通过，`CleanNest.app`、`CleanNestLoginItem.app`、`CleanNestScanner.xpc` 与 `CleanNestMCP` 实测均为 **0.12.5（Build 55）**，`codesign --verify --deep --strict` 校验通过；尚未生成 Developer ID 签名与 Apple 公证的正式 Universal 2 PKG。详见 `docs/VERIFICATION-0.12.5.md`。

## [0.12.4] - 2026-11-24

> 本机独立 AI／Agent 客户端与相关软件按实际功能分层管理；App、扫描服务、登录项和 MCP 统一为 0.12.4（Build 54）。

### Added

- 独立 AI／Agent 客户端清单包含 12 个经本机真实样本验证的产品：ChatGPT、Claude、Doubao、Gemini、Grok Bot、Kimi、MiniMax Design、Muse、NewMax、Tabbit、ZCode 与小云雀。每个副本均要求精确 Bundle ID、Apple 信任的有效签名及允许的 Team ID。
- Hermes Studio、Pi Agent 与 WorkBuddy 作为 3 个独立但身份待核验的客户端显示；条目展示实际 App 名称、声明的产品、Bundle ID、签名信息和失败原因，不提供卸载按钮。
- 新增独立的只读相关软件类型与“附带组件与相关工具”分组：CC Switch 是配置切换工具，KimiCU 是 Kimi 附带组件，MiniMax Hub 2 与 WorkDaddy 是启动器，Claude Code URL Handler 与 Hermes 是辅助工具，Ollama 是本地模型运行器，YuanHub 是内置 AI 助手的内容运营工作台。8 个 App 全部保留盘点，但不计入 Agent。
- 增加全部 23 个真实样本、功能角色、跨类别 Bundle ID 防重叠及“有效签名不能提升相关软件为 Agent”的回归夹具。

### Changed

- 内置规则修订为 `builtin-2026.11.24.3`。产品功能分类与签名信任拆分，旧版 14＋6 的桌面 Agent 统计口径废止。
- Kimi 工作区以只读方式观察 KimiCU 的精确 Bundle ID 及已索引的 `.kimi-cu`、`Application Support/KimiCU`、`Caches/ai.kimi.cu`、`HTTPStorages/ai.kimi.cu`；不因此增加删除路径。
- MiniMax Hub 工作区规则保留 MiniMax Design 的日志根与精确 Bundle ID；小云雀保留已验证的桌面 Bundle ID。Ollama 继续由“本地模型”管理。

### Security

- Agent 产品签名检查新增 `anchor apple generic` 要求，自签名证书中的 Team ID 不再足以建立官方产品身份；App Store 与 Developer ID 的 Apple 信任链均可按实际样本验证。
- 独立 Agent 安装副本、待核验独立 Agent 与相关软件使用不同结果类型。相关软件没有私有数据处置规则或 Agent 卸载动作，有效签名也不能改变功能分类或授予权限。
- 每款可管理产品显式保留 Application Support、HTTPStorages、WebKit、偏好设置和窗口状态；只有精确登记的可再生缓存和日志可处理，在线规则不能新增删除路径。
- 通用卸载扫描器额外发现的名称匹配目录不再继承产品删除权限；未登记路径强制显示为无法证明归属并保持只读，12 款可管理产品均有对应隔离目录回归夹具。

### Verification and known limits

- 15 项桌面产品与相关软件专项测试通过，真实样本验收覆盖 12 个已验证独立客户端、3 个待核验独立客户端、8 个相关软件及官方 Grok 1.2.3 样本；没有卸载或修改任何第三方 App 和私有数据。
- 当前 Hermes Studio、Pi Agent、WorkBuddy 样本存在 App 包内运行后新增文件，完整签名校验未通过，均保持只读。相关软件的签名状态只作事实展示，不参与功能分类。
- 全量 XCTest 执行 **318 项，0 失败，1 项需单独开启的 Ollama 服务测试按条件跳过**；内置安全自检通过。三语言严格审查通过，String Catalog、简体中文、English、繁體中文各 **2733** 个非空条目，源码静态及动态插值审计缺口均为 0。
- `./build.sh debug` 通过，App、扫描服务、登录项均为 **0.12.4／54**，候选包 MCP 初始化实际返回 **0.12.4**；四个可执行组件均为 arm64，本地开发签名的完整校验通过。未生成正式 Universal 2 PKG，也未进行 Developer ID 分发签名或 Apple 公证。
- 已在 **0.12.4／54** 的简体中文真实界面逐屏验收桌面清单：12 个已验证客户端均显示“卸载 Agent…”；3 个待核验客户端均只读且无卸载按钮；相关软件实际显示 **10 个安装副本（8 类，YuanHub 有 3 个副本）**，均只有 Finder 入口和“只读，不提供卸载”，没有 Agent 卸载权限。为避开已安装 0.12.3／53 与 `LSMultipleInstancesProhibited` 的单实例冲突，本轮使用同一构建在工作区复制、更改临时 Bundle ID 并本地重签的独立副本；只核对控件，没有点击卸载。
- 没有替换 `/Applications/CleanNest.app`，没有进行第三方客户端卸载验收。独立验收副本出现“无法与帮助程序通信”，本轮仅验收独立于工作区扫描的桌面清单，不据此判定正式包的 Agent 占用扫描结果；Intel 真机、macOS 14、干净 Mac 安装、英文／繁体中文 UI、系统性窄窗口、键盘和 VoiceOver 验收仍未完成。完整 23 项分类和逐产品边界见 `docs/AGENT_DESKTOP_INVENTORY.md`。

## [0.12.3] - 2026-11-24

> 桌面 Agent 识别与卸载衔接、无开发工具更新校验、可信下载复用及识别规则在线更新；App、扫描服务、登录项和 MCP 统一为 0.12.3（Build 53）。

### Added

- Agent 工作区新增动态桌面产品清单，以精确 Bundle ID、有效代码签名和允许的 Team ID 识别每个安装副本；展示真实 Finder 图标、版本、Build 和位置，并进入现有应用卸载预览、六阶段执行、逐项重试与恢复流程。
- 经官方 Grok Bot 1.2.3 签名样本确认 `com.anysphere.sand`／`DCNK4UB866`，使用生产签名验证识别。Meta Muse 尚无已核验的官方 Mac 样本，不写入猜测的标识、Team ID 或目录。
- 签名在线规则可扩展桌面产品识别；旧 schema 1 规则继续读取并与新增内置基线合并。下载只接受官方 Release、最大 2 MB、同签名叶证书及非降级规则，失败保留最近有效规则。
- 更新下载记录持久保存版本、Build、大小、SHA-256、文件身份与信任证据；恢复及打开安装器前再次复核，打开失败可直接重试。
- 自动检查以最近成功时间节流，确认限流后解析 `Retry-After` 和 GitHub reset，缺少提示时默认有界等待 15 分钟；普通 403 不误判为限流。

### Changed

- 客户端安装包校验改用 `/usr/sbin/pkgutil` 和 `/usr/sbin/spctl`，不再调用 `xcrun`。明确区分 Gatekeeper 拒绝与本机无法完成校验；Apple 公证装订仍由发布机使用 notarytool／stapler 验证，不把客户端在线放行表述为本地装订证据。
- Release 查询和已下载包生命周期分离；窗口重开、查询临时失败或重新检查不再丢弃可信缓存。不同资产、摘要或文件身份变化会立即使旧缓存失效。
- 正式分发使用 `productbuild` 生成 Developer ID Installer 签名的 Distribution PKG，并另行生成同签名者的 `CleanNestAgentRules.zip`。

### Security

- 在线产品规则只能增加识别和只读证据，不能远程新增删除路径；只有内容未改变的内置产品规则能把明确的缓存／日志路径加入现有卸载图。
- Grok Bot 的 `Application Support/Grok Bot` 只读保留；仅精确 Bundle ID 的可再生缓存与日志允许进入卸载范围。云端账户、机器人、共享容器和归属不明内容均不处理。
- 执行前再次核验 Agent 产品签名与规则修订；本体未成功进入废纸篓时，关联文件继续保持零变更。

### Verification and known limits

- 完整 XCTest 共 311 项，0 失败、1 项条件跳过；内置自检通过。String Catalog、简体中文、English、繁體中文各 2705 个非空条目，严格源码静态及动态插值审计缺口均为 0。
- 官方 Grok Bot 样本为 arm64，版本／Build 均为 1.2.3，已验证签名与装订票据。没有在本机真实安装、登录或卸载 Grok Bot，未把合成测试当作真实卸载。
- Intel 真机、macOS 14 干净首装、无 Xcode／CLT 系统、旧自签名副本迁移及完整三语言人工 UI 未以本版编译结果替代；真实发布包与在线规则下载以最终验收记录和 Release 证据为准。


## [0.12.2] - 2026-11-23

> 自动检查与可信更新版本；App、扫描服务、登录项和 MCP 统一为 0.12.2（Build 52），同时包含 0.12.1 的清理页易用性改进。

### Added

- 默认开启自动检查更新，可在“设置 > 关于”关闭。启动后延迟检查，App 活跃或系统唤醒时按距上次尝试至少 24 小时再检查；只有发现新版本才提醒，同一 tag 不重复自动弹窗，App 完全退出后不进行后台检查。
- 更新弹窗支持用户明确确认后下载官方 PKG，分别显示下载、校验、可打开安装器和失败状态；没有合格 PKG 的 Release 保留经过仓库校验的 GitHub 手动下载路径。
- 下载后依次核对精确文件大小、GitHub Release 提供的 SHA-256、CleanNest 团队 Developer ID Installer 签名、Apple 公证票据与 Gatekeeper 评估；全部通过后由用户再次点击打开 macOS 安装器并完成系统确认。

### Security

- 只接受官方仓库中与版本严格对应且唯一的 `CleanNest-<版本>-<构建号>.pkg`，限制 512 MiB，并验证初始下载路径与 GitHub 资产重定向目标；异常命名、重复资产、坏摘要、超限大小和非官方地址均失败关闭。
- 下载使用临时、无 Cookie、无登录令牌会话和独立更新缓存目录；校验失败删除下载文件，不提供“仍要安装”或静默 `/usr/sbin/installer` 路径，也不会自动退出、替换当前 App。
- 演示模式使用合成 Release 展示更新交互，不请求真实更新、不下载安装包，也不能打开安装器。

### Verification and known limits

- 完整 XCTest 共 299 项，0 失败、1 项按既有条件跳过；内置自检、严格本地化审计、Debug App Bundle 构建和 `git diff --check` 通过。String Catalog、简体中文、English、繁體中文各有 2672 个非空条目，直接 UI 静态文案和动态插值审计缺口均为 0。
- 真实模式确认自动检查默认开启；当前 0.12.2 对 GitHub 最新正式 Release 0.12.0 显示“当前版本比最新 Release 更新”，没有降级下载按钮。公开 API 达到频率限制时界面明确失败关闭，不开始下载。
- 本机临时旧版本实例已实际下载官方 0.12.0 PKG，精确文件大小、SHA-256、Developer ID Installer、Apple 公证与 Gatekeeper 全部通过后进入 `readyToInstall`。公开 API 当时达到限额，因此该次仅 Release 元数据使用经 GitHub 已登录只读接口核验的临时验收夹具，PKG 仍从官方 URL 下载；临时验收入口已删除。全程未点击“打开安装器”，未替换 `/Applications`。
- 真实验收发现并修正 `pkgutil` 的 macOS 系统路径，同时收紧 Developer ID Installer 与团队 ID 的同一签名行匹配；异常负数包大小失败关闭。
- 正式 Universal 2 PKG 必须从同一干净 `main` 提交重新构建；Developer ID、Apple 公证、票据装订、Gatekeeper、架构、哈希和来源结果以随 Release 提供的 `PROVENANCE.json` 与 `SHA256SUMS` 为准。Intel 真机、macOS 14、干净安装和正式升级尚未针对 Build 52 分别实测。

## [0.12.1] - 2026-11-23

> 清理页易用性改进候选；App、扫描服务、登录项和 MCP 统一为 0.12.1（Build 51）。当前完成本机 Debug 构建与真实界面验收，尚未生成正式分发 PKG。

### Changed

- 清理候选回到首屏主路径，扫描诊断与保护路径证据移至候选之后；顶部保留扫描缺口摘要和“查看扫描诊断”直达入口，不再让逐路径复核淹没待处理项目。
- “扫描保护项逐路径复核”改为“未纳入本次清理”，明确这些路径不是候选、不会被处理；203 条等完整证据按不可读取、扫描上限、云端占位、危险根目录、符号链接和包边界分组，默认折叠且不再截断为前 100 条。
- 只有不可读取路径提供权限设置与“授权后重新扫描”；符号链接、包边界及相同设置无法改变的扫描上限不再显示无效重扫动作，并直接解释原因。
- “旧日志”在界面中改称为“应用日志”，保留旧扫描数据的持久化 raw value 兼容；逐项说明是什么、为什么成为候选、处理影响和恢复方式，并明确未读取日志内容、目录名不等于已核验 App 归属。
- 应用日志默认不选择，“全选本组”改为带影响说明的“选择本组…”；底栏仅在已有选择时显示预计可用空间，最终复核补充路径、身份和活跃状态检查说明。

### Verification and known limits

- 完整 XCTest 共 292 项，0 失败、1 项按既有条件跳过；内置自检、严格本地化审计、Debug App Bundle 构建和 `git diff --check` 通过。
- String Catalog、简体中文、English、繁體中文各有 2638 个非空条目；直接 UI 静态文案和动态插值审计缺口均为 0。
- 本机真实只读扫描验证了候选优先、应用日志四问详情、批量选择确认与取消、诊断定位和分组展开；验收结束保持已选 0 项，未执行清理或权限修改。本次未产生不可读取分组，其权限与授权重扫分支由自动化测试覆盖。
- 当前是本机 Debug 候选，不是正式 Universal 2 PKG；未替换 `/Applications` 旧版，未完成 Developer ID 签名、公证、Intel 真机、macOS 14 或干净安装验收，也未创建提交、tag 或 Release。

## [0.12.0] - 2026-11-23

> 清理证据、逐路径复核、恢复对账与可信分发版本；App、扫描服务、登录项和 MCP 统一为 0.12.0（Build 50）。

### Added

- 通用清理在批次开始前和单项移动前分别复核当前用户打开文件；活跃记录或探测失败都会阻止对应项目，其他非活跃项目可独立继续，不自动结束进程。
- 清理失败与扫描保护项形成逐路径复核列表，区分权限、身份变化、活跃文件、保留副本变化、符号链接和危险根目录；只允许补证据、重扫或单项重试，不提供全局绕过安全门。
- 新增持久化清理执行账本，关联源路径、实际废纸篓目标、文件身份、活动记录与恢复状态；区分候选体积、确认移入量、即时 APFS 变化和清空相关废纸篓项目后的最终观测。
- 支持从当前用户废纸篓逐项恢复身份一致的项目；源位置冲突、目标身份变化、记录损坏或重复恢复均失败关闭，不覆盖其他文件。
- 新增限定根目录的 JSON／YAML／TOML 配置引用检查、应用容器只读归属与退出状态证据；命中引用或解析失败时保持复核，不扩大清理权限。
- 新增 APFS 容器、卷、本地快照、重要用途可用容量和废纸篓占用诊断；稀疏文件分别显示逻辑大小与实际分配块，稀疏差额不再冒充可释放物理空间。
- 正式分发候选流程纳入 PKG 的 Developer ID 签名、Apple 公证、票据装订、Gatekeeper、Universal 2 四组件、SHA-256、SBOM 与 PROVENANCE 核对；脚本不自行创建 tag 或 Release。

### Changed

- 彻底移除 Mole 的检测、安装、更新、自定义路径、JSON 解码和运行时调用；Homebrew 仅保留为普通开发缓存扫描对象，不再是引擎依赖或安装途径。
- 系统状态与长期历史改由原生监测、内存和电源探针生成；磁盘 AI 子目录采样继续使用独立 XPC 扫描服务。没有可靠证据的字段保持为空，不生成虚构健康分。
- 退出与睡眠时统一收束在途扫描和相关任务；ScannerServiceClient 移入 Core，长扫描仍只由用户主动取消。
- 清零直接 UI 静态文案与动态插值审计缺口；String Catalog 审计同时检查三语言非空条目和格式占位符一致性，Build 50 发布前实测 Catalog 与三种语言各 2599 条。
- 重写 GitHub 项目介绍，以 Agent 工作区、本地模型运行中心、本机状态告警和证据化安全清理为首要产品定位，并同步五种语言的 README；演示截图只使用合成数据。
- 真实 48 小时仅作可选稳定性观察，不再用等待时间替代可复现的功能、安装与恢复验收。

### Fixed

- 修正扫描 XPC 的客户端信任 requirement：先用 Security API 校验语法，并使用有效 Developer ID 证书链与团队约束，避免无效 `teamidentifier` 写法触发 `SIGABRT`。
- MCP stdio 改为增量、有界、保序的行缓冲，修复一次读取包含多条 JSON-RPC 请求时只处理首行的问题；保留同一 chunk 内全部消息、1 MiB 单行上限和 EOF 末行处理。
- 修正当前 macOS `diskutil apfs list` 的树形卷名前缀和角色容量格式，以及 `tmutil` 只有标题时被误报为一个本地快照的问题。
- 清理系统假成功、废纸篓目标缺失或身份不符时进入不确定状态，不再写成已移入；恢复活动不增加清理项目统计。

### Verification and known limits

- P0 源码验收共执行 286 项测试，0 失败、1 项按既有条件跳过；内置自检、严格本地化审计和 Release 编译通过。隔离 Home 的真实 Debug 界面已覆盖混合清理、单项重试、恢复、重扫、权限入口、符号链接、APFS 与稀疏文件。
- 正式发布仍要求同一干净 `main` 提交重新构建并核对全部产物。Build 49 的 Apple Silicon 虚拟机安装证据不自动继承为 Build 50 的验收结果。
- Intel 真机、macOS 14、0.12.0 干净安装与旧自签名副本升级仍须分别实测；三语言自动覆盖不等同于完整人工 UI、键盘和 VoiceOver 验收。

## [0.10.1] - 2026-09-19

> 本机开发修复版；补齐独立 `mlx-serve` 服务的运行监控，未创建 tag 或 Release。

### Fixed

- 识别 `mlx-serve` 进程及其 OpenAI-compatible `/v1/models` API，不再漏掉使用 11234 端口的 MLX Serve 实例。
- 将运行时端口候选改为来自平台适配器注册表，避免新增受支持平台时再次被硬编码端口过滤掉。
- 关联 `mlx-serve` 的用户 LaunchAgent，显示 KeepAlive、RunAtLoad、监听地址、实际模型短 ID 和外部服务控制边界。
- 修复 macOS `ps comm=` 长路径截断导致的外部服务关闭误判；关闭前现在使用完整 `argv[0]` 与系统进程路径复核。
- 识别当前用户 `gui/<uid>` 域中的 LaunchAgent；存在 KeepAlive 时显示“停用并关闭”，避免只结束 PID 后服务立即反弹。

### Engineering

- 新增 MLX Serve 平台适配器与进程分类测试；App、扫描服务、登录项与 MCP 版本统一为 0.10.1（45）。

## [0.10.0] - 2026-09-08

> 本机交互重构版；保留 0.9.0 系统数据清单及全部原有执行能力。未创建 tag 或 Release。

### Added

- 全局“查找功能”（⌘K）：按日常用词、工具名或中英文关键词跳转栏目与设置分类；回车打开首项，Escape 退出，不执行清理或服务启停。
- 栏目返回 / 前进（⌘[ / ⌘]），每个窗口最多保留 40 次导航；侧栏明确分组为空间、智能工具和系统，不再把 Agent 与模型藏在高级工具中。
- 磁盘浏览按“先看空间 / 处理建议 / 核对详情”切换；系统状态按“实时监测 / 内存进程 / 趋势与告警 / 设备信息”切换，同一份数据不再整页重复堆叠。
- 窄窗口卸载页使用 App 列表 → 详情 → 返回列表的单栏路径；宽窗口保留双栏操作。

### Changed

- 总览的状态块可点击，最近成果按需展开；清理以清单、选择和处理栏为主，扫描选项与证据折叠；活动以搜索和记录为主。
- Agent 文件范围、恢复记录、运行证据，以及本地模型的拓扑、测试和诊断按需展开；原有启停、守护、清理计划、恢复和规则管理均保留。
- 设置分类固定在内容左侧；维护先选症状，再诊断单项；清理习惯突出待确认建议。
- 保留原生半透明材质，降低标题、卡片留白和阴影层级，移除大面积模糊光晕与装饰等高线。新增短文案同步 English 与繁體中文。
- 扫描缺口、AI 失败、活跃保护、局域网暴露与自动拉起警告保持直接可见；不修改扫描范围、删除许可、确认流程或外部模型端点边界。

### Engineering

- 新增功能目录、搜索相关度与有界导航历史的单元测试；详情内容仅展开时挂载。
- App、扫描服务、登录项与 MCP 版本统一为 0.10.0（44）；继续使用原有依赖，无新增第三方库。

## [0.9.0] - 2026-09-07

> 本机开发版，未创建 tag 或 Release；未改变现有清理和卸载的执行权限。

### Added

- 磁盘浏览新增“系统数据去了哪儿？”入口：独立 XPC 进程按需检查 25 个互不嵌套的常见位置，涵盖开发缓存、模拟器、设备备份、模型和虚拟机。
- 清单直接解释来源、用途和处理后果，支持按软件 / 用途 / 路径搜索、可重建 / 工具管理 / 扫描缺口筛选、展开明细、Finder 查看、进入磁盘大项及现有清理 / 模型 / Agent 管理入口。不会新增直接删除入口。
- 单独显示已测分配块、磁盘实际可用和系统可回收估计；只比较同一 App 会话内两次完整测量的变化，不把未读到、未授权或部分扫描当成 0 字节。
- 每个位置最多遍历 10 万项；跳过符号链接和跨卷路径，保护目录先过访问检测，扫描可取消，失败和取消保留旧结果。进度发布隔离于主 AppStore，不保存逐文件明细。

### Fixed

- 补回 PR #14 中遗漏的大型清理分组分页：每页最多 40 项，展开不对整个长列表做动画；翻页不改变批量勾选范围。
- 修复当前用户 TCC 探测文件不存在时始终“状态待确认”的问题：可回退到系统保护位置进行只打开不读内容的访问测试；仍不把缺失文件或 I/O 错误当作授权。
- 修正磁盘明细把 npm / pip 下载缓存笼统解释为编译和模拟器产物的问题；与系统数据清单共用下载来源及重新下载影响说明，保持原有清理边界。

### Engineering

- 新增 14 项系统数据 / 权限测试、1 项分页回归测试和 1 项缓存说明一致性测试；扫描 XPC 协议升至 8，App / 扫描服务 / 登录项 / MCP 版本统一 0.9.0（43）。
- macos-sysdata 仅作为产品能力参考；已核对其现行专有许可证，本次没有复制其代码、图标或资源，也未引入其二进制 / Swift 依赖。

## [0.8.4] - 2026-08-30

> 0.8.4 是易用性延续里程碑，尚未创建 GitHub tag 或 Release。重构总览页信息层级，继续执行"简洁图形界面、少文字术语"的方向。

### Changed

- 总览页"现在最值得做"改为单一主行动卡（图标、一句话、大按钮）+ 次要事项紧凑行；删除每张任务卡的"来源/最后验证/影响/为什么现在"四列审计信息。
- "只读状态快照"改为直接的"状态"小节：三块图形化指标块（可用空间/清理扫描/内存压力），删除"这些数字只用于判断"防御性说明与"只读"标签。
- "常用任务"删除防御性副标题。
- 版本提升为 0.8.4（Build 42），App、登录项、扫描服务与只读 MCP 保持一致。

## [0.8.3] - 2026-08-30

> 0.8.3 是易用性延续里程碑，尚未创建 GitHub tag 或 Release。针对"本机学习页看不懂"的真实使用反馈重写该页文案。

### Changed

- "本机学习"页更名为"清理习惯"，全页去官僚术语：规则/提案/审核 → 习惯/确认；流程图改为"你标记 → 它总结 → 你确认 → 下次扫描自动排前或排后"。
- "审核并启用"按钮改为"启用"，"试用 7 天"改为"先试 7 天"；页首用一句话说清"只改顺序，不会替你勾选，更不会删文件"。
- 清理页的提议入口与已记住标记同步改为"清理习惯"词汇。
- 版本提升为 0.8.3（Build 41），App、登录项、扫描服务与只读 MCP 保持一致。

## [0.8.2] - 2026-08-29

> 0.8.2 是易用性里程碑，尚未创建 GitHub tag 或 Release。不改任何清理逻辑与安全边界，只改信息呈现。

### Added

- 处置状态新增大白话主文案（`plainDisplayName`）：在用·先别动 / 建议保留 / 看一眼再定 / 可安全清理 / 仅查看；原技术术语（可再生复核、可归档复核等）降级为悬浮说明。

### Changed

- 侧栏从 11 个常驻入口收敛为 6 个：总览 + 空间（清理/卸载/磁盘）+ 活动记录 + 设置；系统状态、系统维护、Agent 工作区、本地模型、本机学习收进"高级工具"分组，默认折叠，选中组内页面时自动展开，展开状态本地记忆。
- Agent 工作区文案去工程化：占用账本→占用/分类占用、工作痕迹→内容、进入预览→可清理、没有可执行动作→暂无可清理项、会话归档建议→旧内容建议、检查计划→查看清理计划；类别行的"可安全清理 / 需要先过目"区分动作层与建议层。
- 版本提升为 0.8.2（Build 40），App、登录项、扫描服务与只读 MCP 保持一致。

### Known limits

- 确认弹窗的技术保护步骤、数字密度（文件数/口径）仍在主线显示，列入 0.8.3 候选。

## [0.8.1] - 2026-08-29

> 0.8.1 是 0.8 系列的缺陷修复里程碑，尚未创建 GitHub tag 或 Release。修复依据来自一轮完整的串行代码审计，覆盖变动事务、扫描服务、MCP、废纸篓、路径策略与 GUI 状态层。

### Fixed

- Agent 工作区：详情扫描在途时返回概览，完成回调的选择器守卫提前返回导致扫描态永久卡死；现在返回概览会取消在途详情扫描，且守卫兜底解锁。
- 恢复事务：恢复中途崩溃后重试会被 `restoreConflict` 永久阻塞（解压出的文件必然是新 inode，与原始身份不等）。新增逐项 `restoredAt` 进度标记持久化，重试时对身份不符的既有文件与权威副本做 SHA-256 内容比对——内容一致识别为自身恢复产物跳过，不一致才判定 Agent 重建冲突。
- 恢复事务：`ditto`/`unzip` 子进程写满 stderr 管道缓冲后与父进程 `waitUntilExit` 互等死锁；stderr 改为等待期间并发排空。
- 扫描服务：任一 XPC 连接失效都会使整个进程 50ms 后退出，腰斩其他连接上的在途扫描（清理/磁盘与 Agent 工作区各有独立客户端连接）。现在按连接计数，最后一条连接关闭才退出。
- 崩溃与容错：8 处 `Dictionary(uniqueKeysWithValues:)` 在外部命令输出或磁盘持久化数据含重复键时直接崩溃（launchd 同名 Label、磁盘缓存/证据报告等），统一改为保留第一条。
- 清理扫描：无法读取修改时间的文件此前绕过静置年龄门槛直接进入候选；现在失败关闭，不进入候选。
- MCP：只读服务的 `serverInfo` 硬编码旧版本号；新增 `CleanNestVersion` 单一版本来源。
- MCP：标准输入按无界 `readLine` 整行读入内存，超长征只在入内存后生效；改为有界分块读取，超限行排空到换行后按超限消息回标准错误。
- 恢复记录列表：进程崩溃遗留的非终态记录永久显示"正在隔离原文件"；当前无活跃操作时归一显示为"需要恢复检查"（仅展示层，不改清单）。

### Changed

- 版本提升为 0.8.1（Build 39），App、登录项、扫描服务与只读 MCP 保持一致。

## [0.8.0] - 2026-08-29

> 0.8.0 是 0.8 系列的首个本机开发里程碑，尚未创建 GitHub tag 或 Release。本轮把 Agent 工作区从"仅缓存类可处置"扩展为"按类别分层的静置门槛 + 备份优先可恢复处置"，设计依据来自本机两次真实的人工清理复盘（Claude 8.6 GB、Codex 3.2 GB）。

### Added

- 新增"安装包残留"类别：压缩包（`.zst`/`.zip`/`.dmg`/`.pkg`/`.tar` 系）在同目录已存在同名解压内容且体积不低于 16 MB 时，从虚拟机、运行时、缓存等组重分类为可再生态。会话、生成内容、记忆、状态和凭据组内的同名文件不改变类别。
- 分层静置门槛：缓存、临时文件、日志与安装残留 15 分钟；备份、已归档会话与超时虚拟机 30 天；活跃会话 60 天。扫描门与执行门共用同一份 `AgentWorkspaceMutationPolicy`，执行前按新捕获的文件身份二次复核。
- 虚拟机与隔离环境按整组判定陈旧：组内最新文件超过 30 天未写入才从"默认保留"降为"可归档复核"并给出原因；活跃组保持保留，不存在"只删半个虚拟机"的路径。
- 类别行区分"可进入安全处置"（已有逐文件候选）与"仅供后续复核"（仅建议层）；生成内容明示"产出资产，只复核位置，不提供执行"。
- 会话候选组与归档建议页提示索引漂移代价：移除会话文件后 Agent 列表可能短暂保留失效条目，恢复备份即还原。

### Changed

- Agent 工作区扫描契约新增 `installerLeftovers` 类别；扫描 XPC 协议提升为 7，App、登录项与扫描服务同步 0.8.0（Build 38）。
- 备份优先事务的类别错误文案改为完整列举当前可处置类别与永久只读类别。

### Security

- 不变边界：生成内容、记忆、计划、状态索引、凭据与运行时继续只读；执行权限仍仅限 Codex/Claude 已验证根，外部规则包不能扩张处置边界。
- 备份优先事务不变：ZIP CRC 与 SHA-256 校验、同卷原子移动、失败反向回滚、恢复区不自动清空。

### Known limits

- 处置仍是文件级：清空后的空目录留在原位，不递归删除目录。
- 会话类处置不修改 Agent 私有索引；会话列表可能出现失效条目，属已知现象。
- 0.8.0 未做真实 48 小时常驻、三语言 UI 门与 Developer ID/公证，与 0.7.9 相同。

## [0.7.9] - 2026-08-27

> 0.7.9 是仅源码的 GitHub 正式版，不提供 Developer ID 签名或 Apple 公证的 App。真实 48 小时常驻和完整三语言 UI 门仍未通过，因此不能把本机构建或 CI 临时产物称为普通用户可信安装包。

### Added

- 新增 0.6.5 数据形状的迁移/回退测试，覆盖菜单栏设置、指标、活动、磁盘索引、学习规则、Agent 观察和恢复记录。
- 学习规则首次从 schema 1/2 保存为 schema 3 前，会一次性保留 `evolution-memory.pre-v3.json`，避免降级时把 7 天试用误当永久规则。
- 新增 24 轮连续取消风暴和本地模型反复上线/下线状态测试。
- 新增 String Catalog/源码 UI 本地化审计、窄窗口三语言截图脚本、48 小时常驻报告校验器。
- 新增一键发布候选验证脚本：测试、自检、版本、签名、SBOM、ZIP SHA-256 和来源证明对应同一提交；默认不创建 tag 或 Release。
- CI 新增本地化目录、SBOM 生成器、候选脚本语法和 48 小时报告解析器验证。
- 磁盘浏览新增目录、所属软件、功能类型三种清单视角；同一份扫描结果保持总量守恒，并可展开查看分组内的实际路径。
- 功能视角单独识别本地 AI 模型、虚拟机与容器、开发工具与 AI Agent 产物等用途；新增纯数据投影测试，防止重叠累计或遗漏。

### Changed

- 磁盘索引 schema 1 现在原位升级到 schema 2，不再因新增可选遍历证据而丢弃有效缓存；未知未来 schema 继续安全重扫。
- Agent 备份容量门变成可测试的纯策略；空间不足会在创建恢复包和移动原文件前失败关闭。
- 软件归属只接受 App bundle、容器、Application Support、缓存/日志路径等本机证据；无法确认的占用统一显示为“归属待确认”，不再猜测软件名。
- 磁盘清单明确区分目录实测、路径归属、本机规则、部分结果与完整度未知，并持续提示“占用不等于可清理”。
- 版本提升为 0.7.9（Build 37），App、登录项、扫描服务与只读 MCP 保持一致。

### Known limits

- Catalog 内 795 个条目的简体中文、English、繁體中文值完整；源码审计仍发现 198 个静态和 77 个动态直接 UI 字符串未完成格式化本地化，因此严格本地化门保持失败。
- 加速 48 小时状态机测试和报告解析器已通过，但没有把它们冒充真实经过 172800 秒的常驻证据。
- 本机仍只有稳定开发签名，不是 Developer ID；没有 Apple 公证或 Gatekeeper 分发证据。

## [0.7.8] - 2026-08-27

> 0.7.8 是 0.7 系列的本机开发里程碑，不是 GitHub 正式 Release。当前产物使用稳定本地签名，不具备 Developer ID 与 Apple 公证信任链。

### Added

- Agent 首页增加聚合总量、相对上次变化、活跃保护和异常概览，Agent 卡片可进入供应方专属详情。
- 单 Agent 详情按类别账本、逐文件安全处置、运行关系和恢复记录分层，并支持只刷新当前 Agent。
- 本机学习增加“类型 + 位置级别 + 风险 + 时间”规则簇、整组审核、7 天试用、暂停、撤销和过期清理。
- 学习页增加当前扫描的真实排序影响：命中数、移动数、前移复核与后移保留分别显示。

### Changed

- Agent 概览扫描不再构建文件级处置令牌；只有进入单 Agent 详情后才为该供应方懒加载候选。
- 开发工具原生接口移入独立工具账本；默认 Agent 首页不再混合依赖图、候选长列表和工具状态。
- 10,000 条同类文件提案只投影为一个同步 SwiftUI 规则行，避免学习页被文件历史淹没。
- 扫描 XPC 协议提升为 6；版本提升为 0.7.8（Build 35），App、登录项、扫描服务与只读 MCP 版本同步。

### Security

- 单 Agent 详情合并只替换目标供应方；其他 Agent 继续保持无文件令牌摘要。
- Pi Agent 等只读供应方即使被详情请求也不能生成处置令牌；外部规则仍没有清理授权字段。
- 学习规则继续只影响排序，不改变勾选、允许根、文件身份校验或执行能力。

## [0.7.7] - 2026-08-27

> 0.7.7 是 0.7 系列的本机开发里程碑，不是 GitHub 正式 Release。当前产物使用稳定本地签名，不具备 Developer ID 与 Apple 公证信任链。

### Added

- 本地模型运行中心增加“平台 → 服务 → 模型短 ID → 实连客户端 → 自动拉起守护”证据拓扑。
- 为 oMLX、MLX-LM、Ollama、LM Studio 与 llama.cpp 建立数据驱动的平台适配器注册表；未识别的 OpenAI 兼容服务继续只显示通用证据。
- 增加配置端口冲突、模型短 ID 不匹配、客户端实连、局域网暴露、自动重启与空模型服务诊断。
- 增加运行时事件时间线，区分服务出现/离开、PID 替换、模型列表变化、启动失败与睡眠唤醒复核。
- 增加可选 Ollama 真机空服务闭环测试：不下载模型，验证发现、API 降级、精确停止和端口释放。

### Changed

- 进程控制明确分为 CleanNest 自启、当前用户进程、当前用户 LaunchAgent 与受保护只读四级；其他用户进程不再获得关闭入口。
- 启动已配置模型前先强制重新发现，明确拒绝端口占用、不完整模型和不支持的自启程序。
- 版本提升为 0.7.7（Build 34），App、登录项、扫描服务与只读 MCP 版本同步。

### Security

- 外部进程关闭现在必须确认 UID 精确等于当前用户；系统、其他用户或缺少归属证据的进程只读。
- 客户端只在 `lsof` 返回已建立 TCP 连接时显示；不扫描局域网，不保存地址，不自动修改绑定或防火墙。

## [0.7.6] - 2026-08-27

> 0.7.6 是 0.7 系列的本机开发里程碑，不是 GitHub 正式 Release。当前产物使用稳定本地签名，不具备 Developer ID 与 Apple 公证信任链。

### Added

- 系统维护增加只读预检：Quick Look 检查基础接口，Finder、Dock 与菜单栏服务检查当前用户进程；无法取得证据时明确显示“不确定”。
- 每项任务增加“执行前重新预检 → 影响确认 → 执行 → 执行后复核”，并在本机最多保存 40 条前后证据。
- 最近维护结果直接显示执行前、执行后、恢复结论和时间，不再只展示命令退出成功。
- 四项维护动作分别覆盖无异常、发现异常、验证恢复、执行后未恢复和命令失败测试路径。

### Changed

- 基础检查未发现异常时仍允许用户确认执行，但明确提醒反复重启不会让 Mac 更快。
- Quick Look 缓存命令成功后只写“基础复核通过”，要求用户重新打开具体文件确认，不再声称目标预览一定已修复。
- 版本提升为 0.7.6（Build 33），App、登录项、扫描服务与只读 MCP 版本同步。

### Security

- 维护任务仍只有四条固定、无特权命令；不使用 `sudo`，不修改 SIP/TCC，不清空日志，也不永久删除文件。
- 维护历史只保存动作、时间、证据状态和相关界面服务 PID，不保存文件内容、窗口内容或用户点击。

## [0.7.5] - 2026-08-27

> 0.7.5 是 0.7 系列的本机开发里程碑，不是 GitHub 正式 Release。当前产物使用稳定本地签名，不具备 Developer ID 与 Apple 公证信任链。

### Added

- 增加统一异常阈值：CPU/电池温度、磁盘剩余比例、低电量、风扇相对最大转速和 macOS 内存压力可使用保守预设并由用户调整；菜单栏、弹出面板和系统状态页共用同一份判断。
- 增加只存本机的告警时间线，记录指标、持续时间、峰值、原因和恢复；退出或睡眠造成的采样空档不会被伪装成连续异常。
- 内存进程列表先按所属 App 汇总，再由用户展开到具体辅助进程；退出与强制结束仍逐个复核。
- 增加可复现的菜单栏/告警长时验证工具，以及等价于 48 小时、2 秒间隔的加速状态机压力测试。

### Changed

- 菜单栏按当前显示器建立自动宽度预算，始终优先保留异常项和首选项；普通项目空间不足时收进弹出面板，数值本身不再截断。
- 风扇异常只使用该机型返回的相对最大转速和热状态；只有 RPM 而没有相对证据时明确保持未知，不再套用通用 5,500 RPM 规则。
- 版本提升为 0.7.5（Build 32），App、登录项、扫描服务与只读 MCP 版本同步。

### Fixed

- 修复 2 秒原生样本通过整个 `AppStore` 广播，导致磁盘长列表等无关页面持续重排、单核接近满载的问题；高频样本现在使用专用数据流，只刷新实际订阅的界面和菜单栏。
- 修复菜单栏可见性和全局快捷键诊断每轮重复发布相同文字的问题。
- 修复 macOS 26 对普通目录使用 iOS 文件保护写入选项返回 `EPERM`，导致 Agent 恢复清单无法保存的问题；恢复目录保持 `0700`，清单原子写入并强制 `0600`。

### Security

- 告警历史不保存网络地址、流量内容、文件正文或进程命令；最多保留 200 条。
- CPU、GPU 与网络高负载继续只表示工作量，不生成硬件故障告警；进程聚合没有增加整组结束能力。
- 当前已完成加速 48 小时状态机和短程真机采样；真实 48 小时常驻、反复睡眠/唤醒与外接屏幕切换仍保留为 0.7.9 发布候选门，不以加速测试冒充真机时长。

## [0.7.4] - 2026-08-27

> 0.7.4 是 0.7 系列的本机开发里程碑，不是 GitHub 正式 Release。当前产物使用稳定本地签名，不具备 Developer ID 与 Apple 公证信任链。

### Added

- 磁盘浏览增加 APFS 容量总账：直接读取卷总容量、实际已用、实际可用和可回收容量提示，并与文件遍历得到的“已归类文件”分栏显示。
- 增加扫描完整度证据，记录顶层枚举错误、遍历条目数、普通文件数、隐藏顶层项、不可读项、符号链接、跨卷入口和触及条目上限的子树；每个不完整目录在列表中单独标记。
- 增加最近两次同根目录可靠聚合快照，显示增长、缩小、新出现和消失；不完整扫描不会成为增长基线。
- 确认 Bundle ID 能由 Launch Services 精确定位时，磁盘决策详情提供“在所属 App 管理”入口。

### Changed

- “已分析”改为“已归类文件”，不再把文件分配块求和写成整卷已用空间；启动卷同时显示 APFS 已用、可用、已归类和无法由本次遍历解释的差额。
- 普通扫描每个顶层项目保持 50 万项上限并明确披露；“深度刷新”同时绕过缓存和条目上限，仍在独立 XPC 中运行且可取消。
- 磁盘浏览纳入隐藏顶层项目，并限制遍历停留在当前文件系统，避免把外接卷或挂载镜像重复计入启动卷。
- 版本提升为 0.7.4（Build 31），App、登录项、扫描服务与只读 MCP 版本同步；XPC 扫描协议升级到 v5，磁盘缓存 schema 升级到 v2。

### Fixed

- 修复旧版根扫描只有 Library、System、Users、Applications 合计约 314 GB，却容易被理解为整盘总占用的问题。界面现在会与 APFS 总账对账，并解释快照、同容器其他卷、权限、条目上限、克隆/硬链接等差额来源。
- 修复受权限阻止、取消或扫描服务失败后，新根路径可能与上一次完整报告错配的问题；失败时恢复整套上次状态。

### Security

- 容量差额只用于解释，永远不转化为清理候选；磁盘浏览继续只读。
- 历史只保存最多 12 个根各两份聚合报告，根路径使用 SHA-256 身份，不保存文件正文；手动决定仍不能覆盖受保护、高风险或证据不完整边界。

## [0.7.3] - 2026-08-27

> 0.7.3 是 0.7 系列的本机开发里程碑，不是 GitHub 正式 Release。当前产物使用稳定本地签名，不具备 Developer ID 与 Apple 公证信任链。

### Added

- 应用卸载页增加只读依赖地图，以 Bundle ID、严格代码签名、稳定文件身份和 Launch Services 注册信息解释 App 本体、精确相关文件、内嵌登录项、用户守护、扩展、共享组和系统管理容器之间的关系。
- 增加六阶段卸载状态机：请求退出、身份重验、系统认证、确认本体进入废纸篓、处理已确认相关文件、最终复核；结果保留 App 与相关文件各自的废纸篓恢复位置。
- 精确相关文件支持逐项选择；失败项目保持原位并可在身份重验后单独重试。

### Changed

- 相关文件候选不再来自名称模糊匹配。只有精确 Bundle ID、精确文件名或明确后缀证据能进入可选范围；共享组、系统管理项目、用户守护配置和无法证明归属的项目全部保持只读。
- 应用页将签名、注册、所有权与处置顺序放在同一任务视图中，不再把“发现残留”直接等同于“可以删除”。
- 版本提升为 0.7.3（Build 30），App、登录项、扫描服务与只读 MCP 版本同步；扫描协议保持 v4。

### Fixed

- 用户取消认证、认证失败、Finder 自动化被拒绝、App 身份变化或本体没有确认进入废纸篓时，相关文件现在明确保持零变更，不再出现半套卸载。
- 区分系统认证拒绝与 Finder 自动化权限拒绝，失败结果给出对应的恢复或重试方向。

### Security

- 处置前后均重验设备号、文件号、所有者、类型和修改时间；相关文件只能由依赖图中“App 所有且本体成功后处理”的节点进入执行器。
- 测试只在临时目录模拟废纸篓与错误域，没有卸载真实 App 或移动用户个人文件。

## [0.7.2] - 2026-08-27

> 0.7.2 是 0.7 系列的本机开发里程碑，不是 GitHub 正式 Release。当前产物使用稳定本地签名，不具备 Developer ID 与 Apple 公证信任链。

### Added

- 清理页增加可追溯的扫描会话：逐项显示已检查根、文件数、原始候选类别、符号链接/包内容/云端占位等跳过原因、耗时和证据时间。
- 增加独立处理篮，明确区分已选候选体积、清空废纸篓后的理论容量、恢复方式和执行前身份/重复证据重验；截图提供可见的全选、取消全选和反选操作。
- 媒体候选增加按时间和体积分组的摘要，重复项始终显示保留副本、组内文件数与完整哈希重验要求。
- 清理活动增加结构化结果，分别记录候选体积、实际移入废纸篓体积和操作当下 APFS 可用空间变化。

### Changed

- 清理扫描器与个人文件扫描器统一返回根目录状态和有界遍历证据；内部 XPC 扫描协议随必需响应字段升级到 v4。旧版扫描洞察仍可兼容解码，新字段缺失时按零处理。
- 批量选择收敛为纯选择策略，个人安装包、归档、截图、媒体和重复文件继续默认不勾选，不会因批量操作直接执行。
- 版本提升为 0.7.2（Build 29），App、登录项、扫描服务与只读 MCP 版本同步。

### Fixed

- 磁盘浏览默认入口由用户主目录改为启动卷根目录 `/`，界面显示本机实际卷名（通常为 Macintosh HD），并保留“主目录”快捷入口。
- 不完整云端项、符号链接、包内容、不可读根和超出深度限制的项目现在留下明确跳过证据，而不是静默消失。
- 重复文件执行前同时重算候选与保留副本的完整 SHA-256；即使大小、文件号和纳秒级修改时间被恢复，内容变化也会失败关闭。

### Security

- 新增信息只来自本机有界元数据与临时完整哈希，不上传路径或文件内容；处理篮没有绕过现有废纸篓、允许根、普通文件身份和重复证据复核。
- 扫描根为符号链接、普通文件、缺失或不可读时保持失败关闭；包内容不会递归遍历。

## [0.7.1] - 2026-08-27

> 0.7.1 是 0.7 系列的本机开发里程碑，不是 GitHub 正式 Release。当前产物使用稳定本地签名，不具备 Developer ID 与 Apple 公证信任链。

### Added

- 总览增加任务优先队列，以 1–3 项展示来源、最后验证、影响、当前原因和下一步；状态数字改为明确的只读快照。
- 设置增加常规、菜单栏、扫描与隐私、本机 AI、历史与存储、高级和关于七个页级分栏。
- 活动记录增加搜索及类型、结果、时间筛选，并提供可追溯的单条详情。
- 增加独立的终身累计成果存储和迁移逻辑；旧活动明细可初始化累计值，后续清空明细不会连带归零。

### Changed

- 本机 AI 设置只负责保存回环端点、oMLX 短名和自启程序；模型启停、守护、端口、实连诊断与不含文件数据的最小推理测速统一回到本地模型运行中心。
- 设置页不再在进入时扫描全部模型和权限；只有选中“扫描与隐私”或“本机 AI”时才启动对应工作。
- 版本提升为 0.7.1（Build 28），App、登录项、扫描服务与只读 MCP 版本同步。

### Fixed

- 补齐总览任务、常用入口、最近结果、设置分栏和活动行的完整辅助功能语义，可点击卡不再只读成无名按钮。
- 稳定本地签名身份不再误用 Apple 发行时间戳服务；保留 Hardened Runtime 和稳定指定要求，Developer ID 构建仍强制可信时间戳。

### Security

- 信息架构和活动持久化没有新增文件、进程、守护、网络或权限执行能力；所有任务入口仍只导航到对应页面或只读扫描。

## [0.7.0] - 2026-08-27

> 0.7.0 是 0.7 系列的本机开发里程碑，不是 GitHub 正式 Release。当前产物使用稳定本地签名，不具备 Developer ID 与 Apple 公证信任链。

### Added

- 增加中央页面生命周期策略，明确冷启动、各栏目前台任务和页面退出后的重型状态释放；策略由测试保护，避免 Agent、进程、磁盘权限和模型目录扫描悄悄回到启动路径。
- 增加不含路径、动作令牌或文件明细的 Agent 聚合摘要；总览启动只读取这份小摘要，进入 Agent 页面后才运行独立 XPC 扫描。
- 增加自动内存门禁，可分别测量真实冷启动、合成全页巡游和真实 Agent 首次/重复扫描，并以 `phys_footprint` 判断门槛。
- 增加 Agent 生命周期与聚合摘要测试，正式测试总数增至 118 项。

### Changed

- 将 Agent 工作区约 20 项高频发布状态拆入独立展示域；Agent 扫描进度不再让无关页面和菜单栏整棵刷新。
- 指标历史、进程列表、完全磁盘访问探测、模型目录和本机学习数据改为进入对应页面后加载；离开系统状态或 Agent 页面 15 秒后释放大列表、图表和文件级快照。
- 活动、磁盘、应用残留、进程与学习规则长列表改为惰性渲染；学习规则与模型记录采用有界分页。
- 本机学习页补齐可访问性容器、标题、统计、规则与操作按钮语义，VoiceOver/辅助功能树不再只看到空滚动区。
- 版本提升为 0.7.0（Build 27），App、登录项、扫描服务与只读 MCP 版本同步；XPC 扫描协议与所有处置安全边界保持不变。

### Fixed

- 修复延迟读取学习规则或磁盘手动决策时，快捷入口和异步竞态可能以空白状态覆盖已有本机记录的问题。

### Security

- Agent 冷启动摘要只保存按供应方聚合的数量和体积；不会持久化路径、打开文件、身份令牌、候选动作或会话正文。
- 页面懒加载没有扩大清理、卸载、进程终止、模型守护或文件恢复权限；所有高风险操作继续在执行前重验身份并失败关闭。

## [0.6.5] - 2026-08-27

> `0.6.1` 至 `0.6.4` 是未单独发布 Release 的开发里程碑；菜单栏健康提醒、Agent 工作区改进、签名规则和交互修复统一以 `0.6.5` 封存。封存表示源码版本和本机验证边界已固定，不表示已有 Developer ID 签名、Apple 公证安装包或 GitHub 正式 Release。

### Added

- 菜单栏、弹出监测面板与系统状态实时仪表增加语义化异常高亮：橙色与 `!` 表示需要留意，红色与 `!!` 表示严重；判定结合 macOS 热状态、CPU/电池温度、内存压力、磁盘容量、低电量及风扇相对最大转速，且不会把 CPU、GPU 或网络繁忙本身误报为硬件故障。
- 新增只读的“Agent 工作区”：对 Codex 与 Claude 的会话、备份、缓存、日志、运行时、虚拟机和状态索引建立本机占用账本；检查打开文件与近 15 分钟写入，锁定活跃会话，识别超大文件和两次基线间的异常增长。
- Agent 工作区 P1 增加文件级手动选择、双重身份/活跃复核、备份优先处置与本机恢复记录；仅静置超过 15 分钟的缓存、临时文件和日志可以执行。每次先用硬链接事务区创建 ZIP 并通过 CRC 与流式 SHA-256 校验，之后才原子隔离原文件；恢复拒绝符号链接事务目录，也不会覆盖 Agent 后来重建的同名文件。
- 增加处理前后 APFS 可用空间实测，明确区分 Agent 目录减少量、压缩包体积和实际可用空间变化；活动记录只把正向实测差值计入空间成果。
- 增加 Git worktree、Docker、Hugging Face、npm 与 pip 的原生工具账本。Git 与 Hugging Face 只有在官方 dry-run 重新通过后才开放确认执行；Docker、npm 与 pip 缺少等价预演时保持只读。
- Agent 工作区 P2 增加 Pi Agent、Kimi、WorkBuddy、Hermes、OpenClaw、Trae 与 MiniMax Hub 的有界只读适配器；小云雀在没有可靠本机证据时保持“适配器待验证”，不会猜测目录。
- 增加 Agent、应用、数据根、进程、launchd、端口与本地模型运行关系图。只有 Agent 进程到模型监听端口的已建立 TCP 连接，才会显示“模型实连”。
- 增加可导入的签名规则包：必须通过 macOS 严格代码签名、与当前 CleanNest 使用同一叶证书、满足 schema/数量/长度/相对路径边界，并在安装后再次校验；失败自动回退内置规则。

### Changed

- 开发版本封存为 0.6.5（Build 26），App、登录项、扫描服务与只读 MCP 版本同步；扫描协议保持 v3 并携带经过验证的只读规则目录。
- Agent 工作区遍历迁入独立 `CleanNestScanner.xpc`，定时监测使用单独客户端连接，不会在主 App 进程遍历文件，也不会打断正在进行的清理或磁盘扫描。
- 原 0.6.3 计划中的“直接维护会话索引”收紧为失败关闭：Codex/Claude 没有公开、稳定且可验证的统一索引事务接口，因此会话、索引、记忆、凭据和运行时继续只读，不以私有格式猜测冒充同步。
- Agent 卡片与运行关系改为读取本机已安装 App Bundle 的真实图标；未安装或纯 CLI 服务使用中性回退，仓库和安装包不复制第三方图标素材。
- Agent 安全处置确认框先用直白文案说明真实体感：不会降低进程内存、加速模型或减少 Token，缓存可能重建且恢复 ZIP 会占用空间；若所选 Agent 正在运行，会优先建议完成当前任务后再处理，技术保护步骤改为可展开查看。
- “会话归档建议”不再是无反应的静态卡片：整卡可点击查看真实组成、保护原因和 Finder 位置，并明确说明这些数据不是已选垃圾；未验证 Agent 会话索引前仍不自动移动。

### Fixed

- 修复桌面安装包未进入清理复核的问题：桌面上的 DMG、PKG、XIP、ISO 和含 App/安装器的 ZIP 现在会与下载目录安装包一起显示，并保持个人文件默认不勾选。
- 增加已挂载安装介质识别：像“燕云十六声”这类已挂载 DMG 会单独显示原始镜像路径、是否仍存在及安全推出入口；`/Volumes` 内容不会进入删除清单，推出前会再次核对实时设备、挂载点和来源身份，且不使用强制推出。

### Security

- Agent 扫描仍只读取元数据和打开文件状态，不读会话正文、代码或凭据内容，不跟随符号链接。执行令牌绑定设备号、文件号、所有者、大小、分配块和纳秒级修改时间；打开文件探测失败、候选变化、跨卷事务、备份校验失败或恢复目标冲突都会失败关闭。
- Agent 变更实现只存在于 GUI 专用的 `CleanNestMutation` 模块；扫描 XPC 与只读 MCP 不链接压缩、移动、恢复或开发工具清理入口。Hugging Face 本机缓存检查强制离线并关闭遥测。
- 可更新规则只描述检测位置、应用/进程/守护标记和元数据分类，格式中没有“授权删除”字段；可执行处置仍由二进制硬编码为 Codex/Claude 两个已验证供应方，外部规则无法扩大权限。

## [0.6.0] - 2026-08-26

> `0.5.4` 与 `0.5.5` 是未单独打 tag 或发布 Release 的开发里程碑；相关改动随 `0.6.0` 一并发布，因此本版本的公开比较基线是 `v0.5.3`。

### Added

- 截图清理：`ScreenShot`、`Screenshot`、`Screen Shot`、`ScreenCapture`、`截屏` 与 `截图` 等常见命名不再受 5 MB / 14 天媒体门槛限制，独立进入“截图”分组；分组标题可一键全选或取消全选，实际清理仍需二次确认并只移到废纸篓。
- 增加内嵌 `CleanNestScanner.xpc` 独立扫描服务，清理扫描、磁盘体积统计与磁盘证据构建不再使用主 App 进程执行高成本文件遍历。
- 增加 XPC 协议版本握手、结构化 JSON 传输、进度轮询、取消传播和服务中断诊断。
- 增加扫描协议往返、独立 Worker 编排、取消传播、截图命名识别和有界扫描优先级测试；通用测试数增至 88 项。

### Changed

- 主 App 只在收到完整扫描与证据响应后替换界面状态并原子保存索引；半成品只用于扫描中预览。
- 清理页扫描期间显示明确取消入口；磁盘扫描取消或服务失败时，同时回滚报告、根目录、缓存命中数、实扫数、耗时与完成时间。
- 扫描服务与 App 连接断开后主动退出，不常驻保留 Swift 运行时和文件缓冲区。
- Universal 2 验证流水线同步编译、合并、签名并核验 arm64 / x86_64 的 XPC 服务。
- 版本提升为 0.6.0（Build 21），App、登录项、扫描服务与只读 MCP 版本同步。

### Fixed

- 修复取消磁盘深度刷新后，上一次完整报告虽保留，但索引标签仍可能显示本次半成品实扫数的状态污染。
- 修复文件修改时间经过 XPC JSON 传输时被压缩到毫秒，导致未变文件在执行前精确身份复核中被误判为已替换的问题。

### Security

- 扫描服务不提供删除、进程控制或网络接口；主 App 在服务不可用时明确失败，不回退到主进程悄悄扫描。
- 主 App 与服务经精确日期和文件身份往返传输；重复文件的执行前完整 SHA-256 复核与废纸篓恢复边界保持不变。

## 0.5.5 - 2026-08-26

### Added

- 增加大目录分批枚举与首尾指纹碰撞回归测试，确认低内存扫描不会改变目录统计，也不会把局部指纹相同的文件误报为完全重复。

### Changed

- 清理扫描改为先检查可重建缓存、释放空闲分配页，再检查下载/媒体/重复文件；不再同时运行两套大目录枚举。
- 递归体积统计改用不跟随符号链接的 POSIX 物理遍历；仍需 Foundation 元数据的扫描每 256 项排空临时对象，个人文件记录只保留路径和值类型证据。
- 重复检测改为“逻辑大小 → 首尾 64 KiB 指纹 → 完整 SHA-256”三段流程；只有最终完整摘要一致才会出现在重复候选中。
- 文件指纹与完整 SHA-256 改用单个可复用的 POSIX 读取缓冲区，不再为每个数据块创建 Foundation `Data`，避免大文件组把已释放内存堆积在主进程分配器中。
- 本地模型运行时发现由固定每 5 秒全量检查改为 10–60 秒自适应检查；模型页保持较快反馈，后台、无菜单栏展示或 App 非活跃时主动降频。
- 实时系统样本先一次性更新历史、诊断与磁盘值，再发布单一主样本事件，减少 2 秒采样对整棵 SwiftUI 视图树的重复刷新。
- 版本提升为 0.5.5（Build 19），App、登录项与只读 MCP 版本同步。

### Fixed

- 修复已取消的磁盘分析在极短竞态下仍可能启动 detached 扫描并返回完整报告的问题。

### Security

- 首尾指纹只用于减少完整哈希次数，永远不作为重复文件证据；候选展示与执行前复核仍使用完整 SHA-256。

## 0.5.4 - 2026-08-26

### Added

- 增加有界的个人文件检查：递归查看下载、桌面、文稿、图片、影片与音乐目录，并明确展示已检查文件数、跳过的未下载云端项目和扫描上限。
- 下载项覆盖 DMG、PKG、XIP、ISO、ZIP、TAR、TGZ、GZ、BZ2、XZ、7Z 与 RAR；ZIP 只读取中央目录、不解压，并区分包含 App/PKG 的安装包与普通压缩档。
- 增加大体积且较旧的图片、影片与音频复核候选，以及“文件大小 + 完整 SHA-256”精确重复检测；每组明确保留一份，其余副本仍由用户手动选择。
- 清理空间页增加单一证据摘要，分别说明下载项、媒体、重复组、潜在空间、扫描范围和限制。

### Changed

- 安装包、压缩档、媒体与重复文件一律默认不勾选；界面明确区分候选体积与 APFS 实际释放空间，且“下次扫描”开关不再冒充当前结果状态。
- 清理页新增 English 与繁體中文的证据卡、扫描选项、分类、数量和安全确认文案；大型分类默认折叠并按需惰性展示。
- 版本提升为 0.5.4（Build 18），App、登录项与只读 MCP 版本同步。

### Security

- 个人文件扫描跳过符号链接、隐藏项、包内容和未下载的 iCloud 项目，不扫描局域网、不上传文件，也不持久化文件哈希。
- 个人文件使用独立的证据约束通道，不扩大旧缓存清理接口；执行前再次核对文件设备号、文件号、大小与修改时间。
- 删除重复副本前重新计算候选与保留副本的完整 SHA-256；任一路径、身份或内容变化都会停止该项操作，所有成功操作仍只移到 macOS 废纸篓。

## [0.5.3] - 2026-08-24

### Added

- 增加独立“本地模型”功能栏与 `MODEL` 菜单栏状态：交叉检查进程、TCP 监听和平台 API，区分健康、待确认、未运行与失败。
- 增加 oMLX、MLX-LM、Ollama、LM Studio、llama.cpp 与通用 OpenAI 兼容服务的本机只读发现；展示模型短 ID、PID、启动时间、RSS、引擎内存、监听地址和本机/局域网暴露状态。
- 增加结构化 oMLX / MLX-LM 启动配置；由 CleanNest 启动的服务可直接正常终止，外部模型服务经风险分析与二次确认后也可关闭。
- 增加外部模型服务的精确进程关闭链：操作前重新发现并核对 PID、启动时间、当前用户与可执行文件，正常退出失败后才提供另一次强制结束确认。
- 增加模型守护服务发现：把模型 PID 与用户/系统 LaunchAgent、LaunchDaemon、`KeepAlive`、`RunAtLoad`、停用状态和配置来源交叉对应，解释“关闭后瞬间重启”的真实原因。
- 增加可恢复的用户 LaunchAgent 管理：风险确认并再次复核进程、守护标签、作用域和 plist 文件身份后，才对精确服务执行 `launchctl disable` 与 `bootout`；保留配置并提供重新启用入口。
- 增加进程/端口/API 三段证据轨道、平台覆盖状态和模型运行详情弹层。

### Changed

- 本机 AI 运行程序选择扩展为 `omlx` 或 `mlx_lm.server`；仍要求 `/v1/models` 返回的短 ID，文件路径不会被当作 API 模型名。
- 修复系统状态与菜单栏弹窗的长读数截断：内存容量、网络上下行、磁盘、GPU、风扇与电池读数会按可用宽度横排或纵排，不再用省略号隐藏关键值；多网卡来源改为数量摘要。
- 将 IOKit `AppleSmartBattery` 电池温度并入实时温度指标，与 AppleSMC CPU 温度明确并列，移除页面底部重复的单次温度横幅。
- 修复网络实时仪表引用无效 SF Symbol 导致图标缺失的问题；改用当前 macOS 可用的上下行图标。
- 活动记录增加基于真实本机历史的累计成果：累计处理空间、清理项目、卸载 App 与有成果操作；旧记录无需迁移即可参与统计，清空记录时统计同步归零。
- 版本提升为 0.5.3（Build 17），App、登录项与只读 MCP 版本同步。

### Security

- 运行时发现只检查本机进程、监听端口、回环 API 与明确配置端点；不扫描局域网、不保存内网地址、不显示完整命令行或环境变量。
- CleanNest 自有进程可直接停止；外部服务必须显示风险分析并复核 PID、启动时间、用户和可执行文件，不按进程名批量结束，也不会自动升级为强制结束。
- 守护操作仅允许当前用户直接拥有、位于标准用户 LaunchAgents 目录且文件身份稳定的服务；系统/其他用户守护保持只读，不修改或删除 plist，也不按标签前缀批量操作。

## [0.5.2] - 2026-08-24

### Added

- 增加 State 式双层紧凑菜单栏，以数值 + CPU/MEM/TEMP/NET/SSD/GPU/FAN/BAT 短标签取代重复的展开文字，并保留展开模式、曲线模式与顺序调整。
- 增加 CPU 用户/系统/空闲分解、磁盘读写速率、逐风扇转速、GPU Renderer/Tiler 计数与 IOKit 电池实时状态。
- 增加 1/2/5/10 秒刷新率、摄氏/华氏切换、物理网卡合计/系统主接口/手动接口模式和 `⌘⌥M` 全局仪表快捷键。
- 增加 macOS ServiceManagement 登录项，可在登录后只启动菜单栏监测，不强制弹出主窗口。
- 增加 [0.5.3 本地模型运行中心规格](docs/ROADMAP-0.5.3-LOCAL-MODEL-BAR.md)，冻结平台发现、模型短 ID、内网暴露和安全启停边界。

### Changed

- 网络默认只合计 `en*` 等物理网卡，避免 VPN `utun` 隧道与物理流量重复计数；需要时仍可显式选择系统主接口。
- 系统状态、菜单栏和长期历史统一使用 macOS 启动卷容量口径，不再混用 Mole 的旧磁盘值。
- 版本提升为 0.5.2（Build 12），MCP、登录项与 App 版本同步。

### Security

- 登录项仅通过 Apple 的 ServiceManagement 注册；不写 `LaunchAgents`。全局快捷键使用系统 Hot Key API，不要求辅助功能权限。

## [0.5.1] - 2026-08-24

### Added

- 增加原生菜单栏实时监测：每 2 秒本机采样 CPU、内存、网络、磁盘，并在硬件提供有效计数时显示 GPU、CPU 温度与风扇转速。
- 增加逐项开关、数值/迷你曲线样式、菜单栏详情弹层和系统状态实时仪表。

### Changed

- 统一 App、侧边栏、关于页和构建产物的 CleanNest 标识。
- 版本提升为 0.5.1（Build 11），MCP 协议版本与 App 同步。

### Security

- 温度与风扇只通过无写方法的 AppleSMC 适配层读取；不控制风扇、不要求管理员密码，网络监测不保存 IP、域名或流量内容。

## [0.5.0] - 2026-08-24

### Added

- 增加原生增量磁盘索引：显示实时部分结果、复用统计、取消恢复、深度刷新与本机缓存清除；缓存不保存完整路径或文件内容。
- 增加清理决策中心：用确定性证据说明用途、变大原因、处理影响、可恢复性、下一步和置信度；支持手动设为待清理复核、保留、稍后处理或恢复系统建议，且不能覆盖安全边界。
- 增加可审核本机学习规则：清理记录只生成待审核提案，用户启用后才影响后续排序，并可暂停、恢复或删除。
- 增加本机模型工作台：检查回环服务延迟、首字响应、总耗时与实际 API 模型短名，并提示模型权重和统一内存关系。
- 增加电池“存在 / 无内置电池 / 读取失败”三态诊断，桌面 Mac 不再被误报为缺少文件权限。
- 增加活动记录 JSON 导出/清除，以及仅重置偏好、不清除历史数据的安全默认设置入口。

### Changed

- 界面与信息架构升级为“定位 → 解释 → 决策 → 验证 → 学习”的洞察闭环，并增加新的本机标识、半透明层级和真实状态导航。
- 磁盘浏览改用原生增量分析作为主路径；Mole 继续服务于清理、系统状态等结构化任务。
- 版本提升为 0.5.0（Build 10）；MCP、SBOM 与 CI 产物版本改为与 App 版本一致。

### Fixed

- 修复 root 所有的 Mac App Store 应用被误判为“可认证卸载”但实际收到权限错误的问题：先按当前账户的真实目录权限执行原子、排他且可恢复的废纸篓移动；只有权限确实不足时才交给 Finder 显示 macOS 原生管理员认证。执行前后复核设备号、文件号与 Bundle ID，App 本体未确认成功时绝不处理相关文件。

## [0.4.0] - 2026-08-23

### Added

- 增加面向公开用户的“检查更新”：从 App 菜单或关于页读取 GitHub 最新正式 Release，进行语义版本比较，区分无正式版本、已最新、有更新、开发构建领先与网络失败，并且只打开经过官方仓库校验的发布页。
- 增加可审计的“本机学习”：记录用户明确的优先清理 / 优先保留判断、成功移入废纸篓的次数和模型评价，并在后续扫描中调整排序。
- 增加独立的本机学习页，可查看清理偏好、各模型有帮助比例和最近学习轨迹，也可一次性清空。
- 增加本机 MLX 模型目录的有界发现、架构/量化/权重信息展示、下拉选择与持久化切换。
- 增加每 60 秒本机状态采样、SQLite WAL 历史、可配置保留期限与 CPU/内存/磁盘趋势图。
- 增加可取消磁盘分析、面包屑导航、原生 Treemap，以及文件类型、年龄、来源、用途、可恢复性和增长证据。
- 增加打包在 App 内的 stdio only 只读 MCP；提供 7 个有界查询工具，无 HTTP 和写操作。
- 增加手动 Universal 2 CI 产物，包含 arm64/x86_64 App 与 MCP、SHA-256、SPDX SBOM 和 GitHub 来源证明。
- 增加 English、简体中文与繁體中文 String Catalog 和构建期资源导出验证。
- 增加指标、MCP 和威胁模型文档，以及对应单元/集成自检。
- 为 `CleanNestCore` 增加标准 Swift 单元测试，并在 CI 中收集覆盖率。
- 增加 Apple Silicon 与 Intel 的编译和测试兼容性检查。
- 增加 Pull Request 依赖审查，阻止引入中高危已知漏洞。
- 增加贡献、行为准则、支持、Issue/PR 模板及代码所有者配置。
- 增加权限、本机 AI、架构、隐私、故障排查和发布流程文档。
- 增加完整的 English、繁體中文、日本語和한국어 README，并在各语言版本中明确当前界面语言与源码发布状态。

### Changed

- 修复 oMLX 连接：兼容 `/health` 的 `healthy` 状态，从 `/v1/models` 读取并使用真实模型短名，把 API 模型 ID 与本地自启目录分离，并支持选择服务公布的其他模型；DFlash 草稿模型不再被误认为请求路径。
- 重构为原生 macOS 半透明工作台：侧栏使用系统材质，总览围绕单一磁盘任务组织，本机学习空状态不再堆叠零值卡片；侧栏固定显示真实 App 版本与 Build，并为窄窗口提供自适应布局。
- 清理项菜单现在可以直接记住或撤销偏好；清理与磁盘 AI 结果可以标记“有帮助 / 不准确”。学习结果永不自动勾选、删除、下载模型或修改程序。
- 移除特定模型系列的硬编码默认值；未选择模型时不再由 App 擅自指定模型。
- 使用真实签名身份构建时启用 Hardened Runtime 和可信时间戳，为后续 Apple 公证做准备。
- App 版本提升为 0.4.0（Build 8）；磁盘 AI 现在建立在本机确定性证据之上，而不是替代证据。

## [0.3.1] - 2026-08-03

> `0.3.1` 是源码里程碑，当时没有创建 Git tag 或 GitHub Release；下方链接指向对应的已合并提交。

### Added

- 原生 macOS SwiftUI 图形界面，覆盖总览、空间清理、应用卸载、磁盘浏览、系统状态、维护和活动记录。
- Mole CLI 自动发现、App 内 Homebrew 安装/更新及自定义路径。
- 本机 MLX 模型清理分析与磁盘目录解释，含严格回环地址、脱敏请求和结构化响应校验。
- 内存压力、高占用进程说明及带身份复核的正常/强制终止确认。
- 完全磁盘访问探测、受保护目录阻断、符号链接保护和废纸篓恢复策略。
- CodeQL、Dependabot、分支保护和完整 App Bundle CI。

[Unreleased]: https://github.com/n9896027/CleanNest/compare/v0.6.0...HEAD
[0.6.0]: https://github.com/n9896027/CleanNest/compare/v0.5.3...v0.6.0
[0.5.3]: https://github.com/n9896027/CleanNest/compare/v0.5.2...v0.5.3
[0.5.2]: https://github.com/n9896027/CleanNest/compare/v0.5.1...v0.5.2
[0.5.1]: https://github.com/n9896027/CleanNest/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/n9896027/CleanNest/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/n9896027/CleanNest/compare/f321556b258666ac5f700fbd6bb4e60b4c3cf93d...v0.4.0
[0.3.1]: https://github.com/n9896027/CleanNest/commit/f321556b258666ac5f700fbd6bb4e60b4c3cf93d
