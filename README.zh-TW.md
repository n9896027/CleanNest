<div align="center">

<img src="docs/images/readme/app-icon.png" width="88" height="88" alt="CleanNest Icon">

# CleanNest

**面向 AI 開發工作流程的 macOS 本機執行控制面與安全空間治理。**

將孤兒 MCP 程序樹、監聽連接埠與 Git Worktree、Apple Silicon 統一記憶體與本機模型、硬體壽命體檢及可復原空間清理整合進同一條裝置端證據鏈。先看見、再核實、最後由你決定；檔案預設移至垃圾桶，AI 與命令列永遠不能替你授權刪除。

[简体中文](README.md) · [English](README.en.md) · **繁體中文** · [日本語](README.ja.md) · [Español](README.es.md) · [한국어](README.ko.md)

[![CI](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml)
[![CodeQL](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-0F172A?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6.0%2B-2563EB?logo=swift&logoColor=white)
[![MIT License](https://img.shields.io/badge/License-MIT-38BDF8.svg)](LICENSE)

[官方網站 cleannest.si](https://cleannest.si/) · [下載正式版](https://github.com/n9896027/CleanNest/releases/latest) · [0.14.0 驗證記錄](docs/VERIFICATION-0.14.0.md) · [文件導覽](#文件導覽) · [安全回報](SECURITY.md)

</div>

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="CleanNest 0.13.2 駕駛艙（冷冽鈦銀 · 電光鈷藍預設淺色模式）">
      <p align="center"><sub><strong>冷冽鈦銀 · 電光鈷藍（預設淺色）</strong> · 44 格 APFS 游標光柵尺與硬體遙測頂欄</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="CleanNest 0.13.2 駕駛艙（深空黑鈦 · 冰川青深色模式）">
      <p align="center"><sub><strong>深空黑鈦 · 冰川青（深色稜鏡）</strong> · 原生 Liquid Glass 與高對比等寬數據層級</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>合成展示資料（<code>CLEANNEST_DEMO=1</code>） · 真實本機 App 介面 · 不含使用者檔案、真實程序或私人模型資訊</sub></p>

CleanNest 不是替傳統清理工具套上一層 AI 文案。它專為同時執行 Claude Code、Codex、Cursor、多分支 Git Worktree、oMLX / Ollama 本機模型與開發工具鏈的 Mac 打造：看清誰在佔用空間、哪個孤兒 MCP 仍在消耗記憶體、連接埠綁在哪個 Worktree、統一記憶體還能載入多大模型、電池與 NVMe 健康是否退化，以及哪些項目能安全移入垃圾桶並逐項復原。

## 0.14.0（Build 63）：容器虛擬磁碟稀疏對帳、Xcode 模擬器深層治理與 CLI/MCP 一鍵助手

**0.14.0（Build 63）** 在 **0.13.2 鈦銀/黑曜石雙模光學設計** 與 **0.13.0 AI 執行控制面** 基礎上，新增容器虛擬磁碟與 Xcode 模擬器深層治理、App 內受控 CLI/MCP 配置助手與官方 Homebrew Tap，**504 項自動化測試**、三語 **3,743 鍵**嚴格原始碼審計與內建自檢全部通過（詳見 [0.14.0 驗證記錄](docs/VERIFICATION-0.14.0.md) 與 [0.13.2 驗證記錄](docs/VERIFICATION-0.13.2.md)）：

- **容器虛擬磁碟 APFS 實體區塊對帳與受控回收**：新增「空間治理 → 容器與模擬器」，離線亦可核對 Docker Desktop、OrbStack、Colima 與 Lima 虛擬磁碟真實 APFS 區塊與稀疏體積差額；對 `Local Volumes` 與執行中容器實施 **100% 硬唯讀保護鎖**。
- **Xcode CoreSimulator 深層治理**：統整本機模擬器裝置（區分 `Booted` 鎖定、`Available` 唯讀與 `Unavailable` 舊裝置）、系統級 Cryptex 執行環境與共享快取，確認閒置後將共享快取安全移入 macOS 垃圾桶。
- **官方 Homebrew Tap 與受控 CLI/MCP 接入助手**：支援 `brew install --cask n9896027/tap/cleannest`，並於「設定 → 進階」提供免 `sudo` `~/.local/bin/cleannest` 軟連結與去識別化 Diff 預覽 + `0600` 原檔案備份的 Claude Desktop / Cursor / Claude Code / Codex 一鍵接入。
- **7 指令唯讀 CLI 與 14 工具唯讀 MCP 3.0**：新增 `cleannest containers [--json]` 與 `cleannest.container_simulator_audit`。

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
      <img src="docs/images/readme/cleanup-review.png" alt="以證據為先的安全清理與垃圾桶復原帳本">
      <br><strong>5. 證據優先空間治理與垃圾桶復原帳本</strong><br>
      <sub>內嵌獨立簽章 XPC 掃描隔離、執行前二進位索引複核活躍檔案、完整 SHA-256 重複校驗；個人檔案絕不預選，所有清理移入 macOS 垃圾桶並寫入可單項復原的執行帳本。</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/containers-simulators.png" alt="容器虛擬磁碟與 Xcode 模擬器深層治理">
      <br><strong>6. 容器與模擬器治理 · 7 指令 CLI · 14 工具 MCP 3.0</strong><br>
      <sub>對帳 Docker / OrbStack 虛擬磁碟真實 APFS 實體區塊與稀疏體積，資料卷 100% 唯讀鎖保護；內建 7 指令唯讀 <code>cleannest</code> CLI 與 14 工具唯讀 stdio <code>CleanNestMCP</code>。</sub>
    </td>
  </tr>
</table>

## 下載與安裝

```bash
# 方式一：官方 Homebrew Tap（自動就緒 cleannest 唯讀 CLI）
brew install --cask n9896027/tap/cleannest
```

1. 或開啟 [GitHub 最新正式 Release](https://github.com/n9896027/CleanNest/releases/latest) 及官網 [cleannest.si](https://cleannest.si/)，下載 **`CleanNest-0.14.0-63.pkg`**（備用壓縮檔為 `CleanNest-0.14.0-63.zip`）。
2. 依同頁 `SHA256SUMS` 核對雜湊值，開啟 PKG 於 macOS 安裝器確認安裝至 `/Applications/CleanNest.app`。
3. 一般安裝、日常使用與 App 內更新校驗皆使用 macOS 內建 `pkgutil` 與 `spctl`，**不需要安裝 Xcode、Command Line Tools、Homebrew 或終端機工具**。

系統需求：macOS 14 Sonoma 或更新版本（Universal 2 原生支援 Apple Silicon 與 Intel）。

```bash
# 安裝後可直接呼叫內建唯讀診斷 CLI
cleannest status
cleannest ports --worktrees-only
cleannest containers --json
cleannest doctor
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
| [0.14.0 驗證記錄](docs/VERIFICATION-0.14.0.md) | 容器虛擬磁碟對帳、Xcode 模擬器治理、CLI/MCP 助手與 504 項測試證據 |
| [0.13.2 驗證記錄](docs/VERIFICATION-0.13.2.md) | 鈦銀/黑曜石雙模視覺、Liquid Glass、44 格游標尺、自由拖曳磁吸 HUD 與 495 項測試證據 |
| [0.13.0 驗證記錄](docs/VERIFICATION-0.13.0.md) | 五大工作區、孤兒程序樹、Darwin 連接埠雷達、5 路記憶體沙箱、IOKit 體檢、CLI 與 MCP 3.0 |
| [唯讀 MCP 3.0](docs/MCP.md) | 本機 stdio 設定、14 個唯讀診斷工具與信任邊界 |
| [架構說明](docs/ARCHITECTURE.md) | 模組邊界、XPC 隔離、資料流與失敗關閉控制 |
| [權限說明](docs/PERMISSIONS.md) | 完全磁碟存取、資料夾授權與 Developer ID 簽章身分影響 |
| [更新記錄](CHANGELOG.md) | 歷次發佈版本與架構變更記錄 |

## 開發與驗證邊界

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CleanNestSelfTest
swift Tools/LocalizationAudit.swift Resources/Localizable.xcstrings Sources/CleanNest --strict-source
```

目前正式版本為 **0.14.0（Build 63）**，原始碼採用 [MIT License](LICENSE)。English、简体中文與繁體中文共 3,743 鍵 String Catalog 與嚴格原始碼審計已全部通過；自動化測試與 Apple Silicon 公證建置不等同於實體 Intel 硬體、macOS 14 乾淨安裝或第三方用戶端真實解除安裝驗收，相關限制均於驗證記錄中據實揭露。
