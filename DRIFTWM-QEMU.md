# driftwm на Arch Linux в QEMU: запуск с OpenGL, старт с TTY и проверка

> **Обновление (Liquid Glass 2.0).** Панель переделана в стиль референса: капсулы
> из жидкого стекла, слева — ✦ и открытые окна, по центру — только навигация по холсту,
> справа — часы, скриншот, обои, уведомления, погода, значок мелодии/плеер, Wi-Fi, Bluetooth, трей,
> раскладка, настройки. Добавлены подключение Wi-Fi и Bluetooth из панели и настройка
> обоев (картинка или живое видео mp4/webm) из меню «Настройки»/«Обои».
> Подробности — в разделе **§6**, новые скриншоты — в `screenshots/`.
>
> **Настройки системы — полноценное окно-приложение** (§7): внешний вид (обои, акцент,
> стекло, окна, панель), экран (разрешение, частота обновления и масштаб из EDID),
> Wi-Fi, Bluetooth, звук, уведомления, клавиатура, система.

Шпаргалка к готовой ВМ `~/qemu/arch/arch.qcow2` (Arch Linux, driftwm 0.24.0) и
macOS-дотфайлам из этой папки. Версии проверены 29.12.2026 в самой ВМ:
driftwm 0.24.0 (AUR), waybar 0.16.0, fuzzel 1.15.1, kitty 0.51.1, swaync 0.12.7,
QEMU на хосте 11.2.0, гость — ядро 7.3.11-arch1-2.

---

## 0. Что уже установлено и лежит в ВМ

**Пакеты в ВМ** (ставит `setup_drift.sh`): `driftwm` (AUR, собран `makepkg`),
`base-devel git rust cargo pkgconf`, `libdisplay-info libinput libxkbcommon seatd mesa
wayland wayland-protocols`, `waybar fuzzel kitty swaync swaybg swaylock
xwayland-satellite xdg-desktop-portal xdg-desktop-portal-wlr xdg-desktop-portal-gtk`,
`grim slurp wl-clipboard cliphist playerctl brightnessctl networkmanager wireplumber
pipewire pipewire-pulse pipewire-alsa polkit-gnome`, `ttf-jetbrains-mono-nerd inter-font
adwaita-fonts adwaita-icon-theme jq librsvg libnotify`.

**Конфиги в ВМ** (`~/.config/...`, копии — в `dotfiles/` этой папки):

| Файл | Что это |
| --- | --- |
| `~/.config/driftwm/config.toml` | холст, физика, окна-«стекло», хоткеи, автозапуск, правило `[[outputs]]` для Virtual-1 |
| `~/.config/waybar/config.jsonc`, `style.css` | верхняя стеклянная панель; `scripts/driftwm-canvas.sh` (живой статус через `driftwm msg --json subscribe`), `scripts/driftwm-bookmark.sh` |
| `~/.config/driftwm-shell/fuzzel.ini` | меню Wi-Fi/Bluetooth/обои/настройки (обёртка `driftwm-fuzzel`); лаунчер — `driftwm-launcher`; `~/.config/fuzzel` не трогается |
| `~/.config/driftwm-shell/kitty/kitty.conf` | Catppuccin Mocha, JetBrainsMono Nerd Font, `background_opacity 0.80` (через `KITTY_CONFIG_DIRECTORY`) |
| `~/.config/swaync/config.json`, `style.css` | уведомления и центр уведомлений в том же стекле |
| `~/Pictures/wallpapers/drift-macos.png` | обои «Drift Aurora» 2560×1600 (из `drift-macos.svg`, рендер `rsvg-convert`) |
| `~/.config/waybar/scripts/driftwm-{windows,win-action,stats,weather,dnd,clock,canvas,bookmark}.sh` | модули панели: окна через `driftwm msg --json subscribe`, CPU/RAM/диск, погода (Open-Meteo), DND, русские часы, холст, закладки |
| `~/.local/bin/driftwm-{wifi,bluetooth,wallpaper,settings,screenshot}.sh` | Wi-Fi- и Bluetooth-меню (fuzzel + nmcli/bluetoothctl), выбор обоев (swaybg/mpvpaper), центр настроек, скриншот |
| `~/.config/driftwm-shell/wallpaper.conf` | выбранные обои: `TYPE=image|video` и `FILE=…` |
| `~/.local/share/applications/driftwm-settings.desktop` | ярлык «Настройки driftwm» для лаунчера |

Обои рисует скрипт `driftwm-wallpaper.sh` из `autostart` (`swaybg` для картинки, `mpvpaper` для видео); driftwm фон не рисует (`[background] type = "none"`) — чистые обои без сетки и точек.
Проверка конфига: `driftwm --check-config` → `Config OK`.
Скриншоты работающего стола — в `screenshots/` этой папки.

**На хосте:**
- `~/qemu/arch/start-arch.sh` обновлён: `--gui` теперь поднимает
  `virtio-vga-gl,edid=on,xres=1920,yres=1080` + `-display gtk,gl=on`.
- `~/qemu/arch/qemu-gl/` — распакованные модули virtio-gpu из Arch extra 11.2.0-1
  (`qemu-gl/qemu/*.so`, `qemu-gl/lib/libvirglrenderer.so*`). Скрипт сам подключает их
  через `QEMU_MODULE_DIR`/`LD_LIBRARY_PATH`, если в системе устройство `virtio-vga-gl`
  не найдено (на этом хосте пакеты `qemu-hw-display-virtio-*` не установлены — см. §1).

---

## 1. Запуск ВМ с 3D-ускорением (с хоста)

### Штатный путь (рекомендуется)

На Arch QEMU 11 разрезан на подпакеты, и `virtio-vga-gl` без них не существует:

```bash
sudo pacman -S --needed qemu-hw-display-virtio-vga-gl qemu-hw-display-virtio-gpu-gl \
    qemu-hw-display-virtio-vga qemu-hw-display-virtio-gpu virglrenderer
```

Потом (из графической сессии хоста — окно GTK, GL нужен рабочий OpenGL на хосте):

```bash
cd ~/qemu/arch && ./start-arch.sh --gui
```

Скрипт запускает ВМ фоново (`-daemonize`) и печатает PID/SSH. Переменные скрипта:
`VM_CPUS=4`, `VM_MEM=4096`, `VM_RES=1920x1080`, `VM_GL=0` (отключить GL, std VGA),
`VM_AUDIO=1` (добавить `virtio-sound-pci` через PipeWire хоста), `SSH_PORT=2222`.

### Точная команда QEMU (если запускать вручную)

```bash
qemu-system-x86_64 \
  -name arch-vm -machine q35,accel=kvm -cpu host -smp 4 -m 4096 \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.4m.fd \
  -drive if=pflash,format=raw,file="$HOME/qemu/arch/OVMF_VARS_4m.fd" \
  -drive file="$HOME/qemu/arch/arch.qcow2",if=virtio,format=qcow2,cache=writeback,discard=unmap \
  -device virtio-vga-gl,edid=on,xres=1920,yres=1080 \
  -display gtk,gl=on \
  -nic user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:2222-:22 \
  -serial file:"$HOME/qemu/arch/serial.log" \
  -monitor unix:"$HOME/qemu/arch/monitor.sock",server=on,wait=off \
  -pidfile "$HOME/qemu/arch/qemu.pid" -daemonize
```

Ключевая пара — **`-device virtio-vga-gl`** (в госте появляются `/dev/dri/card1` и
`renderD128`, Mesa поднимает virgl/OpenGL ES) и **`-display gtk,gl=on`** (хост-OpenGL).
Без GL-устройства driftwm на udev-бэкенде не стартует (или падает без EGL).
Остановить ВМ: `~/qemu/arch/stop-arch.sh` (poweroff по SSH, затем ACPI).

### Если `-device virtio-vga-gl` не найден

1) Поставьте пакеты из блока выше. 2) Или используйте локальную папку
`~/qemu/arch/qemu-gl/`: `start-arch.sh` сам выставит
`QEMU_MODULE_DIR=~/qemu/arch/qemu-gl/qemu` и `LD_LIBRARY_PATH=~/qemu/arch/qemu-gl/lib`
(проверено: `qemu-system-x86_64 -device virtio-vga-gl,help` с этими переменными
работает без системных пакетов; вручную — те же две переменные перед командой).

### Проверка, что GL-устройство на месте (внутри ВМ)

```bash
lspci | grep -i vga          # Red Hat, Inc. Virtio 1.0 GPU (rev 01)
ls /dev/dri                  # card1  renderD128
cat /sys/class/drm/card1-Virtual-1/modes | tr '\n' ' '   # 1920x1080 среди режимов
```

QEMU-шный EDID первым режимом отдаёт 640×480, поэтому в
`~/.config/driftwm/config.toml` добавлен блок:

```toml
[[outputs]]
name = "Virtual-1"
mode = "1920x1080@60"
scale = 1.0
```

(после смены разрешения/имени монитора смотрите `driftwm msg state` → `outputs[].name`).

---

## 2. Запуск driftwm из TTY (внутри ВМ)

Переключитесь в окно QEMU «arch-vm» (клавиатуру забирает/отпускает `Ctrl+Alt+G`),
войдите в консоль **tty1**: логин `arch`, пароль `arch`.

### Рекомендуемый способ — `driftwm-session`

```bash
export TERMINAL=kitty LAUNCHER=driftwm-launcher
driftwm-session
```

Что он делает: перезапускается login-shell'ом (подхватывает `/etc/profile` и PAM-env),
импортирует окружение в systemd/D-Bus и стартует `driftwm.service`
(`ExecStart=driftwm --backend udev`), затем ждёт выхода композитора. Логи:
`journalctl --user -u driftwm.service -b`. Autostart из `config.toml` поднимает
`waybar`, `swaync`, `swaybg`. Выход — `Super+Ctrl+Shift+Q` или `driftwm msg action quit`.

### Классический способ — `dbus-run-session`

```bash
export XDG_RUNTIME_DIR=/run/user/$(id -u)      # на TTY обычно уже задан pam_systemd
export TERMINAL=kitty LAUNCHER=driftwm-launcher
dbus-run-session -- driftwm --backend udev
```

`--backend udev` на TTY выбирается сам, но явный флаг не мешает.
`XDG_RUNTIME_DIR` проверяйте, если запускаете не из консольного логина (например,
из скрипта): `echo $XDG_RUNTIME_DIR` → `/run/user/1000`.

### seatd и окружение

- В ВМ: `systemctl is-enabled seatd` → `enabled`, `systemctl is-active seatd` → `active`;
  пользователь `arch` в группе `seat` (`id`). Если нет:
  `sudo systemctl enable --now seatd && sudo usermod -aG seat $USER` и перелогин.
  Запасной вариант — стандартный `systemd-logind` (libseat умеет оба бэкенда).
- **`WLR_RENDERER` driftwm не использует** — это композитор на `smithay`, а не на
  `wlroots`; рендерер выбирается сам через EGL/GBM (при `virtio-vga-gl` — Mesa virgl).
  Если GL в госте вдруг не поднялся, аварийный программный вариант:
  `LIBGL_ALWAYS_SOFTWARE=1 driftwm-session` (или `MESA_LOADER_DRIVER_OVERRIDE=llvmpipe`).
  При мерцании/артефактах в `[backend]` конфига добавьте и перезапустите:
  `wait_for_frame_completion = true` / `disable_direct_scanout = true`.
- Управление работающей сессией из другого TTY или по SSH:
  ```bash
  export XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-1   # имя сокета: ls $XDG_RUNTIME_DIR/wayland-*
  driftwm msg state | jq '.Ok.State | {camera, zoom, windows}'
  driftwm msg --json state | jq -r '.Ok.State.outputs[0] | "\(.name) \(.size|join("x")) \(.zoom)"'
  ```
  Если написать `driftwm msg` без `WAYLAND_DISPLAY` — он скажет
  `WAYLAND_DISPLAY is not set — are you in a driftwm session?`

---

## 3. Горячие клавиши (созданный конфиг, сверено с `driftwm msg bindings`)

**Программы и сессия**
| Клавиши | Действие |
| --- | --- |
| `Super+Space`, `Super+D` | Лаунчер `driftwm-launcher` |
| `Super+Return` | kitty (Catppuccin Mocha, стекло) |
| `Super+Shift+S` | скриншот области в буфер (`grim -g "$(slurp -d)" - \| wl-copy`) |
| `Print` / `Shift+Print` / `Ctrl+Print` | весь экран / область / окно в буфер |
| `Super+L` | блокировка (swaylock) |
| `Super+Shift+R` | перечитать `config.toml` (и шейдер) без перезапуска |
| `Super+Ctrl+Shift+Q` | выйти из driftwm (мгновенно) |
| `Alt+Shift` | переключить раскладку us/ru |

**Холст: навигация и зум**
| Клавиши / мышь | Действие |
| --- | --- |
| `Super+W` | Overview — `zoom-to-fit` (показать все окна и 4 угловых якоря; повтор — вернуться) |
| `Super+Shift+W` | Overview только кластера активного окна |
| `Super+A` | домой, в центр `(0, 0)`; повтор — вернуться |
| `Super+C` | центрировать активное окно на 100% |
| `Super+X` | сфокусировать окно под указателем и прилететь к нему |
| `Super+стрелки` | перейти к ближайшему окну в направлении |
| `Alt+Tab` / `Alt+Shift+Tab` | цикл окон |
| `Super+=` / `Super+-` | зум + / − шагом 12% |
| `Super+0` | зум 100% |
| `Super+Alt+стрелки` | панорамирование холста (мой бинд; заменяет `send-to-output`) |
| `Super+Ctrl+Shift+стрелки` | панорамирование по умолчанию |
| перетаскивание пустого холста, `Super`+перетаскивание, `Super`+колесо | панорама / зум (мышь) |
| колесо / 2 пальца над пустым холстом | зум / панорама |
| трекпад: 3 пальца | панорама; 3-пальцевый пинч — зум; 4 пальца — окна; щипок 4 пальцами внутрь — Overview, наружу — домой |

**Окна**
| Клавиши / мышь | Действие |
| --- | --- |
| `Super+Q` | закрыть окно |
| `Super+Shift+Q` | suspend: окно сворачивается в «stand-in», `Enter`/клик — вернуть |
| `Super+F` | полноэкранный режим |
| `Super+M` / `Super+Shift+M` | maximize (с кластером / один) |
| `Super+T` | прикрепить окно к экрану (pin) |
| `Super+Shift+стрелки` | сдвинуть к следующей точке прилипания |
| `Super+Ctrl+стрелки` | изменить размер до точки прилипания |
| `Alt`+ЛКМ тянуть | двигать окно; `Alt`+ПКМ — ресайз; `Alt`+СКМ — maximize |
| `Super`+СКМ по окну | fill-window (заполнить свободное место) |

**Закладки-«столы»**
| Клавиши | Действие |
| --- | --- |
| `Super+1…4` | перейти к закладке 1–4 (углы ±1750) |
| `Super+Shift+1…4` | сохранить текущий вид как закладку 1–4 |
| клик по `1…4` в панели / ПКМ по ним | перейти / сохранить; активная закладка подсвечена синим |

**Мышь по верхней панели Waybar**
| Элемент | ЛКМ | ПКМ | СКМ / колесо |
| --- | --- | --- | --- |
|  (логотип) | fuzzel | — | — |
| `◎ x, y · N%` | Overview (`zoom-to-fit`) | зум 100% | СКМ — в `(0,0)`, колесо — зум |
| `⌂ 0,0` | камера в `(0, 0)` | `home-toggle` | — |
| `1 2 3 4` | перейти к закладке | сохранить вид | — |
| `us`/`ru` | переключить раскладку | — | — |
| часы | — | — | колесо: месяцы/годы календаря (тултип) |
| `eth0` | `kitty -e nmtui` | — | — |
| громкость | mute | +5% | колесо ±5% |

---

## 4. Пошаговый тест после запуска

1. **Старт.** После `driftwm-session` экран: обои-градиент (без сетки и точек),
   сверху плавающая полупрозрачная панель-пилюля с отступами 16/10 и радиусом 21:
   слева , `◎ 0, 0 · 100%`, `⌂ 0,0`; в центре `1 2 3 4`; справа `eth0`, громкость,
   `us`, часы `14:40 · 29 Dec`. Нижнего таскбара нет.
2. **Терминал.** `Super+Return` → kitty: Catppuccin Mocha, скругления 18 px,
   полупрозрачный фон с blur, тонкая светлая рамка. Подвигайте мышью за шапку/`Alt`+drag.
3. **Лаунчер.** `Super+Space` → панель `driftwm-launcher`: стекло, поиск сверху,
   список программ с иконками, вкладки категорий внизу. Введите `kitty`, `Enter` —
   окно появится рядом; `Esc` — закрыть.
4. **Холст.** `Super+W` — Overview: зум ~24%, видны 5 якорных зон (центр + 4 угла
   ±1750); `Super+W` ещё раз — назад. `Super+1…4` — перелёт к углам; `Super+Shift+2`
   сохраняет текущий вид во 2-ю закладку (в панели «2» станет синей). `Super+A` — домой.
   `Super+Alt+стрелки` / `Super`+drag / drag пустого места — панорама с инерцией;
   `Super+=`/`-`/`0`, колесо — зум (плавный, `camera_speed = 0.18`, `drift = 0.65`).
5. **Окна.** Откройте второй терминал, `Alt`+drag — притащите рядом: окна
   примагничиваются с зазором 16 px; `Alt+Tab` — переключение; `Super+C` — центрировать;
   `Super+M` — maximize; `Super+Q` — закрыть; `Super+Shift+Q` — stand-in и возврат.
6. **Панель.** Клик по `◎ …` — Overview; ПКМ — 100%; СКМ — в центр; колесо на модуле —
   зум; клик по `⌂ 0,0` — камера в `(0,0)`; клик по  — fuzzel. Статус в панели живой:
   цифры меняются при панораме/зуме (скрипт слушает `driftwm msg --json subscribe`).
7. **Уведомления.** `notify-send "driftwm" "Привет"` → карточка справа сверху
   (тёмное стекло, радиус 18). `swaync-client -t -sw` — центр уведомлений,
   `swaync-client -d` — режим «не беспокоить».
8. **Проверка через IPC** (из второго TTY/SSH):
   ```bash
   export XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-1
   driftwm msg state
   driftwm msg --json state | jq '.Ok.State | {camera, zoom, n_windows:(.windows|length), active_bookmark}'
   driftwm msg screenshot -o /tmp/canvas.png   # снимок холста силами driftwm
   grim /tmp/screen.png                        # снимок экрана как есть (с панелью)
   ```
9. **Выход/возврат.** `Super+Ctrl+Shift+Q`; снова `driftwm-session` — вид и окна
   вернутся (окна — как stand-in'ы; клик/`Enter` запускает приложение на месте).
   Сохранённая сессия: `~/.local/state/driftwm/session.json`; чтобы начать «с чистого
   листа»: `rm ~/.local/state/driftwm/session.json` при остановленном driftwm.

---

## 5. Файлы этой папки и переустановка

```
setup_drift.sh                 # self-contained: пакеты + конфиги + обои + проверка
dotfiles/                      # те же файлы для чтения/правки
  driftwm/config.toml
  waybar/{config.jsonc,style.css,scripts/driftwm-canvas.sh,scripts/driftwm-bookmark.sh}
  driftwm-shell/fuzzel.ini  driftwm-shell/kitty/kitty.conf  swaync/{config.json,style.css}
  xdg-desktop-portal/driftwm-portals.conf  bin/driftwm-{fuzzel,launcher}
  wallpapers/drift-macos.svg
screenshots/                   # Liquid Glass: стол, части бара, меню, живые обои
DRIFTWM-QEMU.md                # этот файл
```

В `dotfiles/` добавлены: `bin/driftwm-{wifi,bluetooth,wallpaper,settings,screenshot}.sh`,
`waybar/scripts/driftwm-{windows,win-action,stats,weather,dnd,clock}.sh`,
`applications/driftwm-settings.desktop`, `settings-app/{app.py,index.html,style.css,app.js}`, `bin/driftwm-settings-app`, `waybar/style.template.css`.

- В ВМ уже лежат `~/setup_drift.sh` и `~/dotfiles/`.
- Переложить только конфиги после правок: `bash ~/setup_drift.sh --no-packages`
  (старые файлы получают `.bak.<дата>`; `--no-backup` отключает бэкапы).
- На чистой Arch-ВМ: `bash setup_drift.sh` — поставит пакеты, соберёт driftwm из AUR
  (paru/yay, иначе `git clone` AUR + `makepkg -si`), разложит конфиги, отрендерит обои,
  запустит `driftwm --check-config`.
- Живые правки: `driftwm --check-config` проверяет TOML; `Super+Shift+R` перечитывает
  конфиг без перезапуска; `touch ~/.config/driftwm/config.toml` перечитывает шейдер.
- Что крутить под себя: `[decorations]` — `corner_radius` (18), `opacity`/`blur`,
  `border_*`; `[effects]` — `blur_radius`, `animation_speed`; `[navigation]` — `drift`,
  `camera_speed`; `[zoom]` — `step`, `mouse_speed`; цвета и радиусы панели/лаунчера —
  в `style.css`/`fuzzel.ini` (палитра Catppuccin Mocha: `#89b4fa`, `#cdd6f4`, `#1e1e2e`);
  обои — правится `drift-macos.svg`, затем
  `rsvg-convert -w 2560 -h 1600 drift-macos.svg -o drift-macos.png`.

---

## 6. Liquid Glass 2.0: панель, Wi-Fi/Bluetooth, живые обои

### 7.1. Что нового

- **Панель Waybar** собрана из отдельных «капсул» жидкого стекла (тёмная полупрозрачная
  база + глянцевый блик сверху + светлая кромка + тень, радиус 999 px, отступы 12/8 px).
  Стиль обновлён и у остальной системы: `swaync` (карточки/центр уведомлений, радиус 22–26),
  `fuzzel` (радиус 26, глянцевая кромка), `kitty` (прозрачность 0.80 + blur),
  `driftwm` (`corner_radius 22`, `opacity 0.87/0.94`, `blur_radius 5`, `blur_strength 1.35`,
  ярче кромка `#ffffff4d`).
- **Слева** — ✦ (лаунчер), слот активного окна (`app · заголовок`, ширина ограничена),
  ещё два окна (`app`), затем капсула-стрелка `›` (при открытой панели поворачивается в `‹`):
  клик открывает вплотную под капсулой выпадающую панель с окнами, не влезшими в панель
  (ширина подстраивается под заголовки, высота — по числу окон; клик/Enter — перейти к окну,
  Esc или клик вне — закрыть); капсула статистики
  (CPU %, RAM %, температура или диск %).
- **По центру** — только навигация по холсту driftwm: `◎ x, y · N%`, `⌂ 0,0`, закладки `1 2 3 4`
  (активная подсвечена синим). Клики: обзор (`zoom-to-fit`), 100 %, центр (0,0), колесо — зум,
  закладки — перейти / ПКМ сохранить.
- **Справа** — часы `15:04 • Вт, 29.12` (русская дата + `cal` в подсказке), скриншот `󰄀`
  (ЛКМ — область, ПКМ — весь экран), обои `󰋩`, DND `󰂚`, погода `⛅ −13°C` (Open-Meteo, Иркутск,
  кэш 20 мин, координаты — в `~/.config/driftwm-shell/weather.conf`), значок мелодии `󰝚`
  (всегда виден, подсвечивается при воспроизведении; ЛКМ открывает вплотную под капсулой
  компактный Liquid Glass плеер: трек, исполнитель, прогресс, время, кнопки prev/play-pause/next,
  клик вне или Esc — закрыть), сеть `eth0` (ЛКМ — меню Wi-Fi, ПКМ — вкл/выкл радио),
  Bluetooth `󰂲 BT` (ЛКМ — меню, ПКМ — вкл/выкл), трей, раскладка `ru/us`, шестерёнка настроек.

### 7.2. Управление панелью

| Элемент | ЛКМ | ПКМ | СКМ / колесо |
| --- | --- | --- | --- |
| ✦ | Лаунчер `driftwm-launcher` | — | — |
| окно 1 (активное) | перейти к окну (если stand-in — запустить) | закрыть | свернуть в stand-in |
| окна 2–4 | перейти к окну | закрыть | — |
| `󰻻 CPU 󰍛 RAM 󰋊 диск` | меню «Настройки» | — | — |
| центр: `◎ x, y · N%` | Overview (`zoom-to-fit`) | зум 100% | СКМ — в (0,0), колесо — зум |
| `⌂ 0,0` | камера в (0,0) | `home-toggle` | — |
| `1 2 3 4` | перейти к закладке | сохранить текущий вид | — |
| часы | — | — | — (календарь в подсказке) |
| `󰄀` скриншот | выделить область в буфер | весь экран в буфер | — |
| `󰋩` обои | меню обоев | — | — |
| `󰂚` уведомления | вкл/выкл «не беспокоить» | — | — |
| погода | — | — | — |
| `󰝚` мелодия | открыть/закрыть компактный плеер | — | — |
| сеть (`eth0`/Wi-Fi) | меню Wi-Fi и сетей | Wi-Fi вкл/выкл | — |
| Bluetooth | меню Bluetooth | адаптер вкл/выкл | — |
| `ru`/`us` | переключить раскладку | — | — |
| `󰒓` | меню «Настройки» | — | — |

### 7.2.1. Дизайн и тонкая настройка панели

В окне **«Настройки → Внешний вид»**:

- **Дизайн**: `Liquid Glass`, `Material You`, `Apple Aqua`, `Монохром` — меняет стиль
  капсул Waybar, всплывающей панели окон, плеера, подсказок и меню (fuzzel).
- **Акцентный цвет**: 38 готовых расцветок (Catppuccin, Nord, Gruvbox, Tokyo Night,
  Material You, Apple Aqua, монохром) и свой цвет через палитру/HEX.
- **Верхняя панель**: форма капсул (`Пилюля` / `Скруглённые` / `Квадраты`), ползунок
  скругления 0–999, прозрачность стекла, высота.
- **Элементы панели**: переключатель для **каждого** модуля слева/в центре/справа —
  можно скрыть и вернуть любой (активное окно, окна 2–3, стрелку «ещё окна», статистику,
  навигацию холста, закладки, часы, скриншот, обои, DND, погоду, сеть, Bluetooth,
  трей, раскладку, значок мелодии, шестерёнку). Кнопка «Показать все» возвращает всё.
  Скрытые элементы учитываются в логике окон и плеера (позиция всплывающих панелей).
- **Тёмная тема везде**: включает `Adwaita-dark`/`prefer-dark` (gsettings), пишет
  `gtk-application-prefer-dark-theme=1` в `~/.config/gtk-3.0/settings.ini` и
  `~/.config/gtk-4.0/settings.ini`, поддерживает тёмные переменные driftwm и
  переключает KDE Plasma на `BreezeDark` (если установлен).

### 7.3. Wi-Fi

- Работает через **NetworkManager** (`nmcli`): в ВМ `systemd-networkd` заменён на
  `NetworkManager` (eth0 — «Wired connection 1», DHCP 10.0.2.15), радио Wi-Fi включено.
- Меню (`driftwm-wifi.sh menu`): вкл/выкл радио, «Сканировать заново», список сетей
  с иконкой уровня сигнала и замком, `●` у текущей (клик — отключиться), «Другие сети
  (nmtui)…». При выборе сети: сначала `nmcli device wifi connect` без пароля; если нужен
  пароль — открывается стеклянный терминал kitty с запросом пароля (`read -s`), затем
  подключение и уведомление. Открывается кликом по сети/` eth0` или через `󰒓`.
- **В этой ВМ Wi-Fi адаптера нет** (QEMU эмулирует только проводной eth0), поэтому меню
  честно показывает «Проводная сеть: eth0 ●» и «Wi-Fi адаптер не найден». На реальном
  железе (или с USB Wi-Fi-адаптером, проброшенным в ВМ) меню сразу показывает сети.

### 7.4. Bluetooth

- Установлены `bluez` + `bluez-utils`, служба `bluetooth.service` включена (`enabled`).
- Меню (`driftwm-bluetooth.sh menu`): вкл/выкл адаптера, «Поиск новых устройств (8 с)»,
  список подключённых (`●`), сопряжённых и найденных устройств; клик — подключить/отключить
  (при необходимости `pair` + `trust`), уведомление о результате. Все вызовы `bluetoothctl`
  обёрнуты в `timeout 3`, чтобы меню не зависало без адаптера.
- **В ВМ Bluetooth-адаптера нет** — в QEMU он не эмулируется; systemd пропускает службу
  (`ConditionPathIsDirectory=/sys/class/bluetooth`), панель показывает `󰂲 BT`. На реальной
  машине с адаптером всё работает; при желании можно пробросить USB-BT через `-device usb-host`.

### 7.5. Обои: картинка или живое видео

- Папка: `~/Pictures/wallpapers` (картинки PNG/JPG/WEBP/BMP/GIF, видео MP4/WEBM/MKV/MOV/M4V/AVI).
  Там уже лежат `drift-macos.png` (по умолчанию) и демо-ролик `aurora-loop.mp4` (12 с, 1280×720).
- Меню `󰋩` (или `⚙ → Обои`):
  - **«Выбрать файл с компьютера…»** — файловый диалог `zenity` (в ВМ открывается, проверено),
    выбранный файл копируется в `~/Pictures/wallpapers` и применяется сразу; если `zenity`
    недоступна — откроется kitty с вводом пути.
  - **«Открыть папку обоев»** — kitty в папке обоев.
  - список всех файлов с иконками, текущие отмечены `●`.
- Как применяется: картинка → `swaybg -i <файл> -m fill`; видео → `mpvpaper -f -o
  "no-audio --loop --panscan=1.0 --hwdec=auto --really-quiet …" ALL <файл>`. Поверх — прозрачная
  чистый фон без сетки и точек, окна с blur продолжают работать.
- Выбор хранится в `~/.config/driftwm-shell/wallpaper.conf` (`TYPE=image|video`, `FILE=…`);
  при старте сессии `autostart` запускает `~/.local/bin/driftwm-wallpaper.sh apply`.
- CLI: `driftwm-wallpaper.sh list | current | set <файл> | apply | menu`.
- Проверено в ВМ: `set ~/Pictures/wallpapers/aurora-loop.mp4` → `mpvpaper` запущен, два кадра
  с интервалом 1.5 с отличаются (mean diff ≈ 47/77/138 по RGB) — видео действительно играет;
  затем возвращены обои-картинка. Скриншот — `screenshots/wallpaper-video-mpvpaper.png`.

### 7.6. Что важно знать после обновления

- Waybar запускается из `autostart` как `LANG=ru_RU.UTF-8 waybar` — в C-локали GTK не умеет
  конвертировать UTF-8, и модули с кириллицей/иконками Nerd Font остаются пустыми
  (`g_convert_error` в логе). Сгенерирована локаль `ru_RU.UTF-8` (setup_drift.sh делает это сам).
- Часы сделаны отдельным скриптом `driftwm-clock.sh` (`LC_TIME=ru_RU.UTF-8 date` + `cal`
  в подсказке): штатный модуль `clock` Waybar печатает день недели в C-локали (`Tue` вместо `Вт`).
- Погода округляется через `jq` (системный `printf '%.0f'` в русской локали ломается на точке).
- `zenity` — GTK4-диалог, выглядит в системной светлой теме Adwaita (на общий Liquid Glass
  не влияет, только сам файловый диалог).
- В `start-arch.sh` исправлено определение `virtio-vga-gl`: QEMU возвращает код 0 даже для
  несуществующего устройства, поэтому проверяется вывод `-device virtio-vga-gl,help`
  (иначе fallback `qemu-gl/` не подключался и ВМ не стартовала).

### 7.7. Новые скриншоты (`screenshots/`)

- `desktop-liquid-glass-1920x1080.png` — рабочий стол целиком;
- `bar-left-windows-stats.png`, `bar-center-canvas.png`, `bar-right-system.png` — части панели крупно;
- `menu-wallpaper.png`, `menu-wifi.png`, `menu-bluetooth.png` — Liquid Glass меню (fuzzel);
- `wallpaper-video-mpvpaper.png` — живые обои из mp4 (демо `aurora-loop.mp4`);
- `wallpaper-file-picker.png` — выбор файла через zenity;
- `settings-app-appearance.png`, `settings-app-display.png`, `settings-app-wifi.png`,
  `settings-app-system.png` — окно настроек (§7).

## 7. Приложение «Настройки driftwm» (полноценное окно)

Открывается шестерёнкой `󰒓` в панели, кликом по капсуле статистики, из лаунчера (`driftwm-launcher` →
«Настройки driftwm»), из быстрого меню `~/.local/bin/driftwm-settings.sh` («Открыть окно
настроек…») или командой `driftwm-settings-app`. Можно открыть сразу на нужной странице:
`driftwm-settings-app --page display` (страницы: `appearance`, `display`, `wifi`,
`bluetooth`, `audio`, `notifications`, `keyboard`, `system`).

**Технология:** Python 3 + GTK3 + WebKit2GTK 4.1 (`python-gobject`, `webkit2gtk-4.1`),
интерфейс — HTML/CSS/JS в стиле Liquid Glass (`~/.local/share/driftwm-settings/`:
`app.py`, `index.html`, `style.css`, `app.js`; запуск — `~/.local/bin/driftwm-settings-app`).
Окно без системной шапки: driftwm сам рисует скругления 22 px, тень и размытие (правило
`[[window_rules]] app_id = "driftwm-settings"`, размер 1140×760). Интерфейс с бэкендом
общается через `window.webkit.messageHandlers.backend` (JSON), бэкенд правит `config.toml`,
`style.css`/`style.template.css`, `fuzzel.ini` и вызывает системные утилиты.

### 7.1. Разделы

| Раздел | Что настраивается |
| --- | --- |
| **Внешний вид** | акцентный цвет (8 пресетов + свой color-picker; меняет панель, закладки, fuzzel); обои — галерея `~/Pictures/wallpapers` с миниатюрами, «Картинка…»/«Видео…» (zenity), «Папка»; окна driftwm: скругление 0–32, прозрачность активного/неактивного окна, blur вкл/выкл, сила размытия 1–10, скорость анимаций, фокус за курсором, прилипание; панель Waybar: прозрачность стекла 10–95 %, скругление капсул (999 = пилюля), высота 32–60 px |
| **Экран** | по каждому монитору: **разрешение** (режимы из EDID через `edid-decode`), **частота обновления** (Гц для выбранного разрешения), **масштаб** (любое число 0.5–4.0, 1 = 100 %) + «Применить»; ниже — карточка **«Свой режим»**: монитор, ширина, высота, частота (любая, например 180 Гц, даже если ее нет в EDID) и масштаб — пишет `mode = "1920x1080@180"` / `"1920x1080"` и `scale` в `[[outputs]]`, проверяет `driftwm --check-config` (при ошибке откатывает) и применяет через `driftwm msg action reload-config` с ожиданием изменения размера. В ВМ: `Virtual-1`, 23 режима — 5120×2160@50, 4096×2160@50, 3840×2160@60/@50, 2560×1080@50, 1920×1080@60/@50, 1920×1200@60, 1680×1050@60, 1440×900@60, 1280×768@60, 1024×768@60, 800×600@60, 640×480@60 и др. Проверено: `1280x768@60` + scale 1.25 → `size [1024,615]`; ручной `1600x900@75` ×2 → `[800,450]`; `1920x1080@180` → `[1920,1080]`, затем возврат на `1920x1080@60` |
| **Wi-Fi и сеть** | состояние NetworkManager, проводные подключения (`Wired connection 1`), переключатель радио Wi-Fi, «Сканировать», список сетей с уровнем сигнала/защитой, «Подключить» (если сеть просит пароль — модалка ввода пароля → `nmcli device wifi connect … password …`), «Отключить». В ВМ Wi-Fi адаптера нет — показывает «нет адаптера» и проводную сеть |
| **Bluetooth** | состояние службы/адаптера, вкл/выкл, «Поиск устройств (8 с)», список подключённых/сопряжённых/найденных, «Подключить/Отключить» (с `pair`/`trust` при необходимости). В ВМ адаптера нет — «Служба не запущена/адаптер не найден» |
| **Звук** | громкость (слайдер 0–150 %), mute; если аудиовыхода нет — подсказка про `VM_AUDIO=1 ./start-arch.sh --gui` |
| **Уведомления** | «Не беспокоить» вкл/выкл, счётчик очереди, «Очистить все», «Открыть центр уведомлений», «Тестовое уведомление» |
| **Клавиатура** | раскладки (`us,ru`, применяется в `[input.keyboard]` при сохранении), независимость Super-хоткеев от раскладки, подсказка про Alt+Shift |
| **Система** | узел, ядро, uptime, версии driftwm 0.24.0 / Waybar 0.16.0 / kitty 0.51.1 / fuzzel 1.15.1 / mpvpaper 1.9; «Перезапустить панель», «Перечитать конфиг driftwm», «Папка config.toml», «Заблокировать экран» |

Вверху — поиск по настройкам (фильтрует разделы и строки), кнопка обновления состояния и ✕ (закрыть).

### 7.2. Как это устроено с файлами

- Акцент и параметры панели: `~/.config/driftwm-shell/appearance.json`
  (`accent`, `glass_alpha`, `bar_radius`, `bar_height`). Из него рендерится
  `~/.config/waybar/style.css` по шаблону `~/.config/waybar/style.template.css`
  (токены `__ACCENT__`, `__ACCENT_A_28__`, `__ACCENT_A_92__`, `__GLASS_BG__`,
  `__BAR_RADIUS__`), обновляется высота в `config.jsonc` и акцент в `fuzzel.ini`;
  затем Waybar перезапускается (`LANG=ru_RU.UTF-8`).
- Окна/эффекты/раскладка/экран — точечные правки `~/.config/driftwm/config.toml`
  (мини-патчер TOML в `app.py`: `[decorations]`, `[effects]`, `[snap]`, `[background]`,
  `[input.keyboard]`, `[[outputs]]`, `focus_follows_mouse`) и `driftwm msg action reload-config`.
- Обои/звук/Wi-Fi/Bluetooth/уведомления — те же скрипты и утилиты, что и в панели
  (`driftwm-wallpaper.sh`, `wpctl`, `nmcli`, `bluetoothctl`, `swaync-client`).
- Пакеты для приложения добавлены в `setup_drift.sh`: `python-gobject`, `webkit2gtk-4.1`,
  `edid-decode`, `libdrm`. Скрипт устанавливает приложение в
  `~/.local/share/driftwm-settings/` и ярлык в `~/.local/bin/driftwm-settings-app`.

### 7.3. Скриншоты

- `screenshots/settings-app-appearance.png` — «Внешний вид» (акцент, обои-галерея, окна, панель);
- `screenshots/settings-app-display.png` — «Экран» (разрешение, Гц, масштаб);
- `screenshots/settings-app-wifi.png` — «Wi-Fi и сеть»;
- `screenshots/settings-app-system.png` — «Система».

## 8. Сосуществование с KDE/Plasma

Дотфайлы можно держать рядом с KDE: установщик пишет только в свои пути, а темы не
перетекают ни в одну сторону.

- **Файлы driftwm** лежат в `~/.config/{driftwm,waybar,swaync,driftwm-shell}`,
  `~/.config/xdg-desktop-portal/driftwm-portals.conf`, `~/.local/bin/driftwm-*`,
  `~/.local/share/driftwm-settings`, `~/Pictures/wallpapers/drift-macos.*`.
  `kdeglobals`, `kwinrc`, `gtk-3.0/settings.ini`, `~/.config/kitty`, `~/.config/fuzzel`
  не изменяются.
- **KDE → driftwm:** в `[env]` driftwm config.toml для всех запускаемых приложений заданы
  `GTK_THEME=Adwaita:dark`, `QT_QPA_PLATFORMTHEME=generic`, `QT_STYLE_OVERRIDE=Fusion`,
  `XDG_CURRENT_DESKTOP=driftwm`, `XDG_SESSION_DESKTOP=driftwm`, `XDG_MENU_PREFIX=""`,
  пустые `KDE_FULL_SESSION`, `KDE_SESSION_VERSION`, `KDE_SESSION_UID` — темы Plasma и
  Breeze не попадают в приложения driftwm. Портал-бэкенды — `driftwm-portals.conf`
  (wlr + gtk), а не KDE-портал. Курсор задан в `[cursor]` driftwm.
- **driftwm → KDE:** kitty в driftwm читает конфиг из `~/.config/driftwm-shell/kitty`
  (`KITTY_CONFIG_DIRECTORY`), fuzzel — через `driftwm-fuzzel --config …`, а лаунчер
  `driftwm-launcher` читает только `~/.config/driftwm-shell/appearance.json`;
  `~/.config/kitty` и `~/.config/fuzzel` остаются вашими для KDE. Ярлык
  «Настройки driftwm» помечен `OnlyShowIn=driftwm;` и в меню KDE не появляется.
- **Сеть:** `setup_drift.sh` по умолчанию не переключает систему с `systemd-networkd` на
  NetworkManager (Wi-Fi-меню использует nmcli). Если сеть на networkd — скрипт только
  предупреждает; переключить принудительно: `bash setup_drift.sh --network-manager`.
- Автозапуск: driftwm запускает только свой `autostart` (`waybar`, `swaync`, скрипт обоев),
  записи `~/.config/autostart` Plasma не трогаются.

## 9. Если что-то не так

| Симптом | Что сделать |
| --- | --- |
| QEMU: `Device 'virtio-vga-gl' not found` | поставить `qemu-hw-display-virtio-*` + `virglrenderer` (см. §1) или оставить рядом `qemu-gl/` — `start-arch.sh` подхватит сам |
| В ВМ нет `/dev/dri/renderD128` | проверьте команду QEMU: должны быть `-device virtio-vga-gl` и `-display gtk,gl=on`; `VM_GL=0` не использовать |
| `driftwm` не стартует / чёрный экран | `LIBGL_ALWAYS_SOFTWARE=1 driftwm-session`; лог: `journalctl --user -u driftwm.service -b` |
| Картинка 640×480 | блок `[[outputs]] name="Virtual-1" mode="1920x1080@60"` уже в конфиге; имя монитора смотрите в `driftwm msg state` |
| Мерцание/артефакты в ВМ | в `[backend]`: `wait_for_frame_completion = true`, при необходимости `disable_direct_scanout = true`; перезапуск |
| `driftwm msg: WAYLAND_DISPLAY is not set` | `export XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-1` (имя — из `ls $XDG_RUNTIME_DIR/wayland-*`) |
| Панели нет | запустить `waybar` в сессии вручную и прочитать ошибку (в GTK3-CSS нет `text-transform` — уже убрано); `pgrep -a waybar` |
| `Super+Space` не открывает fuzzel | проверить `driftwm msg bindings \| grep -i launcher`; `command -v fuzzel` |
| Окно открылось «не там» | `Super+W` (обзор), `Alt+Tab`, `Super+A` — домой; окна не сворачиваются, а живут на холсте |
| Нет звука/громкости | в QEMU добавьте `VM_AUDIO=1 ./start-arch.sh --gui`; в ВМ `wpctl status` |
| Модули Waybar пустые | waybar должен запускаться с `LANG=ru_RU.UTF-8` (autostart уже так делает); проверьте `pgrep -af waybar` и `journalctl --user -b | grep waybar` |
| День недели в часах английский | используется `driftwm-clock.sh` (`LC_TIME=ru_RU.UTF-8 date`); локаль `ru_RU.UTF-8` должна быть сгенерирована (`locale -a | grep ru_RU`) |
| Wi-Fi меню: «адаптер не найден» | в ВМ нет Wi-Fi-карты (только eth0); проверьте `nmcli device status`; на железе с адаптером меню покажет сети |
| Bluetooth: `󰂲 BT` / нет адаптера | в ВМ нет BT-адаптера (служба пропускается по условию `ConditionPathIsDirectory=/sys/class/bluetooth`); на железе — `systemctl enable --now bluetooth` |
| Живые обои не запускаются | `command -v mpvpaper` (собирается из AUR в setup_drift.sh), лог `/tmp/driftwm-mpvpaper.log`; `swaybg` и `mpvpaper` не должны работать одновременно |
| «Выбрать файл…» не открывает zenity | `command -v zenity` (пакет zenity); без него откроется kitty с вводом пути |
| Окно настроек не открывается | `python3 ~/.local/share/driftwm-settings/app.py` — смотрите ошибку; нужны `python-gobject` и `webkit2gtk-4.1` (`pacman -S python-gobject webkit2gtk-4.1 edid-decode libdrm`) |
| В «Экран» пустой список режимов | `command -v edid-decode`; для QEMU-монитора EDID читается из `/sys/class/drm/card*-Virtual-1/edid` |
| После смены разрешения/Гц экран чёрный | подождите пару секунд (driftwm применяет режим при reload-config); вернуть прежний режим можно в `config.toml` → `[[outputs]] mode` и `driftwm msg action reload-config` |
| На мониторе нет частоты (например, 180 Гц) в списке | впишите ее в карточке «Свой режим» → «Частота, Гц» (180) — driftwm ставит режим, даже если его нет в EDID |
| Частота не меняется / выбор сбрасывается | нажмите «Применить» в карточке монитора; масштаб можно вписать числом в поле «Масштаб (1 = 100%)» |

**Известные особенности этого запуска:** sudo на хосте требует пароль, поэтому
системные пакеты `qemu-hw-display-virtio-*` на хосте не ставились — GL работает через
локальную папку `~/qemu/arch/qemu-gl/` (команда pacman для штатной установки — в §1).
`swww` в репозиториях Arch нет — обои ставит `swaybg` (официальный пакет).
