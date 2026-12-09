#!/usr/bin/env python3
"""Interactive model picker for the local Pi + llama-server stack.

Selection is local-only by default:
  .run/model.env + config/settings.local.json (+ generated .pi/agent configs)
Factory catalog default in config/models.json is left unchanged unless
--update-catalog is passed.

Usage:
  ./scripts/pi_models.py                  # curses TUI
  ./scripts/pi_models.py --list           # plain list
  ./scripts/pi_models.py --select <id> [--download|--no-download]
  ./scripts/pi_models.py --select <id> --update-catalog  # rare: change factory default
"""

from __future__ import annotations

import argparse
import curses
import json
import os
import subprocess
import sys
from copy import deepcopy
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parent.parent
CATALOG_PATH = Path(os.environ.get("MODELS_CATALOG", ROOT / "config" / "models.json"))
STATE_PATH = Path(os.environ.get("MODEL_STATE_FILE", ROOT / ".run" / "model.env"))
SETTINGS_PATH = Path(os.environ.get("PI_SETTINGS_PATH", ROOT / "config" / "settings.json"))
LOCAL_SETTINGS_PATH = Path(
    os.environ.get("PI_SETTINGS_LOCAL_PATH", ROOT / "config" / "settings.local.json")
)
MODEL_DIR = Path(os.environ.get("MODEL_DIR", ROOT / "models"))
LIB_SH = ROOT / "scripts" / "lib.sh"
DOWNLOAD_SH = ROOT / "scripts" / "download-model.sh"
NEXT_STEP_BANNER = ROOT / "scripts" / "next-step-banner.sh"


def load_catalog() -> dict[str, Any]:
    with CATALOG_PATH.open(encoding="utf-8") as f:
        return json.load(f)


def save_catalog(catalog: dict[str, Any]) -> None:
    CATALOG_PATH.parent.mkdir(parents=True, exist_ok=True)
    with CATALOG_PATH.open("w", encoding="utf-8") as f:
        json.dump(catalog, f, indent=2, ensure_ascii=False)
        f.write("\n")


def _read_json_object(path: Path) -> dict[str, Any]:
    if not path.is_file():
        return {}
    with path.open(encoding="utf-8") as f:
        data = json.load(f)
    return data if isinstance(data, dict) else {}


def local_default_model() -> str | None:
    for path in (LOCAL_SETTINGS_PATH, SETTINGS_PATH):
        value = _read_json_object(path).get("default_model")
        if isinstance(value, str) and value:
            return value
    return None


def persist_local_default_model(model_id: str) -> None:
    """Keep settings.local.json in sync without touching factory settings.json.

    Writes only keys that differ from factory defaults.
    """
    factory = _read_json_object(SETTINGS_PATH)
    local = _read_json_object(LOCAL_SETTINGS_PATH)
    effective = deepcopy(factory)
    effective.update(local)
    effective["default_model"] = model_id

    overrides = {
        key: value
        for key, value in effective.items()
        if factory.get(key) != value
    }
    if not overrides:
        if LOCAL_SETTINGS_PATH.is_file():
            LOCAL_SETTINGS_PATH.unlink()
        return

    LOCAL_SETTINGS_PATH.parent.mkdir(parents=True, exist_ok=True)
    with LOCAL_SETTINGS_PATH.open("w", encoding="utf-8") as f:
        json.dump(overrides, f, indent=2, ensure_ascii=False)
        f.write("\n")


def active_selection(catalog: dict[str, Any]) -> str:
    if STATE_PATH.is_file():
        for line in STATE_PATH.read_text(encoding="utf-8").splitlines():
            if line.startswith("MODEL_ID="):
                mid = line.split("=", 1)[1].strip()
                if mid:
                    return mid
    local = local_default_model()
    if local and local in (catalog.get("models") or {}):
        return local
    return str(catalog.get("default") or next(iter(catalog.get("models", {})), ""))


def model_entries(catalog: dict[str, Any]) -> list[dict[str, Any]]:
    models = catalog.get("models") or {}
    entries: list[dict[str, Any]] = []
    for key, meta in models.items():
        item = dict(meta)
        item["id"] = item.get("id") or key
        item["_key"] = key
        entries.append(item)
    return entries


def model_path_for(entry: dict[str, Any]) -> Path:
    return MODEL_DIR / entry["file"]


def model_paths_for(entry: dict[str, Any]) -> list[Path]:
    files = entry.get("files") or [entry["file"]]
    return [MODEL_DIR / rel for rel in files]


def model_present(entry: dict[str, Any]) -> bool:
    paths = model_paths_for(entry)
    return bool(paths) and all(p.is_file() for p in paths)


def format_bytes(num: int | float | None) -> str:
    if num is None:
        return "?"
    n = float(num)
    units = ["B", "KiB", "MiB", "GiB", "TiB"]
    for unit in units:
        if abs(n) < 1024.0 or unit == units[-1]:
            if unit == "B":
                return f"{int(n)} {unit}"
            return f"{n:.2f} {unit}"
        n /= 1024.0
    return f"{n:.2f} TiB"


def entry_size_bytes(entry: dict[str, Any]) -> tuple[int | None, str]:
    """Return (bytes, source) where source is 'disk' or 'catalog'."""
    paths = model_paths_for(entry)
    if paths and all(p.is_file() for p in paths):
        return sum(p.stat().st_size for p in paths), "disk"
    catalog_size = entry.get("size_bytes")
    if isinstance(catalog_size, (int, float)) and catalog_size > 0:
        return int(catalog_size), "catalog"
    return None, "unknown"


def entry_size_label(entry: dict[str, Any]) -> str:
    size, source = entry_size_bytes(entry)
    text = format_bytes(size)
    if source == "disk":
        return f"{text} on disk"
    if source == "catalog":
        return f"{text} download"
    return "size unknown"


def set_catalog_default(catalog: dict[str, Any], model_id: str) -> None:
    if model_id not in (catalog.get("models") or {}):
        raise SystemExit(f"unknown model id: {model_id}")
    catalog["default"] = model_id
    save_catalog(catalog)


def bash_apply_selection(model_id: str) -> None:
    """Persist .run/model.env and rewrite Pi provider/settings via lib.sh helpers."""
    env = os.environ.copy()
    env["MODEL"] = model_id
    script = f"""
set -euo pipefail
source "{LIB_SH}"
save_model_selection "{model_id}"
write_pi_model_config
"""
    subprocess.run(["bash", "-c", script], check=True, env=env, cwd=str(ROOT))


def download_model(model_id: str) -> None:
    env = os.environ.copy()
    env["MODEL"] = model_id
    env["PI_SKIP_NEXT_STEP"] = "1"
    subprocess.run(["bash", str(DOWNLOAD_SH)], check=True, env=env, cwd=str(ROOT))


def server_is_healthy() -> bool:
    try:
        import urllib.request

        base = os.environ.get("LLAMA_BASE_URL", "http://127.0.0.1:9931")
        urllib.request.urlopen(base + "/health", timeout=1)
        return True
    except Exception:
        return False


def show_next_step(title: str, status: str, next_cmd: str) -> None:
    if os.environ.get("PI_SKIP_NEXT_STEP"):
        return
    subprocess.run(
        [str(NEXT_STEP_BANNER), title, status, next_cmd],
        check=False,
        cwd=str(ROOT),
    )


def print_list(catalog: dict[str, Any]) -> None:
    selected = active_selection(catalog)
    print(f"catalog file:     {CATALOG_PATH}")
    print(f"factory catalog:  {catalog.get('default')}")
    print(f"local settings:   {local_default_model() or '(absent)'}")
    print(f"active selection: {selected or '(none)'}")
    print()
    print(f"{'ID':<16} {'ALIAS':<28} {'SIZE':<22} FILE")
    print("-" * 90)
    for entry in model_entries(catalog):
        key = entry["_key"]
        mark = "*" if key == selected else " "
        print(
            f"{mark}{key:<15} {entry.get('alias', ''):<28} "
            f"{entry_size_label(entry):<22} {entry.get('file', '')}"
        )
        notes = entry.get("notes") or ""
        if notes:
            print(f"  {notes}")


def ask_yes_no(prompt: str, default_yes: bool = True) -> bool:
    suffix = " [Y/n] " if default_yes else " [y/N] "
    while True:
        try:
            raw = input(prompt + suffix).strip().lower()
        except EOFError:
            return default_yes
        if not raw:
            return default_yes
        if raw in {"y", "yes"}:
            return True
        if raw in {"n", "no"}:
            return False
        print("Please answer y or n.")


def curses_select(entries: list[dict[str, Any]], current_id: str) -> str | None:
    if not entries:
        raise SystemExit("model catalog is empty")

    idx = 0
    for i, entry in enumerate(entries):
        if entry["_key"] == current_id:
            idx = i
            break

    def _draw(stdscr: Any) -> str | None:
        nonlocal idx
        curses.curs_set(0)
        if curses.has_colors():
            curses.start_color()
            curses.use_default_colors()
            curses.init_pair(1, curses.COLOR_BLACK, curses.COLOR_CYAN)
            curses.init_pair(2, curses.COLOR_GREEN, -1)
            curses.init_pair(3, curses.COLOR_YELLOW, -1)

        while True:
            stdscr.erase()
            height, width = stdscr.getmaxyx()
            title = "Select default model  (↑/↓/←/→ move, Enter select, q quit)"
            stdscr.addnstr(0, 0, title, max(0, width - 1), curses.A_BOLD)

            for i, entry in enumerate(entries):
                row = i + 2
                if row >= height - 3:
                    break
                key = entry["_key"]
                present = model_present(entry)
                size_label = entry_size_label(entry)
                name = entry.get("name") or entry.get("alias")
                label = f"{key}  —  {name}  ({size_label})"
                attr = curses.A_NORMAL
                if i == idx:
                    attr = curses.color_pair(1) | curses.A_BOLD if curses.has_colors() else curses.A_REVERSE
                elif key == current_id:
                    attr = curses.color_pair(2) if curses.has_colors() else curses.A_BOLD
                elif not present:
                    attr = curses.color_pair(3) if curses.has_colors() else curses.A_DIM
                stdscr.addnstr(row, 2, label, max(0, width - 3), attr)

            selected_entry = entries[idx]
            size_info = entry_size_label(selected_entry)
            notes = selected_entry.get("notes") or ""
            info_row = min(height - 3, len(entries) + 3)
            stdscr.addnstr(info_row, 0, f"Size: {size_info}", max(0, width - 1))
            if notes and info_row + 1 < height - 1:
                stdscr.addnstr(info_row + 1, 0, f"Note: {notes}", max(0, width - 1))
            stdscr.addnstr(
                height - 1,
                0,
                "Selection is local (.run/model.env + settings.local.json); catalog unchanged",
                max(0, width - 1),
            )
            stdscr.refresh()

            key = stdscr.getch()
            if key in (curses.KEY_UP, curses.KEY_LEFT, ord("k"), ord("h")):
                idx = (idx - 1) % len(entries)
            elif key in (curses.KEY_DOWN, curses.KEY_RIGHT, ord("j"), ord("l")):
                idx = (idx + 1) % len(entries)
            elif key in (curses.KEY_ENTER, 10, 13):
                return entries[idx]["_key"]
            elif key in (27, ord("q")):
                return None

    return curses.wrapper(_draw)


def apply_model(model_id: str, download_mode: str, *, update_catalog: bool = False) -> int:
    """download_mode: ask | yes | no

    By default keeps config/models.json unchanged; persists local selection only.
    """
    catalog = load_catalog()
    models = catalog.get("models") or {}
    if model_id not in models:
        ids = ", ".join(sorted(models))
        print(f"unknown model id {model_id!r}; choose one of: {ids}", file=sys.stderr)
        return 2

    entry = dict(models[model_id])
    entry["_key"] = model_id
    path = model_path_for(entry)

    print(f"[pi-models] Setting default model -> {model_id} ({entry.get('alias')})")
    persist_local_default_model(model_id)
    print(f"[pi-models] Local selection -> {LOCAL_SETTINGS_PATH.name} + {STATE_PATH.name}")
    if update_catalog:
        set_catalog_default(catalog, model_id)
        print(f"[pi-models] Updated factory catalog default in {CATALOG_PATH}")
    bash_apply_selection(model_id)

    weights_ready = False
    if model_present(entry):
        size, _ = entry_size_bytes(entry)
        print(f"[pi-models] Weights present: {path} ({format_bytes(size)})")
        weights_ready = True
    else:
        size_label = entry_size_label(entry)
        print(f"[pi-models] Weights missing: {path} ({size_label})")
        do_download = False
        if download_mode == "yes":
            do_download = True
        elif download_mode == "no":
            do_download = False
        else:
            do_download = ask_yes_no(
                f"Download the selected model now ({size_label})?",
                default_yes=True,
            )

        if do_download:
            print(
                f"[pi-models] Downloading {entry.get('repo')}/{entry.get('file')} ({size_label}) ..."
            )
            download_model(model_id)
            print("[pi-models] Download finished")
            weights_ready = True
        else:
            show_next_step(
                "MODEL SELECTED",
                f"Weights not downloaded ({model_id}).",
                "make model",
            )
            return 0

    if weights_ready and server_is_healthy():
        show_next_step(
            "MODEL READY",
            "Server running — reload weights.",
            "make stop-server && make start-server",
        )
    elif weights_ready:
        show_next_step("MODEL READY", f"Selected {model_id}.", "make run")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Select default local GGUF model for Pi")
    parser.add_argument("--list", action="store_true", help="print catalog and exit")
    parser.add_argument("--select", metavar="ID", help="non-interactive selection")
    parser.add_argument(
        "--download",
        dest="download_mode",
        action="store_const",
        const="yes",
        help="download missing weights without prompting",
    )
    parser.add_argument(
        "--no-download",
        dest="download_mode",
        action="store_const",
        const="no",
        help="never download; only update defaults",
    )
    parser.add_argument(
        "--update-catalog",
        action="store_true",
        help="also write config/models.json default (factory; normally leave unchanged)",
    )
    parser.set_defaults(download_mode="ask")
    args = parser.parse_args(argv)

    if not CATALOG_PATH.is_file():
        print(f"catalog not found: {CATALOG_PATH}", file=sys.stderr)
        return 1

    catalog = load_catalog()

    if args.list:
        print_list(catalog)
        return 0

    if args.select:
        return apply_model(
            args.select,
            args.download_mode,
            update_catalog=args.update_catalog,
        )

    if not sys.stdin.isatty() or not sys.stdout.isatty():
        print("No TTY detected. Use --list or --select <id>.", file=sys.stderr)
        print_list(catalog)
        return 1

    entries = model_entries(catalog)
    chosen = curses_select(entries, active_selection(catalog))
    if not chosen:
        print("[pi-models] Cancelled")
        return 130
    return apply_model(chosen, args.download_mode, update_catalog=args.update_catalog)


if __name__ == "__main__":
    raise SystemExit(main())
