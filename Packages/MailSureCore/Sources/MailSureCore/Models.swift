import Foundation

/// The one-word answer for an address.
public enum Verdict: String, Codable, Sendable, CaseIterable {
    /// The mail server accepted the mailbox and nothing else makes it doubtful.
    case deliverable
    /// The address probably works, but something makes it uncertain (catch-all, disposable, role, full inbox).
    case risky
    /// Mail to it would bounce: bad syntax, no such domain, or the server said the mailbox doesn't exist.
    case undeliverable
    /// The check couldn't reach an answer (port 25 blocked, greylisting, the server hid the answer).
    case unknown

    public var title: String {
        switch self {
        case .deliverable: "Deliverable"
        case .risky: "Risky"
        case .undeliverable: "Undeliverable"
        case .unknown: "Unknown"
        }
    }
}

/// Why the verdict came out the way it did. Raw values are stored in history files: never rename one.
public enum Reason: String, Codable, Sendable, CaseIterable {
    case mailboxExists
    case invalidSyntax
    case domainNotFound
    case noMailServer
    case domainRefusesMail
    case mailboxNotFound
    case mailboxDisabled
    case mailboxFull
    case catchAll
    case disposable
    case roleAccount
    case providerHidesMailboxes
    case smtpUnreachable
    case smtpUnclear
    case serverError
    case serverNotSetUp

    public var explanation: String {
        switch self {
        case .mailboxExists: "The mail server confirmed this mailbox exists."
        case .invalidSyntax: "This isn’t a valid email address."
        case .domainNotFound: "The domain doesn’t exist."
        case .noMailServer: "The domain has no mail server."
        case .domainRefusesMail: "The domain says it never accepts email."
        case .mailboxNotFound: "The mail server says this mailbox doesn’t exist."
        case .mailboxDisabled: "The mailbox exists but has been disabled."
        case .mailboxFull: "The mailbox is full, so new mail may bounce."
        case .catchAll: "The domain accepts every address, so this one can’t be confirmed."
        case .disposable: "This is a throwaway address from a disposable email service."
        case .roleAccount: "This is a shared role address, not a person."
        case .providerHidesMailboxes: "This provider accepts every address during the check and only bounces later."
        case .smtpUnreachable: "Your Reacher server couldn’t talk to this domain’s mail server."
        case .smtpUnclear: "The mail server didn’t give a clear answer."
        case .serverError: "Your Reacher server couldn’t check this address."
        case .serverNotSetUp: "Set up your Reacher server in Settings to check mailboxes."
        }
    }
}

/// Where the answer came from.
public enum CheckSource: String, Codable, Sendable {
    /// Decided on this Mac without a server (bad syntax).
    case local
    /// The Reacher server did the check.
    case server
}

/// One mail exchanger for a domain.
public struct MXRecord: Codable, Sendable, Hashable {
    public var preference: Int
    public var host: String

    public init(preference: Int, host: String) {
        self.preference = preference
        self.host = host
    }
}

/// What Reacher learned from the mail server, for the details panel.
public struct SMTPDetails: Codable, Sendable, Hashable {
    public var canConnect: Bool?
    public var method: String?
    /// Reacher's error text when the SMTP step failed.
    public var error: String?

    public init(canConnect: Bool? = nil, method: String? = nil, error: String? = nil) {
        self.canConnect = canConnect
        self.method = method
        self.error = error
    }
}

/// The full result for one address.
public struct VerificationResult: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID
    public var input: String
    public var email: String
    public var verdict: Verdict
    public var reasons: [Reason]
    public var suggestion: String?
    public var domain: String?
    public var mxRecords: [MXRecord]
    public var isDisposable: Bool
    public var isRoleAccount: Bool
    public var isFreeProvider: Bool
    /// nil when the check never got far enough to test it.
    public var isCatchAll: Bool?
    public var smtp: SMTPDetails?
    public var source: CheckSource
    public var checkedAt: Date
    public var duration: TimeInterval
    /// The test email sent to settle the result, if there was one.
    public var testEmail: TestEmail?

    public init(
        id: UUID = UUID(), input: String, email: String, verdict: Verdict, reasons: [Reason],
        suggestion: String? = nil, domain: String? = nil, mxRecords: [MXRecord] = [], isDisposable: Bool = false,
        isRoleAccount: Bool = false, isFreeProvider: Bool = false, isCatchAll: Bool? = nil, smtp: SMTPDetails? = nil,
        source: CheckSource = .local, checkedAt: Date = Date(), duration: TimeInterval = 0,
        testEmail: TestEmail? = nil
    ) {
        self.id = id
        self.input = input
        self.email = email
        self.verdict = verdict
        self.reasons = reasons
        self.suggestion = suggestion
        self.domain = domain
        self.mxRecords = mxRecords
        self.isDisposable = isDisposable
        self.isRoleAccount = isRoleAccount
        self.isFreeProvider = isFreeProvider
        self.isCatchAll = isCatchAll
        self.smtp = smtp
        self.source = source
        self.checkedAt = checkedAt
        self.duration = duration
        self.testEmail = testEmail
    }

    /// One line about the verdict: how the test email ended, or the first reason.
    public var summary: String { testEmail?.summary ?? reasons.first?.explanation ?? verdict.title }
}
