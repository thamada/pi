#!/usr/bin/env bash
# Minimal HIP/ROCm build of llama-server only (no tests/examples/tools/app).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "${ROOT_DIR}/scripts/lib.sh"

ensure_dirs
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
LLAMA_TAG="${LLAMA_CPP_TAG:-master}"

if [[ ! -d "${LLAMA_SRC}/.git" ]]; then
  log "Cloning llama.cpp (${LLAMA_TAG})..."
  git clone --depth 1 --branch "${LLAMA_TAG}" https://github.com/ggml-org/llama.cpp.git "${LLAMA_SRC}" \
    || git clone --depth 1 https://github.com/ggml-org/llama.cpp.git "${LLAMA_SRC}"
else
  log "Using existing llama.cpp at ${LLAMA_SRC}"
fi

BUILD_DIR="${LLAMA_SRC}/build-rocm"
log "Configuring HIP build for ${GPU_NAME} (${GPU_TARGETS})..."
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
