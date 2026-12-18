# 架构与安全边界

## 主要层次

```text
SwiftUI 界面
    ↓ 用户明确操作
AppLifecyclePolicy：冷启动与各页面允许的工作负载
    ↓ 单槽任务、进入页面加载、离开页面取消/延迟释放
AppStore 状态与任务编排
    ├─ AgentWorkspacePresentationState：Agent 页独立发布域
    ├─ CleanNestScanner.xpc：可丢弃的独立文件扫描进程
    │       ↓ 版本化 JSON Data，只返回进度与完整结果
    │  CleanNestCore：扫描、解码、安全策略、进程复核、SQLite 指标
    ├─ CleanNestMutation：仅 GUI 链接的废纸篓移动、本地离线许可存储与温控客户端协调
    ├─ CleanNestThermalContract：共享的离线 CN1 验签、风扇钳位、恢复日志与 XPC 契约
    ├─ NativeSystemMonitor + NativeSystemSnapshotBuilder：原生系统状态与长期指标
    ├─ oMLX / mlx_lm.server：仅 127.0.0.1 的可选本机解释服务
            ↓ 严格 JSON 校验
       只读建议，不产生执行能力
    ├─ LocalModelRuntimeDiscovery：进程 + launchd + TCP 监听 + 平台 API 的只读运行证据
            ↓ 自有实例直接正常停止；外部实例先风险确认并复核精确身份
       SIGTERM 优先；精确用户 LaunchAgent 可确认后 disable + bootout，并可重新启用
    └─ CleanNestMCP：stdio only 的独立只读进程
            ↓ 只读打开本机快照与 SQLite WAL
       无 HTTP、无写工具、无文件正文、无风扇写入

macOS ServiceManagement
    ├─ CleanNestLoginItem：登录后以 --menubar-only 打开主 App
    └─ CleanNestThermalHelper：默认不注册、不随主 App 启动安装
            ↓ 用户在设置页激活离线凭证并明确点击安装后，SMAppService.daemon 按需拉起
       特权 Mach 服务；双向 NC33STD88A 代码签名校验 + daemon 侧独立 CN1 复验 + 崩溃恢复日志 + SMC 读回确认
```

正式发布包内共包含 **7 个独立签名可执行组件**：主应用 `CleanNest`、独立扫描服务 `CleanNestScanner.xpc`、登录项 `CleanNestLoginItem.app`、桌面小组件扩展 `CleanNestWidgets.appex`、只读命令行工具 `Helpers/cleannest`、只读 MCP 服务 `MacOS/CleanNestMCP` 与按需特权温控助手 `Helpers/CleanNestThermalHelper`（本地无双端 Provisioning Profile 的 ad-hoc 构建会跳过 `CleanNestWidgets.appex` 注入）。

- `Sources/CleanNest`：窗口、视图、App 生命周期、本机 MLX 进程管理和用户操作编排。
- `Sources/CleanNestCore`：不依赖 SwiftUI 的模型、扫描器、命令运行器、JSON 解码、热功耗遥测/曲线/护航状态机、AI 协议和安全策略。ADE 上下文税、本地 CI 工作流审计与 Orca 自动化 `--precheck` 检测属于主 App 与只读 CLI 直接调用的只读 Core 元数据扫描，不经 `CleanNestScanner.xpc`。
- `Sources/CleanNestThermalContract`：主 App 与特权温控助手共享的零副作用契约层，包含离线 `CN1` Ed25519 验签（严格 RFC 8259）、硬件风扇范围钳位、`ThermalRecoveryJournal` 崩溃恢复日志、`SMCFanControl` 读回确认状态机与 XPC 请求/响应模型。只读 CLI 与 MCP 绝不链接此模块。
- `Sources/CleanNestMutation`：原子、排他的 App 废纸篓移动实现、本地离线许可存储与 `ThermalControlCoordinator` / `ThermalHelperClient`；只由 GUI 与测试链接，只读 CLI 与 MCP 不依赖该模块。
- `Sources/CleanNestThermalHelper`：嵌入 `Contents/Helpers/CleanNestThermalHelper`（配 `Contents/Library/LaunchDaemons/com.zone.cleannest.thermal-helper.plist`）的按需特权守护进程，默认不注册，仅在有风扇机型由用户主动安装后提供受限 SMC 风扇调速与自动交还。
- `Sources/CleanNestSelfTest`：跨模块集成自检，包括进程树终止和协议绕过回归。
- `Sources/CleanNestMCP`：换行分隔 JSON-RPC 的 stdio 入口；协议和工具实现位于 Core。
- `Sources/CleanNestLoginItem`：嵌入 `Contents/Library/LoginItems` 的极小登录项；只负责静默打开主 App，不采样、不持有文件权限。
- `Sources/CleanNestScanner`：嵌入 `Contents/XPCServices` 并独立签名的扫描服务；只接受内部版本化扫描协议，没有删除、进程控制或网络能力。
- `Tests/CleanNestCoreTests`：可定位的确定性单元测试。
- `build.sh`：编译、生成图标、原子组装 App Bundle、签名并验证指定要求。

## 页面生命周期与内存边界（0.7.0）

1. 冷启动只允许菜单栏原生监测、指标存储准备和用户启用的本地模型运行时发现；不会加载指标图表、进程列表、模型目录、完全磁盘访问探测或 Agent 文件级结果。
2. `RootView` 以当前侧栏页面驱动 `AppLifecyclePolicy`。清理、卸载和磁盘页才探测文件访问；系统状态页才加载历史与进程；Agent 页才启动 XPC 遍历和原生开发工具账本；模型/设置页才读取模型目录。
3. Agent 约 20 项高频状态位于独立 `AgentWorkspacePresentationState`，扫描进度不会触发无关页面与菜单栏的 `AppStore.objectWillChange`。冷启动只读取不含路径和动作能力的 `AgentWorkspaceSummary`。
4. 菜单栏、指标、模型运行时和 Agent 监测都使用单一可取消 Task 槽；重新开始前取消旧任务。Agent 监测还要求 App 处于前台且 Agent 页仍为当前页面。
5. 离开 Agent 或系统状态页 15 秒后释放文件级快照、依赖图、开发工具预览、进程列表和图表点；聚合摘要、持久化历史和恢复记录不被删除。
6. `MemoryBudgetCapture` 只在显式测试环境变量存在时运行，以 `task_vm_info.phys_footprint` 记录冷启动、全页巡游和真实 Agent 场景；普通 App 启动不创建报告或自动巡页。

## 任务优先信息架构（0.7.1）

1. 总览任务队列只由已有确定性状态派生：磁盘/内存状态、清理扫描、活动失败和实测文件访问。任务按钮只导航、打开详情或运行已有只读扫描，不会因排序而新增自动执行。
2. `CleanNestSettingsSection` 把设置分为七个页级状态。`AppLifecyclePolicy` 只为当前分栏启动必要工作：扫描与隐私运行文件访问实测，本机 AI 运行模型目录、运行时发现和回环健康探测；其他分栏不启动这些工作。
3. 活动明细保存在 `activity.json`，独立累计成果保存在 `activity-lifetime-totals.json`。新的完成/部分完成记录同时追加累计；清空明细只删除前者，累计归零有单独确认入口。首次升级时如果累计文件不存在，仅从现有活动明细重建一次。
4. 可点击卡使用按钮角色、可执行动作和完整语义标签；状态与统计元素合并子元素并以“只读”开头。总览最近结果通过稳定活动 ID 进入对应详情，不依赖列表位置或文本匹配。

## 清理工作台与证据闭环（0.7.2）

1. 每次清理请求都生成 `CleanupScanSession`，同时保存开始/完成时间、耗时、根目录检查结果、有界遍历跳过计数、原始候选类别和证据时间。根目录只保存脱敏显示路径；缺失、不可读、普通文件或符号链接根不会进入枚举。
2. 标准缓存规则与下载/媒体扫描分别收集根和遍历证据，`ScannerWorker` 只在两段都完成后合并为一次可传输响应。取消或 XPC 失败不会发布半份新会话。
3. `CleanupSelectionPolicy` 的全选、清空和反选只作用于明确传入的候选 ID；安装包、归档、截图、媒体与重复项初始不选。处理篮展示候选体积、清空废纸篓后的理论容量、恢复方式和执行前重验数量，不把候选体积写成已释放空间。
4. 个人文件仍通过专用安全通道移入废纸篓。重复候选在执行前重新读取候选与保留副本身份并流式计算两端完整 SHA-256；任何一端变化都拒绝该项。
5. 清理活动的 `CleanupActivityResult` 分别持久化候选体积、成功移入废纸篓体积和操作前后即时 APFS 可用空间差值。差值只是当次观测，不把废纸篓内文件体积或理论容量冒充为已经回收。
6. 磁盘浏览启动根独立固定为启动卷 `/`，卷名由 `FileManager` 读取；“主目录”只作为显式快捷入口，进入页面不会自动开始全盘扫描。

## 应用卸载依赖图与失败关闭状态机（0.7.3）

1. `ApplicationDependencyGraphBuilder` 先绑定扫描到的 App 路径、设备号、文件号、所有者、目录类型和修改时间，再读取 Bundle ID、Security.framework 严格签名结果、Team ID、App Group entitlement 与 Launch Services 注册路径。任一证据缺失只会降低结论，不会用显示名称补成强归属。
2. 依赖节点按 App 所有、共享组、系统管理和无法证明四类建图。只有精确 Bundle ID/精确名称证据且归属为 App 所有的独立文件可进入“本体成功后处理”；内嵌登录项与扩展随 App 本体进入废纸篓；共享组、launchd 配置、系统容器和模糊匹配保持只读。
3. `ApplicationUninstallSession` 固定为请求退出、身份重验、系统认证、确认本体废纸篓位置、处理相关文件、最终复核六步。相关文件执行器同时要求：本体结果成功、存在系统返回的废纸篓 URL、节点动作允许、路径仍在允许根内、稳定身份未变化。
4. 用户取消、认证拒绝、Finder 自动化拒绝、目标变化、系统未返回废纸篓位置或本体移动失败时，相关文件阶段一律跳过，变更数为零。成功与失败相关项分别记录；失败项保持原位，可在再次重验后重试。
5. 恢复位置来自 `FileManager.trashItem` 或受约束工作区回收器的实际返回值，不根据文件名猜测废纸篓路径。扫描 XPC 和只读 MCP 不获得应用卸载能力。

## APFS 总账、文件归类与可靠增长（0.7.4）

1. `DiskVolumeSnapshot` 通过 Foundation 卷资源键读取总容量、普通可用容量和重要用途可用容量。`DiskCapacityReconciliation` 只在所选根等于卷根时计算“APFS 已用 - 已归类文件”的账面差额；扫描普通文件夹时不会拿文件夹大小与整卷制造虚假缺口。
2. `FileTree.metrics` 在分配块求和之外返回 `FileTreeTraversalEvidence`。普通扫描每个顶层项目最多 500,000 项，深度刷新不设条目上限；两者都使用物理遍历、不跟随符号链接并停留在当前文件系统。根目录枚举包含隐藏项目。
3. `DiskScanCoverage` 聚合顶层枚举错误、已访问项、普通文件、隐藏顶层项、不可读项、符号链接、跨卷入口、触顶子树和完整度未知的旧缓存。任何缺口都会在总账卡、扫描状态和对应目录行显示，不能再标为“完整结果”。
4. APFS 总账与文件求和不是同一会计口径。快照、Preboot/Recovery/VM 等同容器卷、系统保留、不可读目录和条目上限可能让 APFS 已用更大；克隆、硬链接与 firmlink 也可能让路径分配块求和重叠。差额只解释，不生成清理能力。
5. `DiskEvidenceHistoryStore` 按根路径 SHA-256 身份最多保存 12 个根、每根最近两份完成聚合。只有没有条目上限、读取错误或未知旧缓存的快照可成为增长基线；取消、XPC 崩溃、根变化或不完整扫描不会覆盖可靠基线。
6. 磁盘证据中的可能所属值只有满足 Bundle ID 字符边界并被 Launch Services 精确解析到已安装 App 时，界面才提供“在所属 App 管理”。无法确认时继续只读。

## 扫描与解释数据流

1. 用户选择功能或目录。
2. App 根据路径和完全磁盘访问探测决定是否允许遍历，然后才通过 XPC 发送有界请求。
3. 磁盘浏览和 Agent 工作区均由独立扫描服务运行原生分析器；主 App 不在自身进程内遍历 Agent 目录。磁盘浏览先枚举当前层级，并在每个顶层项目完成后发布部分结果。
4. 15 分钟内仅在有界元数据签名一致时复用缓存；签名包含当前项目和有限直接子项的类型、符号链接、大小与修改时间。深度刷新可绕过缓存。
5. 完整磁盘结果生成有界的文件类型、年龄、来源、用途、可恢复性与增长证据，并用 Treemap 与决策中心展示。
6. 用户可在决策中心把条目标记为待清理复核、保留或稍后处理；决定以条目不可逆指纹保存在本机。只有确定性引擎已经判为可复核且非高风险的条目，才允许标记为待清理复核；决定本身不产生选择或删除能力。
7. 用户主动请求 AI 时，客户端构造脱敏、限量、token 化快照。
8. 回环模型返回严格 JSON；客户端验证完整字段、token、枚举、大小和语义边界。
9. UI 展示经本机规则校正后的说明。模型没有执行通道。

增量索引最多保存 12 个根的哈希身份、条目相对身份、签名、大小和计数，不保存完整绝对路径或文件正文。只有扫描与证据两阶段都完成时，App 才会同时替换报告与完成元数据。取消、XPC 中断或服务崩溃会保留上一次完整结果；App 不会回退到主进程扫描。客户端关闭连接后，扫描服务主动退出，下次扫描由 macOS 重新启动。

## Agent 工作区数据流（0.7.8）

1. 主 App 从内置目录或已验证的同签名者规则包取得 `AgentRuleCatalog`；扫描协议 v5 把这份值类型规则送入独立 XPC，并要求清理响应携带完整扫描会话和磁盘覆盖证据。XPC 只在通过路径边界验证的根下使用 `FTS_PHYSICAL` 读取文件类型、分配块、逻辑大小、修改时间和设备/文件号；不跟随符号链接，不打开会话正文、代码或凭据内容。
2. 扫描前用当前用户的 `lsof` 打开文件表定位活跃文件；即使未在表内，近 15 分钟仍有写入的文件也会锁定。打开文件探测失败时明确降级，不会把未知活跃状态冒充为安全。
3. 扫描最多处理每个 Agent 600,000 个目录项。读取失败、取消或达到上限的分组标记为不完整，其预览体积强制为零；上一次完整界面结果和基线保留。
4. 首页请求所有适配器的聚合账本，但显式关闭逐文件执行令牌。它只显示总量、相对上次变化、活跃保护和异常；用户进入某一 Agent 后，XPC 才只扫描该供应方并为允许类别生成文件级明细。详情结果合并回聚合快照，其他 Agent 始终保持无令牌摘要。
5. App 只在整次聚合结果完整时写入 `agent-workspace-observation.json`，其中仅有时间、Agent/分类 ID 与分配块体积，没有绝对路径；单 Agent 详情扫描永不覆盖全局增长基线。同时写入更小的 `agent-workspace-summary.json`，后者只含供应方聚合数量、体积、活跃项数和摘要文字。
6. 扫描器只为二进制硬编码支持的 Codex/Claude 缓存、临时文件和日志中的静置普通文件生成有界执行令牌；令牌绑定供应方、分类、路径、设备号、文件号、所有者、逻辑/分配大小与纳秒级修改时间。外部规则、新 Agent、会话、索引、记忆、凭据、运行时和虚拟机没有执行令牌。
7. 用户手动选择后，GUI 专用 `CleanNestMutation` 再读取打开文件表并复核全部身份。它在同一数据卷的 `Application Support/CleanNest/AgentRecovery` 建立权限为 `0700` 的事务目录，以硬链接作为无复制备份源，使用固定参数调用系统 `ditto` 创建 ZIP，并要求 `unzip -tqq` CRC 校验成功。
8. 备份完成后再次复核打开状态与身份，才以排他原子重命名把原件移入事务区；部分失败会反向回滚。完整压缩包成立后才释放事务原件，并保存含原路径的本机恢复清单。恢复不会覆盖 Agent 后来重建的同名文件。
9. 操作记录分别保存 Agent 目录减少量、压缩包分配块和前后文件系统可用空间；只把正向 APFS 实测差值计入累计空间成果。扫描 XPC 与只读 MCP 不链接 `CleanNestMutation`。
10. 开发工具账本是独立入口，只调用供应方原生接口：Git/Hugging Face 必须先 dry-run，Docker/npm/pip 在没有等价预演时只读。Hugging Face 检查强制离线并关闭遥测。
11. 运行关系图在主 App 内有界读取当前用户进程、`launchctl list`、已安装 App 元数据与 TCP 套接字。Agent/应用/数据/进程/守护边按精确身份建立；Agent 到模型的边只有在该 Agent PID 到模型监听端口存在 `ESTABLISHED` TCP 连接时成立。模型仅运行或端口字符串相同不会生成推断边。

## 下载、媒体与重复文件数据流

1. 用户在“清理空间”启动扫描后，主 App 建立独立 XPC 会话；服务内的 `DownloadMediaScanner` 有界枚举下载、桌面、文稿、图片、影片与音乐，并跳过隐藏项、符号链接、包内容和未完整下载的云端占位文件。
2. 下载目录中的安装介质与压缩档按扩展名分类；ZIP 只读取末尾有限字节中的中央目录，不解压文件。图片、影片与音频只有同时超过体积和 14 天未修改门槛时才成为手动复核候选。
3. 重复检测先按逻辑大小分组，再用首尾各 64 KiB 的临时指纹排除明显不同的文件；只有局部指纹一致时才使用可复用 POSIX 缓冲区流式计算完整 SHA-256。局部指纹永远不作为重复证据；哈希和文件内容只存在于当前扫描内存，不进入 AI、历史记录或索引。
4. 每个重复组按稳定的目录优先级、深度、修改时间和路径选定一份保留副本；其他副本携带候选、保留副本和摘要证据，但仍不自动勾选。
5. 执行时使用个人文件专用安全通道，核对允许根、普通文件身份和扫描证据。重复副本会重新计算两端完整 SHA-256；任何移动、替换或内容变化都会拒绝该项。
6. 成功项仅由系统移入废纸篓。界面展示的是候选体积，实际 APFS 释放空间只有在用户之后清空废纸篓才能确定。

## 本机学习数据流

1. 用户提出“以后优先清理 / 保留”，或一次安全清理成功时，只生成或加强待审核提案；不会立即影响排序。
2. `EvolutionMemory` 将候选项类型、规范化名称与路径的不可逆指纹作为稳定键，不写入候选项完整路径；模型 ID 同样只保存不可逆的稳定哈希。
3. 展示层按“类型 + 位置级别 + 风险 + 时间段 + 建议方向”把文件级提案投影为有界规则簇；一万条同类历史仍只产生一条同步 SwiftUI 行，示例名称最多显示三项。
4. 用户可对规则簇批量审核、试用 7 天、暂停或撤销。试用到期会自动暂停；过期记录只有在用户点击清理后才移除。
5. 学习页将已启用规则应用到当前扫描结果的同类排序，显示命中数、实际移动数、前移复核数和后移保留数；没有当前扫描时明确等待下次验证。
6. 成功移到废纸篓只增加证据次数，永远不能覆盖明确的保留判断，也不能自动启用规则。
7. 记忆不会改变勾选状态、安全策略或执行能力；用户可审计事件并清空整个记忆文件。

## 本机状态数据流

CleanNest 有两条相互独立的状态链路：

1. `NativeSystemMonitor` 按用户选定的 1/2/5/10 秒频率，从 Mach、`getifaddrs`、启动卷容量、IOBlockStorageDriver、IOAccelerator、IOPowerSources 和只读 AppleSMC 获取短期样本，驱动顶部菜单栏与系统状态页的实时仪表。高频样本通过独立 `CurrentValueSubject` 发送，只有总览、系统状态、菜单设置与菜单弹窗订阅；它不再触发整个 `AppStore`，因此磁盘/Agent 等长列表不会每 2 秒重排。这条链路只在内存中保留最近 90 个样本，退出 App 即停止。
2. `NativeSystemSnapshotBuilder` 将原生监测样本、原生内存与电源探测和真实进程计数合并为单次 `SystemSnapshot`；没有可靠证据的健康评分、缓存、交换空间或传感器字段保持为空。App 运行时每 60 秒写入 `metrics.sqlite3`，默认保留 30 天，用于长期趋势，不调用任何外部清理引擎。

`NativeAlertThresholds` 是菜单栏、弹出面板和系统状态页的唯一异常判断来源。温度、磁盘剩余、低电量和风扇相对负载使用可调保守阈值；内存使用 macOS 压力等级；CPU/GPU/网络利用率始终只表示工作量。`SystemAlertTimeline` 最多原子保存 200 条异常、峰值与恢复到权限受限的本机 Application Support，采样空档超过 5 分钟会结束上一段，避免把睡眠或退出时间算入持续异常。

菜单栏先以完整字符串测量每项宽度，再应用异常优先预算；空间不足时移除普通状态项但保留在弹出面板，不通过省略号或固定 70 pt 裁切数值。显示器参数变化会重新计算预算。风扇只有在 AppleSMC 返回该机型相对最大转速，或温度/系统热状态异常时才告警；原始 RPM 不跨机型比较。

温度、GPU 和风扇计数只在系统返回有效值时显示，缺失保持为空，不伪造为零。AppleSMC 适配层不包含任何写方法，因此不能改变风扇模式或转速。MCP 只读打开历史 WAL 数据库，不创建表、不修剪数据。详见 [METRICS.md](METRICS.md) 与 [MCP.md](MCP.md)。

## 维护诊断数据流（0.7.6）

1. 用户先选择具体症状；`MaintenanceDiagnosticPolicy` 不读取窗口内容，而是对 Quick Look 运行只读能力查询，或用当前用户的精确进程名确认 Finder、Dock、SystemUIServer 是否存在。
2. 预检只有“未发现基础异常”“发现可验证异常”“无法确认”三种状态。进程存在不能证明 UI 响应，Quick Look 基础接口可用也不能证明某个文件预览未过期，这些限制直接写入证据。
3. 用户查看影响并确认后，App 会再次预检以避免使用旧状态，再执行固定参数的 `/usr/bin/qlmanage -r cache` 或 `/usr/bin/killall <精确服务名>`。没有动态命令、shell、`sudo`、日志清空、权限修改或文件删除。
4. Finder、Dock 和菜单栏任务要求出现不属于执行前集合的新 PID 才写成“服务已验证恢复”；Quick Look 只在命令成功且基础接口重新响应时写成“基础复核通过”。命令成功、复核不确定和未恢复是不同结果。
5. 最近 40 条 `MaintenanceRunRecord` 原子保存在 `maintenance-history.json`，只含动作、时间、状态、界面服务 PID 和说明。活动记录保存同一结论，不将命令退出码冒充用户可见问题已修好。

## 本地模型运行数据流（0.7.7）

1. `LocalModelRuntimeDiscovery` 按 10–60 秒自适应间隔从系统 `ps` 与 `lsof` 读取进程 UID、RSS、启动时间、TCP 监听与已建立连接：用户停留在模型页时最快，App 非活跃、菜单栏模型状态关闭或没有运行实例时自动降频。同时经共享 `LaunchdServiceListParser` 解析 `launchctl list` / `print-disabled`，并经 `LaunchdPlistAllowlistReader`（上限 512 KiB，UTF-8 XML 与 `bplist00` 字节级解析，绝不回退 `PropertyListSerialization`）读取标准 LaunchAgents / LaunchDaemons 的白名单字段：仅提取标签、程序、`ProgramArguments`（按策略限制条数与单条字节上限）、`RunAtLoad`、`KeepAlive`（空字典 `{}` 归为 `false`）与停用标记；`EnvironmentVariables` 与所有非白名单键按结构跳过不解码、仅记录存在布尔标记，读取缓冲退出前以 `memset_s` 原地清零，任何 DTO、日志、缓存、XPC 载荷、MCP 或 CLI 输出均不含环境变量内容。完整命令行和 plist 参数只在本次内存分类中使用，不进入公开模型或持久化。
2. 发现层仅探测 oMLX、MLX-LM、Ollama、LM Studio、llama.cpp 的标准回环端口、已识别进程端口和用户明确配置的回环端点，不扫描局域网。
3. OpenAI 兼容平台读取 `/v1/models`，Ollama 读取 `/api/tags` 与 `/api/ps`。只有 API 返回可用短 ID 才标记健康，仅有 PID/端口时保持待确认。
4. 发现层按 launchd 当前 PID 把模型进程与守护标签交叉对齐；未运行但仍有 plist 的模型守护也以“未运行 / 已停用”实例显示，避免停用后入口消失。
5. `AppStore` 把发现到的 PID 与 `LocalModelOwnedRuntime` 当前 `Process` 身份精确对齐；自有实例一致时可直接正常终止。普通外部实例只在具备足够身份时提供带省略号的风险确认入口。
6. 外部实例确认后必须强制重新发现，并把原快照、刷新快照和即时进程快照的 PID、启动时间、当前用户与可执行文件交叉复核；任一身份变化都拒绝操作。先发送 SIGTERM，3 秒仍存活时才允许用户二次勾选后发送 SIGKILL，不按名称批量结束。
7. 守护停用是独立提交链：再次复核模型进程、标签、`gui/<uid>` 作用域、当前用户所有权、标准用户 LaunchAgents 目录，以及 plist 的设备号/文件号；通过后才用参数数组调用 `launchctl disable` 与 `bootout`。不编辑/删除 plist；重新启用先复核同一文件，再调用 `enable` 与 `bootstrap`。
8. `LocalModelPlatformAdapterRegistry` 以可测试描述符选择进程标记、默认端口和 API 风格；最终快照按“平台 → 服务 → 模型短 ID → 已建立客户端连接 → 守护”分组。只有 TCP `ESTABLISHED` 证据才声称客户端实连。
9. 控制权限固定为 CleanNest 自启、当前用户进程、当前用户 LaunchAgent 和受保护只读。启动前重新发现端口；外部关闭仍重验 UID、PID、启动时间、可执行文件和守护文件身份。
10. 运行快照、客户端连接、监听地址和推导的内网地址只保留在内存，驱动侧边栏运行中心和独立 `MODEL` 菜单栏状态；运行诊断时间线也只在本次 App 运行中保留，不持久化模型 ID、地址或命令。
11. App 在 macOS 睡眠前不停止任何模型；唤醒后立即重新核对进程、端口、客户端、API 和守护，并记录 PID 替换、模型列表变化或启动失败，不把唤醒后旧快照当成当前事实。

## LaunchAgent 深度体检、ADE 效率审计与热冷缓存分层数据流（0.15.1）

为满足只读可信与零秘密驻留边界，0.15.1 新增与扩展的 Core 组件均遵守六条硬不变量：**I1（纯只读不写盘）**、**I2（原始缓冲原地清零与白名单零秘密驻留）**、**I3（硬编码 `PrivacyPathDenylist` 路径黑名单，含最多 32 跳符号链接追踪与失败关闭）**、**I4（不扩大任何废纸篓清理资格或进程终止资格）**、**I5（证据不跨级，`uncertain` 发现不参与汇总字节数与确定建议）**、**I6（活跃保护不放松，新增休眠冷判定仅叠加在打开文件索引、Git dirty、Worktree、身份复核与执行前活动预检之后）**。

1. **隐私底座与解析器收敛（`PrivacyPathDenylist`、`LaunchdPlistAllowlistReader`、`LaunchdServiceListParser`）**：统一替代 LaunchAgent plist 的全字典解析；`LocalModelSupervisor` 与 `MacDevDoctor` 均受 512 KiB 单文件上限、`O_NOFOLLOW | O_NONBLOCK` 常规文件校验与空 `KeepAlive: {}` 归 `false` 语义约束；`strtod_l` 固定 POSIX C locale，XML 开口标签严格校验标签名后分隔字节。
2. **`LaunchAgentDeepAuditor`（主 App / CLI `doctor` / MCP `cleannest.dev_doctor`）**：复用已扫描的 `LaunchAgentAuditEntry`、模型守护与存储账本，仅运行固定 `/bin/launchctl list`（3 秒超时、1 MiB 输出上限、`posix_spawn` + 同锁 `waitpid`/`kill` + `proc_pidinfo` 身份核验），对 `~/Library/LaunchAgents` 直接子项执行 `lstat`（不跟随软链、不打开残余文件正文），产出四类只读发现且不改变既有 `healthScore` 与 `canSafelyMoveToTrash`。对外 JSON 经 `launch_agent_deep_audit` 字段脱敏输出，仅计入 `verified` 冷权重字节。
3. **`ADEContextTaxScanner`（主 App / CLI `ade` / MCP `cleannest.ade_context_tax`）**：经唯一文件打开入口 `ADEBoundedFileReader`（`O_NOFOLLOW | O_NONBLOCK`、`fstat` `(st_dev, st_ino)` 核验、64 KiB 分块流式计数并在退出前 `memset_s` 清零）统计常驻提示词（单文件上限 1 MiB）与 4 个技能根的 `SKILL.md` frontmatter（探测上限 16 KiB）及 12 位 SHA-256 漂移前缀，产出字节与近似 Token 估算（`ascii_div4_plus_non_ascii_scalars`），不留存正文。
4. **`AutomationPrecheckAdvisor`（仅主 App 与 `cleannest ade` CLI，严禁接入 MCP）**：固定路径 `/Applications/Orca.app/Contents/Resources/bin/orca`，逐级 `openat(O_NOFOLLOW)` 核验所有权与权限并用 `SecStaticCodeCheckValidity` 校验严格签名与密封资源，3 秒超时 / 1 MiB 输出上限；读取进入 `SecureByteAccumulator` 后先由 `JSONByteRedactor` 原地词法擦除 `prompt` 等敏感字段再解码并 `memset_s` 释放。该模块只生成纯文本状态指纹 `--precheck` 脚本模板供用户审阅，不修改自动化配置，不得将模板输出表述为“已配置预检”。
5. **`CIWorkflowAuditor`（主 App / CLI `ade` / MCP `cleannest.ci_workflow_audit`）**：仅遍历用户明确授权的本地工作区根（深度上限 4、目录上限 2,000、仓库上限 200、单仓 workflow 上限 50、单文件上限 256 KiB），流式结构扫描 `.github/workflows/*.yml|yaml` 时跳过 `env:` 值、对 YAML 锚点/模糊语法 fail-closed 标 `uncertain`，不联网访问 GitHub。因用户授权工作区根仅保存在主 App 的 `UserDefaults.standard` 私有域，独立 `CleanNestCLI`（9 命令）与 `CleanNestMCP`（17 只读工具）进程默认传入空根列表返回 `no_authorized_workspace`，不为此新建持久化文件。
6. **项目构建产物热冷分层（`ProjectArtifactScanner` / `ScannerWorker` / `SpaceSavingAdvisor`）**：在既有 `CleanNestScanner.xpc` 扫描链路中追加只读 `/usr/bin/git` 探针（固定参数数组、`-c core.fsmonitor=false -c core.hooksPath=/dev/null --no-optional-locks`、2 秒超时、不联网），将产物按 `.hot`（热仓受保护只读通知，不进入 `CleanupCandidate`）、`.dormant`（休眠冷缓存，默认不预选、`isRecommended == false`、不计入 `safeImmediateBytes`、仅进入人工复核并在移入废纸篓前实时复核 Git 与打开文件状态）与 `.unknown`（不可勾选、仅供查看）严格隔离。

## GUI 启动参数防呆守卫与活跃本地模型运行态关联（0.15.2）

1. **GUI 主入口前移式 CLI 参数白名单拦截（`GUILaunchArgumentGuard` & `CleanNestApp`）**：在 `CleanNestApp` 进入 AppKit / SwiftUI 事件循环之前执行纯函数、无副作用的命令行参数预检，与 `CleanNestCLIParser.supportedVerbs` 共享单一 CLI 动词真相源，并覆盖 `--help` / `-h` / `--version` / `-v` / `--json` 常用 CLI 标志。命中 CLI 动词或标志时立即向 `stderr` 输出明确报错与 `/Applications/CleanNest.app/Contents/Helpers/cleannest` 指路示例，以退出码 `64`（`EX_USAGE`）快速终止且 `stdout` 保持为空；空参数、`--menubar-only`、`-psn_*` 及 `-AppleLanguages` 等 Cocoa 单横线键值选项全部放行。只读 CLI（`Helpers/cleannest`）与只读 MCP（`MacOS/CleanNestMCP`）继续保持独立二进制边界，编译期与链接期均不链接 `CleanNestMutation`。
2. **活跃本地推理模型运行态关联（`ActiveLocalModelMatcher`、`LocalModelRuntimeDiscovery`、`LocalModelStorageInspector` & `SpaceSavingAdvisor`）**：
   - 将活跃运行态发现（支持 MLX Serve、oMLX、MLX-LM、Ollama、LM Studio、llama.cpp 与 OpenAI 兼容服务）收敛为单一真相源，统一贯通 GUI 空间顾问（`AppStore+SpaceAdvisor`）、只读 CLI（`cleannest advisor`）与只读 MCP（`cleannest.space_advisor_report`、`cleannest.local_models`）。
   - 仅将处于活跃运行态（`.runningHealthy` / `.runningUnverified`）的模型实例纳入排除；已停止或失败的运行态不会抑制休眠模型体积核算。
   - 匹配器同时采用符号链接规范化后的严格路径组件边界、集合根及祖先目录保护（如 `~/Models/MLX`、`~/.cache/huggingface/hub` 等集合目录本身永不匹配单个子模型）、规范化精确模型标识等值比较（拒绝裸 `hasPrefix` 或子串匹配，防止相似前缀与兄弟量化版本被误排除）以及跨引擎存储源隔离（Ollama 与文件型本地模型互不跨引擎误锁）。

## 按需特权温控助手与离线 `CN1` 授权边界（0.16.0）

1. **按需注册与无风扇 Fail-Closed**：`CleanNestThermalHelper`（`com.zone.cleannest.thermal-helper`）通过 `SMAppService.daemon` 按需注册，默认不安装、不随主 App 冷启动激活。无风扇机型（`FNum == 0`）在 UI、协调器与助手三层全面隐藏并拒绝一切转速写入和安装操作，仅保留只读热功耗监测与既有助手的卸载/交还能力。
2. **双向 `NC33STD88A` 代码签名与最小权限**：正式发布构建中，主 App 与 `CleanNestThermalHelper` 在建立 XPC 会话前互相校验 Apple 锚链、Bundle Identifier 与 Team ID `NC33STD88A`，拒绝缺少团队、其他签名身份或仅按标识符放行的连接；`CleanNestThermalHelper` 自身不附带多余 entitlements，且内嵌 `__info_plist` 与 `LaunchDaemon` 声明由 `scripts/check-thermal-helper-bundle.sh` 统一校验。
3. **离线 `CN1` Ed25519 双端验签**：`CN1` 凭证在本地完成 Ed25519 验签（严格 RFC 8259，拒绝重复键、非规范整数与未知时间/吊销字段），不发起任何网络请求；除主 App 校验外，`CleanNestThermalHelper` 在每次受理 `apply` / `renew` 写请求前独立复验携带的 `CN1` 凭证，客户端绕过无法驱动 SMC 写入。交还系统温控（`handBack`）与卸载助手始终无条件放行，不依赖许可状态。
4. **`ThermalRecoveryJournal` 崩溃重启恢复与 SMC 读回确认**：
   - `LaunchDaemon` 声明 `KeepAlive.SuccessfulExit = false`，写入任何手动风扇转速前先将待恢复记录原子落盘至 `ThermalRecoveryJournal`；若助手或宿主进程异常崩溃并由 `launchd` 拉起，启动初始化阶段立刻读取恢复日志并将全部风扇交回系统自动控制，确认完成后清除日志。
   - 转速写入按每台风扇真实硬件范围（`F{i}Mn`...`F{i}Mx`）严格钳位且绝不为 0 RPM；看门狗租约仅允许 `15 分钟 / 30 分钟 / 1 小时`。租约到期、主 App 断连/退出、系统休眠、明确交还或写入失败均触发恢复；恢复执行后必须经 SMC 读回确认自动模式生效，若 SMC 瞬时拒绝则保留待恢复标记并在后续时钟与新请求中持续重试；已启用助手在未收到系统接管确认前拒绝卸载。
5. **CLI / MCP 零写隔离**：只读 `Helpers/cleannest` 与 `MacOS/CleanNestMCP` 仅链接 `CleanNestCore`，在编译与链接层物理不包含 `CleanNestMutation`、`CleanNestThermalContract` 及任何 SMC 写入符号。

## 发布候选与数据回退（0.7.9）

```text
0.6.5 本机状态
  ├─ 设置 / 活动 / 指标 / Agent 恢复 ──兼容解码──▶ 0.7.9
  ├─ 磁盘索引 schema 1 ──内存迁移──▶ schema 2
  └─ 学习规则 schema 1/2 ──保留 pre-v3 副本──▶ schema 3

受版本控制的源提交
  ├─ 单元测试 + SelfTest
  ├─ Catalog/源码本地化审计
  ├─ 签名 App 与内嵌组件版本一致性
  ├─ SPDX SBOM + ZIP SHA-256
  └─ PROVENANCE.json（提交、工具链、架构、签名类别、公证状态、阻断项）
```

- 未知未来 schema 只让可再生缓存或规则失效，不扩大任何文件操作权限。
- 学习规则不能无损降级：0.6.5 不理解试用到期字段，所以 schema 3 对旧版失败关闭，并保留一次性 schema 2 备份供明确回退。
- 发布候选脚本只在本机 `build/` 生成材料；它不创建 tag、不上传资产、不发布 Release。
- Developer ID、Apple 公证、严格 UI 本地化和真实 48 小时是独立硬门；本地签名、加速时间测试或 GitHub 临时产物均不能替代。

## 高风险操作边界

- 文件：缓存与残留只接受原白名单根目录的严格后代；个人文件另限于下载、桌面、文稿、图片、影片与音乐中的带身份普通文件。两者都拒绝根目录、受保护路径和符号链接，并只移到废纸篓。
- 手动磁盘决定：只能维持或收紧系统边界；旧的待清理记录在新证据变为受保护或高风险时失效，且永远不能直接触发文件操作。
- 应用卸载：App 本体必须位于标准 Applications 目录；扫描后到执行前复核设备号、文件号与 Bundle ID；当前账户可写时同卷原子移入废纸篓，确需更高权限时才交给 Finder；本体未确认成功前不处理精确 Bundle ID 相关文件。
- 进程：操作前后复核 PID 身份、启动时间和可执行文件，保护系统/关键进程，先正常退出再由用户决定是否强制。
- 权限：只根据实际读取结果分类，不把系统设置跳转当授权成功，也不循环触发访问窗口。
- 网络：AI 端点固定为 IPv4 loopback HTTP，禁用代理、Cookie、凭据存储、缓存和重定向。
- 模型运行时：只读发现不访问其他局域网设备；启动和 launchctl 参数均为固定结构化数组，不拼接 shell；自有实例按持有身份正常终止；外部实例先复核进程身份；守护停用只允许当前用户标准 LaunchAgent 并复核标签、作用域与 plist 文件身份，系统/其他用户守护只读，配置不删除且可恢复。
- 更新检查：仅在用户点击后通过临时无 Cookie 会话读取 GitHub 公开的最新正式 Release；限制响应大小、验证语义版本和官方仓库 HTTPS 页面，只提供浏览器跳转，不下载或替换 App。
- MCP：只允许本机 stdio，工具集合固定为 17 项只读查询（不含 Orca 自动化调用）；不暴露文件处理、进程结束、提示词/技能编辑、风扇转速写入或设置修改。
- 温控助手：仅在有风扇机型由用户激活离线 `CN1` 凭证并主动安装后通过 `SMAppService.daemon` 运行；双向 `NC33STD88A` 签名与 daemon 侧独立 `CN1` 复验缺一不可；单次写入限制在真实硬件安全区间与最长 1 小时租约内；交还控制经 SMC 读回确认，崩溃重启通过 `ThermalRecoveryJournal` 自动回退系统温控。

## 发布信任边界

CI 的 ad-hoc 签名只证明 Bundle 结构可构建，不代表发布者身份。面向普通用户的二进制必须使用 Developer ID、Hardened Runtime、Apple 公证和可验证校验值。流程见 [RELEASING.md](RELEASING.md)。
