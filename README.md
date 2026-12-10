<div align="center">

<img src="docs/images/readme/app-icon.png" width="88" height="88" alt="CleanNest Icon">

# CleanNest

**面向 AI 开发工作流的 macOS 运行态诊断与可恢复空间治理工具。**
<br><sub>ADE（Agentic Development Environment，智能体开发环境）的底层运行态与空间护航层。</sub>

**简体中文** · [English](README.en.md) · [繁體中文](README.zh-TW.md) · [日本語](README.ja.md) · [Español](README.es.md) · [한국어](README.ko.md)

[![CI](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml)
[![CodeQL](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-0F172A?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6.0%2B-2563EB?logo=swift&logoColor=white)
[![GPLv3 License](https://img.shields.io/badge/License-GPLv3-38BDF8.svg)](LICENSE)

[官方网站 cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.15.1)](https://github.com/n9896027/CleanNest/releases/tag/v0.15.1) · [更新记录](CHANGELOG.md) · [0.15.1 验证记录](docs/VERIFICATION-0.15.1.md) · [文档导航](#文档导航) · [安全报告](SECURITY.md)

</div>

长时间使用 **Claude Code / Codex / Cursor** 后，窗口关了仍有孤儿 MCP 进程在后台悄悄吃内存；本地起了一堆监听端口，却分不清分别挂在哪个 **Git Worktree** 下；想在 **Apple Silicon** 上加载本地大模型，又判断不准和现有开发工具并跑还能塞下多大参数。CleanNest 把这些运行态问题和本机磁盘占用收进同一条可核验的证据链：**先看证据链、再由你决定，所有文件清理默认移入 macOS 废纸篓且可恢复**，AI 和命令行均无权替你执行删除。

### 快速安装

```bash
brew install --cask n9896027/tap/cleannest
```

- **Apple 公证安装包**：直接从 [GitHub Releases (`v0.15.1`)](https://github.com/n9896027/CleanNest/releases) 或 [cleannest.si](https://cleannest.si/)（国内免代理直连 `dl.cleannest.si`）下载 Universal 2 公证版 `CleanNest-0.15.1-76.pkg`，双击即可安装，无需 Xcode 或终端。
- **内置 17 工具只读 `CleanNestMCP`**：随应用附带只读 stdio MCP 服务与 9 命令只读 `cleannest` CLI，让 AI 编程助手直接审计磁盘占用、孤儿 MCP 进程、端口与 Git Worktree 映射、统一内存余量及 ADE 提示词上下文税/本地 CI 浪费，架构上不开放任何删除或强杀权限。

### 搭配 Doctor for Orca：在 Orca 侧栏查看运行态

如果你使用 [Orca](https://orca.dev) 常驻多个 AI Agent，可以搭配 [Doctor for Orca](https://orca.dev/plugins/n9896027/orca-doctor)（[Star / GitHub](https://github.com/n9896027/orca-doctor)，MIT）。安装 CleanNest 后，Doctor 会在 Orca 侧栏显示 30 分钟硬件温度曲线、5 路统一内存谱、风扇 RPM 与孤儿 MCP 计数；未安装 CleanNest 时，Doctor 使用 POSIX / macOS 基线指标。

在任意 Orca 对话框发送：`帮我安装并启用 Orca 插件 n9896027/orca-doctor`；也可以打开 [Deep Link](orca://plugins/n9896027.doctor?catalog=community)，或使用 CLI：

```bash
orca plugin install n9896027/orca-doctor
```

Doctor 的常规 7 维巡检由本地 Python 完成，不调用大模型；SQLite 检查严格只读，不写入 Orca 私有数据库，客户端设置只给 Orca `Settings` 菜单路径与复制清单。CleanNest 仍负责 macOS 运行态诊断与可恢复空间治理，两者可以独立使用，也可以按上述边界联动。

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="CleanNest 浅色总览界面：待确认清理证据链、磁盘候选与可恢复废纸篓记录">
      <p align="center"><sub><strong>证据链核对与可恢复清理（浅色模式）</strong> · 逐项列明待确认候选项与磁盘占用，文件清理默认移入 macOS 废纸篓并记录找回账本</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="CleanNest 深色总览界面：孤儿 MCP 进程提醒、监听端口与 Apple Silicon 统一内存余量">
      <p align="center"><sub><strong>孤儿 MCP、端口与统一内存诊断（深色模式）</strong> · 同屏定位未退出后台进程、局域网暴露端口与 <code>3B–120B</code> Apple Silicon 本地模型内存余量</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>演示数据（<code>CLEANNEST_DEMO=1</code>） · 本机真实运行界面 · 不包含用户文件、真实进程或私有模型信息</sub></p>

| 空间治理与恢复账本 | AI 运行控制与统一内存 | 容器与模拟器对账 | 开发体检与硬件状态 | 只读自动化接口 |
| --- | --- | --- | --- | --- |
| 7 维省空间诊断、4 类隐藏吞盘陷阱，SHA-256 废纸篓账本支持单项找回 | 孤儿 MCP 温和回收、零子进程端口与 Git Worktree 雷达、5 路 `3B–120B` 内存沙盘 | 6 类容器稀疏盘真实 APFS 块对账，数据卷硬只读保护，模拟器与 Homebrew 瘦身 | IOKit 电池与 NVMe 寿命探针、`< 8 KB` 事故黑匣子、4 项系统维护与 `ControlCenter` 复核 | 9 命令只读 `cleannest` CLI 与 17 工具只读 stdio `CleanNestMCP`（支持 7 款客户端一键接入） |

## v0.15.1（Build 76）更新重点

**`v0.15.1`（Build 76）** 是 **ADE 效能与上下文治理版**：在既有五大工作台、双材质界面、`-88.9%` 后台常驻内存治理、`dl.cleannest.si` 免代理双通道更新与系统维护闭环的基础上，零新增侧栏项引入硬编码隐私底座、LaunchAgent 四类只读深度体检、ADE 效能与上下文只读盘点以及项目构建产物热冷分层。本机 **698 项 XCTest**（0 失败，2 项按条件跳过）、`CleanNestSelfTest` 与三语 **4,606 键**严格源码审计（0 缺失，0 待复审）全部通过，完整变更见 [CHANGELOG.md](CHANGELOG.md)，发版前验证与未测边界见 [0.15.1 验证记录](docs/VERIFICATION-0.15.1.md)：

- **隐私底座与字节级 plist 白名单解析器**：新增不可配置的硬编码路径黑名单 `PrivacyPathDenylist`（最多 32 跳软链追踪与失败关闭），在文件打开前统一拦截 `.env*`、`.secrets`、`.ssh`、`.gnupg`、`.aws` 及含 `vault` 路径组件的目标。将三处 LaunchAgent plist 读取统一迁移至自写字节级白名单读取器 `LaunchdPlistAllowlistReader`（`512 KiB` 有界缓冲 + 退出前 `memset_s` 原地清零、8 层嵌套上限、绝不回退 `PropertyListSerialization`），按结构跳过 `EnvironmentVariables` 与非白名单键而不解码环境变量值。
- **LaunchAgent 四类只读深度体检**：在「电脑与环境体检」内嵌可查看 / 只读盘点视图，覆盖**失效定时任务**、**退出码 `127` 运行孤魂**、**`~/Library/LaunchAgents` 目录残余**（仅 `lstat` 不追软链）与**停用守护与冷权重**。严格保持只读与证据边界：不扣减 `healthScore`、不扩大清理资格，退出码 `127` 项仅给出可复制的 `launchctl bootout` 命令文本，绝不代用户执行卸载。
- **ADE 效能与上下文只读盘点**：内嵌于「AI 助手工作区」（零新增侧栏），全部能力均为**可查看 / 只读盘点**，绝不自动修改或清理提示词、技能、自动化或工作流文件：
  - **上下文税雷达**：可查看 `CLAUDE.md`、`AGENTS.md`、`GEMINI.md` 及 Orca Bot `SOUL.md`/`MEMORY.md` 的字节数、行数与**按字节估算**的近似 Token 数（非分词器精确统计），并只读盘点 `SKILL.md` frontmatter 超 `1 KB` 与副本漂移；
  - **Orca 自动化空跑检测**（仅主 App 与 `cleannest ade` CLI，不在 MCP 内拉起）：经代码签名校验与敏感 `prompt` 原地擦除后，可查看高频缺少 `--precheck` 的自动化任务，并**给出可复制的预检脚本模板**（不自动修改自动化配置）；
  - **本地 CI 工作流浪费扫描**：仅在用户授权本地工作区内流式扫描 `.github/workflows/*.yml|yaml`（跳过 `env:` 值、遇歧义语法 fail-closed 标为 `uncertain`、不联网），可查看缺少路径过滤或并发取消的工作流及 macOS runner 成本分级。
- **项目构建产物热冷分层与执行前复核**：通过固定路径 `/usr/bin/git` 只读探针将构建产物划分为 `.hot`（含 7 天热保护只读提示）、`.dormant`（休眠冷缓存）与 `.unknown`（未知）；休眠冷缓存默认不预选（`isRecommended == false`），仅在用户手动确认后移入废纸篓并支持 `CleanupExecutionLedger` 恢复，执行前实时复核 Git 活动与打开文件状态（出现新提交或工作区变脏时自动跳过），`.hot` 与 `.unknown` 全层不可勾选。
- **9 命令 CLI、17 工具 MCP 与纯文档 CI 快车道**：内置只读 `cleannest` CLI 扩展至 **9 命令**（新增 `cleannest ade [--json]`），只读 stdio `CleanNestMCP` 扩展至 **17 工具**（新增 `cleannest.ade_context_tax` 与 `cleannest.ci_workflow_audit`，并在 `cleannest.dev_doctor` 中追加脱敏深度体检摘要）；同步对齐 `skills/cleannest/` 技能规范、三语 **4,606 键**与 **698 项**自动化测试，并在 `.github/workflows/ci.yml` 引入 Fail-Closed 纯文档 Ubuntu 快车道。

## 六大核心能力与真实界面

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/runtime-ports.png" alt="零子进程端口与 Git Worktree 雷达界面">
      <br><strong>1. 零子进程端口与 Git Worktree 雷达</strong><br>
      <sub>直接调用 Darwin <code>proc_pidinfo</code> 枚举监听套接字，把 <code>3000 / 5173 / 8080 / 11434</code> 等端口反向映射到对应进程、工作目录与 Git Worktree 分支，并高亮标记 <code>0.0.0.0</code> 局域网暴露风险。</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/local-model-runtime.png" alt="Apple Silicon 统一内存沙盘与本地模型运行中心">
      <br><strong>2. 5 路统一内存沙盘与本地模型运行中心</strong><br>
      <sub>实时拆解 Wired / Active / Compressed / 模型常驻 / 空闲五路统一内存，通过纵向游标尺评估 <code>3B–120B</code> 量化模型余量；汇总 oMLX、MLX-LM、Ollama 与 LM Studio 的守护拓扑，并跨目录去重硬链接和 APFS 克隆权重。</sub>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/agent-workspace.png" alt="Agent 工作区账本与本机桌面客户端盘点">
      <br><strong>3. Agent 工作区与孤儿 MCP 进程治理</strong><br>
      <sub>为 Claude、Codex、Cursor 等常见编程 Agent 建立有界占用账本，结合代码签名盘点 23 款桌面软件；识别失去宿主父进程且长期静置的孤儿 MCP / Node / Python 进程树，复核 <code>(PID, 启动时间)</code> 后温和发送 <code>SIGTERM</code>。</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/system-alerts.png" alt="开发体检界面：IOKit 电池健康与 NVMe S.M.A.R.T. 寿命">
      <br><strong>4. 新机开发体检、实时遥测与事故黑匣子</strong><br>
      <sub>零子进程排查 Rosetta 2 仅 Intel 应用、失效用户 <code>LaunchAgents</code> 与 <code>PATH</code> 遮蔽；直读 <code>IOKit</code> 电池健康/功率及 NVMe S.M.A.R.T. 磨损寿命；高温或内存高压时自动保存 <code>&lt; 8 KB</code> 脱敏黑匣子快照。</sub>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/space-advisor.png" alt="7 维通俗省空间诊断与 4 大隐藏空间陷阱">
      <br><strong>5. 7 维省空间诊断 · 4 大隐藏吞盘陷阱 · 废纸篓账本</strong><br>
      <sub>定位系统临时签名死副本（<code>code_sign_clone</code>）、项目 <code>.turbo/.next</code> 缓存、卸载软件残留数据包与 <code>.mlx-serve</code> 模型目录；完整保留登录态、聊天记录与源码，所有清理一律移入 macOS 废纸篓并写入单项找回账本。</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/containers-simulators.png" alt="容器虚拟磁盘与 Xcode 模拟器治理">
      <br><strong>6. 容器与模拟器治理 · 9 命令 CLI · 17 工具 MCP</strong><br>
      <sub>对账 Docker / OrbStack / Podman 等 6 类虚拟磁盘的 APFS 物理块与稀疏体积，在数据卷 100% 硬只读保护下清理悬空缓存、旧版模拟器与 Homebrew 缓存；内置 9 命令只读 <code>cleannest</code> CLI 与 17 工具只读 stdio <code>CleanNestMCP</code>，支持 7 款客户端脱敏预览接入。</sub>
    </td>
  </tr>
</table>

## 从高频痛点到可复核证据

| 你在 Mac 上遇到的真实问题 | CleanNest 的确定性解法 |
| --- | --- |
| 关掉 IDE 后风扇仍在转，几十个孤儿 MCP 子进程留在后台吃内存 | 重建父子进程拓扑，排除活跃终端与 `launchd` 守护，核验 `(PID, 启动时间)` 后温和发送 `SIGTERM` |
| `localhost:3000` / `8080` 端口冲突，分不清属于哪个 Git Worktree | 零子进程读取内核套接字与 `PROC_PIDVNODEPATHINFO`，直接列出仓库名、Worktree 分支与局域网暴露状态 |
| 想跑 `32B` 或 `70B` 本地模型，不确定会不会直接把内存顶进 Swap | 实时核算 Apple Silicon 5 路统一内存余量，在 `3B–120B` 纵向游标尺上标注流畅、紧平衡与超限档位 |
| 编程 Agent 和本地模型越占越大，不敢交给盲删型清理器处理 | 区分可重建缓存、硬链接共享权重与个人数据；工作区会话、凭据和记忆库默认硬编码只读保护 |
| 关掉本地模型后立刻被重新拉起，查不出后台谁在托管 | 关联进程、监听端口、活跃 TCP 连接与 `launchd` `KeepAlive` 配置，按四级归属提供可恢复停用 |
| 清理前后空间读数和 Finder 对不上，怀疑删完没真释放 | 用 44 格 APFS 游标尺拆开展示物理总容量、已归类文件、稀疏体积与真实可释放候选，执行后写持久化账本 |
| 想让脚本或 AI 助手排查本机状态，但绝不能赋予删文件权限 | 内置 9 命令只读 `cleannest --json` CLI 与 17 工具只读 stdio `CleanNestMCP`，二进制层不编译写入与删除能力 |

## 界面视觉与双材质设计

CleanNest 提供浅色与深色两套原生 macOS 材质主题，兼顾长时间盯盘的可读性与状态分层：

- **德化珠光白瓷（默认浅色）**：以低刺眼暖白瓷面为基底，结合柔和的 Akoya 母贝微光边框与内凹素胎槽位，把高优先级的风险提醒和待确认候选从普通状态信息中区分出来。
- **黑曜薄膜（Obsidian Halo 深色）**：采用消光深色舞台与单焦点薄膜干涉高光边，搭配 3D 珍珠游标尺和 44 格 APFS 光栅刻度，适合夜间开发时快速扫视内存余量与异常告警。
- **常驻轻量化形态**：提供 `22pt` 超椭圆毛玻璃桌面轻卡片、双端签名 `WidgetKit` 系统小组件、防刘海 `GUARD` 一体式菜单栏，并在 `macOS 26+` 自动启用原生 Liquid Glass 材质。

## 下载与安装

> [!IMPORTANT]
> 官方 Universal 2（`arm64 + x86_64`）安装包由 Developer ID Application / Installer 签名、Apple 公证并装订票据。请认准官方 Homebrew Tap（`brew install --cask n9896027/tap/cleannest`）、[GitHub Releases (`v0.15.1`)](https://github.com/n9896027/CleanNest/releases) 或官网 [cleannest.si](https://cleannest.si/)。CI 产出的 ad-hoc 构建仅用于自动化测试，不作为用户安装包分发。

**方式一：官方 Homebrew Tap（推荐开发者，自动配置 9 命令只读 `cleannest` CLI）**

```bash
brew install --cask n9896027/tap/cleannest
```

**方式二：直接下载 Apple 公证安装包**

1. 前往 [GitHub Releases (`v0.15.1`)](https://github.com/n9896027/CleanNest/releases/tag/v0.15.1) 或官网 [cleannest.si](https://cleannest.si/)（`dl.cleannest.si` 全球边缘镜像，中国大陆免代理高速直连）下载 **`CleanNest-0.15.1-76.pkg`**（免安装备用包为 `CleanNest-0.15.1-76.zip`）。
2. 对照同页 `SHA256SUMS` 校验文件摘要，双击 PKG 按 macOS 安装器提示安装到 `/Applications/CleanNest.app`。
3. 普通安装、运行及应用内更新校验仅调用系统自带的 `pkgutil` 和 `spctl`，**不需要安装 Xcode、Command Line Tools、Homebrew 或打开终端**。

**只读 CLI 与 17 工具 MCP**

Homebrew 安装后可直接运行 9 命令只读 `cleannest` CLI（PKG 安装可在「设置 → 高级」一键创建 `~/.local/bin/cleannest` 软链）；同页也支持为 Claude Desktop、Cursor、Claude Code、Codex、Windsurf、Gemini CLI 与 Zed 一键预览并写入只读 `CleanNestMCP` 配置（详见 [docs/MCP.md](docs/MCP.md)）：

```bash
cleannest status
cleannest ports --worktrees-only
cleannest orphans --json
cleannest advisor --json
cleannest containers --json
cleannest doctor
cleannest ade --json
```

**系统要求与源码构建**

- **运行环境**：macOS 14 Sonoma 及以上（Universal 2 原生支持 Apple Silicon 与 Intel；`macOS 26+` 自动启用原生 Liquid Glass）
- **源码构建**：Xcode 16+（含 SwiftUI Macro 支持）
- **可选本机 AI 解释层**：Apple Silicon Mac 搭配 `127.0.0.1` 回环模型服务（如 oMLX 或 `mlx_lm.server`；不启用时所有扫描、控制与体检功能 100% 离线确定性运行）

```bash
git clone https://github.com/n9896027/CleanNest.git
cd CleanNest
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./build.sh
open build/CleanNest.app
```

## 安全、隐私与可替换本机 AI 边界

- **零云端遥测与零账号**：无账号体系、无广告 SDK、无后台埋点上报；唯一默认联网动作是每 24 小时检查一次新版本（可在「设置 → 关于」随时关闭）。
- **硬编码禁区与废纸篓兜底**：系统根路径（`/System` 与 `/Library`）、用户主目录本身，以及 `/Volumes` 挂载卷和任何符号链接都无法进入清理目标；所有文件清理默认移入 macOS 废纸篓，绝不调用 `rm -rf`。
- **身份双重复核（防 PID 复用与签名伪造）**：结束进程前强制二次核验 `(PID, proc_bsdinfo.pbi_start_tvsec)`；卸载桌面客户端前必须同时通过精确 Bundle ID、Signing ID 与白名单 Team ID 校验，并核实 `anchor apple generic` 及文件设备号/inode。
- **隔离的 XPC 扫描器**：磁盘遍历与证据索引运行在内嵌独立签名的 `CleanNestScanner.xpc` 内，无网络、无删除且无进程控制权限；扫描崩溃或取消不会覆盖上一份完整快照。
- **可选回环 AI 永远零执行权**：仅允许连接显式 `http://127.0.0.1:<port>/v1` 并发送受限脱敏元数据，不读取文件内容；AI 只能补充文字解释，无法修改勾选、扩大扫描范围、结束进程或删除文件。

完整安全策略与私密漏洞上报渠道见 [SECURITY.md](SECURITY.md) 与 [PRIVACY.md](PRIVACY.md)。

## 文档导航

| 文档 | 内容说明 |
| --- | --- |
| [0.15.1 验证记录](docs/VERIFICATION-0.15.1.md) | 隐私黑名单与字节级 plist 读取、LaunchAgent 四类深度体检、ADE 效能与上下文只读盘点、构建产物热冷分层、9 命令 CLI / 17 工具 MCP 与 698 项测试证据 |
| [0.14.9 验证记录](docs/VERIFICATION-0.14.9.md) | `dl.cleannest.si` 双通道免代理更新、HTTP 206 续传、`launchd` 守护追踪与 581 项测试证据 |
| [0.14.8 验证记录](docs/VERIFICATION-0.14.8.md) | Apple Silicon 统一内存去重、活动监视器口径对齐、`mlx-serve` 容错解析与 575 项测试证据 |
| [0.14.7 验证记录](docs/VERIFICATION-0.14.7.md) | 后台常驻内存 `-88.9%`（`47 MB`）、双端签名 `WidgetKit`、8 命令 CLI / 15 工具 MCP 与 572 项测试证据 |
| [0.14.6 验证记录](docs/VERIFICATION-0.14.6.md) | 黑曜薄膜 × 德化珠光白瓷双材质、7 维省空间与 4 大隐藏陷阱、超椭圆毛玻璃 HUD 与 525 项测试证据 |
| [0.14.2 验证记录](docs/VERIFICATION-0.14.2.md) | 零子进程静默门禁、一体式菜单栏与 `GUARD` 角标、6 类容器/Homebrew 治理、7 客户端 MCP 与 512 项测试证据 |
| [0.14.0 验证记录](docs/VERIFICATION-0.14.0.md) | 容器虚拟磁盘对账、Xcode 模拟器深层治理、CLI/MCP 受控接入助手与 504 项测试证据 |
| [0.13.2 验证记录](docs/VERIFICATION-0.13.2.md) | 钛银/黑曜石双模视觉、Liquid Glass、44 格游标尺、自由拖拽磁吸 HUD 与 495 项测试证据 |
| [0.13.0 验证记录](docs/VERIFICATION-0.13.0.md) | 五大工作区、孤儿进程树、Darwin 端口雷达、5 路内存沙箱、IOKit 体检、只读 CLI 与 MCP 3.0 |
| [架构说明](docs/ARCHITECTURE.md) | 模块分层、XPC 隔离、数据流向与高风险操作失败关闭边界 |
| [只读 MCP 3.0](docs/MCP.md) | 本机 stdio 接入配置、只读诊断工具（二进制内置 17 项）与协议兼容边界 |
| [Agent 工作区](docs/AGENT_WORKSPACE.md) | 多 Agent 有界账本、运行拓扑证据、备份优先处置与只读保护规则 |
| [本机桌面 Agent 盘点](docs/AGENT_DESKTOP_INVENTORY.md) | 23 款桌面软件分类、12+3 款独立客户端签名证据、保护目录与验收边界 |
| [权限说明](docs/PERMISSIONS.md) | 完全磁盘访问、文件夹授权与 Developer ID 签名身份对 TCC 权限的影响 |
| [本机 AI](docs/LOCAL_AI.md) | MLX / oMLX 回环连接、发送字段白名单与零执行权边界 |
| [历史指标](docs/METRICS.md) | 60 秒采样、SQLite WAL 存储、保留周期与事故黑匣子边界 |
| [威胁模型](docs/THREAT_MODEL.md) | 保护资产、攻击面分析、失败关闭控制与明确不承诺事项 |
| [故障排查](docs/TROUBLESHOOTING.md) | 权限恢复、构建工具链、本地模型发现与传感器状态常见问题 |
| [本地化覆盖状态](docs/LOCALIZATION-STATUS.md) | 简体中文、繁體中文、English 三语 String Catalog 与严格源码门禁（当前 v0.15.1 共 4,606 键） |
| [更新记录](CHANGELOG.md) | 历次正式版本与架构演进完整记录 |
| [参与贡献](CONTRIBUTING.md) | 开发规范、自动化门禁、PR 流程与安全红线 |

## 开发与诚实验证边界

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest
swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source
CLEANNEST_DEMO=1 DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNest
```

当前正式版本为 **`v0.15.1`（Build 76）**，主仓开源代码采用 [GPL-3.0 License](LICENSE)（贡献者许可协议见 [CLA.md](CLA.md)，第三方参考实现见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)）。English、简体中文与繁體中文的 **4,606 键** String Catalog 已通过格式化占位符与严格源码审计（0 缺失 / 0 待复审），**698 项**本机自动化单测（0 失败，2 项按条件跳过）与 `CleanNestSelfTest` 也全部通过；日本語、Español 与 한국어 README 仅说明项目范围，不代表应用内完整界面已翻译为对应语种。静态代码检查、自动化单元测试、Core/Store 探针、演示截图与本机构建不等同于全按钮人工 GUI 状态矩阵穷举、真机键盘/VoiceOver 走查或长期真机浸泡（如 48 小时墙钟连续常驻），也不替代物理 Intel 真机、无电池/无风扇 Mac、macOS 14 干净首装或第三方客户端真实卸载验收，相关边界均在 [CHANGELOG.md](CHANGELOG.md) 与 [0.15.1 验证记录](docs/VERIFICATION-0.15.1.md) 中如实披露。
