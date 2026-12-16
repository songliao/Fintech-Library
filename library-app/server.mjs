import http from 'node:http';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { execFile } from 'node:child_process';

const APP_DIR = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(APP_DIR, '..');
const PUBLIC = path.join(APP_DIR, 'public');
const DATA_FILE = path.join(APP_DIR, 'library-data.json');
const TRASH = path.join(APP_DIR, '.trash');
const PORT = Number(process.env.PORT || 4788);
const MAX_UPLOAD = 100 * 1024 * 1024;
const MAX_JSON = 2 * 1024 * 1024;

fs.mkdirSync(TRASH, { recursive: true });

async function loadData() {
  try {
    return JSON.parse(await fsp.readFile(DATA_FILE, 'utf8'));
  } catch {
    return { order: [], docs: {}, views: [] };
  }
}
let data = await loadData();
let saveTimer = null;
function persist() {
  clearTimeout(saveTimer);
  saveTimer = setTimeout(async () => {
    const tmp = DATA_FILE + '.tmp';
    await fsp.writeFile(tmp, JSON.stringify(data, null, 2));
    await fsp.rename(tmp, DATA_FILE);
  }, 120);
}

function defaultDoc(file) {
  return {
    title: cleanTitle(file.replace(/\.pdf$/i, '')),
    authors: [], year: null, doi: '', publisher: '', publishedDate: '',
    type: 'paper', venue: '', sourceURL: '',
    topics: [], tags: [], keywords: [], abstract: '', abstractZh: '',
    status: 'unread', rating: 0, favorite: false, notes: '',
  };
}

async function scanDocs() {
  const entries = await fsp.readdir(ROOT, { withFileTypes: true });
  const files = entries.filter(e => e.isFile() && /\.pdf$/i.test(e.name)).map(e => e.name);
  const docs = [];
  for (const file of files) {
    const st = await fsp.stat(path.join(ROOT, file));
    const stored = data.docs[file] || {};
    if (stored.deleted) continue;
    docs.push({
      id: file, file,
      ...defaultDoc(file), ...stored,
      pages: stored.pages ?? null,
      size: st.size,
      addedAt: Math.round(st.birthtimeMs || st.mtimeMs),
    });
  }
  const rank = new Map(data.order.map((id, i) => [id, i]));
  docs.sort((a, b) => (rank.get(a.id) ?? 1e9) - (rank.get(b.id) ?? 1e9) || b.addedAt - a.addedAt);
  for (const d of docs) if (!rank.has(d.id)) data.order.push(d.id);
  return docs;
}

const DOC_FIELDS = ['title', 'authors', 'year', 'doi', 'publisher', 'publishedDate', 'type', 'venue', 'sourceURL', 'topics', 'tags', 'keywords', 'abstract', 'abstractZh', 'status', 'rating', 'favorite', 'notes', 'pages'];
function sanitizePatch(patch) {
  const out = {};
  for (const k of DOC_FIELDS) {
    if (!(k in patch)) continue;
    const v = patch[k];
    if (['authors', 'topics', 'tags', 'keywords'].includes(k)) out[k] = Array.isArray(v) ? v.map(String).slice(0, 40) : [];
    else if (k === 'year') out[k] = Number.isFinite(+v) && +v > 0 ? Math.round(+v) : null;
    else if (k === 'rating') out[k] = Math.max(0, Math.min(5, Math.round(+v) || 0));
    else if (k === 'pages') out[k] = Number.isFinite(+v) && +v > 0 ? Math.round(+v) : null;
    else if (k === 'favorite') out[k] = !!v;
    else if (k === 'status') out[k] = ['unread', 'reading', 'read'].includes(v) ? v : 'unread';
    else if (k === 'type') out[k] = ['paper', 'slides', 'poster', 'article'].includes(v) ? v : 'paper';
    else if (k === 'sourceURL') out[k] = normalizeSourceUrl(v);
    else out[k] = String(v ?? '').slice(0, 8000);
  }
  if ('type' in patch) out.typeConfirmed = true;
  return out;
}

function readBody(req, limit) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let len = 0;
    req.on('data', c => {
      len += c.length;
      if (len > limit) { reject(new Error('body too large')); req.destroy(); return; }
      chunks.push(c);
    });
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}

function json(res, code, obj) {
  const body = JSON.stringify(obj);
  res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
  res.end(body);
}

function extractPages(filePath) {
  const py = `import json,sys
try:
 from pypdf import PdfReader
 print(json.dumps({"pages":len(PdfReader(sys.argv[1]).pages)}))
except ImportError:
 import fitz
 with fitz.open(sys.argv[1]) as d: print(json.dumps({"pages":d.page_count}))`;
  return new Promise(resolve => {
    execFile('python3', ['-c', py, filePath], { timeout: 20000 }, (err, stdout) => {
      if (err) return resolve(null);
      try { resolve(JSON.parse(stdout).pages ?? null); } catch { resolve(null); }
    });
  });
}

async function trashDoc(id) {
  const src = path.join(ROOT, path.basename(id));
  if (!fs.existsSync(src)) return false;
  const trashName = `${Date.now()}-${path.basename(id)}`;
  await fsp.rename(src, path.join(TRASH, trashName));
  data.docs[id] = { ...(data.docs[id] || {}), deleted: true, trashName };
  persist();
  return true;
}
async function restoreDoc(id) {
  const stored = data.docs[id];
  if (!stored?.deleted || !stored.trashName) return false;
  const src = path.join(TRASH, path.basename(stored.trashName));
  if (!fs.existsSync(src)) return false;
  await fsp.rename(src, path.join(ROOT, path.basename(id)));
  delete stored.deleted; delete stored.trashName;
  persist();
  return true;
}

const AI_CONFIG = path.join(APP_DIR, 'ai-config.json');
const AI_CACHE = path.join(APP_DIR, 'ai-cache');
fs.mkdirSync(AI_CACHE, { recursive: true });

function loadAiConfig() {
  try { return JSON.parse(fs.readFileSync(AI_CONFIG, 'utf8')); } catch { return {}; }
}
function resolveAiCfg() {
  const cfg = loadAiConfig();
  const token = (cfg.token || '').trim() || (process.env.DEEPSEEK_API_KEY || '').trim();
  return {
    token,
    source: (cfg.token || '').trim() ? 'config' : (process.env.DEEPSEEK_API_KEY || '').trim() ? 'env' : null,
    baseUrl: ((cfg.baseUrl || '').trim() || 'https://api.deepseek.com/v1').replace(/\/+$/, ''),
    model: (cfg.model || '').trim() || 'deepseek-flash',
  };
}

function extractText(filePath) {
  const py = `import json,sys
try:
 from pypdf import PdfReader
 r=PdfReader(sys.argv[1])
 t="\\n\\n".join(f"[[PAGE {i+1}]]\\n\\n"+(p.extract_text() or "") for i,p in enumerate(r.pages))
 print(json.dumps({"pages":len(r.pages),"text":t}))
except ImportError:
 import fitz
 with fitz.open(sys.argv[1]) as d:
  t="\\n\\n".join(f"[[PAGE {i+1}]]\\n\\n"+p.get_text() for i,p in enumerate(d))
  print(json.dumps({"pages":d.page_count,"text":t}))`;
  return new Promise((resolve, reject) => {
    execFile('python3', ['-c', py, filePath], { timeout: 120000, maxBuffer: 64 * 1024 * 1024 }, (err, stdout) => {
      if (err) return reject(new Error('PDF 文本提取失败：' + (err.message || err)));
      try { resolve(JSON.parse(stdout)); } catch { reject(new Error('PDF 文本提取结果解析失败')); }
    });
  });
}

const FIG_PY = `
import json,sys,os,zlib,struct
try:
 from pypdf import PdfReader
 from pypdf.generic import ArrayObject, IndirectObject
except ImportError:
 import fitz
 doc=fitz.open(sys.argv[1]); out=sys.argv[2]
 os.makedirs(out,exist_ok=True)
 manifest={}
 for pi,page in enumerate(doc):
  idx=0
  for image in page.get_images(full=True):
   try:
    info=doc.extract_image(image[0])
    w=int(info.get('width',0)); h=int(info.get('height',0))
    if w<120 or h<120 or int(info.get('bpc',8))!=8: continue
    ext=info.get('ext','').lower(); data=info.get('image') or b''
    if ext in ('jpeg','jpg'):
     name=f'p{pi+1}-{idx}.jpg'
    elif ext=='png':
     name=f'p{pi+1}-{idx}.png'
    else:
     pix=fitz.Pixmap(doc,image[0])
     if pix.colorspace and pix.colorspace.n>3: pix=fitz.Pixmap(fitz.csRGB,pix)
     if pix.alpha: pix=fitz.Pixmap(pix,0)
     data=pix.tobytes('png'); name=f'p{pi+1}-{idx}.png'
    if not data: continue
    open(os.path.join(out,name),'wb').write(data)
    manifest.setdefault(str(pi+1),[]).append({'name':name,'w':w,'h':h})
    idx+=1
   except Exception:
    continue
 print(json.dumps(manifest))
 sys.exit(0)
def deref(o):
    while isinstance(o,IndirectObject): o=o.get_object()
    return o
def chunk(t,d):
    return struct.pack('>I',len(d))+t+d+struct.pack('>I',zlib.crc32(t+d)&0xffffffff)
def png(w,h,rows):
    raw=b''.join(b'\\x00'+r for r in rows)
    return b'\\x89PNG\\r\\n\\x1a\\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',w,h,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(raw,6))+chunk(b'IEND',b'')
r=PdfReader(sys.argv[1]); out=sys.argv[2]
os.makedirs(out,exist_ok=True)
manifest={}
for pi,p in enumerate(r.pages):
    res=deref(p.get('/Resources')) or {}
    xo=deref(res.get('/XObject')) or {}
    idx=0
    for key in xo:
        o=deref(xo[key])
        if o.get('/Subtype')!='/Image': continue
        w=int(o.get('/Width',0)); h=int(o.get('/Height',0))
        if w<120 or h<120 or int(o.get('/BitsPerComponent',8))!=8: continue
        f=deref(o.get('/Filter'))
        if isinstance(f,ArrayObject): continue
        if f=='/DCTDecode':
            name=f'p{pi+1}-{idx}.jpg'
            open(os.path.join(out,name),'wb').write(o.get_data())
            manifest.setdefault(str(pi+1),[]).append({'name':name,'w':w,'h':h})
            idx+=1
            continue
        if f not in ('/FlateDecode','/RunLengthDecode'): continue
        cs=deref(o.get('/ColorSpace')); pal=None; comps=3
        if isinstance(cs,ArrayObject) and cs and deref(cs[0])=='/Indexed':
            n=int(cs[2])+1
            pb=deref(cs[3])
            if isinstance(pb,(bytes,bytearray)): pal=bytes(pb)
            elif hasattr(pb,'original_bytes'): pal=bytes(pb.original_bytes)
            else: pal=str(pb).encode('latin-1','replace')
            pal=pal[:n*3]
            comps=1
        elif cs=='/DeviceGray': comps=1
        elif cs=='/DeviceRGB': comps=3
        elif cs=='/DeviceCMYK': comps=4
        else: continue
        try: data=o.get_data()
        except Exception: continue
        if len(data)<w*h*comps or w*h>4000000: continue
        rows=[]
        for y in range(h):
            row=data[y*w*comps:(y+1)*w*comps]
            if pal is not None:
                rows.append(b''.join(pal[i*3:i*3+3] for i in row))
            elif comps==1:
                rows.append(b''.join(bytes([v,v,v]) for v in row))
            elif comps==4:
                px=bytearray()
                for i in range(0,len(row),4):
                    c,m,yy,k=row[i],row[i+1],row[i+2],row[i+3]
                    px+=bytes(((255-c)*(255-k)//255,(255-m)*(255-k)//255,(255-yy)*(255-k)//255))
                rows.append(bytes(px))
            else:
                rows.append(row)
        name=f'p{pi+1}-{idx}.png'
        open(os.path.join(out,name),'wb').write(png(w,h,rows))
        manifest.setdefault(str(pi+1),[]).append({'name':name,'w':w,'h':h})
        idx+=1
print(json.dumps(manifest))
`;
function extractFigures(filePath, outDir) {
  return new Promise(resolve => {
    execFile('python3', ['-c', FIG_PY, filePath, outDir], { timeout: 120000, maxBuffer: 16 * 1024 * 1024 }, (err, stdout) => {
      if (err) return resolve({});
      try { resolve(JSON.parse(stdout)); } catch { resolve({}); }
    });
  });
}
const figDir = id => path.join(AI_CACHE, 'figs', path.basename(id));

const CHUNK_SIZE = 14000;
const MAX_CHUNKS = 20;
function chunkText(text) {
  const clean = String(text).replace(/\u0000/g, '').replace(/[ \t]+\n/g, '\n');
  const paras = clean.split(/\n\s*\n/);
  const chunks = [];
  let cur = '';
  const push = () => { if (cur.trim()) chunks.push(cur.trim()); cur = ''; };
  for (const para of paras) {
    if (para.length > CHUNK_SIZE) {
      push();
      let rest = para;
      while (rest.length > CHUNK_SIZE) {
        let cut = rest.lastIndexOf('\n', CHUNK_SIZE);
        if (cut < CHUNK_SIZE * 0.5) cut = rest.lastIndexOf(' ', CHUNK_SIZE);
        if (cut < CHUNK_SIZE * 0.5) cut = CHUNK_SIZE;
        chunks.push(rest.slice(0, cut).trim());
        rest = rest.slice(cut);
      }
      cur = rest;
      continue;
    }
    if (cur.length + para.length + 2 > CHUNK_SIZE) push();
    cur += (cur ? '\n\n' : '') + para;
  }
  push();
  const truncated = chunks.length > MAX_CHUNKS;
  return { chunks: chunks.slice(0, MAX_CHUNKS), truncated };
}

const ALLOWED_TAGS = new Set(['section', 'div', 'p', 'h1', 'h2', 'h3', 'h4', 'h5', 'ul', 'ol', 'li', 'table', 'thead', 'tbody', 'tfoot', 'tr', 'th', 'td', 'caption', 'blockquote', 'pre', 'code', 'em', 'strong', 'b', 'i', 'sup', 'sub', 'span', 'a', 'br', 'hr', 'figure', 'figcaption', 'dl', 'dt', 'dd']);
function sanitizeHtml(html) {
  let s = String(html);
  s = s.replace(/<!--[\s\S]*?-->/g, '');
  s = s.replace(/<\s*(script|style|iframe|object|embed|form|input|button|textarea|select|link|meta|svg|math|base)\b[\s\S]*?<\s*\/\s*\1\s*>/gi, '');
  s = s.replace(/<\s*(script|style|iframe|object|embed|form|input|button|textarea|select|link|meta|svg|math|base)\b[^>]*\/?\s*>/gi, '');
  s = s.replace(/<(\/?)([a-zA-Z][a-zA-Z0-9-]*)((?:[^>"']|"[^"]*"|'[^']*')*)>/g, (m, slash, tag, attrSrc) => {
    const name = tag.toLowerCase();
    if (!ALLOWED_TAGS.has(name)) return '';
    if (slash) return `</${name}>`;
    const attrs = [];
    const re = /([a-zA-Z-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/g;
    let am;
    while ((am = re.exec(attrSrc))) {
      const key = am[1].toLowerCase();
      const val = am[2] ?? am[3] ?? am[4] ?? '';
      if (key === 'class') attrs.push(`class="${val.replace(/[^a-zA-Z0-9 _-]/g, '').slice(0, 120)}"`);
      else if (key === 'href' && name === 'a' && /^(https?:\/\/|#)/i.test(val)) attrs.push(`href="${val.replace(/"/g, '%22')}" rel="noopener noreferrer" target="_blank"`);
      else if ((key === 'colspan' || key === 'rowspan') && /^\d{1,3}$/.test(val)) attrs.push(`${key}="${val}"`);
      else if (key === 'data-page' && name === 'figure' && /^\d{1,4}$/.test(val)) attrs.push(`data-page="${val}"`);
    }
    const voidTag = name === 'br' || name === 'hr';
    return `<${name}${attrs.length ? ' ' + attrs.join(' ') : ''}${voidTag ? ' /' : ''}>`;
  });
  return s;
}

const REFLOW_SYSTEM = [
  '你是专业的学术文献排版引擎。把用户给出的论文文本片段转换为可供直接阅读的语义化 HTML 片段。',
  '要求：1) 忠实保留原文全部实质内容（正文、公式、表格、脚注），不摘要、不省略、不编造、不翻译；',
  '2) 用 h2/h3 恢复章节层级并保留原章节编号；3) 段落用 p，列表用 ul/ol；',
  '4) 数学公式一律重建为标准 LaTeX：行内公式用 \\( ... \\)，独立公式单独成行用 \\[ ... \\]，公式编号用 \\tag{原编号}；只使用 KaTeX 支持的常见命令（frac、sqrt、sum、int、hat、bar、mathbf、mathrm、mathbb、begin{matrix}/pmatrix/bmatrix/cases/aligned 等），禁止 \\newcommand、\\def 与自定义宏；多行方程组写成 \\[ \\begin{aligned} ... \\end{aligned} \\]，整组只有一个编号时把 \\tag 写在 \\end{aligned} 之后；每行各有编号时改用 \\[ \\begin{align} ... \\end{align} \\]，每行末尾写该行的 \\tag；每行用 \\\\ 换行（最后一行不加）、用 & 标对齐点，禁止 eqnarray / multline / flalign / equation 环境和 \\label、\\intertext，禁止把方程组放进 \\( ... \\)、<pre>、<code> 或裸写 \\begin{...}；公式内部不得出现任何 HTML 标签（包括 <br>），小于号写 \\lt、大于号写 \\gt；过长的推导在等号或加号处断行，每行尽量短，避免整组公式宽到需要横向滚动；',
  '5) 表格与可表格化的图表数据一律用 table/thead/tbody/tr/th/td 重建，保留表头与单位，不得把表格写成公式；',
  '6) 原文的插图、曲线图、示意图等视觉图版不是公式：在图题出现处输出 <figure class="ai-figure" data-page="N"><figcaption>图编号与图题（原文 caption）</figcaption><p class="fig-desc">依据正文描述用一两句话说明该图展示的内容与结论，不编造数据</p></figure>，其中 N 为该图所在页码（依据文本中的 [[PAGE n]] 页标记）；不要试图用公式或 ASCII 画模仿图形；',
  '7) 文本中的 [[PAGE n]] 是页码标记：不出现在输出里，仅用于确定 data-page；',
  '8) 清除页眉页脚、页码、行号、断行连字符等排版噪声，把被 PDF 拆断的句子合并回完整段落；',
  '9) 只输出 HTML 片段本身：不要 markdown 代码围栏、不要解释、不要 html/head/body 标签；',
  '10) 原文语言保持不变（英文论文输出英文内容）；',
  '11) 标题与章节标题末尾的脚注角标（*、†、‡、上标数字、[n]、(n)）以及紧随其后的角标说明文字都是排版噪声，输出时删除，不要并入标题；',
  '12) 表格、公式与图片不得超出正文宽度，长内容用内部可横向滚动的容器承载，不要让整页出现横向滚动。',
].join('\n');

const ANALYSIS_SYSTEM = [
  '你是学术文献库的「AI 文献管理员」（第一层：分类、归档、基本信息提取）。本次调用一并产出第二层「AI 投研」的归纳（摘要、主要内容与结论），两层以字段区分、互不混同。只依据用户提供的 PDF 文本和已有元数据工作，不得猜测或编造。',
  '只输出一个合法 JSON 对象，不要 markdown 代码围栏或解释。每个字段可以是字符串、数组或 null；无法确认的字段必须返回 null 或空数组/空字符串。',
  '字段：title（论文标题，不得包含末尾的脚注角标 *、†、‡、上标数字、[n]、(n)，也不要把角标说明文字并入标题）、authors（作者数组）、year（四位出版年份）、doi（不含 URL 前缀的 DOI）、publisher（出版社）、publishedDate（ISO 日期 YYYY、YYYY-MM 或 YYYY-MM-DD）、venue（来源/期刊/会议）、sourceURL（有把握的官方来源 URL）、type（只能是 paper/slides/poster/article）、topics（研究主题数组）、tags（主题标签数组）、keywords（关键词数组）、abstract（原文摘要）、abstractZh（AI 投研归纳：150～280 字中文，先概括主要内容，再以「核心结论：」分条列出 2～3 条原文明确结论）。',
  'type 中 paper 表示学术论文，slides 表示讲义/幻灯片，poster 表示海报，article 表示行业文章；普通期刊论文仍用 paper。',
  'topics 能明确对应时使用 fmp（因子模拟组合）、rmt（随机矩阵与协方差清洗）、risk（风险平价与分散化）、theory（因子定价理论），否则使用文献中实际出现的中文主题词。',
  '归纳只依据原文实际内容，不添加外部结论；原文没有摘要时，可依据正文撰写并保持事实忠实。未知年份、作者、DOI、出版社、日期、来源或 URL 不要补猜。',
].join('\n');

// 第二层 · AI投研：只做摘要、主要内容与结论归纳，独立于编目调用
const RESEARCH_SYSTEM = [
  '你是学术文献库的「AI 投研」分析师（第二层：摘要、主要内容与结论归纳）。只依据用户提供的 PDF 文本工作，不得猜测或编造。',
  '只输出一个合法 JSON 对象：{"abstractZh":"…"}，不要 markdown 代码围栏或解释。',
  '要求：150～280 字中文，先用两到三句概括主要内容（研究对象、数据与方法），再另起一行以「核心结论：」分条列出 2～3 条原文明确给出的结论；只归纳原文，不添加外部观点、不套话。',
].join('\n');

function cleanString(value, max = 8000) {
  if (typeof value !== 'string' && typeof value !== 'number') return '';
  return String(value).replace(/\u0000/g, '').trim().slice(0, max);
}

// 标题末尾的脚注角标（*、†、上标数字、[1] 等）不是标题正文，统一剥离
function cleanTitle(value) {
  let s = cleanString(value, 1000)
    .replace(/<\s*sup\b[^>]*>[\s\S]*?<\s*\/\s*sup\s*>/gi, '')
    .replace(/<\s*sub\b[^>]*>[\s\S]*?<\s*\/\s*sub\s*>/gi, '')
    .replace(/<\/?\s*(?:sup|sub)[^>]*>/gi, '')
    .replace(/\s+/g, ' ')
    .trim();
  const markers = [
    /\s*[\[(]\d{1,2}[a-z]?[\])]\s*$/i,
    /\s*[*†‡§¶※∗＊°•]+\s*$/u,
    /\s*[⁰¹²³⁴⁵⁶⁷⁸⁹ᵃᵇᶜᵈᵉᶠᵍʰⁱʲᵏˡᵐⁿᵒᵖʳˢᵗᵘᵛʷˣʸᶻ]+\s*$/u,
  ];
  const trailing = /[\s,;:、，；：]+$/u;
  for (let i = 0; i < 4; i++) {
    let next = s.replace(trailing, '').trim();
    for (const re of markers) next = next.replace(re, '').trim();
    // PDF 文本常把上标角标拍平成紧跟标题的单个数字：Matrices1 → Matrices
    if (next.length >= 12 && /\s/.test(next) && /[A-Za-z\u4e00-\u9fff][1-9]$/u.test(next)) {
      next = next.slice(0, -1).trim();
    }
    next = next.replace(trailing, '').trim();
    if (next === s) break;
    s = next;
  }
  return s.replace(trailing, '').trim();
}

function normalizeDoi(value) {
  const doi = cleanString(value, 500)
    .replace(/^(?:https?:\/\/(?:(?:dx|www)\.)?doi\.org\/|doi\s*:\s*)/i, '')
    .trim().replace(/[.,;\]}]+$/, '');
  return /^10\.\d{4,9}\/\S+$/i.test(doi) ? doi : '';
}

function normalizeStringList(value) {
  const values = Array.isArray(value) ? value : typeof value === 'string' ? value.split(/[,，;；\n]+/) : [];
  const out = [];
  const seen = new Set();
  for (const item of values) {
    const text = cleanString(typeof item === 'object' && item ? item.name : item, 240).replace(/\s+/g, ' ');
    const key = text.toLowerCase();
    if (!text || /^(unknown|n\/?a|none|null|佚名|未知)$/i.test(text) || seen.has(key)) continue;
    seen.add(key);
    out.push(text);
    if (out.length === 40) break;
  }
  return out;
}

function normalizeYear(value) {
  const match = cleanString(value, 30).match(/\b(\d{4})\b/);
  if (!match) return null;
  const year = Number(match[1]);
  return year >= 1000 && year <= new Date().getFullYear() + 2 ? year : null;
}

function normalizePublishedDate(value) {
  const text = cleanString(value, 60);
  const match = text.match(/^(\d{4})(?:-(\d{2})(?:-(\d{2}))?)?$/);
  if (!match) return '';
  const year = Number(match[1]);
  const month = match[2] ? Number(match[2]) : null;
  const day = match[3] ? Number(match[3]) : null;
  if (year < 1000 || year > new Date().getFullYear() + 2) return '';
  if (month && (month < 1 || month > 12)) return '';
  if (day) {
    const date = new Date(Date.UTC(year, month - 1, day));
    if (date.getUTCFullYear() !== year || date.getUTCMonth() !== month - 1 || date.getUTCDate() !== day) return '';
  }
  return `${year}${month ? '-' + String(month).padStart(2, '0') : ''}${day ? '-' + String(day).padStart(2, '0') : ''}`;
}

function normalizeSourceUrl(value) {
  const text = cleanString(value, 2000);
  if (!text) return '';
  try {
    const url = new URL(text);
    return ['http:', 'https:'].includes(url.protocol) && !url.username && !url.password ? url.href : '';
  } catch { return ''; }
}

const TYPE_ALIASES = [
  ['slides', /^(slides|presentation|talk|讲义|幻灯片|演示文稿)$/i],
  ['poster', /^(poster|海报)$/i],
  ['article', /^(article|blog|industry article|行业文章|博客)$/i],
  ['paper', /^(paper|journal article|research paper|论文|期刊论文|学术论文)$/i],
];
function normalizeType(value) {
  const text = cleanString(value, 60);
  return TYPE_ALIASES.find(([, re]) => re.test(text))?.[0] || '';
}

const TOPIC_ALIASES = [
  ['fmp', /^(fmp|factor mimicking|因子模拟组合)$/i],
  ['rmt', /^(rmt|random matrix|随机矩阵|协方差清洗|随机矩阵与协方差清洗)$/i],
  ['risk', /^(risk|risk parity|风险平价|分散化|风险平价与分散化)$/i],
  ['theory', /^(theory|factor pricing|因子定价|因子定价理论)$/i],
];
function normalizeTopics(value) {
  return normalizeStringList(value).map(topic => TOPIC_ALIASES.find(([, re]) => re.test(topic))?.[0] || topic);
}

function parseAnalysisJson(content) {
  let text = String(content || '').replace(/^\uFEFF/, '').trim();
  const fence = text.match(/^\s*```(?:json)?\s*([\s\S]*?)\s*```\s*$/i);
  if (fence) text = fence[1].trim();
  else {
    const start = text.indexOf('{');
    const end = text.lastIndexOf('}');
    if (start >= 0 && end > start) text = text.slice(start, end + 1);
  }
  let parsed;
  try { parsed = JSON.parse(text); } catch { throw new Error('AI 元数据结果不是有效 JSON，请重试'); }
  if (!parsed || Array.isArray(parsed) || typeof parsed !== 'object') throw new Error('AI 元数据结果格式不正确');
  return parsed.metadata && typeof parsed.metadata === 'object' ? { ...parsed.metadata, ...parsed } : parsed;
}

function normalizeAnalysis(raw) {
  return {
    title: cleanTitle(raw.title),
    authors: normalizeStringList(raw.authors),
    year: normalizeYear(raw.year),
    doi: normalizeDoi(raw.doi),
    publisher: cleanString(raw.publisher, 500),
    publishedDate: normalizePublishedDate(raw.publishedDate ?? raw.publicationDate ?? raw.date),
    venue: cleanString(raw.venue ?? raw.source ?? raw.journal, 1000),
    sourceURL: normalizeSourceUrl(raw.sourceURL ?? raw.url),
    type: normalizeType(raw.type ?? raw.genre),
    topics: normalizeTopics(raw.topics),
    tags: normalizeStringList(raw.tags),
    keywords: normalizeStringList(raw.keywords),
    abstract: cleanString(raw.abstract, 12000),
    abstractZh: cleanString(raw.abstractZh ?? raw.summaryZh, 12000),
  };
}

function analysisPatch(current, analyzed, fallbackTitle) {
  const patch = {};
  const scalarFields = ['doi', 'publisher', 'publishedDate', 'venue', 'sourceURL', 'abstract', 'abstractZh'];
  for (const key of scalarFields) {
    if (analyzed[key] && !cleanString(current[key])) patch[key] = analyzed[key];
  }
  if (analyzed.title && (!cleanString(current.title) || current.title === fallbackTitle)) patch.title = analyzed.title;
  if (analyzed.authors.length && !current.authors?.length) patch.authors = analyzed.authors;
  if (analyzed.year && !current.year) patch.year = analyzed.year;
  if (analyzed.type && !current.typeConfirmed && (!current.type || (current.type === 'paper' && analyzed.type !== 'paper'))) patch.type = analyzed.type;
  for (const key of ['topics', 'tags', 'keywords']) {
    const existing = current[key] || [];
    const seen = new Set(existing.map(value => String(value).toLowerCase()));
    const added = analyzed[key].filter(value => !seen.has(value.toLowerCase()));
    if (added.length) patch[key] = [...existing, ...added].slice(0, 40);
  }
  return patch;
}

async function callDeepSeek(cfg, userContent, signal, { system = REFLOW_SYSTEM, maxTokens = 16000, json = false } = {}) {
  const body = JSON.stringify({
    model: cfg.model,
    messages: [{ role: 'system', content: system }, { role: 'user', content: userContent }],
    temperature: json ? 0.1 : 0.2,
    max_tokens: maxTokens,
    ...(json ? { response_format: { type: 'json_object' } } : {}),
    thinking: { type: 'disabled' },
    stream: false,
  });
  let lastErr = null;
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const res = await fetch(cfg.baseUrl + '/chat/completions', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${cfg.token}` },
        body,
        signal: AbortSignal.any([signal, AbortSignal.timeout(240000)]),
      });
      if (!res.ok) {
        const txt = await res.text().catch(() => '');
        let msg = `HTTP ${res.status}`;
        try { msg = JSON.parse(txt).error?.message || msg; } catch {}
        const e = new Error(`DeepSeek 接口错误：${msg}`);
        e.retryable = res.status === 429 || res.status >= 500;
        throw e;
      }
      const j = await res.json();
      let content = j.choices?.[0]?.message?.content || '';
      content = content.replace(/^\s*```(?:html)?\s*\n?/i, '').replace(/\n?```\s*$/, '');
      if (!content.trim()) throw new Error(`DeepSeek 返回了空内容（finish_reason=${j.choices?.[0]?.finish_reason || 'unknown'}，输出可能被长度上限截断）`);
      return content;
    } catch (err) {
      if (signal.aborted) throw err;
      lastErr = err;
      if (!err.retryable || attempt === 1) throw err;
      await new Promise(r => setTimeout(r, 1500));
    }
  }
  throw lastErr;
}

function cachePaths(id) {
  const base = path.join(AI_CACHE, path.basename(id));
  return { html: base + '.html', meta: base + '.json' };
}
async function readCache(id) {
  const cp = cachePaths(id);
  try {
    const [html, metaRaw] = await Promise.all([fsp.readFile(cp.html, 'utf8'), fsp.readFile(cp.meta, 'utf8')]);
    const meta = JSON.parse(metaRaw);
    return meta && typeof meta === 'object' ? { html, meta } : null;
  } catch { return null; }
}

const reflowCommits = new Map();
async function commitReflowCache(id, staging) {
  const previous = reflowCommits.get(id) || Promise.resolve();
  const operation = previous.catch(() => {}).then(() => replaceReflowCache(id, staging));
  reflowCommits.set(id, operation);
  try {
    await operation;
  } finally {
    if (reflowCommits.get(id) === operation) reflowCommits.delete(id);
  }
}
async function replaceReflowCache(id, staging) {
  const cp = cachePaths(id);
  const targets = [cp.html, figDir(id), cp.meta];
  await fsp.mkdir(path.dirname(figDir(id)), { recursive: true });
  const backupDir = await fsp.mkdtemp(path.join(AI_CACHE, '.reflow-backup-'));
  const backups = [];
  const installed = [];
  try {
    for (let i = 0; i < targets.length; i++) {
      if (!fs.existsSync(targets[i])) continue;
      const backup = path.join(backupDir, String(i));
      await fsp.rename(targets[i], backup);
      backups.push([backup, targets[i]]);
    }
    await fsp.rename(path.join(staging, 'content.html'), cp.html);
    installed.push(cp.html);
    await fsp.rename(path.join(staging, 'figs'), figDir(id));
    installed.push(figDir(id));
    await fsp.rename(path.join(staging, 'meta.json'), cp.meta);
    installed.push(cp.meta);
  } catch (err) {
    for (const target of installed.reverse()) await fsp.rm(target, { recursive: true, force: true });
    let rollbackFailed = false;
    for (const [backup, target] of backups) {
      try { await fsp.rename(backup, target); } catch { rollbackFailed = true; }
    }
    if (!rollbackFailed) await fsp.rm(backupDir, { recursive: true, force: true });
    if (rollbackFailed) throw new Error(`缓存提交失败，旧缓存已备份至 ${backupDir}：${err.message}`);
    throw err;
  }
  await fsp.rm(backupDir, { recursive: true, force: true });
}

const MIME = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.svg': 'image/svg+xml', '.png': 'image/png', '.ico': 'image/x-icon', '.woff2': 'font/woff2', '.woff': 'font/woff', '.ttf': 'font/ttf' };

const server = http.createServer(async (req, res) => {
  try {
    const url = new URL(req.url, `http://localhost:${PORT}`);
    const p = url.pathname;
    if (req.method !== 'GET') console.log(`[mut] ${req.method} ${p}`);

    if (p === '/api/library' && req.method === 'GET') {
      const docs = await scanDocs();
      return json(res, 200, { docs, views: data.views });
    }

    const restoreMatch = p.match(/^\/api\/docs\/(.+)\/restore$/);
    if (restoreMatch && req.method === 'POST') {
      const rid = path.basename(decodeURIComponent(restoreMatch[1]));
      const ok = await restoreDoc(rid);
      return json(res, ok ? 200 : 404, { ok });
    }

    const docMatch = p.match(/^\/api\/docs\/(.+)$/);
    if (docMatch) {
      const id = path.basename(decodeURIComponent(docMatch[1]));
      if (!/\.pdf$/i.test(id)) return json(res, 400, { error: 'invalid id' });
      if (req.method === 'PATCH') {
        const patch = sanitizePatch(JSON.parse((await readBody(req, MAX_JSON)).toString('utf8') || '{}'));
        data.docs[id] = { ...(data.docs[id] || {}), ...patch };
        persist();
        return json(res, 200, { ok: true, patch });
      }
      if (req.method === 'DELETE') {
        const ok = await trashDoc(id);
        return json(res, ok ? 200 : 404, { ok });
      }
    }

    if (p === '/api/bulk' && req.method === 'POST') {
      const body = JSON.parse((await readBody(req, MAX_JSON)).toString('utf8') || '{}');
      const ids = (body.ids || []).map(x => path.basename(String(x))).filter(x => /\.pdf$/i.test(x));
      if (body.action === 'delete') {
        for (const id of ids) await trashDoc(id);
      } else if (body.patch) {
        const patch = sanitizePatch(body.patch);
        for (const id of ids) data.docs[id] = { ...(data.docs[id] || {}), ...patch };
        persist();
      }
      return json(res, 200, { ok: true, ids });
    }

    if (p === '/api/reorder' && req.method === 'POST') {
      const body = JSON.parse((await readBody(req, MAX_JSON)).toString('utf8') || '{}');
      if (Array.isArray(body.ids)) {
        const ids = body.ids.map(String);
        const rest = data.order.filter(x => !ids.includes(x));
        data.order = [...ids, ...rest];
        persist();
      }
      return json(res, 200, { ok: true });
    }

    if (p === '/api/views' && req.method === 'POST') {
      const body = JSON.parse((await readBody(req, MAX_JSON)).toString('utf8') || '{}');
      const view = { id: crypto.randomUUID(), name: String(body.name || '未命名视图').slice(0, 60), state: body.state || {}, createdAt: Date.now() };
      data.views.push(view);
      persist();
      return json(res, 200, { view });
    }
    const viewDel = p.match(/^\/api\/views\/([\w-]+)$/);
    if (viewDel && req.method === 'DELETE') {
      data.views = data.views.filter(v => v.id !== viewDel[1]);
      persist();
      return json(res, 200, { ok: true });
    }

    if (p === '/api/upload' && req.method === 'POST') {
      let name = path.basename(url.searchParams.get('name') || '');
      if (!/\.pdf$/i.test(name)) return json(res, 400, { error: '仅支持 PDF 文件' });
      name = name.replace(/[\/\\:*?"<>|]/g, '_');
      if (fs.existsSync(path.join(ROOT, name))) return json(res, 409, { error: `已存在同名文件：${name}` });
      const buf = await readBody(req, MAX_UPLOAD);
      if (buf.length < 100 || buf.subarray(0, 5).toString() !== '%PDF-') return json(res, 400, { error: '文件不是有效的 PDF' });
      await fsp.writeFile(path.join(ROOT, name), buf);
      const pages = await extractPages(path.join(ROOT, name));
      data.docs[name] = { ...defaultDoc(name), pages };
      data.order.unshift(name);
      persist();
      const docs = await scanDocs();
      return json(res, 200, { doc: docs.find(d => d.id === name) });
    }

    if (p === '/api/ai/config' && req.method === 'GET') {
      const cfg = resolveAiCfg();
      const masked = cfg.token ? cfg.token.slice(0, 3) + '…' + cfg.token.slice(-4) : '';
      return json(res, 200, { hasToken: !!cfg.token, source: cfg.source, masked, baseUrl: cfg.baseUrl, model: cfg.model });
    }
    if (p === '/api/ai/config' && req.method === 'POST') {
      const body = JSON.parse((await readBody(req, MAX_JSON)).toString('utf8') || '{}');
      const cfg = loadAiConfig();
      if (typeof body.token === 'string' && body.token.trim()) cfg.token = body.token.trim();
      if (body.token === null) delete cfg.token;
      if (typeof body.baseUrl === 'string' && body.baseUrl.trim()) cfg.baseUrl = body.baseUrl.trim();
      if (typeof body.model === 'string' && body.model.trim()) cfg.model = body.model.trim();
      await fsp.writeFile(AI_CONFIG, JSON.stringify(cfg, null, 2));
      const r = resolveAiCfg();
      return json(res, 200, { ok: true, hasToken: !!r.token, source: r.source, masked: r.token ? r.token.slice(0, 3) + '…' + r.token.slice(-4) : '', baseUrl: r.baseUrl, model: r.model });
    }

    const aiId = url.searchParams.get('id') || '';
    const aiFile = path.join(ROOT, path.basename(aiId));
    const aiValid = /\.pdf$/i.test(aiId) && aiFile.startsWith(ROOT + path.sep) && fs.existsSync(aiFile);

    if (p === '/api/ai/analyze' && req.method === 'POST') {
      if (!aiValid) return json(res, 404, { error: 'not found' });
      const cfg = resolveAiCfg();
      if (!cfg.token) return json(res, 400, { code: 'no-token', error: '尚未配置 DeepSeek API Token' });
      const { pages, text } = await extractText(aiFile);
      if (text.replace(/\[\[PAGE \d+\]\]/g, '').trim().length < 80) return json(res, 422, { error: '未能从 PDF 提取到足够文本，无法补全元数据' });
      const excerpt = text.length > 48000
        ? text.slice(0, 32000) + '\n\n[[ANALYSIS EXCERPT TRUNCATED]]\n\n' + text.slice(-16000)
        : text;
      const current = { ...defaultDoc(aiId), ...(data.docs[aiId] || {}) };
      const context = { id: aiId, pages, current: { title: current.title, authors: current.authors, year: current.year, doi: current.doi, venue: current.venue } };
      const raw = await callDeepSeek(cfg,
        `请补全下面文献的元数据。已有信息（只作参考，不要覆盖用户已确认的信息）：\n${JSON.stringify(context)}\n\nPDF 文本：\n${excerpt}`,
        AbortSignal.timeout(240000),
        { system: ANALYSIS_SYSTEM, maxTokens: 5000, json: true });
      const analyzed = normalizeAnalysis(parseAnalysisJson(raw));
      if (data.docs[aiId]?.deleted) return json(res, 404, { error: 'not found' });
      const latest = { ...defaultDoc(aiId), ...(data.docs[aiId] || {}) };
      const patch = analysisPatch(latest, analyzed, defaultDoc(aiId).title);
      if (Object.keys(patch).length) {
        data.docs[aiId] = { ...latest, ...patch };
        persist();
      }
      const docs = await scanDocs();
      return json(res, 200, { doc: docs.find(d => d.id === aiId), changed: Object.keys(patch).length });
    }

    // 第二层 · AI投研：重新归纳主要内容与核心结论，不改动第一层的元数据
    if (p === '/api/ai/research' && req.method === 'POST') {
      if (!aiValid) return json(res, 404, { error: 'not found' });
      const cfg = resolveAiCfg();
      if (!cfg.token) return json(res, 400, { code: 'no-token', error: '尚未配置 DeepSeek API Token' });
      const { text } = await extractText(aiFile);
      if (text.replace(/\[\[PAGE \d+\]\]/g, '').trim().length < 80) return json(res, 422, { error: '未能从 PDF 提取到足够文本，无法归纳' });
      const excerpt = text.length > 48000
        ? text.slice(0, 32000) + '\n\n[[RESEARCH EXCERPT TRUNCATED]]\n\n' + text.slice(-16000)
        : text;
      const raw = await callDeepSeek(cfg,
        `请归纳下面文献的主要内容与核心结论。\n\nPDF 文本：\n${excerpt}`,
        AbortSignal.timeout(240000),
        { system: RESEARCH_SYSTEM, maxTokens: 1200, json: true });
      const brief = normalizeAnalysis(parseAnalysisJson(raw)).abstractZh;
      if (!brief) return json(res, 422, { error: 'AI投研未返回可用归纳' });
      if (data.docs[aiId]?.deleted) return json(res, 404, { error: 'not found' });
      const latest = { ...defaultDoc(aiId), ...(data.docs[aiId] || {}) };
      data.docs[aiId] = { ...latest, abstractZh: brief };
      persist();
      const docs = await scanDocs();
      return json(res, 200, { doc: docs.find(d => d.id === aiId), abstractZh: brief });
    }

    if (p === '/api/ai/states' && req.method === 'GET') {
      const cached = {};
      try {
        for (const f of await fsp.readdir(AI_CACHE)) {
          if (!f.endsWith('.html')) continue;
          const id = f.slice(0, -5);
          const value = await readCache(id);
          if (value) cached[id] = value.meta;
        }
      } catch {}
      return json(res, 200, { cached });
    }

    if (p === '/api/ai/state' && req.method === 'GET') {
      if (!aiValid) return json(res, 404, { error: 'not found' });
      const cached = await readCache(aiId);
      return json(res, 200, { cached: !!cached, meta: cached?.meta || null });
    }
    if (p === '/api/ai/cache' && req.method === 'GET') {
      if (!aiValid) return json(res, 404, { error: 'not found' });
      const cached = await readCache(aiId);
      if (!cached) return json(res, 404, { error: 'no cache' });
      return json(res, 200, cached);
    }
    if (p === '/api/ai/cache' && req.method === 'DELETE') {
      if (!aiValid) return json(res, 404, { error: 'not found' });
      const cp = cachePaths(aiId);
      await Promise.all([fsp.unlink(cp.html).catch(() => {}), fsp.unlink(cp.meta).catch(() => {}), fsp.rm(figDir(aiId), { recursive: true, force: true })]);
      return json(res, 200, { ok: true });
    }

    if (p.startsWith('/ai-figs/') && req.method === 'GET') {
      const parts = p.slice(9).split('/');
      const id = path.basename(decodeURIComponent(parts[0] || ''));
      const name = path.basename(decodeURIComponent(parts[1] || ''));
      if (!/^p\d+-\d+\.(jpg|png)$/.test(name)) return json(res, 404, { error: 'not found' });
      const fp = path.join(figDir(id), name);
      if (!fs.existsSync(fp)) return json(res, 404, { error: 'not found' });
      res.writeHead(200, { 'Content-Type': name.endsWith('.jpg') ? 'image/jpeg' : 'image/png', 'Cache-Control': 'public, max-age=31536000, immutable' });
      fs.createReadStream(fp).pipe(res);
      return;
    }

    if (p === '/api/ai/reformat' && req.method === 'GET') {
      if (!aiValid) return json(res, 404, { error: 'not found' });
      const cfg = resolveAiCfg();
      res.writeHead(200, { 'Content-Type': 'text/event-stream; charset=utf-8', 'Cache-Control': 'no-store', Connection: 'keep-alive', 'X-Accel-Buffering': 'no' });
      const send = ev => res.write(`data: ${JSON.stringify(ev)}\n\n`);
      const ac = new AbortController();
      res.on('close', () => ac.abort());
      if (!cfg.token) {
        send({ type: 'error', code: 'no-token', message: '尚未配置 DeepSeek API Token' });
        return res.end();
      }
      const staging = await fsp.mkdtemp(path.join(AI_CACHE, '.reflow-'));
      console.log(`[ai] reformat start: ${aiId} (model=${cfg.model})`);
      try {
        send({ type: 'stage', stage: 'extract' });
        const { pages, text } = await extractText(aiFile);
        if (!text || text.trim().length < 200) {
          send({ type: 'error', code: 'empty-text', message: '未能从 PDF 提取到足够文本（可能是扫描版），无法重排' });
          return res.end();
        }
        const { chunks, truncated } = chunkText(text);
        send({ type: 'start', total: chunks.length, pages, chars: text.length, truncated });
        const figs = await extractFigures(aiFile, path.join(staging, 'figs'));
        const results = new Array(chunks.length);
        let next = 0, nextEmit = 0, done = 0;
        const worker = async () => {
          for (;;) {
            const i = next++;
            if (i >= chunks.length) return;
            const head = `论文标题：${data.docs[aiId]?.title || aiId}\n这是正文第 ${i + 1}/${chunks.length} 个片段（按原文顺序）。请转换为 HTML 片段：\n\n`;
            const raw = await callDeepSeek(cfg, head + chunks[i], ac.signal);
            results[i] = sanitizeHtml(raw);
            done++;
            while (nextEmit < results.length && results[nextEmit] !== undefined) {
              send({ type: 'chunk', index: nextEmit, html: results[nextEmit] });
              nextEmit++;
            }
            send({ type: 'progress', done, total: chunks.length });
          }
        };
        await Promise.all([worker(), worker(), worker()]);
        const full = results.join('\n');
        const meta = { v: 2, model: cfg.model, createdAt: Date.now(), chunks: chunks.length, pages, chars: text.length, truncated, figs };
        await fsp.writeFile(path.join(staging, 'content.html'), full);
        await fsp.writeFile(path.join(staging, 'meta.json'), JSON.stringify(meta, null, 2));
        await fsp.mkdir(path.join(staging, 'figs'), { recursive: true });
        await commitReflowCache(aiId, staging);
        send({ type: 'done', meta });
        console.log(`[ai] reformat done: ${aiId} (${chunks.length} chunks)`);
      } catch (err) {
        if (!ac.signal.aborted) send({ type: 'error', message: String(err.message || err) });
      } finally {
        await fsp.rm(staging, { recursive: true, force: true });
      }
      return res.end();
    }

    if (p.startsWith('/pdf/')) {
      const name = path.basename(decodeURIComponent(p.slice(5)));
      const filePath = path.join(ROOT, name);
      if (!/\.pdf$/i.test(name) || !filePath.startsWith(ROOT + path.sep) || !fs.existsSync(filePath)) {
        return json(res, 404, { error: 'not found' });
      }
      const st = await fsp.stat(filePath);
      const download = url.searchParams.get('download') === '1';
      res.writeHead(200, {
        'Content-Type': 'application/pdf',
        'Content-Length': st.size,
        'Content-Disposition': `${download ? 'attachment' : 'inline'}; filename*=UTF-8''${encodeURIComponent(name)}`,
        'Cache-Control': 'no-store',
      });
      fs.createReadStream(filePath).pipe(res);
      return;
    }

    if (req.method === 'GET') {
      const rel = p === '/' ? 'index.html' : decodeURIComponent(p).replace(/^\/+/, '');
      const filePath = path.normalize(path.join(PUBLIC, rel));
      if (filePath.startsWith(PUBLIC + path.sep) && fs.existsSync(filePath) && fs.statSync(filePath).isFile()) {
        const ext = path.extname(filePath);
        res.writeHead(200, { 'Content-Type': MIME[ext] || 'application/octet-stream', 'Cache-Control': 'no-cache' });
        fs.createReadStream(filePath).pipe(res);
        return;
      }
    }

    json(res, 404, { error: 'not found' });
  } catch (err) {
    json(res, 500, { error: String(err.message || err) });
  }
});

server.listen(PORT, () => {
  console.log(`学术骇客文献库已启动: http://localhost:${PORT}`);
  console.log(`文献目录: ${ROOT}`);
});