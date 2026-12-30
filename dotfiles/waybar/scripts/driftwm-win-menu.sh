#!/usr/bin/env bash
# driftwm-win-menu.sh — меню окон, не поместившихся в панель (fuzzel).
# Вызывается кликом по стрелке «›» (custom/win-more). Выбор окна:
# фокус, а для свёрнутого в stand-in — relaunch.
set -u
VISIBLE="${DRIFTWM_WAYBAR_VISIBLE:-3}"
FLAG="${XDG_RUNTIME_DIR:-/tmp}/driftwm-win-menu.flag"
FUZZEL="${HOME}/.local/bin/driftwm-fuzzel"
[ -x "$FUZZEL" ] || FUZZEL="fuzzel"

state="$(driftwm msg --json state 2>/dev/null)" || exit 0

mapfile -t rows < <(printf '%s\n' "$state" | jq -r --argjson vis "$VISIBLE" '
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
  (.Ok.State.windows // [])[$vis:] | .[]
  | . as $w
  | ($w.app_id // "") as $raw
  | (if $raw == "" then "window" else $raw end) as $app
  | (($w.title // "") | gsub("[\n\t]+"; " ")) as $title
  | "\($w.id)\t\(if $w.suspended then "󰏤 " else "" end)\($app | appicon)  \($app)\(if $title != "" then "  ·  " + clip($title; 46) else "" end)"')

[ "${#rows[@]}" -gt 0 ] || exit 0

ids=()
labels=()
for row in "${rows[@]}"; do
  ids+=("${row%%$'\t'*}")
  labels+=("${row#*$'\t'}")
done

touch "$FLAG"
trap 'rm -f "$FLAG"' EXIT INT TERM

chosen="$(printf '%s\n' "${labels[@]}" | "$FUZZEL" --dmenu --prompt="Ещё окна  " \
  --placeholder="Выбрать окно…" --width 64 --lines $(( ${#labels[@]} + 1 )) 2>/dev/null || true)"
[ -z "$chosen" ] && exit 0

id=""
for i in "${!labels[@]}"; do
  if [ "${labels[$i]}" = "$chosen" ]; then id="${ids[$i]}"; break; fi
done
[ -n "$id" ] || exit 0

susp="$(printf '%s\n' "$state" | jq -r --argjson id "$id" \
  '(.Ok.State.windows // [])[] | select(.id == $id) | .suspended' | head -1)"
if [ "$susp" = true ]; then
  driftwm msg relaunch --id "$id" >/dev/null 2>&1 || true
else
  driftwm msg focus --id "$id" >/dev/null 2>&1 || true
fi
