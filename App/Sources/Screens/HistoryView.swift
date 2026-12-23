import AppKit
import MailSureCore
import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var searchFocused: Bool

    var body: some View {
        @Bindable var model = model
        VStack(spacing: Metrics.gap) {
            ScreenHeader(screen: .history, badge: model.history.isEmpty ? nil : model.history.count.formatted(),
                         badgeLabel: model.history.count == 1 ? "1 saved check" : "\(model.history.count.formatted()) saved checks") {
                if !model.history.isEmpty {
                    SearchField(text: $model.historySearch, prompt: "Search history", focus: $searchFocused)
                        .frame(minWidth: 150, maxWidth: 240)
                    ToolPill {
                        IconButton(title: "Check selected again", symbol: "arrow.clockwise", tint: Palette.accentSolid) { model.recheck(selectedItems) }
                            .disabled(selectedItems.isEmpty)
                        IconButton(title: selectedItems.isEmpty ? "Export as CSV" : "Export selected as CSV",
                                   symbol: "square.and.arrow.up.fill", tint: Palette.blue) {
                            model.exportHistory(selectedItems.isEmpty ? filtered : selectedItems)
                        }
                        .disabled(filtered.isEmpty)
                        IconButton(title: "Delete selected", symbol: "trash.fill", tint: Palette.red) { model.deleteHistory(model.historySelection) }
                            .disabled(model.historySelection.isEmpty)
                    }
                }
            }

            if model.history.isEmpty {
                EmptyState(symbol: "clock.fill", title: "No checks yet",
                           message: "Addresses you check appear here, so you can look them up, export them or check them again.", color: Palette.pink) {
                    Button("New Check") { model.newCheck() }.buttonStyle(.flatPrimary)
                }
                .card()
            } else {
                VerdictFilterBar(total: matching.count, results: matching, selection: $model.historyFilter) {
                    Button("Clear…") { model.clearHistory() }
                        .buttonStyle(.flatRaised)
                        .help("Clear all history")
                        .accessibilityLabel("Clear History…")
                }
                HStack(spacing: Metrics.gap) {
                    Group {
                        if filtered.isEmpty {
                            EmptyState(symbol: "magnifyingglass", title: "No matches", message: noMatchMessage) {
                                Button("Show All") { model.historySearch = ""; model.historyFilter = nil }.buttonStyle(.flat)
                            }
                        } else {
                            list
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .card()
                    ResultInspector(result: selectedSingle, selectionCount: selectedItems.count)
                }
            }
        }
        // `initial` covers Find pressed on another screen; resetting keeps later visits from taking the focus.
        .onChange(of: model.findRequested, initial: true) {
            guard model.findRequested > 0 else { return }
            model.findRequested = 0
            searchFocused = true
        }
    }

    private var list: some View {
        @Bindable var model = model
        return ScrollViewReader { proxy in
            List(filtered, selection: $model.historySelection) { item in
                ResultRow(address: item.email, result: item, showsDate: true, isSelected: model.historySelection.contains(item.id))
                    .resultListRow()
            }
            .resultList()
            .contextMenu(forSelectionType: VerificationResult.ID.self) { ids in
                if !ids.isEmpty {
                    Button("Check Again") { model.recheck(model.history.filter { ids.contains($0.id) }) }
                    Button("Copy Address") {
                        let text = model.history.filter { ids.contains($0.id) }.map(\.email).joined(separator: "\n")
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    }
                    Divider()
                    Button("Delete", role: .destructive) { model.deleteHistory(ids) }
                }
            }
            .onDeleteCommand { model.deleteHistory(model.historySelection) }
            .onAppear { if let id = model.historySelection.first { proxy.scrollTo(id) } }
            .accessibilityIdentifier("history.table")
        }
    }

    /// History matching the search, before the verdict filter, so every tab can show its own count.
    private var matching: [VerificationResult] {
        let query = model.historySearch.trimmingCharacters(in: .whitespaces).lowercased()
        return query.isEmpty ? model.history : model.history.filter { $0.email.lowercased().contains(query) }
    }

    private var filtered: [VerificationResult] {
        guard let filter = model.historyFilter else { return matching }
        return matching.filter { $0.verdict == filter }
    }

    private var noMatchMessage: String {
        let query = model.historySearch.trimmingCharacters(in: .whitespaces)
        if let filter = model.historyFilter {
            return query.isEmpty ? "Nothing in History is \(filter.title.lowercased())."
                : "Nothing \(filter.title.lowercased()) in History matches “\(query)”."
        }
        return "Nothing in History matches “\(query)”."
    }

    private var selectedItems: [VerificationResult] {
        model.history.filter { model.historySelection.contains($0.id) }
    }

    private var selectedSingle: VerificationResult? {
        selectedItems.count == 1 ? selectedItems.first : nil
    }
}
