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

[官方网站 cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.23.0)](https://github.com/n9896027/CleanNest/releases/tag/v0.23.0) · [更新记录](CHANGELOG.md) · [0.23.0 验证记录](docs/VERIFICATION-0.23.0.md) · [文档导航](#文档导航) · [安全报告](SECURITY.md)

</div>

长时间使用 **Claude Code / Codex / Cursor** 后，窗口关了仍有孤儿 MCP 进程在后台悄悄吃内存；本地起了一堆监听端口，却分不清分别挂在哪个 **Git Worktree** 下；想在 **Apple Silicon** 上加载本地大模型，又判断不准和现有开发工具并跑还能塞下多大参数。CleanNest 把这些运行态问题和本机磁盘占用收进同一条可核验的证据链：**先看证据链、再由你决定，所有文件清理默认移入 macOS 废纸篓且可恢复**；17 项免费只读 MCP 工具与 9 命令 CLI 严格零写权限，Pro 令牌化协同工具则通过内核签名校验 UDS、原生审批卡与废纸篓原位回滚实现受控协作。

### 快速安装

```bash
brew install --cask n9896027/tap/cleannest
```

- **Apple 公证安装包**：直接从 [GitHub Releases (`v0.23.0`)](https://github.com/n9896027/CleanNest/releases) 或 [cleannest.si](https://cleannest.si/)（国内免代理直连 `dl.cleannest.si`）下载 Universal 2 公证版 `CleanNest-0.23.0-89.pkg`，双击即可安装，无需 Xcode 或终端。
- **内置 22 工具 `CleanNestMCP`（17 只读 + 5 Pro 令牌化协同）**：随应用附带 9 命令严格只读 `cleannest` CLI 与 22 工具 stdio MCP 服务（`CleanNestMCP` 零链接 `CleanNestMutation`）：17 项永久免费只读工具供 AI 审计磁盘、孤儿进程、端口与 Worktree、统一内存及 ADE/CI 浪费；5 项 Pro 令牌化协同工具经内核签名校验的本地 UDS 路由至 `CleanNest.app`，零路径/零 PID 参数、分级原生审批、废纸篓优先且永久免锁原位回滚，支持 10 款客户端与 4 技能目录一键接入。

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
      <img src="docs/images/readme/cosmic-whale-overview.png" alt="CleanNest 星海鲲鹏旗舰皮肤总览：1600p 10-bit HEVC 破云巨鲸与吸积盘电影母片、暖曜玻璃操控台与实时系统遥测">
      <p align="center"><sub><strong>星海鲲鹏（Cosmic Sovereign · Pro 旗舰）</strong> · <code>2560×1600 30fps 10-bit HEVC</code> 硬件零拷贝直解电影母片（内置 <code>33.6 MB</code>）配暖曜极简操控台</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/settings-three-skins.png" alt="CleanNest 设置页三阶界面皮肤与电影级背景素材状态：免费 Aurora / Classic 自由切换、Pro 星海鲲鹏与 33.6 MB 1600p 内置母片">
      <p align="center"><sub><strong>三阶皮肤自由切换与离线素材状态</strong> · 免费开放默认 <code>Aurora</code> 与零 Metal <code>Classic</code>，Pro 专享 <code>Cosmic Sovereign</code>（4K 离线槽位预留）</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/cosmic-menubar-popovers.png" alt="CleanNest 菜单栏双弹窗：本地模型运行中心与实时硬件监测">
      <p align="center"><sub><strong>暖曜菜单栏双弹窗（本地模型 + 实时监测）</strong> · 零黑框真实圆角，一屏直览推理服务拓扑与 6 路核心遥测</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cosmic-floating-capsule.png" alt="CleanNest 桌面悬浮遥测胶囊与三张桌面轻卡片：浅色系统偏好下自动锁定深曜高对比">
      <p align="center"><sub><strong>悬浮遥测胶囊与桌面三轻卡片</strong> · 真实透明圆角，浅色系统偏好下自动锁定深曜高对比（<code>16.22:1–18.71:1</code>）</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>演示数据（<code>CLEANNEST_DEMO=1</code>） · 本机真实运行界面 · 不包含用户文件、真实进程或私有模型信息</sub></p>

| 空间治理与恢复账本 | AI 运行控制与统一内存 | 容器与模拟器对账 | 开发体检与硬件状态 | AI 与命令行接口 |
| --- | --- | --- | --- | --- |
| 7 维省空间诊断、4 类隐藏吞盘陷阱，SHA-256 废纸篓账本支持单项找回 | 孤儿 MCP 温和回收、零子进程端口与 Git Worktree 雷达、5 路 `3B–120B` 内存沙盘 | 6 类容器稀疏盘真实 APFS 块对账，数据卷硬只读保护，模拟器与 Homebrew 瘦身 | IOKit 电池与 NVMe 寿命探针、`< 8 KB` 事故黑匣子、4 项系统维护与 `ControlCenter` 复核 | 9 命令只读 `cleannest` CLI 与 22 工具 stdio `CleanNestMCP`（17 只读 + 5 Pro 令牌化，支持 10 客户端 / 4 技能目录） |

## v0.23.0（Build 89）更新重点

**`v0.23.0`（Build 89）** 正式推出面向个人 AI 的 **Agent-Native 协同控制面**，并同步完成**免费核心感知与 MCP 协议底座校准**。`CleanNestMCP` 工具总数扩充至 **22 项**（完整保留 17 项永久免费只读工具，新增 5 项 Pro 两阶段令牌化受控协同工具），`CleanNestMCP` 与 `CleanNestCLI` 二进制仍严格零链接 `CleanNestMutation`。全套更新零修改保留 `.pkg` 安装器与更新弹窗（`0 diff`），并通过本机 **1,217 项 XCTest**（0 失败，2 项条件跳过，新增 `defaults domains` 为 0，`AgentNativeProSecurityAndExecutionTests` 连续 10/10 全绿）、`CleanNestSelfTest`、`Tests/ReleaseFixtures/offline.py`、双目录三语 **7,336 键**严格源码审计（0 缺失 / 0 待复审 / 英文 0 汉字泄漏）、无障碍静态审计（0 告警，94 文件）与 `Tools/check-ui.py --strict`（216 渲染 / 1,852 关键帧 / 最小标题对比度 16.21 / 0 紫偏 / 0 错误）。完整变更见 [CHANGELOG.md](CHANGELOG.md)，实测与未测边界见 [0.23.0 验证记录](docs/VERIFICATION-0.23.0.md)：

- **Agent-Native 令牌化控制面（22 工具：17 免费只读 + 5 Pro 协同）**：新增 `pro_discover_candidates`、`pro_submit_plan`、`pro_plan_status`、`pro_undo_transaction`、`pro_manage_preferences`，严格零路径/零 PID 参数与正则短效 HMAC 令牌；所有变更经 `0700`/`0600` 本地 Unix Domain Socket 结合 `LOCAL_PEERTOKEN` 与内核 `SecCodeCheckValidity`（锁定 `Identifier=com.zone.cleannest.mcp`）转发主 App 串行执行；返回 APFS 三口径收据，坚持废纸篓优先与**永久免许可证锁**事务原位回滚；内置退出触发式延迟清理队列、只增不减跨 AI 保护盾、Tier 1 原生确认卡与 **10 款客户端 / 4 技能目录**接入向导（内置 `781` 字节轻量 `SKILL.md`）。
- **免费核心感知与协议校准**：MCP 协议支持 `2026-07-28` 及 `2024-11-05` 等多版本日期降级协商，快照工具新增 `fresh` 参数与自动 `lstat`/TTL 防陈旧校验；新增 7 类 AI 开发者真实大头目录活/死拆分（Orca 会话、Codex 会话、无主 MLX KV、uv、pnpm 硬链分流、Homebrew 已装下载、Hugging Face Hub 脱链与旧修订块）；强化 `code_sign_clone` 扫描期 `lsof` 活跃占锁二分、孤儿进程树祖先状态向下传递与 `toolchains` 跨模块保护一致性。
- **对称发布验签闭环**：`build.sh` 与 `scripts/verify-release-candidate.sh` 在 `.app` 与 `.pkg` 展开包两端对称校验 `CleanNestMCP` 签名 `Identifier=com.zone.cleannest.mcp` 及 macOS 14.0+ `CNShaders.metallib`；`AppUpdate*.swift`、`scripts/build-installer.sh` 及 `scripts/installer/` 保持 `0 diff`。

## 六大核心能力与真实界面

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/runtime-ports.png" alt="零子进程端口与 Git Worktree 雷达界面">
      <br><strong>1. 零子进程端口与 Git Worktree 雷达</strong><br>
      <sub>直接调用 Darwin <code>proc_pidinfo</code> 枚举监听套接字，把 <code>3000 / 5173 / 8080 / 11434</code> 等端口反向映射到对应进程、工作目录与 Git Worktree 分支，并高亮标记 <code>0.0.0.0</code> 局域网暴露风险。</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/local-model-runtime.png" alt="本地模型运行中心：本机推理服务拓扑、模型目录占用与活跃权重保护">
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
      <br><strong>6. 容器与模拟器治理 · 9 命令 CLI · 22 工具 MCP</strong><br>
      <sub>对账 Docker / OrbStack / Podman 等 6 类虚拟磁盘的 APFS 物理块与稀疏体积，在数据卷 100% 硬只读保护下清理悬空缓存、旧版模拟器与 Homebrew 缓存；内置 9 命令只读 <code>cleannest</code> CLI 与 22 工具 stdio <code>CleanNestMCP</code>（17 只读 + 5 Pro 令牌化协同），支持 10 款客户端与 4 技能目录脱敏预览接入。</sub>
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
| 想让脚本或 AI 助手排查或受控协作清理，但绝不能赋予任意删文件权限 | 内置 9 命令严格只读 `cleannest` CLI 与 22 工具 stdio `CleanNestMCP`（17 免费只读 + 5 Pro 令牌化协同；MCP 二进制零链接 `CleanNestMutation`，所有受控执行经 UDS 签名验签、原生确认卡与废纸篓原位回滚） |

## 界面视觉与三阶皮肤架构

CleanNest 采用三阶皮肤体系，免费版核心清理、卸载、Agent Worktree / 模型瘦身、只读热功耗、菜单栏与桌面轻卡片 **100% 无锁**，并支持 5 大宿主实时联动与稳固零晃动悬停交互：

| 档位与皮肤 | 权益归属 | 核心特性与能耗边界 |
| --- | --- | --- |
| **极光玻璃（Aurora）** | **免费默认**（自 `v0.22.0` 下放免费） | 曜黑极光（`#06070B`）与暖白瓷（`#F8F6F1`）多层光学玻璃、原生 Metal 极光核心、`LiveSurfaceGate` 退后台 `0.00 FPS` 冻结，完整支持系统 / 亮色 / 暗色模式 |
| **经典清晰（Classic）** | **免费可选** | 纯平高对比实色画布与 2D 静态 60 刻度双环仪表，严格零 Metal 初始化、全程 `0.00 FPS`，适合极致续航 |
| **星海鲲鹏（Cosmic Sovereign）** | **Pro 离线许可专享**（`$19` Founding Pro / `$79` Team Pack，支持纯内存免费试穿） | 卡冈图雅吸积云海与破云巨鲸 `2560×1600 30fps 10-bit HEVC (hvc1)` 零拷贝直解引擎（内置 `33.6 MB` 无 B 帧无缝循环母片）、暖曜极简玻璃操控台（浅色系统偏好下桌面浮窗自动锁定深曜高对比 `16.22:1–18.71:1`）、零视差零磁吸稳固交互、退后台瞬冻 `0.00 FPS` 并释放解码器 |

## 下载与安装

> [!IMPORTANT]
> 官方 Universal 2（`arm64 + x86_64`）安装包由 Developer ID Application / Installer 签名、Apple 公证并装订票据。请认准官方 Homebrew Tap（`brew install --cask n9896027/tap/cleannest`）、[GitHub Releases (`v0.23.0`)](https://github.com/n9896027/CleanNest/releases) 或官网 [cleannest.si](https://cleannest.si/)。CI 产出的 ad-hoc 构建仅用于自动化测试，不作为用户安装包分发。

**方式一：官方 Homebrew Tap（推荐开发者，自动配置 9 命令只读 `cleannest` CLI）**

```bash
brew install --cask n9896027/tap/cleannest
```

**方式二：直接下载 Apple 公证安装包**

1. 前往 [GitHub Releases (`v0.23.0`)](https://github.com/n9896027/CleanNest/releases/tag/v0.23.0) 或官网 [cleannest.si](https://cleannest.si/)（`dl.cleannest.si` 全球边缘镜像，中国大陆免代理高速直连）下载 **`CleanNest-0.23.0-89.pkg`**（免安装备用包为 `CleanNest-0.23.0-89.zip`）。
2. 对照同页 `SHA256SUMS` 校验文件摘要，双击 PKG 按 macOS 安装器提示安装到 `/Applications/CleanNest.app`。
3. 普通安装、运行及应用内更新校验仅调用系统自带的 `pkgutil` 和 `spctl`，**不需要安装 Xcode、Command Line Tools、Homebrew 或打开终端**。

**只读 CLI 与 17 工具 MCP**

Homebrew 安装后可直接运行 9 命令只读 `cleannest` CLI（PKG 安装可在「设置 → 命令行与 MCP」一键创建 `~/.local/bin/cleannest` 软链）；同页也支持为 Claude Desktop、Cursor、Claude Code、Codex、Windsurf、Gemini CLI 与 Zed 一键预览并写入只读 `CleanNestMCP` 配置（详见 [docs/MCP.md](docs/MCP.md)）：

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

- **零云端遥测与零账号**：无账号体系、无广告 SDK、无后台埋点上报；唯一默认联网动作是每 24 小时检查一次新版本（可在「设置 → 常规与更新」随时关闭）。
- **硬编码禁区与废纸篓兜底**：系统根路径（`/System` 与 `/Library`）、用户主目录本身，以及 `/Volumes` 挂载卷和任何符号链接都无法进入清理目标；所有文件清理默认移入 macOS 废纸篓，绝不调用 `rm -rf`。
- **身份双重复核（防 PID 复用与签名伪造）**：结束进程前强制二次核验 `(PID, proc_bsdinfo.pbi_start_tvsec)`；卸载桌面客户端前必须同时通过精确 Bundle ID、Signing ID 与白名单 Team ID 校验，并核实 `anchor apple generic` 及文件设备号/inode。
- **隔离的 XPC 扫描器**：磁盘遍历与证据索引运行在内嵌独立签名的 `CleanNestScanner.xpc` 内，无网络、无删除且无进程控制权限；扫描崩溃或取消不会覆盖上一份完整快照。
- **可选回环 AI 永远零执行权**：仅允许连接显式 `http://127.0.0.1:<port>/v1` 并发送受限脱敏元数据，不读取文件内容；AI 只能补充文字解释，无法修改勾选、扩大扫描范围、结束进程或删除文件。

完整安全策略与私密漏洞上报渠道见 [SECURITY.md](SECURITY.md) 与 [PRIVACY.md](PRIVACY.md)。

## 文档导航

| 文档 | 内容说明 |
| --- | --- |
| [0.23.0 验证记录](docs/VERIFICATION-0.23.0.md) | 面向个人 AI 的 Agent-Native 协同控制面（22 项 MCP 工具：17 免费只读 + 5 Pro 令牌化；UDS + `SecCodeCheckValidity` 签名鉴权、零路径参数、Tier 1 原生审批卡、延迟退出清理队列、APFS 三口径收据、永久免锁回滚、10 客户端 / 4 技能目录接入与 `781`B 内置 `SKILL.md`）+ 免费底座校准（多版本 MCP 协商、`fresh`/`lstat`/TTL 校验、7 类 AI 开发者目录活/死拆分、`code_sign_clone` `lsof` 二分与孤儿进程树传递）；1,217 项测试（`0` 失败、`0` 域泄漏，竞态安全测试 10/10 全绿）、7,336 三语键（双目录 0 缺失）、94 文件无障碍 0 告警、216 渲染/1,852 关键帧严格 UI 门禁、`.app`/`.pkg` `CleanNestMCP` 对称验签 |
| [0.22.0 验证记录](docs/VERIFICATION-0.22.0.md) | 三阶皮肤体系（免费默认 `Aurora` + 免费零 Metal `Classic` + Pro 旗舰 `Cosmic Sovereign` 星海鲲鹏）、`2560×1600 30fps 10-bit HEVC (hvc1)` 零拷贝直解引擎（内置 `33.6 MB` 无 B 帧无缝母片）、浅色系统偏好下浮窗自动深曜高对比锁定、稳固零晃动悬停交互与事件视界星尘遮罩；1,178 项测试（`0` 域泄漏，含 `CosmicAerialPlateTests` `24/24`、`HoverParallaxRemovalTests` `4/4`）、7,137 三语键、216 渲染/1,854 关键帧严格 UI 门禁；四态 60s 实测 `Classic` 静置 0.041% CPU / 36.00 MiB / 0.00 FPS，`Cosmic Sovereign` 活态 3.209% CPU / 30.35 FPS / 226.81 MiB，退后台冻结 0.036% CPU / 0.00 FPS / 64.33 MiB / `0` 解码器，试穿退出切回 Classic 0.044% CPU / 0.00 FPS / 38.89 MiB |
| [0.21.0 验证记录](docs/VERIFICATION-0.21.0.md) | 单骨架双皮肤架构（默认免费零 Metal `Classic` + Pro 离线 `CN1` 永久解锁 `Aurora` 极光玻璃 + 纯内存实时试穿 + 存量升级单次说明）、5 大宿主同步换肤、`EphemeralSnapshotDefaults` 宿主偏好零写穿、736pt 完整 6 指标菜单栏弹窗与 `FloatingPillNav` 零截断；1,148 项测试（`0` 域泄漏）、7,028 三语键、216 渲染/1,854 关键帧严格 UI 门禁；双模式 60s 七工况实测 `Classic` 全项 `0.00 FPS` & 零 Metal（`--menubar-only` 0.000% CPU / 20.00 MiB、三轻卡 0.036% / 22.50 MiB、胶囊 0.072% / 18.83 MiB、总览静置 0.062% / 36.97 MiB），`Aurora` 活态 2.116% CPU / 20.68 FPS，退后台 2s 冻结 0.075% CPU / 0.00 FPS，退出试穿切回 Classic 0.061% CPU / 0.00 FPS |
| [0.20.0 验证记录](docs/VERIFICATION-0.20.0.md) | 纯曜黑深空/暖瓷双主题多层光学玻璃界面、原生 Metal `MTKView` Compute 极光核心与 `LiveSurfaceGate` 冻结门控、5 类光学交互控件与 APFS 光学径向透镜、无框溢常驻 HUD 与自适应宽度可拖拽遥测胶囊；1,139 项测试（`0` 域泄漏）、7,005 三语键、216 渲染/3,246 关键帧严格 UI 门禁、macOS 14.0+ `CNShaders.metallib` 验签；60s 独立实测 `--menubar-only` 20.13 MiB / 0.1336% CPU、桌面三轻卡片（3 面板实证）27.45 MiB / 0.058% CPU、遥测胶囊（1 面板实证）19.03 MiB / 0.067% CPU、`MTKView` 活态 2.274% CPU / 20.68 FPS，退后台 2s 后冻结 0.074% CPU / 0.00 FPS |
| [0.19.2 验证记录](docs/VERIFICATION-0.19.2.md) | 回归 `v0.18.1` 轻量扁平白瓷/黑曜视觉并修复深色按钮对比度，完整保留 `v0.19.0` 模型/Worktree 智能瘦身与安全加固及 `v0.19.1` `.pkg` 退旧启新/独立更新弹窗；1,120 项测试、6,955 三语键、216 渲染/2,346 关键帧严格 UI 门禁；`--menubar-only` 稳态物理足迹 30.75 MiB（全周期峰值 33.86 MiB），桌面三卡片 30.95 MiB（峰值 33.39 MiB），悬浮胶囊 30.72 MiB（峰值 32.72 MiB） |
| [0.19.0 验证记录](docs/VERIFICATION-0.19.0.md) | 只读存储分层、模型保护复核、Worktree 构建缓存与安全事务加固、1,155 项测试与 6,955 三语键 |
| [0.18.1 验证记录](docs/VERIFICATION-0.18.1.md) | 悬浮遥测胶囊 HUD 低 CPU 热修（实机静置 18s 均 CPU `1.56%`、主线程 `99.96%` 休眠）、锁定 `/Applications` 防重定位与安全 `preinstall`/`postinstall` 退旧启新闭环、15 类写操作防打断互斥门禁、Build 号升级判定与菜单栏静默更新提示、935 项测试与 5,460 三语键；`--menubar-only` 稳态物理足迹 33.9 MiB（34,737 KB），低于 50 MiB |
| [0.18.0 验证记录](docs/VERIFICATION-0.18.0.md) | 6 工作区 / 13 页面合页重组、6 分区设置、Pro 工作台上移整合温控与四大确定性分析引擎（模型装载预算、多助手并发排查、持续负载对比、同卷空间计划）、917 项测试与 5,454 三语键；`--menubar-only` 稳态物理足迹 33.5 MiB（34,273 KB），低于 50 MiB |
| [0.17.0 验证记录](docs/VERIFICATION-0.17.0.md) | 独立 `Pro 驾驶舱`（`⌘6`）、LLM Turbo 算力腾退与无条件恢复、Apple Silicon DRAM 带宽与 Wired VRAM 护栏、桌面遥测胶囊、APFS 径向透镜与零损 `clonefile(2)` 去重、无人巡航与 16:9 脱敏 AI Rig 战绩名片、866 项测试与 5,041 三语键；`--menubar-only` 稳态物理足迹 30.7 MiB（31,425 KB），低于 50 MiB |
| [0.16.0 验证记录](docs/VERIFICATION-0.16.0.md) | 离线 `CN1` 授权、按需 `CleanNestThermalHelper`、崩溃恢复日志与 SMC 读回确认、AI 热护航与自定义曲线、CLI/MCP 零写符号、799 项测试；`--menubar-only` 稳态物理足迹 31.3 MiB（32,001 KB），低于 50 MiB |
| [0.15.3 验证记录](docs/VERIFICATION-0.15.3.md) | 只读热功耗、核簇频率与四路温度 / 风扇历史，CLI/MCP 零链接 `CleanNestMutation`，748 项测试；`--menubar-only` 物理足迹实测结束值 31.0 MB（31,729 KB），低于 50 MB |
| [0.15.2 验证记录](docs/VERIFICATION-0.15.2.md) | GUI 主入口前移式 CLI 参数 `exit(64)` 快速失败守卫、活跃本地推理模型运行态关联（跨 GUI/CLI/MCP 排除休眠误报）、CLI/MCP 零链接 `CleanNestMutation` 与 719 项测试证据 |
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
| [MCP 服务（17 只读 + 5 Pro 令牌化）](docs/MCP.md) | 本机 stdio 接入配置、22 项 MCP 工具（17 免费只读 + 5 Pro 令牌化受控协同）、UDS 签名鉴权与协议兼容边界 |
| [Agent 工作区](docs/AGENT_WORKSPACE.md) | 多 Agent 有界账本、运行拓扑证据、备份优先处置与只读保护规则 |
| [本机桌面 Agent 盘点](docs/AGENT_DESKTOP_INVENTORY.md) | 23 款桌面软件分类、12+3 款独立客户端签名证据、保护目录与验收边界 |
| [权限说明](docs/PERMISSIONS.md) | 完全磁盘访问、文件夹授权与 Developer ID 签名身份对 TCC 权限的影响 |
| [本机 AI](docs/LOCAL_AI.md) | MLX / oMLX 回环连接、发送字段白名单与零执行权边界 |
| [历史指标](docs/METRICS.md) | 60 秒采样、SQLite WAL 存储、保留周期与事故黑匣子边界 |
| [威胁模型](docs/THREAT_MODEL.md) | 保护资产、攻击面分析、失败关闭控制与明确不承诺事项 |
| [故障排查](docs/TROUBLESHOOTING.md) | 权限恢复、构建工具链、本地模型发现与传感器状态常见问题 |
| [本地化覆盖状态](docs/LOCALIZATION-STATUS.md) | 简体中文、繁體中文、English 三语 String Catalog 与严格源码门禁（当前 v0.23.0 共 7,336 键） |
| [更新记录](CHANGELOG.md) | 历次正式版本与架构演进完整记录 |
| [参与贡献](CONTRIBUTING.md) | 开发规范、自动化门禁、PR 流程与安全红线 |

## 开发与诚实验证边界

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest
swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source
CLEANNEST_DEMO=1 DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNest
```

当前正式版本为 **`v0.23.0`（Build 89）**，采用双许可模式：主仓开源代码采用 [GPL-3.0 License](LICENSE)（贡献者许可协议见 [CLA.md](CLA.md)，第三方参考实现见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)），可选离线 `CN1` 商业许可（`$19` Founding Pro / `$79` Team Pack，一次买断、本地 Ed25519 验签，零联网零账号）用于解锁 5 项 Agent-Native 令牌化协同 MCP 工具（`cleannest.pro_undo_transaction` 事务原位回滚永久免许可证锁）、`Pro 工作台` 高级自动化执行、有风扇 Mac 的按需温控助手与自定义风扇曲线写入，以及旗舰第三档皮肤 `Cosmic Sovereign`（星海鲲鹏，内置 `33.6 MB` 1600p 10-bit HEVC 无缝母片）；全部既有免费扫描、清理、卸载、Worktree/模型瘦身、只读遥测、9 命令 CLI 与 17 项只读 MCP 工具在免费默认 `Aurora` 与免费零 Metal `Classic` 双皮肤下 100% 开放，且未激活用户支持纯内存免费试穿 `Cosmic Sovereign`。English、简体中文与繁體中文的 **7,336 键** String Catalog 已通过格式化占位符与双目录严格源码审计（`Sources/CleanNest` 113 文件与 `Sources/CleanNestCore` 125 文件均为 0 缺失 / 0 待复审 / 英文 0 汉字泄漏），**1,217 项**本机自动化单测（0 失败，2 项按条件跳过，新增 `defaults domains` 为 0，含 `AgentNativeProSecurityAndExecutionTests` 10/10 连续全绿）、`CleanNestSelfTest`、`Tests/ReleaseFixtures/offline.py`、无障碍静态审计（0 告警，94 文件）与 `Tools/check-ui.py --strict`（216 渲染 / 1,852 关键帧 / 最小标题对比度 16.21 / 0 错误 / 0 紫偏）全部通过；日本語、Español 与 한국어 README 仅说明项目范围，不代表应用内完整界面已翻译为对应语种。静态代码检查、自动化单元测试、本机构建与产物实测不等同于全按钮人工 GUI 状态矩阵穷举、真机键盘/VoiceOver 走查、正式 Developer ID 公证跨客户端实机联调、真机特权助手实装调速或长期真机浸泡（如 48 小时墙钟连续常驻），也不替代物理 Intel 真机、无电池/无风扇 Mac、macOS 14 干净首装或第三方客户端真实卸载验收。相关边界均在 [CHANGELOG.md](CHANGELOG.md) 与 [0.23.0 验证记录](docs/VERIFICATION-0.23.0.md) 中如实披露。
