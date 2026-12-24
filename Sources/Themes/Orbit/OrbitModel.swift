import AppKit
import SwiftUI

/// Which world you're looking at and what's being typed. Everything about keys stays in Deck.
@MainActor final class OrbitModel: ObservableObject {
    @Published private(set) var selected: String?
    @Published private(set) var hovered: String?
    @Published var draftName = ""
    @Published var draftValue = ""
    @Published var moved: PastedKey?           // a key pasted among the names was put where it belongs
    @Published var picked = false              // a name has been settled on in the Add form
    @Published var lit: String?                // the service the search is pointing at
    @Published private(set) var skyWorks = true
    @Published private(set) var portraits: [String: NSImage] = [:]
    let deck: Deck
    weak var sky: SkyNSView?
    private(set) var renderer: SkyRenderer?
    private var typed = "", typedAt = Date.distantPast

    var calm = false                           // nothing should move

    init(deck: Deck) { self.deck = deck }
    private func ease(_ t: Double) -> Animation? { calm ? nil : .easeOut(duration: t) }

    var selectedEntry: KeyEntry? { deck.entries.first { $0.name == selected } }
    private var current: KeyEntry? { selectedEntry ?? deck.entries.first { $0.name == hovered } }

    func pointAt(_ n: String?) { if hovered != n { hovered = n } }

    func pick(_ n: String?) {
        guard deck.sheet == nil, n != selected else { return }
        if deck.revealed != nil { deck.hide() }
        if deck.pendingDelete != nil { deck.pendingDelete = nil }
        withAnimation(ease(0.22)) { selected = n }
        hovered = nil
        focusSky()
    }

    /// Follows what search, the menus and the other shared panels ask the deck to do.
    func follow(sheet: Deck.Sheet?) {
        switch sheet {
        case .add: draftName = ""; draftValue = ""; moved = nil; picked = false; lit = nil
        case .replace(let n): draftValue = ""; if selected != n { selected = n }
        case .importKeys: break
        case nil: draftValue = ""; draftName = ""; moved = nil; focusSky()
        }
    }
    func follow(key n: String?) { if let n, selected != n, deck.sheet == nil { withAnimation(ease(0.22)) { selected = n } } }

    /// Gives the arrow keys back to the sky. The second look is for a text field that lets go a moment later.
    func focusSky() {
        for wait in [0, 0.15] {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self, let s = sky, deck.sheet == nil, deck.panel == nil, deck.renaming == nil, s.window?.firstResponder !== s else { return }
                s.window?.makeFirstResponder(s)
            }
        }
    }

    /// A field that has only just appeared can miss its request for focus. If so, hand it over directly.
    func takeFocus(_ set: (Bool) -> Void) async {
        set(true)
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled, let w = sky?.window, !(w.firstResponder is NSTextView) else { return }
            func field(_ v: NSView) -> NSTextField? { (v as? NSTextField).flatMap { $0.isEditable && !$0.isHidden ? $0 : nil } ?? v.subviews.lazy.compactMap(field).first }
            if let f = w.contentView.flatMap(field) { w.makeFirstResponder(f) }
        }
    }

    func show(_ e: KeyEntry) { pick(e.name); Task { await deck.toggleReveal(e) } }
    func copy(_ e: KeyEntry) { Task { await deck.copy(e) } }
    func test(_ e: KeyEntry) {
        Task { await deck.test(e) }
    }
    func askDelete(_ e: KeyEntry) { pick(e.name); withAnimation(ease(0.2)) { deck.pendingDelete = e } }
    func confirmDelete() {
        guard let e = deck.pendingDelete else { return }
        withAnimation(ease(0.25)) { deck.pendingDelete = nil; selected = nil }
        deck.delete(e.name); focusSky()
    }
    func startAdd() { guard deck.sheet == nil else { return }; deck.hide(); deck.pendingDelete = nil; withAnimation(ease(0.22)) { deck.sheet = .add } }
    func startReplace(_ e: KeyEntry) { pick(e.name); deck.hide(); withAnimation(ease(0.22)) { deck.sheet = .replace(e.name) } }
    func closeForm() { withAnimation(ease(0.22)) { deck.sheet = nil }; focusSky() }
    func rename(_ e: KeyEntry) { deck.renaming = e }

    // MARK: the world being formed

    var cleanName: String { KeyName.forSaving(draftName) }

    /// A key landed in the box for names. Hides it, and settles the name when it's clear whose key it is.
    func rescue(_ k: PastedKey) {
        guard deck.sheet == .add else { return }
        if !k.value.isEmpty { draftValue = k.value }
        draftName = k.name; moved = k
        withAnimation(ease(0.18)) { picked = !k.name.isEmpty }
    }
    /// Names the service from a key pasted into the key box, unless a name is being typed.
    func recognize() {
        let v = draftValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard deck.sheet == .add, !picked, draftName.isEmpty, v.count >= 16 else { return }
        let guess = KeyImport.guessName(v)
        if !guess.isEmpty { withAnimation(ease(0.18)) { draftName = guess; picked = true } }
    }
    var draftForm: Float {
        let v = draftValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if deck.sheet == .add, !picked { return lit == nil ? 0.04 : 0.16 }
        if !KeyFile.validName(cleanName) { return 0.06 }
        if v.isEmpty { return 0.40 }
        return Provider.of(cleanName).problem(with: v) == nil ? 0.86 : 0.55
    }

    // MARK: keys

    func key(_ e: NSEvent) -> Bool {
        let cmd = e.modifierFlags.contains(.command)
        if e.modifierFlags.contains(.control) || e.modifierFlags.contains(.option) { return false }
        if deck.sheet != nil || deck.panel != nil || deck.renaming != nil { return false }
        switch e.keyCode {
        case 53:
            if deck.pendingDelete != nil { withAnimation(ease(0.2)) { deck.pendingDelete = nil } } else if deck.revealed != nil { deck.hide() } else { pick(nil) }
            return true
        case 124, 125: if cmd { return false }; move(1); return true
        case 123, 126: if cmd { return false }; move(-1); return true
        case 36, 76: guard deck.pendingDelete == nil, let c = current else { return true }; copy(c); return true
        case 49 where !cmd: guard deck.pendingDelete == nil, let c = current else { return true }; show(c); return true
        case 51, 117: if let c = current { askDelete(c) }; return true
        default: break
        }
        guard !cmd, let ch = e.charactersIgnoringModifiers, ch.count == 1, ch.first!.isLetter || ch.first!.isNumber else { return false }
        if Date().timeIntervalSince(typedAt) > 0.9 { typed = "" }
        typed += ch.lowercased(); typedAt = Date()
        if let m = deck.entries.first(where: { deck.title($0.name).lowercased().hasPrefix(typed) }) ?? deck.entries.first(where: { $0.name.lowercased().contains(typed) }) { pick(m.name) }
        return true
    }
    private func move(_ d: Int) {
        let n = deck.entries.count; guard n > 0 else { return }
        guard let i = deck.entries.firstIndex(where: { $0.name == selected }) else { pick(deck.entries[d > 0 ? 0 : n - 1].name); return }
        pick(deck.entries[(i + d + n) % n].name)
    }

    // MARK: small pictures of worlds

    func skyReady(_ r: SkyRenderer?) { renderer = r; skyWorks = r != nil; refreshPortraits() }
    func refreshPortraits() {
        guard let renderer else { return }
        var out: [String: NSImage] = [:]
        for e in deck.entries {
            let bad = OrbitKeyStatus(e, deck.info[e.name]).badFormat, id = e.name + (bad ? "!" : "")
            if BrandIcons.has(e.name) { continue }      // these show their logo
            out[id] = portraits[id] ?? renderer.portrait(WorldSpec.of(e.name), storm: bad, points: 20)
        }
        portraits = out
    }
}
