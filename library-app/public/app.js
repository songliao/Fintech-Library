'use strict';

const $ = s => document.querySelector(s);
const TOPICS = {
  fmp:    { name: '因子模拟组合',       hex: '#d7a548' },
  rmt:    { name: '随机矩阵与协方差清洗', hex: '#6fb9c6' },
  risk:   { name: '风险平价与分散化',    hex: '#c47fa8' },
  theory: { name: '因子定价理论',       hex: '#9b87c9' },
};
const TYPES = { paper: '论文', slides: '讲义', poster: '海报', article: '行业文章' };
const STATUS = { unread: '待读', reading: '阅读中', read: '已读' };

const state = {
  docs: [], views: [],
  query: '', topic: 'all', status: 'all', type: 'all',
  sort: 'manual', layout: 'grid',
  selection: new Set(),
  drawerId: null,
  activeViewId: null,
  pdfId: null,
  aiCache: {},
  analysis: { pendingConfig: false, states: new Map() },
  researching: new Set(),
  ai: {
    id: null, es: null, generating: false, cached: false, meta: null, total: 0,
    follow: true, pendingConfig: false, session: 0, headOff: false,
    progressKey: null, readyToSave: false, progressTimer: null,
    userScroll: null, touchY: null, programmaticTop: null,
  },
};

const ICON = {
  star: '<svg viewBox="0 0 24 24" width="15" height="15"><path d="m12 3 2.7 5.8 6.3.8-4.6 4.3 1.2 6.1L12 17l-5.6 3 1.2-6.1L3 9.6l6.3-.8z" fill="currentColor"/></svg>',
  starO: '<svg viewBox="0 0 24 24" width="15" height="15"><path d="m12 3 2.7 5.8 6.3.8-4.6 4.3 1.2 6.1L12 17l-5.6 3 1.2-6.1L3 9.6l6.3-.8z" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linejoin="round"/></svg>',
  read: '<svg viewBox="0 0 24 24" width="15" height="15"><path d="M12 6c-2-1.5-5-1.5-8 0v13c3-1.5 6-1.5 8 0 2-1.5 5-1.5 8 0V6c-3-1.5-6-1.5-8 0zm0 0v13" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linejoin="round"/></svg>',
  close: '<svg viewBox="0 0 24 24" width="16" height="16"><path d="m6 6 12 12M18 6 6 18" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"/></svg>',
  trash: '<svg viewBox="0 0 24 24" width="14" height="14"><path d="M4 7h16M9 7V4h6v3m-8 0 1 13h8l1-13" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg>',
  dl: '<svg viewBox="0 0 24 24" width="14" height="14"><path d="M12 4v12m0 0 5-5m-5 5-5-5M4 20h16" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg>',
  bookmark: '<svg viewBox="0 0 24 24" width="15" height="15"><path d="M6 3h12v18l-6-4-6 4z" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linejoin="round"/></svg>',
  lib: '<svg viewBox="0 0 24 24" width="15" height="15"><path d="M4 4h4v16H4zm6 0h4v16h-4zm7 1 4 15-3.8 1-4-15z" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linejoin="round"/></svg>',
  clock: '<svg viewBox="0 0 24 24" width="15" height="15"><circle cx="12" cy="12" r="8.5" fill="none" stroke="currentColor" stroke-width="1.7"/><path d="M12 7v5l3.5 2" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round"/></svg>',
  bookOpen: '<svg viewBox="0 0 24 24" width="15" height="15"><path d="M12 6c-2-1.5-5-1.5-8 0v13c3-1.5 6-1.5 8 0 2-1.5 5-1.5 8 0V6c-3-1.5-6-1.5-8 0zm0 0v13" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round"/></svg>',
  check: '<svg viewBox="0 0 24 24" width="15" height="15"><circle cx="12" cy="12" r="8.5" fill="none" stroke="currentColor" stroke-width="1.7"/><path d="m8.5 12.2 2.4 2.4 4.6-5" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/></svg>',
  spark: '<svg viewBox="0 0 24 24" width="15" height="15"><path d="M12 3l1.9 5.4L19 10l-5.1 1.6L12 17l-1.9-5.4L5 10l5.1-1.6z" fill="currentColor"/><path d="M18.5 15.5l.8 2.2 2.2.8-2.2.8-.8 2.2-.8-2.2-2.2-.8 2.2-.8z" fill="currentColor" opacity=".7"/></svg>',
};

/* ---------- 工具 ---------- */
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const enc = encodeURIComponent;
function safeSourceUrl(value) {
  try {
    const url = new URL(String(value || ''));
    return ['http:', 'https:'].includes(url.protocol) && !url.username && !url.password ? url.href : '';
  } catch { return ''; }
}
function fmtSize(b) {
  if (b == null) return '—';
  if (b >= 1048576) return (b / 1048576).toFixed(1) + ' MB';
  return Math.max(1, Math.round(b / 1024)) + ' KB';
}
function fmtDate(ms) {
  const d = new Date(ms);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}
function hl(text) {
  const raw = String(text ?? '');
  const q = state.query.trim().toLowerCase();
  if (!q) return esc(raw);
  const lower = raw.toLowerCase();
  let out = '', pos = 0, idx;
  while ((idx = lower.indexOf(q, pos)) !== -1) {
    out += esc(raw.slice(pos, idx)) + '<mark>' + esc(raw.slice(idx, idx + q.length)) + '</mark>';
    pos = idx + q.length;
  }
  return out + esc(raw.slice(pos));
}
function topicColor(doc) { return TOPICS[doc.topics?.[0]]?.hex || '#d7a548'; }

async function api(method, url, body) {
  const res = await fetch(url, {
    method,
    headers: body !== undefined ? { 'Content-Type': 'application/json' } : undefined,
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(data.error || `请求失败 (${res.status})`);
  return data;
}

function toast(msg, { type = 'success', action = null, duration = 4500 } = {}) {
  const el = document.createElement('div');
  el.className = `toast ${type}`;
  el.innerHTML = `<span class="t-dot"></span><span class="t-msg">${esc(msg)}</span>` +
    (action ? `<button class="t-action">${esc(action.label)}</button>` : '');
  $('#toasts').appendChild(el);
  let done = false;
  const dismiss = () => {
    if (done) return; done = true;
    el.classList.add('out');
    setTimeout(() => el.remove(), 320);
  };
  if (action) el.querySelector('.t-action').addEventListener('click', () => { dismiss(); action.fn(); });
  setTimeout(dismiss, action ? Math.max(duration, 8000) : duration);
}

/* ---------- 数据 ---------- */
async function load() {
  const [data, aiStates] = await Promise.all([
    api('GET', '/api/library'),
    api('GET', '/api/ai/states').catch(() => ({ cached: {} })),
  ]);
  state.docs = data.docs;
  state.views = data.views;
  state.aiCache = aiStates.cached || {};
  for (const id of [...state.selection]) if (!state.docs.some(d => d.id === id)) state.selection.delete(id);
  render();
}

function filtered() {
  const q = state.query.trim().toLowerCase();
  let list = state.docs.filter(d => {
    if (state.status === 'fav' ? !d.favorite : state.status !== 'all' && d.status !== state.status) return false;
    if (state.topic !== 'all' && !(d.topics || []).includes(state.topic)) return false;
    if (state.type !== 'all' && d.type !== state.type) return false;
    if (q) {
      const hay = [d.title, d.file, d.authors?.join(' '), d.year, d.doi, d.publisher, d.publishedDate, d.venue, d.sourceURL, d.abstract, d.abstractZh, d.notes, ...(d.tags || []), ...(d.keywords || [])].join('\n').toLowerCase();
      if (!hay.includes(q)) return false;
    }
    return true;
  });
  const by = {
    'added-desc': (a, b) => b.addedAt - a.addedAt,
    'year-desc': (a, b) => (b.year || 0) - (a.year || 0),
    'year-asc': (a, b) => (a.year || 9999) - (b.year || 9999),
    'title': (a, b) => a.title.localeCompare(b.title, 'zh-Hans-CN'),
    'pages-desc': (a, b) => (b.pages || 0) - (a.pages || 0),
    'size-desc': (a, b) => b.size - a.size,
  }[state.sort];
  if (by) list = [...list].sort(by);
  return list;
}

async function patchDoc(id, patch, { rerender = true } = {}) {
  const doc = state.docs.find(d => d.id === id);
  if (!doc) return;
  const prev = {};
  for (const k of Object.keys(patch)) prev[k] = doc[k];
  Object.assign(doc, patch);
  if (rerender) render();
  try {
    await api('PATCH', `/api/docs/${enc(id)}`, patch);
  } catch (err) {
    Object.assign(doc, prev);
    if (rerender) render();
    if (state.drawerId === id) renderDrawer();
    toast(`保存失败：${err.message}`, { type: 'danger' });
  }
}

/* ---------- 渲染 ---------- */
function render() {
  renderSidebar();
  renderToolbar();
  renderBulkbar();
  renderContent();
}

function renderSidebar() {
  const docs = state.docs;
  const counts = {
    all: docs.length,
    unread: docs.filter(d => d.status === 'unread').length,
    reading: docs.filter(d => d.status === 'reading').length,
    read: docs.filter(d => d.status === 'read').length,
    fav: docs.filter(d => d.favorite).length,
  };
  const items = [
    ['all', '全部文献', ICON.lib],
    ['unread', '待读', ICON.clock],
    ['reading', '阅读中', ICON.bookOpen],
    ['read', '已读', ICON.check],
    ['fav', '收藏', ICON.star],
  ];
  $('#statusNav').innerHTML = items.map(([key, name, ico]) =>
    `<button class="side-item ${state.status === key ? 'active' : ''}" data-status="${key}">
      <span class="s-ico">${ico}</span>${name}<span class="count">${counts[key]}</span>
    </button>`).join('');

  let topicHtml = `<button class="side-item ${state.topic === 'all' ? 'active' : ''}" data-topic="all">
    <span class="dot" style="color:#8b93a7;background:#8b93a7"></span>全部主题<span class="count">${docs.length}</span></button>`;
  for (const [key, t] of Object.entries(TOPICS)) {
    const n = docs.filter(d => (d.topics || []).includes(key)).length;
    topicHtml += `<button class="side-item ${state.topic === key ? 'active' : ''}" data-topic="${key}">
      <span class="dot" style="color:${t.hex};background:${t.hex}"></span>${t.name}<span class="count">${n}</span></button>`;
  }
  $('#topicNav').innerHTML = topicHtml;

  $('#viewNav').innerHTML = state.views.length
    ? state.views.map(v =>
      `<div class="view-item ${state.activeViewId === v.id ? 'active' : ''}" data-view="${v.id}" role="button" tabindex="0">
        ${ICON.bookmark}<span class="v-name">${esc(v.name)}</span><button class="view-del" data-delview="${v.id}" title="删除视图">×</button>
      </div>`).join('')
    : '<div class="view-empty">还没有视图，点右上 ＋ 保存当前筛选</div>';

  renderDonut();
  const read = counts.read, total = docs.length;
  $('#progressText').textContent = total ? `${read} / ${total}` : '0 / 0';
  $('#progressFill').style.width = total ? `${Math.round(read / total * 100)}%` : '0%';
}

function renderDonut() {
  const entries = Object.entries(TOPICS)
    .map(([key, t]) => ({ key, ...t, n: state.docs.filter(d => (d.topics || []).includes(key)).length }))
    .filter(e => e.n > 0);
  const total = entries.reduce((s, e) => s + e.n, 0);
  const R = 46, C = 2 * Math.PI * R;
  let acc = 0, segs = '';
  if (!total) {
    segs = `<circle cx="60" cy="60" r="${R}" fill="none" stroke="rgba(148,163,190,.15)" stroke-width="13"/>`;
  } else {
    for (const e of entries) {
      const frac = e.n / total;
      segs += `<circle cx="60" cy="60" r="${R}" fill="none" stroke="${e.hex}" stroke-width="13"
        stroke-dasharray="${Math.max(frac * C - 2, 0.5)} ${C}" stroke-dashoffset="${-acc * C}"
        transform="rotate(-90 60 60)" stroke-linecap="butt" opacity="0.9"/>`;
      acc += frac;
    }
  }
  $('#donut').innerHTML = segs +
    `<text x="60" y="57" text-anchor="middle" fill="#e9e4d8" font-size="24" font-family="Palatino,Georgia,serif" font-weight="700">${state.docs.length}</text>
     <text x="60" y="74" text-anchor="middle" fill="#8b93a7" font-size="10">篇文献</text>`;
  $('#donutLegend').innerHTML = entries.map(e =>
    `<div class="lg-row"><span class="dot" style="background:${e.hex}"></span>${e.name.replace('与协方差清洗', '').replace('风险平价与分散化', '风险·分散化')}<b>${e.n}</b></div>`).join('') || '<div class="lg-row">暂无数据</div>';
}

function filtersActive() {
  return state.query.trim() || state.topic !== 'all' || state.status !== 'all' || state.type !== 'all';
}

function renderToolbar() {
  const list = filtered();
  const pages = list.reduce((s, d) => s + (d.pages || 0), 0);
  $('#resultInfo').innerHTML = `<b>${list.length}</b> 篇文献 · 共 ${pages} 页` +
    (filtersActive() ? '<button class="clear-filters" id="clearFilters">清除全部筛选</button>' : '');
  const counts = { all: state.docs.length };
  for (const t of Object.keys(TYPES)) counts[t] = state.docs.filter(d => d.type === t).length;
  $('#typeChips').innerHTML = [['all', '全部类型'], ...Object.entries(TYPES)]
    .map(([key, name]) => `<button class="chip ${state.type === key ? 'active' : ''}" data-type="${key}">${name} ${counts[key] || 0}</button>`).join('');
}

function renderBulkbar() {
  const bar = $('#bulkbar');
  const n = state.selection.size;
  bar.hidden = n === 0;
  if (!n) return;
  bar.innerHTML = `
    <span class="bulk-count">已选 ${n} 篇</span>
    <button class="btn-ghost" data-bulk="read">标记已读</button>
    <button class="btn-ghost" data-bulk="reading">标记阅读中</button>
    <button class="btn-ghost" data-bulk="unread">标记待读</button>
    <button class="btn-ghost" data-bulk="fav">收藏</button>
    <button class="btn-danger" data-bulk="delete">${ICON.trash} 删除</button>
    <button class="bulk-cancel" data-bulk="select-all">全选当前结果</button>
    <button class="bulk-cancel" data-bulk="cancel">取消选择</button>`;
}

function cardHtml(d, i) {
  const tc = topicColor(d);
  const tags = (d.tags || []).slice(0, 4).map(t => `<span class="tag">${esc(t)}</span>`).join('') +
    ((d.tags || []).length > 4 ? `<span class="tag more">+${d.tags.length - 4}</span>` : '');
  const draggable = state.sort === 'manual';
  return `
  <article class="card ${state.selection.has(d.id) ? 'selected' : ''}" data-id="${esc(d.id)}" style="--tc:${tc};--i:${Math.min(i, 12)}" ${draggable ? 'draggable="true"' : ''}>
    <div class="card-top">
      <label class="check"><input type="checkbox" data-check="${esc(d.id)}" ${state.selection.has(d.id) ? 'checked' : ''} aria-label="选择"></label>
      <span class="type-badge tb-${d.type}">${TYPES[d.type] || '论文'}</span>
      <span class="card-year">${d.year || '—'}</span>
      <span class="spacer"></span>
      <button class="mini-ico read-btn" title="阅读 PDF" data-read="${esc(d.id)}">${ICON.read}</button>
      ${state.aiCache[d.id] ? `<button class="mini-ico ai-btn" title="读重排版 · 已缓存，不消耗 token" data-ai="${esc(d.id)}">${ICON.spark}</button>` : ''}
      <button class="mini-ico fav-btn ${d.favorite ? 'on' : ''}" title="收藏" data-fav="${esc(d.id)}">${d.favorite ? ICON.star : ICON.starO}</button>
    </div>
    <h3 class="card-title">${hl(d.title)}</h3>
    <div class="card-authors">${esc((d.authors || []).join(' · ') || '佚名')}</div>
    <p class="card-abstract">${esc(d.abstract || '暂无摘要，可在详情中补充。')}</p>
    <div class="card-tags">${tags}</div>
    <div class="card-foot">
      <span class="meta">${d.pages ? d.pages + ' 页' : '页数未知'} · ${fmtSize(d.size)}</span>
      <span class="status-pill st-${d.status}">${STATUS[d.status]}</span>
    </div>
  </article>`;
}

function rowHtml(d, i) {
  const tc = topicColor(d);
  const dots = (d.topics || []).map(t => `<span class="dot" style="color:${TOPICS[t]?.hex};background:${TOPICS[t]?.hex}" title="${TOPICS[t]?.name || ''}"></span>`).join('');
  const draggable = state.sort === 'manual';
  return `
  <div class="row ${state.selection.has(d.id) ? 'selected' : ''}" data-id="${esc(d.id)}" style="--tc:${tc};--i:${Math.min(i, 16)}" ${draggable ? 'draggable="true"' : ''}>
    <label class="check"><input type="checkbox" data-check="${esc(d.id)}" ${state.selection.has(d.id) ? 'checked' : ''} aria-label="选择"></label>
    <div class="row-main">
      <div class="row-title">${hl(d.title)}</div>
      <div class="row-authors">${esc((d.authors || []).join(' · ') || '佚名')} · ${esc(d.venue || '')}</div>
    </div>
    <div class="row-topics">${dots}<span class="type-badge tb-${d.type}">${TYPES[d.type] || '论文'}</span></div>
    <span class="meta col-year">${d.year || '—'}</span>
    <span class="meta col-pages">${d.pages ? d.pages + 'p' : '—'}</span>
    <span class="status-pill st-${d.status}">${STATUS[d.status]}</span>
    <span class="row-acts">
      ${state.aiCache[d.id] ? `<button class="mini-ico ai-btn" title="读重排版 · 已缓存，不消耗 token" data-ai="${esc(d.id)}">${ICON.spark}</button>` : ''}
      <button class="mini-ico fav-btn ${d.favorite ? 'on' : ''}" title="收藏" data-fav="${esc(d.id)}">${d.favorite ? ICON.star : ICON.starO}</button>
    </span>
  </div>`;
}

function renderContent() {
  const list = filtered();
  const box = $('#content');
  if (!list.length) {
    const emptyLib = state.docs.length === 0;
    box.innerHTML = `
    <div class="empty">
      <svg viewBox="0 0 64 64" width="72" height="72"><path d="M14 18c6-3 12-3 18 0v30c-6-3-12-3-18 0zM50 18c-6-3-12-3-18 0v30c6-3 12-3 18 0z" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linejoin="round"/><path d="M32 8v4M22 10l2 3M42 10l-2 3" stroke="currentColor" stroke-width="2" stroke-linecap="round"/></svg>
      <h4>${emptyLib ? '书库还是空的' : '没有匹配的文献'}</h4>
      <p>${emptyLib ? '把 PDF 拖进页面，或点右上角「导入 PDF」开始建库。' : '换个关键词，或清除筛选条件试试。'}</p>
      ${emptyLib ? `<button class="btn-gold" id="emptyUpload">${ICON.dl}<span>导入 PDF</span></button>` : '<button class="btn-ghost" id="emptyClear">清除全部筛选</button>'}
    </div>`;
    return;
  }
  if (state.layout === 'grid') {
    box.innerHTML = `<div class="grid">${list.map(cardHtml).join('')}</div>`;
  } else {
    box.innerHTML = `
    <div class="list-head"><span></span><span>标题 / 作者</span><span class="col-topics">主题 / 类型</span><span class="col-year">年份</span><span class="col-pages">页数</span><span>状态</span><span></span></div>
    <div class="list">${list.map(rowHtml).join('')}</div>`;
  }
}

/* ---------- 详情抽屉 ---------- */
function openDrawer(id) {
  state.drawerId = id;
  renderDrawer();
  $('#drawer').classList.add('open');
  $('#drawer').setAttribute('aria-hidden', 'false');
  $('#drawerScrim').classList.add('show');
}
function closeDrawer() {
  state.drawerId = null;
  $('#drawer').classList.remove('open');
  $('#drawer').setAttribute('aria-hidden', 'true');
  $('#drawerScrim').classList.remove('show');
}

function renderDrawer() {
  const d = state.docs.find(x => x.id === state.drawerId);
  if (!d) { closeDrawer(); return; }
  const tc = topicColor(d);
  const hero = `
  <div class="drawer-hero" style="--tc:${tc}">
    <button class="icon-btn drawer-close" data-act="close" aria-label="关闭">${ICON.close}</button>
    <div class="drawer-kicker">
      <span class="type-badge tb-${d.type}">${TYPES[d.type] || '论文'}</span>
      <span class="card-year">${d.year || '年份未知'}</span>
      ${(d.topics || []).map(t => `<span class="tag" style="--tc:${TOPICS[t]?.hex}">${esc(TOPICS[t]?.name || t)}</span>`).join('')}
    </div>
    <h2 class="drawer-title">${esc(d.title)}</h2>
    <div class="drawer-authors">${esc((d.authors || []).join(' · ') || '佚名')}</div>
    <div class="drawer-venue">${esc(d.venue || '')}</div>
  </div>`;

  const cm = state.aiCache[d.id];
  const analysis = state.analysis.states.get(d.id);
  const analyzing = !!analysis?.loading;
  const doiUrl = d.doi ? `https://doi.org/${enc(d.doi)}` : '';
  const sourceUrl = safeSourceUrl(d.sourceURL);
  $('#drawer').innerHTML = hero + `
  <div class="drawer-body">
    <div class="d-actions">
      <button class="btn-gold" data-act="open-pdf">${ICON.read} 阅读 PDF</button>
      <button class="btn-ai" data-act="librarian" ${analyzing ? 'disabled aria-busy="true"' : ''} title="第一层 AI文献管理员：分类归档、基本信息提取">${ICON.spark} ${analyzing ? '补全中…' : 'AI文献管理员'}</button>
      <button class="btn-ai" data-act="reflow" title="调用 AI 将全文重排为 HTML；成功后才替换旧缓存">${ICON.spark} AI重排</button>
      ${cm ? `<button class="btn-ai cached" data-act="read-reflow" title="直接阅读已重排的 HTML，不调用 AI、不消耗 token">${ICON.spark} 读重排版<i class="cache-dot"></i></button>` : ''}
      <a class="btn-ghost" href="/pdf/${enc(d.file)}?download=1" download>${ICON.dl} 下载</a>
    </div>
    ${analysis?.error ? `<div class="ai-analysis-note err" role="alert">
      <span>${esc(analysis.error)}</span>
      <button data-act="analysis-retry">重试</button>
      ${analysis.code === 'no-token' ? '<button data-act="analysis-config">配置 Token</button>' : ''}
    </div>` : ''}
    <div class="d-section">
      <h5>阅读状态</h5>
      <div class="seg">${Object.entries(STATUS).map(([k, v]) =>
        `<button data-status-set="${k}" class="${d.status === k ? 'on-' + k : ''}">${v}</button>`).join('')}</div>
    </div>
    <div class="d-section">
      <h5>收藏</h5>
      <div class="rate-row">
        <button class="btn-ghost fav-toggle ${d.favorite ? 'on' : ''}" data-act="fav">${d.favorite ? ICON.star : ICON.starO} ${d.favorite ? '已收藏' : '收藏'}</button>
      </div>
    </div>
    <div class="d-section">
      <h5>出版与文件信息</h5>
      <div class="meta-grid">
        <div class="mg"><div class="k">页数</div><div class="v">${d.pages ?? '未知'}</div></div>
        <div class="mg"><div class="k">大小</div><div class="v">${fmtSize(d.size)}</div></div>
        <div class="mg"><div class="k">添加时间</div><div class="v">${fmtDate(d.addedAt)}</div></div>
        <div class="mg wide"><div class="k">DOI</div><div class="v">${d.doi ? `<a href="${doiUrl}" target="_blank" rel="noopener noreferrer">${esc(d.doi)}</a>` : '—'}</div></div>
        <div class="mg"><div class="k">出版社</div><div class="v">${esc(d.publisher || '—')}</div></div>
        <div class="mg"><div class="k">出版日期</div><div class="v">${esc(d.publishedDate || '—')}</div></div>
        <div class="mg wide"><div class="k">来源 / 期刊 / 会议</div><div class="v">${esc(d.venue || '—')}${sourceUrl ? ` <a href="${esc(sourceUrl)}" target="_blank" rel="noopener noreferrer">官方来源 ↗</a>` : ''}</div></div>
        <div class="mg wide"><div class="k">关键词</div><div class="v">${esc((d.keywords || []).join(' · ') || '—')}</div></div>
        <div class="mg wide"><div class="k">AI 重排</div><div class="v">${cm ? `<span class="ai-cached-v">已缓存 · ${cm.chunks} 段 · ${fmtDate(cm.createdAt)} · 阅读不消耗 token</span>` : '未重排 · 点击「AI重排」生成'}</div></div>
        <div class="mg wide"><div class="k">文件名</div><div class="v">${esc(d.file)}</div></div>
      </div>
    </div>
    <div class="d-section">
      <h5>标签</h5>
      <div class="d-tags" style="--tc:${tc}">
        ${(d.tags || []).map(t => `<span class="tag">${esc(t)}<button class="tag-x" data-tag-del="${esc(t)}" title="移除标签">×</button></span>`).join('')}
        <input class="tag-input" id="tagInput" placeholder="+ 加标签，回车确认" maxlength="24">
      </div>
    </div>
    <div class="d-section">
      <div class="d-section-head">
        <h5>AI投研 · 主要内容与结论</h5>
        <button class="btn-ghost btn-xs" data-act="research" ${state.researching.has(d.id) ? 'disabled aria-busy="true"' : ''} title="第二层 AI投研：重新归纳主要内容与结论（会消耗 token）">${state.researching.has(d.id) ? '归纳中…' : '重新归纳'}</button>
      </div>
      <p class="d-abstract">${esc(d.abstractZh || d.abstract || '暂无归纳，点「重新归纳」由 AI投研生成主要内容与结论。')}</p>
    </div>
    <div class="d-section">
      <h5>我的笔记</h5>
      <textarea class="notes-area" id="notesArea" placeholder="记录阅读心得、疑问，以及与其他文献的关联…">${esc(d.notes || '')}</textarea>
      <div class="notes-hint"><span>自动保存</span><span class="saved" id="notesSaved"></span></div>
    </div>
    <div class="d-danger">
      <button class="btn-danger" data-act="delete">${ICON.trash} 删除此文献</button>
    </div>
  </div>`;
}

/* ---------- 第一层：AI文献管理员（分类 / 归档 / 基本信息提取） ---------- */
async function analyzeDocument(id, { automatic = false } = {}) {
  const existing = state.analysis.states.get(id);
  if (existing?.loading || !state.docs.some(d => d.id === id)) return;
  const status = { loading: true, error: '', code: '' };
  state.analysis.states.set(id, status);
  if (state.drawerId === id) renderDrawer();
  try {
    const cfg = await api('GET', '/api/ai/config');
    if (!cfg.hasToken) {
      if (automatic) return;
      status.error = '尚未配置 DeepSeek Token，配置后即可自动补全文献信息。';
      status.code = 'no-token';
      openAiSettings(true, true);
      return;
    }
    const { doc, changed } = await api('POST', `/api/ai/analyze?id=${enc(id)}`);
    const index = state.docs.findIndex(d => d.id === id);
    if (index < 0 || !doc) return;
    state.docs[index] = doc;
    render();
    if (state.drawerId === id) renderDrawer();
    if (!automatic) toast(changed ? `AI文献管理员已补全 ${changed} 项信息` : 'AI 检查完成，已有信息保持不变');
  } catch (err) {
    status.error = err.message || 'AI 元数据补全失败';
    if (automatic) toast(`文献已导入，AI 自动补全失败：${status.error}`, { type: 'danger', duration: 7000 });
  } finally {
    status.loading = false;
    if (state.drawerId === id) renderDrawer();
  }
}

/* ---------- 第二层：AI投研（摘要、主要内容与结论归纳） ---------- */
async function researchDocument(id) {
  if (state.researching.has(id)) return;
  state.researching.add(id);
  if (state.drawerId === id) renderDrawer();
  try {
    const cfg = await api('GET', '/api/ai/config');
    if (!cfg.hasToken) {
      openAiSettings(true, true);
      toast('请先配置 DeepSeek Token', { type: 'danger' });
      return;
    }
    const { doc } = await api('POST', `/api/ai/research?id=${enc(id)}`);
    const index = state.docs.findIndex(d => d.id === id);
    if (index < 0 || !doc) return;
    state.docs[index] = doc;
    render();
    if (state.drawerId === id) renderDrawer();
    toast('AI投研已完成：主要内容与核心结论已更新');
  } catch (err) {
    toast(`AI投研归纳失败：${err.message}`, { type: 'danger', duration: 7000 });
  } finally {
    state.researching.delete(id);
    if (state.drawerId === id) renderDrawer();
  }
}

/* ---------- 删除 / 恢复 ---------- */
async function deleteDocs(ids) {
  const removed = state.docs.filter(d => ids.includes(d.id));
  state.docs = state.docs.filter(d => !ids.includes(d.id));
  ids.forEach(id => state.selection.delete(id));
  if (ids.includes(state.drawerId)) closeDrawer();
  render();
  try {
    if (ids.length === 1) await api('DELETE', `/api/docs/${enc(ids[0])}`);
    else await api('POST', '/api/bulk', { ids, action: 'delete' });
    toast(`已删除 ${removed.length} 篇文献（文件已移入回收站）`, {
      type: 'danger',
      action: {
        label: '撤销',
        fn: async () => {
          try {
            for (const id of ids) await api('POST', `/api/docs/${enc(id)}/restore`);
            await load();
            toast('已恢复删除的文献');
          } catch (err) { toast(`恢复失败：${err.message}`, { type: 'danger' }); }
        },
      },
    });
  } catch (err) {
    state.docs.push(...removed);
    render();
    toast(`删除失败：${err.message}`, { type: 'danger' });
  }
}

/* ---------- PDF 阅读 ---------- */
function openPdf(d) {
  state.pdfId = d.id;
  $('#pdfTitle').textContent = d.title;
  const cm = state.aiCache[d.id];
  $('#pdfAiBtn').innerHTML = `${ICON.spark} ${cm ? '读重排版' : 'AI重排'}`;
  $('#pdfAiBtn').title = cm ? '直接阅读已重排的 HTML，不调用 AI、不消耗 token' : '用 AI 把全文重排为 HTML 阅读';
  $('#pdfAiBtn').classList.toggle('cached', !!cm);
  const url = `/pdf/${enc(d.file)}`;
  $('#pdfExternal').href = url;
  $('#pdfDownload').href = url + '?download=1';
  $('#pdfDownload').setAttribute('download', d.file);
  $('#pdfFrame').src = url + '#view=FitH';
  $('#pdfModal').hidden = false;
  document.body.style.overflow = 'hidden';
}
function closePdf() {
  $('#pdfModal').hidden = true;
  $('#pdfFrame').src = 'about:blank';
  state.pdfId = null;
  document.body.style.overflow = '';
}

/* ---------- AI 重排阅读 ---------- */
const AI_FS = ['紧凑', '标准', '宏大'];
const AI_PROGRESS_PREFIX = 'aiReadProgress:';
function aiPrefs() {
  const defaults = { fs: 1, wide: false, dark: true };
  try {
    const saved = JSON.parse(localStorage.getItem('aiReaderPrefs') || '{}');
    const prefs = {
      fs: Number.isInteger(saved.fs) ? Math.max(0, Math.min(2, saved.fs)) : defaults.fs,
      wide: !!saved.wide,
      dark: typeof saved.dark === 'boolean' ? saved.dark : defaults.dark,
    };
    return prefs;
  } catch { return { ...defaults }; }
}
function applyAiPrefs() {
  const p = aiPrefs();
  const m = $('#aiModal');
  m.classList.toggle('theme-dark', p.dark);
  m.classList.toggle('theme-light', !p.dark);
  m.classList.toggle('wide', p.wide);
  setAiHeadOff(state.ai.headOff);
  m.classList.remove('fs-0', 'fs-1', 'fs-2');
  m.classList.add('fs-' + p.fs);
  $('#aiFontVal').textContent = AI_FS[p.fs];
  $('#aiFontDown').disabled = p.fs === 0;
  $('#aiFontUp').disabled = p.fs === 2;
  $('#aiWidth').classList.toggle('on', p.wide);
  $('#aiTheme').classList.toggle('on', p.dark);
  $('#aiTheme').textContent = p.dark ? '夜间' : '日间';
}
function setAiPrefs(patch) {
  try { localStorage.setItem('aiReaderPrefs', JSON.stringify({ ...aiPrefs(), ...patch })); } catch {}
  applyAiPrefs();
}
function setAiHeadOff(off) {
  state.ai.headOff = !!off;
  $('#aiModal').classList.toggle('head-off', state.ai.headOff);
  $('#aiHeadwrap').inert = state.ai.headOff;
  $('#aiFloatbar').inert = !state.ai.headOff;
  $('#aiHeadHide').setAttribute('aria-expanded', String(!state.ai.headOff));
}
function noteAiUserScroll(dy) {
  state.ai.programmaticTop = null;
  state.ai.userScroll = { dy, at: performance.now() };
  if (Math.abs(dy) > 0.5) setAiHeadOff(dy > 0);
}
function aiProgressKey() {
  const { id, meta } = state.ai;
  if (!id || !meta) return null;
  return `${AI_PROGRESS_PREFIX}${id}:${meta.v ?? 'legacy'}:${meta.createdAt ?? 'unknown'}`;
}
function aiScrollMetrics() {
  const scroll = $('#aiScroll');
  const max = Math.max(0, scroll.scrollHeight - scroll.clientHeight);
  return { scroll, max, progress: max > 0 ? Math.max(0, Math.min(1, scroll.scrollTop / max)) : 0 };
}
function updateAiProgressBar() {
  const { scroll, max, progress } = aiScrollMetrics();
  $('#aiReadFill').style.width = (max > 0 ? progress * 100 : 0) + '%';
  state.ai.follow = scroll.scrollTop + scroll.clientHeight >= scroll.scrollHeight - 140;
}
function saveAiProgress() {
  clearTimeout(state.ai.progressTimer);
  state.ai.progressTimer = null;
  if (!state.ai.readyToSave || !state.ai.cached || state.ai.generating) return;
  const key = aiProgressKey();
  if (!key) return;
  const { progress } = aiScrollMetrics();
  try {
    localStorage.setItem(key, JSON.stringify({ progress: Number(progress.toFixed(6)), savedAt: Date.now() }));
    const prefix = `${AI_PROGRESS_PREFIX}${state.ai.id}:`;
    for (let i = localStorage.length - 1; i >= 0; i--) {
      const name = localStorage.key(i);
      if (name && name.startsWith(prefix) && name !== key) localStorage.removeItem(name);
    }
    state.ai.progressKey = key;
  } catch {}
}
function scheduleAiProgressSave() {
  if (state.ai.progressTimer) return;
  state.ai.progressTimer = setTimeout(saveAiProgress, 250);
}
function restoreAiProgress(session) {
  state.ai.readyToSave = false;
  state.ai.userScroll = null;
  const key = aiProgressKey();
  let progress = 0;
  try {
    const saved = JSON.parse(localStorage.getItem(key) || 'null');
    if (Number.isFinite(saved?.progress)) progress = Math.max(0, Math.min(1, saved.progress));
  } catch {}
  const { scroll, max } = aiScrollMetrics();
  scroll.scrollTop = progress * max;
  state.ai.programmaticTop = scroll.scrollTop;
  state.ai.progressKey = key;
  updateAiProgressBar();
  requestAnimationFrame(() => requestAnimationFrame(() => {
    if (state.ai.session !== session || !state.ai.cached) return;
    state.ai.readyToSave = true;
  }));
}

function aiLeadHtml(d) {
  return `<header class="ai-lead">
    <div class="ai-lead-kicker">AI REFLOW · ${esc(TYPES[d.type] || '论文')} · 重排阅读版</div>
    <h1>${esc(d.title)}</h1>
    <div class="ai-lead-authors">${esc((d.authors || []).join(' · ') || '佚名')}${d.year ? ` · ${d.year}` : ''}</div>
    ${d.venue ? `<div class="ai-lead-venue">${esc(d.venue)}</div>` : ''}
    ${d.abstractZh || d.abstract ? `<div class="ai-lead-abstract"><b>馆藏摘要</b>${esc(d.abstractZh || d.abstract)}</div>` : ''}
  </header>`;
}

function setAiStep(n, cls) { $('#aiStep' + n).className = 'ai-step' + (cls ? ' ' + cls : ''); }
function setAiActions(on) {
  $('#aiRegen').disabled = !on;
  $('#aiDownload').disabled = !on;
}
function stopAiStream() {
  if (state.ai.es) { state.ai.es.close(); state.ai.es = null; }
}
function renderAiBadges() {
  const m = state.ai.meta;
  const b = [`<span class="ai-badge model">${esc(m?.model || 'deepseek-flash')}</span>`];
  if (m) b.push(`<span class="ai-badge">${m.chunks} 段</span>`, `<span class="ai-badge">${fmtDate(m.createdAt)}</span>`);
  if (m) b.push(m.v >= 2 ? '<span class="ai-badge engine">KaTeX 公式</span>' : '<span class="ai-badge warn">旧版排版 · 建议重新生成</span>');
  if (state.ai.cached && !state.ai.generating) b.push('<span class="ai-badge cached">已缓存</span>');
  if (m?.truncated) b.push('<span class="ai-badge warn">正文过长已截断</span>');
  $('#aiBadges').innerHTML = b.join('');
}
function scrollAiProgrammatically(top) {
  const scroll = $('#aiScroll');
  state.ai.userScroll = null;
  scroll.scrollTop = top;
  state.ai.programmaticTop = scroll.scrollTop;
  updateAiProgressBar();
}
function appendAiHtml(html, animate) {
  const scroll = $('#aiScroll');
  const follow = state.ai.follow && scroll.scrollTop + scroll.clientHeight >= scroll.scrollHeight - 140;
  const div = document.createElement('div');
  div.className = 'ai-chunk' + (animate ? ' in' : '');
  div.innerHTML = html;
  renderMathIn(div);
  $('#aiPaper').appendChild(div);
  if (follow) scrollAiProgrammatically(scroll.scrollHeight);
}

/* ---------- 公式修补：AI 偶尔把方程组写成 KaTeX 渲染不了的形式 ---------- */
function flFixMathText(s) {
  s = s.replace(/\\(begin|end)\{(?:align|align\*|alignat|alignedat|gather|gathered|eqnarray|eqnarray\*|split|multline|multline\*|flalign|flalign\*)\}/g,
    (m, kind) => '\\' + kind + '{aligned}');
  s = s.replace(/\\begin\{equation\*?\}/g, '\\[').replace(/\\end\{equation\*?\}/g, '\\]');
  s = s.replace(/\\\\\s*\\end\{aligned\}/g, '\\end{aligned}');
  s = s.replace(/\\\(([\s\S]*?)\\\)/g,
    (m, inner) => inner.indexOf('\\begin{aligned}') >= 0 ? '\\[' + inner + '\\]' : m);
  if (s.indexOf('\\begin{aligned}') >= 0 && s.indexOf('\\[') < 0 && s.indexOf('$$') < 0) {
    s = s.replace(/(\\begin\{aligned\}[\s\S]*?\\end\{aligned\})/g, '\\[$1\\]');
  }
  return s;
}

function flNormalizeMath(root) {
  if (!root || !root.ownerDocument) return;
  const walker = root.ownerDocument.createTreeWalker(root, NodeFilter.SHOW_TEXT, null, false);
  const nodes = [];
  let n;
  while ((n = walker.nextNode())) {
    const p = n.parentElement;
    if (p && p.closest && p.closest('.katex')) continue;
    if (n.nodeValue.indexOf('\\begin') >= 0 || n.nodeValue.indexOf('\\(') >= 0) nodes.push(n);
  }
  for (const node of nodes) {
    const fixed = flFixMathText(node.nodeValue);
    if (fixed !== node.nodeValue) node.nodeValue = fixed;
  }
}

function flFitMath(root) {
  const list = root.querySelectorAll ? root.querySelectorAll('.katex-display') : [];
  for (const box of list) {
    const k = box.querySelector('.katex');
    if (!k) continue;
    k.style.zoom = '';
    box.style.overflowX = 'auto';
    if (box.scrollWidth - box.clientWidth > 6) {
      const ratio = box.clientWidth / box.scrollWidth;
      if (ratio >= 0.62) { k.style.zoom = ratio; box.style.overflowX = 'hidden'; }
    }
  }
}

function renderMathIn(el) {
  if (!window.renderMathInElement) return;
  try {
    flNormalizeMath(el);
    renderMathInElement(el, {
      delimiters: [
        { left: '\\[', right: '\\]', display: true },
        { left: '\\(', right: '\\)', display: false },
        { left: '$$', right: '$$', display: true },
      ],
      throwOnError: false, errorColor: '#ff8f8f', strict: false, trust: false,
    });
    flFitMath(el);
    if (document.fonts && document.fonts.ready && document.fonts.ready.then) {
      document.fonts.ready.then(() => flFitMath(el), () => {});
    }
  } catch {}
}

async function applyFigures() {
  const id = state.ai.id;
  const d = state.docs.find(x => x.id === id);
  const meta = state.ai.meta;
  const figs = meta?.figs || {};
  const version = enc(meta?.createdAt ?? meta?.v ?? 'legacy');
  const pending = [];
  for (const fig of document.querySelectorAll('#aiPaper figure.ai-figure[data-page]')) {
    if (fig.dataset.figDone) continue;
    fig.dataset.figDone = '1';
    const page = +fig.dataset.page;
    const imgs = figs[page] || [];
    if (imgs.length) {
      const wrap = document.createElement('div');
      wrap.className = 'fig-imgs';
      wrap.innerHTML = imgs.map(f => `<img src="/ai-figs/${enc(id)}/${enc(f.name)}?v=${version}" alt="原文第 ${page} 页图版" width="${Math.max(1, Math.round(+f.w || 0))}" height="${Math.max(1, Math.round(+f.h || 0))}" loading="eager" decoding="async">`).join('');
      fig.prepend(wrap);
      for (const img of wrap.querySelectorAll('img')) {
        pending.push(img.decode ? img.decode().catch(() => {}) : new Promise(resolve => {
          if (img.complete) resolve();
          else { img.addEventListener('load', resolve, { once: true }); img.addEventListener('error', resolve, { once: true }); }
        }));
      }
    }
    if (d) {
      const a = document.createElement('a');
      a.className = 'fig-src';
      a.href = `/pdf/${enc(d.file)}#page=${page}`;
      a.target = '_blank';
      a.rel = 'noopener';
      a.textContent = `查看原文第 ${page} 页 ↗`;
      fig.appendChild(a);
    }
  }
  await Promise.all(pending);
}

async function openAi(d, { reformat = false } = {}) {
  saveAiProgress();
  stopAiStream();
  const session = ++state.ai.session;
  state.ai.id = d.id;
  state.ai.generating = false;
  state.ai.cached = false;
  state.ai.meta = null;
  state.ai.follow = true;
  state.ai.headOff = false;
  state.ai.readyToSave = false;
  state.ai.progressKey = null;
  state.ai.userScroll = null;
  state.ai.touchY = null;
  state.ai.programmaticTop = null;
  clearTimeout(state.ai.progressTimer);
  state.ai.progressTimer = null;
  $('#aiTitle').textContent = d.title;
  $('#aiModal').hidden = false;
  document.body.style.overflow = 'hidden';
  applyAiPrefs();
  $('#aiPaper').innerHTML = aiLeadHtml(d);
  $('#aiState').hidden = true;
  $('#aiState').innerHTML = '';
  $('#aiProgress').hidden = true;
  scrollAiProgrammatically(0);
  $('#aiBadges').innerHTML = '<span class="ai-badge live"><i class="spin"></i>检查缓存</span>';
  setAiActions(false);
  try {
    const st = await api('GET', `/api/ai/state?id=${enc(d.id)}`);
    if (state.ai.session !== session) return;
    if (st.cached && !state.aiCache[d.id]) { state.aiCache[d.id] = st.meta; render(); }
    if (!st.cached && state.aiCache[d.id]) { delete state.aiCache[d.id]; render(); }
    if (st.cached && !reformat) {
      const c = await api('GET', `/api/ai/cache?id=${enc(d.id)}`);
      if (state.ai.session !== session) return;
      state.ai.meta = c.meta;
      state.ai.cached = true;
      state.ai.follow = false;
      appendAiHtml(c.html, false);
      await applyFigures();
      if (document.fonts?.ready) await document.fonts.ready;
      if (state.ai.session !== session) return;
      renderAiBadges();
      setAiActions(true);
      restoreAiProgress(session);
    } else {
      startReformat();
    }
  } catch (err) {
    if (state.ai.session === session) aiFail(err.message);
  }
}

function startReformat() {
  saveAiProgress();
  const id = state.ai.id;
  if (!id) return;
  const session = ++state.ai.session;
  stopAiStream();
  const d = state.docs.find(x => x.id === id);
  state.ai.generating = true;
  state.ai.cached = false;
  state.ai.meta = null;
  state.ai.follow = true;
  state.ai.readyToSave = false;
  state.ai.progressKey = null;
  state.ai.userScroll = null;
  state.ai.touchY = null;
  clearTimeout(state.ai.progressTimer);
  state.ai.progressTimer = null;
  $('#aiPaper').innerHTML = aiLeadHtml(d || { title: id });
  $('#aiState').hidden = true;
  $('#aiProgress').hidden = false;
  scrollAiProgrammatically(0);
  setAiStep(1, 'active'); setAiStep(2, ''); setAiStep(3, '');
  $('#aiChunkInfo').textContent = '';
  $('#aiBar').style.width = '0%';
  $('#aiNote').textContent = '正在提取 PDF 全文…';
  $('#aiBadges').innerHTML = '<span class="ai-badge live"><i class="spin"></i>重排中</span>';
  setAiActions(false);
  api('GET', '/api/ai/config').then(c => { if (state.ai.session === session) state.ai.model = c.model; }).catch(() => {});
  const es = new EventSource(`/api/ai/reformat?id=${enc(id)}`);
  state.ai.es = es;
  es.onmessage = ev => {
    if (state.ai.session !== session || state.ai.id !== id) { es.close(); return; }
    let m;
    try { m = JSON.parse(ev.data); } catch { return; }
    if (m.type === 'start') {
      state.ai.total = m.total;
      setAiStep(1, 'done'); setAiStep(2, 'active');
      $('#aiNote').textContent = `${m.pages} 页 · 约 ${Math.round(m.chars / 1000)}k 字符 · 分 ${m.total} 段重排` + (m.truncated ? '（正文过长，仅重排前若干段）' : '');
    } else if (m.type === 'chunk') {
      appendAiHtml(m.html, true);
    } else if (m.type === 'progress') {
      $('#aiChunkInfo').textContent = `${m.done}/${m.total}`;
      $('#aiBar').style.width = Math.round(m.done / m.total * 100) + '%';
      $('#aiNote').textContent = m.done < m.total
        ? `正在重排第 ${Math.min(m.done + 1, m.total)}/${m.total} 段 · ${state.ai.model || 'deepseek-flash'}`
        : '正在合并排版…';
    } else if (m.type === 'done') {
      state.ai.meta = m.meta;
      state.ai.cached = true;
      state.ai.generating = false;
      state.aiCache[id] = m.meta;
      render();
      setAiStep(2, 'done'); setAiStep(3, 'done');
      $('#aiBar').style.width = '100%';
      $('#aiNote').textContent = '重排完成，已存入本地缓存';
      setTimeout(() => { if (state.ai.session === session && !state.ai.generating) $('#aiProgress').hidden = true; }, 1100);
      renderAiBadges();
      setAiActions(true);
      applyFigures().then(() => {
        if (state.ai.session !== session) return;
        if (state.ai.follow) scrollAiProgrammatically($('#aiScroll').scrollHeight);
        state.ai.readyToSave = true;
      }).catch(() => { if (state.ai.session === session) state.ai.readyToSave = true; });
      stopAiStream();
      toast(`AI 重排完成 · ${m.meta.chunks} 段已排版`);
    } else if (m.type === 'error') {
      stopAiStream();
      state.ai.generating = false;
      aiFail(m.message, m.code);
    }
  };
  es.onerror = () => {
    if (state.ai.session === session && state.ai.es === es && state.ai.generating) {
      stopAiStream();
      state.ai.generating = false;
      aiFail('与重排服务的连接中断，请重试');
    }
  };
}

function aiFail(message, code) {
  $('#aiProgress').hidden = true;
  $('#aiBadges').innerHTML = '<span class="ai-badge err">重排失败</span>';
  setAiActions(false);
  const e = $('#aiState');
  e.hidden = false;
  e.innerHTML = `<div class="ai-err-card">
    <div class="ai-err-ico">${ICON.spark}</div>
    <h4>${code === 'no-token' ? '尚未配置 DeepSeek Token' : 'AI 重排中断'}</h4>
    <p>${esc(message || '未知错误')}</p>
    <div class="ai-err-actions">
      ${code === 'no-token'
        ? '<button class="btn-gold" id="aiErrConfig">配置 Token</button>'
        : '<button class="btn-gold" id="aiErrRetry">重试</button>'}
      <button class="btn-ghost" id="aiErrPdf">改读 PDF 原文</button>
    </div>
  </div>`;
}

function closeAi() {
  saveAiProgress();
  stopAiStream();
  state.ai.session++;
  state.ai.generating = false;
  state.ai.id = null;
  state.ai.readyToSave = false;
  state.ai.progressKey = null;
  state.ai.userScroll = null;
  state.ai.touchY = null;
  $('#aiModal').hidden = true;
  if ($('#pdfModal').hidden) document.body.style.overflow = '';
}

async function regenAi() {
  const id = state.ai.id;
  if (!id || state.ai.generating) return;
  startReformat();
}

const AI_EXPORT_CSS = `
body{margin:0;background:#efe9db;color:#33291d;font-family:"Palatino Linotype",Palatino,Georgia,"Songti SC",serif;line-height:1.95}
article{max-width:760px;margin:0 auto;padding:48px 26px 90px;font-size:16px}
.ai-lead{margin-bottom:34px;padding-bottom:26px;border-bottom:1px solid rgba(90,70,30,.3)}
.ai-lead-kicker{font-family:Menlo,Consolas,monospace;font-size:11px;letter-spacing:.22em;color:#0e7c86;margin-bottom:12px}
.ai-lead h1{font-size:27px;line-height:1.4;color:#241c10;margin:0 0 10px}
.ai-lead-authors{font-size:13.5px;color:#4c4439}
.ai-lead-venue{font-size:12.5px;color:#6b5f45;font-style:italic;margin-top:2px}
.ai-lead-abstract{margin-top:16px;padding:14px 16px;border-left:3px solid #9a6b1f;background:rgba(154,107,31,.1);border-radius:0 10px 10px 0;font-family:-apple-system,"PingFang SC",sans-serif;font-size:13px;line-height:1.8;color:#4c4439}
.ai-lead-abstract b{display:block;font-size:11px;letter-spacing:.18em;color:#9a6b1f;margin-bottom:6px}
h1,h2,h3,h4{color:#241c10;line-height:1.45;margin:1.6em 0 .7em}
h2{font-size:1.35em;padding-bottom:.35em;border-bottom:1px solid rgba(90,70,30,.25)}
h3{font-size:1.12em;color:#9a6b1f}
h4{font-size:1em;color:#0e7c86}
p{margin:0 0 1em}
ul,ol{margin:0 0 1em 1.4em}
li{margin-bottom:.35em}
a{color:#1d5fbf}
blockquote{margin:0 0 1em;padding:10px 16px;border-left:3px solid #7a5cc4;background:rgba(122,92,196,.08);border-radius:0 10px 10px 0;color:#4c4439}
.formula,pre{font-family:Menlo,Consolas,monospace;font-size:.86em;line-height:1.8;margin:0 0 1em;padding:12px 16px;border-radius:10px;background:rgba(14,124,134,.06);border:1px solid rgba(14,124,134,.3);color:#0b6470;overflow-x:auto;white-space:pre-wrap;word-break:break-word}
code{font-family:Menlo,Consolas,monospace;font-size:.88em;color:#0b6470;background:rgba(14,124,134,.1);padding:1px 5px;border-radius:5px}
pre code{background:none;padding:0}
table{width:100%;border-collapse:collapse;margin:0 0 1.2em;font-family:-apple-system,"PingFang SC",sans-serif;font-size:.82em;line-height:1.6}
th,td{border:1px solid rgba(90,70,30,.3);padding:7px 10px;text-align:left;vertical-align:top}
th{background:rgba(154,107,31,.14);color:#7a5310}
tr:nth-child(even) td{background:rgba(90,70,30,.05)}
hr{border:0;border-top:1px dashed rgba(90,70,30,.3);margin:2em 0}
sup,sub{font-size:.7em}
.katex{font-size:1.06em}
.katex-display{margin:1.1em 0;max-width:100%;overflow-x:auto;overflow-y:hidden;padding:2px 0;-webkit-overflow-scrolling:touch}
.ai-figure{margin:1.4em 0;padding:14px 16px;border:1px solid rgba(14,124,134,.3);border-radius:12px;background:rgba(14,124,134,.06)}
.fig-imgs{display:flex;flex-direction:column;gap:10px;margin-bottom:12px}
.fig-imgs img{max-width:100%;height:auto;border-radius:8px;background:#fff;padding:6px;border:1px solid rgba(90,70,30,.25)}
.ai-figure figcaption{font-family:-apple-system,"PingFang SC",sans-serif;font-weight:600;font-size:12.5px;color:#0e7c86;margin-bottom:6px}
.fig-desc{font-family:-apple-system,"PingFang SC",sans-serif;font-size:13px;line-height:1.8;color:#6b5f45;margin:0 0 8px}
.fig-src{font-family:Menlo,Consolas,monospace;font-size:11.5px;color:#9a6b1f;border-bottom:1px dashed rgba(154,107,31,.5)}
.katex .tag{border:1px solid rgba(154,107,31,.5);background:rgba(154,107,31,.08);padding:2px 9px;border-radius:999px;font-family:Menlo,Consolas,monospace;font-size:11px;color:#9a6b1f}
`;
function downloadAiHtml() {
  const d = state.docs.find(x => x.id === state.ai.id);
  const body = $('#aiPaper').innerHTML
    .replace(/(src|href)="\/(ai-figs|pdf)\//g, `$1="${location.origin}/$2/`);
  if (!body.trim() || state.ai.generating) return;
  const doc = `<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${esc(d?.title || 'AI 重排')} · AI 重排阅读版</title><link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/katex@0.16.22/dist/katex.min.css"><style>${AI_EXPORT_CSS}</style></head><body><article>${body}</article></body></html>`;
  const blob = new Blob([doc], { type: 'text/html;charset=utf-8' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = (d?.title || 'paper').replace(/[\/\\:*?"<>|]/g, '_') + '-AI重排.html';
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 4000);
  toast('已导出可独立阅读的 HTML 文件');
}

async function openAiSettings(pending = false, forAnalysis = false) {
  state.ai.pendingConfig = pending && !forAnalysis;
  state.analysis.pendingConfig = pending && forAnalysis;
  try {
    const c = await api('GET', '/api/ai/config');
    $('#aiTokenInput').value = '';
    $('#aiTokenInput').placeholder = c.hasToken ? `已配置 ${c.masked} · 留空保持不变` : 'sk-…';
    $('#aiBaseInput').value = c.baseUrl;
    $('#aiModelInput').value = c.model;
    $('#aiSetHint').textContent = c.hasToken
      ? `当前 token 来源：${c.source === 'env' ? '环境变量 DEEPSEEK_API_KEY' : '本机配置文件'}`
      : '尚未配置 token；也可设置环境变量 DEEPSEEK_API_KEY 后重启服务';
    $('#aiSetHint').className = 'ai-set-hint' + (c.hasToken ? ' ok' : '');
  } catch (err) {
    $('#aiSetHint').textContent = err.message;
    $('#aiSetHint').className = 'ai-set-hint';
  }
  $('#aiSetModal').hidden = false;
  setTimeout(() => $('#aiTokenInput').focus(), 60);
}
async function saveAiSettings() {
  const body = {
    baseUrl: $('#aiBaseInput').value.trim(),
    model: $('#aiModelInput').value.trim(),
  };
  const token = $('#aiTokenInput').value.trim();
  if (token) body.token = token;
  try {
    const r = await api('POST', '/api/ai/config', body);
    $('#aiSetModal').hidden = true;
    toast(r.hasToken ? 'AI 设置已保存' : '已保存（仍无可用 token）', { type: r.hasToken ? 'success' : 'danger' });
    if (state.ai.pendingConfig && state.ai.id && !state.ai.generating) startReformat();
    const analysisId = state.drawerId;
    const retryAnalysis = state.analysis.pendingConfig && analysisId;
    state.ai.pendingConfig = false;
    state.analysis.pendingConfig = false;
    if (retryAnalysis) analyzeDocument(analysisId);
  } catch (err) { toast(err.message, { type: 'danger' }); }
}

/* ---------- 上传 ---------- */
async function uploadFiles(files) {
  const pdfs = [...files].filter(f => /\.pdf$/i.test(f.name));
  if (!pdfs.length) { toast('请选择 PDF 文件', { type: 'danger' }); return; }
  for (const f of pdfs) {
    toast(`正在导入「${f.name}」…`, { type: 'info', duration: 30000 });
    try {
      const res = await fetch(`/api/upload?name=${enc(f.name)}`, { method: 'POST', body: f });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) throw new Error(data.error || `导入失败 (${res.status})`);
      state.docs.unshift(data.doc);
      render();
      toast(`已导入「${data.doc.title}」，可在详情中完善信息`);
      openDrawer(data.doc.id);
      void analyzeDocument(data.doc.id, { automatic: true });
    } catch (err) {
      toast(err.message, { type: 'danger' });
    }
  }
}

/* ---------- 视图 ---------- */
function currentViewState() {
  return { query: state.query, topic: state.topic, status: state.status, type: state.type, sort: state.sort, layout: state.layout };
}
function applyView(v) {
  Object.assign(state, {
    query: v.state.query || '', topic: v.state.topic || 'all', status: v.state.status || 'all',
    type: v.state.type || 'all', sort: v.state.sort || 'manual', layout: v.state.layout || 'grid',
    activeViewId: v.id,
  });
  syncControls();
  render();
}
function syncControls() {
  $('#searchInput').value = state.query;
  $('#sortSelect').value = state.sort;
  document.querySelectorAll('.layout-toggle button').forEach(b => b.classList.toggle('active', b.dataset.layout === state.layout));
}
function clearFilters() {
  Object.assign(state, { query: '', topic: 'all', status: 'all', type: 'all', activeViewId: null });
  syncControls();
  render();
}

/* ---------- 事件绑定 ---------- */
function bind() {
  // 搜索
  let searchTimer;
  $('#searchInput').addEventListener('input', e => {
    clearTimeout(searchTimer);
    searchTimer = setTimeout(() => {
      state.query = e.target.value;
      state.activeViewId = null;
      render();
    }, 140);
  });

  // 排序 / 布局
  $('#sortSelect').addEventListener('change', e => { state.sort = e.target.value; state.activeViewId = null; render(); });
  document.querySelectorAll('.layout-toggle button').forEach(b =>
    b.addEventListener('click', () => { state.layout = b.dataset.layout; state.activeViewId = null; syncControls(); render(); }));

  // 侧栏
  $('#sidebar').addEventListener('click', e => {
    const st = e.target.closest('[data-status]');
    if (st) { state.status = st.dataset.status; state.activeViewId = null; closeMobileSide(); render(); return; }
    const tp = e.target.closest('[data-topic]');
    if (tp) { state.topic = tp.dataset.topic; state.activeViewId = null; closeMobileSide(); render(); return; }
    const del = e.target.closest('[data-delview]');
    if (del) {
      const v = state.views.find(x => x.id === del.dataset.delview);
      state.views = state.views.filter(x => x.id !== v.id);
      if (state.activeViewId === v.id) state.activeViewId = null;
      renderSidebar();
      api('DELETE', `/api/views/${v.id}`).catch(() => {});
      toast(`已删除视图「${v.name}」`, {
        type: 'danger',
        action: {
          label: '撤销',
          fn: async () => {
            const { view } = await api('POST', '/api/views', { name: v.name, state: v.state });
            state.views.push(view); renderSidebar();
          },
        },
      });
      return;
    }
    const vi = e.target.closest('[data-view]');
    if (vi) {
      const v = state.views.find(x => x.id === vi.dataset.view);
      if (v) { applyView(v); closeMobileSide(); }
      return;
    }
    if (e.target.closest('#saveViewBtn')) {
      $('#viewNameInput').value = '';
      $('#viewModal').hidden = false;
      setTimeout(() => $('#viewNameInput').focus(), 60);
    }
  });

  // 保存视图弹窗
  $('#viewCancel').addEventListener('click', () => { $('#viewModal').hidden = true; });
  $('#viewModal').addEventListener('click', e => { if (e.target === $('#viewModal')) $('#viewModal').hidden = true; });
  const saveView = async () => {
    const name = $('#viewNameInput').value.trim() || '未命名视图';
    try {
      const { view } = await api('POST', '/api/views', { name, state: currentViewState() });
      state.views.push(view);
      state.activeViewId = view.id;
      $('#viewModal').hidden = true;
      renderSidebar();
      toast(`视图「${name}」已保存`);
    } catch (err) { toast(err.message, { type: 'danger' }); }
  };
  $('#viewSave').addEventListener('click', saveView);
  $('#viewNameInput').addEventListener('keydown', e => { if (e.key === 'Enter') saveView(); });

  // 工具栏
  $('#typeChips').addEventListener('click', e => {
    const c = e.target.closest('[data-type]');
    if (c) { state.type = c.dataset.type; state.activeViewId = null; render(); }
  });
  $('#resultInfo').addEventListener('click', e => { if (e.target.closest('#clearFilters')) clearFilters(); });

  // 批量操作
  $('#bulkbar').addEventListener('click', async e => {
    const b = e.target.closest('[data-bulk]');
    if (!b) return;
    const ids = [...state.selection];
    const act = b.dataset.bulk;
    if (act === 'cancel') { state.selection.clear(); render(); return; }
    if (act === 'select-all') { filtered().forEach(d => state.selection.add(d.id)); render(); return; }
    if (act === 'delete') { deleteDocs(ids); return; }
    const patch = act === 'fav' ? { favorite: true } : { status: act };
    const prev = new Map(ids.map(id => {
      const d = state.docs.find(x => x.id === id);
      return [id, Object.fromEntries(Object.keys(patch).map(k => [k, d[k]]))];
    }));
    ids.forEach(id => Object.assign(state.docs.find(x => x.id === id), patch));
    render();
    try {
      await api('POST', '/api/bulk', { ids, patch });
      toast(`已更新 ${ids.length} 篇文献`);
    } catch (err) {
      ids.forEach(id => Object.assign(state.docs.find(x => x.id === id), prev.get(id)));
      render();
      toast(`操作失败：${err.message}`, { type: 'danger' });
    }
  });

  // 内容区：点击 / 选择
  const content = $('#content');
  content.addEventListener('change', e => {
    const cb = e.target.closest('[data-check]');
    if (!cb) return;
    const id = cb.dataset.check;
    cb.checked ? state.selection.add(id) : state.selection.delete(id);
    renderBulkbar();
    cb.closest('[data-id]')?.classList.toggle('selected', cb.checked);
  });
  content.addEventListener('click', e => {
    if (e.target.closest('#emptyUpload')) { $('#fileInput').click(); return; }
    if (e.target.closest('#emptyClear')) { clearFilters(); return; }
    if (e.target.closest('.check')) return;
    const fav = e.target.closest('[data-fav]');
    if (fav) {
      const d = state.docs.find(x => x.id === fav.dataset.fav);
      patchDoc(d.id, { favorite: !d.favorite });
      if (state.drawerId === d.id) renderDrawer();
      return;
    }
    const read = e.target.closest('[data-read]');
    if (read) { openPdf(state.docs.find(x => x.id === read.dataset.read)); return; }
    const ai = e.target.closest('[data-ai]');
    if (ai) { openAi(state.docs.find(x => x.id === ai.dataset.ai)); return; }
    const item = e.target.closest('[data-id]');
    if (item) openDrawer(item.dataset.id);
  });

  // 拖拽排序
  let dragId = null;
  content.addEventListener('dragstart', e => {
    const item = e.target.closest('[data-id]');
    if (!item || state.sort !== 'manual') { e.preventDefault(); return; }
    dragId = item.dataset.id;
    item.classList.add('dragging');
    e.dataTransfer.effectAllowed = 'move';
    e.dataTransfer.setData('text/plain', dragId);
  });
  content.addEventListener('dragover', e => {
    if (!dragId) return;
    e.preventDefault();
    const item = e.target.closest('[data-id]');
    content.querySelectorAll('.drop-before').forEach(x => x.classList.remove('drop-before'));
    if (item && item.dataset.id !== dragId) item.classList.add('drop-before');
  });
  content.addEventListener('drop', e => {
    if (!dragId) return;
    e.preventDefault();
    const item = e.target.closest('[data-id]');
    const targetId = item?.dataset.id;
    if (targetId && targetId !== dragId) {
      const from = state.docs.findIndex(d => d.id === dragId);
      const [moved] = state.docs.splice(from, 1);
      const to = state.docs.findIndex(d => d.id === targetId);
      state.docs.splice(to, 0, moved);
      render();
      api('POST', '/api/reorder', { ids: state.docs.map(d => d.id) }).catch(err => toast(`排序保存失败：${err.message}`, { type: 'danger' }));
    }
    cleanupDrag();
  });
  content.addEventListener('dragend', cleanupDrag);
  function cleanupDrag() {
    dragId = null;
    content.querySelectorAll('.dragging,.drop-before').forEach(x => x.classList.remove('dragging', 'drop-before'));
  }

  // 抽屉
  $('#drawerScrim').addEventListener('click', closeDrawer);
  let notesTimer;
  const drawer = $('#drawer');
  drawer.addEventListener('input', e => {
    if (e.target.id !== 'notesArea') return;
    const d = state.docs.find(x => x.id === state.drawerId);
    if (!d) return;
    d.notes = e.target.value;
    $('#notesSaved').textContent = '编辑中…';
    $('#notesSaved').classList.remove('saved');
    clearTimeout(notesTimer);
    notesTimer = setTimeout(async () => {
      await patchDoc(d.id, { notes: d.notes }, { rerender: false });
      const el = $('#notesSaved');
      if (el) { el.textContent = '已保存 ' + new Date().toTimeString().slice(0, 5); el.classList.add('saved'); }
    }, 700);
  });
  drawer.addEventListener('keydown', e => {
    if (e.target.id === 'tagInput' && e.key === 'Enter') {
      e.preventDefault();
      const val = e.target.value.trim();
      const d = state.docs.find(x => x.id === state.drawerId);
      if (val && d && !(d.tags || []).includes(val)) {
        patchDoc(d.id, { tags: [...(d.tags || []), val] }, { rerender: true });
        renderDrawer();
        setTimeout(() => $('#tagInput')?.focus(), 30);
      } else e.target.value = '';
    }
  });
  drawer.addEventListener('click', e => {
    const d = state.docs.find(x => x.id === state.drawerId);
    const act = e.target.closest('[data-act]')?.dataset.act;
    if (act === 'close') { closeDrawer(); return; }
    if (!d) return;
    if (act === 'open-pdf') { openPdf(d); return; }
    if (act === 'librarian') { analyzeDocument(d.id); return; }
    if (act === 'analysis-retry') { analyzeDocument(d.id); return; }
    if (act === 'analysis-config') { openAiSettings(true, true); return; }
    if (act === 'research') { researchDocument(d.id); return; }
    if (act === 'reflow') { openAi(d, { reformat: true }); return; }
    if (act === 'read-reflow') { openAi(d); return; }
    if (act === 'fav') { patchDoc(d.id, { favorite: !d.favorite }); renderDrawer(); return; }
    if (act === 'delete') { deleteDocs([d.id]); return; }
    const st = e.target.closest('[data-status-set]');
    if (st) { patchDoc(d.id, { status: st.dataset.statusSet }); renderDrawer(); return; }
    const tagDel = e.target.closest('[data-tag-del]');
    if (tagDel) { patchDoc(d.id, { tags: (d.tags || []).filter(t => t !== tagDel.dataset.tagDel) }); renderDrawer(); return; }
  });

  // PDF 阅读器
  $('#pdfClose').addEventListener('click', closePdf);
  $('#pdfAiBtn').addEventListener('click', () => {
    const d = state.docs.find(x => x.id === state.pdfId);
    closePdf();
    if (d) openAi(d);
  });

  // AI 重排阅读
  $('#aiClose').addEventListener('click', closeAi);
  $('#aiPdfBtn').addEventListener('click', () => {
    const d = state.docs.find(x => x.id === state.ai.id);
    closeAi();
    if (d) openPdf(d);
  });
  $('#aiRegen').addEventListener('click', regenAi);
  $('#aiDownload').addEventListener('click', downloadAiHtml);
  $('#aiSettings').addEventListener('click', () => openAiSettings(false));
  $('#aiFontDown').addEventListener('click', () => setAiPrefs({ fs: Math.max(0, aiPrefs().fs - 1) }));
  $('#aiFontUp').addEventListener('click', () => setAiPrefs({ fs: Math.min(2, aiPrefs().fs + 1) }));
  $('#aiWidth').addEventListener('click', () => setAiPrefs({ wide: !aiPrefs().wide }));
  $('#aiTheme').addEventListener('click', () => setAiPrefs({ dark: !aiPrefs().dark }));
  $('#aiHeadHide').addEventListener('click', () => setAiHeadOff(true));
  $('#aiHeadShow').addEventListener('click', () => setAiHeadOff(false));
  $('#aiFloatClose').addEventListener('click', closeAi);
  $('#aiScroll').addEventListener('wheel', e => {
    if ($('#aiModal').hidden || !e.deltaY) return;
    noteAiUserScroll(e.deltaY);
  }, { passive: true });
  $('#aiScroll').addEventListener('touchstart', e => {
    if (e.touches.length === 1) state.ai.touchY = e.touches[0].clientY;
  }, { passive: true });
  $('#aiScroll').addEventListener('touchmove', e => {
    if (e.touches.length !== 1 || state.ai.touchY == null) return;
    const y = e.touches[0].clientY;
    const dy = state.ai.touchY - y;
    state.ai.touchY = y;
    if (dy) noteAiUserScroll(dy);
  }, { passive: true });
  $('#aiScroll').addEventListener('touchend', () => { state.ai.touchY = null; }, { passive: true });
  $('#aiScroll').addEventListener('keydown', e => {
    if (e.metaKey || e.ctrlKey || e.altKey) return;
    const key = e.key;
    if (!['ArrowDown', 'ArrowUp', 'PageDown', 'PageUp', 'Home', 'End', ' '].includes(key)) return;
    const dy = ['ArrowDown', 'PageDown', 'End'].includes(key) || (key === ' ' && !e.shiftKey) ? 1 : -1;
    noteAiUserScroll(dy);
  });
  $('#aiScroll').addEventListener('scroll', () => {
    const s = $('#aiScroll');
    if (state.ai.programmaticTop != null && Math.abs(s.scrollTop - state.ai.programmaticTop) < 1) state.ai.programmaticTop = null;
    updateAiProgressBar();
    if (state.ai.readyToSave && state.ai.cached && !state.ai.generating) scheduleAiProgressSave();
    const intent = state.ai.userScroll;
    if (intent && performance.now() - intent.at < 700 && Math.abs(intent.dy) > 0.5) {
      if (intent.dy > 0) setAiHeadOff(true);
      else setAiHeadOff(false);
    }
  });
  window.addEventListener('pagehide', saveAiProgress);
  document.addEventListener('visibilitychange', () => { if (document.hidden) saveAiProgress(); });
  $('#aiState').addEventListener('click', e => {
    if (e.target.closest('#aiErrConfig')) openAiSettings(true);
    else if (e.target.closest('#aiErrRetry')) startReformat();
    else if (e.target.closest('#aiErrPdf')) {
      const d = state.docs.find(x => x.id === state.ai.id);
      closeAi();
      if (d) openPdf(d);
    }
  });
  $('#aiSetCancel').addEventListener('click', () => { $('#aiSetModal').hidden = true; state.ai.pendingConfig = false; state.analysis.pendingConfig = false; });
  $('#aiSetModal').addEventListener('click', e => { if (e.target === $('#aiSetModal')) { $('#aiSetModal').hidden = true; state.ai.pendingConfig = false; state.analysis.pendingConfig = false; } });
  $('#aiSetSave').addEventListener('click', saveAiSettings);
  $('#aiSetModal').addEventListener('keydown', e => { if (e.key === 'Enter' && e.target.tagName === 'INPUT') saveAiSettings(); });

  // 上传
  $('#uploadBtn').addEventListener('click', () => $('#fileInput').click());
  $('#fileInput').addEventListener('change', e => { uploadFiles(e.target.files); e.target.value = ''; });
  let dragDepth = 0;
  window.addEventListener('dragenter', e => {
    if (![...(e.dataTransfer?.types || [])].includes('Files')) return;
    e.preventDefault();
    dragDepth++;
    $('#dropzone').hidden = false;
  });
  window.addEventListener('dragover', e => {
    if ([...(e.dataTransfer?.types || [])].includes('Files')) e.preventDefault();
  });
  window.addEventListener('dragleave', e => {
    if (![...(e.dataTransfer?.types || [])].includes('Files')) return;
    dragDepth = Math.max(0, dragDepth - 1);
    if (!dragDepth) $('#dropzone').hidden = true;
  });
  window.addEventListener('drop', e => {
    if (![...(e.dataTransfer?.types || [])].includes('Files')) return;
    e.preventDefault();
    dragDepth = 0;
    $('#dropzone').hidden = true;
    uploadFiles(e.dataTransfer.files);
  });

  // 移动端侧栏
  $('#menuBtn').addEventListener('click', () => {
    $('#sidebar').classList.add('open');
    $('#sideScrim').classList.add('show');
  });
  $('#sideScrim').addEventListener('click', closeMobileSide);

  // 键盘
  window.addEventListener('keydown', e => {
    if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') {
      e.preventDefault();
      $('#searchInput').focus();
      $('#searchInput').select();
      return;
    }
    if (!e.metaKey && !e.ctrlKey && !e.altKey && e.key.toLowerCase() === 'h'
      && !$('#aiModal').hidden && $('#aiSetModal').hidden
      && !/^(INPUT|TEXTAREA|SELECT)$/.test((document.activeElement && document.activeElement.tagName) || '')) {
      setAiHeadOff(!state.ai.headOff);
      return;
    }
    if (e.key === 'Escape') {
      if (!$('#aiSetModal').hidden) { $('#aiSetModal').hidden = true; state.ai.pendingConfig = false; state.analysis.pendingConfig = false; }
      else if (!$('#aiModal').hidden) closeAi();
      else if (!$('#pdfModal').hidden) closePdf();
      else if (!$('#viewModal').hidden) $('#viewModal').hidden = true;
      else if (state.drawerId) closeDrawer();
      else if (state.selection.size) { state.selection.clear(); render(); }
      else closeMobileSide();
    }
  });
}
function closeMobileSide() {
  $('#sidebar').classList.remove('open');
  $('#sideScrim').classList.remove('show');
}

/* ---------- 启动 ---------- */
if ('scrollRestoration' in history) history.scrollRestoration = 'manual';
bind();
load().then(() => {
  const aiId = new URLSearchParams(location.search).get('ai');
  if (aiId) {
    const d = state.docs.find(x => x.id === aiId);
    if (d) openAi(d);
  }
}).catch(err => {
  $('#content').innerHTML = `<div class="empty"><h4>无法连接文献服务</h4><p>${esc(err.message)} — 请确认 server.mjs 正在运行。</p></div>`;
});