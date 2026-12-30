# driftloom — Liquid Glass дотфайлы для driftwm

Оформление рабочего окружения для Wayland-композитора **driftwm** (бесконечный холст,
Arch Linux) в стиле Liquid Glass: плавающая верхняя панель Waybar из стеклянных капсул,
свой Spotlight-лаунчер `driftwm-launcher` (поиск сверху, программы слева, категории
справа), уведомления swaync, терминал kitty, обои (картинка или живое видео) и
полноценное приложение настроек.

![Рабочий стол](screenshots/desktop-liquid-glass-1920x1080.png)

| Настройки — внешний вид | Настройки — экран |
| --- | --- |
| ![](screenshots/settings-app-appearance.png) | ![](screenshots/settings-app-display.png) |

| Меню обоев | Живые обои (mp4) |
| --- | --- |
| ![](screenshots/menu-wallpaper.png) | ![](screenshots/wallpaper-video-mpvpaper.png) |

## Возможности

- **Свой лаунчер `driftwm-launcher`** (Python + GTK3 + gtk-layer-shell): компактная
  вертикальная панель в стиле жидкого стекла — нейтральная полупрозрачная база без
  градиентов и синевы, глянцевый блик сверху, тонкая светлая кромка. Сверху — строка
  поиска (нечёткий поиск по названию, описанию и ключевым словам), в центре —
  вертикальный список программ с иконками, внизу — панель вкладок-категорий
  (Все, Разработка, Графика, Интернет, Игры, Медиа, Офис, Система, Настройки,
  Утилиты, Другое). Открывается по `Super+Space` / `Super+D` или кликом по ✦ в панели.
  Клавиатура: печатайте сразу, `↑↓` — выбор, `Enter` — запустить, `Tab`/`Shift+Tab` —
  вкладки, `Esc` — закрыть; мышь тоже работает. fuzzel остался только для dmenu-меню
  (Wi-Fi, Bluetooth, обои, настройки).
- **Верхняя панель Liquid Glass** (Waybar): слева — ✦ лаунчер, слот активного окна
  (приложение + заголовок с ограничением ширины), ещё два открытых окна, стрелка «›»
  (поворачивается в «‹», когда открыта панель): вплотную под капсулой открывается
  выпадающая панель с окнами, не влезшими в панель (ширина по заголовкам, высота по числу окон),
  статистика CPU/RAM/диск;
  **по центру — только навигация по холсту driftwm** (`◎ x, y · N%`, `⌂ 0,0`, закладки
  `1 2 3 4`); справа — часы с русской датой, скриншот, обои, «не беспокоить», погода,
  значок мелодии `󰝚` (ЛКМ — компактный плеер под капсулой: трек, прогресс, prev/play-pause/next),
  сеть/Wi-Fi, Bluetooth, трей, раскладка, настройки.
- **Wi-Fi и Bluetooth из панели**: меню сетей и устройств (fuzzel + `nmcli` /
  `bluetoothctl`), подключение с вводом пароля в стеклянном терминале.
- **Обои**: галерея `~/Pictures/wallpapers`, выбор картинки или живого видео
  (mp4/webm/mkv/mov/m4v/avi/gif → `mpvpaper`, картинки → `swaybg`), файловый диалог
  zenity; фон — только обои, без сетки и точек.
- **Приложение «Настройки driftwm»** (GTK3 + WebKit2GTK, Liquid Glass): внешний вид
  (акцент, обои, скругления/прозрачность/blur окон, панель), **экран
  (разрешение и частота из EDID монитора, свой режим с любыми разрешением/частотой
  и масштабом)**, Wi-Fi,
  Bluetooth, звук, уведомления, клавиатура, система.
- **Liquid Glass**: waybar, swaync, driftwm-launcher, fuzzel (меню), kitty, окна driftwm (скругления 22 px,
  blur, полупрозрачность, глянцевые кромки).
- **Не конфликтует с KDE/Plasma**: можно держать оба окружения в одной системе,
  темы не перетекают ни в одну сторону (подробности ниже).

## Требования

- Arch Linux, установленный композитор [driftwm](https://github.com/malbiruk/driftwm)
  (AUR-пакет `driftwm`, версия 0.24+), `systemd`, пользователь с `sudo`.
- Интернет для установки пакетов (AUR: `driftwm`, `mpvpaper`).
- Для запуска в виртуальной машине — QEMU с 3D: `-device virtio-vga-gl -display gtk,gl=on`
  (инструкция: [DRIFTWM-QEMU.md](DRIFTWM-QEMU.md)).

## Установка

```bash
git clone https://github.com/bogdan12347/driftloom.git ~/driftloom
cd ~/driftloom
bash setup_drift.sh
```

Скрипт делает всё сам:

1. ставит пакеты pacman (`waybar fuzzel kitty swaync swaybg swaylock
   xwayland-satellite xdg-desktop-portal* grim slurp wl-clipboard cliphist playerctl
   brightnessctl networkmanager wireplumber pipewire pipewire-pulse polkit-gnome bluez
   bluez-utils zenity mpv python-gobject webkit2gtk-4.1 edid-decode libdrm
   ttf-jetbrains-mono-nerd inter-font adwaita-fonts adwaita-icon-theme jq librsvg
   libnotify curl base-devel git rust pkgconf meson ninja libdisplay-info libinput
   libxkbcommon seatd mesa wayland wayland-protocols`);
2. ставит из AUR `driftwm` и `mpvpaper` (через `paru`/`yay`, иначе `git clone` AUR +
   `makepkg -si`);
3. раскладывает конфиги в `~/.config/{driftwm,waybar,swaync,driftwm-shell}`,
   `~/.config/xdg-desktop-portal/driftwm-portals.conf`, скрипты в `~/.local/bin/driftwm-*`,
   приложение настроек в `~/.local/share/driftwm-settings/`, ярлык «Настройки driftwm»;
   существующие файлы сохраняет как `*.bak.<дата>`;
4. рисует обои `~/Pictures/wallpapers/drift-macos.png` из SVG;
5. включает `seatd`, `bluetooth.service`, генерирует локаль `ru_RU.UTF-8`;
6. проверяет `driftwm --check-config`.

Флаги: `--no-packages` (только конфиги), `--no-services`, `--no-backup`,
`--network-manager` (переключить сеть на NetworkManager, если она на `systemd-networkd`;
по умолчанию скрипт её не трогает), `--dest DIR`, `--help`.

### Запуск

Из текстовой консоли (TTY) машины, где ставили:

```bash
export TERMINAL=kitty
driftwm-session                 # рекомендованный запуск (systemd --user + D-Bus)
# или классически:
dbus-run-session -- driftwm
```

driftwm сам запустит панель, уведомления и обои (`autostart`). Если нет
`XDG_RUNTIME_DIR`: `export XDG_RUNTIME_DIR=/run/user/$(id -u)`.
Логи: `journalctl --user -u driftwm.service -b`.
Подробнее про TTY, QEMU, горячие клавиши и тест — в [DRIFTWM-QEMU.md](DRIFTWM-QEMU.md).

## Горячие клавиши (кратко)

| Клавиши | Действие |
| --- | --- |
| `Super+Space`, `Super+D` | Лаунчер `driftwm-launcher` (поиск, категории, программы) |
| `Super+Return` | kitty |
| `Super+W` / `Super+Shift+W` | Overview `zoom-to-fit` / кластер активного окна |
| `Super+A` / `Super+C` / `Super+X` | домой (0,0) / центрировать окно / окно под курсором |
| `Super+=` / `Super+-` / `Super+0` | зум + / − / 100% |
| `Super+Alt+стрелки` | панорамирование холста |
| `Super+1…4` / `Super+Shift+1…4` | перейти к закладке / сохранить вид как закладку |
| `Alt+перетаскивание` | двигать окно; `Super`+drag — панорама; колесо — зум |
| `Super+Shift+S`, `Print` | скриншот области / всего экрана в буфер |
| `Super+Q` / `Super+Shift+Q` | закрыть окно / свернуть в stand-in |
| `Super+Shift+R` | перечитать `config.toml` |
| `Alt+Shift` | переключить раскладку us/ru |
| `Super+Ctrl+Shift+Q` | выйти из driftwm |

Полные таблицы (включая клики по панели) — в [DRIFTWM-QEMU.md](DRIFTWM-QEMU.md).

## Настройки

- Шестерёнка `⚙` в панели, капсула статистики, «Настройки driftwm» в Spotlight или
  `driftwm-settings-app` (можно `--page display|wifi|bluetooth|audio|notifications|keyboard|system`).
- Что можно настроить: акцентный цвет, обои (картинка/видео/галерея),
  скругление и прозрачность окон, blur, скорость анимаций, фокус за курсором, прилипание,
  прозрачность/скругление/высота панели; **экран: разрешение, частота обновления (Гц) и
  масштаб** (режимы берутся из EDID через `edid-decode`, если он установлен, плюс блок «Свой режим» для
  любой частоты и масштаба, применяются сразу); Wi-Fi,
  Bluetooth, звук, уведомления, раскладка клавиатуры, сведения о системе.
- Акцент и панель хранятся в `~/.config/driftwm-shell/appearance.json`; `style.css`
  рендерится из `style.template.css`. Остальное правится в `~/.config/driftwm/config.toml`.

## Изоляция от KDE/Plasma

Оба окружения могут жить в одной системе:

- установщик пишет только в свои пути (`~/.config/{driftwm,waybar,swaync,driftwm-shell}`,
  `~/.config/xdg-desktop-portal/driftwm-portals.conf`, `~/.local/bin/driftwm-*`,
  `~/.local/share/driftwm-settings`) и не трогает `kdeglobals`, `kwinrc`,
  `gtk-3.0/settings.ini`, `~/.config/autostart`;
- **KDE → driftwm:** `[env]` в `config.toml` задаёт для приложений driftwm
  `GTK_THEME=Adwaita:dark`, `QT_QPA_PLATFORMTHEME=generic`, `QT_STYLE_OVERRIDE=Fusion`,
  `XDG_CURRENT_DESKTOP=driftwm`, `XDG_SESSION_DESKTOP=driftwm`, `XDG_MENU_PREFIX=""` и
  пустые `KDE_*`; порталы — `driftwm-portals.conf` (wlr + gtk), курсор — в `[cursor]`;
- **driftwm → KDE:** kitty читает конфиг из `~/.config/driftwm-shell/kitty`
  (`KITTY_CONFIG_DIRECTORY`), fuzzel запускается обёрткой `driftwm-fuzzel --config …`;
  `~/.config/kitty` и `~/.config/fuzzel` остаются для KDE; ярлык настроек помечен
  `OnlyShowIn=driftwm;`;
- сеть по умолчанию не переключается (см. флаг `--network-manager`).

## Структура репозитория

```
setup_drift.sh                  # установщик (self-contained)
dotfiles/
  driftwm/config.toml           # холст, окна, [env]-изоляция, хоткеи, autostart, outputs
  waybar/{config.jsonc, style.css, style.template.css, scripts/}
  driftwm-shell/{fuzzel.ini, kitty/kitty.conf}
  swaync/{config.json, style.css}
  bin/driftwm-{launcher, wifi,bluetooth,wallpaper,settings,screenshot,fuzzel,settings-app}
  settings-app/{app.py, index.html, style.css, app.js}
  applications/driftwm-settings.desktop
  xdg-desktop-portal/driftwm-portals.conf
  wallpapers/drift-macos.svg
screenshots/                    # как выглядит
DRIFTWM-QEMU.md                 # подробная шпаргалка: QEMU/GL, TTY, хоткеи, настройки, KDE
```

## Проверено на

driftwm 0.24.0 · Waybar 0.16.0 · fuzzel 1.15.1 · kitty 0.51.1 · swaync 0.12.7 ·
mpvpaper 1.9 · Arch Linux (ядро 7.x) в QEMU 11.2 (`virtio-vga-gl`, 1920×1080@60).

Оговорки: в ВМ без Wi‑Fi/Bluetooth/звуковой карты соответствующие разделы честно
показывают «адаптер не найден» (на реальном железе списки появятся); без датчиков
температуры третье число в статистике — занятое место на диске.

## Лицензия

Конфиги, скрипты и оформление — MIT (см. [LICENSE](LICENSE)).
Сам композитор [driftwm](https://github.com/malbiruk/driftwm) — отдельный проект, GPL-3.0-or-later.
