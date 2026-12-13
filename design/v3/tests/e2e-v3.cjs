// V3 研究工作台原型 · 交互自测
// 用法：node tests/e2e-v3.cjs [http://127.0.0.1:8806/v3-atlas.html]
// 依赖：playwright-core（npm i -D playwright-core 或 NODE_PATH 指向已安装位置）；
// 浏览器可执行文件用环境变量 PW_CHROME 指定，否则用 playwright 默认 chromium。
const { chromium } = require('playwright-core');

const URL0 = process.argv[2] || 'http://127.0.0.1:8806/v3-atlas.html';
const ARGS = ['--no-sandbox'].concat(process.env.PW_SINGLE_PROCESS ? ['--single-process', '--no-zygote', '--in-process-gpu', '--enable-features=NetworkServiceInProcess2,NetworkServiceInProcess'] : []);

// [名称, 屏, 设备, 状态, 步骤[], 断言(在页面内执行，返回 true 为通过)]
// 步骤：'选择器' 为点击；['right', '选择器'] 为右键（模拟长按）；['wait', ms]
const CASES = [
  // —— 基线原有交互（不得回归）——
  ['B1 点文献节点切换检查器', 'atlas', 'ipad', 'normal', ['.pnode[data-v=gkx20]'], () => document.querySelector('.fl-insp').textContent.includes('Machine Learning')],
  ['B2 主题聚焦', 'atlas', 'ipad', 'normal', ['.fl-side [data-act=topic][data-v=rmt]'], () => document.querySelectorAll('.pnode.dim').length === 5],
  ['B3 待整理接受', 'atlas', 'ipad', 'normal', ['[data-act=inbox]', '[data-act=file][data-v=mrt10]'], () => document.querySelectorAll('.sugg').length === 1 && !!document.querySelector('.toast')],
  ['B4 iPhone 右滑归档', 'atlas', 'iphone', 'normal', ['[data-act=swipe][data-v=goR]', ['wait', 700]], () => document.querySelectorAll('.tcard').length === 2],
  ['B5 读写分屏收集段落', 'reader', 'ipad', 'normal', ['.rw-doc p[data-v="3"]'], () => document.querySelectorAll('.kcard').length === 4 && !!document.querySelector('.kcard.new')],
  ['B6 问书库引用切换来源', 'ask', 'ipad', 'normal', ['.cite[data-v="bbp17@37"]'], () => document.querySelector('.srcpane').textContent.includes('第 37 页')],
  ['B7 iPhone 引用表单', 'ask', 'iphone', 'normal', ['[data-act=citesheet][data-v="mrt10@6"]'], () => !!document.querySelector('.sheet') && document.querySelector('.sheet').textContent.includes('第 6 页')],
  ['B8 iPhone 比较切换维度', 'matrix', 'iphone', 'normal', ['[data-act=dim][data-v=data]'], () => document.querySelector('.cmpcard:last-child').textContent.includes('模拟证据')],
  // —— M0 补齐的缺口 ——
  ['G-01 iPad 竖屏侧栏浮层', 'atlas', 'ipadp', 'normal', ['.sidetoggle'], () => !!document.querySelector('.fl-side') && !!document.querySelector('.portrait .fl-insp.grid2')],
  ['G-03 iPhone 书库列表', 'library', 'iphone', 'normal', [], () => document.querySelectorAll('.lib-row').length === 8],
  ['G-03 iPhone 书库按主题筛选', 'library', 'iphone', 'normal', ['[data-act=libtopic][data-v=rmt]'], () => document.querySelectorAll('.lib-row').length === 3],
  ['G-04 iPhone 简化地图', 'atlas', 'iphone', 'normal', ['[data-act=phmap]', '.pnode[data-v=lw04]'], () => document.querySelector('.sheet').textContent.includes('Shrunk')],
  ['G-05/G-29 设置与 AI 用量', 'atlas', 'ipad', 'normal', ['[data-act=ov][data-v=settings]'], () => document.querySelector('.formsheet').textContent.includes('AI 用量')],
  ['G-36 用量含重排与翻译', 'atlas', 'ipad', 'normal', ['[data-act=ov][data-v=settings]'], () => { const t = document.querySelector('.formsheet').textContent; return t.includes('重排与翻译') && t.includes('155.7'); }],
  ['G-37 API Key 下一层', 'atlas', 'ipad', 'normal', ['[data-act=ov][data-v=settings]', '[data-v=setkey]', '[data-act=keyshow]', '[data-act=keytest]'], () => { const t = document.querySelector('.formsheet').textContent; return t.includes('sk-demo') && t.includes('连接成功') && t.includes('保存'); }],
  ['G-37 返回设置首层', 'atlas', 'ipad', 'normal', ['[data-act=ov][data-v=settings]', '[data-v=setkey]', '.formsheet [data-v=settings]'], () => document.querySelector('.formsheet').textContent.includes('AI 用量')],
  ['G-37 模型选择与手动输入', 'library', 'iphone', 'normal', ['[data-act=ov][data-v=settings]', '[data-v=setmodel]', '[data-act=setmodelpick][data-v=deepseek-reasoner]', '[data-act=modelmanual]'], () => document.querySelector('.formsheet').textContent.includes('模型 ID')],
  ['G-35 长按文献节点', 'atlas', 'ipad', 'normal', [['right', '.pnode[data-v=lw04]']], () => document.querySelector('.pop').textContent.includes('文献详情')],
  ['G-35 长按书库行', 'library', 'iphone', 'normal', [['right', '.lib-row[data-v=gkx20]']], () => document.querySelector('.pop').textContent.includes('文献详情')],
  ['G-06 导入菜单', 'atlas', 'ipad', 'normal', ['.fl-side [data-act=ov][data-v=import]'], () => document.querySelector('.pop').textContent.includes('从链接导入')],
  ['G-06 从链接导入表单', 'atlas', 'ipad', 'normal', ['.fl-side [data-act=ov][data-v=import]', '.pop [data-v=linkimport]'], () => document.querySelector('.formsheet').textContent.includes('粘贴微信公众号文章')],
  ['G-07 iPad 搜索结果', 'atlas', 'ipad', 'normal', ['.fl-side .search'], () => document.querySelector('.searchpane').textContent.includes('原文段落')],
  ['G-07 iPhone 搜索结果', 'library', 'iphone', 'normal', ['.search'], () => document.querySelector('[data-screen]').textContent.includes('知识卡 · 1')],
  ['G-08 换主题后接受', 'atlas', 'ipad', 'normal', ['[data-act=inbox]', '[data-act=ov][data-doc=mrt10]', '.pop [data-v=rmt]'], () => document.querySelector('.sugg').textContent.includes('随机矩阵与协方差清洗') && document.querySelector('.sugg').textContent.includes('手动选择')],
  ['G-09 稍后不计入角标', 'atlas', 'ipad', 'normal', ['[data-act=inbox]', '[data-act=later][data-v=mrt10]'], () => document.querySelector('.later') && document.querySelector('.fl-side [data-act=inbox] .n').textContent.trim() === '1'],
  ['G-09 iPhone 左滑稍后', 'atlas', 'iphone', 'normal', ['[data-act=swipe][data-v=goL]', ['wait', 700]], () => document.querySelector('.tab .bdg').textContent.trim() === '2'],
  ['G-10 问它限定单篇', 'atlas', 'ipad', 'normal', ['.pnode[data-v=lw04]', '[data-act=askdoc]'], () => document.querySelector('.chat').textContent.includes('Ledoit & Wolf 2004 · 1 篇')],
  ['G-11 同方法连线', 'atlas', 'ipad', 'normal', ['[data-act=rel][data-v=method]'], () => document.querySelectorAll('.edge.method').length === 3],
  ['G-11 我的笔记', 'atlas', 'ipad', 'normal', ['[data-act=rel][data-v=notes]'], () => document.querySelectorAll('.pnode .nb').length === 5],
  ['G-13 长按收进知识卡', 'reader', 'ipad', 'normal', [['right', '.rw-doc p[data-v="2"]'], '.pop [data-act=capture]'], () => document.querySelectorAll('.kcard').length === 4],
  ['G-13 iPhone 收集可撤销', 'reader', 'iphone', 'normal', ['p[data-v="1"]', '.toast [data-act=undocap]'], () => document.querySelector('[data-screen]').textContent.includes('收进知识卡 · 1')],
  ['G-14 新建概念卡', 'reader', 'ipad', 'normal', ['[data-act=ov][data-v=noteadd]', '.pop [data-v=concept]'], () => document.querySelector('.formsheet').textContent.includes('新建知识卡')],
  ['G-14 编辑并删除卡片', 'reader', 'ipad', 'normal', ['.kcard[data-card=q1]', '[data-act=delcard]'], () => !!document.querySelector('.toast')],
  ['G-15 原文选句收进知识卡', 'reader', 'ipad', 'normal', ['[data-act=rmode][data-v=orig]', '[data-act=pdfsel][data-v="2-0"]', '[data-act=pdfcap]'], () => document.querySelectorAll('.kcard').length === 4],
  ['G-16 切换主题笔记', 'reader', 'ipad', 'normal', ['[data-act=ov][data-doc=note]', '.pop [data-v=rp]'], () => document.querySelector('.rw-note').textContent.includes('风险平价与分散化 · 主题笔记')],
  ['G-17 iPhone 高亮模式', 'reader', 'iphone', 'normal', ['[data-act=hlmode]', 'p[data-v="2"]'], () => document.querySelector('[data-screen]').textContent.includes('高亮模式') && document.querySelector('[data-screen]').textContent.includes('收进知识卡 · 1')],
  ['G-18/G-21 单元格编辑', 'matrix', 'ipad', 'normal', ['td.cell[data-key="lp16:method"]', '[data-act=editcell]'], () => !!document.querySelector('.edited')],
  ['G-19 添加维度', 'matrix', 'ipad', 'normal', ['[data-act=ov][data-v=dim]', '[data-act=dimdraft][data-v="样本区间"]', '[data-act=addcol]'], () => document.querySelectorAll('.mx th').length === 5],
  ['G-20 导出菜单', 'matrix', 'ipad', 'normal', ['[data-act=ov][data-v=export]'], () => document.querySelector('.pop').textContent.includes('CSV')],
  ['G-22 iPhone 比较换主题', 'matrix', 'iphone', 'normal', ['[data-act=ov][data-doc=compare]', '.pop [data-v=factor]'], () => document.querySelector('[data-screen]').textContent.includes('因子定价理论 · 3 篇')],
  ['G-23 追问直接发送', 'ask', 'ipad', 'normal', ['[data-act=follow][data-v=rie]', ['wait', 2500]], () => document.querySelectorAll('.msg-u').length === 2 && document.querySelector('.srcpane').textContent.includes('第 41 页')],
  ['G-24 范围选择器', 'ask', 'ipad', 'normal', ['.composer [data-v=scope]', '[data-act=scopeset][data-v=all]'], () => document.querySelector('.chat').textContent.includes('全部书库 · 8 篇')],
  ['G-25 生成对比矩阵', 'ask', 'ipad', 'normal', ['[data-act=genmatrix]'], () => document.querySelector('.mx').textContent.includes('缓解方法')],
  ['G-26 iPhone 更多菜单', 'ask', 'iphone', 'normal', ['[data-act=ov][data-v=more]'], () => document.querySelector('.pop').textContent.includes('历史对话')],
  ['G-27 没有依据的回答', 'ask', 'ipad', 'normal', ['[data-act=follow][data-v=astock]'], () => document.querySelector('.chat').textContent.includes('书库里没有找到相关内容')],
  ['G-28 历史对话', 'ask', 'ipad', 'normal', ['[data-act=ov][data-v=history]'], () => document.querySelector('.pop').textContent.includes('历史对话')],
  ['G-32 空书库 · 地图', 'atlas', 'ipad', 'empty', [], () => document.querySelector('.empty').textContent.includes('从第一篇文献开始') && !document.querySelector('.fl-side [data-act=inbox] .n')],
  ['G-32 空书库 · iPhone 书库', 'library', 'iphone', 'empty', [], () => document.querySelector('[data-screen]').textContent.includes('书库是空的')],
  ['G-30 生成中 · 待整理', 'atlas', 'ipad', 'loading', ['[data-act=inbox]'], () => document.querySelectorAll('.sugg .sk').length >= 2],
  ['G-30 失败 · 矩阵新列', 'matrix', 'ipad', 'error', ['[data-act=ov][data-v=dim]', '[data-act=dimdraft][data-v="资产类别"]', '[data-act=addcol]'], () => document.querySelector('[data-screen]').textContent.includes('抽取失败')],
  ['G-27 无 API Key · 问书库', 'ask', 'ipad', 'nokey', [], () => document.querySelector('.composer').textContent.includes('需要先设置 API Key')],
  ['T-X8 离线横幅', 'matrix', 'iphone', 'offline', [], () => document.querySelector('.banner').textContent.includes('离线')],
  ['G-34 作者简称统一', 'atlas', 'ipad', 'normal', [], () => [...document.querySelectorAll('.pnode .lbl')].map(x => x.textContent).includes('Gu 等 2020')],
];
// 反向检查：演示专用内容不得出现（TODO 第 4.9 节）
const NEGATIVE = [
  ['不得出现「再演示一次」', 'atlas', 'iphone', 'normal', ['[data-act=swipe][data-v=goR]', ['wait', 600], '[data-act=swipe][data-v=goR]', ['wait', 600], '[data-act=swipe][data-v=goR]', ['wait', 700]], () => document.querySelector('[data-screen]').textContent.includes('收件箱清空') && !document.querySelector('[data-screen]').textContent.includes('再演示一次')],
  ['不得出现「示例原文段落」说明', 'ask', 'ipad', 'normal', [], () => !document.querySelector('.srcpane').textContent.includes('界面演示用改写')],
  ['读写分屏不得出现侧栏', 'reader', 'ipad', 'normal', [], () => !document.querySelector('.fl-side')],
];

(async () => {
  const b = await chromium.launch({ executablePath: process.env.PW_CHROME || undefined, args: ARGS });
  const p = await b.newPage({ viewport: { width: 1700, height: 1100 } });
  let errs = []; p.on('pageerror', e => errs.push(e.message));
  let fail = 0;
  for (const [name, s, d, st, steps, ok] of [...CASES, ...NEGATIVE]) {
    errs = [];
    let res = 'ok';
    try {
      await p.goto(`${URL0}?s=${s}&d=${d}&st=${st}`, { waitUntil: 'load' });
      await p.waitForTimeout(200);
      for (const step of steps) {
        if (Array.isArray(step) && step[0] === 'wait') { await p.waitForTimeout(step[1]); continue; }
        const [btn, sel] = Array.isArray(step) ? step : ['left', step];
        await p.click(`[data-screen=${d}] ${sel}`, { timeout: 3000, button: btn });
        await p.waitForTimeout(250);
      }
      if (!(await p.evaluate(ok))) res = 'FAIL';
    } catch (e) { res = 'ERR ' + e.message.split('\n')[0]; }
    if (errs.length) res += ' pageerror: ' + errs.join(' | ');
    if (res !== 'ok') fail++;
    console.log(`${res === 'ok' ? '✓' : '✗'} ${name}${res === 'ok' ? '' : ' — ' + res}`);
  }
  console.log(`\n${CASES.length + NEGATIVE.length - fail}/${CASES.length + NEGATIVE.length} 通过`);
  await b.close();
  process.exit(fail ? 1 : 0);
})();
