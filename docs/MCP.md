# CleanNest MCP 服务（17 只读 + 5 Pro 令牌化协同）

CleanNest App Bundle 内含 `Contents/MacOS/CleanNestMCP`（零 `CleanNestMutation` 编译依赖）。默认向所有本机 AI 客户端免费开放 **17 项严格只读工具**；在启用 CleanNest Pro 时，额外提供 **5 项令牌化受控协同工具**，全部通过本地签名校验的 Unix Domain Socket 路由至 `CleanNest.app` 串行执行与原生审批，绝不接受原始文件路径、PID 或 Shell 命令参数。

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

设置页（`设置 → 命令行与 MCP`）支持对本机 **Claude Desktop**、**Cursor**、**Windsurf**、**Claude Code**、**Codex**、**Gemini CLI**、**Zed**（`context_servers`，含 JSONC 注释文件失败关闭保护）、**Antigravity**、**OpenCode** 与 **Orca** 共 **10 款客户端**执行「先预览脱敏 Diff + 同目录 `0600` 原文件时间戳备份 + TOCTOU 一致性校验」的受控一键接入/移除，也可一键软链 `< 900 Bytes` 官方 `cleannest-autopilot` 微技能（单一真相源，零漂移硬拷贝）或手动复制配置片段。

## 可读取工具（共 17 项）

所有工具的 `arguments` 均可省略。传入时必须是对象，表中各参数均可选，数字区间表示包含两端的整数。布尔值只接受 JSON 的 `true` 或 `false`。`range` 默认为 `day`。省略 `limit` 时采用工具各自的默认上限。

| 工具 | 可选参数 | `read_only` | 返回内容 |
| --- | --- | --- | --- |
| `cleannest.server_status` | — | `true` | 哪些 CleanNest 本机数据源已存在，以及当前协议与工具总数（纯只读返回 `read_only: true`、`tool_count: 17`；启用 Pro 桥接时返回 `read_only: false`、`tool_count: 22`、`read_only_tool_count: 17`、`pro_tokenized_tool_count: 5`、`tokenized_pro_bridge_enabled: true`） |
| `cleannest.latest_snapshot` | — | `true` | 最近一次 CPU、内存、磁盘、电池和温度样本 |
| `cleannest.metric_history` | `limit: 1…2000`、`range: hour/day/week/month` | `true` | 有界的 1 小时、24 小时、7 天或 30 天趋势 |
| `cleannest.top_processes` | `limit: 1…20` | `true` | 最多 20 个近似内存足迹；无命令行参数和可执行路径 |
| `cleannest.disk_evidence` | `fresh: boolean`、`limit: 1…32` | `true` | 最近一次显式磁盘分析生成的脱敏元数据证据，附带 `lstat` 存活校验与 `captured_at`/`stale_seconds`/`is_stale`/`source` 新鲜度头 |
| `cleannest.cleanup_preview` | `fresh: boolean`、`limit: 1…64` | `true` | 最近一次清理扫描的 token 化预览，自动执行 `lstat` 存活校验与 15 分钟 TTL 检查，失效或传入 `fresh=true` 时回退有界实时扫描 |
| `cleannest.activity_log` | `limit: 1…50` | `true` | 有界的活动记录，主目录路径替换为 `~` |
| `cleannest.local_models` | `fresh: boolean`、`limit: 1…32` | `true` | 跨 Ollama、Hugging Face、LM Studio 与 MLX 的去重模型磁盘账本与共享层。持久化快照先做 `lstat` 存活校验与 15 分钟 TTL 检查；发现已删路径、超 TTL 或 `fresh=true` 时自动执行有界实时扫描（`source: live_scan | validated_cache | persisted_snapshot`），路径脱敏为 `~` |
| `cleannest.system_data_summary` | `fresh: boolean`、`limit: 1…40` | `true` | 常见开发缓存、包管理器仓库、模拟器与模型目录的有界占用摘要（不触发受保护目录授权弹窗），超过 1 小时 TTL 或传入 `fresh=true` 时自动刷新 |
| `cleannest.agent_process_tree` | `limit: 1…100`、`orphans_only: boolean` | `true` | 本机 AI Agent、MCP 子进程与失去宿主父进程的静置孤儿进程树（命令行与路径脱敏） |
| `cleannest.listening_ports` | `lan_only: boolean`、`limit: 1…100`、`port: 1…65535`、`worktrees_only: boolean` | `true` | 零子进程 Darwin 套接字监听端口雷达、Git Worktree 反向归属与局域网暴露标记 |
| `cleannest.memory_sandbox` | — | `true` | Apple Silicon 5 路统一内存预算沙箱（Wired / Active / Compressed / Model / Free）与 `3B–120B` 模型适配评估，并附带只读 `power_telemetry`、`cpu_cluster_frequencies`、`thermal_throttle_attribution` 与 10 分钟 `thermal_series`（读不到的传感器为 null，不插值） |
| `cleannest.dev_doctor` | `limit: 1…100` | `true` | 新机与开发环境体检：Mach-O 架构筛查、用户 LaunchAgents 审计与 `launch_agent_deep_audit` 深度体检脱敏摘要（仅含计数、类型、证据等级、原因码及经 `~` 脱敏的路径，不含环境变量或原始路径）、PATH 冲突与 IOKit 电池 / NVMe S.M.A.R.T. 探针 |
| `cleannest.container_simulator_audit` | `limit: 1…25` | `true` | 6 类容器虚拟磁盘（Docker Desktop / OrbStack / Podman Machine / Colima / Lima / Apple Container）APFS 物理块与稀疏逻辑体积对账、Docker 守护分类账本与 Xcode CoreSimulator 设备/运行时/共享缓存只读审计 |
| `cleannest.space_advisor_report` | `limit: 1…50` | `true` | 7 维通俗省空间诊断只读报告，覆盖系统与开发缓存、隐藏空间陷阱（`code_sign_clone`、`.turbo`/`.next`、已卸载软件 `App Support` 残留）、容器虚拟磁盘、Xcode 模拟器、AI Agent 缓存及本地模型权重（自动关联并排除活跃运行中的本地推理模型，防止休眠误报）；路径脱敏为 `~`，`limit` 默认 `25`，不修改任何文件 |
| `cleannest.ade_context_tax` | `limit: 1…50` | `true` | ADE 提示词上下文税雷达：返回常驻 Agent 指令文件（Claude Code、Codex、Gemini、Pi、Orca Bot `SOUL.md`/`MEMORY.md`）的字节数与基于字节的近似 Token 估算、超限技能 frontmatter（`> 1 KB`）及硬拷贝技能漂移摘要；`limit` 默认 `20`，绝不返回文件正文 |
| `cleannest.ci_workflow_audit` | `limit: 1…50` | `true` | 本地 CI 工作流浪费只读审计：检查用户授权本地 Git 仓库中的 GitHub Actions 工作流，标记缺少路径过滤或并发取消配置的 `pull_request`/`push` 工作流及 macOS runner 成本分级；`limit` 默认 `20`，绝不读取密钥或联网访问 GitHub（当前独立 MCP 进程默认不读取主 App 私有工作区偏好，返回 `no_authorized_workspace`） |

所有工具都声明 `readOnlyHint=true`、`destructiveHint=false`、`idempotentHint=true`、`openWorldHint=false`。输入 schema 禁止额外参数，消息最大 1 MiB，列表和历史查询都有数量上限。`ade_context_tax` 和 `ci_workflow_audit` 只返回计数、哈希前缀、枚举码与脱敏路径，Token 数为基于字节的估算值（`ascii_div4_plus_non_ascii_scalars`）而非精确 tokenizer 输出；高频 Orca 自动化 `--precheck` 空跑检测仅在主 App 与 `cleannest ade` CLI 提供，不在 MCP 内（MCP 进程绝不拉起 Orca CLI）。

### 存储分析结果

`cleannest.space_advisor_report` 与完整的 `cleannest advisor --json` 共用可选字段 `storage_slimming`。快速模式跳过目录扫描，不返回此字段。现有工具的输入参数和清理计划不变。

- `artifacts` 展示空闲工作树里由项目清单识别、受 Git 忽略规则覆盖的构建目录。近期写入、锁或打开文件会阻止推荐。无法核实活动状态时也会跳过。`dist` 和 `out` 只供复核，虚拟环境仅供估算。
- `toolchains` 对每种组件按数字修订号排序，默认保留最新版。仅 `disposition=recommended` 的旧版本计入可回收空间。
- `models` 包含模型族 `family_key` 及保护标记 `shield`。运行中、常驻或内置模型标记为 `in_use`。`cache_review` 列出重复模型族、未被快照引用的 Hugging Face 文件和至少 30 天未写入且未发现关联的 KV 缓存目录。重复模型族仅表示名称相近，不能证明文件内容相同。以上结果只供复核。
- `prescriptions` 提供 Cargo、uv 和 pnpm 的配置片段。`potential_avoided_bytes` 是各工作树同类占用扣除最大一份后的估计上限。实际节省取决于依赖版本和卷的兼容性。工具不会写入配置文件。
- `stage` 与各 `layers` 给出 `allocated_bytes`、`reclaimable_bytes`、`protected_bytes` 和 `prescription_count`。各层还提供分类 `category`、风险级别 `tier` 和导航目标 `destination`。列表截断前计算汇总，仅覆盖扫描到的空间。该视图与既有 `summary` 存在重叠，不能相加。

`cleannest.local_models` 同样返回 `family_key`、`shield` 和 `read_only=true`。仅实时扫描附带 `cache_review`，读取持久化快照时该字段为 `null`。原有 `orphan_blob_count` 和 `orphan_blob_bytes` 仍只统计 Ollama 数据。

## Pro 令牌化协同工具（共 5 项）

除上述 17 项永久免费的只读工具外，`CleanNestMCP` 还注册了 **5 项 Pro 令牌化协同工具**（总计 **22 项工具**）。`CleanNestMCP` 进程本身仍**零链接 `CleanNestMutation`**，不直接写盘或发送进程信号；所有协同调用经 `~/Library/Application Support/CleanNest/ipc/autopilot.sock`（父目录 `0700` + `O_NOFOLLOW`，socket `0600`，单帧上限 `256 KiB`）转发给常驻 `CleanNest.app` Broker。

| 工具 | 注解 | 核心参数（零路径 / 零 PID） | 返回与安全不变量 |
| --- | --- | --- | --- |
| `cleannest.pro_discover_candidates` | `readOnlyHint=true` | `domains?: string[]`、`fresh?: boolean`、`limit?: 1…100` | 实时扫描并过滤跨 AI 保护白名单，签发 15 分钟短效 HMAC `candidate_token`（`^cand_[a-z0-9_]+_[0-9a-f]{24}$`），绑定 `(st_dev, st_ino, mtime_ns, allocated_bytes)` 或进程 5 元组，并附带 `tier`、`consequence`、`active_locks` 与语义线索 |
| `cleannest.pro_submit_plan` | `readOnlyHint=false` | `snapshot_id`、`goal_summary`、`actions: [{ candidate_token, execution_mode: now/defer_until_unlocked, rationale }]` | `rationale` 必填 10–280 字纯文本（剥离控制字符）。已显式预授权的 Tier 0 子域直接移入废纸篓（或遇锁转入延迟清理队列）；Tier 1 项强制弹出 CleanNest 原生审批卡并返回 `pending_user_confirmation` 与 `plan_id` |
| `cleannest.pro_plan_status` | `readOnlyHint=true` | `plan_id?: string`、`transaction_id?: string` | 非阻塞查询 Tier 1 用户审批结果、延迟清理队列等待状态、跳过/拒绝原因及 APFS 三口径对账收据（`trashed_allocated_bytes`、`immediate_apfs_free_delta_bytes`、`apfs_purgeable_and_snapshots_note`） |
| `cleannest.pro_undo_transaction` | `readOnlyHint=false` | `transaction_id`、`item_ids?: string[]` | 按事务号执行废纸篓原位还原（校验设备号与 inode），**永久免许可证校验**，任何时候均不因许可状态锁死用户回滚权 |
| `cleannest.pro_manage_preferences` | `readOnlyHint=false` | `action: list/add_protect_shield/raise_retention_days`、`target_token?`、`domain?`、`days?` | 读取或收紧跨 AI 共享本地保护白名单与保留天数；**单向只增不减铁律**：禁止通过 MCP 删除保护盾或降低保留期，移除保护仅可在 CleanNest GUI 内完成 |

### UDS + TN3127 签名校验与分层安全门禁

1. **内核签名信任边界**：`CleanNest.app` Broker 在 `accept()` 后立刻校验 `LOCAL_PEERCRED` / `LOCAL_PEERPID` / `LOCAL_PEERTOKEN`（要求同 UID 且通过 `SecCodeCheckValidity` 核验 `com.zone.cleannest.mcp` 与 Developer ID 团队签名），未签名脚本或第三方进程在首字节前即被拒绝。
2. **Tier 0 vs Tier 1 分级门禁**：
   - **Tier 0（静默安全域）**：涵盖可再生缓存、静置 `>= 24h` 无引用 MLX 死 KV、脱链孤儿模型分片、包管理器孤立死块（`pnpm` `st_nlink==1` / `uv` / Homebrew 已装包）、无锁 `code_sign_clone` 与 `PPID==1` 孤儿进程树；全部子域默认关闭，需用户在 GUI 显式开启预授权后才可免弹窗移入废纸篓（孤儿进程仅发送温和 `SIGTERM`）。
   - **Tier 1（人工把关域）**：休眠大模型权重、容器虚拟盘、模拟器运行时、卸载残留数据包、已结项 Worktree、冷会话与大软件等，强制弹出原生审批卡逐项展示个人 AI 撰写的完整 `rationale`、恢复承诺分区及「保留并永久记住」按钮。
3. **退出触发式延迟清理队列**：目标被浏览器或 IDE 占锁时，使用 `defer_until_unlocked` 自动入队（`0600` 持久化、7 天 TTL）；基于 `NSWorkspace` / `DispatchSource` 零轮询监听退出事件，等待 `1.5s` 复检 inode 与 `lsof == 0` 后再静默移入废纸篓并归入原 `transaction_id`。
4. **永久免锁回滚**：`cleannest.pro_undo_transaction` 与 CleanNest GUI 恢复账本永久免除许可证门槛，废纸篓清空前均可按事务原位还原。

## 协议兼容

服务支持 MCP `2026-07-28` 的 `server/discover` 和逐请求版本元数据，同时兼容仍采用 `initialize` 的 `2025-11-25`、`2025-06-18`、`2025-03-26` 与 `2024-11-05` 客户端，并按标准降级协商规则响应合法 `YYYY-MM-DD` 日期版本（早于 `2024-11-05` 回落至 `2024-11-05`，其余未精确命中日期回落至 `2025-11-25`）。旧版客户端在 `initialize.params` 中提供合法 `protocolVersion`、对象 `capabilities` 和含非空字符串 `name`、`version` 的 `clientInfo`，随后发送无 ID 的 `notifications/initialized`。新版客户端在每次请求的 `params._meta` 中提供 `"io.modelcontextprotocol/protocolVersion": "2026-07-28"`。无 ID 的通知不返回响应，也不调用工具。

每行接收一个 UTF-8 JSON-RPC 2.0 对象，不接受批量请求。请求 ID 使用字符串或绝对值不超过 9007199254740991 的整数。每行最多 1 MiB，最多嵌套 32 层。为避免浮点舍入，含小数点或指数的数字最多 15 个数字字符（包括指数）。重复键、尾逗号、非法 JSON 和超出解码限制的值返回 `-32700`。超长行排空至换行并返回一次 `-32600`，后续行独立处理。

无效请求返回 `-32600`，未知方法返回 `-32601`，无效参数或未知工具返回 `-32602`，缺少初始化或新版元数据返回 `-32002`，响应编码失败返回 `-32603`。`tools/call.params.name` 必填。工具参数对象内的未知字段、类型错误、越界值，以及本地数据不可用，会返回 `result.isError=true`，不回显原始参数或底层异常。`read_only` 列指工具能力，所有工具均在 `tools/list` 中通过上述四个注解声明边界，具体结果字段按工具区分。

## 配套只读 CLI

`version`、`status`、`ports`、`orphans`、`doctor`、`containers`、`advisor`、`ade` 和 `scan` 支持 `--json`。成功时退出码为 0，标准输出为一个 JSON 对象。除 `version` 和 `ade` 外，顶层包含 `schema_version=1` 与 `read_only=true`。`version` 保留 `product`、`version`、`build`、`read_only` 四个字段，`ade` 保留 `context_tax`、`automation_precheck`、`ci_workflows` 三个对象。`scan` 始终只读，`dry_run=true`。

`ports --port` 仅接受 1 至 65535 的十进制数字，也可用 `--port=N`。未知命令、未知或重复选项、越界值、多余位置参数以及混用帮助与执行选项，均以 64 退出，标准输出为空，标准错误不回显输入值。JSON 编码失败以 1 退出。`help` 仅提供文本帮助。

## 信任边界

- **17 项免费只读工具与 `cleannest` CLI**：严格只读，零写入、零进程终止、零设置修改。所有路径均脱敏为 `~`，`ade_context_tax` 仅返回计数与 frontmatter 元数据而非文件正文。
- **5 项 Pro 令牌化协同工具**：`CleanNestMCP` 进程仍不链接 `CleanNestMutation`，所有变更经 `0700`/`0600` 本地 Unix Domain Socket 与 TN3127 签名校验交付 `CleanNest.app` Broker，执行前强制过 5 重 Fail-Closed 校验（许可证、HMAC 令牌防重放与 15 分钟 TTL、跨 AI 保护白名单、实时 inode/进程 5 元组防 TOCTOU、`lsof`/Git dirty 预检）。
- 只应在你信任的本机客户端中启用。退出 CleanNest 不会自动结束由其他客户端启动的 MCP 子进程，生命周期由客户端管理。
