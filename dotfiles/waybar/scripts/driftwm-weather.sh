#!/usr/bin/env bash
# driftwm-weather.sh — Waybar: текущая погода (Open-Meteo, без ключа API).
# Город/координаты — в ~/.config/driftwm-shell/weather.conf (LAT=... LON=... CITY=...).
set -u
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/driftwm-shell/weather.conf"
LAT="${WEATHER_LAT:-52.2869}"; LON="${WEATHER_LON:-104.2797}"; CITY="${WEATHER_CITY:-Иркутск}"
[ -f "$CONF" ] && . "$CONF"

CACHE="${XDG_RUNTIME_DIR:-/tmp}/driftwm-weather.json"
TTL=1200
now=$(date +%s)
mtime=$(stat -c %Y "$CACHE" 2>/dev/null || echo 0)
if [ ! -s "$CACHE" ] || [ $(( now - mtime )) -ge $TTL ]; then
  new="$(curl -fsS -m 7 "https://api.open-meteo.com/v1/forecast?latitude=${LAT}&longitude=${LON}&current=temperature_2m,weather_code,is_day&timezone=auto" 2>/dev/null || true)"
  if [ -n "$new" ] && printf '%s' "$new" | jq -e '.current.temperature_2m' >/dev/null 2>&1; then
    printf '%s' "$new" > "$CACHE"
  fi
fi

data="$(cat "$CACHE" 2>/dev/null || true)"
if [ -z "$data" ]; then
  jq -nc --arg t "󰖐  —°C" --arg tip "Погода недоступна (нужен интернет)" --arg c "off" \
    '{text: $t, tooltip: $tip, class: $c}'
  exit 0
fi

temp="$(printf '%s' "$data" | jq -r '.current.temperature_2m // empty' 2>/dev/null)"
code="$(printf '%s' "$data" | jq -r '.current.weather_code // 0' 2>/dev/null)"
isday="$(printf '%s' "$data" | jq -r '.current.is_day // 1' 2>/dev/null)"
[ -n "$temp" ] || { jq -nc '{text: "󰖐  —°C", tooltip: "Погода недоступна", class: "off"}'; exit 0; }

case "$code" in
  0) if [ "$isday" = 0 ]; then icon="󰖔"; desc="ясно"; else icon="󰖙"; desc="ясно"; fi ;;
  1|2) icon="󰖕"; desc="переменная облачность" ;;
  3) icon="󰖐"; desc="пасмурно" ;;
  45|48) icon="󰖑"; desc="туман" ;;
  51|53|55|56|57) icon="󰖗"; desc="морось" ;;
  61|63|66) icon="󰖗"; desc="дождь" ;;
  65|67|80|81|82) icon="󰖖"; desc="ливень" ;;
  71|73|75|77|85|86) icon="󰖘"; desc="снег" ;;
  95|96|99) icon="󰙾"; desc="гроза" ;;
  *) icon="󰖐"; desc="облачно" ;;
esac

tmp_int="$(printf '%s' "$data" | jq -r '.current.temperature_2m | round' 2>/dev/null || true)"
[ -n "$tmp_int" ] || tmp_int="$temp"
jq -nc --arg t "${icon}  ${tmp_int}°C" \
  --arg tip "${CITY}: ${desc}, ${temp}°C
Open-Meteo · обновление раз в 20 минут" --arg c "weather" \
  '{text: $t, tooltip: $tip, class: $c}'
