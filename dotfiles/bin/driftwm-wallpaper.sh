#!/usr/bin/env bash
# driftwm-wallpaper.sh — обои driftwm: картинка (swaybg) или живое видео (mpvpaper).
#   driftwm-wallpaper.sh apply          применить сохранённые обои (autostart driftwm)
#   driftwm-wallpaper.sh menu           меню выбора (fuzzel)
#   driftwm-wallpaper.sh set <файл>     установить файл (скопирует в папку обоев и применит)
#   driftwm-wallpaper.sh current        показать текущие обои
#   driftwm-wallpaper.sh list           список файлов в папке обоев
#
# Обои лежат в ~/Pictures/wallpapers (PNG/JPG/WEBP/BMP/GIF — картинки,
# MP4/WEBM/MKV/MOV/M4V/AVI — живое видео). Выбор хранится в
# ~/.config/driftwm-shell/wallpaper.conf; driftwm фон не рисует (type = "none"),
# поэтому видны только сами обои — без сетки и точек.
set -u
FUZZEL="${HOME}/.local/bin/driftwm-fuzzel"
[ -x "$FUZZEL" ] || FUZZEL="fuzzel"

WALL_DIR="${XDG_PICTURES_DIR:-$HOME/Pictures}/wallpapers"
STATE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/driftwm-shell"
STATE="$STATE_DIR/wallpaper.conf"
DEFAULT="$WALL_DIR/drift-macos.png"
mkdir -p "$WALL_DIR" "$STATE_DIR"

notify() {
  command -v notify-send >/dev/null 2>&1 &&
    notify-send -a "Обои" "$@" >/dev/null 2>&1 || true
}
is_video() {
  case "${1,,}" in
    *.mp4|*.webm|*.mkv|*.mov|*.m4v|*.avi|*.gif) return 0 ;;
    *) return 1 ;;
  esac
}
is_image() {
  case "${1,,}" in
    *.png|*.jpg|*.jpeg|*.webp|*.bmp|*.mp4|*.webm|*.mkv|*.mov|*.m4v|*.avi|*.gif) return 0 ;;
    *) return 1 ;;
  esac
}

CUR_TYPE="image"; CUR_FILE=""
read_state() {
  CUR_TYPE="image"; CUR_FILE=""
  if [ -f "$STATE" ]; then
    # shellcheck disable=SC1090
    . "$STATE" 2>/dev/null || true
    CUR_TYPE="${TYPE:-image}"
    CUR_FILE="${FILE:-}"
  fi
  [ -n "$CUR_FILE" ] && [ -f "$CUR_FILE" ] || { CUR_FILE="$DEFAULT"; CUR_TYPE="image"; }
}
write_state() { printf 'TYPE=%s\nFILE=%s\n' "$1" "$2" > "$STATE"; }

apply() {
  read_state
  local file="$CUR_FILE" type="$CUR_TYPE"
  [ -f "$file" ] || file="$DEFAULT"
  [ -f "$file" ] || { echo "driftwm-wallpaper: нет файла обоев ($file)" >&2; return 1; }

  # убрать предыдущий процесс обоев
  pkill -x mpvpaper 2>/dev/null || true
  pkill -x swaybg 2>/dev/null || true
  sleep 0.2

  if is_video "$file"; then
    if command -v mpvpaper >/dev/null 2>&1; then
      setsid mpvpaper -f -o "no-audio --loop --panscan=1.0 --hwdec=auto --really-quiet --no-osc --no-osd-bar" ALL "$file" \
        >/tmp/driftwm-mpvpaper.log 2>&1 </dev/null &
      echo "wallpaper: video $file"
    else
      notify "Обои" "mpvpaper не установлен — показываю картинку по умолчанию"
      setsid swaybg -i "$DEFAULT" -m fill >/dev/null 2>&1 </dev/null &
    fi
  else
    setsid swaybg -i "$file" -m fill >/dev/null 2>&1 </dev/null &
    echo "wallpaper: image $file"
  fi
}

set_wall() {
  local src="${1:-}" abs
  [ -n "$src" ] || { echo "usage: driftwm-wallpaper.sh set <файл>" >&2; return 2; }
  [ -f "$src" ] || { notify "Обои" "Файл не найден: $src"; echo "нет файла: $src" >&2; return 1; }
  abs="$(readlink -f "$src")"
  is_image "$abs" || { notify "Обои" "Формат не поддерживается: $(basename "$abs")"; return 1; }
  # всё храним в папке обоев, чтобы было из чего выбирать
  case "$abs" in
    "$WALL_DIR"/*) ;;
    *)
      cp -f "$abs" "$WALL_DIR/$(basename "$abs")" || { notify "Обои" "Не удалось скопировать файл"; return 1; }
      abs="$WALL_DIR/$(basename "$abs")"
      ;;
  esac
  if is_video "$abs"; then write_state video "$abs"; else write_state image "$abs"; fi
  apply >/dev/null
  if is_video "$abs"; then notify "Обои" "Живые обои: $(basename "$abs")"
  else notify "Обои" "Обои: $(basename "$abs")"; fi
}

wall_list() {
  find "$WALL_DIR" -maxdepth 1 -type f \( \
      -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' -o -iname '*.bmp' \
      -o -iname '*.gif' -o -iname '*.mp4' -o -iname '*.webm' -o -iname '*.mkv' -o -iname '*.mov' \
      -o -iname '*.m4v' -o -iname '*.avi' \) 2>/dev/null | sort
}

menu() {
  read_state
  local -a labels=() actions=()
  add() { labels+=("$1"); actions+=("$2"); }

  add "  󰉏  Выбрать файл с компьютера…" "pick"
  add "  󰉋  Открыть папку обоев" "opendir"
  add "  ─────────────────────────" "noop"
  local f name icon mark
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    name="$(basename "$f")"
    if is_video "$f"; then icon="󰕧"; else icon="󰋩"; fi
    mark=""; [ "$f" = "$CUR_FILE" ] && mark="  ●"
    add "  ${icon}  ${name}${mark}" "set:${f}"
  done < <(wall_list)

  local lines=${#labels[@]}; [ "$lines" -gt 16 ] && lines=16
  local chosen="" action="" i
  chosen="$(printf '%s\n' "${labels[@]}" \
    | "$FUZZEL" --dmenu --prompt="Обои  " --placeholder="Картинка или живое видео (mp4/webm)…" \
        --width 54 --lines $((lines + 1)) 2>/dev/null || true)"
  [ -z "$chosen" ] && return 0
  for i in "${!labels[@]}"; do
    [ "${labels[$i]}" = "$chosen" ] && action="${actions[$i]}"
  done

  case "$action" in
    pick)
      local file="" rc=0
      if command -v zenity >/dev/null 2>&1; then
        file="$(zenity --file-selection --title="Выберите обои: картинка или видео" \
          --filename="$HOME/" \
          --file-filter="Картинки и видео | *.png *.jpg *.jpeg *.webp *.bmp *.gif *.mp4 *.webm *.mkv *.mov *.m4v *.avi" \
          --file-filter="Все файлы | *" 2>/dev/null)" || rc=$?
        if [ $rc -eq 0 ] && [ -n "$file" ]; then set_wall "$file"; fi
      else
        nohup kitty -1 --class driftwm-wallpaper -T "Обои — путь к файлу" -e bash -c '
          printf "\n  Введите путь к картинке или видео (mp4/webm/…):\n\n"
          read -r -e -p "  Файл: " p
          [ -n "$p" ] && "$HOME/.local/bin/driftwm-wallpaper.sh" set "$p"
          sleep 2' >/dev/null 2>&1 &
      fi
      ;;
    opendir)
      nohup kitty -1 --class driftwm-wallpaper -T "Обои — папка" -d "$WALL_DIR" >/dev/null 2>&1 &
      ;;
    set:*) set_wall "${action#set:}" ;;
    *) : ;;
  esac
}

case "${1:-apply}" in
  apply)   apply ;;
  menu)    menu ;;
  set)     set_wall "${2:-}" ;;
  current) read_state; echo "$CUR_TYPE $CUR_FILE" ;;
  list)    wall_list ;;
  *)       echo "usage: driftwm-wallpaper.sh [apply|menu|set <файл>|current|list]" >&2; exit 2 ;;
esac
