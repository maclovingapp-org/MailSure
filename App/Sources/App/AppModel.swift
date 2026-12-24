import AppKit
import MailSureCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// UserDefaults keys. Raw values are stored: never rename one.
enum DefaultsKey {
    static let serverKind = "serverKind"
    static let deployment = "flyDeployment"
    static let customServerURL = "customServerURL"
    static let fromEmail = "fromEmail"
    static let helloName = "helloName"
    static let proxyEnabled = "proxyEnabled"
    static let proxyHost = "proxyHost"
    static let proxyPort = "proxyPort"
    static let proxyUsername = "proxyUsername"
    static let concurrency = "bulkConcurrency"
    static let perDomainSeconds = "bulkPerDomainSeconds"
    static let saveChecks = "saveChecksToHistory"
    static let saveBulk = "saveBulkToHistory"
    static let flyOrg = "flyOrgSlug"
    static let flyRegion = "flyRegion"
    static let smtpTest = "lastSMTPTest"
    static let mailbox = "mailboxAccount"
    static let testSubject = "testEmailSubject"
    static let testMessage = "testEmailMessage"
}

/// Which Reacher server MailSure uses.
enum ServerKind: String, CaseIterable, Identifiable {
    /// Deployed by MailSure in the person's Fly.io account.
    case fly
    /// A Reacher server the person runs themselves.
    case custom

    var id: String { rawValue }
    var title: String { self == .fly ? "MailSure on Fly.io" : "My own Reacher server" }
}

enum Screen: String, CaseIterable, Identifiable {
    case check, bulk, history
    var id: String { rawValue }

    var title: String {
        switch self {
        case .check: "Check"
        case .bulk: "Bulk"
        case .history: "History"
        }
    }

    var symbol: String {
        switch self {
        case .check: "envelope.badge.shield.half.filled"
        case .bulk: "list.bullet.rectangle"
        case .history: "clock.arrow.circlepath"
        }
    }
}

struct BulkRow: Identifiable, Hashable {
    let id: Int
    let input: String
    var result: VerificationResult?
}

@MainActor @Observable
final class AppModel {
    var screen: Screen = .check

    // Check
    var checkInput = ""
    var checkResult: VerificationResult?
    var isChecking = false
    /// Bumped by New Check so the address field takes the keyboard.
    private(set) var newCheckRequested = 0

    // Bulk
    var bulkRows: [BulkRow] = []
    var bulkSelection: Set<BulkRow.ID> = []
    var bulkFilter: Verdict?
    var isBulkRunning = false
    private var bulkTask: Task<Void, Never>?
    /// Tells the current run from one that was stopped but is still winding down.
    private var bulkRun = 0

    // History
    var history: [VerificationResult] = []
    var historySelection: Set<VerificationResult.ID> = []
    var historySearch = ""
    var historyFilter: Verdict?
    /// Raised by the Find command; History focuses its search field and sets it back to 0.
    var findRequested = 0
    let historyStore: HistoryStore
    /// False in offscreen renders, whose sample history must not be replaced by the file's.
    var loadsHistory = true

    // Verification (Verification.swift)
    var verifySteps: [VerificationResult.ID: VerifyStep] = [:]
    var verifyTasks: [VerificationResult.ID: Task<Void, Never>] = [:]
    /// The test email in the sheet; nil when the sheet is closed.
    var testDraft: TestDraft?
    var testProblem: String?
    var isSendingTest = false
    var mailbox: MailboxAccount?
    /// Why the last look for bounces failed.
    var mailboxProblem: String?
    var isLooking = false
    var lastLook: [VerificationResult.ID: Date] = [:]
    /// The Settings page to open next.
    var requestedSettings: SettingsCategory?

    // Server
    var deployment: FlyDeployment?
    var serverKind: ServerKind
    var lastError: String?
    /// Bumped whenever server settings or secrets change, so views that show server state refresh.
    private(set) var serverRevision = 0

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, historyURL: URL = HistoryStore.defaultURL()) {
        self.defaults = defaults
        historyStore = HistoryStore(fileURL: historyURL)
        defaults.register(defaults: [
            DefaultsKey.concurrency: 4, DefaultsKey.perDomainSeconds: 2.0, DefaultsKey.saveChecks: true,
            DefaultsKey.saveBulk: true, DefaultsKey.flyRegion: "iad", DefaultsKey.flyOrg: "personal",
        ])
        serverKind = ServerKind(rawValue: defaults.string(forKey: DefaultsKey.serverKind) ?? "") ?? .fly
        if let data = defaults.data(forKey: DefaultsKey.deployment) {
            deployment = try? JSONDecoder().decode(FlyDeployment.self, from: data)
        }
        if let data = defaults.data(forKey: DefaultsKey.mailbox) {
            mailbox = try? JSONDecoder().decode(MailboxAccount.self, from: data)
        }
    }

    // MARK: - Server

    func setServerKind(_ kind: ServerKind) {
        serverKind = kind
        defaults.set(kind.rawValue, forKey: DefaultsKey.serverKind)
        serverChanged()
    }

    func serverChanged() { serverRevision += 1 }

    @discardableResult
    func saveDeployment(_ deployment: FlyDeployment?, secret: String?) -> Bool {
        self.deployment = deployment
        if let deployment, let data = try? JSONEncoder().encode(deployment) {
            defaults.set(data, forKey: DefaultsKey.deployment)
        } else {
            defaults.removeObject(forKey: DefaultsKey.deployment)
        }
        let saved = Keychain.write(secret, for: .reacherSecret)
        serverChanged()
        return saved
    }

    /// The server checks go to, or nil when none is set up.
    var server: ReacherServer? {
        _ = serverRevision
        switch serverKind {
        case .fly:
            guard let deployment, let secret = Keychain.read(.reacherSecret), !secret.isEmpty else { return nil }
            return ReacherServer(baseURL: deployment.url, secret: secret)
        case .custom:
            guard let text = defaults.string(forKey: DefaultsKey.customServerURL),
                  let url = URL(string: text.trimmingCharacters(in: .whitespaces)), url.scheme?.hasPrefix("http") == true,
                  let secret = Keychain.read(.customSecret), !secret.isEmpty
            else { return nil }
            return ReacherServer(baseURL: url, secret: secret)
        }
    }

    var isServerReady: Bool { server != nil }

    var options: ReacherOptions {
        var proxy: ReacherProxy?
        if defaults.bool(forKey: DefaultsKey.proxyEnabled), let host = defaults.string(forKey: DefaultsKey.proxyHost), !host.isEmpty {
            let port = defaults.integer(forKey: DefaultsKey.proxyPort)
            proxy = ReacherProxy(host: host, port: port == 0 ? 1080 : port,
                                 username: defaults.string(forKey: DefaultsKey.proxyUsername),
                                 password: Keychain.read(.proxyPassword))
        }
        return ReacherOptions(fromEmail: defaults.string(forKey: DefaultsKey.fromEmail),
                              helloName: defaults.string(forKey: DefaultsKey.helloName), proxy: proxy)
    }

    var verifier: Verifier {
        Verifier(client: server.map { ReacherClient(server: $0, options: options) })
    }

    // MARK: - Check

    func runCheck() {
        let input = checkInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, !isChecking else { return }
        isChecking = true
        let verifier = verifier
        Task {
            let result = await verifier.verify(input)
            checkResult = result
            isChecking = false
            if defaults.bool(forKey: DefaultsKey.saveChecks) { await record([result]) }
        }
    }

    /// Opens Check with an empty field. A check that is still running keeps its address.
    func newCheck() {
        screen = .check
        if !isChecking {
            checkInput = ""
            checkResult = nil
        }
        newCheckRequested += 1
    }

    func checkAgain(_ result: VerificationResult) {
        checkInput = result.email
        runCheck()
    }

    func useSuggestion() {
        guard let suggestion = checkResult?.suggestion else { return }
        checkInput = suggestion
        runCheck()
    }

    // MARK: - Bulk

    func loadBulk(_ addresses: [String]) {
        stopBulk()
        bulkRows = addresses.enumerated().map { BulkRow(id: $0.offset, input: $0.element) }
        bulkSelection = []
        bulkFilter = nil
    }

    func pasteBulk() {
        guard let text = NSPasteboard.general.string(forType: .string) else { return }
        let found = EmailSyntax.extractAddresses(from: text)
        if found.isEmpty { lastError = "The clipboard has no email addresses." } else { loadBulk(found) }
    }

    func importCSV() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText, .tabSeparatedText]
        panel.message = "Choose a CSV or text file with email addresses."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importFile(url)
    }

    /// Loads the addresses in a CSV or text file, chosen in the panel or dropped on Bulk.
    func importFile(_ url: URL) {
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            var found = CSV.addresses(fromCSV: text)
            if found.isEmpty { found = EmailSyntax.extractAddresses(from: text) }
            if found.isEmpty { lastError = "No email addresses found in \(url.lastPathComponent)." } else { loadBulk(found) }
        } catch {
            lastError = "Couldn’t read \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    var bulkDone: Int { bulkRows.count { $0.result != nil } }

    func startBulk() {
        guard !isBulkRunning, !bulkRows.isEmpty else { return }
        let pending = bulkRows.filter { $0.result == nil }
        guard !pending.isEmpty else { return }
        isBulkRunning = true
        bulkRun += 1
        let run = bulkRun
        let verifier = verifier
        let seconds = defaults.double(forKey: DefaultsKey.perDomainSeconds)
        let pacing = BulkPacing(concurrency: defaults.integer(forKey: DefaultsKey.concurrency),
                                perDomainInterval: .milliseconds(Int(seconds * 1000)))
        let ids = pending.map(\.id)
        let inputs = pending.map(\.input)
        let saveBulk = defaults.bool(forKey: DefaultsKey.saveBulk)
        bulkTask = Task {
            let runner = BulkRunner(pacing: pacing) { await verifier.verify($0) }
            await runner.run(inputs) { index, result in
                await self.finishBulkRow(id: ids[index], result: result, run: run, save: saveBulk)
            }
            do { try await historyStore.flush() } catch { lastError = "Couldn’t save to History: \(error.localizedDescription)" }
            guard run == bulkRun else { return }
            isBulkRunning = false
            bulkTask = nil
        }
    }

    private func finishBulkRow(id: Int, result: VerificationResult, run: Int, save: Bool) async {
        guard run == bulkRun, let index = bulkRows.firstIndex(where: { $0.id == id }) else { return }
        bulkRows[index].result = result
        if save {
            await historyStore.addSoon([result])
            showInMemory([result])
        }
    }

    func stopBulk() {
        bulkRun += 1
        bulkTask?.cancel()
        bulkTask = nil
        isBulkRunning = false
    }

    func clearBulk() {
        stopBulk()
        bulkRows = []
        bulkSelection = []
        bulkFilter = nil
    }

    func exportBulk() {
        export(bulkRows.compactMap(\.result), name: "MailSure Results.csv")
    }

    // MARK: - History

    func loadHistory() async {
        guard loadsHistory else { return }
        history = await historyStore.all()
    }

    func record(_ results: [VerificationResult]) async {
        do {
            try await historyStore.add(results)
            showInMemory(results)
        } catch {
            lastError = "Couldn’t save to History: \(error.localizedDescription)"
        }
    }

    private func showInMemory(_ results: [VerificationResult]) {
        history.insert(contentsOf: results.reversed(), at: 0)
        if history.count > HistoryStore.limit { history.removeLast(history.count - HistoryStore.limit) }
    }

    /// Opens History with this check selected, clearing any filter that would hide it.
    func showInHistory(_ result: VerificationResult) {
        historySearch = ""
        historyFilter = nil
        historySelection = [result.id]
        screen = .history
    }

    func deleteHistory(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        history.removeAll { ids.contains($0.id) }
        historySelection.subtract(ids)
        saveHistory { try await $0.remove(ids: ids) }
    }

    func clearHistory() {
        let alert = NSAlert()
        alert.messageText = "Clear all history?"
        alert.informativeText = "This removes \(history.count.formatted()) saved checks from this Mac. It can’t be undone."
        alert.addButton(withTitle: "Clear History").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        history = []
        historySelection = []
        saveHistory { try await $0.removeAll() }
    }

    private func saveHistory(_ change: @escaping @Sendable (HistoryStore) async throws -> Void) {
        Task {
            do { try await change(historyStore) } catch { lastError = "Couldn’t save History: \(error.localizedDescription)" }
        }
    }

    func exportHistory(_ items: [VerificationResult]) {
        export(items, name: "MailSure History.csv")
    }

    /// Reruns saved addresses in Bulk.
    func recheck(_ items: [VerificationResult]) {
        loadBulk(items.map(\.email))
        screen = .bulk
        startBulk()
    }

    // MARK: - Export

    private func export(_ results: [VerificationResult], name: String) {
        guard !results.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = name
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try CSV.export(results).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            lastError = "Couldn’t save \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }
}
