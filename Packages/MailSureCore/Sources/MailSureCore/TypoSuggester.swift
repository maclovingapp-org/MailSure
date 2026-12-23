import Foundation

/// Suggests a corrected address when the domain looks like a slip of a common provider ("gmial.com" →
/// "gmail.com") or has a mistyped top-level domain ("example.con" → "example.com").
public enum TypoSuggester {
    public static func suggestion(for address: EmailAddress) -> String? {
        guard let domain = suggestedDomain(for: address.domain) else { return nil }
        return "\(address.localPart)@\(domain)"
    }

    public static func suggestedDomain(for domain: String) -> String? {
        let domain = domain.lowercased()
        if DomainLists.suggestionTargets.contains(domain) || DomainLists.freeProviders.contains(domain) { return nil }

        // Close to a well-known provider: one or two edits away, judged on the whole domain.
        var best: (domain: String, distance: Int)?
        for target in DomainLists.suggestionTargets {
            let distance = damerauLevenshtein(domain, target)
            let limit = target.count >= 9 ? 2 : 1
            if distance <= limit, distance < (best?.distance ?? .max) { best = (target, distance) }
        }
        if let best { return best.domain }

        // A known provider name with a mistyped ending ("gmail.con").
        let labels = domain.split(separator: ".").map(String.init)
        if let tld = labels.last, let fixed = DomainLists.tldFixes[tld] {
            return (labels.dropLast() + [fixed]).joined(separator: ".")
        }
        return nil
    }

    /// Optimal string alignment distance: insertions, deletions, substitutions and adjacent swaps.
    static func damerauLevenshtein(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var d = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { d[i][0] = i }
        for j in 0...b.count { d[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1)
                }
            }
        }
        return d[a.count][b.count]
    }
}
