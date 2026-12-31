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

[官方網站 cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.23.0)](https://github.com/n9896027/CleanNest/releases/tag/v0.23.0) · [更新記錄](CHANGELOG.md) · [0.23.0 驗證記錄](docs/VERIFICATION-0.23.0.md) · [文件導覽](#文件導覽) · [安全回報](SECURITY.md)

</div>

長時間使用 **Claude Code / Codex / Cursor** 後，視窗關閉了仍有孤兒 MCP 背景程序默默佔用記憶體；本機開了一堆監聽連接埠，卻分不清各自掛在哪個 **Git Worktree** 下；想在 **Apple Silicon** 上載入本機大模型，又拿不準和現有開發工具並跑還能放下多大參數。CleanNest 將這些執行狀態與磁碟佔用整合進同一條可核驗的證據鏈：**先看證據鏈、再由你決定，所有檔案清理預設移至 macOS 垃圾桶且可復原**；17 項免費唯讀 MCP 工具與 9 指令 CLI 嚴格零寫入權限，Pro 權杖化協同工具則透過核心簽章校驗 UDS、原生審批卡與永久免鎖垃圾桶還原實現受控協作。

### 快速安裝

```bash
brew install --cask n9896027/tap/cleannest
```

- **Apple 公證安裝包**：直接至 [GitHub Releases (`v0.23.0`)](https://github.com/n9896027/CleanNest/releases) 或 [cleannest.si](https://cleannest.si/)（`dl.cleannest.si` 全球邊緣鏡像）下載 Universal 2 公證版 `CleanNest-0.23.0-89.pkg`，雙擊即可安裝，無需 Xcode 或終端機。
- **內建 22 工具 `CleanNestMCP`（17 唯讀 + 5 Pro 權杖化協同）**：隨應用程式附帶 9 指令嚴格唯讀 `cleannest` CLI 與 22 工具 stdio MCP 服務（`CleanNestMCP` 零連結 `CleanNestMutation`）：17 項永久免費唯讀工具供 AI 稽核磁碟佔用、孤兒 MCP 程序、連接埠與 Worktree 對應、統一記憶體與 ADE/CI 浪費；5 項 Pro 權杖化協同工具經核心簽章校驗之本機 UDS 路由至 `CleanNest.app`，零路徑／零 PID 參數、分級原生審批、垃圾桶優先且永久免鎖原位還原，支援 10 款用戶端與 4 技能目錄一鍵接入。

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/cosmic-whale-overview.png" alt="CleanNest 星海鯤鵬旗艦風格總覽：1600p 10-bit HEVC 破雲巨鯨與吸積盤電影母片、暖曜玻璃操控台與即時遙測">
      <p align="center"><sub><strong>星海鯤鵬（Cosmic Sovereign · Pro 旗艦）</strong> · <code>2560×1600 30fps 10-bit HEVC</code> 硬體零拷貝直解電影母片（內建 <code>33.6 MB</code>）配暖曜極簡操控台</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/settings-three-skins.png" alt="CleanNest 設定頁三階介面風格與電影級背景素材狀態：免費 Aurora / Classic 自由切換、Pro 星海鯤鵬與 33.6 MB 內建母片">
      <p align="center"><sub><strong>三階風格自由切換與離線素材狀態</strong> · 免費開放預設 <code>Aurora</code> 與零 Metal <code>Classic</code>，Pro 專享 <code>Cosmic Sovereign</code>（4K 離線槽位預留）</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/cosmic-menubar-popovers.png" alt="CleanNest 選單列雙彈窗：本機模型執行中心與即時硬體監測">
      <p align="center"><sub><strong>暖曜選單列雙彈窗（本機模型 + 即時監測）</strong> · 零黑框真實圓角，一屏直覽推理服務拓撲與 6 路核心遙測</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cosmic-floating-capsule.png" alt="CleanNest 桌面懸浮遙測膠囊與三張桌面輕卡片：淺色系統偏好下自動鎖定深曜高對比">
      <p align="center"><sub><strong>懸浮遙測膠囊與桌面三輕卡片</strong> · 真實透明圓角，淺色系統偏好下自動鎖定深曜高對比（<code>16.22:1–18.71:1</code>）</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>合成展示資料（<code>CLEANNEST_DEMO=1</code>） · 真實本機 App 介面 · 不含使用者檔案、真實程序或私人模型資訊</sub></p>

## v0.23.0（Build 89）更新重點

**`v0.23.0`（Build 89）** 正式推出面向個人 AI 的 **Agent-Native 協同控制面**，並同步完成**免費核心感知與 MCP 協定底座校準**。`CleanNestMCP` 工具總數擴充至 **22 項**（完整保留 17 項永久免費唯讀工具，新增 5 項 Pro 兩階段權杖化受控協同工具），`CleanNestMCP` 與 `CleanNestCLI` 二進位檔仍嚴格零連結 `CleanNestMutation`。全套更新零修改保留 `.pkg` 安裝器與更新視窗（`0 diff`），本機 **1,217 項 XCTest**（0 失敗，2 項條件跳過，新增 `defaults domains` 為 0，`AgentNativeProSecurityAndExecutionTests` 連續 10/10 全綠）、`CleanNestSelfTest`、`Tests/ReleaseFixtures/offline.py`、雙目錄三語 **7,336 鍵**嚴格原始碼審計（0 缺失 / 0 待複審 / 英文 0 漢字洩漏）、無障礙靜態審計（0 告警，94 檔案）與 `Tools/check-ui.py --strict`（216 算圖 / 1,852 關鍵幀 / 最小標題對比 16.21 / 0 紫偏 / 0 錯誤）全數通過。完整變更見 [CHANGELOG.md](CHANGELOG.md)，發佈前驗證與未測邊界見 [0.23.0 驗證記錄](docs/VERIFICATION-0.23.0.md)：

- **Agent-Native 權杖化控制面（22 工具：17 免費唯讀 + 5 Pro 協同）**：新增 `pro_discover_candidates`、`pro_submit_plan`、`pro_plan_status`、`pro_undo_transaction`、`pro_manage_preferences`，嚴格零路徑／零 PID 參數與正則短效 HMAC 權杖；所有變更經 `0700`/`0600` 本機 UDS 搭配 `LOCAL_PEERTOKEN` 與核心 `SecCodeCheckValidity`（鎖定 `Identifier=com.zone.cleannest.mcp`）轉送主 App 執行；回傳 APFS 三口徑收據，堅持垃圾桶優先與**永久免授權鎖**事務原位還原；內建退出觸發式延遲清理佇列、只增不減跨 AI 保護盾、Tier 1 原生確認卡與 **10 款用戶端 / 4 技能目錄**接入精靈（內建 `781` 位元組輕量 `SKILL.md`）。
- **免費核心感知與協定校準**：MCP 協定支援 `2026-07-28` 及 `2024-11-05` 等多版本日期降級協商，快照工具新增 `fresh` 參數與自動 `lstat`/TTL 校驗；新增 7 類 AI 開發者大體積目錄活／死拆分（Orca 會話、Codex 會話、無主 MLX KV、uv、pnpm 硬連結分流、Homebrew 已裝下載、Hugging Face Hub 脫鏈與舊修訂區塊）；強化 `code_sign_clone` 掃描期 `lsof` 活躍佔鎖二分、孤兒程序樹祖先狀態向下傳遞與 `toolchains` 跨模組保護一致性。
- **對稱發佈驗簽閉環**：`build.sh` 與 `scripts/verify-release-candidate.sh` 於 `.app` 與 `.pkg` 展開包兩端對稱校驗 `CleanNestMCP` 簽章 `Identifier=com.zone.cleannest.mcp` 及 macOS 14.0+ `CNShaders.metallib`。

## 六大核心能力

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/runtime-ports.png" alt="零子程序連接埠與 Git Worktree 雷達">
      <br><strong>1. 零子程序連接埠與 Git Worktree 雷達</strong><br>
      <sub>直接透過 Darwin <code>proc_pidinfo</code> 讀取核心通訊端，將 <code>3000 / 5173 / 8080 / 11434</code> 等連接埠反向對應至程序、工作目錄與 Git Worktree 分支，並標示 <code>0.0.0.0</code> 區網暴露風險。</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/local-model-runtime.png" alt="本機模型執行中心：本機推理服務拓撲、模型目錄佔用與活躍權重保護">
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
      <br><strong>6. 容器與模擬器治理 · 9 指令 CLI · 22 工具 MCP</strong><br>
      <sub>對帳 Docker / OrbStack 虛擬磁碟真實 APFS 實體區塊與稀疏體積，資料卷 100% 唯讀鎖保護；內建 9 指令唯讀 <code>cleannest</code> CLI 與 22 工具 stdio <code>CleanNestMCP</code>（17 唯讀 + 5 Pro 權杖化協同），支援 10 款用戶端與 4 技能目錄接入。</sub>
    </td>
  </tr>
</table>

## 下載與安裝

```bash
# 方式一：官方 Homebrew Tap（自動就緒 cleannest 唯讀 CLI）
brew install --cask n9896027/tap/cleannest
```

1. 或開啟官網 [cleannest.si](https://cleannest.si/)（`dl.cleannest.si` 全球邊緣鏡像）及 [GitHub 最新正式 Release](https://github.com/n9896027/CleanNest/releases/latest)，下載 **`CleanNest-0.23.0-89.pkg`**（備用壓縮檔為 `CleanNest-0.23.0-89.zip`）。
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
| [0.23.0 驗證記錄](docs/VERIFICATION-0.23.0.md) | 面向個人 AI 的 Agent-Native 協同控制面（22 項 MCP 工具：17 免費唯讀 + 5 Pro 權杖化；UDS + `SecCodeCheckValidity` 簽章鑑權、零路徑參數、Tier 1 原生審批卡、延遲退出清理佇列、APFS 三口徑收據、永久免鎖還原、10 用戶端 / 4 技能目錄與 `781`B `SKILL.md`）+ 免費底座校準（多版本 MCP 協商、`fresh`/`lstat`/TTL 校驗、7 類 AI 開發者目錄活／死拆分、`code_sign_clone` `lsof` 二分與孤兒程序樹傳遞）；1,217 項測試（10/10 並發競態全綠）、7,336 三語鍵、94 檔無障礙 0 告警、216 算圖/1,852 關鍵幀與 `.app`/`.pkg` `CleanNestMCP` 對稱驗簽 |
| [0.22.0 驗證記錄](docs/VERIFICATION-0.22.0.md) | 三階風格架構（免費預設 `Aurora` + 免費零 Metal `Classic` + Pro 旗艦 `Cosmic Sovereign` 星海鯤鵬）、`2560×1600 30fps 10-bit HEVC (hvc1)` 零拷貝直解引擎（內建 `33.6 MB` 母片）、淺色偏好深曜鎖定、穩固零晃動懸停與事件視界星塵遮罩；1,178 項測試（`CosmicAerialPlateTests` `24/24`、`HoverParallaxRemovalTests` `4/4`）、7,137 三語鍵、216 算圖/1,854 關鍵幀；四態 60s 實測 `Classic` 0.041% CPU / 36.00 MiB / 0.00 FPS，`Cosmic Sovereign` 活態 3.209% / 30.35 FPS / 226.81 MiB，退背景凍結 0.036% / 0.00 FPS / 64.33 MiB / `0` 解碼器，退出試穿切回 Classic 0.044% / 0.00 FPS / 38.89 MiB |
| [0.21.0 驗證記錄](docs/VERIFICATION-0.21.0.md) | 單骨架雙風格架構（預設免費零 Metal `Classic` + Pro 離線 `CN1` 永久解鎖 `Aurora` 極光玻璃 + 純記憶體試穿 + 存量升級單次說明）、5 大宿主同步換裝、`EphemeralSnapshotDefaults` 宿主偏好零寫穿、`736pt` 完整 6 指標選單列彈窗與 `FloatingPillNav` 零截斷；1,148 項測試、7,028 三語鍵、216 算圖/1,854 關鍵幀；雙模式 60s 七工況實測 `Classic` 四項皆 `0.00 FPS` & 零 Metal（`--menubar-only` 20.00 MiB / 0.000% CPU、三輕卡 22.50 MiB / 0.036%、膠囊 18.83 MiB / 0.072%、總覽靜置 36.97 MiB / 0.062%），`Aurora` 活態 2.116% / 20.68 FPS、退背景凍結 0.075% / 0.00 FPS、退出試穿切回 Classic 0.061% / 0.00 FPS |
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
| [MCP 服務（17 唯讀 + 5 Pro 權杖化）](docs/MCP.md) | 本機 stdio 設定、22 項工具（17 免費唯讀 + 5 Pro 權杖化受控協同）、UDS 簽章鑑權與信任邊界 |
| [架構說明](docs/ARCHITECTURE.md) | 模組邊界、XPC 隔離、資料流與失敗關閉控制 |
| [權限說明](docs/PERMISSIONS.md) | 完全磁碟存取、資料夾授權與 Developer ID 簽章身分影響 |
| [更新記錄](CHANGELOG.md) | 歷次發佈版本與架構變更記錄 |

## 開發與驗證邊界

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest
swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source
```

目前版本為 **v0.23.0（Build 89）**，採雙授權模式：主倉原始碼採用 [GPL-3.0 License](LICENSE)（貢獻者授權條款見 [CLA.md](CLA.md)），可選離線 `CN1` 商業授權（`$19` Founding Pro / `$79` Team Pack，一次買斷、本機 Ed25519 驗簽、零連網）用於解鎖 5 項 Agent-Native 權杖化協同 MCP 工具（`cleannest.pro_undo_transaction` 原位還原永久免授權鎖）、`Pro 工作台` 進階自動化執行、有風扇 Mac 的按需溫控助手及風扇曲線寫入，以及旗艦第三檔風格 `Cosmic Sovereign`（星海鯤鵬，內建 `33.6 MB` 1600p 10-bit HEVC 無縫母片，未啟用授權支援純記憶體試穿）；所有免費掃描、清理、移除、Worktree/模型瘦身、唯讀遙測、9 指令 CLI 與 17 項唯讀 MCP 工具於免費預設 `Aurora` 與免費零 Metal `Classic` 雙風格下 100% 開放。English、简体中文與繁體中文共 **7,336 鍵** String Catalog 與雙目錄嚴格原始碼審計（`Sources/CleanNest` 113 檔與 `Sources/CleanNestCore` 125 檔均為 0 缺失 / 0 待複審 / 英文 0 漢字洩漏）、`CleanNestSelfTest`、`Tests/ReleaseFixtures/offline.py`、**1,217 項**本機自動化單元測試（0 失敗，2 項條件跳過，新增 `defaults domains` 為 0，含 `AgentNativeProSecurityAndExecutionTests` 10/10 連續全綠）、無障礙靜態審計（0 告警，94 檔）與 `Tools/check-ui.py --strict`（216 算圖 / 1,852 關鍵幀 / 最小標題對比 16.21 / 0 錯誤）皆已通過；靜態檢查、單元測試、本機建置與產物實測不等同於全按鈕人工 GUI 狀態矩陣走查、實機鍵盤/VoiceOver 測試、正式 Developer ID 公證跨用戶端實機聯調、實機特權助手調速、48 小時連續常駐浸泡、實體 Intel 硬體、無電池/無風扇 Mac、macOS 14 乾淨首裝或第三方用戶端真實解除安裝驗收。相關限制均於 [CHANGELOG.md](CHANGELOG.md) 與 [0.23.0 驗證記錄](docs/VERIFICATION-0.23.0.md) 中據實揭露。
