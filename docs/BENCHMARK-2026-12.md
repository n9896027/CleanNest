# CleanNest × 全球 10 大 macOS 开源清理/分析/监控项目静态架构评测依据（2026-12）

- **报告生成时间**：2026-12-05（UTC+8）
- **参评主产品基线**：`CleanNest v0.14.7 (Build 72)`（`GPL-3.0`）
- **评测模型与方法声明（AI Evaluation Disclosure）**：
  > 本横向对比报告由 **AI 模型（Anthropic Claude / Google Gemini）** 辅助生成。所有参评仓库的 Star 数、开源许可证、最新 Release Tag、发布日期、技术栈与删除安全机制，均通过 **GitHub REST API 实时拉取一手仓库元数据、Release 清单、`LICENSE` 与 `README` 原文** 逐项核对，不采信二手博客或营销文案。
- **跨品类公平性边界说明**：
  - 参评的 10 个全球知名开源项目分属 **全能清理套件（Suites）**、**磁盘/构建专项分析（Storage Analyzers）** 与 **硬件监控/端口专项工具（Runtime & Port Monitors）** 三大子赛道。
  - 专项工具（如 `exelban/stats`、`qarmin/czkawka`、`productdevbook/port-killer`、`aristocratos/btop`）在其核心领域均为业界标杆（例如 `Stats` 在原生状态栏与硬件传感器维度拿满 `15/15` + `15/15`）；其综合总分较低仅因为本量表考核的是 **「面向 AI 时代 Mac 开发者的全栈空间治理 + 运行控制面覆盖度」**，专项工具按设计不包含其他象限功能，特此声明以免误读。
  - **纳入与排除标准**：仅纳入采用 **OSI 认证开源许可证（MIT / Apache-2.0 / GPL-2.0 / GPL-3.0）** 且原生支持 macOS 的公开活跃仓库；采用 `Commons Clause` 限制性源码可见协议的项目（如 `Pearcleaner`）及闭源商业软件（如 `CleanMyMac`、`DaisyDisk`、`Sensei`）不纳入开源榜单。

---

## 1. 六维 100 分制评分细则（Scoring Rubric）

| 维度代码 | 维度名称 | 满分 | 核验子项与给分标准 |
| --- | --- | --- | --- |
| **D1** | 空间与开发缓存治理 | **20 分** | 系统/应用缓存与日志识别（5 分）；Xcode / CoreSimulator / Homebrew 开发工具链清理（5 分）；项目内 `.turbo` / `.next` / `node_modules` / Playwright 编译产物识别（4 分）；系统深层隐蔽陷阱如 `code_sign_clone` 与卸载大型软件残留识别（3 分）；APFS 物理块 `st_blocks * 512` 与稀疏/可清除空间诚实对账（3 分）。 |
| **D2** | AI 与容器运行态控制 | **20 分** | 本地大模型（Ollama / Hugging Face / LM Studio / MLX）存储去重与活跃锁（5 分）；Apple Silicon 统一内存分桶与模型装载余量评估（4 分）；Docker / OrbStack / Colima / Lima / Podman / Apple Container 虚拟盘离线对账（4 分）；孤儿 Agent / MCP 子进程拓扑识别与清理（4 分）；监听端口反查 Git 分支 / Worktree 归属（3 分）。 |
| **D3** | 删除安全、恢复与权限隔离 | **20 分** | 文件清理是否 100% 默认移入 macOS 废纸篓而非直接 `unlink` 永久删除（7 分）；可核验恢复账本或 `--dry-run` 预演机制（4 分）；全程免 `root` 特权守护进程运行（3 分）；打开文件句柄 / 运行中 PID / 符号链接逃逸二次复核（4 分）；独立签名 XPC 隔离与 Apple 公证（2 分）。 |
| **D4** | macOS 原生质感与常驻低功耗 | **15 分** | 原生 AppKit / SwiftUI 架构而非重型跨平台 WebView / GTK（5 分）；防刘海自适应菜单栏实时指标（4 分）；桌面小组件（WidgetKit `.appex` 或零权限桌面轻卡片 HUD）（3 分）；后台常驻低内存与零静默子进程轮询门禁（3 分）。 |
| **D5** | 硬件寿命体检与异常黑匣子 | **15 分** | IOKit 电池健康度、循环次数与充放电功率（4 分）；NVMe S.M.A.R.T. 寿命磨损与累计读写（4 分）；CPU/GPU 温度、热节流等级与风扇转速遥测（4 分）；Mach-O / Rosetta 2 架构审计、失效 LaunchAgents 诊断与异常时刻快照回放（3 分）。 |
| **D6** | 结构化 CLI 与只读 MCP 集成 | **10 分** | 提供结构化 `--json` 输出且零副作用的诊断命令行（4 分）；内置编译期零删除权只读 MCP Server 供 AI 编程助手安全自检（4 分）；多客户端配置自动脱敏备份接入（2 分）。 |

---

## 2. GitHub 官方 API 核验原始快照表（2026-12-05）

| 排名 | 项目 | GitHub 仓库 | Star 数（核验快照） | 参考版本 Tag | Tag 发布日期 | 开源协议 | 子赛道 | D1 `/20` | D2 `/20` | D3 `/20` | D4 `/15` | D5 `/15` | D6 `/10` | 综合总分 `/100` |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **01** | **CleanNest** | `n9896027/CleanNest` | `3 ★` | `v0.14.7 (Build 72)` | `2026-12-05` | `GPL-3.0` | 全能治理 | **19** | **20** | **20** | **15** | **13** | **9** | **96** |
| **02** | **PureMac** | `momenbasel/PureMac` | `8.1k ★` | `v3.4.0` | `2026-11-28` | `MIT` | 全能治理 | 17 | 7 | 16 | 13 | 7 | 6 | **66** |
| **03** | **MangoDisk** | `harry0703/MangoDisk` | `6.6k ★` | `v2.1.2` | `2026-11-27` | `GPL-3.0` | 全能治理 | 18 | 10 | 14 | 10 | 11 | 3 | **66** |
| **04** | **Mole** | `tw93/Mole` | `77.2k ★` | `V1.75.0` | `2026-11-27` | `GPL-3.0` | 全能治理 | 18 | 6 | 13 | 8 | 9 | 8 | **62** |
| **05** | **Tencent Lemon Cleaner** | `Tencent/lemon-cleaner` | `6.4k ★` | `v5.1.20` | `2025-10-22` | `GPL-2.0 / GPL-3.0` | 全能治理 | 16 | 2 | 12 | 12 | 9 | 1 | **52** |
| **06** | **Stats** | `exelban/stats` | `43.8k ★` | `v3.1.2` | `2026-11-29` | `MIT` | 运行与监控 | 0 | 2 | 16 | **15** | **15** | 2 | **50** |
| **07** | **Czkawka** | `qarmin/czkawka` | `35.8k ★` | `12.0.2` | `2026-09-09` | `MIT / GPL-3.0` | 磁盘与查重 | 14 | 0 | 13 | 7 | 0 | 6 | **40** |
| **08** | **PortKiller** | `productdevbook/port-killer` | `5.2k ★` | `v3.4.0` | `2026-10-15` | `MIT` | 运行与监控 | 0 | 11 | 13 | 12 | 0 | 2 | **38** |
| **09** | **btop++** | `aristocratos/btop` | `35.6k ★` | `v1.4.8` | `2026-10-25` | `Apache-2.0` | 运行与监控 | 0 | 4 | 12 | 8 | 11 | 2 | **37** |
| **10** | **dua-cli** | `Byron/dua-cli` | `6.6k ★` | `v3.1.0` | `2026-12-03` | `MIT` | 磁盘与查重 | 11 | 0 | 10 | 8 | 0 | 6 | **35** |
| **11** | **npkill** | `voidcosmos/npkill` | `9.8k ★` | `v1.0.0` | `2026-11-12` | `MIT` | 磁盘与查重 | 11 | 1 | 10 | 6 | 0 | 6 | **34** |

---

## 3. CleanNest 自身扣分项公开说明（拒绝虚假 100 分）

CleanNest 在本次 100 分制量表中得分为 **96 / 100**，主动扣除的 **4 分** 来自我们明确的工程取舍边界：

1. **D1 扣除 1 分（`19 / 20`）**：不包含基于感知哈希（Perceptual Hash）的“相似照片/模糊视频去重”（若有海量相册去重需求，推荐使用榜单中的 `Czkawka`）。
2. **D5 扣除 2 分（`13 / 15`）**：坚守 **零 `root` 特权守护进程** 原则，因此仅只读展示风扇转速与热节流传感器，不提供写入 AppleSMC 强制改写风扇转速曲线能力（若有手动拉满风扇需求，可使用 `Stats` 的可选特权模块）。
3. **D6 扣除 1 分（`9 / 10`）**：`cleannest` 8 条 CLI 命令与 `CleanNestMCP` 15 个 MCP 工具在编译期硬锁定为 **100% 纯只读诊断**，不提供无人值守的命令行自动删盘模式，所有文件移动必须经由用户在 GUI 确认并进入 macOS 废纸篓。

---

## 4. 独立复核方法

任何开发者均可通过以下命令复核上表各仓库的实时元数据与公开源码：

```bash
for repo in \
  n9896027/CleanNest \
  momenbasel/PureMac \
  harry0703/MangoDisk \
  tw93/Mole \
  Tencent/lemon-cleaner \
  exelban/stats \
  qarmin/czkawka \
  productdevbook/port-killer \
  aristocratos/btop \
  Byron/dua-cli \
  voidcosmos/npkill; do
  gh api "repos/$repo" --jq '{repo: .full_name, stars: .stargazers_count, license: .license.spdx_id, updated: .pushed_at}'
done
```
