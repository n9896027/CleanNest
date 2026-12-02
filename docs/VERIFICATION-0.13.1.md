# CleanNest 0.13.1 (Build 61) Verification Report

- **Branch**: `agent/0.13.1-visual-craft` (based on `origin/main` `0bd428832b9021b242e76af384d93bdc3c5c96cd` / `v0.13.0`)
- **Version / Build**: `0.13.1` (`61`) across `CleanNest.app`, `CleanNestScanner.xpc`, `CleanNestLoginItem.app`, `CleanNestWidgets`, `cleannest` CLI, and `CleanNestMCP`
- **Scope**: Comprehensive UI/visual craft, Dark/Light dynamic token architecture, typography discipline, and high-density tabular ledger upgrade aligned with `yuan-ui-design` (*Precision Instrument & Tabular Ledger*). Zero changes to entitlements, TCC boundaries, or mutation safety gates.

---

## 1. Deterministic Engineering Gates (`static` & `local-runtime`)

| Check | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| Zero `.rounded` font audit | `rg -n "design:\s*\.rounded" Sources/` | `static` | **PASS** (`0` matches across `CleanNest` & `CleanNestWidgets`) |
| 3-locale strict source audit | `swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` | `static` | **PASS** (`catalog_entries=3599`, `zh-Hans=3599`, `en=3599`, `zh-Hant=3599`, `source_static_missing=0`, `source_dynamic_requires_review=0`) |
| Plist syntax & version parity | `plutil -lint Resources/*Info.plist` + `MCPServerTests.testVersionMatchesDistributionPropertyLists` | `static` | **PASS** (`0.13.1` / `61` across all 4 plists) |
| Entitlements non-regression | `git diff origin/main -- Resources/CleanNest.entitlements` | `static` | **PASS** (`0` diff lines; zero new permissions) |
| Full unit test suite | `swift test` | `local-runtime` | **PASS** (`495` executed, `2` skipped, `0` failures in `19.27s`) |
| Self-test suite | `swift run CleanNestSelfTest` | `local-runtime` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| Release bundle & Developer ID sign | `CLEANNEST_CODESIGN_IDENTITY="Developer ID Application: renkai zhang (NC33STD88A)" ./build.sh release` + `codesign --verify --deep --strict --verbose=2 build/CleanNest.app` | `local-runtime` | **PASS** (`valid on disk`, `satisfies its Designated Requirement`) |
| Built-in read-only CLI smoke | `build/CleanNest.app/Contents/Helpers/cleannest version --json` | `local-runtime` | **PASS** (`{"build":"61","product":"CleanNest","read_only":true,"version":"0.13.1"}`) |

---

## 2. Two-Round Retina Visual Verification (`local-runtime` & `mock`)

Captured at exact `1298 × 1124 pt` (`2596 × 2248 px` Retina, matching `0.13.0` baseline dimensions) across both **Dark Mode (`darkAqua`)** and **Light Mode (`aqua`)**:

1. **Round 1 Critique Findings (all resolved in Round 2)**:
   - Dark Mode primary `.borderedProminent` buttons used bright `#31D09F` background with white text (~2.1:1 luminance ratio) → tuned `CNTheme.accentStrong` to deep Forest Emerald (`#137E5B` dark / `#0C7354` light) and bound window `.tint(CNTheme.accentStrong)`, achieving crisp `>= 5.0:1` WCAG AA white-text contrast in both modes while preserving luminous `CNTheme.accent` on active indicators and dots.
   - `CNTelemetryRibbon` active bottom indicator bar extended into the `12pt` corner radius on edge cells → added `.clipShape(RoundedRectangle(cornerRadius: CNTheme.cardRadius, style: .continuous))` before `.overlay(...)`.
   - `FeatureSearchView` (`⌘K`) top-right close badge showed `"关闭"` text and wrapped the left footer instruction onto 2 lines at `620pt` width → switched to `CNKeycapBadge(text: "ESC")` and widened the palette to `656pt` with single-line layout priority, achieving a clean 1-line status bar in both Dark and Light modes.

2. **Verified Visual Outcomes**:
   - **Cockpit (`OverviewView` + `UnifiedMemorySandboxCard`)**: Unified `priorityCommandLedger`, 4-cell `CNTelemetryRibbon`, strict `3 × 2` grids for both 6 memory buckets and 6 local model tiers (`3B`–`120B Q4`, zero `5 + 1` orphan row wrapping), and full above-the-fold visibility including incident strip and quick actions.
   - **Port Radar (`LocalPortRadarView`)**: Seamless `48pt` hairline tabular ledger displays **11 full listening endpoints** above the fold (vs. 4.5 cards in `0.13.0`), with amber highlight reserved strictly for non-loopback `0.0.0.0` / `::` listeners.
   - **Runtime Process Tree (`RuntimeProcessTreeView`)**: Calm 1-line strip when `orphanedNodes.isEmpty`, amber `MCP 服务` pill and selection drawer in anomaly state (`CLEANNEST_DEMO=1`), and `1.5pt` vertical tree rail for active host groups.
   - **Mac Dev Doctor (`MacDevDoctorView`)**: `54pt` circular precision score gauge + key-value `specLedgerRow` tables for IOKit Battery & NVMe S.M.A.R.T. metrics + segmented LaunchAgent audit ledger.
