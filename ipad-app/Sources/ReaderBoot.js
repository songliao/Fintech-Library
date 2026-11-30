(function () {
  // AI 重建公式时偶尔会写出 KaTeX 不支持的环境或漏掉定界符；渲染前先统一修补，
  // 尤其是 \begin{aligned} 这类多行方程组（最容易写成裸块或放进 \( ... \) 里）。
  function fixText(s) {
    s = s.replace(/\\(begin|end)\{(?:align|align\*|alignat|alignedat|gather|gathered|eqnarray|eqnarray\*|split|multline|multline\*|flalign|flalign\*)\}/g,
      function (m, kind) { return '\\' + kind + '{aligned}'; });
    s = s.replace(/\\begin\{equation\*?\}/g, '\\[').replace(/\\end\{equation\*?\}/g, '\\]');
    // 最后一行不该以 \\ 结尾，否则 KaTeX 会报 "Expected ..."
    s = s.replace(/\\\\\s*\\end\{aligned\}/g, '\\end{aligned}');
    // 行内定界符里放方程组会让 KaTeX 解析失败，提升为独立公式
    s = s.replace(/\\\(([\s\S]*?)\\\)/g, function (m, inner) {
      return inner.indexOf('\\begin{aligned}') >= 0 ? '\\[' + inner + '\\]' : m;
    });
    // 裸方程组（整段没有 display 定界符）补上 \[ ... \]
    if (s.indexOf('\\begin{aligned}') >= 0 && s.indexOf('\\[') < 0 && s.indexOf('$$') < 0) {
      s = s.replace(/(\\begin\{aligned\}[\s\S]*?\\end\{aligned\})/g, '\\[$1\\]');
    }
    return s;
  }

  function normalize(root) {
    if (!root || !root.ownerDocument) return;
    var walker = root.ownerDocument.createTreeWalker(root, NodeFilter.SHOW_TEXT, null, false);
    var nodes = [], n;
    while ((n = walker.nextNode())) {
      // 跳过已渲染的 KaTeX 节点（MathML annotation 里也存着原始 TeX）
      var p = n.parentElement;
      if (p && p.closest && p.closest('.katex')) continue;
      if (n.nodeValue.indexOf('\\begin') >= 0 || n.nodeValue.indexOf('\\(') >= 0) nodes.push(n);
    }
    for (var i = 0; i < nodes.length; i++) {
      var fixed = fixText(nodes[i].nodeValue);
      if (fixed !== nodes[i].nodeValue) nodes[i].nodeValue = fixed;
    }
  }

  // 超宽方程组优先整体缩小到屏宽；实在放不下才保留横向滚动，避免只看到左半截。
  function fit(root) {
    var list = root.querySelectorAll ? root.querySelectorAll('.katex-display') : [];
    for (var i = 0; i < list.length; i++) {
      var box = list[i], k = box.querySelector('.katex');
      if (!k) continue;
      k.style.zoom = '';
      box.style.overflowX = 'auto';
      var over = box.scrollWidth - box.clientWidth;
      if (over > 6) {
        var ratio = box.clientWidth / box.scrollWidth;
        if (ratio >= 0.62) {
          k.style.zoom = ratio;
          box.style.overflowX = 'hidden';
        } else if (document.documentElement) {
          box.setAttribute('data-wide', '1');
        }
      }
    }
  }

  function render() {
    if (!window.renderMathInElement) return;
    var root = document.getElementById('paper');
    if (!root) return;
    try {
      normalize(root);
      renderMathInElement(root, {
        delimiters: [
          { left: '\\[', right: '\\]', display: true },
          { left: '\\(', right: '\\)', display: false },
          { left: '$$', right: '$$', display: true }
        ],
        throwOnError: false, errorColor: '#ff8f8f', strict: false, trust: false
      });
      fit(root);
      if (document.fonts && document.fonts.ready && document.fonts.ready.then) {
        document.fonts.ready.then(function () { fit(root); }, function () {});
      }
    } catch (e) {}
  }
  window.flPrefs = function (fs, wide, paper, bg, font) {
    var sizes = [14.5, 16, 18.5];
    document.documentElement.style.setProperty('--fs', (sizes[fs] || 16) + 'px');
    var paperEl = document.getElementById('paper');
    if (paperEl) paperEl.style.maxWidth = wide ? '1240px' : '820px';
    document.body.dataset.paper = paper || 'warm';
    // 纸张色由 Swift 端显式传入，确保切换即时生效，不依赖系统外观媒体查询
    if (bg) {
      document.documentElement.style.setProperty('--page-bg', bg);
      document.body.style.backgroundColor = bg;
    }
    if (font) document.documentElement.style.setProperty('--reader-font', font);
    // 字号 / 页宽变化后重新适配超宽方程组
    if (window.flFitMath) window.flFitMath();
  };
  window.flRestore = function (offset) {
    requestAnimationFrame(function () {
      window.scrollTo(0, Math.max(0, offset || 0));
    });
  };
  window.flRender = render;
  window.flFitMath = function () {
    var root = document.getElementById('paper');
    if (root) fit(root);
  };
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', render);
  } else {
    render();
  }
})();
