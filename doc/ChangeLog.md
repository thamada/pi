# 変更履歴

> **注意**:
>   本ドキュメントは変更履歴です。日付はdateコマンドで確認して2026-01-23 12:34:55のように年-月-日 時:分:秒のようにします。
>   最も最新のものから順に並べて記入します。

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
