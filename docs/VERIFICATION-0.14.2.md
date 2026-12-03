# CleanNest 0.14.2 (Build 65) Verification Report

- **Version / Build**: `0.14.2` (`65`) across `CleanNest.app`, `CleanNestScanner.xpc`, `CleanNestLoginItem.app`, `CleanNestWidgets`, `cleannest` CLI, and `CleanNestMCP`
- **Core Milestone**: **Zero-Subprocess Background Idle Engine + Notch-Safe Unified Optical MenuBar & `GUARD` Badge + 6-Stack Container/Simulator/Homebrew Governance + 7-Client Controlled Read-Only MCP Assistant**
- **Safety Non-Regression**: Zero changes to `Resources/CleanNest.entitlements`, zero new TCC permissions, strict read-only target boundary (`CleanNestCLI` and `CleanNestMCP` depend solely on `CleanNestCore`, never `CleanNestMutation`).

---

## 1. Deterministic Engineering Gates (`static`, `local-runtime`, & `ci`)

| Check | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| Zero `.rounded` font audit | `rg -n "design:\s*\.rounded" Sources/` | `static` | **PASS** (`0` matches across `CleanNest` & `CleanNestWidgets`) |
| 3-locale strict source audit | `swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` | `static` | **PASS** (`catalog_entries=3786`, `zh-Hans=3786`, `en=3786`, `zh-Hant=3786`, `source_static_missing=0`, `source_dynamic_requires_review=0`) |
| Plist syntax & version parity | `plutil -lint Resources/*Info.plist` + `MCPServerTests.testVersionMatchesDistributionPropertyLists` | `static` | **PASS** (`0.14.2` / `65` across all 4 plists) |
| Entitlements non-regression | `git diff v0.14.0 -- Resources/CleanNest.entitlements` | `static` | **PASS** (`0` diff lines; zero new permissions) |
| Signing & profile preflight | `./scripts/check-signing-prereqs.sh` | `local-runtime` | **PASS** (`6` prerequisites ready, `0` missing; `discover-widget-profiles.sh` active) |
| Full unit test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` | `local-runtime` | **PASS** (`512` executed, `2` skipped, `0` failures) |
| Self-test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` | `local-runtime` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| Dual-arch CI & CodeQL | GitHub Actions `ci.yml` (`macos-15` + `macos-15-intel`) & `codeql.yml` | `ci` | **PASS** (`Build and self-test`, `Compatibility (Apple Silicon)`, `Compatibility (Intel)`, `Dependency review`, `CodeQL (Swift)`) |
| Built-in read-only CLI & MCP smoke | `build/CleanNest.app/Contents/Helpers/cleannest containers --json` + batched JSON-RPC stdio test | `local-runtime` | **PASS** (`read_only: true`, 6 container stacks reported, zero stderr noise, home paths redacted) |

---

## 2. Key Upgrades Verified in `0.14.2` (`Build 65`)

1. **Zero-Subprocess Background Idle Engine (`LocalModelRuntimeDiscovery`, `LocalPortRadar`, & `IncidentFlightRecorder`)**:
   - Added a `< 1 ms` native Darwin `proc_pidinfo` + non-blocking loopback `127.0.0.1` pre-gate (`fastActivityGate`), eliminating background `lsof`, `ps`, `launchctl` subprocesses and closed-port `URLSession` requests when no local model server is active.
   - Suppressed `.discovering` menu bar flashes and redundant `scheduleWidgetSnapshotSync()` disk writes on silent background ticks.
   - Added a two-stage kernel `SystemMemoryProbe` lazy edge gate (`recordQuietSampleIfNoTrigger`) to `IncidentFlightRecorder`, preserving exact 5-minute swap/pressure state in `O(1)` while skipping 4,096-PID sweeps during quiet ticks (live steady-state background CPU observed at `0.0%`).
2. **Notch-Safe Unified Optical MenuBar & `GUARD` Badge (`MenuBarMonitor` & `LocalModelMenuBar`)**:
   - Single-item unified compact strip (`MenuBarGroupingMode.unified`, ~38% narrower width) with two-tier `1.0 / 0.56` alpha optical contrast, fixed-slot stacked `↑ / ↓` network rates, `autoHideIdleMetrics` for `0 RPM` fans and stopped `MODEL`, free SSD space display, and memory-pressure-prioritized `1.5pt` micro-bars.
   - Zero-idle-width `GUARD` badge surfacing only on orphan MCP helpers or `0.0.0.0` LAN-exposed ports, paired with an inline active-port & Git worktree popover card, cross-metric smooth popover re-anchoring, right-click `NSMenu` quick toggles, and Settings drag-to-reorder strip.
3. **6-Stack Container Disk Reconciliation, Simulator Dry-Run Preview & Homebrew Cleanup (`ContainerSimulatorGovernance` & `NativeDeveloperStorage`)**:
   - Expanded APFS physical block vs sparse logical size reconciliation to **Docker Desktop**, **OrbStack**, **Podman Machine**, **Colima**, **Lima**, and **Apple Container** (`6` stacks total), while maintaining 100% hard read-only locks on `Local Volumes` and running containers.
   - Added itemized `unavailableDevices` dry-run previews in `ContainerActionConfirmationSheet` before `xcrun simctl delete unavailable`.
   - Added native **Homebrew** cache governance (`brew cleanup --dry-run -s` preview + confirmation-gated `brew cleanup -s` + before/after APFS free-space verification).
4. **7-Client Controlled Read-Only MCP Onboarding Assistant (`CLIMCPIntegration`)**:
   - Expanded redacted diff-previewed + `0600`-backed-up + TOCTOU-checked `CleanNestMCP` registration from 4 to **7** AI clients: **Claude Desktop**, **Cursor**, **Claude Code**, **Codex**, **Windsurf** (`~/.codeium/windsurf/mcp_config.json`), **Gemini CLI** (`~/.gemini/settings.json`), and **Zed** (`~/.config/zed/settings.json` `context_servers`, failing closed if JSONC comments are present).

---

## 3. Known Verification Boundaries

- **Distribution Trust Tier (`L3`)**: Official release installers (`CleanNest-0.14.2-65.pkg` & `CleanNest-0.14.2-65.zip`) are Universal 2 (`x86_64 + arm64`), signed with `Developer ID Application` / `Developer ID Installer` (`NC33STD88A`), notarized by Apple `notarytool`, stapled, and verified by `spctl --assess` (`PROVENANCE.json` `gateStatus: "distribution-candidate"`).
- **Hardware & Environment Limits**: Physical Intel Mac (`x86_64`), batteryless/fanless desktop Mac, clean `macOS 14` Sonoma first-install, live VoiceOver screen-reader session, and dual-profile Apple Developer Portal `WidgetKit` `.appex` installation remain explicitly disclosed boundaries rather than implied by CI.
- **Continuous 48-Hour Soak**: Real wall-clock background soak (`~/Library/Application Support/CleanNest/soak/system-monitor-soak-0.14.0.tsv`) is actively running (`716+` continuous 60-second samples collected so far with `soak_not_running=0`, steady-state `0.0%` CPU on `0.14.2` Build `65`) and will only be claimed as a completed 48-hour soak after full wall-clock completion passes `scripts/verify-48h-soak-report.sh`.
