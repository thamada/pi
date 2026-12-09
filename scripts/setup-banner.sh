#!/usr/bin/env bash
# Backward-compatible wrapper for make setup completion.
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec "${ROOT_DIR}/next-step-banner.sh" "SETUP COMPLETE" "All systems online." "make run"
