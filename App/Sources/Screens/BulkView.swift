import MailSureCore
import SwiftUI

struct BulkView: View {
    @Environment(AppModel.self) private var model
    @State private var isDropTarget = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: Metrics.gap) {
            ScreenHeader(
                screen: .bulk, badge: model.bulkRows.isEmpty ? nil : "\(model.bulkDone.formatted())/\(model.bulkRows.count.formatted())",
                badgeLabel: "\(model.bulkDone.formatted()) of \(model.bulkRows.count.formatted()) checked",
                progress: Double(model.bulkDone) / Double(max(model.bulkRows.count, 1))
            ) {
                if !model.bulkRows.isEmpty {
                    Button("Import CSV…") { model.importCSV() }.buttonStyle(.flat)
                    ToolPill {
                        IconButton(title: "Paste addresses", symbol: "doc.on.clipboard.fill", tint: Palette.pink) { model.pasteBulk() }
                        IconButton(title: "Export results as CSV", symbol: "square.and.arrow.up.fill", tint: Palette.blue) { model.exportBulk() }
                            .disabled(model.bulkDone == 0)
                        IconButton(title: "Clear list", symbol: "trash.fill") { model.clearBulk() }
                    }
                    Button {
                        model.isBulkRunning ? model.stopBulk() : model.startBulk()
                    } label: {
                        TileLabel(title: model.isBulkRunning ? "Stop" : "Start", symbol: model.isBulkRunning ? "stop.fill" : "play.fill")
                    }
                    .buttonStyle(.flatPrimary)
                    .disabled(!model.isBulkRunning && model.bulkDone == model.bulkRows.count)
                    .accessibilityIdentifier("bulk.start")
                }
            }

            if model.bulkRows.isEmpty {
                EmptyState(
                    symbol: "list.bullet", title: "Check a list",
                    message:
                        "Drop a CSV file here, import one, or paste addresses. MailSure finds the email column, removes duplicates and checks a few at a time.",
                    color: Palette.yellow
                ) {
                    HStack(spacing: 8) {
                        Button("Import CSV…") { model.importCSV() }.buttonStyle(.flatPrimary)
                        Button("Paste Addresses") { model.pasteBulk() }.buttonStyle(.flat)
                    }
                }
                .card()
            } else {
                VerdictFilterBar(
                    total: model.bulkRows.count, results: model.bulkRows.compactMap(\.result),
                    selection: $model.bulkFilter
                ) {}
                HStack(spacing: Metrics.gap) {
                    Group {
                        if filtered.isEmpty {
                            EmptyState(
                                symbol: "line.3.horizontal.decrease", title: "None yet",
                                message: "No checked address is \(model.bulkFilter?.title.lowercased() ?? "here") so far.")
                        } else {
                            list
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .card()
                    ResultInspector(result: selectedResult, pendingInput: selectedPending, selectionCount: model.bulkSelection.count)
                }
            }
        }
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).strokeBorder(
                    Palette.accentSolid, style: StrokeStyle(lineWidth: 2, dash: [6, 4])
                )
                .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            // Dropping never interrupts a run.
            guard !model.isBulkRunning, let url = urls.first(where: \.isFileURL) else { return false }
            model.importFile(url)
            return true
        } isTargeted: {
            isDropTarget = $0 && !model.isBulkRunning
        }
    }

    private var list: some View {
        @Bindable var model = model
        return List(filtered, selection: $model.bulkSelection) { row in
            ResultRow(
                address: row.result?.email ?? row.input, result: row.result,
                pendingText: model.isBulkRunning ? "Waiting" : "Not checked",
                isSelected: model.bulkSelection.contains(row.id)
            )
            .resultListRow()
        }
        .resultList()
        .accessibilityIdentifier("bulk.table")
    }

    private var filtered: [BulkRow] {
        guard let filter = model.bulkFilter else { return model.bulkRows }
        return model.bulkRows.filter { $0.result?.verdict == filter }
    }

    private var selectedRow: BulkRow? {
        guard model.bulkSelection.count == 1, let id = model.bulkSelection.first else { return nil }
        return model.bulkRows.first { $0.id == id }
    }

    private var selectedResult: VerificationResult? { selectedRow?.result }
    private var selectedPending: String? { selectedRow?.result == nil ? selectedRow?.input : nil }
}
