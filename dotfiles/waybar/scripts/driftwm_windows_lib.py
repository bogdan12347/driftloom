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

APPEARANCE_PATH = os.path.join(
    os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"),
    "driftwm-shell",
    "appearance.json",
)
DESIGN_IDS = ("liquid-glass", "material-you", "apple-aqua", "monochrome")
DEFAULT_ACCENT = "#a6e3a1"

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
ROW_X_OFFSET = 0

_SCRIPTS_DIR = os.path.dirname(os.path.abspath(__file__))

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


def _hex_rgb(value):
    h = (value or "").lstrip("#")
    if len(h) == 3:
        h = "".join(c * 2 for c in h)
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


def _rgba(value, alpha):
    r, g, b = _hex_rgb(value)
    return f"rgba({r}, {g}, {b}, {alpha})"


def _mix(c1, c2, ratio):
    r1, g1, b1 = _hex_rgb(c1)
    r2, g2, b2 = _hex_rgb(c2)
    r = round(r1 * (1 - ratio) + r2 * ratio)
    g = round(g1 * (1 - ratio) + g2 * ratio)
    b = round(b1 * (1 - ratio) + b2 * ratio)
    return f"#{max(0, min(255, r)):02x}{max(0, min(255, g)):02x}{max(0, min(255, b)):02x}"


def load_appearance():
    a = {
        "design": "liquid-glass",
        "accent": DEFAULT_ACCENT,
        "glass_alpha": 0.95,
        "bar_radius": 999,
        "hidden_modules": [],
    }
    try:
        with open(APPEARANCE_PATH, encoding="utf-8") as fh:
            data = json.load(fh)
        if isinstance(data, dict):
            for k in a:
                if k in data:
                    a[k] = data[k]
    except Exception:
        pass
    if a.get("design") not in DESIGN_IDS:
        a["design"] = "liquid-glass"
    accent = a.get("accent")
    if not (isinstance(accent, str) and len(accent) == 7 and accent.startswith("#")):
        a["accent"] = DEFAULT_ACCENT
    try:
        a["bar_radius"] = max(0, min(999, int(a.get("bar_radius", 999))))
    except Exception:
        a["bar_radius"] = 999
    hm = a.get("hidden_modules")
    a["hidden_modules"] = sorted({m for m in hm if isinstance(m, str)}) if isinstance(hm, list) else []
    return a


def hidden_modules():
    return set(load_appearance().get("hidden_modules") or [])


def visible_window_slots():
    hidden = hidden_modules()
    return [n for n in (1, 2, 3) if f"custom/win-{n}" not in hidden]


def visible_slot_count():
    return len(visible_window_slots())


def window_index_for_slot(slot):
    """Индекс окна (0-based) для слота win-N с учётом скрытых модулей."""
    slots = visible_window_slots()
    if slot not in slots:
        return None
    return slots.index(slot)


def panel_tokens():
    """Цвета и форма всплывающих панелей под текущий дизайн и настройки."""
    a = load_appearance()
    design = a["design"]
    eff = "#e6e8ee" if design == "monochrome" else a["accent"]
    bar_radius = int(a.get("bar_radius", 999))
    if bar_radius == 0:
        radius = 0
    elif bar_radius < 999:
        radius = max(0, min(32, bar_radius))
    else:
        radius = {
            "liquid-glass": 22,
            "material-you": 28,
            "apple-aqua": 22,
            "monochrome": 16,
        }.get(design, 22)

    t = {
        "design": design,
        "accent": eff,
        "accent_a28": _rgba(eff, 0.28),
        "accent_a92": _rgba(eff, 0.92),
        "accent_soft": _rgba(eff, 0.22),
        "hover_bg": "rgba(255, 255, 255, 0.12)",
        "selected_bg": _rgba(eff, 0.28),
        "badge_bg": _rgba(eff, 0.28),
        "text": "#f2f4ff",
        "text_dim": "#b7c0dd",
        "panel_radius": radius,
    }
    if design == "material-you":
        surface = _mix("#121424", eff, 0.16)
        t.update(
            panel_bg=_rgba(surface, 0.96),
            panel_image="none",
            panel_border=f"1px solid {_rgba(eff, 0.32)}",
            panel_shadow="0 10px 30px rgba(0, 0, 0, 0.42), inset 0 1px 0 rgba(255, 255, 255, 0.05)",
            hover_bg=_rgba(eff, 0.16),
        )
    elif design == "apple-aqua":
        surface = _mix("#0b2a45", eff, 0.12)
        t.update(
            panel_bg=_rgba(surface, 0.95),
            panel_image=(
                "linear-gradient(180deg,\n"
                "      rgba(255, 255, 255, 0.48) 0%,\n"
                "      rgba(255, 255, 255, 0.16) 40%,\n"
                "      rgba(255, 255, 255, 0.04) 54%,\n"
                "      rgba(190, 230, 255, 0.16) 100%)"
            ),
            panel_border="1px solid rgba(205, 238, 255, 0.55)",
            panel_shadow=(
                "0 12px 32px rgba(0, 0, 0, 0.42), "
                "inset 0 1px 0 rgba(255, 255, 255, 0.75), "
                "inset 0 -1px 0 rgba(140, 210, 255, 0.25)"
            ),
            hover_bg=_rgba(eff, 0.16),
        )
    elif design == "monochrome":
        t.update(
            panel_bg=_rgba("#121316", 0.96),
            panel_image="none",
            panel_border="1px solid rgba(255, 255, 255, 0.20)",
            panel_shadow="0 10px 28px rgba(0, 0, 0, 0.42), inset 0 1px 0 rgba(255, 255, 255, 0.08)",
            hover_bg="rgba(255, 255, 255, 0.14)",
            selected_bg="rgba(255, 255, 255, 0.22)",
            badge_bg="rgba(255, 255, 255, 0.16)",
            text="#f2f2f3",
            text_dim="#c9ccd2",
        )
    else:
        t.update(
            panel_bg=_rgba("#121424", 0.95),
            panel_image=(
                "linear-gradient(180deg,\n"
                "      rgba(255, 255, 255, 0.26) 0%,\n"
                "      rgba(255, 255, 255, 0.09) 38%,\n"
                "      rgba(255, 255, 255, 0.02) 60%,\n"
                "      rgba(120, 160, 255, 0.12) 100%)"
            ),
            panel_border="1px solid rgba(255, 255, 255, 0.26)",
            panel_shadow="0 12px 32px rgba(0, 0, 0, 0.48)",
        )
    return t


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


def _json_text(args, timeout=1.5):
    try:
        out = subprocess.check_output(args, stderr=subprocess.DEVNULL, timeout=timeout, text=True)
    except Exception:
        return ""
    for line in out.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            data = json.loads(line)
        except Exception:
            continue
        if isinstance(data, dict):
            return str(data.get("text", ""))
    return ""


def _first_line(args, timeout=1.5):
    try:
        out = subprocess.check_output(args, stderr=subprocess.DEVNULL, timeout=timeout, text=True)
        return out.strip().splitlines()[0] if out.strip() else ""
    except Exception:
        return ""


def _network_text():
    try:
        out = subprocess.check_output(
            ["nmcli", "-t", "-f", "TYPE,STATE,DEVICE,CONNECTION", "device", "status"],
            stderr=subprocess.DEVNULL,
            timeout=1.5,
            text=True,
        )
    except Exception:
        return "󰤭  offline"
    eth = None
    for line in out.splitlines():
        parts = line.split(":", 3)
        if len(parts) < 4:
            continue
        typ, state, dev, conn = (p.strip() for p in parts)
        if typ == "wifi" and state == "connected" and conn:
            return f"󰤨  {conn}"
        if typ in ("ethernet", "802-3-ethernet") and state.startswith("connected") and dev and eth is None:
            eth = dev
    if eth:
        return f"󰈀  {eth}"
    return "󰤭  offline"


def _tray_width():
    try:
        out = subprocess.check_output(
            [
                "gdbus", "call", "--session", "--dest", "org.kde.StatusNotifierWatcher",
                "--object-path", "/StatusNotifierWatcher", "--method",
                "org.freedesktop.DBus.Properties.Get", "org.kde.StatusNotifierWatcher",
                "RegisteredStatusNotifierItems",
            ],
            stderr=subprocess.DEVNULL,
            timeout=1.5,
            text=True,
        )
        n = out.count("'") // 2
    except Exception:
        n = 0
    if n <= 0:
        return 20
    return 18 + n * 15 + (n - 1) * 8 + 2


def row_positions(state):
    """Позиции и ширины всех видимых капсул в единой центрированной строке Waybar."""
    wins = (state or {}).get("windows") or []
    hidden = hidden_modules()
    slots = visible_window_slots()
    visible_count = len(slots)
    items = []

    # Слева: лаунчер, окна, стрелка, статистика
    for mod in ("custom/launcher", "custom/win-1", "custom/win-2", "custom/win-3", "custom/win-more"):
        if mod in hidden:
            continue
        if mod == "custom/launcher":
            items.append((mod, _capsule_width("✦", 14, int(Pango.Weight.SEMIBOLD), 11)))
        elif mod == "custom/win-more":
            if len(wins) > visible_count:
                items.append((mod, _capsule_width("›", 15, int(Pango.Weight.BOLD), 10)))
        else:
            slot_num = int(mod.rsplit("-", 1)[1])
            idx = slots.index(slot_num) if slot_num in slots else None
            win = wins[idx] if idx is not None and idx < len(wins) else None
            text = slot_payload(slot_num, win).get("text", "")
            if not text:
                continue
            if slot_num == 1:
                items.append((mod, _capsule_width(text, 12.5, int(Pango.Weight.SEMIBOLD), 14)))
            else:
                items.append((mod, _capsule_width(text, 11.5, int(Pango.Weight.SEMIBOLD), 11)))

    if "custom/stats" not in hidden:
        txt = _json_text([os.path.join(_SCRIPTS_DIR, "driftwm-stats.sh")]) or "󰻠 0%  󰍛 0%  󰔏 0°"
        items.append((
            "custom/stats",
            _capsule_width(txt, 11.5, int(Pango.Weight.SEMIBOLD), 13, MONO) + int(len(txt) * 0.1),
        ))

    # Центр: одна капсула-группа навигации по холсту
    center_visible = [
        m for m in (
            "custom/canvas", "custom/home", "custom/bookmark-1",
            "custom/bookmark-2", "custom/bookmark-3", "custom/bookmark-4",
        ) if m not in hidden
    ]
    if center_visible:
        child_widths = []
        if "custom/canvas" in center_visible:
            s = state or {}
            cam = s.get("camera") or [0, 0]
            try:
                zoom_pct = int(round(float(s.get("zoom", 1)) * 100))
            except Exception:
                zoom_pct = 100
            try:
                cx, cy = int(round(float(cam[0]))), int(round(float(cam[1])))
            except Exception:
                cx, cy = 0, 0
            ctext = f"◎ {cx}, {cy}  ·  {zoom_pct}%"
            child_widths.append(_capsule_width(ctext, 11, int(Pango.Weight.SEMIBOLD), 12, MONO) + int(len(ctext) * 0.1) + 2)
        if "custom/home" in center_visible:
            child_widths.append(_capsule_width("⌂ 0,0", 11.5, int(Pango.Weight.SEMIBOLD), 11, MONO) + 2)
        for bm in ("custom/bookmark-1", "custom/bookmark-2", "custom/bookmark-3", "custom/bookmark-4"):
            if bm in center_visible:
                child_widths.append(max(20, int(round(measure("1", 11, int(Pango.Weight.BOLD), MONO)))) + 18 + 2)
        group_w = sum(child_widths) + 2 * max(0, len(child_widths) - 1) + 10 + 2
        items.append(("group/center-nav", group_w))

    # Справа: часы, действия, погода, сеть, Bluetooth, трей, раскладка, музыка, настройки
    right_order = (
        "custom/clock", "custom/screenshot", "custom/wallpaper", "custom/dnd",
        "custom/weather", "network", "custom/bluetooth", "tray", "custom/layout",
        "custom/music", "custom/settings",
    )
    for mod in right_order:
        if mod in hidden:
            continue
        if mod == "custom/clock":
            txt = _json_text([os.path.join(_SCRIPTS_DIR, "driftwm-clock.sh")]) or "00:00  •  Пн, 01.01"
            w = _capsule_width(txt, 12.5, int(Pango.Weight.BOLD), 14) + int(len(txt) * 0.2)
        elif mod == "custom/screenshot":
            w = _capsule_width("󰄀", 13, int(Pango.Weight.SEMIBOLD), 11, MONO)
        elif mod == "custom/wallpaper":
            w = _capsule_width("󰋩", 13.5, int(Pango.Weight.SEMIBOLD), 11, MONO)
        elif mod == "custom/dnd":
            txt = _json_text([os.path.join(_SCRIPTS_DIR, "driftwm-dnd.sh")]) or "󰂚"
            w = _capsule_width(txt, 13, int(Pango.Weight.SEMIBOLD), 11, MONO)
        elif mod == "custom/weather":
            txt = _json_text([os.path.join(_SCRIPTS_DIR, "driftwm-weather.sh")]) or "󰖔  --°C"
            w = _capsule_width(txt, 12.5, int(Pango.Weight.SEMIBOLD), 14)
        elif mod == "network":
            w = _capsule_width(_network_text(), 12.5, int(Pango.Weight.SEMIBOLD), 12)
        elif mod == "custom/bluetooth":
            txt = _json_text([os.path.expanduser("~/.local/bin/driftwm-bluetooth.sh"), "waybar"]) or "󰂲 BT"
            w = _capsule_width(txt, 12.5, int(Pango.Weight.SEMIBOLD), 12)
        elif mod == "tray":
            w = _tray_width()
        elif mod == "custom/layout":
            txt = _first_line(["driftwm", "msg", "layout", "--short"]) or "us"
            w = _capsule_width(txt, 10, int(Pango.Weight.BOLD), 10, MONO) + int(round(len(txt) * 0.5))
        elif mod == "custom/music":
            w = _capsule_width("󰝚", 14, int(Pango.Weight.SEMIBOLD), 11, MONO)
        elif mod == "custom/settings":
            w = _capsule_width("󰒓", 13.5, int(Pango.Weight.SEMIBOLD), 11, MONO)
        else:
            continue
        items.append((mod, w))

    screen_w = 1920
    for out in (state or {}).get("outputs") or []:
        if out.get("active") and out.get("size"):
            screen_w = int(out["size"][0])
            break
    total = sum(w + 6 for _m, w in items) + 2 * max(0, len(items) - 1)
    cur = screen_w / 2 - total / 2
    pos = {}
    for mod, w in items:
        pos[mod] = (cur + 3 + ROW_X_OFFSET, w)
        cur += w + 6 + 2
    return pos, total, screen_w


def compute_arrow_x(state):
    """X-координата (пиксели) левого края капсулы-стрелки «›» на панели."""
    pos, _total, _sw = row_positions(state)
    if "custom/win-more" in pos:
        return int(round(pos["custom/win-more"][0])) + ARROW_X_OFFSET
    return 15 + ARROW_X_OFFSET
