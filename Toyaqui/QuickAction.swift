import Foundation

/// Acciones rápidas del ícono (mantener presionado en la pantalla de inicio). Los tipos coinciden con
/// UIApplicationShortcutItems de Info.plist.
enum QuickAction: String, CaseIterable {
    case punch
    case history
    case visits
    case profile

    static let prefix = "mx.toyaqui.app."

    init?(shortcutType: String) {
        guard shortcutType.hasPrefix(Self.prefix) else { return nil }
        self.init(rawValue: String(shortcutType.dropFirst(Self.prefix.count)))
    }

    var shortcutType: String { Self.prefix + rawValue }

    /// Sección de la app del colaborador. Sin sesión, la web manda a "Entrar".
    var path: String {
        switch self {
        case .punch: return "/app"
        case .history: return "/app/historial"
        case .visits: return "/app/visitas"
        case .profile: return "/app/perfil"
        }
    }
}

/// Ligas toyaqui://ruta (por ejemplo toyaqui://app/historial): abren esa página de la app.
enum DeepLink {
    static func path(for url: URL) -> String? {
        guard url.scheme?.lowercased() == "toyaqui" else { return nil }
        let host = url.host ?? ""
        var path = "/" + host + url.path
        while path.contains("//") { path = path.replacingOccurrences(of: "//", with: "/") }
        if path.count > 1, path.hasSuffix("/") { path.removeLast() }
        // Solo rutas de la propia app (nada de ../ ni esquemas raros).
        guard !path.contains(".."), path.allSatisfy({ $0.isLetter || $0.isNumber || "/-_".contains($0) }) else { return "/" }
        if let q = url.query, !q.isEmpty { return path + "?" + q }
        return path
    }
}
