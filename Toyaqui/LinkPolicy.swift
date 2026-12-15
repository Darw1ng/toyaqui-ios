import Foundation

/// Qué hacer con cada enlace que abre la web.
enum LinkPolicy {
    enum Action: Equatable {
        /// Se queda en la app: páginas de Toyaquí en el mismo servidor.
        case inApp
        /// Navegador: otros sitios y páginas técnicas (documentación de la API).
        case browser
        /// mailto:, tel:, WhatsApp…: la app del teléfono que corresponda.
        case externalApp
        /// No se abre: páginas de venta del servicio. La app no lleva a contratar fuera de ella
        /// (App Store, guías 3.1.1 y 3.1.3).
        case ignore
        /// No se abre y se avisa: pago de planes (Stripe) y alta de negocios. Igual que .ignore, pero el
        /// usuario tocó un botón.
        case unavailable
    }

    /// Páginas técnicas que se ven mejor en el navegador.
    private static let browserPaths = ["/docs", "/dev"]
    /// Presentación del producto (planes y precios).
    private static let marketingPaths = ["/como-funciona"]
    /// Alta de negocios nuevos (prueba gratis y planes): se hace en la web. En la app solo entran cuentas
    /// que da de alta la empresa (colaboradores, RH e invitaciones), así no se crean cuentas desde la app.
    private static let unavailablePaths = ["/registro"]
    /// Pago y portal de facturación.
    private static let paymentHosts = ["stripe.com", "stripe.network"]
    /// Ligas de WhatsApp: directo a la app de WhatsApp.
    private static let whatsappHosts = ["wa.me", "api.whatsapp.com", "chat.whatsapp.com"]

    static func decide(server: URL, url: URL) -> Action {
        guard let scheme = url.scheme?.lowercased() else { return .inApp }
        switch scheme {
        case "about", "data", "blob", "javascript": return .inApp
        case "http", "https": break
        default: return .externalApp
        }
        let host = url.host?.lowercased() ?? ""
        if paymentHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return .unavailable }
        if whatsappHosts.contains(host) { return .externalApp }

        let sameServer = scheme == server.scheme?.lowercased()
            && host == server.host?.lowercased()
            && port(url) == port(server)
        guard sameServer else { return .browser }
        let path = url.path.isEmpty ? "/" : url.path
        if matches(path, marketingPaths) { return .ignore }
        if matches(path, unavailablePaths) { return .unavailable }
        if matches(path, browserPaths) { return .browser }
        // "/" es el arranque: como app instalada, la web manda directo a "Entrar" (ver WebScripts).
        return .inApp
    }

    private static func matches(_ path: String, _ prefixes: [String]) -> Bool {
        prefixes.contains { p in path == p || path.hasPrefix(p + "/") }
    }

    private static func port(_ u: URL) -> Int {
        if let p = u.port { return p }
        return u.scheme?.lowercased() == "http" ? 80 : 443
    }
}
