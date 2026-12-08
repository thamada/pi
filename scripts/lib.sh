#!/usr/bin/env bash
# Shared helpers for Pi + llama-server local stack.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export ROOT_DIR

MODEL_REPO="${MODEL_REPO:-unsloth/Qwen3.5-9B-GGUF}"
MODEL_FILE="${MODEL_FILE:-Qwen3.5-9B-Q4_K_M.gguf}"
MODEL_DIR="${MODEL_DIR:-${ROOT_DIR}/models}"
MODEL_PATH="${MODEL_PATH:-${MODEL_DIR}/${MODEL_FILE}}"

LLAMA_HOST="${LLAMA_HOST:-127.0.0.1}"
LLAMA_PORT="${LLAMA_PORT:-9931}"
LLAMA_CTX="${LLAMA_CTX:-16384}"
LLAMA_NGL="${LLAMA_NGL:-99}"
LLAMA_PID_FILE="${LLAMA_PID_FILE:-${ROOT_DIR}/.run/llama-server.pid}"
LLAMA_LOG_FILE="${LLAMA_LOG_FILE:-${ROOT_DIR}/.run/llama-server.log}"

export LLAMA_BASE_URL="${LLAMA_BASE_URL:-http://${LLAMA_HOST}:${LLAMA_PORT}}"

log() { printf '[pi-setup] %s\n' "$*"; }
die() { printf '[pi-setup] ERROR: %s\n' "$*" >&2; exit 1; }

ensure_dirs() {
  mkdir -p "${ROOT_DIR}/bin" "${ROOT_DIR}/models" "${ROOT_DIR}/.run" "${ROOT_DIR}/.pi/agent" "${ROOT_DIR}/vendor"
}

detect_amd_gpu() {
  # shellcheck disable=SC1090
  eval "$("${ROOT_DIR}/scripts/detect-gpu.sh")"
  export GPU_VENDOR GPU_NAME GPU_DEVICE_ID GPU_TARGETS GPU_VRAM_MB GGML_BACKEND
  log "Detected ${GPU_NAME} (${GPU_TARGETS}, ${GPU_VRAM_MB} MB VRAM)"
}

llama_bin() {
  if [[ -x "${ROOT_DIR}/bin/llama-server" ]]; then
    printf '%s\n' "${ROOT_DIR}/bin/llama-server"
    return 0
  fi
  if command -v llama-server >/dev/null 2>&1; then
    command -v llama-server
    return 0
  fi
  return 1
}

server_healthy() {
  curl -fsS "${LLAMA_BASE_URL}/health" >/dev/null 2>&1
}

wait_for_server() {
  local i
  for i in $(seq 1 90); do
    if server_healthy; then
      log "llama-server is healthy at ${LLAMA_BASE_URL}"
      return 0
    fi
    sleep 1
  done
  die "llama-server did not become healthy (see ${LLAMA_LOG_FILE})"
}
