import Foundation

/// A parsed address: the part before the @ and the domain, normalised.
public struct EmailAddress: Sendable, Hashable {
    public var localPart: String
    public var domain: String

    public var address: String { "\(localPart)@\(domain)" }
}

/// Practical RFC 5321 syntax checks. Accepts what real mail servers accept and rejects what they reject;
/// it does not try to support quoted local parts or IP-literal domains, which no one types into a form.
public enum EmailSyntax {
    /// Characters allowed in an unquoted local part (RFC 5322 atext plus the dot).
    private static let localAllowed = CharacterSet(charactersIn:
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!#$%&'*+-/=?^_`{|}~.")

    /// Trims spaces, angle brackets and a `mailto:` prefix, and lowercases the domain.
    public static func parse(_ raw: String) -> EmailAddress? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix("mailto:") { text.removeFirst(7) }
        if text.hasPrefix("<"), text.hasSuffix(">") { text = String(text.dropFirst().dropLast()) }
        if let query = text.firstIndex(of: "?") { text = String(text[..<query]) }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let at = text.lastIndex(of: "@") else { return nil }
        let local = String(text[..<at])
        var domain = String(text[text.index(after: at)...]).lowercased()
        if domain.hasSuffix(".") { domain.removeLast() }

        guard isValidLocalPart(local), isValidDomain(domain) else { return nil }
        guard local.utf8.count + 1 + domain.utf8.count <= 254 else { return nil }
        return EmailAddress(localPart: local, domain: domain)
    }

    static func isValidLocalPart(_ local: String) -> Bool {
        guard !local.isEmpty, local.utf8.count <= 64 else { return false }
        guard !local.hasPrefix("."), !local.hasSuffix("."), !local.contains("..") else { return false }
        return local.unicodeScalars.allSatisfy { localAllowed.contains($0) }
    }

    static func isValidDomain(_ domain: String) -> Bool {
        guard !domain.isEmpty, domain.utf8.count <= 253 else { return false }
        let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else { return false }
        for label in labels {
            guard !label.isEmpty, label.utf8.count <= 63 else { return false }
            guard !label.hasPrefix("-"), !label.hasSuffix("-") else { return false }
            guard label.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) && $0.isASCII || $0 == "-" })
            else { return false }
        }
        // The top-level domain is never all digits.
        guard let tld = labels.last, tld.count >= 2, !tld.allSatisfy(\.isNumber) else { return false }
        return true
    }

    /// Pulls every address out of pasted text: one per line, or separated by commas, semicolons, tabs or spaces.
    /// Keeps the first occurrence of each address (compared case-insensitively) in order.
    public static func extractAddresses(from text: String) -> [String] {
        let separators = CharacterSet(charactersIn: ",;\t\n\r ").union(.whitespacesAndNewlines)
        var seen = Set<String>()
        var result: [String] = []
        for token in text.components(separatedBy: separators) {
            var candidate = token.trimmingCharacters(in: CharacterSet(charactersIn: "\"'<>()[]"))
            if candidate.lowercased().hasPrefix("mailto:") { candidate.removeFirst(7) }
            guard candidate.contains("@") else { continue }
            let key = candidate.lowercased()
            if seen.insert(key).inserted { result.append(candidate) }
        }
        return result
    }
}
