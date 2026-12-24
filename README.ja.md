<div align="center">

<img src="docs/images/readme/app-icon.png" width="88" height="88" alt="CleanNest Icon">

# CleanNest

**AI 開発ワークフロー向けの macOS 実行状態診断と復元可能なストレージ管理ツール。**
<br><sub>ADE（Agentic Development Environment）を支えるランタイム・ストレージ衛生レイヤー。</sub>

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-TW.md) · **日本語** · [Español](README.es.md) · [한국어](README.ko.md)

[![CI](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml)
[![CodeQL](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-0F172A?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6.0%2B-2563EB?logo=swift&logoColor=white)
[![GPLv3 License](https://img.shields.io/badge/License-GPLv3-38BDF8.svg)](LICENSE)

[公式サイト cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.20.0)](https://github.com/n9896027/CleanNest/releases/tag/v0.20.0) · [更新履歴](CHANGELOG.md) · [0.20.0 検証記録](docs/VERIFICATION-0.20.0.md) · [セキュリティ](SECURITY.md)

</div>

**Claude Code / Codex / Cursor** を長時間使ったあと、ウィンドウを閉じても孤児化した MCP プロセスが裏でメモリを消費し続けます。待受ポートがどの **Git Worktree** に紐づいているか分からず、**Apple Silicon** の統合メモリに開発ツールと並行してどの規模のローカル LLM が収まるかも判断しにくい状況です。CleanNest はこれらの実行状態とディスク消費を 1 つの証拠チェーンにまとめます。**先に根拠を確認し、ファイル整理は既定で macOS のゴミ箱へ移動するためいつでも復元できます。** AI や CLI が削除を実行することはありません。

### クイックインストール

```bash
brew install --cask n9896027/tap/cleannest
```

- **Apple 公証インストーラ**：[GitHub Releases (`v0.20.0`)](https://github.com/n9896027/CleanNest/releases) または [cleannest.si](https://cleannest.si/)（`dl.cleannest.si`）から Universal 2 公証済み `CleanNest-0.20.0-86.pkg` を直接入手できます。Xcode やターミナルは不要です。
- **17 ツール読み取り専用 `CleanNestMCP` 内蔵**：9 コマンドの読み取り専用 `cleannest` CLI と 17 ツールの読み取り専用 stdio MCP サーバーを同梱し、AI エージェントが削除・終了権限なしでディスク使用量、孤児 MCP プロセス、ポートと Git Worktree の対応、統合メモリ余裕、ADE コンテキスト税やローカル CI 無駄を監査できます。

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="CleanNest ライト画面：根拠チェーン付きクリーンアップ候補とゴミ箱復元履歴">
      <p align="center"><sub><strong>根拠チェーン確認と復元可能な整理（ライト）</strong> · 候補ごとの根拠とディスク消費を確認し、すべての整理を macOS のゴミ箱と復元台帳経由で実行</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="CleanNest ダーク画面：孤児 MCP プロセス、待受ポート、Apple Silicon 統合メモリ余裕">
      <p align="center"><sub><strong>孤児 MCP・ポート・統合メモリ診断（ダーク）</strong> · 未終了 MCP プロセス、LAN 露出ポート、<code>3B–120B</code> ローカルモデルのメモリ余裕を 1 画面で確認</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>合成デモデータ（<code>CLEANNEST_DEMO=1</code>） · 実際のローカル macOS UI · 個人ファイルや実プロセス情報は含みません</sub></p>

## v0.20.0（Build 86）の主な更新

**v0.20.0（Build 86）** では、**Obsidian Night Aurora／Warm Porcelain の多層光学ガラス UI 体系**、macOS 14.0+ 向けに事前コンパイルされた `CNShaders.metallib` による**ネイティブ Metal `MTKView` Compute オーロラコア**、および非アクティブ 2 秒猶予後に `0.00 FPS` へ凍結する **`LiveSurfaceGate`** を導入しました。5 種類の光学コントロール、スプリング式ナビゲーション、動的 `ActivityIsland`、長押し確認ボタン、深度スタック通知、Pro 診断ステージと APFS 光学放射レンズ、さらに枠漏れのない常駐 HUD と適応幅ドラッグ対応テレメトリカプセルを統合しつつ、`v0.19.1` のインストーラ／自動更新保護を `0 diff` で維持しています。ローカルで **1,139 件の自動テスト**（失敗 0・条件付きスキップ 2・新規 `defaults domains` 0）、`CleanNestSelfTest`、3 言語 **7,005 キー**の厳格ソース監査（欠落 0・要確認 0・英語 CJK 混入 0）、静的アクセシビリティ監査（0 件）、`Tools/check-ui.py --strict`（216 レンダリング／3,246 キーフレーム／最小コントラスト 16.21／エラー 0）に合格しています（詳細は [CHANGELOG.md](CHANGELOG.md) および [0.20.0 検証記録](docs/VERIFICATION-0.20.0.md)）：

- **多層光学ガラスと統一コントロール**：`L0`/`L1`/`L2` サーフェストークン、5 種光学コントロール（`CNOpticalControls`）、`FloatingPillNav`、`ActivityIsland`、`HoldToConfirmButton`、`ToastStack` を統一。
- **ネイティブ Metal Compute コア＆`LiveSurfaceGate`**：macOS 14.0+（`PlatformMajor: 14`）対応かつ Universal 2 署名で保護された `CNShaders.metallib` を ~20 FPS で描画し、バックグラウンド遷移 2 秒後に `0.00 FPS` 凍結（非空白最終フレーム保持）。
- **60 秒 6 モード独立実測（Universal 2 Build 86）**：`--menubar-only` **0.1336% CPU・定常 20.13 MiB**（ピーク 21.63 MiB）、デスクトップ 3 カード実表示（3 パネル検証）**0.058% CPU・27.45 MiB**（ピーク 46.74 MiB）、カプセル実表示（1 パネル検証）**0.067% CPU・19.03 MiB**（非表示 **0.071%・19.28 MiB・0.00 FPS**）、`MTKView` 活態 **2.274% CPU・20.68 FPS・227.16 MiB**、凍結 **0.074% CPU・0.00 FPS・64.42 MiB**。

## 6 つのコア機能

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/runtime-ports.png" alt="ポートと Git Worktree レーダー">
      <br><strong>1. ゼロ・サブプロセス ポート＆Worktree レーダー</strong><br>
      <sub><code>proc_pidinfo</code> でソケットを直接走査し、待受ポートをプロセス・作業ディレクトリ・Git Worktree ブランチへ逆引き。<code>0.0.0.0</code> LAN 露出も警告します。</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/local-model-runtime.png" alt="統合メモリサンドボックスとローカルモデルセンター">
      <br><strong>2. 5 区分統合メモリサンドボックス＆モデルセンター</strong><br>
      <sub>Wired / Active / Compressed / モデル常駐 / 空きメモリを分解し、<code>3B–120B</code> 量子化モデルの余裕を判定。oMLX、Ollama、LM Studio などの監視構造と重複ウェイトを可視化します。</sub>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/agent-workspace.png" alt="Agent ワークスペースとデスクトップクライアント点検">
      <br><strong>3. Agent ワークスペース＆孤児 MCP 回収</strong><br>
      <sub>Claude、Codex、Cursor 等 23 種のローカル AI 関連アプリを署名検証で分類。ホスト終了後に残った孤児 MCP ツリーを <code>(PID, 起動時刻)</code> 再確認の上で穏やかに終了します。</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/system-alerts.png" alt="開発環境診断：IOKit バッテリーと NVMe 寿命">
      <br><strong>4. 開発ドクター・リアルタイム計測・フライトレコーダー</strong><br>
      <sub>Rosetta 2 専用アプリ、リンク切れ <code>LaunchAgents</code>、<code>PATH</code> 競合を検査し、<code>IOKit</code> バッテリー／NVMe S.M.A.R.T. 寿命を表示。異常時は <code>&lt; 8 KB</code> の匿名化スナップショットを記録します。</sub>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/space-advisor.png" alt="7次元省スペース診断と隠れトラップ">
      <br><strong>5. 7次元省スペース診断とゴミ箱復元台帳</strong><br>
      <sub><code>code_sign_clone</code>、<code>.turbo/.next</code>、削除済みアプリ残骸を平易な説明とともに検出し、すべて macOS のゴミ箱経由で復元可能に整理します。</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/containers-simulators.png" alt="コンテナ仮想ディスクと Xcode シミュレータ管理">
      <br><strong>6. コンテナ＆シミュレータ · 9 コマンド CLI · 17 ツール MCP 3.0</strong><br>
      <sub>Docker / OrbStack 仮想ディスク実ブロック照合とゴミ箱優先シミュレータ整理。9 コマンド読み取り専用 <code>cleannest</code> CLI と 17 ツール <code>CleanNestMCP</code> を内蔵。</sub>
    </td>
  </tr>
</table>

## ダウンロードとインストール

```bash
brew install --cask n9896027/tap/cleannest
```

1. または [cleannest.si](https://cleannest.si/)（`dl.cleannest.si` エッジミラー）や [最新の公式 Release](https://github.com/n9896027/CleanNest/releases/latest) から **`CleanNest-0.20.0-86.pkg`**（または `CleanNest-0.20.0-86.zip`）をダウンロードします。
2. `SHA256SUMS` でチェックサムを確認し、macOS インストーラで `/Applications/CleanNest.app` へインストールします。
3. 通常の利用やアップデート確認は macOS 標準の `pkgutil` / `spctl` のみを使用し、**Xcode・Command Line Tools・Homebrew は不要**です（対応 OS：macOS 14 Sonoma 以降、Universal 2）。

## セキュリティと検証の境界

クラウドテレメトリやアカウント登録は一切ありません。`/System`、`/Library`、ホーム直下、`/Volumes`、シンボリックリンクは整理対象外であり、`rm -rf` は使用しません。任意のローカル AI 連携は `http://127.0.0.1:<port>/v1` のみを受け付け、削除やプロセス終了の権限を持ちません（詳細は [SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)）。

アプリ内 UI は English・簡体字中国語・繁体字中国語の 3 言語 String Catalog（7,005 キー）を提供しています。この日本語 README はプロジェクト範囲を正確に案内するものであり、日本語 UI の完全翻訳を意味しません。また、ローカル単体テスト（1,139 件、失敗 0・条件付きスキップ 2・新規 `defaults domains` 0）、`CleanNestSelfTest`、ローカルビルド、厳格 UI 検証（216 レンダリング／3,246 キーフレーム）および静的チェックは、全ボタンの手動 GUI 状態マトリクス検証、実機キーボード／VoiceOver 操作確認、実機特権ヘルパーの SMC 書き込み、48 時間連続常駐テスト、物理 Intel 実機、バッテリー／ファン非搭載 Mac、macOS 14 クリーン環境での初回導入検証の代替にはなりません。60 秒 6 モード独立実測は `--menubar-only` 定常 20.13 MiB（ピーク 21.63 MiB・0.1336% CPU）、デスクトップ 3 カード実表示（3 パネル検証）27.45 MiB（ピーク 46.74 MiB・0.058% CPU）、カプセル実表示（1 パネル検証）19.03 MiB（0.067% CPU・非表示 19.28 MiB・0.071%・0.00 FPS）、`MTKView` 活態 2.274% CPU／20.68 FPS／227.16 MiB、2 秒猶予後凍結 0.074% CPU／0.00 FPS／64.42 MiB（非空白最終フレーム保持）を達成しました（詳細は [0.20.0 検証記録](docs/VERIFICATION-0.20.0.md)）。本リポジトリのソースコードは [GPL-3.0 License](LICENSE)（コントリビューター規約は [CLA.md](CLA.md)）で公開されており、任意のオフライン `CN1` 商用ライセンス（ローカル Ed25519 検証・通信なし）とのデュアルライセンス方式を採用しています。
