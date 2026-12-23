import MaclovingOnboarding
import SwiftUI

/// First-run onboarding: the MaclovingOnboarding template in the app's own look, three pages with one job each.
/// MailSure needs no macOS permission.
@MainActor
enum Onboarding {
    /// The shared template in the app's own look.
    static var style: OnboardingStyle {
        var style = OnboardingStyle()
        style.titleFont = .title.weight(.semibold)
        style.messageFont = Typeface.body
        style.itemTitleFont = Typeface.strong
        style.bodyFont = Typeface.body
        style.noteFont = Typeface.caption
        style.keyFont = Typeface.title
        style.primaryText = Palette.ink
        style.secondaryText = Palette.muted
        style.accent = Palette.accent
        style.groupBackground = Palette.surface
        style.separator = Palette.hairline
        style.cornerRadius = 16
        style.background = AnyView(Palette.canvas)
        style.primaryButton = OnboardingButtonStyle(FlatButtonStyle(kind: .primary, height: 32))
        style.secondaryButton = OnboardingButtonStyle(FlatButtonStyle(kind: .raised, height: 32))
        return style
    }

    @OnboardingBuilder
    static func pages() -> [OnboardingPage] {
        OnboardingPage.welcome(
            title: "Welcome to MailSure",
            message: "Find out whether an email address will bounce before you send to it. Checking sends nothing to the address.",
            items: [
                OnboardingItem(symbol: "bolt.fill", title: "Instant checks",
                               detail: "Typos, throwaway and role addresses are flagged on your Mac."),
                OnboardingItem(symbol: "envelope.fill", title: "Real mailbox checks",
                               detail: "Reacher asks the address’s mail server whether the mailbox exists."),
                OnboardingItem(symbol: "tray.full.fill", title: "Single, bulk and history",
                               detail: "Check one address, a whole CSV, or anything you checked before."),
            ]
        )
        OnboardingPage.features(
            id: "server",
            title: "Your own Reacher server",
            message: "Mailbox checks run on a Reacher server in your own Fly.io account.",
            symbol: OnboardingSymbol("server.rack"),
            items: [
                OnboardingItem(symbol: "key.fill", title: "Paste a Fly.io token in Settings",
                               detail: "MailSure creates the server for you, and can delete it."),
                OnboardingItem(symbol: "moon.fill", title: "It sleeps when idle",
                               detail: "Fly.io bills you for the time it runs."),
                OnboardingItem(symbol: "flask.fill", title: "A built-in test",
                               detail: "Settings checks that your server can reach mail servers."),
            ]
        )
        OnboardingPage.done(
            title: "Check your first address",
            message: "Set up the server in MailSure › Settings › Server, then type an address in Check and press Return. Bulk takes a CSV or pasted list.",
            items: [
                OnboardingItem(symbol: "gearshape.fill", title: "Settings", detail: "⌘,"),
                OnboardingItem(symbol: "doc.fill", title: "Import a CSV", detail: "⌘O"),
            ],
            finishTitle: "Open MailSure"
        )
    }
}
