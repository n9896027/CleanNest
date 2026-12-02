# CleanNest 0.13.2 (Build 62) Verification Report

- **Version / Build**: `0.13.2` (`62`) across `CleanNest.app`, `CleanNestScanner.xpc`, `CleanNestLoginItem.app`, `CleanNestWidgets`, `cleannest` CLI, and `CleanNestMCP`
- **Visual & Interaction System**: **Titanium Optical Light (`#E5EBF3` / `#F9FBFF` + Electric Cobalt `#2563EB`) & Space Black Obsidian Prism Dark (`#090C13` / `#0F1521` + Glacial Cyan `#38BDF8`)** — aligned with `yuan-ui-design` `v2.7` and `0kzh/glisse` Liquid Glass composition rules, with single-source Precision Optical Ring `BrandMark` / `AppIcon.icns`, 44-tick APFS vernier raster gauge, vertical vernier `3B–120B` model-fit ticks, and first-mouse free-dragging + magnetic-snapping + multi-display `DesktopWidgetHUD`.
- **Safety Non-Regression**: Zero changes to `Resources/CleanNest.entitlements`, zero new TCC permissions, zero changes to orphan reaping / Trash safety gates.

---

## 1. Deterministic Engineering Gates (`static` & `local-runtime`)

| Check | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| Zero `.rounded` font audit | `rg -n "design:\s*\.rounded" Sources/` | `static` | **PASS** (`0` matches across `CleanNest` & `CleanNestWidgets`) |
| 3-locale strict source audit | `swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` | `static` | **PASS** (`catalog_entries=3621`, `zh-Hans=3621`, `en=3621`, `zh-Hant=3621`, `source_static_missing=0`, `source_dynamic_requires_review=0`) |
| Plist syntax & version parity | `plutil -lint Resources/*Info.plist` + `MCPServerTests.testVersionMatchesDistributionPropertyLists` | `static` | **PASS** (`0.13.2` / `62` across all 4 plists) |
| Entitlements non-regression | `git diff origin/main -- Resources/CleanNest.entitlements` | `static` | **PASS** (`0` diff lines; zero new permissions) |
| Full unit test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` | `local-runtime` | **PASS** (`495` executed, `2` skipped, `0` failures) |
| Self-test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` | `local-runtime` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| Built-in read-only CLI smoke | `build/CleanNest.app/Contents/Helpers/cleannest version --json` | `local-runtime` | **PASS** (`{"build":"62","product":"CleanNest","read_only":true,"version":"0.13.2"}`) |

---

## 2. Key Upgrades Verified in `0.13.2` (`Build 62`)

1. **Titanium Optical & Space Black Obsidian Dual-Mode Architecture**:
   - Eliminated legacy herbal green and yellowish paper across all 5 workspaces, `SettingsView`, `DesktopWidgetHUD`, `CleanNestWidgets`, and `DiskTreemapView`.
   - Default `钛银浅色` (`#E5EBF3` shell + `#F9FBFF` stage + `#0F172A` CTA + `#2563EB` Electric Cobalt) paired with 1-click `黑钛深色` (`#090C13` chassis + `#0F1521` prism stage + `#F1F5F9` Titanium CTA + `#38BDF8` Glacial Cyan) and `跟随系统`.
   - Native `macOS 26+` SwiftUI `.glassEffect` / `.buttonStyle(.glass)` (`#if compiler(>=6.2)`) with Glisse oblique rim-shine fallback for `macOS 14–15` and Reduced Transparency.
2. **Precision Optical Ring Brand Mark & Hardware Telemetry Instruments**:
   - Unified `CNNestMark` (`BrandMark.swift` + `CleanNestIconGenerator`) across `AppIcon.icns` (`16×16` to `1024×1024`), sidebar, MenuBar popover, and About card.
   - Added 44-tick `CNVernierAllocationBar`, live `Darwin.sysctlbyname` hardware identity & `CPU / °C / PORTS` Liquid Glass pill, 6-tier vertical vernier model-fit scale, and monospaced engineering tags (`RETRY`, `TCC`, `0.0.0.0`, `< 8KB`, `MCP`, `BUNDLE`, `IOKit`).
3. **Free-Dragging, Magnetic-Snapping, Multi-Display Desktop HUD Cards (`DesktopWidgetHUD`)**:
   - Implemented `DesktopWidgetHostingView.acceptsFirstMouse -> true` and `DesktopWidgetPanel.sendEvent` screen-coordinate drag tracking (`3.5pt` threshold + out-of-bounds `leftMouseUp` button-press cancellation), `7pt` sibling edge magnetic alignment (`⌥` to bypass), seamless multi-display crossing, and live appearance sync.

---

## 3. Known Verification Boundaries

- Physical Intel Mac (`x86_64`), batteryless/fanless desktop Mac, clean `macOS 14` Sonoma first-install, 48-hour continuous sleep/wake soak, real VoiceOver screen-reader session, and dual-profile Apple Developer Portal `WidgetKit` `.appex` installation remain explicitly disclosed boundaries (not claimed from CI or local Apple Silicon runs).
