import AppKit
import Combine
import SwiftUI

/// Owns what must work with or without a window: refresh, hiding, and clearing the clipboard on quit.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    static var deck: Deck?
    private var watch: Task<Void, Never>?
    private var revealedAt = Date.distantPast
    private var following: Any?, icon: Any?, closing: Any?

    func applicationDidFinishLaunching(_ n: Notification) {
        guard let deck = Self.deck else { return }
        icon = Prefs.shared.$theme.sink { t in MainActor.assumeIsolated { NSApp.applicationIconImage = ThemeIcon.image(t) } }
        closing = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { n in
            MainActor.assumeIsolated { if (n.object as? NSWindow)?.isDeck == true { deck.lock() } }
        }
        following = deck.$revealed.sink { [weak self] name in
            guard name != nil else { return }
            MainActor.assumeIsolated {
                self?.revealedAt = .now
                if !NSApp.isActive { self?.hideIfStillAway() }
            }
        }
    }

    // Closing the window leaves KeyDeck running, in the menu bar and in the Dock, which opens it again.
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { Self.deck?.isDemo ?? true }
    func applicationWillTerminate(_ n: Notification) { Self.deck?.clearClipboard() }
    func applicationDidBecomeActive(_ n: Notification) { 
        watch?.cancel()
        if NSApp.deckWindow != nil { Self.deck?.arrived() } else { Self.deck?.reload() }
    }

    /// The Touch ID prompt takes focus, so a reveal looks like this:
    ///   resign (nothing shown yet) > user allows > key shown > become active.
    /// Hiding straight away on resign is therefore safe, and comes before the reveal. Two cases need care:
    /// a resign that lands just after a reveal, and a reveal that lands while the user is in another app.
    /// Both wait a moment, then hide unless KeyDeck is in front again.
    func applicationDidResignActive(_ n: Notification) {
        if Date.now.timeIntervalSince(revealedAt) < 1 { hideIfStillAway() } else { Self.deck?.hide() }
        Self.deck?.lock(after: Prefs.shared.awayAfter)
    }

    private func hideIfStillAway() {
        watch?.cancel()
        watch = Task { try? await Task.sleep(for: .seconds(1.5)); if !Task.isCancelled, !NSApp.isActive { Self.deck?.hide() } }
    }
}

@main struct KeyDeckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var deck: Deck
    @ObservedObject private var prefs = Prefs.shared

    init() {
        let d = Deck.standard()
        AppDelegate.deck = d
        _deck = StateObject(wrappedValue: d)
    }

    var body: some Scene {
        Window("KeyDeck", id: "main") {
            ThemeHost(deck: deck).frame(minWidth: 720, minHeight: 520)
        }
        .windowStyle(.hiddenTitleBar)
        .restorationBehavior(.disabled)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1040, height: 720)
        .commands { DeckCommands(deck: deck) }

        Settings { SettingsView(deck: deck).background { ForgetsWindow() } }

        // Dragging the item out of the menu bar turns the setting off too. SwiftUI also sends the same value back
        // after every update, and publishing that again would never end. Test builds never add an item.
        MenuBarExtra(isInserted: Binding(get: { prefs.menuBar && !deck.isDemo }, set: { if !deck.isDemo, prefs.menuBar != $0 { prefs.menuBar = $0 } })) { MenuBarView(deck: deck).skinned().background { ForgetsWindow() } } label: { MenuBarLabel(deck: deck) }
            .menuBarExtraStyle(.window)
    }
}

/// Every command also works with the window closed: it opens the window first.
struct DeckCommands: Commands {
    @ObservedObject var deck: Deck
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Add Key…") { go { deck.sheet = .add } }.keyboardShortcut("n").disabled(busy)
        }
        CommandGroup(after: .pasteboard) {
            // Not Command-V, which belongs to text fields.
            Button("Paste Keys…") { go { deck.pasteFromClipboard() } }.keyboardShortcut("v", modifiers: [.command, .shift]).disabled(busy)
        }
        CommandMenu("Keys") {
            Button("Find…") { let open = deck.panel == .palette; go { deck.panel = open ? nil : .palette } }.keyboardShortcut("k").disabled(busy)
            Button("Leak Radar") { go { deck.panel = .radar } }.keyboardShortcut("r", modifiers: [.command, .shift]).disabled(busy)
            Divider()
            Button("Lock Now") { deck.lock() }.keyboardShortcut("l").disabled(!deck.isOpen)
        }
        CommandGroup(replacing: .help) {}
    }

    private var busy: Bool { !deck.isOpen || deck.inTrouble || deck.panel == .vault || deck.sheet != nil || deck.pendingDelete != nil || deck.renaming != nil || deck.error != nil || deck.note != nil }

    private func go(_ then: () -> Void) {
        openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true)
        deck.panel = nil
        then()
    }
}
