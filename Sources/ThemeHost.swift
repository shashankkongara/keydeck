import SwiftUI

/// Shows the chosen theme, with the panels every theme shares on top.
struct ThemeHost: View {
    @ObservedObject var deck: Deck
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var vault = VaultFlow.shared
    @ObservedObject private var held = HeldSave.shared
    @State private var shown = Prefs.shared.theme       // trails prefs.theme while the veil is closed
    @State private var veil: AppTheme?
    @State private var curtain: Task<Void, Never>?
    @State private var dropping = false
    @FocusState private var onTop: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce

    private enum Layer: Equatable { case error(String), note(String), rename(KeyEntry), importing([ImportCandidate]), palette, radar, locked, vault, olderCode
        /// The same panel keeps its place, and what was typed in it, when another opens on top.
        var id: String { switch self { case .error: "error"; case .note: "note"; case .rename: "rename"; case .importing: "importing"; case .palette: "palette"; case .radar: "radar"; case .locked: "locked"; case .vault: "vault"; case .olderCode: "olderCode" } }
    }

    private var layer: Layer? {
        if let e = deck.error { return .error(e) }
        if let n = deck.note, deck.panel != .vault { return .note(n) }       // the vault's own screens show it themselves
        if deck.saveNeedsNewCode, deck.isOpen { return .olderCode }
        if deck.panel == .vault { return deck.isOpen ? .vault : nil }
        if let k = deck.renaming { return .rename(k) }
        if case .importKeys(let found)? = deck.sheet { return .importing(found) }
        switch deck.panel { case .palette: return .palette; case .radar: return .radar; case .locked: return deck.locked.isEmpty ? nil : .locked; case .vault, nil: return nil }
    }
    /// A form that waits underneath, so nothing typed in it is lost.
    private var under: Layer? {
        switch layer {
        case .error, .note, .olderCode, .vault:
            if case .importKeys(let found)? = deck.sheet { return .importing(found) }
            if !deck.locked.isEmpty, deck.panel == .locked || held.panel == .locked { return .locked }
            return layer != .vault && deck.panel == .vault && deck.isOpen ? .vault : nil
        default: return nil
        }
    }
    private var layers: [Layer] { [under, layer].compactMap { $0 } }

    private var still: Bool { reduce || prefs.motion == .still }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                if case .trouble(let why) = deck.vault { VaultTroubleScreen(deck: deck, message: why) } else if deck.isOpen { theme.id(shown) } else { LockScreen(deck: deck) }
                DeckNotice(deck: deck)
            }
                .disabled(layer != nil)         // also keeps the theme's own shortcuts from firing underneath
                .accessibilityHidden(layer != nil)
            ForEach(layers, id: \.id) { l in panel(l).disabled(l != layer).accessibilityHidden(l != layer).transition(.opacity) }
            if dropping { DropHint().transition(.opacity) }
            if let veil { PanelSkin.of(veil).base.ignoresSafeArea().transition(.opacity).accessibilityHidden(true) }
        }
        #if PRACTICE
        .overlay(alignment: .top) {
            Text("Practice: made-up keys").font(.system(size: 11, weight: .bold)).foregroundStyle(.black).padding(.horizontal, 10).frame(height: 20)
                .background(Capsule().fill(.yellow)).padding(.top, 6).allowsHitTesting(false)
        }
        #endif
        .skinned()
        .animation(still ? nil : .snappy(duration: 0.2), value: layer)
        .animation(still ? nil : .easeOut(duration: 0.15), value: dropping)
        .background { paste }
        .background { ForgetsWindow() }
        .onPasteCommand(of: [.utf8PlainText, .plainText]) { _ in if clear { deck.pasteFromClipboard() } }     // from the Edit menu
        .onDrop(of: [.fileURL, .plainText], delegate: KeysDrop(open: clear, over: $dropping, take: take))
        .onChange(of: deck.locked) { if deck.locked.isEmpty, deck.panel == .locked { deck.panel = nil } }      // fixed while the list was open
        .onAppear { if deck.isOpen { deck.lock() }; if NSApp.isActive { deck.arrived() } }       // every opening of the window asks again
        .onChange(of: deck.isOpen) { if deck.isOpen { vault.unlocked(deck) } else { held.locked(); vault.locked() } }
        .onChange(of: deck.entries) { old, new in if !old.isEmpty, !new.isEmpty { CopyReminder.shared.changed(deck) } }
        .onChange(of: deck.saveNeedsNewCode) { if deck.saveNeedsNewCode { held.asked() } }
        .onChange(of: deck.panel) { old, new in if old == .vault, new != .vault, deck.isOpen { vault.left() } }
        .onChange(of: clear) { if !clear { dropping = false } }
        .onChange(of: prefs.theme) { change(to: prefs.theme) }
        .preferredColorScheme(PanelSkin.now.isLight ? .light : .dark)
    }

    @ViewBuilder private var theme: some View {
        switch shown {
        case .holographic: DeckView(deck: deck)
        case .orbit: OrbitDeckView(deck: deck)
        case .console: ConsoleDeckView(deck: deck)
        case .rack: RackDeckView(deck: deck)
        }
    }

    /// The new theme's color closes over the old one, the themes swap behind it, and it opens again.
    private func change(to next: AppTheme) {
        curtain?.cancel()
        guard !still, next != shown else { shown = next; veil = nil; return }
        curtain = Task {
            withAnimation(.easeIn(duration: 0.14)) { veil = next }
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            shown = next
            try? await Task.sleep(for: .milliseconds(130))      // room for its first frame
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.28)) { veil = nil }
        }
    }

    // MARK: pasting and dropping keys

    /// Nothing is open that a paste or a drop could belong to instead.
    private var clear: Bool { deck.isOpen && !deck.inTrouble && layer == nil && deck.sheet == nil && deck.pendingDelete == nil }

    /// Command-V anywhere in the window. In a text box it's an ordinary paste.
    private var paste: some View {
        Button("Paste keys") {
            if NSApp.keyWindow?.firstResponder is NSText { NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil) }
            else if clear { deck.pasteFromClipboard() }
        }
        .keyboardShortcut("v").opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
    }

    private func take(_ items: [NSItemProvider]) {
        Task {
            var parts: [String] = []
            for item in items {
                switch await Dropped.text(from: item) {
                case .success(let t): parts.append(t)
                case .failure(let why): deck.show(why.message); return
                }
            }
            if clear { deck.offerImport(parts.joined(separator: "\n")) }
        }
    }

    // MARK: panels

    private func panel(_ l: Layer) -> some View {
        let shut = { close(l) }
        return ZStack(alignment: l == .palette ? .top : .center) {
            Color.black.opacity(PanelSkin.now.isLight ? 0.42 : 0.58).ignoresSafeArea().contentShape(Rectangle())
                .onTapGesture { if outside(l) { close(l) } }
                .accessibilityLabel("Close").accessibilityAddTraits(.isButton).accessibilityHidden(!outside(l))
            Group {
                switch l {
                case .palette: PaletteView(deck: deck, close: shut).padding(.top, 60).padding(.bottom, 14)
                case .radar: RadarView(deck: deck, close: shut).padding(.vertical, 16)
                case .importing(let found): ImportPanel(deck: deck, found: found, skipped: deck.skippedNames, close: shut).id(found.map(\.name)).padding(.vertical, 16)
                case .locked: LockedPanel(locked: deck.locked, file: deck.file.url, encrypted: deck.vault == .on, replace: { deck.save($0, $1) }, close: shut).padding(.vertical, 16)
                case .vault: VaultPanel(deck: deck, flow: vault).padding(.vertical, 14)
                case .rename(let k): RenamePanel(deck: deck, entry: k, close: shut).id(k.name)
                case .note(let m): NotePanel(message: m, close: shut)
                case .error(let m): ErrorPanel(message: m, close: shut)
                case .olderCode: OlderCodePanel(deck: deck)
                }
            }.padding(.horizontal, 24)
        }
        .focusable().focusEffectDisabled().focused($onTop)      // so arrow keys and Escape stay up here
        .onAppear { if l != .palette { onTop = true } }
        .onExitCommand(perform: shut)
    }

    /// A click outside closes what holds no typing.
    private func outside(_ l: Layer) -> Bool { l == .palette || l == .radar || l == .locked }

    private func close(_ l: Layer) {
        switch l {
        case .error: deck.error = nil
        case .note: deck.note = nil
        case .rename: deck.renaming = nil
        case .importing: deck.sheet = nil
        case .vault: vault.close(deck)
        case .olderCode: held.goBack(deck)
        default: deck.panel = nil
        }
    }

    /// Each theme's own choices, for Settings.
    static func options(_ t: AppTheme) -> [ThemeOption] {
        switch t { case .holographic: HoloOptions.all; case .orbit: OrbitOptions.all; case .console: ConsoleOptions.all; case .rack: RackOptions.all }
    }
}
