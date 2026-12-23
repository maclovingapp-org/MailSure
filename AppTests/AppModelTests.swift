import MailSureCore
import XCTest
@testable import MailSure

/// App-hosted tests for the model's server wiring. They launch the app as a test host.
@MainActor
final class AppModelTests: XCTestCase {
    func testNoServerUntilDeployed() {
        let defaults = UserDefaults(suiteName: "MailSureAppTests-\(UUID().uuidString)")!
        let model = AppModel(defaults: defaults, historyURL: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).json"))
        model.setServerKind(.custom)
        defaults.set("not a url", forKey: DefaultsKey.customServerURL)
        XCTAssertNil(model.server)
    }

    func testProxyOptions() {
        let defaults = UserDefaults(suiteName: "MailSureAppTests-\(UUID().uuidString)")!
        defaults.set(true, forKey: DefaultsKey.proxyEnabled)
        defaults.set("proxy.example", forKey: DefaultsKey.proxyHost)
        let model = AppModel(defaults: defaults, historyURL: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).json"))
        XCTAssertEqual(model.options.proxy?.host, "proxy.example")
        XCTAssertEqual(model.options.proxy?.port, 1080)
    }
}
