import Foundation

/// Why a test email came back.
public struct Bounce: Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable {
        /// The address doesn't work: no such mailbox, disabled, or its server can't be reached.
        case address
        /// The mailbox has no space left.
        case mailboxFull
        /// The server turned the message or its sender away, which says nothing about the address.
        case refused
    }

    public var kind: Kind
    /// The enhanced status code, such as 5.1.1.
    public var code: String?
    /// The mail server's own words.
    public var detail: String?

    public init(kind: Kind, code: String? = nil, detail: String? = nil) {
        self.kind = kind
        self.code = code
        self.detail = detail
    }
}

/// One test email and what came of it. Saved with its result in History: never rename a field or raw value.
public struct TestEmail: Codable, Sendable, Hashable {
    public enum Status: String, Codable, Sendable {
        case waiting, verified, bounced, inconclusive
    }

    /// How long without a bounce before the address counts as verified.
    public static let verifiedAfter: TimeInterval = 60 * 60
    /// Late bounces can still change a verified result until then, and a delayed email is given up on.
    public static let watchedFor: TimeInterval = 72 * 60 * 60

    /// The unique part of the email's Message-ID, which bounces quote.
    public var token: String
    /// The mailbox it was sent from, and where a bounce arrives.
    public var sender: String
    public var sentAt: Date
    public var status: Status
    /// The verdict before the test.
    public var priorVerdict: Verdict
    /// The receiving server postponed the email and is still being retried.
    public var isDelayed: Bool
    public var hasReply: Bool
    public var bounce: Bounce?

    public init(token: String, sender: String, sentAt: Date, status: Status = .waiting, priorVerdict: Verdict,
                isDelayed: Bool = false, hasReply: Bool = false, bounce: Bounce? = nil) {
        self.token = token
        self.sender = sender
        self.sentAt = sentAt
        self.status = status
        self.priorVerdict = priorVerdict
        self.isDelayed = isDelayed
        self.hasReply = hasReply
        self.bounce = bounce
    }

    /// When the address counts as verified if nothing comes back.
    public var verifiedAt: Date { sentAt.addingTimeInterval(Self.verifiedAfter) }

    public func needsWatching(at now: Date) -> Bool {
        switch status {
        case .waiting: true
        case .verified: !hasReply && now < sentAt.addingTimeInterval(Self.watchedFor)
        case .bounced, .inconclusive: false
        }
    }

    /// How long to leave the mailbox alone between two looks.
    public func lookInterval(at now: Date) -> TimeInterval {
        guard status == .waiting else { return 30 * 60 }
        let age = now.timeIntervalSince(sentAt)
        if isDelayed, age > Self.verifiedAfter { return 15 * 60 }
        return age < 10 * 60 || age >= Self.verifiedAfter ? 60 : 5 * 60
    }
}

/// What one look in the mailbox found.
public enum TestFinding: Sendable, Equatable {
    case nothing
    case delayed
    case replied
    case bounced(Bounce)
}

extension VerificationResult {
    /// Whether sending a test email could settle this result.
    public var canBeVerified: Bool {
        guard domain != nil, verdict == .risky || verdict == .unknown else { return false }
        return testEmail == nil || testEmail?.status == .inconclusive
    }

    /// Checking again only helps when the mail server was slow, unreachable or unclear. A catch-all stays one.
    public var mayChangeOnRecheck: Bool {
        verdict == .unknown && reasons.contains { [.smtpUnclear, .smtpUnreachable, .serverError].contains($0) }
    }

    /// Updates the test and the verdict with what a look in the mailbox at `now` found. A failed look must not
    /// call this: no news only counts when the mailbox was really read.
    public mutating func apply(_ finding: TestFinding, at now: Date) {
        guard var test = testEmail, test.needsWatching(at: now) else { return }
        switch finding {
        case .bounced(let bounce):
            test.bounce = bounce
            if bounce.kind == .refused {
                test.status = .inconclusive
                verdict = test.priorVerdict
            } else {
                test.status = .bounced
                verdict = .undeliverable
            }
        case .replied:
            test.hasReply = true
            test.status = .verified
            verdict = .deliverable
        case .delayed, .nothing:
            if finding == .delayed, !test.isDelayed {
                test.isDelayed = true
                test.status = .waiting
                verdict = test.priorVerdict
            }
            if test.isDelayed {
                if now >= test.sentAt.addingTimeInterval(TestEmail.watchedFor) { test.status = .inconclusive }
            } else if now >= test.verifiedAt {
                test.status = .verified
                verdict = .deliverable
            }
        }
        testEmail = test
    }
}

extension TestEmail {
    /// One line for lists and the top of a result; nil while the test hasn't settled anything.
    public var summary: String? {
        switch status {
        case .waiting: nil
        case .verified: hasReply ? "The address answered your test email." : "Your test email didn’t bounce."
        case .bounced: bounce?.kind == .mailboxFull ? "Your test email bounced: the mailbox is full." : "Your test email bounced."
        case .inconclusive: bounce == nil ? "Your test email was delayed for days." : "The server refused your test email, not the address."
        }
    }

    public func guide(domain: String) -> ReasonGuide? {
        switch status {
        case .waiting: return nil
        case .verified where hasReply:
            return ReasonGuide(meaning: "A message came back from this address in reply to your test email, so the mailbox works.",
                               advice: "Safe to send.")
        case .verified:
            return ReasonGuide(
                meaning: "MailSure sent a real email to this address and no bounce came back within an hour. \(domain)’s mail server took the message and kept it.",
                advice: "Safe to send. A few servers bounce later or drop mail silently, so MailSure keeps looking for a late bounce for three days.")
        case .bounced where bounce?.kind == .mailboxFull:
            return ReasonGuide(meaning: "The test email came back because the mailbox has no space left.",
                               advice: "Try again in a few days. If it stays full, the mailbox is probably abandoned.")
        case .bounced:
            return ReasonGuide(meaning: "MailSure sent a real email to this address and it came back. Other mail sent here would bounce too.",
                               advice: "Remove it from your list, or ask the person for a current address.")
        case .inconclusive where bounce == nil:
            return ReasonGuide(meaning: "\(domain)’s mail server kept postponing the test email, and three days passed without a final answer.",
                               advice: "Treat the address as risky, or try again later.")
        case .inconclusive:
            return ReasonGuide(
                meaning: "\(domain)’s mail server turned the test email away because of its sender or content. That says nothing about whether the mailbox exists.",
                advice: "Try a different message or mailbox, or treat the address as before.")
        }
    }
}
