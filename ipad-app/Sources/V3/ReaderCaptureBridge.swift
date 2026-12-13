import Foundation
import WebKit

/// 读写页（T-U6 / T-U7）与现有 AI 重排网页之间的桥：给段落编号（与 ReaderContent.translationBlocks 同序，
/// 编号即知识卡的 segmentId），并把拖拽、长按、轻点、可见段落回传给原生。
/// 只在新读写页使用；现有全屏 AI 重排阅读器不传这个桥，行为不变。
final class ReaderCaptureBridge: NSObject, WKScriptMessageHandler {
    enum Mode: String { case pad, phone }

    enum Event {
        case ready(count: Int)
        /// iPhone 轻点段落
        case tap(seg: Int, text: String)
        /// iPad 长按段落：菜单锚点为网页视口坐标
        case menu(seg: Int, text: String, rect: CGRect)
        /// 滚动时最上方可见的段落
        case visible(seg: Int)
        /// 开始拖动段落（收起长按菜单）
        case dragStarted
    }

    let mode: Mode
    var onEvent: (Event) -> Void = { _ in }
    weak var web: WKWebView?
    private(set) var captured: Set<Int> = []
    private(set) var highlighted: Set<Int> = []

    init(mode: Mode) {
        self.mode = mode
    }

    /// 拖拽时写入的文本前缀：右栏据此识别段落编号
    static let dragPrefix = "fl-seg:"

    static func parseDrag(_ s: String) -> (seg: Int?, text: String) {
        guard s.hasPrefix(dragPrefix), let bar = s.firstIndex(of: "|") else { return (nil, s) }
        let num = Int(s[s.index(s.startIndex, offsetBy: dragPrefix.count)..<bar])
        return (num, String(s[s.index(after: bar)...]))
    }

    func setMarks(captured: Set<Int>, highlighted: Set<Int>) {
        self.captured = captured
        self.highlighted = highlighted
        applyMarks()
    }

    func applyMarks() {
        let cap = captured.sorted().map(String.init).joined(separator: ",")
        let hl = highlighted.sorted().map(String.init).joined(separator: ",")
        web?.evaluateJavaScript("window.flMarks && flMarks([\(cap)],[\(hl)])")
    }

    func scrollTo(seg: Int) {
        web?.evaluateJavaScript("window.flScrollTo && flScrollTo(\(seg))")
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let t = body["t"] as? String else { return }
        let seg = body["seg"] as? Int ?? -1
        let text = body["text"] as? String ?? ""
        let event: Event?
        switch t {
        case "ready": event = .ready(count: body["count"] as? Int ?? 0)
        case "tap": event = .tap(seg: seg, text: text)
        case "menu":
            let r = body["rect"] as? [Double] ?? [0, 0, 0, 0]
            event = .menu(seg: seg, text: text, rect: CGRect(x: r[0], y: r[1], width: r[2], height: r[3]))
        case "visible": event = .visible(seg: seg)
        case "dragstart": event = .dragStarted
        default: event = nil
        }
        guard let event else { return }
        DispatchQueue.main.async {
            if case .ready = event { self.applyMarks() }
            self.onEvent(event)
        }
    }

    var script: String {
        Self.source.replacingOccurrences(of: "%MODE%", with: mode.rawValue)
    }

    private static let source = #"""
    (function(){
      if (window.__flBridge) return; window.__flBridge = 1;
      var MODE = '%MODE%';
      var css = document.createElement('style');
      css.textContent = ':root{--fl-tint:#5e5ce6;--fl-tint-soft:rgba(94,92,230,.13);--fl-hl:rgba(255,214,10,.45);--fl-press:rgba(116,116,128,.08);--fl-grip:rgba(60,60,67,.3)}'
        + '@media (prefers-color-scheme: dark){:root{--fl-tint:#7d7aff;--fl-tint-soft:rgba(125,122,255,.2);--fl-hl:rgba(255,214,10,.32);--fl-press:rgba(118,118,128,.18);--fl-grip:rgba(235,235,245,.3)}}'
        + '.fl-seg{position:relative;border-radius:8px;-webkit-touch-callout:none;transition:background-color .15s}'
        + '.fl-seg.fl-press{background:var(--fl-press)}'
        + '.fl-seg.fl-cap{box-shadow:inset 3px 0 0 var(--fl-tint);background:var(--fl-tint-soft)}'
        + '.fl-seg.fl-hl{background:var(--fl-hl)}'
        + '.fl-grip{position:absolute;left:-26px;top:.35em;width:16px;height:16px;opacity:0;color:var(--fl-grip);pointer-events:none}'
        + '.fl-seg:hover .fl-grip,.fl-seg.fl-press .fl-grip{opacity:1}';
      document.head.appendChild(css);
      var grip = '<svg class="fl-grip" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M8 13V5.5a1.5 1.5 0 0 1 3 0V12M11 11.5v-7a1.5 1.5 0 0 1 3 0v7M14 11.5V6a1.5 1.5 0 0 1 3 0v8.5a6 6 0 0 1-6 6h-.5a6 6 0 0 1-4.6-2.2L3.6 15.3a1.5 1.5 0 0 1 2.3-1.9L8 15.5"/></svg>';
      var root = document.getElementById('fl-body') || document.body;
      var blocks = [];
      root.querySelectorAll('h1,h2,h3,h4,p,li,figcaption').forEach(function(el){
        for (var i = 0; i < blocks.length; i++) { if (blocks[i].contains(el)) return; }
        if (el.closest('.ai-translation')) return;
        if ((el.textContent || '').trim().length < 2) return;
        blocks.push(el);
      });
      function post(m){ try { window.webkit.messageHandlers.fl.postMessage(m); } catch(e){} }
      function textOf(el){ return (el.textContent || '').replace(/\s+/g, ' ').trim(); }
      blocks.forEach(function(el, i){
        el.dataset.seg = i;
        el.classList.add('fl-seg');
        if (MODE === 'pad') {
          // 长按出段落菜单、拖动生成知识卡；拷贝在菜单里，避免与系统选字冲突
          el.style.webkitUserSelect = 'none';
          el.style.userSelect = 'none';
          el.insertAdjacentHTML('afterbegin', grip);
          el.setAttribute('draggable', 'true');
          el.addEventListener('dragstart', function(e){
            clearTimeout(timer);
            post({t: 'dragstart', seg: i});
            e.dataTransfer.effectAllowed = 'copy';
            e.dataTransfer.setData('text/plain', 'fl-seg:' + i + '|' + textOf(el));
          });
          var timer = null, sx = 0, sy = 0;
          el.addEventListener('touchstart', function(e){
            var t = e.touches[0]; sx = t.clientX; sy = t.clientY;
            el.classList.add('fl-press');
            timer = setTimeout(function(){
              var r = el.getBoundingClientRect();
              post({t: 'menu', seg: i, text: textOf(el), rect: [r.left, r.top, r.width, r.height]});
            }, 450);
          }, {passive: true});
          el.addEventListener('touchmove', function(e){
            var t = e.touches[0];
            if (Math.abs(t.clientX - sx) > 10 || Math.abs(t.clientY - sy) > 10) { clearTimeout(timer); el.classList.remove('fl-press'); }
          }, {passive: true});
          ['touchend', 'touchcancel'].forEach(function(n){ el.addEventListener(n, function(){ clearTimeout(timer); el.classList.remove('fl-press'); }); });
          el.addEventListener('contextmenu', function(e){
            e.preventDefault();
            var r = el.getBoundingClientRect();
            post({t: 'menu', seg: i, text: textOf(el), rect: [r.left, r.top, r.width, r.height]});
          });
        } else {
          el.addEventListener('click', function(e){
            if (e.target.closest('a')) return;
            post({t: 'tap', seg: i, text: textOf(el)});
          });
        }
      });
      window.flMarks = function(cap, hl){
        blocks.forEach(function(el, i){
          el.classList.toggle('fl-cap', cap.indexOf(i) >= 0);
          el.classList.toggle('fl-hl', hl.indexOf(i) >= 0);
        });
      };
      window.flScrollTo = function(i){ if (blocks[i]) blocks[i].scrollIntoView({block: 'center', behavior: 'smooth'}); };
      var last = -1, pending = false;
      window.addEventListener('scroll', function(){
        if (pending) return; pending = true;
        setTimeout(function(){
          pending = false;
          for (var i = 0; i < blocks.length; i++) {
            if (blocks[i].getBoundingClientRect().bottom > 60) { if (i !== last) { last = i; post({t: 'visible', seg: i}); } break; }
          }
        }, 250);
      }, {passive: true});
      post({t: 'ready', count: blocks.length});
    })();
    """#
}
