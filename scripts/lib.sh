#!/usr/bin/env bash
# Shared helpers for Pi + llama-server local stack.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export ROOT_DIR

MODELS_CATALOG="${MODELS_CATALOG:-${ROOT_DIR}/config/models.json}"
VERSIONS_ENV="${VERSIONS_ENV:-${ROOT_DIR}/config/versions.env}"
SETTINGS_JSON="${SETTINGS_JSON:-${ROOT_DIR}/config/settings.json}"
SETTINGS_LOCAL_JSON="${SETTINGS_LOCAL_JSON:-${ROOT_DIR}/config/settings.local.json}"
SETTINGS_ENV_FILE="${SETTINGS_ENV_FILE:-${ROOT_DIR}/.run/settings.env}"
MODEL_STATE_FILE="${MODEL_STATE_FILE:-${ROOT_DIR}/.run/model.env}"

MODEL_DIR="${MODEL_DIR:-${ROOT_DIR}/models}"

# Optional overrides from make settings (runtime env file).
if [[ -f "${SETTINGS_ENV_FILE}" ]]; then
  # shellcheck disable=SC1090
  source "${SETTINGS_ENV_FILE}"
fi

LLAMA_HOST="${LLAMA_HOST:-127.0.0.1}"
LLAMA_PORT="${LLAMA_PORT:-9931}"
LLAMA_PID_FILE="${LLAMA_PID_FILE:-${ROOT_DIR}/.run/llama-server.pid}"
LLAMA_LOG_FILE="${LLAMA_LOG_FILE:-${ROOT_DIR}/.run/llama-server.log}"
LLAMA_BASE_URL="http://${LLAMA_HOST}:${LLAMA_PORT}"
export LLAMA_HOST LLAMA_PORT LLAMA_BASE_URL

log() { printf '[pi-setup] %s\n' "$*"; }
die() { printf '[pi-setup] ERROR: %s\n' "$*" >&2; exit 1; }

ensure_dirs() {
  mkdir -p "${ROOT_DIR}/bin" "${ROOT_DIR}/models" "${ROOT_DIR}/.run" "${ROOT_DIR}/.pi/agent" "${ROOT_DIR}/vendor"
}

load_versions() {
  if [[ -f "${VERSIONS_ENV}" ]]; then
    # shellcheck disable=SC1090
    source "${VERSIONS_ENV}"
  fi
  LLAMA_CPP_TAG="${LLAMA_CPP_TAG:-b12977}"
  LLAMA_CPP_REPO="${LLAMA_CPP_REPO:-https://github.com/ggml-org/llama.cpp.git}"
  export LLAMA_CPP_TAG LLAMA_CPP_REPO
}

# Resolve selected model into exported MODEL_* variables.
# Selection order: MODEL=<catalog-id> env → .run/model.env → settings.local →
# settings.json → catalog default.
# One-off override: MODEL_REPO + MODEL_FILE (+ optional MODEL_ALIAS) without MODEL=.
load_model_selection() {
  ensure_dirs
  local selected="${MODEL:-}"
  local override_repo="${MODEL_REPO:-}"
  local override_file="${MODEL_FILE:-}"
  local override_alias="${MODEL_ALIAS:-}"

  if [[ -z "${selected}" && -z "${override_repo}" && -f "${MODEL_STATE_FILE}" ]]; then
    selected="$(awk -F= '/^MODEL_ID=/{print $2; exit}' "${MODEL_STATE_FILE}")"
  fi
  if [[ -z "${selected}" && -z "${override_repo}" && -f "${SETTINGS_LOCAL_JSON}" ]]; then
    selected="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("default_model",""))' "${SETTINGS_LOCAL_JSON}" || true)"
  fi
  if [[ -z "${selected}" && -z "${override_repo}" && -f "${SETTINGS_JSON}" ]]; then
    selected="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("default_model",""))' "${SETTINGS_JSON}" || true)"
  fi
  if [[ -z "${selected}" && -z "${override_repo}" ]]; then
    selected="$(python3 - "${MODELS_CATALOG}" <<'PY'
import json, sys
print(json.load(open(sys.argv[1])).get("default", "qwen3.5-9b"))
PY
)"
  fi

  if [[ -n "${override_repo}" && -n "${override_file}" && -z "${MODEL:-}" ]]; then
    MODEL_ID="${MODEL_ID:-custom}"
    MODEL_ALIAS="${override_alias:-${override_file%.gguf}}"
    MODEL_NAME="${MODEL_NAME:-${MODEL_ALIAS}}"
    MODEL_REPO="${override_repo}"
    MODEL_FILE="${override_file}"
    MODEL_CTX="${LLAMA_CTX:-16384}"
    MODEL_NGL="${LLAMA_NGL:-99}"
    MODEL_NOTES="${MODEL_NOTES:-custom MODEL_REPO/MODEL_FILE override}"
  else
    [[ -n "${selected}" ]] || die "no model selected"
    eval "$(python3 - "${MODELS_CATALOG}" "${selected}" <<'PY'
import json, shlex, sys
catalog = json.load(open(sys.argv[1]))
key = sys.argv[2]
models = catalog.get("models", {})
if key not in models:
    keys = ", ".join(sorted(models))
    raise SystemExit(f"unknown model id {key!r}; choose one of: {keys}")
m = models[key]
files = m.get("files") or [m["file"]]
print(f"MODEL_ID={shlex.quote(m['id'])}")
print(f"MODEL_ALIAS={shlex.quote(m['alias'])}")
print(f"MODEL_NAME={shlex.quote(m['name'])}")
print(f"MODEL_REPO={shlex.quote(m['repo'])}")
print(f"MODEL_FILE={shlex.quote(m['file'])}")
print(f"MODEL_FILES={shlex.quote(' '.join(files))}")
print(f"MODEL_HF_INCLUDE={shlex.quote(m.get('hf_include') or '')}")
print(f"MODEL_CTX={shlex.quote(str(m.get('context', 16384)))}")
print(f"MODEL_NGL={shlex.quote(str(m.get('ngl', 99)))}")
print(f"MODEL_NOTES={shlex.quote(m.get('notes', ''))}")
PY
)"
  fi

  MODEL_PATH="${MODEL_DIR}/${MODEL_FILE}"
  MODEL_FILES="${MODEL_FILES:-${MODEL_FILE}}"
  MODEL_HF_INCLUDE="${MODEL_HF_INCLUDE:-}"
  LLAMA_CTX="${LLAMA_CTX:-${MODEL_CTX}}"
  LLAMA_NGL="${LLAMA_NGL:-${MODEL_NGL}}"
  # Keep -c within the selected model's native context length.
  local requested_ctx="${LLAMA_CTX}"
  LLAMA_CTX="$(python3 "${ROOT_DIR}/scripts/model_context.py" clamp \
    --ctx "${requested_ctx}" \
    --model-id "${MODEL_ID}" \
    --model-path "${MODEL_PATH}")"
  if [[ "${LLAMA_CTX}" != "${requested_ctx}" ]]; then
    log "Clamped context ${requested_ctx} -> ${LLAMA_CTX} (native maximum for ${MODEL_ID})"
  fi
  export MODEL_ID MODEL_ALIAS MODEL_NAME MODEL_REPO MODEL_FILE MODEL_FILES MODEL_HF_INCLUDE
  export MODEL_PATH MODEL_NOTES MODEL_DIR LLAMA_CTX LLAMA_NGL
}

model_files_present() {
  local rel
  for rel in ${MODEL_FILES}; do
    [[ -f "${MODEL_DIR}/${rel}" ]] || return 1
  done
  return 0
}

save_model_selection() {
  local id="$1"
  ensure_dirs
  MODEL="$id" load_model_selection
  cat > "${MODEL_STATE_FILE}" <<EOF
MODEL_ID=${MODEL_ID}
MODEL_ALIAS=${MODEL_ALIAS}
MODEL_REPO=${MODEL_REPO}
MODEL_FILE=${MODEL_FILE}
MODEL_FILES=${MODEL_FILES}
MODEL_HF_INCLUDE=${MODEL_HF_INCLUDE}
MODEL_PATH=${MODEL_PATH}
LLAMA_CTX=${LLAMA_CTX}
LLAMA_NGL=${LLAMA_NGL}
EOF
  log "Default model set to ${MODEL_ID} (${MODEL_ALIAS})"
}

write_pi_model_config() {
  load_model_selection
  local models_json="${ROOT_DIR}/.pi/agent/models.json"
  local settings_json="${ROOT_DIR}/.pi/agent/settings.json"

  python3 - "${models_json}" "${settings_json}" "${LLAMA_BASE_URL}" "${MODEL_ALIAS}" "${MODEL_NAME}" "${LLAMA_CTX}" <<'PY'
import json, sys
models_path, settings_path, base_url, alias, name, ctx = sys.argv[1:7]
ctx = int(ctx)
models = {
  "providers": {
    "local-llama": {
      "baseUrl": f"{base_url}/v1",
      "api": "openai-completions",
      "apiKey": "local",
      "models": [
        {
          "id": alias,
          "name": f"{name} (local ROCm)",
          "input": ["text"],
          "contextWindow": ctx,
          "maxTokens": 4096,
        }
      ],
    }
  }
}
with open(models_path, "w") as f:
    json.dump(models, f, indent=2)
    f.write("\n")

try:
    with open(settings_path) as f:
        settings = json.load(f)
except FileNotFoundError:
    settings = {"theme": "dark"}
settings["defaultProvider"] = "local-llama"
settings["defaultModel"] = alias
with open(settings_path, "w") as f:
    json.dump(settings, f, indent=2)
    f.write("\n")
PY

  mkdir -p "${HOME}/.pi/agent"
  cp -f "${models_json}" "${HOME}/.pi/agent/models.json"
  if [[ -f "${HOME}/.pi/agent/settings.json" ]]; then
    python3 - "${HOME}/.pi/agent/settings.json" "${MODEL_ALIAS}" <<'PY'
import json, sys
path, alias = sys.argv[1:3]
with open(path) as f:
    data = json.load(f)
data["defaultProvider"] = "local-llama"
data["defaultModel"] = alias
with open(path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PY
  else
    cp -f "${settings_json}" "${HOME}/.pi/agent/settings.json"
  fi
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
