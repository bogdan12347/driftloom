#!/usr/bin/env bash
# driftwm-wifi.sh — Wi-Fi: статус для Waybar и меню подключения (fuzzel + nmcli).
#   driftwm-wifi.sh waybar   # одна JSON-строка для custom-модуля Waybar
#   driftwm-wifi.sh menu     # интерактивное меню сетей (fuzzel)
#   driftwm-wifi.sh toggle   # включить/выключить радио Wi-Fi
set -u
FUZZEL="${HOME}/.local/bin/driftwm-fuzzel"
[ -x "$FUZZEL" ] || FUZZEL="fuzzel"

notify() {
  command -v notify-send >/dev/null 2>&1 &&
    notify-send -a "Wi-Fi" "$@" >/dev/null 2>&1 || true
}
json() { jq -nc --arg text "$1" --arg tooltip "$2" --arg class "$3" \
  '{text: $text, tooltip: $tooltip, class: $class}'; }

nm_running() { command -v nmcli >/dev/null 2>&1 && nmcli -t -f RUNNING general 2>/dev/null | grep -qx running; }
wifi_dev() { nmcli -t -e no -f DEVICE,TYPE device status 2>/dev/null | awk -F: '$2=="wifi"{print $1; exit}'; }
wifi_radio() { nmcli radio wifi 2>/dev/null || echo disabled; }

signal_icon() {
  local s="${1:-0}"
  s="${s%%[!0-9]*}"; s="${s:-0}"
  if   [ "$s" -ge 80 ]; then echo "󰤨"
  elif [ "$s" -ge 60 ]; then echo "󰤥"
  elif [ "$s" -ge 40 ]; then echo "󰤢"
  elif [ "$s" -ge 20 ]; then echo "󰤟"
  else echo "󰤯"; fi
}

# Строки вида: signal|in-use|ssid|security  (сортировка по сигналу, без дублей SSID)
net_list() {
  nmcli -t -e no -f IN-USE,SSID,SIGNAL,SECURITY dev wifi list --rescan no 2>/dev/null \
    | awk -F: 'NF >= 4 {
        act = $1; gsub(/^[ \t]+|[ \t]+$/, "", act);
        ssid = "";
        for (i = 2; i <= NF - 2; i++) ssid = ssid (i > 2 ? ":" : "") $i;
        print $(NF - 1) "|" act "|" ssid "|" $NF
      }' \
    | sort -t'|' -k1,1nr \
    | awk -F'|' '!seen[$3]++'
}

active_ssid() {
  net_list | awk -F'|' '($2=="*" || $2=="yes"){print $3; exit}'
}

# ---------------------------------------------------------------------------
waybar() {
  if ! nm_running; then
    json "󰤭  Wi-Fi" "NetworkManager не запущен" "off"; return
  fi
  local dev radio ssid sig act
  dev="$(wifi_dev)"; radio="$(wifi_radio)"
  if [ -z "$dev" ]; then
    local eth
    eth="$(nmcli -t -e no -f DEVICE,TYPE,STATE device status 2>/dev/null | awk -F: '$2!="wifi" && $3=="connected"{print $1; exit}')"
    json "󰈀  ${eth:-сеть}" "Проводное подключение: ${eth:-—}\nWi-Fi адаптер не найден\nЛКМ — сеть и Wi-Fi" "absent"
    return
  fi
  if [ "$radio" != enabled ]; then
    json "󰤮  Wi-Fi" "Wi-Fi выключен\nЛКМ — включить и выбрать сеть" "off"; return
  fi
  ssid="$(active_ssid)"; sig="$(net_list | awk -F'|' -v s="$ssid" '($2=="*" || $2=="yes"){print $1; exit}')"
  if [ -n "$ssid" ]; then
    json "$(signal_icon "${sig:-0}")  ${ssid}" "Подключено: ${ssid} (${sig:-?}%)\nЛКМ — меню сетей" "connected"
  else
    json "󰤭  Wi-Fi" "Нет подключения к Wi-Fi\nЛКМ — выбрать сеть" "disconnected"
  fi
}

# ---------------------------------------------------------------------------
connect_network() {
  local ssid="$1" out rc
  out="$(nmcli -w 20 device wifi connect "$ssid" 2>&1)"; rc=$?
  if [ $rc -eq 0 ]; then
    notify "Wi-Fi" "Подключено: $ssid"
    return 0
  fi
  # Скорее всего нужен пароль (или сеть скрытая/не отвечает) — открываем
  # «стеклянный» терминал kitty с приглашением ввести пароль.
  nohup kitty -1 --class driftwm-wifi -T "Wi-Fi: $ssid" -e bash -c '
    ssid="$1"; err="$2"
    printf "\n  Подключение к сети «%s»\n\n" "$ssid"
    printf "  %s\n\n" "$err"
    printf "  Введите пароль (ввод скрыт). Пустой ввод — отмена.\n\n"
    read -rsp "  Пароль: " pw; echo
    if [ -z "$pw" ]; then echo "  Отмена."; sleep 1; exit 0; fi
    if nmcli -w 30 device wifi connect "$ssid" password "$pw"; then
      echo; echo "  Готово: подключено к «$ssid»."
    else
      echo; echo "  Не удалось подключиться к «$ssid»."
    fi
    sleep 3
  ' _ "$ssid" "$out" >/dev/null 2>&1 &
}

toggle_radio() {
  if ! nm_running; then
    notify "Wi-Fi" "NetworkManager не запущен"; return 1
  fi
  if [ "$(wifi_radio)" = enabled ]; then
    nmcli radio wifi off && notify "Wi-Fi" "Wi-Fi выключен"
  else
    nmcli radio wifi on && notify "Wi-Fi" "Wi-Fi включён"
  fi
}

# ---------------------------------------------------------------------------
menu() {
  if ! nm_running; then
    local a
    a="$(printf '%s\n' "  Запустить NetworkManager" "  Отмена" \
      | "$FUZZEL" --dmenu --prompt="Wi-Fi  " --width 40 --lines 4 2>/dev/null || true)"
    case "$a" in
      *NetworkManager*) sudo -n systemctl start NetworkManager 2>/dev/null \
          && notify "Wi-Fi" "NetworkManager запущен" \
          || notify "Wi-Fi" "Не удалось запустить NetworkManager" ;;
    esac
    return 0
  fi

  local dev radio; dev="$(wifi_dev)"; radio="$(wifi_radio)"
  local -a labels=() actions=()
  add() { labels+=("$1"); actions+=("$2"); }

  if [ -z "$dev" ]; then
    local eth; eth="$(nmcli -t -e no -f DEVICE,TYPE,STATE device status 2>/dev/null | awk -F: '$2!="wifi" && $3=="connected"{print $1; exit}')"
    add "  󰈀  Проводная сеть: ${eth:-нет}  ●" "noop"
    add "  󰤮  Wi-Fi адаптер не найден (в ВМ его нет)" "noop"
    add "  󰙖  Все подключения (nmtui)…" "nmtui"
  else
    if [ "$radio" = enabled ]; then add "  󰤯  Выключить Wi-Fi" "radio-off"
    else add "  󰤨  Включить Wi-Fi" "radio-on"; fi
    if [ "$radio" = enabled ]; then
      add "  󰑓  Сканировать сети заново" "rescan"
      local sig act ssid sec icon lock
      while IFS='|' read -r sig act ssid sec; do
        [ -z "$ssid" ] && continue
        icon="$(signal_icon "${sig:-0}")"
        lock=""; [ -n "$sec" ] && [ "$sec" != "--" ] && lock="  󰌾"
        if [ "$act" = "*" ] || [ "$act" = yes ]; then
          add "  ${icon}  ${ssid}${lock}  ●" "disconnect:${ssid}"
        else
          add "  ${icon}  ${ssid}${lock}" "connect:${ssid}"
        fi
      done < <(net_list)
      add "  󰙖  Другие сети и подключения (nmtui)…" "nmtui"
    fi
  fi
  [ "${#labels[@]}" -eq 0 ] && add "  Нет доступных сетей" "noop"

  local lines=${#labels[@]}; [ "$lines" -gt 14 ] && lines=14
  local chosen="" action="" i
  chosen="$(printf '%s\n' "${labels[@]}" \
    | "$FUZZEL" --dmenu --prompt="Wi-Fi  " --placeholder="Поиск сети…" \
        --width 48 --lines $((lines + 1)) 2>/dev/null || true)"
  [ -z "$chosen" ] && return 0
  for i in "${!labels[@]}"; do
    [ "${labels[$i]}" = "$chosen" ] && action="${actions[$i]}"
  done

  case "$action" in
    radio-off) nmcli radio wifi off && notify "Wi-Fi" "Wi-Fi выключен" ;;
    radio-on)  nmcli radio wifi on  && notify "Wi-Fi" "Wi-Fi включён" ;;
    rescan)    nmcli device wifi rescan >/dev/null 2>&1; sleep 0.8; menu ;;
    nmtui)     nohup kitty -1 --class driftwm-wifi -T "Сеть — nmtui" -e nmtui >/dev/null 2>&1 & ;;
    disconnect:*) nmcli device disconnect "$dev" >/dev/null 2>&1 && notify "Wi-Fi" "Отключено: ${action#disconnect:}" ;;
    connect:*) connect_network "${action#connect:}" ;;
    *) : ;;
  esac
}

case "${1:-waybar}" in
  waybar) waybar ;;
  menu)   menu ;;
  toggle) toggle_radio ;;
  *)      echo "usage: driftwm-wifi.sh [waybar|menu|toggle]" >&2; exit 2 ;;
esac
