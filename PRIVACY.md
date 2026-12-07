# 隐私说明

最后更新：2026-12-07。

CleanNest 是本机 macOS 工具。当前开源版本没有账号系统、广告、遥测、崩溃上报或项目自建云服务。

## 读取什么

只有在对应功能需要时，CleanNest 才读取：

- 文件或目录的名称、路径、类型、大小和修改时间等元数据；
- 已安装 App 的 Bundle 信息及精确匹配的相关目录；
- CPU、内存、磁盘、电池、温度和进程等系统状态；没有可靠原生证据的指标保持为空；
- 用户明确选择的 MLX 服务程序与模型目录。
- 本地模型运行中心会临时读取模型相关进程的 PID、UID、启动时间、内存、监听地址、已建立 TCP 客户端的进程名/PID 和平台公开的模型短 ID；还会读取标准 LaunchAgents / LaunchDaemons 中的标签、程序、`KeepAlive`、`RunAtLoad`、载入/停用状态与文件身份。进程完整命令行和 plist 参数只在内存中用于分类，不显示、不保存；plist 环境变量不会读取。
- 下载与媒体检查读取名称、类型、大小、修改时间和文件身份。启用重复检测时，对大小相同且至少 1 MB 的本地普通文件先读取首尾各最多 64 KiB 计算临时筛选指纹，只有筛选一致的文件才流式读取完整字节并计算 SHA-256；不生成缩略图、不解析媒体格式、不上传或持久化任何指纹或哈希。
- 0.6.0 起，上述清理与磁盘遍历由 App 内嵌、独立签名的 `CleanNestScanner.xpc` 运行。App 与服务只通过本机 XPC 传送扫描设置、文件元数据结果和进度，不建立网络端口；连接结束后服务退出。
- 0.6.3 的 Agent 工作区扫描在 `~/.codex`、`~/.claude` 和 `~/Library/Application Support/Claude` 中只读取路径/名称、类型、分配块、逻辑大小、修改时间和文件身份元数据。它还会临时读取当前用户打开文件的 PID、进程名和路径，以保护活跃会话。不读取会话正文、代码、提示词、凭据或环境变量，不跟随符号链接。
- 只有在用户明确选择“创建备份并处理”后，GUI 专用恢复服务才会读取所选缓存、临时文件或日志的真实字节来创建本机 ZIP。内容不发送给 AI、MCP、网络或遥测。会话、索引、记忆、凭据、运行时和虚拟机没有此执行入口。
- 开发工具原生账本会运行 Git worktree、Docker 磁盘账本、Hugging Face 缓存、npm 缓存配置和 pip 缓存信息命令；输出只限当前内存界面与活动结果。Hugging Face 命令强制离线并关闭遥测；Git 仓库路径只在当前 App 进程内保存。
- LaunchAgent 深度体检只对 `~/Library/LaunchAgents` 直接子项执行 `lstat` 元数据检查（不跟随符号链接、不读取残余文件正文），通过 512 KiB 白名单读取器提取脚本路径等必要字段（跳过 `EnvironmentVariables` 并在释放前清零缓冲区），并运行固定 `/bin/launchctl list` 核对加载状态；不扩大废纸篓清理权限。
- ADE 上下文税雷达在单文件 1 MiB 上限内以流式字节块统计常驻 Agent 指令文件与技能 `SKILL.md` frontmatter 的字节数、行数及近似 Token 估算，仅保留技能展示名（frontmatter `name:`）与 12 位 SHA-256 哈希前缀，不留存或输出任何提示词/技能正文；Home 目录内技能符号链接解析仅限用户主目录作用域并跳过任何逃逸至主目录外部的软链，同时跳过 `.env`、`.ssh`、`.secrets`、`.gnupg`、`.aws` 及含 `vault` 的路径。
- 高频 Orca 自动化 `--precheck` 检测仅在主 App 与 `cleannest ade` CLI（不包含在 `CleanNestMCP` 内）中以固定只读路径 `/Applications/Orca.app/Contents/Resources/bin/orca` 并经严格代码签名校验后运行只读 `orca automations list --json`，在解码前于原始缓冲区原地擦除 `prompt` 等敏感字段并用 `memset_s` 清零，仅用于频率判断并生成纯文本模板，不修改任何自动化配置。
- 本地 CI 工作流审计仅在用户明确授权的本地工作区根内以有界遍历读取 `.github/workflows/*.yml|yaml` 结构特征（单文件上限 256 KiB，跳过 `env:` 值），不联网访问 GitHub；独立 CLI 与 MCP 进程不读取主 App 私有 `UserDefaults` 中的工作区列表，默认返回 `no_authorized_workspace`。
- `cleannest` CLI（9 项只读命令）与 `CleanNestMCP`（17 项只读工具）在跨进程输出时统一将本机用户主目录的所有路径变体脱敏为 `~`。

磁盘 AI 和清理 AI 不读取文件正文；上述本机重复检测是独立的确定性功能，文件字节和 SHA-256 都不会进入模型请求。完全磁盘访问会扩大 macOS 允许本 App 读取的范围，但不会改变 CleanNest 的扫描规则或自动产生删除动作。

## 保存在哪里

- 设置项由 macOS `UserDefaults` 保存，包括开发者模式、本机 AI 开关、回环服务地址以及用户选择的本地路径。
- 最近最多 100 条操作结果保存于用户 `Application Support/CleanNest/activity.json`。外部模型服务关闭记录只包含平台、PID 或守护标签、结果与时间，不保存模型 ID、监听地址、可执行参数或完整命令行。
- 每 60 秒系统指标保存于 `Application Support/CleanNest/metrics.sqlite3`（SQLite WAL），默认保留 30 天，可改为 7、30、90 或 365 天并随时清空。
- 最近一次磁盘分析的脱敏、元数据证据保存于 `disk-evidence.json`；最近一次清理候选的 token 化预览保存于 `cleanup-preview.json`。两者不包含文件正文。
- 增量扫描索引保存于 `disk-scan-cache.json`，最多记录 12 个根的哈希身份、条目相对身份、元数据签名、大小、数量和时间；不保存完整绝对路径或文件正文，可在磁盘浏览页清空。
- 清理决策中心的手动决定保存于 `disk-manual-decisions.json`，只记录条目的不可逆指纹、决定和更新时间，不保存完整路径或文件正文。恢复“跟随建议”会删除对应记录；旧记录不能覆盖后续扫描得出的更严格安全边界。
- 待审核/已启用/已暂停的学习规则、成功清理证据次数和模型评价保存于 `evolution-memory.json`。它只使用候选项类型、规范化名称和不可逆路径指纹，不保存候选项完整路径、文件正文或模型完整路径；可在“本机学习”页审计、暂停、撤销或清空。
- 模型与扫描结果不会上传到 CleanNest 服务器；项目不存在这样的服务器。
- 本地模型运行快照、客户端连接、诊断时间线和推导出的内网地址只存在于当前 App 内存，不写入活动记录、历史数据库或设置。
- Agent 工作区基线保存于 `Application Support/CleanNest/agent-workspace-observation.json`，只包含采样时间、`codex` / `claude` 及文件分类 ID 对应的分配块体积；不保存文件名、绝对路径、PID 或打开文件表。扫描不完整时不更新该基线。
- 用户确认过的 Agent 安全处置保存于 `Application Support/CleanNest/AgentRecovery/<操作 ID>`。其中 `backup.zip` 包含所选文件内容，`manifest.json` 包含原始绝对路径、精确文件身份、处理体积、状态和 APFS 前后余量；这些信息用于冲突安全恢复。目录权限设为当前用户 `0700`，但本项目不宣称能抵御已经取得当前用户权限的恶意软件。

活动记录可由用户导出为 JSON；其中可能包含操作项目的显示名称，公开分享前应自行检查。设置中的“恢复安全默认设置”只重置偏好并停止由 CleanNest 启动的模型，不会清除活动、学习规则、扫描索引、历史指标或 macOS 授权。

卸载 App 不一定自动移除上述偏好和本机记录。历史指标、活动、学习和扫描索引分别提供清除入口；其他 CleanNest 数据可在退出 App 后，从 `~/Library/Application Support/CleanNest` 删除。偏好由 macOS 管理，通常位于用户 Library 的 Preferences 范围。

## 网络访问

- 本机 AI 客户端只接受 `http://127.0.0.1:<端口>/v1`，使用临时会话，不保存 Cookie/凭据、不使用代理并拒绝 HTTP 重定向。
- 模型运行中心不会扫描局域网；它只检查本机监听进程、几个已支持平台的标准回环端口和用户明确配置的回环端点。发现通配监听时只用本机网卡地址解释可能的暴露范围，不向其他设备发请求。
- 更新检查默认开启，可在“设置 > 关于”关闭。App 启动后延迟检查，运行期间回到活跃或系统唤醒时按距上次尝试至少 24 小时再检查；App 完全退出后不在后台检查。CleanNest 通过临时、无 Cookie、无登录令牌的 HTTPS 会话按顺序请求只读元数据端点：`https://dl.cleannest.si/releases/latest.json` → `https://cleannest.si/releases/latest.json` → `https://api.github.com/repos/n9896027/CleanNest/releases/latest`（User-Agent 包含当前 App 版本）；请求过程仅暴露 IP 地址等常规网络元数据，不发送文件清单、扫描结果、本机模型信息或 CleanNest 历史记录。检查发现新版本才提醒，同一版本不重复自动弹窗。
- 自动检查只读取 Release 元数据，不下载安装包。用户在更新弹窗中再次确认后，App 才从经过主机与路径严格校验的官方镜像（`https://dl.cleannest.si/releases/download/...`）或官方 GitHub Releases 流式下载对应 PKG（支持同源与跨源 HTTP `206` Range 断点续传与重连退避），保存到用户 Caches 下的 `CleanNest/Updates`；只接受受信任的资产重定向地址，并核对精确文件字节数与 Manifest 提供的 SHA-256。随后本机运行 `pkgutil`（验证 `Developer ID Installer` 团队 `NC33STD88A`）、Apple `stapler` 和 Gatekeeper `spctl` 检查签名、公证票据与系统评估；全部通过后仍需用户点击“打开安装器”，并在 macOS 安装器中最终确认。CleanNest 不静默安装、不自动替换 App，校验失败没有绕过入口。此外，可选的在线规则包 `CleanNestAgentRules.zip`（上限 2 MB）采用相同只读容灾链路（`dl.cleannest.si` → `cleannest.si` → `github.com`）。
- CleanNest 不会自动下载 MLX 模型。你自行使用的模型仓库、Python 包管理器或本机服务有各自的条款。
- 内置 MCP 不联网，只通过本机标准输入/输出响应。启用后，你选择的 MCP 客户端可以读取上述有界指标和脱敏证据；CleanNest 无法控制该客户端之后如何处理数据。
- Agent 页的 Git、Docker、Hugging Face、npm 与 pip 检查不会访问软件仓库或下载内容。Docker 只连接本机 daemon；Hugging Face 设置离线与禁遥测环境变量。CleanNest 不控制用户另行启动的这些工具。

## 删除与进程操作

- 原生文件处理默认移入 macOS 废纸篓，是否清空由用户决定。
- 下载归档、个人媒体与重复副本永不自动勾选。个人文件执行前会复核设备号、文件号、大小和修改时间；重复副本还会重新计算候选与保留副本的完整 SHA-256，任一变化即停止。
- AI 结果不能勾选项目、执行命令、关闭进程或删除文件。
- Agent 工作区只允许用户手动选择静置缓存、临时文件和日志。执行前后两次核对文件身份与打开状态，先创建并校验本机 ZIP，之后才处理原文件；任何不完整扫描、候选变化、活跃状态未知、备份失败或跨卷事务都会停止。恢复遇到 Agent 后来新建的同名文件会拒绝覆盖。CleanNest 不结束 Codex/Claude 进程，也不直接改写会话索引。
- Git 与 Hugging Face 原生清理必须在执行前重新通过官方 dry-run；Hugging Face 被移除的未引用修订不进入 CleanNest ZIP，恢复方式是重新下载。Docker `system prune`、npm `cache clean --force` 与 pip `cache purge` 因缺少等价预演而不开放。
- 清理决策中心的“待清理复核”只建立本机复核状态，不会自动勾选或删除；受保护、高风险或要求在所属 App 内管理的条目不能被手动改成待清理。
- 本机学习只有经用户审核启用的规则才会调整后续候选项的显示顺序与解释标签；提案、成功清理记录和模型评价都不会自动选择、删除、下载模型或修改 App 源码。
- 关闭进程前会显示确认，并复核 PID、启动时间、当前用户与可执行文件；系统、关键进程、其他用户进程以及身份已变化的目标都会被拒绝。
- 外部模型服务会先显示客户端中断、未保存状态、局域网访问和自动重启等风险，只向复核通过的单个进程发送正常退出信号。正常退出超时后，必须再次勾选风险确认才会发送强制结束信号；CleanNest 不按名称批量结束，也不会删除模型、配置或日志。
- 若发现当前用户拥有的精确 LaunchAgent，CleanNest 可在另一次确认后调用系统 `launchctl disable` 与 `bootout`，阻止它重新拉起模型进程；操作前复核进程和 plist 文件身份，配置文件不会被编辑或删除，并可从 App 内重新启用。系统守护和其他用户守护只显示证据。

如发现实现与本文不一致，请按 [SECURITY.md](SECURITY.md) 私密报告可能的数据泄露，普通文案或界面问题可提交 Issue。
