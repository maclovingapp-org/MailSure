import MaclovingKit
import MaclovingOnboarding
import MailSureCore
import SwiftUI

/// MailSure's name and slug, in one place.
enum Brand {
    static let name = "MailSure"
    static let slug = "mailsure"
}

@main
enum Main {
    @MainActor static func main() {
        #if DEBUG
        if let directory = UserDefaults.standard.string(forKey: "MailSureShots") {
            OffscreenShots.run(to: URL(fileURLWithPath: directory))
        }
        #endif
        MailSureApp.main()
    }
}

struct MailSureApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var macloving = Macloving(appSlug: Brand.slug)
    @State private var model: AppModel

    /// The app is only the host of its unit tests: no window, no saved history, no keychain.
    nonisolated static let isHostingUnitTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    init() {
        let model = AppModel()
        if Self.isHostingUnitTests { model.loadsHistory = false }
        _model = State(initialValue: model)
        AppDelegate.historyStore = model.historyStore
    }

    var body: some Scene {
        Window(Brand.name, id: "main") {
            MainWindowView()
                .environment(model)
                .maclovingOnboarding(style: Onboarding.style, pages: Onboarding.pages)
                .frame(minWidth: 900, minHeight: 560)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultLaunchBehavior(Self.isHostingUnitTests ? .suppressed : .automatic)
        .defaultSize(width: 1100, height: 700)
        .commands {
            MaclovingCommands(macloving: macloving)
            MaclovingOnboardingCommand(style: Onboarding.style, pages: Onboarding.pages)
            // The sidebar is always visible: no Show/Hide Sidebar item.
            CommandGroup(replacing: .sidebar) {}
            CommandGroup(replacing: .newItem) {}
            AppCommands(model: model)
        }

        Settings {
            SettingsView()
                .environment(model)
        }
    }
}

/// Menu commands for the three screens and their actions.
struct AppCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("New Check") { model.newCheck() }
                .keyboardShortcut("n")
            Divider()
            Button("Import CSV…") { model.screen = .bulk; model.importCSV() }
                .keyboardShortcut("o")
            Button("Paste Addresses into Bulk") { model.screen = .bulk; model.pasteBulk() }
                .keyboardShortcut("v", modifiers: [.command, .shift])
            Divider()
            Button("Export Results…") {
                if model.screen == .history { model.exportHistory(model.history) } else { model.exportBulk() }
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
        }
        CommandGroup(after: .textEditing) {
            Button("Find") { model.screen = .history; model.findRequested += 1 }
                .keyboardShortcut("f")
        }
        CommandMenu("Check") {
            ForEach(Array(Screen.allCases.enumerated()), id: \.element) { index, screen in
                Button(screen.title) { model.screen = screen }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
            }
            Divider()
            Button(model.isBulkRunning ? "Stop Bulk Check" : "Start Bulk Check") {
                model.isBulkRunning ? model.stopBulk() : model.startBulk()
            }
            .keyboardShortcut("r")
            .disabled(model.bulkRows.isEmpty)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        #if DEBUG
        // Development builds never ask about automatic update checks.
        UserDefaults.standard.register(defaults: ["SUEnableAutomaticChecks": false])
        #endif
    }

    @MainActor static var historyStore: HistoryStore?

    /// Bulk results are saved a few seconds late; the last ones are written before quitting.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let store = Self.historyStore else { return .terminateNow }
        Task {
            try? await store.flush()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
