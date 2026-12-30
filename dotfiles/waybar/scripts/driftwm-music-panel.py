#!/usr/bin/env python3
# driftwm-music-panel.py — компактный плеер Liquid Glass под значком мелодии.
# Показывает текущий трек, прогресс, время и кнопки prev / play-pause / next.
# Внешний клик, Esc или повторный клик по значку закрывают панель.
import json
import os
import re
import signal
import subprocess

import cairo
import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
gi.require_version("GLibUnix", "2.0")
from gi.repository import Gdk, GLib, GLibUnix, Gtk, GtkLayerShell, Pango  # noqa: E402

from driftwm_windows_lib import get_state, panel_tokens, row_positions  # noqa: E402

FLAG = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "driftwm-music-panel.flag")
PIDFILE = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "driftwm-music-panel.pid")

ICON = "󰝚"
ICON_PREV = "󰒮"
ICON_NEXT = "󰒭"
ICON_PLAY = "󰐊"
ICON_PAUSE = "󰏤"

PANEL_WIDTH = 350
TOP_MARGIN = 0
RIGHT_OFFSET = 3
MONO = "JetBrainsMono Nerd Font, Symbols Nerd Font"

# Ширина капсулы настроек (последней в правом блоке) — нужна, чтобы
# прижать панель точно под капсулой мелодии (anchored TOP|RIGHT).
SETTINGS_TEXT = "󰒓"


def player_name(raw):
    names = {
        "spotify": "Spotify",
        "firefox": "Firefox",
        "chromium": "Chromium",
        "google-chrome": "Chrome",
        "librewolf": "LibreWolf",
        "mpv": "mpv",
        "vlc": "VLC",
        "telegram": "Telegram",
        "org.telegram.desktop": "Telegram",
    }
    raw = (raw or "").strip()
    if not raw:
        return ""
    return names.get(raw, raw[:1].upper() + raw[1:])


def load_accent():
    accent, a28, a92 = "#a6e3a1", "rgba(166, 227, 161, 0.28)", "rgba(166, 227, 161, 0.92)"
    try:
        with open(os.path.expanduser("~/.config/driftwm-shell/appearance.json")) as fh:
            data = json.load(fh)
        value = data.get("accent")
        if isinstance(value, str) and re.fullmatch(r"#[0-9a-fA-F]{6}", value):
            r = int(value[1:3], 16)
            g = int(value[3:5], 16)
            b = int(value[5:7], 16)
            accent = value
            a28 = f"rgba({r}, {g}, {b}, 0.28)"
            a92 = f"rgba({r}, {g}, {b}, 0.92)"
    except Exception:
        pass
    return accent, a28, a92


def build_css():
    t = panel_tokens()
    a28 = t["accent_a28"]
    a92 = t["accent_a92"]
    return f"""
window {{ background-color: transparent; }}
.music-panel {{
  background-color: {t['panel_bg']};
  background-image: {t['panel_image']};
  border: {t['panel_border']};
  border-radius: {t['panel_radius']}px;
  padding: 14px 16px 12px 16px;
  box-shadow: {t['panel_shadow']};
}}
.music-badge {{
  background-color: {t['badge_bg']};
  border: 1px solid rgba(255, 255, 255, 0.30);
  border-radius: 999px;
  color: {t['text']};
  font-family: "JetBrainsMono Nerd Font", "Symbols Nerd Font";
  font-size: 21px;
  min-width: 46px;
  min-height: 46px;
  padding: 0;
}}
.music-badge-big {{
  background-color: {t['badge_bg']};
  border: 1px solid rgba(255, 255, 255, 0.30);
  border-radius: 999px;
  color: {t['text']};
  font-family: "JetBrainsMono Nerd Font", "Symbols Nerd Font";
  font-size: 28px;
  min-width: 64px;
  min-height: 64px;
  padding: 0;
}}
.music-title {{
  font-family: "Inter";
  font-size: 14px;
  font-weight: 700;
  color: #ffffff;
}}
.music-artist {{
  font-family: "Inter";
  font-size: 12px;
  font-weight: 500;
  color: {t['text_dim']};
}}
.music-player {{
  font-family: "Inter";
  font-size: 10px;
  font-weight: 700;
  color: #9aa3bf;
  letter-spacing: 0.8px;
}}
.music-time {{
  font-family: "JetBrainsMono Nerd Font";
  font-size: 10.5px;
  font-weight: 500;
  color: #9aa3bf;
}}
progressbar {{
  min-height: 6px;
  padding: 0;
  background: transparent;
  border: none;
}}
progressbar trough {{
  background-color: rgba(255, 255, 255, 0.12);
  border-radius: 999px;
  min-height: 6px;
  border: none;
  box-shadow: inset 0 1px 2px rgba(0, 0, 0, 0.35);
}}
progressbar progress {{
  background-color: {a92};
  border-radius: 999px;
  min-height: 6px;
  border: none;
  box-shadow: none;
}}
button.music-ctrl {{
  background-image: none;
  background-color: rgba(255, 255, 255, 0.08);
  border: 1px solid rgba(255, 255, 255, 0.16);
  border-radius: 999px;
  box-shadow: none;
  text-shadow: none;
  color: #dce4ff;
  font-family: "JetBrainsMono Nerd Font", "Symbols Nerd Font";
  font-size: 16px;
  padding: 0;
  min-width: 38px;
  min-height: 38px;
}}
button.music-ctrl label {{ color: #dce4ff; background: transparent; }}
button.music-ctrl:hover {{
  background-color: rgba(255, 255, 255, 0.20);
  color: #ffffff;
}}
button.music-ctrl:hover label {{ color: #ffffff; }}
button.music-play {{
  background-color: {a28};
  border-color: {a92};
  color: #ffffff;
  min-width: 46px;
  min-height: 46px;
  font-size: 19px;
}}
button.music-play label {{ color: #ffffff; }}
button.music-play:hover {{
  background-color: {a92};
  color: #0d1022;
}}
button.music-play:hover label {{ color: #0d1022; }}
.music-empty-title {{
  font-family: "Inter";
  font-size: 13px;
  font-weight: 700;
  color: {t['text']};
}}
.music-empty-hint {{
  font-family: "Inter";
  font-size: 11.5px;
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


def fmt_time(us):
    try:
        sec = max(0, int(int(float(us)) // 1_000_000))
    except Exception:
        sec = 0
    return f"{sec // 60}:{sec % 60:02d}"


class MusicPanel:
    def __init__(self):
        self.closing = False
        self.ready = False

        try:
            with open(PIDFILE, "w") as fh:
                fh.write(str(os.getpid()))
        except OSError:
            pass
        try:
            open(FLAG, "a").close()
        except OSError:
            pass

        provider = Gtk.CssProvider()
        provider.load_from_data(build_css().encode())
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )

        self._build_backdrop()
        self._build_panel()
        self.backdrop.show_all()
        self.win.show_all()
        self._refresh()

        GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, self._on_signal)
        GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, signal.SIGINT, self._on_signal)
        GLib.timeout_add(500, self._on_tick)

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
        GtkLayerShell.set_namespace(self.backdrop, "driftwm-music-panel-backdrop")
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

    def _build_panel(self):
        self.win = Gtk.Window()
        self._enable_rgba(self.win)
        self.win.set_resizable(False)
        self.win.set_skip_taskbar_hint(True)
        self.win.set_skip_pager_hint(True)
        GtkLayerShell.init_for_window(self.win)
        GtkLayerShell.set_namespace(self.win, "driftwm-music-panel")
        GtkLayerShell.set_layer(self.win, GtkLayerShell.Layer.OVERLAY)
        GtkLayerShell.set_anchor(self.win, GtkLayerShell.Edge.TOP, True)
        GtkLayerShell.set_anchor(self.win, GtkLayerShell.Edge.LEFT, True)
        GtkLayerShell.set_margin(self.win, GtkLayerShell.Edge.TOP, TOP_MARGIN)

        state = get_state()
        pos, _total, screen_w = row_positions(state) if state else ({}, 0, 1920)
        if "custom/music" in pos:
            m_left, m_width = pos["custom/music"]
            left = int(round(m_left + m_width)) - PANEL_WIDTH + RIGHT_OFFSET
            left = max(12, min(screen_w - PANEL_WIDTH - 12, left))
        else:
            left = max(12, min(screen_w - PANEL_WIDTH - 12, screen_w - PANEL_WIDTH - 15))
        GtkLayerShell.set_margin(self.win, GtkLayerShell.Edge.LEFT, left)
        GtkLayerShell.set_keyboard_mode(self.win, GtkLayerShell.KeyboardMode.NONE)

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        root.get_style_context().add_class("music-panel")
        root.set_size_request(PANEL_WIDTH, -1)
        self.win.add(root)

        self.stack = Gtk.Stack()
        self.stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self.stack.set_transition_duration(150)
        root.add(self.stack)

        # ---------- Страница «нет плеера» ----------
        empty = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        empty.set_valign(Gtk.Align.CENTER)
        empty.set_halign(Gtk.Align.CENTER)
        empty_badge = Gtk.Label(label=ICON)
        empty_badge.get_style_context().add_class("music-badge-big")
        empty_badge.set_halign(Gtk.Align.CENTER)
        empty.add(empty_badge)
        empty_title = Gtk.Label(label="Нет активного плеера")
        empty_title.get_style_context().add_class("music-empty-title")
        empty.add(empty_title)
        empty_hint = Gtk.Label(label="Запусти музыку или видео в любом плеере")
        empty_hint.get_style_context().add_class("music-empty-hint")
        empty_hint.set_line_wrap(True)
        empty_hint.set_justify(Gtk.Justification.CENTER)
        empty_hint.set_max_width_chars(34)
        empty.add(empty_hint)
        self.stack.add_named(self._pad_empty(empty), "empty")

        # ---------- Страница плеера ----------
        player = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)

        top = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        badge = Gtk.Label(label=ICON)
        badge.get_style_context().add_class("music-badge")
        badge.set_valign(Gtk.Align.CENTER)
        top.pack_start(badge, False, False, 0)

        textbox = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        textbox.set_valign(Gtk.Align.CENTER)
        textbox.set_hexpand(True)
        self.player_lbl = Gtk.Label(label="")
        self.player_lbl.get_style_context().add_class("music-player")
        self.player_lbl.set_xalign(0.0)
        self.player_lbl.set_ellipsize(Pango.EllipsizeMode.END)
        self.player_lbl.set_max_width_chars(30)
        self.title_lbl = Gtk.Label(label="")
        self.title_lbl.get_style_context().add_class("music-title")
        self.title_lbl.set_xalign(0.0)
        self.title_lbl.set_ellipsize(Pango.EllipsizeMode.END)
        self.title_lbl.set_max_width_chars(26)
        self.artist_lbl = Gtk.Label(label="")
        self.artist_lbl.get_style_context().add_class("music-artist")
        self.artist_lbl.set_xalign(0.0)
        self.artist_lbl.set_ellipsize(Pango.EllipsizeMode.END)
        self.artist_lbl.set_max_width_chars(30)
        textbox.add(self.player_lbl)
        textbox.add(self.title_lbl)
        textbox.add(self.artist_lbl)
        top.pack_start(textbox, True, True, 0)
        player.add(top)

        self.progress = Gtk.ProgressBar()
        self.progress.set_show_text(False)
        self.progress.set_valign(Gtk.Align.CENTER)
        self.progress.set_hexpand(True)
        self.progress.set_size_request(-1, 6)
        player.add(self.progress)

        times = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        self.time_cur = Gtk.Label(label="0:00")
        self.time_cur.get_style_context().add_class("music-time")
        self.time_cur.set_xalign(0.0)
        self.time_total = Gtk.Label(label="0:00")
        self.time_total.get_style_context().add_class("music-time")
        self.time_total.set_xalign(1.0)
        self.time_total.set_hexpand(True)
        times.pack_start(self.time_cur, False, False, 0)
        times.pack_end(self.time_total, False, False, 0)
        player.add(times)

        controls = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
        controls.set_halign(Gtk.Align.CENTER)
        self.prev_btn = self._make_button(ICON_PREV, False, lambda: self._ctrl("previous"))
        self.play_btn = self._make_button(ICON_PLAY, True, lambda: self._ctrl("play-pause"))
        self.next_btn = self._make_button(ICON_NEXT, False, lambda: self._ctrl("next"))
        controls.pack_start(self.prev_btn, False, False, 0)
        controls.pack_start(self.play_btn, False, False, 0)
        controls.pack_start(self.next_btn, False, False, 0)
        player.add(controls)

        self.stack.add_named(player, "player")
        self.stack.set_visible_child_name("empty")

    @staticmethod
    def _pad_empty(widget):
        holder = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        holder.set_size_request(PANEL_WIDTH - 32, 120)
        holder.set_valign(Gtk.Align.CENTER)
        holder.set_halign(Gtk.Align.CENTER)
        widget.set_valign(Gtk.Align.CENTER)
        holder.pack_start(widget, True, True, 0)
        return holder

    @staticmethod
    def _make_button(label, primary, callback):
        btn = Gtk.Button(label=label)
        ctx = btn.get_style_context()
        ctx.add_class("music-ctrl")
        if primary:
            ctx.add_class("music-play")
        btn.set_relief(Gtk.ReliefStyle.NONE)
        btn.set_can_focus(False)
        btn.set_valign(Gtk.Align.CENTER)
        btn.connect("clicked", lambda *_: callback())
        return btn

    @staticmethod
    def _draw_transparent(_widget, cr):
        cr.set_source_rgba(0, 0, 0, 0)
        cr.set_operator(cairo.OPERATOR_SOURCE)
        cr.paint()
        cr.set_operator(cairo.OPERATOR_OVER)
        return False

    def _query(self):
        fmt = "\x1f".join(
            [
                "{{status}}",
                "{{playerName}}",
                "{{artist}}",
                "{{title}}",
                "{{album}}",
                "{{mpris:length}}",
                "{{position}}",
            ]
        )
        try:
            out = subprocess.check_output(
                ["playerctl", "metadata", "--format", fmt],
                stderr=subprocess.DEVNULL,
                timeout=2,
                text=True,
            ).rstrip("\n")
        except Exception:
            return None
        parts = out.split("\x1f")
        while len(parts) < 7:
            parts.append("")
        status = parts[0].strip().lower()
        if status not in ("playing", "paused"):
            return None
        return {
            "status": status,
            "player": player_name(parts[1]),
            "artist": parts[2].strip(),
            "title": parts[3].strip(),
            "album": parts[4].strip(),
            "length": parts[5].strip(),
            "position": parts[6].strip(),
        }

    @staticmethod
    def _set_label(label, text):
        if label.get_text() != text:
            label.set_text(text)

    def _refresh(self):
        info = self._query()
        if not info:
            self.stack.set_visible_child_name("empty")
            return False

        self.stack.set_visible_child_name("player")
        self._set_label(self.player_lbl, info["player"].upper() if info["player"] else "MPRIS")
        self._set_label(self.title_lbl, info["title"] or "Без названия")
        artist = info["artist"]
        if info["album"] and info["album"] != info["title"]:
            artist = f"{artist} · {info['album']}" if artist else info["album"]
        self._set_label(self.artist_lbl, artist or "—")

        try:
            length = int(float(info["length"]))
        except Exception:
            length = 0
        try:
            pos = int(float(info["position"]))
        except Exception:
            pos = 0
        if length > 0:
            frac = max(0.0, min(1.0, pos / length))
        else:
            frac = 0.0
        self.progress.set_fraction(frac)
        self.time_cur.set_label(fmt_time(pos))
        self.time_total.set_label(fmt_time(length) if length > 0 else "--:--")

        label = ICON_PAUSE if info["status"] == "playing" else ICON_PLAY
        self._set_label(self.play_btn.get_child(), label)
        return False

    def _on_tick(self):
        self._refresh()
        return True

    def _ctrl(self, command):
        try:
            subprocess.Popen(
                ["playerctl", command],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        except Exception:
            pass
        GLib.timeout_add(180, lambda: self._refresh() or False)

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

    def _on_key(self, _widget, event):
        kv = event.keyval
        if kv == Gdk.KEY_Escape:
            self.close()
            return True
        if kv == Gdk.KEY_space:
            self._ctrl("play-pause")
            return True
        if kv in (Gdk.KEY_Left, Gdk.KEY_Right):
            self._ctrl("previous" if kv == Gdk.KEY_Left else "next")
            return True
        return False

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
    panel = MusicPanel()
    panel.run()
    cleanup_files()
