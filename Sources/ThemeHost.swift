import SwiftUI

/// Shows the chosen theme, with the panels every theme shares on top.
struct ThemeHost: View {
    @ObservedObject var deck: Deck
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var notice = LockedNotice.shared
    @State private var shown = Prefs.shared.theme       // trails prefs.theme while the veil is closed
    @State private var veil: AppTheme?
    @State private var curtain: Task<Void, Never>?
    @State private var dropping = false
    @FocusState private var onTop: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce

    private enum Layer: Equatable { case error(String), rename(KeyEntry), importing([ImportCandidate]), palette, radar, locked }

    private var layer: Layer? {
        if let e = deck.error { return .error(e) }
        if let k = deck.renaming { return .rename(k) }
        if case .importKeys(let found)? = deck.sheet { return .importing(found) }
        switch deck.panel { case .palette: return .palette; case .radar: return .radar; case .locked: return deck.locked.isEmpty ? nil : .locked; case nil: return nil }
    }

    private var still: Bool { reduce || prefs.motion == .still }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                theme.id(shown)
                if notice.shows(deck.locked) { LockedBar(locked: deck.locked, open: { deck.panel = .locked }, putAway: { notice.putAway(deck.locked) }).transition(.opacity) }
            }
                .disabled(layer != nil)         // also keeps the theme's own shortcuts from firing underneath
                .accessibilityHidden(layer != nil)
            if let layer { panel(layer).transition(.opacity) }
            if dropping { DropHint().transition(.opacity) }
            if let veil { PanelSkin.of(veil).base.ignoresSafeArea().transition(.opacity).accessibilityHidden(true) }
        }
        .skinned()
        .animation(still ? nil : .snappy(duration: 0.2), value: layer)
        .animation(still ? nil : .easeOut(duration: 0.15), value: dropping)
        .background { paste }
        .background { ForgetsWindow() }
        .onPasteCommand(of: [.utf8PlainText, .plainText]) { _ in if clear { deck.pasteFromClipboard() } }     // from the Edit menu
        .onDrop(of: [.fileURL, .plainText], delegate: KeysDrop(open: clear, over: $dropping, take: take))
        .onChange(of: deck.locked) { if deck.locked.isEmpty, deck.panel == .locked { deck.panel = nil } }      // fixed while the list was open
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
    private var clear: Bool { layer == nil && deck.sheet == nil && deck.pendingDelete == nil }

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
        ZStack(alignment: l == .palette ? .top : .center) {
            Color.black.opacity(PanelSkin.now.isLight ? 0.42 : 0.58).ignoresSafeArea().contentShape(Rectangle())
                .onTapGesture { if outside(l) { close() } }
                .accessibilityLabel("Close").accessibilityAddTraits(.isButton).accessibilityHidden(!outside(l))
            Group {
                switch l {
                case .palette: PaletteView(deck: deck, close: close).padding(.top, 60).padding(.bottom, 14)
                case .radar: RadarView(deck: deck, close: close).padding(.vertical, 16)
                case .importing(let found): ImportPanel(deck: deck, found: found, skipped: deck.skippedNames, close: close).id(found.map(\.name)).padding(.vertical, 16)
                case .locked: LockedPanel(locked: deck.locked, file: deck.file.url, replace: { deck.save($0, $1) }, close: close).padding(.vertical, 16)
                case .rename(let k): RenamePanel(deck: deck, entry: k, close: close).id(k.name)
                case .error(let m): ErrorPanel(message: m, close: close)
                }
            }.padding(.horizontal, 24)
        }
        .focusable().focusEffectDisabled().focused($onTop)      // so arrow keys and Escape stay up here
        .onAppear { if l != .palette { onTop = true } }
        .onExitCommand(perform: close)
    }

    /// A click outside closes what holds no typing.
    private func outside(_ l: Layer) -> Bool { l == .palette || l == .radar || l == .locked }

    private func close() {
        switch layer {
        case .error: deck.error = nil
        case .rename: deck.renaming = nil
        case .importing: deck.sheet = nil
        default: deck.panel = nil
        }
    }

    /// Each theme's own choices, for Settings.
    static func options(_ t: AppTheme) -> [ThemeOption] {
        switch t { case .holographic: HoloOptions.all; case .orbit: OrbitOptions.all; case .console: ConsoleOptions.all; case .rack: RackOptions.all }
    }
}
