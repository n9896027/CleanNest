<div align="center">

<img src="docs/images/readme/app-icon.png" width="88" height="88" alt="CleanNest Icon">

# CleanNest

**On-device macOS runtime diagnostics and recoverable storage governance for AI developer workflows.**
<br><sub>The runtime & storage hygiene layer underneath your ADE (Agentic Development Environment).</sub>

[简体中文](README.md) · **English** · [繁體中文](README.zh-TW.md) · [日本語](README.ja.md) · [Español](README.es.md) · [한국어](README.ko.md)

[![CI](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml)
[![CodeQL](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-0F172A?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6.0%2B-2563EB?logo=swift&logoColor=white)
[![GPLv3 License](https://img.shields.io/badge/License-GPLv3-38BDF8.svg)](LICENSE)

[Website cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.20.0)](https://github.com/n9896027/CleanNest/releases/tag/v0.20.0) · [Changelog](CHANGELOG.md) · [0.20.0 Verification](docs/VERIFICATION-0.20.0.md) · [Documentation](#documentation) · [Security](SECURITY.md)

</div>

Long **Claude Code, Codex, and Cursor** sessions leave orphan MCP helper processes quietly eating RAM after the host window closes. Local dev servers pile up on listening ports with no clear mapping to the **Git worktree** that started them. On **Apple Silicon**, it is hard to tell how large a quantized local model still fits into unified memory alongside active dev tools. CleanNest puts those runtime signals and disk footprints into one local chain of evidence: **inspect the evidence first, decide yourself, and move files to the macOS Trash by default so every cleanup stays recoverable.** Neither AI tools nor the CLI can delete files.

### Quick Install

```bash
brew install --cask n9896027/tap/cleannest
```

- **Apple-Notarized Installer**: Download the Universal 2 signed and notarized `CleanNest-0.20.0-86.pkg` directly from [GitHub Releases (`v0.20.0`)](https://github.com/n9896027/CleanNest/releases) or [cleannest.si](https://cleannest.si/) (edge mirror via `dl.cleannest.si`). No Xcode or Terminal required.
- **Built-in 17-Tool Read-Only `CleanNestMCP`**: Ships with a strictly read-only stdio MCP server and a 9-command read-only `cleannest` CLI so AI coding agents can audit disk usage, orphan MCP processes, port-to-worktree mappings, unified memory headroom, and ADE prompt-context tax / local CI waste without any delete or kill privileges.

### Companion: Doctor for Orca

If you run multiple AI agents in [Orca](https://orca.dev), you can pair CleanNest with [Doctor for Orca](https://orca.dev/plugins/n9896027/orca-doctor) ([Star / GitHub](https://github.com/n9896027/orca-doctor), MIT). With CleanNest installed, Doctor displays a 30-minute thermal curve, a five-bucket unified-memory view, fan RPM, and orphan MCP counts in the Orca sidebar. Without CleanNest, Doctor falls back to POSIX / macOS baseline metrics.

In any Orca chat, send: `Install and enable the Orca plugin n9896027/orca-doctor`. You can also open the [Deep Link](orca://plugins/n9896027.doctor?catalog=community) or use the CLI:

```bash
orca plugin install n9896027/orca-doctor
```

Doctor's routine seven-dimension audit uses local Python without LLM calls. SQLite inspections are strictly read-only, with no writes to Orca private databases; client settings are presented only as exact Orca Settings menu paths and a copyable checklist. CleanNest remains focused on macOS runtime diagnostics and recoverable storage governance. Each tool works independently; the integration adds the telemetry described above.

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="CleanNest Light Cockpit showing per-item cleanup evidence chains and Trash-first recovery">
      <p align="center"><sub><strong>Per-Item Evidence & Recoverable Cleanup (Light)</strong> · Review exact disk candidates before acting; all file cleanup moves to the macOS Trash with a recovery ledger</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="CleanNest Dark Cockpit showing orphan MCP process alerts, listening ports, and Apple Silicon unified memory headroom">
      <p align="center"><sub><strong>Orphan MCP, Port & Unified Memory Diagnostics (Dark)</strong> · Spot lingering MCP helpers, LAN-exposed ports, and <code>3B–120B</code> Apple Silicon model memory headroom in one view</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>Synthetic demo mode (<code>CLEANNEST_DEMO=1</code>) · Real native macOS UI · Zero user files, private processes, or personal model data</sub></p>

| Storage & Trash Recovery | AI Runtime & Unified Memory | Containers & Simulators | Dev Doctor & Hardware | Read-Only Automation |
| --- | --- | --- | --- | --- |
| 7-dimension Space Advisor, 4 hidden space traps, SHA-256 Trash ledger with per-item restore | Orphan MCP reaper, zero-subprocess port & Git worktree radar, 5-bucket `3B–120B` memory sandbox | 6-stack APFS physical vs sparse disk audit with read-only volume locks, Simulator & Homebrew prune | IOKit battery & NVMe S.M.A.R.T. wear, `< 8 KB` flight recorder, 4 System Maintenance actions + `ControlCenter` | 9-command read-only `cleannest` CLI & 17-tool read-only stdio `CleanNestMCP` (7 clients) |

## What's New in v0.20.0 (Build 86)

**`v0.20.0` (Build 86)** introduces the **Obsidian Night Aurora & Warm Porcelain multi-layer optical glass interface**, the **native Metal `MTKView` Compute Aurora core** gated by **`LiveSurfaceGate` (`0.00 FPS` background freeze)**, five unified optical interaction primitives, spring floating pill navigation, dynamic `ActivityIsland`, liquid `HoldToConfirmButton`, depth-stacked `ToastStack`, rebuilt Pro diagnostic spotlight stage and APFS optical radial space lens, and redesigned dual menu bar popovers, desktop three lightweight cards, and adaptive zero-ellipsis non-activating draggable telemetry capsule—while preserving all `v0.19.1` `.pkg` installer/updater safeguards with `0 diff`. Locally, **1,139 automated XCTests** (`0` failures, `2` conditionally skipped, `0` added `defaults domains`), `CleanNestSelfTest`, the dual-path **7,005-key** strict trilingual source audit (`0` missing, `0` review, `0` English CJK leaks), the static accessibility audit (`0` findings), and `Tools/check-ui.py --strict` (`216` renders, `3,246` key frames, min title contrast `16.21`, `0` HSV-positive renders, `0` errors) all pass (see [CHANGELOG.md](CHANGELOG.md) and the [0.20.0 verification record](docs/VERIFICATION-0.20.0.md)):

- **Obsidian Night Aurora & Warm Porcelain Optical Glass System**: Unified `L0`/`L1`/`L2` glass tokens, physical top-chrome clearance with zero-overlap pinned sub-tabs, 5-type optical controls (`CNOpticalControls`), `FloatingPillNav`, `ActivityIsland`, liquid `HoldToConfirmButton`, and `ToastStack`.
- **Native Metal Compute Core & `LiveSurfaceGate`**: Pre-compiled `CNShaders.metallib` targeting macOS 14.0+ (`PlatformMajor: 14`) sealed under Universal 2 code signing and verified inside expanded `.pkg` payloads renders `HealthCore` on GPU at ~20 FPS while active and freezes cleanly to `0.00 FPS` (preserving a non-blank last frame) after a 2-second resign grace period or immediately on occlusion, minimization, menu-bar-only mode, Low Power Mode, thermal pressure, or Reduce Motion.
- **Pro Spotlight Stage, APFS Radial Lens & Zero-Bleed Resident HUDs**: Rebuilt Pro diagnostic spotlight stage and APFS optical radial space lens; pure SwiftUI continuous-squircle optical glass for dual menu bar popovers and three desktop cards eliminates rectangular `NSPanel` backdrop bleed; floating capsule gains adaptive zero-ellipsis sizing and multi-display clamped non-activating drag.
- **Independent 60s Six-Mode Benchmarks (Universal 2 Build 86)**: `--menubar-only` **0.1336% CPU / 20.13 MiB steady (21.63 MiB max) / 0.00 FPS**; desktop three cards (`3` on-screen panels verified) **0.058% CPU / 27.45 MiB steady (46.74 MiB max)**; telemetry capsule visible (`1` on-screen panel verified) **0.067% CPU / 19.03 MiB steady (38.25 MiB max)** (hidden **0.071% CPU / 19.28 MiB / 0.00 FPS**); native `MTKView` foreground live **2.274% CPU / 20.68 FPS / 227.16 MiB**; resigned frozen post-2s grace **0.074% CPU / 0.00 FPS / 64.42 MiB** (non-blank last frame preserved).

## Core Capabilities in Action

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/runtime-ports.png" alt="Zero-subprocess Darwin Port and Git Worktree Radar">
      <br><strong>1. Zero-Subprocess Port & Git Worktree Radar</strong><br>
      <sub>Reads Darwin sockets directly via <code>proc_pidinfo</code> without spawning <code>lsof</code>, mapping ports such as <code>3000 / 5173 / 8080 / 11434</code> to exact processes, working directories, and Git worktree branches while flagging <code>0.0.0.0</code> LAN exposure.</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/local-model-runtime.png" alt="Apple Silicon 5-Bucket Unified Memory Sandbox and Local Model Runtime Center">
      <br><strong>2. 5-Bucket Unified Memory Sandbox & Local Model Center</strong><br>
      <sub>Splits Apple Silicon unified memory into Wired, Active, Compressed, Model Footprint, and Free headroom on a vertical <code>3B–120B</code> vernier scale; maps oMLX, MLX-LM, Ollama, and LM Studio supervisors and deduplicates hard-linked or APFS-cloned model weights.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/agent-workspace.png" alt="Agent Workspace ledger and Desktop Client Signature Inventory">
      <br><strong>3. Agent Workspace & Orphan MCP Reaper</strong><br>
      <sub>Tracks bounded storage ledgers and cryptographic signatures across 23 desktop AI apps and helpers; isolates idle MCP, Node, and Python subprocesses whose host IDE exited and sends gentle <code>SIGTERM</code> only after re-verifying <code>(PID, start_time)</code>.</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/system-alerts.png" alt="Dev Doctor showing IOKit Battery Health, NVMe S.M.A.R.T., and Rosetta 2 Mach-O audit">
      <br><strong>4. Dev Doctor, Live Telemetry & Flight Recorder</strong><br>
      <sub>Audits Intel-only Rosetta 2 Mach-O binaries, broken user <code>LaunchAgents</code>, and <code>PATH</code> shadowing without shell subprocesses; reads native <code>IOKit</code> battery cycles/wattage and NVMe S.M.A.R.T. wear; freezes redacted <code>&lt; 8 KB</code> snapshots during thermal or memory spikes.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/space-advisor.png" alt="7-Dimension Space Saving Advisor and 4 Hidden Space Traps">
      <br><strong>5. 7-Dim Space Advisor · 4 Hidden Traps · Trash Recovery Ledger</strong><br>
      <sub>Finds stale <code>code_sign_clone</code> bundles, workspace <code>.turbo/.next</code> caches, uninstalled app leftovers, and <code>.mlx-serve</code> weights while preserving logins, chats, and source code; every removal goes to the macOS Trash with a recovery ledger.</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/containers-simulators.png" alt="Container Virtual Disks and Xcode Simulator Governance">
      <br><strong>6. Containers & Simulators · 9-Cmd CLI · 17-Tool MCP</strong><br>
      <sub>Reconciles physical APFS blocks against sparse virtual disks across 6 container stacks (Docker Desktop, OrbStack, Podman, Colima, Lima, Apple Container) with read-only volume locks, CoreSimulator and Homebrew governance, 9-command read-only <code>cleannest</code> CLI, and 17-tool 7-client <code>CleanNestMCP</code> registration.</sub>
    </td>
  </tr>
</table>

## From Everyday Friction to Verifiable Evidence

| Real Mac developer problem | CleanNest's deterministic approach |
| --- | --- |
| Fans keep spinning after quitting an IDE because dozens of MCP helpers survived | Rebuilds the full process tree, excludes active TTYs and `launchd` jobs, rechecks `(PID, start_time)`, and sends gentle `SIGTERM` only after confirmation |
| `localhost:3000` or `8080` is occupied and you have 6 Git worktrees open | Queries kernel socket descriptors and `PROC_PIDVNODEPATHINFO` directly to show repository name, worktree branch, and LAN exposure |
| Unsure whether a `32B` or `70B` quantized model will fit or thrash swap | Computes live 5-bucket Apple Silicon unified memory headroom and plots `3B–120B` quantization tiers on a vertical vernier scale |
| Multiple AI coding agents keep growing on disk, and blind cleaners risk breaking sessions | Separates rebuildable caches, shared model blobs, active files, and personal data; agent sessions, credentials, and memory stores stay read-only |
| A stopped local model service restarts immediately in the background | Correlates process, listener port, established TCP clients, and `launchd` `KeepAlive` plists across four ownership tiers |
| Cleanup totals do not match Finder's free disk space | Reconciles physical APFS container capacity, classified files, sparse files, and reclaimable candidates on a 44-tick vernier gauge |
| Scripts or AI agents need to inspect machine health without delete access | Ships a strictly read-only 9-command `cleannest status --json` CLI and 17-tool stdio `CleanNestMCP` binary with zero file-deletion or process-kill tools |

## Visual Design & Dual-Material Interface

CleanNest includes two native macOS material themes built for clear visual hierarchy during long engineering sessions:

- **Dehua Nacre Porcelain (Default Light)**: Uses a low-glare warm white porcelain surface, subtle Akoya nacre rim accents, and concave bisque grooves to separate high-priority alerts and pending cleanup candidates from background telemetry.
- **Obsidian Halo (Dark)**: Pairs a matte dark canvas with a single focused thin-film interference rim, a 3D pearl spectrum indicator, and a 44-tick APFS vernier scale for scanning memory pressure and alerts in low light.
- **Compact Resident Surfaces**: Includes a `22pt` squircle frosted desktop HUD, dual-signed `WidgetKit` widgets, a notch-safe `GUARD` menu bar monitor, and native Apple Liquid Glass on `macOS 26+`.

## Download & Quick Start

> [!IMPORTANT]
> Official Universal 2 (`arm64 + x86_64`) installers are signed with Developer ID Application / Installer, notarized by Apple, and stapled. Install via Homebrew (`brew install --cask n9896027/tap/cleannest`) or download from [GitHub Releases (`v0.20.0`)](https://github.com/n9896027/CleanNest/releases) and [cleannest.si](https://cleannest.si/). CI ad-hoc artifacts are strictly for automated verification.

**Option 1: Official Homebrew Tap (Recommended for developers; links the 9-command `cleannest` CLI automatically)**

```bash
brew install --cask n9896027/tap/cleannest
```

**Option 2: Direct Apple-Notarized Installer**

1. Open [GitHub Releases (`v0.20.0`)](https://github.com/n9896027/CleanNest/releases/tag/v0.20.0) or [cleannest.si](https://cleannest.si/) (global edge mirror via `dl.cleannest.si`) and download **`CleanNest-0.20.0-86.pkg`** (`CleanNest-0.20.0-86.zip` is also provided).
2. Verify its checksum against `SHA256SUMS`, open the PKG, and confirm installation to `/Applications/CleanNest.app`.
3. Installation, daily use, and in-app update verification rely solely on built-in macOS `pkgutil` and `spctl`. **No Xcode, Command Line Tools, Homebrew, or Terminal is required.**

**Read-Only CLI & 17-Tool MCP**

Run the 9-command read-only `cleannest` CLI after Homebrew installation (or create `~/.local/bin/cleannest` from **Settings → CLI & MCP**). The same panel previews and registers the 17-tool read-only stdio `CleanNestMCP` for Claude Desktop, Cursor, Claude Code, Codex, Windsurf, Gemini CLI, and Zed (see [docs/MCP.md](docs/MCP.md)):

```bash
cleannest status
cleannest ports --worktrees-only
cleannest orphans --json
cleannest advisor --json
cleannest containers --json
cleannest doctor
cleannest ade --json
```

**System Requirements & Building from Source**

- **Runtime**: macOS 14 Sonoma or later (Universal 2 native on Apple Silicon and Intel; `macOS 26+` enables native Apple Liquid Glass)
- **Source build**: Xcode 16+ (required for SwiftUI Macros)
- **Optional local AI**: Apple Silicon Mac with an explicit `127.0.0.1` loopback server (oMLX or `mlx_lm.server`; all deterministic scans, controls, and diagnostics work offline without AI)

```bash
git clone https://github.com/n9896027/CleanNest.git
cd CleanNest
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./build.sh
open build/CleanNest.app
```

## Safety, Privacy & Optional Loopback AI Boundaries

- **Zero Cloud Telemetry, Zero Accounts**: No sign-ups, analytics SDKs, or background telemetry uploads. The only default outbound request is a 24-hour release check (toggleable in **Settings → General & Updates**).
- **Hard-Coded Protected Roots & Trash-First Execution**: `/System`, `/Library`, the user home root, `/Volumes`, and symbolic links can never become cleanup targets. Files move to the macOS Trash; CleanNest never runs irreversible `rm -rf` cleanup.
- **Dual Identity Verification (Anti-PID Reuse & Signature Anchoring)**: Process termination rechecks exact `(PID, proc_bsdinfo.pbi_start_tvsec)` right before signaling; desktop client uninstalls verify exact Bundle ID, Signing ID, allowlisted Team ID, `anchor apple generic`, device ID, and inode.
- **Sandboxed XPC Scanner**: Filesystem traversal runs inside an embedded, independently signed `CleanNestScanner.xpc` with zero network, deletion, or process-control privileges; crashes or cancellations never overwrite the last complete snapshot.
- **Zero-Authority Loopback AI**: Optional AI explanations accept only `http://127.0.0.1:<port>/v1` with bounded, redacted metadata (never file contents) and can never select items, expand scan scope, kill processes, or delete files.

See [SECURITY.md](SECURITY.md) and [PRIVACY.md](PRIVACY.md) for full disclosure scope and private vulnerability reporting.

## Documentation

Detailed engineering and verification documents (primarily written in Simplified Chinese):

| Document | Scope |
| --- | --- |
| [0.20.0 Verification Record](docs/VERIFICATION-0.20.0.md) | Obsidian Night Aurora & Warm Porcelain multi-layer optical glass UI, native Metal `MTKView` compute core & `LiveSurfaceGate` 0 FPS freeze, 5-type optical controls, APFS radial space lens, zero-bleed resident HUDs & adaptive non-activating capsule drag; 1,139 tests (`0` domain leaks), 7,005 trilingual keys, 216 renders / 3,246 key frames, macOS 14.0+ `CNShaders.metallib` seal; 60s `--menubar-only` 20.13 MiB / 0.1336% CPU, desktop 3 cards (`3` panels) 27.45 MiB / 0.058% CPU, capsule (`1` panel) 19.03 MiB / 0.067% CPU, `MTKView` live 2.274% CPU / 20.68 FPS, resigned frozen 0.074% CPU / 0.00 FPS |
| [0.19.2 Verification Record](docs/VERIFICATION-0.19.2.md) | Restored `v0.18.1` flat porcelain/obsidian UI & dark-mode button contrast while retaining `v0.19.0` smart slimming/security hardening and `v0.19.1` `.pkg` relaunch/standalone updater; 1,120 tests (`0` domain leaks), 6,955 trilingual keys, 216 renders / 2,346 key frames; isolated 60s `--menubar-only` steady footprint 30.75 MiB (33.86 MiB lifetime max), desktop three-card 30.95 MiB (33.39 MiB max), floating capsule 30.72 MiB (32.72 MiB max) |
| [0.19.0 Verification Record](docs/VERIFICATION-0.19.0.md) | Read-only storage accounting, model protection review, worktree build-cache evidence, security transaction hardening, 1,155 tests, 6,955 trilingual keys |
| [0.18.1 Verification Record](docs/VERIFICATION-0.18.1.md) | Floating capsule HUD low-CPU hotfix (18s live avg `1.56%` CPU, `99.96%` idle main thread), non-relocatable `/Applications` `.pkg` with secure `preinstall`/`postinstall` relaunch closure, 15-category write-op guard, build-number update checks & menu bar update banner, 935 tests, 5,460 trilingual keys; `--menubar-only` steady footprint 33.9 MiB (34,737 KB), under 50 MiB |
| [0.18.0 Verification Record](docs/VERIFICATION-0.18.0.md) | 6-workspace / 13-destination navigation, 6-section Settings, elevated Pro Workbench with integrated thermal control & 4 deterministic engines (Model Load Budget, Multi-Assistant Concurrency Audit, Sustained Load Comparison, Same-Volume Model Space Plan), 917 tests, 5,454 trilingual keys; `--menubar-only` steady footprint 33.5 MiB (34,273 KB), under 50 MiB |
| [0.17.0 Verification Record](docs/VERIFICATION-0.17.0.md) | Primary `Pro Cockpit` (`⌘6`), LLM Turbo & unconditional restore, Apple Silicon DRAM bandwidth & Wired VRAM guardrail, floating capsule HUD, APFS radial lens & lossless `clonefile(2)` dedup, unattended autopilot, 16:9 redacted AI Rig Card & Team Policy Packs, 866 tests, 5,041 trilingual keys; `--menubar-only` steady footprint 30.7 MiB (31,425 KB), under 50 MiB |
| [0.15.3 Verification Record](docs/VERIFICATION-0.15.3.md) | Read-only thermal power, cluster frequency, and four-temperature / fan history; zero `CleanNestMutation` linkage; 748 tests. Menu-bar-only physical footprint ended at 31.0 MB (31,729 KB), under 50 MB |
| [0.15.2 Verification Record](docs/VERIFICATION-0.15.2.md) | Pre-AppKit GUI CLI `exit(64)` fail-fast guard, active local AI runtime model exclusion across GUI/CLI/MCP, zero `CleanNestMutation` linkage in CLI/MCP, and 719-test evidence |
| [0.15.1 Verification Record](docs/VERIFICATION-0.15.1.md) | Hardcoded privacy denylist & byte-level plist reader, 4-category LaunchAgent deep audit, read-only ADE efficiency & context inspection, build-artifact hot/dormant tiering, 9-cmd CLI / 17-tool MCP, and 698-test evidence |
| [0.14.9 Verification Record](docs/VERIFICATION-0.14.9.md) | `dl.cleannest.si` mirror updates, HTTP 206 resume, `launchd` supervisor tracking, and 581-test evidence |
| [0.14.8 Verification Record](docs/VERIFICATION-0.14.8.md) | Unified memory deduplication, Activity Monitor parity, `mlx-serve` JSON tolerance, and 575-test evidence |
| [0.14.7 Verification Record](docs/VERIFICATION-0.14.7.md) | `-88.9%` idle footprint (`47 MB`), signed `WidgetKit`, 8-cmd CLI / 15-tool MCP, and 572-test evidence |
| [0.14.6 Verification Record](docs/VERIFICATION-0.14.6.md) | Obsidian Halo × Nacre Porcelain UI, 7-dim Space Advisor & 4 hidden traps, squircle frosted HUD, and 525-test evidence |
| [0.14.2 Verification Record](docs/VERIFICATION-0.14.2.md) | Zero-subprocess idle gate, notch-safe MenuBar & `GUARD` badge, 6-stack container/Homebrew prune, 7-client MCP, and 512-test evidence |
| [0.14.0 Verification Record](docs/VERIFICATION-0.14.0.md) | Container virtual disk reconciliation, Simulator governance, CLI/MCP assistant, and 504-test evidence |
| [0.13.2 Verification Record](docs/VERIFICATION-0.13.2.md) | Titanium/Obsidian dual-mode UI, Liquid Glass, 44-tick vernier gauge, magnetic desktop HUD, and 495-test evidence |
| [0.13.0 Verification Record](docs/VERIFICATION-0.13.0.md) | Five workspaces, orphan process tree, Darwin port radar, 5-bucket memory sandbox, IOKit Dev Doctor, CLI, and MCP 3.0 |
| [Architecture](docs/ARCHITECTURE.md) | Module boundaries, XPC isolation, data flow, and fail-closed mutation gates |
| [Read-Only MCP 3.0](docs/MCP.md) | Local stdio setup, read-only diagnostic tools (17 in binary), and protocol compatibility |
| [Agent Workspace](docs/AGENT_WORKSPACE.md) | Bounded multi-Agent ledgers, runtime topology evidence, backup-first rules, and read-only scopes |
| [Desktop Agent Inventory](docs/AGENT_DESKTOP_INVENTORY.md) | 23 classified local apps, cryptographic signature anchors, protected paths, and acceptance limits |
| [Permissions](docs/PERMISSIONS.md) | Full Disk Access, folder grants, and how Developer ID code identity governs macOS TCC |
| [Local AI](docs/LOCAL_AI.md) | MLX / oMLX loopback integration, transmitted metadata schema, and zero-authority guarantees |
| [Metric History](docs/METRICS.md) | 60-second sampling, SQLite WAL retention, and incident flight-recorder bounds |
| [Threat Model](docs/THREAT_MODEL.md) | Protected assets, attack surfaces, fail-closed controls, and explicit non-goals |
| [Troubleshooting](docs/TROUBLESHOOTING.md) | Permission recovery, Xcode toolchain selection, model discovery, and sensor notes |
| [Localization Status](docs/LOCALIZATION-STATUS.md) | Trilingual (`en`, `zh-Hans`, `zh-Hant`) String Catalog and strict source audit (`7,005` keys in v0.20.0) |
| [Changelog](CHANGELOG.md) | Complete version-by-version release history |
| [Contributing](CONTRIBUTING.md) | Development workflow, CI gates, pull requests, and security rules |

## Development & Honest Verification Boundaries

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest
swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source
CLEANNEST_DEMO=1 DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNest
```

The current release is **`v0.20.0` (Build 86)** under a dual-licensing model: source code in this repository is licensed under the [GPL-3.0 License](LICENSE) (see [CLA.md](CLA.md) for contributor licensing terms and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for optional local models and third-party components), while an optional offline `CN1` commercial license (local Ed25519 verification, zero network calls) unlocks Pro Workbench automation actions and on-demand fan-curve/autopilot writes on fanned Macs. English, Simplified Chinese, and Traditional Chinese String Catalogs (**7,005 keys**, dual-path strict source audit `0` missing / `0` review / `0` English CJK leaks), `CleanNestSelfTest`, **1,139** local automated XCTests (`0` failures, `2` conditionally skipped, `0` added `defaults domains`), static accessibility audit (`0` findings), and `Tools/check-ui.py --strict` (`216` renders / `3,246` key frames / `0` errors) pass; Japanese, Spanish, and Korean READMEs describe project scope accurately without claiming full in-app UI localization in those languages. Static checks, automated unit tests, local builds, and bundled binary probes do not substitute for an exhaustive manual GUI button-click state matrix, live keyboard/VoiceOver walkthrough, live privileged helper SMC writes on physical fanned Macs, 48-hour wall-clock soak, physical Intel hardware, battery-less/fan-less Macs, clean macOS 14 installation, or live third-party client uninstallation. Independent 60-second six-mode benchmarks on the isolated Universal 2 Build 86 bundle recorded 20.13 MiB steady (`21.63 MiB` max, `0.1336%` CPU) for `--menubar-only`, 27.45 MiB steady (`46.74 MiB` max, `0.058%` CPU, `3` on-screen panels verified) for desktop three cards, 19.03 MiB steady (`38.25 MiB` max, `0.067%` CPU, `1` on-screen panel verified) for visible telemetry capsule (`19.28 MiB` / `0.071%` CPU / `0.00 FPS` hidden), `2.274%` CPU / `20.68 FPS` / `227.16 MiB` for live native `MTKView`, and `0.074%` CPU / `0.00 FPS` / `64.42 MiB` (non-blank last frame preserved) after the 2-second resign grace period. Each boundary is documented explicitly in [CHANGELOG.md](CHANGELOG.md) and the [0.20.0 verification record](docs/VERIFICATION-0.20.0.md).
