#!/usr/bin/env bash
# driftwm-windows.sh — обёртка для Waybar: запускает Python-модуль окон driftloom.
set -u
DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
exec python3 "$DIR/driftwm-windows.py" "$@"
