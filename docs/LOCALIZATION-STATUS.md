# 本地化覆盖状态

CleanNest 的源码语言是简体中文。正式对外宣称“完整支持”的语言必须同时满足：String Catalog 有非空翻译、格式占位符一致、主要页面没有回落到简体中文、窄窗口与长文案没有截断关键动作，并完成键盘与 VoiceOver 人工回归。

## 0.23.0（Build 89）候选

当前候选 String Catalog 有 7,336 个条目，`en`、`zh-Hans` 和 `zh-Hant` 各有 7,336 个非空值（英文 0 汉字泄漏）。`Sources/CleanNest`（113 文件）与 `Sources/CleanNestCore`（125 文件）两项严格源码审计的 `source_static_missing` 与 `source_dynamic_requires_review` 均为 0；本机全量 XCTest 达 1,217 项（0 失败，2 项条件跳过，0 新增 `defaults domains`）。面向个人 AI 的 Agent-Native 控制面板、Tier 1 原生确认卡、延迟清理队列、跨 AI 保护盾账本、10 客户端 MCP / 4 技能目录接入向导与 7 类 AI 开发者存储分类词条均经过双目录三语严格源码审计。

## 历史记录：0.22.0（Build 88）

当时 String Catalog 有 7,137 个条目，`en`、`zh-Hans` 和 `zh-Hant` 各有 7,137 个非空值（英文 0 汉字泄漏）。`Sources/CleanNest`（109 文件）与 `Sources/CleanNestCore`（122 文件）两项严格源码审计的 `source_static_missing` 与 `source_dynamic_requires_review` 均为 0；本机全量 XCTest 达 1,178 项（0 失败，2 项条件跳过，0 新增 `defaults domains`）。三阶皮肤（免费默认 `Aurora` + 免费零 Metal `Classic` + Pro 旗舰 `Cosmic Sovereign` 星海鲲鹏）、1600p 内置母片状态行（`33.6 MB`）与 4K 离线扩展槽位三语徽章（`预留` / `Reserved` / `預留`）均经过三语严格源码审计。

## 历史记录：0.21.0（Build 87）

当前候选 String Catalog 有 7,028 个条目，`en`、`zh-Hans` 和 `zh-Hant` 各有 7,028 个非空值（英文 0 汉字泄漏）。`Sources/CleanNest`（103 文件）与 `Sources/CleanNestCore`（122 文件）两项严格源码审计的 `source_static_missing` 与 `source_dynamic_requires_review` 均为 0；本机全量 XCTest 达 1,148 项（0 失败，2 项条件跳过，0 新增 `defaults domains`）。单骨架双皮肤（`Classic` 零 Metal / `Aurora` 极光玻璃）、免费实时试穿条、存量升级单次说明条（`（零动画 / 零 Metal）`）、英文总览 `Built-in engine ready` 本地化与 `FloatingPillNav` 零截断词条均经过三语严格源码审计。

## 历史记录：0.20.0（Build 86）

当时 String Catalog 有 7,005 个条目，`en`、`zh-Hans` 和 `zh-Hant` 各有 7,005 个非空值（英文 0 汉字泄漏）。`Sources/CleanNest`（102 文件）与 `Sources/CleanNestCore`（122 文件）两项严格源码审计的 `source_static_missing` 与 `source_dynamic_requires_review` 均为 0；本机全量 XCTest 达 1,139 项（0 失败，2 项条件跳过，0 新增 `defaults domains`）。新多层光学玻璃界面、原生 Metal 极光核心、`LiveSurfaceGate` 门控、弹性导航与交互控件词条均经过三语严格源码审计。

## 历史记录：0.19.0（Build 83）

当时 String Catalog 有 6,955 个条目，`en`、`zh-Hans` 和 `zh-Hant` 各有 6,955 个非空值。两项严格源码审计的 `source_static_missing` 与 `source_dynamic_requires_review` 均为 0。新存储分层、模型保护、工作树复核和配置建议词条均经过三语审计。

## 当前自动审计

`Tools/LocalizationAudit.swift` 对 `Resources/Localizable.xcstrings` 做结构、三语言非空值和格式占位符校验，并以 Swift 词法扫描检查直接显示的中文字符串；扫描能区分注释，处理嵌套插值和跨行调用，Unicode 汉字范围不会把中文标点误报为缺口：

```bash
swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source --verbose
```

截至 0.18.1（Build 82）发版前自动审计（2026-12-22）：

- String Catalog：5,460 个条目；简体中文（`zh-Hans`）、English（`en`）、繁體中文（`zh-Hant`）三种语言均有 5,460 个非空值（英文 0 汉字泄漏）。0.18.0 为 5,454 键，0.17.0 为 5,041 键，0.16.0 为 4,763 键，0.15.3 为 4,648 键。
- 三语言的 `%@`、`%1$@`、`%d`、`%.1f%%`、`%.0f%%` 等格式占位符与源文案一致。
- 源码直接 UI 检查未发现未进入 Catalog 的静态中文字符串（`source_static_missing = 0`）：0 条。
- 源码直接 UI 检查未发现仍需改造的运行时插值中文字符串（`source_dynamic_requires_review = 0`）：0 条。
- 已修复指标、年龄、扫描完整度、维护诊断、模型状态、异常黑匣子热状态（含历史 `nominal` 记录自动治愈）、内存压力、NVMe S.M.A.R.T. 状态、活动与学习事件等变量显示路径的语言回落，避免静态键齐全但运行时组合文案仍回落源语言。
- 0.18.1 新增的活跃写操作防打断门禁提示、退出确认对话框与 `--menubar-only` 菜单栏静默新版本提示横幅全部 6 条新词条均已进入三语 Catalog（叠加 0.18.0 的 413 条词条，UI 与 Pro 核心分析引擎双目录严格源码审计零缺失、零待复审）。完整三语言人工 UI（含真机键盘与 VoiceOver）仍需按版本人工复核。浅色 / 深色演示渲染仅验证核心页面布局，不代替人工走查。
- 2026-12-22 完整 XCTest：935 项执行，0 失败，2 项条件跳过。0.18.0 为 917 项，0.17.0 为 866 项，0.16.0 为 799 项，0.15.3 为 748 项。
- 日本語、Español 和 한국어 README 仅用于项目说明，不宣称 App 界面增加相应语言。

这表示自动源码覆盖门已通过，不代表三语言人工验收已经完成。900 px 窄窗口、长文案、明暗色、键盘与 VoiceOver 仍须按版本逐项实测；未执行的项目保持未通过。日文和韩文仅提供 README，不在 App 完整本地化声明内。

## 三语言截图复核

- **0.15.1（2026-12-08，基于冻结基线 `0f3cb2bf`）**：已生成并视觉复核 **30 张** 900 px 窄窗口双材质三语截图——覆盖 **简体中文（`zh-Hans`）/ English（`en`）/ 繁體中文（`zh-Hant`）** × **浅色 Nacre Porcelain（`light`）/ 深色 Obsidian Halo（`dark`）** × 5 个视图（三处新增嵌入区 `agents` ADE 效能与上下文、`doctor` LaunchAgent 深度体检、`space` 省空间冷缓存推荐与热缓存保护提示，以及 `cleanup` / `cleanup_tiers` 项目构建产物 `.hot` / `.dormant` / `.unknown` 热冷分层），确认各区按钮、胶囊与分层展示在 900 px 窄窗下无截断；该截图复核基于演示数据（`CLEANNEST_DEMO=1`），**严格区别于待发版前人工走查的全状态矩阵、键盘 Tab 焦点环与 VoiceOver 朗读走查**（后者在 `docs/VERIFICATION-0.15.1.md` §5.2 中保持「未执行」）。
- **历史基线（2026-11-20 第三轮）**：已生成并复核当时 `build/ui-regression/` 根目录的 33 张 900×700 截图（每语言 11 页）及三张联系表，并额外复核英文、繁体的磁盘与维护单张截图；此前由变量显示路径造成的英文中文回落、繁体简体回落已消失。

上述截图仅覆盖演示数据的初始/指定视口，不覆盖全交互状态矩阵、滚动与展开态全组合、真机键盘或 VoiceOver；它们是与自动源码门互补的候选证据，不能替代待发版前人工 UI / 键盘 / VoiceOver 走查（及历史 `docs/VERIFICATION-0.11.0.md` 的 UI-01～UI-08 人工验收）。

## 发布门

- 普通 CI 会验证 Catalog 三语言条目非空且格式占位符一致；本机候选脚本额外打印源码覆盖诊断。
- `CLEANNEST_REQUIRE_STRICT_LOCALIZATION=1 scripts/verify-release-candidate.sh` 会在任何直接 UI 缺口存在时失败。
- 只有严格源码门通过，并完成 900 px 窄窗口、长文案、键盘和 VoiceOver 人工回归后，README/Release 才能改成“完整支持”。

这个状态页区分“自动检查与初始视口截图已通过”和“用户界面已完成人工验收”，避免把 Catalog 数量或截图数量冒充真实使用质量。
