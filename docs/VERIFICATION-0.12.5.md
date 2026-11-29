# CleanNest 0.12.5（Build 55）验证记录

## 1. 版本目标与边界
- **基线版本**：`v0.12.4`（`d9da1a2780f4cdf8e6369a31198151058a12a84a`，Build 54）
- **本版范围**：纯代码架构与运行期性能优化（`0.12.5` / `Build 55`），**零功能增删、零界面交互调整、零文案变更、零安全信任边界变更**。
- **现场保护**：
  - 全程在独立 Git worktree（`agent/0.12.5-code-optimization`）内实施与构建；
  - 未触碰正在运行的 `/Applications/CleanNest.app` 及其他本地开发分支现场。

## 2. 关键优化项摘要
1. **状态层模块化拆分（`Sources/CleanNest/`）**：
   - 将原 6570 行 `AppStore.swift` 按职责拆分为 `AppStoreModels.swift`、核心 `AppStore.swift`（存储属性、初始化与容量辅助）及 10 个领域扩展文件（`Lifecycle`、`AgentWorkspace`、`LocalModels`、`Monitoring`、`Cleanup`、`Applications`、`DiskAnalysis`、`Maintenance`、`SettingsAndUpdates`、`EvolutionAndActivities`、`DemoData`）。
   - 移除已核实的死代码（未被引用的旧权限错误字符串匹配与环境变量拼接辅助函数、`DiskEntryRow`、`SettingsSectionTab`、`LearningOrbitGraphic` 及只写未读结构体字段）。
2. **系统采样、Mach IPC 与菜单栏减负**：
   - `CleanNestMachHost` 缓存 `mach_host_self()` 端口与系统页大小，消除高频 VM/CPU 采样下的 Mach send-right 累积。
   - `ProcessMemoryInspector.topProcesses(limit:)` 改为先按轻量驻留/足迹内存排序，仅对前 N 个胜出进程解析路径与 App Bundle 元数据，并使用栈临时缓冲区读取进程路径与名称。
   - `NativeSystemMonitor` 复用 `SCDynamicStore`（物理网卡聚合模式按需惰性读取主接口）并缓存 `AppleSMC` `keyInfo` 与处理器温度传感器键。
   - `MenuBarMonitor` 将全局快捷键注册从 2 秒样本流解耦至配置变更流，并对状态栏文本/紧凑双层图像与 `LocalModelMenuBar` 增加渲染签名去重。
3. **文件扫描、活跃复核与基础原语优化**：
   - 新增零分配 `CleanNestHex.sha256`、快速规范化路径 `CleanNestPath.fastNormalized` 与线程局部 `ByteCountFormatter`。
   - `CleanupActivityPreflight.Index` 采用排序规范路径二分查找，将批量清理与复核从 $O(N \times M)$ 降至 $O((N + M)\log N)$，严格保留确定性 `(path, processID)` 裁决与 `probeUnavailable` 失败关闭语义。
   - `ZIPCentralDirectoryInspector` 改为零拷贝 `withUnsafeBytes` 解析，`CleanupFileIdentity.capture` 合并为单次 `lstat`，`TreemapLayout` 改为索引区间遍历以消除数组切片拷贝，扩展名分类表与正则/编码器改为静态复用。
4. **SwiftUI 重绘抑制与 O(1) 视图查询**：
   - `OverviewView`、`SettingsView`、`SystemViews` 隔离或门控 2 秒实时采样流，避免非实时分栏与无变化状态触发整页重绘。
   - `APFSDiagnosticsCard` 将最多 40 个文件的 `lstat` 稀疏探测移出视图计算属性，改为异步状态缓存。
   - `DiskAnalyzeView`、`CleanupView`、`ActivityView` 合并同帧重复过滤与分组计算；`AppStore` 为 AI 建议、磁盘证据与内存应用分组建立 `didSet` 字典/数组缓存，并统一接入基于 `stat` 元数据校验的 `ApplicationIconCache`。

## 3. 验证证据（证据分级）
- **`static`（本地化与源码审计）**：
  - `swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source` 通过：`catalog_entries=2733`（`zh-Hans` / `en` / `zh-Hant` 各 2733 项），`source_static_missing=0`，`source_dynamic_requires_review=0`。
  - `git diff --check` 通过，无空白或补丁格式异常。
- **`local-runtime`（自动化测试与本地构建校验）**：
  - `swift test` 全量通过：**322 项测试执行，2 项按条件跳过，0 失败，0 编译告警**（耗时 11.83s，含新增 `PerformancePrimitivesTests` 4 项测试覆盖路径规范化等价性、SHA-256 零分配编码、`CleanupActivityPreflight.Index` 等价与失败关闭裁决、并发字节格式化一致性）。
  - `swift run CleanNestSelfTest` 内置安全自检通过（`✓ CleanNestSelfTest：全部检查通过`）。
  - `CLEANNEST_CODESIGN_IDENTITY="-" ./build.sh release` 构建通过：`CleanNest.app`、`CleanNestLoginItem.app`、`CleanNestScanner.xpc` 的 `CFBundleShortVersionString` / `CFBundleVersion` 均为 `0.12.5`（`55`），`CleanNestMCP` JSON-RPC `initialize` 实测返回 `0.12.5`，`codesign --verify --deep --strict --verbose=2` 严格校验通过。

## 4. 未验证项与发布门禁说明
- 本轮构建为工作区内 `arm64` 本地 ad-hoc 验证包（`CLEANNEST_CODESIGN_IDENTITY="-"`），**未执行** Universal 2 双架构打包、`Developer ID Application` / `Developer ID Installer` 正式分发签名、Apple `notarytool` 公证与票据装订。
- 未替换 `/Applications/CleanNest.app`，未在 Intel 真机、macOS 14 干净系统或长时实机驻留场景下做公开分发级回归。正式发布前仍需按既有发版流程在干净 `main` 提交上生成签名公证 PKG 并完成安装校验。
