import AppKit
import SwiftUI

/// Contents of the menu bar window.
struct MenuBarView: View {
    @ObservedObject var deck: Deck
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var selected: String?
    @State private var copied: String?
    @State private var pointer = NSEvent.mouseLocation
    @State private var window: NSWindow?
    @FocusState private var searching: Bool
    @Environment(\.skin) private var skin
    @Environment(\.openSettings) private var openSettings

    private static let rowHeight: CGFloat = 46

    var body: some View {
        let rows = Fuzzy.search(deck.entries, query, title: deck.title)
        let current = rows.first { $0.entry.name == selected }?.entry ?? rows.first?.entry
        let colors = current.map { Provider.of($0.name).colors } ?? skin.haze

        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").font(.system(size: skin.s(14), weight: .semibold)).foregroundStyle(skin.soft)
                TextField("", text: $query, prompt: Text("Find a key to copy").foregroundStyle(skin.soft))
                    .textFieldStyle(.plain).font(skin.body(15, .medium)).keyField()
                    .focused($searching).accessibilityLabel("Find a key to copy")
                    .onSubmit { if PastedKey.find(query) != nil { query = "" } else if let e = currentKey { copy(e) } }     // looked up now, not when the view was drawn
                    .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
                        let rows = Fuzzy.search(deck.entries, query, title: deck.title)
                        guard !rows.isEmpty else { return .handled }
                        let i = rows.firstIndex { $0.entry.name == selected } ?? 0
                        pointer = NSEvent.mouseLocation
                        selected = rows[(i + (press.key == .downArrow ? 1 : -1) + rows.count) % rows.count].entry.name
                        return .handled
                    }
            }.padding(.horizontal, 16).frame(height: 48)
            SkinRule()
            if deck.inTrouble {
                VStack(spacing: 10) {
                    SkinHeading("Your vault needs a look", 15)
                    SkinButton("Open KeyDeck", .main) { openWindow(id: "main"); front() }
                }.padding(.horizontal, 16).frame(maxWidth: .infinity).frame(height: 132)
            } else if !deck.isOpen {
                VStack(spacing: 10) {
                    SkinHeading("KeyDeck is locked", 15)
                    SkinButton("Unlock", symbol: "touchid", .main) { Task { await deck.open(briefly: NSApp.deckWindow == nil) } }
                    Text("Open this menu again afterward.").font(skin.body(12)).foregroundStyle(skin.soft)
                }.padding(.horizontal, 16).frame(maxWidth: .infinity).frame(height: 132)
            } else if rows.isEmpty {
                VStack(spacing: 4) {
                    SkinHeading(deck.entries.isEmpty ? "No keys yet" : "Nothing matches “\(query)”", 15)
                    Text(deck.entries.isEmpty ? "Open KeyDeck to add one." : "Try a service or part of a name.").font(skin.body(12)).foregroundStyle(skin.soft)
                }.padding(.horizontal, 16).frame(maxWidth: .infinity).frame(height: 112)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 2) { ForEach(rows, id: \.entry.name) { r in row(r.entry, r.titleHits, r.nameHits, on: r.entry == current) } }.padding(6)
                    }
                    .frame(height: CGFloat(rows.count > 8 ? 7.5 : Double(rows.count)) * (skin.s(Self.rowHeight) + 2) + 10)     // half a row hints at more
                    .onChange(of: selected) { if let selected { proxy.scrollTo(selected) } }
                }
            }
            SkinRule()
            footer
        }
        .padding(skin.theme == .rack ? 8 : 0)
        .frame(width: skin.theme == .rack ? 336 : 320)
        .background { SkinMaterial(glow: colors) }
        .overlay { if skin.theme == .rack { SkinEdge().allowsHitTesting(false) } }
        .background { Button("Close", action: escape).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        .background(WindowReader(window: $window))
        .onAppear(perform: opened)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { n in
            if let w = n.object as? NSWindow, w === window { opened() }
        }
        .onChange(of: query) { selected = nil }
        .catchesKeys(query, focused: searching) { _ in query = "" }      // never leave a key readable here
        .onChange(of: deck.toast) { if !deck.justCopied { copied = nil } }
        .preferredColorScheme(skin.isLight ? .light : .dark)
    }

    private var currentKey: KeyEntry? {
        let rows = Fuzzy.search(deck.entries, query, title: deck.title)
        return (rows.first { $0.entry.name == selected } ?? rows.first)?.entry
    }

    private func opened() { query = ""; selected = nil; pointer = NSEvent.mouseLocation; searching = true; deck.reload() }
    private func escape() { if query.isEmpty { dismiss() } else { query = "" } }

    private func copy(_ e: KeyEntry) {
        selected = e.name
        Task { await deck.copy(e); if deck.justCopied { copied = e.name } }
    }

    private func row(_ e: KeyEntry, _ titleHits: [Int], _ nameHits: [Int], on: Bool) -> some View {
        let p = Provider.of(e.name), title = deck.title(e.name), done = copied == e.name
        return Button { copy(e) } label: {
            HStack(spacing: 10) {
                KeyChip(provider: p, size: skin.s(30))
                VStack(alignment: .leading, spacing: 1) {
                    SkinText(title, .label, 13, .semibold, hits: titleHits, tint: p.colors.first)
                    SkinText(e.name, .code, 11, hits: nameHits, tint: p.colors.first).foregroundStyle(skin.soft)
                }
                Spacer(minLength: 6)
                if done { Label("Copied", systemImage: "checkmark").font(skin.body(12, .semibold)).foregroundStyle(skin.good).fixedSize() }
                else if on { Image(systemName: "doc.on.doc").font(.system(size: skin.s(12), weight: .medium)).foregroundStyle(skin.soft) }
            }
            .padding(.horizontal, 8).frame(height: skin.s(Self.rowHeight)).contentShape(Rectangle())
            .background { if on { SkinSelection(colors: p.colors) } }
        }
        .buttonStyle(.plain).id(e.name)
        .onContinuousHover { phase in
            guard case .active = phase, NSEvent.mouseLocation != pointer else { return }
            pointer = NSEvent.mouseLocation
            if selected != e.name { selected = e.name }
        }
        .accessibilityLabel("Copy \(title) key, \(e.name)").accessibilityValue(done ? "Copied" : "")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var footer: some View {
        Group {
            if copied != nil {
                Label("Copied. Clears in \(Prefs.shared.clearAfter) seconds", systemImage: "checkmark.circle.fill")
                    .font(skin.body(12, .medium)).foregroundStyle(skin.good).frame(maxWidth: .infinity)
            } else {
                HStack(spacing: 0) {
                    FooterButton(title: "Open KeyDeck", symbol: "macwindow") { openWindow(id: "main"); front() }.keyboardShortcut("o")
                    Spacer(minLength: 0)
                    FooterButton(title: "Settings", symbol: "slider.horizontal.3") { openSettings(); front() }.keyboardShortcut(",")
                    FooterButton(title: "Quit", symbol: "power", bare: true) { NSApp.terminate(nil) }.keyboardShortcut("q")
                }
            }
        }.padding(.horizontal, 8).frame(height: skin.s(42))
    }
    private func front() { NSApp.activate(ignoringOtherApps: true); dismiss() }
}

private struct FooterButton: View {
    let title: String, symbol: String
    var bare = false
    let action: () -> Void
    @State private var hover = false
    @Environment(\.skin) private var skin
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: skin.s(12), weight: .medium))
                if !bare { SkinText(title, .label, 12, .medium) }
            }
            .padding(.horizontal, 8).frame(height: skin.s(28)).contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: skin.corner(8), style: .continuous).fill(skin.veil.opacity(hover ? 0.14 : 0)))
        }.buttonStyle(.plain).onHover { hover = $0 }.help(title).accessibilityLabel(title)
    }
}

struct WindowReader: NSViewRepresentable {
    @Binding var window: NSWindow?
    final class Probe: NSView {
        var found: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() { let w = window; DispatchQueue.main.async { [found] in found?(w) } }
    }
    func makeNSView(context: Context) -> Probe { let v = Probe(); v.found = { window = $0 }; return v }
    func updateNSView(_ v: Probe, context: Context) {}
}

extension Deck {
    /// `copy` doesn't report whether Touch ID was allowed. This does, for a moment.
    var justCopied: Bool { lastCopied != nil }
}

/// The menu bar symbol: two fanned cards with a keyhole. Turns into a check for a moment after a copy,
/// because the Touch ID prompt closes the menu bar window.
struct MenuBarLabel: View {
    @ObservedObject var deck: Deck
    var body: some View {
        if deck.justCopied { Image(systemName: "checkmark.circle.fill").accessibilityLabel("KeyDeck, key copied") }
        else { Image(nsImage: Self.glyph).accessibilityLabel("KeyDeck") }
    }

    static let glyph: NSImage = {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            func card(_ degrees: CGFloat, _ grow: CGFloat) -> CGPath {
                var t = CGAffineTransform(translationX: 9, y: 1).rotated(by: degrees * .pi / 180)
                return CGPath(roundedRect: CGRect(x: -4.6, y: 0.9, width: 9.2, height: 13).insetBy(dx: -grow, dy: -grow), cornerWidth: 2.2 + grow, cornerHeight: 2.2 + grow, transform: &t)
            }
            c.setFillColor(.black)
            c.addPath(card(20, 0)); c.fillPath()
            c.setBlendMode(.clear); c.addPath(card(-9, 1.2)); c.fillPath()
            c.setBlendMode(.normal); c.addPath(card(-9, 0)); c.fillPath()
            c.setBlendMode(.clear); c.translateBy(x: 9, y: 1); c.rotate(by: -9 * .pi / 180)
            c.fillEllipse(in: CGRect(x: -1.9, y: 7, width: 3.8, height: 3.8))
            c.fill(CGRect(x: -0.85, y: 4, width: 1.7, height: 4))
            return true
        }
        img.isTemplate = true
        return img
    }()
}
