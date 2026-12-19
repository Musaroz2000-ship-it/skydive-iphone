import Foundation

/// JavaScript evaluated inside the app's own WKWebView. The model never supplies raw JS: it picks
/// one of these fixed operations with validated parameters, which keeps remote code out of the
/// page context.
public enum BrowserScript {
    /// Escapes a Swift string for embedding in a single-quoted JS literal.
    public static func jsString(_ value: String) -> String {
        var escaped = ""
        for character in value {
            switch character {
            case "\\": escaped += "\\\\"
            case "'": escaped += "\\'"
            case "\n": escaped += "\\n"
            case "\r": escaped += "\\r"
            case "\t": escaped += "\\t"
            case "\u{2028}": escaped += "\\u2028"
            case "\u{2029}": escaped += "\\u2029"
            default: escaped.append(character)
            }
        }
        return escaped.replacingOccurrences(of: "</", with: "<\\/")
    }

    private static let preamble = """
    var __skydive = (function(){
      var vw = Math.max(window.innerWidth, 1), vh = Math.max(window.innerHeight, 1);
      function visible(el) {
        var r = el.getBoundingClientRect();
        if (r.width <= 1 || r.height <= 1) return false;
        var s = window.getComputedStyle(el);
        if (s.visibility === 'hidden' || s.display === 'none' || s.opacity === '0') return false;
        return r.bottom > 0 && r.top < vh;
      }
      function labelOf(el) {
        var raw = el.innerText || el.value || el.getAttribute('aria-label') || el.getAttribute('placeholder') || el.getAttribute('title') || el.getAttribute('name') || '';
        return String(raw).replace(/\\s+/g, ' ').trim().slice(0, 160);
      }
      function roleOf(el) {
        var tag = el.tagName.toLowerCase();
        if (tag === 'a') return 'link';
        if (tag === 'button') return 'button';
        if (tag === 'input') {
          var t = String(el.getAttribute('type') || 'text').toLowerCase();
          if (t === 'search') return 'searchField';
          if (t === 'button' || t === 'submit' || t === 'reset') return 'button';
          return 'textField';
        }
        if (tag === 'textarea' || tag === 'select') return 'textField';
        if (/^h[1-6]$/.test(tag)) return 'heading';
        var role = el.getAttribute('role');
        if (role === 'button') return 'button';
        if (role === 'tab') return 'tab';
        if (role === 'link') return 'link';
        return 'text';
      }
      function selectorOf(el) {
        if (el.id) return '#' + el.id;
        if (el.getAttribute('name')) return '[name="' + el.getAttribute('name') + '"]';
        if (el.getAttribute('data-testid')) return '[data-testid="' + el.getAttribute('data-testid') + '"]';
        return '';
      }
      function fieldLabel(el) {
        var parts = [];
        if (el.id) {
          var l = document.querySelector('label[for="' + el.id + '"]');
          if (l) parts.push(l.innerText || '');
        }
        var parent = el.closest ? el.closest('label') : null;
        if (parent) parts.push(parent.innerText || '');
        ['placeholder','aria-label','name','id','type'].forEach(function(a){
          var v = el.getAttribute(a); if (v) parts.push(v);
        });
        return parts.join(' ').replace(/\\s+/g, ' ').trim().toLowerCase();
      }
      return {visible: visible, labelOf: labelOf, roleOf: roleOf, selectorOf: selectorOf, fieldLabel: fieldLabel, vw: vw, vh: vh};
    })();
    """

    public static func extract() -> String {
        """
        (function(){
          try {
            \(preamble)
            var nodes = document.querySelectorAll('a,button,input,textarea,select,[role="button"],[role="tab"],[role="link"],[onclick],summary');
            var elements = [];
            var seen = {};
            for (var i = 0; i < nodes.length && elements.length < 120; i++) {
              var el = nodes[i];
              if (!__skydive.visible(el)) continue;
              var label = __skydive.labelOf(el);
              if (!label) continue;
              var r = el.getBoundingClientRect();
              var key = label + '|' + Math.round(r.x) + '|' + Math.round(r.y);
              if (seen[key]) continue;
              seen[key] = true;
              elements.push({
                label: label,
                role: __skydive.roleOf(el),
                x: Number((r.x / __skydive.vw).toFixed(4)),
                y: Number((r.y / __skydive.vh).toFixed(4)),
                w: Number((r.width / __skydive.vw).toFixed(4)),
                h: Number((r.height / __skydive.vh).toFixed(4)),
                selector: __skydive.selectorOf(el)
              });
            }
            var body = document.body ? (document.body.innerText || '') : '';
            body = body.replace(/\\n{3,}/g, '\\n\\n').slice(0, 12000);
            return JSON.stringify({url: location.href, title: document.title, text: body, elements: elements});
          } catch (e) {
            return JSON.stringify({url: location.href, title: document.title, text: '', elements: [], error: String(e)});
          }
        })()
        """
    }

    public static func click(text: String) -> String {
        """
        (function(){
          try {
            \(preamble)
            var target = '\(jsString(text))'.toLowerCase();
            var nodes = document.querySelectorAll('a,button,input,textarea,select,[role="button"],[role="tab"],[role="link"],[onclick],summary');
            var exact = null, partial = null;
            for (var i = 0; i < nodes.length; i++) {
              var el = nodes[i];
              if (!__skydive.visible(el)) continue;
              var label = __skydive.labelOf(el).toLowerCase();
              if (!label) continue;
              if (label === target) { exact = el; break; }
              if (!partial && label.indexOf(target) !== -1) partial = el;
            }
            var el = exact || partial;
            if (!el) return JSON.stringify({ok: false, reason: 'no visible element with that label'});
            el.scrollIntoView({block: 'center'});
            el.click();
            return JSON.stringify({ok: true, label: __skydive.labelOf(el)});
          } catch (e) {
            return JSON.stringify({ok: false, reason: String(e)});
          }
        })()
        """
    }

    public static func fill(field: String, value: String) -> String {
        """
        (function(){
          try {
            \(preamble)
            var target = '\(jsString(field))'.toLowerCase();
            var nodes = document.querySelectorAll('input,textarea,select,[contenteditable="true"]');
            var match = null;
            for (var i = 0; i < nodes.length; i++) {
              var el = nodes[i];
              if (!__skydive.visible(el)) continue;
              if (__skydive.fieldLabel(el).indexOf(target) !== -1) { match = el; break; }
            }
            if (!match) return JSON.stringify({ok: false, reason: 'no field matching that label'});
            match.focus();
            var proto = window.HTMLTextAreaElement && match instanceof window.HTMLTextAreaElement
              ? window.HTMLTextAreaElement.prototype
              : window.HTMLInputElement.prototype;
            var descriptor = Object.getOwnPropertyDescriptor(proto, 'value');
            if (descriptor && descriptor.set) { descriptor.set.call(match, '\(jsString(value))'); }
            else { match.value = '\(jsString(value))'; }
            match.dispatchEvent(new Event('input', {bubbles: true}));
            match.dispatchEvent(new Event('change', {bubbles: true}));
            return JSON.stringify({ok: true, field: __skydive.fieldLabel(match).slice(0, 80)});
          } catch (e) {
            return JSON.stringify({ok: false, reason: String(e)});
          }
        })()
        """
    }


    /// Clicks the first element matched by a CSS selector. Used when the model knows the DOM shape
    /// (`#submit`, `button[type=submit]`) instead of a visible label.
    public static func clickSelector(_ selector: String) -> String {
        """
        (function(){
          try {
            \(preamble)
            var el = null;
            try { el = document.querySelector('\(jsString(selector))'); } catch (e) {
              return JSON.stringify({ok: false, reason: 'invalid selector'});
            }
            if (!el) return JSON.stringify({ok: false, reason: 'selector not found'});
            el.scrollIntoView({block: 'center'});
            el.click();
            return JSON.stringify({ok: true, label: __skydive.labelOf(el)});
          } catch (e) {
            return JSON.stringify({ok: false, reason: String(e)});
          }
        })()
        """
    }

    /// Types into the field matched by a CSS selector.
    public static func fillSelector(_ selector: String, value: String) -> String {
        """
        (function(){
          try {
            \(preamble)
            var el = null;
            try { el = document.querySelector('\(jsString(selector))'); } catch (e) {
              return JSON.stringify({ok: false, reason: 'invalid selector'});
            }
            if (!el) return JSON.stringify({ok: false, reason: 'selector not found'});
            el.focus();
            var proto = window.HTMLTextAreaElement && el instanceof window.HTMLTextAreaElement
              ? window.HTMLTextAreaElement.prototype
              : window.HTMLInputElement.prototype;
            var descriptor = Object.getOwnPropertyDescriptor(proto, 'value');
            if (descriptor && descriptor.set) { descriptor.set.call(el, '\(jsString(value))'); }
            else { el.value = '\(jsString(value))'; }
            el.dispatchEvent(new Event('input', {bubbles: true}));
            el.dispatchEvent(new Event('change', {bubbles: true}));
            return JSON.stringify({ok: true, field: __skydive.fieldLabel(el).slice(0, 80)});
          } catch (e) {
            return JSON.stringify({ok: false, reason: String(e)});
          }
        })()
        """
    }

    public static func scroll(direction: String) -> String {
        let body: String
        switch direction {
        case "up": body = "window.scrollBy(0, -Math.round(window.innerHeight * 0.85));"
        case "top": body = "window.scrollTo(0, 0);"
        case "bottom": body = "window.scrollTo(0, document.body.scrollHeight);"
        default: body = "window.scrollBy(0, Math.round(window.innerHeight * 0.85));"
        }
        return "(function(){ \(body) return JSON.stringify({ok:true, y: Math.round(window.scrollY)}); })()"
    }

    public static func pageReady() -> String {
        "(function(){ return JSON.stringify({state: document.readyState, url: location.href, title: document.title}); })()"
    }
}
