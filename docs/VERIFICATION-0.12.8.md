# CleanNest 0.12.8（Build 58）验证记录

## 1. 版本目标与边界
- **基线版本**：`v0.12.7`（`b93198d`，Build 57）
- **本版范围**：全页面真机硬件与交互体验精修版本（`0.12.8` / `Build 58`），聚焦解决本机（Apple M4 Max `Mac16,6`）实机排查与 12 个功能面逐页审计发现的 17 项硬件读数、清理账本 UX、跨页面导航与清理习惯有效性问题。
- **现场保护**：
  - 全程在独立 Git worktree（`/Users/zone/Documents/CGK混打/.worktrees/CleanNest-0.12.6`，分支 `agent/0.12.8-live-ux-polish`）内实施与构建；
  - 主仓库工作区（`/Users/zone/Documents/CGK混打/CleanNest`）与本机已安装的公证版 `/Applications/CleanNest.app` 均保持原位未改动。

## 2. 本机真机对账结果（`0.12.7` → `0.12.8` `local-runtime` 实测对比）

| 核查维度 | `0.12.7` 实测表现 | `0.12.8` 二次实测结果 |
| :--- | :--- | :--- |
| Apple M4 Max 风扇读数（`Mac16,6`） | 静音停转 `0 RPM` 时返回 `nil`，菜单栏/设置页误报「当前硬件未返回有效值 / 暂不可用」 | **`fanCount=2`、`fanRPM=0.0`、`fanSpeedsRPM=[0.0, 0.0]`、`level=normal`（「风扇处于静音停转状态（0 RPM）」）** |
| Apple M4 Max CPU 核心温度 | 含多个 `40.0°C` 固件占位底值拉低均值 | **自动过滤占位底值并改用 M4 活跃核心键，实测 `47.77°C`（`AppleSMC CPU 核心`）** |
| Apple M4 Max 电池温度 | `AppleSmartBattery` 顶层无读数，长期显示 `nil` | **自动回退 AppleSMC `TB0T/TB1T/TB2T`，实测 `27.20°C`（`AppleSMC 电池传感器`）** |
| 系统状态页「设备信息」健康环 | 固定渲染 `0%` 坏环 +「— 参考」+「状态数据不完整」 | **替换为真实 `HostHardwareSummary` 硬件概况卡（`Apple M4 Max` / `Mac16,6` / `macOS 27.3.0` / `16 核 · 128 GB`）** |
| 清理执行账本与废纸篓现况（实机 5 条记录 / 23 项） | 顶部常驻长卡片展示 36 位裸 UUID，23 项已清空文件仍亮绿标与失效「恢复」按钮 | **实时核对出 `liveRestorable=0 / liveEmptied=23 / prunableRecords=5`，自动沉底收纳并支持一键清理已清空记录与单条移除** |
| 清理习惯待确认膨胀（实机 `evolution-memory.json`） | `597` 条单文件路径待确认规则，新扫描文件无法命中同类已启用规则；示例文件名重复 3 次 | **同簇一致规则自动泛化命中新文件；示例文件名自动去重；一键整理可将 `597 → 155`（清理 `442` 条冗余旧样本，保留全部 `164` 条已启用习惯与累计选择次数）** |
| 物理内存口径与内存进程图标 | 128 GB RAM 按十进制显示 `137.44 GB`；内存进程全部为通用蓝方块 | **改用二进制 `.memory` 口径显示 `128 GB`（与活动监视器一致）；已安装 App 显示真实系统图标** |
| 全页面实机 Retina 视觉巡检（13 项） | 工具账本被旧摘要拦截、`~/Documents/.../samples/ChatGPT.app` 误检、应用卸载空态居中顶部空白、设置页「历史与存储」缺图标、磁盘页漂移箭头、趋势页绿胶囊压扁、活动页旧 UUID、本地模型停止态三连重复与弹窗空 `—` 格 | **全部 13 项均已完成代码修复并经实机逐页二次截屏像素复核通过** |
| 本地模型菜单栏图标（无服务运行态） | 固定深色轮廓，深色菜单栏对比度低 | **停止/未知态启用 `isTemplate = true`，自动适配深浅系统菜单栏；弹窗紧凑无空白** |
| 系统状态趋势图 / 告警治理 / 维护诊断 | 已落盘温度无图可看、告警不能筛选/清空、维护需逐项点击诊断 | **「资源趋势」置顶并新增「CPU 温度」切换、告警按指标筛选与清空确认、维护「全部只读诊断」** |

## 3. 验证证据（证据分级）
- **`static`（本地化、版本一致性与补丁卫生）**：
  - `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` 通过：`catalog_entries=2934`（`zh-Hans` / `en` / `zh-Hant` 各 2934 项），`source_static_missing=0`，`source_dynamic_requires_review=0`。
  - `CleanNestVersion`、`Resources/Info.plist`、`Resources/CleanNestLoginItem-Info.plist`、`Resources/CleanNestScanner-Info.plist` 与 `CleanNestMCP` `serverInfo.version` 全部对齐为 `0.12.8`（`Build 58`）。
  - `git diff --check` 通过，无空白或补丁格式异常。
- **`local-runtime`（全量测试、自检、真机硬件探针、实机视觉复核与本地 Developer ID 构建）**：
  - `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` 全量通过：**354 项测试执行，2 项按条件跳过，0 失败**（含新增 `RealMachineAudit0128Tests` 12 项回归测试）。
  - `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` 内置安全自检通过。
  - 在 Apple M4 Max（`Mac16,6`，128 GB，macOS 27.3.0）上实测 `NativeSystemMonitor().sample()`、`HostHardwareSummary.current`，并由 Developer ID Application 签名（`NC33STD88A`）安装至 `/Applications/CleanNest.app` 完成全站 11 个主页面、全部子页签、7 个设置分栏及 2 个菜单栏弹窗的 Retina 实机二次视觉复核。

## 4. 未验证项与发布门禁说明
- 当前改动已完成在本地分支 `agent/0.12.8-live-ux-polish`，并已安装本机 Developer ID `arm64` 构建至 `/Applications/CleanNest.app` 供人工验收；**尚未提交 commit、尚未推送远端 PR、尚未执行 Universal 2 Developer ID 签名与 Apple `notarytool` 公证打包、尚未发布 GitHub Release `v0.12.8` 或部署 `cleannest.si`**。待确认下一步指令后按标准门禁推进。
