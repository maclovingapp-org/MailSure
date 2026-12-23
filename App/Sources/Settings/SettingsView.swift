import MailSureCore
import SwiftUI

enum SettingsCategory: String, CaseIterable, Identifiable {
    case server, checking, mailbox, history
    var id: String { rawValue }

    var title: String {
        switch self {
        case .server: "Server"
        case .checking: "Checking"
        case .mailbox: "Mailbox"
        case .history: "History"
        }
    }

    var symbol: String {
        switch self {
        case .server: "bolt.fill"
        case .checking: "slider.horizontal.3"
        case .mailbox: "paperplane.fill"
        case .history: "clock.fill"
        }
    }

    var color: Color {
        switch self {
        case .server: Palette.yellow
        case .checking: Palette.accentSolid
        case .mailbox: Palette.blue
        case .history: Palette.pink
        }
    }

    /// Words the settings search matches, besides the title.
    var keywords: [String] {
        switch self {
        case .server: ["fly", "fly.io", "token", "reacher", "deploy", "region", "organization", "secret", "url", "delete", "port 25", "test"]
        case .checking: ["from", "sender", "helo", "hello", "proxy", "socks", "concurrency", "speed", "delay", "bulk", "domain"]
        case .mailbox: ["verify", "test email", "bounce", "gmail", "icloud", "yahoo", "fastmail", "smtp", "imap", "app password", "subject", "message"]
        case .history: ["save", "clear", "delete", "keep", "bulk"]
        }
    }

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return true }
        return title.lowercased().contains(q) || keywords.contains { $0.contains(q) }
    }
}

/// Settings: categories with search on the left, the chosen page on the right (the Macloving Settings layout).
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var category: SettingsCategory
    @State private var search = ""
    @FocusState private var searchFocused: Bool

    init(category: SettingsCategory = .server) { _category = State(initialValue: category) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                SearchField(text: $search, prompt: "Search", focus: $searchFocused, isRaised: true) {
                    if let first = visible.first { category = first }
                }
                .accessibilityLabel("Search settings")
                .padding(.bottom, 10)

                if visible.isEmpty {
                    Text("No settings match “\(search)”.")
                        .font(Typeface.caption).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8)
                }
                ForEach(visible) { item in
                    SidebarRow(title: item.title, symbol: item.symbol, color: item.color, isSelected: category == item) { category = item }
                }
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.top, 16)
            .frame(width: 200)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(category.title).font(Typeface.title).accessibilityAddTraits(.isHeader)
                    switch category {
                    case .server: ServerSettings()
                    case .checking: CheckingSettings()
                    case .mailbox: MailboxSettings()
                    case .history: HistorySettings()
                    }
                }
                .padding(.leading, 12)
                .padding(.trailing, 24)
                .padding(.top, 18)
                .padding(.bottom, 24)
                .frame(maxWidth: 580, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(category)
        }
        .background(Palette.canvas)
        .font(Typeface.body)
        .foregroundStyle(Palette.ink)
        .tint(Palette.accent)
        .buttonStyle(.flat)
        .containerBackground(Palette.canvas, for: .window)
        .frame(width: 780, height: 600)
        .onChange(of: model.requestedSettings, initial: true) {
            guard let requested = model.requestedSettings else { return }
            model.requestedSettings = nil
            search = ""
            category = requested
        }
        .onChange(of: search) {
            if !category.matches(search), let first = visible.first { category = first }
        }
    }

    private var visible: [SettingsCategory] { SettingsCategory.allCases.filter { $0.matches(search) } }
}

/// A grouped card of settings rows.
struct SettingsGroup<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                SectionLabel(title).padding(.leading, 14)
            }
            VStack(alignment: .leading, spacing: 10) { content }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(radius: 16)
            if let footer {
                Text(footer)
                    .font(Typeface.caption)
                    .foregroundStyle(Palette.muted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
            }
        }
    }
}

/// Label on the left, control on the right; stacks when narrow.
struct SettingsRow<Control: View>: View {
    let label: String
    @ViewBuilder var control: Control

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).frame(width: 150, alignment: .leading)
                control.frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                control
            }
        }
    }
}

// MARK: - Checking

struct CheckingSettings: View {
    @Environment(AppModel.self) private var model
    @AppStorage(DefaultsKey.fromEmail) private var fromEmail = ""
    @AppStorage(DefaultsKey.helloName) private var helloName = ""
    @AppStorage(DefaultsKey.proxyEnabled) private var proxyEnabled = false
    @AppStorage(DefaultsKey.proxyHost) private var proxyHost = ""
    @AppStorage(DefaultsKey.proxyPort) private var proxyPort = 1080
    @AppStorage(DefaultsKey.proxyUsername) private var proxyUsername = ""
    @AppStorage(DefaultsKey.concurrency) private var concurrency = 4
    @AppStorage(DefaultsKey.perDomainSeconds) private var perDomainSeconds = 2.0
    @State private var proxyPassword = Keychain.read(.proxyPassword) ?? ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup(title: "How Reacher introduces itself",
                          footer: "Leave these empty to use Reacher’s defaults. Some mail servers trust checks more when the sender is on a domain you own.") {
                SettingsRow(label: "Sender address") {
                    TextField("Sender address", text: $fromEmail, prompt: .placeholder("hello@yourdomain.com")).flatField()
                }
                SettingsRow(label: "Server name (HELO)") {
                    TextField("Server name", text: $helloName, prompt: .placeholder("mail.yourdomain.com")).flatField()
                }
            }

            SettingsGroup(title: "SOCKS5 proxy",
                          footer: "If your server can’t reach mail servers on port 25, Reacher can send its checks through a SOCKS5 proxy with a clean address.") {
                Toggle("Send checks through a proxy", isOn: $proxyEnabled)
                if proxyEnabled {
                    SettingsRow(label: "Host") { TextField("Proxy host", text: $proxyHost, prompt: .placeholder("proxy.example.com")).flatField() }
                    SettingsRow(label: "Port") {
                        TextField("Proxy port", value: $proxyPort, format: .number.grouping(.never), prompt: .placeholder("1080")).flatField().frame(width: 90)
                    }
                    SettingsRow(label: "Username") { TextField("Proxy username", text: $proxyUsername, prompt: .placeholder("Optional")).flatField() }
                    SettingsRow(label: "Password") {
                        SecureField("Proxy password", text: $proxyPassword, prompt: .placeholder("Optional"))
                            .flatField()
                            .onChange(of: proxyPassword) { Keychain.write(proxyPassword, for: .proxyPassword) }
                    }
                }
            }

            SettingsGroup(title: "Bulk pace",
                          footer: "Slower is kinder to mail servers and less likely to get your server’s address blocked.") {
                SettingsRow(label: "Checks at once") {
                    Stepper(value: $concurrency, in: 1...10) { Text("\(concurrency)").monospacedDigit() }
                }
                SettingsRow(label: "Same-domain gap") {
                    HStack {
                        Slider(value: $perDomainSeconds, in: 0...10, step: 0.5).frame(maxWidth: 220)
                        Text(perDomainSeconds == 0 ? "None" : "\(perDomainSeconds.formatted(.number.precision(.fractionLength(0...1)))) s")
                            .monospacedDigit().frame(width: 44, alignment: .leading)
                    }
                }
            }
        }
    }
}

// MARK: - History

struct HistorySettings: View {
    @Environment(AppModel.self) private var model
    @AppStorage(DefaultsKey.saveChecks) private var saveChecks = true
    @AppStorage(DefaultsKey.saveBulk) private var saveBulk = true

    var body: some View {
        SettingsGroup(footer: "History stays on this Mac and keeps up to \(HistoryStore.limit.formatted()) checks; the oldest go first.") {
            Toggle("Save single checks", isOn: $saveChecks)
            Toggle("Save bulk checks", isOn: $saveBulk)
            Hairline()
            HStack {
                Text("\(model.history.count.formatted()) checks saved").foregroundStyle(Palette.muted)
                Spacer()
                Button("Clear History…") { model.clearHistory() }.disabled(model.history.isEmpty)
            }
        }
    }
}
