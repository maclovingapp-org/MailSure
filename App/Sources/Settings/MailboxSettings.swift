import MailSureCore
import SwiftUI

/// The mailbox that sends test emails and receives their bounces, and the email's text.
struct MailboxSettings: View {
    @Environment(AppModel.self) private var model
    @AppStorage(DefaultsKey.testSubject) private var subject = TestText.subject
    @AppStorage(DefaultsKey.testMessage) private var message = TestText.message

    @State private var provider = MailProvider.gmail
    @State private var address = ""
    @State private var name = ""
    @State private var username = ""
    @State private var password = ""
    @State private var smtp = MailServer(host: "", port: 465)
    @State private var imap = MailServer(host: "", port: 993)
    @State private var isConnecting = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let mailbox = model.mailbox { connected(mailbox) } else { setup }

            SettingsGroup(title: "Test email", footer: "You see this text and can change it before each test email goes out.") {
                SettingsRow(label: "Subject") { TextField("Subject", text: $subject).labelsHidden().flatField() }
                MessageEditor(text: $message).frame(height: 120)
                Button("Use Default Text") {
                    subject = TestText.subject
                    message = TestText.message
                }
                .disabled(subject == TestText.subject && message == TestText.message)
            }
        }
    }

    private func connected(_ mailbox: MailboxAccount) -> some View {
        SettingsGroup(title: "Your mailbox",
                      footer: "MailSure sends a test email only when you press Send. It opens your mailbox read-only and reads only bounce messages and answers to your test emails.") {
            HStack(spacing: 10) {
                SymbolTile(symbol: "checkmark", color: Palette.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text(mailbox.address).font(Typeface.strong).textSelection(.enabled)
                    Text(mailbox.provider == .other ? mailbox.smtp.host : mailbox.provider.title)
                        .font(Typeface.caption).foregroundStyle(Palette.muted)
                }
                Spacer()
                Button("Disconnect") { if !model.saveMailbox(nil, password: nil) { problem = "Couldn’t update the keychain." } }
            }
            if let problem { problemText(problem) }
        }
    }

    private var setup: some View {
        SettingsGroup(title: "Your mailbox",
                      footer: "Use an app password, which you can revoke at any time, not your normal password. It’s stored in your Mac’s keychain. Outlook.com and Microsoft 365 don’t accept app passwords here, so they don’t work yet.") {
            SettingsRow(label: "Provider") {
                Picker("Provider", selection: $provider) {
                    ForEach(MailProvider.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            SettingsRow(label: "Email address") {
                TextField("Email address", text: $address, prompt: .placeholder("you@example.com")).flatField()
                    .onChange(of: address) { if let guess = MailProvider.guess(for: address) { provider = guess } }
            }
            SettingsRow(label: "Your name") { TextField("Your name", text: $name, prompt: .placeholder("Optional")).flatField() }
            SettingsRow(label: "App password") {
                HStack(spacing: 10) {
                    SecureField("App password", text: $password, prompt: .placeholder("From your provider")).flatField()
                    if let page = provider.appPasswordPage { Link("Get One…", destination: page).foregroundStyle(Palette.accent) }
                }
            }
            SettingsRow(label: "Username") {
                TextField("Username", text: $username, prompt: .placeholder("Only if it isn’t your address")).flatField()
            }
            if provider == .other {
                serverRows("Outgoing (SMTP)", $smtp, placeholder: "smtp.example.com", ports: (465, 587))
                serverRows("Incoming (IMAP)", $imap, placeholder: "imap.example.com", ports: (993, 143))
            }
            if let problem { problemText(problem) }
            HStack(spacing: 10) {
                Button(isConnecting ? "Connecting…" : "Connect") { connect() }
                    .buttonStyle(.flatPrimary)
                    .disabled(isConnecting || !isComplete)
                if isConnecting { ProgressView().controlSize(.small) }
                Text("Signs in to check the details. Sends nothing.").font(Typeface.caption).foregroundStyle(Palette.muted)
            }
        }
    }

    private func serverRows(_ title: String, _ server: Binding<MailServer>, placeholder: String, ports: (Int, Int)) -> some View {
        SettingsRow(label: title) {
            HStack(spacing: 8) {
                TextField(title, text: server.host, prompt: .placeholder(placeholder)).flatField()
                Picker("\(title) encryption", selection: server.security) {
                    Text("TLS").tag(MailSecurity.tls)
                    Text("STARTTLS").tag(MailSecurity.startTLS)
                }
                .labelsHidden().fixedSize()
                .onChange(of: server.wrappedValue.security) { _, security in
                    server.wrappedValue.port = security == .tls ? ports.0 : ports.1
                }
                TextField("\(title) port", value: server.port, format: .number.grouping(.never)).flatField().frame(width: 64)
            }
        }
    }

    private func problemText(_ text: String) -> some View {
        Text(text).foregroundStyle(Palette.color(for: .undeliverable)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }

    private var isComplete: Bool {
        EmailSyntax.parse(address) != nil && !password.isEmpty
            && (provider != .other || [smtp, imap].allSatisfy { !$0.host.trimmingCharacters(in: .whitespaces).isEmpty && (1...65535).contains($0.port) })
    }

    /// Saves the mailbox only after both servers accepted the sign-in.
    private func connect() {
        guard let parsed = EmailSyntax.parse(address) else { return }
        func trimmed(_ server: MailServer) -> MailServer {
            MailServer(host: server.host.trimmingCharacters(in: .whitespaces), port: server.port, security: server.security)
        }
        let servers = provider.servers ?? (trimmed(smtp), trimmed(imap))
        let account = MailboxAccount(provider: provider, address: parsed.address, name: name.trimmingCharacters(in: .whitespaces),
                                     username: username.trimmingCharacters(in: .whitespaces), smtp: servers.smtp, imap: servers.imap)
        let secret = MailboxAccount.cleaned(password: password, for: provider)
        isConnecting = true
        problem = nil
        Task {
            do {
                try await TestMailer(account: account, password: secret).testSignIn()
                if model.saveMailbox(account, password: secret) { password = "" } else { problem = "Couldn’t save the password in the keychain." }
            } catch {
                problem = error.localizedDescription
            }
            isConnecting = false
        }
    }
}
