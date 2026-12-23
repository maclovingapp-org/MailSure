import AppKit
import MailSureCore
import SwiftUI

/// Where one address is in "Verify Address", before a test email is sent. Afterwards its `TestEmail` says it.
enum VerifyStep: Equatable {
    case rechecking(attempt: Int, of: Int)
    /// Checking again didn't settle it.
    case needsTest
}

/// The test email being written in the sheet.
struct TestDraft: Identifiable {
    var result: VerificationResult
    var subject: String
    var message: String
    var id: UUID { result.id }
}

enum TestText {
    static let subject = "Checking your email address"
    static let message = "Hi,\n\nI’m checking that this address works. No reply needed.\n\nThank you"
}

extension AppModel {
    private static let recheckGap: Duration = .seconds(30)

    // MARK: - Mailbox

    func saveMailbox(_ account: MailboxAccount?, password: String?) -> Bool {
        guard Keychain.write(account == nil ? nil : password, for: .mailboxPassword) else { return false }
        mailbox = account
        if let account, let data = try? JSONEncoder().encode(account) {
            defaults.set(data, forKey: DefaultsKey.mailbox)
        } else {
            defaults.removeObject(forKey: DefaultsKey.mailbox)
        }
        mailboxProblem = nil
        lastLook = [:]
        return true
    }

    private var mailer: TestMailer? {
        guard let mailbox, let password = Keychain.read(.mailboxPassword), !password.isEmpty else { return nil }
        return TestMailer(account: mailbox, password: password)
    }

    // MARK: - Verify

    /// Checks again without sending anything, up to three times when the server was slow or unclear. If that
    /// doesn't settle the address, the card offers a test email.
    func verifyAddress(_ result: VerificationResult) {
        guard result.canBeVerified, verifySteps[result.id] == nil else { return }
        guard isServerReady else {
            verifySteps[result.id] = .needsTest
            return
        }
        let attempts = result.mayChangeOnRecheck ? 3 : 1
        verifySteps[result.id] = .rechecking(attempt: 1, of: attempts)
        verifyTasks[result.id] = Task {
            var latest = result
            for attempt in 1...attempts {
                if attempt > 1 {
                    try? await Task.sleep(for: Self.recheckGap)
                    guard !Task.isCancelled else { return }
                    verifySteps[result.id] = .rechecking(attempt: attempt, of: attempts)
                }
                var fresh = await verifier.verify(result.email)
                guard !Task.isCancelled else { return }
                // A server that failed this time doesn't erase what it said before.
                if fresh.reasons.contains(.serverError) { continue }
                fresh.id = result.id
                fresh.input = result.input
                // An old test that settled nothing is only worth keeping while the question is open.
                if fresh.canBeVerified { fresh.testEmail = result.testEmail }
                latest = fresh
                await replace(fresh)
                if !fresh.canBeVerified || !fresh.mayChangeOnRecheck { break }
            }
            verifySteps[result.id] = latest.canBeVerified ? .needsTest : nil
            verifyTasks[result.id] = nil
        }
    }

    func skipRecheck(_ result: VerificationResult) {
        verifyTasks[result.id]?.cancel()
        verifyTasks[result.id] = nil
        verifySteps[result.id] = .needsTest
    }

    func writeTest(to result: VerificationResult) {
        if history.contains(where: { $0.id != result.id && $0.email == result.email && $0.testEmail?.status == .waiting }) {
            lastError = "A test email to \(result.email) is already waiting for an answer. You can follow it in History."
            return
        }
        testProblem = nil
        testDraft = TestDraft(result: result, subject: defaults.string(forKey: DefaultsKey.testSubject) ?? TestText.subject,
                              message: defaults.string(forKey: DefaultsKey.testMessage) ?? TestText.message)
    }

    /// Sends the email in the sheet. Only ever called by the sheet's Send button.
    func sendTest(_ draft: TestDraft) {
        guard !isSendingTest else { return }
        guard let mailer else {
            testProblem = "Connect your mailbox in Settings first."
            return
        }
        isSendingTest = true
        testProblem = nil
        Task {
            do {
                let sent = try await mailer.send(to: draft.result, subject: draft.subject, body: draft.message)
                verifySteps[sent.id] = nil
                // The test is followed through History, so its result is kept there even when saving is off.
                if history.contains(where: { $0.id == sent.id }) { await replace(sent) } else {
                    await replace(sent)
                    await record([sent])
                }
                testDraft = nil
            } catch {
                testProblem = error.localizedDescription
            }
            isSendingTest = false
        }
    }

    /// Puts a newer version of a result wherever it is shown or saved.
    func replace(_ result: VerificationResult) async {
        if checkResult?.id == result.id { checkResult = result }
        if let index = bulkRows.firstIndex(where: { $0.result?.id == result.id }) { bulkRows[index].result = result }
        guard let index = history.firstIndex(where: { $0.id == result.id }) else { return }
        history[index] = result
        do { try await historyStore.update(result) } catch { lastError = "Couldn’t save to History: \(error.localizedDescription)" }
    }

    // MARK: - Watching for bounces

    /// Looks for bounces while the app is open, starting with whatever arrived while it was closed.
    func watchTests() async {
        guard loadsHistory else { return }
        while !Task.isCancelled {
            await lookForBounces()
            try? await Task.sleep(for: .seconds(20))
        }
    }

    /// Looks in the mailbox for the tests that are due, or for `only` one right away.
    func lookForBounces(only: VerificationResult? = nil) async {
        guard !isLooking else { return }
        let now = Date()
        let due = history.filter { result in
            guard let test = result.testEmail, test.needsWatching(at: now) else { return false }
            if let only { return result.id == only.id }
            return now.timeIntervalSince(lastLook[result.id] ?? .distantPast) >= test.lookInterval(at: now)
        }
        guard !due.isEmpty else { return }
        guard let mailer else {
            mailboxProblem = "Connect \(due[0].testEmail?.sender ?? "your mailbox") in Settings so MailSure can look for a bounce."
            return
        }
        // Bounces go to the mailbox the test came from; an empty new mailbox must not look like good news.
        let own = due.filter { $0.testEmail?.sender.lowercased() == mailer.account.address.lowercased() }
        mailboxProblem = own.count == due.count ? nil
            : "The test was sent from another mailbox. Connect that one again in Settings to finish it."
        guard !own.isEmpty else { return }
        isLooking = true
        defer { isLooking = false }
        for result in own { lastLook[result.id] = now }
        do {
            let findings = try await mailer.look(for: own)
            for (id, finding) in findings {
                // Read again: the result may have been deleted or changed during the look.
                guard var current = history.first(where: { $0.id == id }) else { continue }
                let before = current
                current.apply(finding, at: now)
                if current != before { await replace(current) }
            }
        } catch {
            mailboxProblem = "Couldn’t look for a bounce: \(error.localizedDescription)"
        }
    }
}
