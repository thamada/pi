#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "${ROOT_DIR}/scripts/lib.sh"

ensure_dirs
load_model_selection

if ! command -v npm >/dev/null 2>&1; then
  die "npm is required. Run: make deps"
fi

log "Installing @earendil-works/pi-coding-agent globally..."
npm install -g --ignore-scripts @earendil-works/pi-coding-agent

if ! command -v pi >/dev/null 2>&1; then
  NPM_PREFIX="$(npm prefix -g)"
  export PATH="${NPM_PREFIX}/bin:${PATH}"
fi

command -v pi >/dev/null 2>&1 || die "pi binary not found after install"
log "pi installed: $(command -v pi)"
pi --version || true

# Persist selection (if none yet) and write Pi provider config for current model.
if [[ ! -f "${MODEL_STATE_FILE}" ]]; then
  save_model_selection "${MODEL_ID}"
fi
write_pi_model_config
log "Pi provider configured -> ${LLAMA_BASE_URL}/v1 (model ${MODEL_ALIAS})"
