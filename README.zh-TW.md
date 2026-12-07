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

[官方網站 cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.15.1)](https://github.com/n9896027/CleanNest/releases/tag/v0.15.1) · [更新記錄](CHANGELOG.md) · [0.15.1 驗證記錄](docs/VERIFICATION-0.15.1.md) · [文件導覽](#文件導覽) · [安全回報](SECURITY.md)

</div>

長時間使用 **Claude Code / Codex / Cursor** 後，視窗關閉了仍有孤兒 MCP 背景程序默默佔用記憶體；本機開了一堆監聽連接埠，卻分不清各自掛在哪個 **Git Worktree** 下；想在 **Apple Silicon** 上載入本機大模型，又拿不準和現有開發工具並跑還能放下多大參數。CleanNest 將這些執行狀態與磁碟佔用整合進同一條可核驗的證據鏈：**先看證據鏈、再由你決定，所有檔案清理預設移至 macOS 垃圾桶且可復原**，AI 與命令列都無法替你執行刪除。

### 快速安裝

```bash
brew install --cask n9896027/tap/cleannest
```

- **Apple 公證安裝包**：直接至 [GitHub Releases (`v0.15.1`)](https://github.com/n9896027/CleanNest/releases) 或 [cleannest.si](https://cleannest.si/)（`dl.cleannest.si` 全球邊緣鏡像）下載 Universal 2 公證版 `CleanNest-0.15.1-76.pkg`，雙擊即可安裝，無需 Xcode 或終端機。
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

## v0.15.1（Build 76）更新重點

**`v0.15.1`（Build 76）** 是 **ADE 效能與上下文治理版**：在既有五大工作台、雙材質介面、`-88.9%` 背景常駐記憶體治理、`dl.cleannest.si` 雙通道更新與系統維護閉環的基礎上，零新增側欄項導入硬編碼隱私底座、LaunchAgent 四類唯讀深度體檢、ADE 效能與上下文唯讀盤點及專案建置產物熱冷分層。本機 **698 項 XCTest**（0 失敗，2 項條件跳過）、`CleanNestSelfTest` 與三語 **4,606 鍵**嚴格原始碼審計（0 缺失 / 0 待複審）全數通過，完整變更見 [CHANGELOG.md](CHANGELOG.md)，發佈前驗證與未測邊界見 [0.15.1 驗證記錄](docs/VERIFICATION-0.15.1.md)：

- **隱私底座與位元組級 plist 白名單解析器**：新增不可設定的硬編碼路徑黑名單 `PrivacyPathDenylist`（最多 32 跳軟鏈追蹤與失敗關閉），在檔案開啟前攔截 `.env*`、`.secrets`、`.ssh`、`.gnupg`、`.aws` 及含 `vault` 路徑元件之目標；三處 LaunchAgent plist 讀取全面遷移至自寫位元組級白名單讀取器 `LaunchdPlistAllowlistReader`（`512 KiB` 有界緩衝 + `memset_s` 原地清零、絕不回退 `PropertyListSerialization`），結構化略過 `EnvironmentVariables` 不解碼其內容。
- **LaunchAgent 四類唯讀深度體檢**：內嵌於「電腦與環境體檢」提供可檢視 / 唯讀盤點，涵蓋**失效排程任務**、**退出碼 `127` 執行孤魂**、**`~/Library/LaunchAgents` 目錄殘餘**（僅 `lstat` 不追軟鏈）與**停用守護與冷權重**；不扣減 `healthScore`、不擴大清理資格，退出碼 `127` 僅提供可複製之 `launchctl bootout` 指令文字，絕不代使用者執行解除安裝。
- **ADE 效能與上下文唯讀盤點**：內嵌於「AI 助手工作區」（零新增側欄），所有能力均為**可檢視 / 唯讀盤點**，絕不自動修改或清理提示詞、技能、自動化或工作流檔案：
  - **上下文稅雷達**：可檢視 `CLAUDE.md`、`AGENTS.md`、`GEMINI.md` 與 Orca Bot `SOUL.md`/`MEMORY.md` 的位元組數、行數與**按位元組估算**的近似 Token 數（非分詞器精確統計），並唯讀盤點 `SKILL.md` frontmatter 超 `1 KB` 與副本漂移；
  - **Orca 自動化空跑偵測**（僅主 App 與 `cleannest ade` CLI，絕不於 MCP 內呼叫）：經程式碼簽章檢驗與敏感 `prompt` 原地擦除後，可檢視高頻缺少 `--precheck` 的自動化任務，並**提供可複製的預檢腳本範本**（不自動修改自動化設定）；
  - **本地 CI 工作流浪費掃描**：僅於使用者授權的本機工作區內串流掃描 `.github/workflows/*.yml|yaml`（略過 `env:` 值、歧義語法 fail-closed 標為 `uncertain`、不連網），可檢視缺少路徑過濾或並發取消的工作流與 macOS runner 成本分級。
- **專案建置產物熱冷分層與執行前複核**：以固定路徑 `/usr/bin/git` 唯讀探針將建置產物分為 `.hot`（7 天熱保護唯讀提示）、`.dormant`（休眠冷快取）與 `.unknown`（未知）；休眠冷快取預設不預選（`isRecommended == false`），僅於手動確認後移入垃圾桶並支援 `CleanupExecutionLedger` 復原，執行前即時複核 Git 活動與開啟檔案狀態，`.hot` 與 `.unknown` 不可勾選。
- **9 指令 CLI、17 工具 MCP 與純文件 CI 快車道**：唯讀 `cleannest` CLI 擴充至 **9 指令**（新增 `cleannest ade [--json]`），唯讀 stdio `CleanNestMCP` 擴充至 **17 工具**（新增 `cleannest.ade_context_tax` 與 `cleannest.ci_workflow_audit`，並於 `cleannest.dev_doctor` 加入脫敏深度體檢摘要）；同步對齊 `skills/cleannest/`、三語 **4,606 鍵**與 **698 項**自動化測試，並在 `.github/workflows/ci.yml` 導入 Fail-Closed 純文件 Ubuntu 快車道。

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

1. 或開啟官網 [cleannest.si](https://cleannest.si/)（`dl.cleannest.si` 全球邊緣鏡像）及 [GitHub 最新正式 Release](https://github.com/n9896027/CleanNest/releases/latest)，下載 **`CleanNest-0.15.1-76.pkg`**（備用壓縮檔為 `CleanNest-0.15.1-76.zip`）。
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

- **零雲端遙測、零帳號**：無註冊登入、無廣告追蹤；唯一預設對外連線為每 24 小時查詢 GitHub Releases（可於「設定 → 關於」關閉）。
- **硬編碼保護根目錄與垃圾桶優先**：`/System`、`/Library`、使用者家目錄本身、`/Volumes` 及符號連結絕不會進入清理清單，不使用不可逆 `rm -rf`。
- **可選回環 AI 零執行權**：只允許明確的 `http://127.0.0.1:<port>/v1` 端點與脫敏中繼資料，不讀取檔案內容，且無法勾選、結束程序或執行刪除。

完整揭露範圍與私密通報方式請見 [SECURITY.md](SECURITY.md) 與 [PRIVACY.md](PRIVACY.md)。

## 文件導覽

詳細維護文件目前主要以簡體中文撰寫：

| 文件 | 內容 |
| --- | --- |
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

目前版本為 **v0.15.1（Build 76）**，主倉原始碼採用 [GPL-3.0 License](LICENSE)（貢獻者授權條款見 [CLA.md](CLA.md)）。English、简体中文與繁體中文共 **4,606 鍵** String Catalog 與嚴格原始碼審計、`CleanNestSelfTest` 以及 **698 項**本機自動化單元測試（0 失敗，2 項條件跳過）皆已通過；靜態檢查、單元測試、Core/Store 探針、展示截圖與本機建置不等同於全按鈕人工 GUI 狀態矩陣走查、實機鍵盤/VoiceOver 測試、48 小時連續常駐浸泡、實體 Intel 硬體、無電池/無風扇 Mac、macOS 14 乾淨首裝或第三方用戶端真實解除安裝驗收，相關限制均於 [CHANGELOG.md](CHANGELOG.md) 與 [0.15.1 驗證記錄](docs/VERIFICATION-0.15.1.md) 中據實揭露。
