import Foundation
import Synchronization
import Testing
@testable import MailSureCore

@Suite struct BulkRunnerTests {
    @Test func checksEveryAddressWithinConcurrency() async {
        let inFlight = Mutex(0)
        let peak = Mutex(0)
        let inputs = (0..<20).map { "user\($0)@domain\($0).com" }
        let runner = BulkRunner(pacing: BulkPacing(concurrency: 3, perDomainInterval: .zero)) { input in
            let now = inFlight.withLock { $0 += 1; return $0 }
            peak.withLock { $0 = max($0, now) }
            try? await Task.sleep(for: .milliseconds(10))
            inFlight.withLock { $0 -= 1 }
            return VerificationResult(input: input, email: input, verdict: .deliverable, reasons: [.mailboxExists])
        }
        let seen = Mutex<[Int: String]>([:])
        await runner.run(inputs) { index, result in seen.withLock { $0[index] = result.email } }
        #expect(seen.withLock { $0.count } == 20)
        #expect(seen.withLock { $0[7] } == "user7@domain7.com")
        #expect(peak.withLock { $0 } <= 3)
    }

    @Test func spacesOutOneDomain() async {
        let times = Mutex<[ContinuousClock.Instant]>([])
        let runner = BulkRunner(pacing: BulkPacing(concurrency: 4, perDomainInterval: .milliseconds(80))) { input in
            times.withLock { $0.append(ContinuousClock.now) }
            return VerificationResult(input: input, email: input, verdict: .deliverable, reasons: [])
        }
        await runner.run(["a@same.com", "b@same.com", "c@same.com"]) { _, _ in }
        let sorted = times.withLock { $0 }.sorted()
        #expect(sorted.count == 3)
        #expect(sorted[2] - sorted[0] >= .milliseconds(150))
    }

    @Test func stopsWhenCancelled() async {
        let count = Mutex(0)
        let runner = BulkRunner(pacing: BulkPacing(concurrency: 1, perDomainInterval: .zero)) { input in
            try? await Task.sleep(for: .milliseconds(20))
            count.withLock { $0 += 1 }
            return VerificationResult(input: input, email: input, verdict: .unknown, reasons: [])
        }
        let task = Task { await runner.run((0..<100).map { "u\($0)@d\($0).com" }) { _, _ in } }
        try? await Task.sleep(for: .milliseconds(70))
        task.cancel()
        await task.value
        #expect(count.withLock { $0 } < 20)
    }
}

extension BulkRunnerTests {
    /// Stopping interrupts the checks under way; their "couldn't reach the server" answers mean nothing.
    @Test func deliversNothingFromInterruptedChecks() async {
        let delivered = Mutex(0)
        let runner = BulkRunner(pacing: BulkPacing(concurrency: 4, perDomainInterval: .zero)) { input in
            try? await Task.sleep(for: .seconds(30))
            return VerificationResult(input: input, email: input, verdict: .unknown, reasons: [.serverError])
        }
        let task = Task { await runner.run((0..<20).map { "u\($0)@d\($0).com" }) { _, _ in delivered.withLock { $0 += 1 } } }
        try? await Task.sleep(for: .milliseconds(100))
        task.cancel()
        await task.value
        #expect(delivered.withLock { $0 } == 0)
    }
}

@Suite struct CSVTests {
    @Test func parsesQuotesAndNewlines() {
        let rows = CSV.parse("name,email\r\n\"Smith, Anna\",anna@example.com\n\"Bob \"\"B\"\"\",bob@example.org\n\n")
        #expect(rows == [["name", "email"], ["Smith, Anna", "anna@example.com"], ["Bob \"B\"", "bob@example.org"]])
    }

    @Test func detectsSemicolons() {
        #expect(CSV.parse("email;name\nanna@example.com;Anna") == [["email", "name"], ["anna@example.com", "Anna"]])
    }

    @Test func findsTheEmailColumn() {
        #expect(CSV.addresses(fromCSV: "Name,E-mail\nAnna,anna@example.com\nBob,bob@example.org\nAnna2,ANNA@example.com")
                == ["anna@example.com", "bob@example.org"])
        // No header: the column with the most @ wins, and the first row is data.
        #expect(CSV.addresses(fromCSV: "Anna,anna@example.com,1\nBob,bob@example.org,2") == ["anna@example.com", "bob@example.org"])
        #expect(CSV.addresses(fromCSV: "") == [])
    }

    @Test func exportEscapesAndBlocksFormulas() {
        let r = VerificationResult(input: "x", email: "anna@example.com", verdict: .risky, reasons: [.catchAll],
                                   isCatchAll: true, checkedAt: Date(timeIntervalSince1970: 0))
        let text = CSV.export([r])
        let lines = text.components(separatedBy: "\r\n")
        #expect(lines[0].hasPrefix("email,verdict,reason"))
        #expect(lines[1].hasPrefix("anna@example.com,risky,"))
        #expect(lines[1].contains("\"The domain accepts every address, so this one can’t be confirmed.\"") ||
                lines[1].contains("The domain accepts every address"))
        #expect(CSV.escape("=HYPERLINK(1)") == "'=HYPERLINK(1)")
        #expect(CSV.escape("a,b") == "\"a,b\"")
        #expect(CSV.escape("say \"hi\"") == "\"say \"\"hi\"\"\"")
        #expect(CSV.escape("say \"hi\",x") == "\"say \"\"hi\"\",x\"")
    }

    @Test func roundTrip() {
        let results = ["a@example.com", "b@example.org"].map {
            VerificationResult(input: $0, email: $0, verdict: .deliverable, reasons: [.mailboxExists])
        }
        #expect(CSV.addresses(fromCSV: CSV.export(results)) == ["a@example.com", "b@example.org"])
    }
}

@Suite struct HistoryTests {
    func tempURL() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "mailsure-tests-\(UUID().uuidString)/history.json")
    }

    @Test func savesNewestFirstAndReloads() async throws {
        let url = tempURL()
        let store = HistoryStore(fileURL: url)
        let a = VerificationResult(input: "a", email: "a@example.com", verdict: .deliverable, reasons: [.mailboxExists])
        let b = VerificationResult(input: "b", email: "b@example.com", verdict: .undeliverable, reasons: [.mailboxNotFound],
                                   mxRecords: [MXRecord(preference: 0, host: "mx.example.com")])
        try await store.add([a])
        try await store.add([b])
        #expect(await store.all().map(\.email) == ["b@example.com", "a@example.com"])

        let reloaded = await HistoryStore(fileURL: url).all()
        #expect(reloaded.map(\.id) == [b.id, a.id])
        #expect(reloaded.first?.mxRecords.first?.host == "mx.example.com")

        try await store.remove(ids: [a.id])
        #expect(await HistoryStore(fileURL: url).all().map(\.email) == ["b@example.com"])
        try await store.removeAll()
        #expect(await HistoryStore(fileURL: url).all().isEmpty)
    }

    @Test func survivesACorruptFile() async throws {
        let url = tempURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        #expect(await HistoryStore(fileURL: url).all().isEmpty)
    }

    private func result(_ n: Int) -> VerificationResult {
        VerificationResult(input: "p\(n)", email: "p\(n)@example.com", verdict: .deliverable, reasons: [.mailboxExists])
    }

    private func setAside(_ url: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: url.deletingLastPathComponent(), includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("history-damaged-") }
    }

    @Test func aDamagedFileIsSetAsideBeforeItIsReplaced() async throws {
        let url = tempURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{\"version\":1,\"items\":[{\"half".utf8).write(to: url)
        let store = HistoryStore(fileURL: url)
        #expect(await store.all().isEmpty)
        #expect(try setAside(url).isEmpty, "reading alone changes nothing")
        try await store.add([result(1)])
        let kept = try #require(try setAside(url).first)
        #expect(try Data(contentsOf: kept) == Data("{\"version\":1,\"items\":[{\"half".utf8))
        #expect(await HistoryStore(fileURL: url).all().count == 1)
        // Clearing the history clears that copy too: it holds the same addresses.
        try await store.removeAll()
        #expect(try setAside(url).isEmpty)
    }

    /// One entry this version can't read (saved by a newer one, say) must not cost all the others.
    @Test func anUnreadableEntryDoesNotLoseTheRest() async throws {
        let url = tempURL()
        try await HistoryStore(fileURL: url).add([result(1), result(2), result(3)])
        let text = try String(contentsOf: url, encoding: .utf8)
        let marker = "\"email\":\"p2@example.com\""
        #expect(text.contains(marker))
        try text.replacingOccurrences(of: marker, with: "\"email\":42").write(to: url, atomically: true, encoding: .utf8)
        let store = HistoryStore(fileURL: url)
        #expect(await store.all().map(\.email) == ["p3@example.com", "p1@example.com"])
        try await store.add([result(4)])
        #expect(try setAside(url).count == 1)
    }

    @Test func bulkResultsAreSavedTogether() async throws {
        let url = tempURL()
        let store = HistoryStore(fileURL: url)
        try await store.add((0..<HistoryStore.limit).map(result))
        let time = await ContinuousClock().measure { for n in 0..<2_000 { await store.addSoon([result(n)]) } }
        print("PERF 2,000 bulk results into a full history: \(time)")
        #expect(time < .seconds(5))
        try await store.flush()
        let saved = await HistoryStore(fileURL: url).all()
        #expect(saved.count == HistoryStore.limit)
        #expect(saved.first?.email == "p1999@example.com")
    }

    @Test func bulkResultsAreSavedWithoutAskingToo() async throws {
        let url = tempURL()
        let store = HistoryStore(fileURL: url, saveDelay: .milliseconds(50))
        await store.addSoon([result(1)])
        for _ in 0..<100 where !FileManager.default.fileExists(atPath: url.path) { try await Task.sleep(for: .milliseconds(20)) }
        #expect(await HistoryStore(fileURL: url).all().count == 1)
    }
}
