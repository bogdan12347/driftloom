#!/usr/bin/env bash
# driftwm-bluetooth.sh — Bluetooth: статус для Waybar и меню (fuzzel + bluetoothctl).
#   driftwm-bluetooth.sh waybar   # JSON-строка для custom-модуля Waybar
#   driftwm-bluetooth.sh menu     # меню: вкл/выкл, поиск, подключение устройств
#   driftwm-bluetooth.sh toggle   # включить/выключить адаптер
set -u
FUZZEL="${HOME}/.local/bin/driftwm-fuzzel"
[ -x "$FUZZEL" ] || FUZZEL="fuzzel"

notify() {
  command -v notify-send >/dev/null 2>&1 &&
    notify-send -a "Bluetooth" "$@" >/dev/null 2>&1 || true
}
json() { jq -nc --arg text "$1" --arg tooltip "$2" --arg class "$3" \
  '{text: $text, tooltip: $tooltip, class: $class}'; }

# bluetoothctl без запущенного bluetoothd умеет «зависать» — всегда с таймаутом.
btc() { timeout 3 bluetoothctl "$@" 2>/dev/null; }

bt_has_tool()       { command -v bluetoothctl >/dev/null 2>&1; }
bt_service_active() { command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet bluetooth 2>/dev/null; }
bt_ready()          { bt_has_tool && bt_service_active && [ -n "$(btc list | head -1)" ]; }
bt_powered()        { btc show | awk -F': ' '/^\s*Powered:/{print $2; exit}'; }
bt_connected_list() { btc devices Connected; }

bt_name_of() { # строка "Device MAC Name" -> Name
  local line="$1" mac="$2" n
  n="${line#Device $mac }"
  [ "$n" = "$line" ] && n="$mac"
  printf '%s' "$n"
}

# ---------------------------------------------------------------------------
waybar() {
  if ! bt_has_tool; then
    json "󰂲  BT" "Bluetooth не установлен (bluez-utils)" "off"; return
  fi
  if ! bt_service_active; then
    json "󰂲  BT" "Bluetooth выключен (служба bluetooth не запущена)\nЛКМ — меню" "off"; return
  fi
  if ! bt_ready; then
    json "󰂲  BT" "Bluetooth: адаптер не найден\nЛКМ — меню" "off"; return
  fi
  if [ "$(bt_powered)" != yes ]; then
    json "󰂲  BT" "Bluetooth выключен\nЛКМ — меню" "off"; return
  fi
  local first mac name
  first="$(bt_connected_list | head -1)"
  if [ -n "$first" ]; then
    mac="$(awk '{print $2}' <<<"$first")"
    name="$(bt_name_of "$first" "$mac")"
    json "󰂱  ${name}" "Подключено: ${name} (${mac})\nЛКМ — меню Bluetooth" "connected"
  else
    json "󰂯  BT" "Bluetooth включён\nЛКМ — меню устройств" "on"
  fi
}

toggle_power() {
  if ! bt_service_active; then
    notify "Bluetooth" "Служба bluetooth не запущена: sudo systemctl enable --now bluetooth"
    return 1
  fi
  if ! bt_ready; then notify "Bluetooth" "Bluetooth-адаптер не найден"; return 1; fi
  if [ "$(bt_powered)" = yes ]; then
    btc power off >/dev/null && notify "Bluetooth" "Bluetooth выключен"
  else
    btc power on >/dev/null && notify "Bluetooth" "Bluetooth включён"
  fi
}

connect_mac() {
  local mac="$1"
  if btc connect "$mac" >/dev/null; then
    notify "Bluetooth" "Устройство подключено"; return 0
  fi
  # не сопряжено — пробуем сопрячь и доверить
  btc pair "$mac" >/dev/null || true
  btc trust "$mac" >/dev/null || true
  if btc connect "$mac" >/dev/null; then
    notify "Bluetooth" "Устройство подключено"
  else
    notify "Bluetooth" "Не удалось подключиться к ${mac}"
  fi
}

# ---------------------------------------------------------------------------
menu() {
  if ! bt_has_tool; then
    notify "Bluetooth" "Пакет bluez-utils не установлен"; return 0
  fi

  local -a labels=() actions=()
  add() { labels+=("$1"); actions+=("$2"); }

  if ! bt_service_active; then
    add "  󰂯  Запустить службу Bluetooth" "start-service"
    add "  󰂲  Bluetooth выключен (служба bluetooth не запущена)" "noop"
  elif ! bt_ready; then
    add "  󰂲  Bluetooth-адаптер не найден (в ВМ его нет — нужен USB/PCI адаптер)" "noop"
  else
    local powered; powered="$(bt_powered)"
    if [ "$powered" = yes ]; then
      add "  󰂲  Выключить Bluetooth" "power-off"
      add "  󰑓  Поиск новых устройств (8 с)…" "scan"
      local line mac name conn_list
      conn_list="$(bt_connected_list)"
      while IFS= read -r line; do
        [ -z "$line" ] && continue
        mac="$(awk '{print $2}' <<<"$line")"
        name="$(bt_name_of "$line" "$mac")"
        add "  󰂱  ${name}  ●" "disconnect:${mac}"
      done <<<"$conn_list"
      while IFS= read -r line; do
        [ -z "$line" ] && continue
        mac="$(awk '{print $2}' <<<"$line")"
        grep -q "$mac" <<<"$conn_list" && continue
        name="$(bt_name_of "$line" "$mac")"
        add "  󰂯  ${name}" "connect:${mac}"
      done < <(btc devices Paired)
      while IFS= read -r line; do
        [ -z "$line" ] && continue
        mac="$(awk '{print $2}' <<<"$line")"
        btc devices Paired | grep -q "$mac" && continue
        bt_connected_list | grep -q "$mac" && continue
        name="$(bt_name_of "$line" "$mac")"
        add "  󰂰  ${name}" "connect:${mac}"
      done < <(btc devices)
    else
      add "  󰂯  Включить Bluetooth" "power-on"
    fi
    [ "${#labels[@]}" -eq 0 ] && add "  Сопряжённых устройств пока нет — нажмите «Поиск»" "noop"
  fi

  local lines=${#labels[@]}; [ "$lines" -gt 14 ] && lines=14
  local chosen="" action="" i
  chosen="$(printf '%s\n' "${labels[@]}" \
    | "$FUZZEL" --dmenu --prompt="Bluetooth  " --placeholder="Устройство или действие…" \
        --width 52 --lines $((lines + 1)) 2>/dev/null || true)"
  [ -z "$chosen" ] && return 0
  for i in "${!labels[@]}"; do
    [ "${labels[$i]}" = "$chosen" ] && action="${actions[$i]}"
  done

  case "$action" in
    start-service)
      if sudo -n systemctl start bluetooth 2>/dev/null && sleep 1; then
        notify "Bluetooth" "Служба bluetooth запущена"
      else
        notify "Bluetooth" "Не удалось: sudo systemctl enable --now bluetooth"
      fi
      ;;
    power-off) btc power off >/dev/null && notify "Bluetooth" "Bluetooth выключен" ;;
    power-on)  btc power on  >/dev/null && notify "Bluetooth" "Bluetooth включён" ;;
    scan)      notify "Bluetooth" "Идёт поиск устройств (8 с)…"
               timeout 10 bluetoothctl --timeout 8 scan on >/dev/null 2>&1 || true
               menu ;;
    disconnect:*) btc disconnect "${action#disconnect:}" >/dev/null && notify "Bluetooth" "Отключено" ;;
    connect:*)    connect_mac "${action#connect:}" ;;
    *) : ;;
  esac
}

case "${1:-waybar}" in
  waybar) waybar ;;
  menu)   menu ;;
  toggle) toggle_power ;;
  *)      echo "usage: driftwm-bluetooth.sh [waybar|menu|toggle]" >&2; exit 2 ;;
esac
