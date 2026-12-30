# driftloom 2.0 — дотфайлы для driftwm: Liquid Glass, Material You, Apple Aqua, Монохром

Оформление рабочего окружения для Wayland-композитора **driftwm** (бесконечный холст,
Arch Linux): единая панель Waybar с четырьмя дизайнами и глубокой настройкой,
свой Spotlight-лаунчер `driftwm-launcher` (fuzzel остался для меню), уведомления swaync, терминал kitty, обои (картинка или живое
видео), компактный плеер и полноценное приложение настроек.

![Рабочий стол](screenshots/desktop-liquid-glass-1920x1080.png)

## Дизайны

![Четыре дизайна панели](screenshots/themes-overview.png)

Полные скриншоты 1920×1080: [Liquid Glass](screenshots/theme-liquid-glass-1920x1080.png) ·
[Material You](screenshots/theme-material-you-1920x1080.png) ·
[Apple Aqua](screenshots/theme-apple-aqua-1920x1080.png) ·
[Монохром](screenshots/theme-monochrome-1920x1080.png).

| Настройки — внешний вид | Настройки — экран |
| --- | --- |
| ![](screenshots/settings-app-appearance.png) | ![](screenshots/settings-app-display.png) |

| Меню обоев | Живые обои (mp4) |
| --- | --- |
| ![](screenshots/menu-wallpaper.png) | ![](screenshots/wallpaper-video-mpvpaper.png) |

## Возможности

- **Верхняя панель** (Waybar) — единая компактная центрированная строка капсул: при скрытии любого модуля остальные сдвигаются без пустых «дырок»; ✦ лаунчер, слот активного окна
  (приложение + заголовок с ограничением ширины), ещё два открытых окна, стрелка «›»
  (поворачивается в «‹», когда открыта панель): вплотную под капсулой открывается
  выпадающая панель с окнами, не влезшими в панель (ширина по заголовкам, высота по числу окон),
  статистика CPU/RAM/диск;
  **по центру — только навигация по холсту driftwm** (`◎ x, y · N%`, `⌂ 0,0`, закладки
  `1 2 3 4`); справа — часы с русской датой, скриншот, обои, «не беспокоить», погода,
  значок мелодии `󰝚` (ЛКМ — компактный плеер под капсулой: трек, прогресс, prev/play-pause/next),
  сеть/Wi-Fi, Bluetooth, трей, раскладка, настройки.
- **Свой лаунчер `driftwm-launcher`** (Python + GTK3 + gtk-layer-shell): компактная
  стеклянная панель — поиск сверху, список программ с иконками и описанием, вкладки
  категорий внизу; поиск нечёткий по названию, описанию, ключевым словам и `.desktop`-id.
  Клавиатура: печатайте сразу, `↑↓`, `Enter`, `Tab`/`Shift+Tab`, `Esc`; мышь тоже
  работает. Открывается по `Super+Space`, `Super+D` или ✦ в панели; повторный вызов
  закрывает. Оформление следует выбранному дизайну и акценту из `appearance.json`;
  размер панели (ширина/высота) настраивается в приложении настроек. fuzzel остался
  только для dmenu-меню (Wi-Fi, Bluetooth, обои, настройки).
- **Wi-Fi и Bluetooth из панели**: меню сетей и устройств (fuzzel + `nmcli` /
  `bluetoothctl`), подключение с вводом пароля в стеклянном терминале.
- **Обои**: галерея `~/Pictures/wallpapers`, выбор картинки или живого видео
  (mp4/webm/mkv/mov/m4v/avi/gif → `mpvpaper`, картинки → `swaybg`), файловый диалог
  zenity; фон — только обои, без сетки и точек.
- **Приложение «Настройки driftwm»** (GTK3 + WebKit2GTK): внешний вид, **экран
  (разрешение и частота из EDID монитора, свой режим с любыми разрешением/частотой
  и масштабом)**, Wi-Fi,
  Bluetooth, звук, уведомления, клавиатура, система.
- **Дизайны и тонкая настройка панели** (в «Настройки → Внешний вид»):
  - 4 дизайна: **Liquid Glass**, **Material You**, **Apple Aqua**, **Монохром** — фон
    самой верхней панели (и капсул) у каждого дизайна свой: тёмное глянцевое стекло,
    тональная поверхность с акцентной кромкой, голубое глянцевое стекло Aqua или
    матовый монохром без градиентов;
  - **38 готовых расцветок** (Catppuccin, Nord, Gruvbox, Tokyo Night, Material You, Apple Aqua, монохром) + свой цвет (HEX/палитра);
  - форма капсул: **пилюля / скруглённые / квадраты** и плавное скругление;
  - прозрачность стекла и высота панели;
  - **размер лаунчера** — ширина и высота его панели;
  - **скрытие и возврат любого элемента панели** (окна, статистика, центр, часы,
    погода, сеть, Bluetooth, трей, раскладка, значок мелодии, настройки и т.д.);
  - кнопка **«Тёмная тема везде»** — переводит GTK/GNOME/XDG, `settings.ini`,
    driftwm (GTK dark / Qt Fusion) и KDE Plasma (где установлено) в тёмное оформление.
- **Liquid Glass** (и выбранный дизайн): waybar, всплывающие панели окон/плеера,
  driftwm-launcher, swaync, fuzzel (меню), kitty, окна driftwm (скругления 22 px, blur, полупрозрачность,
  глянцевые кромки).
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

Скрипт делает всё сам. Если нужные пакеты, `driftwm` и `mpvpaper` уже установлены,
установка пропускается и скрипт сразу идёт дальше по шагам; если найден `driftwm` не
версии `0.24.x`, выводится предупреждение.

1. проверяет и при необходимости ставит пакеты pacman (`waybar fuzzel kitty swaync swaybg swaylock
   xwayland-satellite xdg-desktop-portal* grim slurp wl-clipboard cliphist playerctl
   brightnessctl networkmanager wireplumber pipewire pipewire-pulse polkit-gnome bluez
   bluez-utils zenity mpv python-gobject python-cairo gtk-layer-shell webkit2gtk-4.1 v4l-utils libdrm
   ttf-jetbrains-mono-nerd inter-font adwaita-fonts adwaita-icon-theme jq librsvg
   libnotify curl base-devel git rust cargo pkgconf meson ninja libdisplay-info libinput
   libxkbcommon seatd mesa wayland wayland-protocols`);
2. ставит из AUR `driftwm` и `mpvpaper` (через `paru`/`yay`, иначе `git clone` AUR +
   `makepkg -si`), если их ещё нет;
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

## Обновление с предыдущей версии

Если **driftloom** уже установлен (v1.0.x или более ранняя сборка 2.0):

```bash
cd ~/driftloom
git pull --ff-only
bash setup_drift.sh
```

- Перед обновлением **закройте окно «Настройки driftwm»**, если оно открыто (старый
  процесс может перезаписать конфиг панели при смене темы). После обновления откройте
  настройки заново.
- `setup_drift.sh` сам увидит, что пакеты, `driftwm` и `mpvpaper` уже стоят, пропустит
  pacman/AUR и дальше разложит новые конфиги, скрипты и приложение настроек.
- Старые файлы сохраняются рядом как `*.bak.<дата>`; `appearance.json` и
  `~/.config/driftwm-shell/wallpaper.conf` не затираются — ваши акцент, обои и
  оформление остаются.
- Если не хотите, чтобы скрипт трогал пакеты/сервисы: `bash setup_drift.sh --no-packages --no-services`.
- После обновления перезапустите сессию driftwm (или Waybar) — появится единая строка
  панели, новые дизайны и настройка модулей. Проверка конфига: `driftwm --check-config`.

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
| `Super+Space`, `Super+D` | Лаунчер `driftwm-launcher` (fuzzel — только меню) |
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

- Шестерёнка `⚙` в панели, капсула статистики, «Настройки driftwm» в лаунчере или
  `driftwm-settings-app` (можно `--page display|wifi|bluetooth|audio|notifications|keyboard|system`).
- Что можно настроить: **дизайн** (Liquid Glass / Material You / Apple Aqua / Монохром), **38 расцветок и свой цвет**, форма капсул (пилюля/скруглённые/квадраты), прозрачность и высота панели, **размер лаунчера**, **скрытие/возврат любого модуля панели**, обои (картинка/видео/галерея), кнопка **«Тёмная тема везде»** (GTK/GNOME/XDG/KDE),
  скругление и прозрачность окон, blur, скорость анимаций, фокус за курсором, прилипание; **экран: разрешение, частота обновления (Гц) и
  масштаб** (режимы берутся из EDID через `edid-decode` из `v4l-utils`, плюс блок «Свой режим» для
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
  `~/.config/kitty` и `~/.config/fuzzel` остаются для KDE; лаунчер `driftwm-launcher`
  использует только `~/.config/driftwm-shell/appearance.json`; ярлык настроек помечен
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
  bin/driftwm-{launcher,wifi,bluetooth,wallpaper,settings,screenshot,fuzzel,settings-app}
  settings-app/{app.py, index.html, style.css, app.js}
  applications/driftwm-settings.desktop
  xdg-desktop-portal/driftwm-portals.conf
  wallpapers/drift-macos.svg
screenshots/                    # как выглядит: темы, панель, окно настроек, меню, обои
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

---

## English

**driftloom 2.0** — desktop dotfiles for the [driftwm](https://github.com/malbiruk/driftwm)
Wayland compositor (infinite canvas, Arch Linux): a single floating Waybar strip with
four switchable designs, a custom Spotlight launcher `driftwm-launcher` (fuzzel is kept for menus), swaync notifications, kitty
terminal, picture or live-video wallpapers, a compact music player and a full settings app.

### Designs

![Theme overview](screenshots/themes-overview.png)

Full-size 1920×1080 screenshots: [Liquid Glass](screenshots/theme-liquid-glass-1920x1080.png) ·
[Material You](screenshots/theme-material-you-1920x1080.png) ·
[Apple Aqua](screenshots/theme-apple-aqua-1920x1080.png) ·
[Monochrome](screenshots/theme-monochrome-1920x1080.png).

### Features

- **Waybar panel** — one compact centred row of capsules: hiding any module shifts its
  neighbours with no empty holes. Contains ✦ launcher, the active window (app + clipped
  title), two more windows, the `›` overflow arrow (turns to `‹` while its dropdown is
  open), CPU/RAM/disk stats, canvas navigation (`◎ x, y · N%`, `⌂ 0,0`, bookmarks 1–4),
  clock with Russian date, screenshot, wallpaper menu, DND, weather, music-note icon
  (opens a compact player with track, progress and prev / play-pause / next), network/Wi-Fi,
  Bluetooth, tray, keyboard layout and settings.
- **Custom `driftwm-launcher`** (Python + GTK3 + gtk-layer-shell): compact glass panel —
  search on top (fuzzy match by name, description, keywords and `.desktop` id), app list
  with icons and comments, non-empty category tabs at the bottom. Type to search, `↑↓`,
  `Enter`, `Tab`/`Shift+Tab`, `Esc`; mouse works too. Opens with `Super+Space`, `Super+D`
  or ✦ in the panel; invoking it again closes it. Follows the selected design and accent
  from `appearance.json`; its panel size (width and height) is adjustable in Settings →
  Appearance. fuzzel stays only for dmenu menus (Wi-Fi, Bluetooth, wallpapers, settings).
- **Window overflow popup** — a small drop-down right under the `›` capsule, width fitted
  to the window titles, height fitted to the number of hidden windows.
- **Wi-Fi and Bluetooth** from the panel: fuzzel menus driven by `nmcli` / `bluetoothctl`,
  password entry in a glass terminal.
- **Wallpapers** — `~/Pictures/wallpapers` gallery, picture (`swaybg`) or live video
  (mp4/webm/mkv/mov/m4v/avi/gif via `mpvpaper`), zenity file picker; pure wallpaper with no
  grid or dots.
- **Settings app** (GTK3 + WebKit2GTK): appearance, display (EDID resolution/refresh rate
  from `edid-decode` in `v4l-utils`, custom mode and scale), Wi-Fi, Bluetooth, audio,
  notifications, keyboard, system info.
- **Designs and Waybar customisation** (Settings → Appearance):
  - 4 designs: **Liquid Glass**, **Material You**, **Apple Aqua**, **Monochrome** — both the
    top panel background and the capsules follow the selected design: dark glossy glass,
    tonal surface with an accent border, blue glossy Aqua glass, or flat monochrome without
    gradients;
  - **38 accent presets** (Catppuccin, Nord, Gruvbox, Tokyo Night, Material You, Apple Aqua,
    Monochrome) plus a custom colour picker;
  - capsule shape: **pill / rounded / square** and a smooth corner-radius slider 0–999;
  - glass transparency and bar height;
  - **launcher size** — width and height of its panel;
  - **hide/show any panel module** (windows, stats, canvas nav, bookmarks, clock,
    screenshot, wallpaper, DND, weather, network, Bluetooth, tray, layout, music, settings)
    with “Show all” reset;
  - **“Dark theme everywhere”** button: sets GTK `Adwaita-dark` / `prefer-dark`, writes
    `gtk-application-prefer-dark-theme=1` to `~/.config/gtk-3.0` and `gtk-4.0/settings.ini`,
    keeps driftwm env dark (GTK dark / Qt Fusion) and applies KDE Plasma `BreezeDark` when
    available.
- **No conflict with KDE/Plasma**: both environments coexist; nothing leaks between them
  (`gtk-3.0/settings.ini` is only touched by the explicit “Dark theme everywhere” button).

### Requirements

- Arch Linux, [driftwm](https://github.com/malbiruk/driftwm) 0.24.x (AUR package `driftwm`),
  `systemd`, a user with `sudo`, internet access for packages (AUR: `driftwm`, `mpvpaper`).
- QEMU with 3D: `-device virtio-vga-gl -display gtk,gl=on` (see
  [DRIFTWM-QEMU.md](DRIFTWM-QEMU.md)).

### Installation

```bash
git clone https://github.com/bogdan12347/driftloom.git ~/driftloom
cd ~/driftloom
bash setup_drift.sh
```

`setup_drift.sh` checks packages/driftwm/mpvpaper; if everything is already installed it
skips pacman/AUR and continues. It warns (but continues) if `driftwm` is not 0.24.x. Then it
lays out configs under `~/.config/{driftwm,waybar,swaync,driftwm-shell}`, scripts under
`~/.local/bin`, the settings app under `~/.local/share/driftwm-settings`, generates the
default wallpaper, enables services and checks `driftwm --check-config`. Existing files are
backed up as `*.bak.<date>`.

Flags: `--no-packages`, `--no-services`, `--no-backup`, `--network-manager`, `--dest DIR`,
`--help`.

### Updating from an older driftloom

If driftloom is already installed (v1.0.x or an earlier 2.0 build):

```bash
cd ~/driftloom
git pull --ff-only
bash setup_drift.sh
```

- **Close the “Настройки driftwm” / “driftwm Settings” window before updating** — a
  settings process started from an older version can rewrite the Waybar config with the old
  layout when you switch themes. Reopen settings after updating.
- The installer detects that all packages, `driftwm` and `mpvpaper` are already present,
  skips installation and deploys the new configs, scripts and settings app.
- Old files are backed up as `*.bak.<date>`; `appearance.json` and
  `~/.config/driftwm-shell/wallpaper.conf` are kept, so your accent, wallpaper and look
  survive the update.
- Use `bash setup_drift.sh --no-packages --no-services` if you do not want it to touch
  packages/services.
- Restart driftwm (or Waybar) after updating; verify with `driftwm --check-config`.

### Launch

From a text console (TTY):

```bash
export TERMINAL=kitty
driftwm-session                 # recommended (systemd --user + D-Bus)
# or classically:
dbus-run-session -- driftwm
```

If `XDG_RUNTIME_DIR` is missing: `export XDG_RUNTIME_DIR=/run/user/$(id -u)`.
Logs: `journalctl --user -u driftwm.service -b`.

### Hotkeys (short)

| Keys | Action |
| --- | --- |
| `Super+Space`, `Super+D` | Launcher `driftwm-launcher` (fuzzel for menus only) |
| `Super+Return` | kitty |
| `Super+W` / `Super+Shift+W` | Overview `zoom-to-fit` / active window cluster |
| `Super+A` / `Super+C` / `Super+X` | home (0,0) / centre window / window under cursor |
| `Super+=` / `Super+-` / `Super+0` | zoom + / − / 100% |
| `Super+Alt+arrows` | pan canvas |
| `Super+1…4` / `Super+Shift+1…4` | go to bookmark / save view as bookmark |
| `Alt+drag` | move window; `Super`+drag — pan; wheel — zoom |
| `Super+Shift+S`, `Print` | screenshot region / full screen to clipboard |
| `Super+Q` / `Super+Shift+Q` | close window / suspend to stand-in |
| `Super+Shift+R` | reload `config.toml` |
| `Alt+Shift` | switch us/ru layout |
| `Super+Ctrl+Shift+Q` | quit driftwm |

Full tables (including panel clicks) are in [DRIFTWM-QEMU.md](DRIFTWM-QEMU.md).

### Settings

- Gear `⚙` in the panel, stats capsule, “Настройки driftwm” in the launcher or
  `driftwm-settings-app` (`--page display|wifi|bluetooth|audio|notifications|keyboard|system`).
- Appearance/designs/customisation, wallpapers, window corner radius and opacity, blur,
  animation speed, focus-follows-mouse, snap, display resolution/refresh rate/scale, Wi-Fi,
  Bluetooth, audio, notifications, keyboard layout and system info.
- Appearance is stored in `~/.config/driftwm-shell/appearance.json` and rendered into
  `style.css` from `style.template.css`; the rest lives in `~/.config/driftwm/config.toml`.

### KDE/Plasma isolation

- The installer only writes its own paths and leaves `kdeglobals`, `kwinrc`,
  `gtk-3.0/settings.ini` and `~/.config/autostart` alone.
- **KDE → driftwm:** `[env]` in `config.toml` sets `GTK_THEME=Adwaita:dark`,
  `QT_QPA_PLATFORMTHEME=generic`, `QT_STYLE_OVERRIDE=Fusion`, `XDG_CURRENT_DESKTOP=driftwm`,
  `XDG_SESSION_DESKTOP=driftwm`, empty `KDE_*`; portals come from `driftwm-portals.conf`.
- **driftwm → KDE:** kitty reads `~/.config/driftwm-shell/kitty`
  (`KITTY_CONFIG_DIRECTORY`), fuzzel runs through the `driftwm-fuzzel --config …` wrapper;
  the `driftwm-launcher` reads only `~/.config/driftwm-shell/appearance.json`;
  `~/.config/kitty` and `~/.config/fuzzel` stay untouched for KDE. Network is not switched
  unless `--network-manager` is passed.

### Repository layout

```
setup_drift.sh                  # self-contained installer
dotfiles/
  driftwm/config.toml           # canvas, windows, [env] isolation, hotkeys, autostart, outputs
  waybar/{config.jsonc, style.css, style.template.css, scripts/}
  driftwm-shell/{fuzzel.ini, kitty/kitty.conf}
  swaync/{config.json, style.css}
  bin/driftwm-{launcher,wifi,bluetooth,wallpaper,settings,screenshot,fuzzel,settings-app}
  settings-app/{app.py, index.html, style.css, app.js}
  applications/driftwm-settings.desktop
  xdg-desktop-portal/driftwm-portals.conf
  wallpapers/drift-macos.svg
screenshots/                    # themes, desktop, settings app, menus, wallpapers
DRIFTWM-QEMU.md                 # QEMU/GL, TTY, hotkeys, settings, KDE notes
```

### Tested on / license

driftwm 0.24.0 · Waybar 0.16.0 · fuzzel 1.15.1 · kitty 0.51.1 · swaync 0.12.7 ·
mpvpaper 1.9 · Arch Linux. Configs, scripts and design are MIT (see [LICENSE](LICENSE)).
[driftwm](https://github.com/malbiruk/driftwm) itself is a separate GPL-3.0-or-later project.
