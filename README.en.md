<div align="center">

<img src="docs/images/readme/app-icon.png" width="88" height="88" alt="CleanNest Icon">

# CleanNest

**On-device macOS AI runtime control plane and evidence-led storage governance.**

Unify orphan MCP process trees, listening ports and Git worktrees, Apple Silicon unified-memory budgets, local model topologies, hardware lifespan diagnostics, and recoverable Trash-first cleanup into one verifiable local chain of evidence. See first, verify second, decide last — AI and CLI tools can never authorize deletion.

[简体中文](README.md) · **English** · [繁體中文](README.zh-TW.md) · [日本語](README.ja.md) · [Español](README.es.md) · [한국어](README.ko.md)

[![CI](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml)
[![CodeQL](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-0F172A?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6.0%2B-2563EB?logo=swift&logoColor=white)
[![GPLv3 License](https://img.shields.io/badge/License-GPLv3-38BDF8.svg)](LICENSE)

[Website cleannest.si](https://cleannest.si/) · [Latest Release](https://github.com/n9896027/CleanNest/releases/latest) · [0.15.0 Changelog](CHANGELOG.md) · [0.14.9 Verification](docs/VERIFICATION-0.14.9.md) · [Documentation](#documentation) · [Security](SECURITY.md)

</div>

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="CleanNest Cockpit in Dehua Nacre Porcelain Light mode">
      <p align="center"><sub><strong>Dehua Nacre Porcelain (Default Light)</strong> · Pure-white glaze lip, Akoya mother-of-pearl blush & concave bisque grooves</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="CleanNest Cockpit in Obsidian Halo Dark mode">
      <p align="center"><sub><strong>Obsidian Halo (Dark)</strong> · Matte obsidian stage, focal thin-film interference rim & 3D pearl spectrum bar</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>Synthetic demo mode (<code>CLEANNEST_DEMO=1</code>) · Real native macOS UI · Zero user files, private processes, or personal model data</sub></p>

CleanNest is not a legacy disk cleaner wrapped in AI marketing copy. It is engineered for Macs running Claude Code, Codex, Cursor, parallel Git worktrees, local LLM servers (oMLX, MLX-LM, Ollama, LM Studio), and heavy developer toolchains — explaining in plain language what is secretly eating hundreds of GBs, which orphan MCP helper is leaking memory, which Git worktree owns a port, how large a quantized model fits into unified memory, whether battery/NVMe health is degrading, and what can be moved safely to the macOS Trash with per-item recovery.

| Dual-Material Cockpit & HUD | 7-Dim Space Advisor & 4 Traps | AI Runtime & Unified Memory | Containers, Simulators & Storage | Dev Doctor & Read-Only Automation |
| --- | --- | --- | --- | --- |
| Nacre Porcelain & Obsidian Halo, `22pt` squircle HUD, signed `WidgetKit` & notch-safe `GUARD` bar | Finds `code_sign_clone`, `.turbo`/`.next`, uninstalled app leftovers & `.mlx-serve` | Orphan MCP reaper, zero-subprocess port & worktree radar, 5-way `3B–120B` sandbox | 6-stack container disk audit, Simulator & Homebrew prune, SHA-256 Trash ledger | IOKit battery/NVMe S.M.A.R.T., 4-action Maintenance closure, 8-cmd CLI & 15-tool MCP |

> [!IMPORTANT]
> Official Universal 2 (`arm64 + x86_64`) installers are signed with Developer ID Application / Installer, notarized by Apple, and stapled. Install via Homebrew (`brew install --cask n9896027/tap/cleannest`) or download from [GitHub Releases](https://github.com/n9896027/CleanNest/releases/latest) and [cleannest.si](https://cleannest.si/). CI ad-hoc artifacts are strictly for automated verification.

## What's New in 0.15.0 (Build 75)

**Version 0.15.0 (Build 75)** is a **"Convergence & Trust"** engineering hardening and interaction closure release built on top of `0.14.6–0.14.9` (dual-material UI, `-88.9%` idle memory reduction, signed `WidgetKit`, Activity Monitor-aligned unified memory deduplication, and `dl.cleannest.si` edge mirror updates). It adds zero new high-risk maintenance actions; all **598 automated XCTests** (`0` failures, `2` conditionally skipped), the strict **4,441-key** trilingual source audit (`0` missing / `0` review), and `CleanNestSelfTest` pass locally (see [CHANGELOG.md](CHANGELOG.md) and the latest published notarized [0.14.9 verification record](docs/VERIFICATION-0.14.9.md)):

- **Concurrency Phase Lock, HTTP `206` Range Fail-Closed, XPC Idle-Exit Guard, Background `WidgetKit` Sync & `launchd` Boundaries**: Introduces `SystemStatusRefreshPhaseLock` and `!isWorking` cleanup guards so 60-second silent sampling never overwrites active cleanup/maintenance busy state; enforces fail-closed `Content-Range`, strong `ETag`, and origin checks on `206` downloads (clearing `.part` across origins and on mismatch); guards the scanner XPC 50ms idle exit with `XPCIdleExitCoordinator` generation tracking; keeps throttled 5-minute redacted `WidgetKit` snapshot syncing active even when the desktop HUD is off; restricts `launchd` fallback control to current-user regular `.plist` files under a per-component `lstat`-verified `~/Library/LaunchAgents` real parent chain (leaving `SMAppService` and symlinks read-only); and resolves live model paths via `proc_pidpath` so executables with spaces (such as LM Studio) verify reliably on stop.
- **System Maintenance Full Closure (Existing 4 Actions + `ControlCenter`)**: Runs zero-subprocess Darwin `proc_pid_rusage` preflight sampling on entry; forbids `killall` when a target process is absent (using `open -a Finder` or user-domain `launchctl kickstart`); includes `ControlCenter` on macOS 11+ with per-target pre/post PID verification (honestly downgrading partial restarts to `.inconclusive`, disclosing QuickLook 0-helper snapshot-only limits, and surfacing `.uncertain` batch results as warnings instead of false all-clear); adds cancellation token locking, inline progress/cancel, `TechnicalDetailSheet`, a 40-entry pre/post PID audit ledger, and stable English persistence IDs with legacy Chinese history migration.
- **IA Refinement, Dev Doctor Broken-Symlink Trash Ledger & MenuBar Port Jump**: Promotes **Space Advisor** to a primary sub-tab under Storage Governance and consolidates duplicate hardware longevity cards into a Dev Doctor jump card; adds Trash-first cleanup and `CleanupExecutionLedger` recovery for visible `brokenSymlinks` in user-writable directories (`~/.local/bin` and user-writable `/opt/homebrew/bin`, verified via non-following `lstat`, Fail-Closed); clicking a MenuBar port row now jumps directly into Port & Worktree Radar pre-filtered to that port.
- **Core Platform Foundation**: Retains the Obsidian Halo × Dehua Nacre Porcelain dual-material UI, `22pt` squircle HUD, 8-command read-only `cleannest` CLI (including `cleannest advisor`), 15-tool read-only stdio `CleanNestMCP` across 7 clients, and 6-stack container sparse-disk reconciliation.

## Six Core Pillars in Action

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/runtime-ports.png" alt="Zero-subprocess Darwin Port and Git Worktree Radar in Obsidian Dark mode">
      <br><strong>1. Zero-Subprocess Port & Git Worktree Radar</strong><br>
      <sub>Inspects Darwin sockets directly via <code>proc_pidinfo</code> without spawning <code>lsof</code>, mapping ports like <code>3000 / 5173 / 8080 / 11434</code> back to exact processes, working directories, and Git worktree branches while flagging <code>0.0.0.0</code> LAN exposure.</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/local-model-runtime.png" alt="Apple Silicon 5-Bucket Unified Memory Sandbox and Local Model Runtime Center">
      <br><strong>2. 5-Bucket Unified Memory Sandbox & Local Model Center</strong><br>
      <sub>Breaks Apple Silicon unified memory into Wired, Active, Compressed, Model Footprint, and Free headroom against a vertical <code>3B–120B</code> vernier scale; maps oMLX, MLX-LM, Ollama, and LM Studio supervisors and deduplicates hard-linked / APFS-cloned model weights.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/agent-workspace.png" alt="Agent Workspace and Desktop Client Signature Inventory in Titanium Light mode">
      <br><strong>3. Agent Workspace & Orphan MCP Reaper</strong><br>
      <sub>Maintains bounded storage ledgers and cryptographic signature checks across 23 desktop AI apps and helpers; isolates idle MCP / Node / Python subprocesses whose host IDE exited and sends gentle <code>SIGTERM</code> only after re-verifying <code>(PID, start_time)</code>.</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/system-alerts.png" alt="Dev Doctor showing IOKit Battery Health, NVMe S.M.A.R.T., and Rosetta 2 Mach-O audit">
      <br><strong>4. Dev Doctor, Live Telemetry & Flight Recorder</strong><br>
      <sub>Audits Intel-only Rosetta 2 Mach-O binaries, broken user <code>LaunchAgents</code>, and <code>PATH</code> shadowing without shell subprocesses; reads native <code>IOKit</code> battery cycles/wattage and NVMe S.M.A.R.T. wear; freezes redacted <code>&lt; 8 KB</code> snapshots during thermal or memory spikes.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/space-advisor.png" alt="7-Dimension Space Saving Advisor and 4 Hidden Space Traps in Nacre Porcelain Light mode">
      <br><strong>5. 7-Dim Space Advisor · 4 Hidden Traps · Trash Recovery Ledger</strong><br>
      <sub>Uncovers stale <code>code_sign_clone</code> bundles, workspace <code>.turbo/.next</code> caches, uninstalled app leftovers, and <code>.mlx-serve</code> weights with 100% preservation of logins, chats, and source code — moving every item safely to macOS Trash.</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/containers-simulators.png" alt="Container Virtual Disks and Xcode Simulator Deep Governance">
      <br><strong>6. Containers & Simulators · 8-Cmd CLI · 15-Tool MCP 3.0</strong><br>
      <sub>Reconciles physical APFS blocks vs sparse virtual disks across 6 container stacks (Docker Desktop, OrbStack, Podman, Colima, Lima, Apple Container) with 100% read-only volume locks, CoreSimulator & Homebrew governance, 8-command read-only <code>cleannest</code> CLI, and 15-tool 7-client <code>CleanNestMCP</code> registration.</sub>
    </td>
  </tr>
</table>

## From Everyday Friction to Verifiable Evidence

| Real Mac developer problem | CleanNest's deterministic approach |
| --- | --- |
| Fans keep spinning after quitting an IDE because dozens of MCP helpers survived | Rebuilds the full process tree, excludes active TTYs and `launchd` jobs, rechecks `(PID, start_time)`, and sends gentle `SIGTERM` only on confirmation |
| `localhost:3000` or `8080` is occupied and you have 6 Git worktrees open | Queries kernel socket descriptors and `PROC_PIDVNODEPATHINFO` directly to display repository name, worktree branch, and LAN exposure |
| Unsure whether a `32B` or `70B` quantized model will fit or thrash swap | Computes live 5-bucket Apple Silicon unified memory headroom and plots `3B–120B` quantization tiers on a vertical vernier scale |
| Multiple AI coding agents keep growing on disk, but blind cleaners risk breaking sessions | Separates rebuildable caches, shared model blobs, active files, and personal media; agent sessions, credentials, and memory stores stay read-only |
| A stopped local model service immediately restarts in the background | Correlates process, listener port, established TCP clients, and `launchd` `KeepAlive` plists across four ownership tiers |
| Cleanup totals do not match Finder's free disk space | Reconciles physical APFS container capacity, classified files, sparse files, and reclaimable candidates on a 44-tick vernier gauge |
| You want scripts or AI agents to inspect machine health without granting delete access | Ships a strictly read-only 8-command `cleannest --json` CLI and 15-tool stdio `CleanNestMCP` binary with zero file-deletion or process-kill capabilities |

## Download & Quick Start

**Option 1: Official Homebrew Tap (Recommended for developers — links `cleannest` CLI automatically)**

```bash
brew install --cask n9896027/tap/cleannest
```

**Option 2: Direct Apple-Notarized Installer**

1. Open [cleannest.si](https://cleannest.si/) (global edge mirror via `dl.cleannest.si`) or the [latest official GitHub Release](https://github.com/n9896027/CleanNest/releases/latest) and download **`CleanNest-0.15.0-75.pkg`**.
2. Verify its checksum against `SHA256SUMS`, open the PKG, and confirm installation to `/Applications/CleanNest.app` (`CleanNest-0.15.0-75.zip` is also provided).
3. Installation, daily use, and in-app update verification rely solely on built-in macOS `pkgutil` and `spctl` — **no Xcode, Command Line Tools, Homebrew, or Terminal required**.

Bundled read-only CLI:

```bash
cleannest status
cleannest ports --worktrees-only
cleannest containers --json
cleannest orphans --json
cleannest doctor
```

System requirements & building from source:

- **Runtime**: macOS 14 Sonoma or later (Universal 2 native on Apple Silicon & Intel; `macOS 26+` enables native Apple Liquid Glass)
- **Source build**: Xcode 16+ (required for SwiftUI Macros)
- **Optional local AI**: Apple Silicon Mac with an explicit `127.0.0.1` loopback server (oMLX or `mlx_lm.server`; all deterministic scans, controls, and diagnostics work offline without AI)

```bash
git clone https://github.com/n9896027/CleanNest.git
cd CleanNest
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./build.sh
open build/CleanNest.app
```

## Safety, Privacy & Optional Loopback AI Boundaries

- **Zero Cloud Telemetry, Zero Accounts**: No sign-ups, analytics SDKs, or background telemetry uploads. The only default outbound request is a 24-hour GitHub Releases check (toggleable in **Settings → About**).
- **Hard-Coded Protected Roots & Trash-First Execution**: `/System`, `/Library`, the user home root, `/Volumes`, and symbolic links can never become cleanup targets. Files move to the macOS Trash — CleanNest never runs irreversible `rm -rf` cleanup.
- **Dual Identity Verification (Anti-PID Reuse & Signature Anchoring)**: Process termination rechecks exact `(PID, proc_bsdinfo.pbi_start_tvsec)` right before signaling; desktop client uninstalls verify exact Bundle ID, Signing ID, allowlisted Team ID, `anchor apple generic`, device ID, and inode.
- **Sandboxed XPC Scanner**: Filesystem traversal runs inside an embedded, independently signed `CleanNestScanner.xpc` with zero network, deletion, or process-control privileges; crashes or cancellations never overwrite the last complete snapshot.
- **Zero-Authority Loopback AI**: Optional AI explanations accept only `http://127.0.0.1:<port>/v1` with bounded, tokenized metadata — never file contents — and can never select items, expand scan scope, kill processes, or delete files.

See [SECURITY.md](SECURITY.md) and [PRIVACY.md](PRIVACY.md) for full disclosure scope and private vulnerability reporting.

## Documentation

Detailed engineering and verification documents (primarily written in Simplified Chinese):

| Document | Scope |
| --- | --- |
| [0.14.9 Verification Record](docs/VERIFICATION-0.14.9.md) | `dl.cleannest.si` mirror updates, HTTP 206 resume, `launchd` supervisor tracking, and 581-test evidence |
| [0.14.8 Verification Record](docs/VERIFICATION-0.14.8.md) | Unified memory deduplication, Activity Monitor parity, `mlx-serve` JSON tolerance, and 575-test evidence |
| [0.14.7 Verification Record](docs/VERIFICATION-0.14.7.md) | `-88.9%` idle footprint (`47 MB`), signed `WidgetKit`, 8-cmd CLI / 15-tool MCP, and 572-test evidence |
| [0.14.6 Verification Record](docs/VERIFICATION-0.14.6.md) | Obsidian Halo × Nacre Porcelain UI, 7-dim Space Advisor & 4 hidden traps, squircle frosted HUD, and 525-test evidence |
| [0.14.2 Verification Record](docs/VERIFICATION-0.14.2.md) | Zero-subprocess idle gate, notch-safe MenuBar & `GUARD` badge, 6-stack container/Homebrew prune, 7-client MCP, and 512-test evidence |
| [0.14.0 Verification Record](docs/VERIFICATION-0.14.0.md) | Container virtual disk reconciliation, Simulator governance, CLI/MCP assistant, and 504-test evidence |
| [0.13.2 Verification Record](docs/VERIFICATION-0.13.2.md) | Titanium/Obsidian dual-mode UI, Liquid Glass, 44-tick vernier gauge, magnetic desktop HUD, and 495-test evidence |
| [0.13.0 Verification Record](docs/VERIFICATION-0.13.0.md) | Five workspaces, orphan process tree, Darwin port radar, 5-bucket memory sandbox, IOKit Dev Doctor, CLI, and MCP 3.0 |
| [Architecture](docs/ARCHITECTURE.md) | Module boundaries, XPC isolation, data flow, and fail-closed mutation gates |
| [Read-Only MCP 3.0](docs/MCP.md) | Local stdio setup, read-only diagnostic tools (15 in binary), and protocol compatibility |
| [Agent Workspace](docs/AGENT_WORKSPACE.md) | Bounded multi-Agent ledgers, runtime topology evidence, backup-first rules, and read-only scopes |
| [Desktop Agent Inventory](docs/AGENT_DESKTOP_INVENTORY.md) | 23 classified local apps, cryptographic signature anchors, protected paths, and acceptance limits |
| [Permissions](docs/PERMISSIONS.md) | Full Disk Access, folder grants, and how Developer ID code identity governs macOS TCC |
| [Local AI](docs/LOCAL_AI.md) | MLX / oMLX loopback integration, transmitted metadata schema, and zero-authority guarantees |
| [Metric History](docs/METRICS.md) | 60-second sampling, SQLite WAL retention, and incident flight-recorder bounds |
| [Threat Model](docs/THREAT_MODEL.md) | Protected assets, attack surfaces, fail-closed controls, and explicit non-goals |
| [Troubleshooting](docs/TROUBLESHOOTING.md) | Permission recovery, Xcode toolchain selection, model discovery, and sensor notes |
| [Localization Status](docs/LOCALIZATION-STATUS.md) | Trilingual (`en`, `zh-Hans`, `zh-Hant`) String Catalog and strict source audit (`4,441` keys in 0.15.0) |
| [Changelog](CHANGELOG.md) | Complete version-by-version release history |
| [Contributing](CONTRIBUTING.md) | Development workflow, CI gates, pull requests, and security rules |

## Development & Honest Verification Boundaries

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest
swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source
CLEANNEST_DEMO=1 DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNest
```

The current version is **0.15.0 (Build 75)**; source code in this repository is licensed under the [GPL-3.0 License](LICENSE) (see [CLA.md](CLA.md) for contributor licensing terms and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for optional local models and third-party components). English, Simplified Chinese, and Traditional Chinese String Catalogs (**4,441 keys**, `0` missing / `0` review), `CleanNestSelfTest`, and **598** local automated XCTests pass; Japanese, Spanish, and Korean READMEs describe project scope accurately without claiming full in-app UI localization in those languages. Static checks, automated unit tests, and local builds do not substitute for notarized real-machine verification (including live `ControlCenter` reload recovery, signed `WidgetKit` background refresh, and 48-hour soak), physical Intel hardware testing, clean macOS 14 installation, or live third-party client uninstallation — each boundary is documented explicitly in [CHANGELOG.md](CHANGELOG.md) and the release verification records.
