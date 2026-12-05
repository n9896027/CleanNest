# CleanNest 0.14.9 (Build 74) Verification Report

- **Version / Build**: `0.14.9` (`74`) across **6 / 6** signed components (`CleanNest.app`, `CleanNestScanner.xpc`, `CleanNestLoginItem.app`, `CleanNestWidgets.appex`, `cleannest` CLI, and `CleanNestMCP`)
- **License**: `GPL-3.0` (with Contributor License Agreement in `CLA.md`)
- **Core Scope**: **China No-VPN Dual-Channel Update & Resumable Range Download (inspired by T3 Stardust + Cloudflare R2/Pages Edge Distribution) + Local Model LaunchAgent / Parent Daemon Tracking Fix**

---

## 1. Fixed Root Causes

1. **Local Model LaunchAgent / Supervisor Classification & Parent Daemon Tracking (`LocalModelSupervisor`, `LocalModelRuntimeDiscovery`, `AppStore+LocalModels`, `ExternalLocalModelStopConfirmation`)**:
   - **Root Cause**: `LocalModelSupervisorDiscovery.decodeLaunchAgent` and `decodeLaunchctlService` previously joined `[label, program]` before passing text to `LocalModelRuntimeDiscovery.classifyPlatform(text:)`, which only inspects `tokens.first` (`label`). Because LaunchAgent labels like `com.zone.mlx-serve-flash` and `homebrew.mxcl.ollama` do not match executable basenames, every LaunchAgent fell back to `nil` (`supervisor == nil`, `3/4` evidence). Stopping the model server only sent `SIGTERM` to its PID, causing `launchd` (`KeepAlive = true`) to respawn it immediately.
   - **Fix**:
     - Added three-pass `LocalModelSupervisorDiscovery.classifySupervisor(label:program:arguments:)` separating actual executable/arguments (Pass 1) and shell-wrapper arguments such as `/bin/zsh -lc "exec ~/.mlx-serve/bin/mlx-serve ..."` (Pass 2) from conservative reverse-DNS label matching (Pass 3).
     - Added PID/PPID ancestor matching (`managedProcessID` + `matchedRuntime`) across `ps -axo pid=,ppid=,uid=,rss=,lstart=,comm=,args=` (retaining backward compatibility with 3-column fixtures) and extended `LocalModelSupervisorInventory.byProcessID` + `disableRefusalReason` to cover shell-wrapped child PIDs.
     - Fixed the process-only fallback loop to record `.supervisor` in `evidence`, surfaced non-`launchd` parent daemon warnings (e.g., `Ollama.app` companion watchdog) in `runtimeIssues` and `ExternalLocalModelStopConfirmation`, polled up to `2.4s` after `launchctl bootout` for large MLX memory unmapping, and added `kickstart` when re-enabling non-`RunAtLoad` services.
2. **China No-VPN Update Checks, Rule Catalog Sync & Resumable Range Downloads (`AppUpdate`, `AppUpdateClient`, `AgentRuleCatalogUpdateClient`, `UpdateCheckView`, `sync-release-metadata.sh`, `publish-release-mirror.sh`)**:
   - **Design Comparison vs. T3 Stardust (`v1.2.4`)**: Adopted Stardust's HTTP `Range: bytes=<offset>-` (`206`) stall-resume retry strategy and `SHA256SUMS` + code signature chain (`patches/electron-updater@6.8.9.patch`), while eliminating Stardust Desktop's remaining `api.github.com` / `github.com` single-origin dependency (`StardustUpdater.ts`) that fails without VPN or hits `60 req/hr` per-IP limits.
   - **Fix**:
     - Added ordered multi-origin metadata failover (`https://dl.cleannest.si/releases/latest.json` [6s/8s] -> `https://cleannest.si/releases/latest.json` [6s/8s] -> `https://api.github.com/repos/n9896027/CleanNest/releases/latest` [15s/20s]) with equivalent failover for `AgentRuleCatalogUpdateClient`, plus manual GitHub cooldown mirror bypass (still querying `dl.cleannest.si` / `cleannest.si` without touching `api.github.com` while cooldown is active) and automatic direct (`connectionProxyDictionary = [:]`) mirror retry on proxy `URLError`s.
     - Replaced `URLSession.download` with a chunked disk-streaming `URLSessionDataDelegate` (`AppUpdateStreamingDownloadDelegate` + `AppUpdateDownloadRangePlanner`) writing directly to `<sha256-16>-<name>.part` with up to 3 backoff retries per origin and cross-origin `206` resume (`dl.cleannest.si` <-> `github.com`), enforcing strict HTTPS host/path allowlists (disallowing off-host redirects from `dl.cleannest.si`), `Content-Range` consistency, byte-count limits, full-file SHA-256 verification (deleting `.part` fail-closed on mismatch), `pkgutil --check-signature` (`NC33STD88A`), and `spctl --assess --type install`.
     - Extended `scripts/sync-release-metadata.sh` (`--use-mirror`, `--manifest-out`) and added `scripts/publish-release-mirror.sh` (uploading immutable `.pkg`/`.zip`/`SHA256SUMS` before atomic `releases/latest.json` cutover).

---

## 2. Deterministic Engineering Gates

| Check | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| Release script syntax & `latest.json` fixture generation | `bash -n scripts/sync-release-metadata.sh scripts/publish-release-mirror.sh` + `--manifest-out` fixture | `local-runtime` | **PASS** (Validates `.pkg` size, `sha256:` digest, `fallback_download_urls`, and `CHANGELOG.md` extraction) |
| 3-locale strict source audit | `swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` | `static` | **PASS** (`catalog_entries=4381`, `zh-Hans=4381`, `en=4381`, `zh-Hant=4381`, `source_static_missing=0`, `source_dynamic_requires_review=0`) |
| Full unit test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` | `local-runtime` | **PASS** (`581` executed, `2` skipped, `0` failures, `0` warnings; includes new supervisor/wrapper/parent-PID tests & mirror failover/cooldown-bypass/Range tests) |
| Self-test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` | `local-runtime` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| Developer ID + WidgetKit release build & codesign | `CLEANNEST_CODESIGN_IDENTITY="Developer ID Application: renkai zhang (NC33STD88A)" DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./build.sh release` + `codesign --verify --deep --strict` | `local-runtime` | **PASS** (`6 / 6` components incl. `CleanNestWidgets.appex` valid & satisfies Designated Requirement) |
| Built-in CLI live supervisor probe | `./build/CleanNest.app/Contents/Helpers/cleannest status --json` | `local-runtime` | **PASS** (`0.14.9` / `74`, `read_only: true`) |

---

## 3. Live `Mac16,6` Before / After Comparison (`mlx-serve` PID `88023` + `com.zone.mlx-serve-flash`)

| Field (`cleannest status --json` / Discovery) | Before (`0.14.8 Build 73`) | After (`0.14.9 Build 74`) |
| --- | --- | --- |
| Detected PID / Platform | `88023` / `mlxServe` | `88023` / `mlxServe` |
| `evidence` | `["process", "listener", "platformAPI"]` (`3/4`) | **`["process", "supervisor", "listener", "platformAPI"]` (`4/4`)** |
| `supervisor_label` | `null` | **`"com.zone.mlx-serve-flash"`** |
| `supervisor_disabled` | `null` | **`false`** |
| Stop Action Safeguard | Only offered `SIGTERM` -> immediate `KeepAlive` respawn | **`停用并关闭…` (`launchctl disable` + `bootout`)** |

---

## 4. Explicit Verification Boundaries

| Boundary Item | Current Status on `0.14.9 (Build 74)` |
| --- | --- |
| **Cloudflare R2 Mirror (`dl.cleannest.si`) & Public Release** | Code and publish scripts (`scripts/sync-release-metadata.sh`, `scripts/publish-release-mirror.sh`) are complete and locally verified against fixtures; live R2 bucket creation (`cleannest-releases`), DNS custom domain attachment (`dl.cleannest.si`), `cleannest.si` deployment, `homebrew-tap` update, and signed/notarized GitHub Release await user confirmation. |
| **Apple Notarization, Stapling & Universal 2** | Current build is signed locally on Apple Silicon with `Developer ID Application: renkai zhang (NC33STD88A)`; full Universal 2 `.pkg`/`.zip` notarization & stapling runs via `scripts/verify-release-candidate.sh` on release. |
| **48-Hour Uninterrupted Real-Machine Soak & Physical Intel Mac** | Local soak resets on upgrade to `0.14.9 (Build 74)`; physical Intel Mac untested on this commit pending distribution candidate run. |
