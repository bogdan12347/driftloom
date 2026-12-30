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
