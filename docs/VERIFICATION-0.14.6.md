# CleanNest 0.14.6 (Build 71) Verification Report

- **Version / Build**: `0.14.6` (`71`) across `CleanNest.app`, `CleanNestScanner.xpc`, `CleanNestLoginItem.app`, `CleanNestWidgets`, `cleannest` CLI, and `CleanNestMCP`
- **Core Milestone**: **Obsidian Halo & Dehua Nacre Porcelain Dual-Material UI + 7-Dimension Plain-Language Space Saving Advisor & 4 Hidden Space Traps + 22pt Continuous Squircle Frosted Desktop HUD & Codebase Precision Audit**
- **Safety Non-Regression**: Zero changes to `Resources/CleanNest.entitlements`, zero new TCC permissions, strict read-only target boundary (`CleanNestCLI` and `CleanNestMCP` depend solely on `CleanNestCore`, never `CleanNestMutation`).

---

## 1. Deterministic Engineering Gates (`static`, `local-runtime`, & `ci`)

| Check | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| Zero `.rounded` font audit | `rg -n "design:\s*\.rounded" Sources/` | `static` | **PASS** (`0` matches across `CleanNest` & `CleanNestWidgets`) |
| 3-locale strict source audit | `swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` | `static` | **PASS** (`catalog_entries=4323`, `zh-Hans=4323`, `en=4323`, `zh-Hant=4323`, `source_static_missing=0`, `source_dynamic_requires_review=0`) |
| Plist syntax & version parity | `plutil -lint Resources/*Info.plist` + `MCPServerTests.testVersionMatchesDistributionPropertyLists` | `static` | **PASS** (`0.14.6` / `71` across all 4 plists) |
| Entitlements non-regression | `git diff v0.14.2 -- Resources/CleanNest.entitlements` | `static` | **PASS** (`0` diff lines; zero new permissions) |
| Signing & profile preflight | `./scripts/check-signing-prereqs.sh` | `local-runtime` | **PASS** (`6` prerequisites ready, `0` missing; `discover-widget-profiles.sh` active) |
| Full unit test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` | `local-runtime` | **PASS** (`525` executed, `2` skipped, `0` failures) |
| Self-test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` | `local-runtime` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| Dual-arch CI & CodeQL | GitHub Actions `ci.yml` (`macos-15` + `macos-15-intel`) & `codeql.yml` | `ci` | **PASS** (`Build and self-test`, `Compatibility (Apple Silicon)`, `Compatibility (Intel)`, `Dependency review`, `CodeQL (Swift)`) |
| Built-in read-only CLI & MCP smoke | `build/CleanNest.app/Contents/Helpers/cleannest version --json` + batched single-write JSON-RPC stdio test | `local-runtime` | **PASS** (`0.14.6` / `71`, `read_only: true`, 14 MCP tools verified in single stdin batch, zero stderr noise) |

---

## 2. Key Upgrades Verified in `0.14.6` (`Build 71`)

1. **Dual-Material Optical Design System (`Theme.swift`, `Components.swift`, `OverviewView.swift`)**:
   - **Obsidian Halo (Dark Mode)**: Matte optical obsidian canvas (`#06070B` / `#08090D`), strict single-focal `04 Rim Card` thin-film interference edge (`#FF7A59 → #FBBF24 → #38BDF8 → #D479F9`), quiet `#0D1017` subordinate cards with hover rim awakening, `CNHaloToggleStyle`, `CNPrismActionButton` with 3D Pearl badge, and `CNSpectrumAllocationBar` continuous spectrum orb.
   - **Dehua Glazed Porcelain & Akoya Mother-of-Pearl (Light Mode)**: Warm bisque unglazed accents (`#EBE7E0`) paired with glazed alabaster stage (`#F8F6F1`), `1.5pt` pure-white bone-china glaze lip (`#FFFFFF`) over subsurface rose-champagne / opal / celadon mother-of-pearl sheen, and concave bisque porcelain grooves (`#E7E2D9`) housing domed porcelain pills and 3D Akoya pearl spheres.
2. **7-Dimension Plain-Language Space Saving Advisor & 4 Hidden Space Traps (`SpaceSavingAdvisor`, `HiddenSpaceTrapScanner`, `HiddenSpaceTrapMutator`, `DiskPrivacyPolicy`)**:
   - Permissionless disk browsing across `/`, `~`, and `~/Library` with pre-traversal `FTS_SKIP` TCC privacy-root skipping (zero cascading permission popups) and automatic cache invalidation once Full Disk Access is granted.
   - Rewrote app-wide technical jargon into plain Vibe-Coder copy ("what it is, why it accumulated, whether chat/login/code is safe") and added deterministic detection + Trash-first governance for 4 high-impact hidden space traps: stale `/private/var/folders/.../XPCServices/*.code_sign_clone` copies, workspace `.turbo` / `.next` / Playwright / `.parcel-cache` build artifacts (open-file gated; source & `.git` untouched), uninstalled app/game `~/Library/Application Support` orphan folders (Spotlight + `/Applications` + `>= 14d` idle verified, `<org>` namespace containers rejected), and standalone `~/.mlx-serve` model directories — plus a `~/.Trash` pending-reclaim disclosure banner.
3. **22pt Continuous Squircle Frosted Desktop HUD & Codebase Precision Audit (`DesktopWidgetHUD`, `IncidentFlightRecorder`, `CleanNestApp`)**:
   - Eliminated rectangular `NSPanel` backing-store border bleed by disabling `panel.hasShadow`, adding a `12pt` click-through shadow margin, and masking a native `NSVisualEffectView(.behindWindow)` to an exact `22pt` continuous squircle (`CALayer.cornerCurve = .continuous`).
   - Replaced false `NSApp.isActive` dimming (`0.42` opacity whenever switching to Finder/Terminal) with `CGWindowListCopyWindowInfo` real window-overlap occlusion detection (`1.0` full clarity when visible on desktop; gentle `0.56` recede only when `>= 12%` covered by an upper window).
   - Healed legacy raw English `"nominal"` thermal strings in `IncidentSummaryNormalizer.humanized`, localized `NativeThermalState` / `MemoryPressureLevel` / `NVMeSmartStatus`, added `refreshLocalModelStorageLedger()` to the 7-step Space Advisor scan, deduplicated nested build caches and dynamically overlapping `systemData` paths, enforced single `"main"` window restoration on `⌘W` + Dock reopen, and refined `900pt` narrow-window wrapping.

---

## 3. Known Verification Boundaries

- **Distribution Trust Tier (`L3`)**: Official release installers (`CleanNest-0.14.6-71.pkg` & `CleanNest-0.14.6-71.zip`) are Universal 2 (`x86_64 + arm64`), signed with `Developer ID Application` / `Developer ID Installer` (`NC33STD88A`), notarized by Apple `notarytool`, stapled, and verified by `spctl --assess` (`PROVENANCE.json` `gateStatus: "distribution-candidate"`).
- **Hardware & Environment Limits**: Physical Intel Mac (`x86_64`), batteryless/fanless desktop Mac, clean `macOS 14` Sonoma first-install, live VoiceOver screen-reader session, and dual-profile Apple Developer Portal `WidgetKit` `.appex` installation remain explicitly disclosed boundaries rather than implied by CI.
