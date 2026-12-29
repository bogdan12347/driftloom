#!/usr/bin/env bash
# driftwm-win-action.sh — действие по клику на слот окна в Waybar.
# $1 = focus | close | suspend ; $2 = номер слота 1..4 (как в driftwm-windows.sh)
set -u
action="${1:-focus}"
n="${2:-1}"

state="$(driftwm msg --json state 2>/dev/null)" || exit 0
id="$(printf '%s' "$state" | jq -r --argjson n "$n" '(.Ok.State.windows // [])[$n - 1].id // empty')"
susp="$(printf '%s' "$state" | jq -r --argjson n "$n" '(.Ok.State.windows // [])[$n - 1].suspended // false')"
[ -n "$id" ] || exit 0

case "$action" in
  focus)
    if [ "$susp" = true ]; then driftwm msg relaunch --id "$id" >/dev/null 2>&1
    else driftwm msg focus --id "$id" >/dev/null 2>&1; fi
    ;;
  close)   driftwm msg close --id "$id" >/dev/null 2>&1 ;;
  suspend) driftwm msg suspend --id "$id" >/dev/null 2>&1 ;;
esac
