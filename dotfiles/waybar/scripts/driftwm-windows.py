#!/usr/bin/env python3
# driftwm-windows.py — Waybar: слот открытого окна driftwm.
# $1 = 1..3: слот 1 — активное окно (app + заголовок), 2..3 — остальные окна.
# Печатает JSON-строки непрерывно через `driftwm msg --json subscribe`.
import json
import subprocess
import sys

from driftwm_windows_lib import (
    get_state,
    slot_payload,
    visible_window_slots,
    window_index_for_slot,
)


def emit(obj):
    print(json.dumps(obj, ensure_ascii=False, separators=(",", ":")), flush=True)


def main():
    slot = int(sys.argv[1]) if len(sys.argv) > 1 else 1

    state = get_state()
    if state is None:
        emit({"text": "", "tooltip": "", "class": "empty"})
        return

    last = None

    def handle(st):
        nonlocal last
        wins = (st or {}).get("windows") or []
        idx = window_index_for_slot(slot)
        win = wins[idx] if idx is not None and 0 <= idx < len(wins) else None
        payload = slot_payload(slot, win)
        line = json.dumps(payload, ensure_ascii=False, separators=(",", ":"))
        if line != last:
            print(line, flush=True)
            last = line

    handle(state)

    try:
        proc = subprocess.Popen(
            ["driftwm", "msg", "--json", "subscribe"],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            bufsize=1,
        )
    except Exception:
        return

    decoder = json.JSONDecoder()
    buf = ""
    try:
        while True:
            chunk = proc.stdout.read(4096)
            if not chunk:
                break
            buf += chunk
            while True:
                buf = buf.lstrip()
                if not buf:
                    break
                try:
                    data, end = decoder.raw_decode(buf)
                except json.JSONDecodeError:
                    break
                buf = buf[end:]
                st = (data.get("Ok") or {}).get("State")
                if st is not None:
                    handle(st)
    except KeyboardInterrupt:
        pass
    finally:
        try:
            proc.terminate()
        except Exception:
            pass


if __name__ == "__main__":
    main()
