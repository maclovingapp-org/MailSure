import Foundation

/// Past results, newest first, saved as one JSON file. Format version 1: never change field names.
public actor HistoryStore {
    public static let limit = 10_000

    private let fileURL: URL
    private var items: [VerificationResult]
    private var loaded = false

    public init(fileURL: URL) {
        self.fileURL = fileURL
        self.items = []
    }

    /// `~/Library/Application Support/MailSure/history.json` (inside the sandbox container).
    public static func defaultURL() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appending(path: "MailSure/history.json")
    }

    private struct File: Codable {
        var version = 1
        var items: [VerificationResult]
    }

    public func all() -> [VerificationResult] {
        loadIfNeeded()
        return items
    }

    public func add(_ results: [VerificationResult]) throws {
        loadIfNeeded()
        items.insert(contentsOf: results.reversed(), at: 0)
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
        try save()
    }

    /// Replaces a saved result with a newer version of itself. Does nothing when it was deleted.
    public func update(_ result: VerificationResult) throws {
        loadIfNeeded()
        guard let index = items.firstIndex(where: { $0.id == result.id }) else { return }
        items[index] = result
        try save()
    }

    public func remove(ids: Set<UUID>) throws {
        loadIfNeeded()
        items.removeAll { ids.contains($0.id) }
        try save()
    }

    public func removeAll() throws {
        items = []
        loaded = true
        try save()
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        items = (try? decoder.decode(File.self, from: data))?.items ?? []
    }

    private func save() throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(File(items: items)).write(to: fileURL, options: .atomic)
    }
}
