#!/usr/bin/env python3
"""Interactive settings TUI for the local Pi + llama-server stack.

Controls:
  ↑/↓     move between settings
  ←/→     change the selected value
  r       reset all values to factory defaults (in-memory; then Enter to save)
  Enter   save & apply (model sync / Pi theme)
  s       save & apply
  q / Esc quit without saving

Usage:
  ./scripts/pi_settings.py
  ./scripts/pi_settings.py --show
  ./scripts/pi_settings.py --set locale=ja
  ./scripts/pi_settings.py --reset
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
SETTINGS_PATH = Path(os.environ.get("PI_SETTINGS_PATH", ROOT / "config" / "settings.json"))
CATALOG_PATH = Path(os.environ.get("MODELS_CATALOG", ROOT / "config" / "models.json"))
PI_SETTINGS_PATH = ROOT / ".pi" / "agent" / "settings.json"
PI_MODELS_PY = ROOT / "scripts" / "pi_models.py"

DEFAULTS: dict[str, Any] = {
    "locale": "en",
    "default_model": "gemma4-e4b",
    "llama_host": "127.0.0.1",
    "llama_port": 9931,
    "llama_ctx": 16384,
    "llama_ngl": 99,
    "pi_theme": "dark",
}

CTX_CHOICES = [4096, 8192, 16384, 32768, 65536]
NGL_CHOICES = [0, 20, 40, 60, 80, 99]
PORT_CHOICES = [8080, 8081, 9931, 11434]
HOST_CHOICES = ["127.0.0.1", "0.0.0.0"]
LOCALE_CHOICES = ["en", "ja"]
THEME_CHOICES = ["dark", "light"]

I18N = {
    "en": {
        "title": "Settings  (↑/↓ move, ←/→ change, r reset, Enter/s save, q quit)",
        "locale": "Display language",
        "default_model": "Default model",
        "llama_host": "Server host",
        "llama_port": "Server port",
        "llama_ctx": "Context size (-c)",
        "llama_ngl": "GPU layers (-ngl)",
        "pi_theme": "Pi theme",
        "hint": "←/→ change value · r reset to defaults · Enter save to config/settings.json",
        "saved": "Settings saved",
        "cancelled": "Cancelled (not saved)",
        "reset": "Reset to factory defaults (not saved yet — press Enter to apply)",
        "reset_done": "Settings reset to defaults",
        "locale_en": "English",
        "locale_ja": "Japanese",
    },
    "ja": {
        "title": "設定  (↑/↓ 移動, ←/→ 変更, r 初期化, Enter/s 保存, q 終了)",
        "locale": "表示言語",
        "default_model": "デフォルトモデル",
        "llama_host": "サーバホスト",
        "llama_port": "サーバポート",
        "llama_ctx": "コンテキスト長 (-c)",
        "llama_ngl": "GPU レイヤ数 (-ngl)",
        "pi_theme": "Pi テーマ",
        "hint": "←/→ で値変更 · r で初期化 · Enter で config/settings.json に保存",
        "saved": "設定を保存しました",
        "cancelled": "キャンセル（未保存）",
        "reset": "工場出荷時の既定値に戻しました（未保存 — Enter で反映）",
        "reset_done": "設定を初期化しました",
        "locale_en": "英語",
        "locale_ja": "日本語",
    },
}


def t(locale: str, key: str) -> str:
    table = I18N.get(locale) or I18N["en"]
    return table.get(key) or I18N["en"].get(key, key)


def load_json(path: Path, fallback: dict[str, Any]) -> dict[str, Any]:
    if not path.is_file():
        return deepcopy(fallback)
    with path.open(encoding="utf-8") as f:
        data = json.load(f)
    out = deepcopy(fallback)
    out.update(data)
    return out


def save_json(path: Path, data: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")


def factory_defaults() -> dict[str, Any]:
    """Return built-in defaults; prefer catalog default model when available."""
    settings = deepcopy(DEFAULTS)
    catalog = load_json(CATALOG_PATH, {"default": DEFAULTS["default_model"], "models": {}})
    models = catalog.get("models") or {}
    catalog_default = catalog.get("default")
    if catalog_default in models:
        # Keep DEFAULTS["default_model"] unless catalog default is the canonical one
        # Factory reset uses DEFAULTS, but ensure model id still exists.
        if settings["default_model"] not in models:
            settings["default_model"] = catalog_default
    elif settings["default_model"] not in models and models:
        settings["default_model"] = next(iter(models))
    return settings


def load_settings() -> dict[str, Any]:
    settings = load_json(SETTINGS_PATH, DEFAULTS)
    # Prefer catalog default if settings model missing.
    catalog = load_json(CATALOG_PATH, {"default": DEFAULTS["default_model"], "models": {}})
    models = catalog.get("models") or {}
    if settings.get("default_model") not in models and catalog.get("default") in models:
        settings["default_model"] = catalog["default"]
    return settings


def model_ids() -> list[str]:
    catalog = load_json(CATALOG_PATH, {"models": {}})
    return list((catalog.get("models") or {}).keys())


def cycle(choices: list[Any], current: Any, delta: int) -> Any:
    if not choices:
        return current
    try:
        idx = choices.index(current)
    except ValueError:
        # Snap to nearest / first
        if isinstance(current, int):
            ordered = sorted(choices)
            for i, v in enumerate(ordered):
                if current <= v:
                    idx = i
                    break
            else:
                idx = len(ordered) - 1
            choices = ordered
        else:
            idx = 0
    return choices[(idx + delta) % len(choices)]


def format_value(key: str, value: Any, locale: str) -> str:
    if key == "locale":
        return t(locale, "locale_en" if value == "en" else "locale_ja") + f" ({value})"
    if key == "default_model":
        catalog = load_json(CATALOG_PATH, {"models": {}})
        meta = (catalog.get("models") or {}).get(str(value), {})
        alias = meta.get("alias") or value
        return f"{value}  [{alias}]"
    return str(value)


def apply_settings(settings: dict[str, Any]) -> None:
    """Persist settings and sync model/Pi config."""
    save_json(SETTINGS_PATH, settings)

    # Keep models.json default in sync
    catalog = load_json(CATALOG_PATH, {"default": "qwen3.5-9b", "models": {}})
    model_id = settings.get("default_model")
    if model_id in (catalog.get("models") or {}):
        catalog["default"] = model_id
        save_json(CATALOG_PATH, catalog)
        env = os.environ.copy()
        env["MODEL"] = str(model_id)
        env["LLAMA_CTX"] = str(settings.get("llama_ctx", DEFAULTS["llama_ctx"]))
        env["LLAMA_NGL"] = str(settings.get("llama_ngl", DEFAULTS["llama_ngl"]))
        env["LLAMA_HOST"] = str(settings.get("llama_host", DEFAULTS["llama_host"]))
        env["LLAMA_PORT"] = str(settings.get("llama_port", DEFAULTS["llama_port"]))
        subprocess.run(
            [sys.executable, str(PI_MODELS_PY), "--select", str(model_id), "--no-download"],
            check=False,
            env=env,
            cwd=str(ROOT),
        )

    # Sync Pi theme if settings file exists/writable
    theme = settings.get("pi_theme", "dark")
    pi_settings = load_json(PI_SETTINGS_PATH, {"theme": "dark"})
    pi_settings["theme"] = theme
    save_json(PI_SETTINGS_PATH, pi_settings)
    home_pi = Path.home() / ".pi" / "agent" / "settings.json"
    if home_pi.parent.is_dir():
        home_settings = load_json(home_pi, {"theme": "dark"})
        home_settings["theme"] = theme
        save_json(home_pi, home_settings)

    # Runtime overrides for server scripts
    run_dir = ROOT / ".run"
    run_dir.mkdir(parents=True, exist_ok=True)
    overrides = run_dir / "settings.env"
    overrides.write_text(
        "\n".join(
            [
                f"LLAMA_HOST={settings.get('llama_host')}",
                f"LLAMA_PORT={settings.get('llama_port')}",
                f"LLAMA_CTX={settings.get('llama_ctx')}",
                f"LLAMA_NGL={settings.get('llama_ngl')}",
                f"PI_LOCALE={settings.get('locale')}",
            ]
        )
        + "\n",
        encoding="utf-8",
    )


FIELD_ORDER = [
    "locale",
    "default_model",
    "llama_host",
    "llama_port",
    "llama_ctx",
    "llama_ngl",
    "pi_theme",
]


def adjust_field(settings: dict[str, Any], key: str, delta: int) -> None:
    if key == "locale":
        settings[key] = cycle(LOCALE_CHOICES, settings.get(key, "en"), delta)
    elif key == "default_model":
        settings[key] = cycle(model_ids() or [settings.get(key)], settings.get(key), delta)
    elif key == "llama_host":
        settings[key] = cycle(HOST_CHOICES, settings.get(key, "127.0.0.1"), delta)
    elif key == "llama_port":
        settings[key] = int(cycle(PORT_CHOICES, int(settings.get(key, 9931)), delta))
    elif key == "llama_ctx":
        settings[key] = int(cycle(CTX_CHOICES, int(settings.get(key, 16384)), delta))
    elif key == "llama_ngl":
        settings[key] = int(cycle(NGL_CHOICES, int(settings.get(key, 99)), delta))
    elif key == "pi_theme":
        settings[key] = cycle(THEME_CHOICES, settings.get(key, "dark"), delta)


def run_tui(settings: dict[str, Any]) -> dict[str, Any] | None:
    draft = deepcopy(settings)
    idx = 0
    status_msg = ""

    def _draw(stdscr: Any) -> dict[str, Any] | None:
        nonlocal idx, draft, status_msg
        curses.curs_set(0)
        if curses.has_colors():
            curses.start_color()
            curses.use_default_colors()
            curses.init_pair(1, curses.COLOR_BLACK, curses.COLOR_CYAN)
            curses.init_pair(2, curses.COLOR_GREEN, -1)
            curses.init_pair(3, curses.COLOR_YELLOW, -1)

        while True:
            locale = str(draft.get("locale", "en"))
            stdscr.erase()
            height, width = stdscr.getmaxyx()
            stdscr.addnstr(0, 0, t(locale, "title"), max(0, width - 1), curses.A_BOLD)

            for i, key in enumerate(FIELD_ORDER):
                row = i + 2
                if row >= height - 3:
                    break
                label = t(locale, key)
                value = format_value(key, draft.get(key), locale)
                line = f"{label:<22}  < {value} >"
                attr = curses.A_NORMAL
                if i == idx:
                    attr = curses.color_pair(1) | curses.A_BOLD if curses.has_colors() else curses.A_REVERSE
                stdscr.addnstr(row, 2, line, max(0, width - 3), attr)

            hint = status_msg or t(locale, "hint")
            hint_attr = curses.color_pair(3) if status_msg and curses.has_colors() else curses.A_NORMAL
            stdscr.addnstr(height - 2, 0, hint, max(0, width - 1), hint_attr)
            stdscr.addnstr(height - 1, 0, str(SETTINGS_PATH), max(0, width - 1), curses.A_DIM)
            stdscr.refresh()

            key = stdscr.getch()
            status_msg = ""
            if key in (curses.KEY_UP, ord("k")):
                idx = (idx - 1) % len(FIELD_ORDER)
            elif key in (curses.KEY_DOWN, ord("j")):
                idx = (idx + 1) % len(FIELD_ORDER)
            elif key in (curses.KEY_LEFT, ord("h")):
                adjust_field(draft, FIELD_ORDER[idx], -1)
            elif key in (curses.KEY_RIGHT, ord("l")):
                adjust_field(draft, FIELD_ORDER[idx], 1)
            elif key in (ord("r"), ord("R")):
                draft = factory_defaults()
                idx = 0
                status_msg = t(str(draft.get("locale", "en")), "reset")
            elif key in (curses.KEY_ENTER, 10, 13, ord("s")):
                return draft
            elif key in (27, ord("q")):
                return None

    return curses.wrapper(_draw)


def print_settings(settings: dict[str, Any]) -> None:
    locale = str(settings.get("locale", "en"))
    print(f"settings file: {SETTINGS_PATH}")
    for key in FIELD_ORDER:
        print(f"  {t(locale, key)}: {format_value(key, settings.get(key), locale)}")


def parse_set_args(pairs: list[str]) -> dict[str, Any]:
    out: dict[str, Any] = {}
    for pair in pairs:
        if "=" not in pair:
            raise SystemExit(f"invalid --set value {pair!r}; expected key=value")
        key, value = pair.split("=", 1)
        key = key.strip()
        value = value.strip()
        if key not in DEFAULTS:
            raise SystemExit(f"unknown setting {key!r}")
        if key in {"llama_port", "llama_ctx", "llama_ngl"}:
            out[key] = int(value)
        else:
            out[key] = value
    return out


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Edit local Pi stack settings")
    parser.add_argument("--show", action="store_true", help="print current settings")
    parser.add_argument(
        "--set",
        action="append",
        default=[],
        metavar="KEY=VALUE",
        help="non-interactive set (repeatable)",
    )
    parser.add_argument("--apply", action="store_true", help="apply settings without TUI")
    parser.add_argument(
        "--reset",
        action="store_true",
        help="reset settings to factory defaults and apply",
    )
    args = parser.parse_args(argv)

    settings = load_settings()

    if args.reset:
        settings = factory_defaults()
        apply_settings(settings)
        print("[pi-settings]", t(str(settings.get("locale", "en")), "reset_done"))
        print_settings(settings)
        return 0

    if args.show and not args.set and not args.apply:
        print_settings(settings)
        return 0

    if args.set:
        settings.update(parse_set_args(args.set))
        apply_settings(settings)
        print("[pi-settings]", t(str(settings.get("locale", "en")), "saved"))
        print_settings(settings)
        return 0

    if args.apply:
        apply_settings(settings)
        print("[pi-settings]", t(str(settings.get("locale", "en")), "saved"))
        return 0

    if not sys.stdin.isatty() or not sys.stdout.isatty():
        print("No TTY detected. Use --show or --set key=value.", file=sys.stderr)
        print_settings(settings)
        return 1

    result = run_tui(settings)
    if result is None:
        print("[pi-settings]", t(str(settings.get("locale", "en")), "cancelled"))
        return 130

    apply_settings(result)
    print("[pi-settings]", t(str(result.get("locale", "en")), "saved"))
    print_settings(result)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
