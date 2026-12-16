/*
 * Formula repair shared by the iPad reader, the exported HTML and the web app.
 * The web copy (library-app/public/math-repair.js) must stay byte-identical;
 * scripts/test-math-repair.mjs checks it.
 *
 * AI reflow output sometimes writes formulas KaTeX cannot render. Two passes:
 *   repairHTML(html)  on the raw HTML string, before the browser parses it:
 *                     "<" inside a formula would otherwise be read as a tag
 *                     (i<j loses everything after "<"), and <br> / a
 *                     paragraph break inside a formula splits it into
 *                     separate text nodes that auto-render cannot join.
 *   normalize(root)   on DOM text nodes, right before auto-render
 *                     (also covers caches written before this file existed).
 * Both are idempotent.
 */
(function (root) {
  'use strict';

  // Environments that start a math block when written without delimiters.
  var BLOCK_ENV = /^(?:equation\*?|align\*?|gather\*?|alignat\*?|multline\*?|flalign\*?|eqnarray\*?|aligned|alignedat|gathered|split|cases|dcases|rcases|array|darray|matrix|pmatrix|bmatrix|Bmatrix|vmatrix|Vmatrix|smallmatrix)$/;
  // Environments that cannot live inside \( ... \): the formula is promoted to display.
  var DISPLAY_ENV = /\\begin\{(?:equation|align|gather|alignat|multline|flalign|eqnarray|aligned|alignedat|gathered|split)\*?\}/;
  var MAX_MATH = 8000;
  var TAG = /<(\/?)([a-zA-Z][a-zA-Z0-9]*)((?:\s+[a-zA-Z_:][-a-zA-Z0-9_:.]*(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'=<>`]+))?)*)\s*\/?>/y;
  var RAW_ELEMENT = /^(?:pre|code|script|style|textarea)$/;

  function startsWith(s, sub, at) { return s.substr(at, sub.length) === sub; }

  // Index of the closing delimiter, honouring backslash escapes (\\[4pt] is not "\[").
  function findClose(s, from, close) {
    var limit = Math.min(s.length, from + MAX_MATH);
    for (var j = from; j < limit; j++) {
      if (startsWith(s, close, j)) return j;
      if (s.charAt(j) === '\\') j++;
    }
    return -1;
  }

  // Index just past the \end{name} matching a \begin{name} whose body starts at `from`.
  function findEnvEnd(s, from, name) {
    var open = '\\begin{' + name + '}', close = '\\end{' + name + '}';
    var limit = Math.min(s.length, from + MAX_MATH), depth = 1;
    for (var j = from; j < limit; j++) {
      if (s.charAt(j) !== '\\') continue;
      if (startsWith(s, open, j)) { depth++; j += open.length - 1; continue; }
      if (startsWith(s, close, j)) {
        if (--depth === 0) return j + close.length;
        j += close.length - 1;
        continue;
      }
      j++;
    }
    return -1;
  }

  // HTML inside a formula: keep only what a formula can legitimately contain.
  // Returns null when real markup shows the "formula" is not one (unbalanced delimiters).
  function cleanMathHTML(t, allowParagraphs) {
    var out = '', i = 0, pOpen = false, spans = 0, divs = 0;
    while (i < t.length) {
      var ch = t.charAt(i);
      if (ch !== '<') { out += ch; i++; continue; }
      TAG.lastIndex = i;
      var m = TAG.exec(t);
      if (!m) { out += '&lt;'; i++; continue; }
      var name = m[2].toLowerCase(), closing = m[1] === '/';
      i += m[0].length;
      if (name === 'br') { out += ' '; continue; }
      if (name === 'p') {
        // only a "</p> <p>" pair: the formula was cut into two paragraphs
        // (pOpen: a </p> was seen and its <p> is still expected)
        if (!allowParagraphs || closing === pOpen) return null;
        pOpen = closing;
        out += ' ';
        continue;
      }
      if (name === 'span' || name === 'div') {
        if (name === 'span') spans += closing ? -1 : 1; else divs += closing ? -1 : 1;
        if (spans < 0 || divs < 0) return null;
        out += ' ';
        continue;
      }
      return null;
    }
    return pOpen || spans || divs ? null : out;
  }

  function hasDelimiter(t) {
    for (var j = 0; j < t.length; j++) {
      if (t.charAt(j) === '$' && t.charAt(j + 1) === '$') return true;
      if (t.charAt(j) !== '\\') continue;
      var c = t.charAt(j + 1);
      if (c === '[' || c === '(') return true;
      j++;
    }
    return false;
  }

  function tagToText(_, star, x) { return '\\qquad\\text{' + (star ? x : '(' + x + ')') + '}'; }

  // Repair the TeX between delimiters. Returns { tex, display }.
  function fixMath(tex, display) {
    var original = tex;
    // Starred forms only: unstarred align / gather number every row automatically, and KaTeX restarts
    // at (1) in every formula, so the numbers would be wrong. The paper's own numbers come from \tag.
    tex = tex
      .replace(/\\(begin|end)\{(?:eqnarray|flalign)\*?\}/g, '\\$1{align*}')
      .replace(/\\(begin|end)\{multline\*?\}/g, '\\$1{gather*}')
      .replace(/\\(begin|end)\{(align|gather|alignat)\}/g, '\\$1{$2*}')
      .replace(/\\(?:begin|end)\{equation\*?\}/g, '')
      .replace(/\\label\s*\{[^{}]*\}/g, '')
      .replace(/\\intertext\s*\{([^{}]*)\}/g, '\\text{$1}\\\\')
      .replace(/\\\\(\s*\\end\{)/g, '$1');
    if (!display && (DISPLAY_ENV.test(original) || /\\tag\b/.test(tex))) display = true;
    var tags = tex.match(/\\tag\*?\s*\{/g);
    if (display && tags && tags.length > 1) {
      // aligned / gathered / split allow one \tag; numbered rows need align* / gather*
      var m = /^\s*\\begin\{(aligned|alignedat|gathered|split)\}(\{\d+\})?([\s\S]*)\\end\{\1\}\s*$/.exec(tex);
      if (m) {
        var to = { aligned: 'align*', split: 'align*', gathered: 'gather*', alignedat: 'alignat*' }[m[1]];
        tex = '\\begin{' + to + '}' + (m[2] || '') + m[3] + '\\end{' + to + '}';
      } else if (!/^\s*\\begin\{(align|gather|alignat)(\*?)\}[\s\S]*\\end\{\1\2\}\s*$/.test(tex)) {
        tex = tex.replace(/\\tag(\*?)\s*\{([^{}]*)\}/g, tagToText);
      }
    }
    return { tex: tex, display: display };
  }

  function emit(open, close, body, display, wasDisplay) {
    var r = fixMath(body, display);
    if (r.display && !wasDisplay) { open = '\\['; close = '\\]'; }
    return open + r.tex + close;
  }

  // Shared scanner: html=true for a raw HTML string, false for a DOM text node.
  function scan(s, html) {
    var out = '', i = 0, n = s.length, lower = null;
    while (i < n) {
      var ch = s.charAt(i);
      if (html && ch === '<') {
        if (startsWith(s, '<!--', i)) {
          var ce = s.indexOf('-->', i + 4);
          ce = ce < 0 ? n : ce + 3;
          out += s.slice(i, ce); i = ce; continue;
        }
        TAG.lastIndex = i;
        var tg = TAG.exec(s);
        if (!tg) { out += ch; i++; continue; }
        var tname = tg[2].toLowerCase();
        if (!tg[1] && RAW_ELEMENT.test(tname)) {
          // code samples are never rewritten
          if (lower === null) lower = s.toLowerCase();
          var rc = lower.indexOf('</' + tname, i + tg[0].length);
          var re = rc < 0 ? n : s.indexOf('>', rc);
          re = re < 0 ? n : re + 1;
          out += s.slice(i, re); i = re; continue;
        }
        out += tg[0]; i += tg[0].length; continue;
      }
      var open = null, close = null, display = false;
      if (ch === '$' && s.charAt(i + 1) === '$') { open = '$$'; close = '$$'; display = true; }
      else if (ch === '\\') {
        var nx = s.charAt(i + 1);
        if (nx === '[') { open = '\\['; close = '\\]'; display = true; }
        else if (nx === '(') { open = '\\('; close = '\\)'; }
        else if (startsWith(s, '\\begin{', i)) {
          var nameEnd = s.indexOf('}', i + 7);
          var env = nameEnd < 0 ? '' : s.slice(i + 7, nameEnd);
          if (BLOCK_ENV.test(env)) {
            var end = findEnvEnd(s, nameEnd + 1, env);
            var rest = s.slice(nameEnd + 1);
            if (end < 0 && !html && rest.length < MAX_MATH && /&|\\\\/.test(rest)) {
              // an old reflow cut between two chunks: the block runs to the end of its paragraph
              s = s.slice(0, i) + s.slice(i).replace(/\s*$/, '') + '\\end{' + env + '}';
              n = s.length;
              end = n;
            }
            if (end > 0) {
              // keep a trailing \tag / \label with the block
              var trail = /^(?:\s*(?:\\tag\*?\s*\{[^{}]*\}|\\label\s*\{[^{}]*\}|\\nonumber\b|\\notag\b))*/.exec(s.slice(end, end + 200));
              end += trail[0].length;
              var block = s.slice(i, end);
              var body = html ? cleanMathHTML(block, true) : block;
              if (body !== null) {
                // \begin{aligned} written inside single $...$ (not a delimiter here)
                if (out.charAt(out.length - 1) === '$' && out.charAt(out.length - 2) !== '$' && s.charAt(end) === '$') {
                  out = out.slice(0, -1); end++;
                }
                out += emit('\\[', '\\]', body, true, false);
                i = end; continue;
              }
            }
          }
          out += s.slice(i, i + 7); i += 7; continue;
        } else { out += s.substr(i, 2); i += 2; continue; }
      }
      if (open === null) { out += ch; i++; continue; }
      var from = i + open.length, at = findClose(s, from, close);
      if (at >= 0) {
        var inner = s.slice(from, at);
        if (html) inner = cleanMathHTML(inner, display && !hasDelimiter(inner));
        if (inner !== null) {
          out += emit(open, close, inner, display, display);
          i = at + close.length; continue;
        }
      }
      out += open; i += open.length;
    }
    return out;
  }

  function unwrapCodeMath(html) {
    var mathOnly = /^\s*(?:\\\[|\\\(|\$\$|\\begin\{)[\s\S]*(?:\\\]|\\\)|\$\$|\\end\{[^{}]+\}(?:\s*\\tag\*?\{[^{}]*\})?)\s*$/;
    html = html.replace(/<code\b[^>]*>([\s\S]*?)<\/code\s*>/gi, function (m, inner) {
      return mathOnly.test(inner) && inner.indexOf('<') < 0 ? inner : m;
    });
    return html.replace(/<pre\b[^>]*>([\s\S]*?)<\/pre\s*>/gi, function (m, inner) {
      return mathOnly.test(inner) && !/<(?!br\b)[a-zA-Z]/.test(inner) ? '<div class="ai-math">' + inner + '</div>' : m;
    });
  }

  function repairHTML(html) {
    if (typeof html !== 'string' || !html) return html;
    if (html.indexOf('\\') < 0 && html.indexOf('$$') < 0) return html;
    return scan(unwrapCodeMath(html), true);
  }

  function fixText(s) { return scan(s, false); }

  function normalize(el) {
    if (!el || !el.ownerDocument) return;
    var walker = el.ownerDocument.createTreeWalker(el, 4 /* NodeFilter.SHOW_TEXT */, null, false);
    var nodes = [], n;
    while ((n = walker.nextNode())) {
      // rendered KaTeX keeps the source TeX in a MathML annotation; skip it and code
      var p = n.parentElement;
      if (p && p.closest && p.closest('.katex, pre, code, script, style, textarea')) continue;
      var v = n.nodeValue;
      if (v.indexOf('\\') >= 0 || v.indexOf('$$') >= 0) nodes.push(n);
    }
    for (var i = 0; i < nodes.length; i++) {
      var fixed = fixText(nodes[i].nodeValue);
      if (fixed !== nodes[i].nodeValue) nodes[i].nodeValue = fixed;
    }
  }

  var api = { repairHTML: repairHTML, fixText: fixText, normalize: normalize };
  if (typeof module === 'object' && module && module.exports) module.exports = api;
  root.FLMath = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
