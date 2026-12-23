import SwiftUI

/// The app's push button: a soft capsule, or solid indigo for a screen's one main action.
struct FlatButtonStyle: ButtonStyle {
    /// `raised` is for buttons that sit on the window instead of in a card.
    enum Kind { case standard, raised, primary, destructive }
    var kind: Kind = .standard
    var height = Metrics.controlHeight

    func makeBody(configuration: Configuration) -> some View {
        FlatButtonBody(configuration: configuration, kind: kind, height: height)
    }
}

private struct FlatButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: FlatButtonStyle.Kind
    let height: CGFloat
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(kind == .primary ? Typeface.strong : Typeface.label)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(foreground)
            .padding(.horizontal, kind == .primary ? 14 : 13)
            .frame(minHeight: height)
            .background(background, in: .capsule)
            .shadow(color: kind == .primary && isEnabled ? Palette.accentSolid.opacity(0.28) : .clear, radius: 6, y: 3)
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
            .contentShape(.capsule)
            .onHover { isHovered = $0 }
    }

    private var foreground: Color {
        switch kind {
        case .standard, .raised: Palette.ink
        case .primary: .white
        case .destructive: Palette.color(for: .undeliverable)
        }
    }

    private var background: Color {
        let hovered = isHovered && isEnabled
        return switch kind {
        case .standard: hovered ? Palette.hairline : Palette.fill
        case .raised: hovered ? Palette.hover : Palette.surface
        case .primary: Palette.accentSolid.opacity(hovered ? 0.9 : 1)
        case .destructive: Palette.fill(for: .undeliverable).opacity(hovered ? 0.8 : 1)
        }
    }
}

extension ButtonStyle where Self == FlatButtonStyle {
    static var flat: FlatButtonStyle { FlatButtonStyle() }
    static var flatRaised: FlatButtonStyle { FlatButtonStyle(kind: .raised) }
    static var flatPrimary: FlatButtonStyle { FlatButtonStyle(kind: .primary) }
    static var flatDestructive: FlatButtonStyle { FlatButtonStyle(kind: .destructive) }
}

/// The main button's label: a white rounded square holding the symbol, then the title.
struct TileLabel: View {
    let title: String
    let symbol: String

    var body: some View {
        HStack(spacing: 7) {
            SymbolTile(symbol: symbol, color: .white, symbolColor: Palette.accentSolid, size: 16)
            Text(title)
        }
    }
}

/// An icon-only button with its tooltip and accessibility label. Goes inside a `ToolPill`.
struct IconButton: View {
    let title: String
    let symbol: String
    var tint = Palette.muted
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isEnabled ? tint : Palette.faint)
                .opacity(isEnabled ? 1 : 0.6)
                .frame(width: 36, height: Metrics.controlHeight)
                .background(isHovered && isEnabled ? Palette.hairline : .clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(title)
        .accessibilityLabel(title)
    }
}

/// Related icon buttons joined in one capsule, with a thin line between them.
struct ToolPill<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 0) {
            Group(subviews: content) { subviews in
                ForEach(subviews.indices, id: \.self) { index in
                    if index > 0 {
                        Rectangle().fill(Palette.hairline).frame(width: 1, height: 14).accessibilityHidden(true)
                    }
                    subviews[index]
                }
            }
        }
        .background(Palette.fill)
        .clipShape(.capsule)
        .fixedSize()
    }
}

/// A run's progress as a small ring.
struct ProgressRing: View {
    let value: Double

    var body: some View {
        ZStack {
            Circle().stroke(Palette.hairline, lineWidth: 3)
            Circle().trim(from: 0, to: value)
                .stroke(Palette.green, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(1.5)
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
    }
}

/// A soft field with an indigo ring while it has the keyboard.
struct FlatField: ViewModifier {
    var height: CGFloat = Metrics.controlHeight
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(Typeface.body)
            .foregroundStyle(Palette.ink)
            .focused($isFocused)
            .modifier(FieldChrome(isFocused: isFocused, height: height))
    }
}

struct FieldChrome: ViewModifier {
    let isFocused: Bool
    /// White instead of gray, for a field on the window.
    var isRaised = false
    var height: CGFloat = Metrics.controlHeight

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.fieldRadius, style: .continuous)
        content
            .padding(.horizontal, 11)
            .frame(minHeight: height)
            .background(isRaised ? Palette.surface : Palette.fill, in: shape)
            .overlay { if isFocused { shape.strokeBorder(Palette.accentSolid, lineWidth: 2) } }
    }
}

extension View {
    func flatField() -> some View { modifier(FlatField()) }
}

struct SearchField: View {
    @Binding var text: String
    var prompt: String
    var focus: FocusState<Bool>.Binding
    var isRaised = false
    var onSubmit: () -> Void = {}

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.faint).accessibilityHidden(true)
            TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(Palette.muted))
                .textFieldStyle(.plain)
                .font(Typeface.body)
                .focused(focus)
                .onSubmit(onSubmit)
                .onExitCommand { text = "" }
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.muted)
                        .frame(width: 16, height: 16).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Clear search")
                .accessibilityLabel("Clear search")
            }
        }
        .modifier(FieldChrome(isFocused: focus.wrappedValue, isRaised: isRaised))
    }
}

/// A one-of-many choice drawn as joined segments.
struct SegmentBar<Value: Hashable>: View {
    let title: String
    let options: [(value: Value, label: String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let isSelected = selection == option.value
                Button { selection = option.value } label: {
                    Text(option.label)
                        .font(Typeface.label)
                        .foregroundStyle(isSelected ? Palette.ink : Palette.muted)
                        .padding(.horizontal, 14)
                        .frame(height: Metrics.controlHeight - 2)
                        .background(isSelected ? Palette.segment : .clear, in: .capsule)
                        .shadow(color: .black.opacity(isSelected ? 0.06 : 0), radius: 2, y: 1)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
        .padding(2)
        .background(Palette.canvasHover, in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

extension Text {
    /// Example text for an empty field. Verbatim, so an example address never turns into a link.
    static func placeholder(_ example: String) -> Text { Text(verbatim: example).foregroundStyle(Palette.muted) }
}
