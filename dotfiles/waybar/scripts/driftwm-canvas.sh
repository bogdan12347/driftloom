#!/usr/bin/env bash
# Waybar: живой статус холста driftwm — координаты камеры, зум, фокус.
# Строки JSON читаются waybar непрерывно (return-type: json, без interval).
set -u

emit() {
  jq -nc --arg text "$1" --arg tooltip "$2" --arg class "$3" \
    '{text: $text, tooltip: $tooltip, class: $class}'
}

while :; do
  if ! driftwm msg --json state >/dev/null 2>&1; then
    emit "◎ driftwm…" "driftwm не запущен" "offline"
    sleep 5
    continue
  fi

  # subscribe печатает состояние на каждое изменение (и каждый кадр при движении).
  driftwm msg --json subscribe 2>/dev/null | jq -c --unbuffered '
    .State as $s
    | ([ $s.windows[]? | select(.is_focused) ][0]) as $w
    | {
        text: ("◎ "
               + (($s.camera[0] | round | tostring)) + ", "
               + (($s.camera[1] | round | tostring))
               + "  ·  " + (($s.zoom * 100 | round | tostring)) + "%"),
        tooltip: (
          "Холст driftwm\n"
          + "Камера: \($s.camera[0] | round), \($s.camera[1] | round)\n"
          + "Зум: \($s.zoom * 100 | round)%\n"
          + "Окон: \($s.windows | length)\n"
          + (if $w then "Фокус: \($w.app_id // "?") — \($w.title // "")\n"
             else "Фокус: —\n" end)
          + "Раскладка: \($s.layout // $s.layout_short // "—")\n\n"
          + "ЛКМ — обзор (zoom-to-fit) · ПКМ — 100%\n"
          + "Колесо — зум · СКМ — в центр (0, 0)"
        ),
        class: (if $s.zoom < 0.999 then "overview" else "normal" end)
      }'
  sleep 1
done
