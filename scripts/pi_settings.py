#!/usr/bin/env python3
"""Interactive settings TUI for the local Pi + llama-server stack.

Factory defaults live in config/settings.json (git-tracked).
User overrides are saved to config/settings.local.json (gitignored).

Controls:
  ↑/↓     move between settings
  ←/→     change the selected value
  r       reset all values to factory defaults (in-memory; then Enter to save)
  Enter   save & apply (model sync / Pi theme; ask to download if missing)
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
import unicodedata
from copy import deepcopy
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent))
import model_context  # noqa: E402


ROOT = Path(__file__).resolve().parent.parent
SETTINGS_PATH = Path(os.environ.get("PI_SETTINGS_PATH", ROOT / "config" / "settings.json"))
LOCAL_SETTINGS_PATH = Path(
    os.environ.get("PI_SETTINGS_LOCAL_PATH", ROOT / "config" / "settings.local.json")
)
CATALOG_PATH = Path(os.environ.get("MODELS_CATALOG", ROOT / "config" / "models.json"))
PI_SETTINGS_PATH = ROOT / ".pi" / "agent" / "settings.json"
PI_MODELS_PY = ROOT / "scripts" / "pi_models.py"
NEXT_STEP_BANNER = ROOT / "scripts" / "next-step-banner.sh"

DEFAULTS: dict[str, Any] = {
    "locale": "en",
    "default_model": "qwen3.5-9b",
    "llama_host": "127.0.0.1",
    "llama_port": 9931,
    "llama_ctx": 16384,
    "llama_ngl": 99,
    "pi_theme": "dark",
}

CTX_CHOICES = [4096, 8192, 16384, 32768, 65536, 131072, 262144]
NGL_CHOICES = [0, 20, 40, 60, 80, 99]
PORT_CHOICES = [8080, 8081, 9931, 11434]
HOST_CHOICES = ["127.0.0.1", "0.0.0.0"]
LOCALE_CHOICES = ["en", "ja"]
THEME_CHOICES = ["dark", "light"]

I18N = {
    "en": {
        "brand": "PI / LLAMA",
        "subtitle": "SYSTEM CONFIG",
        "controls": "↑↓ navigate  ·  ←→ adjust  ·  r reset  ·  ⏎/s commit  ·  q abort",
        "locale": "Display language",
        "default_model": "Default model",
        "llama_host": "Server host",
        "llama_port": "Server port",
        "llama_ctx": "Context size (-c)",
        "llama_ngl": "GPU layers (-ngl)",
        "pi_theme": "Pi theme",
        "hint": "Adjust parameters · local overrides → settings.local.json",
        "saved": "Settings saved (local)",
        "cancelled": "Cancelled (not saved)",
        "reset": "Factory defaults staged — press ⏎ to commit",
        "reset_done": "Local settings cleared; factory defaults applied",
        "locale_en": "English",
        "locale_ja": "Japanese",
        "footer_local": "LOCAL LINK",
        "footer_factory": "FACTORY BASE",
    },
    "ja": {
        "brand": "PI / LLAMA",
        "subtitle": "SYSTEM CONFIG",
        "controls": "↑↓ 移動  ·  ←→ 変更  ·  r 初期化  ·  ⏎/s 確定  ·  q 中止",
        "locale": "表示言語",
        "default_model": "デフォルトモデル",
        "llama_host": "サーバホスト",
        "llama_port": "サーバポート",
        "llama_ctx": "コンテキスト長 (-c)",
        "llama_ngl": "GPU レイヤ数 (-ngl)",
        "pi_theme": "Pi テーマ",
        "hint": "パラメータを調整 · ローカル上書き → settings.local.json",
        "saved": "設定を保存しました（ローカル）",
        "cancelled": "キャンセル（未保存）",
        "reset": "工場出荷値をステージ済み — ⏎ で確定",
        "reset_done": "ローカル設定を削除し、工場出荷時の既定値を適用しました",
        "locale_en": "英語",
        "locale_ja": "日本語",
        "footer_local": "LOCAL LINK",
        "footer_factory": "FACTORY BASE",
    },
}


def t(locale: str, key: str) -> str:
    table = I18N.get(locale) or I18N["en"]
    return table.get(key) or I18N["en"].get(key, key)


def server_is_healthy() -> bool:
    try:
        import urllib.request

        host = os.environ.get("LLAMA_HOST", "127.0.0.1")
        port = os.environ.get("LLAMA_PORT", "9931")
        base = os.environ.get("LLAMA_BASE_URL", f"http://{host}:{port}")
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


def show_settings_next_step(locale: str) -> None:
    if server_is_healthy():
        show_next_step(
            "SETTINGS SAVED",
            "Server running — restart to apply runtime changes.",
            "make stop-server && make start-server",
        )
    else:
        status = (
            "ローカル設定を反映しました。"
            if locale == "ja"
            else "Local overrides committed."
        )
        show_next_step("SETTINGS SAVED", status, "make run")


def disp_width(text: str) -> int:
    """Terminal column width (CJK fullwidth = 2)."""
    width = 0
    for ch in text:
        if unicodedata.east_asian_width(ch) in {"F", "W"}:
            width += 2
        elif unicodedata.category(ch) in {"Mn", "Me", "Cf"}:
            continue
        else:
            width += 1
    return width


def pad_disp(text: str, width: int, align: str = "left", fill: str = " ") -> str:
    cur = disp_width(text)
    if cur >= width:
        return clip_disp(text, width)
    pad = width - cur
    if align == "right":
        return fill * pad + text
    if align == "center":
        left = pad // 2
        return fill * left + text + fill * (pad - left)
    return text + fill * pad


def clip_disp(text: str, max_width: int) -> str:
    if max_width <= 0:
        return ""
    out: list[str] = []
    used = 0
    for ch in text:
        w = disp_width(ch)
        if used + w > max_width:
            break
        out.append(ch)
        used += w
    if used < max_width:
        # leave room unused rather than risk splitting a wide glyph
        pass
    return "".join(out)


def put(stdscr: Any, y: int, x: int, text: str, attr: int = curses.A_NORMAL, max_cols: int | None = None) -> None:
    height, width = stdscr.getmaxyx()
    if y < 0 or y >= height or x >= width or x < 0:
        return
    limit = width - x - 1 if max_cols is None else min(max_cols, width - x - 1)
    if limit <= 0:
        return
    try:
        stdscr.addstr(y, x, clip_disp(text, limit), attr)
    except curses.error:
        pass


def load_json(path: Path, fallback: dict[str, Any]) -> dict[str, Any]:
    if not path.is_file():
        return deepcopy(fallback)
    with path.open(encoding="utf-8") as f:
        data = json.load(f)
    if not isinstance(data, dict):
        return deepcopy(fallback)
    out = deepcopy(fallback)
    out.update(data)
    return out


def save_json(path: Path, data: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")


def ensure_valid_model(settings: dict[str, Any]) -> dict[str, Any]:
    catalog = load_json(CATALOG_PATH, {"default": DEFAULTS["default_model"], "models": {}})
    models = catalog.get("models") or {}
    if settings.get("default_model") not in models:
        if catalog.get("default") in models:
            settings["default_model"] = catalog["default"]
        elif models:
            settings["default_model"] = next(iter(models))
        else:
            settings["default_model"] = DEFAULTS["default_model"]
    return settings


def factory_defaults() -> dict[str, Any]:
    """Repo factory defaults from config/settings.json (fallback: built-in DEFAULTS)."""
    settings = load_json(SETTINGS_PATH, DEFAULTS)
    return ensure_valid_model(settings)


def load_settings() -> dict[str, Any]:
    """Merge factory defaults with optional local overrides."""
    settings = factory_defaults()
    if LOCAL_SETTINGS_PATH.is_file():
        settings = load_json(LOCAL_SETTINGS_PATH, settings)
    return ensure_valid_model(settings)


def clear_local_settings() -> None:
    if LOCAL_SETTINGS_PATH.is_file():
        LOCAL_SETTINGS_PATH.unlink()


def model_ids() -> list[str]:
    catalog = load_json(CATALOG_PATH, {"models": {}})
    return list((catalog.get("models") or {}).keys())


def ctx_choices_for(settings: dict[str, Any]) -> list[int]:
    return model_context.allowed_ctx_choices(
        CTX_CHOICES,
        str(settings.get("default_model") or DEFAULTS["default_model"]),
    )


def clamp_settings_ctx(settings: dict[str, Any]) -> dict[str, Any]:
    """Keep llama_ctx within the selected model's native context length."""
    model_id = str(settings.get("default_model") or DEFAULTS["default_model"])
    requested = settings.get("llama_ctx", DEFAULTS["llama_ctx"])
    try:
        requested_n = int(requested)
    except (TypeError, ValueError):
        requested_n = int(DEFAULTS["llama_ctx"])
    clamped = model_context.clamp_ctx(requested_n, model_id)
    allowed = ctx_choices_for(settings)
    # Values chosen outside the TUI (for example --set) stay if they fit.
    # Values above the native maximum snap down to the largest allowed choice
    # that is still within the native maximum.
    if clamped < requested_n and allowed:
        settings["llama_ctx"] = model_context.clamp_to_choices(clamped, allowed)
    else:
        settings["llama_ctx"] = clamped
    return settings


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


def format_value(key: str, value: Any, locale: str, settings: dict[str, Any] | None = None) -> str:
    if key == "locale":
        return t(locale, "locale_en" if value == "en" else "locale_ja") + f" · {value}"
    if key == "default_model":
        catalog = load_json(CATALOG_PATH, {"models": {}})
        meta = (catalog.get("models") or {}).get(str(value), {})
        alias = meta.get("alias") or value
        return f"{value} · {alias}"
    if key == "llama_ctx":
        model_id = None
        if settings is not None:
            model_id = str(settings.get("default_model") or DEFAULTS["default_model"])
        native = model_context.native_max_context(model_id) if model_id else None
        if native:
            return f"{value} · max {native}"
        return str(value)
    return str(value)


def local_overrides(settings: dict[str, Any]) -> dict[str, Any]:
    """Return only keys that differ from factory settings.json."""
    factory = factory_defaults()
    return {key: value for key, value in settings.items() if factory.get(key) != value}


def apply_settings(
    settings: dict[str, Any],
    *,
    persist_local: bool = True,
    download_mode: str = "no",
) -> bool:
    """Persist local settings (optional) and sync runtime / Pi config.

    download_mode: "no" | "yes" | "ask" (passed through to pi_models.py).
    Returns True when model sync used ask mode (pi_models owns the next-step banner).

    Does not modify git-tracked config/models.json; runtime selection goes to
    .run/model.env via pi_models.py.
    """
    clamp_settings_ctx(settings)

    if persist_local:
        overrides = local_overrides(settings)
        if overrides:
            save_json(LOCAL_SETTINGS_PATH, overrides)
        else:
            clear_local_settings()
    else:
        clear_local_settings()

    # Write runtime overrides before model sync. lib.sh sources this file and
    # would otherwise rewrite Pi contextWindow from the previous LLAMA_CTX.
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

    model_synced_ask = False
    model_id = settings.get("default_model")
    catalog = load_json(CATALOG_PATH, {"models": {}})
    if model_id in (catalog.get("models") or {}):
        env = os.environ.copy()
        env["MODEL"] = str(model_id)
        env["LLAMA_CTX"] = str(settings.get("llama_ctx", DEFAULTS["llama_ctx"]))
        env["LLAMA_NGL"] = str(settings.get("llama_ngl", DEFAULTS["llama_ngl"]))
        env["LLAMA_HOST"] = str(settings.get("llama_host", DEFAULTS["llama_host"]))
        env["LLAMA_PORT"] = str(settings.get("llama_port", DEFAULTS["llama_port"]))
        cmd = [
            sys.executable,
            str(PI_MODELS_PY),
            "--select",
            str(model_id),
        ]
        if download_mode == "yes":
            cmd.append("--download")
        elif download_mode == "ask":
            model_synced_ask = True
        else:
            cmd.append("--no-download")
            env["PI_SKIP_NEXT_STEP"] = "1"
        subprocess.run(cmd, check=False, env=env, cwd=str(ROOT))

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

    return model_synced_ask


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
        clamp_settings_ctx(settings)
    elif key == "llama_host":
        settings[key] = cycle(HOST_CHOICES, settings.get(key, "127.0.0.1"), delta)
    elif key == "llama_port":
        settings[key] = int(cycle(PORT_CHOICES, int(settings.get(key, 9931)), delta))
    elif key == "llama_ctx":
        choices = ctx_choices_for(settings) or CTX_CHOICES
        current = int(settings.get(key, 16384))
        if current not in choices:
            current = model_context.clamp_to_choices(current, choices)
        settings[key] = int(cycle(choices, current, delta))
    elif key == "llama_ngl":
        settings[key] = int(cycle(NGL_CHOICES, int(settings.get(key, 99)), delta))
    elif key == "pi_theme":
        settings[key] = cycle(THEME_CHOICES, settings.get(key, "dark"), delta)


def _label_column_width(locale: str) -> int:
    widths = [disp_width(t(locale, key)) for key in FIELD_ORDER]
    # Keep English/Japanese both comfortable; min 20, pad a little.
    return max(20, max(widths, default=20))


def run_tui(settings: dict[str, Any]) -> dict[str, Any] | None:
    draft = clamp_settings_ctx(deepcopy(settings))
    idx = 0
    status_msg = ""

    def _draw(stdscr: Any) -> dict[str, Any] | None:
        nonlocal idx, draft, status_msg
        curses.curs_set(0)
        color = curses.has_colors()
        if color:
            curses.start_color()
            curses.use_default_colors()
            # Sci-Fi HUD palette: cyan / gray / green / brown on default bg
            curses.init_pair(1, curses.COLOR_CYAN, -1)       # frame / brand
            curses.init_pair(2, curses.COLOR_BLACK, curses.COLOR_CYAN)  # selected row
            curses.init_pair(3, curses.COLOR_WHITE, -1)      # primary text
            # Gray (no COLOR_GRAY): custom RGB when possible, else white+dim
            if curses.can_change_color():
                curses.init_color(21, 520, 520, 520)          # neutral gray
                curses.init_pair(4, 21, -1)                  # dim structure / controls
            else:
                curses.init_pair(4, curses.COLOR_WHITE, -1)
            # Brown (no COLOR_BROWN in curses): custom RGB when possible, else dim yellow
            if curses.can_change_color():
                curses.init_color(20, 620, 380, 140)          # warm brown
                curses.init_pair(5, 20, -1)                  # status / brown
            else:
                curses.init_pair(5, curses.COLOR_YELLOW, -1)
            curses.init_pair(6, curses.COLOR_GREEN, -1)      # accent glyph
            curses.init_pair(7, curses.COLOR_CYAN, -1)       # value brackets

        A_FRAME = curses.color_pair(1) | curses.A_BOLD if color else curses.A_BOLD
        A_SEL = curses.color_pair(2) | curses.A_BOLD if color else curses.A_REVERSE
        A_TEXT = curses.color_pair(3) if color else curses.A_NORMAL
        if color and curses.can_change_color():
            A_DIM = curses.color_pair(4)
        elif color:
            A_DIM = curses.color_pair(4) | curses.A_DIM  # white+dim ≈ gray
        else:
            A_DIM = curses.A_DIM
        if color and curses.can_change_color():
            A_STATUS = curses.color_pair(5) | curses.A_BOLD
        elif color:
            A_STATUS = curses.color_pair(5) | curses.A_DIM  # yellowish → brownish fallback
        else:
            A_STATUS = curses.A_BOLD
        A_ACCENT = curses.color_pair(6) | curses.A_BOLD if color else curses.A_BOLD
        A_VALUE = curses.color_pair(7) if color else curses.A_NORMAL
        A_HINT = A_DIM

        while True:
            locale = str(draft.get("locale", "en"))
            stdscr.erase()
            height, width = stdscr.getmaxyx()
            inner = max(40, width - 2)
            label_w = _label_column_width(locale)

            # Outer frame
            top = "╔" + "═" * (inner - 2) + "╗"
            mid = "╠" + "═" * (inner - 2) + "╣"
            bot = "╚" + "═" * (inner - 2) + "╝"
            side = "║"

            put(stdscr, 0, 0, top, A_FRAME)

            # Header brand row
            put(stdscr, 1, 0, side, A_FRAME)
            brand = f"◆ {t(locale, 'brand')}"
            sub = t(locale, "subtitle")
            put(stdscr, 1, 2, brand, A_ACCENT)
            put(stdscr, 1, 2 + disp_width(brand) + 2, f"·  {sub}", A_FRAME)
            put(stdscr, 1, inner - 1, side, A_FRAME)

            # Controls row
            put(stdscr, 2, 0, side, A_FRAME)
            put(stdscr, 2, 2, t(locale, "controls"), A_DIM)
            put(stdscr, 2, inner - 1, side, A_FRAME)
            put(stdscr, 3, 0, mid, A_FRAME)

            # Field rows — marker is fixed 1-col so ⟨ column stays aligned
            row0 = 4
            for i, key in enumerate(FIELD_ORDER):
                row = row0 + i
                if row >= height - 4:
                    break
                label = t(locale, key)
                value = format_value(key, draft.get(key), locale, draft)
                selected = i == idx
                marker = ">" if selected else " "
                label_col = pad_disp(label, label_w, fill=" ")
                leader_gap = 2
                value_token = f"⟨ {value} ⟩"
                fixed_prefix = f" {marker}  {label_col}" + (" " * leader_gap)
                avail = inner - 4 - disp_width(fixed_prefix) - disp_width(value_token)
                leaders = "·" * max(2, min(avail, 48)) if avail > 0 else "  "
                line_body = pad_disp(
                    clip_disp(fixed_prefix + leaders + value_token, inner - 4),
                    inner - 4,
                )

                put(stdscr, row, 0, side, A_FRAME)
                if selected:
                    put(stdscr, row, 2, line_body, A_SEL)
                else:
                    cursor = 2
                    left = f" {marker}  "
                    put(stdscr, row, cursor, left, A_DIM)
                    cursor += disp_width(left)
                    put(stdscr, row, cursor, label_col, A_TEXT)
                    cursor += label_w
                    mid_lead = (" " * leader_gap) + leaders
                    put(stdscr, row, cursor, mid_lead, A_DIM)
                    cursor += disp_width(mid_lead)
                    put(stdscr, row, cursor, value_token, A_VALUE)
                put(stdscr, row, inner - 1, side, A_FRAME)

            fields_end = row0 + len(FIELD_ORDER)
            put(stdscr, fields_end, 0, mid, A_FRAME)

            # Status / hint
            hint = status_msg or t(locale, "hint")
            hint_attr = A_STATUS if status_msg else A_HINT
            put(stdscr, fields_end + 1, 0, side, A_FRAME)
            put(stdscr, fields_end + 1, 2, "▸ " + hint, hint_attr)
            put(stdscr, fields_end + 1, inner - 1, side, A_FRAME)

            # Footer path
            local_tag = t(locale, "footer_local") if LOCAL_SETTINGS_PATH.is_file() else t(locale, "footer_factory")
            path_line = f"{local_tag}  ·  {LOCAL_SETTINGS_PATH if LOCAL_SETTINGS_PATH.is_file() else SETTINGS_PATH}"
            put(stdscr, fields_end + 2, 0, side, A_FRAME)
            put(stdscr, fields_end + 2, 2, path_line, A_DIM)
            put(stdscr, fields_end + 2, inner - 1, side, A_FRAME)
            put(stdscr, fields_end + 3, 0, bot, A_FRAME)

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
                draft = clamp_settings_ctx(factory_defaults())
                idx = 0
                status_msg = t(str(draft.get("locale", "en")), "reset")
            elif key in (curses.KEY_ENTER, 10, 13, ord("s")):
                return draft
            elif key in (27, ord("q")):
                return None

    return curses.wrapper(_draw)


def print_settings(settings: dict[str, Any]) -> None:
    locale = str(settings.get("locale", "en"))
    print(f"factory file: {SETTINGS_PATH}")
    print(f"local file:   {LOCAL_SETTINGS_PATH}" + (" (present)" if LOCAL_SETTINGS_PATH.is_file() else " (absent)"))
    for key in FIELD_ORDER:
        print(f"  {t(locale, key)}: {format_value(key, settings.get(key), locale, settings)}")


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
        help="non-interactive set (repeatable); writes settings.local.json",
    )
    parser.add_argument("--apply", action="store_true", help="apply settings without TUI")
    parser.add_argument(
        "--reset",
        action="store_true",
        help="remove settings.local.json and apply factory defaults",
    )
    args = parser.parse_args(argv)

    settings = load_settings()

    if args.reset:
        settings = factory_defaults()
        apply_settings(settings, persist_local=False)
        locale = str(settings.get("locale", "en"))
        print("[pi-settings]", t(locale, "reset_done"))
        print_settings(settings)
        show_settings_next_step(locale)
        return 0

    if args.show and not args.set and not args.apply:
        print_settings(settings)
        return 0

    if args.set:
        settings.update(parse_set_args(args.set))
        clamp_settings_ctx(settings)
        apply_settings(settings, persist_local=True)
        locale = str(settings.get("locale", "en"))
        print("[pi-settings]", t(locale, "saved"))
        print_settings(settings)
        show_settings_next_step(locale)
        return 0

    if args.apply:
        apply_settings(settings, persist_local=True)
        locale = str(settings.get("locale", "en"))
        print("[pi-settings]", t(locale, "saved"))
        show_settings_next_step(locale)
        return 0

    if not sys.stdin.isatty() or not sys.stdout.isatty():
        print("No TTY detected. Use --show or --set key=value.", file=sys.stderr)
        print_settings(settings)
        return 1

    result = run_tui(settings)
    if result is None:
        print("[pi-settings]", t(str(settings.get("locale", "en")), "cancelled"))
        return 130

    clamp_settings_ctx(result)
    # Interactive TUI save: ask to download missing weights. Other entry points keep --no-download.
    model_ask = apply_settings(result, persist_local=True, download_mode="ask")
    locale = str(result.get("locale", "en"))
    print("[pi-settings]", t(locale, "saved"))
    print_settings(result)
    # When ask mode synced a model, pi_models already printed the next-step banner.
    if not model_ask:
        show_settings_next_step(locale)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
