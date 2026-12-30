#!/usr/bin/env python3
# driftwm-win-panel.py — маленькая выпадающая панель под капсулой-стрелкой «›».
# Показывает окна, не поместившиеся в основные капсулы панели Waybar:
# клик по окну — фокус (или relaunch для свёрнутого stand-in),
# стрелки/Enter — выбор с клавиатуры, Esc или клик вне панели — закрыть.
import os
import signal
import subprocess
import sys

import cairo
import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
gi.require_version("GLibUnix", "2.0")
from gi.repository import Gdk, GLib, GLibUnix, Gtk, GtkLayerShell, Pango  # noqa: E402

from driftwm_windows_lib import (  # noqa: E402
    FONT,
    app_display,
    app_icon,
    clean_text,
    clip_text,
    compute_arrow_x,
    get_state,
    measure,
    panel_tokens,
    visible_slot_count,
)

FLAG = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "driftwm-win-menu.flag")
PIDFILE = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "driftwm-win-panel.pid")

MIN_PANEL_WIDTH = 260
MAX_PANEL_WIDTH = 520
TOP_MARGIN = 0  # панель прижата к бару (компоновщик y = exclusive zone бара)
EDGE_MARGIN = 12

ICON_FAMILY = "JetBrainsMono Nerd Font, Symbols Nerd Font"
ICON_PX = 13
ICON_WEIGHT = int(Pango.Weight.SEMIBOLD)
APP_PX = 12.5
APP_WEIGHT = int(Pango.Weight.BOLD)
TITLE_PX = 12
TITLE_WEIGHT = int(Pango.Weight.MEDIUM)
ROW_PAD_X = 10  # .win-row padding 5px 10px
ROW_GAP = 8     # Gtk.Box spacing=8

def build_css():
    t = panel_tokens()
    row_radius = max(0, int(t["panel_radius"]) - 8) if t["panel_radius"] else 0
    return f"""
window {{ background-color: transparent; }}
.win-panel {{
  background-color: {t['panel_bg']};
  background-image: {t['panel_image']};
  border: {t['panel_border']};
  border-radius: {t['panel_radius']}px;
  padding: 6px;
  box-shadow: {t['panel_shadow']};
}}
.win-panel row {{
  border-radius: {row_radius}px;
  min-height: 34px;
  padding: 0;
}}
.win-panel row:hover {{ background-color: {t['hover_bg']}; }}
.win-panel row:selected {{ background-color: {t['selected_bg']}; }}
.win-row {{ padding: 5px 10px; }}
.win-icon {{
  font-family: "JetBrainsMono Nerd Font", "Symbols Nerd Font";
  font-size: 13px;
  color: {t['text']};
}}
.win-app {{
  font-family: "Inter";
  font-size: 12.5px;
  font-weight: 700;
  color: #ffffff;
}}
.win-title {{
  font-family: "Inter";
  font-size: 12px;
  font-weight: 500;
  color: {t['text_dim']};
}}
"""


def cleanup_files():
    for path in (FLAG, PIDFILE):
        try:
            os.unlink(path)
        except OSError:
            pass


class Panel:
    def __init__(self):
        self.closing = False
        self.ready = False
        state = get_state()
        if not state:
            cleanup_files()
            raise SystemExit(0)

        windows = state.get("windows") or []
        self.hidden = windows[visible_slot_count():]
        if not self.hidden:
            cleanup_files()
            raise SystemExit(0)

        try:
            with open(PIDFILE, "w") as fh:
                fh.write(str(os.getpid()))
        except OSError:
            pass
        try:
            open(FLAG, "a").close()
        except OSError:
            pass

        screen_w = 1920
        for out in state.get("outputs") or []:
            if out.get("active") and out.get("size"):
                screen_w = int(out["size"][0])
                break

        arrow_x = compute_arrow_x(state)

        self._prepare_rows(screen_w, arrow_x)

        provider = Gtk.CssProvider()
        provider.load_from_data(build_css().encode())
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )

        self._build_backdrop()
        self._build_panel()

        self.backdrop.show_all()
        self.win.show_all()
        GLib.idle_add(self._select_first)

        GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, self._on_signal)
        GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, signal.SIGINT, self._on_signal)

    def _enable_rgba(self, window):
        window.set_decorated(False)
        window.set_app_paintable(True)
        screen = window.get_screen()
        visual = screen.get_rgba_visual()
        if visual is not None:
            window.set_visual(visual)

    def _build_backdrop(self):
        self.backdrop = Gtk.Window()
        self._enable_rgba(self.backdrop)
        GtkLayerShell.init_for_window(self.backdrop)
        GtkLayerShell.set_namespace(self.backdrop, "driftwm-win-panel-backdrop")
        GtkLayerShell.set_layer(self.backdrop, GtkLayerShell.Layer.OVERLAY)
        for edge in (
            GtkLayerShell.Edge.TOP,
            GtkLayerShell.Edge.BOTTOM,
            GtkLayerShell.Edge.LEFT,
            GtkLayerShell.Edge.RIGHT,
        ):
            GtkLayerShell.set_anchor(self.backdrop, edge, True)
        GtkLayerShell.set_keyboard_mode(self.backdrop, GtkLayerShell.KeyboardMode.EXCLUSIVE)

        self.backdrop.connect("draw", self._draw_transparent)
        self.backdrop.connect("button-press-event", self._on_backdrop_click)
        self.backdrop.connect("key-press-event", self._on_key)
        self.backdrop.connect("focus-out-event", self._on_focus_out)
        self.backdrop.connect("map-event", self._on_map)

    def _prepare_rows(self, screen_w, arrow_x):
        """Считает ширину панели по содержимому (растёт под заголовки/окна)."""
        rows = []
        for win in self.hidden:
            raw = win.get("app_id") or ""
            app = app_display(raw)
            title = clean_text(win.get("title"))
            icon = app_icon(raw)
            base_w = (
                ROW_PAD_X * 2
                + measure(icon, ICON_PX, ICON_WEIGHT, ICON_FAMILY)
                + ROW_GAP
                + measure(app, APP_PX, APP_WEIGHT, "Inter")
            )
            title_w = measure(title, TITLE_PX, TITLE_WEIGHT, "Inter") if title else 0
            natural = base_w + ((ROW_GAP + title_w) if title else 0)
            rows.append(
                {
                    "raw": raw,
                    "app": app,
                    "title": title,
                    "icon": icon,
                    "base_w": base_w,
                    "natural": natural,
                    "id": win.get("id"),
                    "suspended": bool(win.get("suspended")),
                }
            )

        # Внутренняя ширина панели = содержимое + padding/border списка.
        max_natural = max((r["natural"] for r in rows), default=MIN_PANEL_WIDTH)
        width = int(max(MIN_PANEL_WIDTH, min(MAX_PANEL_WIDTH, max_natural + 16)))
        max_left = max(EDGE_MARGIN, screen_w - width - EDGE_MARGIN)
        self.left = max(EDGE_MARGIN, min(arrow_x, max_left))
        self.panel_width = min(width, max(MIN_PANEL_WIDTH, screen_w - self.left - EDGE_MARGIN))

        # Обрезаем заголовки точно под внутреннюю ширину панели.
        inner = self.panel_width - 2 - 12  # border 1px*2 + padding 6px*2
        for r in rows:
            if r["title"]:
                budget = inner - r["base_w"] - ROW_GAP
                r["shown_title"] = clip_text(
                    r["title"], max(0, budget), TITLE_PX, TITLE_WEIGHT, "Inter"
                )
            else:
                r["shown_title"] = ""
        self._rows_data = rows

    def _build_panel(self):
        self.win = Gtk.Window()
        self._enable_rgba(self.win)
        self.win.set_resizable(False)
        self.win.set_skip_taskbar_hint(True)
        self.win.set_skip_pager_hint(True)
        GtkLayerShell.init_for_window(self.win)
        GtkLayerShell.set_namespace(self.win, "driftwm-win-panel")
        GtkLayerShell.set_layer(self.win, GtkLayerShell.Layer.OVERLAY)
        GtkLayerShell.set_anchor(self.win, GtkLayerShell.Edge.TOP, True)
        GtkLayerShell.set_anchor(self.win, GtkLayerShell.Edge.LEFT, True)
        GtkLayerShell.set_margin(self.win, GtkLayerShell.Edge.LEFT, int(self.left))
        GtkLayerShell.set_margin(self.win, GtkLayerShell.Edge.TOP, TOP_MARGIN)
        GtkLayerShell.set_keyboard_mode(self.win, GtkLayerShell.KeyboardMode.NONE)

        self.listbox = Gtk.ListBox()
        self.listbox.get_style_context().add_class("win-panel")
        self.listbox.set_selection_mode(Gtk.SelectionMode.SINGLE)
        self.listbox.set_activate_on_single_click(True)
        self.listbox.set_size_request(int(self.panel_width), -1)
        self.listbox.connect("row-activated", self._on_row_activated)

        for data in self._rows_data:
            row = Gtk.ListBoxRow()
            row.win_id = data["id"] if "id" in data else None
            row.suspended = bool(data["suspended"]) if "suspended" in data else False
            row.full_title = data["title"]

            box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=ROW_GAP)
            box.get_style_context().add_class("win-row")

            icon_lbl = Gtk.Label(label=data["icon"])
            icon_lbl.get_style_context().add_class("win-icon")
            box.add(icon_lbl)

            app_lbl = Gtk.Label(label=data["app"])
            app_lbl.get_style_context().add_class("win-app")
            app_lbl.set_valign(Gtk.Align.CENTER)
            box.add(app_lbl)

            if data["shown_title"]:
                title_lbl = Gtk.Label(label=data["shown_title"])
                title_lbl.get_style_context().add_class("win-title")
                title_lbl.set_ellipsize(Pango.EllipsizeMode.END)
                title_lbl.set_hexpand(True)
                title_lbl.set_xalign(0.0)
                title_lbl.set_valign(Gtk.Align.CENTER)
                if data["title"] != data["shown_title"]:
                    title_lbl.set_tooltip_text(data["title"])
                box.add(title_lbl)

            row.add(box)
            self.listbox.add(row)

        self.win.add(self.listbox)

    @staticmethod
    def _draw_transparent(_widget, cr):
        cr.set_source_rgba(0, 0, 0, 0)
        cr.set_operator(cairo.OPERATOR_SOURCE)
        cr.paint()
        cr.set_operator(cairo.OPERATOR_OVER)
        return False

    def _select_first(self):
        rows = self.listbox.get_children()
        if rows:
            self.listbox.select_row(rows[0])
        return False

    def _on_map(self, *_args):
        self.ready = True
        return False

    def _on_signal(self, *_args):
        self.close()
        return GLib.SOURCE_REMOVE

    def _on_backdrop_click(self, *_args):
        self.close()
        return True

    def _on_focus_out(self, *_args):
        if self.ready and not self.closing:
            self.close()
        return False

    def _move_selection(self, delta):
        rows = self.listbox.get_children()
        if not rows:
            return
        current = self.listbox.get_selected_row()
        idx = rows.index(current) if current in rows else 0
        idx = max(0, min(len(rows) - 1, idx + delta))
        self.listbox.select_row(rows[idx])

    def _on_key(self, _widget, event):
        kv = event.keyval
        if kv == Gdk.KEY_Escape:
            self.close()
            return True
        if kv in (Gdk.KEY_Down, Gdk.KEY_j):
            self._move_selection(1)
            return True
        if kv in (Gdk.KEY_Up, Gdk.KEY_k):
            self._move_selection(-1)
            return True
        if kv in (Gdk.KEY_Return, Gdk.KEY_KP_Enter, Gdk.KEY_space):
            row = self.listbox.get_selected_row()
            if row is None:
                rows = self.listbox.get_children()
                row = rows[0] if rows else None
            if row is not None:
                self._activate_row(row)
            return True
        return False

    def _on_row_activated(self, _listbox, row):
        self._activate_row(row)

    def _activate_row(self, row):
        wid = getattr(row, "win_id", None)
        if wid is not None:
            if getattr(row, "suspended", False):
                subprocess.Popen(["driftwm", "msg", "relaunch", "--id", str(wid)])
            else:
                subprocess.Popen(["driftwm", "msg", "focus", "--id", str(wid)])
        self.close()

    def close(self):
        if self.closing:
            return
        self.closing = True
        cleanup_files()
        try:
            self.win.hide()
            self.backdrop.hide()
        except Exception:
            pass
        Gtk.main_quit()

    def run(self):
        Gtk.main()


if __name__ == "__main__":
    panel = Panel()
    panel.run()
    cleanup_files()
