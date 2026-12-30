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

[公式サイト cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.23.0)](https://github.com/n9896027/CleanNest/releases/tag/v0.23.0) · [更新履歴](CHANGELOG.md) · [0.23.0 検証記録](docs/VERIFICATION-0.23.0.md) · [セキュリティ](SECURITY.md)

</div>

**Claude Code / Codex / Cursor** を長時間使ったあと、ウィンドウを閉じても孤児化した MCP プロセスが裏でメモリを消費し続けます。待受ポートがどの **Git Worktree** に紐づいているか分からず、**Apple Silicon** の統合メモリに開発ツールと並行してどの規模のローカル LLM が収まるかも判断しにくい状況です。CleanNest はこれらの実行状態とディスク消費を 1 つの証拠チェーンにまとめます。**先に根拠を確認し、ファイル整理は既定で macOS のゴミ箱へ移動するためいつでも復元できます。** 17 種の無料読み取り専用 MCP ツールと 9 コマンド CLI に書き込み権限はなく、Pro のトークン化協調ツールもカーネル署名検証付き UDS・ネイティブ承認カード・ライセンス不要の原状復元で厳格に制御されます。

### クイックインストール

```bash
brew install --cask n9896027/tap/cleannest
```

- **Apple 公証インストーラ**：[GitHub Releases (`v0.23.0`)](https://github.com/n9896027/CleanNest/releases) または [cleannest.si](https://cleannest.si/)（`dl.cleannest.si`）から Universal 2 公証済み `CleanNest-0.23.0-89.pkg` を直接入手できます。Xcode やターミナルは不要です。
- **22 ツール `CleanNestMCP` 内蔵（17 読み取り専用 + 5 Pro トークン化協調）**：9 コマンドの読み取り専用 `cleannest` CLI と 22 ツールの stdio MCP サーバー（`CleanNestMutation` 非依存）を同梱。17 種の無料読み取り専用ツールに加え、5 種の Pro トークン化協調ツールがローカル UDS（`SecCodeCheckValidity` 署名検証）・パス／PID 禁止・ネイティブ承認カード・ゴミ箱優先＆永久ライセンス不要の原状復元に対応し、10 クライアント／4 スキルディレクトリ導入ガイドを備えます。

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/cosmic-whale-overview.png" alt="CleanNest Cosmic Sovereign 概要：1600p 10-bit HEVC ゼロコピー背景プレートとウォームオブシディアン操作パネル">
      <p align="center"><sub><strong>Cosmic Sovereign（Pro フラッグシップ）</strong> · <code>2560×1600 30fps 10-bit HEVC</code> ゼロコピー直解プレート（<code>33.6 MB</code> 内蔵）＋ ウォームオブシディアン・ガラス UI</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/settings-three-skins.png" alt="CleanNest 設定画面の 3 段階スキン切替と 33.6 MB 1600p 内蔵プレート状態">
      <p align="center"><sub><strong>3 段階スキン切替とオフライン素材状態</strong> · 無料の既定 <code>Aurora</code> ＆ ゼロ Metal <code>Classic</code>、Pro 専用 <code>Cosmic Sovereign</code>（4K 拡張枠は予約済み）</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/cosmic-menubar-popovers.png" alt="CleanNest デュアルメニューバーポップオーバー">
      <p align="center"><sub><strong>デュアル・メニューバーポップオーバー</strong> · ローカルモデル監視構造と 6 指標リアルタイム計測</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cosmic-floating-capsule.png" alt="CleanNest フローティング計測カプセルとデスクトップ 3 カード">
      <p align="center"><sub><strong>フローティング計測カプセル＆デスクトップ 3 カード</strong> · ライト外観設定時でも高コントラスト深黒（<code>16.22:1–18.71:1</code>）を自動維持</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>合成デモデータ（<code>CLEANNEST_DEMO=1</code>） · 実際のローカル macOS UI · 個人ファイルや実プロセス情報は含みません</sub></p>

## v0.23.0（Build 89）の主な更新

**v0.23.0（Build 89）** では個人 AI 向けの **Agent-Native 制御プレーン**を導入し、あわせて**無料コアの認識精度と MCP プロトコル基盤**を刷新しました。`CleanNestMCP` は計 **22 ツール**（17 種の永久無料読み取り専用ツール＋ 5 種の Pro 2 段階トークン化協調ツール）となりつつ、`CleanNestMCP` / `CleanNestCLI` とも `CleanNestMutation` 非依存を厳守しています（インストーラ／アップデータ保護ロジックは `0 diff`）。ローカルで **1,217 件の自動テスト**（失敗 0・条件付きスキップ 2・新規 `defaults domains` 0、`AgentNativeProSecurityAndExecutionTests` 10/10 連続合格）、`CleanNestSelfTest`、`Tests/ReleaseFixtures/offline.py`、3 言語 **7,336 キー**の二重パス厳格ソース監査（欠落 0・要確認 0・英語 CJK 混入 0）、静的アクセシビリティ監査（94 ファイル 0 件）、`Tools/check-ui.py --strict`（216 レンダリング／1,852 キーフレーム／最小コントラスト 16.21／エラー 0）に合格しています（詳細は [CHANGELOG.md](CHANGELOG.md) および [0.23.0 検証記録](docs/VERIFICATION-0.23.0.md)）：

- **Agent-Native トークン化制御プレーン（22 ツール）**：パス／PID 引数ゼロ＆正規表現 HMAC 短命トークン、`0700`/`0600` ローカル UDS＋カーネル `SecCodeCheckValidity`（`Identifier=com.zone.cleannest.mcp`）認証、APFS 3 指標レシート、ゴミ箱優先＆**永久ライセンス不要の原状復元**、終了トリガー遅延クリーンアップキュー、単調増加クロス AI 保護台帳、Tier 1 ネイティブ承認カード、**10 クライアント／4 スキルディレクトリ**導入ガイド（`781` バイト軽量 `SKILL.md` 同梱）を実装。
- **無料コア認識＆MCP 互換性強化**：`2024-11-05` を含む複数バージョンの MCP 日付フォールバックネゴシエーション、スナップショット `fresh` 引数と自動 `lstat`/TTL 鮮度検証、7 種の AI 開発者ディレクトリ（Orca／Codex セッション、MLX KV、uv、pnpm ハードリンク分離、Homebrew ダウンロード、Hugging Face Hub 孤立／旧リビジョン blob）の生／死分離、`code_sign_clone` の `lsof` ロック二分、孤児プロセスツリー伝播、および `toolchains` 保護統一を実装。
- **対称署名検証の補完**：`build.sh` と `scripts/verify-release-candidate.sh` が `.app` と展開 `.pkg` の両方で `CleanNestMCP` の `Identifier=com.zone.cleannest.mcp` と macOS 14.0+ `CNShaders.metallib` を対称検証します。

## 6 つのコア機能

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/runtime-ports.png" alt="ポートと Git Worktree レーダー">
      <br><strong>1. ゼロ・サブプロセス ポート＆Worktree レーダー</strong><br>
      <sub><code>proc_pidinfo</code> でソケットを直接走査し、待受ポートをプロセス・作業ディレクトリ・Git Worktree ブランチへ逆引き。<code>0.0.0.0</code> LAN 露出も警告します。</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/local-model-runtime.png" alt="ローカルモデルランタイムセンター：推論サービス監視構造、モデル容量、アクティブ重み保護">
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
      <br><strong>6. コンテナ＆シミュレータ · 9 コマンド CLI · 22 ツール MCP</strong><br>
      <sub>Docker / OrbStack 仮想ディスク実ブロック照合とゴミ箱優先シミュレータ整理。9 コマンド読み取り専用 <code>cleannest</code> CLI と 22 ツール <code>CleanNestMCP</code>（17 読み取り専用＋5 Pro トークン化、10 クライアント／4 スキルディレクトリ対応）を内蔵。</sub>
    </td>
  </tr>
</table>

## ダウンロードとインストール

```bash
brew install --cask n9896027/tap/cleannest
```

1. または [cleannest.si](https://cleannest.si/)（`dl.cleannest.si` エッジミラー）や [最新の公式 Release](https://github.com/n9896027/CleanNest/releases/latest) から **`CleanNest-0.23.0-89.pkg`**（または `CleanNest-0.23.0-89.zip`）をダウンロードします。
2. `SHA256SUMS` でチェックサムを確認し、macOS インストーラで `/Applications/CleanNest.app` へインストールします。
3. 通常の利用やアップデート確認は macOS 標準の `pkgutil` / `spctl` のみを使用し、**Xcode・Command Line Tools・Homebrew は不要**です（対応 OS：macOS 14 Sonoma 以降、Universal 2）。

## セキュリティと検証の境界

クラウドテレメトリやアカウント登録は一切ありません。`/System`、`/Library`、ホーム直下、`/Volumes`、シンボリックリンクは整理対象外であり、`rm -rf` は使用しません。任意のローカル AI 連携は `http://127.0.0.1:<port>/v1` のみを受け付け、削除やプロセス終了の権限を持ちません（詳細は [SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)）。

アプリ内 UI は English・簡体字中国語・繁体字中国語の 3 言語 String Catalog（7,336 キー、二重パス厳格ソース監査欠落 0）を提供しています。この日本語 README はプロジェクト範囲を正確に案内するものであり、日本語 UI の完全翻訳を意味しません。また、ローカル単体テスト（1,217 件、失敗 0・条件付きスキップ 2・新規 `defaults domains` 0、`AgentNativeProSecurityAndExecutionTests` 10/10 連続合格）、`CleanNestSelfTest`、`Tests/ReleaseFixtures/offline.py`、ローカルビルド、厳格 UI 検証（216 レンダリング／1,852 キーフレーム）および静的チェック（94 ファイル 0 件）は、全ボタンの手動 GUI 状態マトリクス検証、実機キーボード／VoiceOver 操作確認、公証済み Developer ID 環境でのサードパーティクライアント UDS 連携、実機特権ヘルパーの SMC 書き込み、48 時間連続常駐テスト、物理 Intel 実機、バッテリー／ファン非搭載 Mac、macOS 14 クリーン環境での初回導入検証の代替にはなりません（詳細は [0.23.0 検証記録](docs/VERIFICATION-0.23.0.md)）。本リポジトリのソースコードは [GPL-3.0 License](LICENSE)（コントリビューター規約は [CLA.md](CLA.md)）で公開されており、任意のオフライン `CN1` 商用ライセンス（`$19` Founding Pro / `$79` Team Pack・ローカル Ed25519 検証・通信なし；`pro_undo_transaction` 原状復元は永久ライセンス不要）とのデュアルライセンス方式を採用しています。
