#!/usr/bin/env python3
"""Resolve a model's native context length and clamp requested -c values.

Native length comes from GGUF metadata (`<arch>.context_length`) when the
weights are present. Otherwise the catalog field `max_context` is used.
The catalog `context` field is the runtime default, not the native maximum.

If the native length cannot be determined, values above the factory default
(16384) are not raised past that default.
"""

from __future__ import annotations

import argparse
import json
import os
import struct
import sys
from pathlib import Path
from typing import Any, BinaryIO


ROOT = Path(__file__).resolve().parent.parent
CATALOG_PATH = Path(os.environ.get("MODELS_CATALOG", ROOT / "config" / "models.json"))
MODEL_DIR = Path(os.environ.get("MODEL_DIR", ROOT / "models"))

FACTORY_CTX = 16384
SETTINGS_CTX_MAX = 262144  # 256K, the largest value make settings exposes

# GGUF metadata value types
_GGUF_UINT8 = 0
_GGUF_INT8 = 1
_GGUF_UINT16 = 2
_GGUF_INT16 = 3
_GGUF_UINT32 = 4
_GGUF_INT32 = 5
_GGUF_FLOAT32 = 6
_GGUF_BOOL = 7
_GGUF_STRING = 8
_GGUF_ARRAY = 9
_GGUF_UINT64 = 10
_GGUF_INT64 = 11
_GGUF_FLOAT64 = 12

_SCALAR_FORMATS = {
    _GGUF_UINT8: "<B",
    _GGUF_INT8: "<b",
    _GGUF_UINT16: "<H",
    _GGUF_INT16: "<h",
    _GGUF_UINT32: "<I",
    _GGUF_INT32: "<i",
    _GGUF_FLOAT32: "<f",
    _GGUF_BOOL: "<?",
    _GGUF_UINT64: "<Q",
    _GGUF_INT64: "<q",
    _GGUF_FLOAT64: "<d",
}


def _read_exact(fh: BinaryIO, n: int) -> bytes:
    data = fh.read(n)
    if len(data) != n:
        raise ValueError("truncated GGUF metadata")
    return data


def _read_u32(fh: BinaryIO) -> int:
    return struct.unpack("<I", _read_exact(fh, 4))[0]


def _read_u64(fh: BinaryIO) -> int:
    return struct.unpack("<Q", _read_exact(fh, 8))[0]


def _read_string(fh: BinaryIO) -> str:
    length = _read_u64(fh)
    if length > 16 * 1024 * 1024:
        raise ValueError("GGUF string too long")
    return _read_exact(fh, length).decode("utf-8", errors="replace")


def _skip_value(fh: BinaryIO, value_type: int) -> Any:
    if value_type in _SCALAR_FORMATS:
        fmt = _SCALAR_FORMATS[value_type]
        size = struct.calcsize(fmt)
        return struct.unpack(fmt, _read_exact(fh, size))[0]
    if value_type == _GGUF_STRING:
        return _read_string(fh)
    if value_type == _GGUF_ARRAY:
        elem_type = _read_u32(fh)
        count = _read_u64(fh)
        if count > 50_000_000:
            raise ValueError("GGUF array too large")
        last: Any = None
        for _ in range(count):
            last = _skip_value(fh, elem_type)
        return last
    raise ValueError(f"unsupported GGUF value type {value_type}")


def read_gguf_context_length(path: Path) -> int | None:
    """Return `<arch>.context_length` from a GGUF file, or None."""
    try:
        with path.open("rb") as fh:
            magic = _read_exact(fh, 4)
            if magic != b"GGUF":
                return None
            version = _read_u32(fh)
            if version not in {2, 3}:
                return None
            _read_u64(fh)  # tensor count
            kv_count = _read_u64(fh)
            if kv_count > 1_000_000:
                return None
            found: int | None = None
            for _ in range(kv_count):
                key = _read_string(fh)
                value_type = _read_u32(fh)
                value = _skip_value(fh, value_type)
                if key.endswith(".context_length") and isinstance(value, (int, bool)):
                    number = int(value)
                    if number > 0:
                        found = number
                        # Prefer the architecture key, but any positive match works.
                        if key != "general.context_length":
                            return found
            return found
    except (OSError, ValueError, struct.error, UnicodeError):
        return None


def load_catalog() -> dict[str, Any]:
    if not CATALOG_PATH.is_file():
        return {}
    try:
        data = json.loads(CATALOG_PATH.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}
    return data if isinstance(data, dict) else {}


def catalog_entry(model_id: str | None) -> dict[str, Any] | None:
    if not model_id:
        return None
    models = load_catalog().get("models") or {}
    entry = models.get(model_id)
    return entry if isinstance(entry, dict) else None


def model_weight_path(model_id: str | None, model_path: str | Path | None = None) -> Path | None:
    if model_path:
        path = Path(model_path)
        if path.is_file():
            return path
    entry = catalog_entry(model_id)
    if not entry:
        return None
    rel = entry.get("file")
    if not rel:
        files = entry.get("files") or []
        rel = files[0] if files else None
    if not rel:
        return None
    path = MODEL_DIR / str(rel)
    return path if path.is_file() else None


def catalog_max_context(model_id: str | None) -> int | None:
    entry = catalog_entry(model_id)
    if not entry:
        return None
    value = entry.get("max_context")
    try:
        number = int(value)
    except (TypeError, ValueError):
        return None
    return number if number > 0 else None


def native_max_context(
    model_id: str | None = None,
    model_path: str | Path | None = None,
) -> int | None:
    """Native trained context length, or None when it cannot be determined."""
    path = model_weight_path(model_id, model_path)
    if path is not None:
        from_file = read_gguf_context_length(path)
        if from_file:
            return from_file
    return catalog_max_context(model_id)


def clamp_ctx(
    requested: int,
    model_id: str | None = None,
    model_path: str | Path | None = None,
) -> int:
    """Clamp a requested context length to the model's native maximum."""
    try:
        value = int(requested)
    except (TypeError, ValueError):
        value = FACTORY_CTX
    if value < 1:
        value = FACTORY_CTX

    native = native_max_context(model_id, model_path)
    if native is None:
        return min(value, FACTORY_CTX)
    return min(value, native)


def allowed_ctx_choices(
    choices: list[int],
    model_id: str | None = None,
    model_path: str | Path | None = None,
) -> list[int]:
    """Choices at or below the native maximum (and the settings ceiling)."""
    native = native_max_context(model_id, model_path)
    cap = FACTORY_CTX if native is None else min(native, SETTINGS_CTX_MAX)
    allowed = [int(c) for c in choices if int(c) <= cap]
    if not allowed and cap > 0:
        allowed = [cap]
    return allowed


def clamp_to_choices(requested: int, choices: list[int]) -> int:
    """Snap a value down to the largest allowed choice that does not exceed it.

    If the value is below every choice, use the smallest choice.
    """
    if not choices:
        return int(requested)
    ordered = sorted(int(c) for c in choices)
    value = int(requested)
    if value in ordered:
        return value
    below = [c for c in ordered if c <= value]
    if below:
        return below[-1]
    return ordered[0]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Clamp llama context to the model native maximum")
    parser.add_argument("command", choices=["clamp", "native", "choices"])
    parser.add_argument("--ctx", type=int, default=FACTORY_CTX)
    parser.add_argument("--model-id", default="")
    parser.add_argument("--model-path", default="")
    parser.add_argument(
        "--choices",
        default="",
        help="comma-separated choices for the choices command",
    )
    args = parser.parse_args(argv)
    model_id = args.model_id or None
    model_path = args.model_path or None

    if args.command == "native":
        native = native_max_context(model_id, model_path)
        print("" if native is None else native)
        return 0
    if args.command == "choices":
        raw = [int(part) for part in args.choices.split(",") if part.strip()]
        print(",".join(str(v) for v in allowed_ctx_choices(raw, model_id, model_path)))
        return 0

    print(clamp_ctx(args.ctx, model_id, model_path))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
