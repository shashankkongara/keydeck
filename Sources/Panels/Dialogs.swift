import SwiftUI

/// Gives a saved key a name of the user's own.
struct RenamePanel: View {
    let deck: Deck, entry: KeyEntry
    let close: () -> Void
    @State private var text = ""
    @State private var notice = false
    @FocusState private var typing: Bool
    @Environment(\.skin) private var skin

    var body: some View {
        let p = Provider.of(entry.name)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 13) {
                KeyChip(provider: p, size: 42)
                VStack(alignment: .leading, spacing: 4) {
                    SkinHeading("Rename this key", 19)
                    SkinText(entry.name, .code, 11).foregroundStyle(skin.soft)
                }
            }
            TextField("", text: $text, prompt: Text(p.title).foregroundStyle(skin.soft)).font(skin.body(15, .medium)).keyField().focused($typing)
                .onSubmit(save).modifier(SkinField(on: typing, height: 38)).padding(.top, 18).accessibilityLabel("New name")
                .catchesKeys(text, focused: typing) { _ in text = ""; notice = true }
                .onChange(of: text) {
                    if PastedKey.find(text) != nil { return } else if text.count > 40 { text = String(text.prefix(40)) } else if !text.isEmpty { notice = false }
                }
            Text(notice ? PastedKey.removed : "Only changes what KeyDeck shows. Leave it empty to go back to \(p.title).")
                .font(skin.body(12)).foregroundStyle(notice ? skin.warn : skin.soft).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            HStack(spacing: 10) {
                Spacer()
                SkinButton("Cancel", action: close).keyboardShortcut(.cancelAction)
                SkinButton("Save", .main, action: save).keyboardShortcut(.defaultAction)
            }.padding(.top, 20)
        }
        .padding(24).frame(width: 400)
        .skinSurface(glow: p.colors)
        .accessibilityElement(children: .contain).accessibilityLabel("Rename this key").accessibilityAddTraits(.isModal)
        .onAppear { let now = deck.title(entry.name); text = now == p.title ? "" : now }
        .task { try? await Task.sleep(for: .milliseconds(60)); typing = true }      // after the theme below has let go of the keyboard
    }

    private func save() { if PastedKey.find(text) != nil { text = ""; notice = true; return }; deck.setLabel(entry.name, text); close() }
}

/// Worth knowing, but nothing went wrong.
struct NotePanel: View {
    let message: String
    let close: () -> Void
    @Environment(\.skin) private var skin
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "info.circle").font(.system(size: 20, weight: .semibold)).foregroundStyle(skin.mark).accessibilityHidden(true)
                SkinHeading("Good to know", 19)
            }
            Text(message).font(skin.body(14)).lineSpacing(3).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
            HStack { Spacer(); SkinButton("OK", .main, action: close).keyboardShortcut(.defaultAction) }.padding(.top, 20)
        }
        .padding(24).frame(width: 420)
        .skinSurface(glow: skin.haze)
        .accessibilityElement(children: .contain).accessibilityLabel("Good to know").accessibilityAddTraits(.isModal)
        .onAppear { AccessibilityNotification.Announcement(message).post() }
    }
}

/// Something failed. Says what, in the theme's own dress.
struct ErrorPanel: View {
    let message: String
    let close: () -> Void
    @Environment(\.skin) private var skin
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 20, weight: .semibold)).foregroundStyle(skin.warn).accessibilityHidden(true)
                SkinHeading("Something went wrong", 19)
            }
            Text(message).font(skin.body(14)).lineSpacing(3).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).padding(.top, 14)
            HStack { Spacer(); SkinButton("OK", .main, action: close).keyboardShortcut(.defaultAction) }.padding(.top, 20)
        }
        .padding(24).frame(width: 400)
        .skinSurface(glow: [skin.warn, skin.bad])
        .accessibilityElement(children: .contain).accessibilityLabel("Something went wrong").accessibilityAddTraits(.isModal)
        .onAppear { AccessibilityNotification.Announcement("Something went wrong. \(message)").post() }
    }
}
