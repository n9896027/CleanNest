---
name: cleannest
description: >-
  Diagnose macOS AI coding agent runtime, storage, and ADE efficiency using
  CleanNest's strictly read-only cleannest CLI and CleanNestMCP stdio server.
  Use when auditing orphan MCP/agent processes, listening TCP ports and Git
  worktrees, Apple Silicon unified memory and local LLM headroom, caches,
  containers, simulators, hidden space traps, hardware/LaunchAgent health,
  ADE prompt-context tax, skill drift, local CI workflow waste, or CleanNestMCP setup.
---

# CleanNest Read-Only macOS Diagnostics (CLI & MCP)

Use CleanNest to gather structured, home-redacted macOS runtime and storage evidence before recommending any user action.

## 1. Trust Boundary: Strictly Read-Only & Trash-First

- **Zero mutation in CLI or MCP**: Neither `cleannest` CLI nor `CleanNestMCP` links CleanNest's mutation module. Neither can delete files, move items to Trash, send signals/kill processes, prune containers/simulators, or change settings.
- **GUI confirmation required for all changes**:
  - **Storage cleanup** must be reviewed and confirmed by the user inside native **CleanNest.app**, which uses **Trash-first, recoverable** moves rather than irreversible deletion.
  - **Orphan process reaping** must be reviewed and confirmed in **CleanNest.app**, which re-verifies live `(PID, start_time)` identity (plus UID, executable path, and `ppid == 1`) before sending graceful `SIGTERM`.
- Never substitute `rm -rf`, blind `pkill -9` / `killall`, or invented mutating `cleannest` subcommands when CleanNest surfaces cleanup candidates or orphan processes.

## 2. Installation & MCP Registration

### Install CleanNest and Enable `cleannest` CLI
1. Install the macOS app via the official Homebrew tap:
   ```sh
   brew install --cask n9896027/tap/cleannest
   ```
2. Open **CleanNest.app** → **Settings → Advanced → Read-Only CLI (cleannest)** and click **Create Symlink** to link `~/.local/bin/cleannest` → `/Applications/CleanNest.app/Contents/Helpers/cleannest` without `sudo` (fails closed if a non-CleanNest file already occupies `~/.local/bin/cleannest`; CleanNest also detects Homebrew binaries at `/opt/homebrew/bin/cleannest` or `/usr/local/bin/cleannest`).
3. **If `cleannest` is not on `PATH`** (for example, installed via `.pkg`/`.dmg` without Homebrew and without creating the `~/.local/bin/cleannest` symlink), invoke the bundled helper binary directly by absolute path:
   ```sh
   /Applications/CleanNest.app/Contents/Helpers/cleannest status --json
   ```
   **NEVER invoke `/Applications/CleanNest.app/Contents/MacOS/CleanNest`** from a shell or agent tool call — that is the GUI app binary. Passing known CLI verbs or flags (`status`, `--help`, `--version`, `--json`, etc.) fails fast before AppKit initialization with exit code `64` (`EX_USAGE`), prints an error to `stderr` pointing to `/Applications/CleanNest.app/Contents/Helpers/cleannest`, and produces empty `stdout`; invoking it without CLI arguments launches the GUI app instead of returning CLI output.

### Register `CleanNestMCP` (Local stdio Only)
- Executable path: `/Applications/CleanNest.app/Contents/MacOS/CleanNestMCP` (newline-delimited JSON-RPC over stdio; no listening TCP/HTTP ports; 1 MiB max message size).
- **Recommended**: Use **CleanNest.app → Settings → Advanced → Read-only MCP** for controlled setup across 7 clients (**Claude Desktop**, **Cursor**, **Windsurf**, **Claude Code**, **Codex**, **Gemini CLI**, and **Zed**). CleanNest previews a redacted structural diff (never reading sibling server credentials), writes a same-directory `0600` timestamped backup, verifies mtime/size against TOCTOU races, and **fails closed on JSONC-bearing configs** such as Zed `~/.config/zed/settings.json` so comments and trailing commas are never stripped.
- **Minimal manual stdio JSON example** (for strict JSON `mcpServers` clients):
  ```json
  {
    "mcpServers": {
      "cleannest": {
        "command": "/Applications/CleanNest.app/Contents/MacOS/CleanNestMCP"
      }
    }
  }
  ```
- **Zed manual snippet** (add inside existing `context_servers` in `~/.config/zed/settings.json` without running a comment-stripping JSON formatter):
  ```json
  "cleannest": {
    "command": {
      "path": "/Applications/CleanNest.app/Contents/MacOS/CleanNestMCP",
      "args": []
    }
  }
  ```

## 3. Task → CLI & MCP Quick Routing Tables

### Read-Only `cleannest` CLI Subcommands (9 total; plus `help [topic]`)

Every command supports `-h` / `--help` and `--json` for deterministic machine-readable output. Unknown subcommands or flags fail closed with exit code `64`.

| Command & Exact Flags | Evidence Returned |
| --- | --- |
| `cleannest status [--json]` | Apple Silicon 5-bucket unified memory sandbox, `safe_model_headroom_bytes`, Q4 model fit tiers, CPU/thermal/fan/battery telemetry, read-only `power_telemetry`, `cpu_cluster_frequencies`, `thermal_throttle_attribution`, and a 10-minute `thermal_series` (missing sensors are null), APFS available/purgeable storage, active local model runtimes |
| `cleannest ports [--port <N>] [--worktrees-only] [--lan-only] [--json]` | Current-user listening TCP ports (`--port` integer `1..65535`, accepts `--port N` or `--port=N`), LAN exposure alerts, conflict groups, and reverse-attributed Git repos/worktrees |
| `cleannest orphans [--json]` | Agent hosts, MCP servers, workers, and headless browser topology (`active-attached`, `managed-service`, `orphaned-candidate`) |
| `cleannest doctor [--json]` | Mac Dev Doctor: battery & NVMe S.M.A.R.T. longevity, Mach-O / Rosetta 2 audit, LaunchAgents health & deep audit (`launch_agent_deep_audit`), Xcode CLT, PATH order shadows, broken symlinks |
| `cleannest containers [--json]` | Container virtual disks (Docker Desktop, OrbStack, Podman Machine, Colima, Lima, Apple Container: APFS physical blocks vs sparse logical size), Docker daemon breakdown (volumes read-only protected), Xcode CoreSimulator devices/runtimes/caches |
| `cleannest advisor [--json] [--fast]` | 7-dimension plain-language Space-Saving Advisor across system/dev caches, hidden space traps (`code_sign_clone`, `.turbo`/`.next`, uninstalled App Support leftovers), container virtual disks, Xcode simulators, AI agent caches, and dormant local LLM weights (automatically excludes actively running local inference models) |
| `cleannest ade [--json]` | ADE efficiency audit: always-loaded prompt bytes & approximate token estimates per agent harness, oversized skill frontmatter (>1 KB) & hard-copy skill drift, hourly-or-faster Orca automations missing `--precheck`, and local GitHub Actions CI workflow waste |
| `cleannest scan [--dry-run] [--json]` | Latest persisted cleanup preview snapshot, or a bounded live read-only dry-run scan when `--dry-run` is passed (or no cache exists) |
| `cleannest version [--json]` | CleanNest version, build number, and `read_only: true` in JSON mode (aliases: `-v`, `--version`) |

### Read-Only `CleanNestMCP` Tools (17 total)

All 17 tools declare `readOnlyHint: true`, `destructiveHint: false`, `idempotentHint: true`, `openWorldHint: false`, have **no required fields**, and enforce **`additionalProperties: false`**. Pass only the declared properties within their exact integer bounds.

| MCP Tool Name | Exact Optional Parameters & Bounds | Diagnostic Question Answered |
| --- | --- | --- |
| `cleannest.server_status` | *(none — pass `{}`)* | Which local CleanNest read-only stores exist, app version, and tool count (`17`) |
| `cleannest.latest_snapshot` | *(none — pass `{}`)* | Latest persisted CPU, memory, disk, battery, temperature, and process-count sample |
| `cleannest.metric_history` | `range`: `"hour"\|"day"\|"week"\|"month"` (default `"day"`); `limit`: int `1..2000` (default `180`/`720`/`1200`/`1500` per range) | Bounded historical telemetry trend |
| `cleannest.top_processes` | `limit`: int `1..20` (default `10`) | Top local processes by physical memory footprint (no CLI args or executable paths) |
| `cleannest.disk_evidence` | `limit`: int `1..32` (default `16`) | Latest redacted metadata-only disk evidence from an explicit CleanNest disk analysis |
| `cleannest.cleanup_preview` | `limit`: int `1..64` (default `32`) | Latest tokenized cleanup candidate preview (read-only; never mutates selection) |
| `cleannest.activity_log` | `limit`: int `1..50` (default `20`) | Bounded local audit log with home-directory paths redacted to `~` |
| `cleannest.local_models` | `limit`: int `1..32` (default `16`) | Deduplicated local LLM disk ledger. `source=persisted_snapshot` keeps stored sizes and sets `runtime_correlation=persisted_snapshot_live_runtime` by refreshing only running-runtime locks from a bounded live scan (display name, Ollama tag, Hugging Face repo id, and a path only when the live scan still has one). With no snapshot, both `source` and `runtime_correlation` are `live_bounded_scan`. Paths are redacted to `~` |
| `cleannest.system_data_summary` | `limit`: int `1..40` (default `15`) | Bounded allocated sizes across curated developer caches, package stores, simulators, and model roots without TCC prompts |
| `cleannest.agent_process_tree` | `limit`: int `1..100` (default `40`); `orphans_only`: bool (default `false`) | Redacted Agent/MCP/worker/headless-browser process tree and `orphaned-candidate` counts |
| `cleannest.listening_ports` | `port`: int `1..65535`; `worktrees_only`: bool (default `false`); `lan_only`: bool (default `false`); `limit`: int `1..100` (default `50`) | Current-user listening TCP ports, LAN exposure, conflict groups, and Git repo/worktree attribution |
| `cleannest.memory_sandbox` | *(none — pass `{}`)* | Apple Silicon 5-bucket unified memory attribution and Q4 local LLM fit headroom (`3B–120B`), plus the same read-only `power_telemetry`, `cpu_cluster_frequencies`, `thermal_throttle_attribution`, and 10-minute `thermal_series` fields as `cleannest status` |
| `cleannest.dev_doctor` | `limit`: int `1..100` (default `30`) | Battery & NVMe S.M.A.R.T. longevity, Rosetta 2/Mach-O audit, LaunchAgents & redacted `launch_agent_deep_audit`, Xcode CLT, PATH shadows, broken symlinks |
| `cleannest.container_simulator_audit` | `limit`: int `1..25` (default `12`) | Container virtual disks (APFS physical vs sparse logical), Docker daemon breakdown, Xcode CoreSimulator audit |
| `cleannest.space_advisor_report` | `limit`: int `1..50` (default `25`) | 7-dimension plain-language space-saving report across caches, hidden space traps, containers, simulators, AI agent caches, and dormant local LLM weights (automatically correlates and excludes actively running local models) |
| `cleannest.ade_context_tax` | `limit`: int `1..50` (default `20`) | Redacted read-only byte counts and byte-based approximate token estimates for always-loaded agent instruction files, oversized skill frontmatter (>1 KB), and hard-copy skill drift (never returns file contents) |
| `cleannest.ci_workflow_audit` | `limit`: int `1..50` (default `20`) | Redacted read-only local GitHub Actions workflow audit in user-authorized repositories (missing path filtering or concurrency cancellation, with macOS runner cost class; never reads secrets or contacts GitHub) |

## 4. Mandatory Guardrails

Read [rules/safety-and-usage.md](rules/safety-and-usage.md) before emitting any `cleannest` command, MCP tool call, remediation guidance, or client config change.
