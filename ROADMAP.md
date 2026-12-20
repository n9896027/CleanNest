# 路线图

路线图表达工程优先级，不替代每轮发布的实测证据门禁。安全边界、严格三语审计与自动化测试通过始终是正式发版的前置条件。

## 已完成里程碑

- **0.5–0.7 基础底座**：独立签名 XPC 扫描隔离、增量磁盘浏览与原生 Treemap、APFS 容量三层对账、60 秒 SQLite WAL 历史指标、菜单栏双层实时监测、六阶段失败关闭应用卸载、本地模型证据拓扑（四级控制边界）与本机学习规则簇。
- **0.8–0.12 证据化治理与可信分发**：
  - 系统数据 25 项只读占用清单与 `⌘K` 功能直达（`0.9.0–0.10.1`）
  - 执行前二进制索引活跃文件复核、被拦截项逐路径复核、持久化执行账本与单项废纸篓恢复（`0.12.0–0.12.1`）
  - 不依赖 Xcode / CLT 的可信应用内更新校验（基于系统内置 `pkgutil` 与 `spctl` 校验 SHA-256、Developer ID Installer 签名与 Gatekeeper）（`0.12.2–0.12.3`）
  - 本机 23 款桌面 AI / Agent 客户端与关联工具签名身份盘点（`0.12.4`）
  - `AppStore` 领域模块化拆分、采样 Mach 端口与 SwiftUI 高频重绘优化（`0.12.5–0.12.9`）
- **0.13.0：AI 运行控制面（Runtime Control Plane）**：
  - 重构为「驾驶舱 · 运行控制 · 空间治理 · 体检与状态 · 账本与习惯」五大任务工作区
  - 孤儿 MCP / 子进程拓扑识别与 `(PID, 启动时间)` 复核温和 `SIGTERM` 回收
  - 零子进程 Darwin `proc_pidinfo` 监听端口与 Git Worktree 分支雷达（含局域网暴露提示）
  - Apple Silicon 5 路统一内存预算沙盘与 `3B–120B` 本地量化模型适配评估，以及跨仓库硬链接/克隆模型权重去重账本
  - 原生 `IOKit` 电池循环/功率与 NVMe S.M.A.R.T. 寿命探针、Rosetta 2 架构筛查、`LaunchAgents` 与 `PATH` 开发体检
  - `< 8 KB` 边缘触发脱敏异常事故黑匣子、桌面悬浮轻卡片 HUD、随包只读 `cleannest` CLI 与只读 stdio MCP 3.0
- **0.13.2：冷冽钛银 · 深空黑钛双模光学升级与磁吸桌面 HUD**：
  - 移除旧版草本绿配色，建立「冷冽钛银 · 电光钴蓝」默认浅色与「深空黑钛 · 冰川青」深色双模精密仪器视觉，重绘多层光学圆环 `AppIcon` 与侧栏徽标
  - `macOS 26+` 原生 Liquid Glass（`macOS 14–15` 回退 `0kzh/glisse` 折射层）、驾驶舱 44 格 APFS 游标光栅尺、本地模型纵向游标刻度
  - 桌面轻卡片 HUD 首击自由拖拽、`7pt` 兄弟边缘磁吸对齐（`⌥` 键临时关闭）与多显示器自由跨越
- **0.14.0：容器虚拟盘与模拟器深度治理 + CLI/MCP 一键接入与 Homebrew Cask 分发**：
  - **容器虚拟盘与构建缓存治理（Docker Desktop / OrbStack / Colima / Lima）**：离线比对 APFS 稀疏文件逻辑大小与真实物理块占用；在线解析运行容器锁、停止容器、悬空 `<none>` 镜像层、命名数据卷（只读保护）与 BuildKit 构建缓存，开放有明确预演范围且不伤数据卷/带标签镜像的分项受控回收（`docker builder prune` / 悬空 `docker image prune`）
  - **Xcode Simulator 与 CoreSimulator 深度治理**：逐设备盘点 Booted 锁定态、可用关机设备沙盒体积、旧版失效 `unavailable` 设备回收、CoreSimulator `dyld` 共享缓存审计及 `deletable` 运行时非提权安全移除指引
  - **应用内 CLI 软链与 MCP 客户端受控一键助手**：支持一键创建/解绑 `~/.local/bin/cleannest`，并对 Claude Desktop、Claude Code、Cursor、Codex 提供变更 Diff 预览、原配置时间戳备份与原子写入/移除
  - **生态分发与 `WidgetKit` 双端签名自检**：上线官方 `n9896027/homebrew-tap`（`brew install --cask`），补齐 `WidgetKit` 双端 `Developer ID` Provisioning Profile 自动探测门禁
- **0.14.2：后台零子进程超低功耗引擎、菜单栏一体式运行守卫与工具链/MCP 扩面**：
  - 本地模型发现接入 `< 1 ms` 原生 Darwin 端口/进程前置门禁，异常黑匣子接入两段式惰性边沿判定，消除 `--menubar-only` 静置期后台子进程开销
  - 菜单栏升级为一体式光学紧凑条、固定槽宽双行网速、闲置风扇/模型自动折叠、按需浮现 `GUARD` 风险角标、下拉端口/Worktree 速览、右键菜单与拖拽排序
  - 容器虚拟盘扩充 Podman Machine 与 Apple Container 对账，补齐旧模拟器预演清单与 Homebrew `brew cleanup --dry-run -s` 受控瘦身，只读 MCP 助手扩展至 Windsurf、Gemini CLI 与 Zed（共 7 款客户端）
- **0.14.6：Obsidian Halo × Nacre Porcelain 双材质语言、7 维省空间顾问与圆角桌面 HUD**：
  - 落地深色 Obsidian Halo / 浅色 Nacre Porcelain 陶瓷光晕双材质视觉与 `CNCeramicActionButton` 统一操作胶囊
  - 上线 7 维省空间一键诊断顾问（系统缓存、容器虚拟盘与模拟器、AI 助手缓存、本地大模型与大软件等），配合逐项预演与可恢复废纸篓清理
  - 桌面 HUD 升级为无直角溢出的连续圆角（Squircle）壁纸磨砂轻卡片
- **0.14.7：47 MB 稳态内存收敛、正式签名 `CleanNestWidgets.appex` 与 System Data v2**：
  - 正式随包嵌入双端 `Developer ID` Provisioning Profile 签名的原生 `CleanNestWidgets.appex`（App Group `group.com.zone.cleannest` 脱敏快照），打通 macOS 原生桌面/通知中心小组件
  - 收敛常驻与页面切换内存释放周期，实机静置稳态内存降至约 47 MB，并升级 System Data v2 清单与 572+ 自动化单测覆盖
- **0.14.8：Apple Silicon 统一内存去重与 MLX Serve 发现增强**：
  - 修复 Apple Silicon 统一内存重复计费边界，增强 `mlx-serve` 进程与模型驻留态发现
- **0.14.9：国内直连更新镜像、HTTP 206 断点续传与 `launchd` 守护追踪**：上线官方国内直连更新与安装包下载镜像容灾、HTTP `206 Range` 断点续传与 `launchd` 本地模型守护进程追踪；主仓库完成 GPL-3.0 + CLA 开源协议迁移
- **0.15.0：收敛与可信工程加固**：补齐系统维护 4 项与 `ControlCenter` 零子进程预检/前后 PID 复核与稳定英文持久化键、HTTP `206` Range Fail-Closed 校验、WidgetKit 后台节流同步、省空间推荐提级与体检断链废纸篓恢复闭环
- **0.15.1：ADE 效能与上下文治理**：落地硬编码 `PrivacyPathDenylist` 隐私底座与字节级 `LaunchdPlistAllowlistReader`、LaunchAgent 四类只读深度体检、ADE 上下文税雷达、Orca 自动化空跑预检模板、本地 CI 工作流浪费审计、项目构建产物热冷分层与执行前复核、9 命令只读 CLI / 17 工具只读 MCP 及纯文档 Ubuntu CI 快车道
- **0.15.2：GUI 启动参数快速失败与活跃本地模型运行态保护**：新增 GUI 主程序进入 AppKit/SwiftUI 事件循环前的 CLI 参数精确白名单 `exit(64)` Fail-Fast 守卫（共享 `CleanNestCLIParser.supportedVerbs`，指路 `/Applications/CleanNest.app/Contents/Helpers/cleannest` 且不误伤 `--menubar-only` / `-psn_*` 与合法 AppKit 参数）；新增 `ActiveLocalModelMatcher` 与 `LocalModelRuntimeDiscovery` 活跃本地推理运行态关联，打通 GUI 空间顾问、CLI `cleannest advisor` 与 MCP `cleannest.space_advisor_report` / `cleannest.local_models`，排除活跃本地模型休眠误报；中英 README 补齐 Doctor for Orca 伴生生态联动说明
- **0.15.3：只读热功耗、核簇频率与同轴温度曲线**：主窗口与菜单栏接入整机功率流、有效核簇频率和 CPU / GPU / NVMe / 电池温度及只读风扇历史（`10m` / `30m` / `1h`）。无读数、无风扇和休眠空桶都按缺测展示。连续动画只在窗口可见且未开启减弱动态效果时运行。本机封板实测 `--menubar-only` 物理足迹结束值 31.0 MB，低于 50 MB 目标
- **0.16.0：按需热护航与离线 `CN1` 授权**：交付按需注册的特权温控守护进程 `CleanNestThermalHelper`、本地 Ed25519 离线 `CN1` 授权、AI 算力热护航、多点自定义风扇曲线、`ThermalRecoveryJournal` 崩溃重启恢复与 SMC 读回确认、无风扇 Fail-Closed 隔离及 `< 50 MiB` 静默内存门禁
- **0.17.0：旗舰 `Pro 驾驶舱` 与本地 AI 算力加速套件**：新增一级 `Pro 驾驶舱`（`⌘6`）与菜单栏 Pro 快捷战术条，提供未激活实机预览与内联 `CN1` 原地激活；交付 **LLM Turbo** 算力腾退与无条件恢复、Apple Silicon DRAM 带宽与 `iogpu.wired_limit_mb` 防砖护栏、桌面悬浮全息胶囊 HUD、交互式 **APFS 径向空间透镜**与原子 `clonefile(2)` 模型零损去重、无人值守水位巡航与孤儿熔断、16:9 离线脱敏 AI Rig 战绩名片、7 日周报与团队策略包合规对账；全量 **864 项 XCTest** 与 **4,967 键**三语严格审计通过，`--menubar-only` 实测稳态 **30.8 MiB（31,569 KB）**

## 近期重点

- 收官本机公证版 48 小时连续常驻耐久报告（覆盖休眠/唤醒、多显示器切换与菜单栏内存上限 `< 512 MB` 门禁）
- 补齐物理 Intel Mac 真机、无电池/无风扇台式 Mac 与 `macOS 14` Sonoma 干净系统首装人工验收记录
- 持续扩充可验证的第三方桌面 AI 客户端签名样本库与官方只读会话索引规范
- **后续迭代待办**：
  - `AppStore+SpaceAdvisor.swift`：从省空间推荐跳转清理工作台的非冷缓存路径时重置 `cleanupFilterColdCachesOnly`，避免残留过滤态遮蔽其他候选分组
  - `ADEEfficiencySection.swift`：CI 工作流浪费摘要对 `missingPathFilter` 采用精确计数与中性措辞，避免把缺失并发取消等其他项并入“仅改文档也触发”表述
  - `ADEEfficiencySection.swift`：`contextTaxAllocationStrip` 在无 `promptFiles` 但存在 `residentFrontmatter` 时补充完整 `voiceOverSummary`
  - `.github/workflows/ci.yml`：在 `Classify changed paths` 中检验 `git diff` 进程替换退出码并对 `BEFORE_SHA` 做 40 位十六进制格式校验（Fail-Closed）

## 明确不承诺（安全红线）

- 绝不提供一键自动清空整个 `~/Library`、`~/Library/Containers`、Docker 命名数据卷（Volumes）、云盘或个人文档的入口
- 绝不向本机回环大模型、内置 CLI 或 MCP 授予文件内容读取、命令执行、进程查杀或文件删除权限
- 绝不静默篡改外部客户端配置文件，或绕过 macOS TCC、Gatekeeper、管理员认证与 Apple 公证
