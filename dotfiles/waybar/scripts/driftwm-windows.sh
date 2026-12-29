#!/usr/bin/env bash
# driftwm-windows.sh — Waybar: слот открытого окна driftwm.
# $1 = 1..4: слот 1 — активное окно (app + заголовок), 2..4 — остальные окна.
# Печатает JSON-строки непрерывно через `driftwm msg --json subscribe`.
set -u
slot="${1:-1}"

if ! driftwm msg --json state >/dev/null 2>&1; then
  jq -nc '{text: "", tooltip: "", class: "empty"}'
  exit 0
fi

driftwm msg --json subscribe 2>/dev/null | jq -c --unbuffered --argjson n "$slot" '
  def appicon:
    if . == null then "󰣆"
    elif . == "kitty" then "󰄛"
    elif . == "foot" then "󰞷"
    elif . == "firefox" or . == "librewolf" then "󰈹"
    elif . == "chromium" or . == "google-chrome" then "󰊯"
    elif . == "fuzzel" then "󰀵"
    elif . == "org.gnome.Nautilus" then "󰉋"
    elif . == "mpv" then "󰕧"
    elif . == "swaync" then "󰂚"
    else "󰣆" end;
  def clip($s; $w): if ($s | length) > $w then ($s[0:$w - 1] + "…") else $s end;
  .State as $s
  | ($s.windows // []) as $w
  | ($w[$n - 1]) as $win
  | if $win == null then
      {text: "", tooltip: "", class: "empty"}
    else
      ($win.app_id // "") as $raw_app
      | (if $raw_app == "" then "window" else $raw_app end) as $app
      | ($win.title // "") as $title
      | (if $win.suspended then "󰏤 " else "" end) as $susp
      | {
          text: (
            if $n == 1 then
              $susp + ($app | appicon) + "  " + $app + "  ·  " + clip($title; 34)
            else
              $susp + ($app | appicon) + "  " + $app
            end
          ),
          tooltip: (
            (if $n == 1 then "Активное окно\n" else "Окно\n" end)
            + "Приложение: \($app)\n"
            + (if $title != "" then "Заголовок: \($title)\n" else "" end)
            + (if $win.suspended then "Свёрнуто в stand-in — клик запустит приложение\n" else "" end)
            + "ID: \($win.id)\nЛКМ — перейти к окну · ПКМ — закрыть · СКМ — свернуть в stand-in"
          ),
          class: (if $n == 1 and $win.is_focused then "focused" else "other" end)
        }
    end'
