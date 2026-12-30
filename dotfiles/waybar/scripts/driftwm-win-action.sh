#!/usr/bin/env bash
# driftwm-win-action.sh — действие по клику на слот окна в Waybar.
# $1 = focus | close | suspend ; $2 = номер слота 1..3 (как в driftwm-windows.py)
set -u
action="${1:-focus}"
n="${2:-1}"
DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"

idx="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); from driftwm_windows_lib import window_index_for_slot; r = window_index_for_slot(int(sys.argv[2])); print("" if r is None else r)' "$DIR" "$n" 2>/dev/null || true)"
[ -n "$idx" ] || exit 0

state="$(driftwm msg --json state 2>/dev/null)" || exit 0
id="$(printf '%s' "$state" | jq -r --argjson i "$idx" '(.Ok.State.windows // [])[$i].id // empty')"
susp="$(printf '%s' "$state" | jq -r --argjson i "$idx" '(.Ok.State.windows // [])[$i].suspended // false')"
[ -n "$id" ] || exit 0

case "$action" in
  focus)
    if [ "$susp" = true ]; then driftwm msg relaunch --id "$id" >/dev/null 2>&1
    else driftwm msg focus --id "$id" >/dev/null 2>&1; fi
    ;;
  close)   driftwm msg close --id "$id" >/dev/null 2>&1 ;;
  suspend) driftwm msg suspend --id "$id" >/dev/null 2>&1 ;;
esac
