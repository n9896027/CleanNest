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

[公式サイト cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.22.0)](https://github.com/n9896027/CleanNest/releases/tag/v0.22.0) · [更新履歴](CHANGELOG.md) · [0.22.0 検証記録](docs/VERIFICATION-0.22.0.md) · [セキュリティ](SECURITY.md)

</div>

**Claude Code / Codex / Cursor** を長時間使ったあと、ウィンドウを閉じても孤児化した MCP プロセスが裏でメモリを消費し続けます。待受ポートがどの **Git Worktree** に紐づいているか分からず、**Apple Silicon** の統合メモリに開発ツールと並行してどの規模のローカル LLM が収まるかも判断しにくい状況です。CleanNest はこれらの実行状態とディスク消費を 1 つの証拠チェーンにまとめます。**先に根拠を確認し、ファイル整理は既定で macOS のゴミ箱へ移動するためいつでも復元できます。** AI や CLI が削除を実行することはありません。

### クイックインストール

```bash
brew install --cask n9896027/tap/cleannest
```

- **Apple 公証インストーラ**：[GitHub Releases (`v0.22.0`)](https://github.com/n9896027/CleanNest/releases) または [cleannest.si](https://cleannest.si/)（`dl.cleannest.si`）から Universal 2 公証済み `CleanNest-0.22.0-88.pkg` を直接入手できます。Xcode やターミナルは不要です。
- **17 ツール読み取り専用 `CleanNestMCP` 内蔵**：9 コマンドの読み取り専用 `cleannest` CLI と 17 ツールの読み取り専用 stdio MCP サーバーを同梱し、AI エージェントが削除・終了権限なしでディスク使用量、孤児 MCP プロセス、ポートと Git Worktree の対応、統合メモリ余裕、ADE コンテキスト税やローカル CI 無駄を監査できます。

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/cosmic-whale-overview.png" alt="CleanNest v0.22.0 Cosmic Sovereign 概要：1600p 10-bit HEVC ゼロコピー背景プレートとウォームオブシディアン操作パネル">
      <p align="center"><sub><strong>Cosmic Sovereign（Pro フラッグシップ）</strong> · <code>2560×1600 30fps 10-bit HEVC</code> ゼロコピー直解プレート（<code>33.6 MB</code> 内蔵）＋ ウォームオブシディアン・ガラス UI</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/settings-three-skins.png" alt="CleanNest v0.22.0 設定画面の 3 段階スキン切替と 33.6 MB 1600p 内蔵プレート状態">
      <p align="center"><sub><strong>3 段階スキン切替とオフライン素材状態</strong> · 無料の既定 <code>Aurora</code> ＆ ゼロ Metal <code>Classic</code>、Pro 専用 <code>Cosmic Sovereign</code>（4K 拡張枠は予約済み）</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/cosmic-menubar-popovers.png" alt="CleanNest v0.22.0 デュアルメニューバーポップオーバー">
      <p align="center"><sub><strong>デュアル・メニューバーポップオーバー</strong> · ローカルモデル監視構造と 6 指標リアルタイム計測</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cosmic-floating-capsule.png" alt="CleanNest v0.22.0 フローティング計測カプセルとデスクトップ 3 カード">
      <p align="center"><sub><strong>フローティング計測カプセル＆デスクトップ 3 カード</strong> · ライト外観設定時でも高コントラスト深黒（<code>16.22:1–18.71:1</code>）を自動維持</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>合成デモデータ（<code>CLEANNEST_DEMO=1</code>） · 実際のローカル macOS UI · 個人ファイルや実プロセス情報は含みません</sub></p>

## v0.22.0（Build 88）の主な更新

**v0.22.0（Build 88）** では **3 段階スキン体系**へ進化しました。旧 `0.21.0` の Pro スキン **`Aurora`（曜黒 `#06070B`／暖白磁 `#F8F6F1` 光学ガラス）を無料既定へ開放**し、ゼロ Metal **`Classic`**（フラット高コントラスト・`0.00 FPS`）と自由に切替可能にしています。オフライン Ed25519 `CN1` Pro ライセンス（`$19` Founding Pro / `$79` Team Pack・買い切り・クラウドアカウント不要）は、熱制御／カスタムファン曲線に加えて第 3 のフラッグシップスキン **`Cosmic Sovereign`** を解放し、未認証ユーザーもメモリ内限定で無料試着できます（`UserDefaults` 書き込みゼロ、`v0.19.1` インストーラ保護は `0 diff`）。ローカルで **1,178 件の自動テスト**（失敗 0・条件付きスキップ 2・新規 `defaults domains` 0、`CosmicAerialPlateTests` `24/24`、`HoverParallaxRemovalTests` `4/4`）、`CleanNestSelfTest`、3 言語 **7,137 キー**の厳格ソース監査（欠落 0・要確認 0・英語 CJK 混入 0）、静的アクセシビリティ監査（0 件）、`Tools/check-ui.py --strict`（216 レンダリング／1,854 キーフレーム／最小コントラスト 16.21／エラー 0）に合格しています（詳細は [CHANGELOG.md](CHANGELOG.md) および [0.22.0 検証記録](docs/VERIFICATION-0.22.0.md)）：

- **`Cosmic Sovereign` ゼロコピー 1600p 10-bit HEVC エンジン**：`AVAssetReader + VTDecompressionSession + CVMetalTextureCache` で内蔵 **`33.6 MB`**（`32.05 MiB` / `33,610,957 bytes`）の B フレームなしシームレスループ母片をハードウェア直解；背景移行時は `LiveSurfaceGate` で即座に `0.00 FPS` 凍結＋デコーダ解放；オフライン 4K 枠は予約済み表示（通信ゼロ）。
- **揺れゼロの堅牢ホバー＆事象の地平面マスク**：背景視差シフト、ドック磁石揺れ、カード追従ネオン掃光を全スキンで撤廃し、`.cosmic` のインタラクティブ星塵へ `umbraMask` を適用。
- **60 秒 4 モード独立実測（Build 88 + `33.6 MB` 母片）**：`Classic` 概要アイドル **0.041% CPU・36.00 MiB・`0.00 FPS`・ゼロ Metal**、`Cosmic Sovereign` 活態 **3.209% CPU・30.35 FPS・226.81 MiB**、退背景 2 秒後凍結 **0.036% CPU・`0.00 FPS`・64.33 MiB・デコーダ `0`**、試着終了後 `Classic` 復帰 **0.044% CPU・`0.00 FPS`・38.89 MiB・デコーダ `0`**。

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
      <br><strong>6. コンテナ＆シミュレータ · 9 コマンド CLI · 17 ツール MCP 3.0</strong><br>
      <sub>Docker / OrbStack 仮想ディスク実ブロック照合とゴミ箱優先シミュレータ整理。9 コマンド読み取り専用 <code>cleannest</code> CLI と 17 ツール <code>CleanNestMCP</code> を内蔵。</sub>
    </td>
  </tr>
</table>

## ダウンロードとインストール

```bash
brew install --cask n9896027/tap/cleannest
```

1. または [cleannest.si](https://cleannest.si/)（`dl.cleannest.si` エッジミラー）や [最新の公式 Release](https://github.com/n9896027/CleanNest/releases/latest) から **`CleanNest-0.22.0-88.pkg`**（または `CleanNest-0.22.0-88.zip`）をダウンロードします。
2. `SHA256SUMS` でチェックサムを確認し、macOS インストーラで `/Applications/CleanNest.app` へインストールします。
3. 通常の利用やアップデート確認は macOS 標準の `pkgutil` / `spctl` のみを使用し、**Xcode・Command Line Tools・Homebrew は不要**です（対応 OS：macOS 14 Sonoma 以降、Universal 2）。

## セキュリティと検証の境界

クラウドテレメトリやアカウント登録は一切ありません。`/System`、`/Library`、ホーム直下、`/Volumes`、シンボリックリンクは整理対象外であり、`rm -rf` は使用しません。任意のローカル AI 連携は `http://127.0.0.1:<port>/v1` のみを受け付け、削除やプロセス終了の権限を持ちません（詳細は [SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)）。

アプリ内 UI は English・簡体字中国語・繁体字中国語の 3 言語 String Catalog（7,137 キー）を提供しています。この日本語 README はプロジェクト範囲を正確に案内するものであり、日本語 UI の完全翻訳を意味しません。また、ローカル単体テスト（1,178 件、失敗 0・条件付きスキップ 2・新規 `defaults domains` 0、`CosmicAerialPlateTests` 24/24、`HoverParallaxRemovalTests` 4/4）、`CleanNestSelfTest`、ローカルビルド、厳格 UI 検証（216 レンダリング／1,854 キーフレーム）および静的チェックは、全ボタンの手動 GUI 状態マトリクス検証、実機キーボード／VoiceOver 操作確認、実機特権ヘルパーの SMC 書き込み、48 時間連続常駐テスト、物理 Intel 実機、バッテリー／ファン非搭載 Mac、macOS 14 クリーン環境での初回導入検証の代替にはなりません。Build 88（内蔵 `33.6 MB` 母片）60 秒 4 モード独立実測は `Classic` 概要アイドル 0.041% CPU／36.00 MiB／`0.00 FPS`／ゼロ Metal、`Cosmic Sovereign` 活態 3.209% CPU／30.35 FPS／226.81 MiB、2 秒猶予後凍結 0.036% CPU／`0.00 FPS`／64.33 MiB／デコーダ `0`、試着終了復帰 0.044% CPU／`0.00 FPS`／38.89 MiB を達成しました（詳細は [0.22.0 検証記録](docs/VERIFICATION-0.22.0.md)）。本リポジトリのソースコードは [GPL-3.0 License](LICENSE)（コントリビューター規約は [CLA.md](CLA.md)）で公開されており、任意のオフライン `CN1` 商用ライセンス（`$19` Founding Pro / `$79` Team Pack・ローカル Ed25519 検証・通信なし）とのデュアルライセンス方式を採用しています。
