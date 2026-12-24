<div align="center">

<img src="docs/images/readme/app-icon.png" width="88" height="88" alt="CleanNest Icon">

# CleanNest

**面向 AI 開發工作流程的 macOS 執行狀態診斷與可復原空間治理工具。**
<br><sub>ADE（Agentic Development Environment，智慧體開發環境）的底層執行態與空間護航層。</sub>

[简体中文](README.md) · [English](README.en.md) · **繁體中文** · [日本語](README.ja.md) · [Español](README.es.md) · [한국어](README.ko.md)

[![CI](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml)
[![CodeQL](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-0F172A?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6.0%2B-2563EB?logo=swift&logoColor=white)
[![GPLv3 License](https://img.shields.io/badge/License-GPLv3-38BDF8.svg)](LICENSE)

[官方網站 cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.20.0)](https://github.com/n9896027/CleanNest/releases/tag/v0.20.0) · [更新記錄](CHANGELOG.md) · [0.20.0 驗證記錄](docs/VERIFICATION-0.20.0.md) · [文件導覽](#文件導覽) · [安全回報](SECURITY.md)

</div>

長時間使用 **Claude Code / Codex / Cursor** 後，視窗關閉了仍有孤兒 MCP 背景程序默默佔用記憶體；本機開了一堆監聽連接埠，卻分不清各自掛在哪個 **Git Worktree** 下；想在 **Apple Silicon** 上載入本機大模型，又拿不準和現有開發工具並跑還能放下多大參數。CleanNest 將這些執行狀態與磁碟佔用整合進同一條可核驗的證據鏈：**先看證據鏈、再由你決定，所有檔案清理預設移至 macOS 垃圾桶且可復原**，AI 與命令列都無法替你執行刪除。

### 快速安裝

```bash
brew install --cask n9896027/tap/cleannest
```

- **Apple 公證安裝包**：直接至 [GitHub Releases (`v0.20.0`)](https://github.com/n9896027/CleanNest/releases) 或 [cleannest.si](https://cleannest.si/)（`dl.cleannest.si` 全球邊緣鏡像）下載 Universal 2 公證版 `CleanNest-0.20.0-86.pkg`，雙擊即可安裝，無需 Xcode 或終端機。
- **內建 17 工具唯讀 `CleanNestMCP`**：隨應用程式附帶唯讀 stdio MCP 服務與 9 指令唯讀 `cleannest` CLI，讓 AI 開發助手安全稽核磁碟佔用、孤兒 MCP 程序、連接埠與 Git Worktree 對應、統一記憶體餘裕及 ADE 提示詞上下文稅/本地 CI 浪費，架構上不開放任何刪除或強制終止權限。

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="CleanNest 淺色總覽介面：待確認清理證據鏈與垃圾桶復原記錄">
      <p align="center"><sub><strong>證據鏈核對與可復原清理（淺色模式）</strong> · 逐項列出待確認候選項目與磁碟佔用，所有檔案清理預設移入 macOS 垃圾桶並寫入復原帳本</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="CleanNest 深色總覽介面：孤兒 MCP 程序提醒、監聽連接埠與 Apple Silicon 統一記憶體餘裕">
      <p align="center"><sub><strong>孤兒 MCP、連接埠與統一記憶體診斷（深色模式）</strong> · 同畫面定位未退出背景程序、區網暴露連接埠與 <code>3B–120B</code> Apple Silicon 本機模型記憶體餘裕</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>合成展示資料（<code>CLEANNEST_DEMO=1</code>） · 真實本機 App 介面 · 不含使用者檔案、真實程序或私人模型資訊</sub></p>

## v0.20.0（Build 86）更新重點

**`v0.20.0`（Build 86）** 推出全新**純曜黑深空（Obsidian Night Aurora）與暖瓷（Warm Porcelain）雙主題多層光學玻璃介面體系**、**原生 Metal `MTKView` Compute 低功耗極光核心**與 **`LiveSurfaceGate` 退背景 `0 FPS` 凍結門控**，統一全站 5 類光學互動控制項、彈性懸浮導覽、活動靈動島、液態按住確認、景深堆疊通知、Pro 診斷聚光舞台、APFS 光學徑向空間透鏡，以及選單列雙彈窗、桌面三輕卡片與自適應寬度非啟用可拖曳遙測膠囊，同時零修改保留 `v0.19.1` `.pkg` 退舊啟新安裝器與獨立更新提醒視窗。本機 **1,139 項 XCTest**（0 失敗，2 項條件跳過，新增 `defaults domains` 為 0）、`CleanNestSelfTest`、雙目錄三語 **7,005 鍵**嚴格原始碼審計（0 缺失 / 0 待複審 / 英文 0 漢字洩漏）、無障礙靜態審計（0 告警）與 `Tools/check-ui.py --strict`（216 算圖 / 3,246 關鍵幀 / 最小標題對比 16.21 / 0 紫偏 / 0 錯誤）全數通過。完整變更見 [CHANGELOG.md](CHANGELOG.md)，發佈前驗證與未測邊界見 [0.20.0 驗證記錄](docs/VERIFICATION-0.20.0.md)：

- **雙主題多層光學玻璃與 5 類互動控制項**：建構 `L0`/`L1`/`L2` 材質分層與實體頂欄避讓規範，統一 5 類光學互動控制項（`CNOpticalControls`）、`FloatingPillNav`、`ActivityIsland`、液態 `HoldToConfirmButton` 與 `ToastStack`。
- **原生 Metal Compute 極光核心與 `LiveSurfaceGate`**：預編譯面向 macOS 14.0+（`PlatformMajor: 14`）的 `CNShaders.metallib` 納入 Universal 2 簽章與 `.pkg` Payload 密封校驗；前景以 ~20 FPS 驅動 GPU 極光場，退背景經 2 秒寬限期自動凍結至 `0.00 FPS` 並保留非空白尾幀。
- **Pro 聚光舞台、APFS 徑向透鏡與無框溢常駐 HUD**：重製 Pro 診斷聚光舞台與 APFS 光學徑向透鏡；選單列雙彈窗與桌面三輕卡片採純 SwiftUI 連續超橢圓光學玻璃消除 `NSPanel` 外框溢出，遙測膠囊支援自適應寬度零省略號顯示與多螢幕非啟用拖曳。
- **60 秒六模態獨立純淨實測（Universal 2 Build 86）**：`--menubar-only` 均 CPU **0.1336%**、穩態 **20.13 MiB**（峰值 **21.63 MiB**）；桌面三輕卡片真實螢幕掛載（`3` 面板實證）均 CPU **0.058%**、穩態 **27.45 MiB**（峰值 **46.74 MiB**）；遙測膠囊真實螢幕掛載（`1` 面板實證）均 CPU **0.067%**、穩態 **19.03 MiB**（隱藏態 **0.071%** / **19.28 MiB** / `0.00 FPS`）；`MTKView` 前景活態 **2.274%** CPU / **20.68 FPS** / **227.16 MiB**；退背景 2 秒後凍結 **0.074%** CPU / **`0.00 FPS`** / **64.42 MiB** 且尾幀完整非空白。

## 六大核心能力

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/runtime-ports.png" alt="零子程序連接埠與 Git Worktree 雷達">
      <br><strong>1. 零子程序連接埠與 Git Worktree 雷達</strong><br>
      <sub>直接透過 Darwin <code>proc_pidinfo</code> 讀取核心通訊端，將 <code>3000 / 5173 / 8080 / 11434</code> 等連接埠反向對應至程序、工作目錄與 Git Worktree 分支，並標示 <code>0.0.0.0</code> 區網暴露風險。</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/local-model-runtime.png" alt="5 路統一記憶體沙箱與本機模型執行中心">
      <br><strong>2. 5 路統一記憶體沙箱與本機模型中心</strong><br>
      <sub>即時拆解 Wired / Active / Compressed / 模型常駐 / 可用五路統一記憶體，以縱向游標尺評估 <code>3B–120B</code> 量化模型餘裕；串聯 oMLX、MLX-LM、Ollama、LM Studio 守護拓撲並去重硬連結模型權重。</sub>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/agent-workspace.png" alt="Agent 工作區與本機桌面用戶端盤點">
      <br><strong>3. Agent 工作區與孤兒 MCP 回收</strong><br>
      <sub>為 Claude、Codex、Cursor、Pi Agent、Kimi、Trae 等建立有界帳本與 23 款桌面軟體簽章盤點；精準識別失去宿主父程序且靜置的孤兒 MCP 樹，複核 <code>(PID, 啟動時間)</code> 後溫和發送 <code>SIGTERM</code>。</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/system-alerts.png" alt="新機與開發體檢：IOKit 電池與 NVMe S.M.A.R.T. 壽命">
      <br><strong>4. 新機開發體檢、即時遙測與事故黑盒子</strong><br>
      <sub>零子程序篩查 Rosetta 2 僅 Intel 應用、失效使用者 <code>LaunchAgents</code> 與 <code>PATH</code> 遮蔽；直讀 <code>IOKit</code> 電池循環/功率與 NVMe S.M.A.R.T. 磨損壽命；異常尖峰自動留存 <code>&lt; 8 KB</code> 脫敏快照。</sub>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/space-advisor.png" alt="7 維白話省空間推薦與 4 大隱藏陷阱">
      <br><strong>5. 7 維白話省空間診斷 · 4 大隱藏陷阱 · 垃圾桶復原帳本</strong><br>
      <sub>一鍵檢出系統暫存簽章死副本、專案 <code>.turbo/.next</code> 編譯快取、已移除軟體孤立資料包與 <code>.mlx-serve</code> 模型；100% 保留帳號登入、對話與原始碼，全數移入 macOS 垃圾桶並寫入復原帳本。</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/containers-simulators.png" alt="容器虛擬磁碟與 Xcode 模擬器深層治理">
      <br><strong>6. 容器與模擬器治理 · 9 指令 CLI · 17 工具 MCP 3.0</strong><br>
      <sub>對帳 Docker / OrbStack 虛擬磁碟真實 APFS 實體區塊與稀疏體積，資料卷 100% 唯讀鎖保護；內建 9 指令唯讀 <code>cleannest</code> CLI 與 17 工具唯讀 stdio <code>CleanNestMCP</code>。</sub>
    </td>
  </tr>
</table>

## 下載與安裝

```bash
# 方式一：官方 Homebrew Tap（自動就緒 cleannest 唯讀 CLI）
brew install --cask n9896027/tap/cleannest
```

1. 或開啟官網 [cleannest.si](https://cleannest.si/)（`dl.cleannest.si` 全球邊緣鏡像）及 [GitHub 最新正式 Release](https://github.com/n9896027/CleanNest/releases/latest)，下載 **`CleanNest-0.20.0-86.pkg`**（備用壓縮檔為 `CleanNest-0.20.0-86.zip`）。
2. 依同頁 `SHA256SUMS` 核對雜湊值，開啟 PKG 於 macOS 安裝器確認安裝至 `/Applications/CleanNest.app`。
3. 一般安裝、日常使用與 App 內更新校驗皆使用 macOS 內建 `pkgutil` 與 `spctl`，**不需要安裝 Xcode、Command Line Tools、Homebrew 或終端機工具**。

系統需求：macOS 14 Sonoma 或更新版本（Universal 2 原生支援 Apple Silicon 與 Intel）。

```bash
# 安裝後可直接呼叫內建唯讀診斷 CLI
cleannest status
cleannest ports --worktrees-only
cleannest containers --json
cleannest doctor
cleannest ade --json
```

## 安全與隱私邊界

- **零雲端遙測、零帳號**：無註冊登入、無廣告追蹤；唯一預設對外連線為每 24 小時查詢 GitHub Releases（可於「設定 → 一般與更新」關閉）。
- **硬編碼保護根目錄與垃圾桶優先**：`/System`、`/Library`、使用者家目錄本身、`/Volumes` 及符號連結絕不會進入清理清單，不使用不可逆 `rm -rf`。
- **可選回環 AI 零執行權**：只允許明確的 `http://127.0.0.1:<port>/v1` 端點與脫敏中繼資料，不讀取檔案內容，且無法勾選、結束程序或執行刪除。

完整揭露範圍與私密通報方式請見 [SECURITY.md](SECURITY.md) 與 [PRIVACY.md](PRIVACY.md)。

## 文件導覽

詳細維護文件目前主要以簡體中文撰寫：

| 文件 | 內容 |
| --- | --- |
| [0.20.0 驗證記錄](docs/VERIFICATION-0.20.0.md) | 純曜黑深空/暖瓷雙主題多層光學玻璃介面、原生 Metal `MTKView` Compute 極光核心與 `LiveSurfaceGate` 凍結門控、5 類光學控制項與 APFS 徑向透鏡、無框溢常駐 HUD 與自適應寬度可拖曳膠囊；1,139 項測試、7,005 三語鍵、216 算圖/3,246 關鍵幀、macOS 14.0+ `CNShaders.metallib` 驗簽；60s `--menubar-only` 20.13 MiB / 0.1336% CPU、三卡片（3 面板）27.45 MiB / 0.058% CPU、膠囊（1 面板）19.03 MiB / 0.067% CPU、`MTKView` 活態 2.274% CPU / 20.68 FPS，退背景凍結 0.074% CPU / 0.00 FPS |
| [0.19.2 驗證記錄](docs/VERIFICATION-0.19.2.md) | 回歸 `v0.18.1` 輕量扁平白瓷/黑曜視覺並修復深色按鈕對比，保留 `v0.19.0` 模型/Worktree 智慧瘦身與安全加固及 `v0.19.1` `.pkg` 退舊啟新/獨立更新視窗；1,120 項測試、6,955 三語鍵、216 算圖/2,346 關鍵幀；`--menubar-only` 穩態 30.75 MiB（峰值 33.86 MiB），桌面三卡片 30.95 MiB（峰值 33.39 MiB），懸浮膠囊 30.72 MiB（峰值 32.72 MiB） |
| [0.19.0 驗證記錄](docs/VERIFICATION-0.19.0.md) | 唯讀儲存分層、模型保護複核、Worktree 建置快取證據與交易安全加固、1,155 項測試與 6,955 三語鍵 |
| [0.18.1 驗證記錄](docs/VERIFICATION-0.18.1.md) | 懸浮遙測膠囊 HUD 低 CPU 熱修（實機靜置 18s 平均 CPU `1.56%`、主執行緒 `99.96%` 休眠）、鎖定 `/Applications` 防重定位與安全 `preinstall`/`postinstall` 退舊啟新閉環、15 類寫入防打斷互斥門禁、Build 號升級判定與選單列靜默更新提示、935 項測試與 5,460 三語鍵；`--menubar-only` 實體足跡穩態 33.9 MiB（34,737 KB），低於 50 MiB |
| [0.18.0 驗證記錄](docs/VERIFICATION-0.18.0.md) | 6 工作區 / 13 頁面合頁重組、6 分區設定、Pro 工作台上移整合溫控與四大確定性分析引擎（模型裝載預算、多助手並發排查、持續負載對比、同卷空間計畫）、917 項測試與 5,454 三語鍵；`--menubar-only` 實體足跡穩態 33.5 MiB（34,273 KB），低於 50 MiB |
| [0.17.0 驗證記錄](docs/VERIFICATION-0.17.0.md) | 獨立 `Pro 駕駛艙`（`⌘6`）、LLM Turbo 算力騰退與無條件恢復、Apple Silicon DRAM 頻寬與 Wired VRAM 護欄、桌面遙測膠囊、APFS 徑向透鏡與零損 `clonefile(2)` 去重、無人巡航與 16:9 脫敏 AI Rig 戰績名片、866 項測試與 5,041 三語鍵；`--menubar-only` 實體足跡穩態 30.7 MiB（31,425 KB），低於 50 MiB |
| [0.15.3 驗證記錄](docs/VERIFICATION-0.15.3.md) | 唯讀熱功耗、核簇頻率與四路溫度／風扇歷史，CLI/MCP 零連結 `CleanNestMutation`，748 項測試；`--menubar-only` 實體足跡實測結束值 31.0 MB（31,729 KB），低於 50 MB |
| [0.15.1 驗證記錄](docs/VERIFICATION-0.15.1.md) | 隱私黑名單與位元組級 plist 讀取、LaunchAgent 四類深度體檢、ADE 效能與上下文唯讀盤點、建置產物熱冷分層、9 指令 CLI / 17 工具 MCP 與 698 項測試證據 |
| [0.14.9 驗證記錄](docs/VERIFICATION-0.14.9.md) | `dl.cleannest.si` 雙通道更新、HTTP 206 續傳、`launchd` 守護追蹤與 581 項測試證據 |
| [0.14.8 驗證記錄](docs/VERIFICATION-0.14.8.md) | 統一記憶體去重、活動監視器口徑對齊、`mlx-serve` 容錯解析與 575 項測試證據 |
| [0.14.7 驗證記錄](docs/VERIFICATION-0.14.7.md) | 背景常駐記憶體 `-88.9%`（`47 MB`）、雙端簽章 `WidgetKit`、8 指令 CLI / 15 工具 MCP 與 572 項測試證據 |
| [0.14.6 驗證記錄](docs/VERIFICATION-0.14.6.md) | 黑曜薄膜 × 德化珠光白瓷雙材質、7 維省空間與 4 大隱藏陷阱、超橢圓毛玻璃 HUD 與 525 項測試證據 |
| [0.14.2 驗證記錄](docs/VERIFICATION-0.14.2.md) | 零子程序靜默門禁、一體式選單列與 `GUARD` 角標、6 類容器/Homebrew 治理、7 用戶端 MCP 與 512 項測試證據 |
| [0.14.0 驗證記錄](docs/VERIFICATION-0.14.0.md) | 容器虛擬磁碟對帳、Xcode 模擬器治理、CLI/MCP 助手與 504 項測試證據 |
| [0.13.2 驗證記錄](docs/VERIFICATION-0.13.2.md) | 鈦銀/黑曜石雙模視覺、Liquid Glass、44 格游標尺、自由拖曳磁吸 HUD 與 495 項測試證據 |
| [0.13.0 驗證記錄](docs/VERIFICATION-0.13.0.md) | 五大工作區、孤兒程序樹、Darwin 連接埠雷達、5 路記憶體沙箱、IOKit 體檢、CLI 與 MCP 3.0 |
| [唯讀 MCP 3.0](docs/MCP.md) | 本機 stdio 設定、唯讀診斷工具（目前 17 項）與信任邊界 |
| [架構說明](docs/ARCHITECTURE.md) | 模組邊界、XPC 隔離、資料流與失敗關閉控制 |
| [權限說明](docs/PERMISSIONS.md) | 完全磁碟存取、資料夾授權與 Developer ID 簽章身分影響 |
| [更新記錄](CHANGELOG.md) | 歷次發佈版本與架構變更記錄 |

## 開發與驗證邊界

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest
swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source
```

目前版本為 **v0.20.0（Build 86）**，採雙授權模式：主倉原始碼採用 [GPL-3.0 License](LICENSE)（貢獻者授權條款見 [CLA.md](CLA.md)），可選離線 `CN1` 商業授權（本機 Ed25519 驗簽、零連網）用於解鎖 `Pro 工作台` 進階自動化執行與有風扇 Mac 的按需溫控助手及風扇曲線寫入。English、简体中文與繁體中文共 **7,005 鍵** String Catalog 與雙目錄嚴格原始碼審計（0 缺失 / 0 待複審 / 英文 0 漢字洩漏）、`CleanNestSelfTest`、**1,139 項**本機自動化單元測試（0 失敗，2 項條件跳過，新增 `defaults domains` 為 0）、無障礙靜態審計（0 告警）與 `Tools/check-ui.py --strict`（216 算圖 / 3,246 關鍵幀 / 0 錯誤）皆已通過；靜態檢查、單元測試、本機建置與產物實測不等同於全按鈕人工 GUI 狀態矩陣走查、實機鍵盤/VoiceOver 測試、實機特權助手調速、48 小時連續常駐浸泡、實體 Intel 硬體、無電池/無風扇 Mac、macOS 14 乾淨首裝或第三方用戶端真實解除安裝驗收，本機隔離 60 秒六模態實測 `--menubar-only` 穩態結束值 20.13 MiB（均 CPU 0.1336%，全週期峰值 21.63 MiB）、桌面三輕卡片真實螢幕掛載（3 面板實證）穩態 27.45 MiB（0.058% CPU，峰值 46.74 MiB）、遙測膠囊真實螢幕掛載（1 面板實證）穩態 19.03 MiB（0.067% CPU，隱藏態 19.28 MiB / 0.071% / 0.00 FPS）、原生 `MTKView` 前景活態 2.274% CPU / 20.68 FPS / 227.16 MiB、退背景 2 秒寬限期後凍結 0.074% CPU / 0.00 FPS / 64.42 MiB 且尾幀非空白。相關限制均於 [CHANGELOG.md](CHANGELOG.md) 與 [0.20.0 驗證記錄](docs/VERIFICATION-0.20.0.md) 中據實揭露。
