(function () {
  // 公式修补（环境改写、补定界符、多行编号等）在 MathRepair.js，阅读器、导出 HTML 与网页版共用。
  function normalize(root) {
    if (window.FLMath) window.FLMath.normalize(root);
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
