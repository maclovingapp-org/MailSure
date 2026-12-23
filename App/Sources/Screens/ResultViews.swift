import AppKit
import MailSureCore
import SwiftUI

/// Every detail of one result, as label and value rows. Used by Check and both inspectors.
struct ResultDetails: View {
    let result: VerificationResult
    var showsAddress = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsAddress { DetailRow("Address", result.email, selectable: true) }
            if showsAddress, let suggestion = result.suggestion { DetailRow("Did you mean", suggestion, selectable: true) }
            if let test = result.testEmail {
                DetailRow("Test email", "Sent \(VerifyCard.when(test.sentAt)) from \(test.sender)", selectable: true)
                if let bounce = test.bounce, let answer = bounce.detail ?? bounce.code { DetailRow("Bounce message", answer, selectable: true) }
                if test.status == .verified || test.status == .bounced {
                    DetailRow("Before the test", ([test.priorVerdict.title + "."] + result.reasons.map(\.explanation)).joined(separator: " "))
                }
            }
            DetailRow("Disposable", yesNo(result.isDisposable))
            DetailRow("Role address", yesNo(result.isRoleAccount))
            DetailRow("Free provider", yesNo(result.isFreeProvider))
            DetailRow("Catch-all", result.isCatchAll.map(yesNo) ?? "Not tested")
            DetailRow("Mail servers", result.mxRecords.isEmpty ? "None found" : result.mxRecords.map(\.host).joined(separator: "\n"),
                      selectable: true)
            if let smtp = result.smtp {
                if let canConnect = smtp.canConnect { DetailRow("Server reached", yesNo(canConnect)) }
                if let method = smtp.method { DetailRow("Method", method) }
                if let error = smtp.error { DetailRow("Server message", error, selectable: true) }
            }
            DetailRow("Checked by", result.source == .server ? "Reacher server" : "This Mac")
            DetailRow("Checked", result.checkedAt.formatted(date: .abbreviated, time: .shortened))
            DetailRow("Took", result.duration < 1 ? "Under a second" : "\(Int(result.duration.rounded())) s")
        }
    }

    private func yesNo(_ value: Bool) -> String { value ? "Yes" : "No" }
}

struct DetailRow: View {
    let label: String
    let value: String
    var selectable = false

    init(_ label: String, _ value: String, selectable: Bool = false) {
        self.label = label
        self.value = value
        self.selectable = selectable
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Hairline()
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    labelText.frame(width: 112, alignment: .leading)
                    valueText.frame(maxWidth: .infinity, alignment: .leading)
                }
                VStack(alignment: .leading, spacing: 3) {
                    labelText
                    valueText
                }
            }
            .padding(.vertical, 8)
        }
        .accessibilityElement(children: .combine)
    }

    private var labelText: some View {
        Text(label).font(Typeface.body).foregroundStyle(Palette.muted)
    }

    @ViewBuilder private var valueText: some View {
        let text = Text(value).font(Typeface.body).foregroundStyle(Palette.ink)
        if selectable {
            text.textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        } else {
            text.fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The top of a result: the address, its verdict and facts, and every reason.
struct ResultHeadline: View {
    let result: VerificationResult
    var compact = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if !compact { AddressMark(address: result.email, verdict: result.verdict) }
            VStack(alignment: .leading, spacing: 8) {
                Text(result.email)
                    .font(compact ? Typeface.strong : Typeface.hero)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                ChipFlow {
                    VerdictBadge(verdict: result.verdict)
                    switch result.testEmail?.status {
                    case .verified: TagChip(text: "Verified by test email")
                    case .bounced: TagChip(text: "Test email bounced")
                    case .waiting: TagChip(text: "Test email sent")
                    case .inconclusive, nil: EmptyView()
                    }
                    if result.isCatchAll == true { TagChip(text: "Catch-all") }
                    if result.isRoleAccount { TagChip(text: "Role") }
                    if result.isDisposable { TagChip(text: "Disposable") }
                }
                ForEach(explanations, id: \.self) { text in
                    Text(text).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// How the test email ended, once it has; the reasons otherwise.
    private var explanations: [String] {
        result.testEmail?.summary.map { [$0] } ?? result.reasons.map(\.explanation)
    }
}

/// "What this means": a plain explanation of each reason and what to do about it, on the verdict's pastel.
struct ReasonGuideView: View {
    let result: VerificationResult

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What this means").font(Typeface.strong).foregroundStyle(Palette.color(for: result.verdict))
                .accessibilityAddTraits(.isHeader)
            ForEach(guides, id: \.self) { guide in
                VStack(alignment: .leading, spacing: 5) {
                    Text(guide.meaning)
                    if let advice = guide.advice {
                        Text("\(Text("What to do:").font(Typeface.strong)) \(advice)")
                    }
                }
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.fill(for: result.verdict), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var guides: [ReasonGuide] {
        let domain = result.domain ?? ""
        let reasons = result.reasons.map { $0.guide(domain: domain) }
        guard let test = result.testEmail, let guide = test.guide(domain: domain) else { return reasons }
        // After a test that settled nothing, the first reasons still hold.
        return test.status == .inconclusive ? [guide] + reasons : [guide]
    }
}

/// Copies an address and says so for a moment.
struct CopyButton: View {
    let text: String
    @State private var copied = false

    var body: some View {
        Button(copied ? "Copied" : "Copy Address") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = true
        }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }
}

/// One address in a Bulk or History list: verdict mark, address and main reason, then the verdict and date.
struct ResultRow: View {
    let address: String
    let result: VerificationResult?
    var pendingText = "Not checked"
    var showsDate = false
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 11) {
            VerdictMark(verdict: result?.verdict)
            VStack(alignment: .leading, spacing: 2) {
                Text(address).font(Typeface.row).lineLimit(1).truncationMode(.middle)
                Text(result?.summary ?? pendingText).font(Typeface.caption).foregroundStyle(Palette.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
            if let result {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(result.verdict.title).font(Typeface.label).foregroundStyle(Palette.color(for: result.verdict))
                    if showsDate {
                        Text(Self.shortDate(result.checkedAt)).font(Typeface.caption).monospacedDigit()
                            .foregroundStyle(Palette.muted)
                    }
                }
                .lineLimit(1)
                .fixedSize()
            }
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .modifier(RowFill(isSelected: isSelected, isHovered: isHovered))
        .onHover { isHovered = $0 }
        .background(PlainListSelection().accessibilityHidden(true))
        .accessibilityElement(children: .combine)
    }

    /// The time for today's checks, the date for older ones. The inspector shows both.
    static func shortDate(_ date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(date: .numeric, time: .omitted)
    }
}

extension View {
    /// The shared look of the two address lists.
    func resultList() -> some View {
        listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 1)
            .padding(.vertical, 7)
    }

    func resultListRow() -> some View {
        listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 1, leading: 0, bottom: 1, trailing: 0))
    }
}

/// Verdict counts that also filter the list.
struct VerdictFilterBar<Trailing: View>: View {
    let total: Int
    let results: [VerificationResult]
    @Binding var selection: Verdict?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 4) {
            tab(nil, title: "All", count: total)
            ForEach(Verdict.allCases, id: \.self) { verdict in
                tab(verdict, title: verdict.title, count: results.count { $0.verdict == verdict })
            }
            Spacer(minLength: 4)
            trailing
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Filter by verdict")
    }

    private func tab(_ verdict: Verdict?, title: String, count: Int) -> some View {
        let isSelected = selection == verdict
        return Button { selection = isSelected ? nil : verdict } label: {
            HStack(spacing: 5) {
                if let verdict {
                    SymbolTile(symbol: Palette.symbol(for: verdict), color: Palette.mark(for: verdict), size: 14)
                }
                Text(title)
                Text(count, format: .number).monospacedDigit().foregroundStyle(Palette.muted)
            }
            .font(Typeface.label)
            .foregroundStyle(isSelected ? Palette.ink : Palette.muted)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 11)
            .frame(height: Metrics.controlHeight)
            .background(isSelected ? Palette.surface : .clear, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(count)")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

/// The side panel for a selected result in Bulk and History.
struct ResultInspector: View {
    let result: VerificationResult?
    var pendingInput: String?
    var selectionCount = 0

    var body: some View {
        Group {
            if let result {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ResultHeadline(result: result, compact: true)
                        VerifyCard(result: result)
                        ReasonGuideView(result: result)
                        CopyButton(text: result.email).buttonStyle(.flat)
                        VStack(alignment: .leading, spacing: 6) {
                            SectionLabel("Details")
                            ResultDetails(result: result, showsAddress: false)
                        }
                    }
                    .padding(Metrics.gutter)
                }
                .id(result.id)
            } else {
                EmptyState(symbol: emptySymbol, title: emptyTitle, message: emptyMessage)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .frame(width: Metrics.inspectorWidth)
        .card()
    }

    private var emptySymbol: String {
        pendingInput != nil ? "hourglass" : selectionCount > 1 ? "square.stack.fill" : "cursorarrow"
    }

    private var emptyTitle: String {
        pendingInput != nil ? "Not checked yet" : selectionCount > 1 ? "\(selectionCount.formatted()) selected" : "No selection"
    }

    private var emptyMessage: String {
        pendingInput ?? (selectionCount > 1 ? "Select one address to see its details." : "Select an address to see its details.")
    }
}

/// A calm empty state centered in its region.
struct EmptyState<Actions: View>: View {
    let symbol: String
    let title: String
    let message: String
    var color = Palette.gray
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 12) {
            SymbolTile(symbol: symbol, color: color, size: 48)
            Text(title).font(Typeface.title)
            Text(message)
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 440)
            actions.padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension EmptyState where Actions == EmptyView {
    init(symbol: String, title: String, message: String, color: Color = Palette.gray) {
        self.init(symbol: symbol, title: title, message: message, color: color) { EmptyView() }
    }
}
