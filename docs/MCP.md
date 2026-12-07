# CleanNest 只读 MCP

CleanNest App Bundle 内含 `Contents/MacOS/CleanNestMCP`。它让本机 AI 客户端读取 CleanNest 已生成的健康指标和脱敏证据，不提供任何写入或执行能力。

## 连接方式

MCP 只使用标准输入/输出：每行一个 JSON-RPC 消息，标准输出只写协议响应。它不监听 HTTP/TCP 端口，不进行服务发现，也不接受远程连接。

在支持本地 stdio MCP 的客户端中，将命令设置为 App 内的完整路径：

```json
{
  "mcpServers": {
    "cleannest": {
      "command": "/Applications/CleanNest.app/Contents/MacOS/CleanNestMCP"
    }
  }
}
```

设置页（`设置 → 高级 → 只读 MCP`）支持对本机 **Claude Desktop**、**Cursor**、**Claude Code**、**Codex**、**Windsurf**、**Gemini CLI** 与 **Zed**（`context_servers`，含 JSONC 注释文件失败关闭保护）共 **7 款客户端**执行「先预览脱敏 Diff + 同目录 `0600` 原文件时间戳备份 + TOCTOU 一致性校验」的受控一键接入/移除，也可手动复制当前 App 的实际路径和配置片段。

## 可读取工具（共 15 项）

| 工具 | 返回内容 |
| --- | --- |
| `cleannest.server_status` | 哪些 CleanNest 本机数据源已存在，以及当前协议与工具总数（15 项） |
| `cleannest.latest_snapshot` | 最近一次 CPU、内存、磁盘、电池和温度样本 |
| `cleannest.metric_history` | 有界的 1 小时、24 小时、7 天或 30 天趋势 |
| `cleannest.top_processes` | 最多 20 个近似内存足迹；无命令行参数和可执行路径 |
| `cleannest.disk_evidence` | 最近一次显式磁盘分析生成的脱敏元数据证据 |
| `cleannest.cleanup_preview` | 最近一次清理扫描的 token 化预览 |
| `cleannest.activity_log` | 有界的活动记录，主目录路径替换为 `~` |
| `cleannest.local_models` | 跨 Ollama、Hugging Face、LM Studio 与 MLX 的去重模型磁盘账本、共享层与锁定状态（路径脱敏为 `~`） |
| `cleannest.system_data_summary` | 常见开发缓存、包管理器仓库、模拟器与模型目录的有界占用摘要（不触发受保护目录授权弹窗） |
| `cleannest.agent_process_tree` | 本机 AI Agent、MCP 子进程与失去宿主父进程的静置孤儿进程树（命令行与路径脱敏） |
| `cleannest.listening_ports` | 零子进程 Darwin 套接字监听端口雷达、Git Worktree 反向归属与局域网暴露标记 |
| `cleannest.memory_sandbox` | Apple Silicon 5 路统一内存预算沙箱（Wired / Active / Compressed / Model / Free）与 `3B–120B` 模型适配评估 |
| `cleannest.dev_doctor` | 新机与开发环境体检：Mach-O 架构筛查、用户 LaunchAgents 审计、PATH 冲突与 IOKit 电池 / NVMe S.M.A.R.T. 探针 |
| `cleannest.container_simulator_audit` | 6 类容器虚拟磁盘（Docker Desktop / OrbStack / Podman Machine / Colima / Lima / Apple Container）APFS 物理块与稀疏逻辑体积对账、Docker 守护分类账本与 Xcode CoreSimulator 设备/运行时/共享缓存只读审计 |
| `cleannest.space_advisor_report` | 7 维通俗省空间诊断只读报告，覆盖系统与开发缓存、隐藏空间陷阱（`code_sign_clone`、`.turbo`/`.next`、已卸载软件 `App Support` 残留）、容器虚拟磁盘、Xcode 模拟器、AI Agent 缓存及本地模型权重；路径脱敏为 `~`，支持可选整数参数 `limit`（`1...50`，默认 `25`），不修改任何文件 |

所有工具都声明 `readOnlyHint=true`、`destructiveHint=false`、`idempotentHint=true`、`openWorldHint=false`。输入 schema 禁止额外参数，消息最大 1 MiB，列表和历史查询都有数量上限。

## 协议兼容

服务支持 MCP `2026-07-28` 的 `server/discover` 和逐请求版本元数据，同时兼容仍采用 `initialize` 的 `2025-11-25`、`2025-06-18` 与 `2025-03-26` 客户端。未知版本、未初始化请求、未知工具和额外参数会被拒绝。

## 信任边界

“只读”表示 MCP 没有删除文件、移动废纸篓、结束进程、运行维护任务、启动模型或修改设置的工具。它仍会把已保存的本机元数据交给你配置的 MCP 客户端；只应在你信任的本机客户端中启用。退出 CleanNest 不会自动结束由其他客户端启动的 MCP 子进程，生命周期由客户端管理。
