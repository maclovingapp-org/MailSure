import Foundation

/// Past results, newest first, saved as one JSON file. Format version 1: never change field names.
public actor HistoryStore {
    public static let limit = 10_000

    private let fileURL: URL
    private var items: [VerificationResult]
    private var loaded = false
    /// The file has something this version couldn't read, so it is copied before being written over.
    private var isDamaged = false
    private let saveDelay: Duration
    private var pendingSave: Task<Void, Never>?

    public init(fileURL: URL, saveDelay: Duration = .seconds(5)) {
        self.fileURL = fileURL
        self.saveDelay = saveDelay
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

    /// Reads entry by entry, so one that can't be read doesn't cost the others.
    private struct SavedFile: Decodable {
        struct Entry: Decodable {
            var result: VerificationResult?
            init(from decoder: Decoder) { result = try? VerificationResult(from: decoder) }
        }
        var items: [Entry]
    }

    public func all() -> [VerificationResult] {
        loadIfNeeded()
        return items
    }

    public func add(_ results: [VerificationResult]) throws {
        insert(results)
        try save()
    }

    /// Adds results that arrive in quick succession, as in a bulk run. The whole history is one file, so it is
    /// written a few seconds later with everything that came in meanwhile. Call `flush` at the end.
    public func addSoon(_ results: [VerificationResult]) {
        insert(results)
        guard pendingSave == nil else { return }
        pendingSave = Task { [saveDelay] in
            try? await Task.sleep(for: saveDelay)
            guard !Task.isCancelled else { return }
            try? self.save()
        }
    }

    /// Writes what `addSoon` hasn't written yet. After a failed write it tries again.
    public func flush() throws {
        if pendingSave != nil { try save() }
    }

    private func insert(_ results: [VerificationResult]) {
        loadIfNeeded()
        items.insert(contentsOf: results.reversed(), at: 0)
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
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
        isDamaged = false
        try save()
        let folder = fileURL.deletingLastPathComponent()
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where name.hasPrefix(Self.damagedPrefix) {
            try FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let entries = (try? decoder.decode(SavedFile.self, from: Data(contentsOf: fileURL)))?.items
        items = entries?.compactMap(\.result) ?? []
        isDamaged = items.count != entries?.count
    }

    private static let damagedPrefix = "history-damaged-"

    private func save() throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if isDamaged {
            let copy = fileURL.deletingLastPathComponent().appending(path: "\(Self.damagedPrefix)\(Int(Date().timeIntervalSince1970)).json")
            try FileManager.default.copyItem(at: fileURL, to: copy)
            isDamaged = false
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(File(items: items)).write(to: fileURL, options: .atomic)
        pendingSave?.cancel()
        pendingSave = nil
    }
}
