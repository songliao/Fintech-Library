(function () {
  function render() {
    if (!window.renderMathInElement) return;
    try {
      renderMathInElement(document.getElementById('paper'), {
        delimiters: [
          { left: '\\[', right: '\\]', display: true },
          { left: '\\(', right: '\\)', display: false },
          { left: '$$', right: '$$', display: true }
        ],
        throwOnError: false, errorColor: '#ff8f8f', strict: false, trust: false
      });
    } catch (e) {}
  }
  window.flPrefs = function (fs, wide, paper) {
    var sizes = [14.5, 16, 18.5];
    document.documentElement.style.setProperty('--fs', (sizes[fs] || 16) + 'px');
    var paperEl = document.getElementById('paper');
    if (paperEl) paperEl.style.maxWidth = wide ? '1240px' : '820px';
    document.body.dataset.paper = paper || 'warm';
  };
  window.flRestore = function (offset) {
    requestAnimationFrame(function () {
      window.scrollTo(0, Math.max(0, offset || 0));
    });
  };
  window.flRender = render;
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', render);
  } else {
    render();
  }
})();