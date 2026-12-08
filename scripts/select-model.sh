#!/usr/bin/env bash
# Compatibility wrapper around the Python model TUI (scripts/pi_models.py).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PY="${ROOT_DIR}/scripts/pi_models.py"

cmd="${1:-${MODEL:-}}"
case "${cmd}" in
  "" )
    exec python3 "${PY}"
    ;;
  list|--list)
    exec python3 "${PY}" --list
    ;;
  -h|--help|help)
    exec python3 "${PY}" --help
    ;;
  *)
    # Non-interactive: select + download missing weights.
    exec python3 "${PY}" --select "${cmd}" --download
    ;;
esac
