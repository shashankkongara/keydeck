import Combine
import SwiftUI

/// While an older copy of the vault is open, saving a key waits for a decision about the old recovery code.
/// The form keeps what was typed. Nothing secret is held here.
@MainActor final class HeldSave: ObservableObject {
    static let shared = HeldSave()
    let again = PassthroughSubject<Void, Never>()
    @Published private(set) var panel: Deck.Panel?      // what to come back to after the code
    var absorb: (() -> Void)?                           // set when a plain file's keys were refused, instead of a form's
    private var asking = false, making = false, lost = false

    func asked() { asking = true }
    func goBack(_ deck: Deck) { asking = false; absorb = nil; deck.saveNeedsNewCode = false }
    func addAnyway(_ deck: Deck) { asking = false; deck.acceptOlderCode(); deck.saveNeedsNewCode = false; repeatIt() }
    func makeCode(_ deck: Deck) {
        asking = false; making = true; panel = deck.panel == .locked ? .locked : nil
        deck.saveNeedsNewCode = false; VaultFlow.shared.start(.newCode, deck)
    }

    /// The new code works. A form saves at once, so a copy made on the last step has the key in it.
    func codeWorks() { if making, absorb == nil { repeatIt() } }
    func closed(_ deck: Deck, done: Bool) {
        guard making else { return }
        making = false
        if panel != nil { deck.panel = panel; panel = nil }
        if done, absorb != nil { repeatIt() } else { absorb = nil }
    }
    private func repeatIt() {
        if let a = absorb { absorb = nil; a(); return }
        Task { try? await Task.sleep(for: .milliseconds(80)); again.send() }       // once the form is in front again
    }

    /// Locking clears every form, and whatever was typed in it.
    func locked() { lost = (asking || making) && absorb == nil; asking = false; making = false; panel = nil; absorb = nil }
    /// What to tell the person after unlocking, once.
    func takeLoss() -> String? { defer { lost = false }; return lost ? "The key you were adding wasn't saved, because KeyDeck locked. Add it again." : nil }
}

extension View {
    /// Repeats a save that was held back. Only the form that was refused shows a problem.
    func savesAgain(if refused: Bool, _ save: @escaping () -> Void) -> some View { onReceive(HeldSave.shared.again) { if refused { save() } } }
}

struct OlderCodePanel: View {
    let deck: Deck
    @Environment(\.skin) private var skin
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "key.viewfinder").font(.system(size: 20, weight: .semibold)).foregroundStyle(skin.warn).accessibilityHidden(true)
                SkinHeading("Make a new code first?", 19)
            }
            Text("This is an older copy of your vault. Someone who has the old code could read keys you add now. With a new code, they can't.\n\nWhat you entered waits here, unless KeyDeck locks.").font(skin.body(14)).lineSpacing(3).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
            HStack(spacing: 10) {
                SkinButton("Go back") { HeldSave.shared.goBack(deck) }.keyboardShortcut(.cancelAction)
                Spacer(minLength: 0)
                SkinButton("Add it anyway") { HeldSave.shared.addAnyway(deck) }
                SkinButton("Make a new code", .main) { HeldSave.shared.makeCode(deck) }.keyboardShortcut(.defaultAction)
            }.padding(.top, 20)
        }
        .padding(24).frame(width: 460)
        .skinSurface(glow: [skin.warn, skin.haze[1]])
        .accessibilityElement(children: .contain).accessibilityLabel("Make a new code first?").accessibilityAddTraits(.isModal)
    }
}
