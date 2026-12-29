#!/usr/bin/env bash
# driftwm-dnd.sh — Waybar: индикатор режима «не беспокоить» (swaync).
# swaync-client без запущенного swaync может ждать — таймаут и значение по умолчанию.
dnd="$(timeout 1 swaync-client -D -sw 2>/dev/null | head -1)"
[ "$dnd" = "true" ] || dnd="false"
if [ "$dnd" = "true" ]; then
  jq -nc '{text: "󰂛", tooltip: "Не беспокоить: ВКЛ\nЛКМ — выключить", class: "dnd"}'
else
  jq -nc '{text: "󰂚", tooltip: "Уведомления включены\nЛКМ — режим «не беспокоить»", class: "on"}'
fi
