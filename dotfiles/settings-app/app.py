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

DEFAULT_APPEARANCE = {'accent': '#89b4fa', 'glass_alpha': 0.42, 'bar_radius': 999, 'bar_height': 40}
ACCENT_PRESETS = ['#89b4fa', '#b4befe', '#f5c2e7', '#f38ba8', '#fab387', '#a6e3a1', '#94e2d5', '#f9e2af']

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
    if not valid_hex(a.get('accent')):
        a['accent'] = DEFAULT_APPEARANCE['accent']
    try:
        a['glass_alpha'] = max(0.10, min(0.95, float(a['glass_alpha'])))
        a['bar_radius'] = int(a['bar_radius'])
        a['bar_height'] = max(32, min(64, int(a['bar_height'])))
    except Exception:  # noqa: BLE001
        a.update(DEFAULT_APPEARANCE)
    return a


def save_appearance(a):
    APPEARANCE_FILE.write_text(json.dumps(a, ensure_ascii=False, indent=2))


def render_waybar():
    """Перерисовать style.css из шаблона и обновить высоту бара/акцент fuzzel."""
    a = load_appearance()
    try:
        tpl = WAYBAR_TPL.read_text()
    except OSError:
        tpl = WAYBAR_CSS.read_text()
    css = tpl
    css = css.replace('__ACCENT_A_28__', rgba(a['accent'], 0.28))
    css = css.replace('__ACCENT_A_92__', rgba(a['accent'], 0.92))
    css = css.replace('__ACCENT__', a['accent'])
    css = css.replace('__GLASS_BG__', rgba('#121424', a['glass_alpha']))
    rad = '999px' if a['bar_radius'] >= 999 else f"{int(a['bar_radius'])}px"
    css = css.replace('__BAR_RADIUS__', rad)
    WAYBAR_CSS.write_text(css)

    try:
        cfg = WAYBAR_CFG.read_text()
        cfg = re.sub(r'("height"\s*:\s*)\d+', lambda m: m.group(1) + str(int(a['bar_height'])), cfg, count=1)
        WAYBAR_CFG.write_text(cfg)
    except OSError:
        pass

    try:
        ini = FUZZEL_INI.read_text()
        hx = a['accent'].lstrip('#')
        ini = re.sub(r'(?m)^(prompt|match)=.*$', lambda m: f'{m.group(1)}={hx}ff', ini)
        ini = re.sub(r'(?m)^selection=.*$', f'selection={hx}40', ini)
        ini = re.sub(r'(?m)^border=.*$', f'border={hx}59', ini)
        FUZZEL_INI.write_text(ini)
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
    if 'accent' in p and valid_hex(str(p['accent'])):
        a['accent'] = str(p['accent'])
    if 'glass_alpha' in p:
        a['glass_alpha'] = round(max(0.10, min(0.95, float(p['glass_alpha']))), 2)
    if 'bar_radius' in p:
        a['bar_radius'] = max(12, min(999, int(p['bar_radius'])))
    if 'bar_height' in p:
        a['bar_height'] = max(32, min(64, int(p['bar_height'])))
    save_appearance(a)
    render_waybar()
    err = restart_waybar()
    if err:
        return {'ok': False, 'error': err}
    time.sleep(0.6)
    return {'ok': True}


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
    return {
        'ok': True,
        'waybar': wb,
        'accentPresets': ACCENT_PRESETS,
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
