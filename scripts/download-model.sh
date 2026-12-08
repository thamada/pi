#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "${ROOT_DIR}/scripts/lib.sh"

ensure_dirs

if [[ -f "${MODEL_PATH}" ]]; then
  SIZE="$(du -h "${MODEL_PATH}" | awk '{print $1}')"
  log "Model already present: ${MODEL_PATH} (${SIZE})"
  exit 0
fi

URL="https://huggingface.co/${MODEL_REPO}/resolve/main/${MODEL_FILE}"
TMP="${MODEL_PATH}.partial"
log "Downloading ${MODEL_REPO}/${MODEL_FILE} ..."
log "URL: ${URL}"

if command -v hf >/dev/null 2>&1; then
  hf download "${MODEL_REPO}" "${MODEL_FILE}" --local-dir "${MODEL_DIR}"
elif command -v huggingface-cli >/dev/null 2>&1; then
  huggingface-cli download "${MODEL_REPO}" "${MODEL_FILE}" --local-dir "${MODEL_DIR}"
else
  curl -fL --retry 5 --retry-delay 2 -o "${TMP}" "${URL}"
  mv "${TMP}" "${MODEL_PATH}"
fi

[[ -f "${MODEL_PATH}" ]] || die "Download finished but ${MODEL_PATH} missing"
log "Model ready: ${MODEL_PATH} ($(du -h "${MODEL_PATH}" | awk '{print $1}'))"
