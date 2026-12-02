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
[![MIT License](https://img.shields.io/badge/License-MIT-38BDF8.svg)](LICENSE)

[官方网站 cleannest.si](https://cleannest.si/) · [下载正式版](https://github.com/n9896027/CleanNest/releases/latest) · [0.13.2 验证记录](docs/VERIFICATION-0.13.2.md) · [文档导航](#文档导航) · [安全报告](SECURITY.md)

</div>

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="CleanNest 0.13.2 驾驶舱（冷冽钛银 · 电光钴蓝默认浅色模式）">
      <p align="center"><sub><strong>冷冽钛银 · 电光钴蓝（默认浅色）</strong> · 44 格 APFS 游标光栅尺与硬件遥测顶栏</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="CleanNest 0.13.2 驾驶舱（深空黑钛 · 冰川青深色模式）">
      <p align="center"><sub><strong>深空黑钛 · 冰川青（深色棱镜）</strong> · 原生 Liquid Glass 与零装饰高对比度排版</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>演示数据（<code>CLEANNEST_DEMO=1</code>） · 本机真实运行界面 · 不包含用户文件、真实进程或私有模型信息</sub></p>

CleanNest 不是套上 AI 文案的传统清理器。它专为同时运行 Claude Code、Codex、Cursor、多分支 Git Worktree、oMLX / Ollama 本地模型与各类开发工具的 Mac 设计：看清谁在占空间、哪个孤儿 MCP 仍在吃内存、端口绑在哪个 Worktree、统一内存还能塞下多大模型、硬件健康是否退化，以及哪些内容可以安全移入废纸篓并随时恢复。

| 驾驶舱与桌面 HUD | AI 运行控制面 | 统一内存与本地模型 | 证据化空间治理 | 开发体检与自动化 |
| --- | --- | --- | --- | --- |
| 44 格 APFS 游标尺、实时遥测、自由拖拽磁吸悬浮窗 | 孤儿 MCP 进程树清理、Darwin 端口与 Worktree 雷达 | 5 路统一内存沙箱、`3B–120B` 游标标尺、跨库权重去重 | XPC 隔离扫描、活跃保护、SHA-256 去重、废纸篓账本 | IOKit 电池/NVMe 寿命、黑匣子快照、只读 CLI 与 13 工具 MCP |

> [!IMPORTANT]
> 官方安装包由 Developer ID Application / Installer 签名、Apple 公证并装订票据（Universal 2：`arm64 + x86_64`），请认准 [GitHub Releases](https://github.com/n9896027/CleanNest/releases/latest) 或 [cleannest.si](https://cleannest.si/)。CI 产出的 ad-hoc 构建仅用于自动化验证，不属于用户安装包。

## 0.13.2（Build 62）：冷冽钛银 · 深空黑钛双模光学升级与磁吸桌面 HUD

**0.13.2（Build 62）** 在 **0.13.0 AI 运行控制面** 基础上完成全界面光学精修与桌面悬浮窗交互升级，495 项自动化测试、三语 3,621 键严格源码审计与内置自检全部通过（详见 [0.13.2 验证记录](docs/VERIFICATION-0.13.2.md) 与 [0.13.0 验证记录](docs/VERIFICATION-0.13.0.md)）：

- **双模精密仪器视觉与全新光学圆环标识**：彻底移除旧版绿色叶片视觉，启用「冷冽钛银 · 电光钴蓝」默认浅色（`#E5EBF3` 画布、`#F9FBFF` 卡片、`#0F172A` 钛黑主操作、`#2563EB` 电光钴蓝）与「深空黑钛 · 冰川青」深色模式（`#090C13` 黑曜石基底、`#38BDF8` 冰川青光束），配套重绘多层折射光学圆环 `AppIcon` 与侧栏徽标。
- **macOS 原生 Liquid Glass 与 44 格游标刻度体系**：在 `macOS 26+` 启用原生 `.glassEffect` 与 `.buttonStyle(.glass)`（次级操作去色偏校准），在 `macOS 14–15` 无缝回退 `0kzh/glisse` 高斯折射玻璃；驾驶舱新增 **44 格 APFS 容量游标光栅尺** 与硬件遥测顶栏，本地模型页升级 **`3B–120B` 纵向游标模型适配标尺**。
- **桌面小组件任意拖拽与兄弟边缘磁吸**：修复 `NSHostingView` 菜单与交互玻璃拦截窗口背景拖拽的问题。现在未锁定时无需先激活窗口即可一键直拖，支持 **7pt 兄弟小组件边缘与顶底对齐磁吸**（拖拽时按住 `⌥ Option` 临时关闭磁吸）及跨多显示器自由移动。
- **延续 0.13.0 核心运行控制面**：五大任务工作区、孤儿 MCP / 子进程温和回收器、零子进程 Darwin 套接字端口与 Git Worktree 雷达、Apple Silicon 5 路统一内存预算沙箱、`IOKit` 电池与 NVMe S.M.A.R.T. 新机开发体检、`< 8 KB` 异常事故黑匣子、只读 `cleannest` CLI 以及扩展至 **13 个工具的只读 MCP 3.0**。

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
      <img src="docs/images/readme/cleanup-review.png" alt="证据化安全清理与钛黑复核底栏（冷冽钛银模式）">
      <br><strong>5. 证据优先空间治理与废纸篓恢复账本</strong><br>
      <sub>独立签名 XPC 服务隔离扫描，执行前二进制索引复核活跃占用，完整 SHA-256 校验重复文件；个人文件永不默认勾选，所有清理走 macOS 废纸篓并写入可单项恢复的执行账本。</sub>
    </td>
    <td width="50%">
      <br><strong>6. 自由拖拽桌面 HUD · 只读 CLI · 13 工具 MCP 3.0</strong><br><br>
      <sub>• <strong>双轨小组件</strong>：内置任意拖拽、7pt 边缘磁吸、跨屏自适应的 Liquid Glass 桌面悬浮窗，以及原生 macOS <code>WidgetKit</code> 小组件。<br>• <strong>只读 CLI（<code>cleannest</code>）</strong>：支持 <code>status</code>、<code>ports</code>、<code>orphans</code>、<code>doctor</code>、<code>scan --dry-run --json</code>，零删除代码路径。<br>• <strong>只读 MCP 3.0（<code>CleanNestMCP</code>）</strong>：通过本地 stdio 向 Claude Desktop / Cursor / Codex 暴露 13 个有界脱敏诊断工具，零网络监听。</sub>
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
| 想让终端脚本或 AI 助手自查本机健康，但绝不能给删除权限 | 内置只读 `cleannest --json` CLI 与 13 工具只读 stdio `CleanNestMCP`，架构级物理隔离任何写入动作 |

## 下载与安装

1. 前往 [GitHub 最新正式 Release](https://github.com/n9896027/CleanNest/releases/latest) 或官网 [cleannest.si](https://cleannest.si/) 下载 **`CleanNest-0.13.2-62.pkg`**。
2. 对照同页 `SHA256SUMS` 校验文件摘要，双击打开 macOS 安装器确认安装至 `/Applications/CleanNest.app`（备用免安装归档为 `CleanNest-0.13.2-62.zip`）。
3. 普通安装、运行与应用内更新校验均使用 macOS 自带的 `pkgutil` 与 `spctl`，**不需要安装 Xcode、Command Line Tools、Homebrew 或终端工具**。

命令行只读诊断（安装后立即可用）：

```bash
/Applications/CleanNest.app/Contents/Helpers/cleannest status
/Applications/CleanNest.app/Contents/Helpers/cleannest ports --worktrees
/Applications/CleanNest.app/Contents/Helpers/cleannest orphans --json
/Applications/CleanNest.app/Contents/Helpers/cleannest doctor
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
| [0.13.2 验证记录](docs/VERIFICATION-0.13.2.md) | 钛银/黑曜石双模视觉、Liquid Glass、44 格游标尺、自由拖拽磁吸 HUD 与 495 项测试证据 |
| [0.13.0 验证记录](docs/VERIFICATION-0.13.0.md) | 五大工作区、孤儿进程树、Darwin 端口雷达、5 路内存沙箱、IOKit 体检、只读 CLI 与 MCP 3.0 |
| [架构说明](docs/ARCHITECTURE.md) | 模块分层、XPC 隔离、数据流向与高风险操作失败关闭边界 |
| [只读 MCP 3.0](docs/MCP.md) | 本机 stdio 接入配置、全部 13 个只读诊断工具与协议兼容边界 |
| [Agent 工作区](docs/AGENT_WORKSPACE.md) | 多 Agent 有界账本、运行拓扑证据、备份优先处置与只读保护规则 |
| [本机桌面 Agent 盘点](docs/AGENT_DESKTOP_INVENTORY.md) | 23 款桌面软件分类、12+3 款独立客户端签名证据、保护目录与验收边界 |
| [权限说明](docs/PERMISSIONS.md) | 完全磁盘访问、文件夹授权与 Developer ID 签名身份对 TCC 权限的影响 |
| [本机 AI](docs/LOCAL_AI.md) | MLX / oMLX 回环连接、发送字段白名单与零执行权边界 |
| [历史指标](docs/METRICS.md) | 60 秒采样、SQLite WAL 存储、保留周期与事故黑匣子边界 |
| [威胁模型](docs/THREAT_MODEL.md) | 保护资产、攻击面分析、失败关闭控制与明确不承诺事项 |
| [故障排查](docs/TROUBLESHOOTING.md) | 权限恢复、构建工具链、本地模型发现与传感器状态常见问题 |
| [本地化覆盖状态](docs/LOCALIZATION-STATUS.md) | 简体中文、繁體中文、English 三语 3,621 键 String Catalog 与严格源码门禁 |
| [更新记录](CHANGELOG.md) | 历次正式版本与架构演进完整记录 |
| [参与贡献](CONTRIBUTING.md) | 开发规范、自动化门禁、PR 流程与安全红线 |

## 开发与诚实验证边界

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest
swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source
CLEANNEST_DEMO=1 DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNest
```

当前正式版本为 **0.13.2（Build 62）**，开源代码采用 [MIT License](LICENSE)（第三方依赖与参考实现见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)）。English、简体中文与繁體中文的 String Catalog、格式化占位符及严格源码审计已全部通过；日本語、Español 与 한국어 README 用于准确说明项目范围，不代表应用内完整界面已翻译为对应语种。自动化测试与 Apple Silicon 签名公证构建不等同于物理 Intel 实机、macOS 14 干净首装或第三方客户端真实卸载验收，相关边界均在各版本验证记录中如实披露。
