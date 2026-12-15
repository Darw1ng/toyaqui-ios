import Foundation

/// JavaScript que la app pone en cada página de Toyaquí antes de que cargue la web (solo marco principal).
enum WebScripts {
    static let geoHandler = "toyaquiGeo"
    static let themeHandler = "toyaquiTheme"

    /// 1) La web se comporta como app instalada: `(display-mode: standalone)` responde que sí, así "/"
    ///    abre "Entrar" (o la sesión guardada) y no la página de presentación.
    /// 2) `window.ToyaquiApp` para que la web sepa que corre en la app de iOS.
    /// 3) Avisa a la app si la web cambia entre tema oscuro y claro (para la barra de estado).
    static func bootstrap(version: String) -> String {
        """
        (function () {
          try {
            var mm = window.matchMedia ? window.matchMedia.bind(window) : null;
            if (mm) {
              window.matchMedia = function (q) {
                if (/\\(\\s*display-mode\\s*:\\s*standalone\\s*\\)/i.test(String(q))) {
                  return { matches: true, media: String(q), onchange: null,
                    addListener: function () {}, removeListener: function () {},
                    addEventListener: function () {}, removeEventListener: function () {},
                    dispatchEvent: function () { return false; } };
                }
                return mm(q);
              };
            }
            Object.defineProperty(window, 'ToyaquiApp', {
              value: Object.freeze({ platform: 'ios', version: '\(version)', nativeLocation: true }),
              configurable: false, writable: false
            });
            var h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(themeHandler);
            if (h) {
              var send = function () { h.postMessage(document.documentElement.getAttribute('data-theme') || 'dark'); };
              new MutationObserver(send).observe(document.documentElement, { attributes: true, attributeFilter: ['data-theme'] });
              document.addEventListener('DOMContentLoaded', send);
            }
          } catch (e) {}
        })();
        """
    }

    /// navigator.geolocation pasa por la app (CoreLocation): un solo permiso de iOS, sin el segundo aviso
    /// de "toyaqui.com.mx quiere usar tu ubicación" en cada sesión. Misma forma que la API del navegador.
    static let geolocation = """
    (function () {
      var h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(geoHandler);
      var g = navigator.geolocation;
      if (!h || !g) return;
      var seq = 0, pending = {}, watches = {};
      function fail(cb, code, message) {
        if (cb && cb.error) cb.error({ code: code, message: message || '', PERMISSION_DENIED: 1, POSITION_UNAVAILABLE: 2, TIMEOUT: 3 });
      }
      function position(p) {
        return { timestamp: p.ts, coords: { latitude: p.lat, longitude: p.lng, accuracy: p.acc,
          altitude: p.alt, altitudeAccuracy: p.altAcc, heading: p.heading, speed: p.speed } };
      }
      window.__toyaquiGeo = {
        ok: function (id, p) {
          var cb = pending[id];
          if (cb) { delete pending[id]; clearTimeout(cb.timer); cb.success(position(p)); return; }
          cb = watches[id];
          if (cb) cb.success(position(p));
        },
        fail: function (id, code, message) {
          var cb = pending[id];
          if (cb) { delete pending[id]; clearTimeout(cb.timer); fail(cb, code, message); return; }
          cb = watches[id];
          if (cb) fail(cb, code, message);
        }
      };
      function opts(o) {
        o = o || {};
        return { high: !!o.enableHighAccuracy, maxAge: isFinite(o.maximumAge) ? Math.max(0, o.maximumAge) : 0 };
      }
      g.getCurrentPosition = function (success, error, o) {
        if (typeof success !== 'function') return;
        var id = ++seq, cb = { success: success, error: error };
        pending[id] = cb;
        var t = o && o.timeout;
        if (typeof t === 'number' && isFinite(t) && t >= 0) {
          cb.timer = setTimeout(function () {
            if (!pending[id]) return;
            delete pending[id];
            h.postMessage({ op: 'cancel', id: id });
            fail(cb, 3, 'Timeout expired');
          }, t);
        }
        var x = opts(o);
        h.postMessage({ op: 'get', id: id, high: x.high, maxAge: x.maxAge });
      };
      g.watchPosition = function (success, error, o) {
        if (typeof success !== 'function') return 0;
        var id = ++seq;
        watches[id] = { success: success, error: error };
        var x = opts(o);
        h.postMessage({ op: 'watch', id: id, high: x.high, maxAge: x.maxAge });
        return id;
      };
      g.clearWatch = function (id) {
        if (!watches[id]) return;
        delete watches[id];
        h.postMessage({ op: 'clear', id: id });
      };
    })();
    """
}
