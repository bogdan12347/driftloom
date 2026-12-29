#!/usr/bin/env bash
# driftwm-settings.sh — быстрое меню настроек (fuzzel). Полное окно настроек —
# driftwm-settings-app (пункт «Открыть окно настроек…», шестерёнка в панели).
set -u
FUZZEL="${HOME}/.local/bin/driftwm-fuzzel"
[ -x "$FUZZEL" ] || FUZZEL="fuzzel"
BIN="$HOME/.local/bin"

labels=(
  "  󰒓  Открыть окно настроек…"
  "  󰋩  Обои: картинка или живое видео…"
  "  󰤨  Wi-Fi: сети и подключение…"
  "  󰂯  Bluetooth: устройства…"
  "  󰂛  Уведомления: режим «не беспокоить»"
  "  󰑓  Перезапустить верхнюю панель"
  "  󰉋  Папка конфигов driftwm"
)
chosen="$(printf '%s\n' "${labels[@]}" \
  | "$FUZZEL" --dmenu --prompt="Настройки  " --placeholder="Окно настроек, обои, Wi-Fi, Bluetooth…" \
      --width 52 --lines 10 2>/dev/null || true)"
[ -z "$chosen" ] && exit 0

case "$chosen" in
  *окно*)        setsid "$BIN/driftwm-settings-app" >/dev/null 2>&1 </dev/null & ;;
  *Обои*)        "$BIN/driftwm-wallpaper.sh" menu ;;
  *Wi-Fi*)       "$BIN/driftwm-wifi.sh" menu ;;
  *Bluetooth*)   "$BIN/driftwm-bluetooth.sh" menu ;;
  *Уведомления*)
    dnd="$(swaync-client -D 2>/dev/null || echo false)"
    if [ "$dnd" = true ]; then swaync-client -df >/dev/null 2>&1
    else swaync-client -dn >/dev/null 2>&1; fi
    ;;
  *панель*)
    pkill -x waybar 2>/dev/null || true
    sleep 0.3
    setsid env LANG=ru_RU.UTF-8 waybar >/dev/null 2>&1 </dev/null &
    ;;
  *конфигов*)
    setsid kitty -1 --class driftwm-settings -T "Конфиги driftwm" -d "$HOME/.config/driftwm" >/dev/null 2>&1 </dev/null &
    ;;
esac
