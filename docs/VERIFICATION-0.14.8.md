# CleanNest 0.14.8 (Build 73) Verification Report

- **Version / Build**: `0.14.8` (`73`) across **6 / 6** signed components (`CleanNest.app`, `CleanNestScanner.xpc`, `CleanNestLoginItem.app`, `CleanNestWidgets.appex`, `cleannest` CLI, and `CleanNestMCP`)
- **License**: `GPL-3.0` (with Contributor License Agreement in `CLA.md`)
- **Core Fix**: **Apple Silicon Metal/IOKit Unified Memory Double-Counting Fix + Activity Monitor VM Alignment + `mlx-serve` Malformed `/v1/models` JSON Recovery, Resident Model Filtering & Real-Time HUD/Widget Sync**

---

## 1. Fixed Root Causes

1. **Apple Silicon Metal GPU Wired Memory Double-Counting (`UnifiedMemorySandboxCalculator` & `ProcessMemoryInspector`)**:
   - On Apple Silicon Unified Memory, Metal GPU buffers allocated by local LLM servers (`mlx-serve`) appear in both system-wide `vm_statistics64.wire_count` and process `rusage_info_v4.ri_phys_footprint` / `ri_wired_size`.
   - `ProcessMemoryInspector` now captures per-process `wiredBytes` (`ri_wired_size`), and `UnifiedMemorySandboxCalculator` deduplicates `userWiredTotal` (`min(footprint, wiredBytes)`) from kernel wired pages and reconciles buckets against macOS Activity Monitor's authoritative used total (`(internal_page_count - purgeable_count) + wire_count + compressor_page_count`), eliminating false `100% / 0 KB headroom / 受限` clamping.
2. **Activity Monitor VM Alignment & File-Cache Readout (`NativeSystemMonitor`, `SystemMemoryProbe`, `NativeSystemSnapshotBuilder`)**:
   - `NativeSystemMonitor.memorySample()` now computes used RAM via `UnifiedMemorySandboxCalculator.vmMemoryBreakdown()` instead of `active_count + wire_count + compressor_page_count`, avoiding double-counting reclaimable file-backed `mmap` pages (such as unloaded model weights on disk).
   - `SystemMemoryProbe` and `NativeSystemSnapshotBuilder` now populate `memoryCachedBytes` from `(external_page_count + purgeable_count) * pageSize`.
3. **`mlx-serve` `/v1/models` Malformed `yarn` Brace Recovery, Resident Filtering & Immediate HUD/Widget Sync (`LocalModelRuntimeDiscovery`, `LocalAIClient`, `LocalModelsView`, `AppStore+LocalModels`)**:
   - `OpenAIModelsResponseParser` recovers upstream `mlx-serve` `/v1/models` payloads with stray container closing braces (e.g., `}}}}` emitted inside `meta.yarn.overrides`), maps `owned_by = "mlx-serve"` to `.mlxServe`, and filters resident models via `loaded` / `state` / `bytes_resident` instead of listing unloaded directory models or failing into `runningUnverified`.
   - `LocalModelProcessSnapshot` now enriches `physicalFootprintBytes` via `proc_pid_rusage`, `LocalModelsView` prioritizes `Unified Memory` over RSS, and `AppStore.refreshLocalModelRuntimes` triggers `refreshUnifiedMemorySandbox(force: true)` whenever active model identity changes.

---

## 2. Deterministic Engineering Gates

| Check | Command | Evidence Tier | Result |
| --- | --- | --- | --- |
| 3-locale strict source audit | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` | `static` | **PASS** (`catalog_entries=4350`, `zh-Hans=4350`, `en=4350`, `zh-Hant=4350`, `source_static_missing=0`, `source_dynamic_requires_review=0`) |
| Full unit test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` | `local-runtime` | **PASS** (`575` executed, `2` skipped, `0` failures; includes 3 new regression tests in `UnifiedMemorySandboxTests` & `LocalModelRuntimeDiscoveryTests`) |
| Self-test suite | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` | `local-runtime` | **PASS** (`✓ CleanNestSelfTest：全部检查通过`) |
| Developer ID + WidgetKit release build & codesign | `CLEANNEST_CODESIGN_IDENTITY="Developer ID Application: renkai zhang (NC33STD88A)" DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./build.sh release` + `codesign --verify --deep --strict` | `local-runtime` | **PASS** (`6 / 6` components incl. `CleanNestWidgets.appex` valid & satisfies Designated Requirement) |
| Built-in CLI & MCP runtime probe | `./build/CleanNest.app/Contents/Helpers/cleannest status --json` & `CleanNestMCP` (`cleannest.local_models`) | `local-runtime` | **PASS** (`0.14.8` / `73`, `read_only: true`, accurate live `Mac16,6` readings) |

---

## 3. Live `Mac16,6` Before / After Comparison (`128 GiB` RAM + `mlx-serve` PID `42415`)

| Metric | Before (`0.14.7 Build 72`) | After (`0.14.8 Build 73`, `cleannest status --json`) |
| --- | --- | --- |
| `memory_sandbox.used_percent` | `100.0%` | **`77.65%`** (`106,718,953,472 B` / `137,438,953,472 B`) |
| `localModelRuntime` bucket | `40.16 GB` (`40,155,188,027 B`, clamped) | **`75.99 GB`** (`75,993,428,240 B` / `70.77 GiB`) |
| `freeAndReclaimable` bucket | `0 B` | **`30.72 GB`** (`30,720,000,000 B` / `28.61 GiB`) |
| `safeModelHeadroomBytes` | `0 KB` (`受限`) | **`10.10 GB`** (`10,104,156,980 B` / `9.41 GiB`, **`q4_7B`**) |
| `headroomIfModelsUnloadedBytes` | `—` | **`86.10 GB`** (`86,097,585,220 B`, **`q4_70B`**) |
| `local_models` discovery (`127.0.0.1:11234`) | `runningUnverified`, `activeLocalModelNames: []` | **`runningHealthy` (`mlxServe`)**, **`Veedy-Qwen3.8-Flash-Next-heretic-2-MLX-Serve-iQ-MLX-4.7bpw`** |

---

## 4. Explicit Verification Boundaries

| Boundary Item | Current Status on `0.14.8 (Build 73)` |
| --- | --- |
| **Apple Notarization, Stapling & Universal 2** | Current build is signed locally on Apple Silicon with `Developer ID Application: renkai zhang (NC33STD88A)`; full Universal 2 `.pkg`/`.zip` Apple `notarytool` notarization & stapling waits for user confirmation to run `scripts/verify-release-candidate.sh` and publish `v0.14.8`. |
| **48-Hour Uninterrupted Real-Machine Soak** | Counter resets upon upgrading `/Applications/CleanNest.app` to `0.14.8 (Build 73)` and is never claimed ahead of elapsed wall-clock time. |
| **Physical Intel Mac / Clean `macOS 14` Install** | Disclosed as untested on physical Intel hardware on this commit pending CI / distribution candidate run. |
