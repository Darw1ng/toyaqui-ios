import CoreLocation
import WebKit

/// Ubicación nativa para la web (ver WebScripts.geolocation). Solo se lee cuando la web la pide
/// (al checar, al confirmar permanencia o al marcar una geocerca): no hay rastreo en segundo plano.
final class GeoBridge: NSObject {
    private struct Request {
        let id: Int
        let startedAt: Date
        let maxAge: TimeInterval
        var best: CLLocation?
    }

    /// Precisión con la que se entrega una lectura sin esperar más.
    static let goodAccuracy: CLLocationAccuracy = 50
    /// Tiempo máximo esperando una lectura mejor antes de entregar la mejor que haya.
    static let settleSeconds: TimeInterval = 4

    weak var webView: WKWebView?
    private let allowedHost: String?
    private let manager = CLLocationManager()
    private var requests: [Int: Request] = [:]
    private var watches: Set<Int> = []
    private var askedFullAccuracy = false

    init(allowedHost: String?) {
        self.allowedHost = allowedHost?.lowercased()
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.activityType = .other
    }

    // MARK: Pedidos de la web

    private func handle(op: String, id: Int, maxAgeMs: Double) {
        switch op {
        case "get":
            let maxAge = max(0, maxAgeMs) / 1000
            if maxAge > 0, let last = manager.location, Date().timeIntervalSince(last.timestamp) <= maxAge, last.horizontalAccuracy >= 0 {
                return deliver(last, to: id)
            }
            requests[id] = Request(id: id, startedAt: Date(), maxAge: maxAge, best: nil)
            start()
        case "watch":
            watches.insert(id)
            start()
        case "cancel":
            requests.removeValue(forKey: id)
            stopIfIdle()
        case "clear":
            watches.remove(id)
            stopIfIdle()
        default:
            break
        }
    }

    private func start() {
        switch manager.authorizationStatus {
        case .notDetermined:
            // La respuesta llega en locationManagerDidChangeAuthorization.
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            failAll(code: 1, message: "Permite el acceso a tu ubicación en Ajustes > Toyaquí > Ubicación.")
        default:
            // Con ubicación aproximada no se puede validar la geocerca: se pide la precisa para este uso.
            if manager.accuracyAuthorization == .reducedAccuracy && !askedFullAccuracy {
                askedFullAccuracy = true
                manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: "Checar")
            }
            manager.startUpdatingLocation()
        }
    }

    private func stopIfIdle() {
        if requests.isEmpty && watches.isEmpty { manager.stopUpdatingLocation() }
    }

    // MARK: Respuestas a la web

    private func deliver(_ loc: CLLocation, to id: Int) {
        func num(_ v: Double, valid: Bool) -> String { valid && v.isFinite ? String(v) : "null" }
        let js = """
        window.__toyaquiGeo&&window.__toyaquiGeo.ok(\(id),{lat:\(loc.coordinate.latitude),lng:\(loc.coordinate.longitude),\
        acc:\(max(0, loc.horizontalAccuracy)),alt:\(num(loc.altitude, valid: loc.verticalAccuracy >= 0)),\
        altAcc:\(num(loc.verticalAccuracy, valid: loc.verticalAccuracy >= 0)),\
        heading:\(num(loc.course, valid: loc.course >= 0 && loc.speed > 0)),speed:\(num(loc.speed, valid: loc.speed >= 0)),\
        ts:\(Int64(loc.timestamp.timeIntervalSince1970 * 1000))})
        """
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    private func fail(_ id: Int, code: Int, message: String) {
        let msg = message.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
        webView?.evaluateJavaScript("window.__toyaquiGeo&&window.__toyaquiGeo.fail(\(id),\(code),'\(msg)')", completionHandler: nil)
    }

    private func failAll(code: Int, message: String) {
        for id in requests.keys { fail(id, code: code, message: message) }
        for id in watches { fail(id, code: code, message: message) }
        requests.removeAll()
        manager.stopUpdatingLocation()
    }

    /// Una lectura sirve para un pedido si es posterior a él (o dentro de maximumAge).
    static func isFresh(_ loc: CLLocation, startedAt: Date, maxAge: TimeInterval) -> Bool {
        loc.timestamp >= startedAt.addingTimeInterval(-max(maxAge, 2))
    }

    /// Entregar ya o esperar una lectura más precisa.
    static func shouldDeliver(accuracy: CLLocationAccuracy, waited: TimeInterval) -> Bool {
        accuracy <= goodAccuracy || waited >= settleSeconds
    }
}

// MARK: - CoreLocation

extension GeoBridge: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard !requests.isEmpty || !watches.isEmpty else { return }
        if manager.authorizationStatus != .notDetermined { start() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last(where: { $0.horizontalAccuracy >= 0 }) else { return }
        for id in watches { deliver(loc, to: id) }
        let now = Date()
        for (id, var req) in requests {
            guard Self.isFresh(loc, startedAt: req.startedAt, maxAge: req.maxAge) else { continue }
            if req.best == nil || loc.horizontalAccuracy <= req.best!.horizontalAccuracy { req.best = loc }
            let best = req.best!
            if Self.shouldDeliver(accuracy: best.horizontalAccuracy, waited: now.timeIntervalSince(req.startedAt)) {
                requests.removeValue(forKey: id)
                deliver(best, to: id)
            } else {
                requests[id] = req
            }
        }
        stopIfIdle()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let code = (error as? CLError)?.code
        switch code {
        case .locationUnknown:
            // Todavía no hay lectura: CoreLocation sigue intentando (la web tiene su propio tiempo límite).
            break
        case .denied:
            failAll(code: 1, message: "Permite el acceso a tu ubicación en Ajustes > Toyaquí > Ubicación.")
        default:
            failAll(code: 2, message: "No pudimos leer tu ubicación. Activa el GPS.")
        }
    }
}

// MARK: - Mensajes de la web

extension GeoBridge: WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        // Solo la web de Toyaquí (marco principal) puede pedir la ubicación.
        guard message.frameInfo.isMainFrame,
              message.frameInfo.securityOrigin.host.lowercased() == allowedHost,
              let body = message.body as? [String: Any],
              let op = body["op"] as? String,
              let id = (body["id"] as? NSNumber)?.intValue
        else { return }
        let maxAge = (body["maxAge"] as? NSNumber)?.doubleValue ?? 0
        handle(op: op, id: id, maxAgeMs: maxAge)
    }
}

/// WKUserContentController retiene a sus handlers: este intermediario evita el ciclo con la pantalla.
final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    private weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
