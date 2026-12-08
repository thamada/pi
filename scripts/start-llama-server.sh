#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "${ROOT_DIR}/scripts/lib.sh"

ensure_dirs
detect_amd_gpu

BIN="$(llama_bin)" || die "llama-server missing. Run: make build-server"
[[ -f "${MODEL_PATH}" ]] || die "Model missing: ${MODEL_PATH}. Run: make model"

export HIP_PATH="$(hipconfig -R 2>/dev/null || true)"
if [[ -n "${HIP_PATH}" ]]; then
  export PATH="${HIP_PATH}/bin:${PATH}"
  export LD_LIBRARY_PATH="${HIP_PATH}/lib:${LD_LIBRARY_PATH:-}"
fi

if server_healthy; then
  log "llama-server already healthy at ${LLAMA_BASE_URL}"
  exit 0
fi

if [[ -f "${LLAMA_PID_FILE}" ]]; then
  OLD_PID="$(cat "${LLAMA_PID_FILE}" || true)"
  if [[ -n "${OLD_PID}" ]] && kill -0 "${OLD_PID}" 2>/dev/null; then
    log "Waiting for existing llama-server pid ${OLD_PID}..."
    wait_for_server
    exit 0
  fi
  rm -f "${LLAMA_PID_FILE}"
fi

log "Starting llama-server on ${LLAMA_HOST}:${LLAMA_PORT}"
log "  GPU: ${GPU_NAME} (${GPU_TARGETS})"
log "  Model: ${MODEL_PATH}"
log "  ngl=${LLAMA_NGL} ctx=${LLAMA_CTX}"

# Single-model mode: load the requested GGUF with full GPU offload via ROCm/HIP.
nohup "${BIN}" \
  --host "${LLAMA_HOST}" \
  --port "${LLAMA_PORT}" \
  -m "${MODEL_PATH}" \
  -a "Qwen3.5-9B-Q4_K_M" \
  -ngl "${LLAMA_NGL}" \
  -c "${LLAMA_CTX}" \
  --jinja \
  >"${LLAMA_LOG_FILE}" 2>&1 &

echo $! > "${LLAMA_PID_FILE}"
log "PID $(cat "${LLAMA_PID_FILE}") (log: ${LLAMA_LOG_FILE})"
wait_for_server
