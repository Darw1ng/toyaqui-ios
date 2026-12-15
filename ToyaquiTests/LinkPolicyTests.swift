import CoreLocation
import XCTest
@testable import Toyaqui

final class LinkPolicyTests: XCTestCase {
    private let server = URL(string: "https://toyaqui.com.mx")!
    private func d(_ s: String) -> LinkPolicy.Action { LinkPolicy.decide(server: server, url: URL(string: s)!) }

    func testAppPagesStayInApp() {
        XCTAssertEqual(d("https://toyaqui.com.mx/"), .inApp)
        XCTAssertEqual(d("https://toyaqui.com.mx/entrar"), .inApp)
        XCTAssertEqual(d("https://toyaqui.com.mx/app/checar/in"), .inApp)
        XCTAssertEqual(d("https://toyaqui.com.mx/admin/prenomina"), .inApp)
        XCTAssertEqual(d("https://toyaqui.com.mx/kiosko"), .inApp)
        XCTAssertEqual(d("https://toyaqui.com.mx/q/abc123"), .inApp)
        XCTAssertEqual(d("https://toyaqui.com.mx/privacidad"), .inApp)
        XCTAssertEqual(d("https://TOYAQUI.com.mx:443/eliminar-datos"), .inApp)
        XCTAssertEqual(d("blob:https://toyaqui.com.mx/6f1c"), .inApp)
    }

    /// Pago de planes: no se abre (App Store 3.1.1).
    func testPaymentsAreUnavailable() {
        XCTAssertEqual(d("https://checkout.stripe.com/c/pay/cs_live_x"), .unavailable)
        XCTAssertEqual(d("https://billing.stripe.com/p/session/x"), .unavailable)
        XCTAssertEqual(d("https://stripe.com/"), .unavailable)
        XCTAssertEqual(d("https://notstripe.com/"), .browser)
    }

    /// El alta de negocios no está en la app (no se crean cuentas en ella, App Store 5.1.1).
    func testBusinessSignupIsUnavailable() {
        XCTAssertEqual(d("https://toyaqui.com.mx/registro"), .unavailable)
        XCTAssertEqual(d("https://toyaqui.com.mx/registro?plan=business"), .unavailable)
        XCTAssertEqual(d("https://toyaqui.com.mx/invitacion/abc"), .inApp)
        XCTAssertEqual(d("https://toyaqui.com.mx/registros"), .inApp)
    }

    func testMarketingPagesAreNotOpened() {
        XCTAssertEqual(d("https://toyaqui.com.mx/como-funciona"), .ignore)
        XCTAssertEqual(d("https://toyaqui.com.mx/como-funcionaX"), .inApp)
    }

    func testTechnicalPagesAndOtherSitesGoToBrowser() {
        XCTAssertEqual(d("https://toyaqui.com.mx/docs"), .browser)
        XCTAssertEqual(d("https://toyaqui.com.mx/dev/whatsapp"), .browser)
        XCTAssertEqual(d("https://example.com/app"), .browser)
        XCTAssertEqual(d("https://toyaqui.com.mx.evil.com/app"), .browser)
        XCTAssertEqual(d("http://toyaqui.com.mx/app"), .browser)
        XCTAssertEqual(d("https://toyaqui.com.mx:8443/app"), .browser)
    }

    func testWhatsAppAndOtherSchemesOpenTheirApp() {
        XCTAssertEqual(d("https://wa.me/5212291234821"), .externalApp)
        XCTAssertEqual(d("https://api.whatsapp.com/send?phone=52"), .externalApp)
        XCTAssertEqual(d("mailto:contacto@toyaqui.com.mx"), .externalApp)
        XCTAssertEqual(d("tel:2712081561"), .externalApp)
        XCTAssertEqual(d("maps://?q=19.4,-99.1"), .externalApp)
    }
}

final class QuickActionTests: XCTestCase {
    func testShortcutTypesRoundTrip() {
        for action in QuickAction.allCases {
            XCTAssertEqual(QuickAction(shortcutType: action.shortcutType), action)
            XCTAssertTrue(action.path.hasPrefix("/app"))
        }
        XCTAssertNil(QuickAction(shortcutType: "mx.otra.app.punch"))
        XCTAssertNil(QuickAction(shortcutType: "mx.toyaqui.app.nada"))
    }

    /// Los tipos de Info.plist existen en QuickAction (si no, el atajo no haría nada).
    func testInfoPlistShortcutsAreKnown() throws {
        let items = try XCTUnwrap(Bundle(for: WebViewController.self).object(forInfoDictionaryKey: "UIApplicationShortcutItems") as? [[String: Any]])
        XCTAssertFalse(items.isEmpty)
        for item in items {
            let type = try XCTUnwrap(item["UIApplicationShortcutItemType"] as? String)
            XCTAssertNotNil(QuickAction(shortcutType: type), type)
        }
    }

    func testDeepLinks() {
        XCTAssertEqual(DeepLink.path(for: URL(string: "toyaqui://app/historial")!), "/app/historial")
        XCTAssertEqual(DeepLink.path(for: URL(string: "toyaqui://app")!), "/app")
        XCTAssertEqual(DeepLink.path(for: URL(string: "toyaqui://app/perfil?rostro=1")!), "/app/perfil?rostro=1")
        XCTAssertEqual(DeepLink.path(for: URL(string: "toyaqui://")!), "/")
        XCTAssertEqual(DeepLink.path(for: URL(string: "toyaqui://app/../../etc")!), "/")
        XCTAssertNil(DeepLink.path(for: URL(string: "https://toyaqui.com.mx/app")!))
    }
}

final class GeoBridgeTests: XCTestCase {
    func testFreshness() {
        let start = Date()
        let old = CLLocationStub.make(age: 60)
        let recent = CLLocationStub.make(age: 0)
        XCTAssertFalse(GeoBridge.isFresh(old, startedAt: start, maxAge: 0))
        XCTAssertTrue(GeoBridge.isFresh(recent, startedAt: start, maxAge: 0))
        XCTAssertTrue(GeoBridge.isFresh(old, startedAt: start, maxAge: 120))
    }

    func testWaitsForAccuracyThenGivesUp() {
        XCTAssertTrue(GeoBridge.shouldDeliver(accuracy: 12, waited: 0))
        XCTAssertFalse(GeoBridge.shouldDeliver(accuracy: 300, waited: 1))
        XCTAssertTrue(GeoBridge.shouldDeliver(accuracy: 300, waited: GeoBridge.settleSeconds))
    }

    func testScriptsMentionHandlers() {
        XCTAssertTrue(WebScripts.geolocation.contains("messageHandlers.\(WebScripts.geoHandler)"))
        XCTAssertTrue(WebScripts.bootstrap(version: "1.0.0").contains("display-mode"))
        XCTAssertTrue(WebScripts.bootstrap(version: "1.0.0").contains("'1.0.0'"))
    }
}

enum CLLocationStub {
    static func make(age: TimeInterval) -> CLLocation {
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 18.88, longitude: -96.93),
            altitude: 0, horizontalAccuracy: 10, verticalAccuracy: -1,
            timestamp: Date().addingTimeInterval(-age)
        )
    }
}
