import AppKit
import MailSureCore
import SwiftUI

struct Hairline: View {
    var body: some View {
        Rectangle().fill(Palette.hairline).frame(height: 1).accessibilityHidden(true)
    }
}

extension View {
    /// A white rounded card on the gray window. Clips what scrolls inside it.
    func card(_ color: Color = Palette.surface, radius: CGFloat = Metrics.cardRadius) -> some View {
        background(color).clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// A symbol in a filled rounded square, the app's icon shape.
struct SymbolTile: View {
    let symbol: String
    let color: Color
    var symbolColor = Color.white
    var size = Metrics.tile

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.52, weight: .bold))
            .foregroundStyle(symbolColor)
            .frame(width: size, height: size)
            .background(color, in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
            .accessibilityHidden(true)
    }
}

extension Screen {
    var tileSymbol: String {
        switch self {
        case .check: "at"
        case .bulk: "list.bullet"
        case .history: "clock.fill"
        }
    }

    var tileColor: Color {
        switch self {
        case .check: Palette.accentSolid
        case .bulk: Palette.yellow
        case .history: Palette.pink
        }
    }
}

/// The card at the top of each screen: its tile and name, an optional count, then its actions.
struct ScreenHeader<Actions: View>: View {
    let screen: Screen
    var badge: String?
    var badgeLabel: String?
    /// Draws a ring beside the count.
    var progress: Double?
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 10) {
                SymbolTile(symbol: screen.tileSymbol, color: screen.tileColor, size: 24)
                Text(screen.title).font(Typeface.title).foregroundStyle(Palette.ink)
                if let badge {
                    HStack(spacing: 6) {
                        if let progress { ProgressRing(value: progress) }
                        Text(badge).font(Typeface.label).monospacedDigit().foregroundStyle(Palette.muted)
                    }
                    .padding(.horizontal, progress == nil ? 8 : 0)
                    .frame(height: 22)
                    .background(progress == nil ? Palette.fill : .clear, in: .capsule)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(badgeLabel ?? badge)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            actions
        }
        .padding(.leading, Metrics.gutter)
        .padding(.trailing, 13)
        .frame(height: Metrics.headerHeight)
        .card()
    }
}

/// One sidebar row. Shared by the main sidebar and the Settings categories.
struct SidebarRow: View {
    let title: String
    let symbol: String
    let color: Color
    var count: Int?
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                SymbolTile(symbol: symbol, color: isSelected ? color : Palette.gray)
                Text(title)
                    .font(Typeface.row)
                    .foregroundStyle(isSelected ? Palette.ink : Palette.muted)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let count, count > 0 {
                    Text(count, format: .number).font(Typeface.caption).monospacedDigit().foregroundStyle(Palette.muted)
                }
            }
            .padding(.horizontal, 8)
            .frame(minHeight: Metrics.rowHeight)
            .modifier(RowFill(isSelected: isSelected, isHovered: isHovered, selected: Palette.surface, hovered: Palette.canvasHover))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

struct RowFill: ViewModifier {
    let isSelected: Bool
    let isHovered: Bool
    var selected = Palette.accentFill
    var hovered = Palette.hover

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous)
        content
            .background(isSelected ? selected : isHovered ? hovered : .clear, in: shape)
            .contentShape(shape)
    }
}

/// A small heading over a group of rows.
struct SectionLabel: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title).font(Typeface.label).foregroundStyle(Palette.muted)
            .accessibilityAddTraits(.isHeader)
    }
}

/// An address's initials on a pastel tile in its verdict's colors.
struct AddressMark: View {
    let address: String
    var verdict: Verdict?
    var size: CGFloat = 44

    var body: some View {
        Text(Self.initials(address))
            .font(.system(size: size * 0.36, weight: .semibold))
            .foregroundStyle(verdict.map(Palette.color(for:)) ?? Palette.muted)
            .frame(width: size, height: size)
            .background(verdict.map(Palette.fill(for:)) ?? Palette.fill, in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
            .accessibilityHidden(true)
    }

    /// Two letters for "jonas.berg@…" (JB), the first two for a single word (IN).
    static func initials(_ address: String) -> String {
        let local = address.split(separator: "@").first.map(String.init) ?? address
        let words = local.split { !$0.isLetter && !$0.isNumber }
        if words.count > 1 { return words.prefix(2).compactMap(\.first).map(String.init).joined().uppercased() }
        return words.first.map { String($0.prefix(2)).uppercased() } ?? "@"
    }
}

/// A verdict as a checkbox-like square: filled with its symbol, or an empty outline before the check.
struct VerdictMark: View {
    let verdict: Verdict?

    var body: some View {
        if let verdict {
            SymbolTile(symbol: Palette.symbol(for: verdict), color: Palette.mark(for: verdict))
        } else {
            RoundedRectangle(cornerRadius: Metrics.tile * 0.32, style: .continuous)
                .strokeBorder(Palette.faint.opacity(0.6), lineWidth: 2)
                .frame(width: Metrics.tile, height: Metrics.tile)
                .accessibilityHidden(true)
        }
    }
}

/// A verdict chip: symbol and word, so color is never the only signal.
struct VerdictBadge: View {
    let verdict: Verdict

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: Palette.symbol(for: verdict)).font(.system(size: 9, weight: .heavy))
            Text(verdict.title).font(Typeface.label)
        }
        .foregroundStyle(Palette.color(for: verdict))
        .padding(.horizontal, 9)
        .frame(height: 22)
        .background(Palette.fill(for: verdict), in: .capsule)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Verdict: \(verdict.title)")
    }
}

/// A neutral chip for a fact about an address, such as "Catch-all".
struct TagChip: View {
    let text: String

    var body: some View {
        Text(text).font(Typeface.label).foregroundStyle(Palette.muted)
            .padding(.horizontal, 9)
            .frame(height: 22)
            .background(Palette.fill, in: .capsule)
            .fixedSize()
    }
}

/// Turns off the table's own selection highlight behind a `List`, whose rows draw theirs.
struct PlainListSelection: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Finder() }
    func updateNSView(_ view: NSView, context: Context) { (view as? Finder)?.apply() }

    private final class Finder: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        override func layout() {
            super.layout()
            apply()
        }

        func apply() {
            var view: NSView? = self
            while let current = view, !(current is NSTableView) { view = current.superview }
            guard let table = view as? NSTableView, table.selectionHighlightStyle != .none else { return }
            table.selectionHighlightStyle = .none
        }
    }
}
