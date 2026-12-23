import AppKit
import MailSureCore
import SwiftUI

/// Layout values for the card look: white rounded cards with one gap between them on a soft gray window.
enum Metrics {
    static let sidebarWidth: CGFloat = 220
    static let trafficLightsInset: CGFloat = 46
    static let headerHeight: CGFloat = 56
    static let controlHeight: CGFloat = 30
    static let fieldHeight: CGFloat = 36
    static let rowHeight: CGFloat = 32
    /// The space around and between cards.
    static let gap: CGFloat = 10
    /// The space inside a card.
    static let gutter: CGFloat = 18
    static let cardRadius: CGFloat = 20
    static let rowRadius: CGFloat = 12
    static let fieldRadius: CGFloat = 10
    static let tile: CGFloat = 20
    static let inspectorWidth: CGFloat = 300
}

/// The interface type: the system font at medium weight, in text styles so it follows the system's text size.
enum Typeface {
    static let hero = Font.title2.weight(.semibold)
    static let title = Font.title2.weight(.medium)
    static let field = Font.title3.weight(.medium)
    static let strong = Font.body.weight(.semibold)
    static let row = Font.body.weight(.medium)
    static let body = Font.body
    static let caption = Font.callout
    static let label = Font.callout.weight(.medium)
}

/// Color roles, light and dark. Views never use literals.
enum Palette {
    /// The window, behind the cards.
    static let canvas = dynamic(0xF1F1F2, 0x151517)
    /// Cards, and buttons that sit on the window.
    static let surface = dynamic(0xFFFFFF, 0x222225)
    /// Fields, chips and buttons inside a card.
    static let fill = dynamic(0xF2F2F4, 0x303034)
    static let hover = dynamic(0xF7F7F8, 0x2A2A2E)
    /// A hovered row on the window itself.
    static let canvasHover = dynamic(0xE8E8EA, 0x1E1E21)
    /// The chosen segment of a `SegmentBar`.
    static let segment = dynamic(0xFFFFFF, 0x3D3D43)
    static let hairline = dynamic(0xEAEAEC, 0x36363A, 0x8A8A8A, 0x8A8A8A)
    static let ink = dynamic(0x35383C, 0xF1F1F3, 0x000000, 0xFFFFFF)
    static let muted = dynamic(0x63656B, 0xA6A7AD, 0x3C3C3C, 0xD0D0D0)
    /// Decorative symbols and outlines, never the only carrier of meaning.
    static let faint = dynamic(0x9FA1A7, 0x77787F, 0x4A4A4A, 0xC0C0C0)
    /// Indigo for links and selected text.
    static let accent = dynamic(0x4A5CE8, 0x98A4FF)
    /// The main button, with white text on it in both appearances.
    static let accentSolid = dynamic(0x5063F0, 0x5063F0)
    static let accentFill = dynamic(0xE9ECFF, 0x2B2F52)

    /// Bright symbol colors. They never carry text.
    static let yellow = dynamic(0xFFBE3D, 0xF5B335)
    static let pink = dynamic(0xEE62BE, 0xF47CCB)
    static let blue = dynamic(0x1C98F2, 0x4DB2FF)
    static let green = dynamic(0x2BC466, 0x35CC70)
    static let red = dynamic(0xF25A5F, 0xF2686C)
    static let gray = dynamic(0xA9ABB1, 0x6C6D74)

    /// The filled mark for a verdict.
    static func mark(for verdict: Verdict) -> Color {
        switch verdict {
        case .deliverable: green
        case .risky: yellow
        case .undeliverable: red
        case .unknown: gray
        }
    }

    static func color(for verdict: Verdict) -> Color {
        switch verdict {
        case .deliverable: dynamic(0x1A7A3C, 0x62D48A)
        case .risky: dynamic(0x8A5800, 0xF6C159)
        case .undeliverable: dynamic(0xC02B34, 0xFF8A8D)
        case .unknown: muted
        }
    }

    static func fill(for verdict: Verdict) -> Color {
        switch verdict {
        case .deliverable: dynamic(0xE3F8EA, 0x1D3527)
        case .risky: dynamic(0xFFF3D9, 0x3B3018)
        case .undeliverable: dynamic(0xFDE9E9, 0x42272A)
        case .unknown: fill
        }
    }

    static func symbol(for verdict: Verdict) -> String {
        switch verdict {
        case .deliverable: "checkmark"
        case .risky: "exclamationmark"
        case .undeliverable: "xmark"
        case .unknown: "questionmark"
        }
    }

    /// A color per appearance, with optional stronger values for Increase Contrast.
    private static func dynamic(_ light: UInt32, _ dark: UInt32, _ lightHigh: UInt32? = nil, _ darkHigh: UInt32? = nil) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
            case .darkAqua: nsColor(dark)
            case .accessibilityHighContrastAqua: nsColor(lightHigh ?? light)
            case .accessibilityHighContrastDarkAqua: nsColor(darkHigh ?? dark)
            default: nsColor(light)
            }
        })
    }

    private static func nsColor(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
