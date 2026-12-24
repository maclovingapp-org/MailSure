import Foundation

/// Looks for bounces and replies in the person's mailbox. Opens folders read-only (EXAMINE) and reads with PEEK,
/// so nothing is marked as read, moved or deleted. Only mail from a mail system, or mail that quotes a test
/// email's ID, is ever downloaded.
struct IMAPReader: Sendable {
    let account: MailboxAccount
    let password: String
    let connect: MailConnector

    struct Message: Sendable {
        var received: Date?
        var raw: Data
    }

    /// One server response: its text, with `{}` where each literal was.
    private struct Response {
        var text = ""
        var literals: [Data] = []
    }

    private static let literalLimit = 1024 * 1024
    static let messageLimit = 256 * 1024
    /// Newest messages read per folder and test; more than this means someone else's bounce storm.
    private static let candidateLimit = 40

    func signIn() async throws {
        try await withSession { session in _ = try await session.run("EXAMINE INBOX") }
    }

    /// Candidate messages for each token, from the inbox and the junk, trash, archive and all-mail folders.
    func candidates(for tests: [(token: String, sentAt: Date)]) async throws -> [String: [Message]] {
        var found: [String: [Message]] = [:]
        try await withSession { session in
            for folder in try await folders(session) {
                do { _ = try await session.run("EXAMINE \(Self.quoted(folder))") } catch let error as MailError {
                    // The inbox must open, or no news would look like good news.
                    if folder == "INBOX" { throw error }
                    guard case .badAnswer = error else { throw error }
                    continue
                }
                for test in tests {
                    let since = Self.searchDate(test.sentAt.addingTimeInterval(-24 * 60 * 60))
                    let answer = try await session.run(
                        "UID SEARCH SINCE \(since) OR OR OR FROM \"mailer-daemon\" FROM \"postmaster\" FROM \"microsoftexchange\" TEXT \"\(test.token)\"")
                    let uids = answer.filter { $0.text.uppercased().hasPrefix("* SEARCH") }
                        .flatMap { $0.text.split(separator: " ").compactMap { Int($0) } }.sorted()
                    for uid in uids.suffix(Self.candidateLimit) {
                        let fetched = try await session.run("UID FETCH \(uid) (INTERNALDATE BODY.PEEK[]<0.\(Self.messageLimit)>)")
                        for response in fetched {
                            guard let raw = response.literals.last else { continue }
                            found[test.token, default: []].append(Message(received: Self.internalDate(response.text), raw: raw))
                        }
                    }
                }
            }
        }
        return found
    }

    private func folders(_ session: Session) async throws -> [String] {
        let wanted = ["\\JUNK", "\\TRASH", "\\ALL", "\\ARCHIVE"]
        let listed = (try? await session.run("LIST \"\" \"*\"")) ?? []
        return ["INBOX"] + listed.compactMap { response in
            guard let (flags, name) = Self.folder(in: response.text), !flags.contains("\\NOSELECT"),
                  wanted.contains(where: flags.contains) else { return nil }
            return name
        }
    }

    // MARK: - Session

    private actor Session {
        private let channel: MailChannel
        private var count = 0

        init(_ channel: MailChannel) { self.channel = channel }

        /// Sends a command and returns the untagged responses, or throws when the server says NO or BAD.
        @discardableResult
        func run(_ command: String, continuation: String? = nil) async throws -> [Response] {
            count += 1
            let tag = "a\(count)"
            try await channel.send("\(tag) \(command)")
            var responses: [Response] = []
            while true {
                let response = try await next()
                if response.text.hasPrefix("+") {
                    guard let continuation else { throw MailError.badAnswer(response.text) }
                    try await channel.send(continuation)
                } else if response.text.hasPrefix("\(tag) ") {
                    let status = response.text.dropFirst(tag.count + 1)
                    guard status.uppercased().hasPrefix("OK") else { throw MailError.badAnswer(String(status.prefix(300))) }
                    return responses
                } else {
                    responses.append(response)
                }
            }
        }

        func next() async throws -> Response {
            var response = Response()
            while true {
                let line = try await channel.readLine().mailText
                guard let size = IMAPReader.literalSize(line) else {
                    response.text += line
                    return response
                }
                guard size <= IMAPReader.literalLimit else { throw MailError.badAnswer("a message that is too large") }
                response.text += line[..<(line.lastIndex(of: "{") ?? line.endIndex)] + "{}"
                response.literals.append(try await channel.readBytes(size))
            }
        }
    }

    private func withSession(_ body: (Session) async throws -> Void) async throws {
        let channel = MailChannel(connect(account.imap))
        do {
            let session = Session(channel)
            if account.imap.security == .tls { try await channel.secure() }
            let greeting = try await session.next()
            guard greeting.text.uppercased().hasPrefix("* OK") else { throw MailError.badAnswer(String(greeting.text.prefix(200))) }
            if account.imap.security == .startTLS {
                do { try await session.run("STARTTLS") } catch MailError.badAnswer { throw MailError.notSecure }
                try await channel.secure()
            }
            let capabilities = try await session.run("CAPABILITY").map(\.text).joined(separator: " ").uppercased()
            do {
                if capabilities.contains("AUTH=PLAIN") {
                    try await session.run("AUTHENTICATE PLAIN", continuation: SMTPSender.plain(account.login, password))
                } else {
                    try await session.run("LOGIN \(Self.quoted(account.login)) \(Self.quoted(password))")
                }
            } catch MailError.badAnswer(let text) {
                throw MailError.signInFailed(text)
            }
            try await body(session)
            try? await channel.send("z LOGOUT")
            await channel.close()
        } catch {
            await channel.close()
            throw error
        }
    }

    // MARK: - Parsing

    static func quoted(_ text: String) -> String {
        "\"" + text.filter { $0 != "\r" && $0 != "\n" && $0 != "\r\n" }
            .replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// The byte count when a line ends in `{123}`.
    static func literalSize(_ line: String) -> Int? {
        guard line.hasSuffix("}"), let open = line.lastIndex(of: "{") else { return nil }
        return Int(line[line.index(after: open)...].dropLast()).flatMap { $0 >= 0 ? $0 : nil }
    }

    /// `* LIST (\HasNoChildren \Junk) "/" "[Gmail]/Spam"` as its flags (uppercased) and name.
    static func folder(in line: String) -> (flags: [String], name: String)? {
        guard let match = line.firstMatch(of: /(?i)^\* LIST \(([^)]*)\) (?:NIL|"(?:\\.|[^"])*") (?:"((?:\\.|[^"\\])*)"|([^ "]+))$/) else { return nil }
        let flags = match.1.uppercased().split(separator: " ").map(String.init)
        if let name = match.2 { return (flags, String(name).replacing(/\\(.)/) { String($0.output.1) }) }
        return match.3.map { (flags, String($0)) }
    }

    static func searchDate(_ date: Date) -> String { formatter("d-MMM-yyyy").string(from: date) }

    static func internalDate(_ text: String) -> Date? {
        guard let match = text.firstMatch(of: /(?i)INTERNALDATE "([^"]+)"/) else { return nil }
        return formatter("d-MMM-yyyy HH:mm:ss Z").date(from: match.1.trimmingCharacters(in: .whitespaces))
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = format
        return formatter
    }
}
