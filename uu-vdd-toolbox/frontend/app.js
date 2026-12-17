const TITLES = {
  dash: ['状态总览', '实时监控虚拟显示设备与 UU 补丁状态'],
  drivers: ['驱动维护', '按模块检查、修复与回滚虚拟显示驱动'],
  apps: ['应用修复', '自动发现应用安装路径并管理对应补丁'],
  diag: ['诊断工具', '底层 IOCTL 自检与日志'],
  settings: ['设置', '主题外观与桌面快捷方式']
};
const THEME_NAMES = { system: '跟随系统', light: '浅色', dark: '深色' };
const THEMES = ['system', 'light', 'dark'];

const core = window.__TAURI__?.core;
const invoke = (cmd, args = {}) => {
  if (!core) return Promise.reject(new Error('浏览器预览模式：Tauri IPC 不可用'));
  return core.invoke(cmd, args);
};

const $ = (s) => document.querySelector(s);
const $$ = (s) => Array.from(document.querySelectorAll(s));
const logEl = $('#log');
const toastEl = $('#toast');
const state = {
  modules: null,
  settings: { theme: 'system', shortcut_admin: true },
  shortcut: null,
  busy: false
};

function log(text) {
  const stamp = new Date().toTimeString().slice(0, 8);
  const lines = String(text ?? '').split('\n');
  for (const line of lines) {
    const div = document.createElement('div');
    div.textContent = `[${stamp}] ${line}`;
    logEl.appendChild(div);
  }
  logEl.scrollTop = logEl.scrollHeight;
}

function toast(msg) {
  toastEl.textContent = msg;
  toastEl.classList.add('show');
  clearTimeout(toastEl._t);
  toastEl._t = setTimeout(() => toastEl.classList.remove('show'), 2200);
}

function color(el, kind) {
  if (!el) return;
  el.style.color = kind === 'ok' ? 'var(--ok)' : kind === 'warn' ? 'var(--warn)' : kind === 'err' ? 'var(--err)' : '';
}

function switchView(name) {
  if (!TITLES[name]) return;
  $$('.view').forEach(v => v.classList.toggle('active', v.id === `view-${name}`));
  $$('.nav-item').forEach(b => b.classList.toggle('active', b.dataset.view === name));
  $('#page-title').textContent = TITLES[name][0];
  $('.subtitle').textContent = TITLES[name][1];
}

// ---------------------------------------------------------------------------
// Theme
// ---------------------------------------------------------------------------
function effectiveTheme() {
  const t = document.documentElement.getAttribute('data-theme');
  if (t === 'light' || t === 'dark') return t;
  return window.matchMedia('(prefers-color-scheme: light)').matches ? 'light' : 'dark';
}

function updateThemeEffective() {
  const el = $('#theme-effective');
  if (el) el.textContent = `当前生效：${effectiveTheme() === 'light' ? '浅色' : '深色'}`;
}

function applyTheme(theme) {
  const t = THEMES.includes(theme) ? theme : 'system';
  document.documentElement.setAttribute('data-theme', t);
  $$('.theme-card').forEach(c => c.classList.toggle('active', c.dataset.themeChoice === t));
  updateThemeEffective();
}

// ---------------------------------------------------------------------------
// Status & modules
// ---------------------------------------------------------------------------
function renderStatus(s) {
  const set = (sel, val, kind) => {
    const el = $(sel);
    if (!el) return;
    el.textContent = val || '未知';
    color(el, kind);
  };
  set('#st-device', s.device, s.device === 'OK' ? 'ok' : 'err');
  const driverShort = s.driver && s.driver !== 'MISSING' ? s.driver.slice(0, 12) + '…' : '缺失';
  set('#st-driver', driverShort, s.driver_ok ? 'ok' : 'warn');
  const driverNote = $('#st-driver-note');
  if (driverNote) driverNote.textContent = s.driver_ok ? '哈希匹配 · UMDF 服务二进制' : '哈希不匹配或二进制缺失';
  set('#st-service', s.service === 'MISSING' ? '未安装' : s.service, s.service === 'Running' ? 'ok' : 'warn');
  set('#st-task', s.task, s.task === 'Ready' ? 'ok' : 'warn');

  const pill = $('#admin-pill');
  pill.textContent = s.admin ? '● 管理员' : '● 普通权限';
  pill.className = 'pill ' + (s.admin ? 'ok' : 'warn');
  $('#elevate-btn').classList.toggle('hidden', !!s.admin);

  const banner = $('#dash-banner');
  const icon = $('#banner-icon');
  const title = $('#banner-title');
  const text = $('#banner-text');
  const btn = $('#banner-btn');
  banner.classList.remove('warn', 'err');
  const driverOk = s.device === 'OK' && s.driver_ok && s.task === 'Ready';
  if (driverOk) {
    icon.textContent = '✓';
    title.textContent = '驱动链路已就绪';
    text.textContent = `ROOT 设备正常 · UMDF 哈希匹配 · 兜底任务就绪 · UU 服务 ${s.service === 'MISSING' ? '未安装' : s.service}`;
    btn.textContent = '重新验证';
    btn.dataset.module = 'arm64-vdd';
    btn.dataset.maction = 'inspect';
  } else {
    banner.classList.add(s.device === 'MISSING' ? 'err' : 'warn');
    icon.textContent = '!';
    title.textContent = s.device === 'MISSING' ? '未检测到虚拟显示设备' : '驱动状态需要处理';
    text.textContent = `设备 ${s.device || '未知'} · 驱动 ${s.driver_ok ? '哈希匹配' : '需要修复'} · 兜底任务 ${s.task || '未知'}`;
    btn.textContent = '立即修复';
    btn.dataset.module = 'arm64-vdd';
    btn.dataset.maction = 'repair';
  }
}

function moduleCard(m, isAdmin) {
  const card = document.createElement('article');
  card.className = 'module-card';

  const head = document.createElement('div');
  head.className = 'module-head';

  const mark = document.createElement('div');
  mark.className = 'module-mark';
  mark.style.background = `linear-gradient(135deg, ${m.accent || '#4f8cff'}, #7a5cff)`;
  mark.textContent = m.kind === 'driver' ? '✦' : '⬡';

  const titleWrap = document.createElement('div');
  titleWrap.className = 'module-title';
  const h2 = document.createElement('h2');
  h2.textContent = m.name;
  const tag = document.createElement('span');
  tag.className = 'tag';
  tag.textContent = m.kind === 'driver' ? '驱动模块' : '应用修复提供方';
  h2.appendChild(tag);
  const summary = document.createElement('p');
  summary.textContent = m.summary;
  titleWrap.append(h2, summary);

  const statePill = document.createElement('span');
  statePill.className = `state-pill ${m.state}`;
  statePill.textContent = m.state === 'ok' ? '就绪' : m.state === 'warn' ? '需处理' : '未就绪';

  head.append(mark, titleWrap, statePill);
  card.appendChild(head);

  const status = document.createElement('div');
  status.className = 'module-status';
  status.textContent = m.detected ? m.status : (m.kind === 'app' ? '未检测到安装目录' : m.status);
  color(status, m.state === 'ok' ? 'ok' : m.state === 'warn' ? 'warn' : 'err');
  card.appendChild(status);

  const detail = document.createElement('div');
  detail.className = 'module-detail mono';
  detail.textContent = m.detail || '';
  card.appendChild(detail);

  const actions = document.createElement('div');
  actions.className = 'module-actions';
  const list = m.actions || [];
  for (const a of list) {
    const btn = document.createElement('button');
    btn.className = 'btn' + (a.danger ? ' danger' : a.id === 'repair' ? ' primary' : '');
    btn.textContent = a.label;
    btn.title = a.description || '';
    btn.dataset.module = m.id;
    btn.dataset.maction = a.id;
    actions.appendChild(btn);
  }
  if (!isAdmin && list.some(a => a.requires_admin)) {
    const lock = document.createElement('span');
    lock.className = 'lock';
    lock.textContent = '🔒 修复 / 回滚需要管理员权限';
    actions.appendChild(lock);
  }
  card.appendChild(actions);
  return card;
}

function renderModuleList(container, mods, emptyText, isAdmin) {
  container.innerHTML = '';
  if (!mods || !mods.length) {
    const empty = document.createElement('div');
    empty.className = 'empty-state';
    empty.textContent = emptyText;
    container.appendChild(empty);
    return;
  }
  for (const m of mods) container.appendChild(moduleCard(m, isAdmin));
}

function renderModules(drivers, apps, status, projectRoot) {
  const isAdmin = !!status?.admin;
  renderModuleList($('#drivers-list'), drivers, '尚未注册驱动模块', isAdmin);
  renderModuleList($('#apps-list'), apps, '尚未注册应用修复提供方', isAdmin);
  $('#nav-count-drivers').textContent = drivers.length;
  $('#nav-count-apps').textContent = apps.length;
  const count = $('#about-count');
  if (count) count.textContent = `${drivers.length} 驱动 · ${apps.length} 应用`;
  const aboutModules = $('#about-modules');
  if (aboutModules) aboutModules.textContent = [...drivers, ...apps].map(m => `${m.name} (${m.id})`).join(' · ') || '—';
  const rootEl = $('#about-root');
  if (rootEl && projectRoot) rootEl.textContent = projectRoot;
}

async function refresh() {
  try {
    const m = await invoke('get_modules');
    state.modules = m;
    renderStatus(m.status);
    renderModules(m.drivers, m.apps, m.status, m.project_root);
  } catch (e) {
    log('状态读取失败: ' + (e?.message || String(e)));
    const el = $('#st-device');
    if (el) { el.textContent = 'IPC 错误'; color(el, 'err'); }
  }
}

// ---------------------------------------------------------------------------
// Actions
// ---------------------------------------------------------------------------
function setBusy(v) {
  state.busy = v;
  $$('.btn, .action-card').forEach(b => { b.disabled = v; });
}

let modalResolver = null;
function confirmDialog({ title, text, okLabel = '确认', danger = true, icon = '!' }) {
  return new Promise(resolve => {
    modalResolver = resolve;
    $('#modal-title').textContent = title;
    $('#modal-text').textContent = text;
    const ok = $('#modal-ok');
    ok.textContent = okLabel;
    ok.className = 'btn ' + (danger ? 'danger' : 'primary');
    const ic = $('#modal-icon');
    ic.textContent = icon;
    ic.classList.toggle('info', !danger);
    $('#modal').classList.remove('hidden');
    ok.focus();
  });
}

function closeModal(result) {
  $('#modal').classList.add('hidden');
  if (modalResolver) {
    const r = modalResolver;
    modalResolver = null;
    r(result);
  }
}

async function runElevate() {
  try {
    log('▶ 请求以管理员身份重启工具箱');
    const out = await invoke('elevate');
    log(out || 'ELEVATE_REQUESTED');
    toast('已发起提权请求，请确认 UAC 弹窗');
  } catch (e) {
    log('✖ ' + (e?.message || String(e)));
    toast('提权已取消或失败');
  }
}

async function runModuleAction(moduleId, actionId) {
  if (state.busy) { toast('上一个操作还在执行'); return; }
  const all = [...(state.modules?.drivers || []), ...(state.modules?.apps || [])];
  const mod = all.find(m => m.id === moduleId);
  const act = mod?.actions?.find(a => a.id === actionId);
  if (!mod || !act) {
    log(`✖ 未知操作: ${moduleId}/${actionId}`);
    return;
  }
  if (act.danger) {
    const ok = await confirmDialog({
      title: `${mod.name} · ${act.label}`,
      text: `${act.description}\n\n此操作会修改系统或应用文件，确定继续吗？`,
      okLabel: act.label,
      danger: true
    });
    if (!ok) { log('已取消: ' + act.label); return; }
  }
  if (act.requires_admin && state.modules?.status && !state.modules.status.admin) {
    log('✖ 该操作需要管理员权限');
    const ok = await confirmDialog({
      title: '需要管理员权限',
      text: '该操作需要管理员权限。是否以管理员身份重启工具箱？\n重启后请在新窗口中重新执行此操作。',
      okLabel: '以管理员身份重启',
      danger: false,
      icon: '↗'
    });
    if (ok) await runElevate();
    return;
  }
  setBusy(true);
  log(`▶ ${mod.name} / ${act.label}`);
  try {
    const out = await invoke('run_module_action', { moduleId, actionId });
    log(out || '(无输出)');
    if (/RESULT=(PARTIAL|NOT_FOUND)/.test(out || '')) toast('操作完成，请查看输出提示');
    else toast('操作完成');
  } catch (e) {
    log('✖ ' + (e?.message || String(e)));
    toast('操作失败');
  } finally {
    setBusy(false);
  }
  await refresh();
}

async function runTool(tool) {
  if (state.busy) { toast('上一个操作还在执行'); return; }
  setBusy(true);
  log(`▶ 诊断: ${tool}`);
  try {
    const out = await invoke('run_tool', { tool });
    log(out || '(无输出)');
    toast(tool.startsWith('open_') ? '已打开' : '操作完成');
  } catch (e) {
    log('✖ ' + (e?.message || String(e)));
    toast('操作失败');
  } finally {
    setBusy(false);
  }
}

// ---------------------------------------------------------------------------
// Settings
// ---------------------------------------------------------------------------
async function saveSettings(next) {
  const saved = await invoke('save_settings', { settings: next });
  state.settings = saved;
  applyTheme(saved.theme);
  log(`设置已保存：主题 ${THEME_NAMES[saved.theme]}`);
  return saved;
}

async function createShortcut() {
  if (state.busy) return;
  const admin = $('#shortcut-admin').checked;
  setBusy(true);
  log(`▶ 创建桌面快捷方式（${admin ? '管理员模式' : '普通模式'}）`);
  try {
    const info = await invoke('create_desktop_shortcut', { admin });
    state.settings.shortcut_admin = admin;
    log(`✔ 快捷方式已创建: ${info.path}`);
    toast('桌面快捷方式已创建');
    await refreshShortcutInfo();
  } catch (e) {
    log('✖ ' + (e?.message || String(e)));
    toast('创建快捷方式失败');
  } finally {
    setBusy(false);
  }
}

async function refreshShortcutInfo() {
  try {
    const info = await invoke('get_shortcut_info');
    state.shortcut = info;
    const st = $('#shortcut-status');
    st.textContent = info.exists ? '已创建' : '尚未创建';
    st.className = 'pill ' + (info.exists ? 'ok' : 'warn');
    $('#shortcut-path').textContent = info.path;
    $('#shortcut-admin').checked = !!info.admin;
  } catch (e) {
    log('快捷方式状态读取失败: ' + (e?.message || String(e)));
  }
}

// ---------------------------------------------------------------------------
// Wiring
// ---------------------------------------------------------------------------
document.addEventListener('click', (e) => {
  const nav = e.target.closest('[data-view]');
  if (nav) { switchView(nav.dataset.view); return; }
  const mod = e.target.closest('[data-module][data-maction]');
  if (mod) { runModuleAction(mod.dataset.module, mod.dataset.maction); return; }
  const tool = e.target.closest('[data-tool]');
  if (tool) { runTool(tool.dataset.tool); return; }
  const act = e.target.closest('[data-action]');
  if (!act) return;
  const a = act.dataset.action;
  if (a === 'refresh') refresh();
  else if (a === 'elevate') runElevate();
  else if (a === 'create-shortcut') createShortcut();
});

$$('.theme-card').forEach(card => card.addEventListener('click', async () => {
  const theme = card.dataset.themeChoice;
  if (theme === state.settings.theme) { applyTheme(theme); return; }
  const prev = state.settings.theme;
  applyTheme(theme);
  try {
    await saveSettings({
      ...state.settings,
      theme,
      shortcut_admin: $('#shortcut-admin').checked
    });
    toast(`主题已切换：${THEME_NAMES[theme]}`);
  } catch (e) {
    applyTheme(prev);
    log('✖ 主题保存失败: ' + (e?.message || String(e)));
  }
}));

$('#clear-log').addEventListener('click', () => { logEl.innerHTML = ''; });
$('#modal-ok').addEventListener('click', () => closeModal(true));
$('#modal-cancel').addEventListener('click', () => closeModal(false));
$('#modal').addEventListener('click', (e) => { if (e.target.id === 'modal') closeModal(false); });
document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape' && !$('#modal').classList.contains('hidden')) closeModal(false);
});
window.matchMedia('(prefers-color-scheme: light)').addEventListener('change', updateThemeEffective);
$('#shortcut-admin').addEventListener('change', () => { /* persisted on save/create */ });

(async function init() {
  log('工具箱已启动 · Tauri / WebView2');
  try {
    const s = await invoke('get_settings');
    state.settings = s;
    applyTheme(s.theme);
  } catch (e) {
    log('设置读取失败: ' + (e?.message || String(e)));
    applyTheme('system');
  }
  await refreshShortcutInfo();
  await refresh();
})();
