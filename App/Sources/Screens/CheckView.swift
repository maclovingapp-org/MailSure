import MailSureCore
import SwiftUI

struct CheckView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var fieldFocused: Bool

    var body: some View {
        @Bindable var model = model
        VStack(spacing: Metrics.gap) {
            ScreenHeader(screen: .check) {}
            HStack(spacing: 10) {
                Image(systemName: "envelope.fill").font(.system(size: 15)).foregroundStyle(Palette.faint).accessibilityHidden(true)
                TextField("Email address", text: $model.checkInput,
                          prompt: Text(verbatim: "name@example.com").foregroundStyle(Palette.muted))
                    .textFieldStyle(.plain)
                    .font(Typeface.field)
                    .focused($fieldFocused)
                    .onSubmit { model.runCheck() }
                    .accessibilityLabel("Email address")
                    .accessibilityIdentifier("check.field")
                Button { model.runCheck() } label: { TileLabel(title: "Check", symbol: "checkmark") }
                    .buttonStyle(FlatButtonStyle(kind: .primary, height: Metrics.fieldHeight))
                    .disabled(model.checkInput.trimmingCharacters(in: .whitespaces).isEmpty || model.isChecking)
                    .accessibilityIdentifier("check.button")
            }
            .padding(.leading, Metrics.gutter)
            .padding(.trailing, 10)
            .frame(height: Metrics.headerHeight)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .overlay {
                if fieldFocused {
                    RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).strokeBorder(Palette.accentSolid, lineWidth: 2)
                }
            }

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .card()
        }
        .onAppear { fieldFocused = true }
        .onChange(of: model.newCheckRequested) { fieldFocused = true }
    }

    @ViewBuilder private var content: some View {
        if model.isChecking {
            VStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Checking \(model.checkInput.trimmingCharacters(in: .whitespaces))…").font(Typeface.strong)
                Text("A sleeping server takes a few seconds to wake up.")
                    .font(Typeface.caption).foregroundStyle(Palette.muted)
            }
            .padding(Metrics.gutter)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let result = model.checkResult {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ResultHeadline(result: result)
                    if let suggestion = result.suggestion {
                        HStack(spacing: 10) {
                            Text("Did you mean \(Text(suggestion).foregroundStyle(Palette.accent).underline())?")
                            Button("Check It") { model.useSuggestion() }.buttonStyle(.flat)
                        }
                    }
                    if result.reasons.contains(.serverNotSetUp) {
                        SettingsLink { Text("Set Up Server…") }.buttonStyle(.flat)
                    }
                    VerifyCard(result: result)
                    ReasonGuideView(result: result)
                    HStack(spacing: 8) {
                        Button("Check Again") { model.checkAgain(result) }
                        CopyButton(text: result.email)
                    }
                    .buttonStyle(.flat)
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("Details")
                        ResultDetails(result: result, showsAddress: false)
                    }
                }
                .padding(Metrics.gutter)
                .frame(maxWidth: 720, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if !model.isServerReady {
            EmptyState(symbol: "bolt.fill", title: "Set up your Reacher server",
                       message: "MailSure checks mailboxes with Reacher, running in your own Fly.io account. Paste a Fly.io token in Settings and MailSure starts it for you. Syntax and typo checks work without it.", color: Palette.yellow) {
                SettingsLink { Text("Open Settings…") }.buttonStyle(.flatPrimary)
            }
        } else {
            EmptyState(symbol: "at", title: "Check an address",
                       message: "Type an email address above and press Return. Checking sends nothing to it.", color: Palette.accentSolid)
        }
    }
}
