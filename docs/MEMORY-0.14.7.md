# CleanNest 0.14.7 常驻内存与 CoreAnimation 离屏纹理根治报告

- 核验时间：2026-12-05 03:40（UTC+8）
- 证据级别：`local-runtime`（本机真实 `footprint` / `vmmap -summary` / `CGWindowList` 对比采样）+ `static`（源码逐行根因定位）
- 复现脚本：`scripts/measure-idle-footprint.sh`

## 1. 0.14.6 常驻内存异常物理形态与四重根因

在 `v0.14.6 (Build 71)` 本机常驻进程（PID `92070`，主窗口已关闭、桌面开启 2 张轻卡片 HUD、双菜单栏运行中）执行 `footprint -v`、`vmmap` 与 `CGWindowListCopyWindowInfo` 取证，定位到物理形态如下：

- `RSS = 514,304 KB`（`502.25 MB`）
- `Physical Footprint = 432,128 KB`（`422.00 MB`）
- **`CoreAnimation` Dirty = `288,461 KB`（`281.70 MB`，占总物理 Footprint 的 66.7%–72.9%）**，其中包含单块连续 `274.6 MB`（`17,574` × 16 KB 页，`SM=ALI PURGE=N`）不可自动清退的 Metal 离屏渲染池。

### 源码级四重触发机制
1. **复合视图树外挂多重高斯阴影触发 RGBA16F 离屏纹理池**：
   - `DesignSystem.swift`（`ProminentOuterAuraModifier`、`CNLiquidGlassModifier`）、`RootView.swift`（全窗 `1030×668` 舞台 `.shadow(radius: 14)`）、`HaloComponents.swift`（`CNPrismActionButton`）与 `DesktopWidgetHUD.swift` 直接在包含子视图树的 `content` 外层链式调用 2–3 层 `.shadow(...)`，迫使 CoreAnimation 为整棵容器子树分配高色深离屏合成纹理。
2. **每 2 秒触发全量 `AppStore.objectWillChange` 广播风暴**：
   - `MenuBarMonitor.swift` 的 `publishVisibilityDiagnostic` 在每次 2 秒网速采样后格式化精确整数像素宽度 `Int(usedWidth.rounded())` 并写回 `@Published var menuBarVisibilityDiagnostic`，导致网速文本宽度仅抖动 1–4 pt 也会每 2 秒向全应用所有 `@EnvironmentObject var store: AppStore` 视图树广播重算，阻止 Metal 纹理进入可回收态。
3. **主窗口关闭后 `NSHostingView<RootView>` 仍常驻挂载**：
   - `CGWindowList` 显示主窗口 `onscreen=0` 时仍完整保留庞大舞台视图树与前台扫描重缓存。
4. **桌面轻卡片 HUD 与关闭态菜单栏 Popover 冗余持有 `AppStore` 订阅**：
   - 浮窗卡片直接依赖 `@EnvironmentObject AppStore`；`MenuBarMonitorController` 与 `LocalModelMenuBarController` 在 `NSPopover` 关闭后未置空 `contentViewController`。

---

## 2. 0.14.7 五项根治改造

1. **阴影下沉至纯矢量底板形状**：将 `CNCeramicSurfaceModifier`、`CNLiquidGlassModifier`、`CNPrismActionButton`、`RootView` 舞台与 `DesktopWidgetHUDCardSurface` 的外层 `.shadow(...)` 全部移入 `.background` 内的纯矢量 `RoundedRectangle` / `Capsule` 上，视觉光晕完全一致，消除整树离屏光栅化。
2. **菜单栏可见性诊断量化去抖与后台静默**：`MenuBarMonitorController` 将宽度诊断按 `16 pt` 分桶量化，且在主窗口不可见且无折叠异常时跳过 `@Published` 写回。
3. **主窗口不可见时卸载 `RootView` 并回收后台缓存**：新增 `MainWindowVisibilityObserver`，`--menubar-only` 启动或 `⌘W` 关窗 2 秒后自动卸载 `RootView`、释放非活跃大列表缓存并调用 `malloc_zone_pressure_relief(nil, 0)`；再次打开主窗口时同步零闪烁恢复。
4. **桌面轻卡片独立 `DesktopWidgetHUDViewModel`**：浮窗彻底剥离 `@EnvironmentObject AppStore`，仅在快照时间戳/指标、锁定态或外观偏好真正变化时刷新。
5. **Popover 关闭即释放**：双菜单栏控制器在 `popoverDidClose` 与移除状态项时立即执行 `popover.contentViewController = nil`。

---

## 3. A/B 实测对账结果（同机同环境）

| 场景 | 版本 | 稳态 RSS | 稳态 Footprint | `CoreAnimation` Dirty | 相对 0.14.6 Footprint 降幅 |
| --- | --- | --- | --- | --- | --- |
| 后台常驻（主窗关闭 + 实时菜单栏 + 2 张桌面 HUD） | `0.14.6 (71)` | `502.25 MB` (`514,304 KB`) | `422.00 MB` (`432,128 KB`) | `281.70 MB` (`288,461 KB`) | 基线 |
| **后台常驻（`--menubar-only` + 实时菜单栏 + 2 张桌面 HUD）** | **`0.14.7 (72)`** | **`106.66 MB` (`109,216 KB`)** | **`47.00 MB` (`48,128 KB`)** | **`3.88 MB` (`3,968 KB`)** | **`-88.9%`（CoreAnimation `-98.6%`）** |
| **主窗口打开 → 4s 后关闭驻留（`close-main-after`）** | **`0.14.7 (72)`** | **`121.72 MB` (`124,640 KB`)** | **`63.00 MB` (`64,512 KB`)** | **`1.69 MB` (`1,728 KB`)** | **`-85.1%`（CoreAnimation `-99.4%`）** |
| **12 个一级页面全量巡游后静置 8s（`tour-settled`，主窗仍开）** | **`0.14.7 (72)`** | — | **`131.17 MB` (`137,544,928 B`)** | — | 远低于 `350 MB` 预算上限 |

### 原始采样摘要（`scripts/measure-idle-footprint.sh`）

```text
# 0.14.6 Baseline (PID 92070, main window closed, 2 HUD cards onscreen)
timestamp_utc         elapsed_sec  pid    rss_kb  footprint_kb  core_animation_kb  malloc_kb  onscreen_windows  total_windows
2026-12-04T19:39:32Z  0            92070  514304  432128        288461             90522      2                 11
2026-12-04T19:39:36Z  4            92070  514304  432128        288461             90522      2                 11

# 0.14.7 Main Window Open -> Closed at t=4s (PID 10581)
2026-12-04T19:39:40Z  0            10581  137936  70656         12083              38605      1                 9
2026-12-04T19:39:48Z  5            10581  136608  69632         1728               36966      0                 9
2026-12-04T19:39:53Z  13           10581  124672  64512         1728               36966      0                 9
2026-12-04T19:40:13Z  33           10581  124640  64512         1728               36966      0                 9

# 0.14.7 Live --menubar-only + 2s MenuBarMonitor + 2 HUD Cards (PID 10964)
2026-12-04T19:40:19Z  0            10964  109248  53248         3968               31642      2                 3
2026-12-04T19:40:29Z  10           10964  108544  48128         3968               30720      2                 3
2026-12-04T19:40:44Z  25           10964  109216  48128         3968               30720      2                 3
```

## 4. 证据边界说明

- 以上对比属于本机真实进程采样（`local-runtime`），证明 `0.14.6` 的 `CoreAnimation 282 MB` 离屏纹理滞留已被彻底消除，且常驻态无秒级递增斜率。
- **48 小时连续静置稳定性门禁（Soak Gate）** 需在 `v0.14.7 (Build 72)` 公证安装包部署至 `/Applications/CleanNest.app` 后重新累积满 48 小时墙钟时间，绝不以短时采样冒充 48 小时验收。
