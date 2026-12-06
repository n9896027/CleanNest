<div align="center">

<img src="docs/images/readme/app-icon.png" width="88" height="88" alt="CleanNest Icon">

# CleanNest

**面向 AI 开发工作流的 macOS 本机运行控制面与安全空间治理。**

把孤儿 MCP 进程树、监听端口与 Git Worktree、Apple Silicon 统一内存与本地模型、硬件寿命体检和可恢复空间清理放进同一条本机证据链。先看见、再核实、最后由你决定；文件默认移入废纸篓，AI 与命令行永远不能替你执行删除。

**简体中文** · [English](README.en.md) · [繁體中文](README.zh-TW.md) · [日本語](README.ja.md) · [Español](README.es.md) · [한국어](README.ko.md)

[![CI](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml)
[![CodeQL](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-0F172A?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6.0%2B-2563EB?logo=swift&logoColor=white)
[![GPLv3 License](https://img.shields.io/badge/License-GPLv3-38BDF8.svg)](LICENSE)

[官方网站 cleannest.si](https://cleannest.si/) · [下载正式版](https://github.com/n9896027/CleanNest/releases/latest) · [0.15.0 更新记录](CHANGELOG.md) · [0.14.9 验证记录](docs/VERIFICATION-0.14.9.md) · [文档导航](#文档导航) · [安全报告](SECURITY.md)

</div>

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="CleanNest 驾驶舱（德化珠光白瓷浅色模式）">
      <p align="center"><sub><strong>德化珠光白瓷（默认浅色）</strong> · 白瓷厚釉唇口、次表面 Akoya 母贝晕彩与内凹素胎瓷槽</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="CleanNest 驾驶舱（黑曜薄膜干涉深色模式）">
      <p align="center"><sub><strong>黑曜薄膜（Obsidian Halo 深色）</strong> · 消光黑曜舞台、单焦点薄膜干涉光边与 3D 珍珠游标尺</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>演示数据（<code>CLEANNEST_DEMO=1</code>） · 本机真实运行界面 · 不包含用户文件、真实进程或私有模型信息</sub></p>

CleanNest 不是套上 AI 文案的传统清理器。它专为同时运行 Claude Code、Codex、Cursor、多分支 Git Worktree、oMLX / Ollama 本地模型与各类开发工具的 Mac 设计：用大白话看清谁在偷偷吞掉几百 GB 空间、哪个孤儿 MCP 仍在吃内存、端口绑在哪个 Worktree、统一内存还能塞下多大模型、硬件健康是否退化，以及哪些内容可以无损移入废纸篓并随时恢复。

| 双材质驾驶舱与桌面 HUD | 7 维通俗省空间与 4 大隐藏陷阱 | AI 运行控制与统一内存 | 容器、模拟器与空间治理 | 开发体检与只读自动化 |
| --- | --- | --- | --- | --- |
| 珠光白瓷 / 黑曜薄膜双材质、`22pt` 超椭圆毛玻璃桌面轻卡片、官方 `WidgetKit` 小组件与防刘海 `GUARD` 菜单栏 | 一键揪出签名克隆死副本、`.turbo`/`.next`、卸载软件残留与 `.mlx-serve`，全站大白话 | 孤儿 MCP 回收、零子进程端口与 Worktree 雷达、5 路统一内存 `3B–120B` 沙盘 | 6 类容器稀疏盘对账、模拟器与 Homebrew 瘦身、SHA-256 废纸篓账本 | IOKit 电池/NVMe 寿命、黑匣子、4 项系统维护闭环、8 命令 CLI 与 15 工具 MCP |

> [!IMPORTANT]
> 官方安装包由 Developer ID Application / Installer 签名、Apple 公证并装订票据（Universal 2：`arm64 + x86_64`），请认准 [GitHub Releases](https://github.com/n9896027/CleanNest/releases/latest)、官网 [cleannest.si](https://cleannest.si/) 或官方 Homebrew Tap（`brew install --cask n9896027/tap/cleannest`）。CI 产出的 ad-hoc 构建仅用于自动化验证，不属于用户安装包。

## 0.15.0（Build 75）：「收敛与可信」并发与续传加固、系统维护全闭环、省空间提级与体检断链恢复

**0.15.0（Build 75）** 在 **0.14.6–0.14.9**（双材质 UI、`-88.9%` 后台常驻内存治理、双端签名 `WidgetKit`、统一内存双计根治与 `dl.cleannest.si` 国内免代理双通道更新）基础上聚焦**工程收敛与交互闭环**，不新增高危维护项；当前本机静态/单元测试门禁（**598 项 XCTest** 全通过、2 项条件跳过，三语 **4,441 键**严格源码审计 0 缺失/0 待复审，`CleanNestSelfTest` 通过）已就绪，详见 [CHANGELOG.md](CHANGELOG.md)（最近一次已发布公证验证记录见 [0.14.9 验证记录](docs/VERIFICATION-0.14.9.md)）：

- **并发状态锁、HTTP `206` Range Fail-Closed、XPC 退出守卫、`WidgetKit` 后台同步与 `launchd` 边界加固**：新增 `SystemStatusRefreshPhaseLock` 与清理互斥守卫，确保 60 秒静默采样绝不覆写在途清理/维护状态；断点续传严格核验 `Content-Range` 总长、起止偏移、写盘偏移与强 `ETag`，跨源切换主动清理 `.part`；引入 `XPCIdleExitCoordinator` 代次守卫消除 50ms 退出定时器竞态；桌面轻卡片关闭时仍按 5 分钟节流同步脱敏 `WidgetKit` 快照；`launchd` 兜底操作收敛为 `~/Library/LaunchAgents` 真实父链逐级 `lstat` 无软链普通 `.plist`，模型实时发现改用 `proc_pidpath` 消除含空格路径（如 LM Studio）截断失配。
- **「系统维护」既有 4 项 + `ControlCenter` 完整闭环**：进页执行零子进程 Darwin `proc_pid_rusage` 真信号预检；目标进程缺失时禁止 `killall`（改用 `open -a Finder` 与用户域 `launchctl kickstart`）；macOS 11+ 将 `ControlCenter` 纳入菜单栏重载与前后逐目标 PID 复核（部分换新诚实降级为 `.inconclusive`，QuickLook 0-helper 诚实标注仅完成进程采样，全量诊断存在 `.uncertain` 时明确警告不误报无异常），配齐 40 条前后 PID 复核账本、行内进度/取消、`TechnicalDetailSheet` 及稳定英文持久化 ID（兼容迁移旧中文历史）。
- **信息架构精修、体检断链废纸篓恢复与菜单栏端口直达**：将「省空间推荐」提级为「空间治理」一级子栏并收敛重复硬件寿命卡片；为开发体检 `brokenSymlinks` 补齐用户可写目录（`~/.local/bin`、用户可写 `/opt/homebrew/bin`）可见项移入废纸篓与 `CleanupExecutionLedger` 恢复闭环（逐级 `lstat` Fail-Closed）；菜单栏点击端口行直达「端口与 Worktree」并自动带入端口筛选。
- **延续核心底座**：保留黑曜薄膜 × 德化白瓷双材质、`22pt` 超椭圆桌面 HUD、8 命令只读 `cleannest` CLI（含 `cleannest advisor`）、15 工具只读 stdio `CleanNestMCP`（7 客户端脱敏一键接入）与 6 类容器稀疏盘对账。

## 六大核心能力与真实界面

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/runtime-ports.png" alt="端口与 Git Worktree 雷达（深空黑钛模式）">
      <br><strong>1. 零子进程端口与 Git Worktree 雷达</strong><br>
      <sub>直接通过 Darwin <code>proc_pidinfo</code> 枚举监听套接字，把 <code>3000 / 5173 / 8080 / 11434</code> 等端口反向映射到具体进程、工作目录与 Git Worktree 分支，并醒目标记 <code>0.0.0.0</code> 局域网暴露风险。</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/local-model-runtime.png" alt="Apple Silicon 统一内存沙箱与本地模型拓扑（深空黑钛模式）">
      <br><strong>2. 5 路统一内存沙箱与本地模型运行中心</strong><br>
      <sub>实时拆解 Wired / Active / Compressed / 模型常驻 / 空闲五路统一内存，用纵向游标尺评估 <code>3B–120B</code> 量化模型余量；串联 oMLX、MLX-LM、Ollama、LM Studio 守护拓扑，并跨仓识别硬链接与 APFS 克隆共享层。</sub>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/agent-workspace.png" alt="Agent 工作区与本机桌面客户端盘点（冷冽钛银模式）">
      <br><strong>3. Agent 工作区与孤儿进程治理</strong><br>
      <sub>为 Claude、Codex、Cursor、Pi Agent、Kimi、Trae 等建立有界占用账本与 23 款桌面软件签名盘点；精准识别失去宿主父进程且静置的孤儿 MCP / Node / Python 树，复核 PID 与启动时间后温和发送 <code>SIGTERM</code>。</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/system-alerts.png" alt="新机与开发体检：IOKit 电池与 NVMe S.M.A.R.T. 寿命（冷冽钛银模式）">
      <br><strong>4. 新机开发体检、实时遥测与事故黑匣子</strong><br>
      <sub>零子进程筛查 Rosetta 2 仅 Intel 应用、失效用户 <code>LaunchAgents</code> 与 <code>PATH</code> 遮蔽；直读 <code>IOKit</code> 电池健康/功率与 NVMe S.M.A.R.T. 磨损寿命；高温或内存高压自动定格 <code>&lt; 8 KB</code> 脱敏黑匣子快照。</sub>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/space-advisor.png" alt="7 维通俗省空间推荐与 4 大隐藏空间陷阱（德化珠光白瓷模式）">
      <br><strong>5. 7 维通俗省空间诊断 · 4 大隐藏吞盘陷阱 · 废纸篓恢复账本</strong><br>
      <sub>一键深挖系统临时签名死副本（<code>code_sign_clone</code>）、工作区 <code>.turbo/.next</code> 编译缓存、已卸载软件孤立数据包与 <code>.mlx-serve</code> 大模型目录；100% 保留账号登录、聊天与源码，全部走 macOS 废纸篓并写入可单项恢复账本。</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/containers-simulators.png" alt="容器虚拟磁盘与 Xcode 模拟器深层治理（冷冽钛银模式）">
      <br><strong>6. 容器与模拟器深层治理 · 8 命令 CLI · 15 工具 MCP 3.0</strong><br>
      <sub>对账 Docker / OrbStack / Podman 等 6 类虚拟磁盘真实 APFS 物理块与稀疏体积，在数据卷 100% 硬只读锁下受控清理悬空缓存、旧版模拟器与 Homebrew 缓存；内置 8 命令只读 <code>cleannest</code> CLI 与 15 工具只读 stdio <code>CleanNestMCP</code>，支持 7 款客户端脱敏预览一键接入。</sub>
    </td>
  </tr>
</table>

## 从高频痛点到可复核证据

| 你在 Mac 上遇到的真实问题 | CleanNest 的确定性解法 |
| --- | --- |
| 关掉 IDE 后风扇还在转，几十个孤儿 MCP 子进程暗自驻留 | 重建完整父子进程拓扑，剔除活跃终端与 `launchd` 守护，核验 `(PID, 启动时间)` 后仅温和发送 `SIGTERM` |
| `localhost:3000` / `8080` 冲突，分不清是哪个 Git Worktree 占着 | 零子进程读取内核套接字与 `PROC_PIDVNODEPATHINFO`，直接显示仓库名、Worktree 分支与局域网暴露状态 |
| 想跑 `32B` / `70B` 本地模型，不确定当前内存会不会直接触发 Swap 卡死 | 实时计算 Apple Silicon 5 路统一内存预算，在 `3B–120B` 纵向游标标尺上标出可流畅加载、紧平衡与超限档位 |
| 多个编程 Agent 和模型目录越来越大，不敢用传统清理器乱删 | 区分可重建缓存、硬链接共享权重、活跃占用与个人数据；工作区会话、凭据、记忆库硬编码只读保护 |
| 本地模型关掉后立刻复活，不知道被谁重新拉起 | 把进程、监听端口、实连 TCP 客户端与 `launchd` `KeepAlive` 守护合成证据链，按四级归属提供可恢复停用 |
| 磁盘空间口径对不上 Finder，担心删完也没腾出空间 | 44 格 APFS 游标光栅尺分开展示物理总容量、已归类文件、稀疏文件与真实可释放候选，执行后写持久化账本 |
| 想让终端脚本或 AI 助手自查本机健康，但绝不能给删除权限 | 内置只读 `cleannest --json` CLI（8 命令）与 15 工具只读 stdio `CleanNestMCP`，架构级物理隔离任何写入动作 |

## 下载与安装

**方式一：官方 Homebrew Tap（推荐开发者使用，自动配置 `cleannest` 只读 CLI）**

```bash
brew install --cask n9896027/tap/cleannest
```

**方式二：直接下载 Apple 公证安装包**

1. 前往官网 [cleannest.si](https://cleannest.si/)（通过 `dl.cleannest.si` 全球边缘镜像，中国大陆免代理高速直连）或 [GitHub 最新正式 Release](https://github.com/n9896027/CleanNest/releases/latest) 下载 **`CleanNest-0.15.0-75.pkg`**。
2. 对照同页 `SHA256SUMS` 校验文件摘要，双击打开 macOS 安装器确认安装至 `/Applications/CleanNest.app`（备用免安装归档为 `CleanNest-0.15.0-75.zip`）。
3. 普通安装、运行与应用内更新校验均使用 macOS 自带的 `pkgutil` 与 `spctl`，**不需要安装 Xcode、Command Line Tools、Homebrew 或终端工具**。

命令行只读诊断（Homebrew 安装后直接运行 `cleannest`，或在「设置 → 高级」一键创建 `~/.local/bin/cleannest` 软链）：

```bash
cleannest status
cleannest ports --worktrees-only
cleannest containers --json
cleannest orphans --json
cleannest doctor
```

系统要求与源码构建：

- **运行环境**：macOS 14 Sonoma 或更高版本（Universal 2 原生支持 Apple Silicon 与 Intel；`macOS 26+` 自动启用原生 Liquid Glass）
- **源码构建**：Xcode 16+（含 SwiftUI Macro 支持）
- **可选本机 AI 解释层**：Apple Silicon Mac 与 `127.0.0.1` 回环模型服务（如 oMLX / `mlx_lm.server`；不启用时全部扫描、控制与体检功能 100% 确定性运行）

```bash
git clone https://github.com/n9896027/CleanNest.git
cd CleanNest
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./build.sh
open build/CleanNest.app
```

## 安全、隐私与可替换本机 AI 边界

- **零云端遥测与零账号**：无账号体系、无广告 SDK、无后台埋点上传；唯一默认联网是每 24 小时查询一次 GitHub Releases（可在「设置 → 关于」随时关闭）。
- **硬编码禁区与废纸篓兜底**：`/System`、`/Library`、用户主目录本身、`/Volumes` 挂载卷及符号链接永远无法进入清理目标；所有文件清理默认移入 macOS 废纸篓，绝不调用 `rm -rf`。
- **身份双重复核（防 PID 复用与签名伪造）**：结束进程前强制二次核验 `(PID, proc_bsdinfo.pbi_start_tvsec)`；卸载桌面客户端前强制校验精确 Bundle ID、Signing ID、白名单 Team ID、`anchor apple generic` 与文件设备号/inode。
- **隔离的 XPC 扫描器**：磁盘遍历与证据索引运行在内嵌独立签名的 `CleanNestScanner.xpc` 中，无网络、无删除、无进程控制权限；崩溃或取消不会覆盖上一份完整结果。
- **可选回环 AI 永远零执行权**：仅允许连接显式 `http://127.0.0.1:<port>/v1` 并发送受限脱敏元数据，不读取文件内容；AI 只能补充文字说明，无法修改勾选、扩大扫描范围、结束进程或删除文件。

完整安全策略与私密漏洞上报渠道请查阅 [SECURITY.md](SECURITY.md) 与 [PRIVACY.md](PRIVACY.md)。

## 文档导航

| 文档 | 内容说明 |
| --- | --- |
| [0.14.9 验证记录](docs/VERIFICATION-0.14.9.md) | `dl.cleannest.si` 双通道免代理更新、HTTP 206 续传、`launchd` 守护追踪与 581 项测试证据 |
| [0.14.8 验证记录](docs/VERIFICATION-0.14.8.md) | Apple Silicon 统一内存去重、活动监视器口径对齐、`mlx-serve` 容错解析与 575 项测试证据 |
| [0.14.7 验证记录](docs/VERIFICATION-0.14.7.md) | 后台常驻内存 `-88.9%`（`47 MB`）、双端签名 `WidgetKit`、8 命令 CLI / 15 工具 MCP 与 572 项测试证据 |
| [0.14.6 验证记录](docs/VERIFICATION-0.14.6.md) | 黑曜薄膜 × 德化珠光白瓷双材质、7 维省空间与 4 大隐藏陷阱、超椭圆毛玻璃 HUD 与 525 项测试证据 |
| [0.14.2 验证记录](docs/VERIFICATION-0.14.2.md) | 零子进程静默门禁、一体式菜单栏与 `GUARD` 角标、6 类容器/Homebrew 治理、7 客户端 MCP 与 512 项测试证据 |
| [0.14.0 验证记录](docs/VERIFICATION-0.14.0.md) | 容器虚拟磁盘对账、Xcode 模拟器深层治理、CLI/MCP 受控接入助手与 504 项测试证据 |
| [0.13.2 验证记录](docs/VERIFICATION-0.13.2.md) | 钛银/黑曜石双模视觉、Liquid Glass、44 格游标尺、自由拖拽磁吸 HUD 与 495 项测试证据 |
| [0.13.0 验证记录](docs/VERIFICATION-0.13.0.md) | 五大工作区、孤儿进程树、Darwin 端口雷达、5 路内存沙箱、IOKit 体检、只读 CLI 与 MCP 3.0 |
| [架构说明](docs/ARCHITECTURE.md) | 模块分层、XPC 隔离、数据流向与高风险操作失败关闭边界 |
| [只读 MCP 3.0](docs/MCP.md) | 本机 stdio 接入配置、只读诊断工具（当前 15 项）与协议兼容边界 |
| [Agent 工作区](docs/AGENT_WORKSPACE.md) | 多 Agent 有界账本、运行拓扑证据、备份优先处置与只读保护规则 |
| [本机桌面 Agent 盘点](docs/AGENT_DESKTOP_INVENTORY.md) | 23 款桌面软件分类、12+3 款独立客户端签名证据、保护目录与验收边界 |
| [权限说明](docs/PERMISSIONS.md) | 完全磁盘访问、文件夹授权与 Developer ID 签名身份对 TCC 权限的影响 |
| [本机 AI](docs/LOCAL_AI.md) | MLX / oMLX 回环连接、发送字段白名单与零执行权边界 |
| [历史指标](docs/METRICS.md) | 60 秒采样、SQLite WAL 存储、保留周期与事故黑匣子边界 |
| [威胁模型](docs/THREAT_MODEL.md) | 保护资产、攻击面分析、失败关闭控制与明确不承诺事项 |
| [故障排查](docs/TROUBLESHOOTING.md) | 权限恢复、构建工具链、本地模型发现与传感器状态常见问题 |
| [本地化覆盖状态](docs/LOCALIZATION-STATUS.md) | 简体中文、繁體中文、English 三语 String Catalog 与严格源码门禁（当前 0.15.0 共 4,441 键） |
| [更新记录](CHANGELOG.md) | 历次正式版本与架构演进完整记录 |
| [参与贡献](CONTRIBUTING.md) | 开发规范、自动化门禁、PR 流程与安全红线 |

## 开发与诚实验证边界

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest
swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source
CLEANNEST_DEMO=1 DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNest
```

当前版本为 **0.15.0（Build 75）**，主仓开源代码采用 [GPL-3.0 License](LICENSE)（贡献者许可协议见 [CLA.md](CLA.md)，第三方参考实现见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)）。English、简体中文与繁體中文的 **4,441 键** String Catalog、格式化占位符及严格源码审计（0 缺失/0 待复审）以及 **598 项**本机自动化单测均已通过；日本語、Español 与 한국어 README 用于准确说明项目范围，不代表应用内完整界面已翻译为对应语种。静态代码检查、自动化单元测试与本机构建不等同于公证真机验收（含 `ControlCenter` 重载恢复、签名版 `WidgetKit` 后台刷新、48 小时常驻浸泡）、物理 Intel 实机、macOS 14 干净首装或第三方客户端真实卸载验收，相关边界均在 [CHANGELOG.md](CHANGELOG.md) 与各版本验证记录中如实披露。
