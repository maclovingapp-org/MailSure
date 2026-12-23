import Foundation

/// A longer, plain explanation of a reason, and what the person can do about it. Shown under the verdict.
public struct ReasonGuide: Sendable, Hashable {
    public let meaning: String
    public let advice: String?
}

extension Reason {
    /// The longer explanation for this reason, with the address's domain filled in.
    public func guide(domain: String) -> ReasonGuide {
        let d = domain.isEmpty ? "this domain" : domain
        switch self {
        case .mailboxExists:
            return ReasonGuide(
                meaning: "Your Reacher server asked \(d)’s mail server about this address, and the server said the mailbox exists.",
                advice: "Safe to send. A mailbox can still be closed later, so check old lists again before a big send.")
        case .invalidSyntax:
            return ReasonGuide(
                meaning: "The address breaks the rules for how email addresses are written, so no mail server could accept it.",
                advice: "Look for a typo, a missing @ or a space, and fix it before sending.")
        case .domainNotFound:
            return ReasonGuide(
                meaning: "\(d) isn’t registered, or it has no DNS records, so mail sent to it has nowhere to go.",
                advice: "Check the spelling of the domain. If it’s right, the address is no longer in use.")
        case .noMailServer:
            return ReasonGuide(
                meaning: "\(d) exists but lists no mail server (no MX record), so mail to it bounces.",
                advice: "Check the spelling of the domain. Don’t send to this address.")
        case .domainRefusesMail:
            return ReasonGuide(
                meaning: "\(d) publishes a “null MX” record, which says on purpose that it never takes email.",
                advice: "Don’t send to this address.")
        case .mailboxNotFound:
            return ReasonGuide(
                meaning: "\(d)’s mail server answered and said it has no mailbox by this name. Mail sent here would bounce.",
                advice: "Remove it from your list, or ask the person for a current address.")
        case .mailboxDisabled:
            return ReasonGuide(
                meaning: "The mailbox exists, but the provider has turned it off, often because the account was closed or suspended.",
                advice: "Remove it from your list.")
        case .mailboxFull:
            return ReasonGuide(
                meaning: "The mailbox exists but has run out of space, so the server is turning new mail away for now.",
                advice: "Try again in a few days. If it stays full, the mailbox is probably abandoned.")
        case .catchAll:
            return ReasonGuide(
                meaning: "\(d)’s mail server says yes to every address, even made-up ones. Reacher tested this with a random address and the server accepted it too. So the yes for this address doesn’t prove the mailbox exists. It may be real; the only way to know is to send.",
                advice: "Fine for a one-off email. For bulk sends, keep these addresses in a separate batch and watch for bounces.")
        case .disposable:
            return ReasonGuide(
                meaning: "\(d) is a throwaway email service. Addresses like this often stop working within hours or days.",
                advice: "Don’t rely on it for anything that matters, such as receipts or account recovery.")
        case .roleAccount:
            return ReasonGuide(
                meaning: "Addresses like info@, sales@ or support@ go to a team or a shared inbox, not one person. They often get less attention and more spam complaints.",
                advice: "Fine for business contact. For newsletters or personal outreach, try to get a named person’s address.")
        case .providerHidesMailboxes:
            return ReasonGuide(
                meaning: "\(d) answers yes to every address during the check and only bounces the mail later, so no checker can confirm it this way.",
                advice: "Treat it as unknown. Send a normal email and watch for a bounce.")
        case .smtpUnreachable:
            return ReasonGuide(
                meaning: "Your Reacher server couldn’t connect to \(d)’s mail server. Port 25 may be blocked from your server, or the mail server may be down.",
                advice: "Run the test in Settings › Server. If port 25 is blocked, set a SOCKS5 proxy in Settings › Checking.")
        case .smtpUnclear:
            return ReasonGuide(
                meaning: "\(d)’s mail server answered, but not with a clear yes or no. Some servers do this to slow down address checks.",
                advice: "Check again later. If it stays unclear, treat the address as unknown.")
        case .serverError:
            return ReasonGuide(
                meaning: "Your Reacher server returned an error instead of an answer, so nothing is known about the mailbox.",
                advice: "Check again in a minute. If it keeps failing, look at the server in Settings › Server.")
        case .serverNotSetUp:
            return ReasonGuide(
                meaning: "MailSure checked the address on your Mac, but only a Reacher server can ask the mail server whether the mailbox exists.",
                advice: "Set one up in Settings › Server.")
        }
    }
}
