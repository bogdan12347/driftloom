#!/usr/bin/env python3
# driftwm-music-status.py — Waybar: значок мелодии со статусом активного плеера.
# Печатает JSON-строки для custom/music; ЛКМ по значку открывает плеер.
import json
import subprocess
import time

ICON = "󰝚"
SEP = "\x1f"
FMT = SEP.join(
    ["{{status}}", "{{playerName}}", "{{artist}}", "{{title}}", "{{album}}"]
)

PLAYER_NAMES = {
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


def player_display(name):
    raw = (name or "").strip()
    if not raw:
        return ""
    return PLAYER_NAMES.get(raw, raw[:1].upper() + raw[1:])


def query():
    try:
        out = subprocess.check_output(
            ["playerctl", "metadata", "--format", FMT],
            stderr=subprocess.DEVNULL,
            timeout=2,
            text=True,
        ).rstrip("\n")
    except Exception:
        return None
    parts = out.split(SEP)
    while len(parts) < 5:
        parts.append("")
    return {
        "status": parts[0].strip().lower(),
        "player": player_display(parts[1]),
        "artist": parts[2].strip(),
        "title": parts[3].strip(),
        "album": parts[4].strip(),
    }


def payload(info):
    if not info or info["status"] not in ("playing", "paused"):
        return {
            "text": ICON,
            "tooltip": "Нет активного плеера\nЛКМ — открыть плеер",
            "class": "stopped",
        }

    track = " — ".join(p for p in (info["artist"], info["title"]) if p)
    if not track:
        track = info["title"] or "Без названия"

    lines = []
    if info["status"] == "playing":
        lines.append(f"Сейчас играет\n{track}")
        cls = "playing"
    else:
        lines.append(f"Пауза\n{track}")
        cls = "paused"
    if info["player"]:
        lines.append(info["player"])
    lines.append("ЛКМ — открыть плеер")
    return {"text": ICON, "tooltip": "\n".join(lines), "class": cls}


def main():
    last = None
    while True:
        line = json.dumps(payload(query()), ensure_ascii=False, separators=(",", ":"))
        if line != last:
            print(line, flush=True)
            last = line
        time.sleep(0.6)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
