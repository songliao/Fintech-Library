// Regression tests for formula repair in AI reflow.
// Run: node --test scripts/test-math-repair.mjs   (no dependencies)
//
// The page pipeline is emulated: repairHTML on the raw HTML -> the browser splits it into text nodes
// (text between tags; pre/code are skipped like auto-render does) -> normalize/fixText on each node ->
// KaTeX auto-render delimiter matching (copied from auto-render 0.16) -> katex.renderToString.
// A case passes when every formula renders without error and no TeX source is left visible.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const require = createRequire(import.meta.url);
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SRC = path.join(ROOT, 'ipad-app/Sources/MathRepair.js');
const WEB = path.join(ROOT, 'library-app/public/math-repair.js');
const FLMath = require(SRC);
const katex = require(path.join(ROOT, 'ipad-app/Seed/katex/katex.min.js'));

const DELIMS = [
  { left: '\\[', right: '\\]', display: true },
  { left: '\\(', right: '\\)', display: false },
  { left: '$$', right: '$$', display: true },
];

function findEndOfMath(delimiter, text, startIndex) {
  let index = startIndex, braceLevel = 0;
  while (index < text.length) {
    const ch = text[index];
    if (braceLevel <= 0 && text.slice(index, index + delimiter.length) === delimiter) return index;
    else if (ch === '\\') index++;
    else if (ch === '{') braceLevel++;
    else if (ch === '}') braceLevel--;
    index++;
  }
  return -1;
}

// auto-render splitAtDelimiters
function splitMath(text) {
  const out = [];
  const leftRe = /\\\[|\\\(|\$\$/;
  for (;;) {
    const index = text.search(leftRe);
    if (index === -1) break;
    if (index > 0) out.push({ type: 'text', data: text.slice(0, index) });
    text = text.slice(index);
    const d = DELIMS.find((x) => text.startsWith(x.left));
    const end = findEndOfMath(d.right, text, d.left.length);
    if (end === -1) break;
    out.push({ type: 'math', data: text.slice(d.left.length, end), display: d.display });
    text = text.slice(end + d.right.length);
  }
  if (text !== '') out.push({ type: 'text', data: text });
  return out;
}

const decode = (s) => s.replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"')
  .replace(/&#39;/g, "'").replace(/&nbsp;/g, ' ').replace(/&amp;/g, '&');

// Text nodes as a browser would produce them: "<" followed by a letter always opens a tag.
function textNodes(html) {
  const nodes = [];
  const re = /<!--[\s\S]*?-->|<\/?([a-zA-Z][a-zA-Z0-9]*)[^>]*>/g;
  let last = 0, skip = 0, m;
  while ((m = re.exec(html))) {
    const text = html.slice(last, m.index);
    if (text && !skip) nodes.push(decode(text));
    const name = (m[1] || '').toLowerCase();
    if (name === 'pre' || name === 'code') skip += m[0][1] === '/' ? -1 : 1;
    last = m.index + m[0].length;
  }
  if (last < html.length && !skip) nodes.push(decode(html.slice(last)));
  return nodes;
}

function renderPage(html) {
  const repaired = FLMath.repairHTML(html);
  const formulas = [], errors = [], visible = [];
  for (const node of textNodes(repaired)) {
    for (const part of splitMath(FLMath.fixText(node))) {
      if (part.type === 'text') { visible.push(part.data); continue; }
      formulas.push(part);
      try {
        katex.renderToString(part.data, { displayMode: part.display, throwOnError: true, strict: false, trust: false });
      } catch (e) {
        errors.push(e.message);
      }
    }
  }
  return { repaired, formulas, errors, visible: visible.join('') };
}

const LEFTOVER = /\\begin\{|\\end\{|\\tag|\\\[|\\\(|\$\$/;

function assertRenders(html, { display = 1 } = {}) {
  const r = renderPage(html);
  assert.deepEqual(r.errors, [], `KaTeX errors for ${html}\nrepaired: ${r.repaired}`);
  assert.doesNotMatch(r.visible, LEFTOVER, `TeX left visible for ${html}\nrepaired: ${r.repaired}`);
  assert.equal(r.formulas.filter((f) => f.display).length, display, `display formulas for ${html}\nrepaired: ${r.repaired}`);
  return r;
}

const ALIGNED = String.raw`\begin{aligned} a &= b \\ d &= e \end{aligned}`;

const RENDER_CASES = {
  'wrapped in \\[ \\]': String.raw`<p>\[ \begin{aligned} a &= b + c \\ d &= e \end{aligned} \]</p>`,
  'bare block': `<p>${ALIGNED}</p>`,
  'bare block with row spacing \\\\[4pt]': String.raw`<p>\begin{aligned} a &= b \\[4pt] d &= e \end{aligned}</p>`,
  'wrapped block with row spacing': String.raw`<p>\[\begin{aligned} a &= b \\[4pt] d &= e \end{aligned}\]</p>`,
  'bare block followed by its \\tag': String.raw`<p>\begin{aligned} a &= b \\ d &= e \end{aligned} \tag{3}</p>`,
  'one \\tag after the block': String.raw`<p>\[\begin{aligned} a &= b \\ d &= e \end{aligned} \tag{3}\]</p>`,
  'a \\tag on every row of aligned': String.raw`<p>\[\begin{aligned} a &= b \tag{1} \\ d &= e \tag{2}\end{aligned}\]</p>`,
  'align with a \\tag on every row': String.raw`<p>\[\begin{align} a &= b \tag{1}\\ d &= e \tag{2}\end{align}\]</p>`,
  'bare align with numbered rows': String.raw`<p>\begin{align} a &= b \tag{1}\\ d &= e \tag{2}\end{align}</p>`,
  'numbered rows not at the top level': String.raw`<p>\[ x = \left\{\begin{aligned} a &= b \tag{1}\\ d &= e \tag{2}\end{aligned}\right. \]</p>`,
  'eqnarray': String.raw`<p>\[\begin{eqnarray} a &=& b \\ c &=& d \end{eqnarray}\]</p>`,
  'multline': String.raw`<p>\begin{multline} a + b \\ + c \end{multline}</p>`,
  'flalign*': String.raw`<p>\[\begin{flalign*} a &= b \end{flalign*}\]</p>`,
  'alignat keeps its column count': String.raw`<p>\[\begin{alignat}{2} a &= b &\quad c &= d \end{alignat}\]</p>`,
  'equation around aligned': String.raw`<p>\begin{equation}\begin{aligned} a &= b \\ d &= e \end{aligned}\end{equation}</p>`,
  'equation inside \\[ \\]': String.raw`<p>\[\begin{equation} a = b \end{equation}\]</p>`,
  '\\label and \\intertext': String.raw`<p>\[\begin{align} a &= b \label{eq:1} \\ \intertext{and} c &= d \end{align}\]</p>`,
  'trailing \\\\ before \\end': "<p>\\[\n\\begin{aligned}\na &= b \\\\\nd &= e \\\\\n\\end{aligned}\n\\]</p>",
  'less-than followed by a letter': String.raw`<p>\[\begin{aligned} i &<j \\ d &= e \end{aligned}\]</p>`,
  'less-than in an inline formula': String.raw`<p>for all \(0<n\le N\) we have \[ x = 1 \]</p>`,
  '<br> between rows': String.raw`<p>\[\begin{aligned} a &= b \\<br> d &= e \end{aligned}\]</p>`,
  'formula cut into two paragraphs': String.raw`<p>\[\begin{aligned} a &= b \\</p><p> d &= e \end{aligned}\]</p>`,
  '<span> around a row': String.raw`<div class="math">\[\begin{aligned}<span>a &= b</span> \\ d &= e \end{aligned}\]</div>`,
  'inside <pre>': String.raw`<pre>\[\begin{aligned} a &= b \\ d &= e \end{aligned}\]</pre>`,
  'inside <pre><code>': String.raw`<pre><code>\begin{aligned} a &= b \\ d &= e \end{aligned}</code></pre>`,
  'inside \\( \\)': String.raw`<p>see \(\begin{aligned} a &= b \\ d &= e \end{aligned}\) ok</p>`,
  'inside single $ $': String.raw`<p>$\begin{aligned} a &= b \\ d &= e \end{aligned}$</p>`,
  '&amp; as the alignment mark': String.raw`<p>\[\begin{aligned} a &amp;= b \\ d &amp;= e \end{aligned}\]</p>`,
  'with \\left[ \\right]': String.raw`<p>\begin{aligned} a &= \left[ b \right] \\ d &= e \end{aligned}</p>`,
  'an unclosed block (old reflow cut between chunks)': '<p>\\begin{aligned} a &= b \\\\ c &= d</p>',
  'bare cases': String.raw`<p>\begin{cases} 1 & x > 0 \\ 0 & \text{otherwise} \end{cases}</p>`,
};

for (const [name, html] of Object.entries(RENDER_CASES)) {
  test(`renders: ${name}`, () => { assertRenders(html); });
}

test('a bare block next to another \\[ \\] in the same paragraph renders', () => {
  assertRenders(String.raw`<p>We have \[ x = 1 \] and ${ALIGNED}</p>`, { display: 2 });
});

test('a bare block next to $$ $$ renders', () => {
  assertRenders(String.raw`<p>Let $$x=1$$ then ${ALIGNED}</p>`, { display: 2 });
});

test('two bare blocks in one paragraph both render', () => {
  assertRenders(String.raw`<p>\begin{aligned} a &= b \end{aligned} text \begin{aligned} c &= d \end{aligned}</p>`, { display: 2 });
});

test('inline formulas next to a bare block stay inline', () => {
  const r = assertRenders(String.raw`<p>where \(x\) is ${ALIGNED}</p>`);
  assert.equal(r.formulas.filter((f) => !f.display).length, 1);
});

test('numbered rows keep both numbers', () => {
  const r = renderPage(String.raw`<p>\[\begin{aligned} a &= b \tag{1} \\ d &= e \tag{2}\end{aligned}\]</p>`);
  assert.match(r.formulas[0].data, /\\begin\{align\*\}[\s\S]*\\tag\{1\}[\s\S]*\\tag\{2\}[\s\S]*\\end\{align\*\}/);
  assert.equal(katex.renderToString(r.formulas[0].data, { displayMode: true }).match(/class="mord text"/g).length, 2);
});

test('rows without \\tag get no made-up numbers', () => {
  for (const html of [RENDER_CASES['\\label and \\intertext'], RENDER_CASES['eqnarray'], RENDER_CASES['multline'],
    String.raw`<p>\begin{gather} a = b \\ c = d \end{gather}</p>`]) {
    const r = renderPage(html);
    assert.doesNotMatch(katex.renderToString(r.formulas[0].data, { displayMode: true }), /class="tag"/, r.formulas[0].data);
  }
});

test('\\intertext gets a row of its own', () => {
  const r = renderPage(RENDER_CASES['\\label and \\intertext']);
  assert.match(r.formulas[0].data, /\\text\{and\}\\\\ c &= d/);
});

test('numbered rows that cannot become align still show their numbers', () => {
  const r = renderPage(RENDER_CASES['numbered rows not at the top level']);
  assert.match(r.formulas[0].data, /\\text\{\(1\)\}[\s\S]*\\text\{\(2\)\}/);
});

test('a single $ around the block is removed, not shown', () => {
  const r = renderPage(RENDER_CASES['inside single $ $']);
  assert.doesNotMatch(r.visible, /\$/);
});

test('nothing after "<" is lost', () => {
  const r = renderPage(RENDER_CASES['less-than followed by a letter']);
  assert.match(r.formulas[0].data, /i &<j/);
  assert.match(r.formulas[0].data, /d &= e/);
});

const UNCHANGED = {
  'plain prose with $ and a link': '<p>It costs $5 and <a href="https://example.org/?a=1&b=2">more</a>, a < b.</p>',
  'headings and figures': '<h2>2. Method</h2><figure class="ai-figure" data-page="3"><figcaption>Fig. 1</figcaption></figure>',
  'a code sample that is not only math': '<pre><code>\\begin{aligned} a &= b \\end{aligned} % sample\nx = 1</code></pre>',
  'an unclosed \\( does not swallow the next paragraph': '<p>text \\( x</p><p>more \\( y \\) end</p>',
  'a lone \\begin with no \\end': '<p>\\begin{aligned} a &= b \\\\ c &= d</p>',
  'a well-formed document': String.raw`<h2>1 Intro</h2><p>Let \(x\in\mathbb{R}\).</p><p>\[ \begin{aligned} a &= b \\ c &= d \end{aligned} \tag{1} \]</p>`,
};

for (const [name, html] of Object.entries(UNCHANGED)) {
  test(`unchanged: ${name}`, () => { assert.equal(FLMath.repairHTML(html), html); });
}

test('repair is idempotent', () => {
  for (const html of [...Object.values(RENDER_CASES), ...Object.values(UNCHANGED)]) {
    const once = FLMath.repairHTML(html);
    assert.equal(FLMath.repairHTML(once), once, html);
    for (const node of textNodes(once)) assert.equal(FLMath.fixText(FLMath.fixText(node)), FLMath.fixText(node), node);
  }
});

test('the web copy is identical to the iPad copy', () => {
  assert.equal(readFileSync(WEB, 'utf8'), readFileSync(SRC, 'utf8'),
    'copy ipad-app/Sources/MathRepair.js to library-app/public/math-repair.js');
});
