import Foundation
import Synchronization
import Testing
@testable import MailSureCore

/// A scripted mail server. Each rule answers the client's lines that start with a prefix.
final class FakeMailServer: MailConnection {
    private struct State {
        var pending: [Data]
        var written = ""
        var inData = false
        var message = ""
        var secured = 0
        var isClosed = false
    }
    private let state: Mutex<State>
    private let answer: @Sendable (String) -> String?

    init(greeting: String, answer: @escaping @Sendable (String) -> String?) {
        state = Mutex(State(pending: [Data(greeting.utf8)]))
        self.answer = answer
    }

    var transcript: String { state.withLock { $0.written } }
    var message: String { state.withLock { $0.message } }
    var secured: Int { state.withLock { $0.secured } }
    var isClosed: Bool { state.withLock { $0.isClosed } }

    func read() async throws -> Data {
        try state.withLock {
            guard !$0.pending.isEmpty else { throw MailError.closed }
            return $0.pending.removeFirst()
        }
    }

    func write(_ data: Data) async throws {
        let text = String(decoding: data, as: UTF8.self)
        state.withLock { state in
            state.written += text
            if state.inData {
                state.message += text
                state.inData = false
                if let reply = answer("<message>") { state.pending.append(Data(reply.utf8)) }
                return
            }
            for line in text.components(separatedBy: "\r\n") where !line.isEmpty {
                guard let reply = answer(line) else { continue }
                if line == "DATA", reply.hasPrefix("354") { state.inData = true }
                // Split in two, as a network would.
                let bytes = Data(reply.utf8)
                state.pending.append(Data(bytes.prefix(bytes.count / 2)))
                state.pending.append(Data(bytes.dropFirst(bytes.count / 2)))
                state.pending.removeAll(where: \.isEmpty)
            }
        }
    }

    func secure() async { state.withLock { $0.secured += 1 } }
    func close() async { state.withLock { $0.isClosed = true } }
}

private let account = MailboxAccount(provider: .other, address: "me@mine.example", name: "Ana \"A\" Li",
                                     smtp: MailServer(host: "smtp.mine.example", port: 465),
                                     imap: MailServer(host: "imap.mine.example", port: 993))
private let sentAt = Date(timeIntervalSince1970: 1_797_000_000)
private let token = "ms0123456789abcdef"

private func smtp(rcpt: String = "250 ok", final: String? = "250 queued", auth: String = "235 in",
                  hello: String = "250-mine\r\n250 AUTH PLAIN LOGIN") -> FakeMailServer {
    FakeMailServer(greeting: "220 hi\r\n") { line in
        if line.hasPrefix("EHLO") { return hello + "\r\n" }
        if line.hasPrefix("AUTH") { return auth + "\r\n" }
        if line.hasPrefix("MAIL") { return "250 ok\r\n" }
        if line.hasPrefix("RCPT") { return rcpt + "\r\n" }
        if line == "DATA" { return "354 go\r\n" }
        if line == "STARTTLS" { return "220 go\r\n" }
        if line == "<message>" { return final.map { $0 + "\r\n" } }
        return nil
    }
}

private func mailer(_ server: FakeMailServer, _ account: MailboxAccount = account) -> TestMailer {
    TestMailer(account: account, password: "pass word") { _ in server }
}

private func risky(_ reasons: [Reason] = [.catchAll], verdict: Verdict = .risky, test: TestEmail? = nil) -> VerificationResult {
    VerificationResult(input: "bob@there.example", email: "bob@there.example", verdict: verdict, reasons: reasons,
                       domain: "there.example", source: .server, testEmail: test)
}

private func waiting(sentAt: Date = sentAt) -> VerificationResult {
    risky(test: TestEmail(token: token, sender: account.address, sentAt: sentAt, priorVerdict: .risky))
}

private func report(action: String = "failed", status: String = "5.1.1", detail: String = "smtp; 550 5.1.1 user unknown",
                    from: String = "Mail Delivery Subsystem <mailer-daemon@mine.example>", id: String = token,
                    recipient: String = "bob@there.example") -> String {
    """
    From: \(from)
    Message-ID: <other@mine.example>
    Content-Type: multipart/report; boundary="b";
     report-type=delivery-status

    --b
    Content-Type: text/plain

    Your message wasn't delivered.
    --b
    Content-Type: message/delivery-status

    Reporting-MTA: dns; mine.example

    Final-Recipient: rfc822; \(recipient)
    Action: \(action)
    Status: \(status)
    Diagnostic-Code: \(detail)
     (continued)

    --b
    Content-Type: message/rfc822

    Message-ID: <\(id)@mine.example>
    Status: 2.0.0
    Action: delivered

    --b--
    """.replacingOccurrences(of: "\n", with: "\r\n")
}

private func find(_ raw: String, recipient: String = "bob@there.example") -> TestFinding {
    BounceParser.finding(in: raw, token: token, recipient: recipient)
}

@Suite struct SendingTests {
    @Test func sendsOneMessageAndStartsWaiting() async throws {
        let server = smtp()
        let sent = try await mailer(server).send(to: risky(), subject: "Hi", body: "One\n.two\nthree", now: sentAt)
        let test = try #require(sent.testEmail)
        #expect(test.status == .waiting)
        #expect(test.priorVerdict == .risky)
        #expect(sent.verdict == .risky)
        #expect(server.transcript.contains("MAIL FROM:<me@mine.example>\r\nRCPT TO:<bob@there.example>\r\nDATA"))
        #expect(server.message.contains("Message-ID: <\(test.token)@mine.example>"))
        #expect(server.message.contains("From: \"Ana \\\"A\\\" Li\" <me@mine.example>"))
        #expect(server.message.contains("\r\n..two\r\n"), "a leading dot is doubled")
        #expect(server.message.hasSuffix("three\r\n.\r\n"))
        #expect(server.secured == 1)
        #expect(server.isClosed)
    }

    @Test func passwordOnlyGoesOutEncrypted() async throws {
        var plain = account
        plain.smtp.security = .startTLS
        let refusing = smtp()
        await #expect(throws: MailError.notSecure) { try await mailer(refusing, plain).send(to: risky(), subject: "", body: "") }
        #expect(!refusing.transcript.contains("AUTH"))

        let offering = smtp(hello: "250-STARTTLS\r\n250 AUTH PLAIN")
        _ = try await mailer(offering, plain).send(to: risky(), subject: "", body: "")
        let text = offering.transcript
        #expect(offering.secured == 1)
        let upgrade = try #require(text.range(of: "STARTTLS")), auth = try #require(text.range(of: "AUTH PLAIN"))
        #expect(upgrade.lowerBound < auth.lowerBound)
    }

    @Test func textReceivedBeforeTLSEndsTheSession() async throws {
        var plain = account
        plain.smtp.security = .startTLS
        let server = FakeMailServer(greeting: "220 hi\r\n") { line in
            line.hasPrefix("EHLO") ? "250 STARTTLS\r\n" : line == "STARTTLS" ? "220 go\r\n250 slipped in\r\n" : nil
        }
        await #expect(throws: MailError.notSecure) { try await mailer(server, plain).send(to: risky(), subject: "", body: "") }
    }

    @Test func signInFailureIsExplained() async {
        await #expect(throws: MailError.signInFailed("5.7.8 no")) {
            try await mailer(smtp(auth: "535 5.7.8 no")).send(to: risky(), subject: "", body: "")
        }
    }

    @Test func unknownMailboxAtTheOwnServerCountsAsABounce() async throws {
        let sent = try await mailer(smtp(rcpt: "550 5.1.1 User unknown")).send(to: risky(), subject: "", body: "")
        #expect(sent.verdict == .undeliverable)
        #expect(sent.testEmail?.status == .bounced)
    }

    @Test(arguments: ["550 5.4.5 Daily sending limit exceeded", "451 4.3.0 try later", "554 5.7.1 relay denied"])
    func otherRefusalsSayNothingAboutTheAddress(reply: String) async {
        await #expect(throws: MailError.rejected(String(reply.dropFirst(4)))) {
            try await mailer(smtp(rcpt: reply)).send(to: risky(), subject: "", body: "")
        }
    }

    @Test func aDropWhileSendingIsUncertain() async {
        await #expect(throws: MailError.uncertain) { try await mailer(smtp(final: nil)).send(to: risky(), subject: "", body: "") }
    }

    @Test func headersCannotBeInjected() {
        let data = MessageBuilder.build(from: account, to: "bob@there.example", subject: "Hi\r\nBcc: all@x.example", body: "b", token: token, date: sentAt)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("\r\nBcc:"))
        #expect(text.contains("Subject: Hi"))
    }

    @Test func otherAlphabetsAreEncoded() throws {
        let body = "আমি দেখছি ঠিকানাটা কাজ করে কি না।"
        let data = MessageBuilder.build(from: account, to: "bob@there.example", subject: "ঠিকানা যাচাই করছি আজকে সকালে", body: body, token: token, date: sentAt)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.utf8.count == text.unicodeScalars.count)
        #expect(text.components(separatedBy: "\r\n").allSatisfy { $0.count <= 100 })
        let encoded = try #require(text.components(separatedBy: "\r\n\r\n").last)
        #expect(Data(base64Encoded: encoded, options: .ignoreUnknownCharacters).map { String(decoding: $0, as: UTF8.self) } == body)
    }
}

@Suite struct BounceTests {
    @Test func readsADeliveryReport() {
        guard case .bounced(let bounce) = find(report()) else { Issue.record("no bounce"); return }
        #expect(bounce.kind == .address)
        #expect(bounce.code == "5.1.1")
        #expect(bounce.detail == "550 5.1.1 user unknown (continued)")
    }

    @Test func aDelayIsNotABounce() { #expect(find(report(action: "delayed", status: "4.4.1", detail: "smtp; timeout")) == .delayed) }
    @Test func aDeliveredNoticeIsNothing() { #expect(find(report(action: "relayed", status: "2.1.5", detail: "ok")) == .nothing) }

    @Test func someoneElsesBounceIsIgnored() {
        #expect(find(report(id: "another", recipient: "eve@else.example")) == .nothing)
    }

    @Test func aReplacedMessageIDStillMatchesByAddress() {
        guard case .bounced = find(report(id: "rewritten", recipient: "BOB@there.example")) else { Issue.record("no bounce"); return }
    }

    @Test func theSentCopyIsNotNews() {
        #expect(find("From: me@mine.example\r\nMessage-ID: <\(token)@mine.example>\r\n\r\nHi") == .nothing)
        #expect(find("From: bob@there.example\r\nMessage-ID: <\(token)@x>\r\n\r\nHi") == .nothing)
    }

    @Test func aReplyCountsOnlyFromTheAddress() {
        let reply = "From: Bob <Bob@There.example>\r\nIn-Reply-To: <\(token)@mine.example>\r\n\r\nGot it"
        #expect(find(reply) == .replied)
        #expect(find(reply.replacingOccurrences(of: "Bob@There", with: "eve@else")) == .nothing)
        #expect(find("From: bob@there.example\r\n\r\nUnrelated") == .nothing)
    }

    @Test func readsAPlainLetter() {
        let letter = "From: MAILER-DAEMON@old.example\r\nSubject: failure notice\r\n\r\n<bob@there.example>:\r\n550 no such user here\r\n"
        guard case .bounced(let bounce) = find(letter) else { Issue.record("no bounce"); return }
        #expect(bounce.kind == .address)
        #expect(find("From: postmaster@old.example\r\n\r\nbob@there.example: still trying to deliver") == .delayed)
    }

    @Test(arguments: [
        ("5.1.1", "550 user unknown", Bounce.Kind.address), ("5.2.1", "mailbox disabled", .address),
        ("5.2.2", "over quota", .mailboxFull), ("4.2.2", "full", .mailboxFull), ("5.7.1", "message blocked as spam", .refused),
        ("5.7.26", "unauthenticated mail", .refused), ("5.7.1", "Recipient address rejected: user unknown", .address),
        ("5.4.1", "Recipient address rejected: Access denied", .address), ("5.4.4", "host not found", .address),
        ("4.4.7", "message expired", .address), ("5.1.8", "bad sender", .refused), ("5.0.0", "blocked by policy", .refused),
    ])
    func classifies(code: String, detail: String, kind: Bounce.Kind) {
        #expect(BounceParser.classify(code: code, detail: detail).kind == kind)
    }

    @Test func oldMailDoesNotCount() {
        let raw = Data(report(id: "rewritten").utf8)
        let old = IMAPReader.Message(received: sentAt.addingTimeInterval(-3600), raw: raw)
        let new = IMAPReader.Message(received: sentAt.addingTimeInterval(60), raw: raw)
        #expect(BounceParser.finding(in: [old], token: token, recipient: "bob@there.example", sentAt: sentAt) == .nothing)
        #expect(BounceParser.finding(in: [old, new], token: token, recipient: "bob@there.example", sentAt: sentAt) != .nothing)
    }
}

@Suite struct MailboxReadingTests {
    private func imap(inbox: String = "ok") -> FakeMailServer {
        let message = report()
        return FakeMailServer(greeting: "* OK ready\r\n") { line in
            let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            // The continuation after AUTHENTICATE.
            guard parts.count == 2 else { return "a2 OK in\r\n" }
            let (tag, command) = (parts[0], parts[1])
            if command == "CAPABILITY" { return "* CAPABILITY IMAP4rev1 AUTH=PLAIN\r\n\(tag) OK\r\n" }
            if command.hasPrefix("AUTHENTICATE") { return "+ \r\n" }
            if command.hasPrefix("LIST") {
                return "* LIST (\\HasNoChildren) \"/\" \"INBOX\"\r\n* LIST (\\HasNoChildren \\Junk) \"/\" \"[Gmail]/Spam\"\r\n"
                    + "* LIST (\\Sent) \"/\" \"Sent\"\r\n* LIST (\\NoSelect \\Archive) \"/\" Old\r\n\(tag) OK\r\n"
            }
            if command.hasPrefix("EXAMINE \"INBOX\"") { return inbox == "ok" ? "* 3 EXISTS\r\n\(tag) OK\r\n" : "\(tag) NO gone\r\n" }
            if command.hasPrefix("EXAMINE") { return "* 1 EXISTS\r\n\(tag) OK\r\n" }
            if command.hasPrefix("UID SEARCH") { return "* SEARCH 7\r\n\(tag) OK\r\n" }
            if command.hasPrefix("UID FETCH") {
                return "* 1 FETCH (UID 7 INTERNALDATE \"19-Dec-2099 10:00:00 +0000\" BODY[]<0> {\(message.utf8.count)}\r\n\(message))\r\n\(tag) OK\r\n"
            }
            return nil
        }
    }

    @Test func findsABounceWithoutChangingTheMailbox() async throws {
        let server = imap()
        let result = waiting()
        let findings = try await mailer(server).look(for: [result])
        guard case .bounced = findings[result.id] else { Issue.record("no bounce: \(findings)"); return }
        let text = server.transcript
        #expect(text.contains("EXAMINE \"[Gmail]/Spam\""))
        #expect(!text.contains("\"Sent\"") && !text.contains("Old"))
        #expect(!text.contains("SELECT") && !text.contains("STORE"))
        #expect(text.contains("BODY.PEEK[]"))
        #expect(server.isClosed)
    }

    @Test func anInboxThatDoesNotOpenIsAnError() async {
        await #expect(throws: MailError.self) { try await mailer(imap(inbox: "gone")).look(for: [waiting()]) }
    }

    @Test func parsesFoldersAndDates() {
        #expect(IMAPReader.folder(in: "* LIST (\\Junk) NIL \"a \\\"b\\\"\"")?.name == "a \"b\"")
        #expect(IMAPReader.folder(in: "* LIST (\\Junk) \"/\" Junk")?.name == "Junk")
        #expect(IMAPReader.internalDate("x INTERNALDATE \" 1-Jan-1970 00:01:00 +0000\"") == Date(timeIntervalSince1970: 60))
        #expect(IMAPReader.literalSize("a {12}") == 12)
        #expect(IMAPReader.literalSize("a {x}") == nil)
        #expect(IMAPReader.quoted("a\"b\\c\r\nd") == "\"a\\\"b\\\\cd\"")
    }
}

@Suite struct TestOutcomeTests {
    private let hour: TimeInterval = 3600

    @Test func verifiedAfterAnHourWithoutABounce() {
        var result = waiting()
        result.apply(.nothing, at: sentAt.addingTimeInterval(hour - 1))
        #expect(result.verdict == .risky && result.testEmail?.status == .waiting)
        result.apply(.nothing, at: sentAt.addingTimeInterval(hour))
        #expect(result.verdict == .deliverable && result.testEmail?.status == .verified)
        #expect(result.reasons == [.catchAll], "the first reason stays")
        #expect(result.summary == "Your test email didn’t bounce.")
    }

    @Test func aBounceMakesItUndeliverableEvenLate() {
        var result = waiting()
        result.apply(.nothing, at: sentAt.addingTimeInterval(hour))
        result.apply(.bounced(Bounce(kind: .address)), at: sentAt.addingTimeInterval(5 * hour))
        #expect(result.verdict == .undeliverable && result.testEmail?.status == .bounced)
    }

    @Test func aRefusedMessageLeavesTheVerdict() {
        var result = waiting()
        result.apply(.bounced(Bounce(kind: .refused)), at: sentAt)
        #expect(result.verdict == .risky && result.testEmail?.status == .inconclusive)
        #expect(result.canBeVerified)
    }

    @Test func aReplySettlesIt() {
        var result = waiting()
        result.apply(.replied, at: sentAt.addingTimeInterval(60))
        #expect(result.verdict == .deliverable)
        #expect(result.testEmail?.needsWatching(at: sentAt.addingTimeInterval(120)) == false)
    }

    @Test func aDelayNeverCountsAsVerified() {
        var result = waiting()
        result.apply(.nothing, at: sentAt.addingTimeInterval(hour))
        result.apply(.delayed, at: sentAt.addingTimeInterval(4 * hour))
        #expect(result.verdict == .risky && result.testEmail?.status == .waiting)
        result.apply(.nothing, at: sentAt.addingTimeInterval(10 * hour))
        #expect(result.testEmail?.status == .waiting)
        result.apply(.delayed, at: sentAt.addingTimeInterval(73 * hour))
        #expect(result.testEmail?.status == .inconclusive)
    }

    @Test func whatCanBeVerified() {
        #expect(risky().canBeVerified)
        #expect(risky([.smtpUnclear], verdict: .unknown).canBeVerified)
        #expect(!risky([.mailboxExists], verdict: .deliverable).canBeVerified)
        #expect(!risky([.mailboxNotFound], verdict: .undeliverable).canBeVerified)
        #expect(!waiting().canBeVerified)
        #expect(!risky().mayChangeOnRecheck)
        #expect(risky([.smtpUnclear], verdict: .unknown).mayChangeOnRecheck)
    }

    @Test func historyKeepsTestsAndReadsOldFiles() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "mailsure-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let old = risky()
        let store = HistoryStore(fileURL: url)
        try await store.add([old])
        #expect(try !String(contentsOf: url, encoding: .utf8).contains("testEmail"))
        #expect(await HistoryStore(fileURL: url).all().first?.testEmail == nil)

        var tested = old
        tested.testEmail = waiting().testEmail
        try await store.update(tested)
        try await store.update(risky())
        let saved = await HistoryStore(fileURL: url).all()
        #expect(saved.count == 1)
        #expect(saved.first?.testEmail == tested.testEmail)
    }

    @Test func providersAndPasswords() {
        #expect(MailProvider.guess(for: "a@icloud.com") == .icloud)
        #expect(MailProvider.guess(for: "a@own.example") == nil)
        #expect(MailboxAccount.cleaned(password: "abcd efgh", for: .gmail) == "abcdefgh")
        #expect(MailboxAccount.cleaned(password: "a b", for: .other) == "a b")
    }
}

/// Greets real mail servers without signing in. Off unless MAILSURE_LIVE is set, because it needs the network.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MAILSURE_LIVE"] != nil)) struct LiveMailServerTests {
    @Test(arguments: [MailProvider.gmail, .icloud, .yahoo, .fastmail])
    func serversAnswerOverTLS(provider: MailProvider) async throws {
        let servers = try #require(provider.servers)
        let smtp = MailChannel(StreamMailConnection(servers.smtp))
        if servers.smtp.security == .tls { try await smtp.secure() }
        #expect(try await smtp.readLine().mailText.hasPrefix("220"))
        if servers.smtp.security == .startTLS {
            #expect(try await hello(smtp).contains("STARTTLS"))
            try await smtp.send("STARTTLS")
            #expect(try await smtp.readLine().mailText.hasPrefix("220"))
            try await smtp.secure()
        }
        #expect(try await hello(smtp).contains("AUTH"))
        await smtp.close()

        let imap = MailChannel(StreamMailConnection(servers.imap))
        try await imap.secure()
        #expect(try await imap.readLine().mailText.hasPrefix("* OK"))
        await imap.close()
    }

    private func hello(_ channel: MailChannel) async throws -> String {
        try await channel.send("EHLO [127.0.0.1]")
        var text = ""
        while true {
            let line = try await channel.readLine().mailText
            text += line + "\n"
            if line.dropFirst(3).first != "-" { return text }
        }
    }

    @Test(arguments: ["expired.badssl.com", "wrong.host.badssl.com", "self-signed.badssl.com"])
    func badCertificatesAreRefused(host: String) async {
        let connection = StreamMailConnection(MailServer(host: host, port: 443))
        await connection.secure()
        await #expect(throws: MailError.self) {
            try await connection.write(Data("GET / HTTP/1.1\r\nHost: \(host)\r\nConnection: close\r\n\r\n".utf8))
            _ = try await connection.read()
        }
        await connection.close()
    }
}

@Suite struct HostileServerTests {
    @Test(arguments: ["{-5}", "{-9223372036854775808}", "{99999999999999999999}", "{}", "{abc}"])
    func absurdLengthsAreRefusedNotFatal(length: String) async {
        #expect(IMAPReader.literalSize("* 1 FETCH (BODY[] \(length)") == nil)
        let server = FakeMailServer(greeting: "* OK hi\r\n") { line in
            let tag = line.prefix { $0 != " " }
            return "* 1 FETCH (BODY[] \(length)\r\n\(tag) OK done\r\n"
        }
        let reader = IMAPReader(account: account, password: "x", connect: { _ in server })
        _ = try? await reader.signIn()
        #expect(server.isClosed)
    }

    @Test func randomServerAnswersNeverCrash() async {
        let pieces = ["* ", "a1 ", "OK", "NO", "{3}", "{-1}", "250", "250-", "+", "\"", "\\", "(", ")", "\r\n", "\n", "\0", "é", "SEARCH 1 -2 x", "LIST (\\Junk) \"/\" "]
        for _ in 0..<2_000 {
            let text = (0..<Int.random(in: 1...30)).map { _ in pieces.randomElement()! }.joined()
            let server = FakeMailServer(greeting: text) { _ in text }
            _ = try? await IMAPReader(account: account, password: "x", connect: { _ in server }).candidates(for: [(token, sentAt)])
            let other = FakeMailServer(greeting: "220 " + text) { _ in text }
            try? await SMTPSender(account: account, password: "x", connect: { _ in other }).send(Data("hi".utf8), to: "a@example.com")
            _ = BounceParser.finding(in: "From: mailer-daemon\n\n" + text, token: token, recipient: "a@example.com")
        }
    }

    /// Answers from Fly.io carry the server's secret, so nothing may reach a cache on disk.
    @Test func answersAreNotCachedOnDisk() {
        #expect((URLSessionTransport().session.configuration.urlCache?.diskCapacity ?? 0) == 0)
        #expect(URLSessionTransport().session !== URLSession.shared)
    }
}
