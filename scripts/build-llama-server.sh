#!/usr/bin/env bash
# Minimal HIP/ROCm build of llama-server only (no tests/examples/tools/app).
# Uses the pinned llama.cpp tag from config/versions.env (Qwen3.5 + Qwen4 capable).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "${ROOT_DIR}/scripts/lib.sh"

ensure_dirs
load_versions
detect_amd_gpu

if ! command -v cmake >/dev/null 2>&1; then
  die "cmake is required. Run: make deps"
fi
if ! command -v hipconfig >/dev/null 2>&1; then
  die "hipconfig not found. Install ROCm/HIP first."
fi

HIP_PATH="$(hipconfig -R)"
HIPCXX="$(hipconfig -l)/clang"
if [[ ! -x "${HIPCXX}" ]]; then
  die "HIP clang not found at ${HIPCXX}"
fi

LLAMA_SRC="${ROOT_DIR}/vendor/llama.cpp"
log "Using pinned llama.cpp tag: ${LLAMA_CPP_TAG}"

if [[ ! -d "${LLAMA_SRC}/.git" ]]; then
  log "Cloning llama.cpp (${LLAMA_CPP_TAG})..."
  git clone --depth 1 --branch "${LLAMA_CPP_TAG}" "${LLAMA_CPP_REPO}" "${LLAMA_SRC}"
else
  current="$(git -C "${LLAMA_SRC}" describe --tags --exact-match 2>/dev/null || git -C "${LLAMA_SRC}" rev-parse --short HEAD)"
  if [[ "${current}" != "${LLAMA_CPP_TAG}" ]]; then
    log "Existing checkout is ${current}; switching to ${LLAMA_CPP_TAG}..."
    git -C "${LLAMA_SRC}" fetch --depth 1 origin "refs/tags/${LLAMA_CPP_TAG}:refs/tags/${LLAMA_CPP_TAG}" \
      || git -C "${LLAMA_SRC}" fetch --depth 1 origin "${LLAMA_CPP_TAG}"
    git -C "${LLAMA_SRC}" checkout -f "${LLAMA_CPP_TAG}"
    rm -rf "${LLAMA_SRC}/build-rocm"
  else
    log "Already on ${LLAMA_CPP_TAG}"
  fi
fi

BUILD_DIR="${LLAMA_SRC}/build-rocm"
log "Configuring HIP build for ${GPU_NAME} (${GPU_TARGETS}) @ ${LLAMA_CPP_TAG}..."
export HIPCXX HIP_PATH
export PATH="${HIP_PATH}/bin:${PATH}"
export LD_LIBRARY_PATH="${HIP_PATH}/lib:${LD_LIBRARY_PATH:-}"

# NOTE: llama-server lives under tools/, so LLAMA_BUILD_TOOLS must be ON for
# the target to exist. We still build ONLY --target llama-server to avoid
# compiling bench/quantize/cli/etc.
cmake -S "${LLAMA_SRC}" -B "${BUILD_DIR}" \
  -DCMAKE_BUILD_TYPE=Release \
  -DGGML_HIP=ON \
  -DGPU_TARGETS="${GPU_TARGETS}" \
  -DGGML_CCACHE=OFF \
  -DLLAMA_BUILD_TESTS=OFF \
  -DLLAMA_BUILD_EXAMPLES=OFF \
  -DLLAMA_BUILD_TOOLS=ON \
  -DLLAMA_BUILD_APP=OFF \
  -DLLAMA_BUILD_SERVER=ON

log "Building target llama-server only..."
cmake --build "${BUILD_DIR}" --config Release --target llama-server -j"$(nproc)"

BIN_SRC="${BUILD_DIR}/bin/llama-server"
[[ -x "${BIN_SRC}" ]] || die "Build finished but ${BIN_SRC} missing"

mkdir -p "${ROOT_DIR}/bin"
ln -sfn "${BIN_SRC}" "${ROOT_DIR}/bin/llama-server"
log "Installed symlink: ${ROOT_DIR}/bin/llama-server -> ${BIN_SRC}"
"${ROOT_DIR}/bin/llama-server" --version || true
