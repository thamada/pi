#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "${ROOT_DIR}/scripts/lib.sh"

ensure_dirs

if ! command -v npm >/dev/null 2>&1; then
  die "npm is required. Run: make deps"
fi

log "Installing @earendil-works/pi-coding-agent globally..."
npm install -g --ignore-scripts @earendil-works/pi-coding-agent

if ! command -v pi >/dev/null 2>&1; then
  # npm global bin may not be on PATH in some environments
  NPM_PREFIX="$(npm prefix -g)"
  export PATH="${NPM_PREFIX}/bin:${PATH}"
fi

command -v pi >/dev/null 2>&1 || die "pi binary not found after install"
log "pi installed: $(command -v pi)"
pi --version || true

# Project-local Pi settings for local llama-server (OpenAI-compatible)
MODELS_JSON="${ROOT_DIR}/.pi/agent/models.json"
SETTINGS_JSON="${ROOT_DIR}/.pi/agent/settings.json"

cat > "${MODELS_JSON}" <<EOF
{
  "providers": {
    "local-llama": {
      "baseUrl": "${LLAMA_BASE_URL}/v1",
      "api": "openai-completions",
      "apiKey": "local",
      "models": [
        {
          "id": "Qwen3.5-9B-Q4_K_M",
          "name": "Qwen3.5-9B-Q4_K_M (local ROCm)",
          "input": ["text"],
          "contextWindow": ${LLAMA_CTX},
          "maxTokens": 4096
        }
      ]
    }
  }
}
EOF

if [[ -f "${SETTINGS_JSON}" ]]; then
  # Keep existing settings but ensure defaults point at local model when missing keys.
  python3 - <<'PY' "${SETTINGS_JSON}"
import json, sys
path = sys.argv[1]
with open(path) as f:
    data = json.load(f)
data.setdefault("defaultProvider", "local-llama")
data.setdefault("defaultModel", "Qwen3.5-9B-Q4_K_M")
with open(path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PY
else
  cat > "${SETTINGS_JSON}" <<EOF
{
  "theme": "dark",
  "defaultProvider": "local-llama",
  "defaultModel": "Qwen3.5-9B-Q4_K_M"
}
EOF
fi

# Also write home config so `pi` finds provider without depending solely on cwd discovery.
mkdir -p "${HOME}/.pi/agent"
cp -f "${MODELS_JSON}" "${HOME}/.pi/agent/models.json"
if [[ ! -f "${HOME}/.pi/agent/settings.json" ]]; then
  cp -f "${SETTINGS_JSON}" "${HOME}/.pi/agent/settings.json"
else
  python3 - <<'PY' "${HOME}/.pi/agent/settings.json"
import json, sys
path = sys.argv[1]
with open(path) as f:
    data = json.load(f)
data["defaultProvider"] = "local-llama"
data["defaultModel"] = "Qwen3.5-9B-Q4_K_M"
with open(path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PY
fi

log "Pi provider configured -> ${LLAMA_BASE_URL}/v1 (model Qwen3.5-9B-Q4_K_M)"
