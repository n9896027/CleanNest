<div align="center">

<img src="docs/images/readme/app-icon.png" width="88" height="88" alt="CleanNest Icon">

# CleanNest

**AI 開発ワークフロー向けのオンデバイス macOS 実行制御プレーンと安全なストレージガバナンス。**

孤児化した MCP プロセスツリー、待受ポートと Git Worktree、Apple Silicon 統合メモリとローカル LLM、ハードウェア寿命診断、ゴミ箱優先の復元可能なクリーンアップを 1 つのローカル証拠チェーンに統合します。まず確認し、検証し、最後に自分で判断します。AI や CLI が削除を実行することは決してありません。

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-TW.md) · **日本語** · [Español](README.es.md) · [한국어](README.ko.md)

[![CI](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml)
[![CodeQL](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-0F172A?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6.0%2B-2563EB?logo=swift&logoColor=white)
[![MIT License](https://img.shields.io/badge/License-MIT-38BDF8.svg)](LICENSE)

[公式サイト cleannest.si](https://cleannest.si/) · [最新リリース](https://github.com/n9896027/CleanNest/releases/latest) · [0.13.2 検証記録](docs/VERIFICATION-0.13.2.md) · [セキュリティ](SECURITY.md)

</div>

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="CleanNest 0.13.2 コックピット（チタニウム・ライトモード）">
      <p align="center"><sub><strong>チタニウム・オプティカル（既定ライト）</strong> · 44 目盛り APFS バーニアゲージとハードウェアテレメトリ</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="CleanNest 0.13.2 コックピット（スペースブラック・ダークモード）">
      <p align="center"><sub><strong>スペースブラック・オブシディアン（ダーク）</strong> · ネイティブ Liquid Glass と高コントラスト階層</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>合成デモデータ（<code>CLEANNEST_DEMO=1</code>） · 実際のローカル macOS UI · 個人ファイルや実プロセス情報は含みません</sub></p>

## 0.13.2（Build 62）の主な更新

**0.13.2（Build 62）** は **0.13.0 AI 実行制御プレーン** を基盤に、デュアルモードの光学デザイン刷新と自由移動・磁気スナップ対応デスクトップ HUD を統合しました。**495 件の自動テスト**、3 言語 3,621 キーの厳格監査、組み込み自己検査すべてに合格しています（[0.13.2 検証記録](docs/VERIFICATION-0.13.2.md) / [0.13.0 検証記録](docs/VERIFICATION-0.13.0.md)）。

- **チタニウム・ライト ＆ オブシディアン・ダーク**：従来の緑色アクセントを廃止し、クールチタニウムシルバー＋エレクトリックコバルト（既定ライト）とスペースブラック＋グレイシャルシアン（ダーク）へ刷新。多層光学リングの新しい `AppIcon` とサイドバーエンブレムを採用しました。
- **macOS ネイティブ Liquid Glass とバーニア目盛り**：`macOS 26+` ではネイティブ `.glassEffect`、`macOS 14–15` では `0kzh/glisse` 屈折ガラスを使用。44 目盛り APFS 容量ゲージと、ローカルモデルの `3B–120B` 縦型バーニア適合スケールを搭載しています。
- **自由ドラッグ＆磁気スナップ対応デスクトップ HUD**：アンロック時は初回クリックから即座にドラッグでき、他のウィジェット端へ **7pt で磁気スナップ**（`⌥ Option` キー押下で一時解除）、マルチディスプレイ間もシームレスに移動可能です。
- **0.13.0 実行制御プレーンを完全搭載**：孤児 MCP プロセスツリーの安全な `SIGTERM` 回収、サブプロセス不要の Darwin ソケットポート＆ Git Worktree レーダー、Apple Silicon 5 区分統合メモリサンドボックス、`IOKit` バッテリー／NVMe S.M.A.R.T. 開発診断、`< 8 KB` フライトレコーダー、読み取り専用 `cleannest` CLI、**13 ツールの読み取り専用 MCP 3.0**。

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
      <img src="docs/images/readme/cleanup-review.png" alt="根拠に基づく安全なクリーンアップ">
      <br><strong>5. 根拠優先の空間整理とゴミ箱復元台帳</strong><br>
      <sub>独立署名 XPC スキャナ、実行前の稼働中ファイル照合、完全 SHA-256 重複確認を実行。すべての整理は macOS のゴミ箱を経由し、項目単位で復元できます。</sub>
    </td>
    <td width="50%">
      <br><strong>6. 磁気スナップ HUD · 読み取り専用 CLI · 13 ツール MCP 3.0</strong><br><br>
      <sub>• <strong>デスクトップ HUD ＆ WidgetKit</strong>：自由配置・磁気スナップ対応。<br>• <strong><code>cleannest</code> CLI</strong>：<code>status</code> / <code>ports</code> / <code>orphans</code> / <code>doctor</code> / <code>scan --dry-run --json</code>（削除権限なし）。<br>• <strong><code>CleanNestMCP</code></strong>：13 個の読み取り専用 stdio 診断ツールを提供。</sub>
    </td>
  </tr>
</table>

## ダウンロードとインストール

1. [最新の公式 Release](https://github.com/n9896027/CleanNest/releases/latest) または [cleannest.si](https://cleannest.si/) から **`CleanNest-0.13.2-62.pkg`**（または `CleanNest-0.13.2-62.zip`）をダウンロードします。
2. `SHA256SUMS` でチェックサムを確認し、macOS インストーラで `/Applications/CleanNest.app` へインストールします。
3. 通常の利用やアップデート確認は macOS 標準の `pkgutil` / `spctl` のみを使用し、**Xcode・Command Line Tools・Homebrew は不要**です（対応 OS：macOS 14 Sonoma 以降、Universal 2）。

## セキュリティと検証の境界

クラウドテレメトリやアカウント登録は一切ありません。`/System`、`/Library`、ホーム直下、`/Volumes`、シンボリックリンクは整理対象外であり、`rm -rf` は使用しません。任意のローカル AI 連携は `http://127.0.0.1:<port>/v1` のみを受け付け、削除やプロセス終了の権限を持ちません（詳細は [SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)）。

アプリ内 UI は English・簡体字中国語・繁体字中国語の 3 言語 String Catalog を提供しています。この日本語 README はプロジェクト範囲を正確に案内するものであり、日本語 UI の完全翻訳や物理 Intel 実機・macOS 14 クリーン環境での手動検証完了を意味しません。コードは [MIT License](LICENSE) で公開されています。
