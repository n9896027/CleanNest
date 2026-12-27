# CleanNest 0.22.0 (Build 88) Pre-Release Verification Dossier

- **Version / Build**: `0.22.0` (`88`) unified across all five distribution manifests (`Resources/Info.plist`, `Resources/CleanNestLoginItem-Info.plist`, `Resources/CleanNestScanner-Info.plist`, `Resources/CleanNestWidgets-Info.plist`, `Resources/CleanNestThermalHelper-Info.plist`) and `CleanNestVersion` (`Sources/CleanNestCore/Formatting.swift`).
- **Verification URL Contract**: `https://github.com/n9896027/CleanNest/blob/v0.22.0/docs/VERIFICATION-0.22.0.md`
- **License & Three-Tier Skin Entitlements**: Dual-track distribution — repository source code under `GPL-3.0` (with Contributor License Agreement in `CLA.md`); optional offline `CN1` commercial license (`$19` Founding Pro / `$79` Team Pack, one-time purchase verified locally via Ed25519 with zero network calls and zero cloud accounts):
  - **Free Tier** (all scanning, cleanup, uninstall, Agent worktree / local model slimming, read-only thermal telemetry, menu bar popovers, and desktop lightweight cards remain 100% unlocked): includes both the free default **`Aurora`** optical glass skin (`#06070B` obsidian night / `#F8F6F1` warm porcelain, graduated from `v0.21.0` Pro to free default) and **`Classic`** (flat high-contrast zero-Metal, `0.00 FPS`) with instant switching across System, Light, and Dark appearances.
  - **Pro Offline License (`CN1`)**: on top of Pro Workbench automation and on-demand custom fan curves / thermal autopilot, unlocks the third flagship skin **`Cosmic Sovereign`** — combining the `2560×1600 30fps 10-bit HEVC (hvc1)` `AVAssetReader + VTDecompressionSession + CVMetalTextureCache` zero-copy hardware video plate engine (bundled `33.6 MB` (`32.05 MiB` / `33,610,957 bytes`) B-frame-free seamless 12.0s breaching-whale accretion cinema master), warm-obsidian minimalist glass console (floating panels automatically lock to deep-obsidian high contrast `16.22:1–18.71:1` even under macOS Light appearance), rock-steady zero-sway hover interactions (zero backdrop cursor parallax, zero magnetic nav wobble, zero chasing neon sweep), `LiveSurfaceGate` background freeze to `0.00 FPS` with full decoder release, and live in-memory try-on for unlicensed users (zero `UserDefaults` write-through).
- **Release Scope**:
  1. **Three-Tier Skin Architecture (`Classic` / `Aurora` / `Cosmic Sovereign`) & Zero-Copy 1600p 10-Bit HEVC Cinema Plate Pipeline**:
     - Graduates `Aurora` (`#06070B` / `#F8F6F1`) to the free default alongside zero-Metal `Classic`, and introduces `Cosmic Sovereign` as the Pro flagship tier across all five UI hosts (`RootView`, `MenuBarMonitorPopover`, `LocalModelMenuBarPopover`, `DesktopWidgetHUD`, `ProFloatingHUD`).
     - Decodes `Resources/CosmicPlates/cosmic_gargantua_1600p.mp4` (`2560×1600`, `30 fps`, `360` frames, `12.000s`, `Main 10`, `hvc1`, `yuv420p10le`, `has_b_frames=0`, `bt709` video range, `33,610,957 bytes` / `33.6 MB` / `32.05 MiB`, SHA-256 `f3673e32b5af8cf7ec1f7902529903771ed3e4fc95d2d985de060fe4227f8cc6`) through a zero-copy `AVAssetReader` + `VTDecompressionSession` + `CVMetalTextureCache` pure-compute Metal pipeline (`cosmicAerialCompute` / `cosmicAerialLatchCompute`), avoiding redundant AGX render-tiler overhead while latching a private RGBA frame and destroying the hardware video decoder upon background freeze.
     - Displays accurate macOS decimal `33.6 MB` size (`CosmicPlateCatalog.formattedBundledSize`) and a clean read-only trilingual `"预留"` / `"Reserved"` / `"預留"` badge for the offline 4K expansion slot (no fake toggles, fail-closed zero networking).
  2. **Zero-Sway Hover Interactions & Event-Horizon Umbra Masking**:
     - Eliminates pointer-driven backdrop UV parallax, magnetic floating-dock icon displacement, whole-window `onContinuousHover` re-renders, and chasing radial neon card sweeps across all skins (`HoverParallaxRemovalTests` `4/4`).
     - Applies the event-horizon `umbraMask` to `interactionStardust` in both `cosmicAerialFragment` and `cosmicAerialCompute` inside `Sources/CleanNest/Shaders/CNShaders.metal` so scan stardust motes never bleed across the pure-black event horizon core.
     - Clarifies the standalone offline Keplerian accretion-disk reference baking tool as a look-development reference renderer rather than a single-file generator for the bundled breaching-whale cinema master.
  3. **Protected Updater & Installer Surface Preserved (`0 diff`)**:
     - `Sources/CleanNest/AppUpdate*.swift`, `Sources/CleanNest/UpdateCheckView.swift`, and `scripts/installer/` have `0` lines changed relative to `origin/main` (`81414691dc6ac9ee4c129cc84e660f871abb5ed1`).
- **Verification Date**: `2026-12-27`
- **Signing / Distribution Tier in This Dossier**: Local Release RC1 build (`CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release`), macOS 14.0+ `CNShaders.metallib` verification, real-window `2880×1800` Retina screenshot verification, full isolated automated gates, and 4-mode 60-second isolated power/FPS/footprint benchmarks. Remote GitHub Actions CI, `git push`, Pull Request creation, Developer ID signing, Apple notarization/stapling, and public `.pkg`/R2/Homebrew distribution are **not executed** in this local freeze stage.

---

## 1. Deterministic Pre-Release Local Gates

All build, test, snapshot, and benchmark runs executed under Xcode toolchain (`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`) with isolated `HOME`, `CFFIXED_USER_HOME`, and `TMPDIR`. Host `~/Library/Preferences/com.zone.cleannest.plist` remained byte-identical (`5,328` bytes, SHA-256 `0b8d720528c07769dcebce15f8953f9401c7b0a5c2d17082b57642096142c324`), and installed `/Applications/CleanNest.app` (`0.21.0` / Build `87`) and active `CleanNestMCP` were never touched.

| Gate | Command / Scope | Evidence Tier | Result |
| --- | --- | --- | --- |
| Protected updater & installer diff check | `git diff 81414691dc6ac9ee4c129cc84e660f871abb5ed1 -- '*AppUpdate*.swift' '*UpdateCheckView.swift' 'scripts/installer/'` | `static` | **PASS** (`0` lines changed) |
| Debug & slow-expression type-checking build | `swift build` + `swift build -Xswiftc -Xfrontend -Xswiftc -warn-long-expression-type-checking=50` | `static` | **PASS** (`0` warnings, `0` errors; 50ms check completed cleanly in `28.81s`) |
| Release bundle & Metal shader seal | `CLEANNEST_CODESIGN_IDENTITY=- ./build.sh release` + `xcrun metal-readobj --file-headers` + `codesign --verify --deep --strict` + `cleannest version --json` | `local-runtime` | **PASS** (`0` warnings, `0` errors; `CNShaders.metallib` = **`100,946` bytes**, SHA-256 `421a4fa43aa8318d40272aa9eedee78b60c1dad5b7a854a921b8ea1f2002a0d7`, `MTLB 1.2.7`, `Platform: METALLIB_PLATFORM_MACOS (0x1)`, **`PlatformMajor: 14, PlatformMinor: 0, PlatformUpdate: 0`**; bundled plate = **`33,610,957` bytes**, SHA-256 `f3673e32b5af8cf7ec1f7902529903771ed3e4fc95d2d985de060fe4227f8cc6`; `valid on disk`, `satisfies its Designated Requirement`; CLI returned `{"build":"88","product":"CleanNest","read_only":true,"version":"0.22.0"}`) |
| Full XCTest suite + `UserDefaults` leak guard | `defaults domains` before/after isolated `swift test` | `unit-test` | **PASS** (**`1,178`** executed, **`2`** conditionally skipped, **`0`** failures in `292.786s`; host `defaults domains` `2295 -> 2295`, **`NEW_DOMAINS=0`**; includes `CosmicAerialPlateTests` **`24/24`** in `16.910s`, `DualSkinArchitectureTests` **`10/10`** in `0.137s`, and `HoverParallaxRemovalTests` **`4/4`** in `0.028s`) |
| Cross-module self-test | `swift run CleanNestSelfTest` | `unit-test` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| Offline release fixtures | `python3 Tests/ReleaseFixtures/offline.py` | `static + unit-test` | **PASS** (`gates OK`, `livecheck OK`, `archive OK`, `mirror OK`, `codesign_requirement OK`, `metallib OK`) |
| Dual-path strict trilingual audit | `swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` and `Sources/CleanNestCore --strict-source` | `static` | **PASS** (**`7,137`** catalog entries per language: `zh-Hans=7137`, `en=7137`, `zh-Hant=7137`; `Sources/CleanNest` `109` files and `Sources/CleanNestCore` `122` files both `source_static_missing=0`, `source_dynamic_requires_review=0`; `en` CJK leaks = **`0`**) |
| Static accessibility audit | Executed via `Tools/check-ui.py --strict` (`AccessibilityAudit.swift`) | `static` | **PASS** (`Scanned 90 files: Button=572 Canvas=4 Chart=3 Menu=4 Picker=14 Slider=2 Stepper=5 Toggle=41`; **`0`** findings) |
| Strict offscreen UI rendering matrix & unknown route fail-closed guard | `python3 Tools/check-ui.py --strict` + `CLEANNEST_SNAPSHOT_PAGE=unknown-nonexistent-route` probe | `mock + local-runtime` | **PASS** (**`216`** renders across `zh-Hans`/`zh-Hant`/`en`, **`1,854`** key frames, **`168`** title contrast checks with min **`16.21`**, **`24`** Cosmic Sovereign renders with worst cool-cyan share **`0.0000%`** (`limit 0.05%`), `6` Cosmic negative controls + `12` purple negative controls rejected, **`0`** HSV-positive renders, **`0`** render errors, **`0`** text risks, **`0`** static findings, **`0`** failures; unknown hyphenated route exited fail-closed with **`exit(64)`** and produced no snapshot) |
| Flagship real-window `2880×1800` screenshots | 4 flagship real-window / transparent `NSPanel` captures in `docs/images/readme/` (`cosmic-whale-overview.png`, `settings-three-skins.png` re-captured on final Build 88 binary, `cosmic-menubar-popovers.png`, `cosmic-floating-capsule.png`) verified by independent read-only visual audit | `local-runtime` | **PASS** (`4/4 PASS`; all 19 PNGs in `docs/images/readme/` have distinct SHA-256 hashes; zero pointers/overlays/black boxes; active traffic lights on main & settings windows; settings screenshot explicitly verifies `2560×1600 · 30 fps · 33.6 MB` and 4K slot `预留` badge with no fake toggle) |

---

## 2. Independent 60-Second Four-Mode Power, FPS & Footprint Benchmarks (Build 88 + `33.6 MB` Bundled Plate)

Measured on the local Release Build `88` bundle (`build/CleanNest.app/Contents/MacOS/CleanNest`) embedding the locked `33.6 MB` (`32.05 MiB` / `33,610,957 bytes`, SHA-256 `f3673e32b5af8cf7ec1f7902529903771ed3e4fc95d2d985de060fe4227f8cc6`) 1600p 10-bit HEVC plate, using isolated `HOME`/`CFFIXED_USER_HOME`/`TMPDIR`, `MallocSpaceEfficient=1`, and in-memory `EphemeralSnapshotDefaults`.

| Mode | Skin | Duration | Measured FPS | Metal / Video Decoder State | Avg CPU | Steady End Footprint | Verification Highlights | Budget & Result |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1. Main window Overview foreground idle (`classic-overview-idle`) | `classic` | `60s` | `0.00 FPS` | `metalDeviceInitialized=false`, `everInitializedVideoDecoder=false`, `activeVideoDecoderCount=0` | `0.041%` | `36.00 MiB` (peak `39.33 MiB`, lifetime max `301.28 MiB`) | `renderedFrameDelta=0`, `lastFrameNonBlank=true`, `latchedSourceMode=none` | `0.00 FPS`, zero Metal, zero decoder, `< 0.30%` CPU — **PASS** |
| 2. Main window Cosmic Sovereign foreground live (`mtkview-live`) | `cosmic` | `60s` | `30.35 FPS` | `metalDeviceInitialized=true`, `metalShaderLoaded=true`, `activeVideoDecoderCount=1` | `3.209%` | `226.81 MiB` (peak `228.88 MiB`, lifetime max `263.19 MiB`) | `latchedSourceMode=liveYUV`, `liveYUVBindCount=1,821`, `renderedFrameDelta=1,821`, `uniqueFrameHashChanges=60`, `lastFrameNonBlank=true` | Smooth 30fps zero-copy 10-bit HEVC decode & GPU composite — **PASS** |
| 3. Main window Cosmic Sovereign resigned frozen post-2s grace (`mtkview-frozen`) | `cosmic` | `60s` | `0.00 FPS` | `metalDeviceInitialized=true`, `activeVideoDecoderCount=0` (released) | `0.036%` | `64.33 MiB` (peak `64.81 MiB`, lifetime max `231.88 MiB`) | `latchedSourceMode=latchedRGBA`, `resignGraceVerified=true`, `renderedFrameDelta=0`, `lastFrameNonBlank=true` | `0.00 FPS`, `0` active decoders, `< 0.20%` CPU — **PASS** |
| 4. Cosmic Sovereign try-on exit back to Classic (`aurora-tryon-exit-to-classic`) | `cosmic -> classic` | `60s` | `0.00 FPS` | `metalDeviceInitialized=true` (prior try-on), `activeVideoDecoderCount=0` (released) | `0.044%` | `38.89 MiB` (peak `42.97 MiB`, lifetime max `496.31 MiB`) | `preExitRenderedFrames=47`, post-exit `renderedFrameDelta=0`, `resignGraceVerified=true`, `lastFrameNonBlank=true` | Immediate `0.00 FPS` and full decoder release on exit — **PASS** |

---

## 3. Asset & Binary Integrity Summary

| Artifact | Size | SHA-256 | Metadata Verification |
| --- | --- | --- | --- |
| `Resources/CosmicPlates/cosmic_gargantua_1600p.mp4` | `33,610,957` bytes (`33.6 MB` / `32.05 MiB`) | `f3673e32b5af8cf7ec1f7902529903771ed3e4fc95d2d985de060fe4227f8cc6` | `2560×1600`, `30 fps`, `360` frames (`12.0s`), `hvc1` `Main 10` (`yuv420p10le`), `has_b_frames=0`, `bt709` TV range, byte-identical inside `build/CleanNest.app` |
| `build/CleanNest.app/Contents/Resources/CNShaders.metallib` | `100,946` bytes (`0x18A52`) | `421a4fa43aa8318d40272aa9eedee78b60c1dad5b7a854a921b8ea1f2002a0d7` | `MTLB 1.2.7`, `Platform: METALLIB_PLATFORM_MACOS (0x1)`, `PlatformMajor: 14`, `PlatformMinor: 0`, `PlatformUpdate: 0` |
| `docs/images/readme/cosmic-whale-overview.png` | `2880×1800` PNG | `5ab3bdfeba7851c889f8ebe85d9806a4d15a209fc89d9c7d8db0416ffa901942` | Active traffic lights, real rounded corners, zero overlays |
| `docs/images/readme/settings-three-skins.png` | `2880×1800` PNG | `e3562cbab01cd4c3f551781db2ab0226434119d9e2e897a594559be03635ad82` | Fresh Build 88 capture: displays `2560×1600 · 30 fps · 33.6 MB` and 4K slot `预留` badge |
| `docs/images/readme/cosmic-menubar-popovers.png` | `2880×1800` PNG | `7e403ecf2c60dd049e23b5cd57ca5074f0a5a9a937e25d3132d99aa3bc2f5ca4` | Transparent dual menu bar popovers, zero black-box bleed |
| `docs/images/readme/cosmic-floating-capsule.png` | `2880×1800` PNG | `365d51286c522a50a4475a0c85d6b22e513c2a56473f7feddc8b203feb08741c` | Transparent floating capsule & three desktop cards, high-contrast dark lock |

---

## 4. Explicitly Unexecuted / Deferred Items (Signed Release Stage Only)

| Boundary Item | Status | Notes |
| --- | --- | --- |
| Remote GitHub Actions CI, `git push`, Pull Request, Git Tag | **Not executed** | Local freeze stage only; awaiting independent release review |
| Formal Developer ID signing, Apple notarization, stapling, Universal 2 `.pkg` distribution, R2 mirror, Homebrew tap, website deployment | **Not executed** | Deferred to signed release pipeline; local ad-hoc Build 88 validates layout, Metal shader sealing, zero-copy HEVC pipeline, and power budgets, not Apple notarization trust |
| Live `.pkg` upgrade over `/Applications/CleanNest.app` (`0.21.0` / Build `87`) | **Not executed** | Installed `/Applications/CleanNest.app` and running `CleanNestMCP` preserved untouched |
| Manual VoiceOver / full-keyboard walkthrough, 48-hour wall-clock soak, physical Intel Mac / fanless Mac matrix | **Not executed** | Automated rendering and 60-second isolated benchmarks do not replace multi-day physical hardware soak testing |
