# 設計仕様書

> **注意**: 本ドキュメントは設計仕様書です。変更履歴や実装の詳細な変更点については、`ChangeLog.md` を参照してください。本ドキュメントでは、現在のシステムの設計と仕様を記述します。

## 目的

ローカル AMD GPU（ROCm/HIP）上で `llama-server` を動かし、Pi coding agent を `make run` 一発で起動できる環境を提供する。

## 構成

| コンポーネント | 役割 |
| --- | --- |
| `amd-smi` | AMD GPU 検出（製品名 / gfx / VRAM） |
| `llama-server` | GGUF 推論サーバ（HIP ビルド、単一ターゲット） |
| Pi (`@earendil-works/pi-coding-agent`) | コーディングエージェント TUI |
| `Makefile` | セットアップ・起動の入口 |
| `scripts/lib.sh` | 共通定数・ヘルパ（パス / health / GPU 検出） |

## GPU / ビルド方針

1. `scripts/detect-gpu.sh` が `amd-smi static --asic/--vram` から `GPU_TARGETS`（例: `gfx1200`）を取得する
2. GPU 名に空白が含まれる場合に備え、検出結果は `shlex.quote` で出力し `eval` 安全にする
3. gfx が取れないときは `rocminfo` でフォールバック
4. `llama.cpp` は **HIP のみ**有効化し、**`--target llama-server` だけ**をビルドする
5. CMake フラグ:
   - `GGML_HIP=ON` / `GPU_TARGETS=<検出値>` 固定（全アーキ向けカーネルを避ける）
   - `LLAMA_BUILD_TESTS=OFF` / `EXAMPLES=OFF` / `APP=OFF`
   - `LLAMA_BUILD_TOOLS=ON` / `LLAMA_BUILD_SERVER=ON`  
     （現行 llama.cpp では `llama-server` が `tools/` 配下のため TOOLS が必要。実ビルド対象は server のみ）

## モデル

- 既定: `unsloth/Qwen3.5-9B-GGUF` の `Qwen3.5-9B-Q4_K_M.gguf`
- 配置: `models/Qwen3.5-9B-Q4_K_M.gguf`
- 上書き可能: `MODEL_REPO` / `MODEL_FILE` / `MODEL_PATH`

## 実行時

| 項目 | 既定値 |
| --- | --- |
| Host / Port | `127.0.0.1:9931` |
| GPU layers (`-ngl`) | `99` |
| Context (`-c`) | `16384` |
| Model alias (`-a`) | `Qwen3.5-9B-Q4_K_M`（Pi の model id と一致） |
| その他 | `--jinja` |

1. `make run` → `start-llama-server.sh` がバックグラウンド起動（PID/ログは `.run/`）
2. `/health` 成功後に `run-pi.sh` が `pi` を起動
3. Pi は `--agent-dir .pi/agent` / provider `local-llama` / model `Qwen3.5-9B-Q4_K_M` を指定
4. プロバイダ設定は `.pi/agent/models.json` と `~/.pi/agent/models.json` の両方へ書き込む

## Makefile ターゲット

| ターゲット | 内容 |
| --- | --- |
| `setup` | deps → GPU 検出 → build → model → Pi 設定 |
| `run` | server 起動 → Pi 起動 |
| `detect-gpu` / `build-server` / `model` / `install-pi` | 各ステップ単体 |
| `start-server` / `stop-server` / `status` | サーバ運用 |
| `clean` | サーバ停止後、`bin/` / `vendor/` / `.run/` / ログを削除（モデルは保持） |
| `distclean` | `clean` + `models/` と Pi ローカル状態（`.pi/agent/bin` / sessions / auth 等）を削除 |

## 成果物と git 管理

ソースとして管理するのは設定とスクリプトのみ。生成物は `.gitignore` で除外する。

| 種別 | パス |
| --- | --- |
| 管理する | `README.md` / `Makefile` / `scripts/` / `doc/` / `.pi/agent/models.json` / `settings.json` |
| 除外する | `bin/` / `vendor/` / `models/` / `.run/` / `*.log` / `.pi/agent/{bin,sessions,auth.json,models-store.json}` |

- `clean` 後の復旧: `make build-server`（モデルは残る）
- `distclean` 後の復旧: `make setup`

## 主要パス

```
README.md
Makefile
.gitignore
scripts/lib.sh
scripts/detect-gpu.sh
scripts/build-llama-server.sh
scripts/download-model.sh
scripts/install-pi.sh
scripts/start-llama-server.sh
scripts/stop-llama-server.sh
scripts/run-pi.sh
bin/llama-server -> vendor/llama.cpp/build-rocm/bin/llama-server   # 生成物
models/                                                            # 生成物
.run/{llama-server.pid,llama-server.log}                           # 実行時
.pi/agent/{models.json,settings.json}                              # 設定（管理対象）
```
