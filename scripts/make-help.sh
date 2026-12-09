#!/usr/bin/env bash
# Localized make help based on settings locale (local override, then factory).
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCALE="en"
for candidate in \
  "${ROOT_DIR}/config/settings.local.json" \
  "${ROOT_DIR}/config/settings.json"
do
  if [[ -f "${candidate}" ]]; then
    LOCALE="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("locale","en"))' "${candidate}")"
    break
  fi
done

if [[ "${LOCALE}" == "ja" ]]; then
  cat <<'EOF'
ターゲット:
  make setup              - 依存導入 + GPU検出 + ピン留めビルド + 既定モデル + Pi
  make usagi              - うさぎアニメーションを再生（Ctrl+C で終了）
  make run                - llama-server (ROCm) 起動後に Pi を起動
  make settings           - 設定TUI（言語 / 既定モデル / host・port・ctx・ngl、rで初期化）
  make detect-gpu         - amd-smi で AMD GPU 情報を表示
  make build-server       - ピン留めタグで llama-server を HIP ビルド
  make models             - モデル選択 TUI（ローカルのみ / ↑↓←→ / Enter）
  make models MODEL=<id>  - 非対話で選択（ローカルのみ、未取得なら DL）
  make model              - 選択中モデルの重みをダウンロード
  make install-pi         - Pi とローカル provider 設定をインストール
  make start-server       - llama-server をバックグラウンド起動
  make stop-server        - llama-server を停止
  make status             - GPU / ピン / モデル / プロセス状態
  make clean              - サーバ停止後、bin/ vendor/ .run/ ログを削除（モデル保持）
  make distclean          - clean + モデルと Pi ローカル状態を削除

モデル ID: config/models.json
llama.cpp ピン: config/versions.env
工場出荷設定: config/settings.json
ローカル設定: config/settings.local.json（make settings / git 管理外）
EOF
else
  cat <<'EOF'
Targets:
  make setup              - deps + GPU + pinned llama-server + default model + Pi
  make usagi              - play the setup bunny animation (Ctrl+C to stop)
  make run                - start llama-server (ROCm) then launch Pi
  make settings           - settings TUI (language / model / host,port,ctx,ngl; r=reset)
  make detect-gpu         - show AMD GPU info from amd-smi
  make build-server       - HIP build of llama-server @ pinned tag (config/versions.env)
  make models             - model picker TUI (local only; ↑↓←→/Enter)
  make models MODEL=<id>  - non-interactive select (local only; + download if missing)
  make model              - download currently selected model weights
  make install-pi         - install Pi coding agent + local provider config
  make start-server       - start llama-server in background
  make stop-server        - stop llama-server
  make status             - health / GPU / process / pin / model status
  make clean              - stop server; remove bin/ vendor/ .run/ logs (keeps model)
  make distclean          - clean + remove models and Pi local agent bins

Model ids: see config/models.json
llama.cpp pin: config/versions.env
Factory settings: config/settings.json
Local settings: config/settings.local.json (make settings; gitignored)
EOF
fi
