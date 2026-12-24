#if DEBUG
import AppKit
import MaclovingOnboarding
import MailSureCore
import SwiftUI

/// Renders the onboarding pages and every main screen with sample data to PNG files, in light and dark, without
/// showing anything on screen (the app runs with the .prohibited activation policy). Run the Debug binary with
/// `-MailSureShots <dir>` (and `-MailSureShotsOnly bulk,history` for some screens), or use script/shots.sh. The
/// directory must be inside the app's sandbox container. Saved settings and keychain items are never read.
@MainActor
enum OffscreenShots {
    /// Runs a bare AppKit app instead of the SwiftUI one: no scenes, so no window ever reaches the screen, and
    /// lists load their rows (they stay empty while a SwiftUI app is still launching).
    static func run(to directory: URL) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        Keychain.isOff = true
        render(to: directory)
        exit(0)
    }

    static func render(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let only = UserDefaults.standard.string(forKey: "MailSureShotsOnly")?.split(separator: ",").map(String.init)
        func wanted(_ name: String) -> Bool { only?.contains { name.hasPrefix($0) } ?? true }
        if wanted("onboarding") { _ = try? MaclovingOnboarding.writeSnapshots(style: Onboarding.style, to: directory.appending(path: "onboarding"), pages: Onboarding.pages) }

        let samples = sampleResults()
        let scenarios: [(String, (AppModel) -> Void)] = [
            ("check-empty", { $0.screen = .check }),
            ("check-result", { model in
                model.screen = .check
                model.checkInput = "anna@gmial.example"
                model.checkResult = samples[0]
            }),
            ("check-undeliverable", { model in
                model.screen = .check
                model.checkInput = "nobody@example.org"
                model.checkResult = samples[2]
            }),
            ("check-risky", { model in
                model.screen = .check
                model.checkInput = "info@brightlake.example"
                model.checkResult = samples[3]
                model.history = samples
            }),
            ("verify-1-start", { model in verify(model, samples[3]) }),
            ("verify-2-recheck", { model in
                verify(model, samples[5])
                model.verifySteps[samples[5].id] = .rechecking(attempt: 2, of: 3)
            }),
            ("verify-3-connect", { model in
                verify(model, samples[3], mailbox: false)
                model.verifySteps[samples[3].id] = .needsTest
            }),
            ("verify-4-send", { model in
                verify(model, samples[3])
                model.verifySteps[samples[3].id] = .needsTest
            }),
            ("verify-5-waiting", { verify($0, tested(samples[3], .waiting, minutesAgo: 4)) }),
            ("verify-6-delayed", { model in
                verify(model, tested(samples[3], .waiting, minutesAgo: 130, isDelayed: true))
                model.mailboxProblem = "Couldn’t look for a bounce: Couldn’t connect to imap.example.com. The Internet connection appears to be offline."
            }),
            ("verify-7-verified", { verify($0, tested(samples[3], .verified, minutesAgo: 75)) }),
            ("verify-8-bounced", { verify($0, tested(samples[3], .bounced, minutesAgo: 20, bounce: Bounce(
                kind: .address, code: "5.1.1", detail: "550 5.1.1 The email account that you tried to reach does not exist."))) }),
            ("verify-9-refused", { verify($0, tested(samples[3], .inconclusive, minutesAgo: 20, bounce: Bounce(
                kind: .refused, code: "5.7.1", detail: "550 5.7.1 Message blocked by policy."))) }),
            ("verify-history", { model in
                let all = [tested(samples[3], .verified, minutesAgo: 75), samples[5]] + samples.prefix(3)
                verify(model, all[0])
                model.screen = .history
                model.history = all
                model.historySelection = [all[0].id]
            }),
            ("verify-bulk", { model in
                verify(model, samples[3])
                model.screen = .bulk
                model.bulkRows = samples.enumerated().map { BulkRow(id: $0.offset, input: $0.element.email, result: $0.element) }
                model.bulkSelection = [3]
            }),
            ("bulk-empty", { $0.screen = .bulk }),
            ("bulk-running", { model in
                model.screen = .bulk
                model.bulkRows = samples.enumerated().map { BulkRow(id: $0.offset, input: $0.element.email, result: $0.element) }
                    + [BulkRow(id: 99, input: "waiting@example.net", result: nil)]
                model.bulkSelection = [1]
            }),
            ("history", { model in
                model.screen = .history
                model.history = samples
                model.historySelection = [samples[3].id]
            }),
            ("history-no-match", { model in
                model.screen = .history
                model.history = samples
                model.historySearch = "zzz"
            }),
        ]

        // One suite per process: script/shots.sh runs several at once.
        let suite = "MailSureShots-\(ProcessInfo.processInfo.processIdentifier)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        for (name, configure) in scenarios where wanted(name) {
            for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let model = AppModel(defaults: defaults, historyURL: directory.appending(path: "unused-history.json"))
                model.loadsHistory = false
                configure(model)
                let root = MainWindowView().environment(model).frame(width: 1100, height: 700)
                write(root, size: NSSize(width: 1100, height: 700), appearance: appearance,
                      to: directory.appending(path: "\(name)-\(label).png"))
                // The narrowest window the app allows.
                if label == "light" {
                    write(MainWindowView().environment(model).frame(width: 900, height: 560), size: NSSize(width: 900, height: 560),
                          appearance: appearance, to: directory.appending(path: "\(name)-narrow.png"))
                }
            }
        }
        for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let model = AppModel(defaults: defaults, historyURL: directory.appending(path: "unused-history.json"))
            for category in SettingsCategory.allCases where wanted("settings-\(category.rawValue)") {
                write(SettingsView(category: category).environment(model).defaultAppStorage(defaults), size: NSSize(width: 780, height: 600), appearance: appearance,
                      to: directory.appending(path: "settings-\(category.rawValue)-\(label).png"))
            }
        }
        for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let model = AppModel(defaults: defaults, historyURL: directory.appending(path: "unused-history.json"))
            model.mailbox = sampleMailbox
            if wanted("verify-sheet") {
                let draft = TestDraft(result: samples[3], subject: TestText.subject, message: TestText.message)
                write(TestEmailSheet(draft: draft).environment(model), size: NSSize(width: 480, height: 420), appearance: appearance,
                      to: directory.appending(path: "verify-sheet-\(label).png"))
            }
            if wanted("settings-mailbox") {
                write(SettingsView(category: .mailbox).environment(model).defaultAppStorage(defaults), size: NSSize(width: 780, height: 600),
                      appearance: appearance, to: directory.appending(path: "settings-mailbox-connected-\(label).png"))
            }
        }
        defaults.removePersistentDomain(forName: suite)
    }

    private static let sampleMailbox = MailboxAccount(provider: .gmail, address: "maya@example.com", name: "Maya Lind",
                                                      smtp: MailProvider.gmail.servers!.smtp, imap: MailProvider.gmail.servers!.imap)

    private static func verify(_ model: AppModel, _ result: VerificationResult, mailbox: Bool = true) {
        model.screen = .check
        model.checkInput = result.email
        model.checkResult = result
        model.mailbox = mailbox ? sampleMailbox : nil
    }

    private static func tested(_ result: VerificationResult, _ status: TestEmail.Status, minutesAgo: Double, isDelayed: Bool = false,
                               bounce: Bounce? = nil) -> VerificationResult {
        var result = result
        result.testEmail = TestEmail(token: "sample", sender: sampleMailbox.address, sentAt: Date().addingTimeInterval(-minutesAgo * 60),
                                     status: status, priorVerdict: result.verdict, isDelayed: isDelayed, bounce: bounce)
        if status == .verified { result.verdict = .deliverable }
        if status == .bounced { result.verdict = .undeliverable }
        return result
    }

    /// Draws a view in an offscreen window. The window is never key, so keyboard focus isn't shown.
    private static func write<V: View>(_ view: V, size: NSSize, appearance: NSAppearance.Name, to url: URL) {
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -30000, y: -30000), size: size),
                              styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: appearance)
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        window.orderOut(nil)
    }

    static func sampleResults() -> [VerificationResult] {
        let now = Date()
        return [
            VerificationResult(input: "anna@gmial.example", email: "anna@gmial.example", verdict: .undeliverable, reasons: [.noMailServer],
                               suggestion: "anna@gmail.example", domain: "gmial.example", source: .server,
                               checkedAt: now.addingTimeInterval(-60), duration: 2.1),
            VerificationResult(input: "jonas@northwind.example", email: "jonas@northwind.example", verdict: .deliverable,
                               reasons: [.mailboxExists], domain: "northwind.example",
                               mxRecords: [MXRecord(preference: 0, host: "mx.northwind.example")],
                               isCatchAll: false, smtp: SMTPDetails(canConnect: true, method: "Smtp"), source: .server,
                               checkedAt: now.addingTimeInterval(-300), duration: 3.4),
            VerificationResult(input: "nobody@example.org", email: "nobody@example.org", verdict: .undeliverable,
                               reasons: [.mailboxNotFound], domain: "example.org",
                               mxRecords: [MXRecord(preference: 0, host: "mx1.example.org"), MXRecord(preference: 1, host: "mx2.example.org")],
                               isCatchAll: false, smtp: SMTPDetails(canConnect: true, method: "Smtp"), source: .server,
                               checkedAt: now.addingTimeInterval(-900), duration: 4.0),
            VerificationResult(input: "info@brightlake.example", email: "info@brightlake.example", verdict: .risky,
                               reasons: [.catchAll, .roleAccount], domain: "brightlake.example",
                               mxRecords: [MXRecord(preference: 0, host: "mx.brightlake.example")], isRoleAccount: true,
                               isCatchAll: true, smtp: SMTPDetails(canConnect: true, method: "Smtp"), source: .server,
                               checkedAt: now.addingTimeInterval(-3600), duration: 5.2),
            VerificationResult(input: "temp123@tempbox.example", email: "temp123@tempbox.example", verdict: .risky,
                               reasons: [.mailboxExists, .disposable], domain: "tempbox.example", isDisposable: true,
                               isCatchAll: false, source: .server, checkedAt: now.addingTimeInterval(-7200), duration: 1.8),
            VerificationResult(input: "sam@freemail.example", email: "sam@freemail.example", verdict: .unknown,
                               reasons: [.providerHidesMailboxes], domain: "freemail.example", isFreeProvider: true,
                               source: .server, checkedAt: now.addingTimeInterval(-86400), duration: 6.0),
        ]
    }
}
#endif
