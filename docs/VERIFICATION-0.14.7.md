# CleanNest 0.14.7 (Build 72) Verification Report

- **Version / Build**: `0.14.7` (`72`) across **6 / 6** signed Universal 2 components (`CleanNest.app`, `CleanNestScanner.xpc`, `CleanNestLoginItem.app`, `CleanNestWidgets.appex`, `cleannest` CLI, and `CleanNestMCP`)
- **License**: `GPL-3.0` (with Contributor License Agreement in `CLA.md`)
- **Core Milestone**: **Background `CoreAnimation` Footprint Fix (`422 MB → 47 MB`, `-88.9%`) + Official Dual-Profile `CleanNestWidgets.appex` Universal 2 Embedding + 47 New Fail-Closed & Geometry Unit Tests (`572` Total) + `System Data` v2 (30 Disjoint Roots & Reconciliation) + 8th CLI Command (`cleannest advisor`) & 15th Read-Only MCP Tool (`cleannest.space_advisor_report`)**
- **Safety Non-Regression**: Tracked `Resources/CleanNest.entitlements` and `Resources/CleanNestWidgets.entitlements` remain untouched in Git (`build.sh` injects verified Developer ID profile identifiers ephemerally into a temp directory at signing time); `CleanNestCLI` and `CleanNestMCP` link exclusively against `CleanNestCore` with zero mutation symbols.

---

## 1. Deterministic Engineering Gates (`static`, `local-runtime`, `ci`, & `production`)

| Check | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| Zero `.rounded` font audit | `rg -n "design:\s*\.rounded" Sources/` | `static` | **PASS** (`0` matches across `CleanNest` & `CleanNestWidgets`) |
| 3-locale strict source audit | `swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` | `static` | **PASS** (`catalog_entries=4349`, `zh-Hans=4349`, `en=4349`, `zh-Hant=4349`, `source_static_missing=0`, `source_dynamic_requires_review=0`) |
| Plist syntax & version parity | `plutil -lint Resources/*Info.plist` + `MCPServerTests.testVersionMatchesDistributionPropertyLists` | `static` | **PASS** (`0.14.7` / `72` across all 4 plists) |
| Tracked entitlements non-regression | `git diff v0.14.6 -- Resources/CleanNest.entitlements Resources/CleanNestWidgets.entitlements` | `static` | **PASS** (`0` diff lines) |
| Dual Developer ID profile discovery | `./scripts/discover-widget-profiles.sh --require-developer-id` | `local-runtime` | **PASS** (`com.zone.cleannest` + `com.zone.cleannest.widgets`, `APP_GROUP=group.com.zone.cleannest`, Team `NC33STD88A`) |
| Idle memory & `CoreAnimation` budget gate | `scripts/measure-idle-footprint.sh --bundle build/CleanNest.app --menubar-only --enforce-budget` | `local-runtime` | **PASS** (`47.00 MB` steady footprint vs `422.00 MB` in `0.14.6`; `CoreAnimation = 3.88 MB` vs `281.70 MB` in `0.14.6`) |
| Full unit test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` | `local-runtime` | **PASS** (`572` executed, `2` conditionally skipped, `0` failures) |
| Self-test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` | `local-runtime` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| Built-in read-only CLI (8 commands) & MCP (15 tools) | `cleannest advisor --json` + `CleanNestMCP` JSON-RPC batch | `local-runtime` | **PASS** (`0.14.7` / `72`, `read_only: true`, 8 CLI commands & 15 MCP tools verified, zero home-path leakage) |
| Dual-arch CI & CodeQL | GitHub Actions `ci.yml` (`macos-15` + `macos-15-intel`, incl. `--strict-source`) & `codeql.yml` | `ci` | **PASS** (verified on PR merge to `main`) |

---

## 2. Real-Machine Storage & `System Data` Reconciliation (`local-runtime`)

Measured read-only on this Apple Silicon Mac (`994.66 GB` APFS Data volume, `760.61 GB` used, `234.06 GB` available, **without** triggering TCC prompts):

| Non-Overlapping Category | Source Probe | Measured Bytes | Share of `760.61 GB` Used |
| --- | --- | --- | --- |
| Workspace `.turbo` / `.next` build caches (`3` projects) | `HiddenSpaceTrapScanner` | `81.09 GB` (`81,090,506,752 B`) | `10.66%` |
| Stale `/private/var/folders/.../code_sign_clone` (`26` dead clones) | `HiddenSpaceTrapScanner` | `42.02 GB` (`42,019,799,040 B`) | `5.52%` |
| Dormant standalone local LLM weights (`3` models) | `LocalModelStorageInspector` | `177.53 GB` (`177,528,283,136 B`) | `23.34%` |
| Large third-party applications (`>= 1 GB`, `14` apps) | `ApplicationScanner` | `20.32 GB` (`20,324,724,736 B`) | `2.67%` |
| AI Agent caches, logs, archived sessions & VMs (`28` items) | `AgentWorkspaceScanner` | `4.71 GB` (`4,707,426,304 B`) | `0.62%` |
| Container & CoreSimulator caches / unavailable devices | `ContainerSimulatorAuditor` | `5.16 GB` (`5,159,747,584 B`) | `0.68%` |
| Disjoint `SystemDataCatalog` stores (`pnpm` `1.87 GB`, `npm` `1.70 GB`, `logs` `0.19 GB`, `uv` `0.15 GB`, etc.) | `SystemDataScanner` (30 locations; 5 protected skipped without FDA) | `3.94 GB` (excl. `simulators` already counted above) | `0.52%` |
| APFS system purgeable & local snapshot delta | `DiskVolumeSnapshot` (`availableForImportantUsage - available`) | `20.47 GB` (`20,465,037,221 B`) | `2.69%` |
| **Total Non-Overlapping Explained Hidden/Dev/App Footprint (Zero FDA)** | `SpaceSavingAdvisor` + `SystemDataReconciliationSummary` | **`355.24 GB`** (`127.32 GB` immediately safe to Trash) | **`46.70%` of entire SSD used space** (remaining `53.3%` = macOS Sealed System Volume, `/Users` personal repositories/documents/media, and 5 TCC-protected user containers awaiting optional Full Disk Access) |

---

## 3. Desktop HUD & Official `WidgetKit` Verification (`0.14.7`)

- **Official `CleanNestWidgets.appex` (`WidgetKit`)**: Embedded at `CleanNest.app/Contents/PlugIns/CleanNestWidgets.appex` (`x86_64 + arm64` Universal 2), signed inside-out with `Developer ID Application: renkai zhang (NC33STD88A)` and verified Provisioning Profiles sharing App Group `group.com.zone.cleannest`.
- **Permissionless 22pt Continuous Squircle Desktop HUD**: Verified exact `minimumCoverageRatio = 0.12` (12%) and `occludedPanelAlpha = 0.56` via 2D slab union geometry (`DesktopWidgetOcclusionGeometryTests`), eliminating multi-window overlap double-counting and correcting the `0.14.6` changelog/doc typo (`0.35`/`0.78` → `0.12`/`0.56`).

---

## 4. Explicit Verification Boundaries (Honesty Gate)

| Boundary Item | Current Status on `0.14.7 (Build 72)` |
| --- | --- |
| **Apple Notarization, Stapling & Universal 2 (`6 / 6` incl. `.appex`)** | Verified via `CLEANNEST_REQUIRE_DISTRIBUTION=1 scripts/verify-release-candidate.sh` (`PROVENANCE.json` `gateStatus: "distribution-candidate"`). |
| **48-Hour Uninterrupted Real-Machine Soak (`scripts/verify-48h-soak-report.sh`)** | **IN PROGRESS (Freshly restarted on `0.14.7`)** — short-window idle & tour measurements (`47.0 MB` steady footprint, `0.0 MB/h` drift; see `docs/MEMORY-0.14.7.md`) **PASS**, while the 48-hour wall-clock soak counter resets upon installing `0.14.7 (Build 72)` and is never claimed ahead of elapsed wall-clock time. |
| **Physical Intel Mac / Fanless-Batteryless Mac / Clean `macOS 14` Install / Live VoiceOver** | Disclosed as untested physical hardware/OS combinations (Intel compilation & unit tests are verified on GitHub Actions `macos-15-intel`). |
