import MailSureCore
import SwiftUI

struct MainWindowView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: Metrics.sidebarWidth)
            Group {
                switch model.screen {
                case .check: CheckView()
                case .bulk: BulkView()
                case .history: HistoryView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding([.top, .trailing, .bottom], Metrics.gap)
        }
        .background(Palette.canvas)
        .font(Typeface.body)
        .foregroundStyle(Palette.ink)
        .tint(Palette.accent)
        .ignoresSafeArea()
        .containerBackground(Palette.canvas, for: .window)
        .task {
            await model.loadHistory()
            await model.watchTests()
        }
        .sheet(item: Binding(get: { model.testDraft }, set: { model.testDraft = $0 })) { TestEmailSheet(draft: $0) }
        .alert("MailSure", isPresented: Binding(get: { model.lastError != nil }, set: { if !$0 { model.lastError = nil } })) {
            Button("OK") { model.lastError = nil }
        } message: {
            Text(model.lastError ?? "")
        }
    }
}

struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { model.newCheck() } label: {
                HStack(spacing: 9) {
                    SymbolTile(symbol: "plus", color: Palette.accentFill, symbolColor: Palette.accent)
                    Text("New Check").font(Typeface.row)
                    Spacer(minLength: 4)
                    Text("⌘N").font(Typeface.caption).foregroundStyle(Palette.muted).accessibilityHidden(true)
                }
                .padding(.horizontal, 8)
                .frame(height: 36)
                .card(radius: Metrics.rowRadius)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("sidebar.newCheck")
            .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Screen.allCases) { screen in
                        SidebarRow(title: screen.title, symbol: screen.tileSymbol, color: screen.tileColor, count: count(for: screen),
                                   isSelected: model.screen == screen) { model.screen = screen }
                            .accessibilityIdentifier("sidebar.\(screen.rawValue)")
                    }
                    if !model.history.isEmpty {
                        SectionLabel("Recent").padding(.leading, 8).padding(.top, 18).padding(.bottom, 4)
                        ForEach(model.history.prefix(5)) { item in
                            RecentRow(result: item) { model.showInHistory(item) }
                        }
                    }
                }
                .padding(.bottom, 12)
            }
            .scrollIndicators(.never)

            ServerStatusCard()
        }
        .padding(.horizontal, Metrics.gap)
        .padding(.top, Metrics.trafficLightsInset)
        .padding(.bottom, Metrics.gap)
    }

    private func count(for screen: Screen) -> Int? {
        switch screen {
        case .check: nil
        case .bulk: model.bulkRows.isEmpty ? nil : model.bulkRows.count
        case .history: model.history.isEmpty ? nil : model.history.count
        }
    }
}

/// One of the last checks, with a dot in its verdict's color. Opens it in History.
private struct RecentRow: View {
    let result: VerificationResult
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Circle().fill(Palette.mark(for: result.verdict)).frame(width: 8, height: 8).frame(width: Metrics.tile)
                Text(result.email).font(Typeface.body).foregroundStyle(Palette.ink).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 28)
            .modifier(RowFill(isSelected: false, isHovered: isHovered, hovered: Palette.canvasHover))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("\(result.email): \(result.verdict.title)")
        .accessibilityLabel("\(result.email), \(result.verdict.title)")
        .accessibilityHint("Shows this check in History")
    }
}

/// The server's state at the bottom of the sidebar, with a way to set it up.
struct ServerStatusCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let ready = model.isServerReady
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                SymbolTile(symbol: ready ? "checkmark" : "bolt.fill", color: ready ? Palette.green : Palette.yellow)
                Text(ready ? "Server ready" : "No server").font(Typeface.row)
            }
            Text(detail)
                .font(Typeface.caption)
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(detail)
            if !ready {
                SettingsLink { Text("Set Up Server…") }
                    .buttonStyle(.flat)
                    .padding(.top, 4)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 16)
        .accessibilityElement(children: .contain)
    }

    private var detail: String {
        guard model.isServerReady else { return "Needed for mailbox checks." }
        if model.serverKind == .fly, let deployment = model.deployment { return "\(deployment.appName).fly.dev" }
        return model.server?.baseURL.host() ?? ""
    }
}
