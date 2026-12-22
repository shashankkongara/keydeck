import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onQuit: (() -> Void)?
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { onQuit?() }
}

@main struct KeyDeckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var deck = Deck.standard()

    var body: some Scene {
        Window("KeyDeck", id: "main") {
            DeckView(deck: deck)
                .onAppear { delegate.onQuit = { deck.clearClipboard() } }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in deck.reload() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in deck.hide() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 720, height: 500)
    }
}
