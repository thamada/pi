#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "${ROOT_DIR}/scripts/lib.sh"

ensure_dirs

# Ensure npm global bin is on PATH
if command -v npm >/dev/null 2>&1; then
  export PATH="$(npm prefix -g)/bin:${PATH}"
fi

export HIP_PATH="$(hipconfig -R 2>/dev/null || true)"
if [[ -n "${HIP_PATH}" ]]; then
  export PATH="${HIP_PATH}/bin:${PATH}"
  export LD_LIBRARY_PATH="${HIP_PATH}/lib:${LD_LIBRARY_PATH:-}"
fi

export LLAMA_BASE_URL
export PI_CODING_AGENT_DIR="${ROOT_DIR}/.pi/agent"

command -v pi >/dev/null 2>&1 || die "pi not found. Run: make install-pi"
server_healthy || die "llama-server is not healthy at ${LLAMA_BASE_URL}. Run: make start-server"

log "Launching Pi (provider=local-llama, model=Qwen3.5-9B-Q4_K_M)"
log "Server: ${LLAMA_BASE_URL}"
cd "${ROOT_DIR}"
exec pi --agent-dir "${ROOT_DIR}/.pi/agent" --provider local-llama --model Qwen3.5-9B-Q4_K_M "$@"
