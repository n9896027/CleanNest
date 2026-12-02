# CleanNest 0.13.1 (Build 61) Verification Report

- **Branch**: `agent/0.13.1-visual-craft` (based on `origin/main` `0bd428832b9021b242e76af384d93bdc3c5c96cd` / `v0.13.0`)
- **Version / Build**: `0.13.1` (`61`) across `CleanNest.app`, `CleanNestScanner.xpc`, `CleanNestLoginItem.app`, `CleanNestWidgets`, `cleannest` CLI, and `CleanNestMCP`
- **Visual System**: **Warm Alabaster Inset Stage & Apple Liquid Glass** — aligned with `yuan-ui-design` `v2.7` (`v2.7.0-dev.1`) and `0kzh/glisse` Liquid Glass composition & optical rules, combining native `macOS 26+` SwiftUI `.glassEffect` / `.buttonStyle(.glass)` (`#if compiler(>=6.2)`) with Glisse-calibrated oblique rim-shine fallbacks for `macOS 14–15` and Reduced Transparency.
- **Safety Non-Regression**: Zero changes to `Resources/CleanNest.entitlements`, zero new TCC permissions, zero changes to orphan reaping / Trash safety gates.

---

## 1. Deterministic Engineering Gates (`static` & `local-runtime`)

| Check | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| Zero `.rounded` font audit | `rg -n "design:\s*\.rounded" Sources/` | `static` | **PASS** (`0` matches across `CleanNest` & `CleanNestWidgets`) |
| 3-locale strict source audit | `swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` | `static` | **PASS** (`catalog_entries=3613`, `zh-Hans=3613`, `en=3613`, `zh-Hant=3613`, `source_static_missing=0`, `source_dynamic_requires_review=0`) |
| Plist syntax & version parity | `plutil -lint Resources/*Info.plist` + `MCPServerTests.testVersionMatchesDistributionPropertyLists` | `static` | **PASS** (`0.13.1` / `61` across all 4 plists) |
| Entitlements non-regression | `git diff origin/main -- Resources/CleanNest.entitlements` | `static` | **PASS** (`0` diff lines; zero new permissions) |
| Full unit test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` | `local-runtime` | **PASS** (`495` executed, `2` skipped, `0` failures) |
| Self-test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` | `local-runtime` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| Release bundle & Developer ID sign | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer CLEANNEST_CODESIGN_IDENTITY="Developer ID Application: renkai zhang (NC33STD88A)" ./build.sh release` + `codesign --verify --deep --strict --verbose=2 build/CleanNest.app` | `local-runtime` | **PASS** (`valid on disk`, `satisfies its Designated Requirement`) |
| Built-in read-only CLI smoke | `build/CleanNest.app/Contents/Helpers/cleannest version --json` | `local-runtime` | **PASS** (`{"build":"61","product":"CleanNest","read_only":true,"version":"0.13.1"}`) |

---

## 2. Two-Round Retina Visual Critique & Polish (`local-runtime` & `mock`)

Captured at `1298 × 900 pt` (`2596 × 1800 px` Retina) across **Warm Alabaster Light Mode (`aqua`, default)** and **Quiet Obsidian Dark Mode (`darkAqua`)**:

1. **Round 1 Critique Findings (all resolved in Round 2)**:
   - **Secondary `.cnGlassButton()` inherited root `.tint(CNTheme.accentStrong)` on `macOS 26+`**: Secondary glass buttons (`复制地址`, `工具账本`, `推荐项`, `选择文件夹`, `Finder`, `查看扫描诊断`) rendered as solid forest-green pills instead of translucent frosted Liquid Glass → isolated `cnGlassButton(prominent: false)` with explicit `.tint(nil)` and switched root control tint to calm Ceramic Sage `CNTheme.accent`, restoring pure crystal-clear Apple Liquid Glass on all secondary controls.
   - **AppKit `.pickerStyle(.segmented)` green bars in Space Governance**: Segmented pickers in `DiskAnalyzeView`, `ApplicationsView`, and `LocalModelsView` inherited dark-green tint → upgraded primary switchers (`先看空间 | 处理建议 | 核对详情`, `按用途类别 | 按静置时长`, `名称 | 体积 | 上次打开`, etc.) to `CNSegmentedFilterBar` Liquid Glass capsules and applied `.tint(nil)` to remaining inline segmented pickers.
   - **Flush bottom action bar in `ApplicationsView`**: Replaced legacy `.background(.bar)` bottom strip with a floating `cnLiquidGlass(cornerRadius: 16, interactive: true)` bar + `CNCeramicActionButton`, unifying `应用卸载` with `清理空间`'s floating `ReviewBar`.
   - **Minor `...` truncations in Cockpit (`OverviewView` & `UnifiedMemorySandboxCard`) & `⌘K` scroll clipping**: Trimmed inline memory bucket summary to top 2 active buckets (full 5-bucket ledger remains 1 click away in the Breakdown Popover), streamlined narrow right-column shortcut rows (`孤儿与进程树`, `卸载 App`) to clean single-line key-value format, and added `.clipped()` to `FeatureSearchView`'s result list.

2. **Verified Visual Outcomes Across All 5 Workspaces + Settings + `⌘K`**:
   - **Shell & Stage (`RootView`, `WorkspaceContainerViews`)**: Seamless `#EFEEE9` Warm Linen outer shell + floating `15pt`-radius `#FCFBF8` Warm Alabaster stage + floating Liquid Glass `WorkspaceSubTabBar` capsule + 1-click sidebar appearance switcher (`温润浅色` / `静谧深色` / `跟随系统`).
   - **Workspace 1 — Cockpit (`OverviewView`, `UnifiedMemorySandboxCard`)**: `7:5` Ceramic Sage Space Hero + Sculptural Unified Memory Card (`5`-segment proportional memory bar + `3B–120B` 6-node linear model-fit scale + breakdown popover) + borderless open two-column paper ledger (`待你过目` + `本机脉搏与快捷入口`).
   - **Workspace 2 — Runtime Control (`RuntimeProcessTreeView`, `LocalPortRadarView`, `LocalModelsView`, `AgentWorkspaceView`)**: High-density tabular port radar (`11+` endpoints above the fold), calm 1-line orphan status strip, Liquid Glass filter capsules, and clear frosted glass action clusters.
   - **Workspace 3 — Space Governance (`CleanupView`, `DiskAnalyzeView`, `ApplicationsView`, `SystemDataView`)**: Warm stone cards, Liquid Glass segmented capsules, and floating Liquid Glass bottom review/uninstall bars with deep ceramic primary CTAs.
   - **Workspace 4 & 5 + Settings + HUD + `⌘K` (`MacDevDoctorView`, `SystemViews`, `ActivityView`, `DesktopWidgetHUD`, `SettingsView`, `FeatureSearchView`)**: `54pt` health score gauge + IOKit Battery/NVMe S.M.A.R.T. ledger, warm telemetry tiles, `界面外观` preference card, Liquid Glass desktop HUD cards, and floating `⌘K` command palette.

---

## 3. Scope & Unverified Boundaries

- Current verification covers `arm64` Developer ID signed Release bundle (`build/CleanNest.app`) on Apple M4 Max (`Mac16,6`, 128 GB unified memory, `macOS 27.3`).
- Universal 2 (`x86_64 + arm64`) packaging, `Developer ID Installer` `.pkg` signing, Apple `notarytool` notarization/stapling, `/Applications/CleanNest.app` replacement, and `cleannest.si` deployment are intentionally held pending user sign-off on `agent/0.13.1-visual-craft`.
- Real VoiceOver screen reader session and physical Intel Mac / `macOS 14` fallback hardware rendering were not run in this local pass (Glisse fallback paths are verified in code under `#if compiler(>=6.2)` + `accessibilityReduceTransparency`).
