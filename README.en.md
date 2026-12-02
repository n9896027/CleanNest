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
[![MIT License](https://img.shields.io/badge/License-MIT-38BDF8.svg)](LICENSE)

[Website cleannest.si](https://cleannest.si/) · [Latest Release](https://github.com/n9896027/CleanNest/releases/latest) · [0.14.0 Verification](docs/VERIFICATION-0.14.0.md) · [Documentation](#documentation) · [Security](SECURITY.md)

</div>

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="CleanNest 0.13.2 Cockpit in Titanium Optical Light mode">
      <p align="center"><sub><strong>Titanium Optical · Electric Cobalt (Default Light)</strong> · 44-tick APFS vernier gauge & hardware telemetry bar</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="CleanNest 0.13.2 Cockpit in Space Black Obsidian Prism Dark mode">
      <p align="center"><sub><strong>Space Black Obsidian · Glacial Cyan (Dark)</strong> · Native Liquid Glass & crisp tabular hierarchy</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>Synthetic demo mode (<code>CLEANNEST_DEMO=1</code>) · Real native macOS UI · Zero user files, private processes, or personal model data</sub></p>

CleanNest is not a legacy disk cleaner wrapped in AI marketing copy. It is engineered for Macs running Claude Code, Codex, Cursor, parallel Git worktrees, local LLM servers (oMLX, MLX-LM, Ollama, LM Studio), and heavy developer toolchains — showing what is growing, which orphan MCP helper is leaking memory, which Git worktree owns a port, how large a quantized model fits into unified memory, whether battery/NVMe health is degrading, and what can be moved safely to the macOS Trash with per-item recovery.

| Cockpit & Desktop HUD | AI Runtime Control | Unified Memory & Local LLMs | Containers, Simulators & Storage | Dev Doctor & Read-Only Automation |
| --- | --- | --- | --- | --- |
| 44-tick APFS vernier gauge, live telemetry, free-drag magnetic HUD | Orphan MCP process reaper, zero-subprocess port & worktree radar | 5-bucket unified memory sandbox, `3B–120B` vernier scale, weight dedup | Docker/OrbStack sparse disk audit, Xcode Simulators, SHA-256 Trash ledger | IOKit battery/NVMe S.M.A.R.T., Homebrew Cask, 7-cmd CLI & 14-tool MCP |

> [!IMPORTANT]
> Official Universal 2 (`arm64 + x86_64`) installers are signed with Developer ID Application / Installer, notarized by Apple, and stapled. Install via Homebrew (`brew install --cask n9896027/tap/cleannest`) or download from [GitHub Releases](https://github.com/n9896027/CleanNest/releases/latest) and [cleannest.si](https://cleannest.si/). CI ad-hoc artifacts are strictly for automated verification.

## What's New in 0.14.0 (Build 63)

**Version 0.14.0 (Build 63)** adds **Container Virtual Disk & Xcode Simulator Deep Governance**, an in-app **CLI Symlink & Controlled Read-Only MCP Assistant**, and an **Official Homebrew Cask Tap** on top of the 0.13.2 Titanium/Obsidian optical design and 0.13.0 AI Runtime Control Plane. All **504 automated tests**, the strict **3,743-key** trilingual source audit, and `CleanNestSelfTest` pass (see [0.14.0 verification](docs/VERIFICATION-0.14.0.md) and [0.13.2 verification](docs/VERIFICATION-0.13.2.md)):

- **Container Virtual Disk APFS Reconciliation & Scoped Prune**: Reconciles physical APFS allocated blocks against apparent sparse logical sizes across **Docker Desktop, OrbStack, Colima, and Lima** even offline; inspects live Docker storage breakdown with **100% hard read-only locks on Local Volumes** and running containers, offering confirmation-gated BuildKit cache and `<none>` dangling layer pruning.
- **Xcode CoreSimulator Deep Governance**: Audits simulator devices (`Booted` lockouts, `Available` read-only sandboxes, and `Unavailable` legacy devices), system Cryptex runtimes, and `CoreSimulator/Caches`, moving unlocked shared `dyld` caches to macOS Trash while failing closed if any simulator is running.
- **Official Homebrew Tap & Controlled CLI/MCP Assistant**: Install with `brew install --cask n9896027/tap/cleannest` to wire `cleannest` onto `PATH` automatically, or use **Settings → Advanced** for no-`sudo` `~/.local/bin/cleannest` symlinking and diff-previewed, `0600`-backed-up registration across **Claude Desktop, Cursor, Claude Code, and Codex**.
- **7-Command Read-Only CLI & 14-Tool Read-Only MCP 3.0**: Adds `cleannest containers [--json]` and `cleannest.container_simulator_audit`, plus automatic dual-profile Developer ID `WidgetKit` discovery (`scripts/discover-widget-profiles.sh`).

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
      <img src="docs/images/readme/cleanup-review.png" alt="Evidence-Led Safe Cleanup with Titanium Review Bar">
      <br><strong>5. Evidence-Led Cleanup & Per-Item Trash Ledger</strong><br>
      <sub>Runs inside an independently signed XPC scanner with binary-indexed active-file preflight checks and full SHA-256 duplicate verification. Personal files are never preselected; every action moves items to macOS Trash with a persistent recovery ledger.</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/containers-simulators.png" alt="Container Virtual Disks and Xcode Simulator Deep Governance">
      <br><strong>6. Containers & Simulators · 7-Cmd CLI · 14-Tool MCP 3.0</strong><br>
      <sub>Reconciles physical APFS blocks vs sparse virtual disks across Docker Desktop & OrbStack with 100% read-only volume locks and Trash-first CoreSimulator cache governance; includes the read-only <code>cleannest</code> CLI and 14-tool stdio <code>CleanNestMCP</code> with diff-previewed client registration.</sub>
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
| You want scripts or AI agents to inspect machine health without granting delete access | Ships a strictly read-only 7-command `cleannest --json` CLI and 14-tool stdio `CleanNestMCP` binary with zero file-deletion or process-kill capabilities |

## Download & Quick Start

**Option 1: Official Homebrew Tap (Recommended for developers — links `cleannest` CLI automatically)**

```bash
brew install --cask n9896027/tap/cleannest
```

**Option 2: Direct Apple-Notarized Installer**

1. Open the [latest official GitHub Release](https://github.com/n9896027/CleanNest/releases/latest) or [cleannest.si](https://cleannest.si/) and download **`CleanNest-0.14.0-63.pkg`**.
2. Verify its checksum against `SHA256SUMS`, open the PKG, and confirm installation to `/Applications/CleanNest.app` (`CleanNest-0.14.0-63.zip` is also provided).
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
| [0.14.0 Verification Record](docs/VERIFICATION-0.14.0.md) | Container virtual disk reconciliation, Simulator governance, CLI/MCP assistant, and 504-test evidence |
| [0.13.2 Verification Record](docs/VERIFICATION-0.13.2.md) | Titanium/Obsidian dual-mode UI, Liquid Glass, 44-tick vernier gauge, magnetic desktop HUD, and 495-test evidence |
| [0.13.0 Verification Record](docs/VERIFICATION-0.13.0.md) | Five workspaces, orphan process tree, Darwin port radar, 5-bucket memory sandbox, IOKit Dev Doctor, CLI, and MCP 3.0 |
| [Architecture](docs/ARCHITECTURE.md) | Module boundaries, XPC isolation, data flow, and fail-closed mutation gates |
| [Read-Only MCP 3.0](docs/MCP.md) | Local stdio setup, all 14 read-only diagnostic tools, and protocol compatibility |
| [Agent Workspace](docs/AGENT_WORKSPACE.md) | Bounded multi-Agent ledgers, runtime topology evidence, backup-first rules, and read-only scopes |
| [Desktop Agent Inventory](docs/AGENT_DESKTOP_INVENTORY.md) | 23 classified local apps, cryptographic signature anchors, protected paths, and acceptance limits |
| [Permissions](docs/PERMISSIONS.md) | Full Disk Access, folder grants, and how Developer ID code identity governs macOS TCC |
| [Local AI](docs/LOCAL_AI.md) | MLX / oMLX loopback integration, transmitted metadata schema, and zero-authority guarantees |
| [Metric History](docs/METRICS.md) | 60-second sampling, SQLite WAL retention, and incident flight-recorder bounds |
| [Threat Model](docs/THREAT_MODEL.md) | Protected assets, attack surfaces, fail-closed controls, and explicit non-goals |
| [Troubleshooting](docs/TROUBLESHOOTING.md) | Permission recovery, Xcode toolchain selection, model discovery, and sensor notes |
| [Localization Status](docs/LOCALIZATION-STATUS.md) | Trilingual (`en`, `zh-Hans`, `zh-Hant`) 3,621-key String Catalog and strict source audit |
| [Changelog](CHANGELOG.md) | Complete version-by-version release history |
| [Contributing](CONTRIBUTING.md) | Development workflow, CI gates, pull requests, and security rules |

## Development & Honest Verification Boundaries

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest
swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source
CLEANNEST_DEMO=1 DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNest
```

The current official release is **0.13.2 (Build 62)** under the [MIT License](LICENSE) (see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for optional local models and third-party components). English, Simplified Chinese, and Traditional Chinese String Catalogs and strict direct-UI source audits pass; Japanese, Spanish, and Korean READMEs describe project scope accurately without claiming full in-app UI localization in those languages. Automated test suites and Apple Silicon notarized builds do not substitute for physical Intel hardware testing, clean macOS 14 installation, or live third-party client uninstallation — each boundary is documented explicitly in the verification records.
