#!/usr/bin/env bash
# driftwm-win-menu.sh — клик по стрелке «›»: открывает/закрывает выпадающую
# панель под капсулой с окнами, не поместившимися в панель Waybar.
set -u
FLAG="${XDG_RUNTIME_DIR:-/tmp}/driftwm-win-menu.flag"
PIDFILE="${XDG_RUNTIME_DIR:-/tmp}/driftwm-win-panel.pid"
DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"

if [ -f "$FLAG" ]; then
  if [ -f "$PIDFILE" ]; then
    kill "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null || true
  fi
  rm -f "$FLAG" "$PIDFILE"
  exit 0
fi

touch "$FLAG"
python3 "$DIR/driftwm-win-panel.py"
rc=$?
rm -f "$FLAG" "$PIDFILE"
exit $rc
