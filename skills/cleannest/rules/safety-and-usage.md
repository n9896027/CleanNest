# CleanNest Safety & Usage Guardrails

Follow these rules whenever invoking `cleannest` CLI, calling `CleanNestMCP` tools, recommending remediation, or editing MCP client configurations.

## 1. Never Invent Mutating CLI Subcommands or Flags

`cleannest` is strictly read-only. Only these 9 subcommands exist: `status`, `ports`, `orphans`, `doctor`, `containers`, `advisor`, `ade`, `scan`, `version` (plus `help`).

**Incorrect**
```sh
# Hallucinated mutating commands/flags — all fail with exit code 64
cleannest clean --force
cleannest kill --orphans
cleannest prune --containers
cleannest ade --fix
cleannest advisor --limit 10
```

**Correct**
```sh
# Run exact read-only subcommands with supported flags only
cleannest advisor --json
cleannest ade --json
cleannest orphans --json
cleannest containers --json
# Then guide the user to review and confirm any cleanup or reaping in CleanNest.app
```

## 2. Respect Strict MCP Schemas (17 Read-Only + 5 Pro Tokenized Tools, `additionalProperties: false` & Bounds)

Every one of the 22 `cleannest.*` MCP tools rejects undeclared keys, non-integer numbers, and out-of-range `limit` or `port` values.

- **Zero raw paths or PIDs in Pro tools**: The 5 `cleannest.pro_*` tools route through `CleanNest.app`'s Developer ID-verified local Unix Domain Socket broker and accept only HMAC `candidate_token` values returned by `cleannest.pro_discover_candidates` (15-min TTL). Never pass raw filesystem paths or PIDs.
- **Monotonic protection & license-free undo**: `cleannest.pro_manage_preferences` can only add shields or raise retention days (removal is GUI-only). `cleannest.pro_undo_transaction` is permanently exempt from license locks.
- **Snapshot freshness**: `cleannest.disk_evidence`, `cleannest.cleanup_preview`, `cleannest.local_models`, and `cleannest.system_data_summary` accept optional `fresh: true` and always return `captured_at`, `stale_seconds`, `is_stale`, and `source`.
- **ADE token estimates are byte-based**: `cleannest.ade_context_tax` and `cleannest ade` report approximate resident tokens derived from byte counts (`ascii_div4_plus_non_ascii_scalars`), not exact model tokenizer output, and never return file contents.
- **Automation `--precheck` checks are CLI/App-only**: Hourly-or-faster Orca automation `--precheck` auditing is available only in **CleanNest.app** and `cleannest ade` CLI — **not in `CleanNestMCP`** (the MCP server never spawns the Orca CLI). Neither CLI nor MCP edits prompts, skills, automations, or workflow files; only read-only template suggestions may be offered for the user to review and apply manually.

**Incorrect**
```json
// Rejected: cleannest.memory_sandbox takes no arguments
{ "name": "cleannest.memory_sandbox", "arguments": { "tier": "32B", "verbose": true } }

// Rejected: cleannest.space_advisor_report limit must be an integer in 1..50
{ "name": "cleannest.space_advisor_report", "arguments": { "limit": 100, "include_hidden": true } }
```

**Correct**
```json
// Valid: empty arguments object for zero-parameter tools
{ "name": "cleannest.memory_sandbox", "arguments": {} }

// Valid: declared properties within exact integer bounds
{ "name": "cleannest.space_advisor_report", "arguments": { "limit": 25 } }
```

## 3. Never Bypass CleanNest with `rm -rf` or Blind `pkill -9` / `killall`

CleanNest surfaces read-only evidence so the user can act safely inside **CleanNest.app**, where file cleanup is **Trash-first (recoverable)** and orphan reaping re-verifies live `(PID, start_time)` identity (plus UID, executable path, and `ppid == 1`) before sending `SIGTERM`.

**Incorrect**
```sh
# Destructive, unverified bypasses — never run or recommend
rm -rf ~/Library/Caches/* ~/.turbo ~/Library/Developer/CoreSimulator/Caches
pkill -9 -f mcp-server
killall -9 node
```

**Correct**
```sh
# 1. Gather read-only evidence via CLI or matching MCP tools
cleannest orphans --json
cleannest advisor --json

# 2. Report PIDs, memory footprints, and reclaimable paths, then direct the user to:
#    - CleanNest.app GUI Orphan Process Reaper for (PID, start_time)-verified termination
#    - CleanNest.app GUI Cleanup / Space-Saving Advisor for Trash-first recoverable cleanup
```

## 4. Never Overwrite JSONC Client Configs with Strict JSON Serializers

Clients such as **Zed** (`~/.config/zed/settings.json`, `context_servers`) allow JSONC comments (`//`, `/* */`) and trailing commas. Running `jq`, `python3 -m json.tool`, or `JSON.stringify` over them either fails to parse or silently destroys user comments.

**Incorrect**
```sh
# Fails on JSONC or silently strips all user comments in ~/.config/zed/settings.json
jq '.context_servers.cleannest = {"command": {"path": "/Applications/CleanNest.app/Contents/MacOS/CleanNestMCP", "args": []}}' \
  ~/.config/zed/settings.json > /tmp/zed.json && mv /tmp/zed.json ~/.config/zed/settings.json
```

**Correct**
- Prefer **CleanNest.app → Settings → Advanced → MCP Server & 10 AI Client Onboarding** (covers Claude Desktop, Cursor, Windsurf, Claude Code, Codex, Gemini CLI, Zed, Antigravity, OpenCode, and Orca), which previews a redacted diff, creates a `0600` timestamped backup, checks mtime/size against TOCTOU races, and **fails closed** when a Zed config contains JSONC comments so comments are never lost.
- If `~/.config/zed/settings.json` contains comments or trailing commas, instruct the user to manually add the `cleannest` block under `context_servers` with `"command": { "path": "/Applications/CleanNest.app/Contents/MacOS/CleanNestMCP", "args": [] }` while preserving all existing comments.

## 5. Never Invoke the GUI Binary (`Contents/MacOS/CleanNest`) as a CLI

When `cleannest` is not in `PATH` (for example, non-Homebrew installation where the `~/.local/bin/cleannest` symlink has not been created in Settings), always call the bundled read-only helper binary directly at `/Applications/CleanNest.app/Contents/Helpers/cleannest`.

`Contents/MacOS/CleanNest` is the GUI application binary. Since `0.15.2`, passing known CLI verbs or flags (`status`, `ade`, `--help`, `--version`, `--json`, etc.) fails fast before AppKit initialization with exit code `64` (`EX_USAGE`), prints an error redirecting to `/Applications/CleanNest.app/Contents/Helpers/cleannest` on `stderr`, and writes nothing to `stdout`; invoking it without CLI arguments or with GUI flags (`--menubar-only`) launches the GUI application rather than running a CLI query.

**Incorrect**
```sh
# WRONG BINARY: Fails fast with exit code 64 (EX_USAGE) on stderr and empty stdout for CLI args,
# or launches the GUI app when invoked without CLI arguments
/Applications/CleanNest.app/Contents/MacOS/CleanNest status --json
/Applications/CleanNest.app/Contents/MacOS/CleanNest --help
```

**Correct**
```sh
# Call the bundled read-only CLI helper directly when `cleannest` is not on PATH
/Applications/CleanNest.app/Contents/Helpers/cleannest status --json
/Applications/CleanNest.app/Contents/Helpers/cleannest ade --json
```
