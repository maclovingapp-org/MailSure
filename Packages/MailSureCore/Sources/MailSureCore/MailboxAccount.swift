import Foundation

/// How a mail server connection is encrypted. There is no unencrypted option.
public enum MailSecurity: String, Codable, Sendable, CaseIterable {
    case tls, startTLS
}

public struct MailServer: Codable, Sendable, Hashable {
    public var host: String
    public var port: Int
    public var security: MailSecurity

    public init(host: String, port: Int, security: MailSecurity = .tls) {
        self.host = host
        self.port = port
        self.security = security
    }
}

public enum MailProvider: String, Codable, Sendable, CaseIterable, Identifiable {
    case gmail, icloud, yahoo, fastmail, other
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .gmail: "Gmail or Google Workspace"
        case .icloud: "iCloud Mail"
        case .yahoo: "Yahoo Mail"
        case .fastmail: "Fastmail"
        case .other: "Other"
        }
    }

    public var servers: (smtp: MailServer, imap: MailServer)? {
        switch self {
        case .gmail: (MailServer(host: "smtp.gmail.com", port: 465), MailServer(host: "imap.gmail.com", port: 993))
        case .icloud: (MailServer(host: "smtp.mail.me.com", port: 587, security: .startTLS), MailServer(host: "imap.mail.me.com", port: 993))
        case .yahoo: (MailServer(host: "smtp.mail.yahoo.com", port: 465), MailServer(host: "imap.mail.yahoo.com", port: 993))
        case .fastmail: (MailServer(host: "smtp.fastmail.com", port: 465), MailServer(host: "imap.fastmail.com", port: 993))
        case .other: nil
        }
    }

    /// Where the person makes an app password.
    public var appPasswordPage: URL? {
        switch self {
        case .gmail: URL(string: "https://myaccount.google.com/apppasswords")
        case .icloud: URL(string: "https://account.apple.com/account/manage")
        case .yahoo: URL(string: "https://login.yahoo.com/account/security")
        case .fastmail: URL(string: "https://app.fastmail.com/settings/security")
        case .other: nil
        }
    }

    /// The provider an address obviously belongs to.
    public static func guess(for address: String) -> MailProvider? {
        switch EmailSyntax.parse(address)?.domain {
        case "gmail.com", "googlemail.com": .gmail
        case "icloud.com", "me.com", "mac.com": .icloud
        case "yahoo.com", "ymail.com", "rocketmail.com": .yahoo
        case "fastmail.com", "fastmail.fm": .fastmail
        default: nil
        }
    }
}

/// The person's own mailbox, which sends test emails and receives their bounces. The password is kept apart.
public struct MailboxAccount: Codable, Sendable, Hashable {
    public var provider: MailProvider
    public var address: String
    /// The sender name people see; empty for none.
    public var name: String
    /// Signs in with this when it isn't the address.
    public var username: String
    public var smtp: MailServer
    public var imap: MailServer

    public init(provider: MailProvider, address: String, name: String = "", username: String = "", smtp: MailServer, imap: MailServer) {
        self.provider = provider
        self.address = address
        self.name = name
        self.username = username
        self.smtp = smtp
        self.imap = imap
    }

    public var login: String { username.isEmpty ? address : username }

    /// Google shows app passwords with spaces that aren't part of them.
    public static func cleaned(password: String, for provider: MailProvider) -> String {
        provider == .other ? password : password.filter { !$0.isWhitespace }
    }
}
