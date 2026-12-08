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
| `config/settings.json` | 表示言語・既定モデル・host/port/ctx/ngl・テーマ |
| `.run/model.env` | 選択中モデルの実行時状態 |
| `.run/settings.env` | `make settings` 保存時の実行時上書き（`lib.sh` が source） |
| `scripts/pi_settings.py` | 設定 TUI / `--show` / `--set` / `--reset` |
| `scripts/pi_models.py` | モデル選択 TUI / 非対話選択 |
| `scripts/make-help.sh` | locale 連動の `make help` |
| `Makefile` | セットアップ・起動・モデル切替・設定の入口 |

## GPU / ビルド方針

1. `scripts/detect-gpu.sh` が `amd-smi` から `GPU_TARGETS` を取得（必要なら `rocminfo`）
2. `config/versions.env` の `LLAMA_CPP_TAG`（既定 **b12977**）で clone/checkout  
   - Qwen4 は **b12969+** 必須。b12977 は安定線（v1.1.1 相当）で Qwen3.5 / Qwen4 両対応
3. 既存 `vendor/llama.cpp` がピンと違う場合は checkout し直し、`build-rocm` を消して再構成
4. HIP のみ / `--target llama-server` のみ。`LLAMA_BUILD_TOOLS=ON` はターゲット存在のため必要

## 設定

永続化先: `config/settings.json`

| キー | 工場出荷既定 | 意味 |
| --- | --- | --- |
| `locale` | `en` | `make help` 等の表示言語（`en` / `ja`） |
| `default_model` | `gemma4-e4b` | カタログ ID。`models.json` の `default` と同期 |
| `llama_host` | `127.0.0.1` | サーバ bind / 接続先 |
| `llama_port` | `9931` | サーバ port |
| `llama_ctx` | `16384` | `-c`（コンテキスト長） |
| `llama_ngl` | `99` | `-ngl`（GPU レイヤ数） |
| `pi_theme` | `dark` | Pi の theme（`.pi/agent/settings.json` へ反映） |

操作:

1. `make settings` → `scripts/pi_settings.py`（curses TUI）
2. ↑↓ で項目移動、←→ で値変更、`r` で工場出荷既定へ戻す（未保存）、Enter/`s` で保存
3. 保存時 (`apply_settings`):
   - `config/settings.json` を更新
   - `config/models.json` の `default` を同期し、`pi_models.py --select … --no-download` を実行
   - Pi の theme を `.pi/agent/settings.json`（および `~/.pi/agent/settings.json` があれば）へ反映
   - `.run/settings.env` に `LLAMA_HOST` / `PORT` / `CTX` / `NGL` / `PI_LOCALE` を書き出し
4. 非対話: `--show` / `--set key=value` / `--reset`（即反映）
5. `scripts/lib.sh` は起動時に `.run/settings.env` があれば source し、`LLAMA_BASE_URL` を `host:port` から再構成する

## モデル

カタログ: `config/models.json`

| ID | ファイル | 備考 |
| --- | --- | --- |
| `gemma4-e4b`（default） | `gemma-4-E4B-it-Q4_K_M.gguf` | Gemma 4 E4B instruct（約4.98GiB）。≤16GB VRAM 向け |
| `qwen3.5-9b` | `Qwen3.5-9B-Q4_K_M.gguf` | ≤16GB VRAM 向け |
| `bonsai-8b` | `Bonsai-8B-Q1_0.gguf` | PrismML 1-bit（約1.16GiB）。Q1_0 カーネルが必要 |
| `qwen4-35b-iq1_s` | Unsloth `UD-IQ1_S` 分割2本 | ≤16GB VRAM 推奨。重み約9.8GiB + PLE lazy-load |
| `qwen4-35b-iq2_xs` | `Qwen4-35B-A3B-IQ2_XS.gguf` | 単一ファイル軽量 quant（~23.6GiB） |
| `qwen4-35b` | `Qwen4-35B-A3B-Q4_K_M.gguf` | 高品質（~37GiB）。16GB では非推奨寄り |

切替:

1. `make models` → `scripts/pi_models.py`（curses TUI: ↑↓←→ / Enter / q）
2. 選択後: `config/models.json` の `"default"` を更新 → `.run/model.env` → Pi 設定
3. 重みが無ければ **ダウンロードするか Y/n**（非対話は `--download` / `--no-download`）
4. `make models MODEL=<id>` は非対話ショートカット（欠落時は自動 DL）
5. 稼働中サーバがあれば再起動が必要（`make stop-server && make start-server`）

## 実行時

| 項目 | 既定 | 上書き経路 |
| --- | --- | --- |
| Host / Port | `127.0.0.1:9931` | `config/settings.json` → `.run/settings.env` / 環境変数 |
| `-ngl` / `-c` | カタログの `ngl` / `context` | settings / `.run/settings.env` / 環境変数が優先 |
| `-a` | カタログの `alias`（Pi model id と一致） | `make models` / settings 経由の選択 |
| その他 | `--jinja` | — |

## Makefile ターゲット

| ターゲット | 内容 |
| --- | --- |
| `deps` | cmake 等が無ければ apt で導入。root なら直接、非 root なら `sudo`（どちらも無ければ失敗）。`node` / `npm` / `hipconfig` / `amd-smi` 必須 |
| `setup` | deps → GPU → pinned build → Pi → default model 選択（カタログ `default` を DL） |
| `run` | server → Pi |
| `settings` | 設定 TUI（`pi_settings.py`）。↑↓移動・←→値変更・`r` で初期化（`--reset` で即反映） |
| `models` / `models MODEL=` | TUI 選択 / 非対話選択（`pi_models.py`）。↑↓←→対応 |
| `help` | `config/settings.json` の locale に応じた日英ヘルプ（`make-help.sh`） |
| `status` | settings / GPU / pin / model / server / binaries |
| `build-server` | ピン留め HIP ビルド |
| `clean` / `distclean` | 生成物削除（後者はモデルも） |

## 成果物と git 管理

| 種別 | パス |
| --- | --- |
| 管理する | `README.md` / `README_ja.md` / `Makefile` / `scripts/`（`pi_settings.py` / `make-help.sh` 含む） / `config/`（`models.json` / `settings.json` / `versions.env`） / `doc/` / `.pi/agent/models.json` / `settings.json` |
| 除外する | `bin/` / `vendor/` / `models/` / `.run/` / `*.log` / `.pi/agent/{bin,sessions,auth.json,models-store.json}` |
