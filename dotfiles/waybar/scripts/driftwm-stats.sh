#!/usr/bin/env bash
# driftwm-stats.sh — Waybar: CPU %, RAM %, температура (или диск %, если датчиков нет).
set -u
json() { jq -nc --arg text "$1" --arg tooltip "$2" --arg class "$3" \
  '{text: $text, tooltip: $tooltip, class: $class}'; }

read_cpu() { awk '/^cpu /{t=0; for (i=2; i<=NF; i++) t+=$i; print t, $5+$6}' /proc/stat; }
read -r t1 i1 < <(read_cpu)
sleep 0.25
read -r t2 i2 < <(read_cpu)
dt=$((t2 - t1)); di=$((i2 - i1))
if [ "$dt" -gt 0 ]; then cpu=$(( 100 * (dt - di) / dt )); else cpu=0; fi

mem_total=$(awk '/^MemTotal:/{print $2}' /proc/meminfo)
mem_avail=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)
if [ "${mem_total:-0}" -gt 0 ]; then ram=$(( 100 * (mem_total - mem_avail) / mem_total )); else ram=0; fi

temp=""
for z in /sys/class/thermal/thermal_zone*/temp /sys/class/hwmon/hwmon*/temp1_input; do
  [ -r "$z" ] || continue
  v="$(cat "$z" 2>/dev/null || true)"
  case "$v" in ''|*[!0-9-]*) continue ;; esac
  if [ "$v" -gt 1000 ]; then temp=$(( v / 1000 )); break; fi
done

disk="$(df --output=pcent / 2>/dev/null | tr -dc '0-9')"
if [ -n "$temp" ]; then
  third="󰔏 ${temp}°"; thirdtip="Температура: ${temp}°C"
else
  third="󰋊 ${disk:-0}%"; thirdtip="Диск /: ${disk:-0}% (датчиков температуры в ВМ нет)"
fi

json "󰻠 ${cpu}%  󰍛 ${ram}%  ${third}" \
  "CPU: ${cpu}%
RAM: ${ram}% ($(( (mem_total - mem_avail) / 1024 )) из $(( mem_total / 1024 )) МБ)
${thirdtip}
ЛКМ — обои и настройки" "stats"
