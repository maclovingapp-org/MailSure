import MailSureCore
import SwiftUI

/// Setting up the Reacher server: deployed by MailSure in the person's Fly.io account, or their own.
struct ServerSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SegmentBar(title: "Server", options: ServerKind.allCases.map { ($0, $0.title) },
                       selection: Binding(get: { model.serverKind }, set: { model.setServerKind($0) }))

            switch model.serverKind {
            case .fly:
                if let deployment = model.deployment {
                    FlyServerStatus(deployment: deployment)
                } else {
                    FlyDeployForm()
                }
            case .custom:
                CustomServerForm()
            }
        }
    }
}

// MARK: - Deploy

struct FlyDeployForm: View {
    @Environment(AppModel.self) private var model
    @AppStorage(DefaultsKey.flyOrg) private var orgSlug = "personal"
    @AppStorage(DefaultsKey.flyRegion) private var region = "iad"
    @State private var token = Keychain.read(.flyToken) ?? ""
    @State private var organizations: [FlyOrganization] = []
    @State private var loadingOrgs = false
    @State private var step: FlyDeployStep?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup(title: "1. Fly.io token",
                          footer: "Create an organization token in the Fly.io dashboard (Tokens) or with “fly tokens create org”, and paste all of it. MailSure keeps it in your keychain and uses it only to create, check and delete this one server.") {
                SettingsRow(label: "Token") {
                    SecureField("Fly.io token", text: $token, prompt: .placeholder("FlyV1 fm2_…"))
                        .flatField()
                        .accessibilityIdentifier("fly.token")
                }
                HStack {
                    Link("Open Fly.io Dashboard", destination: URL(string: "https://fly.io/dashboard")!)
                    Spacer()
                    Button(loadingOrgs ? "Loading…" : "Load Organizations") { Task { await loadOrganizations() } }
                        .disabled(token.isEmpty || loadingOrgs || step != nil)
                }
            }

            SettingsGroup(title: "2. Where it runs",
                          footer: "Choose the region closest to you. Fly.io bills your account: about $6.70 a month if the server ran all month (shared CPU, 1 GB). It stops itself when idle and wakes on the next check, so you pay mainly for the time it runs, plus a few cents of storage.") {
                SettingsRow(label: "Organization") {
                    if organizations.isEmpty {
                        TextField("Organization", text: $orgSlug, prompt: .placeholder("personal")).flatField()
                    } else {
                        Picker("Organization", selection: $orgSlug) {
                            ForEach(organizations) { Text("\($0.name) (\($0.slug))").tag($0.slug) }
                        }
                        .labelsHidden()
                    }
                }
                SettingsRow(label: "Region") {
                    Picker("Region", selection: $region) {
                        ForEach(FlyDeployer.regions, id: \.code) { Text($0.name).tag($0.code) }
                    }
                    .labelsHidden()
                }
            }

            HStack(alignment: .center, spacing: 12) {
                Button {
                    Task { await deploy() }
                } label: {
                    Text(step == nil ? "Start Reacher Server" : "Starting…")
                }
                .buttonStyle(FlatButtonStyle(kind: .primary, height: 32))
                .disabled(token.isEmpty || orgSlug.isEmpty || step != nil)
                .accessibilityIdentifier("fly.deploy")
                if step != nil { ProgressView().controlSize(.small) }
            }

            if let step {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(FlyDeployStep.allCases.filter { $0 != .done }, id: \.self) { item in
                        HStack(spacing: 8) {
                            Image(systemName: item.rawValue < step.rawValue ? "checkmark.circle.fill" : item == step ? "circle.dotted" : "circle")
                                .foregroundStyle(item.rawValue < step.rawValue ? Palette.color(for: .deliverable) : Palette.muted)
                            Text(item.title).foregroundStyle(item.rawValue <= step.rawValue ? Palette.ink : Palette.muted)
                        }
                    }
                    Text("This usually takes one to three minutes.").font(Typeface.caption).foregroundStyle(Palette.muted)
                }
                .accessibilityElement(children: .combine)
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Palette.color(for: .undeliverable))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func loadOrganizations() async {
        loadingOrgs = true
        error = nil
        defer { loadingOrgs = false }
        do {
            organizations = try await FlyDeployer(token: token).organizations()
            if let first = organizations.first, !organizations.contains(where: { $0.slug == orgSlug }) { orgSlug = first.slug }
            Keychain.write(token, for: .flyToken)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func deploy() async {
        error = nil
        guard Keychain.write(token, for: .flyToken) else {
            error = "MailSure couldn’t save the token in your keychain, so it didn’t start a server."
            return
        }
        step = .creatingApp
        let secret = FlyDeployer.makeSecret()
        do {
            let deployment = try await FlyDeployer(token: token).deploy(orgSlug: orgSlug, region: region, secret: secret) { newStep in
                Task { @MainActor in step = newStep }
            }
            let saved = model.saveDeployment(deployment, secret: secret)
            step = nil
            guard saved else {
                error = "The server started, but MailSure couldn’t save its secret in your keychain. Delete it and try again."
                return
            }
            // Find out straight away whether the server can reach mail servers on port 25.
            await FlyServerStatus.runSelfTest(model: model)
        } catch {
            step = nil
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Status

struct FlyServerStatus: View {
    @Environment(AppModel.self) private var model
    let deployment: FlyDeployment
    @State private var machineState: String?
    @State private var busy = false
    @State private var error: String?
    @AppStorage(DefaultsKey.smtpTest) private var smtpTest = ""
    @State private var token = Keychain.read(.flyToken) ?? ""
    @State private var hasSavedToken = Keychain.read(.flyToken) != nil
    private var secretMissing: Bool { (Keychain.read(.reacherSecret) ?? "").isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !hasSavedToken || secretMissing {
                SettingsGroup(title: "Fly.io token",
                              footer: secretMissing
                                ? "MailSure lost this server’s secret, so it can’t use it. Paste your Fly.io token, delete the server, then start a new one."
                                : "Paste your Fly.io token so MailSure can check and manage this server.") {
                    SettingsRow(label: "Token") {
                        SecureField("Fly.io token", text: $token, prompt: .placeholder("FlyV1 fm2_…"))
                            .flatField()
                            .onSubmit { saveToken() }
                            .onChange(of: token) { saveToken() }
                    }
                }
            }
            SettingsGroup(title: "Your Reacher server") {
                SettingsRow(label: "Address") {
                    Text(deployment.url.absoluteString).textSelection(.enabled)
                }
                SettingsRow(label: "Fly app") { Text("\(deployment.appName) in \(deployment.orgSlug)").textSelection(.enabled) }
                SettingsRow(label: "Region") {
                    Text(FlyDeployer.regions.first { $0.code == deployment.region }?.name ?? deployment.region)
                }
                SettingsRow(label: "Machine") {
                    HStack {
                        Text(stateText)
                        Spacer()
                        Button("Refresh") { Task { await refresh() } }.disabled(busy)
                    }
                }
            }

            SettingsGroup(title: "Mail server access",
                          footer: "Reacher checks mailboxes over port 25. Some hosts block it; the test asks Gmail about a made-up address to find out.") {
                HStack(alignment: .top) {
                    Label(testText, systemImage: testSymbol)
                        .foregroundStyle(testColor)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Run Test") { Task { busy = true; await Self.runSelfTest(model: model); busy = false } }
                        .disabled(busy)
                }
                if smtpTest.hasPrefix("blocked") {
                    Text("To fix it, set a SOCKS5 proxy in Checking, or ask Fly.io about outbound port 25 for your organization.")
                        .font(Typeface.caption).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack {
                Link("Open in Fly.io", destination: URL(string: "https://fly.io/apps/\(deployment.appName)")!)
                Spacer()
                Button("Delete Server…", role: .destructive) { confirmDelete() }.buttonStyle(.flatDestructive).disabled(busy)
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Palette.color(for: .undeliverable))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task { await refresh() }
    }

    private var stateText: String {
        switch machineState {
        case nil: busy ? "Checking…" : "Unknown"
        case "started": "Running"
        case "stopped", "suspended": "Asleep (wakes on the next check)"
        case let other?: other.capitalized
        }
    }

    private var testText: String {
        if smtpTest == "works" { return "Your server can reach mail servers." }
        if smtpTest.hasPrefix("blocked") { return "Port 25 looks blocked from your server, so mailbox checks will come back Unknown." }
        if smtpTest.hasPrefix("failed:") { return "The test couldn’t run: \(smtpTest.dropFirst(7))" }
        return "Not tested yet."
    }

    private var testSymbol: String {
        smtpTest == "works" ? "checkmark.circle.fill" : smtpTest.isEmpty ? "circle.dashed" : "exclamationmark.triangle.fill"
    }

    private var testColor: Color {
        smtpTest == "works" ? Palette.color(for: .deliverable) : smtpTest.isEmpty ? Palette.muted : Palette.color(for: .risky)
    }

    @MainActor
    static func runSelfTest(model: AppModel) async {
        guard let server = model.server else { return }
        let outcome = await SMTPSelfTest.run(ReacherClient(server: server, options: model.options))
        let value: String = switch outcome {
        case .works: "works"
        case .port25Blocked(let detail): "blocked:\(detail ?? "")"
        case .failed(let detail): "failed:\(detail)"
        }
        model.defaults.set(value, forKey: DefaultsKey.smtpTest)
    }

    private func saveToken() {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if Keychain.write(trimmed, for: .flyToken) {
            hasSavedToken = true
            error = nil
        } else {
            error = "MailSure couldn’t save the token in your keychain."
        }
    }

    private func refresh() async {
        guard let token = Keychain.read(.flyToken) else { error = "Paste your Fly.io token above to check this server."; return }
        busy = true
        defer { busy = false }
        do {
            machineState = try await FlyDeployer(token: token).machineState(deployment)
            if machineState == nil { error = "Fly.io no longer has this app. Delete it here and start a new one." }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func confirmDelete() {
        let alert = NSAlert()
        alert.messageText = "Delete the Reacher server?"
        alert.informativeText = "This deletes the app \(deployment.appName) from your Fly.io account, and Fly.io stops billing for it. Mailbox checks won’t work until you start a new server. History stays."
        alert.addButton(withTitle: "Delete Server").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            busy = true
            defer { busy = false }
            do {
                guard let token = Keychain.read(.flyToken) else {
                    error = "Paste your Fly.io token above first, so MailSure can delete the app from Fly.io."
                    return
                }
                try await FlyDeployer(token: token).deleteApp(deployment.appName)
                model.saveDeployment(nil, secret: nil)
                model.defaults.removeObject(forKey: DefaultsKey.smtpTest)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

// MARK: - Custom server

struct CustomServerForm: View {
    @Environment(AppModel.self) private var model
    @AppStorage(DefaultsKey.customServerURL) private var url = ""
    @State private var secret = Keychain.read(.customSecret) ?? ""
    @State private var status: String?
    @State private var testing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup(title: "Reacher server",
                          footer: "Any self-hosted reacherhq/backend works. The secret is its RCH__HEADER_SECRET, sent in the x-reacher-secret header.") {
                SettingsRow(label: "Address") {
                    TextField("Server URL", text: $url, prompt: .placeholder("https://reacher.example.com"))
                        .flatField()
                        .onChange(of: url) { model.serverChanged() }
                }
                SettingsRow(label: "Secret") {
                    SecureField("Secret", text: $secret, prompt: .placeholder("Required"))
                        .flatField()
                        .onChange(of: secret) { Keychain.write(secret, for: .customSecret); model.serverChanged() }
                }
                HStack {
                    if let status { Text(status).font(Typeface.caption).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true) }
                    Spacer()
                    Button(testing ? "Testing…" : "Test Connection") { Task { await test() } }
                        .disabled(model.server == nil || testing)
                }
            }
        }
    }

    private func test() async {
        guard let server = model.server else { return }
        testing = true
        defer { testing = false }
        do {
            _ = try await ReacherClient(server: server, options: model.options, timeout: 30).check("mailsure-ready@example.com")
            status = "Connected. Reacher answered."
        } catch {
            status = error.localizedDescription
        }
    }
}
