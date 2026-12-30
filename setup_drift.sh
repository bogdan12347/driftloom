#!/usr/bin/env bash
# =============================================================================
#  setup_drift.sh — driftloom: Liquid Glass дотфайлы для driftwm (Waybar, fuzzel, kitty,
#  swaync) и настройки: Wi-Fi, Bluetooth, обои (картинка или живое видео).
#  Дистрибутив: Arch Linux. Запускать ОТ ОБЫЧНОГО ПОЛЬЗОВАТЕЛЯ (не root).
#
#  Что делает:
#    1) ставит пакеты из официальных репозиториев (pacman);
#    2) ставит driftwm и mpvpaper из AUR (paru/yay, иначе git + makepkg);
#    3) раскладывает конфиги в ~/.config/{driftwm,waybar,fuzzel,kitty,swaync};
#    4) ставит скрипты в ~/.local/bin и ярлык «Настройки driftwm»;
#    5) рисует обои ~/Pictures/wallpapers/drift-macos.png из SVG;
#    6) включает seatd, bluetooth, NetworkManager, русскую локаль;
#    7) проверяет конфиг: driftwm --check-config.
#
#  Флаги:
#    --no-packages   не ставить пакеты и driftwm/mpvpaper, только конфиги
#    --no-services   не трогать systemd-сервисы и локаль
#    --network-manager  переключить сеть на NetworkManager (отключить systemd-networkd);
#                    нужно для Wi-Fi-меню, по умолчанию сеть не трогается
#    --no-backup     не делать .bak-копии существующих файлов
#    --dest DIR      другой корень для конфигов (по умолчанию ~/.config)
#    -h, --help      эта справка
# =============================================================================
set -euo pipefail

WITH_PACKAGES=1
WITH_SERVICES=1
SWITCH_NETWORK=0
BACKUP=1
DEST="${XDG_CONFIG_HOME:-$HOME/.config}"
PICTURES="${XDG_PICTURES_DIR:-$HOME/Pictures}/wallpapers"
LOCALBIN="$HOME/.local/bin"
APPS="$HOME/.local/share/applications"
STAMP="$(date +%Y%m%d-%H%M%S)"

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m  ✓\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m  !\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mОшибка:\033[0m %s\n' "$*" >&2; exit 1; }

usage() {
  sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
  case "$1" in
    --no-packages) WITH_PACKAGES=0 ;;
    --no-services) WITH_SERVICES=0 ;;
    --network-manager) SWITCH_NETWORK=1 ;;
    --no-backup)   BACKUP=0 ;;
    --dest)        [ $# -ge 2 ] || die "--dest требует путь"; DEST="$2"; shift ;;
    -h|--help)     usage; exit 0 ;;
    *)             die "Неизвестный аргумент: $1 (см. --help)" ;;
  esac
  shift
done

[ "$(id -u)" -eq 0 ] && die "Запустите скрипт от обычного пользователя, не от root."
command -v pacman >/dev/null 2>&1 || die "pacman не найден — скрипт рассчитан на Arch Linux."

if [ "$(id -u)" -eq 0 ]; then SUDO=""; else SUDO="sudo"; fi

# -----------------------------------------------------------------------------
#  Вспомогательная запись файла: stdin -> путь, с бэкапом старого файла
# -----------------------------------------------------------------------------
write_file() {
  local path="$1" mode="${2:-644}" tmp
  tmp="$(mktemp)"
  cat > "$tmp"
  if [ -f "$path" ] && ! cmp -s "$tmp" "$path"; then
    if [ "$BACKUP" -eq 1 ]; then
      local bak="${path}.bak.${STAMP}"
      cp -p "$path" "$bak"
      warn "Старый файл сохранён: $bak"
    fi
  fi
  install -Dm"$mode" "$tmp" "$path"
  rm -f "$tmp"
  ok "$path"
}

# -----------------------------------------------------------------------------
#  1. Пакеты
# -----------------------------------------------------------------------------
if [ "$WITH_PACKAGES" -eq 1 ]; then
  PKGS=(
    # driftwm и сборка из AUR
    base-devel git rust cargo pkgconf meson ninja
    libdisplay-info libinput libxkbcommon seatd mesa wayland wayland-protocols
    # окружение и Liquid Glass
    waybar fuzzel kitty swaync swaybg swaylock
    xwayland-satellite xdg-desktop-portal xdg-desktop-portal-wlr xdg-desktop-portal-gtk
    grim slurp wl-clipboard cliphist
    playerctl brightnessctl networkmanager wireplumber pipewire pipewire-pulse pipewire-alsa
    polkit-gnome bluez bluez-utils zenity mpv
    python-gobject gtk-layer-shell webkit2gtk-4.1 v4l-utils libdrm
    # шрифты, иконки, утилиты
    ttf-jetbrains-mono-nerd inter-font adwaita-fonts adwaita-icon-theme
    jq librsvg libnotify curl
  )

  # Если всё уже стоит (пакеты + driftwm + mpvpaper), не запускаем pacman/AUR заново —
  # идём дальше по скрипту: конфиги, скрипты, обои, проверка config, сервисы.
  MISSING_PKGS="$(pacman -T "${PKGS[@]}" 2>/dev/null || true)"
  if command -v driftwm >/dev/null 2>&1 \
     && command -v mpvpaper >/dev/null 2>&1 \
     && [ -z "$MISSING_PKGS" ]; then
    log "Все нужные пакеты и driftwm уже установлены — пропускаю установку и иду дальше по скрипту."
  else
    log "Установка пакетов из официальных репозиториев…"
    if [ -n "$MISSING_PKGS" ]; then
      log "Не хватает пакетов: $(printf '%s' "$MISSING_PKGS" | tr '\n' ' ')"
    fi
    $SUDO pacman -S --needed --noconfirm "${PKGS[@]}"

    # driftwm: paru/yay, иначе — AUR-репозиторий + makepkg
    if command -v driftwm >/dev/null 2>&1; then
      ok "driftwm уже установлен"
    elif command -v paru >/dev/null 2>&1; then
      log "Установка driftwm из AUR через paru…"
      paru -S --needed --noconfirm driftwm
    elif command -v yay >/dev/null 2>&1; then
      log "Установка driftwm из AUR через yay…"
      yay -S --needed --noconfirm driftwm
    else
      log "Установка driftwm из AUR (git + makepkg)…"
      BUILD="$(mktemp -d)"
      trap 'rm -rf "$BUILD"' EXIT
      git clone --depth 1 https://aur.archlinux.org/driftwm.git "$BUILD/driftwm"
      ( cd "$BUILD/driftwm" && makepkg -si --noconfirm )
    fi
    command -v driftwm >/dev/null 2>&1 || die "driftwm так и не установился."

    # mpvpaper — живые видео-обои (AUR)
    if command -v mpvpaper >/dev/null 2>&1; then
      ok "mpvpaper уже установлен"
    elif command -v paru >/dev/null 2>&1; then
      log "Установка mpvpaper из AUR через paru…"
      paru -S --needed --noconfirm mpvpaper || warn "mpvpaper: не удалось установить — живые обои будут недоступны."
    elif command -v yay >/dev/null 2>&1; then
      log "Установка mpvpaper из AUR через yay…"
      yay -S --needed --noconfirm mpvpaper || warn "mpvpaper: не удалось установить — живые обои будут недоступны."
    else
      log "Сборка mpvpaper из AUR (git + makepkg)…"
      BUILD="$(mktemp -d)"
      trap 'rm -rf "$BUILD"' EXIT
      git clone --depth 1 https://aur.archlinux.org/mpvpaper.git "$BUILD/mpvpaper"
      ( cd "$BUILD/mpvpaper" && makepkg -si --noconfirm ) || warn "mpvpaper: сборка не удалась — живые обои будут недоступны."
      rm -rf "$BUILD"
    fi
  fi

  # seatd — бэкенд libseat для запуска driftwm с TTY без logind-сессии
  if command -v systemctl >/dev/null 2>&1 && ! systemctl is-active --quiet seatd 2>/dev/null; then
    $SUDO systemctl enable --now seatd 2>/dev/null || warn "seatd: не удалось включить (systemd недоступен?)"
  fi
  if ! id -nG "$USER" | tr ' ' '\n' | grep -qx seat; then
    $SUDO usermod -aG seat "$USER" && warn "Пользователь $USER добавлен в группу seat — нужен перезаход в сессию."
  fi
else
  log "Пакеты пропущены (--no-packages)."
fi

# -----------------------------------------------------------------------------
#  Предупреждение, если установлен driftwm не поддерживаемой версии 0.24.x
# -----------------------------------------------------------------------------
if command -v driftwm >/dev/null 2>&1; then
  DRIFTWM_VERSION="$(driftwm --version 2>/dev/null | head -n1 || true)"
  if printf '%s\n' "$DRIFTWM_VERSION" | grep -Eq '0\.24(\.|$|[^0-9])'; then
    ok "driftwm: ${DRIFTWM_VERSION} — версия 0.24.x поддерживается."
  else
    warn "ВНИМАНИЕ: driftwm не версии 0.24 (${DRIFTWM_VERSION:-версия не определена}) — конфиги driftloom рассчитаны на driftwm 0.24.x, возможны несовместимости."
  fi
fi

# -----------------------------------------------------------------------------
#  2. Конфиги и скрипты
# -----------------------------------------------------------------------------
log "Раскладываю конфиги в $DEST, скрипты в $LOCALBIN …"

write_file "${DEST}/driftwm/config.toml" 644 <<'EOF_DRIFTWM_TOML'
# ============================================================================
#  driftwm — бесконечный холст в стиле macOS
#  Проверка: driftwm --check-config
#  Ключи и значения соответствуют config.reference.toml driftwm 0.24.x
# ============================================================================

# Mod = Super. В окне поверх другого рабочего стола driftwm сам заменит его на Alt.
mod_key = "super"

focus_follows_mouse = false
focus_placement = "center"
window_placement = "auto"

# Автозапуск: верхняя Liquid Glass панель (с русской локалью для часов),
# центр уведомлений и обои из настроек (картинка swaybg или живое видео mpvpaper).
# Скрипт обоев читает ~/.config/driftwm-shell/wallpaper.conf.
autostart = [
  "LANG=ru_RU.UTF-8 waybar",
  "swaync",
  "~/.local/bin/driftwm-wallpaper.sh apply",
]

[session]
suspend_on_close = false
restore_windows = true
restore_camera = true
restore_bookmarks = true

[env]
# Приложения, запущенные driftwm, видят эти переменные.
# @HOME@ подставляется установщиком setup_drift.sh в домашний каталог.
TERMINAL = "kitty"
LAUNCHER = "@HOME@/.local/bin/driftwm-launcher"
# kitty в driftwm читает свой конфиг из ~/.config/driftwm-shell/kitty, а не из
# ~/.config/kitty — тема driftwm не попадает в KDE и наоборот.
KITTY_CONFIG_DIRECTORY = "@HOME@/.config/driftwm-shell/kitty"

# --- Изоляция от KDE/Plasma (если стоят рядом) ---
# Темы, шрифты и платформенные темы Plasma не попадают в приложения driftwm:
# GTK-приложения получают тёмную Adwaita вместо темы из kde-gtk-config,
# Qt-приложения — Fusion вместо Breeze/kde-platformtheme.
XDG_CURRENT_DESKTOP = "driftwm"
XDG_SESSION_DESKTOP = "driftwm"
XDG_MENU_PREFIX = ""
KDE_FULL_SESSION = ""
KDE_SESSION_VERSION = ""
KDE_SESSION_UID = ""
GTK_THEME = "Adwaita:dark"
QT_QPA_PLATFORMTHEME = "generic"
QT_STYLE_OVERRIDE = "Fusion"

# ---------------------------------------------------------------------------
# Холст: бесконечный, с якорями-«столами» по углам и в центре.
# ---------------------------------------------------------------------------
[canvas]
size = "infinite"
void = false

[navigation]
home = [0, 0]
# Пять опорных точек: центр + четыре угла виртуальных «столов».
# Их показывают Overview (zoom-to-fit) и focus-nearest.
anchors = [[0, 0], [-1750, 1750], [1750, 1750], [1750, -1750], [-1750, -1750]]
trackpad_speed = 1.5
mouse_speed = 1.0
drift = 0.65              # инерция после свайпа/броска (0 — выкл., 1 — максимум)
camera_speed = 0.18       # плавность полёта камеры (меньше — мягче)
nudge_step = 24
resize_step = 24
pan_step = 120.0
auto_navigate_on_close = true
auto_navigate_on_click = false

[navigation.bookmarks]
# Закладки-«столы» (canvas px, Y вверх). Кнопки 1–4 есть в верхней панели.
"1" = [-1750, 1750]
"2" = [1750, 1750]
"3" = [1750, -1750]
"4" = [-1750, -1750]

[navigation.edge_pan]
zone = 90.0
speed_min = 4.0
speed_max = 10.0
cursor_pan = false
cursor_zone = 20.0
latency_ms = 120

[zoom]
min = "fit"
max = 4.0
step = 1.12               # шаг зума с клавиатуры (1.12 = +12%)
trackpad_speed = 1.1
mouse_speed = 1.5         # колесо мыши над холстом
fit_padding = 96.0
reset_on_new_window = false
reset_on_activation = true
interact_min = 0.5

[snap]
enabled = true
gap = 16.0                # зазор между примагниченными окнами
outer_gap = 16.0          # зазор до края экрана и панели
distance = 28.0
break_force = 36.0
corners = true
centers = false

# ---------------------------------------------------------------------------
# Окна в стиле macOS: крупные скругления, тонкая светлая рамка, тень,
# полупрозрачность и размытие фона.
# ---------------------------------------------------------------------------
[decorations]
bg_color = "#1b1d2e"          # фон собственной полосы заголовка driftwm
fg_color = "#eef1fb"
corner_radius = 22            # Liquid Glass: крупные скругления
shadow = true
title_bar_height = 34
font = "Inter"
font_size = 12
font_weight = "semibold"
title_align = "center"
default_mode = "client"       # терминалы скрывают заголовок правилом ниже
border_width = 1
border_color = "#ffffff1c"          # неактивное окно: тонкая светлая кромка
border_color_focused = "#ffffff4d"  # активное окно: глянцевый кант
opacity = 0.87
opacity_focused = 0.94
blur = true

[effects]
blur_radius = 5
blur_strength = 1.35
animate_blur_fps = 20
animation_speed = 0.32
animation_scale = 0.95

# ---------------------------------------------------------------------------
# Фон: его рисует программа обоев (swaybg — картинка, mpvpaper — видео),
# сам driftwm фон не рисует (type = "none"). Скрипт обоев — ~/.local/bin/driftwm-wallpaper.sh.
# Чистый фон без сетки и точек.
# ---------------------------------------------------------------------------
[background]
type = "none"

# Виртуальный монитор QEMU с virtio-vga-gl: EDID отдаёт 640x480 первым
# режимом, поэтому задаём 1920x1080@60 явно. На реальном железе имя монитора
# другое — посмотрите `driftwm msg state` → outputs[].name и поправьте.
[[outputs]]
name = "Virtual-1"
mode = "1920x1080@60"
scale = 1.0

[cursor]
theme = "Adwaita"
size = 24

[input.keyboard]
layout = "us,ru"
repeat_rate = 25
repeat_delay = 200
layout_independent = true   # Super-хоткеи работают и в русской раскладке
num_lock = true
caps_lock = false

[input.trackpad]
tap_to_click = true
natural_scroll = true
tap_and_drag = true
accel_speed = 0.0
accel_profile = "adaptive"
disable_while_typing = true
enable = true

[input.mouse]
accel_speed = 0.0
accel_profile = "flat"
natural_scroll = false
left_handed = false

[xwayland]
enabled = true
path = "xwayland-satellite"

# ---------------------------------------------------------------------------
# Горячие клавиши (дополняют и переопределяют стандартные)
# ---------------------------------------------------------------------------
[keybindings]
# --- Программы (Spotlight и терминал как в macOS) ---
"mod+space" = "exec @HOME@/.local/bin/driftwm-launcher"   # Spotlight (свой лаунчер driftwm-launcher)
"mod+d" = "exec @HOME@/.local/bin/driftwm-launcher"       # дубль для привычки
"mod+return" = "exec kitty"         # терминал
"mod+shift+r" = "reload-config"     # перечитать config.toml
# --- Раскладка: тап Alt+Shift ---
"alt+shift" = "switch-layout next"
# --- Панорамирование холста: Super+Alt+стрелки (плавный pan-viewport) ---
"mod+alt+up" = "pan-viewport up"
"mod+alt+down" = "pan-viewport down"
"mod+alt+left" = "pan-viewport left"
"mod+alt+right" = "pan-viewport right"
# --- Зум: Super+= / Super+- / Super+0 (в конфиге по умолчанию уже есть) ---
# --- Обзор: Super+W (zoom-to-fit), Super+Shift+W (кластер окна) ---
# --- Центр/дом: Super+A (home-toggle), Super+C (center-window) ---
# --- Закладки: Super+1..4 (перейти), Super+Shift+1..4 (сохранить) ---
# --- Скриншот области в буфер обмена (как Cmd+Shift+4) ---
"mod+shift+s" = "spawn grim -g \"$(slurp -d)\" - | wl-copy"

# ---------------------------------------------------------------------------
# Правила окон: «стеклянные» терминалы без заголовка
# ---------------------------------------------------------------------------
[[window_rules]]
app_id = "kitty"
decoration = "minimal"
opacity = 0.82
blur = true
corner_radius = 22
border_width = 1
border_color = "#ffffff1a"
border_color_focused = "#ffffff4d"
shadow = true

[[window_rules]]
app_id = "foot"
decoration = "minimal"
opacity = 0.84
blur = true
corner_radius = 22
border_width = 1
border_color = "#ffffff1a"
border_color_focused = "#ffffff45"
shadow = true

[[window_rules]]
app_id = "driftwm-settings"
decoration = "minimal"
opacity = 0.92
blur = true
corner_radius = 22
border_width = 1
border_color = "#ffffff1a"
border_color_focused = "#ffffff4d"
shadow = true
size = [1140, 760]
EOF_DRIFTWM_TOML

write_file "${DEST}/waybar/config.jsonc" 644 <<'EOF_WAYBAR_CONFIG'
// Waybar — liquid-glass панель в духе референса (капсулы, тёмное стекло).
// Слева — ✦ + активное окно + остальные открытые окна + статистика;
// в центре — навигация по холсту driftwm (координаты/зум, домой 0,0, закладки 1–4);
// справа — часы, скриншот, обои, уведомления, погода, сеть/Wi-Fi, Bluetooth,
// трей, раскладка, настройки.
// Зависимости: driftwm, jq, fuzzel, kitty, nmcli (NetworkManager), bluetoothctl (bluez),
// mpvpaper/swaybg, grim/slurp/wl-copy, curl, zenity, JetBrainsMono Nerd Font, Inter.
{
  "layer": "top",
  "position": "top",
  "height": 40,
  "spacing": 2,
  "margin-top": 8,
  "margin-left": 12,
  "margin-right": 12,

  // Вся панель — одна компактная центрированная строка: при скрытии любого модуля
  // капсулы сдвигаются без пустых «дырок» между группами.
  "modules-left": [],
  "modules-center": [
    "custom/launcher", "custom/win-1", "custom/win-2", "custom/win-3", "custom/win-more", "custom/stats",
    "group/center-nav",
    "custom/clock", "custom/screenshot", "custom/wallpaper", "custom/dnd", "custom/weather",
    "network", "custom/bluetooth", "tray", "custom/layout", "custom/music", "custom/settings"
  ],
  "modules-right": [],

  // Центральная навигация по холсту — одна капсула-группа.
  "group/center-nav": {
    "orientation": "horizontal",
    "modules": ["custom/canvas", "custom/home", "custom/bookmark-1", "custom/bookmark-2", "custom/bookmark-3", "custom/bookmark-4"]
  },

  // ---------------------------------------------------------------- слева
  "custom/launcher": {
    "format": "✦",
    "tooltip": true,
    "tooltip-format": "Лаунчер · Super+Space",
    "on-click": "$HOME/.local/bin/driftwm-launcher"
  },

  // Слот 1 — активное окно (app + заголовок), слоты 2–3 — ещё два окна;
  // остальные (если есть) прячутся за стрелкой custom/win-more.
  "custom/win-1": {
    "exec": "$HOME/.config/waybar/scripts/driftwm-windows.sh 1",
    "return-type": "json",
    "hide-empty-text": true,
    "on-click": "$HOME/.config/waybar/scripts/driftwm-win-action.sh focus 1",
    "on-click-right": "$HOME/.config/waybar/scripts/driftwm-win-action.sh close 1",
    "on-click-middle": "$HOME/.config/waybar/scripts/driftwm-win-action.sh suspend 1"
  },
  "custom/win-2": {
    "exec": "$HOME/.config/waybar/scripts/driftwm-windows.sh 2",
    "return-type": "json",
    "hide-empty-text": true,
    "on-click": "$HOME/.config/waybar/scripts/driftwm-win-action.sh focus 2",
    "on-click-right": "$HOME/.config/waybar/scripts/driftwm-win-action.sh close 2",
    "on-click-middle": "$HOME/.config/waybar/scripts/driftwm-win-action.sh suspend 2"
  },
  "custom/win-3": {
    "exec": "$HOME/.config/waybar/scripts/driftwm-windows.sh 3",
    "return-type": "json",
    "hide-empty-text": true,
    "on-click": "$HOME/.config/waybar/scripts/driftwm-win-action.sh focus 3",
    "on-click-right": "$HOME/.config/waybar/scripts/driftwm-win-action.sh close 3",
    "on-click-middle": "$HOME/.config/waybar/scripts/driftwm-win-action.sh suspend 3"
  },
  // Стрелка «ещё окна»: если окон больше 3 (активное + 2), появляется капсула «›».
  // Клик открывает меню невместившихся окон; пока меню открыто, стрелка повёрнута «‹».
  "custom/win-more": {
    "exec": "$HOME/.config/waybar/scripts/driftwm-win-more.sh",
    "return-type": "json",
    "hide-empty-text": true,
    "tooltip": true,
    "on-click": "$HOME/.config/waybar/scripts/driftwm-win-menu.sh"
  },

  "custom/stats": {
    "exec": "$HOME/.config/waybar/scripts/driftwm-stats.sh",
    "interval": 2000,
    "return-type": "json",
    "on-click": "$HOME/.local/bin/driftwm-settings-app"
  },

  // ---------------------------------------------------------------- центр: холст
  "custom/canvas": {
    "exec": "$HOME/.config/waybar/scripts/driftwm-canvas.sh",
    "return-type": "json",
    "on-click": "driftwm msg action zoom-to-fit",
    "on-click-right": "driftwm msg zoom 1",
    "on-click-middle": "driftwm msg camera 0 0",
    "on-scroll-up": "driftwm msg action zoom-in",
    "on-scroll-down": "driftwm msg action zoom-out"
  },
  "custom/home": {
    "format": "⌂ 0,0",
    "tooltip": true,
    "tooltip-format": "Вернуться в центр холста (0, 0)\nПКМ — home-toggle (туда и обратно)",
    "on-click": "driftwm msg camera 0 0",
    "on-click-right": "driftwm msg action home-toggle"
  },
  "custom/bookmark-1": {
    "exec": "$HOME/.config/waybar/scripts/driftwm-bookmark.sh 1",
    "interval": 2000,
    "return-type": "json",
    "on-click": "driftwm msg action go-to-bookmark 1",
    "on-click-right": "driftwm msg action set-bookmark 1"
  },
  "custom/bookmark-2": {
    "exec": "$HOME/.config/waybar/scripts/driftwm-bookmark.sh 2",
    "interval": 2000,
    "return-type": "json",
    "on-click": "driftwm msg action go-to-bookmark 2",
    "on-click-right": "driftwm msg action set-bookmark 2"
  },
  "custom/bookmark-3": {
    "exec": "$HOME/.config/waybar/scripts/driftwm-bookmark.sh 3",
    "interval": 2000,
    "return-type": "json",
    "on-click": "driftwm msg action go-to-bookmark 3",
    "on-click-right": "driftwm msg action set-bookmark 3"
  },
  "custom/bookmark-4": {
    "exec": "$HOME/.config/waybar/scripts/driftwm-bookmark.sh 4",
    "interval": 2000,
    "return-type": "json",
    "on-click": "driftwm msg action go-to-bookmark 4",
    "on-click-right": "driftwm msg action set-bookmark 4"
  },

  // ---------------------------------------------------------------- справа
  "custom/clock": {
    "exec": "$HOME/.config/waybar/scripts/driftwm-clock.sh",
    "interval": 10,
    "return-type": "json"
  },

  "custom/screenshot": {
    "format": "󰄀",
    "tooltip": true,
    "tooltip-format": "Скриншот области в буфер (slurp + grim)\nПКМ — весь экран\nSuper+Shift+S — то же с клавиатуры",
    "on-click": "$HOME/.local/bin/driftwm-screenshot.sh region",
    "on-click-right": "$HOME/.local/bin/driftwm-screenshot.sh full"
  },

  "custom/wallpaper": {
    "format": "󰋩",
    "tooltip": true,
    "tooltip-format": "Обои: картинка или живое видео (mp4/webm)\nЛКМ — выбрать",
    "on-click": "$HOME/.local/bin/driftwm-wallpaper.sh menu"
  },

  "custom/dnd": {
    "exec": "$HOME/.config/waybar/scripts/driftwm-dnd.sh",
    "interval": 1500,
    "return-type": "json",
    "on-click": "swaync-client -d -sw"
  },

  "custom/weather": {
    "exec": "$HOME/.config/waybar/scripts/driftwm-weather.sh",
    "interval": 300,
    "return-type": "json"
  },

  // Значок мелодии: ЛКМ открывает компактный плеер под капсулой.
  "custom/music": {
    "exec": "$HOME/.config/waybar/scripts/driftwm-music-status.py",
    "return-type": "json",
    "tooltip": true,
    "on-click": "$HOME/.config/waybar/scripts/driftwm-music-panel.sh"
  },

  "network": {
    "format-wifi": "󰤨  {essid}",
    "format-ethernet": "󰈀  {ifname}",
    "format-linked": "󰈀  {ifname}",
    "format-disconnected": "󰤭  offline",
    "tooltip-format-wifi": "{essid}\nСигнал: {signalStrength}%\nIP: {ipaddr}\nЛКМ — меню Wi-Fi",
    "tooltip-format-ethernet": "{ifname}\nIP: {ipaddr}\nЛКМ — меню Wi-Fi и сетей",
    "tooltip-format-disconnected": "Нет сети\nЛКМ — меню Wi-Fi",
    "on-click": "$HOME/.local/bin/driftwm-wifi.sh menu",
    "on-click-right": "$HOME/.local/bin/driftwm-wifi.sh toggle"
  },

  "custom/bluetooth": {
    "exec": "$HOME/.local/bin/driftwm-bluetooth.sh waybar",
    "interval": 3000,
    "return-type": "json",
    "on-click": "$HOME/.local/bin/driftwm-bluetooth.sh menu",
    "on-click-right": "$HOME/.local/bin/driftwm-bluetooth.sh toggle"
  },

  "tray": {
    "icon-size": 15,
    "spacing": 8
  },

  "custom/layout": {
    "exec": "driftwm msg layout --short",
    "interval": 1,
    "format": "{}",
    "tooltip": true,
    "tooltip-format": "Раскладка клавиатуры\nЛКМ — переключить (Alt+Shift)",
    "on-click": "driftwm msg action switch-layout next"
  },

  "custom/settings": {
    "format": "󰒓",
    "tooltip": true,
    "tooltip-format": "Настройки системы (окно): внешний вид, обои, экран (разрешение/Гц), Wi-Fi, Bluetooth, звук, уведомления",
    "on-click": "$HOME/.local/bin/driftwm-settings-app"
  }
}
EOF_WAYBAR_CONFIG

write_file "${DEST}/waybar/style.css" 644 <<'EOF_WAYBAR_CSS'
/* ==========================================================================
   Waybar — Liquid Glass для driftwm
   Капсулы-«острова» из жидкого стекла: полупрозрачная тёмная база, глянцевый
   блик сверху, тонкая светлая кромка, мягкая тень. Слева — окна и статистика,
   в центре — навигация по холсту, справа — системные модули.
   ========================================================================== */

* {
  font-family: "Inter", "JetBrainsMono Nerd Font", "Symbols Nerd Font", sans-serif;
  font-size: 12.5px;
  font-weight: 600;
  color: #f2f4ff;
  padding: 0;
  margin: 0;
  border: none;
  border-radius: 0;
  min-height: 0;
  text-shadow: 0 1px 2px rgba(0, 4, 18, 0.45);
}

window#waybar {
  background: transparent;
  color: #f2f4ff;
}

.modules-left,
#group-center-nav,
.modules-right {
  background: transparent;
  padding: 0;
  margin: 0;
}

/* ---------- Жидкое стекло: общий стиль капсулы -------------------------- */
#custom-launcher,
#custom-win-1,
#custom-win-2,
#custom-win-3,
#custom-win-more,
#custom-stats,
.modules-center,
#custom-clock,
#custom-screenshot,
#custom-wallpaper,
#custom-dnd,
#custom-weather,
#custom-music,
#network,
#custom-bluetooth,
#tray,
#custom-layout,
#custom-settings {
  background-color: rgba(18, 20, 36, 0.42);
  background-image: linear-gradient(180deg,
      rgba(255, 255, 255, 0.26) 0%,
      rgba(255, 255, 255, 0.09) 38%,
      rgba(255, 255, 255, 0.02) 60%,
      rgba(120, 160, 255, 0.12) 100%);
  border: 1px solid rgba(255, 255, 255, 0.26);
  border-radius: 999px;
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.52),
              inset 0 -1px 0 rgba(255, 255, 255, 0.08),
              inset 0 0 14px rgba(255, 255, 255, 0.05),
              0 8px 22px rgba(0, 0, 0, 0.38);
  padding: 0 12px;
  margin: 4px 3px;
  min-height: 30px;
}

/* ---------- Слева: лаунчер и окна --------------------------------------- */
#custom-launcher {
  font-size: 14px;
  padding: 0 11px;
  color: #ffffff;
}
#custom-launcher:hover {
  background-color: rgba(255, 255, 255, 0.20);
}

#custom-win-1 {
  padding: 0 14px;
  color: #ffffff;
}
#custom-win-1.focused {
  border-color: rgba(255, 255, 255, 0.38);
  background-color: rgba(30, 34, 58, 0.50);
}
#custom-win-2,
#custom-win-3 {
  padding: 0 11px;
  font-size: 11.5px;
  color: #d5dcf6;
}
#custom-win-more {
  padding: 0 10px;
  font-size: 15px;
  font-weight: 700;
  color: #d5dcf6;
}
#custom-win-1:hover,
#custom-win-2:hover,
#custom-win-3:hover,
#custom-win-more:hover {
  background-color: rgba(255, 255, 255, 0.20);
  color: #ffffff;
}
#custom-win-more.open {
  background-color: rgba(255, 255, 255, 0.18);
  border-color: rgba(255, 255, 255, 0.40);
  color: #ffffff;
}

/* ---------- Статистика: CPU / RAM / температура (или диск) -------------- */
#custom-stats {
  font-family: "JetBrainsMono Nerd Font", monospace;
  font-size: 11.5px;
  letter-spacing: 0.1px;
  padding: 0 13px;
  color: #e4e9ff;
  text-shadow: none;
}
#custom-stats:hover {
  background-color: rgba(255, 255, 255, 0.20);
}

/* ---------- Центр: навигация по холсту driftwm -------------------------- */
#group-center-nav {
  padding: 0 5px;
}

#custom-canvas,
#custom-home,
#custom-bookmark-1,
#custom-bookmark-2,
#custom-bookmark-3,
#custom-bookmark-4 {
  background: transparent;
  border: none;
  box-shadow: none;
  border-radius: 999px;
  margin: 2px 1px;
  padding: 0 10px;
  min-height: 26px;
  text-shadow: none;
}

#custom-canvas {
  font-family: "JetBrainsMono Nerd Font", monospace;
  font-size: 11px;
  font-weight: 600;
  letter-spacing: 0.1px;
  color: #e6ebff;
  padding: 0 12px;
}
#custom-canvas:hover,
#custom-home:hover {
  background-color: rgba(255, 255, 255, 0.16);
  color: #ffffff;
}
#custom-canvas.overview {
  background-color: rgba(137, 180, 250, 0.28);
  color: #eaf1ff;
}
#custom-canvas.offline {
  color: #9aa3bf;
}

#custom-home {
  font-family: "JetBrainsMono Nerd Font", "Inter", monospace;
  font-size: 11.5px;
  color: #bec6e4;
  padding: 0 11px;
}

#custom-bookmark-1,
#custom-bookmark-2,
#custom-bookmark-3,
#custom-bookmark-4 {
  font-family: "JetBrainsMono Nerd Font", monospace;
  font-size: 11px;
  font-weight: 700;
  min-width: 20px;
  padding: 0 9px;
  color: #a7b0cf;
}
#custom-bookmark-1:hover,
#custom-bookmark-2:hover,
#custom-bookmark-3:hover,
#custom-bookmark-4:hover {
  background-color: rgba(255, 255, 255, 0.16);
  color: #ffffff;
}
#custom-bookmark-1.active,
#custom-bookmark-2.active,
#custom-bookmark-3.active,
#custom-bookmark-4.active {
  background-color: rgba(137, 180, 250, 0.92);
  color: #0d1022;
  text-shadow: none;
}
#custom-bookmark-1.offline,
#custom-bookmark-2.offline,
#custom-bookmark-3.offline,
#custom-bookmark-4.offline {
  color: #8a93b2;
}

/* ---------- Справа: часы, действия, погода, медиа, сеть --------------- */
#custom-clock {
  font-size: 12.5px;
  font-weight: 700;
  letter-spacing: 0.2px;
  padding: 0 14px;
  color: #ffffff;
}
#custom-clock:hover {
  background-color: rgba(255, 255, 255, 0.20);
}

#custom-screenshot,
#custom-wallpaper,
#custom-dnd,
#custom-settings,
#custom-layout {
  font-family: "JetBrainsMono Nerd Font", monospace;
  font-size: 13px;
  padding: 0 11px;
}
#custom-wallpaper,
#custom-settings {
  font-size: 13.5px;
}
#custom-screenshot:hover,
#custom-wallpaper:hover,
#custom-dnd:hover,
#custom-settings:hover,
#custom-layout:hover {
  background-color: rgba(255, 255, 255, 0.20);
}
#custom-dnd.dnd {
  color: #ff9db0;
  border-color: rgba(255, 157, 176, 0.5);
  background-color: rgba(255, 143, 163, 0.14);
}
#custom-dnd.on {
  color: #dfe6ff;
}

#custom-weather {
  font-size: 12.5px;
  padding: 0 14px;
  color: #eef3ff;
}
#custom-weather.off {
  color: #9aa3bf;
}

#custom-music {
  font-family: "JetBrainsMono Nerd Font", "Symbols Nerd Font";
  font-size: 14px;
  padding: 0 11px;
  color: #eef3ff;
}
#custom-music.playing {
  color: #a6e3a1;
  border-color: rgba(255, 255, 255, 0.34);
}
#custom-music.paused {
  color: #aeb8d8;
}
#custom-music.stopped {
  color: #9aa3bf;
}
#custom-music:hover {
  background-color: rgba(255, 255, 255, 0.20);
  color: #ffffff;
}

#network,
#custom-bluetooth {
  font-size: 12.5px;
  padding: 0 12px;
  color: #e9eeff;
}
#network:hover,
#custom-bluetooth:hover {
  background-color: rgba(255, 255, 255, 0.20);
}
#network.disconnected,
#custom-bluetooth.off {
  color: #9aa3bf;
}
#custom-bluetooth.connected {
  color: #bfe7ff;
  border-color: rgba(150, 210, 255, 0.45);
}

#tray {
  padding: 0 9px;
  min-width: 0;
}
#tray > .passive {
  -gtk-icon-effect: dim;
}
#tray > .needs-attention {
  -gtk-icon-effect: highlight;
}

#custom-layout {
  font-size: 10px;
  font-weight: 700;
  letter-spacing: 0.5px;
  padding: 0 10px;
  color: #cdd5f2;
}

/* ---------- Подсказки -------------------------------------------------- */
tooltip {
  background-color: rgba(16, 18, 32, 0.95);
  background-image: linear-gradient(180deg, rgba(255, 255, 255, 0.14) 0%, rgba(255, 255, 255, 0.02) 45%, rgba(120, 160, 255, 0.08) 100%);
  border: 1px solid rgba(255, 255, 255, 0.24);
  border-radius: 16px;
  box-shadow: 0 12px 32px rgba(0, 0, 0, 0.55);
}
tooltip label {
  padding: 8px 10px;
  color: #eef1fb;
  font-size: 12px;
  font-weight: 500;
  text-shadow: none;
}
EOF_WAYBAR_CSS

write_file "${DEST}/waybar/scripts/driftwm-canvas.sh" 755 <<'EOF_WAYBAR_CANVAS'
#!/usr/bin/env bash
# Waybar: живой статус холста driftwm — координаты камеры, зум, фокус.
# Строки JSON читаются waybar непрерывно (return-type: json, без interval).
set -u

emit() {
  jq -nc --arg text "$1" --arg tooltip "$2" --arg class "$3" \
    '{text: $text, tooltip: $tooltip, class: $class}'
}

while :; do
  if ! driftwm msg --json state >/dev/null 2>&1; then
    emit "◎ driftwm…" "driftwm не запущен" "offline"
    sleep 5
    continue
  fi

  # subscribe печатает состояние на каждое изменение (и каждый кадр при движении).
  driftwm msg --json subscribe 2>/dev/null | jq -c --unbuffered '
    .State as $s
    | ([ $s.windows[]? | select(.is_focused) ][0]) as $w
    | {
        text: ("◎ "
               + (($s.camera[0] | round | tostring)) + ", "
               + (($s.camera[1] | round | tostring))
               + "  ·  " + (($s.zoom * 100 | round | tostring)) + "%"),
        tooltip: (
          "Холст driftwm\n"
          + "Камера: \($s.camera[0] | round), \($s.camera[1] | round)\n"
          + "Зум: \($s.zoom * 100 | round)%\n"
          + "Окон: \($s.windows | length)\n"
          + (if $w then "Фокус: \($w.app_id // "?") — \($w.title // "")\n"
             else "Фокус: —\n" end)
          + "Раскладка: \($s.layout // $s.layout_short // "—")\n\n"
          + "ЛКМ — обзор (zoom-to-fit) · ПКМ — 100%\n"
          + "Колесо — зум · СКМ — в центр (0, 0)"
        ),
        class: (if $s.zoom < 0.999 then "overview" else "normal" end)
      }'
  sleep 1
done
EOF_WAYBAR_CANVAS

write_file "${DEST}/waybar/scripts/driftwm-bookmark.sh" 755 <<'EOF_WAYBAR_BOOKMARK'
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
EOF_WAYBAR_BOOKMARK

write_file "${DEST}/waybar/scripts/driftwm-windows.sh" 755 <<'EOF_WAYBAR_WINDOWS'
#!/usr/bin/env bash
# driftwm-windows.sh — обёртка для Waybar: запускает Python-модуль окон driftloom.
set -u
DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
exec python3 "$DIR/driftwm-windows.py" "$@"
EOF_WAYBAR_WINDOWS

write_file "${DEST}/waybar/scripts/driftwm-windows.py" 755 <<'EOF_WAYBAR_WINDOWS_PY'
#!/usr/bin/env python3
# driftwm-windows.py — Waybar: слот открытого окна driftwm.
# $1 = 1..3: слот 1 — активное окно (app + заголовок), 2..3 — остальные окна.
# Печатает JSON-строки непрерывно через `driftwm msg --json subscribe`.
import json
import subprocess
import sys

from driftwm_windows_lib import (
    get_state,
    slot_payload,
    visible_window_slots,
    window_index_for_slot,
)


def emit(obj):
    print(json.dumps(obj, ensure_ascii=False, separators=(",", ":")), flush=True)


def main():
    slot = int(sys.argv[1]) if len(sys.argv) > 1 else 1

    state = get_state()
    if state is None:
        emit({"text": "", "tooltip": "", "class": "empty"})
        return

    last = None

    def handle(st):
        nonlocal last
        wins = (st or {}).get("windows") or []
        idx = window_index_for_slot(slot)
        win = wins[idx] if idx is not None and 0 <= idx < len(wins) else None
        payload = slot_payload(slot, win)
        line = json.dumps(payload, ensure_ascii=False, separators=(",", ":"))
        if line != last:
            print(line, flush=True)
            last = line

    handle(state)

    try:
        proc = subprocess.Popen(
            ["driftwm", "msg", "--json", "subscribe"],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            bufsize=1,
        )
    except Exception:
        return

    decoder = json.JSONDecoder()
    buf = ""
    try:
        while True:
            chunk = proc.stdout.read(4096)
            if not chunk:
                break
            buf += chunk
            while True:
                buf = buf.lstrip()
                if not buf:
                    break
                try:
                    data, end = decoder.raw_decode(buf)
                except json.JSONDecodeError:
                    break
                buf = buf[end:]
                st = (data.get("Ok") or {}).get("State")
                if st is not None:
                    handle(st)
    except KeyboardInterrupt:
        pass
    finally:
        try:
            proc.terminate()
        except Exception:
            pass


if __name__ == "__main__":
    main()
EOF_WAYBAR_WINDOWS_PY

write_file "${DEST}/waybar/scripts/driftwm_windows_lib.py" 644 <<'EOF_WAYBAR_WINDOWS_LIB'
#!/usr/bin/env python3
# driftwm_windows_lib.py — общие функции оконных модулей панели driftloom.
# Используется driftwm-windows.py (капсулы окон) и driftwm-win-panel.py
# (выпадающая панель невместившихся окон).
import functools
import json
import os
import subprocess

import cairo
import gi

gi.require_version("Pango", "1.0")
gi.require_version("PangoCairo", "1.0")
from gi.repository import Pango, PangoCairo  # noqa: E402

VISIBLE = max(1, int(os.environ.get("DRIFTWM_WAYBAR_VISIBLE", "3") or "3"))

APPEARANCE_PATH = os.path.join(
    os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"),
    "driftwm-shell",
    "appearance.json",
)
DESIGN_IDS = ("liquid-glass", "material-you", "apple-aqua", "monochrome")
DEFAULT_ACCENT = "#a6e3a1"

FONT = "Inter, JetBrainsMono Nerd Font, Symbols Nerd Font"
MONO = "JetBrainsMono Nerd Font"

# Максимальная ширина текста (без padding/border) в пикселях:
# win-1 <= 245 px (245 - 28 - 2), win-2/3 <= 95 px (95 - 22 - 2).
# Это гарантирует, что левый блок из 3 окон + стрелка + статистики
# никогда не наезжает на центральную капсулу навигации.
WIN1_MAX_TEXT = 215
WIN23_MAX_TEXT = 71

APP_ICONS = {
    "kitty": "󰄛",
    "foot": "󰞷",
    "firefox": "󰈹",
    "librewolf": "󰈹",
    "chromium": "󰊯",
    "google-chrome": "󰊯",
    "fuzzel": "󰀵",
    "org.gnome.Nautilus": "󰉋",
    "mpv": "󰕧",
    "swaync": "󰂚",
}

APP_NAMES = {
    "org.telegram.desktop": "Telegram",
    "org.gnome.Nautilus": "Файлы",
    "google-chrome": "Chrome",
    "chromium": "Chromium",
    "librewolf": "LibreWolf",
    "org.gnome.Terminal": "Терминал",
    "org.kde.dolphin": "Dolphin",
    "org.kde.konsole": "Konsole",
}

# Хвостовой сдвиг: компенсирует округление/антиалиасинг GTK-лейблов Waybar.
ARROW_X_OFFSET = 3
ROW_X_OFFSET = 0

_SCRIPTS_DIR = os.path.dirname(os.path.abspath(__file__))

_surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, 1, 1)
_cr = cairo.Context(_surface)
_layout = PangoCairo.create_layout(_cr)


@functools.lru_cache(maxsize=1024)
def measure(text, px=12.5, weight=int(Pango.Weight.SEMIBOLD), family=FONT):
    """Ширина текста в пикселях так же, как её рисует Pango/Waybar."""
    fd = Pango.FontDescription()
    fd.set_family(family)
    fd.set_absolute_size(px * Pango.SCALE)
    fd.set_weight(Pango.Weight(weight))
    _layout.set_font_description(fd)
    _layout.set_text(text, -1)
    return _layout.get_pixel_extents()[1].width


def clip_text(text, max_px, px=12.5, weight=int(Pango.Weight.SEMIBOLD), family=FONT):
    """Обрезает текст по пиксельной ширине, добавляя «…» если не помещается."""
    if max_px <= 0:
        return ""
    if measure(text, px, weight, family) <= max_px:
        return text
    ell = "…"
    ell_w = measure(ell, px, weight, family)
    if max_px < ell_w:
        return ""
    lo, hi = 0, len(text)
    best = ""
    while lo <= hi:
        mid = (lo + hi) // 2
        cand = text[:mid].rstrip() + ell
        if measure(cand, px, weight, family) <= max_px:
            best = cand
            lo = mid + 1
        else:
            hi = mid - 1
    return best


def fit_after_prefix(prefix, value, max_px, px=12.5, weight=int(Pango.Weight.SEMIBOLD), family=FONT):
    """Собирает prefix + value, обрезая value по «…», чтобы всё уложилось в max_px."""
    if not value:
        return prefix
    full = prefix + value
    if measure(full, px, weight, family) <= max_px:
        return full
    if max_px <= 0:
        return prefix
    ell = "…"
    lo, hi = 0, len(value)
    best = ""
    while lo <= hi:
        mid = (lo + hi) // 2
        cand = prefix + value[:mid].rstrip() + ell
        if measure(cand, px, weight, family) <= max_px:
            best = cand
            lo = mid + 1
        else:
            hi = mid - 1
    return best or prefix


def clean_text(value):
    return " ".join((value or "").split())


def app_display(app_id):
    raw = (app_id or "").strip()
    if not raw:
        return "window"
    if raw in APP_NAMES:
        return APP_NAMES[raw]
    return raw


def app_icon(app_id):
    return APP_ICONS.get((app_id or "").strip(), "󰣆")


def _hex_rgb(value):
    h = (value or "").lstrip("#")
    if len(h) == 3:
        h = "".join(c * 2 for c in h)
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


def _rgba(value, alpha):
    r, g, b = _hex_rgb(value)
    return f"rgba({r}, {g}, {b}, {alpha})"


def _mix(c1, c2, ratio):
    r1, g1, b1 = _hex_rgb(c1)
    r2, g2, b2 = _hex_rgb(c2)
    r = round(r1 * (1 - ratio) + r2 * ratio)
    g = round(g1 * (1 - ratio) + g2 * ratio)
    b = round(b1 * (1 - ratio) + b2 * ratio)
    return f"#{max(0, min(255, r)):02x}{max(0, min(255, g)):02x}{max(0, min(255, b)):02x}"


def load_appearance():
    a = {
        "design": "liquid-glass",
        "accent": DEFAULT_ACCENT,
        "glass_alpha": 0.95,
        "bar_radius": 999,
        "hidden_modules": [],
    }
    try:
        with open(APPEARANCE_PATH, encoding="utf-8") as fh:
            data = json.load(fh)
        if isinstance(data, dict):
            for k in a:
                if k in data:
                    a[k] = data[k]
    except Exception:
        pass
    if a.get("design") not in DESIGN_IDS:
        a["design"] = "liquid-glass"
    accent = a.get("accent")
    if not (isinstance(accent, str) and len(accent) == 7 and accent.startswith("#")):
        a["accent"] = DEFAULT_ACCENT
    try:
        a["bar_radius"] = max(0, min(999, int(a.get("bar_radius", 999))))
    except Exception:
        a["bar_radius"] = 999
    hm = a.get("hidden_modules")
    a["hidden_modules"] = sorted({m for m in hm if isinstance(m, str)}) if isinstance(hm, list) else []
    return a


def hidden_modules():
    return set(load_appearance().get("hidden_modules") or [])


def visible_window_slots():
    hidden = hidden_modules()
    return [n for n in (1, 2, 3) if f"custom/win-{n}" not in hidden]


def visible_slot_count():
    return len(visible_window_slots())


def window_index_for_slot(slot):
    """Индекс окна (0-based) для слота win-N с учётом скрытых модулей."""
    slots = visible_window_slots()
    if slot not in slots:
        return None
    return slots.index(slot)


def panel_tokens():
    """Цвета и форма всплывающих панелей под текущий дизайн и настройки."""
    a = load_appearance()
    design = a["design"]
    eff = "#e6e8ee" if design == "monochrome" else a["accent"]
    bar_radius = int(a.get("bar_radius", 999))
    if bar_radius == 0:
        radius = 0
    elif bar_radius < 999:
        radius = max(0, min(32, bar_radius))
    else:
        radius = {
            "liquid-glass": 22,
            "material-you": 28,
            "apple-aqua": 22,
            "monochrome": 16,
        }.get(design, 22)

    t = {
        "design": design,
        "accent": eff,
        "accent_a28": _rgba(eff, 0.28),
        "accent_a92": _rgba(eff, 0.92),
        "accent_soft": _rgba(eff, 0.22),
        "hover_bg": "rgba(255, 255, 255, 0.12)",
        "selected_bg": _rgba(eff, 0.28),
        "badge_bg": _rgba(eff, 0.28),
        "text": "#f2f4ff",
        "text_dim": "#b7c0dd",
        "panel_radius": radius,
    }
    if design == "material-you":
        surface = _mix("#121424", eff, 0.16)
        t.update(
            panel_bg=_rgba(surface, 0.96),
            panel_image="none",
            panel_border=f"1px solid {_rgba(eff, 0.32)}",
            panel_shadow="0 10px 30px rgba(0, 0, 0, 0.42), inset 0 1px 0 rgba(255, 255, 255, 0.05)",
            hover_bg=_rgba(eff, 0.16),
        )
    elif design == "apple-aqua":
        surface = _mix("#0b2a45", eff, 0.12)
        t.update(
            panel_bg=_rgba(surface, 0.95),
            panel_image=(
                "linear-gradient(180deg,\n"
                "      rgba(255, 255, 255, 0.48) 0%,\n"
                "      rgba(255, 255, 255, 0.16) 40%,\n"
                "      rgba(255, 255, 255, 0.04) 54%,\n"
                "      rgba(190, 230, 255, 0.16) 100%)"
            ),
            panel_border="1px solid rgba(205, 238, 255, 0.55)",
            panel_shadow=(
                "0 12px 32px rgba(0, 0, 0, 0.42), "
                "inset 0 1px 0 rgba(255, 255, 255, 0.75), "
                "inset 0 -1px 0 rgba(140, 210, 255, 0.25)"
            ),
            hover_bg=_rgba(eff, 0.16),
        )
    elif design == "monochrome":
        t.update(
            panel_bg=_rgba("#121316", 0.96),
            panel_image="none",
            panel_border="1px solid rgba(255, 255, 255, 0.20)",
            panel_shadow="0 10px 28px rgba(0, 0, 0, 0.42), inset 0 1px 0 rgba(255, 255, 255, 0.08)",
            hover_bg="rgba(255, 255, 255, 0.14)",
            selected_bg="rgba(255, 255, 255, 0.22)",
            badge_bg="rgba(255, 255, 255, 0.16)",
            text="#f2f2f3",
            text_dim="#c9ccd2",
        )
    else:
        t.update(
            panel_bg=_rgba("#121424", 0.95),
            panel_image=(
                "linear-gradient(180deg,\n"
                "      rgba(255, 255, 255, 0.26) 0%,\n"
                "      rgba(255, 255, 255, 0.09) 38%,\n"
                "      rgba(255, 255, 255, 0.02) 60%,\n"
                "      rgba(120, 160, 255, 0.12) 100%)"
            ),
            panel_border="1px solid rgba(255, 255, 255, 0.26)",
            panel_shadow="0 12px 32px rgba(0, 0, 0, 0.48)",
        )
    return t


def get_state():
    """Возвращает состояние driftwm (State) или None."""
    try:
        out = subprocess.check_output(
            ["driftwm", "msg", "--json", "state"],
            stderr=subprocess.DEVNULL,
            timeout=2,
            text=True,
        )
        data = json.loads(out)
    except Exception:
        return None
    return (data.get("Ok") or {}).get("State")


def slot_payload(slot, win):
    """JSON-объект текста/подсказки/класса для слота окна Waybar."""
    if not win:
        return {"text": "", "tooltip": "", "class": "empty"}

    raw_app = win.get("app_id") or ""
    app = app_display(raw_app)
    icon = app_icon(raw_app)
    title = clean_text(win.get("title"))
    susp = "󰏤 " if win.get("suspended") else ""

    if slot == 1:
        prefix = f"{susp}{icon}  {app}"
        if title:
            text = fit_after_prefix(prefix + "  ·  ", title, WIN1_MAX_TEXT, 12.5)
        else:
            text = prefix
        if measure(text, 12.5) > WIN1_MAX_TEXT:
            text = clip_text(text, WIN1_MAX_TEXT, 12.5)
        cls = "focused" if win.get("is_focused") else "other"
    else:
        text = fit_after_prefix(f"{susp}{icon}  ", app, WIN23_MAX_TEXT, 11.5)
        cls = "other"

    tooltip_lines = [
        "Активное окно" if slot == 1 else "Окно",
        f"Приложение: {raw_app or 'window'}",
    ]
    if title:
        tooltip_lines.append(f"Заголовок: {title}")
    if win.get("suspended"):
        tooltip_lines.append("Свёрнуто в stand-in — клик запустит приложение")
    tooltip_lines.append(f"ID: {win.get('id')}")
    tooltip_lines.append("ЛКМ — перейти к окну · ПКМ — закрыть · СКМ — свернуть в stand-in")

    return {
        "text": text,
        "tooltip": "\n".join(tooltip_lines),
        "class": cls,
    }


def _capsule_width(text, px, weight, pad, family=FONT):
    return int(measure(text, px, weight, family) + pad * 2 + 2)


def _json_text(args, timeout=1.5):
    try:
        out = subprocess.check_output(args, stderr=subprocess.DEVNULL, timeout=timeout, text=True)
    except Exception:
        return ""
    for line in out.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            data = json.loads(line)
        except Exception:
            continue
        if isinstance(data, dict):
            return str(data.get("text", ""))
    return ""


def _first_line(args, timeout=1.5):
    try:
        out = subprocess.check_output(args, stderr=subprocess.DEVNULL, timeout=timeout, text=True)
        return out.strip().splitlines()[0] if out.strip() else ""
    except Exception:
        return ""


def _network_text():
    try:
        out = subprocess.check_output(
            ["nmcli", "-t", "-f", "TYPE,STATE,DEVICE,CONNECTION", "device", "status"],
            stderr=subprocess.DEVNULL,
            timeout=1.5,
            text=True,
        )
    except Exception:
        return "󰤭  offline"
    eth = None
    for line in out.splitlines():
        parts = line.split(":", 3)
        if len(parts) < 4:
            continue
        typ, state, dev, conn = (p.strip() for p in parts)
        if typ == "wifi" and state == "connected" and conn:
            return f"󰤨  {conn}"
        if typ in ("ethernet", "802-3-ethernet") and state.startswith("connected") and dev and eth is None:
            eth = dev
    if eth:
        return f"󰈀  {eth}"
    return "󰤭  offline"


def _tray_width():
    try:
        out = subprocess.check_output(
            [
                "gdbus", "call", "--session", "--dest", "org.kde.StatusNotifierWatcher",
                "--object-path", "/StatusNotifierWatcher", "--method",
                "org.freedesktop.DBus.Properties.Get", "org.kde.StatusNotifierWatcher",
                "RegisteredStatusNotifierItems",
            ],
            stderr=subprocess.DEVNULL,
            timeout=1.5,
            text=True,
        )
        n = out.count("'") // 2
    except Exception:
        n = 0
    if n <= 0:
        return 20
    return 18 + n * 15 + (n - 1) * 8 + 2


def row_positions(state):
    """Позиции и ширины всех видимых капсул в единой центрированной строке Waybar."""
    wins = (state or {}).get("windows") or []
    hidden = hidden_modules()
    slots = visible_window_slots()
    visible_count = len(slots)
    items = []

    # Слева: лаунчер, окна, стрелка, статистика
    for mod in ("custom/launcher", "custom/win-1", "custom/win-2", "custom/win-3", "custom/win-more"):
        if mod in hidden:
            continue
        if mod == "custom/launcher":
            items.append((mod, _capsule_width("✦", 14, int(Pango.Weight.SEMIBOLD), 11)))
        elif mod == "custom/win-more":
            if len(wins) > visible_count:
                items.append((mod, _capsule_width("›", 15, int(Pango.Weight.BOLD), 10)))
        else:
            slot_num = int(mod.rsplit("-", 1)[1])
            idx = slots.index(slot_num) if slot_num in slots else None
            win = wins[idx] if idx is not None and idx < len(wins) else None
            text = slot_payload(slot_num, win).get("text", "")
            if not text:
                continue
            if slot_num == 1:
                items.append((mod, _capsule_width(text, 12.5, int(Pango.Weight.SEMIBOLD), 14)))
            else:
                items.append((mod, _capsule_width(text, 11.5, int(Pango.Weight.SEMIBOLD), 11)))

    if "custom/stats" not in hidden:
        txt = _json_text([os.path.join(_SCRIPTS_DIR, "driftwm-stats.sh")]) or "󰻠 0%  󰍛 0%  󰔏 0°"
        items.append((
            "custom/stats",
            _capsule_width(txt, 11.5, int(Pango.Weight.SEMIBOLD), 13, MONO) + int(len(txt) * 0.1),
        ))

    # Центр: одна капсула-группа навигации по холсту
    center_visible = [
        m for m in (
            "custom/canvas", "custom/home", "custom/bookmark-1",
            "custom/bookmark-2", "custom/bookmark-3", "custom/bookmark-4",
        ) if m not in hidden
    ]
    if center_visible:
        child_widths = []
        if "custom/canvas" in center_visible:
            s = state or {}
            cam = s.get("camera") or [0, 0]
            try:
                zoom_pct = int(round(float(s.get("zoom", 1)) * 100))
            except Exception:
                zoom_pct = 100
            try:
                cx, cy = int(round(float(cam[0]))), int(round(float(cam[1])))
            except Exception:
                cx, cy = 0, 0
            ctext = f"◎ {cx}, {cy}  ·  {zoom_pct}%"
            child_widths.append(_capsule_width(ctext, 11, int(Pango.Weight.SEMIBOLD), 12, MONO) + int(len(ctext) * 0.1) + 2)
        if "custom/home" in center_visible:
            child_widths.append(_capsule_width("⌂ 0,0", 11.5, int(Pango.Weight.SEMIBOLD), 11, MONO) + 2)
        for bm in ("custom/bookmark-1", "custom/bookmark-2", "custom/bookmark-3", "custom/bookmark-4"):
            if bm in center_visible:
                child_widths.append(max(20, int(round(measure("1", 11, int(Pango.Weight.BOLD), MONO)))) + 18 + 2)
        group_w = sum(child_widths) + 2 * max(0, len(child_widths) - 1) + 10 + 2
        items.append(("group/center-nav", group_w))

    # Справа: часы, действия, погода, сеть, Bluetooth, трей, раскладка, музыка, настройки
    right_order = (
        "custom/clock", "custom/screenshot", "custom/wallpaper", "custom/dnd",
        "custom/weather", "network", "custom/bluetooth", "tray", "custom/layout",
        "custom/music", "custom/settings",
    )
    for mod in right_order:
        if mod in hidden:
            continue
        if mod == "custom/clock":
            txt = _json_text([os.path.join(_SCRIPTS_DIR, "driftwm-clock.sh")]) or "00:00  •  Пн, 01.01"
            w = _capsule_width(txt, 12.5, int(Pango.Weight.BOLD), 14) + int(len(txt) * 0.2)
        elif mod == "custom/screenshot":
            w = _capsule_width("󰄀", 13, int(Pango.Weight.SEMIBOLD), 11, MONO)
        elif mod == "custom/wallpaper":
            w = _capsule_width("󰋩", 13.5, int(Pango.Weight.SEMIBOLD), 11, MONO)
        elif mod == "custom/dnd":
            txt = _json_text([os.path.join(_SCRIPTS_DIR, "driftwm-dnd.sh")]) or "󰂚"
            w = _capsule_width(txt, 13, int(Pango.Weight.SEMIBOLD), 11, MONO)
        elif mod == "custom/weather":
            txt = _json_text([os.path.join(_SCRIPTS_DIR, "driftwm-weather.sh")]) or "󰖔  --°C"
            w = _capsule_width(txt, 12.5, int(Pango.Weight.SEMIBOLD), 14)
        elif mod == "network":
            w = _capsule_width(_network_text(), 12.5, int(Pango.Weight.SEMIBOLD), 12)
        elif mod == "custom/bluetooth":
            txt = _json_text([os.path.expanduser("~/.local/bin/driftwm-bluetooth.sh"), "waybar"]) or "󰂲 BT"
            w = _capsule_width(txt, 12.5, int(Pango.Weight.SEMIBOLD), 12)
        elif mod == "tray":
            w = _tray_width()
        elif mod == "custom/layout":
            txt = _first_line(["driftwm", "msg", "layout", "--short"]) or "us"
            w = _capsule_width(txt, 10, int(Pango.Weight.BOLD), 10, MONO) + int(round(len(txt) * 0.5))
        elif mod == "custom/music":
            w = _capsule_width("󰝚", 14, int(Pango.Weight.SEMIBOLD), 11, MONO)
        elif mod == "custom/settings":
            w = _capsule_width("󰒓", 13.5, int(Pango.Weight.SEMIBOLD), 11, MONO)
        else:
            continue
        items.append((mod, w))

    screen_w = 1920
    for out in (state or {}).get("outputs") or []:
        if out.get("active") and out.get("size"):
            screen_w = int(out["size"][0])
            break
    total = sum(w + 6 for _m, w in items) + 2 * max(0, len(items) - 1)
    cur = screen_w / 2 - total / 2
    pos = {}
    for mod, w in items:
        pos[mod] = (cur + 3 + ROW_X_OFFSET, w)
        cur += w + 6 + 2
    return pos, total, screen_w


def compute_arrow_x(state):
    """X-координата (пиксели) левого края капсулы-стрелки «›» на панели."""
    pos, _total, _sw = row_positions(state)
    if "custom/win-more" in pos:
        return int(round(pos["custom/win-more"][0])) + ARROW_X_OFFSET
    return 15 + ARROW_X_OFFSET
EOF_WAYBAR_WINDOWS_LIB

write_file "${DEST}/waybar/scripts/driftwm-win-more.sh" 755 <<'EOF_WAYBAR_WINMORE'
#!/usr/bin/env bash
# driftwm-win-more.sh — Waybar: капсула-стрелка «ещё окна».
# Показывает «›», когда окон больше, чем помещается в панели (3 слота: активное + 2),
# и «‹», пока открыто меню невместившихся окон (driftwm-win-menu.sh).
# Печатает JSON-строки для custom/win-more.
set -u
DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
if [ -n "${DRIFTWM_WAYBAR_VISIBLE:-}" ]; then
  VISIBLE="$DRIFTWM_WAYBAR_VISIBLE"
else
  VISIBLE="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); from driftwm_windows_lib import visible_slot_count; print(visible_slot_count())' "$DIR" 2>/dev/null || echo 3)"
fi
FLAG="${XDG_RUNTIME_DIR:-/tmp}/driftwm-win-menu.flag"

if ! driftwm msg --json state >/dev/null 2>&1; then
  printf '%s\n' '{"text":"","tooltip":"","class":"empty"}'
  exit 0
fi

last=""
while :; do
  open=0
  [ -f "$FLAG" ] && open=1
  if st="$(driftwm msg --json state 2>/dev/null)"; then
    line="$(printf '%s' "$st" | jq -c --argjson open "$open" --argjson vis "$VISIBLE" '
      (.Ok.State.windows // []) as $w
      | ($w | length) as $n
      | if $n <= $vis then
          {text:"", tooltip:"", class:"empty"}
        else
          ($n - $vis) as $hid
          | { text: (if $open == 1 then "‹" else "›" end),
              tooltip: "Ещё окон: \($hid)\nЛКМ — показать невместившиеся окна",
              class: (if $open == 1 then "more open" else "more" end) }
        end')"
    if [ "$line" != "$last" ]; then
      printf '%s\n' "$line"
      last="$line"
    fi
  fi
  sleep 0.25
done
EOF_WAYBAR_WINMORE

write_file "${DEST}/waybar/scripts/driftwm-win-menu.sh" 755 <<'EOF_WAYBAR_WINMENU'
#!/usr/bin/env bash
# driftwm-win-menu.sh — клик по стрелке «›»: открывает/закрывает выпадающую
# панель под капсулой с окнами, не поместившимися в панель Waybar.
set -u
FLAG="${XDG_RUNTIME_DIR:-/tmp}/driftwm-win-menu.flag"
PIDFILE="${XDG_RUNTIME_DIR:-/tmp}/driftwm-win-panel.pid"
DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"

if [ -f "$FLAG" ]; then
  if [ -f "$PIDFILE" ]; then
    kill "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null || true
  fi
  rm -f "$FLAG" "$PIDFILE"
  exit 0
fi

touch "$FLAG"
python3 "$DIR/driftwm-win-panel.py"
rc=$?
rm -f "$FLAG" "$PIDFILE"
exit $rc
EOF_WAYBAR_WINMENU

write_file "${DEST}/waybar/scripts/driftwm-win-panel.py" 755 <<'EOF_WAYBAR_WINPANEL'
#!/usr/bin/env python3
# driftwm-win-panel.py — маленькая выпадающая панель под капсулой-стрелкой «›».
# Показывает окна, не поместившиеся в основные капсулы панели Waybar:
# клик по окну — фокус (или relaunch для свёрнутого stand-in),
# стрелки/Enter — выбор с клавиатуры, Esc или клик вне панели — закрыть.
import os
import signal
import subprocess
import sys

import cairo
import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
gi.require_version("GLibUnix", "2.0")
from gi.repository import Gdk, GLib, GLibUnix, Gtk, GtkLayerShell, Pango  # noqa: E402

from driftwm_windows_lib import (  # noqa: E402
    FONT,
    app_display,
    app_icon,
    clean_text,
    clip_text,
    compute_arrow_x,
    get_state,
    measure,
    panel_tokens,
    visible_slot_count,
)

FLAG = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "driftwm-win-menu.flag")
PIDFILE = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "driftwm-win-panel.pid")

MIN_PANEL_WIDTH = 260
MAX_PANEL_WIDTH = 520
TOP_MARGIN = 0  # панель прижата к бару (компоновщик y = exclusive zone бара)
EDGE_MARGIN = 12

ICON_FAMILY = "JetBrainsMono Nerd Font, Symbols Nerd Font"
ICON_PX = 13
ICON_WEIGHT = int(Pango.Weight.SEMIBOLD)
APP_PX = 12.5
APP_WEIGHT = int(Pango.Weight.BOLD)
TITLE_PX = 12
TITLE_WEIGHT = int(Pango.Weight.MEDIUM)
ROW_PAD_X = 10  # .win-row padding 5px 10px
ROW_GAP = 8     # Gtk.Box spacing=8

def build_css():
    t = panel_tokens()
    row_radius = max(0, int(t["panel_radius"]) - 8) if t["panel_radius"] else 0
    return f"""
window {{ background-color: transparent; }}
.win-panel {{
  background-color: {t['panel_bg']};
  background-image: {t['panel_image']};
  border: {t['panel_border']};
  border-radius: {t['panel_radius']}px;
  padding: 6px;
  box-shadow: {t['panel_shadow']};
}}
.win-panel row {{
  border-radius: {row_radius}px;
  min-height: 34px;
  padding: 0;
}}
.win-panel row:hover {{ background-color: {t['hover_bg']}; }}
.win-panel row:selected {{ background-color: {t['selected_bg']}; }}
.win-row {{ padding: 5px 10px; }}
.win-icon {{
  font-family: "JetBrainsMono Nerd Font", "Symbols Nerd Font";
  font-size: 13px;
  color: {t['text']};
}}
.win-app {{
  font-family: "Inter";
  font-size: 12.5px;
  font-weight: 700;
  color: #ffffff;
}}
.win-title {{
  font-family: "Inter";
  font-size: 12px;
  font-weight: 500;
  color: {t['text_dim']};
}}
"""


def cleanup_files():
    for path in (FLAG, PIDFILE):
        try:
            os.unlink(path)
        except OSError:
            pass


class Panel:
    def __init__(self):
        self.closing = False
        self.ready = False
        state = get_state()
        if not state:
            cleanup_files()
            raise SystemExit(0)

        windows = state.get("windows") or []
        self.hidden = windows[visible_slot_count():]
        if not self.hidden:
            cleanup_files()
            raise SystemExit(0)

        try:
            with open(PIDFILE, "w") as fh:
                fh.write(str(os.getpid()))
        except OSError:
            pass
        try:
            open(FLAG, "a").close()
        except OSError:
            pass

        screen_w = 1920
        for out in state.get("outputs") or []:
            if out.get("active") and out.get("size"):
                screen_w = int(out["size"][0])
                break

        arrow_x = compute_arrow_x(state)

        self._prepare_rows(screen_w, arrow_x)

        provider = Gtk.CssProvider()
        provider.load_from_data(build_css().encode())
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )

        self._build_backdrop()
        self._build_panel()

        self.backdrop.show_all()
        self.win.show_all()
        GLib.idle_add(self._select_first)

        GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, self._on_signal)
        GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, signal.SIGINT, self._on_signal)

    def _enable_rgba(self, window):
        window.set_decorated(False)
        window.set_app_paintable(True)
        screen = window.get_screen()
        visual = screen.get_rgba_visual()
        if visual is not None:
            window.set_visual(visual)

    def _build_backdrop(self):
        self.backdrop = Gtk.Window()
        self._enable_rgba(self.backdrop)
        GtkLayerShell.init_for_window(self.backdrop)
        GtkLayerShell.set_namespace(self.backdrop, "driftwm-win-panel-backdrop")
        GtkLayerShell.set_layer(self.backdrop, GtkLayerShell.Layer.OVERLAY)
        for edge in (
            GtkLayerShell.Edge.TOP,
            GtkLayerShell.Edge.BOTTOM,
            GtkLayerShell.Edge.LEFT,
            GtkLayerShell.Edge.RIGHT,
        ):
            GtkLayerShell.set_anchor(self.backdrop, edge, True)
        GtkLayerShell.set_keyboard_mode(self.backdrop, GtkLayerShell.KeyboardMode.EXCLUSIVE)

        self.backdrop.connect("draw", self._draw_transparent)
        self.backdrop.connect("button-press-event", self._on_backdrop_click)
        self.backdrop.connect("key-press-event", self._on_key)
        self.backdrop.connect("focus-out-event", self._on_focus_out)
        self.backdrop.connect("map-event", self._on_map)

    def _prepare_rows(self, screen_w, arrow_x):
        """Считает ширину панели по содержимому (растёт под заголовки/окна)."""
        rows = []
        for win in self.hidden:
            raw = win.get("app_id") or ""
            app = app_display(raw)
            title = clean_text(win.get("title"))
            icon = app_icon(raw)
            base_w = (
                ROW_PAD_X * 2
                + measure(icon, ICON_PX, ICON_WEIGHT, ICON_FAMILY)
                + ROW_GAP
                + measure(app, APP_PX, APP_WEIGHT, "Inter")
            )
            title_w = measure(title, TITLE_PX, TITLE_WEIGHT, "Inter") if title else 0
            natural = base_w + ((ROW_GAP + title_w) if title else 0)
            rows.append(
                {
                    "raw": raw,
                    "app": app,
                    "title": title,
                    "icon": icon,
                    "base_w": base_w,
                    "natural": natural,
                    "id": win.get("id"),
                    "suspended": bool(win.get("suspended")),
                }
            )

        # Внутренняя ширина панели = содержимое + padding/border списка.
        max_natural = max((r["natural"] for r in rows), default=MIN_PANEL_WIDTH)
        width = int(max(MIN_PANEL_WIDTH, min(MAX_PANEL_WIDTH, max_natural + 16)))
        max_left = max(EDGE_MARGIN, screen_w - width - EDGE_MARGIN)
        self.left = max(EDGE_MARGIN, min(arrow_x, max_left))
        self.panel_width = min(width, max(MIN_PANEL_WIDTH, screen_w - self.left - EDGE_MARGIN))

        # Обрезаем заголовки точно под внутреннюю ширину панели.
        inner = self.panel_width - 2 - 12  # border 1px*2 + padding 6px*2
        for r in rows:
            if r["title"]:
                budget = inner - r["base_w"] - ROW_GAP
                r["shown_title"] = clip_text(
                    r["title"], max(0, budget), TITLE_PX, TITLE_WEIGHT, "Inter"
                )
            else:
                r["shown_title"] = ""
        self._rows_data = rows

    def _build_panel(self):
        self.win = Gtk.Window()
        self._enable_rgba(self.win)
        self.win.set_resizable(False)
        self.win.set_skip_taskbar_hint(True)
        self.win.set_skip_pager_hint(True)
        GtkLayerShell.init_for_window(self.win)
        GtkLayerShell.set_namespace(self.win, "driftwm-win-panel")
        GtkLayerShell.set_layer(self.win, GtkLayerShell.Layer.OVERLAY)
        GtkLayerShell.set_anchor(self.win, GtkLayerShell.Edge.TOP, True)
        GtkLayerShell.set_anchor(self.win, GtkLayerShell.Edge.LEFT, True)
        GtkLayerShell.set_margin(self.win, GtkLayerShell.Edge.LEFT, int(self.left))
        GtkLayerShell.set_margin(self.win, GtkLayerShell.Edge.TOP, TOP_MARGIN)
        GtkLayerShell.set_keyboard_mode(self.win, GtkLayerShell.KeyboardMode.NONE)

        self.listbox = Gtk.ListBox()
        self.listbox.get_style_context().add_class("win-panel")
        self.listbox.set_selection_mode(Gtk.SelectionMode.SINGLE)
        self.listbox.set_activate_on_single_click(True)
        self.listbox.set_size_request(int(self.panel_width), -1)
        self.listbox.connect("row-activated", self._on_row_activated)

        for data in self._rows_data:
            row = Gtk.ListBoxRow()
            row.win_id = data["id"] if "id" in data else None
            row.suspended = bool(data["suspended"]) if "suspended" in data else False
            row.full_title = data["title"]

            box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=ROW_GAP)
            box.get_style_context().add_class("win-row")

            icon_lbl = Gtk.Label(label=data["icon"])
            icon_lbl.get_style_context().add_class("win-icon")
            box.add(icon_lbl)

            app_lbl = Gtk.Label(label=data["app"])
            app_lbl.get_style_context().add_class("win-app")
            app_lbl.set_valign(Gtk.Align.CENTER)
            box.add(app_lbl)

            if data["shown_title"]:
                title_lbl = Gtk.Label(label=data["shown_title"])
                title_lbl.get_style_context().add_class("win-title")
                title_lbl.set_ellipsize(Pango.EllipsizeMode.END)
                title_lbl.set_hexpand(True)
                title_lbl.set_xalign(0.0)
                title_lbl.set_valign(Gtk.Align.CENTER)
                if data["title"] != data["shown_title"]:
                    title_lbl.set_tooltip_text(data["title"])
                box.add(title_lbl)

            row.add(box)
            self.listbox.add(row)

        self.win.add(self.listbox)

    @staticmethod
    def _draw_transparent(_widget, cr):
        cr.set_source_rgba(0, 0, 0, 0)
        cr.set_operator(cairo.OPERATOR_SOURCE)
        cr.paint()
        cr.set_operator(cairo.OPERATOR_OVER)
        return False

    def _select_first(self):
        rows = self.listbox.get_children()
        if rows:
            self.listbox.select_row(rows[0])
        return False

    def _on_map(self, *_args):
        self.ready = True
        return False

    def _on_signal(self, *_args):
        self.close()
        return GLib.SOURCE_REMOVE

    def _on_backdrop_click(self, *_args):
        self.close()
        return True

    def _on_focus_out(self, *_args):
        if self.ready and not self.closing:
            self.close()
        return False

    def _move_selection(self, delta):
        rows = self.listbox.get_children()
        if not rows:
            return
        current = self.listbox.get_selected_row()
        idx = rows.index(current) if current in rows else 0
        idx = max(0, min(len(rows) - 1, idx + delta))
        self.listbox.select_row(rows[idx])

    def _on_key(self, _widget, event):
        kv = event.keyval
        if kv == Gdk.KEY_Escape:
            self.close()
            return True
        if kv in (Gdk.KEY_Down, Gdk.KEY_j):
            self._move_selection(1)
            return True
        if kv in (Gdk.KEY_Up, Gdk.KEY_k):
            self._move_selection(-1)
            return True
        if kv in (Gdk.KEY_Return, Gdk.KEY_KP_Enter, Gdk.KEY_space):
            row = self.listbox.get_selected_row()
            if row is None:
                rows = self.listbox.get_children()
                row = rows[0] if rows else None
            if row is not None:
                self._activate_row(row)
            return True
        return False

    def _on_row_activated(self, _listbox, row):
        self._activate_row(row)

    def _activate_row(self, row):
        wid = getattr(row, "win_id", None)
        if wid is not None:
            if getattr(row, "suspended", False):
                subprocess.Popen(["driftwm", "msg", "relaunch", "--id", str(wid)])
            else:
                subprocess.Popen(["driftwm", "msg", "focus", "--id", str(wid)])
        self.close()

    def close(self):
        if self.closing:
            return
        self.closing = True
        cleanup_files()
        try:
            self.win.hide()
            self.backdrop.hide()
        except Exception:
            pass
        Gtk.main_quit()

    def run(self):
        Gtk.main()


if __name__ == "__main__":
    panel = Panel()
    panel.run()
    cleanup_files()
EOF_WAYBAR_WINPANEL

write_file "${DEST}/waybar/scripts/driftwm-music-status.py" 755 <<'EOF_WAYBAR_MUSIC_STATUS'
#!/usr/bin/env python3
# driftwm-music-status.py — Waybar: значок мелодии со статусом активного плеера.
# Печатает JSON-строки для custom/music; ЛКМ по значку открывает плеер.
import json
import subprocess
import time

ICON = "󰝚"
SEP = "\x1f"
FMT = SEP.join(
    ["{{status}}", "{{playerName}}", "{{artist}}", "{{title}}", "{{album}}"]
)

PLAYER_NAMES = {
    "spotify": "Spotify",
    "firefox": "Firefox",
    "chromium": "Chromium",
    "google-chrome": "Chrome",
    "librewolf": "LibreWolf",
    "mpv": "mpv",
    "vlc": "VLC",
    "telegram": "Telegram",
    "org.telegram.desktop": "Telegram",
}


def player_display(name):
    raw = (name or "").strip()
    if not raw:
        return ""
    return PLAYER_NAMES.get(raw, raw[:1].upper() + raw[1:])


def query():
    try:
        out = subprocess.check_output(
            ["playerctl", "metadata", "--format", FMT],
            stderr=subprocess.DEVNULL,
            timeout=2,
            text=True,
        ).rstrip("\n")
    except Exception:
        return None
    parts = out.split(SEP)
    while len(parts) < 5:
        parts.append("")
    return {
        "status": parts[0].strip().lower(),
        "player": player_display(parts[1]),
        "artist": parts[2].strip(),
        "title": parts[3].strip(),
        "album": parts[4].strip(),
    }


def payload(info):
    if not info or info["status"] not in ("playing", "paused"):
        return {
            "text": ICON,
            "tooltip": "Нет активного плеера\nЛКМ — открыть плеер",
            "class": "stopped",
        }

    track = " — ".join(p for p in (info["artist"], info["title"]) if p)
    if not track:
        track = info["title"] or "Без названия"

    lines = []
    if info["status"] == "playing":
        lines.append(f"Сейчас играет\n{track}")
        cls = "playing"
    else:
        lines.append(f"Пауза\n{track}")
        cls = "paused"
    if info["player"]:
        lines.append(info["player"])
    lines.append("ЛКМ — открыть плеер")
    return {"text": ICON, "tooltip": "\n".join(lines), "class": cls}


def main():
    last = None
    while True:
        line = json.dumps(payload(query()), ensure_ascii=False, separators=(",", ":"))
        if line != last:
            print(line, flush=True)
            last = line
        time.sleep(0.6)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
EOF_WAYBAR_MUSIC_STATUS

write_file "${DEST}/waybar/scripts/driftwm-music-panel.py" 755 <<'EOF_WAYBAR_MUSIC_PANEL'
#!/usr/bin/env python3
# driftwm-music-panel.py — компактный плеер Liquid Glass под значком мелодии.
# Показывает текущий трек, прогресс, время и кнопки prev / play-pause / next.
# Внешний клик, Esc или повторный клик по значку закрывают панель.
import json
import os
import re
import signal
import subprocess

import cairo
import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
gi.require_version("GLibUnix", "2.0")
from gi.repository import Gdk, GLib, GLibUnix, Gtk, GtkLayerShell, Pango  # noqa: E402

from driftwm_windows_lib import get_state, panel_tokens, row_positions  # noqa: E402

FLAG = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "driftwm-music-panel.flag")
PIDFILE = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "driftwm-music-panel.pid")

ICON = "󰝚"
ICON_PREV = "󰒮"
ICON_NEXT = "󰒭"
ICON_PLAY = "󰐊"
ICON_PAUSE = "󰏤"

PANEL_WIDTH = 350
TOP_MARGIN = 0
RIGHT_OFFSET = 3
MONO = "JetBrainsMono Nerd Font, Symbols Nerd Font"

# Ширина капсулы настроек (последней в правом блоке) — нужна, чтобы
# прижать панель точно под капсулой мелодии (anchored TOP|RIGHT).
SETTINGS_TEXT = "󰒓"


def player_name(raw):
    names = {
        "spotify": "Spotify",
        "firefox": "Firefox",
        "chromium": "Chromium",
        "google-chrome": "Chrome",
        "librewolf": "LibreWolf",
        "mpv": "mpv",
        "vlc": "VLC",
        "telegram": "Telegram",
        "org.telegram.desktop": "Telegram",
    }
    raw = (raw or "").strip()
    if not raw:
        return ""
    return names.get(raw, raw[:1].upper() + raw[1:])


def load_accent():
    accent, a28, a92 = "#a6e3a1", "rgba(166, 227, 161, 0.28)", "rgba(166, 227, 161, 0.92)"
    try:
        with open(os.path.expanduser("~/.config/driftwm-shell/appearance.json")) as fh:
            data = json.load(fh)
        value = data.get("accent")
        if isinstance(value, str) and re.fullmatch(r"#[0-9a-fA-F]{6}", value):
            r = int(value[1:3], 16)
            g = int(value[3:5], 16)
            b = int(value[5:7], 16)
            accent = value
            a28 = f"rgba({r}, {g}, {b}, 0.28)"
            a92 = f"rgba({r}, {g}, {b}, 0.92)"
    except Exception:
        pass
    return accent, a28, a92


def build_css():
    t = panel_tokens()
    a28 = t["accent_a28"]
    a92 = t["accent_a92"]
    return f"""
window {{ background-color: transparent; }}
.music-panel {{
  background-color: {t['panel_bg']};
  background-image: {t['panel_image']};
  border: {t['panel_border']};
  border-radius: {t['panel_radius']}px;
  padding: 14px 16px 12px 16px;
  box-shadow: {t['panel_shadow']};
}}
.music-badge {{
  background-color: {t['badge_bg']};
  border: 1px solid rgba(255, 255, 255, 0.30);
  border-radius: 999px;
  color: {t['text']};
  font-family: "JetBrainsMono Nerd Font", "Symbols Nerd Font";
  font-size: 21px;
  min-width: 46px;
  min-height: 46px;
  padding: 0;
}}
.music-badge-big {{
  background-color: {t['badge_bg']};
  border: 1px solid rgba(255, 255, 255, 0.30);
  border-radius: 999px;
  color: {t['text']};
  font-family: "JetBrainsMono Nerd Font", "Symbols Nerd Font";
  font-size: 28px;
  min-width: 64px;
  min-height: 64px;
  padding: 0;
}}
.music-title {{
  font-family: "Inter";
  font-size: 14px;
  font-weight: 700;
  color: #ffffff;
}}
.music-artist {{
  font-family: "Inter";
  font-size: 12px;
  font-weight: 500;
  color: {t['text_dim']};
}}
.music-player {{
  font-family: "Inter";
  font-size: 10px;
  font-weight: 700;
  color: #9aa3bf;
  letter-spacing: 0.8px;
}}
.music-time {{
  font-family: "JetBrainsMono Nerd Font";
  font-size: 10.5px;
  font-weight: 500;
  color: #9aa3bf;
}}
progressbar {{
  min-height: 6px;
  padding: 0;
  background: transparent;
  border: none;
}}
progressbar trough {{
  background-color: rgba(255, 255, 255, 0.12);
  border-radius: 999px;
  min-height: 6px;
  border: none;
  box-shadow: inset 0 1px 2px rgba(0, 0, 0, 0.35);
}}
progressbar progress {{
  background-color: {a92};
  border-radius: 999px;
  min-height: 6px;
  border: none;
  box-shadow: none;
}}
button.music-ctrl {{
  background-image: none;
  background-color: rgba(255, 255, 255, 0.08);
  border: 1px solid rgba(255, 255, 255, 0.16);
  border-radius: 999px;
  box-shadow: none;
  text-shadow: none;
  color: #dce4ff;
  font-family: "JetBrainsMono Nerd Font", "Symbols Nerd Font";
  font-size: 16px;
  padding: 0;
  min-width: 38px;
  min-height: 38px;
}}
button.music-ctrl label {{ color: #dce4ff; background: transparent; }}
button.music-ctrl:hover {{
  background-color: rgba(255, 255, 255, 0.20);
  color: #ffffff;
}}
button.music-ctrl:hover label {{ color: #ffffff; }}
button.music-play {{
  background-color: {a28};
  border-color: {a92};
  color: #ffffff;
  min-width: 46px;
  min-height: 46px;
  font-size: 19px;
}}
button.music-play label {{ color: #ffffff; }}
button.music-play:hover {{
  background-color: {a92};
  color: #0d1022;
}}
button.music-play:hover label {{ color: #0d1022; }}
.music-empty-title {{
  font-family: "Inter";
  font-size: 13px;
  font-weight: 700;
  color: {t['text']};
}}
.music-empty-hint {{
  font-family: "Inter";
  font-size: 11.5px;
  font-weight: 500;
  color: {t['text_dim']};
}}
"""


def cleanup_files():
    for path in (FLAG, PIDFILE):
        try:
            os.unlink(path)
        except OSError:
            pass


def fmt_time(us):
    try:
        sec = max(0, int(int(float(us)) // 1_000_000))
    except Exception:
        sec = 0
    return f"{sec // 60}:{sec % 60:02d}"


class MusicPanel:
    def __init__(self):
        self.closing = False
        self.ready = False

        try:
            with open(PIDFILE, "w") as fh:
                fh.write(str(os.getpid()))
        except OSError:
            pass
        try:
            open(FLAG, "a").close()
        except OSError:
            pass

        provider = Gtk.CssProvider()
        provider.load_from_data(build_css().encode())
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )

        self._build_backdrop()
        self._build_panel()
        self.backdrop.show_all()
        self.win.show_all()
        self._refresh()

        GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, self._on_signal)
        GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, signal.SIGINT, self._on_signal)
        GLib.timeout_add(500, self._on_tick)

    def _enable_rgba(self, window):
        window.set_decorated(False)
        window.set_app_paintable(True)
        screen = window.get_screen()
        visual = screen.get_rgba_visual()
        if visual is not None:
            window.set_visual(visual)

    def _build_backdrop(self):
        self.backdrop = Gtk.Window()
        self._enable_rgba(self.backdrop)
        GtkLayerShell.init_for_window(self.backdrop)
        GtkLayerShell.set_namespace(self.backdrop, "driftwm-music-panel-backdrop")
        GtkLayerShell.set_layer(self.backdrop, GtkLayerShell.Layer.OVERLAY)
        for edge in (
            GtkLayerShell.Edge.TOP,
            GtkLayerShell.Edge.BOTTOM,
            GtkLayerShell.Edge.LEFT,
            GtkLayerShell.Edge.RIGHT,
        ):
            GtkLayerShell.set_anchor(self.backdrop, edge, True)
        GtkLayerShell.set_keyboard_mode(self.backdrop, GtkLayerShell.KeyboardMode.EXCLUSIVE)

        self.backdrop.connect("draw", self._draw_transparent)
        self.backdrop.connect("button-press-event", self._on_backdrop_click)
        self.backdrop.connect("key-press-event", self._on_key)
        self.backdrop.connect("focus-out-event", self._on_focus_out)
        self.backdrop.connect("map-event", self._on_map)

    def _build_panel(self):
        self.win = Gtk.Window()
        self._enable_rgba(self.win)
        self.win.set_resizable(False)
        self.win.set_skip_taskbar_hint(True)
        self.win.set_skip_pager_hint(True)
        GtkLayerShell.init_for_window(self.win)
        GtkLayerShell.set_namespace(self.win, "driftwm-music-panel")
        GtkLayerShell.set_layer(self.win, GtkLayerShell.Layer.OVERLAY)
        GtkLayerShell.set_anchor(self.win, GtkLayerShell.Edge.TOP, True)
        GtkLayerShell.set_anchor(self.win, GtkLayerShell.Edge.LEFT, True)
        GtkLayerShell.set_margin(self.win, GtkLayerShell.Edge.TOP, TOP_MARGIN)

        state = get_state()
        pos, _total, screen_w = row_positions(state) if state else ({}, 0, 1920)
        if "custom/music" in pos:
            m_left, m_width = pos["custom/music"]
            left = int(round(m_left + m_width)) - PANEL_WIDTH + RIGHT_OFFSET
            left = max(12, min(screen_w - PANEL_WIDTH - 12, left))
        else:
            left = max(12, min(screen_w - PANEL_WIDTH - 12, screen_w - PANEL_WIDTH - 15))
        GtkLayerShell.set_margin(self.win, GtkLayerShell.Edge.LEFT, left)
        GtkLayerShell.set_keyboard_mode(self.win, GtkLayerShell.KeyboardMode.NONE)

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        root.get_style_context().add_class("music-panel")
        root.set_size_request(PANEL_WIDTH, -1)
        self.win.add(root)

        self.stack = Gtk.Stack()
        self.stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self.stack.set_transition_duration(150)
        root.add(self.stack)

        # ---------- Страница «нет плеера» ----------
        empty = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        empty.set_valign(Gtk.Align.CENTER)
        empty.set_halign(Gtk.Align.CENTER)
        empty_badge = Gtk.Label(label=ICON)
        empty_badge.get_style_context().add_class("music-badge-big")
        empty_badge.set_halign(Gtk.Align.CENTER)
        empty.add(empty_badge)
        empty_title = Gtk.Label(label="Нет активного плеера")
        empty_title.get_style_context().add_class("music-empty-title")
        empty.add(empty_title)
        empty_hint = Gtk.Label(label="Запусти музыку или видео в любом плеере")
        empty_hint.get_style_context().add_class("music-empty-hint")
        empty_hint.set_line_wrap(True)
        empty_hint.set_justify(Gtk.Justification.CENTER)
        empty_hint.set_max_width_chars(34)
        empty.add(empty_hint)
        self.stack.add_named(self._pad_empty(empty), "empty")

        # ---------- Страница плеера ----------
        player = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)

        top = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        badge = Gtk.Label(label=ICON)
        badge.get_style_context().add_class("music-badge")
        badge.set_valign(Gtk.Align.CENTER)
        top.pack_start(badge, False, False, 0)

        textbox = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        textbox.set_valign(Gtk.Align.CENTER)
        textbox.set_hexpand(True)
        self.player_lbl = Gtk.Label(label="")
        self.player_lbl.get_style_context().add_class("music-player")
        self.player_lbl.set_xalign(0.0)
        self.player_lbl.set_ellipsize(Pango.EllipsizeMode.END)
        self.player_lbl.set_max_width_chars(30)
        self.title_lbl = Gtk.Label(label="")
        self.title_lbl.get_style_context().add_class("music-title")
        self.title_lbl.set_xalign(0.0)
        self.title_lbl.set_ellipsize(Pango.EllipsizeMode.END)
        self.title_lbl.set_max_width_chars(26)
        self.artist_lbl = Gtk.Label(label="")
        self.artist_lbl.get_style_context().add_class("music-artist")
        self.artist_lbl.set_xalign(0.0)
        self.artist_lbl.set_ellipsize(Pango.EllipsizeMode.END)
        self.artist_lbl.set_max_width_chars(30)
        textbox.add(self.player_lbl)
        textbox.add(self.title_lbl)
        textbox.add(self.artist_lbl)
        top.pack_start(textbox, True, True, 0)
        player.add(top)

        self.progress = Gtk.ProgressBar()
        self.progress.set_show_text(False)
        self.progress.set_valign(Gtk.Align.CENTER)
        self.progress.set_hexpand(True)
        self.progress.set_size_request(-1, 6)
        player.add(self.progress)

        times = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        self.time_cur = Gtk.Label(label="0:00")
        self.time_cur.get_style_context().add_class("music-time")
        self.time_cur.set_xalign(0.0)
        self.time_total = Gtk.Label(label="0:00")
        self.time_total.get_style_context().add_class("music-time")
        self.time_total.set_xalign(1.0)
        self.time_total.set_hexpand(True)
        times.pack_start(self.time_cur, False, False, 0)
        times.pack_end(self.time_total, False, False, 0)
        player.add(times)

        controls = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
        controls.set_halign(Gtk.Align.CENTER)
        self.prev_btn = self._make_button(ICON_PREV, False, lambda: self._ctrl("previous"))
        self.play_btn = self._make_button(ICON_PLAY, True, lambda: self._ctrl("play-pause"))
        self.next_btn = self._make_button(ICON_NEXT, False, lambda: self._ctrl("next"))
        controls.pack_start(self.prev_btn, False, False, 0)
        controls.pack_start(self.play_btn, False, False, 0)
        controls.pack_start(self.next_btn, False, False, 0)
        player.add(controls)

        self.stack.add_named(player, "player")
        self.stack.set_visible_child_name("empty")

    @staticmethod
    def _pad_empty(widget):
        holder = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        holder.set_size_request(PANEL_WIDTH - 32, 120)
        holder.set_valign(Gtk.Align.CENTER)
        holder.set_halign(Gtk.Align.CENTER)
        widget.set_valign(Gtk.Align.CENTER)
        holder.pack_start(widget, True, True, 0)
        return holder

    @staticmethod
    def _make_button(label, primary, callback):
        btn = Gtk.Button(label=label)
        ctx = btn.get_style_context()
        ctx.add_class("music-ctrl")
        if primary:
            ctx.add_class("music-play")
        btn.set_relief(Gtk.ReliefStyle.NONE)
        btn.set_can_focus(False)
        btn.set_valign(Gtk.Align.CENTER)
        btn.connect("clicked", lambda *_: callback())
        return btn

    @staticmethod
    def _draw_transparent(_widget, cr):
        cr.set_source_rgba(0, 0, 0, 0)
        cr.set_operator(cairo.OPERATOR_SOURCE)
        cr.paint()
        cr.set_operator(cairo.OPERATOR_OVER)
        return False

    def _query(self):
        fmt = "\x1f".join(
            [
                "{{status}}",
                "{{playerName}}",
                "{{artist}}",
                "{{title}}",
                "{{album}}",
                "{{mpris:length}}",
                "{{position}}",
            ]
        )
        try:
            out = subprocess.check_output(
                ["playerctl", "metadata", "--format", fmt],
                stderr=subprocess.DEVNULL,
                timeout=2,
                text=True,
            ).rstrip("\n")
        except Exception:
            return None
        parts = out.split("\x1f")
        while len(parts) < 7:
            parts.append("")
        status = parts[0].strip().lower()
        if status not in ("playing", "paused"):
            return None
        return {
            "status": status,
            "player": player_name(parts[1]),
            "artist": parts[2].strip(),
            "title": parts[3].strip(),
            "album": parts[4].strip(),
            "length": parts[5].strip(),
            "position": parts[6].strip(),
        }

    @staticmethod
    def _set_label(label, text):
        if label.get_text() != text:
            label.set_text(text)

    def _refresh(self):
        info = self._query()
        if not info:
            self.stack.set_visible_child_name("empty")
            return False

        self.stack.set_visible_child_name("player")
        self._set_label(self.player_lbl, info["player"].upper() if info["player"] else "MPRIS")
        self._set_label(self.title_lbl, info["title"] or "Без названия")
        artist = info["artist"]
        if info["album"] and info["album"] != info["title"]:
            artist = f"{artist} · {info['album']}" if artist else info["album"]
        self._set_label(self.artist_lbl, artist or "—")

        try:
            length = int(float(info["length"]))
        except Exception:
            length = 0
        try:
            pos = int(float(info["position"]))
        except Exception:
            pos = 0
        if length > 0:
            frac = max(0.0, min(1.0, pos / length))
        else:
            frac = 0.0
        self.progress.set_fraction(frac)
        self.time_cur.set_label(fmt_time(pos))
        self.time_total.set_label(fmt_time(length) if length > 0 else "--:--")

        label = ICON_PAUSE if info["status"] == "playing" else ICON_PLAY
        self._set_label(self.play_btn.get_child(), label)
        return False

    def _on_tick(self):
        self._refresh()
        return True

    def _ctrl(self, command):
        try:
            subprocess.Popen(
                ["playerctl", command],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        except Exception:
            pass
        GLib.timeout_add(180, lambda: self._refresh() or False)

    def _on_map(self, *_args):
        self.ready = True
        return False

    def _on_signal(self, *_args):
        self.close()
        return GLib.SOURCE_REMOVE

    def _on_backdrop_click(self, *_args):
        self.close()
        return True

    def _on_focus_out(self, *_args):
        if self.ready and not self.closing:
            self.close()
        return False

    def _on_key(self, _widget, event):
        kv = event.keyval
        if kv == Gdk.KEY_Escape:
            self.close()
            return True
        if kv == Gdk.KEY_space:
            self._ctrl("play-pause")
            return True
        if kv in (Gdk.KEY_Left, Gdk.KEY_Right):
            self._ctrl("previous" if kv == Gdk.KEY_Left else "next")
            return True
        return False

    def close(self):
        if self.closing:
            return
        self.closing = True
        cleanup_files()
        try:
            self.win.hide()
            self.backdrop.hide()
        except Exception:
            pass
        Gtk.main_quit()

    def run(self):
        Gtk.main()


if __name__ == "__main__":
    panel = MusicPanel()
    panel.run()
    cleanup_files()
EOF_WAYBAR_MUSIC_PANEL

write_file "${DEST}/waybar/scripts/driftwm-music-panel.sh" 755 <<'EOF_WAYBAR_MUSIC_PANEL_SH'
#!/usr/bin/env bash
# driftwm-music-panel.sh — ЛКМ по значку мелодии: открывает/закрывает компактный
# плеер под капсулой (driftwm-music-panel.py).
set -u
FLAG="${XDG_RUNTIME_DIR:-/tmp}/driftwm-music-panel.flag"
PIDFILE="${XDG_RUNTIME_DIR:-/tmp}/driftwm-music-panel.pid"
DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"

if [ -f "$FLAG" ]; then
  if [ -f "$PIDFILE" ]; then
    kill "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null || true
  fi
  rm -f "$FLAG" "$PIDFILE"
  exit 0
fi

touch "$FLAG"
python3 "$DIR/driftwm-music-panel.py"
rc=$?
rm -f "$FLAG" "$PIDFILE"
exit $rc
EOF_WAYBAR_MUSIC_PANEL_SH

write_file "${DEST}/waybar/scripts/driftwm-win-action.sh" 755 <<'EOF_WAYBAR_WINACTION'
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
EOF_WAYBAR_WINACTION

write_file "${DEST}/waybar/scripts/driftwm-stats.sh" 755 <<'EOF_WAYBAR_STATS'
#!/usr/bin/env bash
# driftwm-stats.sh — Waybar: CPU %, RAM %, температура (или диск %, если датчиков нет).
set -u
json() { jq -nc --arg text "$1" --arg tooltip "$2" --arg class "$3" \
  '{text: $text, tooltip: $tooltip, class: $class}'; }

read_cpu() { awk '/^cpu /{t=0; for (i=2; i<=NF; i++) t+=$i; print t, $5+$6}' /proc/stat; }
read -r t1 i1 < <(read_cpu)
sleep 0.25
read -r t2 i2 < <(read_cpu)
dt=$((t2 - t1)); di=$((i2 - i1))
if [ "$dt" -gt 0 ]; then cpu=$(( 100 * (dt - di) / dt )); else cpu=0; fi

mem_total=$(awk '/^MemTotal:/{print $2}' /proc/meminfo)
mem_avail=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)
if [ "${mem_total:-0}" -gt 0 ]; then ram=$(( 100 * (mem_total - mem_avail) / mem_total )); else ram=0; fi

temp=""
for z in /sys/class/thermal/thermal_zone*/temp /sys/class/hwmon/hwmon*/temp1_input; do
  [ -r "$z" ] || continue
  v="$(cat "$z" 2>/dev/null || true)"
  case "$v" in ''|*[!0-9-]*) continue ;; esac
  if [ "$v" -gt 1000 ]; then temp=$(( v / 1000 )); break; fi
done

disk="$(df --output=pcent / 2>/dev/null | tr -dc '0-9')"
if [ -n "$temp" ]; then
  third="󰔏 ${temp}°"; thirdtip="Температура: ${temp}°C"
else
  third="󰋊 ${disk:-0}%"; thirdtip="Диск /: ${disk:-0}% (датчиков температуры в ВМ нет)"
fi

json "󰻠 ${cpu}%  󰍛 ${ram}%  ${third}" \
  "CPU: ${cpu}%
RAM: ${ram}% ($(( (mem_total - mem_avail) / 1024 )) из $(( mem_total / 1024 )) МБ)
${thirdtip}
ЛКМ — обои и настройки" "stats"
EOF_WAYBAR_STATS

write_file "${DEST}/waybar/scripts/driftwm-weather.sh" 755 <<'EOF_WAYBAR_WEATHER'
#!/usr/bin/env bash
# driftwm-weather.sh — Waybar: текущая погода (Open-Meteo, без ключа API).
# Город/координаты — в ~/.config/driftwm-shell/weather.conf (LAT=... LON=... CITY=...).
set -u
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/driftwm-shell/weather.conf"
LAT="${WEATHER_LAT:-52.2869}"; LON="${WEATHER_LON:-104.2797}"; CITY="${WEATHER_CITY:-Иркутск}"
[ -f "$CONF" ] && . "$CONF"

CACHE="${XDG_RUNTIME_DIR:-/tmp}/driftwm-weather.json"
TTL=1200
now=$(date +%s)
mtime=$(stat -c %Y "$CACHE" 2>/dev/null || echo 0)
if [ ! -s "$CACHE" ] || [ $(( now - mtime )) -ge $TTL ]; then
  new="$(curl -fsS -m 7 "https://api.open-meteo.com/v1/forecast?latitude=${LAT}&longitude=${LON}&current=temperature_2m,weather_code,is_day&timezone=auto" 2>/dev/null || true)"
  if [ -n "$new" ] && printf '%s' "$new" | jq -e '.current.temperature_2m' >/dev/null 2>&1; then
    printf '%s' "$new" > "$CACHE"
  fi
fi

data="$(cat "$CACHE" 2>/dev/null || true)"
if [ -z "$data" ]; then
  jq -nc --arg t "󰖐  —°C" --arg tip "Погода недоступна (нужен интернет)" --arg c "off" \
    '{text: $t, tooltip: $tip, class: $c}'
  exit 0
fi

temp="$(printf '%s' "$data" | jq -r '.current.temperature_2m // empty' 2>/dev/null)"
code="$(printf '%s' "$data" | jq -r '.current.weather_code // 0' 2>/dev/null)"
isday="$(printf '%s' "$data" | jq -r '.current.is_day // 1' 2>/dev/null)"
[ -n "$temp" ] || { jq -nc '{text: "󰖐  —°C", tooltip: "Погода недоступна", class: "off"}'; exit 0; }

case "$code" in
  0) if [ "$isday" = 0 ]; then icon="󰖔"; desc="ясно"; else icon="󰖙"; desc="ясно"; fi ;;
  1|2) icon="󰖕"; desc="переменная облачность" ;;
  3) icon="󰖐"; desc="пасмурно" ;;
  45|48) icon="󰖑"; desc="туман" ;;
  51|53|55|56|57) icon="󰖗"; desc="морось" ;;
  61|63|66) icon="󰖗"; desc="дождь" ;;
  65|67|80|81|82) icon="󰖖"; desc="ливень" ;;
  71|73|75|77|85|86) icon="󰖘"; desc="снег" ;;
  95|96|99) icon="󰙾"; desc="гроза" ;;
  *) icon="󰖐"; desc="облачно" ;;
esac

tmp_int="$(printf '%s' "$data" | jq -r '.current.temperature_2m | round' 2>/dev/null || true)"
[ -n "$tmp_int" ] || tmp_int="$temp"
jq -nc --arg t "${icon}  ${tmp_int}°C" \
  --arg tip "${CITY}: ${desc}, ${temp}°C
Open-Meteo · обновление раз в 20 минут" --arg c "weather" \
  '{text: $t, tooltip: $tip, class: $c}'
EOF_WAYBAR_WEATHER

write_file "${DEST}/waybar/scripts/driftwm-dnd.sh" 755 <<'EOF_WAYBAR_DND'
#!/usr/bin/env bash
# driftwm-dnd.sh — Waybar: индикатор режима «не беспокоить» (swaync).
# swaync-client без запущенного swaync может ждать — таймаут и значение по умолчанию.
dnd="$(timeout 1 swaync-client -D -sw 2>/dev/null | head -1)"
[ "$dnd" = "true" ] || dnd="false"
if [ "$dnd" = "true" ]; then
  jq -nc '{text: "󰂛", tooltip: "Не беспокоить: ВКЛ\nЛКМ — выключить", class: "dnd"}'
else
  jq -nc '{text: "󰂚", tooltip: "Уведомления включены\nЛКМ — режим «не беспокоить»", class: "on"}'
fi
EOF_WAYBAR_DND

write_file "${DEST}/waybar/scripts/driftwm-clock.sh" 755 <<'EOF_WAYBAR_CLOCK'
#!/usr/bin/env bash
# driftwm-clock.sh — Waybar: часы с русской датой и календарём в подсказке.
# (Waybar clock печатает день недели в C-локали, поэтому форматируем через date/cal.)
export LC_TIME=ru_RU.UTF-8
now="$(date '+%H:%M  •  %a, %d.%m')"
cal_out="$(cal 2>/dev/null | sed -e 's/[[:space:]]*$//')"
jq -nc --arg text "$now" --arg tip "<tt>${cal_out}</tt>" \
  '{text: $text, tooltip: $tip, class: "clock"}'
EOF_WAYBAR_CLOCK

write_file "${DEST}/driftwm-shell/fuzzel.ini" 644 <<'EOF_FUZZEL_INI'
# Fuzzel — Liquid Glass Spotlight для driftwm
# ЛКМ/Enter — запустить, Esc — закрыть. Открывается по Super+Space / Super+D.
# Центр экрана, большие скругления, глянцевая кромка, тёмное стекло.

[main]
font=Inter:size=13
dpi-aware=no
prompt="  "
placeholder=Поиск приложений…
icons-enabled=yes
icon-theme=Adwaita
terminal=kitty -e
layer=overlay
anchor=center
width=56
lines=8
horizontal-pad=28
vertical-pad=22
inner-pad=14
image-size-ratio=0.45
use-bold=yes
match-mode=fzf
sort-result=yes

[colors]
# RGBA без '#': 141728 — тёмное стекло, e6 = 90% непрозрачности
background=141728e6
text=f2f4ffff
message=f2f4ffff
prompt=9fc4ffff
placeholder=8b93b5ff
input=ffffffff
match=9fc4ffff
selection=89b4fa40
selection-text=ffffffff
selection-match=d6e4ffff
counter=8b93b5ff
border=ffffff38

[border]
width=1
radius=26
selection-radius=14
EOF_FUZZEL_INI

write_file "${DEST}/driftwm-shell/kitty/kitty.conf" 644 <<'EOF_KITTY_CONF'
# ============================================================================
#  kitty — Catppuccin Mocha + Liquid Glass для driftwm
#  Размытие фона делает driftwm (window rule blur = true); здесь — прозрачность.
# ============================================================================

font_family      JetBrainsMono Nerd Font
bold_font        auto
italic_font      auto
font_size        12.5
adjust_line_height 115%

cursor_shape              beam
cursor_blink_interval     0.5
cursor_trail              1
scrollback_lines          10000
mouse_hide_wait           2.0

# Окно: без собственной рамки, крупные внутренние отступы
hide_window_decorations   yes
window_padding_width      18
window_margin_width       0
remember_window_size      no
initial_window_width      940
initial_window_height     580
window_resize_step_cells  2
confirm_os_window_close   0
enable_audio_bell         no

# Полупрозрачность (driftwm добавит blur по правилу для app_id = "kitty")
background_opacity        0.80
background_blur           28
background_tint           0.0

# Буфер обмена
clipboard_control         write-clipboard write-primary
map ctrl+shift+c          copy_to_clipboard
map ctrl+shift+v          paste_from_clipboard

# Вкладки (на случай нескольких)
tab_bar_edge              bottom
tab_bar_style             powerline
tab_bar_min_tabs          2
tab_title_template        "{index}: {title}"
tab_bar_background        #11111b

# ---------------------------------------------------------------------------
#  Палитра Catppuccin Mocha
# ---------------------------------------------------------------------------
foreground              #cdd6f4
background              #1e1e2e
cursor                  #f5e0dc
cursor_text_color       #1e1e2e
selection_background    #585b70
selection_foreground    #cdd6f4
url_color               #f5e0dc

active_border_color     #b4befe
inactive_border_color   #45475a
bell_border_color       #f9e2af

active_tab_background   #89b4fa
active_tab_foreground   #11111b
inactive_tab_background #181825
inactive_tab_foreground #cdd6f4

# black / red / green / yellow / blue / magenta / cyan / white
color0  #45475a
color1  #f38ba8
color2  #a6e3a1
color3  #f9e2af
color4  #89b4fa
color5  #f5c2e7
color6  #94e2d5
color7  #bac2de
color8  #585b70
color9  #f38ba8
color10 #a6e3a1
color11 #f9e2af
color12 #89b4fa
color13 #f5c2e7
color14 #94e2d5
color15 #a6adc8
EOF_KITTY_CONF

write_file "${DEST}/swaync/config.json" 644 <<'EOF_SWAYNC_CONFIG'
{
  "$schema": "/etc/xdg/swaync/configSchema.json",
  "positionX": "right",
  "positionY": "top",
  "layer": "overlay",
  "control-center-layer": "top",
  "cssPriority": "user",
  "notification-icon-size": 44,
  "notification-body-image-height": 80,
  "notification-body-image-width": 180,
  "timeout": 6,
  "timeout-low": 4,
  "timeout-critical": 0,
  "fit-to-screen": false,
  "control-center-width": 420,
  "control-center-height": 620,
  "control-center-margin-top": 62,
  "control-center-margin-bottom": 20,
  "control-center-margin-right": 16,
  "control-center-margin-left": 16,
  "notification-window-width": 380,
  "hide-on-action": true,
  "hide-on-clear": true,
  "transition-time": 200,
  "relative-timestamps": true,
  "keyboard-shortcuts": true,
  "image-visibility": "when-available",
  "script-fail-notify": true,
  "widgets": ["title", "dnd", "notifications"],
  "widget-config": {
    "title": {
      "text": "Уведомления",
      "clear-all-button": true,
      "button-text": "Очистить"
    },
    "dnd": {
      "text": "Не беспокоить"
    },
    "notifications": {
      "vexpand": true
    }
  }
}
EOF_SWAYNC_CONFIG

write_file "${DEST}/swaync/style.css" 644 <<'EOF_SWAYNC_CSS'
/* ==========================================================================
   SwayNotificationCenter — Liquid Glass для driftwm
   Полупрозрачные капсулы с глянцевым бликом, крупными скруглениями и
   тонкой светлой кромкой — в тон верхней панели и окнам.
   ========================================================================== */

* {
  font-family: "Inter", "JetBrainsMono Nerd Font", sans-serif;
  font-size: 13px;
  font-weight: 500;
  color: #f2f4ff;
  outline: none;
  text-shadow: 0 1px 2px rgba(0, 4, 18, 0.4);
}

/* --- Всплывающая карточка уведомления --- */
.floating-notifications,
.floating-notifications.background {
  background: transparent;
}

.notification-row {
  background: transparent;
  outline: none;
  margin: 8px 10px 0 10px;
}

.notification {
  background-color: rgba(18, 20, 36, 0.76);
  background-image: linear-gradient(180deg,
      rgba(255, 255, 255, 0.22) 0%,
      rgba(255, 255, 255, 0.06) 38%,
      rgba(255, 255, 255, 0.02) 60%,
      rgba(120, 160, 255, 0.10) 100%);
  border: 1px solid rgba(255, 255, 255, 0.26);
  border-radius: 22px;
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.48),
              inset 0 -1px 0 rgba(255, 255, 255, 0.08),
              0 16px 40px rgba(0, 0, 0, 0.5);
  padding: 0;
  margin: 0;
}

.notification-content {
  padding: 13px 15px;
  border-radius: 22px;
  background: transparent;
}

.notification-default-action {
  margin: 0;
  padding: 0;
  background: transparent;
  border: none;
  border-radius: 22px;
}

.summary {
  font-size: 13.5px;
  font-weight: 700;
  color: #ffffff;
}

.time {
  font-size: 11px;
  color: #9aa3c4;
  margin-right: 2px;
}

.body {
  font-size: 12.5px;
  font-weight: 400;
  color: #c3cbe8;
}

.notification image {
  border-radius: 14px;
}

.close-button {
  background: rgba(255, 255, 255, 0.10);
  background-image: linear-gradient(180deg, rgba(255, 255, 255, 0.25), rgba(255, 255, 255, 0.04));
  color: #f2f4ff;
  border: 1px solid rgba(255, 255, 255, 0.22);
  border-radius: 999px;
  margin: 8px;
  padding: 4px;
  min-width: 24px;
  min-height: 24px;
}
.close-button:hover {
  background: #f38ba8;
  background-image: none;
  color: #1e1e2e;
}

.notification-action,
.notification-inline-reply {
  background: rgba(255, 255, 255, 0.08);
  background-image: linear-gradient(180deg, rgba(255, 255, 255, 0.18), rgba(255, 255, 255, 0.03));
  color: #eef1fb;
  border: 1px solid rgba(255, 255, 255, 0.20);
  border-radius: 999px;
  padding: 6px 12px;
  margin: 6px;
}
.notification-action:hover {
  background: rgba(137, 180, 250, 0.30);
}

/* --- Центр уведомлений (панель справа) --- */
.control-center {
  background-color: rgba(16, 18, 34, 0.74);
  background-image: linear-gradient(180deg,
      rgba(255, 255, 255, 0.20) 0%,
      rgba(255, 255, 255, 0.05) 30%,
      rgba(255, 255, 255, 0.02) 65%,
      rgba(120, 160, 255, 0.10) 100%);
  border: 1px solid rgba(255, 255, 255, 0.26);
  border-radius: 26px;
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.46),
              inset 0 -1px 0 rgba(255, 255, 255, 0.08),
              0 20px 54px rgba(0, 0, 0, 0.55);
  padding: 12px;
}

.control-center-list {
  background: transparent;
}

.control-center .notification {
  background-color: rgba(255, 255, 255, 0.06);
  background-image: linear-gradient(180deg, rgba(255, 255, 255, 0.12), rgba(255, 255, 255, 0.02));
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.20);
  border: 1px solid rgba(255, 255, 255, 0.16);
  border-radius: 18px;
  margin: 6px 2px;
}

.widget-title {
  margin: 6px 8px 8px 8px;
  font-size: 15px;
  font-weight: 800;
}

.widget-title > button {
  background: rgba(255, 255, 255, 0.08);
  background-image: linear-gradient(180deg, rgba(255, 255, 255, 0.18), rgba(255, 255, 255, 0.03));
  border: 1px solid rgba(255, 255, 255, 0.20);
  border-radius: 999px;
  padding: 5px 14px;
  font-size: 12px;
  font-weight: 600;
  color: #dfe6ff;
}
.widget-title > button:hover {
  background: rgba(137, 180, 250, 0.30);
  color: #ffffff;
}

.widget-dnd {
  margin: 4px 8px 8px 8px;
  padding: 8px 12px;
  border-radius: 16px;
  background: rgba(255, 255, 255, 0.06);
  background-image: linear-gradient(180deg, rgba(255, 255, 255, 0.12), rgba(255, 255, 255, 0.02));
  border: 1px solid rgba(255, 255, 255, 0.14);
  font-size: 13px;
}

.widget-dnd > switch {
  background: rgba(255, 255, 255, 0.14);
  border-radius: 999px;
}
.widget-dnd > switch:checked {
  background: #89b4fa;
}
.widget-dnd > switch slider {
  background: #ffffff;
  border-radius: 999px;
}

.text-empty {
  color: #9aa3c4;
  font-size: 12.5px;
  padding: 24px 8px;
}
EOF_SWAYNC_CSS

write_file "${LOCALBIN}/driftwm-wifi.sh" 755 <<'EOF_BIN_WIFI'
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
EOF_BIN_WIFI

write_file "${LOCALBIN}/driftwm-bluetooth.sh" 755 <<'EOF_BIN_BT'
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
EOF_BIN_BT

write_file "${LOCALBIN}/driftwm-wallpaper.sh" 755 <<'EOF_BIN_WALLPAPER'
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
EOF_BIN_WALLPAPER

write_file "${LOCALBIN}/driftwm-settings.sh" 755 <<'EOF_BIN_SETTINGS'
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
EOF_BIN_SETTINGS

write_file "${LOCALBIN}/driftwm-screenshot.sh" 755 <<'EOF_BIN_SHOT'
#!/usr/bin/env bash
# driftwm-screenshot.sh — скриншот в буфер обмена.
#   region (по умолчанию) — выделить область (slurp) и скопировать
#   full                  — весь экран
set -u
notify() {
  command -v notify-send >/dev/null 2>&1 &&
    notify-send -a "Скриншот" "$@" >/dev/null 2>&1 || true
}
case "${1:-region}" in
  full)
    grim - | wl-copy && notify "Весь экран скопирован в буфер обмена"
    ;;
  *)
    geom="$(slurp -d 2>/dev/null)" || exit 0
    [ -n "$geom" ] || exit 0
    grim -g "$geom" - | wl-copy && notify "Область скопирована в буфер обмена"
    ;;
esac
EOF_BIN_SHOT

write_file "${LOCALBIN}/driftwm-settings-app" 755 <<'EOF_BIN_SETTINGS_APP'
#!/usr/bin/env bash
# Окно настроек driftwm (GTK3 + WebKit2GTK 4.1, интерфейс Liquid Glass).
# Запуск: driftwm-settings-app  (или через ⚙ в панели / ярлык «Настройки driftwm»).
exec python3 "$HOME/.local/share/driftwm-settings/app.py" "$@"
EOF_BIN_SETTINGS_APP

write_file "${LOCALBIN}/driftwm-fuzzel" 755 <<'EOF_BIN_FUZZEL'
#!/usr/bin/env bash
# driftwm-fuzzel — fuzzel только с конфигом driftwm (~/.config/driftwm-shell/fuzzel.ini).
# Не трогает ~/.config/fuzzel/fuzzel.ini (если fuzzel использует KDE/другая сессия).
exec fuzzel --config "$HOME/.config/driftwm-shell/fuzzel.ini" "$@"
EOF_BIN_FUZZEL

write_file "${LOCALBIN}/driftwm-launcher" 755 <<'EOF_BIN_LAUNCHER'
#!/usr/bin/env python3
# driftwm-launcher — свой Spotlight-лаунчер для driftwm (Liquid Glass).
# Заменяет fuzzel в роли лаунчера приложений (Super+Space / Super+D / ✦ в панели).
#
# Интерфейс: сверху — строка поиска, в центре слева — карточки программ,
# в центре справа — категории. Клавиатура: печатайте сразу, ↑↓ — выбор,
# Enter — запустить, Tab / Shift+Tab — категории, Esc — закрыть.
# Мышь: клик по программе — запуск, клик по категории — фильтр, клик мимо — закрыть.
#
# Технологии: Python 3 + GTK3 + gtk-layer-shell (Wayland overlay, эксклюзивная
# клавиатура), список приложений — из .desktop-файлов по XDG.
import json
import os
import re
import shlex
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

import gi

gi.require_version('Gtk', '3.0')
gi.require_version('Gdk', '3.0')
gi.require_version('GLibUnix', '2.0')
from gi.repository import Gdk, GdkPixbuf, GLib, GLibUnix, Gtk, Pango  # noqa: E402

try:
    gi.require_version('GtkLayerShell', '0.1')
    from gi.repository import GtkLayerShell  # noqa: E402
except Exception:  # noqa: BLE001
    GtkLayerShell = None

HOME = Path.home()
SHELL_DIR = Path(os.environ.get('XDG_CONFIG_HOME') or (HOME / '.config')) / 'driftwm-shell'
APPEARANCE_FILE = SHELL_DIR / 'appearance.json'
DEFAULT_ACCENT = '#89b4fa'

# ---------------------------------------------------------------------------
#  Категории: (id, название, иконка)
# ---------------------------------------------------------------------------
CATEGORIES = [
    ('all', 'Все', 'view-app-grid-symbolic'),
    ('dev', 'Разработка', 'applications-development-symbolic'),
    ('graphics', 'Графика', 'applications-graphics-symbolic'),
    ('internet', 'Интернет', 'applications-internet-symbolic'),
    ('games', 'Игры', 'applications-games-symbolic'),
    ('media', 'Медиа', 'applications-multimedia-symbolic'),
    ('office', 'Офис', 'applications-office-symbolic'),
    ('system', 'Система', 'applications-system-symbolic'),
    ('settings', 'Настройки', 'preferences-system-symbolic'),
    ('utilities', 'Утилиты', 'applications-utilities-symbolic'),
    ('other', 'Другое', 'applications-other-symbolic'),
]

# Соответствие Categories из .desktop → id категории (порядок важен: первое совпадение)
CATEGORY_MAP = [
    ('Development', 'dev'),
    ('Graphics', 'graphics'),
    ('Network', 'internet'),
    ('Game', 'games'),
    ('AudioVideo', 'media'),
    ('Office', 'office'),
    ('Settings', 'settings'),
    ('System', 'system'),
    ('Utility', 'utilities'),
]

FIELD_CODES = re.compile(r'%[fFuUdDnNickvm]')


def hex_to_rgb(value):
    h = (value or DEFAULT_ACCENT).strip().lstrip('#')
    if len(h) == 3:
        h = ''.join(c * 2 for c in h)
    try:
        return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
    except Exception:  # noqa: BLE001
        return 137, 180, 250


def rgba(rgb, alpha):
    return f'rgba({rgb[0]}, {rgb[1]}, {rgb[2]}, {alpha:.3f})'


def mix_hex(c1, c2, ratio):
    r1, g1, b1 = hex_to_rgb(c1)
    r2, g2, b2 = hex_to_rgb(c2)
    r = round(r1 * (1 - ratio) + r2 * ratio)
    g = round(g1 * (1 - ratio) + g2 * ratio)
    b = round(b1 * (1 - ratio) + b2 * ratio)
    return f'#{max(0, min(255, r)):02x}{max(0, min(255, g)):02x}{max(0, min(255, b)):02x}'


def load_appearance():
    design = 'liquid-glass'
    accent = DEFAULT_ACCENT
    width, height = 600, 660
    try:
        data = json.loads(APPEARANCE_FILE.read_text(encoding='utf-8'))
        if not isinstance(data, dict):
            data = {}
        value = data.get('design')
        if value in ('liquid-glass', 'material-you', 'apple-aqua', 'monochrome'):
            design = value
        value = data.get('accent')
        if isinstance(value, str) and re.fullmatch(r'#[0-9a-fA-F]{3}([0-9a-fA-F]{3})?', value):
            accent = value
        # размер лаунчера настраивается в приложении настроек (Внешний вид → Лаунчер)
        try:
            width = max(360, min(1600, int(data.get('launcher_width', width))))
        except Exception:  # noqa: BLE001
            pass
        try:
            height = max(320, min(1200, int(data.get('launcher_height', height))))
        except Exception:  # noqa: BLE001
            pass
    except Exception:  # noqa: BLE001
        pass
    return design, accent, width, height


def strip_field_codes(text):
    text = text.replace('%%', '\x00')
    text = FIELD_CODES.sub('', text)
    return text.replace('\x00', '%')


def split_exec(exec_line):
    """Разобрать строку Exec из .desktop в argv (с учётом кавычек и %-кодов)."""
    try:
        tokens = shlex.split(exec_line, posix=True)
    except ValueError:
        tokens = exec_line.split()
    out = []
    for tok in tokens:
        cleaned = strip_field_codes(tok)
        if cleaned != '' or tok == '':
            out.append(cleaned)
    return [t for t in out if t != '']


# ---------------------------------------------------------------------------
#  Приложения из .desktop
# ---------------------------------------------------------------------------
class App:
    __slots__ = ('id', 'name', 'generic', 'comment', 'keywords', 'categories',
                 'icon', 'exec', 'terminal', 'path', 'score')

    def __init__(self, **kw):
        for k in self.__slots__:
            setattr(self, k, kw.get(k))
        self.score = 0

    def haystack(self):
        return ' '.join(x for x in (self.name, self.generic, self.comment,
                                    self.keywords, self.id) if x)


def desktop_dirs():
    dirs = [Path(os.environ.get('XDG_DATA_HOME') or (HOME / '.local/share')) / 'applications',
            Path('/usr/local/share/applications'),
            Path('/usr/share/applications')]
    for p in (os.environ.get('XDG_DATA_DIRS') or '').split(':'):
        if p:
            dirs.append(Path(p) / 'applications')
    dirs += [HOME / '.local/share/flatpak/exports/share/applications',
             Path('/var/lib/flatpak/exports/share/applications')]
    seen, out = set(), []
    for d in dirs:
        key = str(d)
        if key not in seen and d.is_dir():
            seen.add(key)
            out.append(d)
    return out


def detect_lang():
    raw = (os.environ.get('LC_ALL') or os.environ.get('LC_MESSAGES')
           or os.environ.get('LANG') or 'ru_RU.UTF-8')
    raw = raw.split('.')[0]
    full = raw if '_' in raw else raw + '_' + raw.upper()
    return full, raw.split('_')[0]


LANG_FULL, LANG_SHORT = detect_lang()


def kf_bool(kf, group, key, default=False):
    try:
        if not kf.has_key(group, key):
            return default
        return bool(kf.get_boolean(group, key))
    except Exception:  # noqa: BLE001
        return default


def kf_get(kf, group, key):
    """Локализованное значение ключа: Name[ru_RU] → Name[ru] → Name."""
    for k in (f'{key}[{LANG_FULL}]', f'{key}[{LANG_SHORT}]', key):
        try:
            v = kf.get_string(group, k)
        except Exception:  # noqa: BLE001
            v = None
        if v:
            return v.strip()
    return ''


def pick_category(cats):
    tokens = [c.strip() for c in (cats or '').split(';') if c.strip()]
    for needle, cid in CATEGORY_MAP:
        for t in tokens:
            if t == needle or t.startswith(needle + '-'):
                return cid
    return 'other'


def load_apps():
    apps, seen_ids = [], set()
    for d in desktop_dirs():
        try:
            entries = sorted(d.iterdir(), key=lambda p: p.name.lower())
        except Exception:  # noqa: BLE001
            continue
        for path in entries:
            if path.suffix != '.desktop' or not path.is_file():
                continue
            if path.name in seen_ids:
                continue
            try:
                kf = GLib.KeyFile.new()
                kf.load_from_file(str(path), GLib.KeyFileFlags.NONE)
                if kf_get(kf, 'Desktop Entry', 'Type') != 'Application':
                    continue
                if kf_bool(kf, 'Desktop Entry', 'NoDisplay') or kf_bool(kf, 'Desktop Entry', 'Hidden'):
                    continue
                only = kf_get(kf, 'Desktop Entry', 'OnlyShowIn')
                if only and 'driftwm' not in [x.strip() for x in only.split(';')]:
                    continue
                notshow = kf_get(kf, 'Desktop Entry', 'NotShowIn')
                if notshow and 'driftwm' in [x.strip() for x in notshow.split(';')]:
                    continue
                name = kf_get(kf, 'Desktop Entry', 'Name')
                exec_line = kf_get(kf, 'Desktop Entry', 'Exec')
                if not name or not exec_line:
                    continue
                terminal = kf_bool(kf, 'Desktop Entry', 'Terminal')
                try_exec = kf_get(kf, 'Desktop Entry', 'TryExec')
                if try_exec and not (shutil.which(try_exec) or os.path.exists(try_exec)):
                    continue
                cats = kf_get(kf, 'Desktop Entry', 'Categories')
                argv = split_exec(exec_line)
                if not argv:
                    continue
                if not terminal and not (shutil.which(argv[0]) or os.path.exists(argv[0])):
                    continue
                icon = kf_get(kf, 'Desktop Entry', 'Icon') or 'application-x-executable'
                seen_ids.add(path.name)
                apps.append(App(
                    id=path.name,
                    name=name,
                    generic=kf_get(kf, 'Desktop Entry', 'GenericName'),
                    comment=kf_get(kf, 'Desktop Entry', 'Comment'),
                    keywords=kf_get(kf, 'Desktop Entry', 'Keywords'),
                    categories=cats,
                    icon=icon,
                    exec=argv,
                    terminal=terminal,
                    path=str(path),
                ))
            except Exception:  # noqa: BLE001
                continue
    apps.sort(key=lambda a: a.name.casefold())
    return apps


# ---------------------------------------------------------------------------
#  Нечёткий поиск (fzf-подобный)
# ---------------------------------------------------------------------------
def fuzzy_score_one(query, text):
    """Вернуть score (>0) или None, если query не подпоследовательность text."""
    if not query:
        return 0
    q, t = query.casefold(), text.casefold()
    if q == t:
        return 1000
    idx = t.find(q)
    if idx == 0:
        return 800 + min(len(q) * 6, 120)
    if idx > 0:
        bonus = 300 if (idx == 0 or t[idx - 1] in ' -_/(' or text[idx].isupper()) else 180
        return bonus + min(len(q) * 4, 100) - min(idx, 40)
    best = None
    ti = 0
    prev = -2
    total = 0
    for qi, ch in enumerate(q):
        found = t.find(ch, ti)
        if found == -1:
            return None
        if found == prev + 1:
            total += 14
        if found == 0 or t[found - 1] in ' -_/(' or text[found].isupper():
            total += 9
        if qi == 0 and found < 12:
            total += 6 - found // 2
        total -= min(found - prev - 1, 12)
        prev = found
        ti = found + 1
    best = max(1, total + 8)
    return best


def match_score(app, tokens):
    if not tokens:
        return 0
    total = 0
    fields = [app.name, app.generic, app.comment, app.keywords, app.id]
    for tok in tokens:
        best = None
        if app.name.casefold().startswith(tok):
            best = 900
        else:
            for weight, field in zip((1.0, 0.62, 0.45, 0.4, 0.5), fields):
                if not field:
                    continue
                sc = fuzzy_score_one(tok, field)
                if sc is not None:
                    val = sc * weight
                    if best is None or val > best:
                        best = val
        if best is None:
            return None
        total += best
    return total


# ---------------------------------------------------------------------------
#  CSS
# ---------------------------------------------------------------------------
def build_css(accent, design='liquid-glass'):
    eff_hex = '#e6e8ee' if design == 'monochrome' else accent
    eff = hex_to_rgb(eff_hex)
    a28 = rgba(eff, 0.28)
    a92 = rgba(eff, 0.92)
    base = """
* { font-family: Inter, "JetBrainsMono Nerd Font", "Adwaita Sans", sans-serif; }
window.launcher-root { background-color: transparent; }
.dim { background-color: rgba(0, 0, 0, 0.28); }

/* Жидкое стекло: нейтральная полупрозрачная база (без синевы и градиентов),
   глянцевый блик сверху, тонкая светлая кромка и мягкая тень. */
.panel {
  background-color: rgba(24, 24, 26, 0.46);
  border: 1px solid rgba(255, 255, 255, 0.30);
  border-radius: 32px;
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.62),
              inset 0 -1px 0 rgba(255, 255, 255, 0.12),
              inset 0 0 30px rgba(255, 255, 255, 0.045),
              0 26px 70px rgba(0, 0, 0, 0.52);
}

.search-wrap {
  margin: 16px 16px 12px 16px;
  background-color: rgba(255, 255, 255, 0.085);
  border: 1px solid rgba(255, 255, 255, 0.18);
  border-radius: 999px;
  padding: 4px 18px 4px 16px;
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.38);
}
.search-wrap:focus-within {
  background-color: rgba(255, 255, 255, 0.12);
  border-color: rgba(255, 255, 255, 0.44);
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.46),
              0 0 0 3px rgba(255, 255, 255, 0.07);
}
.search-icon { color: rgba(255, 255, 255, 0.82); margin-right: 10px; }
.search-placeholder { color: rgba(255, 255, 255, 0.44); font-size: 18px; font-weight: 500; }
entry.search {
  background-color: transparent;
  background-image: none;
  border: none;
  box-shadow: none;
  color: #f7f7f9;
  font-size: 18px;
  font-weight: 500;
  padding: 10px 0 10px 0;
  caret-color: #ffffff;
  min-height: 26px;
}
entry.search selection { background-color: rgba(255, 255, 255, 0.30); color: #ffffff; }
.esc-hint { color: rgba(255, 255, 255, 0.38); font-size: 11px; font-weight: 600; margin-left: 6px; }

.divider { background-color: rgba(255, 255, 255, 0.085); min-height: 1px; }

.apps-scroll { padding: 10px 10px 6px 14px; }
.apps-scroll scrollbar slider {
  background-color: rgba(255, 255, 255, 0.15);
  border-radius: 6px;
  min-width: 5px;
}
list.apps, list.apps row { background-color: transparent; }
list.apps row {
  padding: 0;
  margin: 0 0 4px 0;
  border-radius: 16px;
  border: 1px solid transparent;
}
list.apps row:hover { background-color: rgba(255, 255, 255, 0.075); }
list.apps row:selected {
  background-color: rgba(255, 255, 255, 0.19);
  border-color: rgba(255, 255, 255, 0.42);
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.46);
}
.app-card { padding: 7px 12px 7px 9px; }
.icon-tile {
  background-color: rgba(255, 255, 255, 0.08);
  border: 1px solid rgba(255, 255, 255, 0.14);
  border-radius: 11px;
  padding: 6px;
  min-width: 34px;
  min-height: 34px;
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.22);
}
list.apps row:selected .icon-tile {
  background-color: rgba(255, 255, 255, 0.16);
  border-color: rgba(255, 255, 255, 0.30);
}
.app-name { color: #f7f7f9; font-size: 13px; font-weight: 600; }
.app-comment { color: rgba(255, 255, 255, 0.46); font-size: 11px; font-weight: 500; }

.empty-box { padding: 36px; }
.empty-icon { color: rgba(255, 255, 255, 0.28); margin-bottom: 10px; }
.empty-title { color: rgba(255, 255, 255, 0.90); font-size: 16px; font-weight: 600; }
.empty-sub { color: rgba(255, 255, 255, 0.46); font-size: 12px; }

/* Нижняя панель вкладок-категорий — тоже жидкое стекло */
.tabs-wrap {
  margin: 4px 14px 14px 14px;
  background-color: rgba(255, 255, 255, 0.065);
  border: 1px solid rgba(255, 255, 255, 0.16);
  border-radius: 999px;
  padding: 4px;
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.34),
              inset 0 -1px 0 rgba(255, 255, 255, 0.06),
              0 6px 18px rgba(0, 0, 0, 0.20);
}
.tabs-box, .tabs-box flowboxchild { background-color: transparent; padding: 0; }
button.tab {
  background-color: transparent;
  background-image: none;
  border: 1px solid transparent;
  border-radius: 999px;
  box-shadow: none;
  padding: 6px 12px;
  margin: 0;
  min-height: 0;
  color: rgba(255, 255, 255, 0.68);
  font-size: 12px;
  font-weight: 600;
  text-shadow: none;
  outline: none;
}
button.tab:hover { background-color: rgba(255, 255, 255, 0.09); color: #ffffff; }
button.tab.active {
  background-color: rgba(255, 255, 255, 0.24);
  border-color: rgba(255, 255, 255, 0.46);
  color: #ffffff;
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.58);
}
"""
    extra = []
    if design == 'liquid-glass':
        extra.append(f"""
.search-wrap:focus-within {{ border-color: {a92}; }}
list.apps row:selected {{ background-color: {a28}; border-color: {a92}; }}
button.tab.active {{ background-color: {a28}; border-color: {a92}; }}
""")
    elif design == 'material-you':
        surface = rgba(hex_to_rgb(mix_hex('#121424', eff_hex, 0.16)), 0.94)
        border = rgba(eff, 0.32)
        extra.append(f"""
.panel {{
  background-color: {surface};
  background-image: none;
  border: 1px solid {border};
  box-shadow: 0 10px 30px rgba(0, 0, 0, 0.42), inset 0 1px 0 rgba(255, 255, 255, 0.05);
}}
.search-wrap {{ background-color: {rgba(eff, 0.10)}; border-color: {border}; box-shadow: none; }}
.search-wrap:focus-within {{ border-color: {a92}; box-shadow: 0 0 0 3px {rgba(eff, 0.14)}; }}
.tabs-wrap {{ background-color: {rgba(eff, 0.08)}; border-color: {border}; box-shadow: none; }}
list.apps row:hover {{ background-color: {rgba(eff, 0.14)}; }}
list.apps row:selected {{ background-color: {a28}; border-color: {a92}; box-shadow: none; }}
.icon-tile {{ background-color: {rgba(eff, 0.12)}; border-color: {rgba(eff, 0.28)}; box-shadow: none; }}
list.apps row:selected .icon-tile {{ background-color: {rgba(eff, 0.20)}; border-color: {rgba(eff, 0.48)}; }}
button.tab:hover {{ background-color: {rgba(eff, 0.14)}; }}
button.tab.active {{ background-color: {a28}; border-color: {a92}; box-shadow: none; }}
""")
    elif design == 'apple-aqua':
        surface = rgba(hex_to_rgb(mix_hex('#0b2a45', eff_hex, 0.12)), 0.92)
        extra.append(f"""
.panel {{
  background-color: {surface};
  background-image: linear-gradient(180deg, rgba(255, 255, 255, 0.36) 0%, rgba(255, 255, 255, 0.12) 40%, rgba(190, 230, 255, 0.14) 100%);
  border: 1px solid rgba(205, 238, 255, 0.55);
  box-shadow: 0 12px 34px rgba(0, 0, 0, 0.42), inset 0 1px 0 rgba(255, 255, 255, 0.74), inset 0 -1px 0 rgba(140, 210, 255, 0.26);
}}
.search-wrap {{ background-color: rgba(255, 255, 255, 0.12); border-color: rgba(205, 238, 255, 0.42); }}
.search-wrap:focus-within {{ border-color: {a92}; box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.55), 0 0 0 3px {rgba(eff, 0.12)}; }}
.tabs-wrap {{ background-color: rgba(255, 255, 255, 0.10); border-color: rgba(205, 238, 255, 0.42);
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.50), 0 6px 18px rgba(0, 0, 0, 0.20); }}
list.apps row:hover {{ background-color: {rgba(eff, 0.16)}; }}
list.apps row:selected {{ background-color: {a28}; border-color: rgba(220, 245, 255, 0.72); }}
.icon-tile {{ background-color: rgba(255, 255, 255, 0.14); border-color: rgba(205, 238, 255, 0.35); }}
list.apps row:selected .icon-tile {{ background-color: {rgba(eff, 0.22)}; border-color: rgba(220, 245, 255, 0.60); }}
button.tab.active {{ background-color: {a28}; border-color: rgba(220, 245, 255, 0.72); }}
""")
    elif design == 'monochrome':
        extra.append(f"""
.panel {{
  background-color: {rgba(hex_to_rgb('#121316'), 0.94)};
  background-image: none;
  border: 1px solid rgba(255, 255, 255, 0.20);
  box-shadow: none;
}}
.search-wrap {{ background-color: rgba(255, 255, 255, 0.07); border-color: rgba(255, 255, 255, 0.18); box-shadow: none; }}
.search-wrap:focus-within {{ border-color: rgba(255, 255, 255, 0.45); box-shadow: none; }}
.divider {{ background-color: rgba(255, 255, 255, 0.12); }}
.tabs-wrap {{ background-color: rgba(255, 255, 255, 0.06); border-color: rgba(255, 255, 255, 0.18); box-shadow: none; }}
list.apps row:hover {{ background-color: rgba(255, 255, 255, 0.10); }}
list.apps row:selected {{ background-color: rgba(255, 255, 255, 0.14); border-color: rgba(255, 255, 255, 0.45); box-shadow: none; }}
.icon-tile {{ background-color: rgba(255, 255, 255, 0.08); border-color: rgba(255, 255, 255, 0.16); box-shadow: none; }}
list.apps row:selected .icon-tile {{ background-color: rgba(255, 255, 255, 0.16); border-color: rgba(255, 255, 255, 0.35); }}
.app-name, .empty-title {{ color: #ffffff; }}
.app-comment, .empty-sub {{ color: rgba(255, 255, 255, 0.62); }}
button.tab {{ color: rgba(255, 255, 255, 0.72); }}
button.tab:hover {{ background-color: rgba(255, 255, 255, 0.10); }}
button.tab.active {{ background-color: rgba(255, 255, 255, 0.22); border-color: rgba(255, 255, 255, 0.50); box-shadow: none; }}
""")
    return base + ''.join(extra)


def make_icon(name, size, fallback='application-x-executable'):
    """Gtk.Image по имени темы или пути к файлу значка."""
    theme = Gtk.IconTheme.get_default()
    if name and os.path.isabs(name) and os.path.exists(name):
        try:
            pb = GdkPixbuf.Pixbuf.new_from_file_at_size(name, size, size)
            return Gtk.Image.new_from_pixbuf(pb)
        except Exception:  # noqa: BLE001
            pass
    if name and theme.has_icon(name):
        return _sized_icon(theme, name, size)
    return _sized_icon(theme, fallback, size)


def _sized_icon(theme, name, size):
    try:
        info = theme.lookup_icon(name, size, Gtk.IconLookupFlags.FORCE_SIZE)
        if info is not None:
            pb = info.load_icon()
            if pb is not None:
                if pb.get_width() != size or pb.get_height() != size:
                    pb = pb.scale_simple(size, size, GdkPixbuf.InterpType.BILINEAR)
                return Gtk.Image.new_from_pixbuf(pb)
    except Exception:  # noqa: BLE001
        pass
    img = Gtk.Image.new_from_icon_name(name, Gtk.IconSize.DIALOG)
    img.set_pixel_size(size)
    return img


class Launcher:
    def __init__(self):
        self.design, self.accent, self.width, self.height = load_appearance()
        self.apps = load_apps()
        self.cur_cat = 'all'
        self.query = ''
        self.visible = []
        self._search_timer = 0
        self._building = False
        self._closing = False

        self._build_css()
        self._build_window()
        self._build_ui()
        self._fill_categories()
        self._refresh()

    # ---------------------------------------------------------------- CSS
    def _build_css(self):
        provider = Gtk.CssProvider()
        try:
            provider.load_from_data(build_css(self.accent, self.design).encode('utf-8'))
        except Exception as e:  # noqa: BLE001
            print(f'driftwm-launcher: CSS: {e}', file=sys.stderr)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

    # ------------------------------------------------------------- window
    def _build_window(self):
        self.win = Gtk.Window(title='driftwm-launcher')
        self.win.set_decorated(False)
        self.win.set_app_paintable(True)
        self.win.set_skip_taskbar_hint(True)
        self.win.set_skip_pager_hint(True)
        self.win.get_style_context().add_class('launcher-root')
        screen = self.win.get_screen()
        visual = screen.get_rgba_visual()
        if visual is not None:
            self.win.set_visual(visual)

        if GtkLayerShell is not None:
            try:
                GtkLayerShell.init_for_window(self.win)
                GtkLayerShell.set_namespace(self.win, 'driftwm-launcher')
                GtkLayerShell.set_layer(self.win, GtkLayerShell.Layer.OVERLAY)
                for edge in (GtkLayerShell.Edge.TOP, GtkLayerShell.Edge.BOTTOM,
                             GtkLayerShell.Edge.LEFT, GtkLayerShell.Edge.RIGHT):
                    GtkLayerShell.set_anchor(self.win, edge, True)
                GtkLayerShell.set_keyboard_mode(self.win, GtkLayerShell.KeyboardMode.EXCLUSIVE)
                GtkLayerShell.set_exclusive_zone(self.win, 0)
            except Exception as e:  # noqa: BLE001
                print(f'driftwm-launcher: layer-shell: {e}', file=sys.stderr)
        else:
            # запасной режим без gtk-layer-shell (обычное окно)
            self.win.set_default_size(self.width, self.height)

        self.win.connect('destroy', Gtk.main_quit)
        self.win.connect('key-press-event', self._on_key)
        self.win.connect('delete-event', lambda *a: self._close() or True)

    # ------------------------------------------------------------------ UI
    def _build_ui(self):
        overlay = Gtk.Overlay()
        self.win.add(overlay)

        dim = Gtk.EventBox()
        dim.get_style_context().add_class('dim')
        dim.set_visible_window(True)
        dim.connect('button-press-event', lambda *a: self._close() or True)
        overlay.add(dim)

        # Компактная вертикальная панель: поиск сверху, программы в центре,
        # панель вкладок-категорий внизу.
        panel = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        panel.get_style_context().add_class('panel')
        panel.set_size_request(self.width, self.height)
        panel.set_halign(Gtk.Align.CENTER)
        panel.set_valign(Gtk.Align.CENTER)
        overlay.add_overlay(panel)
        overlay.set_overlay_pass_through(dim, False)
        self.panel = panel

        # --- Поиск (верхняя часть)
        search_wrap = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=0)
        search_wrap.get_style_context().add_class('search-wrap')
        search_icon = Gtk.Image.new_from_icon_name('system-search-symbolic', Gtk.IconSize.LARGE_TOOLBAR)
        search_icon.set_pixel_size(20)
        search_icon.set_valign(Gtk.Align.CENTER)
        search_icon.get_style_context().add_class('search-icon')
        search_wrap.pack_start(search_icon, False, False, 0)

        self.entry = Gtk.Entry()
        self.entry.get_style_context().add_class('search')
        self.entry.set_has_frame(False)
        self.entry.connect('changed', self._on_search_changed)
        self.entry.connect('activate', self._on_entry_activate)
        self.entry.connect('icon-press', self._on_clear_icon)
        self.entry.connect('key-press-event', self._on_entry_key)

        entry_overlay = Gtk.Overlay()
        entry_overlay.set_hexpand(True)
        entry_overlay.add(self.entry)
        self.placeholder = Gtk.Label(label='Поиск приложений…')
        self.placeholder.get_style_context().add_class('search-placeholder')
        self.placeholder.set_halign(Gtk.Align.START)
        self.placeholder.set_valign(Gtk.Align.CENTER)
        self.placeholder.set_margin_start(2)
        self.placeholder.set_can_focus(False)
        entry_overlay.add_overlay(self.placeholder)
        entry_overlay.set_overlay_pass_through(self.placeholder, True)
        search_wrap.pack_start(entry_overlay, True, True, 0)

        hint = Gtk.Label(label='esc')
        hint.get_style_context().add_class('esc-hint')
        hint.set_valign(Gtk.Align.CENTER)
        search_wrap.pack_end(hint, False, False, 0)
        panel.pack_start(search_wrap, False, False, 0)

        div = Gtk.Box()
        div.get_style_context().add_class('divider')
        panel.pack_start(div, False, False, 0)

        # --- Центр: вертикальный список программ
        self.apps_stack = Gtk.Stack()
        self.apps_stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self.apps_stack.set_transition_duration(120)
        self.apps_stack.set_hexpand(True)
        self.apps_stack.set_vexpand(True)

        scroll = Gtk.ScrolledWindow()
        scroll.get_style_context().add_class('apps-scroll')
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        scroll.set_vexpand(True)
        scroll.set_hexpand(True)
        self.apps_list = Gtk.ListBox()
        self.apps_list.get_style_context().add_class('apps')
        self.apps_list.set_selection_mode(Gtk.SelectionMode.SINGLE)
        self.apps_list.set_activate_on_single_click(True)
        self.apps_list.set_valign(Gtk.Align.START)
        self.apps_list.set_halign(Gtk.Align.FILL)
        self.apps_list.set_can_focus(True)
        self.apps_list.connect('row-activated', self._on_row_activated)
        self.apps_list.connect('selected-rows-changed', self._on_selection_changed)
        self.apps_list.connect('key-press-event', self._on_list_key)
        scroll.add(self.apps_list)
        self.scroll = scroll
        self.apps_stack.add_named(scroll, 'apps')

        empty = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        empty.get_style_context().add_class('empty-box')
        empty.set_valign(Gtk.Align.CENTER)
        empty.set_halign(Gtk.Align.CENTER)
        eicon = Gtk.Image.new_from_icon_name('system-search-symbolic', Gtk.IconSize.DIALOG)
        eicon.set_pixel_size(48)
        eicon.get_style_context().add_class('empty-icon')
        etitle = Gtk.Label(label='Ничего не найдено')
        etitle.get_style_context().add_class('empty-title')
        esub = Gtk.Label(label='Измените запрос или выберите другую вкладку')
        esub.get_style_context().add_class('empty-sub')
        empty.pack_start(eicon, False, False, 0)
        empty.pack_start(etitle, False, False, 0)
        empty.pack_start(esub, False, False, 0)
        self.apps_stack.add_named(empty, 'empty')
        panel.pack_start(self.apps_stack, True, True, 0)

        # --- Нижняя панель вкладок (категории) в стиле жидкого стекла
        tabs_wrap = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
        tabs_wrap.get_style_context().add_class('tabs-wrap')
        tabs_wrap.set_halign(Gtk.Align.FILL)
        self.tabs_box = Gtk.FlowBox()
        self.tabs_box.get_style_context().add_class('tabs-box')
        self.tabs_box.set_selection_mode(Gtk.SelectionMode.NONE)
        self.tabs_box.set_homogeneous(False)
        self.tabs_box.set_max_children_per_line(12)
        self.tabs_box.set_row_spacing(2)
        self.tabs_box.set_column_spacing(2)
        self.tabs_box.set_halign(Gtk.Align.FILL)
        self.tabs_box.set_valign(Gtk.Align.CENTER)
        tabs_wrap.pack_start(self.tabs_box, True, True, 0)
        panel.pack_end(tabs_wrap, False, False, 0)

        self._tab_buttons = {}
        self._cat_order = [c[0] for c in CATEGORIES]

    # ------------------------------------------------------------ categories
    def _cat_counts(self):
        counts = {c[0]: 0 for c in CATEGORIES}
        for app in self.apps:
            counts[self._app_cat(app)] += 1
            counts['all'] += 1
        return counts

    @staticmethod
    def _app_cat(app):
        return pick_category(app.categories)

    def _fill_categories(self):
        counts = self._cat_counts()
        for cid, title, _icon in CATEGORIES:
            if cid != 'all' and counts.get(cid, 0) == 0:
                continue
            btn = Gtk.Button(label=title)
            btn.set_relief(Gtk.ReliefStyle.NONE)
            btn.set_can_focus(False)
            btn.set_focus_on_click(False)
            btn.get_style_context().add_class('tab')
            btn.connect('clicked', self._on_tab_clicked, cid)
            self.tabs_box.add(btn)
            self._tab_buttons[cid] = btn
        btn = self._tab_buttons.get('all')
        if btn is not None:
            btn.get_style_context().add_class('active')
        self.tabs_box.show_all()

    def _on_tab_clicked(self, _btn, cid):
        self._select_category(cid, focus_entry=True, scroll_tab=False)

    def _select_category(self, cid, focus_entry=False, scroll_tab=True):
        if cid not in self._tab_buttons:
            return
        if cid != self.cur_cat:
            old = self._tab_buttons.get(self.cur_cat)
            if old is not None:
                old.get_style_context().remove_class('active')
            self.cur_cat = cid
            btn = self._tab_buttons[cid]
            btn.get_style_context().add_class('active')
            self._refresh()
        if focus_entry:
            self.entry.grab_focus()

    # ---------------------------------------------------------------- refresh
    def _on_search_changed(self, entry):
        if self._search_timer:
            GLib.source_remove(self._search_timer)
        self.query = entry.get_text()
        if hasattr(self, 'placeholder'):
            self.placeholder.set_visible(not self.query)
        icon = 'edit-clear-symbolic' if self.query else None
        entry.set_icon_from_icon_name(Gtk.EntryIconPosition.SECONDARY, icon)
        if icon:
            entry.set_icon_activatable(Gtk.EntryIconPosition.SECONDARY, True)
        self._search_timer = GLib.timeout_add(35, self._apply_search)

    def _apply_search(self):
        self._search_timer = 0
        self._refresh()
        return False

    def _on_clear_icon(self, entry, pos, event):
        entry.set_text('')
        entry.grab_focus()

    def _refresh(self):
        tokens = [t for t in self.query.casefold().split() if t]
        items = []
        for app in self.apps:
            if self.cur_cat != 'all' and self._app_cat(app) != self.cur_cat:
                continue
            sc = match_score(app, tokens)
            if sc is None:
                continue
            app.score = sc
            items.append(app)
        if tokens:
            items.sort(key=lambda a: (-a.score, a.name.casefold()))
        else:
            items.sort(key=lambda a: a.name.casefold())
        self.visible = items
        self._rebuild_list(items)

    def _rebuild_list(self, items):
        self._building = True
        for child in self.apps_list.get_children():
            self.apps_list.remove(child)
            child.destroy()
        if not items:
            self.apps_stack.set_visible_child_name('empty')
            self._building = False
            return
        for app in items:
            row = Gtk.ListBoxRow()
            row.app = app
            card = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=11)
            card.get_style_context().add_class('app-card')
            tile = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
            tile.get_style_context().add_class('icon-tile')
            tile.set_valign(Gtk.Align.CENTER)
            ic = make_icon(app.icon, 26)
            ic.set_valign(Gtk.Align.CENTER)
            ic.set_halign(Gtk.Align.CENTER)
            tile.pack_start(ic, True, True, 0)
            card.pack_start(tile, False, False, 0)

            text = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
            text.set_valign(Gtk.Align.CENTER)
            text.set_hexpand(True)
            name = Gtk.Label(label=app.name)
            name.set_halign(Gtk.Align.START)
            name.set_ellipsize(Pango.EllipsizeMode.END)
            name.set_max_width_chars(34)
            name.get_style_context().add_class('app-name')
            sub = app.comment or app.generic or 'Приложение'
            comment = Gtk.Label(label=sub)
            comment.set_halign(Gtk.Align.START)
            comment.set_ellipsize(Pango.EllipsizeMode.END)
            comment.set_max_width_chars(44)
            comment.get_style_context().add_class('app-comment')
            text.pack_start(name, False, False, 0)
            text.pack_start(comment, False, False, 0)
            card.pack_start(text, True, True, 0)
            row.add(card)
            self.apps_list.add(row)
        self.apps_list.show_all()
        self.apps_stack.set_visible_child_name('apps')
        self._building = False
        first = self.apps_list.get_row_at_index(0)
        if first is not None:
            self.apps_list.select_row(first)
        self.scroll.get_vadjustment().set_value(0)

    def _on_selection_changed(self, lb):
        if self._building:
            return
        row = lb.get_selected_row()
        if row is None:
            return
        alloc = row.get_allocation()
        vadj = self.scroll.get_vadjustment()
        top, bottom = alloc.y, alloc.y + alloc.height + 6
        if top < vadj.get_value():
            vadj.set_value(top)
        elif bottom > vadj.get_value() + vadj.get_page_size():
            vadj.set_value(max(0, bottom - vadj.get_page_size()))

    # --------------------------------------------------------------- events
    def _cycle_category(self, step):
        present = [cid for cid in self._cat_order if cid in self._tab_buttons]
        if not present:
            return
        try:
            idx = present.index(self.cur_cat)
        except ValueError:
            idx = 0
        nxt = present[(idx + step) % len(present)]
        self._select_category(nxt, focus_entry=False, scroll_tab=True)

    def _on_entry_activate(self, entry):
        self._launch_selected()

    def _on_row_activated(self, lb, row):
        app = getattr(row, 'app', None)
        if app is not None:
            self._launch(app)

    def _on_entry_key(self, widget, event):
        kv = event.keyval
        if kv in (Gdk.KEY_Down, Gdk.KEY_KP_Down):
            self._focus_list()
            return True
        if kv in (Gdk.KEY_Up, Gdk.KEY_KP_Up):
            return True
        if kv == Gdk.KEY_Page_Down:
            self._cycle_category(1)
            return True
        if kv == Gdk.KEY_Page_Up:
            self._cycle_category(-1)
            return True
        return False

    def _focus_list(self):
        if not self.visible:
            return
        if self.apps_list.get_selected_row() is None:
            first = self.apps_list.get_row_at_index(0)
            if first is not None:
                self.apps_list.select_row(first)
        self.apps_list.grab_focus()

    def _on_list_key(self, widget, event):
        kv = event.keyval
        if kv in (Gdk.KEY_Up, Gdk.KEY_KP_Up):
            row = self.apps_list.get_selected_row()
            if row is not None and row.get_index() == 0:
                self.entry.grab_focus()
                self.entry.set_position(-1)
                return True
        if kv in (Gdk.KEY_Return, Gdk.KEY_KP_Enter):
            self._launch_selected()
            return True
        # Печать при фокусе в списке — сразу в поиск
        if event.string and event.string.isprintable() and not (event.state & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.MOD1_MASK)):
            self.entry.grab_focus()
            self.entry.set_position(-1)
            self.entry.insert_text(event.string, -1)
            return True
        return False

    def _on_key(self, widget, event):
        kv = event.keyval
        if kv == Gdk.KEY_Escape:
            self._close()
            return True
        if kv == Gdk.KEY_Tab:
            self._cycle_category(1)
            return True
        if kv == Gdk.KEY_ISO_Left_Tab:
            self._cycle_category(-1)
            return True
        if not self.entry.is_focus() and not self.apps_list.is_focus():
            if event.string and event.string.isprintable() and not (event.state & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.MOD1_MASK)):
                self.entry.grab_focus()
                self.entry.set_position(-1)
                self.entry.insert_text(event.string, -1)
                return True
            if kv in (Gdk.KEY_Down, Gdk.KEY_KP_Down):
                self._focus_list()
                return True
        return False

    # --------------------------------------------------------------- launch
    def _launch_selected(self):
        row = self.apps_list.get_selected_row()
        if row is not None:
            app = getattr(row, 'app', None)
            if app is not None:
                self._launch(app)
            return
        if self.visible:
            self._launch(self.visible[0])

    def _launch(self, app):
        argv = list(app.exec)
        if not argv:
            return
        if app.terminal:
            term = os.environ.get('TERMINAL') or 'kitty'
            term_argv = shlex.split(term)
            argv = term_argv + ['-e'] + argv
        # убрать возможные переменные вида VAR=value в начале
        env = os.environ.copy()
        while argv and '=' in argv[0] and not argv[0].startswith('/') and not argv[0].startswith('.'):
            k, _, v = argv[0].partition('=')
            if k.isidentifier():
                env[k] = v
                argv.pop(0)
            else:
                break
        if not argv:
            return
        self._close(quit_after=False)
        try:
            subprocess.Popen(argv, start_new_session=True, stdin=subprocess.DEVNULL,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             close_fds=True, env=env, cwd=str(HOME))
        except Exception as e:  # noqa: BLE001
            print(f'driftwm-launcher: не удалось запустить {argv[0]}: {e}', file=sys.stderr)
            try:
                subprocess.Popen(['notify-send', '-a', 'Лаунчер', 'Не удалось запустить',
                                  f'{app.name}: {e}'], start_new_session=True,
                                 stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                 stderr=subprocess.DEVNULL)
            except Exception:  # noqa: BLE001
                pass
        Gtk.main_quit()

    # ---------------------------------------------------------------- close
    def _close(self, quit_after=True):
        if self._closing:
            return
        self._closing = True
        try:
            self.win.hide()
        except Exception:  # noqa: BLE001
            pass
        if quit_after:
            Gtk.main_quit()

    def run(self):
        self.win.show_all()
        self.entry.grab_focus()
        self.win.present()
        Gtk.main()


# ---------------------------------------------------------------------------
#  Точка входа
# ---------------------------------------------------------------------------
def pid_file():
    rd = os.environ.get('XDG_RUNTIME_DIR') or '/tmp'
    return Path(rd) / f'driftwm-launcher-{os.getuid()}.pid'


def existing_instance(pidpath):
    try:
        pid = int(pidpath.read_text().strip())
        os.kill(pid, 0)
        cmdline = Path(f'/proc/{pid}/cmdline').read_bytes().decode('utf-8', 'ignore')
        if 'driftwm-launcher' in cmdline:
            return pid
    except Exception:  # noqa: BLE001
        pass
    return None


def main():
    if '--help' in sys.argv or '-h' in sys.argv:
        print('driftwm-launcher — Spotlight-лаунчер для driftwm\n'
              '  Super+Space / Super+D — открыть/закрыть\n'
              '  --list  вывести найденные приложения и выйти')
        return 0
    if '--version' in sys.argv:
        print('driftwm-launcher 1.0')
        return 0
    if '--list' in sys.argv:
        for a in load_apps():
            print(f'{a.name:32} {pick_category(a.categories):10} {a.id}')
        return 0

    if not (os.environ.get('WAYLAND_DISPLAY') or os.environ.get('DISPLAY')):
        print('driftwm-launcher: нет Wayland/X-дисплея (WAYLAND_DISPLAY не задан)', file=sys.stderr)
        return 1

    pidpath = pid_file()
    old = existing_instance(pidpath)
    if old:
        try:
            os.kill(old, signal.SIGTERM)
        except Exception:  # noqa: BLE001
            pass
        return 0
    try:
        pidpath.write_text(str(os.getpid()))
    except Exception:  # noqa: BLE001
        pass

    # на SIGTERM/SIGINT — аккуратно закрыться
    try:
        GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, lambda *a: (Gtk.main_quit(), False)[1])
        GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, signal.SIGINT, lambda *a: (Gtk.main_quit(), False)[1])
    except Exception:  # noqa: BLE001
        pass

    launcher = Launcher()

    def cleanup():
        try:
            if pidpath.exists() and pidpath.read_text().strip() == str(os.getpid()):
                pidpath.unlink()
        except Exception:  # noqa: BLE001
            pass
        return False

    try:
        launcher.run()
    finally:
        cleanup()
    return 0


if __name__ == '__main__':
    sys.exit(main())
EOF_BIN_LAUNCHER

write_file "${DEST}/xdg-desktop-portal/driftwm-portals.conf" 644 <<'EOF_PORTALS_CONF'
# Портал-бэкенды для сессии driftwm (файл читается xdg-desktop-portal, когда
# XDG_CURRENT_DESKTOP=driftwm). Не влияет на KDE/Plasma: у них свой профиль.
[preferred]
default=wlr;gtk
org.freedesktop.impl.portal.FileChooser=gtk
org.freedesktop.impl.portal.AppChooser=gtk
org.freedesktop.impl.portal.ScreenCast=wlr
org.freedesktop.impl.portal.Screenshot=wlr
EOF_PORTALS_CONF

write_file "${DEST}/waybar/style.template.css" 644 <<'EOF_WAYBAR_TPL'
/* ШАБЛОН: рендерится приложением настроек в style.css.
   Токены: __ACCENT__, __ACCENT_A_28__, __ACCENT_A_92__, __GLASS_BG__,
   __BAR_RADIUS__; блок выбранного дизайна добавляется в конец файла. */
/* ==========================================================================
   Waybar — Liquid Glass для driftwm
   Капсулы-«острова» из жидкого стекла: полупрозрачная тёмная база, глянцевый
   блик сверху, тонкая светлая кромка, мягкая тень. Слева — окна и статистика,
   в центре — навигация по холсту, справа — системные модули.
   ========================================================================== */

* {
  font-family: "Inter", "JetBrainsMono Nerd Font", "Symbols Nerd Font", sans-serif;
  font-size: 12.5px;
  font-weight: 600;
  color: #f2f4ff;
  padding: 0;
  margin: 0;
  border: none;
  border-radius: 0;
  min-height: 0;
  text-shadow: 0 1px 2px rgba(0, 4, 18, 0.45);
}

window#waybar {
  background: transparent;
  color: #f2f4ff;
}

.modules-left,
#group-center-nav,
.modules-right {
  background: transparent;
  padding: 0;
  margin: 0;
}

/* ---------- Жидкое стекло: общий стиль капсулы -------------------------- */
#custom-launcher,
#custom-win-1,
#custom-win-2,
#custom-win-3,
#custom-win-more,
#custom-stats,
.modules-center,
#custom-clock,
#custom-screenshot,
#custom-wallpaper,
#custom-dnd,
#custom-weather,
#custom-music,
#network,
#custom-bluetooth,
#tray,
#custom-layout,
#custom-settings {
  background-color: __GLASS_BG__;
  background-image: linear-gradient(180deg,
      rgba(255, 255, 255, 0.26) 0%,
      rgba(255, 255, 255, 0.09) 38%,
      rgba(255, 255, 255, 0.02) 60%,
      rgba(120, 160, 255, 0.12) 100%);
  border: 1px solid rgba(255, 255, 255, 0.26);
  border-radius: __BAR_RADIUS__;
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.52),
              inset 0 -1px 0 rgba(255, 255, 255, 0.08),
              inset 0 0 14px rgba(255, 255, 255, 0.05),
              0 8px 22px rgba(0, 0, 0, 0.38);
  padding: 0 12px;
  margin: 4px 3px;
  min-height: 30px;
}

/* ---------- Слева: лаунчер и окна --------------------------------------- */
#custom-launcher {
  font-size: 14px;
  padding: 0 11px;
  color: #ffffff;
}
#custom-launcher:hover {
  background-color: rgba(255, 255, 255, 0.20);
}

#custom-win-1 {
  padding: 0 14px;
  color: #ffffff;
}
#custom-win-1.focused {
  border-color: rgba(255, 255, 255, 0.38);
  background-color: rgba(30, 34, 58, 0.50);
}
#custom-win-2,
#custom-win-3 {
  padding: 0 11px;
  font-size: 11.5px;
  color: #d5dcf6;
}
#custom-win-more {
  padding: 0 10px;
  font-size: 15px;
  font-weight: 700;
  color: #d5dcf6;
}
#custom-win-1:hover,
#custom-win-2:hover,
#custom-win-3:hover,
#custom-win-more:hover {
  background-color: rgba(255, 255, 255, 0.20);
  color: #ffffff;
}
#custom-win-more.open {
  background-color: rgba(255, 255, 255, 0.18);
  border-color: rgba(255, 255, 255, 0.40);
  color: #ffffff;
}

/* ---------- Статистика: CPU / RAM / температура (или диск) -------------- */
#custom-stats {
  font-family: "JetBrainsMono Nerd Font", monospace;
  font-size: 11.5px;
  letter-spacing: 0.1px;
  padding: 0 13px;
  color: #e4e9ff;
  text-shadow: none;
}
#custom-stats:hover {
  background-color: rgba(255, 255, 255, 0.20);
}

/* ---------- Центр: навигация по холсту driftwm -------------------------- */
#group-center-nav {
  padding: 0 5px;
}

#custom-canvas,
#custom-home,
#custom-bookmark-1,
#custom-bookmark-2,
#custom-bookmark-3,
#custom-bookmark-4 {
  background: transparent;
  border: none;
  box-shadow: none;
  border-radius: __BAR_RADIUS__;
  margin: 2px 1px;
  padding: 0 10px;
  min-height: 26px;
  text-shadow: none;
}

#custom-canvas {
  font-family: "JetBrainsMono Nerd Font", monospace;
  font-size: 11px;
  font-weight: 600;
  letter-spacing: 0.1px;
  color: #e6ebff;
  padding: 0 12px;
}
#custom-canvas:hover,
#custom-home:hover {
  background-color: rgba(255, 255, 255, 0.16);
  color: #ffffff;
}
#custom-canvas.overview {
  background-color: __ACCENT_A_28__;
  color: #eaf1ff;
}
#custom-canvas.offline {
  color: #9aa3bf;
}

#custom-home {
  font-family: "JetBrainsMono Nerd Font", "Inter", monospace;
  font-size: 11.5px;
  color: #bec6e4;
  padding: 0 11px;
}

#custom-bookmark-1,
#custom-bookmark-2,
#custom-bookmark-3,
#custom-bookmark-4 {
  font-family: "JetBrainsMono Nerd Font", monospace;
  font-size: 11px;
  font-weight: 700;
  min-width: 20px;
  padding: 0 9px;
  color: #a7b0cf;
}
#custom-bookmark-1:hover,
#custom-bookmark-2:hover,
#custom-bookmark-3:hover,
#custom-bookmark-4:hover {
  background-color: rgba(255, 255, 255, 0.16);
  color: #ffffff;
}
#custom-bookmark-1.active,
#custom-bookmark-2.active,
#custom-bookmark-3.active,
#custom-bookmark-4.active {
  background-color: __ACCENT_A_92__;
  color: #0d1022;
  text-shadow: none;
}
#custom-bookmark-1.offline,
#custom-bookmark-2.offline,
#custom-bookmark-3.offline,
#custom-bookmark-4.offline {
  color: #8a93b2;
}

/* ---------- Справа: часы, действия, погода, медиа, сеть --------------- */
#custom-clock {
  font-size: 12.5px;
  font-weight: 700;
  letter-spacing: 0.2px;
  padding: 0 14px;
  color: #ffffff;
}
#custom-clock:hover {
  background-color: rgba(255, 255, 255, 0.20);
}

#custom-screenshot,
#custom-wallpaper,
#custom-dnd,
#custom-settings,
#custom-layout {
  font-family: "JetBrainsMono Nerd Font", monospace;
  font-size: 13px;
  padding: 0 11px;
}
#custom-wallpaper,
#custom-settings {
  font-size: 13.5px;
}
#custom-screenshot:hover,
#custom-wallpaper:hover,
#custom-dnd:hover,
#custom-settings:hover,
#custom-layout:hover {
  background-color: rgba(255, 255, 255, 0.20);
}
#custom-dnd.dnd {
  color: #ff9db0;
  border-color: rgba(255, 157, 176, 0.5);
  background-color: rgba(255, 143, 163, 0.14);
}
#custom-dnd.on {
  color: #dfe6ff;
}

#custom-weather {
  font-size: 12.5px;
  padding: 0 14px;
  color: #eef3ff;
}
#custom-weather.off {
  color: #9aa3bf;
}

#custom-music {
  font-family: "JetBrainsMono Nerd Font", "Symbols Nerd Font";
  font-size: 14px;
  padding: 0 11px;
  color: #eef3ff;
}
#custom-music.playing {
  color: __ACCENT__;
  border-color: rgba(255, 255, 255, 0.34);
}
#custom-music.paused {
  color: #aeb8d8;
}
#custom-music.stopped {
  color: #9aa3bf;
}
#custom-music:hover {
  background-color: rgba(255, 255, 255, 0.20);
  color: #ffffff;
}

#network,
#custom-bluetooth {
  font-size: 12.5px;
  padding: 0 12px;
  color: #e9eeff;
}
#network:hover,
#custom-bluetooth:hover {
  background-color: rgba(255, 255, 255, 0.20);
}
#network.disconnected,
#custom-bluetooth.off {
  color: #9aa3bf;
}
#custom-bluetooth.connected {
  color: #bfe7ff;
  border-color: rgba(150, 210, 255, 0.45);
}

#tray {
  padding: 0 9px;
  min-width: 0;
}
#tray > .passive {
  -gtk-icon-effect: dim;
}
#tray > .needs-attention {
  -gtk-icon-effect: highlight;
}

#custom-layout {
  font-size: 10px;
  font-weight: 700;
  letter-spacing: 0.5px;
  padding: 0 10px;
  color: #cdd5f2;
}

/* ---------- Подсказки -------------------------------------------------- */
tooltip {
  background-color: rgba(16, 18, 32, 0.95);
  background-image: linear-gradient(180deg, rgba(255, 255, 255, 0.14) 0%, rgba(255, 255, 255, 0.02) 45%, rgba(120, 160, 255, 0.08) 100%);
  border: 1px solid rgba(255, 255, 255, 0.24);
  border-radius: 16px;
  box-shadow: 0 12px 32px rgba(0, 0, 0, 0.55);
}
tooltip label {
  padding: 8px 10px;
  color: #eef1fb;
  font-size: 12px;
  font-weight: 500;
  text-shadow: none;
}

/* ---------- Дизайн (генерируется приложением настроек) ------------------ */
__DESIGN_OVERRIDES__
EOF_WAYBAR_TPL

write_file "$HOME/.local/share/driftwm-settings/app.py" 755 <<'EOF_APP_PY'
#!/usr/bin/env python3
# driftwm-settings-app — полноценное окно настроек driftwm (GTK3 + WebKit2GTK 4.1).
# UI — HTML/CSS/JS в стиле Liquid Glass; бэкенд правит config.toml, style.css,
# fuzzel.ini, управляет обоями (swaybg/mpvpaper), Wi-Fi (nmcli), Bluetooth
# (bluetoothctl), звуком (wpctl), уведомлениями (swaync-client) и экраном
# (разрешение/частота из EDID + масштаб через [[outputs]] driftwm).
import glob
import json
import os
import re
import shutil
import socket
import sys
import subprocess
import threading
import time
from pathlib import Path

import gi

gi.require_version('Gtk', '3.0')
gi.require_version('WebKit2', '4.1')
from gi.repository import GLib, Gtk, WebKit2  # noqa: E402

HOME = Path.home()
CONFIG = Path(os.environ.get('XDG_CONFIG_HOME') or (HOME / '.config'))
APPDIR = Path(__file__).resolve().parent
DRIFTWM_CFG = CONFIG / 'driftwm' / 'config.toml'
WAYBAR_DIR = CONFIG / 'waybar'
WAYBAR_CFG = WAYBAR_DIR / 'config.jsonc'
WAYBAR_CSS = WAYBAR_DIR / 'style.css'
WAYBAR_TPL = WAYBAR_DIR / 'style.template.css'
SHELL_DIR = CONFIG / 'driftwm-shell'
SHELL_DIR.mkdir(parents=True, exist_ok=True)
FUZZEL_INI = SHELL_DIR / 'fuzzel.ini'
APPEARANCE_FILE = SHELL_DIR / 'appearance.json'
WALL_DIR = HOME / 'Pictures' / 'wallpapers'
LOCALBIN = HOME / '.local' / 'bin'
SETTINGS_SCRIPT = LOCALBIN / 'driftwm-wallpaper.sh'

DEFAULT_APPEARANCE = {
    'design': 'liquid-glass',
    'accent': '#89b4fa',
    'glass_alpha': 0.42,
    'bar_radius': 999,
    'bar_height': 40,
    'launcher_width': 600,
    'launcher_height': 660,
    'hidden_modules': [],
}

DESIGNS = [
    {'id': 'liquid-glass', 'name': 'Liquid Glass', 'desc': 'Стекло, блики и мягкие тени'},
    {'id': 'material-you', 'name': 'Material You', 'desc': 'Тональные поверхности и акцентный контур'},
    {'id': 'apple-aqua', 'name': 'Apple Aqua', 'desc': 'Глянцевые капсулы и голубая кромка'},
    {'id': 'monochrome', 'name': 'Монохром', 'desc': 'Чёрно-белый минимализм без цвета'},
]
DESIGN_IDS = {d['id'] for d in DESIGNS}

ACCENT_PRESETS = [
    {'name': 'Catppuccin · синий', 'color': '#89b4fa'},
    {'name': 'Catppuccin · лаванда', 'color': '#b4befe'},
    {'name': 'Catppuccin · мокко', 'color': '#cba6f7'},
    {'name': 'Catppuccin · розовый', 'color': '#f5c2e7'},
    {'name': 'Catppuccin · красный', 'color': '#f38ba8'},
    {'name': 'Catppuccin · персик', 'color': '#fab387'},
    {'name': 'Catppuccin · жёлтый', 'color': '#f9e2af'},
    {'name': 'Catppuccin · зелёный', 'color': '#a6e3a1'},
    {'name': 'Catppuccin · бирюза', 'color': '#94e2d5'},
    {'name': 'Catppuccin · небо', 'color': '#74c7ec'},
    {'name': 'Nord · лёд', 'color': '#88c0d0'},
    {'name': 'Nord · синий', 'color': '#81a1c1'},
    {'name': 'Nord · фиолет', 'color': '#b48ead'},
    {'name': 'Nord · зелень', 'color': '#a3be8c'},
    {'name': 'Nord · песок', 'color': '#ebcb8b'},
    {'name': 'Gruvbox · жёлтый', 'color': '#fabd2f'},
    {'name': 'Gruvbox · оранж', 'color': '#fe8019'},
    {'name': 'Gruvbox · лайм', 'color': '#b8bb26'},
    {'name': 'Gruvbox · аква', 'color': '#8ec07c'},
    {'name': 'Gruvbox · синий', 'color': '#83a598'},
    {'name': 'Tokyo Night · синий', 'color': '#7aa2f7'},
    {'name': 'Tokyo Night · фиолет', 'color': '#bb9af7'},
    {'name': 'Tokyo Night · циан', 'color': '#7dcfff'},
    {'name': 'Tokyo Night · зелёный', 'color': '#9ece6a'},
    {'name': 'Material You · индиго', 'color': '#b4c5ff'},
    {'name': 'Material You · аметист', 'color': '#d0bcff'},
    {'name': 'Material You · роза', 'color': '#efb8c8'},
    {'name': 'Material You · коралл', 'color': '#ffb4a8'},
    {'name': 'Material You · мята', 'color': '#a8dab5'},
    {'name': 'Material You · лазурь', 'color': '#7bd0eb'},
    {'name': 'Apple Aqua · синий', 'color': '#0a84ff'},
    {'name': 'Apple Aqua · циан', 'color': '#5ac8fa'},
    {'name': 'Apple Aqua · зелёный', 'color': '#30d158'},
    {'name': 'Apple Aqua · оранж', 'color': '#ff9f0a'},
    {'name': 'Apple Aqua · розовый', 'color': '#ff375f'},
    {'name': 'Apple Aqua · фиолет', 'color': '#bf5af2'},
    {'name': 'Монохром · белый', 'color': '#e6e8ee'},
    {'name': 'Монохром · серый', 'color': '#9aa3bf'},
]

WAYBAR_MODULES = [
    ('left', 'Слева', [
        ('custom/launcher', '✦ Spotlight'),
        ('custom/win-1', 'Активное окно'),
        ('custom/win-2', 'Окно 2'),
        ('custom/win-3', 'Окно 3'),
        ('custom/win-more', 'Стрелка «ещё окна»'),
        ('custom/stats', 'Статистика CPU · RAM · диск'),
    ]),
    ('center', 'Центр', [
        ('custom/canvas', 'Координаты и зум холста'),
        ('custom/home', 'Кнопка «0,0»'),
        ('custom/bookmark-1', 'Закладка 1'),
        ('custom/bookmark-2', 'Закладка 2'),
        ('custom/bookmark-3', 'Закладка 3'),
        ('custom/bookmark-4', 'Закладка 4'),
    ]),
    ('right', 'Справа', [
        ('custom/clock', 'Часы и дата'),
        ('custom/screenshot', 'Скриншот'),
        ('custom/wallpaper', 'Меню обоев'),
        ('custom/dnd', 'Не беспокоить'),
        ('custom/weather', 'Погода'),
        ('network', 'Сеть · Wi-Fi'),
        ('custom/bluetooth', 'Bluetooth'),
        ('tray', 'Системный трей'),
        ('custom/layout', 'Раскладка ru/us'),
        ('custom/music', 'Значок мелодии'),
        ('custom/settings', 'Настройки'),
    ]),
]
WAYBAR_MODULE_IDS = {m for _, _, items in WAYBAR_MODULES for m, _ in items}

CAPSULE_SELECTORS = [
    '#custom-launcher', '#custom-win-1', '#custom-win-2', '#custom-win-3',
    '#custom-win-more', '#custom-stats', '#group-center-nav', '#custom-clock',
    '#custom-screenshot', '#custom-wallpaper', '#custom-dnd', '#custom-weather',
    '#custom-music', '#network', '#custom-bluetooth', '#tray', '#custom-layout',
    '#custom-settings',
]

# Свой оттенок фона у каждой капсулы верхней панели (как отдельные «панели задач»)
CAPSULE_TINTS = [
    ('#custom-launcher', '#82aaff'),
    ('#custom-win-1', '#b4befe'),
    ('#custom-win-2', '#c099ff'),
    ('#custom-win-3', '#f5c2e7'),
    ('#custom-win-more', '#ff966c'),
    ('#custom-stats', '#4fd6be'),
    ('#group-center-nav', '#7dcfff'),
    ('#custom-clock', '#ffc777'),
    ('#custom-screenshot', '#9ece6a'),
    ('#custom-wallpaper', '#e0af68'),
    ('#custom-dnd', '#f7768e'),
    ('#custom-weather', '#89dceb'),
    ('#custom-music', '#bb9af7'),
    ('#network', '#2ac3de'),
    ('#custom-bluetooth', '#73daca'),
    ('#tray', '#c0caf5'),
    ('#custom-layout', '#c3e88d'),
    ('#custom-settings', '#f38ba8'),
]

# Для монохрома — разные ступени серого, чтобы капсулы всё равно отличались
MONO_CAPSULE_TINTS = [
    '#3a3d44', '#26282d', '#4a4e57', '#1c1e22', '#565b66', '#2f3238',
    '#41454d', '#222428', '#4f545e', '#2b2e34', '#3d4048', '#25272c',
    '#484c55', '#1f2125', '#525761', '#33363c', '#454952', '#292c31',
]

# ---------------------------------------------------------------------------
#  утилиты
# ---------------------------------------------------------------------------


def run(cmd, timeout=8, env=None):
    e = os.environ.copy()
    if env:
        e.update(env)
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=e)
        return p.returncode, p.stdout or '', p.stderr or ''
    except Exception as ex:  # noqa: BLE001
        return 1, '', str(ex)


def run_sh(script, timeout=10):
    return run(['/bin/sh', '-c', script], timeout=timeout)


def driftwm_msg(*args, timeout=6):
    rc, out, _ = run(['driftwm', 'msg', '--json', *args], timeout=timeout)
    if rc != 0:
        return None
    try:
        return json.loads(out)
    except Exception:  # noqa: BLE001
        return None


def notify(title, body):
    run(['notify-send', '-a', 'Настройки', title, body], timeout=4)


def hex_to_rgb(h):
    h = h.lstrip('#')
    if len(h) == 3:
        h = ''.join(c * 2 for c in h)
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


def valid_hex(c):
    return isinstance(c, str) and re.fullmatch(r'#[0-9a-fA-F]{6}', c) is not None


def rgba(c, alpha):
    r, g, b = hex_to_rgb(c)
    return f'rgba({r}, {g}, {b}, {alpha})'


def mix_hex(c1, c2, ratio):
    r1, g1, b1 = hex_to_rgb(c1)
    r2, g2, b2 = hex_to_rgb(c2)
    r = round(r1 * (1 - ratio) + r2 * ratio)
    g = round(g1 * (1 - ratio) + g2 * ratio)
    b = round(b1 * (1 - ratio) + b2 * ratio)
    return f'#{max(0, min(255, r)):02x}{max(0, min(255, g)):02x}{max(0, min(255, b)):02x}'


def effective_accent(a):
    """Цвет акцента с учётом дизайна (монохром игнорирует цветной акцент)."""
    if a.get('design') == 'monochrome':
        return '#e6e8ee'
    return a['accent']


def design_css(a):
    """Дополнительные правила Waybar для выбранного дизайна."""
    design = a.get('design', 'liquid-glass')
    acc = effective_accent(a)
    alpha = float(a.get('glass_alpha', 0.42))
    caps = ',\n'.join(CAPSULE_SELECTORS)
    if design == 'liquid-glass':
        return ''

    if design == 'material-you':
        surface = mix_hex('#121424', acc, 0.16)
        return f'''/* ---------- Дизайн: Material You ---------- */
{caps} {{
  background-color: {rgba(surface, alpha)};
  background-image: none;
  border: 1px solid {rgba(acc, 0.32)};
  box-shadow: 0 4px 14px rgba(0, 0, 0, 0.34),
              inset 0 1px 0 rgba(255, 255, 255, 0.05);
}}
#custom-win-1.focused,
#custom-win-more.open {{
  background-color: {rgba(acc, 0.28)};
  border-color: {rgba(acc, 0.92)};
}}
#custom-music.playing {{ color: {acc}; }}
#custom-canvas.overview {{ background-color: {rgba(acc, 0.28)}; }}
tooltip {{
  background-color: {rgba(surface, 0.97)};
  background-image: none;
  border: 1px solid {rgba(acc, 0.34)};
  border-radius: 16px;
}}
'''

    if design == 'apple-aqua':
        surface = mix_hex('#0b2a45', acc, 0.12)
        return f'''/* ---------- Дизайн: Apple Aqua ---------- */
{caps} {{
  background-color: {rgba(surface, alpha)};
  background-image: linear-gradient(180deg,
      rgba(255, 255, 255, 0.52) 0%,
      rgba(255, 255, 255, 0.18) 40%,
      rgba(255, 255, 255, 0.05) 54%,
      rgba(190, 230, 255, 0.18) 100%);
  border: 1px solid rgba(205, 238, 255, 0.55);
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.78),
              inset 0 -1px 0 rgba(140, 210, 255, 0.28),
              inset 0 0 16px rgba(180, 225, 255, 0.10),
              0 8px 22px rgba(0, 0, 0, 0.38);
}}
#custom-win-1.focused,
#custom-win-more.open {{
  border-color: rgba(220, 245, 255, 0.72);
  background-color: {rgba(acc, 0.22)};
}}
#custom-music.playing {{ color: {acc}; }}
tooltip {{
  background-color: {rgba(surface, 0.97)};
  background-image: linear-gradient(180deg,
      rgba(255, 255, 255, 0.36) 0%,
      rgba(255, 255, 255, 0.08) 50%,
      rgba(190, 230, 255, 0.12) 100%);
  border: 1px solid rgba(205, 238, 255, 0.5);
  border-radius: 16px;
}}
'''

    if design == 'monochrome':
        return f'''/* ---------- Дизайн: Монохром ---------- */
{caps} {{
  background-color: {rgba('#121316', alpha)};
  background-image: none;
  border: 1px solid rgba(255, 255, 255, 0.20);
  box-shadow: none;
}}
* {{ text-shadow: none; }}
#custom-win-1.focused,
#custom-win-more.open {{
  background-color: rgba(255, 255, 255, 0.14);
  border-color: rgba(255, 255, 255, 0.45);
}}
#custom-launcher, #custom-win-1, #custom-clock {{ color: #ffffff; }}
#custom-win-2, #custom-win-3, #custom-win-more, #custom-stats, #custom-home,
#custom-bookmark-1, #custom-bookmark-2, #custom-bookmark-3, #custom-bookmark-4,
#custom-canvas, #custom-weather, #custom-music, #network, #custom-bluetooth,
#custom-layout {{ color: #c9ccd2; }}
#custom-music.playing {{ color: #ffffff; }}
#custom-launcher:hover, #custom-win-1:hover, #custom-win-2:hover,
#custom-win-3:hover, #custom-win-more:hover, #custom-stats:hover,
#custom-clock:hover, #custom-screenshot:hover, #custom-wallpaper:hover,
#custom-dnd:hover, #custom-settings:hover, #custom-layout:hover,
#custom-music:hover, #network:hover, #custom-bluetooth:hover {{
  background-color: rgba(255, 255, 255, 0.16);
  color: #ffffff;
}}
tooltip {{
  background-color: rgba(18, 19, 22, 0.97);
  background-image: none;
  border: 1px solid rgba(255, 255, 255, 0.20);
  border-radius: 16px;
  box-shadow: none;
}}
'''

    return ''


def capsule_css(a):
    """Фон для каждой капсулы панели свой: оттенок смешивается со стеклом дизайна."""
    design = a.get('design', 'liquid-glass')
    alpha = float(a.get('glass_alpha', 0.42))
    acc = effective_accent(a)
    if design == 'material-you':
        base = mix_hex('#121424', acc, 0.16)
        ratio = 0.38
    elif design == 'apple-aqua':
        base = mix_hex('#0b2a45', acc, 0.12)
        ratio = 0.40
    else:
        base = '#121424'
        ratio = 0.42
    lines = ['/* ---------- Свой фон у каждой капсулы панели ---------- */']
    for i, (sel, tint) in enumerate(CAPSULE_TINTS):
        if design == 'monochrome':
            color = MONO_CAPSULE_TINTS[i % len(MONO_CAPSULE_TINTS)]
        else:
            color = mix_hex(base, tint, ratio)
        lines.append(f'{sel} {{ background-color: {rgba(color, alpha)}; }}')
    return '\n'.join(lines) + '\n'


# ---------------------------------------------------------------------------
#  мини-правка TOML (точечные замены ключей в секциях)
# ---------------------------------------------------------------------------


def toml_literal(v):
    if isinstance(v, bool):
        return 'true' if v else 'false'
    if isinstance(v, (int, float)):
        return str(v)
    s = str(v).replace('\\', '\\\\').replace('"', '\\"')
    return f'"{s}"'


def parse_toml_value(v):
    v = v.strip()
    m = re.match(r'^"((?:[^"\\]|\\.)*)"', v)
    if m:
        return m.group(1).replace('\\"', '"').replace('\\\\', '\\')
    v = re.sub(r'\s+#.*$', '', v).strip()
    if v in ('true', 'false'):
        return v == 'true'
    try:
        return int(v)
    except ValueError:
        pass
    try:
        return float(v)
    except ValueError:
        return v


def _set_key_in_block(block, key, value):
    lit = toml_literal(value)
    pat = re.compile(r'(?m)^([ \t]*)' + re.escape(key) + r'[ \t]*=.*$')
    if pat.search(block):
        return pat.sub(lambda m: f'{m.group(1)}{key} = {lit}', block, count=1)
    return block.rstrip('\n') + f'\n{key} = {lit}\n'


def _section_match(text, section):
    return re.search(r'(?ms)^(\[' + re.escape(section) + r'\][ \t]*\n)(.*?)(?=^\[|\Z)', text)


def toml_set_section(text, section, key, value):
    m = _section_match(text, section)
    if m:
        body = _set_key_in_block(m.group(2), key, value)
        return text[:m.start()] + m.group(1) + body + text[m.end():]
    sep = '' if text.endswith('\n') else '\n'
    return text + f'{sep}\n[{section}]\n{key} = {toml_literal(value)}\n'


def toml_get_section(text, section, key, default=None):
    m = _section_match(text, section)
    if not m:
        return default
    mm = re.search(r'(?m)^[ \t]*' + re.escape(key) + r'[ \t]*=(.*)$', m.group(2))
    return parse_toml_value(mm.group(1)) if mm else default


def toml_set_top(text, key, value):
    pat = re.compile(r'(?m)^' + re.escape(key) + r'[ \t]*=.*$')
    if pat.search(text):
        return pat.sub(f'{key} = {toml_literal(value)}', text, count=1)
    lines = text.split('\n')
    for i, line in enumerate(lines):
        if re.match(r'^\s*\[', line):
            lines.insert(i, f'{key} = {toml_literal(value)}')
            return '\n'.join(lines)
    return text + f'\n{key} = {toml_literal(value)}\n'


def toml_get_top(text, key, default=None):
    mm = re.search(r'(?m)^' + re.escape(key) + r'[ \t]*=(.*)$', text)
    return parse_toml_value(mm.group(1)) if mm else default


def _output_blocks(text):
    pat = re.compile(r'(?ms)^(\[\[outputs\]\][ \t]*\n)(.*?)(?=^\[|\Z)')
    for m in pat.finditer(text):
        mm = re.search(r'(?m)^[ \t]*name[ \t]*=(.*)$', m.group(2))
        nm = parse_toml_value(mm.group(1)) if mm else None
        yield m, nm


def toml_set_output(text, name, key, value):
    for m, nm in _output_blocks(text):
        if nm == name:
            body = _set_key_in_block(m.group(2), key, value)
            return text[:m.start()] + m.group(1) + body + text[m.end():]
    sep = '' if text.endswith('\n') else '\n'
    return text + f'{sep}\n[[outputs]]\nname = "{name}"\n{key} = {toml_literal(value)}\n'


def toml_get_output(text, name, key, default=None):
    for m, nm in _output_blocks(text):
        if nm == name:
            mm = re.search(r'(?m)^[ \t]*' + re.escape(key) + r'[ \t]*=(.*)$', m.group(2))
            return parse_toml_value(mm.group(1)) if mm else default
    return default


def read_driftwm_cfg():
    try:
        return DRIFTWM_CFG.read_text()
    except OSError:
        return ''


def write_driftwm_cfg(text):
    DRIFTWM_CFG.write_text(text)


def reload_driftwm():
    driftwm_msg('action', 'reload-config', timeout=4)


# ---------------------------------------------------------------------------
#  внешний вид Waybar / fuzzel / driftwm
# ---------------------------------------------------------------------------


def load_appearance():
    a = dict(DEFAULT_APPEARANCE)
    try:
        data = json.loads(APPEARANCE_FILE.read_text())
        if isinstance(data, dict):
            a.update({k: data[k] for k in a if k in data})
    except Exception:  # noqa: BLE001
        pass
    if a.get('design') not in DESIGN_IDS:
        a['design'] = DEFAULT_APPEARANCE['design']
    if not valid_hex(a.get('accent')):
        a['accent'] = DEFAULT_APPEARANCE['accent']
    try:
        a['glass_alpha'] = round(max(0.10, min(0.95, float(a['glass_alpha']))), 2)
        a['bar_radius'] = max(0, min(999, int(a['bar_radius'])))
        a['bar_height'] = max(32, min(64, int(a['bar_height'])))
        a['launcher_width'] = max(360, min(1600, int(a['launcher_width'])))
        a['launcher_height'] = max(320, min(1200, int(a['launcher_height'])))
    except Exception:  # noqa: BLE001
        a.update(DEFAULT_APPEARANCE)
    hm = a.get('hidden_modules')
    if not isinstance(hm, list):
        hm = []
    a['hidden_modules'] = sorted({m for m in hm if isinstance(m, str) and m in WAYBAR_MODULE_IDS})
    return a


def save_appearance(a):
    APPEARANCE_FILE.write_text(json.dumps(a, ensure_ascii=False, indent=2))


def update_fuzzel_colors(ini, hx):
    """Обновляет цвета accent в секции [colors] fuzzel.ini, не трогая [main] prompt."""
    out = []
    in_colors = False
    for line in ini.splitlines():
        stripped = line.strip()
        if stripped.startswith('[') and stripped.endswith(']'):
            in_colors = stripped.lower() == '[colors]'
            out.append(line)
            continue
        if in_colors:
            if re.match(r'^prompt\s*=', line):
                line = f'prompt={hx}ff'
            elif re.match(r'^match\s*=', line):
                line = f'match={hx}ff'
            elif re.match(r'^selection\s*=', line):
                line = f'selection={hx}40'
            elif re.match(r'^border\s*=', line):
                line = f'border={hx}59'
        out.append(line)
    return '\n'.join(out) + ('\n' if ini.endswith('\n') else '')


def render_waybar():
    """Перерисовать style.css из шаблона, обновить модули/высоту бара и акцент fuzzel."""
    a = load_appearance()
    effective = effective_accent(a)
    try:
        tpl = WAYBAR_TPL.read_text()
    except OSError:
        tpl = WAYBAR_CSS.read_text()
    css = tpl
    css = css.replace('__ACCENT_A_28__', rgba(effective, 0.28))
    css = css.replace('__ACCENT_A_92__', rgba(effective, 0.92))
    css = css.replace('__ACCENT__', effective)
    css = css.replace('__GLASS_BG__', rgba('#121424', a['glass_alpha']))
    rad = '999px' if a['bar_radius'] >= 999 else f"{int(a['bar_radius'])}px"
    css = css.replace('__BAR_RADIUS__', rad)
    css = css.replace('__DESIGN_OVERRIDES__', design_css(a) + capsule_css(a))
    hidden = set(a.get('hidden_modules') or [])
    center_items = next(items for g, _t, items in WAYBAR_MODULES if g == 'center')
    if not any(mod not in hidden for mod, _label in center_items):
        # если все центральные модули скрыты — не рисуем пустую капсулу-«дырку»
        css += """
/* пустой центр: убираем капсулу, чтобы не оставалось дырки */
.modules-center {
  background-color: transparent;
  background-image: none;
  border: none;
  box-shadow: none;
  padding: 0;
  margin: 0;
  min-height: 0;
}
"""
    WAYBAR_CSS.write_text(css)

    try:
        cfg = WAYBAR_CFG.read_text()
        cfg = re.sub(r'("height"\s*:\s*)\d+', lambda m: m.group(1) + str(int(a['bar_height'])), cfg, count=1)
        groups = {
            g: [mod for mod, _label in items if mod not in hidden]
            for g, _title, items in WAYBAR_MODULES
        }
        center_group = json.dumps(groups['center'], ensure_ascii=False)
        cfg = re.sub(r'("group/center-nav"\s*:\s*\{[^}]*?"modules"\s*:\s*)\[[^\]]*\]',
                     lambda m: m.group(1) + center_group, cfg, count=1, flags=re.S)
        row = list(groups['left'])
        if groups['center']:
            row.append('group/center-nav')
        row.extend(groups['right'])
        cfg = re.sub(r'("modules-left"\s*:\s*)\[[^\]]*\]', lambda m: m.group(1) + '[]', cfg, count=1)
        cfg = re.sub(r'("modules-right"\s*:\s*)\[[^\]]*\]', lambda m: m.group(1) + '[]', cfg, count=1)
        cfg = re.sub(r'("modules-center"\s*:\s*)\[[^\]]*\]',
                     lambda m: m.group(1) + json.dumps(row, ensure_ascii=False), cfg, count=1)
        WAYBAR_CFG.write_text(cfg)
    except OSError:
        pass

    try:
        ini = FUZZEL_INI.read_text()
        hx = effective.lstrip('#')
        FUZZEL_INI.write_text(update_fuzzel_colors(ini, hx))
    except OSError:
        pass


def restart_waybar():
    run(['pkill', '-x', 'waybar'], timeout=3)
    time.sleep(0.35)
    env = os.environ.copy()
    env['LANG'] = 'ru_RU.UTF-8'
    env.setdefault('XDG_RUNTIME_DIR', f'/run/user/{os.getuid()}')
    try:
        subprocess.Popen(['waybar'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         env=env, start_new_session=True)
    except Exception as ex:  # noqa: BLE001
        return str(ex)
    return None


def wm_state():
    t = read_driftwm_cfg()
    return {
        'corner_radius': toml_get_section(t, 'decorations', 'corner_radius', 22),
        'opacity': toml_get_section(t, 'decorations', 'opacity', 0.87),
        'opacity_focused': toml_get_section(t, 'decorations', 'opacity_focused', 0.94),
        'blur': bool(toml_get_section(t, 'decorations', 'blur', True)),
        'blur_radius': toml_get_section(t, 'effects', 'blur_radius', 5),
        'blur_strength': toml_get_section(t, 'effects', 'blur_strength', 1.35),
        'animation_speed': toml_get_section(t, 'effects', 'animation_speed', 0.32),
        'focus_follows_mouse': bool(toml_get_top(t, 'focus_follows_mouse', False)),
        'snap': bool(toml_get_section(t, 'snap', 'enabled', True)),
        'layout': str(toml_get_section(t, 'input.keyboard', 'layout', 'us')),
        'layout_independent': bool(toml_get_section(t, 'input.keyboard', 'layout_independent', True)),
    }


def set_wm(p):
    t = read_driftwm_cfg()
    num = lambda k, lo, hi, cast=float: max(lo, min(hi, cast(p[k])))  # noqa: E731
    if 'corner_radius' in p:
        t = toml_set_section(t, 'decorations', 'corner_radius', num('corner_radius', 0, 40, int))
    if 'opacity' in p:
        t = toml_set_section(t, 'decorations', 'opacity', round(num('opacity', 0.30, 1.0), 2))
    if 'opacity_focused' in p:
        t = toml_set_section(t, 'decorations', 'opacity_focused', round(num('opacity_focused', 0.30, 1.0), 2))
    if 'blur' in p:
        t = toml_set_section(t, 'decorations', 'blur', bool(p['blur']))
    if 'blur_radius' in p:
        t = toml_set_section(t, 'effects', 'blur_radius', num('blur_radius', 1, 10, int))
    if 'blur_strength' in p:
        t = toml_set_section(t, 'effects', 'blur_strength', round(num('blur_strength', 1.0, 3.0), 2))
    if 'animation_speed' in p:
        t = toml_set_section(t, 'effects', 'animation_speed', round(num('animation_speed', 0.05, 1.0), 2))
    if 'focus_follows_mouse' in p:
        t = toml_set_top(t, 'focus_follows_mouse', bool(p['focus_follows_mouse']))
    if 'snap' in p:
        t = toml_set_section(t, 'snap', 'enabled', bool(p['snap']))
    if 'layout' in p:
        lay = re.sub(r'[^a-zA-Z0-9_,]', '', str(p['layout'])) or 'us'
        t = toml_set_section(t, 'input.keyboard', 'layout', lay)
    if 'layout_independent' in p:
        t = toml_set_section(t, 'input.keyboard', 'layout_independent', bool(p['layout_independent']))
    write_driftwm_cfg(t)
    reload_driftwm()
    time.sleep(0.25)
    return {'ok': True}


def set_waybar(p):
    a = load_appearance()
    only_launcher = bool(p) and set(p) <= {'launcher_width', 'launcher_height'}
    if 'launcher_width' in p:
        a['launcher_width'] = max(360, min(1600, int(p['launcher_width'])))
    if 'launcher_height' in p:
        a['launcher_height'] = max(320, min(1200, int(p['launcher_height'])))
    if only_launcher:
        # размер лаунчера не влияет на Waybar — просто сохраняем в appearance.json
        save_appearance(a)
        return {'ok': True}
    if 'design' in p and p['design'] in DESIGN_IDS:
        a['design'] = p['design']
    if 'accent' in p and valid_hex(str(p['accent'])):
        a['accent'] = str(p['accent'])
    if 'glass_alpha' in p:
        a['glass_alpha'] = round(max(0.10, min(0.95, float(p['glass_alpha']))), 2)
    if 'bar_radius' in p:
        a['bar_radius'] = max(0, min(999, int(p['bar_radius'])))
    if 'bar_height' in p:
        a['bar_height'] = max(32, min(64, int(p['bar_height'])))
    hidden = set(a.get('hidden_modules') or [])
    if 'hidden_modules' in p and isinstance(p['hidden_modules'], list):
        hidden = {m for m in p['hidden_modules'] if isinstance(m, str) and m in WAYBAR_MODULE_IDS}
    if 'toggle_module' in p and p['toggle_module'] in WAYBAR_MODULE_IDS:
        mod = p['toggle_module']
        if mod in hidden:
            hidden.discard(mod)
        else:
            hidden.add(mod)
    if p.get('show_all_modules'):
        hidden = set()
    a['hidden_modules'] = sorted(hidden)
    save_appearance(a)
    render_waybar()
    err = restart_waybar()
    if err:
        return {'ok': False, 'error': err}
    time.sleep(0.6)
    return {'ok': True}


def ini_set_key(path, section, key, value):
    """Аккуратно ставит key=value в секцию INI-файла, сохраняя остальные параметры."""
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    text = path.read_text() if path.exists() else ''
    lines = text.splitlines()
    sec_re = re.compile(r'^\s*\[(.+?)\]\s*$')
    key_re = re.compile(r'^\s*' + re.escape(key) + r'\s*=')
    out = []
    in_sec = False
    found_sec = False
    found_key = False
    for line in lines:
        m = sec_re.match(line)
        if m:
            if in_sec and not found_key:
                out.append(f'{key}={value}')
                found_key = True
            in_sec = m.group(1).strip() == section
            if in_sec:
                found_sec = True
            out.append(line)
            continue
        if in_sec:
            if key_re.match(line):
                out.append(f'{key}={value}')
                found_key = True
            else:
                out.append(line)
            continue
        out.append(line)
    if in_sec and not found_key:
        out.append(f'{key}={value}')
    if not found_sec:
        if out and out[-1].strip():
            out.append('')
        out.append(f'[{section}]')
        out.append(f'{key}={value}')
    path.write_text('\n'.join(out).rstrip('\n') + '\n')


def dark_everywhere():
    """Включает тёмную тему везде, где это можно сделать из пользовательской сессии."""
    applied = []

    if shutil.which('gsettings'):
        rc, _, _ = run(['gsettings', 'set', 'org.gnome.desktop.interface', 'gtk-theme', 'Adwaita-dark'], timeout=5)
        if rc == 0:
            applied.append('GTK · Adwaita-dark')
        rc, _, _ = run(['gsettings', 'set', 'org.gnome.desktop.interface', 'color-scheme', 'prefer-dark'], timeout=5)
        if rc == 0:
            applied.append('XDG/GNOME · prefer-dark')

    for rel, extra in (
        ('.config/gtk-3.0/settings.ini', [('gtk-theme-name', 'Adwaita-dark')]),
        ('.config/gtk-4.0/settings.ini', [('gtk-theme-name', 'Adwaita-dark')]),
    ):
        try:
            ini_set_key(HOME / rel, 'Settings', 'gtk-application-prefer-dark-theme', '1')
            for k, v in extra:
                ini_set_key(HOME / rel, 'Settings', k, v)
            applied.append(rel)
        except Exception:  # noqa: BLE001
            pass

    try:
        t = read_driftwm_cfg()
        t = toml_set_section(t, 'env', 'GTK_THEME', 'Adwaita:dark')
        t = toml_set_section(t, 'env', 'QT_QPA_PLATFORMTHEME', 'generic')
        t = toml_set_section(t, 'env', 'QT_STYLE_OVERRIDE', 'Fusion')
        write_driftwm_cfg(t)
        reload_driftwm()
        applied.append('driftwm env · GTK dark / Qt Fusion')
    except Exception:  # noqa: BLE001
        pass

    if shutil.which('plasma-apply-colorscheme'):
        rc, _, _ = run(['plasma-apply-colorscheme', 'BreezeDark'], timeout=10)
        if rc == 0:
            applied.append('KDE Plasma · BreezeDark')
    else:
        kc = shutil.which('kwriteconfig6') or shutil.which('kwriteconfig5')
        if kc:
            rc, _, _ = run([kc, '--file', 'kdeglobals', '--group', 'General', '--key', 'ColorScheme', 'BreezeDark'], timeout=6)
            if rc == 0:
                applied.append('KDE · kdeglobals BreezeDark')

    if not applied:
        return {'ok': False, 'error': 'Не удалось применить тёмную тему: нет подходящих инструментов'}
    return {
        'ok': True,
        'message': 'Тёмная тема включена: ' + ', '.join(applied) + '. Новым приложениям может понадобиться перезапуск.',
    }


# ---------------------------------------------------------------------------
#  обои
# ---------------------------------------------------------------------------


def wallpaper_state():
    cur_type, cur_file = 'image', ''
    try:
        for line in (SHELL_DIR / 'wallpaper.conf').read_text().splitlines():
            if line.startswith('TYPE='):
                cur_type = line.split('=', 1)[1].strip()
            elif line.startswith('FILE='):
                cur_file = line.split('=', 1)[1].strip()
    except OSError:
        pass
    files = []
    exts = {'.png', '.jpg', '.jpeg', '.webp', '.bmp', '.gif', '.mp4', '.webm', '.mkv', '.mov', '.m4v', '.avi'}
    vids = {'.mp4', '.webm', '.mkv', '.mov', '.m4v', '.avi', '.gif'}
    try:
        for f in sorted(WALL_DIR.iterdir()):
            if f.is_file() and f.suffix.lower() in exts:
                files.append({'name': f.name, 'path': str(f), 'video': f.suffix.lower() in vids})
    except OSError:
        pass
    if cur_file and not Path(cur_file).exists():
        cur_file = ''
    return {'type': cur_type, 'file': cur_file, 'dir': str(WALL_DIR), 'files': files}


def wallpaper_set(file=None):
    if file:
        rc, out, err = run([str(SETTINGS_SCRIPT), 'set', str(file)], timeout=10)
        if rc != 0:
            return {'ok': False, 'error': (err or out).strip() or 'не удалось применить обои'}
    else:
        rc, out, err = run([str(SETTINGS_SCRIPT), 'apply'], timeout=10)
        if rc != 0:
            return {'ok': False, 'error': (err or out).strip() or 'не удалось применить обои'}
    time.sleep(0.4)
    return {'ok': True}


def pick_wallpaper():
    if not shutil.which('zenity'):
        return {'ok': False, 'error': 'zenity не установлен (pacman -S zenity)'}
    rc, out, err = run([
        'zenity', '--file-selection', '--title=Выберите обои: картинка или видео',
        f'--filename={HOME}/',
        '--file-filter=Картинки и видео | *.png *.jpg *.jpeg *.webp *.bmp *.gif *.mp4 *.webm *.mkv *.mov *.m4v *.avi',
        '--file-filter=Все файлы | *',
    ], timeout=300)
    if rc != 0 or not out.strip():
        return {'ok': True, 'cancelled': True}
    return wallpaper_set(out.strip())


def open_wallpaper_dir():
    env = os.environ.copy()
    try:
        subprocess.Popen(['kitty', '-1', '--class', 'driftwm-wallpaper', '-T', 'Обои — папка', '-d', str(WALL_DIR)],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env, start_new_session=True)
    except Exception as ex:  # noqa: BLE001
        return {'ok': False, 'error': str(ex)}
    return {'ok': True}


# ---------------------------------------------------------------------------
#  экран: разрешение / частота (EDID) / масштаб
# ---------------------------------------------------------------------------


MODE_RE = re.compile(r'^\d{3,5}x\d{3,5}(?:i|p)?(?:@\d{1,4}(?:\.\d+)?)?$')


def _drm_paths(name, leaf):
    return sorted(glob.glob(f'/sys/class/drm/card*-{name}/{leaf}'))


def _drm_modes_raw(name):
    """Разрешения из ядра (без частоты), первое обычно preferred."""
    out = []
    for mf in _drm_paths(name, 'modes'):
        try:
            for line in Path(mf).read_text().split():
                mm = re.match(r'^(\d+)x(\d+)(?:i|p)?$', line)
                if mm:
                    tup = (int(mm.group(1)), int(mm.group(2)))
                    if tup not in out:
                        out.append(tup)
        except OSError:
            pass
    return out


def edid_modes(name):
    modes = set()
    for edid in _drm_paths(name, 'edid'):
        if shutil.which('edid-decode'):
            rc, out, _ = run(['edid-decode', edid], timeout=6)
            # строки вида «1920x1080 60.000 Hz» и «2560x1440@180 Hz»
            for m in re.finditer(r'(\d{3,5})x(\d{3,5})(?:i|p)?\s+@?\s*([0-9]+(?:\.[0-9]+)?)\s*Hz', out):
                modes.add((int(m.group(1)), int(m.group(2)), int(round(float(m.group(3))))))
            # блоки «Detailed mode: Clock N MHz» + строка таймингов (там 180 Гц часто впервые появляется)
            lines = out.splitlines()
            for i, line in enumerate(lines):
                mc = re.search(r'Detailed mode:\s*Clock\s+([0-9]+(?:\.[0-9]+)?)\s*MHz', line)
                if not mc:
                    continue
                nums = None
                for j in (i + 1, i + 2):
                    if j >= len(lines):
                        break
                    cand = lines[j].split()
                    if len(cand) >= 8 and all(c.isdigit() for c in cand[:8]):
                        nums = cand
                        break
                if not nums:
                    continue
                w, htotal = int(nums[0]), int(nums[3])
                h, vtotal = int(nums[4]), int(nums[7])
                if w < 320 or h < 200 or htotal <= 0 or vtotal <= 0:
                    continue
                hz = float(mc.group(1)) * 1e6 / (htotal * vtotal)
                if 10 <= hz <= 1000:
                    modes.add((w, h, int(round(hz))))
    if not modes:
        for (w, h) in _drm_modes_raw(name):
            modes.add((w, h, 60))
    return sorted(modes, key=lambda t: (-t[0], -t[1], -t[2]))


def displays_state():
    st = driftwm_msg('state')
    outs = ((st or {}).get('Ok') or {}).get('State', {}).get('outputs', []) if isinstance(st, dict) else []
    cfg = read_driftwm_cfg()
    res = []
    for o in outs:
        name = o.get('name', '?')
        modes = edid_modes(name)
        mode_cfg = toml_get_output(cfg, name, 'mode', 'preferred')
        scale_raw = toml_get_output(cfg, name, 'scale', None)
        size = o.get('size', [])
        # физическое разрешение: из mode, иначе preferred из ядра, иначе size*scale
        phys = None
        mm = re.match(r'^(\d+)x(\d+)', str(mode_cfg))
        if mm:
            phys = [int(mm.group(1)), int(mm.group(2))]
        if phys is None:
            km = _drm_modes_raw(name)
            if km:
                phys = [km[0][0], km[0][1]]
        if scale_raw is not None:
            try:
                scale = float(scale_raw)
            except (TypeError, ValueError):
                scale = 1.0
            scale_auto = False
        else:
            scale_auto = True
            if phys and size and size[0]:
                scale = round(phys[0] / float(size[0]), 2)
            else:
                scale = 1.0
        if phys is None and size and size[0]:
            phys = [int(round(size[0] * scale)), int(round(size[1] * scale))]
        cur_hz = None
        mh = re.search(r'@(\d+(?:\.\d+)?)', str(mode_cfg))
        if mh:
            cur_hz = int(round(float(mh.group(1))))
        res.append({
            'name': name,
            'size': size,
            'size_phys': phys or size,
            'zoom': o.get('zoom', 1.0),
            'active': bool(o.get('active')),
            'mode': str(mode_cfg),
            'mode_hz': cur_hz,
            'scale': scale,
            'scale_auto': scale_auto,
            'modes': [{'res': f'{w}x{h}', 'hz': hz, 'w': w, 'h': h} for (w, h, hz) in modes],
        })
    return res


def display_set(p):
    name = str(p.get('name', ''))
    if not name:
        return {'ok': False, 'error': 'не указан монитор'}
    cfg = read_driftwm_cfg()
    old_cfg = cfg
    mode = str(p.get('mode', '')).strip()
    if not mode and p.get('width') and p.get('height'):
        try:
            w, h = int(p['width']), int(p['height'])
        except (TypeError, ValueError):
            return {'ok': False, 'error': 'неверное разрешение'}
        if not (320 <= w <= 16384 and 200 <= h <= 16384):
            return {'ok': False, 'error': 'разрешение вне диапазона (320–16384 × 200–16384)'}
        hz_in = p.get('hz')
        if hz_in not in (None, ''):
            try:
                hz_f = float(str(hz_in).replace(',', '.'))
            except (TypeError, ValueError):
                return {'ok': False, 'error': 'неверная частота'}
            if not (10 <= hz_f <= 1000):
                return {'ok': False, 'error': 'частота вне диапазона (10–1000 Гц)'}
            mode = f'{w}x{h}@{int(round(hz_f))}'
        else:
            mode = f'{w}x{h}'
    if mode:
        if mode not in ('preferred', 'max') and not MODE_RE.match(mode):
            return {'ok': False, 'error': f'неверный формат режима: {mode}'}
        cfg = toml_set_output(cfg, name, 'mode', mode)
    scale_in = p.get('scale')
    scale = None
    if scale_in not in (None, ''):
        try:
            scale = float(str(scale_in).replace(',', '.'))
            if not (0.5 <= scale <= 4.0):
                raise ValueError
        except (TypeError, ValueError):
            return {'ok': False, 'error': 'неверный масштаб (0.5–4.0, 1 = 100%)'}
        cfg = toml_set_output(cfg, name, 'scale', round(scale, 2))
    if cfg == old_cfg:
        return {'ok': True}
    write_driftwm_cfg(cfg)
    rc, out, err = run(['driftwm', '--check-config'], timeout=6)
    if rc != 0:
        write_driftwm_cfg(old_cfg)
        tail = (err or out).strip().splitlines()
        return {'ok': False, 'error': 'driftwm не принял конфиг: ' + (tail[-1] if tail else 'ошибка')}
    reload_driftwm()

    # ждём, пока монитор применит режим (на реальном железе это занимает до ~2 с)
    mm = re.match(r'^(\d+)x(\d+)', mode)
    target = None
    if mm:
        try:
            sc = float(scale if scale is not None else toml_get_output(cfg, name, 'scale', 1.0))
        except (TypeError, ValueError):
            sc = 1.0
        if 0.5 <= sc <= 4.0:
            target = (int(round(int(mm.group(1)) / sc)), int(round(int(mm.group(2)) / sc)))
    applied = target is None
    for _ in range(15):
        time.sleep(0.2)
        st = driftwm_msg('state')
        outs = ((st or {}).get('Ok') or {}).get('State', {}).get('outputs', []) if isinstance(st, dict) else []
        cur = next((o for o in outs if o.get('name') == name), None)
        if not cur:
            continue
        sz = cur.get('size') or []
        if target is None:
            applied = True
            break
        if len(sz) == 2 and abs(sz[0] - target[0]) <= 2 and abs(sz[1] - target[1]) <= 2:
            applied = True
            break
    if target is not None and not applied:
        return {'ok': True, 'message': 'Конфиг сохранён, но режим пока не применился — монитор может не поддерживать такой режим'}
    return {'ok': True}


# ---------------------------------------------------------------------------
#  Wi-Fi (NetworkManager / nmcli)
# ---------------------------------------------------------------------------


def _nm_running():
    if not shutil.which('nmcli'):
        return False
    return run(['nmcli', '-t', '-f', 'RUNNING', 'general'], timeout=5)[1].strip() == 'running'


def _nm_devices():
    devs = []
    rc, out, _ = run(['nmcli', '-t', '-e', 'no', '-f', 'DEVICE,TYPE,STATE,CONNECTION', 'device', 'status'], timeout=6)
    for line in out.splitlines():
        parts = line.split(':')
        if len(parts) < 4:
            continue
        devs.append({'device': parts[0], 'type': parts[1], 'state': parts[2], 'connection': parts[3]})
    return devs


def _wifi_networks():
    nets = {}
    rc, out, _ = run(['nmcli', '-t', '-e', 'no', '-f', 'IN-USE,SSID,SIGNAL,SECURITY',
                      'dev', 'wifi', 'list', '--rescan', 'no'], timeout=10)
    for line in out.splitlines():
        parts = line.split(':')
        if len(parts) < 4:
            continue
        act = parts[0].strip() in ('*', 'yes')
        ssid = ':'.join(parts[1:-2])
        if not ssid:
            continue
        try:
            sig = int(parts[-2])
        except ValueError:
            sig = 0
        sec = parts[-1].strip()
        if ssid in nets:
            nets[ssid]['signal'] = max(nets[ssid]['signal'], sig)
            nets[ssid]['active'] = nets[ssid]['active'] or act
        else:
            nets[ssid] = {'ssid': ssid, 'signal': sig, 'security': sec, 'active': act}
    return sorted(nets.values(), key=lambda n: (not n['active'], -n['signal']))


def wifi_state():
    if not shutil.which('nmcli'):
        return {'available': False, 'running': False, 'reason': 'nmcli не установлен'}
    if not _nm_running():
        return {'available': True, 'running': False, 'radio': False, 'device': None,
                'ethernet': [], 'connected': None, 'networks': []}
    radio = run(['nmcli', 'radio', 'wifi'], timeout=5)[1].strip() == 'enabled'
    devs = _nm_devices()
    wdev = next((d['device'] for d in devs if d['type'] == 'wifi'), None)
    eth = [d['connection'] or d['device'] for d in devs if d['type'] != 'wifi' and d['state'] == 'connected'
           and d['type'] != 'loopback']
    networks = _wifi_networks() if (wdev and radio) else []
    connected = next((n['ssid'] for n in networks if n['active']), None)
    return {'available': True, 'running': True, 'radio': radio, 'device': wdev,
            'ethernet': eth, 'connected': connected, 'networks': networks}


def wifi_action(p):
    act = p.get('action')
    if not _nm_running():
        if act == 'start':
            rc, out, err = run(['sudo', '-n', 'systemctl', 'start', 'NetworkManager'], timeout=10)
            time.sleep(1.0)
            return {'ok': rc == 0, 'error': None if rc == 0 else 'не удалось запустить NetworkManager'}
        return {'ok': False, 'error': 'NetworkManager не запущен'}
    dev = next((d['device'] for d in _nm_devices() if d['type'] == 'wifi'), None)
    if act in ('on', 'off'):
        run(['nmcli', 'radio', 'wifi', act], timeout=8)
        time.sleep(0.6)
        return {'ok': True}
    if act == 'rescan':
        if not dev:
            return {'ok': False, 'error': 'Wi-Fi адаптер не найден (в ВМ только проводная сеть)'}
        run(['nmcli', 'radio', 'wifi', 'on'], timeout=6)
        run(['nmcli', 'device', 'wifi', 'rescan'], timeout=8)
        time.sleep(1.6)
        return {'ok': True}
    if act == 'disconnect':
        if not dev:
            return {'ok': False, 'error': 'Wi-Fi адаптер не найден'}
        run(['nmcli', 'device', 'disconnect', dev], timeout=8)
        time.sleep(0.6)
        return {'ok': True}
    if act == 'connect':
        ssid = str(p.get('ssid', ''))
        if not ssid:
            return {'ok': False, 'error': 'не указана сеть'}
        if not dev:
            return {'ok': False, 'error': 'Wi-Fi адаптер не найден (в ВМ только проводная сеть eth0)'}
        pw = p.get('password') or None
        run(['nmcli', 'radio', 'wifi', 'on'], timeout=6)
        cmd = ['nmcli', '-w', '25', 'device', 'wifi', 'connect', ssid]
        if pw:
            cmd += ['password', str(pw)]
        rc, out, err = run(cmd, timeout=35)
        if rc == 0:
            time.sleep(0.8)
            return {'ok': True, 'message': f'Подключено к «{ssid}»'}
        msg = ((err or out).strip().splitlines() or ['ошибка подключения'])[-1]
        low = (out + err).lower()
        if not pw:
            return {'ok': False, 'need_password': True, 'error': msg,
                    'message': 'Сеть требует пароль' if 'secret' in low or 'password' in low or 'psk' in low else msg}
        return {'ok': False, 'error': msg}
    return {'ok': False, 'error': f'неизвестное действие: {act}'}


# ---------------------------------------------------------------------------
#  Bluetooth (bluetoothctl)
# ---------------------------------------------------------------------------


def _btc(*args, timeout=3):
    return run(['timeout', str(timeout), 'bluetoothctl', *args], timeout=timeout + 2)


def _bt_devices_parse(out):
    res = []
    for line in out.splitlines():
        m = re.match(r'Device ([0-9A-Fa-f:]{17}) (.+)', line.strip())
        if m:
            res.append({'mac': m.group(1), 'name': m.group(2)})
    return res


def bt_state():
    if not shutil.which('bluetoothctl'):
        return {'available': False, 'service': False, 'ready': False, 'powered': False, 'devices': []}
    service = run(['systemctl', 'is-active', 'bluetooth'], timeout=3)[1].strip() == 'active'
    powered, ready, devices = False, False, []
    if service:
        ready = bool(_btc('list')[1].strip())
        if ready:
            powered = re.search(r'Powered:\s*yes', _btc('show')[1]) is not None
            connected = _bt_devices_parse(_btc('devices', 'Connected')[1])
            paired = _bt_devices_parse(_btc('devices', 'Paired')[1])
            seen = set()
            for d in connected:
                devices.append({**d, 'state': 'connected', 'paired': True})
                seen.add(d['mac'])
            for d in paired:
                if d['mac'] in seen:
                    continue
                devices.append({**d, 'state': 'disconnected', 'paired': True})
                seen.add(d['mac'])
            for d in _bt_devices_parse(_btc('devices')[1]):
                if d['mac'] in seen:
                    continue
                devices.append({**d, 'state': 'new', 'paired': False})
    return {'available': True, 'service': service, 'ready': ready, 'powered': powered, 'devices': devices}


def bt_action(p):
    act = p.get('action')
    if act == 'start_service':
        rc, out, err = run(['sudo', '-n', 'systemctl', 'start', 'bluetooth'], timeout=10)
        time.sleep(1.0)
        if rc != 0:
            return {'ok': False, 'error': 'sudo: systemctl start bluetooth не выполнен'}
        return {'ok': True}
    if not shutil.which('bluetoothctl'):
        return {'ok': False, 'error': 'bluez-utils не установлен'}
    st = bt_state()
    if not st['service']:
        return {'ok': False, 'error': 'Служба bluetooth не запущена'}
    if not st['ready']:
        return {'ok': False, 'error': 'Bluetooth-адаптер не найден (в ВМ его нет)'}
    if act in ('on', 'off'):
        _btc('power', act, timeout=5)
        time.sleep(0.5)
        return {'ok': True}
    if act == 'scan':
        run(['timeout', '12', 'bluetoothctl', '--timeout', '8', 'scan', 'on'], timeout=14)
        return {'ok': True}
    mac = str(p.get('mac', ''))
    if not re.fullmatch(r'[0-9A-Fa-f:]{17}', mac):
        return {'ok': False, 'error': 'неверный MAC'}
    if act == 'connect':
        rc, out, err = _btc('connect', mac, timeout=8)
        if 'Connection successful' in out or 'AlreadyExists' in out or rc == 0 and 'Failed' not in out:
            return {'ok': True, 'message': 'Подключено'}
        _btc('pair', mac, timeout=8)
        _btc('trust', mac, timeout=5)
        rc, out, err = _btc('connect', mac, timeout=8)
        if 'Connection successful' in out or 'AlreadyExists' in out:
            return {'ok': True, 'message': 'Подключено'}
        msg = next((ln for ln in out.splitlines() if 'Failed' in ln or 'not available' in ln), 'не удалось подключиться')
        return {'ok': False, 'error': msg}
    if act == 'disconnect':
        _btc('disconnect', mac, timeout=6)
        return {'ok': True}
    return {'ok': False, 'error': f'неизвестное действие: {act}'}


# ---------------------------------------------------------------------------
#  звук, уведомления, система
# ---------------------------------------------------------------------------


def audio_state():
    if not shutil.which('wpctl'):
        return {'available': False}
    rc, out, _ = run(['wpctl', 'get-volume', '@DEFAULT_AUDIO_SINK@'], timeout=4)
    if rc != 0 or 'Volume' not in out:
        return {'available': False}
    m = re.search(r'Volume:\s*([0-9.]+)', out)
    return {'available': True, 'volume': float(m.group(1)) if m else 0.0, 'muted': '[MUTED]' in out}


def audio_action(p):
    st = audio_state()
    if not st.get('available'):
        return {'ok': False, 'error': 'Аудиовыход не найден (в ВМ нет звуковой карты — запустите QEMU с VM_AUDIO=1)'}
    if 'volume' in p:
        v = max(0.0, min(1.5, float(p['volume'])))
        run(['wpctl', 'set-volume', '@DEFAULT_AUDIO_SINK@', f'{v:.2f}'], timeout=4)
    if 'mute' in p:
        run(['wpctl', 'set-mute', '@DEFAULT_AUDIO_SINK@', '1' if p['mute'] else '0'], timeout=4)
    time.sleep(0.15)
    return {'ok': True}


def notifications_state():
    dnd = run(['timeout', '2', 'swaync-client', '-D', '-sw'], timeout=4)[1].strip() == 'true'
    cnt = run(['timeout', '2', 'swaync-client', '-c', '-sw'], timeout=4)[1].strip()
    try:
        count = int(cnt)
    except ValueError:
        count = 0
    return {'dnd': dnd, 'count': count}


def notifications_action(p):
    act = p.get('action')
    if act == 'dnd_on':
        run(['swaync-client', '-dn', '-sw'], timeout=4)
    elif act == 'dnd_off':
        run(['swaync-client', '-df', '-sw'], timeout=4)
    elif act == 'toggle':
        run(['swaync-client', '-d', '-sw'], timeout=4)
    elif act == 'clear':
        run(['swaync-client', '-C', '-sw'], timeout=4)
    elif act == 'center':
        run(['swaync-client', '-t', '-sw'], timeout=4)
    else:
        return {'ok': False, 'error': f'неизвестное действие: {act}'}
    time.sleep(0.25)
    return {'ok': True}


def _ver(cmd, regex=r'([0-9]+\.[0-9]+(?:\.[0-9]+)?)'):
    rc, out, err = run(cmd, timeout=4)
    m = re.search(regex, out + '\n' + err)
    return m.group(1) if m else '?'


def system_state():
    up = ''
    try:
        sec = float(Path('/proc/uptime').read_text().split()[0])
        up = f'{int(sec // 3600)} ч {int(sec % 3600 // 60)} мин'
    except Exception:  # noqa: BLE001
        pass
    return {
        'hostname': socket.gethostname(),
        'kernel': os.uname().release,
        'uptime': up,
        'versions': {
            'driftwm': _ver(['driftwm', '--version']),
            'waybar': _ver(['waybar', '--version'], r'Waybar\s+v?([0-9]+(?:\.[0-9]+)+)'),
            'kitty': _ver(['kitty', '--version']),
            'fuzzel': _ver(['fuzzel', '--version']),
            'mpvpaper': _ver(['pacman', '-Q', 'mpvpaper'], r'mpvpaper\s+([0-9][^\s-]*)'),
        },
    }


def system_action(p):
    act = p.get('action')
    if act == 'dark_all':
        return dark_everywhere()
    if act == 'restart_bar':
        err = restart_waybar()
        return {'ok': err is None, 'error': err}
    if act == 'reload_config':
        reload_driftwm()
        return {'ok': True, 'message': 'Конфиг driftwm перечитан'}
    if act == 'open_config_dir':
        try:
            subprocess.Popen(['kitty', '-1', '--class', 'driftwm-settings', '-T', 'Конфиги driftwm',
                              '-d', str(CONFIG / 'driftwm')], stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)
        except Exception as ex:  # noqa: BLE001
            return {'ok': False, 'error': str(ex)}
        return {'ok': True}
    if act == 'lock':
        try:
            subprocess.Popen(['swaylock', '-f', '-c', '000000', '-kl'], start_new_session=True)
        except Exception as ex:  # noqa: BLE001
            return {'ok': False, 'error': str(ex)}
        return {'ok': True}
    return {'ok': False, 'error': f'неизвестное действие: {act}'}


# ---------------------------------------------------------------------------
#  сборка полного состояния и диспетчер команд
# ---------------------------------------------------------------------------


def full_state():
    try:
        wm = wm_state()
    except Exception:  # noqa: BLE001
        wm = {}
    try:
        wb = load_appearance()
    except Exception:  # noqa: BLE001
        wb = dict(DEFAULT_APPEARANCE)
    wb_state = dict(wb)
    wb_state['effective_accent'] = effective_accent(wb)
    return {
        'ok': True,
        'waybar': wb_state,
        'designs': DESIGNS,
        'accentPresets': ACCENT_PRESETS,
        'waybarModules': [
            {'group': g, 'title': title, 'items': [{'id': mod, 'label': label} for mod, label in items]}
            for g, title, items in WAYBAR_MODULES
        ],
        'wm': wm,
        'wallpaper': wallpaper_state(),
        'displays': displays_state(),
        'wifi': wifi_state(),
        'bt': bt_state(),
        'audio': audio_state(),
        'notifications': notifications_state(),
        'system': system_state(),
        'settingsScript': str(SETTINGS_SCRIPT),
    }


def dispatch(req):
    cmd = req.get('cmd')
    try:
        if cmd == 'state':
            return full_state()
        if cmd == 'set_wm':
            return set_wm(req)
        if cmd == 'set_waybar':
            return set_waybar(req)
        if cmd == 'dark_all':
            return dark_everywhere()
        if cmd == 'wallpaper_set':
            return wallpaper_set(req.get('file'))
        if cmd == 'wallpaper_pick':
            return pick_wallpaper()
        if cmd == 'wallpaper_opendir':
            return open_wallpaper_dir()
        if cmd == 'display_set':
            return display_set(req)
        if cmd == 'wifi':
            return wifi_action(req)
        if cmd == 'bt':
            return bt_action(req)
        if cmd == 'audio':
            return audio_action(req)
        if cmd == 'notifications':
            return notifications_action(req)
        if cmd == 'system':
            return system_action(req)
        if cmd == 'quit':
            GLib.idle_add(Gtk.main_quit)
            return {'ok': True}
        if cmd == 'test_notify':
            notify('Тест уведомлений', 'Это проверка из «Настроек driftwm»')
            return {'ok': True}
        return {'ok': False, 'error': f'неизвестная команда: {cmd}'}
    except Exception as ex:  # noqa: BLE001
        return {'ok': False, 'error': f'{type(ex).__name__}: {ex}'}


# ---------------------------------------------------------------------------
#  GTK3 + WebKit2GTK окно
# ---------------------------------------------------------------------------


class SettingsWindow(Gtk.Window):
    def __init__(self, page=None):
        super().__init__(title='Настройки driftwm')
        self.set_default_size(1140, 760)
        self.set_size_request(840, 560)
        self.set_decorated(False)  # без системной шапки: driftwm рисует скругления/тень
        GLib.set_prgname('driftwm-settings')
        GLib.set_application_name('Настройки driftwm')

        self.manager = WebKit2.UserContentManager()
        self.manager.register_script_message_handler('backend')
        self.manager.connect('script-message-received::backend', self._on_message)
        self.webview = WebKit2.WebView.new_with_user_content_manager(self.manager)
        try:
            self.webview.get_settings().set_allow_file_access_from_file_urls(True)
            self.webview.get_settings().set_enable_developer_extras(False)
            self.webview.get_settings().set_javascript_can_access_clipboard(False)
            self.webview.get_settings().set_enable_back_forward_navigation_gestures(False)
        except Exception:  # noqa: BLE001
            pass
        self.webview.set_background_color(Gdk_rgba(0, 0, 0, 0))
        self.webview.connect('decide-policy', self._on_decide_policy)
        index = APPDIR / 'index.html'
        uri = index.as_uri() + (('#' + page) if page else '')
        self.webview.load_uri(uri)
        self.add(self.webview)
        self.connect('delete-event', lambda *a: Gtk.main_quit() or False)

    def _on_decide_policy(self, view, decision, decision_type):
        try:
            if decision_type == WebKit2.PolicyDecisionType.NAVIGATION_ACTION:
                uri = decision.get_navigation_action().get_request().get_uri()
                if not uri.startswith('file://'):
                    decision.ignore()
                    return True
        except Exception:  # noqa: BLE001
            pass
        return False

    def _on_message(self, manager, result):
        try:
            js = result.get_js_value() if hasattr(result, 'get_js_value') else result
            raw = js.to_string()
            req = json.loads(raw)
        except Exception:  # noqa: BLE001
            return
        rid = req.get('id')
        threading.Thread(target=self._handle_thread, args=(rid, req), daemon=True).start()

    def _handle_thread(self, rid, req):
        resp = dispatch(req)
        resp['id'] = rid
        payload = json.dumps(resp, ensure_ascii=True)
        js = 'window.__fromBackend(' + json.dumps(payload) + ');'
        GLib.idle_add(self._send_js, js)

    def _send_js(self, js):
        try:
            self.webview.run_javascript(js, None, None)
        except Exception:  # noqa: BLE001
            pass
        return False


def Gdk_rgba(r, g, b, a):
    from gi.repository import Gdk
    c = Gdk.RGBA()
    c.red, c.green, c.blue, c.alpha = r, g, b, a
    return c


def main():
    page = None
    args = sys.argv[1:]
    if '--page' in args:
        i = args.index('--page')
        if i + 1 < len(args):
            page = args[i + 1]
    win = SettingsWindow(page=page)
    win.show_all()
    Gtk.main()


if __name__ == '__main__':
    main()
EOF_APP_PY

write_file "$HOME/.local/share/driftwm-settings/index.html" 644 <<'EOF_APP_HTML'
<!doctype html>
<html lang="ru">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Настройки driftwm</title>
  <link rel="stylesheet" href="style.css">
</head>
<body>
<div id="app">
  <aside class="sidebar">
    <div class="brand">
      <div class="brand-logo">✦</div>
      <div class="brand-text">
        <div class="brand-name">driftwm</div>
        <div class="brand-sub">Настройки системы</div>
      </div>
    </div>
    <div class="search-wrap">
      <span class="search-ico">󰍉</span>
      <input id="search" type="text" placeholder="Поиск настроек…" autocomplete="off" spellcheck="false">
    </div>
    <nav id="nav">
      <button class="nav-item" data-page="appearance"><span class="ni">󰏘</span>Внешний вид</button>
      <button class="nav-item" data-page="display"><span class="ni">󰍹</span>Экран</button>
      <button class="nav-item" data-page="wifi"><span class="ni">󰤨</span>Wi-Fi и сеть</button>
      <button class="nav-item" data-page="bluetooth"><span class="ni">󰂯</span>Bluetooth</button>
      <button class="nav-item" data-page="audio"><span class="ni">󰕾</span>Звук</button>
      <button class="nav-item" data-page="notifications"><span class="ni">󰂚</span>Уведомления</button>
      <button class="nav-item" data-page="keyboard"><span class="ni">󰌌</span>Клавиатура</button>
      <button class="nav-item" data-page="system"><span class="ni">󰒓</span>Система</button>
    </nav>
    <div class="sidebar-foot">
      <span class="dot"></span> driftwm <span id="ver-driftwm">…</span>
    </div>
  </aside>

  <main>
    <header class="topbar">
      <div class="topbar-title">
        <h1 id="page-title">Внешний вид</h1>
        <span id="page-sub" class="sub">Обои, акцент, стекло и окна</span>
      </div>
      <div class="topbar-actions">
        <button class="icon-btn" id="btn-refresh" title="Обновить состояние">󰑓</button>
        <button class="icon-btn" id="btn-close" title="Закрыть">✕</button>
      </div>
    </header>
    <div class="content" id="content">
      <!-- Внешний вид -->
      <section class="page" data-page="appearance">
        <div class="card">
          <div class="card-head"><h2>Дизайн</h2><span class="muted">стиль панели, всплывающих меню и кнопок</span></div>
          <div class="design-grid" id="design-grid"></div>
          <div class="row">
            <div class="row-label"><b>Тёмная тема везде</b><span>GTK, GNOME/XDG, KDE Plasma (если есть), driftwm и панель</span></div>
            <div class="row-ctl"><button class="btn" id="btn-dark-all">󰒓 Тёмная тема везде</button></div>
          </div>
        </div>

        <div class="card">
          <div class="card-head"><h2>Акцентный цвет</h2><span class="muted">расцветки и свой цвет</span></div>
          <div class="swatches" id="swatches"></div>
          <div class="row">
            <div class="row-label"><b>Свой цвет</b><span>HEX, например #89b4fa</span></div>
            <div class="row-ctl"><input id="accent-custom" type="color" value="#89b4fa"><code id="accent-hex">#89b4fa</code></div>
          </div>
        </div>

        <div class="card">
          <div class="card-head"><h2>Обои</h2><span class="muted">картинка или живое видео (mp4 / webm)</span></div>
          <div class="row">
            <div class="row-label"><b>Сейчас</b><span id="wall-current">—</span></div>
            <div class="row-ctl">
              <button class="btn" id="wall-pick-image">󰋩 Картинка…</button>
              <button class="btn" id="wall-pick-video">󰕧 Видео…</button>
              <button class="btn ghost" id="wall-opendir">󰉋 Папка</button>
            </div>
          </div>
          <div class="wall-grid" id="wall-grid"></div>
        </div>

        <div class="card">
          <div class="card-head"><h2>Окна и эффекты</h2><span class="muted">driftwm · config.toml</span></div>
          <div class="row">
            <div class="row-label"><b>Скругление окон</b><span>corner_radius, px</span></div>
            <div class="row-ctl"><input type="range" id="wm-corner" min="0" max="32" step="1"><span class="val" id="v-wm-corner"></span></div>
          </div>
          <div class="row">
            <div class="row-label"><b>Прозрачность активного окна</b><span>opacity_focused</span></div>
            <div class="row-ctl"><input type="range" id="wm-op-f" min="0.4" max="1" step="0.01"><span class="val" id="v-wm-op-f"></span></div>
          </div>
          <div class="row">
            <div class="row-label"><b>Прозрачность неактивного окна</b><span>opacity</span></div>
            <div class="row-ctl"><input type="range" id="wm-op" min="0.4" max="1" step="0.01"><span class="val" id="v-wm-op"></span></div>
          </div>
          <div class="row">
            <div class="row-label"><b>Размытие фона окон</b><span>blur — Liquid Glass</span></div>
            <div class="row-ctl"><label class="switch"><input type="checkbox" id="wm-blur"><span></span></label></div>
          </div>
          <div class="row">
            <div class="row-label"><b>Сила размытия</b><span>blur_radius · чем больше, тем мягче</span></div>
            <div class="row-ctl"><input type="range" id="wm-blur-r" min="1" max="10" step="1"><span class="val" id="v-wm-blur-r"></span></div>
          </div>
          <div class="row">
            <div class="row-label"><b>Скорость анимаций</b><span>animation_speed: меньше — плавнее</span></div>
            <div class="row-ctl"><input type="range" id="wm-anim" min="0.05" max="1" step="0.01"><span class="val" id="v-wm-anim"></span></div>
          </div>
          <div class="row">
            <div class="row-label"><b>Фокус следует за курсором</b><span>focus_follows_mouse</span></div>
            <div class="row-ctl"><label class="switch"><input type="checkbox" id="wm-follow"><span></span></label></div>
          </div>
          <div class="row">
            <div class="row-label"><b>Прилипание окон</b><span>snap.enabled</span></div>
            <div class="row-ctl"><label class="switch"><input type="checkbox" id="wm-snap"><span></span></label></div>
          </div>
        </div>

        <div class="card">
          <div class="card-head"><h2>Верхняя панель</h2><span class="muted">Waybar · дизайн, форма и размеры</span></div>
          <div class="row">
            <div class="row-label"><b>Форма капсул</b><span>пилюля, скругления или квадраты</span></div>
            <div class="row-ctl shape-btns">
              <button class="btn small shape-btn" data-shape="pill">Пилюля</button>
              <button class="btn small shape-btn" data-shape="round">Скруглённые</button>
              <button class="btn small shape-btn" data-shape="square">Квадраты</button>
            </div>
          </div>
          <div class="row">
            <div class="row-label"><b>Прозрачность стекла</b><span>фон капсул панели</span></div>
            <div class="row-ctl"><input type="range" id="wb-alpha" min="0.1" max="0.95" step="0.01"><span class="val" id="v-wb-alpha"></span></div>
          </div>
          <div class="row">
            <div class="row-label"><b>Скругление капсул</b><span>999 = пилюля, 0 = квадраты</span></div>
            <div class="row-ctl"><input type="range" id="wb-radius" min="0" max="999" step="1"><span class="val" id="v-wb-radius"></span></div>
          </div>
          <div class="row">
            <div class="row-label"><b>Высота панели</b><span>px</span></div>
            <div class="row-ctl"><input type="range" id="wb-height" min="32" max="60" step="1"><span class="val" id="v-wb-height"></span></div>
          </div>
        </div>

        <div class="card">
          <div class="card-head"><h2>Лаунчер</h2><span class="muted">driftwm-launcher · размер панели</span></div>
          <div class="row">
            <div class="row-label"><b>Ширина</b><span>px</span></div>
            <div class="row-ctl"><input type="range" id="ln-width" min="360" max="1000" step="10"><span class="val" id="v-ln-width"></span></div>
          </div>
          <div class="row">
            <div class="row-label"><b>Высота</b><span>px</span></div>
            <div class="row-ctl"><input type="range" id="ln-height" min="360" max="960" step="10"><span class="val" id="v-ln-height"></span></div>
          </div>
        </div>

        <div class="card">
          <div class="card-head"><h2>Элементы панели</h2><span class="muted">любой модуль можно скрыть и вернуть</span><button class="btn small ghost" id="modules-reset">Показать все</button></div>
          <div id="module-groups"></div>
        </div>
      </section>

      <!-- Экран -->
      <section class="page" data-page="display">
        <div class="card notice" id="display-note">
          <span class="ni">󰍹</span>
          <div>Разрешение и частота обновления берутся из EDID монитора (<code>edid-decode</code>),
          масштаб — из <code>[[outputs]]</code> driftwm (можно ввести любой от 0.5 до 4.0).
          Изменения применяются сразу.</div>
        </div>
        <div id="display-cards"></div>
        <div id="display-custom"></div>
      </section>

      <!-- Wi-Fi -->
      <section class="page" data-page="wifi">
        <div class="card" id="wifi-card"></div>
      </section>

      <!-- Bluetooth -->
      <section class="page" data-page="bluetooth">
        <div class="card" id="bt-card"></div>
      </section>

      <!-- Звук -->
      <section class="page" data-page="audio">
        <div class="card" id="audio-card"></div>
      </section>

      <!-- Уведомления -->
      <section class="page" data-page="notifications">
        <div class="card" id="notif-card"></div>
      </section>

      <!-- Клавиатура -->
      <section class="page" data-page="keyboard">
        <div class="card">
          <div class="card-head"><h2>Раскладка клавиатуры</h2><span class="muted">input.keyboard · XKB</span></div>
          <div class="row">
            <div class="row-label"><b>Раскладки</b><span>через запятую по порядку: <code>us,ru</code>; первая — основная</span></div>
            <div class="row-ctl"><input type="text" id="kb-layout" class="text-input" placeholder="us,ru" spellcheck="false"><button class="btn" id="kb-apply">Применить</button></div>
          </div>
          <div class="row">
            <div class="row-label"><b>Хоткеи не зависят от раскладки</b><span>Super-комбинации работают и в русской раскладке</span></div>
            <div class="row-ctl"><label class="switch"><input type="checkbox" id="kb-indep"><span></span></label></div>
          </div>
          <div class="row">
            <div class="row-label"><b>Переключение раскладки</b><span>тап Alt+Shift (или клик по «ru/us» в панели)</span></div>
            <div class="row-ctl"><span class="badge">Alt + Shift</span></div>
          </div>
        </div>
      </section>

      <!-- Система -->
      <section class="page" data-page="system">
        <div class="card" id="sys-card"></div>
        <div class="card">
          <div class="card-head"><h2>Действия</h2><span class="muted">обслуживание сессии</span></div>
          <div class="btn-row">
            <button class="btn" data-sys="restart_bar">󰑓 Перезапустить панель</button>
            <button class="btn" data-sys="reload_config">󰒲 Перечитать конфиг driftwm</button>
            <button class="btn" data-sys="open_config_dir">󰉋 Папка config.toml</button>
            <button class="btn" data-sys="lock">󰌾 Заблокировать экран</button>
          </div>
        </div>
      </section>
    </div>
  </main>

  <div id="toast" class="toast"></div>

  <div id="modal" class="modal-backdrop hidden">
    <div class="modal">
      <h2 id="modal-title">Пароль Wi-Fi</h2>
      <p id="modal-text" class="muted"></p>
      <input type="password" id="modal-input" class="text-input" placeholder="Пароль сети" autocomplete="off">
      <div class="btn-row right">
        <button class="btn ghost" id="modal-cancel">Отмена</button>
        <button class="btn primary" id="modal-ok">Подключиться</button>
      </div>
    </div>
  </div>
</div>
<script src="app.js"></script>
</body>
</html>
EOF_APP_HTML

write_file "$HOME/.local/share/driftwm-settings/style.css" 644 <<'EOF_APP_CSS'
/* ==========================================================================
   Настройки driftwm — Liquid Glass
   Тёмное стекло, акцент из настроек (--accent), карточки-капсулы, плавные переключатели.
   ========================================================================== */

:root {
  --accent: #89b4fa;
  --accent-soft: rgba(137, 180, 250, 0.22);
  --bg-1: rgba(15, 17, 32, 0.86);
  --bg-2: rgba(10, 12, 24, 0.80);
  --card: rgba(255, 255, 255, 0.055);
  --card-hi: rgba(255, 255, 255, 0.16);
  --line: rgba(255, 255, 255, 0.11);
  --line-hi: rgba(255, 255, 255, 0.24);
  --text: #f2f4ff;
  --muted: #9aa3c4;
  --ok: #a6e3a1;
  --err: #f38ba8;
  --warn: #f9e2af;
}

* { box-sizing: border-box; margin: 0; padding: 0; }

html, body {
  height: 100%;
  background: transparent;
  color: var(--text);
  font-family: "Inter", "JetBrainsMono Nerd Font", "DejaVu Sans", sans-serif;
  font-size: 13.5px;
  font-weight: 500;
  overflow: hidden;
  user-select: none;
  -webkit-user-select: none;
}

body {
  background:
    radial-gradient(1200px 700px at 85% -10%, rgba(137, 180, 250, 0.20), transparent 60%),
    radial-gradient(900px 600px at -10% 110%, rgba(180, 140, 255, 0.18), transparent 60%),
    linear-gradient(160deg, var(--bg-1), var(--bg-2));
}

#app {
  display: flex;
  height: 100vh;
  border-radius: 22px;
  overflow: hidden;
  border: 1px solid rgba(255, 255, 255, 0.16);
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.22);
}

/* ---------------- сайдбар ---------------- */
.sidebar {
  width: 236px;
  flex: 0 0 236px;
  display: flex;
  flex-direction: column;
  padding: 18px 12px 12px 12px;
  background: linear-gradient(180deg, rgba(255, 255, 255, 0.08) 0%, rgba(255, 255, 255, 0.02) 40%, rgba(255, 255, 255, 0.03) 100%);
  border-right: 1px solid var(--line);
  -webkit-app-region: drag;
}

.brand { display: flex; align-items: center; gap: 11px; padding: 4px 8px 16px 8px; }
.brand-logo {
  width: 38px; height: 38px; border-radius: 13px;
  display: flex; align-items: center; justify-content: center;
  font-size: 19px; color: #fff;
  background: linear-gradient(180deg, rgba(255, 255, 255, 0.28), rgba(255, 255, 255, 0.05)), var(--accent-soft);
  border: 1px solid var(--line-hi);
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.45), 0 6px 18px rgba(0, 0, 0, 0.3);
  text-shadow: 0 0 12px var(--accent);
}
.brand-name { font-size: 15px; font-weight: 800; letter-spacing: 0.2px; }
.brand-sub { font-size: 11px; color: var(--muted); font-weight: 500; }

.search-wrap {
  display: flex; align-items: center; gap: 8px;
  margin: 0 4px 12px 4px; padding: 8px 12px;
  border-radius: 999px;
  background: rgba(0, 0, 0, 0.22);
  border: 1px solid var(--line);
  -webkit-app-region: no-drag;
}
.search-wrap .search-ico { color: var(--muted); font-size: 13px; }
.search-wrap input {
  flex: 1; background: transparent; border: none; outline: none;
  color: var(--text); font-family: inherit; font-size: 13px;
}
.search-wrap input::placeholder { color: var(--muted); }

#nav { display: flex; flex-direction: column; gap: 3px; overflow-y: auto; flex: 1; padding: 2px 4px; -webkit-app-region: no-drag; }
.nav-item {
  display: flex; align-items: center; gap: 11px;
  width: 100%; text-align: left;
  padding: 9px 12px; border-radius: 12px;
  background: transparent; border: 1px solid transparent;
  color: #cfd6f0; font-family: inherit; font-size: 13px; font-weight: 600;
  cursor: pointer; transition: background 0.15s, color 0.15s;
}
.nav-item .ni { width: 18px; text-align: center; font-family: "JetBrainsMono Nerd Font", monospace; font-size: 14px; }
.nav-item:hover { background: rgba(255, 255, 255, 0.07); color: #fff; }
.nav-item.active {
  background: linear-gradient(180deg, rgba(255, 255, 255, 0.16), rgba(255, 255, 255, 0.04)), var(--accent-soft);
  border-color: var(--line-hi); color: #fff;
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.35);
}
.nav-item.active .ni { color: var(--accent); }
.nav-item.hidden { display: none; }

.sidebar-foot {
  display: flex; align-items: center; gap: 7px;
  padding: 10px 10px 2px 10px; font-size: 11px; color: var(--muted);
}
.sidebar-foot .dot { width: 7px; height: 7px; border-radius: 50%; background: var(--ok); box-shadow: 0 0 8px var(--ok); }

/* ---------------- контент ---------------- */
main { flex: 1; display: flex; flex-direction: column; min-width: 0; }

.topbar {
  display: flex; align-items: center; justify-content: space-between;
  padding: 16px 22px 10px 24px;
  -webkit-app-region: drag;
}
.topbar-title h1 { font-size: 20px; font-weight: 800; letter-spacing: 0.2px; }
.topbar-title .sub { font-size: 12px; color: var(--muted); font-weight: 500; }
.topbar-actions { display: flex; gap: 8px; -webkit-app-region: no-drag; }
.icon-btn {
  width: 32px; height: 32px; border-radius: 999px;
  display: flex; align-items: center; justify-content: center;
  background: linear-gradient(180deg, rgba(255, 255, 255, 0.16), rgba(255, 255, 255, 0.03));
  border: 1px solid var(--line-hi); color: var(--text);
  font-family: "JetBrainsMono Nerd Font", inherit; font-size: 13px; cursor: pointer;
}
.icon-btn:hover { background: rgba(255, 255, 255, 0.22); color: #fff; }
#btn-close:hover { background: rgba(243, 139, 168, 0.75); border-color: rgba(243, 139, 168, 0.8); }

.content { flex: 1; overflow-y: auto; padding: 6px 22px 26px 24px; scrollbar-width: thin; }
.content::-webkit-scrollbar { width: 8px; }
.content::-webkit-scrollbar-thumb { background: rgba(255, 255, 255, 0.14); border-radius: 8px; }

.page { display: none; flex-direction: column; gap: 14px; }
.page.active { display: flex; }

.card {
  background-color: var(--card);
  background-image: linear-gradient(180deg, rgba(255, 255, 255, 0.14) 0%, rgba(255, 255, 255, 0.04) 32%, rgba(255, 255, 255, 0.01) 100%);
  border: 1px solid var(--line);
  border-radius: 20px;
  padding: 16px 18px;
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.28), 0 10px 28px rgba(0, 0, 0, 0.22);
}
.card.hidden { display: none; }
.card-head { display: flex; align-items: baseline; gap: 10px; margin-bottom: 10px; flex-wrap: wrap; }
.card-head h2 { font-size: 14.5px; font-weight: 800; }
.muted { color: var(--muted); font-size: 12px; font-weight: 500; }
.card.notice { display: flex; gap: 10px; align-items: flex-start; font-size: 12.5px; color: #cfd6f0; }
.card.notice .ni { font-family: "JetBrainsMono Nerd Font", monospace; font-size: 16px; color: var(--accent); margin-top: 1px; }
code {
  font-family: "JetBrainsMono Nerd Font", monospace; font-size: 11.5px;
  background: rgba(0, 0, 0, 0.28); border: 1px solid var(--line);
  padding: 1px 6px; border-radius: 7px; color: #dfe6ff;
}

/* строки настроек */
.row {
  display: flex; align-items: center; justify-content: space-between; gap: 18px;
  padding: 10px 2px; border-top: 1px solid rgba(255, 255, 255, 0.06);
}
.card > .row:first-of-type, .card-head + .row { border-top: none; }
.row.hidden { display: none; }
.row-label { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
.row-label b { font-size: 13px; font-weight: 600; }
.row-label span { font-size: 11.5px; color: var(--muted); }
.row-ctl { display: flex; align-items: center; gap: 10px; flex: 0 0 auto; }
.val { min-width: 46px; text-align: right; font-family: "JetBrainsMono Nerd Font", monospace; font-size: 11.5px; color: #cfd6f0; }

/* слайдеры */
input[type="range"] {
  -webkit-appearance: none; appearance: none;
  width: 190px; height: 6px; border-radius: 999px;
  background: linear-gradient(90deg, var(--accent) var(--p, 50%), rgba(255, 255, 255, 0.14) var(--p, 50%));
  outline: none; cursor: pointer;
}
input[type="range"]::-webkit-slider-thumb {
  -webkit-appearance: none; appearance: none;
  width: 16px; height: 16px; border-radius: 50%;
  background: linear-gradient(180deg, #ffffff, #cfd6f0);
  border: 1px solid rgba(255, 255, 255, 0.6);
  box-shadow: 0 2px 8px rgba(0, 0, 0, 0.45), 0 0 0 4px var(--accent-soft);
}

/* переключатели */
.switch { position: relative; display: inline-block; width: 44px; height: 26px; cursor: pointer; }
.switch input { display: none; }
.switch span {
  position: absolute; inset: 0; border-radius: 999px;
  background: rgba(255, 255, 255, 0.12); border: 1px solid var(--line-hi);
  transition: background 0.18s, border-color 0.18s;
  box-shadow: inset 0 1px 3px rgba(0, 0, 0, 0.35);
}
.switch span::after {
  content: ""; position: absolute; top: 2px; left: 2px;
  width: 20px; height: 20px; border-radius: 50%;
  background: linear-gradient(180deg, #ffffff, #d8def5);
  box-shadow: 0 2px 6px rgba(0, 0, 0, 0.4);
  transition: transform 0.18s;
}
.switch input:checked + span { background: var(--accent); border-color: rgba(255, 255, 255, 0.35); }
.switch input:checked + span::after { transform: translateX(18px); }
.switch input:disabled + span { opacity: 0.45; cursor: not-allowed; }

/* кнопки */
.btn {
  display: inline-flex; align-items: center; gap: 7px;
  padding: 8px 14px; border-radius: 999px;
  background: linear-gradient(180deg, rgba(255, 255, 255, 0.20), rgba(255, 255, 255, 0.04));
  border: 1px solid var(--line-hi); color: var(--text);
  font-family: inherit; font-size: 12.5px; font-weight: 600; cursor: pointer;
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.35), 0 6px 16px rgba(0, 0, 0, 0.22);
  transition: background 0.15s, transform 0.1s;
}
.btn:hover { background: linear-gradient(180deg, rgba(255, 255, 255, 0.30), rgba(255, 255, 255, 0.08)); }
.btn:active { transform: scale(0.98); }
.btn.ghost { background: rgba(255, 255, 255, 0.05); box-shadow: none; }
.btn.primary { background: linear-gradient(180deg, rgba(255, 255, 255, 0.28), rgba(255, 255, 255, 0.06)), var(--accent); color: #0d1022; border-color: rgba(255, 255, 255, 0.4); }
.btn.danger { background: rgba(243, 139, 168, 0.22); border-color: rgba(243, 139, 168, 0.5); color: #ffd9e3; }
.btn:disabled { opacity: 0.45; cursor: not-allowed; }
.btn.small { padding: 6px 11px; font-size: 11.5px; }
.btn-row { display: flex; flex-wrap: wrap; gap: 9px; }
.btn-row.right { justify-content: flex-end; margin-top: 16px; }

.text-input {
  background: rgba(0, 0, 0, 0.25); border: 1px solid var(--line); border-radius: 11px;
  padding: 8px 12px; color: var(--text); outline: none;
  font-family: "JetBrainsMono Nerd Font", "Inter", monospace; font-size: 12.5px;
  min-width: 150px;
}
.text-input:focus { border-color: var(--accent); box-shadow: 0 0 0 3px var(--accent-soft); }

.badge {
  display: inline-block; padding: 4px 10px; border-radius: 999px;
  background: rgba(255, 255, 255, 0.08); border: 1px solid var(--line);
  font-family: "JetBrainsMono Nerd Font", monospace; font-size: 11.5px; color: #dfe6ff;
}
.badge.ok { background: rgba(166, 227, 161, 0.16); border-color: rgba(166, 227, 161, 0.4); color: #c9f2c4; }
.badge.err { background: rgba(243, 139, 168, 0.16); border-color: rgba(243, 139, 168, 0.4); color: #ffc9d6; }
.badge.warn { background: rgba(249, 226, 175, 0.14); border-color: rgba(249, 226, 175, 0.35); color: #fbe7b8; }

/* свайпы акцента */
.swatches { display: flex; gap: 9px; flex-wrap: wrap; padding: 4px 2px 10px 2px; }
.swatch {
  width: 30px; height: 30px; border-radius: 50%; cursor: pointer;
  border: 2px solid rgba(255, 255, 255, 0.22);
  box-shadow: inset 0 2px 4px rgba(255, 255, 255, 0.4), 0 4px 10px rgba(0, 0, 0, 0.35);
  transition: transform 0.12s, border-color 0.12s;
}
.swatch:hover { transform: scale(1.1); }
.swatch.active { border-color: #fff; box-shadow: 0 0 0 3px var(--accent-soft), 0 4px 10px rgba(0, 0, 0, 0.35); }
input[type="color"] {
  -webkit-appearance: none; appearance: none; width: 34px; height: 30px;
  border: none; border-radius: 10px; background: transparent; cursor: pointer; padding: 0;
}

/* выбор дизайна */
.design-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(155px, 1fr)); gap: 10px; padding: 4px 2px 10px 2px; }
.design-card {
  cursor: pointer; border-radius: 16px; padding: 10px 12px 11px;
  background: rgba(255, 255, 255, 0.04); border: 1px solid var(--line);
  transition: transform 0.12s, border-color 0.12s, background 0.12s;
}
.design-card:hover { transform: translateY(-1px); border-color: var(--line-hi); background: rgba(255, 255, 255, 0.07); }
.design-card.active {
  border-color: var(--accent);
  background: linear-gradient(180deg, rgba(255, 255, 255, 0.10), rgba(255, 255, 255, 0.02));
  box-shadow: 0 0 0 3px var(--accent-soft);
}
.d-preview {
  height: 36px; border-radius: 12px; margin-bottom: 8px;
  display: flex; align-items: center; gap: 5px; padding: 0 8px;
  background: rgba(0, 0, 0, 0.25); border: 1px solid rgba(255, 255, 255, 0.08);
}
.d-preview i { display: block; height: 16px; border-radius: 999px; flex: 1; }
.d-liquid-glass .d-preview {
  background: linear-gradient(180deg, rgba(255, 255, 255, 0.25), rgba(120, 160, 255, 0.15)), rgba(18, 20, 36, 0.85);
}
.d-liquid-glass i { background: rgba(255, 255, 255, 0.35); border: 1px solid rgba(255, 255, 255, 0.35); }
.d-material-you .d-preview { background: rgba(180, 197, 255, 0.25); border-color: rgba(180, 197, 255, 0.45); border-radius: 14px; }
.d-material-you i { background: rgba(180, 197, 255, 0.5); border-radius: 8px; }
.d-apple-aqua .d-preview {
  background: linear-gradient(180deg, rgba(255, 255, 255, 0.55), rgba(90, 200, 250, 0.25)), rgba(11, 42, 69, 0.9);
  border-color: rgba(205, 238, 255, 0.55);
}
.d-apple-aqua i { background: rgba(255, 255, 255, 0.6); border: 1px solid rgba(255, 255, 255, 0.7); }
.d-monochrome .d-preview { background: rgba(18, 19, 22, 0.9); border-color: rgba(255, 255, 255, 0.2); }
.d-monochrome i { background: rgba(255, 255, 255, 0.35); border-radius: 4px; }
.d-name { font-size: 13px; font-weight: 800; }
.d-desc { font-size: 11px; color: var(--muted); margin-top: 3px; line-height: 1.35; }

/* форма и элементы панели */
.shape-btns { flex-wrap: wrap; }
.shape-btn.active { background: var(--accent-soft); border-color: var(--accent); color: #fff; }
.module-group { margin-top: 10px; }
.module-group:first-child { margin-top: 2px; }
.module-group-title {
  font-size: 11px; color: var(--muted); font-weight: 700; letter-spacing: 0.5px;
  margin: 6px 2px 6px; text-transform: uppercase;
}
.module-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(215px, 1fr)); gap: 8px; }
.module-item {
  display: flex; align-items: center; justify-content: space-between; gap: 10px;
  padding: 8px 10px; border-radius: 13px;
  background: rgba(255, 255, 255, 0.035); border: 1px solid rgba(255, 255, 255, 0.07);
}
.module-item.off { opacity: 0.55; }
.module-item .mlabel { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
.module-item .mlabel b { font-size: 12px; font-weight: 600; }
.module-item .mcode {
  font-size: 10px; color: var(--muted); font-family: "JetBrainsMono Nerd Font", monospace;
  white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
}

/* галерея обоев */
.wall-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(128px, 1fr)); gap: 10px; padding: 6px 2px 12px 2px; }
.wall-item {
  position: relative; border-radius: 14px; overflow: hidden; cursor: pointer;
  border: 1px solid var(--line); background: rgba(0, 0, 0, 0.25);
  height: 82px; display: flex; align-items: center; justify-content: center;
  transition: transform 0.12s, border-color 0.12s;
}
.wall-item:hover { transform: translateY(-2px); border-color: var(--line-hi); }
.wall-item.active { border-color: var(--accent); box-shadow: 0 0 0 3px var(--accent-soft); }
.wall-item img { width: 100%; height: 100%; object-fit: cover; display: block; }
.wall-item .wall-ico { font-family: "JetBrainsMono Nerd Font", monospace; font-size: 26px; color: #dfe6ff; }
.wall-item .wall-name {
  position: absolute; left: 0; right: 0; bottom: 0; padding: 5px 7px;
  font-size: 10.5px; background: linear-gradient(180deg, transparent, rgba(0, 0, 0, 0.72));
  white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
}
.wall-item .wall-tag {
  position: absolute; top: 6px; right: 6px; font-size: 9.5px; padding: 2px 6px;
  border-radius: 999px; background: rgba(0, 0, 0, 0.55); border: 1px solid var(--line-hi);
  font-family: "JetBrainsMono Nerd Font", monospace;
}
.wall-item .wall-cur {
  position: absolute; top: 6px; left: 6px; font-size: 11px; color: var(--accent);
  text-shadow: 0 0 8px var(--accent);
}

/* списки сетей / устройств */
.list { display: flex; flex-direction: column; gap: 7px; margin-top: 8px; }
.item {
  display: flex; align-items: center; gap: 12px;
  padding: 9px 12px; border-radius: 14px;
  background: rgba(255, 255, 255, 0.045); border: 1px solid rgba(255, 255, 255, 0.07);
}
.item .ico { width: 22px; text-align: center; font-family: "JetBrainsMono Nerd Font", monospace; font-size: 16px; color: #cfd6f0; }
.item .ico.on { color: var(--accent); }
.item .main { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: 1px; }
.item .name { font-size: 13px; font-weight: 600; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.item .meta { font-size: 11px; color: var(--muted); }
.item.current { border-color: var(--accent-soft); background: linear-gradient(180deg, rgba(255, 255, 255, 0.10), rgba(255, 255, 255, 0.02)), var(--accent-soft); }
.empty { padding: 12px 4px; color: var(--muted); font-size: 12.5px; }

/* выбор разрешения / частоты */
.display-card .selects { display: flex; flex-wrap: wrap; gap: 12px; margin-top: 10px; }
.field { display: flex; flex-direction: column; gap: 5px; min-width: 150px; }
.field label { font-size: 11.5px; color: var(--muted); }
select {
  -webkit-appearance: none; appearance: none;
  background: rgba(0, 0, 0, 0.28) url("data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' width='10' height='6'><path d='M0 0l5 6 5-6z' fill='%23cfd6f0'/></svg>") no-repeat right 11px center;
  border: 1px solid var(--line); border-radius: 11px; color: var(--text);
  padding: 8px 30px 8px 12px; font-family: inherit; font-size: 12.5px; font-weight: 600;
  outline: none; cursor: pointer;
}
select:focus { border-color: var(--accent); box-shadow: 0 0 0 3px var(--accent-soft); }
select option { background: #161a2e; color: #eef1fb; }
.field input[type="number"], .field input[type="text"] {
  -webkit-appearance: none; appearance: none;
  background: rgba(0, 0, 0, 0.28);
  border: 1px solid var(--line); border-radius: 11px; color: var(--text);
  padding: 8px 12px; font-family: inherit; font-size: 12.5px; font-weight: 600;
  outline: none; width: 132px; box-sizing: border-box;
}
.field input[type="number"]:focus { border-color: var(--accent); box-shadow: 0 0 0 3px var(--accent-soft); }
.field input::placeholder { color: var(--muted); font-weight: 500; }

.info-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(210px, 1fr)); gap: 10px; }
.info-cell { padding: 10px 12px; border-radius: 13px; background: rgba(255, 255, 255, 0.045); border: 1px solid rgba(255, 255, 255, 0.07); }
.info-cell .k { font-size: 11px; color: var(--muted); }
.info-cell .v { font-size: 13px; font-weight: 700; margin-top: 2px; font-family: "JetBrainsMono Nerd Font", "Inter", monospace; word-break: break-word; }

/* тост */
.toast {
  position: fixed; left: 50%; bottom: 22px; transform: translate(-50%, 20px);
  padding: 10px 18px; border-radius: 999px;
  background: rgba(16, 18, 34, 0.94);
  background-image: linear-gradient(180deg, rgba(255, 255, 255, 0.16), rgba(255, 255, 255, 0.03));
  border: 1px solid var(--line-hi); box-shadow: 0 14px 36px rgba(0, 0, 0, 0.5);
  font-size: 12.5px; font-weight: 600; opacity: 0; pointer-events: none;
  transition: opacity 0.2s, transform 0.2s; z-index: 50; max-width: 70%;
}
.toast.show { opacity: 1; transform: translate(-50%, 0); }
.toast.error { border-color: rgba(243, 139, 168, 0.55); color: #ffd9e3; }

/* модалка пароля */
.modal-backdrop {
  position: fixed; inset: 0; background: rgba(4, 6, 14, 0.55);
  display: flex; align-items: center; justify-content: center; z-index: 60;
}
.modal-backdrop.hidden { display: none; }
.modal {
  width: 360px; max-width: 86%; padding: 20px 22px; border-radius: 22px;
  background-color: rgba(20, 22, 40, 0.96);
  background-image: linear-gradient(180deg, rgba(255, 255, 255, 0.18), rgba(255, 255, 255, 0.03));
  border: 1px solid var(--line-hi); box-shadow: 0 24px 60px rgba(0, 0, 0, 0.6);
}
.modal h2 { font-size: 16px; font-weight: 800; margin-bottom: 6px; }
.modal p { margin-bottom: 12px; }
.modal .text-input { width: 100%; margin-bottom: 4px; }
EOF_APP_CSS

write_file "$HOME/.local/share/driftwm-settings/app.js" 644 <<'EOF_APP_JS'
/* Настройки driftwm — интерфейс (Liquid Glass). Общается с app.py через
   window.webkit.messageHandlers.backend; ответы приходят в __fromBackend. */
(() => {
  'use strict';
  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => Array.from(r.querySelectorAll(s));
  const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

  const PAGES = {
    appearance: ['Внешний вид', 'Дизайн, обои, акцент, панель и окна'],
    display: ['Экран', 'Разрешение, частота обновления и масштаб'],
    wifi: ['Wi-Fi и сеть', 'Беспроводные сети и проводное подключение'],
    bluetooth: ['Bluetooth', 'Адаптер и устройства'],
    audio: ['Звук', 'Громкость и mute'],
    notifications: ['Уведомления', 'Режим «не беспокоить»'],
    keyboard: ['Клавиатура', 'Раскладка и переключение'],
    system: ['Система', 'О системе и обслуживание'],
  };

  const pending = new Map();
  let seq = 0;
  let S = null;
  let currentPage = 'appearance';

  function call(cmd, payload = {}) {
    return new Promise((resolve) => {
      const id = ++seq;
      pending.set(id, resolve);
      try {
        window.webkit.messageHandlers.backend.postMessage(JSON.stringify({ id, cmd, ...payload }));
      } catch (e) {
        pending.delete(id);
        resolve({ ok: false, error: 'нет связи с бэкендом: ' + e });
      }
    });
  }
  window.__fromBackend = (raw) => {
    let msg;
    try { msg = JSON.parse(raw); } catch (e) { return; }
    const cb = pending.get(msg.id);
    if (cb) { pending.delete(msg.id); cb(msg); }
  };

  let toastTimer = null;
  function toast(text, isErr = false) {
    const t = $('#toast');
    t.textContent = text;
    t.classList.toggle('error', !!isErr);
    t.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => t.classList.remove('show'), 2600);
  }

  async function refresh(silent = true) {
    const r = await call('state');
    if (r && r.ok) { S = r; render(); }
    else if (!silent) toast((r && r.error) || 'не удалось получить состояние', true);
    return r;
  }
  async function act(cmd, payload = {}) {
    const r = await call(cmd, payload);
    if (r && r.ok === false && r.error) toast(r.error, true);
    else if (r && r.message) toast(r.message);
    return r || { ok: false };
  }

  /* ---------- акцент и CSS-переменные ---------- */
  function applyAccentVars(hex) {
    document.documentElement.style.setProperty('--accent', hex);
    const h = hex.replace('#', '');
    const r = parseInt(h.slice(0, 2), 16), g = parseInt(h.slice(2, 4), 16), b = parseInt(h.slice(4, 6), 16);
    document.documentElement.style.setProperty('--accent-soft', `rgba(${r}, ${g}, ${b}, 0.22)`);
  }

  /* ---------- слайдеры ---------- */
  function setRange(el, value) {
    if (!el) return;
    el.value = value;
    const min = parseFloat(el.min), max = parseFloat(el.max);
    const p = max > min ? ((parseFloat(value) - min) / (max - min)) * 100 : 0;
    el.style.setProperty('--p', p.toFixed(1) + '%');
  }
  function bindRange(el, valEl, fmt, cmd, key, isInt) {
    el.addEventListener('input', () => {
      setRange(el, el.value);
      valEl.textContent = fmt(isInt ? parseInt(el.value, 10) : parseFloat(el.value));
    });
    el.addEventListener('change', async () => {
      const v = isInt ? parseInt(el.value, 10) : parseFloat(el.value);
      await act(cmd, { [key]: v });
      await refresh();
    });
  }

  /* ---------- модалка пароля ---------- */
  let modalCb = null;
  function openModal(title, text, cb) {
    $('#modal-title').textContent = title;
    $('#modal-text').textContent = text || '';
    $('#modal-input').value = '';
    modalCb = cb;
    $('#modal').classList.remove('hidden');
    setTimeout(() => $('#modal-input').focus(), 50);
  }
  function closeModal() { $('#modal').classList.add('hidden'); modalCb = null; }

  /* ---------- рендер: внешний вид ---------- */
  const fmtRadius = (v) => (v >= 999 ? 'пилюля' : (v === 0 ? 'квадраты' : v + ' px'));

  function renderAppearance() {
    const wb = S.waybar, wm = S.wm, wp = S.wallpaper;
    applyAccentVars(wb.effective_accent || wb.accent);
    $('#accent-hex').textContent = wb.accent;
    $('#accent-custom').value = wb.accent;

    const dg = $('#design-grid');
    if (dg) {
      dg.innerHTML = (S.designs || []).map((d) =>
        `<div class="design-card${wb.design === d.id ? ' active' : ''}" data-design="${esc(d.id)}">
          <div class="d-preview d-${esc(d.id)}"><i></i><i></i><i></i></div>
          <div class="d-name">${esc(d.name)}</div>
          <div class="d-desc">${esc(d.desc)}</div>
        </div>`).join('');
    }

    const sw = $('#swatches');
    sw.innerHTML = (S.accentPresets || []).map((p) => {
      const color = typeof p === 'string' ? p : p.color;
      const name = typeof p === 'string' ? p : (p.name || p.color);
      return `<div class="swatch${color.toLowerCase() === wb.accent.toLowerCase() ? ' active' : ''}" data-color="${esc(color)}" style="background:${esc(color)}" title="${esc(name)} · ${esc(color)}"></div>`;
    }).join('');

    // обои
    const cur = wp.file ? wp.file.split('/').pop() : '—';
    $('#wall-current').textContent = `${wp.type === 'video' ? 'живое видео' : 'картинка'} · ${cur}`;
    const grid = $('#wall-grid');
    grid.innerHTML = (wp.files || []).map((f) => {
      const isCur = f.path === wp.file;
      const url = 'file://' + f.path.split('/').map(encodeURIComponent).join('/');
      const inner = f.video
        ? `<div class="wall-ico">󰕧</div><div class="wall-tag">видео</div>`
        : `<img src="${url}" alt="" onerror="this.style.display='none';this.parentElement.insertAdjacentHTML('afterbegin','<div class=\\'wall-ico\\'>󰋩</div>')">`;
      return `<div class="wall-item${isCur ? ' active' : ''}" data-file="${esc(f.path)}" title="${esc(f.name)}">
        ${inner}${isCur ? '<div class="wall-cur">●</div>' : ''}<div class="wall-name">${esc(f.name)}</div></div>`;
    }).join('') || '<div class="empty">Папка обоев пуста</div>';

    // окна
    setRange($('#wm-corner'), wm.corner_radius); $('#v-wm-corner').textContent = wm.corner_radius + ' px';
    setRange($('#wm-op-f'), wm.opacity_focused); $('#v-wm-op-f').textContent = Math.round(wm.opacity_focused * 100) + '%';
    setRange($('#wm-op'), wm.opacity); $('#v-wm-op').textContent = Math.round(wm.opacity * 100) + '%';
    setRange($('#wm-blur-r'), wm.blur_radius); $('#v-wm-blur-r').textContent = wm.blur_radius;
    setRange($('#wm-anim'), wm.animation_speed); $('#v-wm-anim').textContent = Number(wm.animation_speed).toFixed(2);
    $('#wm-blur').checked = !!wm.blur;
    $('#wm-follow').checked = !!wm.focus_follows_mouse;
    $('#wm-snap').checked = !!wm.snap;

    // панель
    setRange($('#wb-alpha'), wb.glass_alpha); $('#v-wb-alpha').textContent = Math.round(wb.glass_alpha * 100) + '%';
    setRange($('#wb-radius'), wb.bar_radius); $('#v-wb-radius').textContent = fmtRadius(wb.bar_radius);
    setRange($('#wb-height'), wb.bar_height); $('#v-wb-height').textContent = wb.bar_height + ' px';

    // лаунчер
    const lnW = wb.launcher_width || 600, lnH = wb.launcher_height || 660;
    setRange($('#ln-width'), lnW); $('#v-ln-width').textContent = lnW + ' px';
    setRange($('#ln-height'), lnH); $('#v-ln-height').textContent = lnH + ' px';
    $$('.shape-btn').forEach((b) => {
      const sh = b.dataset.shape;
      const on = sh === 'pill' ? wb.bar_radius >= 999 : (sh === 'square' ? wb.bar_radius === 0 : (wb.bar_radius > 0 && wb.bar_radius < 120));
      b.classList.toggle('active', on);
    });

    const mg = $('#module-groups');
    if (mg) {
      const hidden = new Set(wb.hidden_modules || []);
      mg.innerHTML = (S.waybarModules || []).map((g) => `
        <div class="module-group">
          <div class="module-group-title">${esc(g.title)}</div>
          <div class="module-grid">${(g.items || []).map((m) => {
            const off = hidden.has(m.id);
            return `<div class="module-item${off ? ' off' : ''}">
              <div class="mlabel"><b>${esc(m.label)}</b><span class="mcode">${esc(m.id)}</span></div>
              <label class="switch"><input type="checkbox" data-module="${esc(m.id)}"${off ? '' : ' checked'}><span></span></label>
            </div>`;
          }).join('')}</div>
        </div>`).join('');
    }
  }

  /* ---------- рендер: экран ---------- */
  let displaySel = {}; // name -> {res, hz, scale, hzManual, resManual}
  function scalePct(v) { return Math.round(Number(v) * 100) + '%'; }
  function fmtScale(v) { return String(Math.round(Number(v) * 100) / 100); }
  function parseScale(s) { return parseFloat(String(s || '').replace(',', '.')); }

  function hzOfRes(modes, res) {
    return [...new Set(modes.filter((m) => m.res === res).map((m) => m.hz))].sort((a, b) => b - a);
  }

  function selFor(d) {
    const modes = d.modes || [];
    const resList = [...new Set(modes.map((m) => m.res))];
    let curRes = '';
    const mm = /^(\d+x\d+)(?:i|p)?(?:@(\d+(?:\.\d+)?))?$/.exec(d.mode || '');
    if (mm) curRes = mm[1];
    if (!curRes && d.size && d.size.length === 2) {
      const sc = Number(d.scale) || 1;
      curRes = `${Math.round(d.size[0] * sc)}x${Math.round(d.size[1] * sc)}`;
    }
    if (curRes && !resList.includes(curRes)) resList.unshift(curRes);
    let hzList = hzOfRes(modes, curRes);
    if (d.mode_hz && !hzList.includes(d.mode_hz)) hzList.unshift(d.mode_hz);
    if (!hzList.length) hzList = [60];
    let s = displaySel[d.name];
    if (!s) s = displaySel[d.name] = { res: curRes, hz: d.mode_hz || hzList[0], scale: Number(d.scale) || 1, hzManual: false, resManual: false };
    if (!s.touched) {
      s.res = curRes;
      s.hz = d.mode_hz || (hzList.includes(s.hz) ? s.hz : hzList[0]);
      s.scale = Number(d.scale) || 1;
    }
    if (!resList.includes(s.res)) s.res = curRes;
    const curHz = hzOfRes(modes, s.res);
    if (d.mode_hz && s.res === curRes && !curHz.includes(d.mode_hz)) curHz.unshift(d.mode_hz);
    if (!curHz.length) curHz.push(s.hz);
    if (!curHz.includes(s.hz)) s.hz = curHz[0];
    return { s, modes, resList, hzList: curHz, curRes };
  }

  function buildDisplayCard(d) {
    const { s, modes, resList, hzList } = selFor(d);
    const sel = s;
    const phys = (d.size_phys && d.size_phys.length === 2) ? `${d.size_phys[0]}×${d.size_phys[1]}` : '—';
    const now = (d.size && d.size.length === 2) ? `${d.size[0]}×${d.size[1]} px` : '—';
    const active = d.active ? ' · активный' : '';
    const scaleLabel = d.scale_auto ? 'авто' : scalePct(d.scale);
    return `<div class="card display-card" data-name="${esc(d.name)}">
      <div class="card-head"><h2>󰍹 ${esc(d.name)}</h2><span class="muted">сейчас: ${now} · физически ${phys} · масштаб ${scaleLabel} · режим ${esc(d.mode)}${active}</span></div>
      <div class="selects">
        <div class="field"><label>Разрешение</label>
          <select class="d-res">${resList.map((r) => `<option value="${esc(r)}"${r === sel.res ? ' selected' : ''}>${esc(r.replace('x', ' × '))}</option>`).join('')}</select></div>
        <div class="field"><label>Частота обновления</label>
          <select class="d-hz">${hzList.map((h) => `<option value="${h}"${h === sel.hz ? ' selected' : ''}>${h} Гц</option>`).join('')}</select></div>
        <div class="field"><label>Масштаб (1 = 100%)</label>
          <input type="number" class="d-scale" min="0.5" max="4" step="0.05" value="${fmtScale(sel.scale)}"></div>
        <div class="field"><label>&nbsp;</label><button class="btn primary d-apply">Применить</button></div>
      </div>
      <div class="muted" style="margin-top:10px">Доступно режимов: ${modes.length} (из EDID монитора). Смена применяется сразу, окна остаются на холсте.</div>
    </div>`;
  }

  function buildCustomCard(displays) {
    if (!displays.length) return '';
    const first = displays[0];
    const phys = (first.size_phys && first.size_phys.length === 2) ? first.size_phys : [1920, 1080];
    const mmHz = /@(\d+(?:\.\d+)?)/.exec(first.mode || '');
    const curHz = first.mode_hz || (mmHz ? Math.round(parseFloat(mmHz[1])) : 60) || 60;
    return `<div class="card display-card" id="display-custom-card" data-name="${esc(first.name)}">
      <div class="card-head"><h2>󰍹 Свой режим</h2><span class="muted">${displays.length > 1 ? 'введите вручную — применится к ' + esc(first.name) : 'ввести вручную, даже если монитор не перечисляет такой режим'}</span></div>
      <div class="selects">
        <div class="field"><label>Монитор</label>
          <select class="c-mon">${displays.map((d) => `<option value="${esc(d.name)}"${d.name === first.name ? ' selected' : ''}>${esc(d.name)}</option>`).join('')}</select></div>
        <div class="field"><label>Ширина, px</label>
          <input type="number" class="c-w" min="320" max="16384" step="1" value="${phys[0]}"></div>
        <div class="field"><label>Высота, px</label>
          <input type="number" class="c-h" min="200" max="16384" step="1" value="${phys[1]}"></div>
        <div class="field"><label>Частота, Гц</label>
          <input type="number" class="c-hz" min="10" max="1000" step="1" value="${curHz}"></div>
        <div class="field"><label>Масштаб (1 = 100%)</label>
          <input type="number" class="c-scale" min="0.5" max="4" step="0.05" value="${fmtScale(first.scale)}"></div>
        <div class="field"><label>&nbsp;</label><button class="btn primary c-apply">Применить</button></div>
      </div>
      <div class="muted" style="margin-top:10px">Частота любая (например, 180 Гц — введите 180 в «Частота, Гц»). Масштаб любой от 0.5 до 4.0 (1.25 = 125%). Если монитор не поддерживает режим, он может остаться чёрным — тогда верните «preferred» в обычной карточке.</div>
    </div>`;
  }

  function renderDisplay() {
    const wrap = $('#display-cards');
    const cw = $('#display-custom');
    if (!S.displays || !S.displays.length) {
      wrap.innerHTML = '<div class="card"><div class="empty">Мониторы не найдены — driftwm не запущен?</div></div>';
      cw.innerHTML = '';
      return;
    }
    wrap.innerHTML = S.displays.map(buildDisplayCard).join('');
    cw.innerHTML = buildCustomCard(S.displays);
  }

  /* ---------- рендер: Wi-Fi ---------- */
  function sigIcon(s) { return s >= 80 ? '󰤨' : s >= 60 ? '󰤥' : s >= 40 ? '󰤢' : s >= 20 ? '󰤟' : '󰤯'; }
  function renderWifi() {
    const w = S.wifi || {};
    const c = $('#wifi-card');
    if (!w.available) {
      c.innerHTML = `<div class="card-head"><h2>Wi-Fi и сеть</h2></div><div class="empty">nmcli не установлен (пакет networkmanager)</div>`;
      return;
    }
    let html = `<div class="card-head"><h2>Wi-Fi и сеть</h2><span class="muted">NetworkManager · nmcli</span></div>`;
    if (!w.running) {
      html += `<div class="empty">NetworkManager не запущен.</div>
        <div class="btn-row" style="margin-top:8px"><button class="btn" data-wifi-action="start">󰑓 Запустить NetworkManager</button></div>`;
      c.innerHTML = html; return;
    }
    const eth = (w.ethernet || []);
    if (eth.length) {
      html += `<div class="row"><div class="row-label"><b>Проводная сеть</b><span>${eth.map(esc).join(', ')}</span></div><div class="row-ctl"><span class="badge ok">● подключено</span></div></div>`;
    }
    if (!w.device) {
      html += `<div class="row"><div class="row-label"><b>Wi-Fi</b><span>Wi-Fi адаптер не найден — в ВМ QEMU эмулируется только проводная сеть eth0.<br>На реальном железе здесь появится список сетей; меню Wi-Fi также доступно кликом по сети в панели.</span></div>
        <div class="row-ctl"><span class="badge warn">нет адаптера</span></div></div>`;
      c.innerHTML = html; return;
    }
    html += `<div class="row"><div class="row-label"><b>Wi-Fi</b><span>${w.radio ? (w.connected ? 'подключено: ' + esc(w.connected) : 'включён, нет подключения') : 'выключен'}</span></div>
      <div class="row-ctl"><label class="switch"><input type="checkbox" id="wifi-radio" ${w.radio ? 'checked' : ''}><span></span></label></div></div>`;
    html += `<div class="btn-row" style="margin:6px 0 4px 0"><button class="btn small" data-wifi-action="rescan">󰑓 Сканировать сети</button></div>`;
    if (!w.radio) {
      html += `<div class="empty">Wi-Fi выключен — включите переключателем выше.</div>`;
    } else if (!w.networks.length) {
      html += `<div class="empty">Сетей не найдено. Нажмите «Сканировать сети».</div>`;
    } else {
      html += '<div class="list">' + w.networks.map((n) => `
        <div class="item${n.active ? ' current' : ''}">
          <div class="ico${n.active ? ' on' : ''}">${sigIcon(n.signal)}</div>
          <div class="main"><div class="name">${esc(n.ssid)}</div>
            <div class="meta">${n.security && n.security !== '--' ? 'защита: ' + esc(n.security) : 'открытая'} · сигнал ${n.signal}%</div></div>
          ${n.active
            ? `<span class="badge ok">подключено</span><button class="btn small" data-wifi-action="disconnect">Отключить</button>`
            : `<button class="btn small primary" data-wifi-action="connect" data-ssid="${esc(n.ssid)}">Подключить</button>`}
        </div>`).join('') + '</div>';
    }
    c.innerHTML = html;
  }

  /* ---------- рендер: Bluetooth ---------- */
  function renderBt() {
    const b = S.bt || {};
    const c = $('#bt-card');
    let html = `<div class="card-head"><h2>Bluetooth</h2><span class="muted">bluez · bluetoothctl</span></div>`;
    if (!b.available) {
      c.innerHTML = html + `<div class="empty">bluetoothctl не установлен (bluez-utils)</div>`; return;
    }
    if (!b.service) {
      c.innerHTML = html + `<div class="row"><div class="row-label"><b>Служба Bluetooth</b><span>bluetooth.service не запущена — в ВМ нет Bluetooth-адаптера (QEMU его не эмулирует), systemd пропускает службу по условию <code>ConditionPathIsDirectory=/sys/class/bluetooth</code>.</span></div>
        <div class="row-ctl"><span class="badge warn">выключено</span><button class="btn small" data-bt-action="start_service">Запустить службу</button></div></div>`; return;
    }
    if (!b.ready) {
      c.innerHTML = html + `<div class="empty">Bluetooth-адаптер не найден (в ВМ его нет; нужен USB/PCI адаптер).</div>`; return;
    }
    html += `<div class="row"><div class="row-label"><b>Адаптер</b><span>${b.powered ? 'включён' : 'выключен'}</span></div>
      <div class="row-ctl"><span class="badge ${b.powered ? 'ok' : ''}">${b.powered ? '● включён' : 'выключен'}</span>
      <label class="switch"><input type="checkbox" id="bt-power" ${b.powered ? 'checked' : ''}><span></span></label></div></div>`;
    if (b.powered) {
      html += `<div class="btn-row" style="margin:6px 0 4px 0"><button class="btn small" data-bt-action="scan">󰑓 Поиск устройств (8 с)</button></div>`;
      if (!b.devices.length) html += `<div class="empty">Устройств нет — нажмите «Поиск».</div>`;
      else html += '<div class="list">' + b.devices.map((d) => `
        <div class="item${d.state === 'connected' ? ' current' : ''}">
          <div class="ico${d.state === 'connected' ? ' on' : ''}">${d.state === 'connected' ? '󰂱' : d.state === 'new' ? '󰂰' : '󰂯'}</div>
          <div class="main"><div class="name">${esc(d.name)}</div><div class="meta">${esc(d.mac)} · ${d.state === 'connected' ? 'подключено' : d.state === 'new' ? 'найдено' : 'сопряжено'}</div></div>
          ${d.state === 'connected'
            ? `<button class="btn small" data-bt-action="disconnect" data-mac="${esc(d.mac)}">Отключить</button>`
            : `<button class="btn small primary" data-bt-action="connect" data-mac="${esc(d.mac)}">Подключить</button>`}
        </div>`).join('') + '</div>';
    }
    c.innerHTML = html;
  }

  /* ---------- рендер: звук ---------- */
  function renderAudio() {
    const a = S.audio || {};
    const c = $('#audio-card');
    let html = `<div class="card-head"><h2>Звук</h2><span class="muted">PipeWire · wpctl</span></div>`;
    if (!a.available) {
      c.innerHTML = html + `<div class="empty">Аудиовыход не найден. В ВМ нет звуковой карты — добавьте её при запуске:
        <code>VM_AUDIO=1 ./start-arch.sh --gui</code> (виртуальное устройство <code>virtio-sound-pci</code>).</div>`;
      return;
    }
    html += `<div class="row"><div class="row-label"><b>Громкость</b><span>основной выход</span></div>
      <div class="row-ctl"><input type="range" id="audio-vol" min="0" max="1.5" step="0.01"><span class="val" id="v-audio-vol"></span></div></div>
      <div class="row"><div class="row-label"><b>Без звука</b><span>mute</span></div>
      <div class="row-ctl"><label class="switch"><input type="checkbox" id="audio-mute" ${a.muted ? 'checked' : ''}><span></span></label></div></div>`;
    c.innerHTML = html;
    const el = $('#audio-vol');
    setRange(el, a.volume);
    $('#v-audio-vol').textContent = Math.round(a.volume * 100) + '%';
    el.addEventListener('input', () => { setRange(el, el.value); $('#v-audio-vol').textContent = Math.round(el.value * 100) + '%'; });
    el.addEventListener('change', async () => { await act('audio', { volume: parseFloat(el.value) }); await refresh(); });
    $('#audio-mute').addEventListener('change', async (e) => { await act('audio', { mute: e.target.checked }); await refresh(); });
  }

  /* ---------- рендер: уведомления ---------- */
  function renderNotif() {
    const n = S.notifications || {};
    $('#notif-card').innerHTML = `<div class="card-head"><h2>Уведомления</h2><span class="muted">SwayNotificationCenter · swaync</span></div>
      <div class="row"><div class="row-label"><b>Не беспокоить</b><span>скрыть всплывающие уведомления</span></div>
      <div class="row-ctl"><span class="badge ${n.dnd ? 'warn' : 'ok'}">${n.dnd ? 'DND включён' : 'уведомления включены'}</span>
      <label class="switch"><input type="checkbox" id="notif-dnd" ${n.dnd ? 'checked' : ''}><span></span></label></div></div>
      <div class="row"><div class="row-label"><b>В очереди</b><span>уведомлений в центре</span></div><div class="row-ctl"><span class="badge">${n.count || 0}</span></div></div>
      <div class="btn-row" style="margin-top:8px">
        <button class="btn small" data-notif-action="clear">󰃢 Очистить все</button>
        <button class="btn small" data-notif-action="center">󰂚 Открыть центр уведомлений</button>
        <button class="btn small ghost" data-test-notify>󰂚 Тестовое уведомление</button>
      </div>`;
    $('#notif-dnd').addEventListener('change', async (e) => {
      await act('notifications', { action: e.target.checked ? 'dnd_on' : 'dnd_off' });
      await refresh();
    });
  }

  /* ---------- рендер: клавиатура ---------- */
  function renderKeyboard() {
    if (document.activeElement !== $('#kb-layout')) $('#kb-layout').value = S.wm.layout || 'us';
    $('#kb-indep').checked = !!S.wm.layout_independent;
  }

  /* ---------- рендер: система ---------- */
  function renderSystem() {
    const sy = S.system || {}, v = sy.versions || {};
    $('#sys-card').innerHTML = `<div class="card-head"><h2>О системе</h2><span class="muted">рабочее окружение driftwm</span></div>
      <div class="info-grid">
        <div class="info-cell"><div class="k">Узел</div><div class="v">${esc(sy.hostname)}</div></div>
        <div class="info-cell"><div class="k">Ядро</div><div class="v">${esc(sy.kernel)}</div></div>
        <div class="info-cell"><div class="k">Работает</div><div class="v">${esc(sy.uptime)}</div></div>
        <div class="info-cell"><div class="k">driftwm</div><div class="v">${esc(v.driftwm)}</div></div>
        <div class="info-cell"><div class="k">Waybar</div><div class="v">${esc(v.waybar)}</div></div>
        <div class="info-cell"><div class="k">kitty</div><div class="v">${esc(v.kitty)}</div></div>
        <div class="info-cell"><div class="k">fuzzel</div><div class="v">${esc(v.fuzzel)}</div></div>
        <div class="info-cell"><div class="k">mpvpaper</div><div class="v">${esc(v.mpvpaper)}</div></div>
      </div>`;
  }

  function render() {
    if (!S) return;
    applyAccentVars(S.waybar.accent);
    $('#ver-driftwm').textContent = (S.system && S.system.versions && S.system.versions.driftwm) || '';
    if (currentPage === 'appearance') renderAppearance();
    else if (currentPage === 'display') { renderAppearance(); renderDisplay(); }
    else if (currentPage === 'wifi') renderWifi();
    else if (currentPage === 'bluetooth') renderBt();
    else if (currentPage === 'audio') renderAudio();
    else if (currentPage === 'notifications') renderNotif();
    else if (currentPage === 'keyboard') renderKeyboard();
    else if (currentPage === 'system') renderSystem();
    applySearch();
  }

  /* ---------- навигация ---------- */
  function showPage(page) {
    currentPage = page;
    $$('.nav-item').forEach((b) => b.classList.toggle('active', b.dataset.page === page));
    $$('.page').forEach((p) => p.classList.toggle('active', p.dataset.page === page));
    const [t, sub] = PAGES[page] || ['', ''];
    $('#page-title').textContent = t;
    $('#page-sub').textContent = sub;
    render();
  }

  function applySearch() {
    const q = ($('#search').value || '').trim().toLowerCase();
    $$('.nav-item').forEach((b) => {
      const pg = b.dataset.page;
      const txt = (b.textContent + ' ' + (PAGES[pg] || []).join(' ')).toLowerCase();
      b.classList.toggle('hidden', !!q && !txt.includes(q));
    });
    if (!q) {
      $$('.page').forEach((p) => p.classList.toggle('active', p.dataset.page === currentPage));
      $$('.row').forEach((r) => r.classList.remove('hidden'));
      $$('.card').forEach((c) => c.classList.remove('hidden'));
      return;
    }
    let firstPage = null;
    $$('.page').forEach((page) => {
      const pg = page.dataset.page;
      const titleMatch = (PAGES[pg] || []).join(' ').toLowerCase().includes(q);
      let pageHas = false;
      $$('.card', page).forEach((card) => {
        const rows = $$('.row', card);
        let vis = 0;
        rows.forEach((r) => { const m = titleMatch || r.textContent.toLowerCase().includes(q); r.classList.toggle('hidden', !m); if (m) vis++; });
        const headEl = card.querySelector('.card-head');
        const cardMatch = titleMatch || (headEl && headEl.textContent.toLowerCase().includes(q)) || vis > 0;
        card.classList.toggle('hidden', !cardMatch);
        if (cardMatch) pageHas = true;
      });
      page.classList.toggle('active', pageHas);
      if (pageHas && !firstPage) firstPage = pg;
    });
    if (!firstPage) { $$('.page').forEach((p) => p.classList.toggle('active', p.dataset.page === currentPage)); }
  }

  /* ---------- обработчики ---------- */
  function init() {
    $$('.nav-item').forEach((b) => b.addEventListener('click', () => { $('#search').value = ''; showPage(b.dataset.page); }));
    $('#search').addEventListener('input', applySearch);
    $('#btn-refresh').addEventListener('click', async () => { await refresh(false); toast('Состояние обновлено'); });
    $('#btn-close').addEventListener('click', () => { call('quit'); });

    // дизайн и тёмная тема
    $('#design-grid').addEventListener('click', async (e) => {
      const c = e.target.closest('.design-card');
      if (!c) return;
      await act('set_waybar', { design: c.dataset.design });
      await refresh();
    });
    $('#btn-dark-all').addEventListener('click', async () => {
      const r = await call('dark_all');
      if (r && r.ok) toast(r.message || 'Тёмная тема включена');
      else toast((r && r.error) || 'Не удалось применить тёмную тему', true);
    });

    // акцент
    $('#swatches').addEventListener('click', async (e) => {
      const sw = e.target.closest('.swatch');
      if (!sw) return;
      await act('set_waybar', { accent: sw.dataset.color });
      await refresh();
    });
    $('#accent-custom').addEventListener('input', (e) => { $('#accent-hex').textContent = e.target.value; applyAccentVars(e.target.value); });
    $('#accent-custom').addEventListener('change', async (e) => { await act('set_waybar', { accent: e.target.value }); await refresh(); });

    // обои
    $('#wall-pick-image').addEventListener('click', async () => { await act('wallpaper_pick'); await refresh(); });
    $('#wall-pick-video').addEventListener('click', async () => { await act('wallpaper_pick'); await refresh(); });
    $('#wall-opendir').addEventListener('click', () => call('wallpaper_opendir'));
    $('#wall-grid').addEventListener('click', async (e) => {
      const it = e.target.closest('.wall-item');
      if (!it) return;
      await act('wallpaper_set', { file: it.dataset.file });
      await refresh();
    });

    // окна / эффекты
    bindRange($('#wm-corner'), $('#v-wm-corner'), (v) => v + ' px', 'set_wm', 'corner_radius', true);
    bindRange($('#wm-op-f'), $('#v-wm-op-f'), (v) => Math.round(v * 100) + '%', 'set_wm', 'opacity_focused', false);
    bindRange($('#wm-op'), $('#v-wm-op'), (v) => Math.round(v * 100) + '%', 'set_wm', 'opacity', false);
    bindRange($('#wm-blur-r'), $('#v-wm-blur-r'), (v) => String(v), 'set_wm', 'blur_radius', true);
    bindRange($('#wm-anim'), $('#v-wm-anim'), (v) => v.toFixed(2), 'set_wm', 'animation_speed', false);
    $('#wm-blur').addEventListener('change', async (e) => { await act('set_wm', { blur: e.target.checked }); await refresh(); });
    $('#wm-follow').addEventListener('change', async (e) => { await act('set_wm', { focus_follows_mouse: e.target.checked }); await refresh(); });
    $('#wm-snap').addEventListener('change', async (e) => { await act('set_wm', { snap: e.target.checked }); await refresh(); });

    // панель
    bindRange($('#wb-alpha'), $('#v-wb-alpha'), (v) => Math.round(v * 100) + '%', 'set_waybar', 'glass_alpha', false);
    bindRange($('#wb-radius'), $('#v-wb-radius'), fmtRadius, 'set_waybar', 'bar_radius', true);
    bindRange($('#wb-height'), $('#v-wb-height'), (v) => v + ' px', 'set_waybar', 'bar_height', true);
    bindRange($('#ln-width'), $('#v-ln-width'), (v) => v + ' px', 'set_waybar', 'launcher_width', true);
    bindRange($('#ln-height'), $('#v-ln-height'), (v) => v + ' px', 'set_waybar', 'launcher_height', true);
    $$('.shape-btn').forEach((b) => b.addEventListener('click', async () => {
      const sh = b.dataset.shape;
      const r = sh === 'pill' ? 999 : (sh === 'square' ? 0 : 18);
      await act('set_waybar', { bar_radius: r });
      await refresh();
    }));
    $('#module-groups').addEventListener('change', async (e) => {
      const cb = e.target.closest('input[data-module]');
      if (!cb) return;
      const hidden = new Set((S.waybar && S.waybar.hidden_modules) || []);
      if (cb.checked) hidden.delete(cb.dataset.module); else hidden.add(cb.dataset.module);
      await act('set_waybar', { hidden_modules: [...hidden] });
      await refresh();
    });
    $('#modules-reset').addEventListener('click', async () => {
      await act('set_waybar', { hidden_modules: [] });
      await refresh();
      toast('Все элементы панели возвращены');
    });

    // экран
    $('#display-cards').addEventListener('change', (e) => {
      const card = e.target.closest('.display-card');
      if (!card) return;
      const name = card.dataset.name;
      const d = S.displays.find((x) => x.name === name);
      if (!d) return;
      const sel = displaySel[name] || (displaySel[name] = { res: '', hz: 60, scale: Number(d.scale) || 1 });
      if (e.target.classList.contains('d-res')) {
        sel.res = e.target.value;
        sel.touched = true;
        const hz = hzOfRes(d.modes || [], sel.res);
        if (d.mode_hz && sel.res === (/^(\d+x\d+)/.exec(d.mode || '') || [])[1] && !hz.includes(d.mode_hz)) hz.unshift(d.mode_hz);
        if (!hz.includes(sel.hz)) sel.hz = hz[0] || 60;
        card.outerHTML = buildDisplayCard(d);
      } else if (e.target.classList.contains('d-hz')) {
        sel.hz = parseInt(e.target.value, 10);
        sel.touched = true;
      } else if (e.target.classList.contains('d-scale')) {
        const sc = parseScale(e.target.value);
        if (sc >= 0.5 && sc <= 4.0) { sel.scale = sc; sel.touched = true; }
      }
    });
    $('#display-cards').addEventListener('click', async (e) => {
      const btn = e.target.closest('.d-apply');
      if (!btn) return;
      const card = btn.closest('.display-card');
      const name = card.dataset.name;
      const res = $('.d-res', card).value;
      const hz = parseInt($('.d-hz', card).value, 10);
      const scale = parseScale($('.d-scale', card).value);
      if (!(scale >= 0.5 && scale <= 4.0)) { toast('Масштаб от 0.5 до 4.0 (1 = 100%)', true); return; }
      btn.disabled = true;
      const r = await act('display_set', { name, mode: `${res}@${hz}`, scale });
      btn.disabled = false;
      if (r && r.ok) {
        if (r.message) toast(r.message);
        else toast(`Режим ${res}@${hz} Гц, масштаб ${scalePct(scale)} — применено`);
        const sel = displaySel[name];
        if (sel) sel.touched = false;
        await refresh();
      }
    });

    // свой режим (ручной ввод)
    $('#display-custom').addEventListener('click', async (e) => {
      const btn = e.target.closest('.c-apply');
      if (!btn) return;
      const card = btn.closest('#display-custom-card');
      if (!card) return;
      const name = $('.c-mon', card).value;
      const w = parseInt($('.c-w', card).value, 10);
      const h = parseInt($('.c-h', card).value, 10);
      const hz = parseFloat(String($('.c-hz', card).value).replace(',', '.'));
      const scale = parseScale($('.c-scale', card).value);
      if (!(w >= 320 && w <= 16384 && h >= 200 && h <= 16384)) { toast('Разрешение вне диапазона (320–16384 × 200–16384)', true); return; }
      if (!(hz >= 10 && hz <= 1000)) { toast('Частота вне диапазона (10–1000 Гц)', true); return; }
      if (!(scale >= 0.5 && scale <= 4.0)) { toast('Масштаб от 0.5 до 4.0 (1 = 100%)', true); return; }
      btn.disabled = true;
      const r = await act('display_set', { name, width: w, height: h, hz, scale });
      btn.disabled = false;
      if (r && r.ok) {
        if (r.message) toast(r.message);
        else toast(`Свой режим ${w}×${h}@${hz} Гц, масштаб ${scalePct(scale)} — применено`);
        const sel = displaySel[name];
        if (sel) sel.touched = false;
        await refresh();
      }
    });
    $('#display-custom').addEventListener('change', (e) => {
      // при смене монитора в ручном блоке подставить его физический размер и масштаб
      if (!e.target.classList.contains('c-mon')) return;
      const card = e.target.closest('#display-custom-card');
      const d = S.displays.find((x) => x.name === e.target.value);
      if (!card || !d) return;
      const phys = (d.size_phys && d.size_phys.length === 2) ? d.size_phys : (d.size || [1920, 1080]);
      $('.c-w', card).value = phys[0];
      $('.c-h', card).value = phys[1];
      const hz = d.mode_hz || ((/@(\d+(?:\.\d+)?)/.exec(d.mode || '') || [])[1]) || 60;
      $('.c-hz', card).value = hz;
      $('.c-scale', card).value = fmtScale(d.scale || 1);
    });

    // Wi-Fi
    $('#wifi-card').addEventListener('click', async (e) => {
      const b = e.target.closest('[data-wifi-action]');
      if (!b) return;
      const a = b.dataset.wifiAction;
      if (a === 'connect') {
        const ssid = b.dataset.ssid;
        b.disabled = true;
        const r = await act('wifi', { action: 'connect', ssid });
        b.disabled = false;
        if (r && r.ok) { toast('Подключено'); await refresh(); }
        else if (r && r.need_password) {
          openModal(`Пароль сети «${ssid}»`, r.error || 'Введите пароль Wi-Fi (WPA/WEP)', async (pw) => {
            const r2 = await act('wifi', { action: 'connect', ssid, password: pw });
            if (r2 && r2.ok) { toast('Подключено'); await refresh(); }
          });
        }
      } else {
        b.disabled = true;
        await act('wifi', { action: a });
        b.disabled = false;
        await refresh();
      }
    });
    $('#wifi-card').addEventListener('change', async (e) => {
      if (e.target.id === 'wifi-radio') { await act('wifi', { action: e.target.checked ? 'on' : 'off' }); await refresh(); }
    });

    // Bluetooth
    $('#bt-card').addEventListener('click', async (e) => {
      const b = e.target.closest('[data-bt-action]');
      if (!b) return;
      b.disabled = true;
      const r = await act('bt', { action: b.dataset.btAction, mac: b.dataset.mac });
      b.disabled = false;
      if (b.dataset.btAction === 'scan') toast('Поиск устройств (8 с)…');
      await refresh();
    });
    $('#bt-card').addEventListener('change', async (e) => {
      if (e.target.id === 'bt-power') { await act('bt', { action: e.target.checked ? 'on' : 'off' }); await refresh(); }
    });

    // уведомления
    $('#notif-card').addEventListener('click', async (e) => {
      const b = e.target.closest('[data-notif-action]');
      if (b) { await act('notifications', { action: b.dataset.notifAction }); await refresh(); return; }
      if (e.target.closest('[data-test-notify]')) {
        await call('test_notify');
      }
    });

    // клавиатура
    $('#kb-apply').addEventListener('click', async () => {
      await act('set_wm', { layout: $('#kb-layout').value.trim() || 'us', layout_independent: $('#kb-indep').checked });
      await refresh();
      toast('Раскладка сохранена');
    });
    $('#kb-indep').addEventListener('change', async (e) => { await act('set_wm', { layout_independent: e.target.checked }); });

    // система
    $('#sys-card').addEventListener('click', () => {});
    document.querySelector('[data-page="system"]');
    $$('[data-sys]').forEach((b) => b.addEventListener('click', async () => {
      b.disabled = true;
      const r = await act('system', { action: b.dataset.sys });
      b.disabled = false;
      if (r && r.ok && b.dataset.sys === 'restart_bar') toast('Панель перезапущена');
    }));

    // модалка
    $('#modal-cancel').addEventListener('click', closeModal);
    $('#modal-ok').addEventListener('click', () => {
      const pw = $('#modal-input').value;
      const cb = modalCb; closeModal();
      if (cb) cb(pw);
    });
    $('#modal-input').addEventListener('keydown', (e) => { if (e.key === 'Enter') $('#modal-ok').click(); });
    document.addEventListener('keydown', (e) => { if (e.key === 'Escape' && !$('#modal').classList.contains('hidden')) closeModal(); });
  }

  window.addEventListener('DOMContentLoaded', () => {
    init();
    const h = (location.hash || '').slice(1);
    showPage(PAGES[h] ? h : 'appearance');
    refresh(false);
  });
})();
EOF_APP_JS

sed -i "s|@HOME@|${HOME}|g" "$DEST/driftwm/config.toml" && ok "@HOME@ → $HOME в config.toml"

write_file "$APPS/driftwm-settings.desktop" 644 <<EOF_DESKTOP
[Desktop Entry]
Type=Application
Name=Настройки driftwm
Name[en]=driftwm Settings
Comment=Настройки системы: обои, экран (разрешение/Гц), Wi-Fi, Bluetooth, звук, уведомления
Exec=$HOME/.local/bin/driftwm-settings-app
Icon=preferences-system
Terminal=false
Categories=Settings;DesktopSettings;System;
Keywords=settings;wallpaper;обои;wifi;bluetooth;bluetooth;driftwm;
OnlyShowIn=driftwm;
EOF_DESKTOP

write_file "$PICTURES/drift-macos.svg" 644 <<'EOF_WALLPAPER'
<svg xmlns="http://www.w3.org/2000/svg" width="2560" height="1600" viewBox="0 0 2560 1600">
  <!-- «Drift Aurora» — минималистичные обои в духе macOS: глубокий сине-фиолетовый
       градиент, мягкие световые пятна и тонкая световая полоса.
       Рендер в PNG: rsvg-convert -w 2560 -h 1600 drift-macos.svg -o drift-macos.png -->
  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="0.65" y2="1">
      <stop offset="0" stop-color="#070b1d"/>
      <stop offset="0.42" stop-color="#141a3a"/>
      <stop offset="0.78" stop-color="#241c42"/>
      <stop offset="1" stop-color="#0d1a2e"/>
    </linearGradient>
    <radialGradient id="glowBlue" cx="0.42" cy="0.55" r="0.55">
      <stop offset="0" stop-color="#5b8cff" stop-opacity="0.88"/>
      <stop offset="0.5" stop-color="#4f6fe0" stop-opacity="0.32"/>
      <stop offset="1" stop-color="#4f6fe0" stop-opacity="0"/>
    </radialGradient>
    <radialGradient id="glowViolet" cx="0.5" cy="0.5" r="0.5">
      <stop offset="0" stop-color="#a06cff" stop-opacity="0.62"/>
      <stop offset="0.55" stop-color="#a06cff" stop-opacity="0.18"/>
      <stop offset="1" stop-color="#a06cff" stop-opacity="0"/>
    </radialGradient>
    <radialGradient id="glowPink" cx="0.5" cy="0.5" r="0.5">
      <stop offset="0" stop-color="#ff7ab6" stop-opacity="0.46"/>
      <stop offset="0.6" stop-color="#ff7ab6" stop-opacity="0.12"/>
      <stop offset="1" stop-color="#ff7ab6" stop-opacity="0"/>
    </radialGradient>
    <radialGradient id="glowTeal" cx="0.5" cy="0.5" r="0.5">
      <stop offset="0" stop-color="#2dd4bf" stop-opacity="0.42"/>
      <stop offset="0.6" stop-color="#2dd4bf" stop-opacity="0.12"/>
      <stop offset="1" stop-color="#2dd4bf" stop-opacity="0"/>
    </radialGradient>
    <linearGradient id="band" x1="0" y1="0" x2="1" y2="0">
      <stop offset="0" stop-color="#8fb3ff" stop-opacity="0"/>
      <stop offset="0.5" stop-color="#a8c6ff" stop-opacity="0.24"/>
      <stop offset="1" stop-color="#8fb3ff" stop-opacity="0"/>
    </linearGradient>
    <radialGradient id="vignette" cx="0.5" cy="0.46" r="0.78">
      <stop offset="0" stop-color="#000000" stop-opacity="0"/>
      <stop offset="0.72" stop-color="#000000" stop-opacity="0"/>
      <stop offset="1" stop-color="#000000" stop-opacity="0.52"/>
    </radialGradient>
  </defs>

  <rect width="2560" height="1600" fill="url(#bg)"/>

  <!-- Световые пятна -->
  <circle cx="720" cy="960" r="980" fill="url(#glowBlue)"/>
  <circle cx="2150" cy="430" r="820" fill="url(#glowViolet)"/>
  <circle cx="1130" cy="1430" r="740" fill="url(#glowPink)"/>
  <circle cx="2340" cy="1340" r="560" fill="url(#glowTeal)"/>

  <!-- Тонкая световая полоса -->
  <ellipse cx="1280" cy="680" rx="1500" ry="150" fill="url(#band)" opacity="0.55" transform="rotate(-13 1280 680)"/>
  <ellipse cx="1280" cy="620" rx="1250" ry="48" fill="url(#band)" opacity="0.35" transform="rotate(-13 1280 620)"/>

  <!-- Виньетка -->
  <rect width="2560" height="1600" fill="url(#vignette)"/>
</svg>
EOF_WALLPAPER

# -----------------------------------------------------------------------------
#  3. Обои: SVG -> PNG 2560×1600 (стартовые; далее меняются из меню «Обои»)
# -----------------------------------------------------------------------------
log "Готовлю обои в $PICTURES …"
if command -v rsvg-convert >/dev/null 2>&1; then
  rsvg-convert -w 2560 -h 1600 "$PICTURES/drift-macos.svg" -o "$PICTURES/drift-macos.png"
  ok "$PICTURES/drift-macos.png"
else
  warn "rsvg-convert не найден (пакет librsvg) — PNG не создан, будет чёрный фон."
fi

# -----------------------------------------------------------------------------
#  4. Проверка конфигурации driftwm
# -----------------------------------------------------------------------------
if command -v driftwm >/dev/null 2>&1; then
  log "Проверяю конфиг: driftwm --check-config"
  if driftwm --check-config; then
    ok "Конфигурация driftwm корректна."
  else
    warn "driftwm --check-config нашёл замечания — смотрите вывод выше."
  fi
fi

# -----------------------------------------------------------------------------
#  5. Сервисы и локаль: Bluetooth, NetworkManager (Wi-Fi-меню), русские даты
# -----------------------------------------------------------------------------
if [ "$WITH_SERVICES" -eq 1 ] && command -v systemctl >/dev/null 2>&1; then
  log "Включаю сервисы и русскую локаль…"
  $SUDO systemctl enable --now bluetooth 2>/dev/null || warn "bluetooth: не удалось включить (это нормально, если в системе нет адаптера)"
  # Wi-Fi-меню работает через nmcli (NetworkManager). Если система на systemd-networkd,
  # по умолчанию НЕ трогаем её (чтобы не сломать сеть/KDE) — только подсказываем.
  # Переключить принудительно: bash setup_drift.sh --network-manager
  if ! systemctl is-active --quiet NetworkManager 2>/dev/null; then
    if systemctl is-active --quiet systemd-networkd 2>/dev/null || systemctl is-enabled --quiet systemd-networkd 2>/dev/null; then
      if [ "$SWITCH_NETWORK" -eq 1 ]; then
        $SUDO systemctl disable --now systemd-networkd.socket systemd-networkd.service systemd-networkd-wait-online.service 2>/dev/null || true
        $SUDO systemctl enable --now NetworkManager 2>/dev/null || warn "NetworkManager: не удалось запустить"
        sleep 2
      else
        warn "Сеть ведёт systemd-networkd — не переключаю. Для Wi-Fi-меню включите NetworkManager (флаг --network-manager)."
      fi
    else
      $SUDO systemctl enable --now NetworkManager 2>/dev/null || warn "NetworkManager: не удалось запустить"
      sleep 2
    fi
  fi
  if [ -f /etc/locale.gen ] && ! locale -a 2>/dev/null | grep -qi '^ru_RU'; then
    grep -q '^ru_RU.UTF-8' /etc/locale.gen || echo 'ru_RU.UTF-8 UTF-8' | $SUDO tee -a /etc/locale.gen >/dev/null
    $SUDO locale-gen >/dev/null 2>&1 || warn "locale-gen: не удалось сгенерировать ru_RU.UTF-8"
  fi
fi

# -----------------------------------------------------------------------------
#  6. Что дальше
# -----------------------------------------------------------------------------
cat <<'NOTE'

Готово! Дальше — из текстовой консоли (TTY) этой машины, НЕ из SSH:

  export TERMINAL=kitty LAUNCHER=driftwm-launcher
  driftwm-session            # рекомендованный запуск (systemd --user + D-Bus)
  # или классически:
  dbus-run-session -- driftwm

Если запускаете с TTY, где нет XDG_RUNTIME_DIR:
  export XDG_RUNTIME_DIR=/run/user/$(id -u)

Liquid Glass панель (Waybar):
  ✦                      — лаунчер driftwm-launcher (поиск, категории, программы)
  слот окна (1-й)        — активное окно: app + заголовок; ЛКМ — фокус, ПКМ — закрыть, СКМ — stand-in
  слоты 2–4              — остальные открытые окна (ЛКМ — перейти, ПКМ — закрыть)
  CPU/RAM/°C (диск)      — статистика; ЛКМ — настройки
  центр (◎ x,y · N% ⌂ 1 2 3 4) — холст driftwm: обзор/100%/центр/зум/закладки
  часы, 󰄀 скриншот, 󰋩 обои, 󰂚 DND, погода, ♫ медиа, сеть, BT, трей, us, ⚙ настройки
  сеть (ЛКМ)             — меню Wi-Fi: скан, подключение, пароль, nmtui
  Bluetooth (ЛКМ)        — меню: вкл/выкл, поиск 8 с, подключение/отключение
  󰋩 обои / ⚙ настройки    — «Обои»: выбрать картинку (PNG/JPG/WEBP) или живое видео (MP4/WEBM/MKV),
                            файл копируется в ~/Pictures/wallpapers и применяется сразу
                            (картинки — swaybg, видео — mpvpaper; выбор хранится в
                             ~/.config/driftwm-shell/wallpaper.conf)

Горячая шпаргалка:
  Super+Space / Super+D  — лаунчер driftwm-launcher
  Super+Return           — kitty
  Super+W                — Overview (zoom-to-fit)
  Super+1…4              — закладки-«столы», Super+Shift+1…4 — сохранить вид
  Super+A                — домой (0, 0), Super+C — центрировать окно
  Super+= / Super+- / 0  — зум, Super+0 — 100%
  Super+Alt+стрелки      — панорамирование холста, Super+колесо — зум
  Alt+перетаскивание     — двигать окно, Super+перетаскивание — панорама
  Super+Shift+S          — скриншот области в буфер
  Super+Q                — закрыть окно, Super+Ctrl+Shift+Q — выйти из driftwm
  Alt+Shift              — переключить раскладку us/ru

Изоляция от KDE/Plasma (можно держать рядом):
  • driftwm не трогает ~/.config/kdeglobals, kwinrc, gtk-3.0/settings.ini и т.п.;
    все его файлы лежат в ~/.config/{driftwm,waybar,swaync,driftwm-shell},
    ~/.local/bin/driftwm-*, ~/.local/share/driftwm-settings.
  • в сессии driftwm переменные [env] (GTK_THEME=Adwaita:dark, QT_QPA_PLATFORMTHEME=generic,
    QT_STYLE_OVERRIDE=Fusion, XDG_CURRENT_DESKTOP=driftwm, пустые KDE_*) не дают темам Plasma
    попасть в приложения driftwm; портал-бэкенды — ~/.config/xdg-desktop-portal/driftwm-portals.conf.
  • Launcher driftwm-launcher (~/.local/bin/driftwm-launcher) — свой GTK3/layer-shell
    лаунчер: поиск сверху, программы слева, категории справа; fuzzel остался только для
    dmenu-меню (Wi-Fi/Bluetooth/обои/настройки). kitty и fuzzel в driftwm читают конфиги
    из ~/.config/driftwm-shell/ (kitty — через KITTY_CONFIG_DIRECTORY, fuzzel — обёртка
    ~/.local/bin/driftwm-fuzzel), поэтому ~/.config/kitty и ~/.config/fuzzel остаются
    вашими для KDE.

NOTE
