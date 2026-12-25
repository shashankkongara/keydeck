import SwiftUI

/// The main window: a living background and a deck of cards. ThemeHost adds the panels every theme shares.
struct DeckView: View {
    @ObservedObject var deck: Deck
    @State private var hovered: String?
    @State private var selected: String?
    @State private var showsFocus = false     // only after an arrow key, so clicks don't draw a ring
    @State private var dealt = false
    @FocusState private var deckFocused: Bool
    @Pace private var pace
    @ObservedObject private var prefs = Prefs.shared
    private var calm: Bool { pace == .still }

    private var tint: [Color] { (hovered ?? (showsFocus ? selected : nil)).map { Provider.of($0).colors } ?? [] }

    var body: some View {
        stage
        .overlay(alignment: .bottom) { toast }
        .foregroundStyle(.white)
        .frame(minWidth: 720, maxWidth: .infinity, minHeight: 520, maxHeight: .infinity)
        .tracksFoilLight()
        .background { DeckBackdrop(tint: tint, pulse: deck.celebrate) }
        .confirmationDialog("Delete the \(deck.pendingDelete.map { deck.title($0.name) } ?? "") key?",
                            isPresented: .init(get: { deck.pendingDelete != nil }, set: { if !$0 { deck.pendingDelete = nil } }),
                            presenting: deck.pendingDelete) { e in
            Button("Delete key", role: .destructive) { deck.delete(e.name) }
        } message: { e in Text("This removes \(e.name) from your \(deck.place) and can't be undone. Anything using it will stop working.") }
        .onChange(of: deck.panel) { if deck.panel == nil { deckFocused = true } }
        .onChange(of: deck.sheet) { if deck.sheet == nil { deckFocused = true } }
        .onChange(of: deck.renaming) { if deck.renaming == nil { deckFocused = true } }
        .onChange(of: deck.error) { if deck.error == nil { deckFocused = true } }
        .onChange(of: deck.note) { if deck.note == nil { deckFocused = true } }
        .onChange(of: deck.entries) {
            if let s = selected, !deck.entries.contains(where: { $0.name == s }) { selected = nil }
            if let h = hovered, !deck.entries.contains(where: { $0.name == h }) { hovered = nil }
        }
        .onChange(of: deck.toast) { if let t = deck.toast { AccessibilityNotification.Announcement(t).post() } }
        .preferredColorScheme(.dark)
    }

    private var stage: some View {
        ZStack {
            VStack(spacing: 0) {
                DeckHeader(deck: deck)
                if deck.entries.isEmpty {
                    DeckEmpty(add: { deck.sheet = .add }, paste: deck.pasteFromClipboard)
                } else { cards }
                DeckFooter(hasKeys: !deck.entries.isEmpty, encrypted: deck.vault == .on)
            }
            .disabled(deck.ownSheet != nil).accessibilityHidden(deck.ownSheet != nil)
            form
        }
        .animation(calm ? nil : .snappy(duration: 0.2), value: deck.ownSheet?.id)
    }
    /// In this window rather than a sheet of its own, so ThemeHost's questions can open above it.
    @ViewBuilder private var form: some View {
        if let s = deck.ownSheet {
            Color.black.opacity(0.58).ignoresSafeArea().contentShape(Rectangle()).onTapGesture {}.accessibilityHidden(true).transition(.opacity)
            KeySheet(deck: deck, replacing: replacing(s)).id(s.id).padding(.horizontal, 12)
                .transition(calm ? .opacity : .scale(scale: 0.97).combined(with: .opacity))
        }
    }
    private func replacing(_ s: Deck.Sheet) -> String? { if case .replace(let n) = s { return n }; return nil }

    // MARK: cards

    private var cards: some View {
        GeometryReader { geo in
            let side: CGFloat = 26, slot = deck.entries.count <= 2
            let room = CGSize(width: geo.size.width - side * 2, height: geo.size.height - 24)
            let m = DeckMetrics(count: deck.entries.count + (slot ? 1 : 0), in: room, cards: prefs.text(HoloOptions.cards), textScale: prefs.textScale)
            ScrollViewReader { scroller in
                ScrollView {
                    TimelineView(.everyMinute) { time in
                        DeckLayout(metrics: m) {
                            ForEach(Array(deck.entries.enumerated()), id: \.element.name) { i, e in
                                card(e, m, time.date).modifier(DealIn(dealt: dealt, index: i, from: pile(m, i, geo.size)))
                                    .transition(calm ? .opacity : .scale(scale: 0.8).combined(with: .opacity))
                            }
                            if slot { EmptySlot(size: m.card) { deck.sheet = .add }.modifier(DealIn(dealt: dealt, index: deck.entries.count, from: pile(m, deck.entries.count, geo.size))) }
                        }
                        .animation(pace.spring(0.35, bounce: 0.15), value: deck.entries.map(\.name))
                        .animation(pace.spring(0.35, bounce: 0.1), value: m)
                    }
                    .padding(.horizontal, side).padding(.vertical, 12)
                    .frame(minHeight: geo.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .mask(VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 12)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 12)
                })
                .focusable().focused($deckFocused).focusEffectDisabled()
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat]) { press in
                    let move: DeckMetrics.Move = press.key == .leftArrow ? .left : press.key == .rightArrow ? .right : press.key == .upArrow ? .up : .down
                    return step(move, m, scroller)
                }
                .onKeyPress(.return) { act { e in Task { await deck.copy(e) } } }
                .onKeyPress(.space) { act { e in Task { await deck.toggleReveal(e) } } }
                .onKeyPress(.escape) {
                    guard deck.revealed != nil else { return .ignored }
                    deck.hide(); return .handled
                }
                .onChange(of: deck.revealed) { _, name in     // shown from search, it may be off screen
                    if let name { withAnimation(calm ? nil : .snappy(duration: 0.25)) { scroller.scrollTo(name) } }
                }
            }
        }
        .onAppear { deckFocused = true; dealt = true }
    }

    private func card(_ e: KeyEntry, _ m: DeckMetrics, _ now: Date) -> some View {
        KeyCard(entry: e, title: deck.title(e.name), info: deck.info[e.name], revealed: deck.revealed == e.name, testing: deck.testing.contains(e.name),
                focused: showsFocus && deckFocused && selected == e.name, size: m.card, now: max(now, .now),
                actions: .init(reveal: { pick(e); Task { await deck.toggleReveal(e) } },
                               copy: { pick(e); Task { await deck.copy(e) } },
                               test: { pick(e); Task { await deck.test(e) } },
                               replace: { pick(e); deck.sheet = .replace(e.name) },
                               rename: { pick(e); deck.renaming = e },
                               delete: { pick(e); deck.pendingDelete = e }),
                hovering: { h in if h { hovered = e.name } else if hovered == e.name { hovered = nil } })
            .onTapGesture { pick(e) }
            .id(e.name)
    }

    /// From a card's place to the pile it is dealt from, below the middle of the window.
    private func pile(_ m: DeckMetrics, _ i: Int, _ size: CGSize) -> CGSize {
        let o = m.origin(i)
        return CGSize(width: m.width / 2 - m.card.width / 2 - o.x, height: size.height - o.y)
    }

    private func pick(_ e: KeyEntry) { selected = e.name; showsFocus = false; deckFocused = true }

    private func act(_ body: (KeyEntry) -> Void) -> KeyPress.Result {
        guard let e = deck.entries.first(where: { $0.name == selected }) else { return .ignored }
        showsFocus = true; body(e); return .handled
    }

    private func step(_ move: DeckMetrics.Move, _ m: DeckMetrics, _ scroller: ScrollViewProxy) -> KeyPress.Result {
        let e = deck.entries
        guard !e.isEmpty else { return .ignored }
        let i = e.firstIndex { $0.name == selected }
        let next = i.map { m.neighbor(of: $0, move).map { min($0, e.count - 1) } ?? $0 } ?? 0
        selected = e[next].name; showsFocus = true
        withAnimation(calm ? nil : .snappy(duration: 0.2)) { scroller.scrollTo(e[next].name, anchor: .center) }
        return .handled
    }

    // MARK: things on top

    @ViewBuilder private var toast: some View {
        if let t = deck.toast {
            HoloText(t, .label, 13, .semibold).foregroundStyle(Theme.ink)
                .padding(.horizontal, 18).frame(height: 32)
                .background(Capsule().fill(.white.opacity(0.96)).shadow(color: .black.opacity(0.5), radius: 14, y: 6))
                .padding(.bottom, 5).transition(calm ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .allowsHitTesting(false)
        }
    }

}

private extension Deck {
    /// The forms this theme draws itself. ThemeHost shows an import.
    var ownSheet: Sheet? { if case .importKeys? = sheet { nil } else { sheet } }
}

/// Keeps the save pulse to itself so the cards don't redraw with it.
private struct DeckBackdrop: View {
    let tint: [Color]
    let pulse: Int
    @State private var energy = 0.0
    @State private var last: [Color] = []       // the room keeps the last card's color
    @ObservedObject private var prefs = Prefs.shared
    @Pace private var pace
    var body: some View {
        AuroraBackground(tint: tint.isEmpty ? last : tint, energy: energy, style: Backdrop(rawValue: prefs.text(HoloOptions.background)) ?? .follow)
            .ignoresSafeArea().accessibilityHidden(true)
            .onChange(of: tint) { if !tint.isEmpty { last = tint } }
            .task(id: pulse) {
                guard pulse > 0, pace != .still else { return }
                energy = pace == .gentle ? 0.5 : 1
                try? await Task.sleep(for: .milliseconds(450))
                energy = 0
            }
    }
}

private struct DeckHeader: View {
    @ObservedObject var deck: Deck
    @ObservedObject private var prefs = Prefs.shared
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        // Words give way to symbols when a chosen font or larger text needs the room.
        ViewThatFits(in: .horizontal) {
            bar(search: 150, radar: true, add: true)
            bar(search: 118, radar: false, add: true)
            bar(search: nil, radar: false, add: true)
            bar(search: nil, radar: false, add: false)
        }
        .animation(.easeOut(duration: 0.2), value: deck.unlocked)
        .padding(.horizontal, 26).padding(.top, 8).padding(.bottom, 6)
    }

    private func bar(search: CGFloat?, radar: Bool, add: Bool) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                DeckWordmark()
                HStack(spacing: 8) {
                    HoloText(deck.entries.isEmpty ? "No keys yet" : deck.entries.count == 1 ? "1 key" : "\(deck.entries.count) keys", .label, 13)
                        .foregroundStyle(Theme.dim)
                    if deck.unlocked {
                        Button(action: deck.lock) { HStack(spacing: 5) { Image(systemName: "lock.open.fill").font(.system(size: 11, weight: .medium)); HoloText("Unlocked. Lock now", .label, 12, .medium) } }
                            .buttonStyle(.plain).foregroundStyle(Theme.warn).transition(.opacity)
                            .help("Showing and copying don't need Touch ID right now. Click to lock")
                    }
                }.frame(height: HoloText.height(13))
            }.fixedSize()
            Spacer(minLength: 8)
            Button { deck.panel = .palette } label: {
                if let search {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Theme.dim)
                        HoloText("Search", .label, 13, .medium).foregroundStyle(Theme.dim)
                        Spacer(minLength: 4)
                        KeyCap("⌘K")
                    }.frame(minWidth: search - 24, idealWidth: search, maxWidth: 210)
                } else { Image(systemName: "magnifyingglass") }
            }.buttonStyle(Glass(padding: search == nil ? 0 : 13)).help("Find a key or an action (⌘K)").accessibilityLabel("Search keys and actions")
            Button { deck.panel = .radar } label: {
                if radar { HoloLabel("Leak Radar", "dot.radiowaves.left.and.right") } else { Image(systemName: "dot.radiowaves.left.and.right") }
            }.buttonStyle(Glass(padding: radar ? 13 : 0)).help("Leak Radar: look for copies of your keys in a folder").accessibilityLabel("Leak Radar")
            Button { openSettings() } label: { Image(systemName: "gearshape.fill") }
                .buttonStyle(Glass(padding: 0)).help("Settings (⌘,)").accessibilityLabel("Settings")
            Button { deck.sheet = .add } label: {
                if add { HoloLabel("Add key", "plus") } else { Image(systemName: "plus") }
            }.buttonStyle(Pill()).help("Add a key (⌘N)").accessibilityLabel("Add key")
        }
    }
}

private struct DeckFooter: View {
    let hasKeys: Bool
    var encrypted = false
    @ObservedObject private var prefs = Prefs.shared
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                promise.fixedSize()
                Spacer(minLength: 24)
                if hasKeys { Group { KeyCap("return"); HoloText("Copy", .label, 12); KeyCap("space").padding(.leading, 6); HoloText("Show", .label, 12) }.accessibilityHidden(true) }
            }
            HStack { promise; Spacer(minLength: 0) }
        }
        .foregroundStyle(Theme.dim)
        .padding(.horizontal, 26).frame(height: 38)
    }
    private var promise: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.fill").font(.system(size: 12))
            HoloText(encrypted ? "Keys are encrypted on this Mac. A key is only sent to its own service, when you click Test." : "Keys stay in a private file on this Mac. A key is only sent to its own service, when you click Test.", .label, 12)
        }
    }
}
