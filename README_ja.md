# Local Pi + ROCm llama-server

ローカル AMD GPU（ROCm/HIP）上の `llama-server` に対して、Pi coding agent を動かします。

英語版: [README.md](README.md)

## 前提条件

- ROCm 対応 AMD GPU（`hipconfig`, `amd-smi`）
- `cmake`, `build-essential`, `nodejs`, `npm`
- Python 3（`make models` / `make settings` 用。標準ライブラリの `curses`）

## クイックスタート

```bash
make setup   # GPU 検出、ピン留め llama-server ビルド、Pi 導入、既定モデル DL
make run     # llama-server 起動後に Pi を起動
```

| 項目 | 既定値 |
| --- | --- |
| エンドポイント | `http://127.0.0.1:9931` |
| モデル | `qwen3.5-9b`（`Qwen3.5-9B-Q4_K_M.gguf`） |
| llama.cpp ピン | `config/versions.env` の `b12977`（Qwen3.5 / Qwen4 対応） |

## アーキテクチャ

`make run` はローカルの Pi（コーディングエージェント）を、ROCm 上の `llama-server` に接続します。Make / スクリプトが GPU 検出・ビルド・設定・モデル選択を束ねます。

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
  end

  subgraph Runtime["実行時"]
    Pi["Pi coding agent<br/>.pi/agent/"]
    Server["llama-server<br/>bin/llama-server"]
    GPU["AMD GPU<br/>ROCm / HIP"]
    Weights["models/*.gguf"]
  end

  Make --> Deps & SettingsTUI & ModelsTUI & Detect & Build & Banner & Start & RunPi
  SettingsTUI & ModelsTUI --> Banner
  SettingsTUI & ModelsTUI & Start & RunPi --> Lib
  Detect --> Build
  Build --> Server
  Start --> Server
  RunPi --> Pi
  Pi -->|"OpenAI 互換 API<br/>127.0.0.1:9931"| Server
  Server --> GPU
  Server --> Weights
```

### 設定・状態のレイヤ

工場出荷（git 管理）とローカル上書き（git 管理外）を分離しています。実行時は後勝ちで解決します。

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

モデル解決順（`lib.sh`）: `MODEL=` → `.run/model.env` → `settings.local.json` → `settings.json` → カタログ `default`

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

設計の詳細は [`doc/design.md`](doc/design.md) を参照してください。

## 設定

```bash
make settings   # TUI: ↑/↓ 移動、←/→ 値変更、r 初期化、Enter 保存
# 非対話:
python3 scripts/pi_settings.py --set locale=ja
python3 scripts/pi_settings.py --reset
```

変更は **`config/settings.local.json`**（git 管理外）に保存されます。  
工場出荷時の既定は `config/settings.json`（git 管理）に置きます。  
項目: 表示言語、既定モデル、host/port、ctx、ngl、Pi テーマ。  
ctx の選択肢は 4096 から 262144（256K）まで。選択中モデル本来のコンテキスト長を超える値は選べず、保存時とサーバ起動時にもその上限以下へ合わせます。  
`r` / `--reset` でローカルファイルを消し、工場出荷既定に戻します。  
`make help` の表示言語もここで選んだ `en` / `ja` に従います。

## モデル切替

```bash
make models                        # 対話 TUI（↑/↓/←/→, Enter）。未取得時は DL 確認
make models MODEL=gemma4-e4b       # 非対話で選択（未取得時は DL）
make stop-server && make start-server   # 新しい重みでサーバを再読込
```

選択は **ローカルのみ** です（`config/settings.local.json` + `.run/model.env`、および生成される `.pi/agent` 設定。いずれも git 管理外）。工場出荷の `config/models.json` の `default` は変更しません。重みが無い場合はダウンロードを尋ねます。カタログ: `config/models.json`。

| ID | Alias | サイズ（目安） | 備考 |
| --- | --- | --- | --- |
| `qwen3.5-9b` | `Qwen3.5-9B-Q4_K_M` | 5.3GiB | 既定。≤16GB VRAM 向け |
| `gemma4-e4b` | `gemma-4-E4B-it-Q4_K_M` | 4.6GiB | Gemma 4 E4B instruct。≤16GB VRAM 向け |
| `bonsai-8b` | `Bonsai-8B-Q1_0` | 1.1GiB | PrismML 1-bit。Q1_0 カーネルが必要 |
| `qwen4-35b-iq1_s` | `Qwen4-35B-A3B-UD-IQ1_S` | 9.8GiB（+ lazy PLE） | ≤16GB VRAM 向け推奨 Qwen4 |
| `qwen4-35b-iq2_xs` | `Qwen4-35B-A3B-IQ2_XS` | 23.6GiB | 単一ファイルの軽量 quant。CPU+GPU offload |
| `qwen4-35b` | `Qwen4-35B-A3B-Q4_K_M` | 37GiB | 高品質。より多くの RAM/VRAM が必要 |

## よく使うコマンド

| コマンド | 説明 |
| --- | --- |
| `make help` | 設定の表示言語に応じたヘルプ（`en` / `ja`） |
| `make deps` | 不足しているビルド依存 / ngrok を apt で導入し、cloudflared が無ければ GitHub Releases から導入（TTY 時は跳ねるうさぎ） |
| `make usagi` | セットアップ時のうさぎアニメを再生（Ctrl+C で終了。apt は走らない） |
| `make settings` | 設定 TUI（言語、モデル、host/port/ctx/ngl、テーマ） |
| `make status` | 設定 / GPU / ピン / モデル / サーバの状態 |
| `make build-server` | ピン留めタグで llama-server を再ビルド |
| `make model` | 現在選択中モデルの重みをダウンロード |
| `make models` / `make models MODEL=<id>` | 既定モデルを選択（TUI / 非対話） |
| `make start-server` / `make stop-server` | サーバの起動 / 停止 |
| `make clean` | ビルド成果物を削除（モデルファイルは保持） |
| `make distclean` | モデルと Pi ローカル状態も含めて完全リセット |

## 任意の上書き

```bash
LLAMA_CPP_TAG=b12977 make build-server
MODEL_REPO=... MODEL_FILE=... make model
LLAMA_BASE_URL=http://127.0.0.1:9931 make run
```

## リファレンス

Pi coding agent の公式情報:

- Website / docs: [https://pi.dev](https://pi.dev) · [https://docs.pi.dev](https://docs.pi.dev)
- GitHub: [https://github.com/earendil-works/pi](https://github.com/earendil-works/pi)
- npm: [@earendil-works/pi-coding-agent](https://www.npmjs.com/package/@earendil-works/pi-coding-agent)
