import Foundation
import Testing
@testable import MailSureCore

@Suite struct ReacherClientTests {
    @Test func sendsSecretAndOptions() async throws {
        let transport = MockTransport { _ in (200, reacherAnswer(reachable: "safe")) }
        let options = ReacherOptions(fromEmail: "check@example.org", helloName: "mx.example.org",
                                     proxy: ReacherProxy(host: "proxy.example", port: 1080, username: "u", password: "p"))
        let client = ReacherClient(server: testServer, options: options, transport: transport)
        _ = try await client.check("anna@example.com")

        let request = try #require(transport.requests.first)
        #expect(request.url?.absoluteString == "https://reacher.test/v1/check_email")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "x-reacher-secret") == "s3cret")
        let sent = body(of: request)
        #expect(sent["to_email"] as? String == "anna@example.com")
        #expect(sent["from_email"] as? String == "check@example.org")
        #expect(sent["hello_name"] as? String == "mx.example.org")
        let proxy = sent["proxy"] as? [String: Any]
        #expect(proxy?["host"] as? String == "proxy.example")
        #expect(proxy?["port"] as? Int == 1080)
    }

    @Test func fallsBackToV0() async throws {
        let transport = MockTransport { request in
            request.url!.path.hasPrefix("/v1") ? (404, Data()) : (200, reacherAnswer(reachable: "invalid", deliverable: false))
        }
        let output = try await ReacherClient(server: testServer, transport: transport).check("x@example.com")
        #expect(output.isReachable == .invalid)
        #expect(transport.requests.map(\.url!.path) == ["/v1/check_email", "/v0/check_email"])
    }

    @Test func wrongSecret() async {
        let transport = MockTransport { _ in (401, Data("Unauthorized".utf8)) }
        await #expect(throws: ReacherError.unauthorized) {
            try await ReacherClient(server: testServer, transport: transport).check("x@example.com")
        }
    }

    @Test func decodesErrorObjects() throws {
        let data = reacherAnswer(reachable: "unknown", smtpError: ["type": "SmtpError", "message": "Connection refused"])
        let output = try ReacherOutput.decode(data)
        #expect(output.isReachable == .unknown)
        #expect(output.smtpError == "SmtpError: Connection refused")
        #expect(output.canConnectSMTP == nil)
        #expect(output.method == "Smtp")
    }

    @Test func rejectsGarbage() {
        #expect(throws: ReacherError.self) { try ReacherOutput.decode(Data("<html>".utf8)) }
        #expect(throws: ReacherError.self) { try ReacherOutput.decode(json(["is_reachable": "maybe"])) }
    }
}

@Suite struct VerifierTests {
    func verify(_ email: String, answer: Data) async -> VerificationResult {
        let transport = MockTransport { _ in (200, answer) }
        return await Verifier(client: ReacherClient(server: testServer, transport: transport)).verify(email)
    }

    @Test func deliverable() async {
        let r = await verify("anna@gmail.com", answer: reacherAnswer(reachable: "safe"))
        #expect(r.verdict == .deliverable)
        #expect(r.reasons == [.mailboxExists])
        #expect(r.isCatchAll == false)
        #expect(r.isFreeProvider)
        #expect(r.mxRecords == [MXRecord(preference: 0, host: "alt1.gmail-smtp-in.l.google.com")])
        #expect(r.source == .server)
    }

    @Test func mailboxNotFound() async {
        let r = await verify("nobody@example.com", answer: reacherAnswer(reachable: "invalid", deliverable: false))
        #expect(r.verdict == .undeliverable)
        #expect(r.reasons == [.mailboxNotFound])
    }

    @Test func noMailServer() async {
        let r = await verify("x@example.com", answer: reacherAnswer(reachable: "invalid", acceptsMail: false, records: []))
        #expect(r.reasons == [.noMailServer])
    }

    @Test func disabledMailbox() async {
        let r = await verify("x@example.com", answer: reacherAnswer(reachable: "invalid", deliverable: false, disabled: true))
        #expect(r.reasons == [.mailboxDisabled])
    }

    @Test func catchAllIsRisky() async {
        let r = await verify("x@example.com", answer: reacherAnswer(reachable: "risky", catchAll: true))
        #expect(r.verdict == .risky)
        #expect(r.reasons == [.catchAll])
        #expect(r.isCatchAll == true)
    }

    @Test func roleAndDisposableReasons() async {
        let r = await verify("info@example.com", answer: reacherAnswer(reachable: "risky", disposable: true, role: true))
        #expect(r.reasons == [.disposable, .roleAccount])
    }

    @Test func blockedPort25() async {
        let r = await verify("x@example.com", answer: reacherAnswer(reachable: "unknown", canConnect: false))
        #expect(r.verdict == .unknown)
        #expect(r.reasons == [.smtpUnreachable])
    }

    @Test func yahooHidesMailboxes() async {
        let r = await verify("x@yahoo.com", answer: reacherAnswer(reachable: "unknown", records: ["mta6.am0.yahoodns.net"]))
        #expect(r.reasons == [.providerHidesMailboxes])
    }

    @Test func badSyntaxNeverCallsServer() async {
        let transport = MockTransport { _ in Issue.record("server called"); return (500, Data()) }
        let r = await Verifier(client: ReacherClient(server: testServer, transport: transport)).verify("anna@@example")
        #expect(r.verdict == .undeliverable)
        #expect(r.reasons == [.invalidSyntax])
        #expect(r.source == .local)
        #expect(transport.requests.isEmpty)
    }

    @Test func noServerYet() async {
        let r = await Verifier(client: nil).verify("anna@gmial.com")
        #expect(r.verdict == .unknown)
        #expect(r.reasons == [.serverNotSetUp])
        #expect(r.suggestion == "anna@gmail.com")
        let disposable = await Verifier(client: nil).verify("x@yopmail.com")
        #expect(disposable.verdict == .risky)
    }

    @Test func serverFailureIsUnknown() async {
        let transport = MockTransport { _ in (500, Data("boom".utf8)) }
        let r = await Verifier(client: ReacherClient(server: testServer, transport: transport)).verify("anna@example.com")
        #expect(r.verdict == .unknown)
        #expect(r.reasons == [.serverError])
        #expect(r.smtp?.error?.contains("500") == true)
    }
}
