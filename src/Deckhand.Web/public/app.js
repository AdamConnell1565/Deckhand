// Deckhand browser UI. Plain JavaScript, no build step.
// Everything user-supplied is rendered with textContent (via el()), never innerHTML.
'use strict';

const state = {
  csrf: null, session: {}, tenants: [], refreshedAt: null, tenant: null, tasks: [],
  user: null, task: null, preflight: null, run: null, view: 'home', lastText: '', poll: null,
  tx: {}   // run transcripts ("Commands and responses"), by run id
};

// ---------- helpers ----------
function el(tag, attrs, ...children) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v === undefined || v === null || v === false) continue;
    if (k === 'class') e.className = v;
    else if (k === 'style') Object.assign(e.style, v);
    else if (k.startsWith('on')) e.addEventListener(k.slice(2), v);
    else if (k === 'checked' || k === 'disabled' || k === 'value') e[k] = v;
    else e.setAttribute(k, v === true ? '' : v);
  }
  for (const c of children.flat()) {
    if (c === null || c === undefined || c === false) continue;
    e.append(c instanceof Node ? c : document.createTextNode(String(c)));
  }
  return e;
}
const $ = (id) => document.getElementById(id);
function toast(msg, ms = 2500) { const t = $('toast'); t.textContent = msg; t.classList.remove('hidden'); clearTimeout(t._h); t._h = setTimeout(() => t.classList.add('hidden'), ms); }

async function api(method, path, body) {
  const opts = { method, headers: {} };
  if (method !== 'GET') {
    opts.headers['X-Deckhand-Csrf'] = state.csrf;
    opts.headers['Content-Type'] = 'application/json';
    opts.body = JSON.stringify(body || {});
  }
  const r = await fetch(path, opts);
  let data = null;
  try { data = await r.json(); } catch { data = { error: await r.text().catch(() => r.statusText) }; }
  if (!r.ok) throw new Error([(data && data.error) || r.statusText].concat(arr(data && data.problems)).join('\n'));
  return data;
}
const arr = (x) => (x === null || x === undefined) ? [] : (Array.isArray(x) ? x : [x]);

// ---------- start ----------
async function start() {
  try {
    state.csrf = (await api('GET', '/api/csrf')).csrf;
    state.session = await api('GET', '/api/session');
  } catch (e) {
    $('main').replaceChildren(el('div', { class: 'card error' }, 'Deckhand could not start: ', e.message));
    return;
  }
  if (state.session.accent) document.documentElement.style.setProperty('--accent', state.session.accent);
  updateSignInButton();
  await loadTenants();
  await loadTasks();
  wireGlobal();
  render();
}

// ---------- sign-in ----------
// Deckhand signs in exactly like Connect-MgGraph (Microsoft Graph Command Line Tools app, no app
// registration). The first sign-in, and any approval (consent) prompt, happen in a visible PowerShell
// window. For a client, the window asks only for the scopes of the task that needed it (taskId).
function updateSignInButton() {
  const b = $('signInBtn');
  if (state.session.tech) { b.className = 'ghost'; b.textContent = state.session.tech; b.title = 'Signed in. Click to sign in again.'; }
  else { b.className = ''; b.textContent = 'Sign in'; b.title = 'Sign in with your MSP admin account'; }
}
async function signIn(tenant, taskId) {
  const label = tenant ? tenant.Name : 'your MSP account';
  let req;
  const body = tenant ? { tenantId: tenant.TenantId } : {};
  if (tenant && taskId) body.taskId = taskId;
  try { req = await api('POST', '/api/signin', body); }
  catch (e) { toast(e.message, 8000); return false; }
  toast(`A sign-in window has opened for ${label}. Finish signing in there.`, 8000);
  const until = Date.now() + 10 * 60 * 1000;
  while (Date.now() < until) {
    await new Promise(res => setTimeout(res, 1500));
    let s; try { s = await api('GET', '/api/signin'); } catch { continue; }
    if (s.requestId !== req.requestId || s.status === 'starting' || s.status === 'running') continue;
    if (s.status === 'error') { toast('Sign-in failed: ' + s.message, 12000); return false; }
    state.session = await api('GET', '/api/session');
    updateSignInButton();
    if (tenant) { toast(`Signed in to ${tenant.Name}. Run it again.`, 6000); return true; }
    toast('Signed in as ' + s.account + '. Loading your clients...', 5000);
    if (state.view === 'home' || !state.tenant) render();
    await refreshTenants();
    return true;
  }
  toast('The sign-in window did not finish within 10 minutes.', 8000);
  return false;
}
const needsSignIn = (msg) => /Sign in to this client|Click Sign in/i.test(msg || '');
// An error message, with a "Sign in to this client" button when the error says that would fix it.
// taskId: the task that failed, so the sign-in window asks for that task's scopes.
function errBox(msg, cls = 'error', taskId = state.task && state.task.id) {
  if (!needsSignIn(msg)) return el('div', { class: cls }, msg);
  const t = /partner tenant|Click Sign in at the top/i.test(msg) ? null : state.tenant;
  return el('div', { class: cls }, msg, el('div', { style: { marginTop: '8px' } },
    el('button', { onclick: () => signIn(t || null, taskId) }, t ? 'Sign in to this client' : 'Sign in')));
}

async function loadTenants() {
  const r = await api('GET', '/api/tenants');
  state.tenants = arr(r.tenants);
  state.refreshedAt = r.refreshedAt;
  renderTenantList();
}
async function loadTasks() {
  const q = state.tenant ? `?tenantId=${encodeURIComponent(state.tenant.TenantId)}` : '';
  state.tasks = arr((await api('GET', '/api/tasks' + q)).tasks);
  renderTaskNav();
}

// ---------- sidebar ----------
function renderTenantList() {
  const q = $('tenantSearch').value.trim().toLowerCase();
  const list = state.tenants.filter(t => !q || (t.Name || '').toLowerCase().includes(q) || (t.InitialDomain || '').toLowerCase().includes(q));
  $('tenantList').replaceChildren(...list.slice(0, 200).map(t => el('li', {
      class: state.tenant && state.tenant.TenantId === t.TenantId ? 'active' : '',
      onclick: () => selectTenant(t)
    },
    el('span', { class: 'swatch', style: { background: t.Color } }),
    el('span', { class: 'name', title: t.Name }, t.Name),
    el('button', { class: 'pin' + (t.Pinned ? ' on' : ''), title: t.Pinned ? 'Unpin' : 'Pin', onclick: (ev) => { ev.stopPropagation(); togglePin(t); } }, t.Pinned ? '★' : '☆')
  )));
  $('refreshedAt').textContent = state.refreshedAt ? 'Updated ' + new Date(state.refreshedAt).toLocaleString('en-GB') : 'Not loaded yet';
}
async function togglePin(t) {
  await api('POST', `/api/tenants/${t.TenantId}/${t.Pinned ? 'unpin' : 'pin'}`);
  await loadTenants();
}
async function selectTenant(t) {
  state.tenant = t; state.user = null; state.task = null; state.preflight = null; state.run = null; state.view = 'tenant';
  const b = $('tenantBanner');
  b.textContent = t.Name + (t.InitialDomain ? '  ·  ' + t.InitialDomain : '');
  b.className = 'banner'; b.style.background = t.Color;
  api('POST', `/api/tenants/${t.TenantId}/open`).catch(() => {});
  renderTenantList();
  await loadTasks();
  render();
}
function renderTaskNav() {
  const groups = ['Users', 'Mailboxes', 'Groups', 'Licences', 'Security checks', 'Reports'];
  const nav = [];
  for (const g of groups) {
    const ts = state.tasks.filter(t => t.category === g);
    if (!ts.length) continue;
    nav.push(el('h4', {}, g));
    for (const t of ts) {
      nav.push(el('a', { class: t.permitted && t.valid ? '' : 'off', title: t.valid ? t.description : t.problems.join(' '), onclick: () => openTask(t) }, t.name));
    }
  }
  $('taskNav').replaceChildren(...nav);
}

async function refreshTenants() {
  const btn = $('refreshTenants');
  btn.disabled = true; btn.textContent = 'Signing in to partner tenant...';
  try {
    const run = await api('POST', '/api/tenants/refresh');
    const done = await waitForRun(run.runId, (ev) => { if (ev.type === 'status') btn.textContent = ev.message + '...'; });
    const err = done.events.find(e => e.type === 'error');
    if (err) toast('Client list refresh failed: ' + err.message, 10000);
    await loadTenants();
  } catch (e) { toast(e.message, 6000); }
  btn.disabled = false; btn.textContent = 'Refresh client list';
}

// Polls a run until it ends. onEvent sees each new event. Returns { status, events }.
// opts.transcript: also keep the run's "Commands and responses" up to date while it runs.
async function waitForRun(runId, onEvent, opts = {}) {
  let after = 0; const all = [];
  for (;;) {
    const r = await api('GET', `/api/runs/${runId}/events?after=${after}`);
    for (const ev of arr(r.events)) { all.push(ev); after = Math.max(after, ev.index); if (onEvent) onEvent(ev); }
    if (opts.transcript) await pollTranscript(runId);
    if (r.status !== 'running') {
      if (opts.transcript) await pollTranscript(runId);
      if (r.status === 'crashed') all.push({ type: 'error', message: 'The worker process stopped unexpectedly. Check crash.txt in the run folder.' });
      return { status: r.status, events: all };
    }
    await new Promise(res => setTimeout(res, 700));
  }
}

// ---------- run transcript: every command sent and every response, in order ----------
// Each run's panel is built once and kept (state.tx[runId].el), so re-rendering the page moves it
// instead of rebuilding it: expanded responses and the scroll position survive live updates.
function txStore(runId) {
  if (!state.tx[runId]) state.tx[runId] = { runId, entries: [], offset: 0, el: null, list: null, busy: false, fetched: false };
  return state.tx[runId];
}

async function pollTranscript(runId) {
  const s = txStore(runId);
  if (s.busy) return;
  s.busy = true; s.fetched = true;
  try {
    const r = await api('GET', `/api/runs/${runId}/transcript?offset=${s.offset}`);
    s.offset = r.offset || s.offset;
    for (const e of arr(r.entries)) { s.entries.push(e); if (s.list) appendTx(s, e); }
    updateTxHeader(s);
  } catch (e) { /* the next poll tries again */ } finally { s.busy = false; }
}

// Panel for a run that has already finished (bulk rows, all-clients rows): loads once when first shown.
function txPanelFor(runId) {
  if (!runId) return null;
  const s = txStore(runId);
  if (!s.fetched) pollTranscript(runId);
  return txPanel(runId);
}

const txKinds = { graph: 'Graph', exchange: 'Exchange', teams: 'Teams', sharepoint: 'SharePoint', powershell: 'PowerShell' };
const txTime = (iso) => { const d = new Date(iso); return isNaN(d) ? '' : d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit' }); };
const txSize = (n) => n >= 1048576 ? (n / 1048576).toFixed(1) + ' MB' : n >= 1024 ? Math.round(n / 1024) + ' KB' : n + ' chars';
const txLines = (t) => (t.match(/\n/g) || []).length + 1;
const txIsHttp = (e) => /^(GET|POST|PATCH|PUT|DELETE) /.test(e.command || '');
function txMeta(e) {
  const bits = [e.status === 'error' ? 'failed' : 'OK'];
  if (e.ms !== undefined) bits.push(e.ms + ' ms');
  if (e.count !== undefined) bits.push(e.count + (e.count === 1 ? ' item' : ' items'));
  if (e.note) bits.push(e.note);
  return bits.join(' · ');
}

function txPanel(runId, title) {
  const s = txStore(runId);
  if (!s.el) {
    s.list = el('div', { class: 'tx-console', role: 'log', 'aria-live': 'polite' });
    s.countEl = el('span', { class: 'muted small' });
    const openAll = (open) => s.list.querySelectorAll('details').forEach(d => { d.open = open; });
    s.el = el('details', { class: 'tx', open: true },
      el('summary', {}, el('b', {}, title || 'Commands and responses'), ' ', s.countEl),
      el('div', { class: 'row tx-tools' },
        el('span', { class: 'muted small', style: { flex: 1 } }, 'Every command Deckhand sent to Microsoft and what came back, in order. Passwords and tokens show as [hidden].'),
        el('button', { class: 'ghost small', onclick: () => openAll(true) }, 'Expand all'),
        el('button', { class: 'ghost small', onclick: () => openAll(false) }, 'Collapse all'),
        el('button', { class: 'ghost small', onclick: () => copyTranscript(runId) }, 'Copy all')),
      s.list);
    s.entries.forEach(e => appendTx(s, e));
    updateTxHeader(s);
  }
  return s.el;
}

function updateTxHeader(s) {
  if (!s.countEl) return;
  const cmds = s.entries.filter(e => e.kind !== 'section');
  const failed = cmds.filter(e => e.status === 'error').length;
  s.countEl.textContent = `(${cmds.length} command${cmds.length === 1 ? '' : 's'}${failed ? `, ${failed} failed` : ''})`;
  if (!s.entries.length) {
    const msg = s.fetched ? 'No commands yet.' : 'Loading...';
    const e = s.list.querySelector('.tx-empty');
    if (e) e.textContent = msg; else s.list.append(el('div', { class: 'tx-empty' }, msg));
  }
}

// One block of text (request body or response): short ones open, long ones collapsed to one line.
function txBlock(label, text, extra) {
  const lines = txLines(text);
  return el('details', { class: 'tx-block', open: lines <= 12 },
    el('summary', {}, label, el('span', { class: 'muted' }, ` · ${lines} line${lines === 1 ? '' : 's'}${extra ? ' · ' + extra : ''}`)),
    el('pre', {}, text));
}

function appendTx(s, e) {
  const list = s.list;
  const atBottom = list.scrollHeight - list.scrollTop - list.clientHeight < 40;
  const empty = list.querySelector('.tx-empty'); if (empty) empty.remove();
  if (e.kind === 'section') {
    list.append(el('div', { class: 'tx-section' }, e.command));
  } else {
    const parts = [el('div', { class: 'tx-cmd' },
      el('span', { class: 'tx-n' }, '#' + e.n), el('span', { class: 'tx-time' }, txTime(e.at)),
      el('span', { class: 'tx-kind ' + e.kind }, txKinds[e.kind] || e.kind),
      el('span', { class: 'tx-meta' + (e.status === 'error' ? ' bad' : '') }, txMeta(e))),
      el('div', { class: 'tx-line' }, el('span', { class: 'tx-prompt' }, txIsHttp(e) ? '' : 'PS> '), e.command)];
    if (e.request) parts.push(txBlock('Request body', e.request, e.requestSize ? `cut to the first ${txSize(e.request.length)} of ${txSize(e.requestSize)}` : ''));
    if (e.status === 'error') parts.push(el('pre', { class: 'tx-error' }, e.error || 'Failed'));
    else if (e.response) parts.push(txBlock('Response', e.response, e.truncated ? `cut to the first ${txSize(e.response.length)} of ${txSize(e.responseSize)}` : txSize(e.responseSize || e.response.length)));
    else parts.push(el('div', { class: 'tx-none' }, '(no output)'));
    arr(e.warnings).forEach(w => parts.push(el('div', { class: 'tx-warn' }, '⚠ ', w)));
    list.append(el('div', { class: 'tx-entry' + (e.status === 'error' ? ' failed' : '') }, parts));
  }
  if (atBottom) list.scrollTop = list.scrollHeight;
}

function transcriptText(entries) {
  return entries.map(e => {
    if (e.kind === 'section') return `== ${e.command} ==`;
    const out = [`#${e.n} ${txTime(e.at)} [${txKinds[e.kind] || e.kind}] ${txIsHttp(e) ? '' : 'PS> '}${e.command}  (${txMeta(e)})`];
    if (e.request) out.push('Request body:', e.request);
    if (e.status === 'error') out.push('Error: ' + (e.error || 'Failed'));
    else out.push('Response:', e.response || '(no output)' + '');
    if (e.truncated) out.push(`(response cut to the first ${txSize(e.response.length)} of ${txSize(e.responseSize)})`);
    arr(e.warnings).forEach(w => out.push('Warning: ' + w));
    return out.join('\n');
  }).join('\n\n');
}
async function copyTranscript(runId) {
  await navigator.clipboard.writeText(transcriptText(txStore(runId).entries));
  toast('Commands and responses copied');
}

// ---------- main views ----------
function render() {
  const m = $('main');
  if (state.view === 'settings') return renderSettings(m);
  if (state.task) return renderTask(m);
  if (!state.tenant) return renderHome(m);
  return renderTenantHome(m);
}

function renderHome(m) {
  const tips = [];
  if (!state.session.tech) {
    m.replaceChildren(el('div', { class: 'card' }, el('h2', {}, 'Sign in to get started'),
      el('p', {}, 'Sign in with your MSP admin account, the one your GDAP roles are assigned to. A PowerShell sign-in window opens, the same as Connect-MgGraph. Then Deckhand loads your clients from your GDAP relationships.'),
      el('p', { class: 'muted small' }, 'No app registration is needed. Sign-in logs show Microsoft Graph Command Line Tools, Exchange Online PowerShell and Teams PowerShell, as if you ran the modules yourself.'),
      el('button', { onclick: () => signIn(null) }, 'Sign in')));
    return;
  }
  if (!state.tenants.length) tips.push(el('p', {}, 'No clients loaded. Use "Refresh client list" to read your GDAP relationships.'));
  m.replaceChildren(el('div', { class: 'card' }, el('h2', {}, 'Pick a client'),
    el('p', { class: 'muted' }, 'Choose a client on the left, find a user, then pick a task. Ctrl+K opens the command bar.'), ...tips));
}

function renderTenantHome(m) {
  const t = state.tenant;
  const input = el('input', { type: 'search', placeholder: 'Find a user by name, email or alias, then press Enter', id: 'userSearch' });
  const results = el('div', { id: 'userResults' });
  input.addEventListener('keydown', (e) => { if (e.key === 'Enter') searchUsers(input.value, results); });
  const cards = [el('div', { class: 'card' }, el('h3', {}, 'Find a user'), input, results)];
  if (state.user) cards.unshift(renderUserCard());
  const roles = arr(t.Roles);
  cards.push(el('div', { class: 'card' }, el('h3', {}, 'Your GDAP roles in ', t.Name),
    roles.length ? roles.map(r => el('span', { class: 'pill' }, r)) : el('span', { class: 'muted' }, 'Unknown: refresh the client list.'),
    t.RolesSource === 'relationship' ? el('p', { class: 'muted small' }, 'Group assignments could not be read, so these are all roles in the relationship; yours may be fewer.') : null));
  m.replaceChildren(...cards);
  setTimeout(() => input.focus(), 0);
}

function renderUserCard() {
  const u = state.user;
  const userTasks = state.tasks.filter(t => (t.target === 'User' || t.target === 'Mailbox') && t.id !== 'user.card');
  return el('div', { class: 'card' },
    el('div', { class: 'row' }, el('h2', { style: { flex: 1 } }, u.displayName),
      el('button', { class: 'ghost small', onclick: () => { state.user = null; state.userCard = null; render(); } }, 'Clear')),
    el('div', { class: 'muted' }, u.userPrincipalName, u.jobTitle ? ' · ' + u.jobTitle : ''),
    el('div', {}, el('span', { class: 'pill ' + (u.accountEnabled ? 'ok' : 'bad') }, u.accountEnabled ? 'Sign-in allowed' : 'Sign-in blocked'),
      u.synced ? el('span', { class: 'pill warn' }, 'Synced from on-prem AD') : null,
      el('span', { class: 'pill' }, u.licensed ? 'Licensed' : 'No licence')),
    renderUserDetails(),
    el('div', { class: 'tasks', style: { marginTop: '10px' } },
      userTasks.length ? userTasks.map(t => el('button', { class: 'ghost', disabled: !(t.permitted && t.valid), title: t.description, onclick: () => openTask(t) }, t.name))
        : el('span', { class: 'muted' }, 'No user tasks installed yet.')));
}

// Picking a user loads the full user card (user.card task) in the background, if it is installed.
async function pickUser(u) {
  state.user = u; state.userCard = null;
  render();
  const card = state.tasks.find(t => t.id === 'user.card');
  if (!card || !card.valid) return;
  const forUser = u.id;
  state.userCard = { loading: true, status: 'Loading user details...' };
  render();
  try {
    const run = await api('POST', '/api/runs', { taskId: 'user.card', mode: 'query', tenantId: state.tenant.TenantId, target: target() });
    const done = await waitForRun(run.runId, (ev) => { if (ev.type === 'status' && state.userCard) { state.userCard.status = ev.message + '...'; } });
    if (!state.user || state.user.id !== forUser) return;
    const data = done.events.find(e => e.type === 'data');
    const err = done.events.find(e => e.type === 'error');
    state.userCard = data ? { data: data.data } : { error: err ? err.message : 'No details returned.' };
  } catch (e) { state.userCard = { error: e.message }; }
  if (!state.task) render();
}

function renderUserDetails() {
  const c = state.userCard;
  if (!c) return null;
  if (c.loading) return el('div', { class: 'status-line' }, c.status);
  if (c.error) return errBox('User details: ' + c.error, 'error small', 'user.card');
  return el('div', { style: { marginTop: '10px' } }, renderData(c.data));
}

async function searchUsers(q, box) {
  if (q.trim().length < 2) return;
  box.replaceChildren(el('div', { class: 'status-line' }, 'Searching...'));
  try {
    const run = await api('POST', '/api/runs', { taskId: 'user.search', mode: 'query', tenantId: state.tenant.TenantId, parameters: { Query: q } });
    const done = await waitForRun(run.runId, (ev) => { if (ev.type === 'status') box.firstChild.textContent = ev.message + '...'; });
    const err = done.events.find(e => e.type === 'error');
    if (err) { box.replaceChildren(errBox(err.message, 'error', 'user.search')); return; }
    const data = done.events.find(e => e.type === 'data');
    const rows = arr(data && data.data);
    if (!rows.length) { box.replaceChildren(el('div', { class: 'muted' }, 'No users found.')); return; }
    box.replaceChildren(el('table', {}, el('tr', {}, el('th', {}, 'Name'), el('th', {}, 'Username'), el('th', {}, 'Status')),
      rows.map(u => el('tr', { class: 'click', onclick: () => pickUser(u) },
        el('td', {}, u.displayName), el('td', {}, u.userPrincipalName),
        el('td', {}, u.accountEnabled ? 'Active' : 'Blocked', u.synced ? ' · synced' : '')))));
    if (rows.length === 1) await pickUser(rows[0]);
  } catch (e) { box.replaceChildren(el('div', { class: 'error' }, e.message)); }
}

// ---------- tasks ----------
// Sweep-only: an all-clients task, or a sweepable check/report opened before picking a client.
const sweepOnly = (t) => t.target === 'AllTenants' || (t.sweep && !state.tenant);
function openTask(t) {
  if (!state.tenant && !sweepOnly(t)) { toast('Pick a client first.'); return; }
  if ((t.target === 'User' || t.target === 'Mailbox') && !state.user && !t.bulk) { toast('Find and pick a user first.'); state.task = null; render(); return; }
  state.task = t; state.preflight = null; state.run = null; state.lastText = ''; state.bulk = null; state.tx = {};
  render();
}

function renderTask(m) {
  const t = state.task;
  const back = el('button', { class: 'ghost small', onclick: () => { state.task = null; render(); } }, 'Back (Esc)');
  const head = el('div', { class: 'card' }, el('div', { class: 'row' }, el('h2', { style: { flex: 1 } }, t.name), back),
    el('div', { class: 'muted' }, t.description),
    state.user && (t.target === 'User' || t.target === 'Mailbox') ? el('div', { style: { marginTop: '6px' } }, 'User: ', el('b', {}, state.user.displayName), ' (', state.user.userPrincipalName, ')') : null,
    !t.permitted ? el('p', { class: 'error' }, 'Your GDAP roles in this client may not allow this task. It needs one of: ', t.roles.join(', ')) : null);
  const form = renderForm(t);
  const parts = [head, form];
  if (t.bulk && state.tenant) parts.push(renderBulkCard(t));
  if (state.preflight) parts.push(renderPreflight());
  parts.push(el('div', { id: 'runArea' }));
  m.replaceChildren(...parts);
  if (state.run) renderRunArea();
}

function renderForm(t) {
  const fields = arr(t.parameters).map(p => {
    const id = 'p_' + p.Name;
    let input;
    const type = p.Type || 'text';
    if (type === 'bool') input = el('input', { type: 'checkbox', id, checked: !!p.Default });
    else if (type === 'choice') input = el('select', { id }, arr(p.Options).map(o => el('option', { value: o, selected: o === p.Default }, o)));
    else if (type === 'textarea') input = el('textarea', { id, rows: 4 }, p.Default || '');
    else input = el('input', { id, type: type === 'password' ? 'password' : (type === 'number' ? 'number' : 'text'), value: p.Default ?? '', placeholder: p.Help || '' });
    return [el('label', { for: id }, p.Label || p.Name, p.Required ? ' *' : ''), input];
  });
  const ticket = el('input', { id: 'ticket', placeholder: 'Optional, stored in the local log only' });
  const isQuery = t.kind === 'query';
  const only = sweepOnly(t) || (t.target === 'User' && !state.user);
  const btn = only ? null : el('button', { onclick: () => isQuery ? runQuery() : runPreflight() }, isQuery ? 'Run (read-only)' : 'Check what will happen');
  const n = state.tenants.length;
  const sweepBtn = t.sweep ? el('button', { class: only ? '' : 'ghost', disabled: !n, onclick: () => runSweep() }, `Run for all clients (${n})`) : null;
  const sweepNote = t.sweep ? el('p', { class: 'muted small' }, n ? `All clients runs one client at a time (roughly ${Math.max(1, Math.round(n * 15 / 60))} min). Your Microsoft sign-in is reused between clients.` : 'Refresh the client list first.',
    arr(t.connections).includes('Exchange') ? ' Exchange Online may ask you to sign in for each client.' : '') : null;
  return el('div', { class: 'card' }, el('div', { class: 'grid' }, fields.flat(), el('label', { for: 'ticket' }, 'Ticket number'), ticket),
    el('div', { class: 'row', style: { marginTop: '12px' } }, btn, sweepBtn, el('span', { class: 'muted small' }, isQuery ? 'Reads only; changes nothing.' : 'Reads only. You choose the steps next.')), sweepNote);
}

function collectParams() {
  const out = {};
  for (const p of arr(state.task.parameters)) {
    const e = $('p_' + p.Name); if (!e) continue;
    out[p.Name] = (p.Type === 'bool') ? e.checked : (p.Type === 'number' ? Number(e.value) : e.value);
    if (p.Required && (out[p.Name] === '' || out[p.Name] === null)) throw new Error(`${p.Label || p.Name} is required.`);
  }
  return out;
}

function target() {
  const u = state.user;
  return u ? { id: u.id, userPrincipalName: u.userPrincipalName, displayName: u.displayName, synced: !!u.synced } : null;
}

async function runQuery() {
  let params; try { params = collectParams(); } catch (e) { toast(e.message); return; }
  await startRun('query', params, {});
}

async function runPreflight() {
  let params; try { params = collectParams(); } catch (e) { toast(e.message); return; }
  state.params = params;
  state.preflight = { loading: true };
  render();
  try {
    const run = await api('POST', '/api/runs', { taskId: state.task.id, mode: 'preflight', tenantId: state.tenant.TenantId, target: target(), parameters: params });
    state.preflight.runId = run.runId;
    const box = $('preflightLoading'); if (box) box.append(txPanel(run.runId, 'Commands and responses (check)'));
    const done = await waitForRun(run.runId, (ev) => { const s = document.querySelector('#preflightStatus'); if (s && ev.type === 'status') s.textContent = ev.message + '...'; }, { transcript: true });
    const pre = done.events.find(e => e.type === 'preflight');
    const err = done.events.find(e => e.type === 'error');
    state.preflight = pre ? { card: pre.card, steps: arr(pre.steps), notes: arr(pre.notes), runId: run.runId } : { error: err ? err.message : 'The check did not return a step list.', runId: run.runId };
  } catch (e) { state.preflight = { error: e.message }; }
  render();
}

function renderPreflight() {
  const p = state.preflight;
  if (p.loading) return el('div', { class: 'card', id: 'preflightLoading' }, el('div', { id: 'preflightStatus', class: 'status-line' }, 'Starting...'),
    p.runId ? txPanel(p.runId, 'Commands and responses (check)') : null);
  if (p.error) return el('div', {}, errBox(p.error, 'card error'), p.runId ? el('div', { class: 'card' }, txPanel(p.runId, 'Commands and responses (check)')) : null);
  const card = p.card || {};
  const cardBox = el('div', { class: 'card' }, el('h3', {}, card.Title || 'Before you run'),
    arr(card.Lines).map(l => el('div', {}, l)),
    arr(card.Warnings).map(w => el('div', { class: 'error' }, '⚠ ', w)),
    p.notes.map(n => el('div', { class: 'muted' }, n)));

  const stepEls = p.steps.map((s, i) => {
    const toggle = el('input', { type: 'checkbox', checked: s.enabled, disabled: s.locked, onchange: (e) => { s.enabled = e.target.checked; updateRunButton(); } });
    const labels = { ready: 'ready', ask: 'will ask', skipped: 'skipped', blocked: 'blocked by safeguard', notPermitted: 'not permitted by your GDAP roles', onPrem: 'do on-prem' };
    const li = el('li', { class: s.locked ? 'locked' : '' },
      el('div', { class: 'step-head' }, toggle, el('span', { class: 'muted' }, String(i + 1) + '.'), el('span', { class: 'title' }, s.title),
        el('span', { class: 'state ' + s.state }, labels[s.state] || s.state)),
      (s.reason || s.detail) ? el('div', { class: 'step-body' }, s.reason || s.detail) : null,
      s.profileSource ? el('div', { class: 'step-body small' }, 'Default from: ', s.profileSource) : null);
    const choices = arr(s.choices);
    if (choices.length) {
      const boxes = choices.map(c => el('label', {}, el('input', { type: s.choiceMode === 'single' ? 'radio' : 'checkbox', name: 'c_' + s.id, checked: !!c.Selected, disabled: !!c.Locked || s.locked,
        onchange: (e) => { if (s.choiceMode === 'single') choices.forEach(x => x.Selected = false); c.Selected = e.target.checked; } }), c.Label, c.Note ? el('span', { class: 'muted small' }, ' ', c.Note) : null));
      li.append(el('div', { class: 'choices' }, boxes));
      if (s.choiceMode !== 'single' && !s.locked) {
        li.append(el('div', { class: 'choice-tools' },
          el('button', { class: 'ghost small', onclick: () => { choices.forEach(c => { if (!c.Locked) c.Selected = true; }); render(); } }, 'Tick all'),
          el('button', { class: 'ghost small', onclick: () => { choices.forEach(c => { if (!c.Locked) c.Selected = false; }); render(); } }, 'Untick all')));
      }
    }
    return li;
  });

  const confirm = el('input', { id: 'confirmBox', placeholder: '' });
  const needsTyped = state.task.destructive && state.session.confirmationStyle !== 'click';
  const expect = (state.user ? state.user.userPrincipalName : state.tenant.Name).split('@')[0].toLowerCase();
  confirm.placeholder = `Type "${expect}" to enable Run`;
  confirm.addEventListener('input', updateRunButton);
  const runBtn = el('button', { id: 'runBtn', class: state.task.destructive ? 'danger' : '', onclick: () => executeRun(false) }, 'Run');
  const dryBtn = el('button', { class: 'ghost', onclick: () => executeRun(true) }, 'Dry run');
  const box = el('div', { class: 'card' }, el('h3', {}, 'Steps'), el('ul', { class: 'steps' }, stepEls),
    el('div', { class: 'row', style: { marginTop: '10px' } }, needsTyped ? confirm : null, runBtn, dryBtn));
  box.dataset.expect = needsTyped ? expect : '';
  setTimeout(updateRunButton, 0);
  const tx = p.runId ? el('div', { class: 'card' }, txPanel(p.runId, 'Commands and responses (check)')) : null;
  return el('div', {}, cardBox, box, tx);
}

function updateRunButton() {
  const btn = $('runBtn'); if (!btn || !state.preflight || !state.preflight.steps) return;
  const n = state.preflight.steps.filter(s => s.enabled && !s.locked).length;
  btn.textContent = `Run ${n} step${n === 1 ? '' : 's'} on ${state.tenant.Name}`;
  const box = $('confirmBox');
  const expect = box ? box.closest('.card').dataset.expect : '';
  btn.disabled = n === 0 || (expect && box.value.trim().toLowerCase() !== expect);
}

function selections() {
  const out = {};
  for (const s of state.preflight.steps) {
    out[s.id] = { enabled: !!s.enabled };
    if (arr(s.choices).length) out[s.id].choices = arr(s.choices).filter(c => c.Selected).map(c => c.Id);
  }
  return out;
}

async function executeRun(dry) {
  const btn = $('runBtn'); if (!dry && btn && btn.disabled) return;
  await startRun(dry ? 'dryrun' : 'execute', state.params || {}, selections());
}

async function startRun(mode, params, sel) {
  const ticket = ($('ticket') || {}).value || '';
  state.run = { mode, status: 'running', events: [], statusText: 'Starting...' };
  renderRunArea();
  try {
    const run = await api('POST', '/api/runs', { taskId: state.task.id, mode, tenantId: state.tenant.TenantId, target: target(), parameters: params, selections: sel, ticket });
    state.run.runId = run.runId;
    renderRunArea();
    const done = await waitForRun(run.runId, (ev) => {
      state.run.events.push(ev);
      if (ev.type === 'status') state.run.statusText = ev.message + '...';
      renderRunArea();
    }, { transcript: true });
    state.run.status = done.status;
    const t = await api('GET', `/api/runs/${run.runId}/text?secrets=1`);
    state.lastText = t.text;
  } catch (e) { state.run.status = 'failed'; state.run.events.push({ type: 'error', message: e.message }); }
  renderRunArea();
}

async function runSweep() {
  let params; try { params = collectParams(); } catch (e) { toast(e.message); return; }
  const ticket = ($('ticket') || {}).value || '';
  state.run = { mode: 'sweep', status: 'running', events: [], statusText: 'Starting...', open: {} };
  renderRunArea();
  try {
    const run = await api('POST', '/api/sweeps', { taskId: state.task.id, parameters: params, ticket });
    state.run.runId = run.runId; state.run.total = run.tenantCount;
    const done = await waitForRun(run.runId, (ev) => {
      state.run.events.push(ev);
      if (ev.type === 'status') state.run.statusText = ev.message + '...';
      renderRunArea();
    });
    state.run.status = done.status;
    state.lastText = (await api('GET', `/api/runs/${run.runId}/text`)).text;
  } catch (e) { state.run.status = 'failed'; state.run.events.push({ type: 'error', message: e.message }); }
  renderRunArea();
}

async function copySweepClient(tenantId) {
  const t = await api('GET', `/api/runs/${state.run.runId}/text?tenant=${encodeURIComponent(tenantId)}`);
  await navigator.clipboard.writeText(t.text);
  toast('Copied');
}

function renderSweepArea(area) {
  const r = state.run;
  const clients = r.events.filter(e => e.type === 'tenant');
  const errors = r.events.filter(e => e.type === 'error');
  const summary = r.events.find(e => e.type === 'data');
  const parts = [];
  if (r.status === 'running') parts.push(el('div', { class: 'status-line' }, r.statusText),
    el('button', { class: 'ghost small', onclick: () => api('POST', `/api/runs/${r.runId}/stop`).catch(() => {}) }, 'Stop'));
  errors.forEach(e => parts.push(errBox(e.message)));
  if (summary && summary.text) parts.push(el('div', { class: 'result' }, summary.text));
  const label = { completed: 'done', failed: 'failed', skipped: 'skipped' };
  const cls = { completed: 'ok', failed: 'bad', skipped: 'warn' };
  parts.push(el('table', {}, el('tr', {}, el('th', {}, 'Client'), el('th', {}, 'Result'), el('th', {}, 'First line'), el('th', {}, '')),
    clients.map(c => {
      const first = (c.status === 'completed' ? (c.text || '').split(/\r?\n/)[0] : c.error) || '';
      const row = [el('tr', {},
        el('td', {}, c.name),
        el('td', {}, el('span', { class: 'pill ' + cls[c.status] }, label[c.status] || c.status)),
        el('td', { class: 'small' }, first),
        el('td', {}, el('button', { class: 'ghost small', onclick: () => { r.open[c.tenantId] = !r.open[c.tenantId]; renderRunArea(); } }, r.open[c.tenantId] ? 'Hide' : 'Show'),
          c.status === 'completed' ? el('button', { class: 'ghost small', onclick: () => copySweepClient(c.tenantId) }, 'Copy') : null))];
      if (r.open[c.tenantId]) row.push(el('tr', {}, el('td', { colspan: 4 }, el('div', { class: 'result' }, c.status === 'completed' ? (c.text || '(no text)') : c.error),
        txPanelFor(c.runId))));
      return row;
    })));
  if (r.status !== 'running' && state.lastText) parts.push(el('div', { class: 'row', style: { marginTop: '8px' } },
    el('button', { onclick: async () => { await navigator.clipboard.writeText(state.lastText); toast('Copied'); } }, 'Copy all clients')));
  const done = clients.length, total = r.total || done;
  area.replaceChildren(el('div', { class: 'card' }, el('h3', {}, `All clients: ${done} of ${total}`), parts));
}

// ---------- bulk from CSV ----------
function renderBulkCard(t) {
  const b = state.bulk;
  const file = el('input', { type: 'file', accept: '.csv,text/csv', id: 'bulkFile' });
  const template = () => {
    const cols = ['User'].concat(arr(t.parameters).filter(p => p.Type !== 'password').map(p => p.Name));
    const blob = new Blob([cols.join(',') + '\r\n'], { type: 'text/csv' });
    const a = el('a', { href: URL.createObjectURL(blob), download: t.id + '.csv' }); a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  };
  const parts = [el('h3', {}, 'Bulk from a CSV'),
    el('p', { class: 'muted small' }, 'One row per user, in a column called User (username or email). Other columns can be any field above by name (blank uses the value above), or a step by name with yes/no, or with the choices to tick separated by ";". Every row is checked first; nothing changes until you confirm.'),
    el('div', { class: 'row' }, file, el('button', { class: 'ghost small', onclick: template }, 'Download template'),
      el('button', { onclick: () => bulkPreview(t) }, 'Check every row (read-only)'))];
  if (b) parts.push(renderBulkPreview(t));
  return el('div', { class: 'card', id: 'bulkCard' }, parts);
}

async function bulkPreview(t) {
  const f = $('bulkFile').files[0];
  if (!f) { toast('Choose a CSV file first.'); return; }
  let params; try { params = collectParams(); } catch (e) { toast(e.message); return; }
  const csv = await f.text();
  state.bulk = { status: 'running', rows: [], statusText: 'Starting...', picked: {}, open: {}, problems: [] };
  state.run = null;
  render();
  try {
    const run = await api('POST', '/api/bulk', { taskId: t.id, tenantId: state.tenant.TenantId, csv, parameters: params, ticket: ($('ticket') || {}).value || '' });
    state.bulk.previewId = run.runId; state.bulk.total = run.rowCount;
    const done = await waitForRun(run.runId, (ev) => {
      if (ev.type === 'status') state.bulk.statusText = ev.message + '...';
      if (ev.type === 'row') { state.bulk.rows.push(ev); if (ev.status === 'ready') state.bulk.picked[ev.number] = true; }
      if (ev.type === 'error') state.bulk.problems.push(ev.message);
      refreshBulk();
    });
    state.bulk.status = done.status;
  } catch (e) {
    state.bulk.status = 'failed';
    state.bulk.problems.push(e.message);
  }
  refreshBulk();
}
function refreshBulk() { const c = $('bulkCard'); if (c && state.task) c.replaceWith(renderBulkCard(state.task)); }

function renderBulkPreview(t) {
  const b = state.bulk;
  const parts = [];
  if (b.status === 'running') parts.push(el('div', { class: 'status-line' }, b.statusText),
    b.previewId ? el('button', { class: 'ghost small', onclick: () => api('POST', `/api/runs/${b.previewId}/stop`).catch(() => {}) }, 'Stop') : null);
  b.problems.forEach(p => parts.push(el('div', { class: 'error', style: { whiteSpace: 'pre-line' } }, p)));
  const label = { ready: 'ready', nothing: 'nothing to do', problem: 'fix the CSV', failed: 'check failed' };
  const cls = { ready: 'ok', nothing: 'warn', problem: 'bad', failed: 'bad' };
  const rows = b.rows.map(r => {
    const on = arr(r.steps).filter(s => s.enabled && !s.locked).map(s => {
      const picked = arr(s.choices).filter(c => c.Selected).map(c => c.Label);
      return s.title + (picked.length ? ' (' + picked.join(', ') + ')' : '');
    });
    const warn = arr(r.card && r.card.Warnings).concat(arr(r.problems)).concat(r.error ? [r.error] : []);
    const tick = el('input', { type: 'checkbox', checked: !!b.picked[r.number], disabled: r.status !== 'ready' || b.status === 'running',
      onchange: (e) => { b.picked[r.number] = e.target.checked; refreshBulk(); } });
    const out = [el('tr', {},
      el('td', {}, tick), el('td', {}, String(r.number)),
      el('td', {}, r.target && r.target.displayName && r.target.displayName !== r.user ? [r.target.displayName, el('div', { class: 'muted small' }, r.user)] : r.user),
      el('td', {}, el('span', { class: 'pill ' + (cls[r.status] || '') }, label[r.status] || r.status)),
      el('td', { class: 'small' }, on.length ? on.join(' · ') : el('span', { class: 'muted' }, 'no steps on'),
        warn.map(w => el('div', { class: 'error' }, '⚠ ', w))),
      el('td', {}, el('button', { class: 'ghost small', onclick: () => { b.open[r.number] = !b.open[r.number]; refreshBulk(); } }, b.open[r.number] ? 'Hide' : 'Steps')))];
    if (b.open[r.number]) out.push(el('tr', {}, el('td', { colspan: 6 }, el('ul', { class: 'steps' }, arr(r.steps).map(s => el('li', { class: s.locked ? 'locked' : '' },
      el('div', { class: 'step-head' }, el('span', { class: 'title' }, (s.enabled && !s.locked ? '☑ ' : '☐ ') + s.title), el('span', { class: 'state ' + s.state }, s.state)),
      (s.reason || s.detail) ? el('div', { class: 'step-body' }, s.reason || s.detail) : null))), txPanelFor(r.runId))));
    return out;
  });
  parts.push(el('table', {}, el('tr', {}, el('th', {}, ''), el('th', {}, '#'), el('th', {}, 'User'), el('th', {}, 'Check'), el('th', {}, 'Steps that will run'), el('th', {}, '')), rows));
  if (b.status !== 'running' && b.previewId) {
    const picked = b.rows.filter(r => b.picked[r.number]).map(r => r.number);
    const n = picked.length;
    const confirm = el('input', { id: 'bulkConfirm', placeholder: `Type ${n} to confirm`, style: { width: '160px' } });
    const go = el('button', { class: t.destructive ? 'danger' : '', disabled: true, onclick: () => bulkRun(picked, false, Number(confirm.value)) }, `Run on ${n} user${n === 1 ? '' : 's'} in ${state.tenant.Name}`);
    confirm.addEventListener('input', () => { go.disabled = !n || confirm.value.trim() !== String(n); });
    parts.push(el('p', { class: 'muted small' }, `Second check: ${n} of ${b.rows.length} rows ticked. Each row is checked again on fresh data just before it runs.`),
      el('div', { class: 'row' }, confirm, go, el('button', { class: 'ghost', disabled: !n, onclick: () => bulkRun(picked, true, 0) }, 'Dry run')));
  }
  return el('div', {}, parts);
}

async function bulkRun(rows, dry, confirm) {
  state.run = { mode: 'bulk', dry, status: 'running', events: [], statusText: 'Starting...', open: {}, total: rows.length };
  renderRunArea();
  try {
    const run = await api('POST', `/api/bulk/${state.bulk.previewId}/run`, { rows, dryRun: dry, confirm });
    state.run.runId = run.runId;
    const done = await waitForRun(run.runId, (ev) => {
      state.run.events.push(ev);
      if (ev.type === 'status') state.run.statusText = ev.message + '...';
      renderRunArea();
    });
    state.run.status = done.status;
    state.lastText = (await api('GET', `/api/runs/${run.runId}/text?secrets=1`)).text;
  } catch (e) { state.run.status = 'failed'; state.run.events.push({ type: 'error', message: e.message }); }
  renderRunArea();
}

function renderBulkRunArea(area) {
  const r = state.run;
  const rows = r.events.filter(e => e.type === 'row');
  const parts = [];
  if (r.status === 'running') parts.push(el('div', { class: 'status-line' }, r.statusText),
    el('button', { class: 'ghost small', onclick: () => api('POST', `/api/runs/${r.runId}/stop`).catch(() => {}) }, 'Stop'));
  r.events.filter(e => e.type === 'error').forEach(e => parts.push(errBox(e.message)));
  const label = { completed: 'done', completedWithErrors: 'some steps failed', failed: 'failed' };
  const cls = { completed: 'ok', completedWithErrors: 'warn', failed: 'bad' };
  parts.push(el('table', {}, el('tr', {}, el('th', {}, '#'), el('th', {}, 'User'), el('th', {}, 'Result'), el('th', {}, 'Steps'), el('th', {}, '')),
    rows.map(x => {
      const steps = arr(x.steps);
      const out = [el('tr', {},
        el('td', {}, String(x.number)), el('td', {}, x.user),
        el('td', {}, el('span', { class: 'pill ' + (cls[x.status] || '') }, label[x.status] || x.status)),
        el('td', { class: 'small' }, steps.map(s => el('span', { class: 'state ' + s.status, style: { marginRight: '6px' } }, s.title)), x.error ? el('div', { class: 'error' }, x.error) : null),
        el('td', {}, el('button', { class: 'ghost small', onclick: () => { r.open[x.number] = !r.open[x.number]; renderRunArea(); } }, r.open[x.number] ? 'Hide' : 'Show'),
          el('button', { class: 'ghost small', onclick: () => copyBulkRow(x.number) }, 'Copy')))];
      if (r.open[x.number]) out.push(el('tr', {}, el('td', { colspan: 5 }, el('ul', { class: 'steps' }, steps.map(s => el('li', {},
        el('div', { class: 'step-head' }, el('span', { class: 'title' }, s.title), el('span', { class: 'state ' + s.status }, s.status)),
        (s.message || s.error) ? el('div', { class: 'step-body' }, [s.message, s.error].filter(Boolean).join('; ')) : null))), txPanelFor(x.runId))));
      return out;
    })));
  if (r.status !== 'running' && state.lastText) parts.push(renderResult());
  area.replaceChildren(el('div', { class: 'card' }, el('h3', {}, `${r.dry ? 'Bulk dry run' : 'Bulk run'}: ${rows.length} of ${r.total}`), parts));
}
async function copyBulkRow(n) {
  const inc = $('incPw') ? $('incPw').checked : state.session.includePasswordInCopy !== false;
  const t = await api('GET', `/api/runs/${state.run.runId}/text?row=${n}&secrets=${inc ? 1 : 0}`);
  await navigator.clipboard.writeText(t.text);
  toast('Copied');
}

function renderRunArea() {
  const area = $('runArea'); if (!area || !state.run) return;
  const r = state.run;
  if (r.mode === 'bulk') return renderBulkRunArea(area);
  if (r.mode === 'sweep') return renderSweepArea(area);
  const live = r.events.filter(e => e.type === 'step');
  const errors = r.events.filter(e => e.type === 'error');
  const data = r.events.find(e => e.type === 'data');
  const parts = [];
  if (r.status === 'running') parts.push(el('div', { class: 'status-line' }, r.statusText),
    el('button', { class: 'ghost small', onclick: () => api('POST', `/api/runs/${r.runId}/stop`).catch(() => {}) }, 'Stop'));
  if (live.length && r.status === 'running') parts.push(el('ul', { class: 'steps' }, live.map(s => el('li', {}, el('div', { class: 'step-head' },
    el('span', { class: 'title' }, s.title), el('span', { class: 'state ' + s.status }, s.status))))));
  errors.forEach(e => parts.push(errBox(e.message)));
  if (data && data.data && typeof data.data === 'object') parts.push(renderData(data.data));
  if (r.status !== 'running' && state.lastText) parts.push(renderResult());
  if (r.runId) parts.push(txPanel(r.runId));
  area.replaceChildren(el('div', { class: 'card' }, el('h3', {}, r.mode === 'dryrun' ? 'Dry run' : 'Result'), parts));
}

// Query task data: an array of flat objects becomes a table; { Sections: [{ Title, Rows: [{ Label, Value }] }] } becomes labelled sections.
function renderData(d) {
  if (d.Sections) return el('div', {}, arr(d.Sections).map(s => el('div', { style: { marginBottom: '10px' } }, el('h4', {}, s.Title),
    el('div', { class: 'grid' }, arr(s.Rows).map(r => [el('span', { class: 'muted' }, r.Label), el('span', {}, Array.isArray(r.Value) ? r.Value.join(', ') : (r.Value ?? ''))]).flat()))));
  const rows = arr(d).filter(x => x && typeof x === 'object');
  if (!rows.length) return el('span');
  const cols = Object.keys(rows[0]).filter(k => typeof rows[0][k] !== 'object' || rows[0][k] === null).slice(0, 8);
  return el('table', {}, el('tr', {}, cols.map(c => el('th', {}, c))),
    rows.slice(0, 500).map(row => el('tr', {}, cols.map(c => el('td', {}, row[c] === true ? 'Yes' : row[c] === false ? 'No' : (row[c] ?? ''))))));
}

function renderResult() {
  const include = el('input', { type: 'checkbox', id: 'incPw', checked: state.session.includePasswordInCopy !== false });
  const hasSecret = /password/i.test(state.lastText);
  const pre = el('div', { class: 'result' }, maskSecrets(state.lastText));
  let revealed = false;
  const reveal = el('button', { class: 'ghost small', onclick: () => { revealed = !revealed; pre.textContent = revealed ? state.lastText : maskSecrets(state.lastText); reveal.textContent = revealed ? 'Hide' : 'Reveal'; } }, 'Reveal');
  const copy = el('button', { onclick: copyResult }, 'Copy for Autotask (Ctrl+Shift+C)');
  return el('div', {}, pre, el('div', { class: 'row', style: { marginTop: '8px' } }, copy, hasSecret ? reveal : null,
    hasSecret ? el('label', {}, include, ' Include password in copy') : null));
}
function maskSecrets(text) { return text.replace(/((?:Temporary )?[Pp]assword: )(\S+)/g, (m, a) => a + '••••••••'); }
async function copyResult() {
  if (!state.run || !state.run.runId) return;
  const inc = $('incPw') ? $('incPw').checked : true;
  const t = await api('GET', `/api/runs/${state.run.runId}/text?secrets=${inc ? 1 : 0}`);
  await navigator.clipboard.writeText(t.text);
  toast('Copied');
}

// ---------- settings ----------
async function renderSettings(m) {
  const s = await api('GET', '/api/settings');
  const f = (k, label, help, type = 'text') => [el('label', { for: 's_' + k }, label),
    type === 'bool' ? el('input', { type: 'checkbox', id: 's_' + k, checked: !!s[k] }) : el('input', { id: 's_' + k, value: s[k] ?? '', placeholder: help || '' })];
  const style = el('select', { id: 's_ConfirmationStyle' }, ['typed', 'click'].map(o => el('option', { value: o, selected: s.ConfirmationStyle === o }, o === 'typed' ? 'Type the username' : 'Single click')));
  const signInModes = [['Auto', 'Automatic (Windows sign-in, then device code if that fails)'], ['Windows', 'Windows sign-in (WAM) only'], ['DeviceCode', 'Device code (microsoft.com/devicelogin)']];
  const clientSignIn = el('select', { id: 's_GraphClientSignIn' }, signInModes.map(([o, t]) => el('option', { value: o, selected: (s.GraphClientSignIn || 'Auto') === o }, t)));
  const save = async () => {
    const v = {};
    for (const k of ['AccentColor']) v[k] = $('s_' + k).value.trim();
    for (const k of ['LogRetentionDays', 'IdleTimeoutMinutes']) v[k] = Number($('s_' + k).value);
    for (const k of ['ExchangeDisableWAM', 'TeamsDisableWAM', 'IncludePasswordInCopy', 'RecordCommands']) v[k] = $('s_' + k).checked;
    v.ConfirmationStyle = style.value;
    v.GraphClientSignIn = clientSignIn.value;
    try { await api('POST', '/api/settings', v); state.session = await api('GET', '/api/session'); toast('Saved'); } catch (e) { toast(e.message, 5000); }
  };
  m.replaceChildren(el('div', { class: 'card' }, el('h2', {}, 'Settings'),
    el('div', { class: 'grid' },
      el('label', {}, 'Destructive task confirmation'), style,
      f('IncludePasswordInCopy', 'Include passwords in copied text by default', '', 'bool'),
      f('RecordCommands', 'Show Exchange, Teams and SharePoint commands in Commands and responses (Graph requests are always shown)', '', 'bool'),
      f('ExchangeDisableWAM', 'Exchange sign-in without WAM (GDAP fix)', '', 'bool'),
      f('TeamsDisableWAM', 'Teams sign-in without WAM', '', 'bool'),
      el('label', { for: 's_GraphClientSignIn' }, 'Client sign-in (Microsoft Graph)'), clientSignIn,
      f('LogRetentionDays', 'Keep logs for (days)'),
      f('IdleTimeoutMinutes', 'Close after idle (minutes)'),
      f('AccentColor', 'Accent colour'),
      el('label', {}, 'Log folder'), el('span', { class: 'muted' }, s.LogFolder)),
    el('div', { class: 'row', style: { marginTop: '12px' } }, el('button', { onclick: save }, 'Save'),
      el('button', { class: 'ghost', onclick: () => { state.view = state.tenant ? 'tenant' : 'home'; render(); } }, 'Close'))));
}

// ---------- command bar ----------
// "contoso jane offboard": first word(s) pick the client, last word picks the task, the rest is the user search.
function cmdMatches(text) {
  const words = text.trim().toLowerCase().split(/\s+/).filter(Boolean);
  if (!words.length) return [];
  const tenant = state.tenants.find(t => t.Name.toLowerCase().includes(words[0]) || (t.InitialDomain || '').toLowerCase().startsWith(words[0]));
  const out = [];
  const taskWord = words.length > 1 ? words[words.length - 1] : '';
  const tasks = taskWord ? state.tasks.filter(t => t.name.toLowerCase().includes(taskWord) || arr(t.keywords).some(k => k.toLowerCase().includes(taskWord))) : [];
  const userQuery = words.slice(1, tasks.length ? -1 : undefined).join(' ');
  if (tenant) {
    if (tasks.length) tasks.slice(0, 5).forEach(t => out.push({ label: `${tenant.Name} › ${userQuery || '(no user)'} › ${t.name}`, tenant, task: t, userQuery }));
    out.push({ label: `${tenant.Name}${userQuery ? ' › find "' + userQuery + '"' : ''}`, tenant, userQuery });
  }
  state.tenants.filter(t => t !== tenant && t.Name.toLowerCase().includes(text.trim().toLowerCase())).slice(0, 5).forEach(t => out.push({ label: t.Name, tenant: t }));
  return out.slice(0, 8);
}
let cmdSel = 0, cmdList = [];
function openCmd() { $('cmdbar').classList.remove('hidden'); const i = $('cmdInput'); i.value = ''; renderCmd(); i.focus(); }
function closeCmd() { $('cmdbar').classList.add('hidden'); }
function renderCmd() {
  cmdList = cmdMatches($('cmdInput').value); cmdSel = Math.min(cmdSel, Math.max(0, cmdList.length - 1));
  $('cmdResults').replaceChildren(...cmdList.map((c, i) => el('li', { class: i === cmdSel ? 'sel' : '' }, c.label)));
}
async function runCmd(c) {
  closeCmd();
  await selectTenant(c.tenant);
  if (c.userQuery) {
    const box = $('userResults'); $('userSearch').value = c.userQuery;
    await searchUsers(c.userQuery, box);
    if (c.task && state.user) openTask(c.task);
  } else if (c.task && c.task.target !== 'User') openTask(c.task);
}

// ---------- global wiring ----------
function wireGlobal() {
  $('tenantSearch').addEventListener('input', renderTenantList);
  $('tenantSearch').addEventListener('keydown', (e) => { if (e.key === 'Enter') { const first = $('tenantList').querySelector('li'); if (first) first.click(); } });
  $('refreshTenants').addEventListener('click', refreshTenants);
  $('signInBtn').addEventListener('click', () => signIn(null));
  $('settingsBtn').addEventListener('click', () => { state.view = 'settings'; render(); });
  $('cmdBtn').addEventListener('click', openCmd);
  $('quitBtn').addEventListener('click', async () => { try { await api('POST', '/api/shutdown'); } catch { } document.body.replaceChildren(el('div', { class: 'card', style: { margin: '40px' } }, 'Deckhand has stopped. You can close this window.')); });
  $('cmdInput').addEventListener('input', () => { cmdSel = 0; renderCmd(); });
  $('cmdInput').addEventListener('keydown', (e) => {
    if (e.key === 'ArrowDown') { cmdSel = Math.min(cmdSel + 1, cmdList.length - 1); renderCmd(); e.preventDefault(); }
    else if (e.key === 'ArrowUp') { cmdSel = Math.max(cmdSel - 1, 0); renderCmd(); e.preventDefault(); }
    else if (e.key === 'Enter' && cmdList[cmdSel]) runCmd(cmdList[cmdSel]);
  });
  document.addEventListener('keydown', (e) => {
    if (e.ctrlKey && e.key.toLowerCase() === 'k') { e.preventDefault(); openCmd(); }
    else if (e.key === 'Escape') {
      if (!$('cmdbar').classList.contains('hidden')) closeCmd();
      else if (state.view === 'settings') { state.view = state.tenant ? 'tenant' : 'home'; render(); }
      else if (state.task) { state.task = null; render(); }
    }
    else if (e.ctrlKey && e.shiftKey && e.key.toLowerCase() === 'c') { e.preventDefault(); copyResult(); }
    else if (e.ctrlKey && e.key === 'Enter') { e.preventDefault(); const b = $('runBtn'); if (b && !b.disabled) b.click(); }
  });
}

start();
