import Foundation

/// What the Mac can tell instantly, before any server call.
public struct PreCheck: Sendable, Equatable {
    public var address: EmailAddress?
    public var suggestion: String?
    public var isDisposable: Bool
    public var isRoleAccount: Bool
    public var isFreeProvider: Bool

    public var isValidSyntax: Bool { address != nil }

    public static func run(_ input: String) -> PreCheck {
        guard let address = EmailSyntax.parse(input) else {
            return PreCheck(address: nil, suggestion: nil, isDisposable: false, isRoleAccount: false, isFreeProvider: false)
        }
        return PreCheck(
            address: address,
            suggestion: TypoSuggester.suggestion(for: address),
            isDisposable: DomainLists.isDisposable(address.domain),
            isRoleAccount: DomainLists.isRoleAccount(address.localPart),
            isFreeProvider: DomainLists.isFreeProvider(address.domain)
        )
    }
}

/// Checks one address: the instant pre-check on the Mac, then Reacher for the mailbox.
public struct Verifier: Sendable {
    public var client: ReacherClient?

    public init(client: ReacherClient?) {
        self.client = client
    }

    public func verify(_ input: String) async -> VerificationResult {
        let started = Date()
        let pre = PreCheck.run(input)
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let address = pre.address else {
            return VerificationResult(input: input, email: trimmed, verdict: .undeliverable, reasons: [.invalidSyntax],
                                      source: .local, checkedAt: started, duration: Date().timeIntervalSince(started))
        }
        var result = VerificationResult(
            input: input, email: address.address, verdict: .unknown, reasons: [], suggestion: pre.suggestion,
            domain: address.domain, isDisposable: pre.isDisposable, isRoleAccount: pre.isRoleAccount,
            isFreeProvider: pre.isFreeProvider, source: .local, checkedAt: started
        )
        guard let client else {
            result.reasons = [.serverNotSetUp]
            if pre.isDisposable { result.verdict = .risky; result.reasons.insert(.disposable, at: 0) }
            result.duration = Date().timeIntervalSince(started)
            return result
        }
        do {
            let output = try await client.check(address.address)
            Self.apply(output, to: &result)
        } catch {
            result.verdict = pre.isDisposable ? .risky : .unknown
            result.reasons = (pre.isDisposable ? [.disposable] : []) + [.serverError]
            result.smtp = SMTPDetails(error: error.localizedDescription)
            result.source = .server
        }
        result.duration = Date().timeIntervalSince(started)
        return result
    }

    /// Maps Reacher's answer onto MailSure's verdict and reasons. Reacher's own flags win over the local lists
    /// when it reports them; the local lists fill gaps.
    static func apply(_ output: ReacherOutput, to result: inout VerificationResult) {
        result.source = .server
        result.isDisposable = output.isDisposable ?? result.isDisposable
        result.isRoleAccount = output.isRoleAccount ?? result.isRoleAccount
        result.isCatchAll = output.smtpError == nil ? output.isCatchAll : nil
        result.mxRecords = output.mxRecords.enumerated().map { MXRecord(preference: $0.offset, host: Self.host(from: $0.element)) }
        result.smtp = SMTPDetails(canConnect: output.canConnectSMTP, method: output.method, error: output.smtpError ?? output.mxError)

        var reasons: [Reason] = []
        switch output.isReachable {
        case .safe:
            result.verdict = .deliverable
            reasons.append(.mailboxExists)
        case .invalid:
            result.verdict = .undeliverable
            if output.isValidSyntax == false { reasons.append(.invalidSyntax) }
            else if output.acceptsMail == false { reasons.append(output.mxRecords.isEmpty ? .noMailServer : .domainRefusesMail) }
            else if output.isDisabled == true { reasons.append(.mailboxDisabled) }
            else { reasons.append(.mailboxNotFound) }
        case .risky:
            result.verdict = .risky
            if output.hasFullInbox == true { reasons.append(.mailboxFull) }
            if output.isCatchAll == true { reasons.append(.catchAll) }
        case .unknown:
            result.verdict = .unknown
            if output.canConnectSMTP == false { reasons.append(.smtpUnreachable) }
            else if DomainLists.hidesMailboxes(domain: result.domain ?? "", mxHosts: output.mxRecords.map(Self.host)) {
                reasons.append(.providerHidesMailboxes)
            } else { reasons.append(.smtpUnclear) }
        }
        if result.isDisposable { reasons.append(.disposable) }
        if result.isRoleAccount { reasons.append(.roleAccount) }
        // A disposable address that Reacher couldn't settle is still risky.
        if result.verdict == .unknown, result.isDisposable { result.verdict = .risky }
        if reasons.isEmpty { reasons.append(.smtpUnclear) }
        result.reasons = reasons
    }

    /// Reacher lists records as host names, sometimes with a trailing dot.
    static func host(from record: String) -> String {
        var host = record.trimmingCharacters(in: .whitespaces).lowercased()
        if host.hasSuffix(".") { host.removeLast() }
        return host
    }
}
