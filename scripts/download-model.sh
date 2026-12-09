#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "${ROOT_DIR}/scripts/lib.sh"

ensure_dirs
load_model_selection

show_model_next_step() {
  local status="$1"
  [[ -n "${PI_SKIP_NEXT_STEP:-}" ]] && return 0
  if server_healthy; then
    "${ROOT_DIR}/scripts/next-step-banner.sh" "MODEL READY" \
      "Server running — reload weights." \
      "make stop-server && make start-server"
  else
    "${ROOT_DIR}/scripts/next-step-banner.sh" "MODEL READY" "${status}" "make run"
  fi
}

if model_files_present; then
  if [[ -f "${MODEL_PATH}" ]]; then
    SIZE="$(du -h "${MODEL_PATH}" | awk '{print $1}')"
    log "Model already present: ${MODEL_PATH} (${SIZE})"
  else
    log "Model files already present under ${MODEL_DIR}"
  fi
  show_model_next_step "Weights available locally."
  exit 0
fi

log "Downloading ${MODEL_ID}: ${MODEL_REPO} ..."
mkdir -p "$(dirname "${MODEL_PATH}")"

download_with_hf() {
  local bin="$1"
  if [[ -n "${MODEL_HF_INCLUDE}" ]]; then
    "${bin}" download "${MODEL_REPO}" --include "${MODEL_HF_INCLUDE}" --local-dir "${MODEL_DIR}"
  elif [[ "$(wc -w <<<"${MODEL_FILES}")" -gt 1 ]]; then
    local rel
    for rel in ${MODEL_FILES}; do
      "${bin}" download "${MODEL_REPO}" "${rel}" --local-dir "${MODEL_DIR}"
    done
  else
    "${bin}" download "${MODEL_REPO}" "${MODEL_FILE}" --local-dir "${MODEL_DIR}"
  fi
}

if command -v hf >/dev/null 2>&1; then
  download_with_hf hf
elif command -v huggingface-cli >/dev/null 2>&1; then
  download_with_hf huggingface-cli
else
  for rel in ${MODEL_FILES}; do
    url="https://huggingface.co/${MODEL_REPO}/resolve/main/${rel}"
    dest="${MODEL_DIR}/${rel}"
    tmp="${dest}.partial"
    mkdir -p "$(dirname "${dest}")"
    log "URL: ${url}"
    curl -fL --retry 5 --retry-delay 2 -o "${tmp}" "${url}"
    mv "${tmp}" "${dest}"
  done
fi

model_files_present || die "Download finished but model files missing under ${MODEL_DIR}"
[[ -f "${MODEL_PATH}" ]] || die "Primary model file missing: ${MODEL_PATH}"
log "Model ready: ${MODEL_PATH} ($(du -h "${MODEL_PATH}" | awk '{print $1}'))"
if [[ "$(wc -w <<<"${MODEL_FILES}")" -gt 1 ]]; then
  log "Shards: ${MODEL_FILES}"
fi
show_model_next_step "Weights available locally."
