import AppKit
import SwiftUI

/// All there is to see until Touch ID lets someone in. No key is loaded behind it.
struct LockScreen: View {
    @ObservedObject var deck: Deck
    @FocusState private var ready: Bool
    @State private var entering = false        // unlocking with the recovery code instead
    @State private var typed = ""
    @State private var visible = true
    @State private var working = false
    @State private var problem: String?
    @Environment(\.skin) private var skin

    var body: some View {
        VStack(spacing: 0) {
            SkinWordmark(theme: skin.theme, cap: skin.theme == .console ? 20 : 34).fixedSize().scaleEffect(skin.theme == .console ? 1.7 : 1).accessibilityLabel("KeyDeck")
            if entering && deck.vault == .on { code } else { finger }
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { SkinMaterial(glow: skin.haze).ignoresSafeArea() }
        .onAppear { ready = true }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in visible = false }
        .accessibilityElement(children: .contain).accessibilityLabel("KeyDeck is locked")
    }

    @ViewBuilder private var finger: some View {
        Image(systemName: "touchid").font(.system(size: 54, weight: .light)).foregroundStyle(skin.mark).padding(.top, 38).accessibilityHidden(true)
        SkinHeading("KeyDeck is locked", 22).padding(.top, 20)
        Text(line).font(skin.body(13)).foregroundStyle(skin.soft).multilineTextAlignment(.center).lineSpacing(2).fixedSize(horizontal: false, vertical: true).frame(width: 440).padding(.top, 7)      // a fixed width: with a flexible one, the text's narrowest shape makes the window grow tall
        SkinButton("Unlock", .main) { Task { await deck.open() } }.keyboardShortcut(.defaultAction).focused($ready).padding(.top, 24)
        if deck.vault == .on { SkinButton("Use your recovery code", small: true) { visible = true; entering = true }.padding(.top, 12) }
    }

    private var line: String {
        if let why = deck.lockReason { return why }
        if deck.refused { return "That didn't unlock it. Try again when you're ready." }
        return deck.vault == .on ? "Your keys are encrypted. Touch ID or your Mac's password opens them." : "Your keys aren't loaded until you unlock it."
    }

    private var code: some View {
        VStack(alignment: .leading, spacing: 0) {
            SkinHeading("Use your recovery code", 22)
            Text("It opens your vault when Touch ID and your Mac's password can't.").font(skin.body(13)).foregroundStyle(skin.soft).fixedSize(horizontal: false, vertical: true).padding(.top, 7)
            CodeField(text: $typed, visible: visible, submit: open).disabled(working).padding(.top, 18)
            if !visible { SkinButton("Show what I typed", symbol: "eye", small: true) { visible = true }.padding(.top, 10) }
            VaultProblem(problem, safe: "Your vault wasn't changed.")
            VaultButtons {
                if working { ProgressView().controlSize(.small) }
                SkinButton("Back") { entering = false; typed = ""; problem = nil }.keyboardShortcut(.cancelAction)
                SkinButton("Open the vault", .main, action: open).keyboardShortcut(.defaultAction).disabled(working || typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.frame(width: 480).padding(.top, 40)
    }

    private func open() {
        guard !working, !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        problem = nil; working = true
        Task {
            let e = await (VaultFlow.shared.actions ?? .real(deck)).recover(typed)
            problem = e?.shown; working = false
            if e == nil { typed = ""; entering = false }
        }
    }
}

extension NSWindow { var isDeck: Bool { identifier?.rawValue.hasPrefix("main") == true } }
extension NSApplication { var deckWindow: NSWindow? { windows.first { $0.isDeck && $0.isVisible } } }
