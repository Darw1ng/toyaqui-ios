import UIKit

enum AppConfig {
    /// Servidor de Toyaquí; viene de Info.plist (TOYAQUI_SERVER_URL en project.yml).
    static var serverURL: URL {
        let raw = (Bundle.main.object(forInfoDictionaryKey: "ToyaquiServerURL") as? String) ?? ""
        return URL(string: raw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))) ?? URL(string: "https://toyaqui.com.mx")!
    }

    static var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0"
    }

    /// Soporte genérico de SitiRT (desarrollador de la app).
    static let supportURL = URL(string: "https://sitirt.mx/soporte/")!
}

/// Los mismos tonos que la app web (apps/web/src/styles.css).
enum Palette {
    static let night = UIColor(red: 0x03 / 255, green: 0x03 / 255, blue: 0x04 / 255, alpha: 1)
    static let light = UIColor(red: 0xF1 / 255, green: 0xF3 / 255, blue: 0xF6 / 255, alpha: 1)
    static let text = UIColor(red: 0xE8 / 255, green: 0xEE / 255, blue: 0xF7 / 255, alpha: 1)
    static let muted = UIColor(red: 0xA3 / 255, green: 0xAB / 255, blue: 0xB8 / 255, alpha: 1)
    static let accent = UIColor(red: 0x7F / 255, green: 0xD6 / 255, blue: 0xCD / 255, alpha: 1)
    static let accentDeep = UIColor(red: 0x3F / 255, green: 0xAF / 255, blue: 0xA6 / 255, alpha: 1)
}
