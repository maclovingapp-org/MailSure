import Foundation

/// Decides what a message says about a test email.
enum BounceParser {
    static func finding(in messages: [IMAPReader.Message], token: String, recipient: String, sentAt: Date) -> TestFinding {
        var result = TestFinding.nothing
        for message in messages {
            // SEARCH only knows whole days, so an older bounce for the same address can turn up. Two minutes of
            // slack covers clocks that disagree.
            if let received = message.received, received < sentAt.addingTimeInterval(-120) { continue }
            switch finding(in: message.raw.mailText, token: token, recipient: recipient) {
            case .bounced(let bounce): return .bounced(bounce)
            case .replied: result = .replied
            case .delayed: if result == .nothing { result = .delayed }
            case .nothing: break
            }
        }
        return result
    }

    static func finding(in raw: String, token: String, recipient: String) -> TestFinding {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let headers = text.components(separatedBy: "\n\n").first.map(unfolded) ?? ""
        // The copy in Sent or All Mail is the test email itself.
        if header("Message-ID", in: headers)?.contains(token) == true { return .nothing }

        let from = header("From", in: headers)?.lowercased() ?? ""
        let type = header("Content-Type", in: headers)?.lowercased() ?? ""
        let isReport = type.contains("report-type=delivery-status") || type.contains("report-type=\"delivery-status\"")
        let isFromMailSystem = ["mailer-daemon", "postmaster", "microsoftexchange"].contains { from.contains($0) }
        let quotesTest = text.contains(token)

        if isReport || isFromMailSystem {
            // Some providers replace the Message-ID; a report that names the address still counts.
            guard quotesTest || text.range(of: recipient, options: .caseInsensitive) != nil else { return .nothing }
            return report(text, recipient: recipient)
        }
        let sender = from.firstMatch(of: /<([^>]+)>/).map { String($0.1) } ?? from.trimmingCharacters(in: .whitespaces)
        return quotesTest && sender == recipient.lowercased() ? .replied : .nothing
    }

    private static func report(_ text: String, recipient: String) -> TestFinding {
        // Only the fields of the delivery report count; the returned message below it can say anything.
        let action = field("Action", in: text)?.lowercased()
        let status = field("Status", in: text)?.firstMatch(of: /[245]\.\d{1,3}\.\d{1,3}/).map { String($0.0) }
        let detail = field("Diagnostic-Code", in: text).map { $0.replacing(/(?i)^smtp;\s*/, with: "") }
        switch action {
        case "failed": return .bounced(classify(code: status, detail: detail))
        case "delayed": return .delayed
        case .some: return .nothing // delivered, relayed, expanded
        case nil: break
        }
        // Older servers write a plain letter instead of a report.
        let letter = text.lowercased()
        if ["delayed", "will retry", "still trying", "not yet been delivered"].contains(where: letter.contains) { return .delayed }
        let code = text.firstMatch(of: /\b5\.\d{1,3}\.\d{1,3}\b/).map { String($0.0) }
        let line = text.split(separator: "\n").first { $0.contains(/\b5\d\d[ -]/) }.map { String($0.prefix(300)) }
        guard code != nil || line != nil || ["undeliver", "failure", "failed", "returned mail", "couldn't be delivered", "could not be delivered"]
            .contains(where: letter.contains) else { return .nothing }
        return .bounced(classify(code: code, detail: line))
    }

    static func classify(code: String?, detail: String?) -> Bounce {
        let text = (detail ?? "").lowercased()
        let short = detail.map { String($0.trimmingCharacters(in: .whitespaces).prefix(300)) }
        func bounce(_ kind: Bounce.Kind) -> Bounce { Bounce(kind: kind, code: code, detail: short) }

        if namesMissingMailbox(text) { return bounce(.address) }
        if code?.hasSuffix(".2.2") == true || ["mailbox full", "mailbox is full", "over quota", "quota exceeded", "out of storage"].contains(where: text.contains) {
            return bounce(.mailboxFull)
        }
        let parts = (code ?? "").split(separator: ".").compactMap { Int($0) }
        if parts.count == 3 {
            // Security and policy, message content, sender address, sending limits.
            if parts[1] == 7 || parts[1] == 6 || parts[1] == 1 && [7, 8].contains(parts[2]) || parts[1] == 4 && parts[2] == 5
                || parts[1] == 3 && parts[2] == 4 { return bounce(.refused) }
        }
        if ["spam", "blocked", "blacklist", "blocklist", "reputation", "policy", "dmarc", "dkim", "spf", "rate limit"].contains(where: text.contains),
           parts.count != 3 || parts[1] != 1 {
            return bounce(.refused)
        }
        return bounce(.address)
    }

    static func namesMissingMailbox(_ text: String) -> Bool {
        ["user unknown", "unknown user", "no such user", "no such recipient", "user not found", "mailbox not found", "recipient not found",
         "does not exist", "doesn't exist", "mailbox unavailable", "invalid recipient", "recipientnotfound", "recipient address rejected: access denied",
         "account has been disabled", "account is disabled"].contains { text.lowercased().contains($0) }
    }

    // MARK: - Headers

    /// Joins header lines that continue on the next one.
    private static func unfolded(_ text: String) -> String { text.replacing(/\n[ \t]+/, with: " ") }

    private static func header(_ name: String, in headers: String) -> String? {
        for line in headers.split(separator: "\n") where line.lowercased().hasPrefix(name.lowercased() + ":") {
            return line.dropFirst(name.count + 1).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    /// A field of the `message/delivery-status` part.
    private static func field(_ name: String, in text: String) -> String? {
        guard let part = text.range(of: "content-type: message/(global-)?delivery-status", options: [.caseInsensitive, .regularExpression]) else { return nil }
        var rest = text[part.upperBound...]
        // The returned message may have a Status header of its own.
        if let end = rest.range(of: "content-type: (message/(rfc822|global)|text/rfc822)", options: [.caseInsensitive, .regularExpression]) {
            rest = rest[..<end.lowerBound]
        }
        return header(name, in: unfolded(String(rest)))
    }
}
