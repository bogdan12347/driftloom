#!/usr/bin/env bash
# driftwm-music-panel.sh — ЛКМ по значку мелодии: открывает/закрывает компактный
# плеер под капсулой (driftwm-music-panel.py).
set -u
FLAG="${XDG_RUNTIME_DIR:-/tmp}/driftwm-music-panel.flag"
PIDFILE="${XDG_RUNTIME_DIR:-/tmp}/driftwm-music-panel.pid"
DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"

if [ -f "$FLAG" ]; then
  if [ -f "$PIDFILE" ]; then
    kill "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null || true
  fi
  rm -f "$FLAG" "$PIDFILE"
  exit 0
fi

touch "$FLAG"
python3 "$DIR/driftwm-music-panel.py"
rc=$?
rm -f "$FLAG" "$PIDFILE"
exit $rc
