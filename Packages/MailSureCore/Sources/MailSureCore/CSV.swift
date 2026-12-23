import Foundation

/// Reads and writes CSV (RFC 4180: quoted fields, doubled quotes, commas or semicolons).
public enum CSV {
    /// Parses text into rows of fields. Detects a semicolon or tab delimiter when the first line has no commas.
    public static func parse(_ text: String) -> [[String]] {
        let text = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        let firstLine = text.prefix { $0 != "\n" && $0 != "\r" }
        let delimiter: Character = firstLine.contains(",") ? "," : firstLine.contains(";") ? ";" : firstLine.contains("\t") ? "\t" : ","

        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var iterator = Array(text).makeIterator()
        var pending: Character? = iterator.next()

        while let char = pending {
            pending = iterator.next()
            if inQuotes {
                if char == "\"" {
                    if pending == "\"" { field.append("\""); pending = iterator.next() } else { inQuotes = false }
                } else {
                    field.append(char)
                }
                continue
            }
            switch char {
            case "\"" where field.isEmpty: inQuotes = true
            case delimiter: row.append(field); field = ""
            case "\r\n", "\n", "\r":
                row.append(field); field = ""
                if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                row = []
            default: field.append(char)
            }
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
        }
        return rows
    }

    /// The column holding addresses: a header named like "email", otherwise the column with the most "@".
    /// Returns the column index and whether the first row is a header.
    public static func emailColumn(in rows: [[String]]) -> (column: Int, hasHeader: Bool)? {
        guard let first = rows.first else { return nil }
        let names = ["email", "e-mail", "email address", "e-mail address", "mail", "emailaddress", "email_address"]
        if let index = first.firstIndex(where: { names.contains($0.trimmingCharacters(in: .whitespaces).lowercased()) }) {
            return (index, true)
        }
        let width = rows.map(\.count).max() ?? 0
        var best: (column: Int, count: Int)?
        for column in 0..<width {
            let count = rows.reduce(0) { $0 + (column < $1.count && $1[column].contains("@") ? 1 : 0) }
            if count > (best?.count ?? 0) { best = (column, count) }
        }
        guard let best else { return nil }
        let headerHasAt = best.column < first.count && first[best.column].contains("@")
        return (best.column, !headerHasAt)
    }

    /// The addresses in a CSV file, in order, without duplicates.
    public static func addresses(fromCSV text: String) -> [String] {
        let rows = parse(text)
        guard let (column, hasHeader) = emailColumn(in: rows) else { return [] }
        let body = hasHeader ? rows.dropFirst() : rows[...]
        var seen = Set<String>()
        return body.compactMap { row -> String? in
            guard column < row.count else { return nil }
            let value = row[column].trimmingCharacters(in: .whitespacesAndNewlines)
            guard value.contains("@"), seen.insert(value.lowercased()).inserted else { return nil }
            return value
        }
    }

    public static func escape(_ field: String) -> String {
        // A leading =, +, - or @ makes spreadsheets run the cell as a formula; prefix a quote to keep it text.
        var value = field
        if let first = value.first, "=+-@".contains(first), EmailSyntax.parse(value) == nil { value = "'" + value }
        if value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    /// Results as a CSV document.
    public static func export(_ results: [VerificationResult]) -> String {
        let header = ["email", "verdict", "reason", "suggestion", "disposable", "role_account", "free_provider",
                      "catch_all", "mx", "checked_at", "test_email"]
        let formatter = ISO8601DateFormatter()
        var lines = [header.joined(separator: ",")]
        for r in results {
            let fields = [
                r.email, r.verdict.rawValue, r.summary, r.suggestion ?? "",
                yesNo(r.isDisposable), yesNo(r.isRoleAccount), yesNo(r.isFreeProvider),
                r.isCatchAll.map(yesNo) ?? "",
                r.mxRecords.map(\.host).joined(separator: " "),
                formatter.string(from: r.checkedAt),
                r.testEmail?.status.rawValue ?? "",
            ]
            lines.append(fields.map(escape).joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    private static func yesNo(_ value: Bool) -> String { value ? "yes" : "no" }
}
