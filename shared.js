/* 学术骇客 · UI/UE 方案原型 — 共享数据、图标与外壳挂载 */
(function () {
  // ───────── 图标（SF Symbols 风格的线性图标，24 网格） ─────────
  const P = {
    back: '<path d="M15 5l-7 7 7 7"/>',
    fwd: '<path d="M9 5l7 7-7 7"/>',
    down: '<path d="M6 9l6 6 6-6"/>',
    up: '<path d="M6 15l6-6 6 6"/>',
    sidebar: '<rect x="3" y="4.5" width="18" height="15" rx="3"/><path d="M9.5 4.5v15M5.5 8h2M5.5 11h2"/>',
    search: '<circle cx="10.5" cy="10.5" r="6.5"/><path d="M15.5 15.5L20 20"/>',
    plus: '<path d="M12 5v14M5 12h14"/>',
    more: '<circle cx="6" cy="12" r="1.3" fill="currentColor"/><circle cx="12" cy="12" r="1.3" fill="currentColor"/><circle cx="18" cy="12" r="1.3" fill="currentColor"/>',
    sort: '<path d="M7 4v16M3.5 16.5L7 20l3.5-3.5M17 20V4M13.5 7.5L17 4l3.5 3.5"/>',
    grid: '<rect x="4" y="4" width="7" height="7" rx="1.6"/><rect x="13" y="4" width="7" height="7" rx="1.6"/><rect x="4" y="13" width="7" height="7" rx="1.6"/><rect x="13" y="13" width="7" height="7" rx="1.6"/>',
    list: '<path d="M9 6h11M9 12h11M9 18h11"/><circle cx="4.5" cy="6" r="1" fill="currentColor"/><circle cx="4.5" cy="12" r="1" fill="currentColor"/><circle cx="4.5" cy="18" r="1" fill="currentColor"/>',
    sparkles: '<path d="M11 3.5l1.7 4.6 4.6 1.7-4.6 1.7L11 16.1l-1.7-4.6-4.6-1.7 4.6-1.7z"/><path d="M18 14.5l.8 2 2 .8-2 .8-.8 2-.8-2-2-.8 2-.8z"/>',
    book: '<path d="M12 6.5C10 5 7 4.5 3.5 5v13c3.5-.5 6.5 0 8.5 1.5 2-1.5 5-2 8.5-1.5V5C17 4.5 14 5 12 6.5zM12 6.5v13"/>',
    books: '<rect x="3.5" y="4" width="4" height="16" rx="1"/><rect x="8.5" y="4" width="4" height="16" rx="1"/><path d="M14 5.2l3.8-1 3.7 14.6-3.8 1z"/>',
    doc: '<path d="M7 3h7l5 5v12a1 1 0 01-1 1H7a1 1 0 01-1-1V4a1 1 0 011-1z"/><path d="M14 3v5h5M9 13h6M9 16.5h6"/>',
    hl: '<path d="M14.5 4.5l5 5-8 8H6.5v-5z"/><path d="M4 20.5h16"/>',
    pencil: '<path d="M16 4l4 4L9 19l-5 1 1-5z"/><path d="M13.5 6.5l4 4"/>',
    note: '<rect x="4" y="3.5" width="16" height="17" rx="2.5"/><path d="M8 8.5h8M8 12h8M8 15.5h5"/>',
    translate: '<path d="M4 5.5h9M8.5 3.5v2M6 5.5c.6 3 3 5.5 6 6.5M11 5.5c-.6 3-3 5.5-6 6.5"/><path d="M12.5 20.5l4-9 4 9M13.8 17.5h5.4"/>',
    textsize: '<path d="M3.5 19l4.5-12 4.5 12M5.2 14.5h5.6M14 19l3.3-8.5 3.2 8.5M15 16.5h4.6"/>',
    share: '<path d="M12 3.5v11M8 7.5l4-4 4 4"/><path d="M7 11H5.5a1 1 0 00-1 1v7.5a1 1 0 001 1h13a1 1 0 001-1V12a1 1 0 00-1-1H17"/>',
    star: '<path d="M12 3.8l2.5 5.2 5.7.8-4.1 4 1 5.6L12 16.7l-5.1 2.7 1-5.6-4.1-4 5.7-.8z"/>',
    starf: '<path fill="currentColor" d="M12 3.8l2.5 5.2 5.7.8-4.1 4 1 5.6L12 16.7l-5.1 2.7 1-5.6-4.1-4 5.7-.8z"/>',
    check: '<circle cx="12" cy="12" r="8.5"/><path d="M8 12.3l2.7 2.7L16.2 9.4"/>',
    checkf: '<circle cx="12" cy="12" r="9" fill="currentColor" stroke="none"/><path d="M8 12.3l2.7 2.7L16.2 9.4" stroke="#fff"/>',
    tag: '<path d="M3.5 12.2V4.5a1 1 0 011-1h7.7l8.3 8.3a1 1 0 010 1.4l-7.1 7.1a1 1 0 01-1.4 0z"/><circle cx="8" cy="8" r="1.4"/>',
    folder: '<path d="M3.5 7a1.5 1.5 0 011.5-1.5h4.5l2 2.2H19a1.5 1.5 0 011.5 1.5v8.3a1.5 1.5 0 01-1.5 1.5H5a1.5 1.5 0 01-1.5-1.5z"/>',
    clock: '<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/>',
    bubble: '<path d="M20 11.5c0 4-3.6 7-8 7-1.2 0-2.3-.2-3.3-.6L4.5 19.5l1.2-3.4C4.6 14.8 4 13.2 4 11.5c0-4 3.6-7 8-7s8 3 8 7z"/>',
    graph: '<circle cx="6" cy="7" r="2.3"/><circle cx="18" cy="6" r="2.3"/><circle cx="12" cy="17.5" r="2.3"/><circle cx="19" cy="15.5" r="1.6"/><path d="M8.2 7.6l7.6-1.2M7.2 9l3.7 6.5M16.9 8l-3.8 7.6M14.3 17.2l3.2-1.3"/>',
    table: '<rect x="3.5" y="4.5" width="17" height="15" rx="2"/><path d="M3.5 9.5h17M3.5 14.5h17M9.5 4.5v15"/>',
    tray: '<path d="M3.5 13.5l2.4-7.6a1.5 1.5 0 011.4-1.1h9.4a1.5 1.5 0 011.4 1.1l2.4 7.6v5a1.5 1.5 0 01-1.5 1.5H5a1.5 1.5 0 01-1.5-1.5z"/><path d="M3.5 13.5H8l1.5 2.5h5l1.5-2.5h4.5"/>',
    gear: '<circle cx="12" cy="12" r="3"/><path d="M12 2.8v2.4M12 18.8v2.4M2.8 12h2.4M18.8 12h2.4M5.5 5.5l1.7 1.7M16.8 16.8l1.7 1.7M5.5 18.5l1.7-1.7M16.8 7.2l1.7-1.7"/>',
    x: '<path d="M6.5 6.5l11 11M17.5 6.5l-11 11"/>',
    link: '<path d="M10 14a4 4 0 005.7 0l3-3a4 4 0 00-5.7-5.7l-1.2 1.2"/><path d="M14 10a4 4 0 00-5.7 0l-3 3a4 4 0 005.7 5.7l1.2-1.2"/>',
    ext: '<path d="M14 4.5h5.5V10M19.5 4.5L11 13M18 14v4.5a1 1 0 01-1 1H5.5a1 1 0 01-1-1V7a1 1 0 011-1H10"/>',
    quote: '<path d="M5 17.5c2.5-1 3.5-3 3.5-5.5H5V6.5h5.5v5.5c0 3.5-1.8 6-5.5 7zM13.5 17.5c2.5-1 3.5-3 3.5-5.5h-3.5V6.5H19v5.5c0 3.5-1.8 6-5.5 7z"/>',
    person: '<circle cx="12" cy="8" r="3.8"/><path d="M4.5 20c.8-4 3.8-6 7.5-6s6.7 2 7.5 6"/>',
    wand: '<path d="M4 20L15 9M13 7l4 4"/><path d="M17.5 3.5v3M16 5h3M20 9v2M19 10h2"/>',
    toc: '<path d="M4 6h3M4 12h3M4 18h3M10 6h10M10 12h10M10 18h10"/>',
    layers: '<path d="M12 4l8.5 4.5L12 13 3.5 8.5z"/><path d="M3.5 12.5L12 17l8.5-4.5M3.5 16.5L12 21l8.5-4.5"/>',
    split: '<rect x="3.5" y="4.5" width="17" height="15" rx="2.5"/><path d="M12 4.5v15"/>',
    pages: '<rect x="3.5" y="5" width="8" height="14" rx="1.2"/><rect x="12.5" y="5" width="8" height="14" rx="1.2"/>',
    inspector: '<rect x="3.5" y="4.5" width="17" height="15" rx="3"/><path d="M14.5 4.5v15M16.8 8h1.6M16.8 11h1.6"/>',
    bolt: '<path d="M13 3L5 13.5h6L10 21l8-10.5h-6z"/>',
    arrowup: '<path d="M12 19V5M6 11l6-6 6 6"/>',
    mic: '<rect x="9" y="3.5" width="6" height="11" rx="3"/><path d="M5.5 11.5a6.5 6.5 0 0013 0M12 18v2.5"/>',
    archive: '<rect x="3.5" y="4.5" width="17" height="4" rx="1"/><path d="M5 8.5v10a1 1 0 001 1h12a1 1 0 001-1v-10M10 12.5h4"/>',
    trash: '<path d="M4.5 6.5h15M9.5 6.5V4.5h5v2M6.5 6.5l1 13h9l1-13"/>',
    moon: '<path d="M19.5 14.5A8 8 0 019.5 4.5a8 8 0 1010 10z"/>',
    pin: '<path d="M9 3.5h6l-1 6 3.5 3H6.5L10 9.5z"/><path d="M12 12.5v8"/>',
    eye: '<path d="M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z"/><circle cx="12" cy="12" r="3"/>',
    hand: '<path d="M8 13V6a1.5 1.5 0 013 0v5M11 11V4.5a1.5 1.5 0 013 0V11M14 11V6a1.5 1.5 0 013 0v7c0 4-2.5 7-6 7-2.5 0-4-1.2-5.5-3.5L4 13.5a1.5 1.5 0 012.5-1.6L8 14"/>',
  };
  const icon = (n, cls = '') => `<svg class="ico ${cls}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round">${P[n] || ''}</svg>`;

  // ───────── 示例书库（量化金融经典文献；摘要/归纳为界面演示用的概述性改写） ─────────
  const TOPICS = [
    { id: 'factor', name: '因子定价理论', color: '#5856d6' },
    { id: 'mimic', name: '因子模拟组合', color: '#ff9500' },
    { id: 'rmt', name: '随机矩阵与协方差清洗', color: '#30b0c7' },
    { id: 'rp', name: '风险平价与分散化', color: '#ff2d55' },
    { id: 'ml', name: '机器学习资产定价', color: '#34c759' },
  ];
  const PAPERS = [
    { id: 'ff93', title: 'Common Risk Factors in the Returns on Stocks and Bonds', short: 'Fama & French 1993', authors: ['Eugene F. Fama', 'Kenneth R. French'], year: 1993, venue: 'Journal of Financial Economics', type: '论文', pages: 56, progress: .62, status: 'reading', topics: ['factor', 'mimic'], tags: ['三因子', 'SMB', 'HML'], fav: true, opened: '刚刚', added: '11月28日', hl: 7, notes: 3,
      zh: '股票与债券收益中的共同风险因子',
      tldr: '市场、规模、价值三个股票因子加上期限、违约两个债券因子，可解释股票和债券组合收益的大部分变动。',
      method: '1963–1991 美股与债券月度数据；2×3 规模/账面市值比分组构造 SMB、HML；时间序列回归', data: 'NYSE/AMEX/NASDAQ 股票，政府与公司债', finding: '三因子回归 R² 普遍接近或高于 0.9，多数组合截距接近 0' },
    { id: 'gkx20', title: 'Empirical Asset Pricing via Machine Learning', short: 'Gu, Kelly & Xiu 2020', authors: ['Shihao Gu', 'Bryan Kelly', 'Dacheng Xiu'], year: 2020, venue: 'Review of Financial Studies', type: '论文', pages: 47, progress: .18, status: 'reading', topics: ['ml', 'factor'], tags: ['神经网络', '树模型', '预测'], fav: false, opened: '昨天', added: '11月20日', hl: 2, notes: 1,
      zh: '基于机器学习的实证资产定价',
      tldr: '在大规模特征集上比较多种机器学习方法预测个股收益，树模型与神经网络显著优于线性模型，主要收益来自非线性交互。',
      method: '线性/正则化回归、PCR/PLS、随机森林、梯度提升、神经网络对比', data: '约 3 万只美股，900+ 预测变量，1957–2016', finding: '神经网络与树模型样本外 R² 与多空组合夏普比率最高；动量、流动性、波动率类特征最重要' },
    { id: 'lw04', title: 'Honey, I Shrunk the Sample Covariance Matrix', short: 'Ledoit & Wolf 2004', authors: ['Olivier Ledoit', 'Michael Wolf'], year: 2004, venue: 'Journal of Portfolio Management', type: '论文', pages: 22, progress: 1, status: 'read', topics: ['rmt'], tags: ['收缩估计', '协方差'], fav: true, opened: '3天前', added: '10月02日', hl: 11, notes: 4,
      zh: '亲爱的，我把样本协方差矩阵收缩了',
      tldr: '资产数接近样本长度时样本协方差误差极大；向结构化目标做最优收缩可显著改善组合优化。',
      method: '样本协方差向常相关目标收缩，解析求解最优收缩强度', data: '美股月度收益', finding: '收缩估计构建的最小方差组合样本外波动更低、跟踪误差更小' },
    { id: 'bbp17', title: 'Cleaning Large Correlation Matrices: Tools from Random Matrix Theory', short: 'Bun, Bouchaud & Potters 2017', authors: ['Joël Bun', 'Jean-Philippe Bouchaud', 'Marc Potters'], year: 2017, venue: 'Physics Reports', type: '综述', pages: 109, progress: .34, status: 'reading', topics: ['rmt'], tags: ['RMT', 'RIE', '特征值'], fav: false, opened: '5天前', added: '10月15日', hl: 5, notes: 2,
      zh: '清洗大型相关矩阵：随机矩阵理论工具',
      tldr: '系统综述用随机矩阵理论清洗高维相关矩阵的方法，旋转不变估计（RIE）在样本外风险上表现最好。',
      method: '随机矩阵理论、Marchenko–Pastur 分布、旋转不变估计、特征值裁剪对比', data: '美股日收益与模拟数据', finding: 'RIE 优于特征值裁剪与线性收缩，能显著降低样本外实现风险' },
    { id: 'mrt10', title: 'The Properties of Equally Weighted Risk Contribution Portfolios', short: 'Maillard, Roncalli & Teïletche 2010', authors: ['Sébastien Maillard', 'Thierry Roncalli', 'Jérôme Teïletche'], year: 2010, venue: 'Journal of Portfolio Management', type: '论文', pages: 23, progress: 0, status: 'unread', topics: ['rp'], tags: ['ERC', '风险预算'], fav: false, opened: null, added: '12月10日', hl: 0, notes: 0,
      zh: '等风险贡献组合的性质',
      tldr: '等风险贡献（ERC）组合不依赖预期收益，其波动率介于最小方差组合与等权组合之间。',
      method: '解析推导 + 数值优化求解 ERC 权重', data: '全球股票、债券、商品指数', finding: 'σ(MV) ≤ σ(ERC) ≤ σ(1/N)；ERC 在分散度与稳定性上折中较好' },
    { id: 'lp16', title: 'Building Diversified Portfolios that Outperform Out of Sample', short: 'López de Prado 2016', authors: ['Marcos López de Prado'], year: 2016, venue: 'Journal of Portfolio Management', type: '论文', pages: 31, progress: 0, status: 'unread', topics: ['rp', 'rmt'], tags: ['HRP', '层次聚类'], fav: false, opened: null, added: '12月11日', hl: 0, notes: 0,
      zh: '构建样本外更优的分散化组合',
      tldr: '层次风险平价（HRP）用聚类与递归二分配权，无需对协方差矩阵求逆，样本外比均值方差更稳健。',
      method: '树状聚类 → 准对角化 → 递归二分；蒙特卡洛对比 CLA 与 IVP', data: '模拟数据', finding: 'HRP 的样本外方差低于 CLA 与逆方差组合' },
    { id: 'hlz16', title: '… and the Cross-Section of Expected Returns', short: 'Harvey, Liu & Zhu 2016', authors: ['Campbell R. Harvey', 'Yan Liu', 'Heqing Zhu'], year: 2016, venue: 'Review of Financial Studies', type: '论文', pages: 64, progress: .08, status: 'reading', topics: ['factor'], tags: ['多重检验', 't 统计量'], fav: false, opened: '1周前', added: '09月21日', hl: 1, notes: 0,
      zh: '……与预期收益横截面',
      tldr: '在数百个已发表因子的多重检验框架下，新因子的 t 统计量门槛应提高到约 3.0。',
      method: 'Bonferroni、Holm、BHY 等多重检验调整', data: '316 个已发表因子', finding: '大量已发表因子可能是假发现；建议 t > 3.0' },
    { id: 'jt93', title: 'Returns to Buying Winners and Selling Losers', short: 'Jegadeesh & Titman 1993', authors: ['Narasimhan Jegadeesh', 'Sheridan Titman'], year: 1993, venue: 'Journal of Finance', type: '论文', pages: 28, progress: 1, status: 'read', topics: ['mimic'], tags: ['动量', '反转'], fav: false, opened: '2周前', added: '08月30日', hl: 6, notes: 2,
      zh: '买入赢家卖出输家的收益',
      tldr: '买入过去 3–12 个月赢家、卖出输家的策略在随后 3–12 个月获得显著超额收益（动量效应）。',
      method: '按过去 J 个月收益排序构造多空组合，持有 K 个月', data: '1965–1989 NYSE/AMEX', finding: '6–6 策略月均超额约 1%；部分收益在之后两年回吐' },
  ];
  const byId = Object.fromEntries(PAPERS.map(p => [p.id, p]));
  const topic = id => TOPICS.find(t => t.id === id);

  // Fama-French 1993 阅读示例（概述性改写，非原文）
  const READER = {
    paper: 'ff93',
    section: '1. Introduction',
    paras: [
      { en: ['We document that a small set of common factors explains much of the variation in stock and bond returns.', 'For stocks, a market factor is joined by two factors tied to firm size and to the ratio of book equity to market equity.', 'For bonds, the relevant factors capture term and default risk.'],
        zh: '本文发现，少数几个共同因子即可解释股票与债券收益的大部分变动。股票方面，除市场因子外，还有与公司规模和账面市值比相关的两个因子；债券方面，相关因子刻画期限风险与违约风险。' },
      { en: ['To mimic the risk factors related to size and book-to-market equity, we form six portfolios from the intersection of two size groups and three book-to-market groups.', 'Monthly value-weighted returns on the six portfolios are computed from July of year t to June of t+1.'],
        zh: '为构造与规模和账面市值比相关的模拟因子，我们将两个规模组与三个账面市值比组交叉形成六个组合，并计算其自 t 年 7 月至 t+1 年 6 月的市值加权月收益。' },
      { en: ['SMB (small minus big) is the difference between the average return on the three small-stock portfolios and the average return on the three big-stock portfolios.', 'HML (high minus low) is defined analogously, as the spread between the high and low book-to-market portfolios.'],
        zh: 'SMB（小减大）为三个小盘组合与三个大盘组合平均收益之差；HML（高减低）同理，为高、低账面市值比组合的收益差。' },
      { math: 'R<sub>i</sub>(t) − RF(t) = a<sub>i</sub> + b<sub>i</sub>[RM(t) − RF(t)] + s<sub>i</sub>SMB(t) + h<sub>i</sub>HML(t) + e<sub>i</sub>(t)', n: '(1)' },
      { en: ['In time-series regressions on 25 stock portfolios, the slopes on SMB and HML are reliably different from zero.', 'The three-factor model leaves intercepts close to zero for most portfolios, which suggests it captures the cross-section of average returns.'],
        zh: '在对 25 个股票组合的时间序列回归中，SMB 与 HML 的系数显著不为零。三因子模型使多数组合的截距接近零，说明它较好地刻画了平均收益的横截面差异。' },
      { en: ['The results suggest that, at least for the portfolios examined here, size and book-to-market proxy for sensitivity to common risk factors in returns.', 'Bond-market factors, in turn, link the stock and bond markets through shared term and default exposures.'],
        zh: '结果表明，至少就本文所考察的组合而言，规模与账面市值比反映了对收益中共同风险因子的敏感度；债券市场因子则通过共同的期限与违约暴露把股票和债券市场联系起来。' },
    ],
    insight: {
      main: '以 1963–1991 年美国股票与债券月度数据，构造市场、规模（SMB）、价值（HML）三个股票因子与期限（TERM）、违约（DEF）两个债券因子，并用时间序列回归检验其解释力。',
      findings: ['三个股票因子可解释股票组合收益的大部分时间序列变动，回归 R² 多数接近或高于 0.9。', '多数测试组合截距接近零，三因子模型较好地解释了平均收益的横截面差异。', '期限与违约因子解释了债券收益，并把股票与债券市场联系起来。'],
    },
    toc: ['摘要', '1. Introduction', '2. The inputs', '3. The return-generating factors', '4. Common variation in returns', '5. The cross-section of average returns', '6. Summary and interpretation'],
    highlights: [
      { c: 'y', p: 3, text: 'a small set of common factors explains much of the variation in stock and bond returns', note: '核心论断：5 因子覆盖股票和债券' },
      { c: 'g', p: 8, text: 'six portfolios from the intersection of two size groups and three book-to-market groups', note: '2×3 分组——A 股复现时注意壳价值污染小盘组' },
      { c: 'b', p: 9, text: 'SMB (small minus big) is the difference between the average return…', note: '' },
      { c: 'p', p: 19, text: 'leaves intercepts close to zero for most portfolios', note: '对照 HLZ16：t 门槛应 > 3' },
    ],
  };

  // ───────── 封面缩略图（模拟 PDF 首页） ─────────
  function cover(p, w, opts = {}) {
    const h = Math.round(w * 1.32);
    const fs = Math.max(4, w * 0.075);
    const t = (opts.color ? `<div class="band" style="background:${topic(p.topics[0]).color}"></div>` : '');
    const lines = n => Array.from({ length: n }, (_, i) => `<i class="ln" style="width:${88 + ((i * 37) % 12)}%"></i>`).join('');
    return `<div class="cover" style="width:${w}px;height:${h}px;padding:${Math.round(w*.09)}px ${Math.round(w*.09)}px 0;gap:${Math.max(2,Math.round(w*.035))}px">${t}
      <div class="ct-title" style="font-size:${fs}px">${p.title.length > 60 ? p.title.slice(0, 58) + '…' : p.title}</div>
      <div class="ct-auth" style="font-size:${fs * .62}px">${p.authors.slice(0, 2).join(', ')}</div>
      <i class="ln s"></i><i class="ln s" style="width:60%"></i>
      <div class="cols"><div>${lines(7)}</div><div>${lines(7)}</div></div></div>`;
  }

  // ───────── 外壳：设备缩放、切换、深色、注释 ─────────
  const DEV = { ipad: { w: 1376, h: 1032, pad: 14, name: 'iPad Pro 13″ · 横屏' }, ipadp: { w: 1032, h: 1376, pad: 14, name: 'iPad Pro 13″ · 竖屏' }, iphone: { w: 402, h: 874, pad: 12, name: 'iPhone 17 Pro' } };
  const sbar = (dev) => dev !== 'iphone'
    ? `<div class="sb"><span>9:41 &nbsp;12月12日周六</span><span class="r">${icon('bolt')} 100% <i class="bat"></i></span></div>`
    : `<div class="island"></div><div class="sb"><span>9:41</span><span class="r">5G <i class="bat"></i></span></div>`;

  function mount(cfg) {
    const q = new URLSearchParams(location.search);
    const st = {
      device: q.get('d') || 'both', screen: q.get('s') || cfg.screens[0].id, dark: q.get('dark') === '1',
      notes: true, glass: true, v: cfg.state || {}, state: q.get('st') || 'normal',
    };
    const DEVS = cfg.devices || [['ipad', 'iPad'], ['iphone', 'iPhone'], ['both', '并排']];
    const devList = () => st.device === 'both' ? ['ipad', 'iphone'] : [st.device];
    document.title = `${cfg.title} · 学术骇客 UI 方案`;
    document.body.className = 'shell';
    document.documentElement.style.setProperty('--vaccent', cfg.accent);
    document.body.innerHTML = `
      <div class="topbar">
        <a class="home" href="${cfg.home || 'index.html'}">‹ ${cfg.homeLabel || '总览'}</a>
        <div class="brand">${cfg.title} <small>${cfg.subtitle}</small></div>
        <div class="vlinks" style="${cfg.hideVersions ? 'display:none' : ''}">${[['v1-glass.html', 'V1 原生玻璃'], ['v2-paper.html', 'V2 纸感书房'], ['v3-atlas.html', 'V3 研究工作台']].map(([h, n]) => `<a href="${h}" class="${location.pathname.endsWith(h) ? 'on' : ''}">${n}</a>`).join('')}</div>
        <span class="spacer"></span>
        <div class="pills" id="scr">${cfg.screens.map(s => `<button data-s="${s.id}">${s.label}</button>`).join('')}</div>
        <div class="pills" id="dev">${DEVS.map(([k, n]) => `<button data-d="${k}">${n}</button>`).join('')}</div>
        ${cfg.states ? `<div class="pills" id="stt">${cfg.states.map(([k, n]) => `<button data-t="${k}">${n}</button>`).join('')}</div>` : ''}
        <div class="pills" id="opt"><button data-o="dark">深色</button><button data-o="glass">玻璃</button><button data-o="notes">说明</button></div>
      </div>
      <div class="main" id="main"><div class="stage" id="stage"></div><aside class="notes" id="notes"></aside></div>`;
    const stage = document.getElementById('stage');

    function frame(dev) {
      const d = DEV[dev];
      return `<div class="device-wrap" data-dev="${dev}"><div class="label">${d.name}</div>
        <div class="device ${dev === 'ipadp' ? 'ipad' : dev}"><div class="screen ${st.dark ? 'dark' : ''} ${st.glass ? '' : 'no-glass'}" style="width:${d.w}px;height:${d.h}px" data-screen="${dev}">
          ${(cfg.render[dev] || cfg.render.ipad)[st.screen](st.v, api, dev)}${sbar(dev)}<div class="homebar"></div></div></div></div>`;
    }
    function layout() {
      const W = stage.clientWidth - 36, H = stage.clientHeight - 56;
      const devs = devList();
      const tw = devs.reduce((a, k) => a + DEV[k].w + DEV[k].pad * 2, 0) + (devs.length - 1) * 60;
      const th = Math.max(...devs.map(k => DEV[k].h + DEV[k].pad * 2));
      const s = Math.min(W / tw, H / th, 1);
      stage.querySelectorAll('.device-wrap').forEach(w => {
        const k = w.dataset.dev, d = DEV[k];
        w.style.width = (d.w + d.pad * 2) * s + 'px'; w.style.height = (d.h + d.pad * 2) * s + 'px';
        w.querySelector('.device').style.transform = `scale(${s})`;
      });
    }
    function keepScroll() {
      const m = {};
      stage.querySelectorAll('[data-keep]').forEach(el => { m[el.closest('[data-screen]').dataset.screen + el.dataset.keep] = el.scrollTop; });
      return m;
    }
    function render(preserve = true) {
      const sc = preserve ? keepScroll() : {};
      const devs = devList();
      stage.innerHTML = devs.map(frame).join('');
      stage.querySelectorAll('[data-keep]').forEach(el => { const k = el.closest('[data-screen]').dataset.screen + el.dataset.keep; if (sc[k] != null) el.scrollTop = sc[k]; });
      layout();
      const n = cfg.notes[st.screen];
      document.getElementById('notes').innerHTML = `<h3>${cfg.screens.find(s => s.id === st.screen).label}</h3>${n}<div class="kicker">本版思路</div>${cfg.concept}`;
      document.getElementById('main').className = 'main' + (st.notes ? '' : ' notes-off');
      document.body.classList.toggle('dark-shell', st.dark);
      document.querySelectorAll('#scr button').forEach(b => b.classList.toggle('on', b.dataset.s === st.screen));
      document.querySelectorAll('#dev button').forEach(b => b.classList.toggle('on', b.dataset.d === st.device));
      document.querySelectorAll('#opt button').forEach(b => b.classList.toggle('on', !!st[b.dataset.o]));
      document.querySelectorAll('#stt button').forEach(b => b.classList.toggle('on', b.dataset.t === st.state));
      const u = new URL(location); u.searchParams.set('s', st.screen); u.searchParams.set('d', st.device); u.searchParams.set('dark', st.dark ? 1 : 0); if (cfg.states) u.searchParams.set('st', st.state); history.replaceState(null, '', u);
      cfg.after && cfg.after(st.v, api);
    }
    let toastTimer;
    const api = {
      st, render, icon, cover, PAPERS, TOPICS, READER, byId, topic,
      toast(msg, dev) {
        clearTimeout(toastTimer);
        stage.querySelectorAll('.toast').forEach(t => t.remove());
        stage.querySelectorAll('[data-screen]').forEach(s => {
          if (dev && s.dataset.screen !== dev) return;
          const bottom = s.dataset.screen === 'iphone' ? 104 : 40;
          s.insertAdjacentHTML('beforeend', `<div class="toast glass" style="bottom:${bottom}px">${msg}</div>`);
        });
        toastTimer = setTimeout(() => stage.querySelectorAll('.toast').forEach(t => t.remove()), 2200);
      },
      go(screen) { st.screen = screen; render(false); },
      // 元素在设备屏幕坐标系（pt）中的位置，用于把弹出菜单锚定到按钮
      anchor(el) {
        const scr = el.closest('[data-screen]'), sr = scr.getBoundingClientRect(), r = el.getBoundingClientRect();
        const k = sr.width / DEV[scr.dataset.screen].w;
        return { x: (r.left - sr.left) / k, y: (r.top - sr.top) / k, w: r.width / k, h: r.height / k, W: DEV[scr.dataset.screen].w, H: DEV[scr.dataset.screen].h };
      },
    };
    document.getElementById('scr').onclick = e => { const b = e.target.closest('button'); if (b) { st.screen = b.dataset.s; render(false); } };
    document.getElementById('dev').onclick = e => { const b = e.target.closest('button'); if (b) { st.device = b.dataset.d; render(); } };
    const sttEl = document.getElementById('stt'); if (sttEl) sttEl.onclick = e => { const b = e.target.closest('button'); if (b) { st.state = b.dataset.t; cfg.onState && cfg.onState(st.state, st.v); render(false); } };
    document.getElementById('opt').onclick = e => { const b = e.target.closest('button'); if (b) { st[b.dataset.o] = !st[b.dataset.o]; render(); setTimeout(layout, 30); } };
    stage.addEventListener('click', e => {
      const el = e.target.closest('[data-act]');
      if (!el) return;
      const dev = el.closest('[data-screen]').dataset.screen;
      cfg.onAction(el.dataset.act, el, st.v, api, dev, e);
    });
    stage.addEventListener('contextmenu', e => {
      const el = e.target.closest('[data-ctx]'); if (!el || !cfg.onContext) return;
      e.preventDefault(); cfg.onContext(el.dataset.ctx, el, st.v, api, el.closest('[data-screen]').dataset.screen, e);
    });
    stage.addEventListener('scroll', e => cfg.onScroll && cfg.onScroll(e.target, st.v, api), true);
    window.addEventListener('resize', layout);
    render(false);
  }

  window.FL = { icon, cover, PAPERS, TOPICS, READER, byId, topic, mount };
})();
