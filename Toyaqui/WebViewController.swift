import SafariServices
import UIKit
import WebKit

/// Toyaquí dentro de una app nativa: ubicación por CoreLocation, cámara sin avisos repetidos para la
/// verificación facial, sesión guardada (y la llave del teléfono vinculado), jalar para recargar,
/// descargas (Excel, CSV, PDF, evidencias) con la hoja de compartir, pantalla encendida en modo kiosko,
/// acciones rápidas del ícono, diálogos nativos y pantalla sin conexión.
final class WebViewController: UIViewController {
    private let serverURL: URL
    private let initialPath: String
    private var webView: WKWebView!
    private let progressView = UIProgressView(progressViewStyle: .bar)
    private let offlineView = OfflineView()
    private var geo: GeoBridge!
    private var progressObservation: NSKeyValueObservation?
    private var urlObservation: NSKeyValueObservation?
    /// Archivo destino de cada descarga en curso.
    private var downloads: [ObjectIdentifier: URL] = [:]
    private var darkTheme = true {
        didSet { if darkTheme != oldValue { applyTheme() } }
    }

    private var startURL: URL { url(for: initialPath) }

    init(serverURL: URL, initialPath: String = "/") {
        self.serverURL = serverURL
        self.initialPath = initialPath
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    override var preferredStatusBarStyle: UIStatusBarStyle { darkTheme ? .lightContent : .darkContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Palette.night

        geo = GeoBridge(allowedHost: serverURL.host)

        let content = WKUserContentController()
        content.addUserScript(WKUserScript(source: WebScripts.bootstrap(version: AppConfig.version), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        content.addUserScript(WKUserScript(source: WebScripts.geolocation, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        content.add(WeakScriptHandler(geo), name: WebScripts.geoHandler)
        content.add(WeakScriptHandler(self), name: WebScripts.themeHandler)

        let config = WKWebViewConfiguration()
        config.userContentController = content
        config.websiteDataStore = .default()
        // La cámara de la verificación facial se ve dentro de la página, no a pantalla completa.
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        // El servidor puede saber que la visita viene de la app.
        config.applicationNameForUserAgent = "ToyaquiApp/\(AppConfig.version) (iOS)"

        webView = WKWebView(frame: .zero, configuration: config)
        geo.webView = webView
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = false
        webView.isOpaque = false
        // La web acomoda la muesca y la barra de inicio (viewport-fit=cover + env(safe-area-inset-*)).
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        #endif

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        progressView.progressTintColor = Palette.accent
        progressView.trackTintColor = .clear
        progressView.isHidden = true

        offlineView.isHidden = true
        offlineView.onRetry = { [weak self] in self?.retry() }

        for v in [webView!, progressView, offlineView] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
        }
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            progressView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progressView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressView.heightAnchor.constraint(equalToConstant: 2),
            offlineView.topAnchor.constraint(equalTo: view.topAnchor),
            offlineView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            offlineView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            offlineView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
            guard let self else { return }
            let p = Float(wv.estimatedProgress)
            self.progressView.setProgress(p, animated: true)
            self.progressView.isHidden = p >= 1
        }
        // La web (React Router) cambia de página sin recargar: la URL se sigue por KVO.
        urlObservation = webView.observe(\.url, options: [.new]) { [weak self] _, _ in
            self?.updateForCurrentPage()
        }
        applyTheme()
        webView.load(URLRequest(url: startURL))
    }

    // MARK: Página actual

    private func updateForCurrentPage() {
        // Las ligas internas de la web (React Router) no pasan por decidePolicyFor: si una lleva a una
        // página que la app no abre (alta de negocios, presentación), se regresa a la anterior.
        if let current = webView?.url {
            let decision = LinkPolicy.decide(server: serverURL, url: current)
            if decision == .ignore || decision == .unavailable {
                if webView.canGoBack { webView.goBack() } else { webView.load(URLRequest(url: url(for: "/entrar"))) }
                if decision == .unavailable { handle(decision, url: current) }
                return
            }
        }
        let path = currentPath() ?? ""
        // Kiosko (tablet en la sucursal): la pantalla no se apaga.
        UIApplication.shared.isIdleTimerDisabled = path == "/kiosko" || path.hasPrefix("/kiosko/")
    }

    private func currentPath() -> String? {
        guard let url = webView?.url, LinkPolicy.decide(server: serverURL, url: url) == .inApp else { return nil }
        return url.path.isEmpty ? "/" : url.path
    }

    private func applyTheme() {
        let bg = darkTheme ? Palette.night : Palette.light
        view.backgroundColor = bg
        webView?.backgroundColor = bg
        webView?.scrollView.backgroundColor = bg
        webView?.underPageBackgroundColor = bg
        webView?.scrollView.refreshControl?.tintColor = darkTheme ? Palette.muted : .gray
        offlineView.setDark(darkTheme)
        setNeedsStatusBarAppearanceUpdate()
    }

    private func url(for path: String) -> URL {
        URL(string: path, relativeTo: serverURL)?.absoluteURL ?? serverURL
    }

    /// Abre una página de la app (acciones rápidas del ícono y ligas toyaqui://).
    func open(path: String) {
        offlineView.isHidden = true
        webView.load(URLRequest(url: url(for: path)))
    }

    private func presentOnTop(_ vc: UIViewController) {
        var top: UIViewController = self
        while let p = top.presentedViewController { top = p }
        top.present(vc, animated: true)
    }

    // MARK: Acciones

    @objc private func pullToRefresh(_ sender: UIRefreshControl) {
        if webView.url == nil { webView.load(URLRequest(url: startURL)) } else { webView.reload() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { sender.endRefreshing() }
    }

    private func retry() {
        offlineView.isHidden = true
        if let url = webView.url, url.scheme?.hasPrefix("http") == true {
            webView.reload()
        } else {
            webView.load(URLRequest(url: startURL))
        }
    }

    private func showOffline(for error: Error) {
        let ns = error as NSError
        // Cancelaciones normales: otra navegación empezó, o la convertimos en descarga.
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        if ns.domain == "WebKitErrorDomain" && ns.code == 102 { return }
        offlineView.isHidden = false
        view.bringSubviewToFront(offlineView)
    }

    private func openExternally(_ url: URL) {
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    private func handle(_ action: LinkPolicy.Action, url: URL) {
        switch action {
        case .inApp, .ignore: break
        case .browser:
            if url.scheme?.lowercased() == "https" {
                let safari = SFSafariViewController(url: url)
                safari.preferredControlTintColor = Palette.accentDeep
                presentOnTop(safari)
            } else {
                openExternally(url)
            }
        case .externalApp:
            openExternally(url)
        case .unavailable:
            alert("Esta opción no está disponible en la app.")
        }
    }

    private func share(fileAt url: URL) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            pop.permittedArrowDirections = []
        }
        presentOnTop(sheet)
    }

    private func alert(_ message: String) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Aceptar", style: .default))
        presentOnTop(a)
    }
}

// MARK: - Tema de la web

extension WebViewController: WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == WebScripts.themeHandler, let theme = message.body as? String else { return }
        darkTheme = theme != "light"
    }
}

// MARK: - Navegación

extension WebViewController: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        if action.shouldPerformDownload { return decisionHandler(.download) }
        guard let url = action.request.url else { return decisionHandler(.allow) }
        // iframes y recursos: siempre (mapas, verificación facial).
        if let frame = action.targetFrame, !frame.isMainFrame { return decisionHandler(.allow) }
        let decision = LinkPolicy.decide(server: serverURL, url: url)
        if decision == .inApp { return decisionHandler(.allow) }
        decisionHandler(.cancel)
        handle(decision, url: url)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor response: WKNavigationResponse,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void
    ) {
        guard response.isForMainFrame else { return decisionHandler(.allow) }
        let http = response.response as? HTTPURLResponse
        let disposition = (http?.value(forHTTPHeaderField: "Content-Disposition") ?? "").lowercased()
        let mime = (response.response.mimeType ?? "").lowercased()
        // Prenómina (Excel, CSV), constancias PDF y evidencias: se guardan y se ofrecen para compartir.
        if disposition.hasPrefix("attachment") || !response.canShowMIMEType
            || mime == "application/pdf" || mime == "text/csv" {
            return decisionHandler(.download)
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        offlineView.isHidden = true
        updateForCurrentPage()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        showOffline(for: error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        showOffline(for: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

// MARK: - Descargas

extension WebViewController: WKDownloadDelegate {
    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping @MainActor @Sendable (URL?) -> Void
    ) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            return completionHandler(nil)
        }
        let name = suggestedFilename.isEmpty ? "archivo" : suggestedFilename
        let dest = dir.appendingPathComponent(name)
        downloads[ObjectIdentifier(download)] = dest
        completionHandler(dest)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let url = downloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
        share(fileAt: url)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloads.removeValue(forKey: ObjectIdentifier(download))
        alert("No se pudo descargar el archivo. Intenta de nuevo.")
    }
}

// MARK: - Ventanas nuevas, cámara y diálogos de JavaScript

extension WebViewController: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard let url = action.request.url else { return nil }
        // Archivos que la web abre en otra pestaña (justificantes, fotos): se descargan y se comparten,
        // así la app no pierde la página en la que estaba.
        if url.scheme?.lowercased() == "blob" {
            webView.startDownload(using: action.request) { [weak self] download in download.delegate = self }
            return nil
        }
        let decision = LinkPolicy.decide(server: serverURL, url: url)
        if decision == .inApp {
            // target="_blank" a páginas de Toyaquí (aviso de privacidad, términos): hoja con la página.
            let safari = SFSafariViewController(url: url)
            safari.preferredControlTintColor = Palette.accentDeep
            presentOnTop(safari)
        } else {
            handle(decision, url: url)
        }
        return nil
    }

    /// La verificación facial usa la cámara: con el permiso de iOS ya dado a la app, la web de Toyaquí
    /// no vuelve a preguntar en cada checada. Otros sitios o el micrófono, con el aviso normal.
    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void
    ) {
        let ours = origin.protocol == serverURL.scheme && origin.host.lowercased() == serverURL.host?.lowercased()
        decisionHandler(ours && type == .camera ? .grant : .prompt)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable () -> Void
    ) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Aceptar", style: .default) { _ in completionHandler() })
        presentOnTop(a)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "Aceptar", style: .default) { _ in completionHandler(true) })
        presentOnTop(a)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable (String?) -> Void
    ) {
        let a = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        a.addTextField { $0.text = defaultText }
        a.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in completionHandler(nil) })
        a.addAction(UIAlertAction(title: "Aceptar", style: .default) { _ in completionHandler(a.textFields?.first?.text) })
        presentOnTop(a)
    }
}

// MARK: - Sin conexión

final class OfflineView: UIView {
    var onRetry: (() -> Void)?
    private let title = UILabel()
    private let body = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)

        let icon = UIImageView(image: UIImage(systemName: "wifi.slash", withConfiguration: UIImage.SymbolConfiguration(pointSize: 44, weight: .semibold)))
        icon.tintColor = Palette.accent

        title.text = "Sin conexión"
        title.font = .systemFont(ofSize: 26, weight: .bold)
        title.textAlignment = .center

        body.text = "No pudimos abrir Toyaquí. Revisa tu internet e intenta de nuevo. Lo que ya checaste sin señal se envía solo al volver la conexión."
        body.font = .systemFont(ofSize: 17)
        body.textAlignment = .center
        body.numberOfLines = 0

        var config = UIButton.Configuration.filled()
        config.title = "Reintentar"
        config.baseBackgroundColor = Palette.accent
        config.baseForegroundColor = Palette.night
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 28, bottom: 12, trailing: 28)
        let button = UIButton(configuration: config)
        button.addAction(UIAction { [weak self] _ in self?.onRetry?() }, for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [icon, title, body, button])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 14
        stack.setCustomSpacing(26, after: body)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -32),
        ])
        setDark(true)
    }

    func setDark(_ dark: Bool) {
        backgroundColor = dark ? Palette.night : Palette.light
        title.textColor = dark ? Palette.text : Palette.night
        body.textColor = dark ? Palette.muted : .darkGray
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }
}
