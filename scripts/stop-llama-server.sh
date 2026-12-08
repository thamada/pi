#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "${ROOT_DIR}/scripts/lib.sh"

ensure_dirs

stopped=0
if [[ -f "${LLAMA_PID_FILE}" ]]; then
  PID="$(cat "${LLAMA_PID_FILE}" || true)"
  if [[ -n "${PID}" ]] && kill -0 "${PID}" 2>/dev/null; then
    log "Stopping llama-server pid ${PID}"
    kill "${PID}" 2>/dev/null || true
    for _ in $(seq 1 20); do
      if ! kill -0 "${PID}" 2>/dev/null; then
        break
      fi
      sleep 0.5
    done
    if kill -0 "${PID}" 2>/dev/null; then
      kill -9 "${PID}" 2>/dev/null || true
    fi
    stopped=1
  fi
  rm -f "${LLAMA_PID_FILE}"
fi

# Fallback: kill listener on our port if orphaned
if command -v fuser >/dev/null 2>&1; then
  if fuser "${LLAMA_PORT}/tcp" >/dev/null 2>&1; then
    log "Stopping process listening on port ${LLAMA_PORT}"
    fuser -k "${LLAMA_PORT}/tcp" >/dev/null 2>&1 || true
    stopped=1
  fi
fi

if [[ "${stopped}" -eq 1 ]]; then
  log "llama-server stopped"
else
  log "llama-server was not running"
fi
