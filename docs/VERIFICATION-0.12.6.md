# CleanNest 0.12.6（Build 56）验证记录

## 1. 版本目标与边界
- **基线版本**：`v0.12.5`（`e1b461f66d09b888052ddbd6ea9084d6eddc40ad`，Build 55）
- **本版范围**：AI 与现代开发者存储治理闭环版本（`0.12.6` / `Build 56`），覆盖全平台本地模型磁盘账本、现代开发工具链原生预演与清理扩面、主流 AI IDE 规则与本机样本验签、以及内置只读 MCP 2.0 与一键客户端接入片段。
- **现场保护**：
  - 全程在独立 Git worktree（`/Users/zone/Documents/CGK混打/.worktrees/CleanNest-0.12.6`，分支 `agent/0.12.6-storage-loop`）内实施与构建；
  - 未触碰正在运行的 `/Applications/CleanNest.app` 及其他本地开发目录现场。

## 2. 核心变更摘要
1. **P0-A｜全平台本地模型磁盘账本（`Sources/CleanNestCore/LocalModelStorageLedger.swift`、`Sources/CleanNest/LocalModelsView.swift`）**：
   - 新增只读 `LocalModelStorageInspector`，跨 `~/.ollama/models`（`manifests` ↔ `blobs` 引用计数图）、`~/.cache/huggingface/hub`、`~/.lmstudio/models`（GGUF）与独立 MLX 目录按 `(st_dev, st_ino)` 物理块去重统计。
   - 精确区分单模型逻辑体积、独占可释放体积、跨模型共享层体积与未引用孤儿/中断块；遇到任何损坏清单、符号链接或遍历上限立即触发失败关闭（`ollamaGraphIsComplete = false`），清空孤儿块判定并锁定移除。
   - 串联 `LocalModelRuntimeDiscovery` 运行态与 `ModelConfigurationReferenceInspector` 配置引用双锁；仅对无锁闲置 Ollama 模型提供执行前重跑运行态与清单 SHA-256 核验的官方 `ollama rm` 受控通道。
2. **P0-B｜现代开发与 AI 工具链治理扩面（`Sources/CleanNestCore/NativeDeveloperStorage.swift`、`CleanupScanner.swift`、`SystemDataView.swift`）**：
   - `NativeDeveloperStorage` 新增 `uv`（`uv cache dir/size` + 离线 `uv cache prune`，不传 `--force`）、`pnpm`（共享仓库测量 + `pnpm store prune`，明确硬链接共享边界）、Xcode 不可用模拟器（`simctl list devices unavailable -j` 关机态核验 + `simctl delete unavailable`），并支持对包含多个子仓库的工作目录批量预演 Git worktree 失效管理记录。
   - `CleanupScanner` 新增受账龄门槛与 `lsof` 二分索引活跃预检保护的 Playwright 浏览器缓存、Cargo 下载缓存与 CocoaPods 缓存。
   - `SystemDataView` 支持将测量快照脱敏落盘，并为 `uv`、`pnpm`、模拟器与 Docker 提供直达原生工具预演入口。
3. **P0-C｜主流 AI IDE 与本机样本规则库扩充（`Sources/CleanNestCore/AgentRuleCatalog.swift`）**：
   - 内置规则升级至 `builtin-2026.11.30.1`，并为旧版已签名规则包提供向后兼容解码合并（不扩张变更权限）。
   - 新增 `Cursor`、`Windsurf`、`T3 Code · Antigravity`（`~/.t3`、`~/.gemini`、`~/.mirasim`）只读工作区规则；新增经本机真实样本 Developer ID 与密封核验的 `Amazon Quick`（`com.amazon.QuickWork.mac`，Team ID `94KV3E626L`），并将本机 `adhoc` 签名的 `T3 Stardust` 及尚无本机官方样本的 `Cursor`、`Windsurf` 列入 `pendingOfficialSample`（零编造 Team ID，备份优先处置权限仍硬编码限定于 Codex / Claude）。
4. **P1-A｜内置只读 MCP 2.0 与一键客户端接入（`Sources/CleanNestCore/MCPServer.swift`、`Sources/CleanNest/SettingsView.swift`）**：
   - `ReadOnlyMCPServer` 新增 `cleannest.local_models` 与 `cleannest.system_data_summary`（总计 9 项只读工具，均不触发受保护目录 TCC 弹窗，且双向规范化脱敏主目录路径）。
   - 「设置 → 高级」新增面向 Claude Desktop / Cursor / Windsurf、Claude Code CLI、Codex（`config.toml`）及 Antigravity / T3 Code 的一键复制接入片段。

## 3. 验证证据（证据分级）
- **`static`（本地化、脚本语法与源码审计）**：
  - `swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` 通过：`catalog_entries=2807`（`zh-Hans` / `en` / `zh-Hant` 各 2807 项），`source_static_missing=0`，`source_dynamic_requires_review=0`。
  - `git diff --check` 通过，无空白或补丁格式异常。
- **`local-runtime`（自动化测试、自检与本地构建校验）**：
  - `swift test` 全量通过：**332 项测试执行，2 项按条件跳过，0 失败**（新增 `LocalModelStorageLedgerTests` 5 项、`NativeDeveloperStorageTests` 3 项，以及 `AgentRuleCatalogTests`、`AgentDesktopProductTests`、`MCPServerTests` 扩展回归测试）。
  - `swift run CleanNestSelfTest` 内置安全自检全部通过。
  - `CLEANNEST_CODESIGN_IDENTITY="-" ./build.sh release` 构建与深度签名校验通过：`CleanNest.app`、`CleanNestLoginItem.app`、`CleanNestScanner.xpc` 均为 `0.12.6`（`Build 56`）；`SBOMGenerator.swift` SPDX 产物校验通过；内置 `CleanNestMCP` 实测 `tools/list` 返回版本 `0.12.6` 与完整 9 项只读工具。

## 4. 未验证项与发布门禁说明
- 当前为独立分支 `agent/0.12.6-storage-loop` 上的工作区 `arm64` 本地验证包（`CLEANNEST_CODESIGN_IDENTITY="-"`），**尚未推送远端 PR、尚未生成 Universal 2 正式 Developer ID 签名与 Apple `notarytool` 公证 PKG、尚未发布 GitHub Release `v0.12.6` 或更新生产站点 `cleannest.si`**。待确认发版指令后按标准门禁推进。
