import MailSureCore
import SwiftUI

/// "Verify this address" on a Risky or Unknown result: check again, then one test email, then wait for a bounce.
struct VerifyCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    let result: VerificationResult

    private var test: TestEmail? { result.testEmail }

    static func isShown(for result: VerificationResult) -> Bool {
        result.canBeVerified || result.testEmail?.status == .waiting
    }

    var body: some View {
        if Self.isShown(for: result) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    if isBusy { ProgressView().controlSize(.small).accessibilityHidden(true) }
                    Text(title).font(Typeface.strong).accessibilityAddTraits(.isHeader)
                }
                Text(message).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                if let problem {
                    Text(problem).foregroundStyle(Palette.color(for: .undeliverable)).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ChipFlow { actions }.buttonStyle(.flatRaised)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.accentFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("verify.card")
        }
    }

    private var step: VerifyStep? { model.verifySteps[result.id] }
    private var isWaiting: Bool { test?.status == .waiting }
    private var isBusy: Bool { if case .rechecking = step { true } else { false } }
    private var problem: String? { isWaiting ? model.mailboxProblem : nil }

    private var title: String {
        if let test, isWaiting { return test.isDelayed ? "The test email is delayed" : "No bounce so far" }
        switch step {
        case .rechecking(let attempt, let total): return total > 1 ? "Checking again (\(attempt) of \(total))" : "Checking again"
        case .needsTest: return "Still \(result.verdict.title.lowercased())"
        case nil: return "Verify this address"
        }
    }

    private var message: String {
        if let test, isWaiting {
            let sent = "Sent from \(test.sender) \(Self.when(test.sentAt))."
            return test.isDelayed
                ? "\(sent) The receiving server postponed it, and your mail server keeps trying. MailSure waits for the final answer for up to three days."
                : "\(sent) If nothing comes back, the address counts as verified \(Self.when(test.verifiedAt)). MailSure looks while it’s open and catches up when you open it again."
        }
        switch step {
        case .rechecking: return "Nothing is sent to the address yet. A slow mail server can take a minute or two."
        case .needsTest:
            return model.mailbox == nil
                ? "A check can’t settle this one, but a real email can. Connect your own mailbox, and MailSure can send one short test email and watch for a bounce."
                : "A check can’t settle this one, but a real email can. MailSure sends one short test email from your mailbox and watches for a bounce."
        case nil: return "MailSure checks again first. If the answer is still unclear, it can send one short test email and see whether it bounces."
        }
    }

    @ViewBuilder private var actions: some View {
        if isWaiting {
            Button(model.isLooking ? "Looking…" : "Look for a Bounce Now") { Task { await model.lookForBounces(only: result) } }
                .disabled(model.isLooking)
            if model.mailboxProblem != nil { mailboxButton("Open Settings…") }
        } else {
            switch step {
            case .rechecking: Button("Skip to Test Email") { model.skipRecheck(result) }
            case .needsTest:
                if model.mailbox == nil { mailboxButton("Connect Mailbox…") } else {
                    Button("Send Test Email…") { model.writeTest(to: result) }.accessibilityIdentifier("verify.send")
                }
            case nil: Button("Verify Address") { model.verifyAddress(result) }.accessibilityIdentifier("verify.start")
            }
        }
    }

    private func mailboxButton(_ title: String) -> some View {
        Button(title) {
            model.requestedSettings = .mailbox
            openSettings()
        }
    }

    /// "at 3:41 PM" today, "on 18 Dec at 3:41 PM" otherwise.
    static func when(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDateInToday(date) ? "at \(time)" : "on \(date.formatted(.dateTime.day().month())) at \(time)"
    }
}

/// Shows the whole email before it goes out.
struct TestEmailSheet: View {
    @Environment(AppModel.self) private var model
    @State var draft: TestDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Send a Test Email").font(Typeface.title).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 10) {
                row("To") { Text(draft.result.email).textSelection(.enabled) }
                row("From") { Text(model.mailbox?.address ?? "No mailbox connected") }
                row("Subject") { TextField("Subject", text: $draft.subject).labelsHidden().flatField() }
                MessageEditor(text: $draft.message).frame(height: 130)
            }
            Text("This is a real email, and the person will see it. Only send it to someone you have a reason to write to.")
                .font(Typeface.caption).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            if let problem = model.testProblem {
                Text(problem).foregroundStyle(Palette.color(for: .undeliverable)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                if model.isSendingTest {
                    ProgressView().controlSize(.small)
                    Text("Sending…").foregroundStyle(Palette.muted)
                }
                Spacer()
                Button("Cancel") { model.testDraft = nil }.keyboardShortcut(.cancelAction).disabled(model.isSendingTest)
                Button("Send") { model.sendTest(draft) }
                    .buttonStyle(.flatPrimary)
                    .keyboardShortcut(.return, modifiers: .command)
                    .help("Send the test email (⌘Return)")
                    .disabled(model.isSendingTest || isEmpty)
                    .accessibilityIdentifier("verify.sheet.send")
            }
        }
        .padding(20)
        .frame(width: 480)
        .background(Palette.surface)
        .font(Typeface.body)
        .foregroundStyle(Palette.ink)
        .tint(Palette.accent)
        .buttonStyle(.flat)
        .interactiveDismissDisabled(model.isSendingTest)
    }

    private var isEmpty: Bool {
        draft.subject.trimmingCharacters(in: .whitespaces).isEmpty || draft.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func row<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label).foregroundStyle(Palette.muted).frame(width: 60, alignment: .leading)
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A multi-line text field in the app's field style.
struct MessageEditor: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        TextEditor(text: $text)
            .font(Typeface.body)
            .scrollContentBackground(.hidden)
            .focused($isFocused)
            .padding(.vertical, 8)
            .modifier(FieldChrome(isFocused: isFocused))
            .accessibilityLabel("Message")
    }
}

/// Lays chips out in lines, starting a new one when the width runs out.
struct ChipFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(width: proposal.width ?? .infinity, subviews)
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(width: bounds.width, subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .unspecified)
        }
    }

    private func frames(width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        var point = CGPoint.zero, lineHeight: CGFloat = 0
        return subviews.map { subview in
            let size = subview.sizeThatFits(.unspecified)
            if point.x > 0, point.x + size.width > width + 0.5 {
                point = CGPoint(x: 0, y: point.y + lineHeight + spacing)
                lineHeight = 0
            }
            defer {
                point.x += size.width + spacing
                lineHeight = max(lineHeight, size.height)
            }
            return CGRect(origin: point, size: size)
        }
    }
}
