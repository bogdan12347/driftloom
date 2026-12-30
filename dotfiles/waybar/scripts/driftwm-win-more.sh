#!/usr/bin/env bash
# driftwm-win-more.sh — Waybar: капсула-стрелка «ещё окна».
# Показывает «›», когда окон больше, чем помещается в панели (3 слота: активное + 2),
# и «‹», пока открыто меню невместившихся окон (driftwm-win-menu.sh).
# Печатает JSON-строки для custom/win-more.
set -u
DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
if [ -n "${DRIFTWM_WAYBAR_VISIBLE:-}" ]; then
  VISIBLE="$DRIFTWM_WAYBAR_VISIBLE"
else
  VISIBLE="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); from driftwm_windows_lib import visible_slot_count; print(visible_slot_count())' "$DIR" 2>/dev/null || echo 3)"
fi
FLAG="${XDG_RUNTIME_DIR:-/tmp}/driftwm-win-menu.flag"

if ! driftwm msg --json state >/dev/null 2>&1; then
  printf '%s\n' '{"text":"","tooltip":"","class":"empty"}'
  exit 0
fi

last=""
while :; do
  open=0
  [ -f "$FLAG" ] && open=1
  if st="$(driftwm msg --json state 2>/dev/null)"; then
    line="$(printf '%s' "$st" | jq -c --argjson open "$open" --argjson vis "$VISIBLE" '
      (.Ok.State.windows // []) as $w
      | ($w | length) as $n
      | if $n <= $vis then
          {text:"", tooltip:"", class:"empty"}
        else
          ($n - $vis) as $hid
          | { text: (if $open == 1 then "‹" else "›" end),
              tooltip: "Ещё окон: \($hid)\nЛКМ — показать невместившиеся окна",
              class: (if $open == 1 then "more open" else "more" end) }
        end')"
    if [ "$line" != "$last" ]; then
      printf '%s\n' "$line"
      last="$line"
    fi
  fi
  sleep 0.25
done
