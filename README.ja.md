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
[![GPLv3 License](https://img.shields.io/badge/License-GPLv3-38BDF8.svg)](LICENSE)

[公式サイト cleannest.si](https://cleannest.si/) · [最新リリース](https://github.com/n9896027/CleanNest/releases/latest) · [0.14.6 検証記録](docs/VERIFICATION-0.14.6.md) · [セキュリティ](SECURITY.md)

</div>

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="CleanNest 0.14.6 コックピット（徳化白磁・真珠層ライトモード）">
      <p align="center"><sub><strong>徳化白磁＆アコヤ真珠層（既定ライト）</strong> · 純白の釉薬リップ、真珠層トーン、素焼き凹溝</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="CleanNest 0.14.6 コックピット（オブシディアン・ヘイロー・ダークモード）">
      <p align="center"><sub><strong>オブシディアン・ヘイロー（ダーク）</strong> · マット黒曜石キャンバスと薄膜干渉エッジライト</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>合成デモデータ（<code>CLEANNEST_DEMO=1</code>） · 実際のローカル macOS UI · 個人ファイルや実プロセス情報は含みません</sub></p>

## 0.14.6（Build 71）の主な更新

**0.14.6（Build 71）** は **オブシディアン・ヘイロー × 徳化白磁デュアルマテリアル UI**、**7 次元の平易な省スペース診断＆ 4 つの隠れ容量トラップ検出**、**`22pt` 連続スクワークルすりガラス デスクトップ HUD** を導入しました。**525 件の自動テスト**、3 言語 4,323 キーの厳格監査、組み込み自己検査すべてに合格しています（[0.14.6 検証記録](docs/VERIFICATION-0.14.6.md) / [0.14.2 検証記録](docs/VERIFICATION-0.14.2.md)）。

- **デュアルマテリアル UI ＆ `22pt` すりガラス HUD**：ダーク（黒曜石＋薄膜干渉リム）とライト（白磁釉＋アコヤ真珠層）をワンクリック切替。デスクトップ軽カードは `NSVisualEffectView` スクワークルマスクと実ウィンドウ重なり判定（`CGWindowListCopyWindowInfo`）に刷新しました。
- **7 次元省スペース診断＆ 4 大隠れトラップ・6 種コンテナ・7 クライアント MCP**：`code_sign_clone` 残骸、`.turbo`/`.next` キャッシュ、削除済みアプリの孤立データ、`~/.mlx-serve` をゴミ箱優先で安全整理。6 種コンテナ照合、`brew cleanup -s`、7 クライアント読み取り専用 MCP 登録に対応します。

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
      <br><strong>6. コンテナ＆シミュレータ · 7 コマンド CLI · 14 ツール MCP 3.0</strong><br>
      <sub>Docker / OrbStack 仮想ディスク実ブロック照合とゴミ箱優先シミュレータ整理。7 コマンド読み取り専用 <code>cleannest</code> CLI と 14 ツール <code>CleanNestMCP</code> を内蔵。</sub>
    </td>
  </tr>
</table>

## ダウンロードとインストール

```bash
brew install --cask n9896027/tap/cleannest
```

1. または [最新の公式 Release](https://github.com/n9896027/CleanNest/releases/latest) や [cleannest.si](https://cleannest.si/) から **`CleanNest-0.14.6-71.pkg`**（または `CleanNest-0.14.6-71.zip`）をダウンロードします。
2. `SHA256SUMS` でチェックサムを確認し、macOS インストーラで `/Applications/CleanNest.app` へインストールします。
3. 通常の利用やアップデート確認は macOS 標準の `pkgutil` / `spctl` のみを使用し、**Xcode・Command Line Tools・Homebrew は不要**です（対応 OS：macOS 14 Sonoma 以降、Universal 2）。

## セキュリティと検証の境界

クラウドテレメトリやアカウント登録は一切ありません。`/System`、`/Library`、ホーム直下、`/Volumes`、シンボリックリンクは整理対象外であり、`rm -rf` は使用しません。任意のローカル AI 連携は `http://127.0.0.1:<port>/v1` のみを受け付け、削除やプロセス終了の権限を持ちません（詳細は [SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)）。

アプリ内 UI は English・簡体字中国語・繁体字中国語の 3 言語 String Catalog を提供しています。この日本語 README はプロジェクト範囲を正確に案内するものであり、日本語 UI の完全翻訳や物理 Intel 実機・macOS 14 クリーン環境での手動検証完了を意味しません。コードは [GPL-3.0 License](LICENSE)（コントリビューター規約は [CLA.md](CLA.md)）で公開されています。
