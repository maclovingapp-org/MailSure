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

    func testStoppedRunLeavesTheNextListAlone() async throws {
        let defaults = UserDefaults(suiteName: "MailSureAppTests-\(UUID().uuidString)")!
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let model = AppModel(defaults: defaults, historyURL: url)
        defaults.set(0.0, forKey: DefaultsKey.perDomainSeconds)
        model.loadBulk((0..<200).map { "a\($0)@example.com" })
        model.startBulk()
        await Task.yield()
        // A new list replaces it while the first run is still winding down.
        model.loadBulk((0..<200).map { "b\($0)@example.com" })
        model.startBulk()
        XCTAssertTrue(model.isBulkRunning)
        for _ in 0..<500 where model.isBulkRunning { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertFalse(model.isBulkRunning)
        XCTAssertEqual(model.bulkDone, 200)
        XCTAssertTrue(model.bulkRows.allSatisfy { $0.result?.email == $0.input })
        // The run ends by writing everything it found.
        let saved = await HistoryStore(fileURL: url).all()
        XCTAssertGreaterThanOrEqual(saved.count, 200)
        XCTAssertEqual(saved.count, model.history.count)
    }

    func testNoSecretsAreReadInTests() {
        XCTAssertTrue(Keychain.isOff)
        XCTAssertNil(Keychain.read(.flyToken))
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
