// 生成 V3 设计基线截图（1:1 原尺寸，便于与实现逐像素对比）
// 用法：node tests/baseline-v3.cjs <原型 URL> <输出目录>
// 依赖与 e2e-v3.cjs 相同（playwright-core；PW_CHROME 指定浏览器）
const { chromium } = require('playwright-core');
const fs = require('fs');

const [URL0, OUT] = process.argv.slice(2);
if (!URL0 || !OUT) { console.error('用法：node tests/baseline-v3.cjs <URL> <输出目录>'); process.exit(2); }
fs.mkdirSync(OUT, { recursive: true });
const ARGS = ['--no-sandbox'].concat(process.env.PW_SINGLE_PROCESS ? ['--single-process', '--no-zygote', '--in-process-gpu', '--enable-features=NetworkServiceInProcess2,NetworkServiceInProcess'] : []);

const SCREENS = ['atlas', 'reader', 'matrix', 'ask', 'library'];
const SHOTS = [];
// 1) 每屏 × 三种设备 × 浅/深（正常状态）
for (const dark of [0, 1]) for (const d of ['ipad', 'ipadp', 'iphone']) for (const s of SCREENS) SHOTS.push([`${s}-${d}-${dark ? 'dark' : 'light'}`, s, d, 'normal', dark, []]);
// 2) 状态：空书库 / 生成中 / 失败 / 无 Key / 离线（iPad 横屏与 iPhone，浅色）
for (const st of ['empty', 'loading', 'error', 'nokey', 'offline']) for (const d of ['ipad', 'iphone']) for (const s of SCREENS) {
  const pre = st !== 'empty' && st !== 'offline' && s === 'atlas' && d === 'ipad' ? ['[data-act=inbox]'] : [];
  const pre2 = (st === 'loading' || st === 'error') && s === 'matrix' && d === 'ipad' ? ['[data-act=ov][data-v=dim]', '[data-act=dimdraft][data-v="样本区间"]', '[data-act=addcol]'] : [];
  const pre3 = st !== 'empty' && st !== 'offline' && s === 'reader' ? [d === 'ipad' ? '.rw-doc p[data-v="2"]' : 'p[data-v="2"]'] : [];
  SHOTS.push([`state-${st}-${s}-${d}`, s, d, st, 0, [...pre, ...pre2, ...pre3]]);
}
// 3) 关键交互状态（浅色）
const I = (name, s, d, steps, wait) => SHOTS.push([name, s, d, 'normal', 0, steps, wait]);
I('ix-atlas-ipad-node-gkx20', 'atlas', 'ipad', ['.pnode[data-v=gkx20]']);
I('ix-atlas-ipad-topic-focus', 'atlas', 'ipad', ['.fl-side [data-act=topic][data-v=rmt]']);
I('ix-atlas-ipad-inbox', 'atlas', 'ipad', ['[data-act=inbox]']);
I('ix-atlas-ipad-change-topic', 'atlas', 'ipad', ['[data-act=inbox]', '[data-act=ov][data-doc=mrt10]']);
I('ix-atlas-ipad-later', 'atlas', 'ipad', ['[data-act=inbox]', '[data-act=later][data-v=mrt10]']);
I('ix-atlas-ipad-rel-cite', 'atlas', 'ipad', ['[data-act=rel][data-v=cite]']);
I('ix-atlas-ipad-rel-method', 'atlas', 'ipad', ['[data-act=rel][data-v=method]']);
I('ix-atlas-ipad-rel-notes', 'atlas', 'ipad', ['[data-act=rel][data-v=notes]']);
I('ix-atlas-ipad-import', 'atlas', 'ipad', ['.fl-side [data-act=ov][data-v=import]']);
I('ix-atlas-ipad-linkimport', 'atlas', 'ipad', ['.fl-side [data-act=ov][data-v=import]', '.pop [data-v=linkimport]']);
I('ix-atlas-ipad-settings', 'atlas', 'ipad', ['[data-act=ov][data-v=settings]']);
I('ix-atlas-ipad-settings-key', 'atlas', 'ipad', ['[data-act=ov][data-v=settings]', '[data-v=setkey]']);
I('ix-atlas-ipad-settings-model', 'atlas', 'ipad', ['[data-act=ov][data-v=settings]', '[data-v=setmodel]']);
I('ix-atlas-ipad-detail-menu', 'atlas', 'ipad', [['right', '.pnode[data-v=lw04]']]);
I('ix-library-iphone-settings', 'library', 'iphone', ['[data-act=ov][data-v=settings]']);
I('ix-library-iphone-settings-key', 'library', 'iphone', ['[data-act=ov][data-v=settings]', '[data-v=setkey]']);
I('ix-library-iphone-settings-model', 'library', 'iphone', ['[data-act=ov][data-v=settings]', '[data-v=setmodel]', '[data-act=modelmanual]']);
I('ix-atlas-ipad-search', 'atlas', 'ipad', ['.fl-side .search']);
I('ix-atlas-ipadp-sidebar', 'atlas', 'ipadp', ['.sidetoggle']);
I('ix-atlas-iphone-map', 'atlas', 'iphone', ['[data-act=phmap]']);
I('ix-atlas-iphone-change-topic', 'atlas', 'iphone', ['.tcard:last-child [data-act=ov][data-v=topic]']);
I('ix-atlas-iphone-swipe-left', 'atlas', 'iphone', ['[data-act=swipe][data-v=goL]'], 200);
I('ix-atlas-iphone-done', 'atlas', 'iphone', ['[data-act=swipe][data-v=goR]', ['wait', 600], '[data-act=swipe][data-v=goL]', ['wait', 600], '[data-act=swipe][data-v=goR]', ['wait', 700]]);
I('ix-reader-ipad-captured', 'reader', 'ipad', ['.rw-doc p[data-v="2"]'], 700);
I('ix-reader-ipad-orig-select', 'reader', 'ipad', ['[data-act=rmode][data-v=orig]', '[data-act=pdfsel][data-v="2-0"]']);
I('ix-reader-ipad-dual', 'reader', 'ipad', ['[data-act=rmode][data-v=dual]']);
I('ix-reader-ipad-noteadd', 'reader', 'ipad', ['[data-act=ov][data-v=noteadd]']);
I('ix-reader-ipad-card-editor', 'reader', 'ipad', ['.kcard[data-card=q1]']);
I('ix-reader-ipad-switch-topic', 'reader', 'ipad', ['[data-act=ov][data-doc=note]']);
I('ix-reader-iphone-captured', 'reader', 'iphone', ['p[data-v="1"]'], 700);
I('ix-reader-iphone-highlight', 'reader', 'iphone', ['[data-act=hlmode]', 'p[data-v="2"]']);
I('ix-matrix-ipad-adddim', 'matrix', 'ipad', ['[data-act=ov][data-v=dim]', '[data-act=dimdraft][data-v="样本区间"]']);
I('ix-matrix-ipad-newcol', 'matrix', 'ipad', ['[data-act=ov][data-v=dim]', '[data-act=dimdraft][data-v="样本区间"]', '[data-act=addcol]'], 1500);
I('ix-matrix-ipad-cell', 'matrix', 'ipad', ['td.cell[data-key="lp16:method"]']);
I('ix-matrix-ipad-export', 'matrix', 'ipad', ['[data-act=ov][data-v=export]']);
I('ix-matrix-iphone-topic', 'matrix', 'iphone', ['[data-act=ov][data-doc=compare]']);
I('ix-ask-ipad-cite3', 'ask', 'ipad', ['.cite[data-v="bbp17@37"]']);
I('ix-ask-ipad-scope', 'ask', 'ipad', ['.composer [data-v=scope]']);
I('ix-ask-ipad-history', 'ask', 'ipad', ['[data-act=ov][data-v=history]']);
I('ix-ask-ipad-no-evidence', 'ask', 'ipad', ['[data-act=follow][data-v=astock]']);
I('ix-ask-ipad-follow-rie', 'ask', 'ipad', ['[data-act=follow][data-v=rie]', ['wait', 2500]]);
I('ix-ask-iphone-sheet', 'ask', 'iphone', ['[data-act=citesheet][data-v="mrt10@6"]']);
I('ix-ask-iphone-more', 'ask', 'iphone', ['[data-act=ov][data-v=more]']);
I('ix-library-iphone-search', 'library', 'iphone', ['.search']);
I('ix-library-iphone-topic', 'library', 'iphone', ['[data-act=libtopic][data-v=rmt]']);

(async () => {
  const b = await chromium.launch({ executablePath: process.env.PW_CHROME || undefined, args: ARGS });
  const p = await b.newPage({ viewport: { width: 2000, height: 1600 }, deviceScaleFactor: 1 });
  for (const [name, s, d, st, dark, steps, wait] of SHOTS) {
    await p.goto(`${URL0}?s=${s}&d=${d}&st=${st}&dark=${dark}`, { waitUntil: 'networkidle' });
    await p.evaluate(() => { const n = document.querySelector('#opt [data-o=notes]'); if (n && n.classList.contains('on')) n.click(); });
    await p.waitForTimeout(250);
    for (const step of steps) {
      if (Array.isArray(step) && step[0] === 'right') { await p.click(`[data-screen=${d}] ${step[1]}`, { timeout: 3000, button: 'right' }); await p.waitForTimeout(wait || 350); continue; }
      if (Array.isArray(step)) { await p.waitForTimeout(step[1]); continue; }
      await p.click(`[data-screen=${d}] ${step}`, { timeout: 3000 });
      await p.waitForTimeout(wait || 350);
    }
    await p.locator(`[data-screen=${d}]`).screenshot({ path: `${OUT}/${name}.png`, animations: 'disabled' });
  }
  console.log(`已生成 ${SHOTS.length} 张`);
  await b.close();
})();
