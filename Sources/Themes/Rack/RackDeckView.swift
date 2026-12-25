import SwiftUI

/// Colors and type for the parts drawn in SwiftUI.
@MainActor enum RackInk {
    nonisolated static let foil = Color(hex: 0xFFE9BE), dark = Color(hex: 0x24150A), soft = Color(hex: 0x5B4128)
    nonisolated static let paper = Color(hex: 0xF3E8CF), line = Color(hex: 0xB79B70), red = Color(hex: 0x8A1D12), green = Color(hex: 0x2C5A1C)

    /// For running text and fields. Single lines use RackText, which fits any font exactly.
    static func ui(_ s: CGFloat, _ w: Font.Weight = .semibold) -> Font {
        body(.label, s) ?? .custom("Avenir Next", size: max(11, Prefs.shared.scaled(s))).weight(w)
    }
    static func code(_ s: CGFloat) -> Font { body(.code, s) ?? .system(size: Prefs.shared.scaled(s), weight: .medium, design: .monospaced) }
    /// The chosen font with its capitals at the usual height, kept from opening the lines too far.
    private static func body(_ r: FontRole, _ s: CGFloat) -> Font? {
        guard let f = Prefs.shared.nsFont(r, 100, .medium) else { return nil }
        let want = max(11, Prefs.shared.scaled(s)), cap = f.capHeight > 20 ? f.capHeight : 70, tall = f.ascender - f.descender + f.leading
        guard tall < 200 else { return nil }      // long swashes run into the lines around them
        let z = max(11, min(want * 70 / cap, want * 1.35, want * 230 / max(1, tall)))
        return Font(RackType.sized(f, z) as CTFont)
    }
}

struct RackDeckView: View {
    @ObservedObject var deck: Deck
    @ObservedObject private var prefs = Prefs.shared
    @State private var rack = RackScene()
    @State private var selected: String?
    @State private var lifted: String?
    @State private var settled = false
    @State private var ready = false
    @FocusState private var focus: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var px

    private var modal: Bool { deck.sheet != nil || deck.pendingDelete != nil || deck.panel != nil || deck.renaming != nil || deck.error != nil || deck.note != nil }
    private var still: Bool { reduceMotion || prefs.motion == .still }
    private var liftedEntry: KeyEntry? { deck.entries.first { $0.name == lifted } }
    private var current: KeyEntry? { deck.entries.first { $0.name == lifted ?? selected } }

    var body: some View {
        GeometryReader { g in
            let l = RackLayout(size: g.size, count: deck.entries.count)
            ZStack(alignment: .topLeading) {
                RackView(rack: rack, want: want(g.size)).accessibilityHidden(true)
                if !ready { RackCover(layout: l, wall: prefs.text(RackOptions.wall)).transition(.opacity) }
                hooks(l).disabled(lifted != nil || modal)
                if deck.entries.isEmpty { empty(l) }
                Beam(deck: deck, width: g.size.width).disabled(modal)
                if lifted != nil || modal {
                    Color.black.opacity(0.001).contentShape(Rectangle()).onTapGesture { if !modal { putBack() } }
                        .padding(.top, RackSize.header).accessibilityHidden(true)
                }
                if let e = liftedEntry, settled, deck.sheet == nil {
                    TagBack(deck: deck, entry: e, layout: l, still: still, press: { rack.pressed = $0 }, putBack: putBack).id(e.name).transition(.opacity)
                }
                sheet(l)
                if let e = deck.pendingDelete { DeleteCard(place: deck.place, title: deck.title(e.name), entry: e, layout: l, cancel: { deck.pendingDelete = nil }, confirm: { remove(e) }).transition(.opacity) }
                if let t = deck.toast { Slip(text: t, width: g.size.width).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 16) }
            }
            .transaction { if still { $0.animation = nil } }
        }
        .ignoresSafeArea()
        #if DEV
        .background(RackTestWindow())
        #endif
        .onContinuousHover { hover($0) }
        .modifier(Keys(view: self))
        .modifier(Wiring(view: self))
        .preferredColorScheme(.dark)
    }

    /// Everything the 3D wall depends on, in one value.
    private func want(_ size: CGSize) -> RackScene.Want {
        .init(size: size, px: px, keys: deck.entries.map { .init(name: $0.name, title: deck.title($0.name), status: .of($0, deck.info[$0.name])) }, look: RackLook(prefs))
    }
    private func hover(_ p: HoverPhase) {
        #if DEV
        if RackHarness.on { return }
        #endif
        if case .active(let p) = p { rack.pointerMoved(p) } else { rack.pointerMoved(nil) }
    }

    private struct Keys: ViewModifier {
        let view: RackDeckView
        func body(content: Content) -> some View {
            content.focusable().focused(view.$focus).focusEffectDisabled()
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { view.arrow($0.key) }
                .onKeyPress(.return) { view.act(view.copy) }
                .onKeyPress(.space) { view.act(view.show) }
                .onKeyPress(keys: [.delete, .deleteForward, KeyEquivalent("\u{7F}")]) { _ in view.act(view.askDelete) }
                .onKeyPress(.escape) { guard !view.modal, view.lifted != nil else { return .ignored }; view.putBack(); return .handled }
        }
    }
    private func act(_ f: (KeyEntry) -> Void) -> KeyPress.Result {
        guard !modal, let e = current else { return .ignored }
        f(e); return .handled
    }
    private func copy(_ e: KeyEntry) { Task { await deck.copy(e) } }
    private func show(_ e: KeyEntry) { lift(e.name); Task { await deck.toggleReveal(e) } }
    private func askDelete(_ e: KeyEntry) { deck.pendingDelete = e }

    private struct Wiring: ViewModifier {
        let view: RackDeckView
        func body(content: Content) -> some View {
            let a = content.onAppear(perform: view.start).onDisappear { view.rack.close() }
                .onChange(of: view.deck.entries.map(\.name)) { (_: [String], n: [String]) in view.keysChanged(n) }
            let b = a.onChange(of: view.selected) { (_: String?, s: String?) in view.rack.selected = s }
                .onChange(of: view.deck.revealed) { (_: String?, r: String?) in view.revealChanged(r) }
                .onChange(of: view.lifted) { (_: String?, n: String?) in view.liftChanged(n) }
            let c = b.onChange(of: view.deck.sheet) { (_: Deck.Sheet?, s: Deck.Sheet?) in view.sheetChanged(s) }
            return c.onChange(of: view.modal) { (_: Bool, m: Bool) in if !m { view.takeFocus() } }
                .onChange(of: view.still, initial: true) { (_: Bool, s: Bool) in view.rack.still = s }
        }
    }
    /// Takes the keyboard back once every sheet and shared panel is gone. They let go of it a moment after they close, so ask again.
    private func takeFocus() {
        Task {
            for wait in [30, 120, 250] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard !modal else { return }
                if !focus { focus = true }
            }
        }
    }
    /// Search can show a key that's still on its hook. Take it down first.
    private func revealChanged(_ r: String?) {
        if let r, r != lifted { keyboard = true; selected = r; lifted = r } else { rack.shown = r != nil }
    }
    private func liftChanged(_ n: String?) { rack.lifted = n; rack.shown = n != nil && deck.revealed == n }
    private func sheetChanged(_ s: Deck.Sheet?) {
        switch s {
        case .add: putBack(); rack.draft("")
        case .replace(let n): rack.draft(nil); lift(n)
        case .importKeys: putBack(); rack.draft(nil)
        case nil: rack.draft(nil)
        }
    }
    private func keysChanged(_ names: [String]) {
        if let n = lifted, !names.contains(n) { lifted = nil }
        if let n = selected, !names.contains(n) { selected = nil }
    }

    // MARK: the wall

    private func hooks(_ l: RackLayout) -> some View {
        ScrollView(.vertical) {
                ZStack(alignment: .topLeading) {
                    Color.clear.frame(width: l.size.width, height: l.contentH)
                    ForEach(0..<l.slots, id: \.self) { i in
                        let c = l.cell(i)
                        Group { if i < deck.entries.count { keyCell(deck.entries[i]) } else { emptyHook(i) } }
                            .frame(width: c.width, height: c.height).position(x: c.midX, y: c.midY)
                    }
                }
                .frame(width: l.size.width, height: l.contentH)
            }
            .scrollPosition($spot)
            .scrollDisabled(!l.scrolls)
            .scrollIndicators(l.scrolls ? .automatic : .hidden)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in offset = max(0, y); rack.scrolled(max(0, y)) }
            .onChange(of: selected) { _, _ in if keyboard { follow(l) } }
    }
    /// Keeps the key chosen from the keyboard in view, clear of the beam.
    private func follow(_ l: RackLayout) {
        guard l.scrolls, let n = selected, let i = deck.entries.firstIndex(where: { $0.name == n }) else { return }
        let c = l.cell(i), top = c.minY - RackSize.header - 6, low = c.maxY - l.size.height + 6
        let y = offset > top ? max(0, top) : offset < low ? low : offset
        if y != offset { withAnimation(still ? nil : .snappy(duration: 0.3)) { spot.scrollTo(y: y) } }
    }
    @State private var spot = ScrollPosition(edge: .top)
    @State private var offset: CGFloat = 0
    @State private var keyboard = false

    private func hovered(_ n: String) {
        #if DEV
        if RackHarness.on { return }
        #endif
        keyboard = false; selected = n
    }
    private func keyCell(_ e: KeyEntry) -> some View {
        let s = RackKeyStatus.of(e, deck.info[e.name]), known = KeyTester.canTest(e.name)
        return Button { selected = e.name; lift(e.name) } label: { Color.clear.contentShape(Rectangle()) }
            .buttonStyle(.plain).focusable(false).id(e.name)
            .onHover { if $0 { hovered(e.name) } }
            .help("Click to take it down. Return copies it")
            .contextMenu {
                Button("Copy") { Task { await deck.copy(e) } }
                Button("Show") { lift(e.name); if deck.revealed != e.name { Task { await deck.toggleReveal(e) } } }
                if known { Button("Test") { Task { await deck.test(e) } } }
                Button("Rename…") { deck.renaming = e }
                Button("Replace…") { deck.sheet = .replace(e.name) }
                Divider()
                Button("Delete…", role: .destructive) { deck.pendingDelete = e }
            }
            .accessibilityLabel("\(deck.title(e.name)) key, \(e.name)").accessibilityValue("\(s.short). \(s.long)")
            .accessibilityHint("Takes the key down")
            .accessibilityAction(named: "Copy") { Task { await deck.copy(e) } }
    }
    private func emptyHook(_ i: Int) -> some View {
        Button { deck.sheet = .add } label: { Color.clear.contentShape(Rectangle()) }
            .buttonStyle(.plain).focusable(false).help("Add a key").accessibilityLabel("Empty hook. Add a key").accessibilityHidden(i != deck.entries.count)
    }
    private func empty(_ l: RackLayout) -> some View {
        VStack(spacing: 4) {
            RackText(text: "No keys yet", own: Art.titleFont, role: .heading, size: 28, color: RackInk.foil, width: l.size.width - 80, height: 44)
            RackText(text: "Add your first one and it hangs here", size: 14.5, color: RackInk.foil, width: l.size.width - 80, height: 26)
        }.shadow(color: .black.opacity(0.8), radius: 6, y: 1).frame(width: l.size.width).offset(y: l.top + l.cellH * 0.42).allowsHitTesting(false)
    }

    @ViewBuilder private func sheet(_ l: RackLayout) -> some View {
        switch deck.sheet {
        case .add: RackKeyCard(deck: deck, replacing: nil, layout: l, draft: { rack.draft($0) }).transition(.opacity)
        case .replace(let n): RackKeyCard(deck: deck, replacing: n, layout: l, draft: { _ in }).id(n).transition(.opacity)
        case .importKeys, nil: EmptyView()
        }
    }

    // MARK: doing things

    private func start() {
        rack.open(); focus = true
        rack.onSettle = { s in if still { settled = s } else { withAnimation(.easeOut(duration: s ? 0.14 : 0.05)) { settled = s } } }
        rack.onReady = { if still { ready = true } else { withAnimation(.easeOut(duration: 0.18)) { ready = true } } }
        #if DEV
        RackHarness.start(deck, RackHarness.Hands(select: { keyboard = true; selected = $0 }, lift: { if let n = $0 { lift(n) } else { putBack() } }, pointer: { rack.pointerMoved($0) },
                                                  state: { "selected=\(selected ?? "-") lifted=\(lifted ?? "-") revealed=\(deck.revealed ?? "-") count=\(deck.entries.count) sheet=\(deck.sheet?.id ?? "-") pending=\(deck.pendingDelete?.name ?? "-") toast=\(deck.toast ?? "-")" }))
        #endif
    }
    private func lift(_ n: String) { guard lifted != n else { return }; if lifted != nil { deck.hide() }; selected = n; lifted = n }
    private func putBack() { deck.hide(); lifted = nil; focus = true }
    private func remove(_ e: KeyEntry) { deck.pendingDelete = nil; lifted = nil; deck.delete(e.name) }

    private func arrow(_ k: KeyEquivalent) -> KeyPress.Result {
        guard !modal, !deck.entries.isEmpty else { return .ignored }
        keyboard = true
        let names = deck.entries.map(\.name), cols = rack.layout.cols
        guard let i = names.firstIndex(of: lifted ?? selected ?? "") else { selected = names[0]; return .handled }
        let j = switch k { case .leftArrow: i - 1; case .rightArrow: i + 1; case .upArrow: i - cols; default: i + cols }
        guard names.indices.contains(j) else { return .handled }
        if lifted != nil { lift(names[j]) } else { selected = names[j] }
        return .handled
    }
}

/// Stands in for the wall during the first moments: the same room, out of focus.
struct RackCover: View {
    let layout: RackLayout, wall: String
    var body: some View {
        let c: (UInt32, UInt32) = ["walnut": (0x5A341C, 0x1E1009), "baize": (0x24573D, 0x0B2016), "brick": (0x8A4E38, 0x33190F)][wall] ?? (0xB9946A, 0x4A3420)
        ZStack(alignment: .topLeading) {
            RadialGradient(colors: [Color(hex: c.0), Color(hex: c.1)], center: UnitPoint(x: 0.32, y: 0.3), startRadius: 40, endRadius: max(layout.size.width, layout.size.height))
            ForEach(0..<layout.rows, id: \.self) { r in
                plank(RackSize.railH * layout.scale).offset(y: layout.top + CGFloat(r) * layout.cellH + RackSize.railTop * layout.scale)
            }
            if let y = layout.shelf { Color(hex: 0x1E1009).offset(y: y) }
        }
        .blur(radius: 5).overlay(alignment: .top) { plank(RackSize.header) }
        .frame(width: layout.size.width, height: layout.size.height).clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
    private func plank(_ h: CGFloat) -> some View {
        LinearGradient(colors: [Color(hex: 0x5A3820), Color(hex: 0x2A170C)], startPoint: .top, endPoint: .bottom).frame(height: h).shadow(color: .black.opacity(0.6), radius: 5, y: 4)
    }
}

/// Buttons set into the walnut beam, either side of the cast sign.
struct Beam: View {
    @ObservedObject var deck: Deck
    let width: CGFloat
    @Environment(\.openSettings) private var openSettings
    var body: some View {
        let side = (width - RackSize.sign) / 2 - 12
        HStack(spacing: 0) {
            ViewThatFits(in: .horizontal) { find(true); find(false) }.buttonStyle(Inset()).frame(width: max(40, side - 82), alignment: .leading).padding(.leading, 82)
            Spacer(minLength: RackSize.sign)
            ViewThatFits(in: .horizontal) { rest(true, true); rest(false, true); rest(false, false) }.buttonStyle(Inset()).frame(width: max(110, side), alignment: .trailing).padding(.trailing, 12)
        }
        .frame(width: width, height: RackSize.header - 10)
        .overlay { Text("KeyDeck").font(.system(size: 1)).opacity(0.01).accessibilityAddTraits(.isHeader).allowsHitTesting(false) }
    }
    private func find(_ words: Bool) -> some View {
        Button { deck.panel = .palette } label: { face("Find", "magnifyingglass", words) }.help("Find a key (Command-K)").accessibilityLabel("Find a key")
    }
    private func rest(_ radar: Bool, _ add: Bool) -> some View {
        HStack(spacing: 6) {
            Button { deck.panel = .radar } label: { face("Leak Radar", "dot.radiowaves.left.and.right", radar) }.help("Leak Radar looks for copies of your keys in a folder").accessibilityLabel("Leak Radar")
            Button { openSettings() } label: { face("Settings", "gearshape.fill", false) }.help("Settings (Command-Comma)").accessibilityLabel("Settings")
            Button { deck.sheet = .add } label: { face("Add", "plus", add) }.help("Add a key (Command-N)").accessibilityLabel("Add a key")
        }
    }
    private func face(_ t: String, _ icon: String, _ words: Bool) -> some View {
        HStack(spacing: 5) { Image(systemName: icon).font(.system(size: 11.5, weight: .bold)); if words { RackText(text: t, size: 12.5, color: RackInk.foil, height: 24) } }.fixedSize()
    }
}

/// A slot routed into the wood.
struct Inset: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View { Face(c: c) }
    private struct Face: View {
        let c: ButtonStyleConfiguration; @State private var over = false
        var body: some View {
            c.label.foregroundStyle(RackInk.foil)
                .padding(.horizontal, 9).frame(height: 28)
                .background {
                    let r = RoundedRectangle(cornerRadius: 7)
                    r.fill(Color(hex: 0x120803).opacity(c.isPressed ? 0.85 : over ? 0.35 : 0.6).shadow(.inner(color: .black.opacity(0.75), radius: 2.5, x: 1, y: 2)))
                        .overlay { r.strokeBorder(LinearGradient(colors: [.black.opacity(0.5), Color(hex: 0xE0A860).opacity(0.5)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8) }
                }
                .contentShape(Rectangle()).onHover { over = $0 }
        }
    }
}

/// A paper slip for short messages.
struct Slip: View {
    let text: String, width: CGFloat
    @ObservedObject private var prefs = Prefs.shared
    var body: some View {
        let f = prefs.nsFont(.label, 100, .bold) ?? NSFont(name: "AvenirNext-DemiBold", size: 100)!
        let w = min(width - 90, RackType.set(text, f, cap: max(11, prefs.scaled(13)) * 0.71, in: CGRect(x: 0, y: 0, width: 3000, height: 26)).ink.width + 4)
        RackText(text: text, size: 13, width: w, height: 26).padding(.horizontal, 18).padding(.vertical, 5)
            .background { Paper(corner: 3) }
            .transition(.move(edge: .bottom).combined(with: .opacity)).accessibilityAddTraits(.updatesFrequently)
            .onAppear { AccessibilityNotification.Announcement(text).post() }
    }
}

struct Paper: View {
    var corner: CGFloat = 5
    var body: some View {
        RoundedRectangle(cornerRadius: corner)
            .fill(LinearGradient(colors: [Color(hex: 0xF9EED6), Color(hex: 0xE9D9B8)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay { RoundedRectangle(cornerRadius: corner).strokeBorder(LinearGradient(colors: [.white.opacity(0.7), Color(hex: 0x9A7C4E).opacity(0.5)], startPoint: .top, endPoint: .bottom), lineWidth: 0.7) }
            .shadow(color: .black.opacity(0.45), radius: 3, x: 1, y: 2).shadow(color: .black.opacity(0.45), radius: 22, x: 8, y: 16)
    }
}
