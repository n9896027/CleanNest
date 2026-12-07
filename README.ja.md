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

[公式サイト cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.15.1)](https://github.com/n9896027/CleanNest/releases/tag/v0.15.1) · [更新履歴](CHANGELOG.md) · [0.15.1 検証記録](docs/VERIFICATION-0.15.1.md) · [セキュリティ](SECURITY.md)

</div>

**Claude Code / Codex / Cursor** を長時間使ったあと、ウィンドウを閉じても孤児化した MCP プロセスが裏でメモリを消費し続けます。待受ポートがどの **Git Worktree** に紐づいているか分からず、**Apple Silicon** の統合メモリに開発ツールと並行してどの規模のローカル LLM が収まるかも判断しにくい状況です。CleanNest はこれらの実行状態とディスク消費を 1 つの証拠チェーンにまとめます。**先に根拠を確認し、ファイル整理は既定で macOS のゴミ箱へ移動するためいつでも復元できます。** AI や CLI が削除を実行することはありません。

### クイックインストール

```bash
brew install --cask n9896027/tap/cleannest
```

- **Apple 公証インストーラ**：[GitHub Releases (`v0.15.1`)](https://github.com/n9896027/CleanNest/releases) または [cleannest.si](https://cleannest.si/)（`dl.cleannest.si`）から Universal 2 公証済み `CleanNest-0.15.1-76.pkg` を直接入手できます。Xcode やターミナルは不要です。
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

## v0.15.1（Build 76）の主な更新

**v0.15.1（Build 76）** は **ADE 効率・コンテキスト管理版**です。既存の 5 ワークスペース構成のままサイドバー項目を増やさず、ハードコードされたプライバシー基盤、LaunchAgent の 4 分類読み取り専用詳細診断、ADE 効率・コンテキストの読み取り専用棚卸し、ビルド成果物のホット／コールド階層化を導入しました。ローカルで **698 件の自動テスト**（失敗 0・条件付きスキップ 2）、`CleanNestSelfTest`、3 言語 **4,606 キー**の厳格ソース監査（欠落 0・要確認 0）に合格しています（詳細は [CHANGELOG.md](CHANGELOG.md) および [0.15.1 検証記録](docs/VERIFICATION-0.15.1.md)）。

- **プライバシー基盤とバイト級 plist 許可リストリーダー**：最大 32 ホップのシンボリックリンク解決と Fail-Closed を備えた設定変更不可の `PrivacyPathDenylist` を導入し、ファイルを開く前に `.env*`・`.secrets`・`.ssh`・`.gnupg`・`.aws`・`vault` 経路を遮断。LaunchAgent plist 読み取りを独自バイト級 `LaunchdPlistAllowlistReader`（`512 KiB` 上限バッファ＋`memset_s` ゼロクリア、`PropertyListSerialization` へフォールバックせず `EnvironmentVariables` を構造的にスキップ）へ統一しました。
- **LaunchAgent 4 分類の読み取り専用詳細診断**：開発ドクター内に閲覧可能／読み取り専用棚卸しとして組み込み、**失効スケジュール**・**終了コード `127` の実行ゴースト**・**`~/Library/LaunchAgents` 残余ファイル**（`lstat` のみ）・**無効化デーモンとコールド重み**を確認できます。`healthScore` を減点せず、削除資格も広げません。終了コード `127` 項目はコピー可能な `launchctl bootout` コマンド文字列を提示するだけで、アンインストールは代行しません。
- **ADE 効率とコンテキストの読み取り専用棚卸し**：サイドバーを増やさず「Agent ワークスペース」内に組み込み、すべて**閲覧可能／読み取り専用棚卸し**として動作します（ファイルの自動変更・自動削除は一切行いません）：
  - **コンテキスト税レーダー**：`CLAUDE.md`・`AGENTS.md`・`GEMINI.md`・Orca Bot `SOUL.md`/`MEMORY.md` のバイト数・行数と**バイト数に基づく概算トークン数**（トークナイザによる厳密計測ではありません）を閲覧可能にし、`SKILL.md` frontmatter `>1 KB` やコピー乖離も読み取り専用で棚卸しします；
  - **Orca 自動化空振り検出**（メイン App と `cleannest ade` CLI 専用、MCP からは起動しません）：署名検証と `prompt` のその場消去のうえ `--precheck` 未設定の高頻度ジョブを一覧し、**コピー可能なプリチェック用スクリプトテンプレートを提示**します（自動化設定は自動変更しません）；
  - **ローカル CI ワークフロー無駄スキャン**：ユーザー許可済みのローカルワークスペース内のみで `.github/workflows/*.yml|yaml` をオフライン走査し（`env:` 値はスキップ、曖昧な YAML 構文は `uncertain` に Fail-Closed）、パスフィルタ／並行キャンセル欠如と macOS runner コスト段階を閲覧できます。
- **ビルド成果物のホット／コールド階層化と実行前再確認**：固定パス `/usr/bin/git` の読み取り専用プローブで `.hot`（7 日間の保護通知）・`.dormant`（休止コールドキャッシュ）・`.unknown` に分類。休止コールドキャッシュは既定で未選択とし、手動確認後にゴミ箱へ移動して `CleanupExecutionLedger` で復元可能、実行直前にも Git 活動と開いているファイルを再確認します（`.hot` / `.unknown` は選択不可）。
- **9 コマンド CLI・17 ツール MCP・ドキュメント専用 CI 高速レーン**：読み取り専用 `cleannest` CLI を **9 コマンド**（`cleannest ade [--json]` 追加）、読み取り専用 stdio `CleanNestMCP` を **17 ツール**（`cleannest.ade_context_tax`・`cleannest.ci_workflow_audit` 追加）へ拡張し、`.github/workflows/ci.yml` に Fail-Closed のドキュメント専用 Ubuntu 高速レーンを追加しました。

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

1. または [cleannest.si](https://cleannest.si/)（`dl.cleannest.si` エッジミラー）や [最新の公式 Release](https://github.com/n9896027/CleanNest/releases/latest) から **`CleanNest-0.15.1-76.pkg`**（または `CleanNest-0.15.1-76.zip`）をダウンロードします。
2. `SHA256SUMS` でチェックサムを確認し、macOS インストーラで `/Applications/CleanNest.app` へインストールします。
3. 通常の利用やアップデート確認は macOS 標準の `pkgutil` / `spctl` のみを使用し、**Xcode・Command Line Tools・Homebrew は不要**です（対応 OS：macOS 14 Sonoma 以降、Universal 2）。

## セキュリティと検証の境界

クラウドテレメトリやアカウント登録は一切ありません。`/System`、`/Library`、ホーム直下、`/Volumes`、シンボリックリンクは整理対象外であり、`rm -rf` は使用しません。任意のローカル AI 連携は `http://127.0.0.1:<port>/v1` のみを受け付け、削除やプロセス終了の権限を持ちません（詳細は [SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)）。

アプリ内 UI は English・簡体字中国語・繁体字中国語の 3 言語 String Catalog（4,606 キー）を提供しています。この日本語 README はプロジェクト範囲を正確に案内するものであり、日本語 UI の完全翻訳を意味しません。また、ローカル単体テスト（698 件）、`CleanNestSelfTest`、Core/Store プローブ、デモ画面や静的チェックは、全ボタンの手動 GUI 状態マトリクス検証、実機キーボード／VoiceOver 操作確認、48 時間連続常駐テスト、物理 Intel 実機、バッテリー／ファン非搭載 Mac、macOS 14 クリーン環境での初回導入検証の代替にはなりません（詳細は [0.15.1 検証記録](docs/VERIFICATION-0.15.1.md)）。コードは [GPL-3.0 License](LICENSE)（コントリビューター規約は [CLA.md](CLA.md)）で公開されています。
