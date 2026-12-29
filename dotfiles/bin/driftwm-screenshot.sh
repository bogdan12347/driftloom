#!/usr/bin/env bash
# driftwm-screenshot.sh — скриншот в буфер обмена.
#   region (по умолчанию) — выделить область (slurp) и скопировать
#   full                  — весь экран
set -u
notify() {
  command -v notify-send >/dev/null 2>&1 &&
    notify-send -a "Скриншот" "$@" >/dev/null 2>&1 || true
}
case "${1:-region}" in
  full)
    grim - | wl-copy && notify "Весь экран скопирован в буфер обмена"
    ;;
  *)
    geom="$(slurp -d 2>/dev/null)" || exit 0
    [ -n "$geom" ] || exit 0
    grim -g "$geom" - | wl-copy && notify "Область скопирована в буфер обмена"
    ;;
esac
