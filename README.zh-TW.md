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
[![GPLv3 License](https://img.shields.io/badge/License-GPLv3-38BDF8.svg)](LICENSE)

[官方網站 cleannest.si](https://cleannest.si/) · [下載正式版](https://github.com/n9896027/CleanNest/releases/latest) · [0.14.6 驗證記錄](docs/VERIFICATION-0.14.6.md) · [文件導覽](#文件導覽) · [安全回報](SECURITY.md)

</div>

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="CleanNest 0.14.6 駕駛艙（德化珠光白瓷預設淺色模式）">
      <p align="center"><sub><strong>德化珠光白瓷（預設淺色）</strong> · 白瓷厚釉唇口、次表面 Akoya 母貝暈彩與內凹素胎瓷槽</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="CleanNest 0.14.6 駕駛艙（黑曜薄膜干涉深色模式）">
      <p align="center"><sub><strong>黑曜薄膜（Obsidian Halo 深色）</strong> · 消光黑曜舞台、單焦點薄膜干涉光邊與 3D 珍珠游標尺</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>合成展示資料（<code>CLEANNEST_DEMO=1</code>） · 真實本機 App 介面 · 不含使用者檔案、真實程序或私人模型資訊</sub></p>

CleanNest 不是替傳統清理工具套上一層 AI 文案。它專為同時執行 Claude Code、Codex、Cursor、多分支 Git Worktree、oMLX / Ollama 本機模型與開發工具鏈的 Mac 打造：用白話看清誰在偷偷吃掉數百 GB 空間、哪個孤兒 MCP 仍在消耗記憶體、連接埠綁在哪個 Worktree、統一記憶體還能載入多大模型、電池與 NVMe 健康是否退化，以及哪些項目能安全移入垃圾桶並逐項復原。

## 0.14.6（Build 71）：「黑曜薄膜 × 德化珠光白瓷」雙材質視覺、7 維白話省空間與 4 大隱藏陷阱、超橢圓毛玻璃桌面 HUD

**0.14.6（Build 71）** 在 **0.14.2 零子程序低功耗引擎與 6 類容器/MCP 生態**基礎上，完成雙材質光學設計系統煥新、全應用白話說明重構、7 維省空間推薦與 4 類隱蔽吞盤大戶直掃，以及 `22pt` 連續超橢圓桌面輕卡片 HUD 重鑄與全倉精修；**525 項自動化測試**、三語 **4,323 鍵**嚴格原始碼審計與內建自檢全部通過（詳見 [0.14.6 驗證記錄](docs/VERIFICATION-0.14.6.md) 與 [0.14.2 驗證記錄](docs/VERIFICATION-0.14.2.md)）：

- **「黑曜薄膜 × 德化珠光白瓷」雙材質光學體系**：深色模式採用消光黑曜舞台（`#08090D`）、全頁唯一 `04 Rim Card` 薄膜干涉邊緣光與 3D 珍珠游標控制項；淺色模式採用溫潤素胎側欄（`#F4F1EB`）、`1.5pt` 純白厚釉唇口、次表面玫瑰香檳/蛋白紫/天青母貝柔暈與內凹素胎瓷槽，支援側欄底部一鍵即時切換。
- **7 維白話「省空間推薦」與 4 大隱藏吞盤陷阱直掃**：免授權零連環彈窗直掃啟動卷與家目錄（`FTS_SKIP` 自動跳過隱私目錄），100% 保留登入態、聊天記錄與專案原始碼，新增自動檢出 `/private/var/folders/.../code_sign_clone` 簽章死副本、專案內 `.turbo`/`.next`/Playwright 編譯快取、已移除軟體 `Application Support` 孤立資料包與 `~/.mlx-serve` 隱藏大模型目錄，並提示垃圾桶待清空容量。
- **`22pt` 連續超橢圓毛玻璃桌面輕卡片 HUD 與全倉精修**：消除透明 `NSPanel` 直角外框陰影溢出，以原生 `NSVisualEffectView(.behindWindow)` 超橢圓遮罩呈現桌面毛玻璃；接入 `CGWindowListCopyWindowInfo` 真實視窗遮擋感知，並修復黑盒子歷史熱狀態歸一化、模型帳本聯動與巢狀快取去重。
- **零子程序引擎、6 類容器治理與 7 用戶端唯讀 MCP**：支援 `brew install --cask n9896027/tap/cleannest`，並於「設定 → 進階」提供去識別化 Diff 預覽 + `0600` 原檔案備份的 **Claude Desktop、Cursor、Claude Code、Codex、Windsurf、Gemini CLI 與 Zed（`context_servers`）** 一鍵接入。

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

1. 或開啟 [GitHub 最新正式 Release](https://github.com/n9896027/CleanNest/releases/latest) 及官網 [cleannest.si](https://cleannest.si/)，下載 **`CleanNest-0.14.6-71.pkg`**（備用壓縮檔為 `CleanNest-0.14.6-71.zip`）。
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
| [0.14.6 驗證記錄](docs/VERIFICATION-0.14.6.md) | 黑曜薄膜 × 德化珠光白瓷雙材質、7 維省空間與 4 大隱藏陷阱、超橢圓毛玻璃 HUD 與 525 項測試證據 |
| [0.14.2 驗證記錄](docs/VERIFICATION-0.14.2.md) | 零子程序靜默門禁、一體式選單列與 `GUARD` 角標、6 類容器/Homebrew 治理、7 用戶端 MCP 與 512 項測試證據 |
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

目前正式版本為 **0.14.6（Build 71）**，主倉原始碼採用 [GPL-3.0 License](LICENSE)（貢獻者授權條款見 [CLA.md](CLA.md)）。English、简体中文與繁體中文共 4,323 鍵 String Catalog 與嚴格原始碼審計已全部通過；自動化測試與 Apple Silicon 公證建置不等同於實體 Intel 硬體、macOS 14 乾淨安裝或第三方用戶端真實解除安裝驗收，相關限制均於驗證記錄中據實揭露。
