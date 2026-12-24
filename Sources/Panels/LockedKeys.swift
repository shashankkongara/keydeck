import AppKit
import SwiftUI

/// Whether the user has put away the notice about lines KeyDeck can't read or change for certain.
@MainActor final class LockedNotice: ObservableObject {
    static let shared = LockedNotice()
    @Published private var seen: Set<String> = []
    /// The line number is left out, because it moves when other keys come and go.
    private static func mark(_ all: [LockedKey]) -> Set<String> { Set(all.map { "\($0.name) \($0.why) \($0.shown)" }) }

    /// Shown until it's put away, and again once the list changes.
    func shows(_ all: [LockedKey]) -> Bool { !all.isEmpty && Self.mark(all) != seen }
    func putAway(_ all: [LockedKey]) { seen = Self.mark(all) }

    static func title(_ all: [LockedKey]) -> String { all.count == 1 ? "1 key needs a look" : "\(all.count) keys need a look" }
}

/// A slim bar under the theme. It has its own room, so it never covers anything.
struct LockedBar: View {
    let locked: [LockedKey]
    let open, putAway: () -> Void
    @State private var hover = false
    @Environment(\.skin) private var skin

    var body: some View {
        let hidden = locked.filter { !$0.shown }.count
        HStack(spacing: 0) {
            Button(action: open) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(skin.warn)
                    SkinText(LockedNotice.title(locked), .label, 12, .semibold).fixedSize()
                    Text(hidden == 0 ? "KeyDeck can't change \(locked.count == 1 ? "it" : "them")" : hidden == 1 ? "1 isn't shown here, but it's safe in your file" : "\(hidden) aren't shown here, but they're safe in your file")
                        .font(skin.body(12)).foregroundStyle(skin.soft).lineLimit(1)
                    Spacer(minLength: 8)
                    SkinText("See why", .label, 12, .semibold).fixedSize().foregroundStyle(skin.mark)
                }
                .padding(.leading, 16).padding(.trailing, 10).frame(maxHeight: .infinity).contentShape(Rectangle())
                .background(skin.veil.opacity(hover ? 0.08 : 0))
            }
            .buttonStyle(.plain).onHover { hover = $0 }
            .accessibilityLabel("\(LockedNotice.title(locked)). See why")
            Button(action: putAway) { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(skin.soft).frame(width: 34).frame(maxHeight: .infinity).contentShape(Rectangle()) }
                .buttonStyle(.plain).help("Hide this until something changes").accessibilityLabel("Hide this notice")
        }
        .frame(height: min(skin.s(30), 32))      // at 720x520 a theme still gets its full 520
        .background { skin.base.overlay(Color.black.opacity(skin.isLight ? 0.05 : 0.2)) }
        .overlay(alignment: .top) { SkinRule() }
    }
}

/// Each of those keys, where it is, and what stops KeyDeck. Names only, never values.
struct LockedPanel: View {
    let locked: [LockedKey], file: URL
    /// Saves a new value over a key's whole line. Returns what went wrong, or nil.
    let replace: (String, String) -> String?
    let close: () -> Void
    @State private var editing: String?
    @State private var value = ""
    @State private var problem: String?
    @FocusState private var typing: Bool
    @Environment(\.skin) private var skin

    var body: some View {
        let one = locked.count == 1
        VStack(alignment: .leading, spacing: 0) {
            SkinHeading(LockedNotice.title(locked), 24)
            Text("\(one ? "It's" : "They're") still safe in your keys file. KeyDeck can't be sure how to read or change \(one ? "this line" : "these lines"), so it leaves \(one ? "it" : "them") alone.")
                .font(skin.body(13)).foregroundStyle(skin.soft).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 7)
            ScrollView { VStack(spacing: 8) { ForEach(locked) { row($0) } }.padding(2) }
                .scrollBounceBehavior(.basedOnSize).frame(maxHeight: min(CGFloat(locked.count) * (skin.s(58) + 8) - 4 + (editing == nil ? 0 : 84), 236)).padding(.top, 14)
            Text(locked.allSatisfy(\.replaceable) ? "Replace \(one ? "it" : "each one") here with a fresh copy of the key, or correct the line in a text editor. KeyDeck reads the file again when you come back."
                 : "\(locked.contains(where: \.replaceable) ? "Replace the ones you can with a fresh copy of the key. For the rest" : "To fix \(one ? "it" : "them")"), open the file in a text editor, correct the line and save. KeyDeck reads the file again when you come back.")
                .font(skin.body(13, .medium)).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
            HStack(spacing: 10) {
                SkinButton("Show in Finder", symbol: "folder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                Spacer()
                SkinButton("Done", .main, action: close).keyboardShortcut(editing == nil ? .defaultAction : nil)
            }.padding(.top, 16)
        }
        .padding(24).frame(width: 540)
        .skinSurface(glow: [skin.warn, skin.haze[1]])
        .background { Button("Close", action: close).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        .accessibilityElement(children: .contain).accessibilityLabel(LockedNotice.title(locked)).accessibilityAddTraits(.isModal)
    }

    private func row(_ k: LockedKey) -> some View {
        VStack(spacing: 8) {
            summary(k)
            if editing == k.name {
                HStack(spacing: 8) {
                    SecureField("", text: $value, prompt: Text("Paste the key here").foregroundStyle(skin.soft)).font(skin.body(13)).keyField().focused($typing)
                        .onSubmit { save(k) }.modifier(SkinField(on: typing, height: 32)).accessibilityLabel("New key for \(k.name)")
                    SkinButton("Cancel") { stop() }
                    SkinButton("Save", .main) { save(k) }.disabled(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let problem { Text(problem).font(skin.body(12)).foregroundStyle(skin.warn).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 6).frame(minHeight: skin.s(58)).background(SkinTile())
    }

    private func save(_ k: LockedKey) {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        problem = replace(k.name, value)
        if problem == nil { stop() }
    }
    private func stop() { editing = nil; value = ""; problem = nil }

    private func summary(_ k: LockedKey) -> some View {
        HStack(spacing: 12) {
            KeyChip(provider: Provider.of(k.name), size: skin.s(32))
            VStack(alignment: .leading, spacing: 3) {
                SkinText(k.name, .code, 13, .semibold)
                Text("Line \(k.line) \(k.why)").font(skin.body(12)).foregroundStyle(skin.soft).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if k.replaceable, editing != k.name { SkinButton("Replace") { stop(); editing = k.name; typing = true }.accessibilityLabel("Replace \(k.name)") }
            else if !k.replaceable { Label(k.shown ? "Can't be changed here" : "Not shown", systemImage: k.shown ? "lock" : "eye.slash").font(skin.body(11, .medium)).foregroundStyle(skin.warn).fixedSize() }
        }
    }
}
