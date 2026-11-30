# CleanNest 0.12.9（Build 59）验证记录

## 1. 版本目标与迭代方式
- **基线版本**：`v0.12.8`（`d9ad93a7ae5b99dc96fca875b633dc00ebbc8149`，Build 58）
- **本版范围**：基于竞品对标与 Apple M4 Max 真机实测的 5 轮自动闭环迭代版本（`0.12.9` / `Build 59`），覆盖清理安全与预览体验、进程级 CPU% 归因、项目/Worktree 构建产物扫描、应用排序与零误报孤立残留、本地模型磁盘工作台、磁盘空间图与大旧文件透视、Xcode 与现代工具链扩面及键盘优先实体感知 `⌘K` 导航。
- **角色隔离与现场保护**：
  - 全程在独立 Git worktree（`agent/0.12.9-auto-loop`）内完成编码、构建与真机巡检，未触碰主仓库工作区与 `/Applications/CleanNest.app`；
  - 每轮采用「开发代理 ↔ 独立真机 QA 代理 ↔ 独立裁判代理」三方隔离评分机制（100 分制 5 维 Rubric），所有分项提升均挂钩实机 Retina 截屏、源码行号与确定性门禁结果。

## 2. 五轮迭代评分轨迹（R0 基线 → R5 最终态）

| 轮次 | 提交 | 安全与边界 (25) | 准确与性能 (25) | AI 工作流深度 (20) | 视觉与交互 (20) | 工程与稳定 (10) | 总分 (100) | 较上轮 | P0 | 结果 |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| R0（基线） | `d9ad93a` | 22.0 | 20.0 | 16.0 | 14.0 | 9.0 | **81.00** | — | 0 | baseline |
| R1 | `33d0fcd` | 23.0 | 21.5 | 16.5 | 16.0 | 9.0 | **86.00** | +5.00 | 0 | accepted |
| R2 | `7a74a3e` | 22.5 | 22.0 | 17.5 | 16.5 | 9.0 | **87.50** | +1.50 | 0 | accepted |
| R3 | `2459560` | 23.5 | 22.5 | 18.5 | 17.0 | 9.0 | **90.50** | +3.00 | 0 | accepted |
| R4 | `77431ee` | 24.0 | 22.5 | 19.0 | 17.5 | 9.0 | **92.00** | +1.50 | 0 | accepted |
| R5 | `d27224f` | 24.0 | 22.5 | 19.0 | 18.0 | 9.0 | **92.50** | +0.50 | 0 | accepted |

### 各轮核心实机对账要点
- **Round 1（`33d0fcd`，`81.0 → 86.0`）**：修复 `~/.cargo/registry/cache` 的 `SafePathPolicy` 越界缺口与基线 8 项实机视觉/AX/文案缺陷；新增 iCloud/`SF_DATALESS` 失败关闭原生 Quick Look 与 `96` 项/`8 MB` 受限缩略图缓存；上线按需零闲置开销 `proc_pid_rusage` 进程级 CPU% 归因（实测约 1,490 进程、闲置 CPU `0.0%`）。
- **Round 2（`7a74a3e`，`86.0 → 87.5`）**：落地可选、清单锚定、XPC 隔离的陈旧项目与 Agent Worktree 构建产物扫描器，以及应用体积/上次打开排序、只读 `.app` 拖放预览与孤立残留初版；真机 QA 及时在真实机器上拦截出孤立残留存在 `8/13` 项嵌套组件误报，裁判扣回 `Safety -0.5` 并交由 Round 3 加固。
- **Round 3（`2459560`，`87.5 → 90.5`）**：为 `OrphanedLeftoverScanner` 补齐递归嵌套 Bundle ID（`.app`/`.appex`/`.xpc`/`.framework`/`.bundle`）、可执行路径段、嵌入 SDK 与活跃运行时缓存核验并接入 `CleanupExecutionLedger` 恢复链（实机 800 条目录复测 **0 误报**）；上线本地模型磁盘工作台（搜索/筛选/分页、离线 `hf cache rm --dry-run`、24h/lsof 门控 Ollama `-partial*` 清理）及磁盘浏览前置空间图/大旧文件透视/顶层 APFS 可清除空间说明。
- **Round 4（`77431ee`，`90.5 → 92.0`）**：消除 `DiskTreemapView` `<3pt` 色块 `insetBy` 产生 `CGRect.null` 透明按钮覆盖与 `ApplicationsView` 排序触发的 SwiftUI 视图更新期发布告警（安全签名查验移出主线程）；新增 Xcode `DeviceSupport`、`.xcarchive` 结构化复核、只读 `simctl runtime` 审计与 SwiftPM/Bun/Yarn 缓存；上线 `⌘1–⌘9`、`⌘↑`/`⇧⌘R`、`⌘F` 与实体感知 `⌘K` 命令面板。
- **Round 5（`d27224f`，`92.0 → 92.5`）**：修复 Round 4 实机深测发现的 5 项精细问题——磁盘页键盘闭包动态绑定最新快照并联动 `ScrollViewReader`、`⌘K` 中文 IME `hasMarkedText()` 防误触保护、Agent 缓存摘要保活与跳转防竞态、持久化系统数据 `/RedactedHome/` 失败关闭还原、`InlineBanner` 多行换行防截断。

## 3. 验证证据（证据分级）
- **`static`（本地化、版本一致性与补丁卫生）**：
  - `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` 通过：`catalog_entries=3235`（`zh-Hans` / `en` / `zh-Hant` 各 `3235` 项），`source_static_missing=0`，`source_dynamic_requires_review=0`。
  - `CleanNestVersion`、`Resources/Info.plist`、`Resources/CleanNestLoginItem-Info.plist`、`Resources/CleanNestScanner-Info.plist` 与 `CleanNestMCP` `serverInfo.version` 统一为 `0.12.9`（`Build 59`）。
  - `git diff --check` 通过。
- **`local-runtime`（全量测试、自检与本机真机视觉巡检）**：
  - `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` 全量通过：**405 项测试执行，2 项按条件跳过，0 失败**（较 `0.12.8` 新增 51 项单测，覆盖 `SafePathPolicyTests`、`FilePreviewSafetyPolicyTests`、`ProcessMemoryInspectorTests`、`ProjectArtifactScannerTests`、`OrphanedLeftoverScannerTests`、`LocalModelStorageLedgerTests`、`TreemapLayoutTests`、`CleanupSafetyTests`、`NativeDeveloperStorageTests`、`FeatureNavigationTests`、`SystemDataInventoryTests`）。
  - `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest` 全部检查通过。
  - 在 Apple M4 Max（`Mac16,6`，128 GB，macOS 27.3.0）上完成 6 轮独立工作树 `CleanNest.app` Release 构建实机只读遍历与 Retina 截屏巡检，全程零崩溃。

## 4. 已知未覆盖项与后续待办
- **未在本 PR 执行的发布级门禁**：尚未执行 `CLEANNEST_REQUIRE_DISTRIBUTION=1 ./scripts/verify-release-candidate.sh` 生成 Universal 2 Developer ID 签名与 Apple `notarytool` 公证装订 PKG/ZIP；未覆盖 Intel 真机、无风扇 Air/无电池台式 Mac、macOS 14 干净实装及 48 小时连续休眠唤醒耐久压测；本机默认 Ollama/Hugging Face 缓存目录为空，多模型实际移除回滚未在 30+ 真实权重目录上实测。
- **已知可继续优化的低风险待办**：
  1. `DiskEvidence` 16 项上限之外的磁盘 Treemap 子目录（如 256 个 npm hash 桶第 17+ 项）仍回退显示警示色，后续可接入零 I/O `DiskAISafetyPolicy` 分类回退，并补充模态弹窗/Quick Look 键鼠监听隔离；
  2. 只读原生 IOKit 电池循环/最大容量/功率与 NVMe S.M.A.R.T. 健康度及统一只读 LaunchAgents 审计。
