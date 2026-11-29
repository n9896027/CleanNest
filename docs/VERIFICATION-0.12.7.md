# CleanNest 0.12.7（Build 57）验证记录

## 1. 版本目标与边界
- **基线版本**：`v0.12.6`（`eda621388b4400c8c3e4f55c1218d4b6cf3b8542`，Build 56）
- **本版范围**：真机精度与零误报收口版本（`0.12.7` / `Build 57`），修复本机全页面实测暴露的 12 项精度、误报、规则盲区与交互覆盖问题。
- **现场保护**：
  - 全程在独立 Git worktree（`/Users/zone/Documents/CGK混打/.worktrees/CleanNest-0.12.6`，分支 `agent/0.12.7-precision`）内实施与构建；
  - 本机已安装的公证版 `/Applications/CleanNest.app`（`0.12.6 Build 56`）保持原位运行，未被未公证开发构建覆盖。

## 2. 本机二次对账结果（`0.12.6` → `0.12.7` `local-runtime` 实测对比）

| 核查维度 | `0.12.6` 实测表现 | `0.12.7` 二次实测结果 |
| :--- | :--- | :--- |
| 清理候选含点号目录截断 | `83 / 134` 项被截成 `com.apple` / `com.openai` | **`0` 项截断** |
| `~/Documents` 工程/工作区图片误入清理 | `17 / 17` 项误命中代码仓与 Agent 工作区 | **`0` 项误命中** |
| Agent 专属缓存/日志双通道重叠 | `3` 项同时出现在普通清理与 Agent 工作区 | **`0` 项重叠** |
| 本地模型无服务运行时状态 | 误报 `Ollama runningUnverified`，菜单栏常亮 `!` | **`stopped`（安静态，0 误报）** |
| Agent 工作区 9 个活跃工具 `unknown` 体积 | 合计约 **`8.25 GB`** 未识别 | 合计约 **`20.6 MB`**（**压降 >99.7%**） |
| 已验证官方 Agent 桌面端识别 | `12` 款（漏检 `Antigravity.app`） | **`13` 款**（新增 Google `EQHXZ8M8AV` 官方签名 `Antigravity`） |
| `/Applications` 孤儿 `.app.backup*` 识别 | 漏检 `CC Switch.app.backup.*`（52.3 MB） | **已识别**（隔离 `bundleID=nil`，零私有目录副作用） |
| 原生工具 `uv` / `hf` / `Docker` 状态文案 | 裸整数 `145833984` / `hf` 报错 / Docker 原始 socket 错误 | **`145.8 MB` / `0 KB 未创建` / `未启动（虚拟磁盘约 28.99 GB）`** |
| 系统数据 `user-logs` 与 `claude-vm` | `user-logs` 误标 `partial`；`claude-vm` 报 `0 KB` | 均为 **`measured`**（`179.7 MB` / **`250.4 MB`**） |
| 内存辅助进程名与职责说明 | 31 字节截断 `...Helper (Rende` + 职责未知 | **完整补全 `...Helper (Renderer)` + 精确标注 Renderer/GPU** |
| 系统监控 Swap 与后台进程计数 | `null` / 非状态页 `null` | **原生内核实时读取**（`swapUsed` / `swapTotal` / `processCount=1537`） |
| 全局 `⌘R` 与 MCP 证据存活性 | 漏掉「总览」「本地模型」；MCP 不区分过期路径 | **已补齐 `⌘R`；MCP 新增 `root_exists` 与 `legacy_engine`** |

## 3. 验证证据（证据分级）
- **`static`（本地化、版本一致性与补丁卫生）**：
  - `swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` 通过：`catalog_entries=2809`（`zh-Hans` / `en` / `zh-Hant` 各 2809 项），`source_static_missing=0`，`source_dynamic_requires_review=0`。
  - `CleanNestVersion` 与 `Info.plist`、`CleanNestLoginItem-Info.plist`、`CleanNestScanner-Info.plist` 全部对齐为 `0.12.7`（`Build 57`）。
  - `git diff --check` 通过，无空白或补丁格式异常。
- **`local-runtime`（全量测试、自检与本地 Release 构建）**：
  - `swift test` 全量通过：**342 项测试执行，2 项按条件跳过，0 失败**（含新增 `RealMachinePrecision0127Tests` 10 项真机精度回归测试）。
  - `swift run CleanNestSelfTest` 内置安全自检通过。
  - `CLEANNEST_CODESIGN_IDENTITY="-" ./build.sh release` 本地构建、SPDX SBOM 与深度签名校验通过。

## 4. 未验证项与发布门禁说明
- 当前改动已完成在本地分支 `agent/0.12.7-precision`，**尚未推送远端 PR、尚未执行 Universal 2 Developer ID 签名与 Apple `notarytool` 公证打包、尚未发布 GitHub Release `v0.12.7`、尚未替换 `/Applications/CleanNest.app` 或部署 `cleannest.si`**。待确认发版指令后按标准门禁推进。
