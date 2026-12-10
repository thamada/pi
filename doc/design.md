# 設計仕様書

> **注意**: 本ドキュメントは設計仕様書です。変更履歴や実装の詳細な変更点については、`ChangeLog.md` を参照してください。本ドキュメントでは、現在のシステムの設計と仕様を記述します。

## 目的

ローカル AMD GPU（ROCm/HIP）上で `llama-server` を動かし、Pi coding agent を `make run` 一発で起動できる環境を提供する。モデル切替・設定変更・llama.cpp バージョン固定も Make から行う。

## 構成

| コンポーネント | 役割 |
| --- | --- |
| `amd-smi` | AMD GPU 検出（製品名 / gfx / VRAM） |
| `llama-server` | GGUF 推論サーバ（HIP・ピン留めソースから最小ビルド） |
| Pi (`@earendil-works/pi-coding-agent`) | コーディングエージェント TUI |
| `config/versions.env` | llama.cpp タグ固定（既定 `b12977`） |
| `config/models.json` | モデルカタログ（`default` + 各モデル定義） |
| `config/settings.json` | 工場出荷設定（git 管理） |
| `config/settings.local.json` | `make settings` のローカル上書き（git 管理外） |
| `.run/model.env` | 選択中モデルの実行時状態 |
| `.run/settings.env` | `make settings` 保存時の実行時上書き（`lib.sh` が source） |
| `scripts/install-deps.sh` | `make deps` 本体 / `make usagi`（引数 `preview`）。`cmake` / `ngrok` 欠落時に apt 導入（TTY かつ `TERM≠dumb` で跳ねてくるっと回るうさぎ＝正面→横→後ろ（しっぽ）→正面、終わりに目を回す。`NO_COLOR` で無色。ngrok は公式 apt リポジトリ）。`cloudflared` 欠落時は GitHub Releases の最新 Linux バイナリを一時ファイルへ取得し、`/usr/local/bin/cloudflared` へ `0755` で配置（`curl` 必須、`uname -m` で資産を選択、導入後に `--version`）。既存ならスキップ。`preview` は apt なしで同じアニメを Ctrl+C まで再生 |
| `scripts/next-step-banner.sh` | 完了後の次コマンド案内バナー（`TITLE` / `STATUS` / `NEXT_CMD`）。locale 連動（local → factory）、CJK 桁揃え。TTY+色可時はネオン枠、`NO_COLOR` / 非 TTY は素テキスト |
| `scripts/setup-banner.sh` | 互換ラッパ。`next-step-banner.sh "SETUP COMPLETE" … "make run"` を呼ぶ |
| `scripts/pi_settings.py` | 設定 TUI / `--show` / `--set` / `--reset`。対話保存時は欠落重みの DL 確認（ask）。保存後に次ステップバナー |
| `scripts/model_context.py` | GGUF の `<arch>.context_length`、無ければカタログ `max_context` からモデル本来のコンテキスト長を求め、要求値をその上限以下に切り詰める |
| `scripts/pi_models.py` | モデル選択 TUI / 非対話選択（既定はローカルのみ。`--update-catalog` で工場出荷更新可）。欠落時は Sci-Fi DL 確認枠。選択後に次ステップバナー |
| `scripts/make-help.sh` | locale 連動の `make help`（local → factory） |
| `Makefile` | セットアップ・起動・モデル切替・設定の入口 |

概要図は `README.md` / `README_ja.md` のアーキテクチャ節にも掲載する（日英でラベルのみ差し替え）。

### 実行時の構成

```mermaid
flowchart LR
  subgraph User["ユーザー"]
    Make["Makefile<br/>setup / run / settings / models"]
  end

  subgraph Scripts["scripts/"]
    Lib["lib.sh<br/>設定・モデル解決"]
    Deps["install-deps.sh"]
    Detect["detect-gpu.sh"]
    Build["build-llama-server.sh"]
    Banner["next-step-banner.sh"]
    Start["start-llama-server.sh"]
    RunPi["run-pi.sh"]
    SettingsTUI["pi_settings.py"]
    ModelsTUI["pi_models.py"]
    CtxLimit["model_context.py<br/>本来のコンテキスト上限"]
  end

  subgraph Runtime["実行時"]
    Pi["Pi coding agent<br/>.pi/agent/"]
    Server["llama-server<br/>bin/llama-server"]
    GPU["AMD GPU<br/>ROCm / HIP"]
    Weights["models/*.gguf"]
  end

  Make --> Deps & SettingsTUI & ModelsTUI & Detect & Build & Banner & Start & RunPi
  SettingsTUI & ModelsTUI --> Banner
  SettingsTUI --> CtxLimit
  Lib --> CtxLimit
  SettingsTUI & ModelsTUI & Start & RunPi --> Lib
  Detect --> Build
  Build --> Server
  Start --> Server
  RunPi --> Pi
  Pi -->|"OpenAI 互換 API<br/>127.0.0.1:9931"| Server
  Server --> GPU
  Server --> Weights
```

### 次ステップバナー

操作完了後に「次に打つコマンド」を統一表示する。

| 項目 | 仕様 |
| --- | --- |
| 本体 | `scripts/next-step-banner.sh <TITLE> <STATUS> <NEXT_CMD>` |
| locale | `settings.local.json` → `settings.json`（`make help` と同じ順）。呼び出し側は英語文言を渡し、`ja` 時は既知フレーズを日本語へ置換 |
| 桁揃え | 枠幅は端末カラム幅（CJK 全角=2）で計算。日本語でも枠がずれない |
| 色 | TTY かつ `NO_COLOR` 未設定時のみ ANSI。それ以外は素テキスト |
| 抑制 | 環境変数 `PI_SKIP_NEXT_STEP` が非空なら表示しない（複合ターゲットの二重表示防止） |
| サーバ稼働時 | `/health` が生きていれば再読込案内（`make stop-server && make start-server`） |
| サーバ停止時 | 多くの場合 `make run`（未 DL 時は `make model`、`distclean` 後は `make setup` など） |

主な呼び出し: `make setup` / `build-server` / `clean` / `distclean`、`download-model.sh`、`pi_models.py`、`pi_settings.py`。`setup` / `distclean` は子ターゲットに `PI_SKIP_NEXT_STEP=1` を渡し、最後のバナーだけ出す。

### 設定・状態のレイヤ

工場出荷（git 管理）とローカル上書き（git 管理外）を分離。実行時は後勝ちで解決する。

```mermaid
flowchart TB
  subgraph Tracked["git 管理"]
    SettingsFactory["config/settings.json<br/>工場出荷設定"]
    ModelsCatalog["config/models.json<br/>モデルカタログ"]
    Versions["config/versions.env<br/>llama.cpp ピン"]
  end

  subgraph Local["git 管理外"]
    SettingsLocal["config/settings.local.json<br/>差分上書き"]
    SettingsEnv[".run/settings.env<br/>host/port/ctx/ngl"]
    ModelEnv[".run/model.env<br/>選択中モデル"]
    PiAgent[".pi/agent/<br/>models.json / settings.json"]
    ModelFiles["models/<br/>GGUF 重み"]
    Binary["bin/llama-server"]
  end

  SettingsFactory --> SettingsLocal
  SettingsLocal --> SettingsEnv
  SettingsLocal --> ModelEnv
  ModelsCatalog --> ModelEnv
  ModelEnv --> PiAgent
  SettingsLocal --> PiAgent
  Versions --> Binary
```

### `make run` の流れ

```mermaid
sequenceDiagram
  participant U as ユーザー
  participant M as make run
  participant S as llama-server
  participant P as Pi
  participant G as AMD GPU

  U->>M: make run
  M->>S: start-server<br/>設定・モデルを読込
  S->>G: HIP で推論
  M->>P: run-pi.sh
  P->>S: chat / completions
  S-->>P: ストリーミング応答
  P-->>U: コーディングエージェント TUI
```

## GPU / ビルド方針

1. `scripts/detect-gpu.sh` が `amd-smi` から `GPU_TARGETS` を取得（必要なら `rocminfo`）
2. `config/versions.env` の `LLAMA_CPP_TAG`（既定 **b12977**）で clone/checkout  
   - Qwen4 は **b12969+** 必須。b12977 は安定線（v1.1.1 相当）で Qwen3.5 / Qwen4 両対応
3. 既存 `vendor/llama.cpp` がピンと違う場合は checkout し直し、`build-rocm` を消して再構成
4. HIP のみ / `--target llama-server` のみ。`LLAMA_BUILD_TOOLS=ON` はターゲット存在のため必要

## 設定

| ファイル | git | 役割 |
| --- | --- | --- |
| `config/settings.json` | 管理する | 工場出荷既定（リポジトリの正） |
| `config/settings.local.json` | 除外する | `make settings` / `make models` の差分上書き |

読み込み: `DEFAULTS` ← `settings.json` ← `settings.local.json`（後勝ち）。ローカルファイルには工場出荷と異なるキーのみを保存。

| キー | 工場出荷既定 | 意味 |
| --- | --- | --- |
| `locale` | `en` | `make help` 等の表示言語（`en` / `ja`） |
| `default_model` | `qwen3.5-9b` | カタログ ID。実行時は `.run/model.env` / `.pi/agent` へ反映（`models.json` は変更しない） |
| `llama_host` | `127.0.0.1` | サーバ bind / 接続先 |
| `llama_port` | `9931` | サーバ port |
| `llama_ctx` | `16384` | `-c`（コンテキスト長）。TUI の選択肢は `4096` / `8192` / `16384` / `32768` / `65536` / `131072` / `262144`（256K）。表示は `値 · max 本来の上限`。選択中モデルの本来の上限を超える値は出さず、保存時も上限以下へ切り詰める |
| `llama_ngl` | `99` | `-ngl`（GPU レイヤ数） |
| `pi_theme` | `dark` | Pi の theme（`.pi/agent/settings.json` へ反映） |

操作:

1. `make settings` → `scripts/pi_settings.py`（Sci-Fi HUD 風 curses TUI）
2. ↑↓ で項目移動、←→ で値変更、`r` で工場出荷既定へ戻す（未保存）、Enter/`s` で保存
3. 保存時 (`apply_settings`):
   - `config/settings.local.json` に工場出荷との差分のみ保存（差分なしなら削除）
   - モデル同期は `download_mode` で制御: 対話 TUI 保存は `ask`（欠落時に `pi_models` の DL 確認）、`--set` / `--apply` / `--reset` は `no`（`--no-download`）
   - `models.json` は触らない。ask 時は次ステップバナーを `pi_models` 側に任せ、settings 側は出さない
   - Pi の theme を `.pi/agent/settings.json`（および `~/.pi/agent/settings.json` があれば）へ反映
   - `.run/settings.env` に `LLAMA_HOST` / `PORT` / `CTX` / `NGL` / `PI_LOCALE` を書き出す。モデル同期より先に書き、Pi の `contextWindow` が直前の `LLAMA_CTX` のまま残らないようにする
4. 非対話: `--show` / `--set key=value` / `--reset`（ローカル削除 + 工場出荷適用）
5. `scripts/lib.sh` は起動時に `.run/settings.env` があれば source し、`LLAMA_BASE_URL` を `host:port` から再構成する
6. コンテキスト長の上限は `scripts/model_context.py` が決める。GGUF メタデータ（`<arch>.context_length`）を優先し、重みが無いときは `config/models.json` の `max_context` を使う。分割 GGUF は先頭シャードを読む。カタログの `context` は起動既定であり上限ではない。上限が取れない場合は工場出荷既定 `16384` を超える値へ上げない
7. TUI は選択肢のうち、本来の上限かつ設定上限 `262144` 以下のものだけを出す。Qwen4 の本来の上限は `1048576` だが、設定で選べる最大は `262144`。TUI でモデルを切り替えたとき、および `--set` / 保存時に、上限を超える `llama_ctx` は上限以下で最も大きい選択肢へ合わせる。上限内の `--set` 値はそのまま残す
8. `lib.sh` のモデル解決でも `LLAMA_CTX` を本来の上限で切り詰め、モデル切替後や環境変数経由の値も `-c` と Pi の `contextWindow` に反映する前に抑える。切り詰めたときは `Clamped context <要求値> -> <適用値> (native maximum for <モデルID>)` を出す。起動時の切り詰めは選択肢への丸めをせず、上限そのものまで許可する

### 設定 TUI 見た目

- 二重線フレーム + `◆ PI / LLAMA · SYSTEM CONFIG` ヘッダ、ドットリーダー、値は `⟨ … ⟩`
- コンテキスト長は `⟨ 値 · max 本来の上限 ⟩` と表示する
- ラベル列は **CJK 表示幅**（全角=2）でパディングし、日英どちらでも `⟨` 列を揃える
- 配色（curses）:

| 役割 | 色 |
| --- | --- |
| フレーム / 値ブラケット | シアン |
| 選択行 | 黒文字 on シアン |
| ブランドアクセント（`◆`） | グリーン |
| 操作説明・リーダー・フッタ | グレー（`can_change_color` 時はカスタム RGB、不可時は白+dim） |
| ステータス（reset 等） | ブラウン（同様にカスタム RGB、不可時は黄+dim） |

## モデル

カタログ: `config/models.json`（`default` は工場出荷既定。通常は変更しない）

| フィールド | 意味 |
| --- | --- |
| `context` | 起動時の既定コンテキスト長。上限ではない |
| `max_context` | モデル本来のコンテキスト長。重みが無いときの上限フォールバック |
| `ngl` | 既定の GPU レイヤ数 |

| ID | ファイル | 備考 |
| --- | --- | --- |
| `qwen3.5-9b`（default） | `Qwen3.5-9B-Q4_K_M.gguf` | ≤16GB VRAM 向け。本来の上限 `max_context` は 262144 |
| `gemma4-e4b` | `gemma-4-E4B-it-Q4_K_M.gguf` | Gemma 4 E4B instruct（約4.98GiB）。≤16GB VRAM 向け。本来の上限は 131072 |
| `bonsai-8b` | `Bonsai-8B-Q1_0.gguf` | PrismML 1-bit（約1.16GiB）。Q1_0 カーネルが必要。本来の上限は 65536 |
| `qwen4-35b-iq1_s` | Unsloth `UD-IQ1_S` 分割2本 | ≤16GB VRAM 推奨。重み約9.8GiB + PLE lazy-load。本来の上限は 1048576 |
| `qwen4-35b-iq2_xs` | `Qwen4-35B-A3B-IQ2_XS.gguf` | 単一ファイル軽量 quant（~23.6GiB）。本来の上限は 1048576 |
| `qwen4-35b` | `Qwen4-35B-A3B-Q4_K_M.gguf` | 高品質（~37GiB）。16GB では非推奨寄り。本来の上限は 1048576 |

切替（いずれも git 管理外）:

1. `make models` → `scripts/pi_models.py`（curses TUI: ↑↓←→ / Enter / q）
2. 選択後: `settings.local.json` の `default_model` + `.run/model.env` + `.pi/agent/{models,settings}.json` を更新
3. `config/models.json` の `default` は触らない（メンテ用に `--update-catalog` でのみ更新可）
4. 重みが無ければ **Sci-Fi ネオン枠の DL 確認**（`ask_download`）。locale は local → factory（`en` / `ja`）。TTY かつ `NO_COLOR` 未設定時のみ色付き。非対話は `--download` / `--no-download`
5. `make models MODEL=<id>` は非対話ショートカット（欠落時は自動 DL）
6. 稼働中サーバがあれば再起動が必要（`make stop-server && make start-server`）

解決順（`lib.sh`）: `MODEL=` → `.run/model.env` → `settings.local.json` → `settings.json` → カタログ `default`

### ダウンロード確認 UI

対話で重み欠落時に表示（`pi_models.ask_download`）:

- シアン二重線枠。タイトル / チャンネル（モデル ID）/ ペイロード（サイズ）/ engage・abort
- ラベル列は CJK 表示幅で揃え、日英どちらでも枠内を整列
- `make settings` の対話保存からも同じ確認へ到達（`download_mode=ask`）

## 実行時

| 項目 | 既定 | 上書き経路 |
| --- | --- | --- |
| Host / Port | `127.0.0.1:9931` | settings（local 優先）→ `.run/settings.env` / 環境変数 |
| `-ngl` / `-c` | カタログの `ngl` / `context` | settings / `.run/settings.env` / 環境変数が優先。`-c` はモデル本来の上限（GGUF または `max_context`）を超えない。Pi の `contextWindow` も切り詰め後の値 |
| `-a` | カタログの `alias`（Pi model id と一致） | `make models` / settings 経由の選択 |
| その他 | `--jinja` | — |

## Makefile ターゲット

| ターゲット | 内容 |
| --- | --- |
| `usagi` | `scripts/install-deps.sh preview`。`deps` と同じ跳ねて回るうさぎを Ctrl+C まで再生。非 TTY / `TERM=dumb` は1行メッセージ。apt は走らない |
| `deps` | `scripts/install-deps.sh`。`cmake` が無ければ apt で `cmake` / `build-essential` / `nodejs` / `npm` / `pkg-config` を導入。`ngrok` が無ければ公式 apt リポジトリ（`ngrok-agent.s3.amazonaws.com`）を追加して導入（`curl` 必須）。`cloudflared` が無ければ GitHub Releases の最新バイナリ（`https://github.com/cloudflare/cloudflared/releases/latest/download/<asset>`）を一時ファイルへ取得し、`/usr/local/bin/cloudflared` に `0755` で配置して `--version` を表示（`curl` 必須。資産は `uname -m`: `x86_64`/`amd64` → `cloudflared-linux-amd64`、`aarch64`/`arm64` → `cloudflared-linux-arm64`、`armv7l`/`armhf` → `cloudflared-linux-arm`、`i386`/`i686` → `cloudflared-linux-386`。未対応アーキテクチャは失敗。既存ならスキップ）。root なら直接、非 root なら `sudo`（どちらも無ければ失敗）。TTY かつ `TERM≠dumb` のとき apt update / ダウンロード中に、跳ねてくるっと回るうさぎを出し（`NO_COLOR` 時は無色、256 色端末では淡いピンク系）、非 TTY / `TERM=dumb` は1行メッセージ。unpack/configure 以降は apt 出力を表示。失敗時は抑制していた行をダンプ。導入後に `node` / `npm` / `hipconfig` / `amd-smi` / `ngrok` / `cloudflared` を必須確認 |
| `setup` | deps（ビルド依存 / `ngrok` / 欠落時は `cloudflared`）→ GPU → pinned build → Pi → カタログ `default` をローカル選択＋DL（子工程は `PI_SKIP_NEXT_STEP=1`）→ `next-step-banner.sh`（`SETUP COMPLETE` / `make run`） |
| `run` | server → Pi |
| `settings` | 設定 TUI（`pi_settings.py`）。結果は `settings.local.json`。ctx は 4096〜262144 で、選択中モデル本来の上限を超えない。`r` / `--reset` でローカル削除。対話保存時は欠落重みの DL 確認。保存後に次ステップバナー（ask 同期時は `pi_models` 側） |
| `models` / `models MODEL=` | TUI 選択 / 非対話選択（`pi_models.py`）。ローカルのみ。↑↓←→対応。欠落時は Sci-Fi DL 確認。選択後に次ステップバナー（未 DL なら `make model`） |
| `model` | 選択中モデルの重み DL（`download-model.sh`）。完了後に次ステップバナー |
| `help` | local → factory の locale に応じた日英ヘルプ（`make-help.sh`） |
| `status` | settings / GPU / pin / model / server / binaries |
| `build-server` | ピン留め HIP ビルド。完了後に次ステップバナー（`make run`）。`setup` 配下では抑制 |
| `clean` / `distclean` | 生成物削除（後者はモデル・`settings.local.json`・生成された `.pi/agent/{models,settings}.json` も）。完了後に次ステップバナー（`clean`→`make build-server`、`distclean`→`make setup`。`distclean` は `clean` のバナーを抑制） |

## 成果物と git 管理

| 種別 | パス |
| --- | --- |
| 管理する | `README.md` / `README_ja.md` / `Makefile` / `scripts/`（`pi_settings.py` / `model_context.py` / `make-help.sh` 含む） / `config/`（`models.json` / `settings.json` / `versions.env`） / `doc/` |
| 除外する | `bin/` / `vendor/` / `models/` / `.run/` / `config/settings.local.json` / `__pycache__/` / `*.py[cod]` / `*.log` / `.pi/agent/{bin,sessions,auth.json,models-store.json,models.json,settings.json}` |
