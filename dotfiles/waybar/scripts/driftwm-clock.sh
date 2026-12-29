#!/usr/bin/env bash
# driftwm-clock.sh — Waybar: часы с русской датой и календарём в подсказке.
# (Waybar clock печатает день недели в C-локали, поэтому форматируем через date/cal.)
export LC_TIME=ru_RU.UTF-8
now="$(date '+%H:%M  •  %a, %d.%m')"
cal_out="$(cal 2>/dev/null | sed -e 's/[[:space:]]*$//')"
jq -nc --arg text "$now" --arg tip "<tt>${cal_out}</tt>" \
  '{text: $text, tooltip: $tip, class: "clock"}'
