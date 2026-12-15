import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var main: WebViewController? { window?.rootViewController as? WebViewController }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        // Acción rápida del ícono o liga toyaqui://… al abrir la app: empieza ahí.
        let path = connectionOptions.shortcutItem.flatMap { QuickAction(shortcutType: $0.type)?.path }
            ?? connectionOptions.urlContexts.first.flatMap { DeepLink.path(for: $0.url) }
            ?? "/"
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = WebViewController(serverURL: AppConfig.serverURL, initialPath: path)
        window.makeKeyAndVisible()
        self.window = window
    }

    /// Acción rápida con la app ya abierta.
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        guard let action = QuickAction(shortcutType: shortcutItem.type) else { return completionHandler(false) }
        main?.open(path: action.path)
        completionHandler(true)
    }

    /// toyaqui://app/historial con la app ya abierta.
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        guard let path = URLContexts.first.flatMap({ DeepLink.path(for: $0.url) }) else { return }
        main?.open(path: path)
    }
}
