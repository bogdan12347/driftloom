#!/usr/bin/env bash
# Waybar: кнопка-закладка N холста driftwm.
# Активна (class=active), если эта закладка сейчас ближе всего к центру экрана.
set -u
n="${1:?usage: driftwm-bookmark.sh N}"
tip="Закладка ${n}
ЛКМ — перейти · ПКМ — сохранить текущую позицию"

if ! state="$(driftwm msg --json state 2>/dev/null)"; then
  jq -nc --arg n "$n" --arg tip "$tip" \
    '{text: $n, tooltip: $tip, class: "offline"}'
  exit 0
fi

active="$(printf '%s' "$state" | jq -r '(.Ok.State // .).active_bookmark // empty')"
if [ "$active" = "$n" ]; then
  cls="active"
  extra="
● сейчас в кадре"
else
  cls="idle"
  extra=""
fi

jq -nc --arg n "$n" --arg tip "$tip$extra" --arg cls "$cls" \
  '{text: $n, tooltip: $tip, class: $cls}'
