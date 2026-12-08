#!/usr/bin/env bash
# Detect AMD GPU via amd-smi and emit shell-friendly KEY=VALUE lines.
set -euo pipefail

if ! command -v amd-smi >/dev/null 2>&1; then
  echo "error: amd-smi not found (ROCm / AMD SMI required)" >&2
  exit 1
fi

ASIC_OUT="$(amd-smi static --asic 2>/dev/null || true)"
VRAM_OUT="$(amd-smi static --vram 2>/dev/null || true)"

MARKET_NAME="$(printf '%s\n' "$ASIC_OUT" | sed -n 's/.*MARKET_NAME:[[:space:]]*//p' | head -1 | sed 's/[[:space:]]*$//')"
DEVICE_ID="$(printf '%s\n' "$ASIC_OUT" | sed -n 's/.*DEVICE_ID:[[:space:]]*//p' | head -1 | tr -d '[:space:]')"
GFX_TARGET="$(printf '%s\n' "$ASIC_OUT" | sed -n 's/.*TARGET_GRAPHICS_VERSION:[[:space:]]*//p' | head -1 | tr -d '[:space:]')"
VRAM_MB="$(printf '%s\n' "$VRAM_OUT" | sed -n 's/.*SIZE:[[:space:]]*\([0-9][0-9]*\)[[:space:]]*MB.*/\1/p' | head -1)"

# Fallback: rocminfo for gfx id when amd-smi omits it
if [[ -z "${GFX_TARGET}" ]] && command -v rocminfo >/dev/null 2>&1; then
  GFX_TARGET="$(rocminfo 2>/dev/null | awk '/Name:[[:space:]]+gfx/{print $2; exit}')"
fi

if [[ -z "${GFX_TARGET}" ]]; then
  echo "error: could not determine GPU gfx target via amd-smi/rocminfo" >&2
  exit 1
fi

if [[ -z "${MARKET_NAME}" ]]; then
  MARKET_NAME="AMD GPU"
fi

if [[ -z "${VRAM_MB}" ]]; then
  VRAM_MB=0
fi

# Quote values so eval/source is safe when names contain spaces.
python3 - "$MARKET_NAME" "$DEVICE_ID" "$GFX_TARGET" "$VRAM_MB" <<'PY'
import shlex, sys
name, device_id, gfx, vram = sys.argv[1:5]
print(f"GPU_VENDOR=AMD")
print(f"GPU_NAME={shlex.quote(name)}")
print(f"GPU_DEVICE_ID={shlex.quote(device_id)}")
print(f"GPU_TARGETS={shlex.quote(gfx)}")
print(f"GPU_VRAM_MB={shlex.quote(vram)}")
print("GGML_BACKEND=HIP")
PY
