# CleanNest 0.13.0（Build 60）验证记录

## 1. 版本目标与迭代方式
- **基线版本**：`v0.12.9`（`c7265fb2cc9198fc9ac3c3864b99da8d2d467ba1`，Build 59）
- **本版范围**：`v0.13.0`（`Build 60`，里程碑代号 **Runtime Control Plane**），按 Wave 1–Wave 3 分波次开发收敛与 Wave 4 独立真机闭环打磨完成，覆盖 6 大核心模块与 1 项前版遗留修复：孤儿 MCP 与 Agent 进程树实时治理、原生 Socket 本机端口与 Git Worktree 雷达、Apple Silicon 统一内存五维沙盘与异常时刻黑匣子、新机与开发环境深度体检（含 IOKit 电池与 NVMe S.M.A.R.T. 只读探针）、零配置原生桌面轻卡片 HUD 与条件化官方 `WidgetKit` 扩展、内置只读 `cleannest` CLI 与 MCP 3.0（13 项只读工具）、一级侧栏「11 栏 → 5 大工作台」信息架构重构，以及 `0.12.9` 遗留项 `QA-R5-01`（磁盘空间图超 16 项回退分类色与键盘监听隔离）。
- **角色隔离与现场保护**：
  - 全程在独立 Git worktree（`agent/0.13.0-runtime-control-plane`）内完成编码、构建、单测与真机巡检，未触碰主仓库工作区与本机 `/Applications/CleanNest.app`；
  - Wave 1–3 按里程碑小步提交并逐波通过确定性门禁；Wave 4 采用「开发代理 ↔ 独立真机 Peekaboo QA 代理 ↔ 独立 100 分制 5 维裁判代理」三方隔离闭环（收敛门槛：总分 `>= 93.0 / 100`、`P0 = 0`、`P1 = 0`），所有分项升降均挂钩实机 Retina 截屏、源码行号与确定性门禁结果。

## 2. 分波次交付里程碑与 Wave 4 评分轨迹

### 分波次工程里程碑

| 波次 | 提交 | 交付范围与门禁结果 |
| :--- | :--- | :--- |
| Wave 1（核心引擎） | `22ed588` | 4 路并行落地进程拓扑与孤儿回收、本机端口与 Worktree 雷达、统一内存沙盘与异常黑匣子、硬件寿命与开发体检引擎；`swift test` 483 项执行、2 项跳过、0 失败（`18.981s`）。 |
| Wave 2（5 工作台与 UI） | `60e82b7` | 一级侧栏重构为 5 大工作台 + 底部设置，接入模块 1–4 SwiftUI 视图并修复 `QA-R5-01`；三语严格审计通过；Release 构建 `90.7s` 通过。 |
| Wave 3（CLI / MCP 3.0 / 小组件） | `85c9260` | 落地 `Contents/Helpers/cleannest` 6 命令只读 CLI、MCP 3.0 13 项只读工具、3 款桌面轻卡片 HUD 与条件化 `CleanNestWidgets.appex` 构建门禁；三语词条 3,595 项全通过。 |
| Wave 4（真机 QA 与 P1/P2 清零） | `fc80cc3` + 收口提交 | Round 1 清零全部 2 项 P1 缺陷（`W4R0-P1-01`、`W4R0-P1-02`）并收敛至 **95.50 / 100**（`P0 = 0`、`P1 = 0`）；随后补齐 Round 1 记录的全部 4 项 P2 打磨（`W4R1-P2-01`–`04`）并新增 2 项回归单测，总单测达 **495 项全绿**。 |

### Wave 4 独立裁判评分轨迹（R0 初审 → R1 收敛）

| 轮次 | 提交 | 安全与边界 (25) | 准确与性能 (25) | AI 工作流深度 (20) | 视觉与交互 (20) | 工程与稳定 (10) | 总分 (100) | 较上轮 | P0 | P1 | 结果 |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| R0（0.13.0 初审） | `85c9260` | 24.0 | 22.0 | 18.0 | 16.0 | 9.5 | **89.50** | — | 0 | 2 | initial_0130_audit |
| R1（收敛态） | `fc80cc3` | 24.5 | 24.0 | 19.5 | 18.0 | 9.5 | **95.50** | +6.00 | 0 | 0 | accepted |

### 各轮核心实机对账要点
- **Round 0（`85c9260`，`89.50 / 100`，`P0 = 0`、`P1 = 2`）**：独立审阅 12 张 Retina 截屏、核心引擎源码、Entitlements、构建脚本及 490 项全绿单测与 3,595 项三语审计结果，确认零 AMFI/沙盒回归、闲置 CPU `0.0%`、CLI/MCP 严格只读与真实 M4 Max IOKit/Mach-O/Darwin 遥测。实机核查准确检出 2 项 P1 缺陷：
  1. **`W4R0-P1-01`**：离开「运行控制」15 秒后 `schedulePortRadarRelease()` / `scheduleRuntimeProcessRelease()` 将重型快照置回 `.empty`，导致桌面轻卡片「运行守卫卡」、`widget-snapshot.json` 与异常黑匣子遥测将实时监听端口数（当时实测 31 个）和孤儿计数回落为 `0`，点击「立即刷新快照」亦未重新探测；
  2. **`W4R0-P1-02`**：`LocalPortRadarView`、`RuntimeProcessTreeView` 与 `UnifiedMemorySandboxCard` 中 TCP 端口徽章及 PID 因 SwiftUI `LocalizedStringKey` 与 `Locale.current` 格式化而出现千位逗号（如 `:3,773`、`:5,432`、`PID 48,658`、`宿主 PID 3,126`）。
- **Round 1（`fc80cc3`，`89.50 → 95.50 / 100`，`+6.00`，`P0 = 0`、`P1 = 0`）**：完整修复两项 P1 并经 17 张 Retina 截屏与确定性门禁独立复核，满足收敛条件（`converged_target_ceiling`：`95.50 >= 93.0`、`P0 = 0`、`P1 = 0`、`substantive_headroom_exists = false`）：
  1. 新增轻量 `RuntimeGuardSummaryCache` 与纯 Socket 探测入口 `LocalPortRadarScanner.scanListeningSummaryAsync(currentUserOnly:)`，在 15 秒释放重型快照数组后仍稳定保留监听端口数（R1 实测 `29`）、局域网暴露徽章（`7`）与孤儿 MCP 计数；更新 `refreshWidgetSnapshotNow()`、`ensureWidgetSnapshotReadyForHUD()` 与 `activatePage(.desktopWidgets)` 为按需后台探针，关闭桌面轻卡片时零新增后台轮询且保持闲置 CPU `~0.0%`；在 `WidgetSnapshotStoreTests.swift` 补充 3 项回归测试；
  2. 全量将端口与 PID 渲染替换为 `Text(verbatim: ":\(port)")`、`Text(verbatim: "PID \(pid)")` 及 `String(pid)` 占位符，并同步三语词条至 3,596 项，实机截屏验证端口与 PID 全部无千位逗号。

## 3. 安全与权限边界复核
- **AMFI 启动防崩与零新增敏感权限**：主应用 `Resources/CleanNest.entitlements` 严格保持非沙盒且仅声明 `com.apple.security.automation.apple-events`，未无条件写入 `com.apple.security.app-sandbox` 或 `com.apple.security.application-groups`；全仓零引入 `ScreenCaptureKit`（屏幕录制）、`AXUIElement`（全局辅助功能）或特权 root 守护进程。
- **编译期与运行期只读隔离**：内置 `cleannest` CLI（位于 `Contents/Helpers/cleannest`，规避 macOS 默认大小写不敏感 APFS 卷与 `Contents/MacOS/CleanNest` 路径冲突）与 `CleanNestMCP`（MCP 3.0 共 13 项工具）均 100% 只读，不含任何删除、清理或杀进程入口。
- **受控变更失败关闭**：`OrphanProcessReaper` 默认全不勾选且无静默后台自杀开关，发送 `SIGTERM` 及二次确认后的 `SIGKILL` 前均实时重核四元组 `(pid, startSeconds, ownerUserID, executablePath)` 与路径 SHA-256 指纹及 `ppid == 1` 不变量；`SafePathPolicy.resolvedOrphanedUserLaunchAgentPlistTarget` 仅放行 `~/Library/LaunchAgents` 下经身份核验且 `<= 512 KB` 的单文件失效 `.plist` 移入废纸篓并接入 `CleanupExecutionLedger` 恢复链，`/Library/LaunchAgents` 保持 100% 只读；进程命令行与黑匣子抓拍均在初始化阶段完成凭据与主目录路径脱敏。

## 4. 验证证据（证据分级）
- **`static`（本地化、版本一致性与补丁卫生）**：
  - `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` 通过：`catalog_entries=3596`（`zh-Hans=3596`、`en=3596`、`zh-Hant=3596`），`source_static_missing=0`，`source_dynamic_requires_review=0`。
  - `CleanNestVersion`、`Resources/Info.plist`、`Resources/CleanNestLoginItem-Info.plist`、`Resources/CleanNestScanner-Info.plist`、`Resources/CleanNestWidgets-Info.plist` 与 `CleanNestMCP` `serverInfo.version` 统一为 `0.13.0`（`Build 60`）。
  - `git diff --check` 通过。
- **`local-runtime`（全量测试、自检、CLI 实跑、签名与本机真机视觉巡检）**：
  - `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` 全量通过：**495 项测试执行，2 项按条件跳过，0 失败（0 意外失败）**，耗时 `19.727s`（总墙钟 `19.761s`）；较 `0.12.9`（405 项）净增 **90 项** 单元测试，新增测试套覆盖 `AgentProcessTopologyTests`（22）、`LocalPortRadarTests`（10）、`UnifiedMemorySandboxTests`（8）、`IncidentFlightRecorderTests`（8）、`HardwareLongevityProbeTests`（12）、`MacDevDoctorTests`（13）、`LaunchAgentTrashSafetyTests`（4）、`WidgetSnapshotStoreTests`（10）、`CleanNestCLITests`（3），并同步扩展 `MCPServerTests`（13 项只读工具）、`FeatureNavigationTests` 与 `AppLifecyclePolicyTests`。
  - `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` 通过（`✓ CleanNestSelfTest：全部检查通过`）。
  - Release 构建（`arm64` thin，签名身份 `Developer ID Application: renkai zhang (NC33STD88A)`，未公证）与 `codesign --verify --deep --strict` 通过（无双端 Provisioning Profile 时按设计跳过 `CleanNestWidgets.appex` 注入）。
  - 内置只读 CLI（`build/CleanNest.app/Contents/Helpers/cleannest`）6 项命令实机冒烟全部通过（退出码均为 `0` 且输出合法 JSON / 结果）：`version`、`status --json`、`ports --json`、`orphans --json`、`doctor --json`、`scan --dry-run --json`。
  - 在 Apple M4 Max（`Mac16,6`，128 GB，macOS 27.3）上完成 Wave 4 两轮独立工作树 `CleanNest.app` Release 构建只读真机遍历（R0 审查 12 张 Retina 截屏，R1 复核 17 张 Retina 截屏），覆盖 5 大工作台全部子页签、3 款桌面轻卡片 HUD 与设置分栏，全程零崩溃。

## 5. 已知未覆盖项与 P2 收口状态
- **未在本分支执行的外部发布级门禁**：
  1. **Universal 2 打包与 Apple 公证 PKG**：尚未在正式发版流程运行 `CLEANNEST_REQUIRE_DISTRIBUTION=1 ./scripts/verify-release-candidate.sh` 生成 `x86_64 + arm64` Universal 2 产物、Developer ID Installer 签名、Apple `notarytool` 公证装订 PKG/ZIP 与 Gatekeeper `spctl --assess` 评估；本轮工作树验证包仅为本机 `arm64` thin 构建（使用 `Developer ID Application: renkai zhang (NC33STD88A)` 签名，未公证）；
  2. **条件化官方 `WidgetKit` 扩展（`CleanNestWidgets.appex`）双端 Profile 装机实测**：官方 `WidgetKit` 扩展代码已纳入 SwiftPM 编译保护，但在未提供 Apple Developer Portal 签发的双端配置文件（`CLEANNEST_APP_PROVISION_PROFILE` 与 `CLEANNEST_WIDGET_PROVISION_PROFILE`，Team `NC33STD88A`）时按 AMFI 防崩约束自动跳过 `.appex` 打包，通知中心宿主运行需在正式发版签名机补充实测（默认零配置桌面体验由 Track 5A 原生桌面轻卡片 HUD 承接）；
  3. **异构硬件、干净系统与长时耐久测试**：尚未覆盖 Intel（`x86_64`）实体机、无电池台式 Mac / 无风扇 MacBook Air、macOS 14 干净系统首装以及 48 小时连续休眠唤醒耐久压测；
  4. **非破坏性真机测试边界**：实测机（M4 Max 128 GB）运行期自然无真实孤儿 MCP 进程且未发生 `>=90°C` 高温 / 5 分钟 `>=4 GiB` Swap 激增 / 严重内存压力事件，孤儿回收（四元组复核与 `SIGTERM`/`SIGKILL`）及异常黑匣子抓拍回放路径由确定性单元测试与源码审计覆盖，未人为制造进程崩溃或高压负载；工作树独立包未申请 macOS 全盘访问（FDA）TCC 权限（由 `DiskPrivacyPolicy` 预检守卫，保护本机 `/Applications/CleanNest.app` 的既有 TCC 身份），因此 `QA-R5-01` 超 16 项回退分类色以源码静态核验与单测覆盖为准；Post-R1 的 4 项 P2 视觉微调已通过全量单测、三语审计与 Release 构建验证，未额外重拍第三轮真机截屏。
- **Wave 4 Round 1 记录的 4 项低风险 P2 打磨（已全部收口）**：
  1. **`W4R1-P2-04`（已修复）**：在 `DesktopWidgetHUD.swift` 为半透明毛玻璃背景叠加深浅色自适应底层遮罩，将 `.tertiary` 副文案与页脚升级为 `.secondary`（页脚 `10pt`）并引入深浅色高对比语义色板与描边胶囊；将驾驶舱空态黑匣子横幅右侧 CTA 统一为「趋势时间线」（`store.openSystemStatusTrends()`），并在 `SystemViews.swift` 趋势页无异常抓拍时展示黑匣子待命提示条；
  2. **`W4R1-P2-02`（已修复）**：在 `RuntimeGuardSummaryCache` 新增 `needsInitialPortProbe(activeSnapshot:)`，并在 `AppStore.scheduleWidgetSnapshotSync()` 冷启动首次落盘前先加载磁盘旧快照保留 `orphanMCPCount` 与计数，再执行一次轻量纯 Socket 探针 `scanListeningSummaryAsync(currentUserOnly: true)`，避免关闭桌面轻卡片时冷启动先写入 `listeningPortCount: 0`（已补充 `WidgetSnapshotStoreTests` 回归测试）；
  3. **`W4R1-P2-01`（已修复）**：移除 `MacDevDoctor.swift` 中 3 条建议文案的字面 Markdown 反引号（`xcode-select --install`、`/opt/homebrew/bin`、`/usr/local/bin`、`brew cleanup`），并补充 `MacDevDoctorTests` 回归断言；
  4. **`W4R1-P2-03`（已修复）**：为 `UnifiedMemorySandboxCard.swift` 与 `WorkspaceContainerViews.swift` 的 3 个 `.toggleStyle(.switch)` 开关补齐显式 `.accessibilityLabel(...)`。
