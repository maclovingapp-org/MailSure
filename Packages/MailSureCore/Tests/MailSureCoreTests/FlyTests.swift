import Foundation
import Synchronization
import Testing
@testable import MailSureCore

@Suite struct FlyDeployerTests {
    @Test func authorizationHeader() {
        #expect(FlyDeployer(token: "FlyV1 fm2_abc,fm2_def").authorization == "FlyV1 fm2_abc,fm2_def")
        #expect(FlyDeployer(token: "fm2_abc").authorization == "FlyV1 fm2_abc")
        #expect(FlyDeployer(token: "  personal123 \n").authorization == "Bearer personal123")
    }

    @Test func listsOrganizations() async throws {
        let transport = MockTransport { request in
            #expect(request.url == FlyDeployer.graphQL)
            return (200, json(["data": ["organizations": ["nodes": [
                ["slug": "personal", "name": "Anna Smith"], ["slug": "acme", "name": "Acme Inc"],
            ]]]]))
        }
        let orgs = try await FlyDeployer(token: "t", transport: transport).organizations()
        #expect(orgs.map(\.slug) == ["personal", "acme"])
    }

    @Test func badToken() async {
        let transport = MockTransport { _ in (401, Data()) }
        await #expect(throws: FlyError.unauthorized) { try await FlyDeployer(token: "t", transport: transport).organizations() }
    }

    /// A fake Fly.io: the first app name is taken, everything else succeeds, Reacher answers on its second poll.
    func fakeFly(failMachine: Bool = false) -> MockTransport {
        let appCalls = Mutex(0)
        let readyPolls = Mutex(0)
        return MockTransport { request in
            let path = request.url!.path
            switch (request.httpMethod!, path) {
            case ("POST", "/v1/apps"):
                return appCalls.withLock { calls in
                    calls += 1
                    return calls == 1 ? (422, json(["error": "app name taken"])) : (201, json(["id": "app1"]))
                }
            case ("POST", let p) where p.hasSuffix("/ip_assignments"):
                return (200, json(["ip": "1.2.3.4"]))
            case ("POST", let p) where p.hasSuffix("/machines"):
                return failMachine ? (422, json(["error": "no capacity"])) : (200, json(["id": "m1", "state": "created"]))
            case ("GET", let p) where p.hasSuffix("/wait"):
                return (200, json(["ok": true]))
            case ("POST", "/v1/check_email"):
                let n = readyPolls.withLock { $0 += 1; return $0 }
                return n < 2 ? (502, Data()) : (200, reacherAnswer(reachable: "invalid", acceptsMail: false, records: []))
            case ("DELETE", _):
                return (202, Data())
            default:
                Issue.record("unexpected \(request.httpMethod!) \(path)")
                return (404, Data())
            }
        }
    }

    @Test func deploysReacher() async throws {
        let transport = fakeFly()
        let steps = Mutex<[FlyDeployStep]>([])
        let deployer = FlyDeployer(token: "FlyV1 fm2_x", transport: transport, pollInterval: .zero)
        let deployment = try await deployer.deploy(orgSlug: "acme", region: "fra", secret: "abc") { step in
            steps.withLock { $0.append(step) }
        }

        #expect(deployment.appName.hasPrefix("mailsure-"))
        #expect(deployment.machineID == "m1")
        #expect(deployment.region == "fra")
        #expect(deployment.url.absoluteString == "https://\(deployment.appName).fly.dev")
        #expect(steps.withLock { $0 } == FlyDeployStep.allCases)

        let requests = transport.requests
        // Two app attempts (the first name was taken), with the org slug.
        let apps = requests.filter { $0.url!.path == "/v1/apps" }
        #expect(apps.count == 2)
        #expect(body(of: apps[1])["org_slug"] as? String == "acme")
        #expect(apps.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "FlyV1 fm2_x" })

        let ips = requests.filter { $0.url!.path.hasSuffix("/ip_assignments") }.map { body(of: $0)["type"] as? String }
        #expect(ips == ["shared_v4", "v6"])

        let machine = try #require(requests.first { $0.url!.path.hasSuffix("/machines") })
        let sent = body(of: machine)
        #expect(sent["region"] as? String == "fra")
        let config = try #require(sent["config"] as? [String: Any])
        #expect(config["image"] as? String == "registry-1.docker.io/reacherhq/backend:latest")
        let env = try #require(config["env"] as? [String: String])
        #expect(env["RCH__HEADER_SECRET"] == "abc")
        #expect(env["RCH__HTTP_HOST"] == "0.0.0.0")
        let service = try #require((config["services"] as? [[String: Any]])?.first)
        #expect(service["internal_port"] as? Int == 8080)
        #expect(service["autostop"] as? String == "stop")
        #expect(service["autostart"] as? Bool == true)

        let checks = requests.filter { $0.url!.path == "/v1/check_email" }
        #expect(checks.count == 2)
        #expect(checks.allSatisfy { $0.value(forHTTPHeaderField: "x-reacher-secret") == "abc" })
        #expect(!requests.contains { $0.httpMethod == "DELETE" })
    }

    @Test func cleansUpAfterFailure() async {
        let transport = fakeFly(failMachine: true)
        let deployer = FlyDeployer(token: "t", transport: transport, pollInterval: .zero)
        await #expect(throws: FlyError.self) { try await deployer.deploy(orgSlug: "personal", region: "iad", secret: "x") }
        let deletes = transport.requests.filter { $0.httpMethod == "DELETE" }
        #expect(deletes.count == 1)
        #expect(deletes.first?.url?.query == "force=true")
    }

    @Test func deleteIgnoresMissingApp() async throws {
        let transport = MockTransport { _ in (404, Data()) }
        try await FlyDeployer(token: "t", transport: transport).deleteApp("mailsure-gone")
    }

    @Test func machineState() async throws {
        let deployment = FlyDeployment(appName: "mailsure-a", orgSlug: "personal", region: "iad", machineID: "m1")
        let transport = MockTransport { request in
            #expect(request.url!.path == "/v1/apps/mailsure-a/machines/m1")
            return (200, json(["id": "m1", "state": "stopped"]))
        }
        #expect(try await FlyDeployer(token: "t", transport: transport).machineState(deployment) == "stopped")
    }

    @Test func secretsAreLongAndURLSafe() {
        let secret = FlyDeployer.makeSecret()
        #expect(secret.count >= 40)
        #expect(secret.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
        #expect(secret != FlyDeployer.makeSecret())
    }

    @Test func selfTest() async {
        let works = MockTransport { _ in (200, reacherAnswer(reachable: "invalid", deliverable: false)) }
        #expect(await SMTPSelfTest.run(ReacherClient(server: testServer, transport: works)) == .works)
        let blocked = MockTransport { _ in
            (200, reacherAnswer(reachable: "unknown", smtpError: ["type": "SmtpError", "message": "Connection timed out"]))
        }
        #expect(await SMTPSelfTest.run(ReacherClient(server: testServer, transport: blocked)) == .port25Blocked("SmtpError: Connection timed out"))
    }
}
