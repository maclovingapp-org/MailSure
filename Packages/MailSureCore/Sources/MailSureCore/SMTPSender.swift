import Foundation

/// Sends one message through the person's own outgoing mail server.
struct SMTPSender: Sendable {
    let account: MailboxAccount
    let password: String
    let connect: MailConnector

    struct Reply: Sendable {
        var code: Int
        var text: String
        var isOK: Bool { (200..<300).contains(code) }
    }

    /// The server refused the address itself while taking the message.
    struct RecipientRefused: Error { var reply: Reply }

    /// Signs in and leaves, without sending anything.
    func signIn() async throws {
        try await withSession { _ in }
    }

    func send(_ message: Data, to recipient: String) async throws {
        try await withSession { channel in
            let from = try await command("MAIL FROM:<\(account.address)>", channel)
            guard from.isOK else { throw MailError.rejected(from.text) }
            let to = try await command("RCPT TO:<\(recipient)>", channel)
            guard to.isOK else { throw RecipientRefused(reply: to) }
            let data = try await command("DATA", channel)
            guard data.code == 354 else { throw MailError.rejected(data.text) }
            let final: Reply
            do {
                try await channel.send(Self.dotStuffed(message) + Data("\r\n.\r\n".utf8))
                final = try await reply(channel)
            } catch {
                throw MailError.uncertain
            }
            guard final.isOK else { throw MailError.rejected(final.text) }
        }
    }

    private func withSession(_ body: (MailChannel) async throws -> Void) async throws {
        let channel = MailChannel(connect(account.smtp))
        do {
            try await open(channel)
            try await body(channel)
            try? await channel.send("QUIT")
            await channel.close()
        } catch {
            await channel.close()
            throw error
        }
    }

    private func open(_ channel: MailChannel) async throws {
        if account.smtp.security == .tls { try await channel.secure() }
        let greeting = try await reply(channel)
        guard greeting.isOK else { throw MailError.badAnswer(greeting.text) }
        // A neutral name: the Mac's own name is nobody's business.
        var hello = try await command("EHLO [127.0.0.1]", channel)
        guard hello.isOK else { throw MailError.badAnswer(hello.text) }
        if account.smtp.security == .startTLS {
            guard hello.text.uppercased().contains("STARTTLS") else { throw MailError.notSecure }
            guard try await command("STARTTLS", channel).code == 220 else { throw MailError.notSecure }
            try await channel.secure()
            hello = try await command("EHLO [127.0.0.1]", channel)
            guard hello.isOK else { throw MailError.badAnswer(hello.text) }
        }
        let mechanisms = hello.text.uppercased().split(separator: "\n").first { $0.hasPrefix("AUTH") } ?? ""
        let signedIn: Reply
        if mechanisms.contains("PLAIN") || !mechanisms.contains("LOGIN") {
            signedIn = try await command("AUTH PLAIN \(Self.plain(account.login, password))", channel)
        } else {
            _ = try await command("AUTH LOGIN", channel)
            _ = try await command(Data(account.login.utf8).base64EncodedString(), channel)
            signedIn = try await command(Data(password.utf8).base64EncodedString(), channel)
        }
        guard signedIn.isOK else { throw MailError.signInFailed(signedIn.text) }
    }

    private func command(_ line: String, _ channel: MailChannel) async throws -> Reply {
        try await channel.send(line)
        return try await reply(channel)
    }

    /// Reads a reply, joining its continuation lines.
    private func reply(_ channel: MailChannel) async throws -> Reply {
        var lines: [String] = []
        while true {
            let line = try await channel.readLine().mailText
            guard line.count >= 3, let code = Int(line.prefix(3)) else { throw MailError.badAnswer(String(line.prefix(200))) }
            lines.append(String(line.dropFirst(4)))
            if line.dropFirst(3).first != "-" { return Reply(code: code, text: lines.joined(separator: "\n")) }
            guard lines.count < 200 else { throw MailError.badAnswer("a reply that never ends") }
        }
    }

    static func plain(_ login: String, _ password: String) -> String {
        Data("\0\(login)\0\(password)".utf8).base64EncodedString()
    }

    /// A line starting with a dot gets another one, so it can't end the message early.
    static func dotStuffed(_ message: Data) -> Data {
        var text = message.mailText.replacingOccurrences(of: "\r\n.", with: "\r\n..")
        if text.hasPrefix(".") { text = "." + text }
        while text.hasSuffix("\r\n") { text.removeLast() }
        return Data(text.utf8)
    }
}

/// Writes the test email as a plain-text message.
enum MessageBuilder {
    static func build(from account: MailboxAccount, to recipient: String, subject: String, body: String, token: String, date: Date) -> Data {
        let domain = EmailSyntax.parse(account.address)?.domain ?? "localhost"
        let name = oneLine(account.name)
        let from = name.isEmpty ? account.address : "\(displayName(name)) <\(account.address)>"
        let lines = body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        let isPlain = lines.allSatisfy { $0.utf8.count <= 900 && $0.allSatisfy(\.isASCII) }
        let text = lines.joined(separator: "\r\n")
        let content = isPlain ? text
            : Data(text.utf8).base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
        return Data("""
        From: \(from)
        To: \(recipient)
        Subject: \(encoded(oneLine(subject)))
        Date: \(dateText(date))
        Message-ID: <\(token)@\(domain)>
        MIME-Version: 1.0
        Content-Type: text/plain; charset=utf-8
        Content-Transfer-Encoding: \(isPlain ? "7bit" : "base64")

        \(content)
        """.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n").utf8)
    }

    /// Header values never carry a line break, which would let text add headers of its own.
    static func oneLine(_ text: String) -> String {
        String(text.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ? " " : Character($0) })
            .trimmingCharacters(in: .whitespaces)
    }

    static func encoded(_ text: String) -> String {
        guard !text.allSatisfy(\.isASCII) || text.contains("=?") else { return text }
        // An encoded word holds at most 75 characters, so long text becomes several.
        var words: [String] = [], chunk = ""
        for character in text {
            if (chunk + String(character)).utf8.count > 42 { words.append(chunk); chunk = "" }
            chunk.append(character)
        }
        words.append(chunk)
        return words.map { "=?utf-8?B?\(Data($0.utf8).base64EncodedString())?=" }.joined(separator: "\n ")
    }

    private static func displayName(_ name: String) -> String {
        guard name.allSatisfy(\.isASCII) else { return encoded(name) }
        return "\"" + name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, d MMM yyyy HH:mm:ss Z"
        return formatter.string(from: date)
    }
}
