import Foundation

/// Sends test emails from the person's own mailbox and looks there for bounces.
public struct TestMailer: Sendable {
    public var account: MailboxAccount
    private let password: String
    private let connect: MailConnector

    public init(account: MailboxAccount, password: String) {
        self.init(account: account, password: password) { StreamMailConnection($0) }
    }

    init(account: MailboxAccount, password: String, connect: @escaping MailConnector) {
        self.account = account
        self.password = password
        self.connect = connect
    }

    private var sender: SMTPSender { SMTPSender(account: account, password: password, connect: connect) }
    private var reader: IMAPReader { IMAPReader(account: account, password: password, connect: connect) }

    /// Signs in to both servers without sending or reading any mail.
    public func testSignIn() async throws {
        try await sender.signIn()
        try await reader.signIn()
    }

    /// Sends one test email and returns the result with its test attached. When the person's own mail server
    /// already knows the mailbox doesn't exist, the result comes back bounced.
    public func send(to result: VerificationResult, subject: String, body: String, now: Date = Date()) async throws -> VerificationResult {
        let token = "ms" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let message = MessageBuilder.build(from: account, to: result.email, subject: subject, body: body, token: token, date: now)
        var result = result
        result.testEmail = TestEmail(token: token, sender: account.address, sentAt: now, priorVerdict: result.verdict)
        do {
            try await sender.send(message, to: result.email)
        } catch let refused as SMTPSender.RecipientRefused {
            let code = refused.reply.text.firstMatch(of: /\b5\.\d{1,3}\.\d{1,3}\b/).map { String($0.0) }
            guard (500..<600).contains(refused.reply.code),
                  ["5.1.1", "5.1.10", "5.2.1"].contains(code) || BounceParser.namesMissingMailbox(refused.reply.text)
            else { throw MailError.rejected(refused.reply.text) }
            result.apply(.bounced(Bounce(kind: .address, code: code, detail: refused.reply.text)), at: now)
        }
        return result
    }

    /// Looks once for news about every given result, by result id. Throws when the mailbox couldn't be read.
    public func look(for results: [VerificationResult]) async throws -> [UUID: TestFinding] {
        let waiting = results.compactMap { result in result.testEmail.map { (result, $0) } }
        guard !waiting.isEmpty else { return [:] }
        let found = try await reader.candidates(for: waiting.map { ($0.1.token, $0.1.sentAt) })
        return Dictionary(waiting.map { result, test in
            (result.id, BounceParser.finding(in: found[test.token] ?? [], token: test.token, recipient: result.email, sentAt: test.sentAt))
        }, uniquingKeysWith: { first, _ in first })
    }
}
