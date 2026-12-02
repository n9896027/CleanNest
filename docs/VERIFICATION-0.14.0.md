# CleanNest 0.14.0 (Build 63) Verification Report

- **Version / Build**: `0.14.0` (`63`) across `CleanNest.app`, `CleanNestScanner.xpc`, `CleanNestLoginItem.app`, `CleanNestWidgets`, `cleannest` CLI, and `CleanNestMCP`
- **Core Milestone**: **Container Virtual Disks & Xcode Simulator Deep Governance + CLI/MCP Controlled Onboarding Assistant + Official Homebrew Cask Tap + `WidgetKit` Dual-Profile Auto-Discovery**
- **Safety Non-Regression**: Zero changes to `Resources/CleanNest.entitlements`, zero new TCC permissions, strict read-only target boundary (`CleanNestCLI` and `CleanNestMCP` depend solely on `CleanNestCore`, never `CleanNestMutation`).

---

## 1. Deterministic Engineering Gates (`static` & `local-runtime`)

| Check | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| Zero `.rounded` font audit | `rg -n "design:\s*\.rounded" Sources/` | `static` | **PASS** (`0` matches across `CleanNest` & `CleanNestWidgets`) |
| 3-locale strict source audit | `swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` | `static` | **PASS** (`catalog_entries=3743`, `zh-Hans=3743`, `en=3743`, `zh-Hant=3743`, `source_static_missing=0`, `source_dynamic_requires_review=0`) |
| Plist syntax & version parity | `plutil -lint Resources/*Info.plist` + `MCPServerTests.testVersionMatchesDistributionPropertyLists` | `static` | **PASS** (`0.14.0` / `63` across all 4 plists) |
| Entitlements non-regression | `git diff origin/main -- Resources/CleanNest.entitlements` | `static` | **PASS** (`0` diff lines; zero new permissions) |
| Signing & profile preflight | `./scripts/check-signing-prereqs.sh` | `local-runtime` | **PASS** (`6` prerequisites ready, `0` missing; `discover-widget-profiles.sh` active) |
| Full unit test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` | `local-runtime` | **PASS** (`504` executed, `2` skipped, `0` failures) |
| Self-test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` | `local-runtime` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| Built-in read-only CLI smoke | `build/CleanNest.app/Contents/Helpers/cleannest containers --json` | `local-runtime` | **PASS** (`read_only: true`, zero stderr noise, home paths redacted) |

---

## 2. Key Upgrades Verified in `0.14.0` (`Build 63`)

1. **Container Virtual Disks & Xcode Simulator Deep Governance (`ContainerSimulatorGovernance` & `ContainerSimulatorMutator`)**:
   - Reconciles physical APFS allocated blocks (`totalFileAllocatedSizeKey`) against sparse apparent logical size (`fileSizeKey`) across **Docker Desktop**, **OrbStack**, **Colima**, and **Lima** even when daemons are offline.
   - Audits live Docker daemon `system df` categories (`Images`, `Containers`, `Local Volumes`, `Build Cache`) with hard read-only protection on `Local Volumes` and running containers; exposes scoped, confirmation-gated `docker builder prune -f` and dangling-only `docker image prune -f` (never `-a`).
   - Audits Xcode `CoreSimulator` devices, system Cryptex runtimes, and `~/Library/Developer/CoreSimulator/Caches`, enforcing fail-closed lockout whenever any simulator is `Booted` or a symbolic link is encountered, and moving shared caches to macOS Trash (`FileManager.trashItem`).
2. **CLI Symlink & Controlled Read-Only MCP Onboarding Assistant (`CLIMCPIntegration`)**:
   - Manages `~/.local/bin/cleannest` without `sudo`, refusing to overwrite regular files or non-CleanNest symlinks.
   - Registers or removes `CleanNestMCP` across **Claude Desktop**, **Cursor**, **Claude Code**, and **Codex** only after presenting a redacted diff preview (never exposing sibling server secrets), creating a collision-free `0600` timestamped backup in the same folder, and verifying `mtime`/size against TOCTOU modification.
3. **Read-Only CLI (`7` commands) & Read-Only MCP 3.0 (`14` tools) + Homebrew Tap**:
   - Added `cleannest containers [--json]` and `cleannest.container_simulator_audit`.
   - Published official Homebrew Cask tap (`brew install --cask n9896027/tap/cleannest`) wiring `Contents/Helpers/cleannest` onto `PATH`.
4. **Engineering Hygiene & `WidgetKit` Auto-Discovery**:
   - Eliminated the async scheduling race in `NativeDiskAnalyzerTests.testCancellationPropagatesIntoDetachedScanner` via a deterministic `CancellationBarrier`.
   - Added `scripts/discover-widget-profiles.sh` and live `.appex` status diagnostics in `DesktopWidgetsSettingsView`.

---

## 3. Known Verification Boundaries

- Physical Intel Mac (`x86_64`), batteryless/fanless desktop Mac, clean `macOS 14` Sonoma first-install, real VoiceOver screen-reader session, and dual-profile Apple Developer Portal `WidgetKit` `.appex` installation remain explicitly disclosed boundaries (not claimed before physical device / portal profile evidence exists).
- Real 48-hour continuous background monitor soak (`scripts/verify-system-monitor-soak.sh`) has been initiated on local `/Applications/CleanNest.app` (`0.14.0` Build `63`) and matures after 48 wall-clock hours of sampling.
