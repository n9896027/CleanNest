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

[公式サイト cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.18.1)](https://github.com/n9896027/CleanNest/releases/tag/v0.18.1) · [更新履歴](CHANGELOG.md) · [0.18.1 検証記録](docs/VERIFICATION-0.18.1.md) · [セキュリティ](SECURITY.md)

</div>

**Claude Code / Codex / Cursor** を長時間使ったあと、ウィンドウを閉じても孤児化した MCP プロセスが裏でメモリを消費し続けます。待受ポートがどの **Git Worktree** に紐づいているか分からず、**Apple Silicon** の統合メモリに開発ツールと並行してどの規模のローカル LLM が収まるかも判断しにくい状況です。CleanNest はこれらの実行状態とディスク消費を 1 つの証拠チェーンにまとめます。**先に根拠を確認し、ファイル整理は既定で macOS のゴミ箱へ移動するためいつでも復元できます。** AI や CLI が削除を実行することはありません。

### クイックインストール

```bash
brew install --cask n9896027/tap/cleannest
```

- **Apple 公証インストーラ**：[GitHub Releases (`v0.18.1`)](https://github.com/n9896027/CleanNest/releases) または [cleannest.si](https://cleannest.si/)（`dl.cleannest.si`）から Universal 2 公証済み `CleanNest-0.18.1-82.pkg` を直接入手できます。Xcode やターミナルは不要です。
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

## v0.19.0 (Build 83)

This local candidate adds the native storage stage, model protection review, worktree cache evidence, and read-only source-prevention cards.

Final local verification executed 1,151 XCTest tests with 2 skipped and 0 failures.

## v0.18.1（Build 82）の主な更新

**v0.18.1（Build 82）** では `v0.18.0` のデスクトップ浮遊テレメトリカプセル HUD におけるメインスレッド高 CPU 再描画ループを修正し、公証済み `.pkg` 更新後の安全な自動終了・再起動フロー（15 種の書き込み処理ガード、ビルド番号比較、古い `.pkg` 整理、`--menubar-only` メニューバー更新通知）を実装しました。ローカルで **935 件の自動テスト**（失敗 0・条件付きスキップ 2）、`CleanNestSelfTest`、3 言語 **5,460 キー**の厳格ソース監査（欠落 0・要確認 0）に合格しています（詳細は [CHANGELOG.md](CHANGELOG.md) および [0.18.1 検証記録](docs/VERIFICATION-0.18.1.md)）：

- **浮遊テレメトリカプセル低 CPU ホットフィックス（P0）**：可視性コーディネーターと `ThermalHostProbe` に同値ショートサーキットを導入し、冗長な `@Published` 通知を削除。`activeLocalModelDescriptors` をバックグラウンド非同期キャッシュへ移行し、カプセル表示中の 18 秒静置実測で平均 CPU `1.56%`、メインスレッド `99.96%` アイドルを確認。
- **公証 `.pkg` アップグレード自動終了・再起動フロー**：`BundleIsRelocatable=false` で `/Applications/CleanNest.app` に固定し、安全な `preinstall`/`postinstall` スクリプトで既存プロセスを `SIGTERM` で穏やかに終了、`CleanNestThermalHelper` を更新し、元の形態（ウィンドウ／`--menubar-only`）でコンソールユーザー権限により再起動（初回 `brew install --cask` では GUI を開かない）。アプリ側には 15 種の書き込み排他ガード、短命 `0600` 再起動ビーコン、古い `.pkg` 自動整理を実装。
- **6 ワークスペース構成＆`< 50 MiB` ゲート**：6 ワークスペース / 13 画面および Pro ワークベンチの 4 つの決定論的分析エンジンを継承しつつ、`--menubar-only` のメニューバー更新バナーを追加。`--menubar-only` 物理フットプリントは定常 **33.9 MiB（34,737 KB）**・ピーク **38.3 MiB（39,169 KB）**（50 MiB 未満）です。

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

1. または [cleannest.si](https://cleannest.si/)（`dl.cleannest.si` エッジミラー）や [最新の公式 Release](https://github.com/n9896027/CleanNest/releases/latest) から **`CleanNest-0.18.1-82.pkg`**（または `CleanNest-0.18.1-82.zip`）をダウンロードします。
2. `SHA256SUMS` でチェックサムを確認し、macOS インストーラで `/Applications/CleanNest.app` へインストールします。
3. 通常の利用やアップデート確認は macOS 標準の `pkgutil` / `spctl` のみを使用し、**Xcode・Command Line Tools・Homebrew は不要**です（対応 OS：macOS 14 Sonoma 以降、Universal 2）。

## セキュリティと検証の境界

クラウドテレメトリやアカウント登録は一切ありません。`/System`、`/Library`、ホーム直下、`/Volumes`、シンボリックリンクは整理対象外であり、`rm -rf` は使用しません。任意のローカル AI 連携は `http://127.0.0.1:<port>/v1` のみを受け付け、削除やプロセス終了の権限を持ちません（詳細は [SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)）。

アプリ内 UI は English・簡体字中国語・繁体字中国語の 3 言語 String Catalog（5,460 キー）を提供しています。この日本語 README はプロジェクト範囲を正確に案内するものであり、日本語 UI の完全翻訳を意味しません。また、ローカル単体テスト（935 件）、`CleanNestSelfTest`、ローカルビルドおよび静的チェックは、全ボタンの手動 GUI 状態マトリクス検証、実機キーボード／VoiceOver 操作確認、実機特権ヘルパーの SMC 書き込み、48 時間連続常駐テスト、物理 Intel 実機、バッテリー／ファン非搭載 Mac、macOS 14 クリーン環境での初回導入検証の代替にはなりません。メニューバー常駐の物理フットプリントは定常終了値 33.9 MiB（34,737 KB）・ピーク 38.3 MiB（39,169 KB）で、50 MiB 未満です（詳細は [0.18.1 検証記録](docs/VERIFICATION-0.18.1.md)）。本リポジトリのソースコードは [GPL-3.0 License](LICENSE)（コントリビューター規約は [CLA.md](CLA.md)）で公開されており、任意のオフライン `CN1` 商用ライセンス（ローカル Ed25519 検証・通信なし）とのデュアルライセンス方式を採用しています。
