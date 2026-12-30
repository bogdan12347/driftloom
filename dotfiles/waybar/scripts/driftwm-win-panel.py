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
    VISIBLE,
    app_display,
    app_icon,
    clean_text,
    compute_arrow_x,
    get_state,
)

FLAG = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "driftwm-win-menu.flag")
PIDFILE = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "driftwm-win-panel.pid")

PANEL_WIDTH = 360
TOP_MARGIN = 47
EDGE_MARGIN = 12

CSS = b"""
window { background-color: transparent; }
.win-panel {
  background-color: rgba(18, 20, 36, 0.95);
  background-image: linear-gradient(180deg,
      rgba(255, 255, 255, 0.26) 0%,
      rgba(255, 255, 255, 0.09) 38%,
      rgba(255, 255, 255, 0.02) 60%,
      rgba(120, 160, 255, 0.12) 100%);
  border: 1px solid rgba(255, 255, 255, 0.26);
  border-radius: 20px;
  padding: 6px;
  box-shadow: 0 10px 30px rgba(0, 0, 0, 0.45);
}
.win-panel row {
  border-radius: 13px;
  min-height: 34px;
  padding: 0;
}
.win-panel row:hover { background-color: rgba(255, 255, 255, 0.12); }
.win-panel row:selected { background-color: rgba(166, 227, 161, 0.28); }
.win-row { padding: 5px 10px; }
.win-icon {
  font-family: "JetBrainsMono Nerd Font", "Symbols Nerd Font";
  font-size: 13px;
  color: #f2f4ff;
}
.win-app {
  font-family: "Inter";
  font-size: 12.5px;
  font-weight: 700;
  color: #ffffff;
}
.win-title {
  font-family: "Inter";
  font-size: 12px;
  font-weight: 500;
  color: #b7c0dd;
}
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
        self.hidden = windows[VISIBLE:]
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
        left = max(EDGE_MARGIN, min(arrow_x, screen_w - PANEL_WIDTH - EDGE_MARGIN))

        provider = Gtk.CssProvider()
        provider.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )

        self._build_backdrop()
        self._build_panel(left)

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

    def _build_panel(self, left):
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
        GtkLayerShell.set_margin(self.win, GtkLayerShell.Edge.LEFT, int(left))
        GtkLayerShell.set_margin(self.win, GtkLayerShell.Edge.TOP, TOP_MARGIN)
        GtkLayerShell.set_keyboard_mode(self.win, GtkLayerShell.KeyboardMode.NONE)

        self.listbox = Gtk.ListBox()
        self.listbox.get_style_context().add_class("win-panel")
        self.listbox.set_selection_mode(Gtk.SelectionMode.SINGLE)
        self.listbox.set_activate_on_single_click(True)
        self.listbox.set_size_request(PANEL_WIDTH, -1)
        self.listbox.connect("row-activated", self._on_row_activated)

        for win in self.hidden:
            raw = win.get("app_id") or ""
            app = app_display(raw)
            title = clean_text(win.get("title"))
            row = Gtk.ListBoxRow()
            row.win_id = win.get("id")
            row.suspended = bool(win.get("suspended"))
            row.full_title = title

            box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
            box.get_style_context().add_class("win-row")

            icon_lbl = Gtk.Label(label=app_icon(raw))
            icon_lbl.get_style_context().add_class("win-icon")
            box.add(icon_lbl)

            app_lbl = Gtk.Label(label=app)
            app_lbl.get_style_context().add_class("win-app")
            app_lbl.set_valign(Gtk.Align.CENTER)
            box.add(app_lbl)

            if title:
                title_lbl = Gtk.Label(label=title)
                title_lbl.get_style_context().add_class("win-title")
                title_lbl.set_ellipsize(Pango.EllipsizeMode.END)
                title_lbl.set_hexpand(True)
                title_lbl.set_xalign(0.0)
                title_lbl.set_valign(Gtk.Align.CENTER)
                title_lbl.set_max_width_chars(24)
                title_lbl.set_tooltip_text(title)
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
