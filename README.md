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

[官方网站 cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.21.0)](https://github.com/n9896027/CleanNest/releases/tag/v0.21.0) · [更新记录](CHANGELOG.md) · [0.21.0 验证记录](docs/VERIFICATION-0.21.0.md) · [文档导航](#文档导航) · [安全报告](SECURITY.md)

</div>

长时间使用 **Claude Code / Codex / Cursor** 后，窗口关了仍有孤儿 MCP 进程在后台悄悄吃内存；本地起了一堆监听端口，却分不清分别挂在哪个 **Git Worktree** 下；想在 **Apple Silicon** 上加载本地大模型，又判断不准和现有开发工具并跑还能塞下多大参数。CleanNest 把这些运行态问题和本机磁盘占用收进同一条可核验的证据链：**先看证据链、再由你决定，所有文件清理默认移入 macOS 废纸篓且可恢复**，AI 和命令行均无权替你执行删除。

### 快速安装

```bash
brew install --cask n9896027/tap/cleannest
```

- **Apple 公证安装包**：直接从 [GitHub Releases (`v0.21.0`)](https://github.com/n9896027/CleanNest/releases) 或 [cleannest.si](https://cleannest.si/)（国内免代理直连 `dl.cleannest.si`）下载 Universal 2 公证版 `CleanNest-0.21.0-87.pkg`，双击即可安装，无需 Xcode 或终端。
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

## v0.21.0（Build 87）更新重点

**`v0.21.0`（Build 87）** 推出**单骨架双皮肤架构（默认免费零 Metal `Classic` 经典清晰高对比界面 + 离线 `CN1` Pro 买断永久解锁 `Aurora` 极光光学玻璃界面）**，两套皮肤均完整正交支持系统 / 亮色 / 暗色模式与 5 大宿主（主窗、双菜单栏弹窗、桌面三轻卡片、可拖拽遥测胶囊）实时联动切换；未激活用户保持全部免费清理、卸载、Worktree/模型瘦身与只读遥测功能 100% 无阉割开放，同时支持纯内存零落盘全站实时试穿 `Aurora` 皮肤，老版本无许可升级提供仅展示 1 次的温和说明横条，并完整零修改保留 `v0.19.1` `.pkg` 安装器与独立更新弹窗。本机 **1,146 项 XCTest**（0 失败，2 项按条件跳过，新增 `defaults domains` 为 0）、`CleanNestSelfTest`、双目录三语 **7,028 键**严格源码审计（0 缺失，0 待复审，英文 0 汉字泄漏）、无障碍静态审计（0 告警）与 `Tools/check-ui.py --strict`（216 渲染 / 1,854 关键帧 / 最小标题对比度 15.99 / 0 紫偏 / 0 渲染错误）全部通过。完整变更见 [CHANGELOG.md](CHANGELOG.md)，实测与未测边界见 [0.21.0 验证记录](docs/VERIFICATION-0.21.0.md)：

- **免费默认 `Classic` 严格零 Metal 硬门禁**：`CNMetalShaderCatalog` 改为严格惰性初始化，`Classic` 模式下永不调用 `MTLCreateSystemDefaultDevice()`、不加载 `CNShaders.metallib`、`LiveSurfaceGate` 锁定 `.frozen`（`0.00 FPS`），总览仪表改为高对比 2D 静态精密 60 刻度双环；`Aurora` 极光光学玻璃皮肤归入离线 `CN1` Pro 权益（首次激活自动切换），未激活用户可在「设置 → 界面外观」或 Pro 工作台免费纯内存全站试穿，退出试穿即时释放 `MTKView` 回归 `0.00 FPS`。
- **细节与视觉精修闭环**：补齐英文总览 `THERMAL POWER` 本地化副文案（`"Built-in engine ready"`，英文界面 0 汉字泄漏）与圆环副文案呼吸边距（三语 0 省略号），消除中文底部 `FloatingPillNav` Tab 截断，将菜单栏实时监测弹窗高度对齐至 `736pt` 完整呈现全部 6 张默认指标卡，并为快照与基准模式引入纯内存 `EphemeralSnapshotDefaults` 实现宿主 `com.zone.cleannest` 偏好 0 字节写穿。
- **双模式 60 秒七工况独立纯净实测（Build 87）**：`Classic` 下 `--menubar-only` 均 CPU **0.000%**、稳态 **20.00 MiB**、`0.00 FPS`、`metalDeviceInitialized=false`；桌面三轻卡片（`3` 面板实证）均 CPU **0.036%**、稳态 **22.50 MiB**；遥测胶囊（`1` 面板实证）均 CPU **0.072%**、稳态 **18.83 MiB**；主窗总览前台静置均 CPU **0.062%**、稳态 **36.97 MiB**、`0.00 FPS`、零 Metal；`Aurora` 主窗前台活态均 CPU **2.116%** / **20.68 FPS** / **226.28 MiB**；退后台 2 秒宽限期后冻结 **0.075%** CPU / **`0.00 FPS`** / **65.94 MiB**；从试穿态退出切回 `Classic` 即刻降回 **`0.00 FPS`** / **0.061%** CPU / **44.52 MiB**。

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
| 想让脚本或 AI 助手排查本机状态，但绝不能赋予删文件权限 | 内置 9 命令只读 `cleannest status --json` CLI 与 17 工具只读 stdio `CleanNestMCP`，二进制层不编译写入与删除能力 |

## 界面视觉与双皮肤架构

CleanNest 采用单骨架双皮肤设计，与系统 / 亮色 / 暗色模式完全正交，兼顾极致低功耗工具清晰度与光学玻璃质感：

- **经典清晰（Classic · 免费默认 · 零 Metal）**：高对比暖白（`#F8F6F1`）与石墨深空（`#0B0D12`）实色画布配 1pt 锐利边框与 2D 静态 60 刻度双环仪表，全程零动画、零 Metal 初始化，适合全天常驻与极致续航。
- **极光玻璃（Aurora · Pro 买断解锁 · 免费实时试穿）**：融合纯曜黑深空（Obsidian Night Aurora）与暖瓷（Warm Porcelain）多层光学玻璃、原生 Metal `MTKView` Compute 极光核心与 `LiveSurfaceGate` 退后台 `0.00 FPS` 冻结门控；未激活用户可随时纯内存实时试穿，激活离线 `CN1` 许可后永久解锁持久化。
- **常驻轻量化形态**：提供纯 SwiftUI 超椭圆无框溢桌面三轻卡片、自适应宽度可拖拽遥测胶囊、防刘海 `GUARD` 一体式菜单栏与 736pt 完整 6 指标实时监测弹窗。

## 下载与安装

> [!IMPORTANT]
> 官方 Universal 2（`arm64 + x86_64`）安装包由 Developer ID Application / Installer 签名、Apple 公证并装订票据。请认准官方 Homebrew Tap（`brew install --cask n9896027/tap/cleannest`）、[GitHub Releases (`v0.21.0`)](https://github.com/n9896027/CleanNest/releases) 或官网 [cleannest.si](https://cleannest.si/)。CI 产出的 ad-hoc 构建仅用于自动化测试，不作为用户安装包分发。

**方式一：官方 Homebrew Tap（推荐开发者，自动配置 9 命令只读 `cleannest` CLI）**

```bash
brew install --cask n9896027/tap/cleannest
```

**方式二：直接下载 Apple 公证安装包**

1. 前往 [GitHub Releases (`v0.21.0`)](https://github.com/n9896027/CleanNest/releases/tag/v0.21.0) 或官网 [cleannest.si](https://cleannest.si/)（`dl.cleannest.si` 全球边缘镜像，中国大陆免代理高速直连）下载 **`CleanNest-0.21.0-87.pkg`**（免安装备用包为 `CleanNest-0.21.0-87.zip`）。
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
| [0.21.0 验证记录](docs/VERIFICATION-0.21.0.md) | 单骨架双皮肤架构（默认免费零 Metal `Classic` + Pro 离线 `CN1` 永久解锁 `Aurora` 极光玻璃 + 纯内存实时试穿 + 存量升级单次说明）、5 大宿主同步换肤、`EphemeralSnapshotDefaults` 宿主偏好零写穿、736pt 完整 6 指标菜单栏弹窗与 `FloatingPillNav` 零截断；1,146 项测试（`0` 域泄漏）、7,028 三语键、216 渲染/1,854 关键帧严格 UI 门禁；双模式 60s 七工况实测 `Classic` 全项 `0.00 FPS` & 零 Metal（`--menubar-only` 0.000% CPU / 20.00 MiB、三轻卡 0.036% / 22.50 MiB、胶囊 0.072% / 18.83 MiB、总览静置 0.062% / 36.97 MiB），`Aurora` 活态 2.116% CPU / 20.68 FPS，退后台 2s 冻结 0.075% CPU / 0.00 FPS，退出试穿切回 Classic 0.061% CPU / 0.00 FPS |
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
| [只读 MCP 3.0](docs/MCP.md) | 本机 stdio 接入配置、只读诊断工具（二进制内置 17 项）与协议兼容边界 |
| [Agent 工作区](docs/AGENT_WORKSPACE.md) | 多 Agent 有界账本、运行拓扑证据、备份优先处置与只读保护规则 |
| [本机桌面 Agent 盘点](docs/AGENT_DESKTOP_INVENTORY.md) | 23 款桌面软件分类、12+3 款独立客户端签名证据、保护目录与验收边界 |
| [权限说明](docs/PERMISSIONS.md) | 完全磁盘访问、文件夹授权与 Developer ID 签名身份对 TCC 权限的影响 |
| [本机 AI](docs/LOCAL_AI.md) | MLX / oMLX 回环连接、发送字段白名单与零执行权边界 |
| [历史指标](docs/METRICS.md) | 60 秒采样、SQLite WAL 存储、保留周期与事故黑匣子边界 |
| [威胁模型](docs/THREAT_MODEL.md) | 保护资产、攻击面分析、失败关闭控制与明确不承诺事项 |
| [故障排查](docs/TROUBLESHOOTING.md) | 权限恢复、构建工具链、本地模型发现与传感器状态常见问题 |
| [本地化覆盖状态](docs/LOCALIZATION-STATUS.md) | 简体中文、繁體中文、English 三语 String Catalog 与严格源码门禁（当前 v0.21.0 共 7,028 键） |
| [更新记录](CHANGELOG.md) | 历次正式版本与架构演进完整记录 |
| [参与贡献](CONTRIBUTING.md) | 开发规范、自动化门禁、PR 流程与安全红线 |

## 开发与诚实验证边界

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest
swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source
CLEANNEST_DEMO=1 DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNest
```

当前正式版本为 **`v0.21.0`（Build 87）**，采用双许可模式：主仓开源代码采用 [GPL-3.0 License](LICENSE)（贡献者许可协议见 [CLA.md](CLA.md)，第三方参考实现见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)），可选离线 `CN1` 商业许可（本地 Ed25519 验签，零联网零遥测）用于解锁 `Pro 工作台` 高级自动化执行、有风扇 Mac 的按需温控助手与风扇曲线写入，以及永久持久化 `Aurora` 极光光学玻璃皮肤（全部既有免费清理、卸载、Worktree/模型瘦身与只读遥测在免费默认零 Metal `Classic` 皮肤下 100% 开放，且支持纯内存免费试穿 `Aurora`）。English、简体中文与繁體中文的 **7,028 键** String Catalog 已通过格式化占位符与双目录严格源码审计（0 缺失 / 0 待复审 / 英文 0 汉字泄漏），**1,146 项**本机自动化单测（0 失败，2 项按条件跳过，新增 `defaults domains` 为 0）、`CleanNestSelfTest`、无障碍静态审计（0 告警）与 `Tools/check-ui.py --strict`（216 渲染 / 1,854 关键帧 / 0 错误）全部通过；日本語、Español 与 한국어 README 仅说明项目范围，不代表应用内完整界面已翻译为对应语种。静态代码检查、自动化单元测试、本机构建与产物实测不等同于全按钮人工 GUI 状态矩阵穷举、真机键盘/VoiceOver 走查、真机特权助手实装调速或长期真机浸泡（如 48 小时墙钟连续常驻），也不替代物理 Intel 真机、无电池/无风扇 Mac、macOS 14 干净首装或第三方客户端真实卸载验收。本机隔离 60 秒双模式七工况实测 `Classic` 四项全零 Metal / `0.00 FPS`（`--menubar-only` 稳态 20.00 MiB / 均 CPU 0.000%，桌面三轻卡片 3 面板实证 22.50 MiB / 0.036% CPU，遥测胶囊 1 面板实证 18.83 MiB / 0.072% CPU，主窗总览静置 36.97 MiB / 0.062% CPU），`Aurora` 主窗前台活态 2.116% CPU / 20.68 FPS / 226.28 MiB，退后台 2s 宽限期后冻结 0.075% CPU / 0.00 FPS / 65.94 MiB，退出试穿切回 Classic 即刻回落 0.061% CPU / 0.00 FPS / 44.52 MiB。相关边界均在 [CHANGELOG.md](CHANGELOG.md) 与 [0.21.0 验证记录](docs/VERIFICATION-0.21.0.md) 中如实披露。
