#!/usr/bin/env python3
# driftwm_windows_lib.py — общие функции оконных модулей панели driftloom.
# Используется driftwm-windows.py (капсулы окон) и driftwm-win-panel.py
# (выпадающая панель невместившихся окон).
import functools
import json
import os
import subprocess

import cairo
import gi

gi.require_version("Pango", "1.0")
gi.require_version("PangoCairo", "1.0")
from gi.repository import Pango, PangoCairo  # noqa: E402

VISIBLE = max(1, int(os.environ.get("DRIFTWM_WAYBAR_VISIBLE", "3") or "3"))

FONT = "Inter, JetBrainsMono Nerd Font, Symbols Nerd Font"
MONO = "JetBrainsMono Nerd Font"

# Максимальная ширина текста (без padding/border) в пикселях:
# win-1 <= 245 px (245 - 28 - 2), win-2/3 <= 95 px (95 - 22 - 2).
# Это гарантирует, что левый блок из 3 окон + стрелка + статистики
# никогда не наезжает на центральную капсулу навигации.
WIN1_MAX_TEXT = 215
WIN23_MAX_TEXT = 71

APP_ICONS = {
    "kitty": "󰄛",
    "foot": "󰞷",
    "firefox": "󰈹",
    "librewolf": "󰈹",
    "chromium": "󰊯",
    "google-chrome": "󰊯",
    "fuzzel": "󰀵",
    "org.gnome.Nautilus": "󰉋",
    "mpv": "󰕧",
    "swaync": "󰂚",
}

APP_NAMES = {
    "org.telegram.desktop": "Telegram",
    "org.gnome.Nautilus": "Файлы",
    "google-chrome": "Chrome",
    "chromium": "Chromium",
    "librewolf": "LibreWolf",
    "org.gnome.Terminal": "Терминал",
    "org.kde.dolphin": "Dolphin",
    "org.kde.konsole": "Konsole",
}

# Хвостовой сдвиг: компенсирует округление/антиалиасинг GTK-лейблов Waybar.
ARROW_X_OFFSET = 3

_surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, 1, 1)
_cr = cairo.Context(_surface)
_layout = PangoCairo.create_layout(_cr)


@functools.lru_cache(maxsize=1024)
def measure(text, px=12.5, weight=int(Pango.Weight.SEMIBOLD), family=FONT):
    """Ширина текста в пикселях так же, как её рисует Pango/Waybar."""
    fd = Pango.FontDescription()
    fd.set_family(family)
    fd.set_absolute_size(px * Pango.SCALE)
    fd.set_weight(Pango.Weight(weight))
    _layout.set_font_description(fd)
    _layout.set_text(text, -1)
    return _layout.get_pixel_extents()[1].width


def clip_text(text, max_px, px=12.5, weight=int(Pango.Weight.SEMIBOLD), family=FONT):
    """Обрезает текст по пиксельной ширине, добавляя «…» если не помещается."""
    if max_px <= 0:
        return ""
    if measure(text, px, weight, family) <= max_px:
        return text
    ell = "…"
    ell_w = measure(ell, px, weight, family)
    if max_px < ell_w:
        return ""
    lo, hi = 0, len(text)
    best = ""
    while lo <= hi:
        mid = (lo + hi) // 2
        cand = text[:mid].rstrip() + ell
        if measure(cand, px, weight, family) <= max_px:
            best = cand
            lo = mid + 1
        else:
            hi = mid - 1
    return best


def fit_after_prefix(prefix, value, max_px, px=12.5, weight=int(Pango.Weight.SEMIBOLD), family=FONT):
    """Собирает prefix + value, обрезая value по «…», чтобы всё уложилось в max_px."""
    if not value:
        return prefix
    full = prefix + value
    if measure(full, px, weight, family) <= max_px:
        return full
    if max_px <= 0:
        return prefix
    ell = "…"
    lo, hi = 0, len(value)
    best = ""
    while lo <= hi:
        mid = (lo + hi) // 2
        cand = prefix + value[:mid].rstrip() + ell
        if measure(cand, px, weight, family) <= max_px:
            best = cand
            lo = mid + 1
        else:
            hi = mid - 1
    return best or prefix


def clean_text(value):
    return " ".join((value or "").split())


def app_display(app_id):
    raw = (app_id or "").strip()
    if not raw:
        return "window"
    if raw in APP_NAMES:
        return APP_NAMES[raw]
    return raw


def app_icon(app_id):
    return APP_ICONS.get((app_id or "").strip(), "󰣆")


def get_state():
    """Возвращает состояние driftwm (State) или None."""
    try:
        out = subprocess.check_output(
            ["driftwm", "msg", "--json", "state"],
            stderr=subprocess.DEVNULL,
            timeout=2,
            text=True,
        )
        data = json.loads(out)
    except Exception:
        return None
    return (data.get("Ok") or {}).get("State")


def slot_payload(slot, win):
    """JSON-объект текста/подсказки/класса для слота окна Waybar."""
    if not win:
        return {"text": "", "tooltip": "", "class": "empty"}

    raw_app = win.get("app_id") or ""
    app = app_display(raw_app)
    icon = app_icon(raw_app)
    title = clean_text(win.get("title"))
    susp = "󰏤 " if win.get("suspended") else ""

    if slot == 1:
        prefix = f"{susp}{icon}  {app}"
        if title:
            text = fit_after_prefix(prefix + "  ·  ", title, WIN1_MAX_TEXT, 12.5)
        else:
            text = prefix
        if measure(text, 12.5) > WIN1_MAX_TEXT:
            text = clip_text(text, WIN1_MAX_TEXT, 12.5)
        cls = "focused" if win.get("is_focused") else "other"
    else:
        text = fit_after_prefix(f"{susp}{icon}  ", app, WIN23_MAX_TEXT, 11.5)
        cls = "other"

    tooltip_lines = [
        "Активное окно" if slot == 1 else "Окно",
        f"Приложение: {raw_app or 'window'}",
    ]
    if title:
        tooltip_lines.append(f"Заголовок: {title}")
    if win.get("suspended"):
        tooltip_lines.append("Свёрнуто в stand-in — клик запустит приложение")
    tooltip_lines.append(f"ID: {win.get('id')}")
    tooltip_lines.append("ЛКМ — перейти к окну · ПКМ — закрыть · СКМ — свернуть в stand-in")

    return {
        "text": text,
        "tooltip": "\n".join(tooltip_lines),
        "class": cls,
    }


def _capsule_width(text, px, weight, pad, family=FONT):
    return int(measure(text, px, weight, family) + pad * 2 + 2)


def compute_arrow_x(state):
    """X-координата (пиксели) левого края капсулы-стрелки «›» на панели."""
    wins = (state or {}).get("windows") or []
    texts = []
    if len(wins) > 0:
        texts.append(slot_payload(1, wins[0]).get("text", ""))
    if len(wins) > 1:
        texts.append(slot_payload(2, wins[1]).get("text", ""))
    if len(wins) > 2:
        texts.append(slot_payload(3, wins[2]).get("text", ""))

    # margin-left бара (12) + margin-left капсулы (3)
    x = 15
    # launcher: ✦, Inter 14px 600, padding 0 11px
    x += _capsule_width("✦", 14, int(Pango.Weight.SEMIBOLD), 11)
    x += 8  # margin-right 3 + spacing 2 + margin-left 3

    # win-1: Inter 12.5px 600, padding 0 14px
    x += _capsule_width(texts[0] if len(texts) > 0 else "", 12.5, int(Pango.Weight.SEMIBOLD), 14)
    x += 8
    # win-2, win-3: Inter 11.5px 600, padding 0 11px
    x += _capsule_width(texts[1] if len(texts) > 1 else "", 11.5, int(Pango.Weight.SEMIBOLD), 11)
    x += 8
    x += _capsule_width(texts[2] if len(texts) > 2 else "", 11.5, int(Pango.Weight.SEMIBOLD), 11)
    x += 8
    return int(round(x)) + ARROW_X_OFFSET
