# 変更履歴

> **注意**:
>   本ドキュメントは変更履歴です。日付はdateコマンドで確認して2026-01-23 12:34:55のように年-月-日 時:分:秒のようにします。
>   最も最新のものから順に並べて記入します。

## 2026-12-10 22:16:34

- `design.md`: コンテキスト長 256K 拡張とモデル本来の上限による切り詰めを現行仕様として反映（選択肢、TUI 表示、`max_context`、GGUF 優先、設定上限、起動時切り詰め、`contextWindow`、構成図）

## 2026-12-10 22:12:33

- `make settings` のコンテキスト長選択肢を 131072 / 262144（256K）まで拡張
- 選択中モデル本来のコンテキスト長を超えないよう、TUI・`--set`・保存時・`lib.sh` のモデル解決で切り詰め
- 本来の上限は GGUF の `<arch>.context_length` を優先し、重みが無いときは `config/models.json` の `max_context` を使用
- `scripts/model_context.py` を追加。`design.md` / README を同期

## 2026-12-10 22:00:59

- `design.md`: `install-deps.sh` / `deps` / `setup` に `cloudflared` 導入仕様を反映（欠落時のみ、GitHub Releases latest、`uname -m` による資産選択、一時ファイル経由で `/usr/local/bin/cloudflared` へ `0755` 配置、導入後 `--version`、既存ならスキップ、必須確認）

## 2026-12-10 22:00:29

- `scripts/install-deps.sh`: `cloudflared` 欠落時に GitHub Releases の最新 Linux バイナリを `/usr/local/bin/cloudflared` へ導入（`curl` 必須、`uname -m` で資産選択）
- 導入後の必須確認に `cloudflared` を追加
- `design.md` / README の `deps` 説明を同期

## 2026-12-10 02:04:16

- `design.md`: `install-deps.sh` 構成表に `preview`（`make usagi`）と回転ポーズ（正面→横→後ろ→正面、dizzy）を明記

## 2026-12-10 02:00:47

- `make usagi`: `install-deps.sh preview` でセットアップと同じうさぎを Ctrl+C まで再生。apt は走らない
- `make help`（日英）と `design.md` の Makefile 仕様を同期

## 2026-12-10 01:58:18

- `scripts/install-deps.sh`: うさぎの待機アニメに、正面から横・後ろ（しっぽ）を経由して正面へ戻る回転を追加。回り終わりは目を回す
- `design.md` の `install-deps.sh` / `deps` 仕様を同期

## 2026-12-10 01:52:45

- `next-step-banner.sh`: locale 連動（local → factory）。呼び出し側の英語文言を `ja` 時に既知フレーズへ置換
- 枠幅を CJK 表示幅（全角=2）で計算し、日本語表示でも桁ずれしないよう修正
- `design.md` の次ステップバナー仕様を同期

## 2026-12-10 01:49:07

- `pi_models.py`: 欠落重みの DL 確認を Sci-Fi ネオン枠（`ask_download`）に刷新。locale 連動（en/ja）、CJK 桁揃え、`NO_COLOR` / 非 TTY 対応
- `pi_settings.py`: 対話 TUI 保存時に `download_mode=ask`（欠落時は DL 確認）。`--set` / `--apply` / `--reset` は従来どおり `--no-download`
- ask 同期時は次ステップバナーを `pi_models` 側に任せ、settings 側の二重表示を回避
- `design.md` の設定操作・モデル切替・DL 確認 UI・Makefile 仕様を同期

## 2026-12-09 15:23:00

- `design.md` の `deps` 仕様を精緻化（`TERM=dumb` ではうさぎ非表示、256 色時は淡いピンク系）

## 2026-12-09 15:10:52

- `scripts/install-deps.sh`: apt 待ちの `[/]` スピナーを、跳ねるうさぎのアスキーアートに変更
- TTY かつ `NO_COLOR` 未設定時のみ淡いピンク。非 TTY は1行メッセージのまま。unpack/configure 以降は従来どおり apt 出力
- `design.md` の `install-deps.sh` / `deps` 仕様を同期

## 2026-12-09 14:44:40

- `scripts/install-deps.sh`: `ngrok` 欠落時に公式 apt リポジトリを追加して導入（`curl` 必須）
- 導入後の必須確認に `ngrok` を追加
- `design.md` の `install-deps.sh` / `deps` 仕様を同期

## 2026-12-09 14:38:51

- 次ステップ案内を共通化: `scripts/next-step-banner.sh <TITLE> <STATUS> <NEXT_CMD>`
- `setup-banner.sh` は互換ラッパ化。`make setup` / `build-server` / `clean` / `distclean`、`download-model.sh`、`pi_models.py`、`pi_settings.py` から利用
- `PI_SKIP_NEXT_STEP` で複合ターゲットの二重バナーを抑制。サーバ稼働時は再起動案内、停止時は `make run` 等
- `design.md` の構成表・実行時図・次ステップ節・Makefile 仕様を同期

## 2026-12-09 13:15:11

- `make setup` 完了メッセージを `scripts/setup-banner.sh` に置き換え（Sci-Fi ネオン枠バナー、`>>> make run <<<` 案内）
- TTY かつ `NO_COLOR` 未設定時のみ ANSI 色。非 TTY / `NO_COLOR` 時は素テキスト
- `design.md` の構成表・実行時図・`setup` 仕様を同期

## 2026-12-09 12:57:25

- `make deps` の apt 処理を `scripts/install-deps.sh` に切り出し（Makefile はスクリプト呼び出しのみ）
- TTY 時は apt update / パッケージ取得中にスピナー表示、unpack/configure 以降は apt 出力を表示。失敗時は抑制行をダンプ
- root / sudo 解決と必須コマンド確認（`node` / `npm` / `hipconfig` / `amd-smi`）は従来どおり
- `design.md` の構成表・実行時図・`deps` 仕様を同期

## 2026-12-09 01:54:57

- `README.md` / `README_ja.md` にアーキテクチャ節を追加（Mermaid: 実行時構成 / 設定・状態レイヤ / `make run` シーケンス）
- `design.md` の構成節に同図を追記し、README との対応を明記

## 2026-12-09 01:14:10

- `__pycache__/` と `*.py[cod]` を `.gitignore` に追加

## 2026-12-09 01:12:55

- `design.md` に設定 TUI の見た目仕様を追記（Sci-Fi HUD、CJK 桁揃え、配色: シアン / グレー / グリーン / ブラウン）

## 2026-12-09 01:12:12

- `make settings` TUI の操作説明・補助テキスト色をブルー(dim)からグレーに変更

## 2026-12-09 01:09:18

- `make settings` TUI のステータス色をアンバーからブラウンに変更（変更可能な端末ではカスタム RGB）

## 2026-12-09 01:08:22

- `make settings` TUI のアクセント色をマゼンタからグリーンに変更

## 2026-12-09 01:05:30

- `make settings` TUI を Sci-Fi HUD 風に刷新。CJK 表示幅でラベルを揃え、⟨値⟩ 列の位置ずれを解消

## 2026-12-09 01:01:14

- `design.md` を現行実装に再同期（`settings.local.json` / ローカルモデル選択 / `--update-catalog` / 解決順 / gitignore / `distclean` 範囲）
- 誤記 `--no-catalog` を `--update-catalog`（工場出荷更新）表記に修正

## 2026-12-09 00:59:02

- モデル選択も git 管理外に変更: `make models` は `settings.local.json` + `.run/model.env` + `.pi/agent` のみ更新
- `config/models.json` の `default` は工場出荷のまま（必要時のみ `--update-catalog`）
- `.pi/agent/models.json` / `settings.json` を gitignore（`git rm --cached`）。解決順を local → factory → catalog に統一

## 2026-12-09 00:56:33

- `make settings` の保存先を `config/settings.local.json`（git 管理外）に分離。`config/settings.json` は工場出荷既定のみ
- settings 経由のモデル選択は実行時 / ローカルのみ反映（`models.json` を汚さない）
- `make-help.sh` は local → factory の順で locale を参照。`distclean` で local も削除

## 2026-12-09 00:50:19

- 既定モデルを `qwen3.5-9b` に戻し、`config` / Pi 設定 / README / design / `pi_settings.py` DEFAULTS を同期

## 2026-12-09 00:46:54

- `design.md` を現行実装に同期（設定セクション、`settings.env` 経由の実行時上書き、既定モデル `gemma4-e4b`、`status` / 管理対象パス）

## 2026-12-09 00:46:36

- 既定モデルを `gemma4-e4b` に変更し、`README.md` / `README_ja.md` / `design.md` / `pi_settings.py` の DEFAULTS を同期

## 2026-12-09 00:35:24

- `make settings` に初期化を追加（TUI の `r`、および `pi_settings.py --reset`）

## 2026-12-09 00:32:35

- `make settings` を追加（`scripts/pi_settings.py`）。↑↓で項目移動、←→で値変更
- `config/settings.json` に locale / default model / host・port・ctx・ngl / Pi theme を保存
- 保存時に `.run/settings.env` を書き出し、`scripts/lib.sh` が source して host/port/ctx/ngl を反映
- `make help` を locale 連動（`scripts/make-help.sh`）
- `make status` に settings 表示を追加
- `make models` も ←→ で移動できるよう改善

## 2026-12-08 23:12:57

- `make deps` の apt インストールを root / sudo 両対応に変更（uid 0 では sudo なし、非 root は sudo、どちらも無ければ失敗）
- `design.md` の `deps` 仕様を同期

## 2026-12-08 22:49:03

- `README.md` / `README_ja.md` のモデル表に `gemma4-e4b` / `bonsai-8b` を追記
- `design.md` のモデル一覧を同期

## 2026-12-08 22:45:54

- モデルカタログに `bonsai-8b`（`Bonsai-8B-Q1_0.gguf` / prism-ml）を追加

## 2026-12-08 22:44:18

- モデルカタログに `gemma4-e4b`（`gemma-4-E4B-it-Q4_K_M.gguf` / unsloth）を追加

## 2026-12-08 22:34:28

- `README.md` を現行構成に同期（ピン留め、`make models`、カタログ、常用コマンド）
- 日本語版 `README_ja.md` を追加（英語版と相互リンク）

## 2026-12-08 22:30:55

- ≤16GB VRAM 向け Qwen4 をカタログ追加: `qwen4-35b-iq1_s`（Unsloth UD-IQ1_S）と `qwen4-35b-iq2_xs`
- 分割 GGUF（`files` / `hf_include`）のダウンロード・存在確認に対応

## 2026-12-08 22:29:31

- モデル選択 TUI / `--list` にファイルサイズ表示を追加（ディスク上 or カタログ `size_bytes`）

## 2026-12-08 22:25:33

- `make models` を Python curses TUI（`scripts/pi_models.py`）に変更（↑↓ / Enter）
- 選択後に `config/models.json` の default を更新し、欠落時はダウンロード確認（Y/n）
- 非対話: `--select` / `--download` / `--no-download`（`MODEL=` 経由でも利用可）

## 2026-12-08 22:01:23

- llama.cpp を `config/versions.env` で **b12977** にピン留め（Qwen3.5 + Qwen4 対応）
- `config/models.json` と `make models` / `make models MODEL=<id>` で default モデル切替を追加（`qwen3.5-9b`, `qwen4-35b`）
- 選択状態を `.run/model.env` に保存し、Pi 設定と server alias を連動

## 2026-12-08 21:29:55

- `README.md` 末尾に Pi 公式リファレンスを英語で追記（pi.dev / docs.pi.dev / GitHub / npm）

## 2026-12-08 21:22:49

- `README.md` に英語の簡潔な利用方法を追加（`make setup` / `make run`、常用コマンド、上書き変数）
- `design.md` の管理対象パスに `README.md` を追記

## 2026-12-08 21:18:44

- `design.md` を同期（`clean` / `distclean` の範囲、成果物と git 管理方針）

## 2026-12-08 21:17:24

- `make clean` で `bin/` / `vendor/` / `.run/` / ログを削除（モデルは保持）
- `make distclean` を追加（モデルと Pi ローカル状態も削除）

## 2026-12-08 21:16:44

- ビルド生成物を git 管理外に整理（`vendor/` / `models/` / `bin/` / `.run/` / `.pi/agent/bin/` など）

## 2026-12-08 20:47:26

- `design.md` を現行実装に同期（`LLAMA_BUILD_TOOLS=ON` 必須、alias/`--jinja`、ctx=16384、`lib.sh`、Makefile ターゲット一覧）
- GPU 名の `shlex` クォートと `~/.pi/agent` への設定複製を設計に明記

## 2026-12-08 20:45:04

- `make setup` / `make run` まで通し確認（RX 9060 XT / gfx1200 / ROCm HIP、VRAM 約 5.8GB 使用）
- `llama-server` にモデル alias `Qwen3.5-9B-Q4_K_M` を付与し Pi から接続可能に

## 2026-12-08 20:36:08

- ローカル Pi + ROCm `llama-server` スタックを追加（`make setup` / `make run`）
- `amd-smi` で AMD GPU（gfx）を検出し、HIP 最小ビルド（`llama-server` のみ / `GPU_TARGETS` 固定）
- 既定モデルを `Qwen3.5-9B-Q4_K_M.gguf`（unsloth）に設定
