# CleanNest 0.13.1 (Build 61) Verification Report

- **Branch**: `agent/0.13.1-visual-craft` (based on `origin/main` `0bd428832b9021b242e76af384d93bdc3c5c96cd` / `v0.13.0`)
- **Version / Build**: `0.13.1` (`61`) across `CleanNest.app`, `CleanNestScanner.xpc`, `CleanNestLoginItem.app`, `CleanNestWidgets`, `cleannest` CLI, and `CleanNestMCP`
- **Visual System**: **Titanium Optical Light (`#E5EBF3` / `#F9FBFF` + Electric Cobalt `#2563EB`) & Space Black Obsidian Prism Dark (`#090C13` / `#0F1521` + Glacial Cyan `#38BDF8`)** — aligned with `yuan-ui-design` `v2.7` and `0kzh/glisse` Liquid Glass composition rules, with Precision Optical Ring `BrandMark` / `AppIcon.icns`, 44-tick APFS vernier raster gauge, live hardware telemetry capsule, and vertical vernier model-fit ticks.
- **Safety Non-Regression**: Zero changes to `Resources/CleanNest.entitlements`, zero new TCC permissions, zero changes to orphan reaping / Trash safety gates.

---

## 1. Deterministic Engineering Gates (`static` & `local-runtime`)

| Check | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| Zero `.rounded` font audit | `rg -n "design:\s*\.rounded" Sources/` | `static` | **PASS** (`0` matches across `CleanNest` & `CleanNestWidgets`) |
| 3-locale strict source audit | `swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` | `static` | **PASS** (`catalog_entries=3621`, `zh-Hans=3621`, `en=3621`, `zh-Hant=3621`, `source_static_missing=0`, `source_dynamic_requires_review=0`) |
| Plist syntax & version parity | `plutil -lint Resources/*Info.plist` + `MCPServerTests.testVersionMatchesDistributionPropertyLists` | `static` | **PASS** (`0.13.1` / `61` across all 4 plists) |
| Entitlements non-regression | `git diff origin/main -- Resources/CleanNest.entitlements` | `static` | **PASS** (`0` diff lines; zero new permissions) |
| Full unit test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` | `local-runtime` | **PASS** (`495` executed, `2` skipped, `0` failures) |
| Self-test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` | `local-runtime` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| Release bundle & Developer ID sign | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer CLEANNEST_CODESIGN_IDENTITY="Developer ID Application: renkai zhang (NC33STD88A)" ./build.sh release` + `codesign --verify --deep --strict --verbose=2 build/CleanNest.app` | `local-runtime` | **PASS** (`valid on disk`, `satisfies its Designated Requirement`) |
| Built-in read-only CLI smoke | `build/CleanNest.app/Contents/Helpers/cleannest version --json` | `local-runtime` | **PASS** (`{"build":"61","product":"CleanNest","read_only":true,"version":"0.13.1"}`) |

---

## 2. Retina Visual Verification (`v3-titanium-prism`, `local-runtime` & `mock`)

Captured at `1298 × 900 pt` (`2596 × 1800 px` Retina) across **Titanium Optical Light (`aqua`, default)** and **Space Black Obsidian Prism Dark (`darkAqua`)**:

1. **Zero Website-Green & Full Hardware Telemetry Upgrade**:
   - Replaced legacy herbal green and yellowish oatmeal paper with Anodized Silver-Ice + Electric Cobalt (`#2563EB`) in Light mode and Space Black Chassis + Glacial Cyan (`#38BDF8`) in Dark mode across `DesignSystem`, `DesktopWidgetHUD`, `CleanNestWidgets`, and `DiskTreemapView`.
   - Upgraded single-source `CNNestMark` (`BrandMark.swift` + `CleanNestIconGenerator`) to an Anodized Obsidian-Cobalt squircle with segmented orbital telemetry arcs and a Glacial Cyan optical core (verified from `16×16` to `1024×1024`).
   - Added real `Darwin.sysctlbyname` hardware identity, live `CPU / °C / PORTS` Liquid Glass pill, 44-tick `CNVernierAllocationBar`, vertical vernier `3B–120B` model-fit ticks, and monospaced protocol tags (`0.0.0.0`, `TCC`, `< 8KB`, `MCP`, `IOKit`).

---

## 3. Scope & Unverified Boundaries

- Current verification covers `arm64` Developer ID signed Release bundle (`build/CleanNest.app`) on Apple M4 Max (`Mac16,6`, 128 GB unified memory, `macOS 27.3`).
- Universal 2 (`x86_64 + arm64`) packaging, `Developer ID Installer` `.pkg` signing, Apple `notarytool` notarization/stapling, `/Applications/CleanNest.app` replacement, and `cleannest.si` deployment are held pending user sign-off on `agent/0.13.1-visual-craft`.
- Real VoiceOver screen reader session and physical `macOS 14` fallback hardware rendering were not run in this local pass.
