import SwiftUI

/// A cartridge on its way between its slot and the reader, or sitting in the reader.
private struct Mover: Identifiable, Equatable {
    let name: String
    var title: String           // kept so a deleted key still wears its label as it falls
    var p: CGFloat = 0          // 0 in the slot, 1 in the reader
    var printed: CGFloat = 1
    var eject: CGFloat = 0
    var id: String { name }
}

/// Where each slot is, kept out of view state because only the movers read it.
private final class Slots { var frames: [String: CGRect] = [:]; var order: [String] = [] }

struct ConsoleDeckView: View {
    @ObservedObject var deck: Deck
    @ObservedObject private var prefs = Prefs.shared
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picked: String?
    @State private var movers: [Mover] = []
    @State private var bay: CGRect = .zero
    @State private var tray: CGRect = .zero
    @State private var slots = Slots()
    @State private var kick: CGFloat = 0            // the reader's jaw closing
    @State private var guardOpen = false
    @State private var copyHeld = false
    @State private var showing = true
    @State private var hovered: String?
    @State private var columns = 5
    @FocusState private var focused: Bool

    private var tone: ConsoleTone { ConsoleTone(prefs, reduceMotion: reduceMotion) }
    private var calm: Bool { tone.still }
    private var entry: KeyEntry? { deck.entries.first { $0.name == picked } }
    /// One of this theme's own sheets. Paste, rename, search and errors belong to ThemeHost.
    private var plateUp: Bool {
        if deck.pendingDelete != nil { return true }
        switch deck.sheet { case .add, .replace: return true; default: return false }
    }
    private var busy: Bool { plateUp || deck.sheet != nil || deck.panel != nil || deck.renaming != nil || deck.error != nil || deck.note != nil }

    var body: some View {
        GeometryReader { geo in
            let m = Metrics(geo.size)
            ZStack(alignment: .topLeading) {
                face
                VStack(spacing: 0) {
                    strip(m).frame(height: m.strip)
                    Seam()
                    reader(m).padding(.horizontal, m.margin).padding(.vertical, (18 * m.s).rounded())
                    legendSeam(m)
                    trayView(m)
                }
                .accessibilityHidden(plateUp)
                ForEach(movers) { mv in flight(mv, m) }
                jaw(m)
                plates(m)
            }
            .coordinateSpace(.named("face"))
        }
        .ignoresSafeArea()
        .frame(minWidth: 720, minHeight: 520)
        .environment(\.windowShowing, showing)
        .environment(\.tone, tone)
        .environment(\.colorScheme, tone.dark ? .dark : .light)
        .background(WindowWatcher { visible in
            #if DEV
            showing = visible || ConsoleHarness.forceShowing
            #else
            showing = visible
            #endif
        })
        .focusable().focusEffectDisabled().focused($focused)
        .onKeyPress(phases: .down) { k in press(k) }
        .onAppear { focused = true }
        .task {
            #if DEV
            ConsoleHarness.applyPrefs()
            #endif
            try? await Task.sleep(for: .milliseconds(150))
            slots.order = deck.entries.map(\.name)
            if picked == nil, let e = deck.entries.first { pick(e.name) }
            #if DEV
            await ConsoleHarness.run(deck, select: { pick($0) }, press: { step($0) })
            #endif
        }
        .onChange(of: deck.entries) { settle() }
        .onChange(of: busy) { if !busy { focused = true } }
        .onChange(of: deck.toast) { if let t = deck.toast { AccessibilityNotification.Announcement(t).post() } }
        .onDeleteCommand { if !busy { askDelete() } }
    }

    // MARK: casing

    private var face: some View {
        ZStack {
            LinearGradient(colors: [tone.faceHi, tone.face, tone.faceLo], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(decorative: Grain.image, scale: 2).resizable(resizingMode: .tile).opacity(tone.grain * 1.7)
        }.contentShape(Rectangle()).onTapGesture { focused = true }
    }

    private func strip(_ m: Metrics) -> some View {
        let k = 1 + (tone.scale - 1) * 0.6, find = 82 * k, leaks = 122 * k, add = 100 * k, gear: CGFloat = 37
        let roomy = m.size.width >= 940 * k, sound: CGFloat = roomy ? 190 * k : 0
        let left = m.size.width - 88 - m.margin - find - leaks - add - gear - sound - 56
        return HStack(spacing: 8) {
            ConsoleWordmark(room: min(max(left, 70), 190))
            Spacer(minLength: 4)
            if roomy { SoundSwitch().frame(width: sound, alignment: .trailing).padding(.trailing, 8) }
            stripKey("Find", "magnifyingglass", find) { deck.panel = .palette }.help("Find a key (Command-K)")
            stripKey("Leak Radar", "dot.radiowaves.left.and.right", leaks) { deck.panel = .radar }.help("Look for copies of your keys in a folder")
            stripKey("Add key", "plus", add, .accent) { deck.sheet = .add }.help("Add a key (Command-N)")
            stripKey(nil, "gearshape.fill", gear) { openSettings() }.help("Settings").accessibilityLabel("Settings")
        }
        .padding(.leading, 88).padding(.trailing, m.margin)
    }

    private func stripKey(_ t: String?, _ icon: String, _ w: CGFloat, _ kind: ConsoleKeyStyle.Kind = .plain, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12, weight: .bold))
                if let t { Text(t).legend(13, nil) }
            }.padding(.horizontal, 6)
        }
        .buttonStyle(ConsoleKeyStyle(kind: kind, corner: 9, travel: 3)).frame(width: w, height: 35)
    }

    /// The joint between the reader and the tray, with the tray's name let into it.
    private func legendSeam(_ m: Metrics) -> some View {
        HStack(spacing: 11) {
            Seam().frame(width: m.margin - 6)
            Heading("Keys", cap: 11, fit: 120)
            Text("\(deck.entries.count)").legend(12, \.soft, weight: .bold)
                .accessibilityLabel("\(deck.entries.count) saved")
            Seam()
        }.frame(height: 18)
    }

    // MARK: reader

    private func reader(_ m: Metrics) -> some View {
        HStack(spacing: m.gap) {
            Recess(shape: RoundedRectangle(cornerRadius: 17 * m.s, style: .continuous), color: tone.bay, depth: 7)
                .overlay {
                    if deck.entries.isEmpty { Text("Cartridges go here").legend(12).padding(8) }
                }
                .frame(width: m.dock.width + 20 * m.s)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("face")) } action: { bay = $0 }
                .overlay(alignment: .bottom) { if let e = entry { renameTab(e, m) } }
            DotDisplay(readout: readout, small: m.s < 0.85)
                .accessibilityElement(children: .ignore).accessibilityLabel(spoken)
            controls(m).frame(width: m.controls)
        }
        .frame(height: m.readerHeight)
    }

    /// Printed on the floor of the bay, under the cartridge.
    private func renameTab(_ e: KeyEntry, _ m: Metrics) -> some View {
        let gap = m.readerHeight - 15 * m.s - m.dock.height
        return Button { deck.renaming = e } label: {
            HStack(spacing: 5) { Image(systemName: "pencil").font(.system(size: 10.5, weight: .bold)); Text("Rename").legend(11.5, nil) }
                .foregroundStyle(tone.ink).frame(maxWidth: .infinity).frame(height: max(gap - 4, 16)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.bottom, 1).help("Give this key your own name")
    }

    private var readout: ConsoleReadout {
        guard let e = entry else { return ConsoleReadout(toast: deck.toast, count: deck.entries.count) }
        let st = Status.of(e, deck)
        return ConsoleReadout(name: e.name, title: deck.title(e.name), status: st.detail,
                       age: deck.info[e.name]?.changed.map { "Changed " + Status.ago($0) } ?? "Age not known",
                       icon: st.icon, value: deck.revealed == e.name ? e.value : nil, toast: deck.toast, count: deck.entries.count, total: prefs.hideAfter)
    }
    private var spoken: String {
        guard let e = entry else { return "No keys yet" }
        let r = readout
        return "\(r.title), \(e.name). \(r.status). \(r.age). Key \(r.value == nil ? "hidden" : "shown")"
    }

    private func controls(_ m: Metrics) -> some View {
        let known = entry.map { KeyTester.canTest($0.name) } ?? false
        let testing = entry.map { deck.testing.contains($0.name) } ?? false
        return VStack(spacing: 14 * m.s) {
            HStack(spacing: 14 * m.s) {
                CopyKey(copied: deck.lastCopied != nil && deck.lastCopied == entry?.name, held: copyHeld, s: m.s) { copy() }
                ShowSwitch(on: entry != nil && deck.revealed == entry?.name, s: m.s) { show() }.frame(width: 62 * max(m.s, 0.85))
            }
            HStack(spacing: 12 * m.s) {
                SmallKey(title: "Test", symbol: "bolt.fill", s: m.s, lamp: testLamp, blink: testing) { test() }.disabled(!known).keyboardShortcut("t")
                    .help(known ? "Ask the service if this key works" : "There's no test for this service")
                SmallKey(title: "Replace", symbol: "arrow.triangle.2.circlepath", s: m.s) { if let e = entry { deck.sheet = .replace(e.name) } }.keyboardShortcut("r")
                GuardedDelete(open: $guardOpen, s: m.s) { askDelete() }
            }.frame(height: max(82 * m.s, 72))
        }
        .disabled(entry == nil)
    }

    private var testLamp: Status.Light {
        guard let e = entry else { return .off }
        if deck.testing.contains(e.name) { return .warn }
        switch deck.info[e.name]?.lastTest { case .works: return .good; case .rejected: return .bad; default: return .off }
    }

    /// The part of the reader that closes over the contacts.
    private func jaw(_ m: Metrics) -> some View {
        let w = bay.width + 8, h = (30 * m.s).rounded()
        return RoundedRectangle(cornerRadius: 9 * m.s, style: .continuous)
            .fill(tone.bar)
            .overlay(RoundedRectangle(cornerRadius: 9 * m.s, style: .continuous).strokeBorder(LinearGradient(colors: [.white, .clear, tone.shade.opacity(0.3)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .overlay {
                HStack(spacing: 6) {
                    Lamp(light: entry == nil ? .off : .info, size: 7)
                    Text(entry == nil ? "Empty" : "Loaded").legend(11, nil).foregroundStyle(ConsoleTone.print)
                }
            }
            .frame(width: max(0, w), height: h).cast(8)
            .offset(x: bay.minX - 4, y: bay.minY - 3 - kick)
            .allowsHitTesting(false).accessibilityHidden(true)
            .opacity(bay.width > 0 ? 1 : 0)
    }

    // MARK: moving cartridges

    private func dockFrame(_ m: Metrics) -> CGRect {
        CGRect(x: bay.midX - m.dock.width / 2, y: bay.minY + 15 * m.s, width: m.dock.width, height: m.dock.height)
    }

    @ViewBuilder private func flight(_ mv: Mover, _ m: Metrics) -> some View {
        if bay.width > 0 {
            let dock = dockFrame(m)
            let from = slots.frames[mv.name] ?? CGRect(x: tray.midX - 60, y: tray.maxY + 20, width: 120, height: 112)
            let loose = deck.entries.first { $0.name == mv.name }.map { Provider.of($0.name).problem(with: $0.value) != nil } ?? false
            CartridgeView(name: mv.name, title: deck.entries.contains { $0.name == mv.name } ? deck.title(mv.name) : mv.title, width: m.dock.width, printed: mv.printed)
                .modifier(Flight(p: mv.p, eject: mv.eject, from: from, to: dock.offsetBy(dx: 0, dy: loose ? 5 * m.s : 0), floor: m.size.height, reach: tone.reach))
                .offset(y: deck.pendingDelete?.name == mv.name ? 18 * m.s * tone.reach : 0)
                .animation(tone.spring(0.3, 0.4), value: deck.pendingDelete?.name)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    private func pick(_ name: String, printing: Bool = false) {
        guard deck.entries.contains(where: { $0.name == name }) else { return }
        if !busy { focused = true }
        if picked == name && !printing { return }
        if picked != name { deck.hide() }
        guardOpen = false
        let old = picked
        picked = name
        if let old, old != name { send(old, to: 0) }
        movers.removeAll { $0.name == name && $0.eject > 0 }
        if !movers.contains(where: { $0.name == name }) { movers.append(Mover(name: name, title: deck.title(name), p: calm ? 1 : 0, printed: printing && !calm ? 0 : 1)) }
        // Whatever is moving to the reader is drawn on top.
        if let i = movers.firstIndex(where: { $0.name == name }) { let mv = movers.remove(at: i); movers.append(mv) }
        if printing && !calm, let i = movers.firstIndex(where: { $0.name == name }) { movers[i].printed = 0 }
        DispatchQueue.main.async {
            send(name, to: 1)
            if printing && !calm {
                withAnimation(.linear(duration: 0.8 * tone.pace).delay(0.28 * tone.pace)) { if let i = movers.firstIndex(where: { $0.name == name }) { movers[i].printed = 1 } }
            }
        }
        guard !calm else { return }
        Task {
            try? await Task.sleep(for: .seconds(0.15 * tone.pace))
            withAnimation(.easeOut(duration: 0.1)) { kick = 4 * tone.reach }
            try? await Task.sleep(for: .seconds(0.11 * tone.pace))
            guard picked == name else { kick = 0; return }
            Click.play(.dock)
            withAnimation(tone.spring(0.22, 0.6)) { kick = 0 }
        }
    }

    private func send(_ name: String, to p: CGFloat) {
        guard let i = movers.firstIndex(where: { $0.name == name && $0.eject == 0 }) else { return }
        if calm {
            if p == 0 { movers.remove(at: i) } else { movers[i].p = 1 }
            return
        }
        withAnimation(tone.spring(0.36, p == 1 ? 0.26 : 0.14), completionCriteria: .logicallyComplete) { movers[i].p = p } completion: {
            if p == 0 { movers.removeAll { $0.name == name && $0.p == 0 && $0.eject == 0 } }
        }
    }

    /// Brings the cartridges in line with the saved keys. Safe to call at any time.
    private func settle() {
        defer { slots.order = deck.entries.map(\.name) }
        let live = Set(deck.entries.map(\.name))
        // A deleted cartridge pops out and drops away, then its neighbor moves in.
        for i in movers.indices where !live.contains(movers[i].name) && movers[i].eject == 0 {
            let gone = movers[i].name
            guard !calm else { continue }
            Click.play(.flick)
            withAnimation(.linear(duration: 0.55 * tone.pace)) { movers[i].eject = 1 } completion: { movers.removeAll { $0.name == gone && $0.eject == 1 } }
        }
        if calm { movers.removeAll { !live.contains($0.name) } }
        if let picked, live.contains(picked) { return }
        guard picked != nil || !slots.order.isEmpty || deck.entries.count == 1 else { return }
        let at = picked.flatMap { slots.order.firstIndex(of: $0) } ?? 0
        picked = nil; guardOpen = false
        if !deck.entries.isEmpty { pick(deck.entries[min(at, deck.entries.count - 1)].name) }
    }

    // MARK: tray

    private struct Plan { var cols: Int, rows: Int, width: CGFloat, rowGap: CGFloat }
    private var over: CGFloat { 16 + SlotView.foot(tone.scale) }      // room above a cartridge plus its printed status

    private func plan(_ area: CGSize, _ m: Metrics) -> Plan {
        let need = deck.entries.count + 1, gap = 20 * m.s, visible = CartridgeView.ratio * (1 - CartridgeView.buried)
        let inner = area.width - 2 * m.margin, height = area.height - 16
        var best = Plan(cols: 5, rows: 2, width: 0, rowGap: 0)
        for cols in 5...12 {
            let rows = max(2, (need + cols - 1) / cols)
            guard cols * rows >= 8 else { continue }
            let w = min((inner - gap * CGFloat(cols - 1)) / CGFloat(cols), (height / CGFloat(rows) - over) / visible)
            if w > best.width + 0.5 { best = Plan(cols: cols, rows: rows, width: w, rowGap: 0) }
        }
        if best.width < 100 {                   // too many to fit: keep them readable and scroll
            let cols = max(5, Int((inner + gap) / (118 + gap)))
            best = Plan(cols: cols, rows: max(2, (need + cols - 1) / cols), width: min((inner - gap * CGFloat(cols - 1)) / CGFloat(cols), (height / 2 - over) / visible), rowGap: 0)
        }
        best.width = min(best.width, 250).rounded(.down)
        let used = CGFloat(best.rows) * (best.width * visible + over)
        best.rowGap = max(0, min(26, (height - used) / CGFloat(best.rows)))
        return best
    }

    private func trayView(_ m: Metrics) -> some View {
        GeometryReader { g in
            let pl = plan(g.size, m)
            ScrollViewReader { scroller in
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        ForEach(0..<pl.rows, id: \.self) { r in
                            HStack(spacing: 0) {
                                ForEach(0..<pl.cols, id: \.self) { c in
                                    let i = r * pl.cols + c
                                    if c > 0 { Spacer(minLength: 0) }
                                    Group {
                                        if i < deck.entries.count { slot(deck.entries[i], pl.width) }
                                        else if i == deck.entries.count { AddSlot(width: pl.width) { deck.sheet = .add } }
                                        else { BlankSlot(width: pl.width) }
                                    }
                                    .id(i < deck.entries.count ? deck.entries[i].name : "blank\(i)")
                                }
                            }
                            .padding(.bottom, pl.rowGap)
                        }
                    }
                    .padding(.horizontal, m.margin).padding(.top, 6 + pl.rowGap / 3).padding(.bottom, 8)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.automatic)
                .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 9); Color.black } }
                .onChange(of: picked) { if let picked { withAnimation(tone.spring(0.25, 0)) { scroller.scrollTo(picked) } } }
            }
            .onAppear { columns = pl.cols }
            .onChange(of: pl.cols) { columns = pl.cols }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("face")) } action: { tray = $0 }
    }

    private func slot(_ e: KeyEntry, _ w: CGFloat) -> some View {
        let st = Status.of(e, deck), title = deck.title(e.name)
        return SlotView(name: e.name, title: title, status: st, width: w,
                        away: movers.contains { $0.name == e.name }, docked: picked == e.name,
                        proud: Provider.of(e.name).problem(with: e.value) != nil,
                        hovered: hovered == e.name)
            .onGeometryChange(for: CGRect.self) { g in
                let f = g.frame(in: .named("face"))
                return CGRect(x: f.minX, y: f.minY + SlotView.head, width: w, height: w * CartridgeView.ratio)
            } action: { slots.frames[e.name] = $0 }
            .contentShape(Rectangle())
            .onHover { inside in
                withAnimation(tone.spring(0.24, 0.45)) { if inside { hovered = e.name } else if hovered == e.name { hovered = nil } }
            }
            .onTapGesture { pick(e.name) }
            .contextMenu { menu(e) }
            .help(e.name)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title), \(e.name), \(st.word)")
            .accessibilityAddTraits(picked == e.name ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { pick(e.name) }
            .accessibilityAction(named: "Rename") { deck.renaming = e }
    }

    @ViewBuilder private func menu(_ e: KeyEntry) -> some View {
        Button("Copy") { pick(e.name); Task { await deck.copy(e) } }
        Button(deck.revealed == e.name ? "Hide" : "Show") { pick(e.name); Task { await deck.toggleReveal(e) } }
        Button("Test") { pick(e.name); Task { await deck.test(e) } }.disabled(!KeyTester.canTest(e.name))
        Divider()
        Button("Rename…") { deck.renaming = e }
        Button("Replace…") { pick(e.name); deck.sheet = .replace(e.name) }
        Button("Delete…", role: .destructive) { pick(e.name); deck.pendingDelete = e }
    }

    // MARK: actions

    private func copy() { if let e = entry { Task { await deck.copy(e) } } }
    private func show() { if let e = entry { Task { await deck.toggleReveal(e) } } }
    private func askDelete() { if let e = entry { deck.pendingDelete = e } }
    private func reallyDelete(_ e: KeyEntry) { deck.pendingDelete = nil; deck.delete(e.name) }
    private func test() {
        guard let e = entry else { return }
        Task { await deck.test(e) }
    }

    private func move(_ by: Int) {
        guard !deck.entries.isEmpty else { return }
        let i = deck.entries.firstIndex { $0.name == picked } ?? 0, j = i + by
        if deck.entries.indices.contains(j) { pick(deck.entries[j].name) }
        else if abs(by) == 1 { pick(deck.entries[(j + deck.entries.count) % deck.entries.count].name) }
    }

    private func press(_ k: KeyPress) -> KeyPress.Result {
        if let e = deck.pendingDelete, k.modifiers.contains(.command), k.key == .delete || k.characters == "\u{7F}" { reallyDelete(e); return .handled }
        guard !busy else { return .ignored }
        if k.modifiers.contains(.command) {
            return .ignored
        }
        switch k.key {
        case .rightArrow: move(1)
        case .leftArrow: move(-1)
        case .downArrow: move(columns)
        case .upArrow: move(-columns)
        case .space: show()
        case .return: tapCopy()
        case .delete, .deleteForward: askDelete()
        case .escape: deck.hide()
        default: return .ignored
        }
        return .handled
    }

    /// Return presses the real key, so you see it go down.
    private func tapCopy() {
        copy(); copyHeld = true
        Task { try? await Task.sleep(for: .milliseconds(110)); copyHeld = false }
    }

    #if DEV
    /// Named steps for the capture harness.
    private func step(_ s: String) {
        switch s {
        case "right": move(1); case "left": move(-1); case "down": move(columns); case "up": move(-columns)
        case "show": show(); case "copy": tapCopy(); case "add": deck.sheet = .add
        case "replace": if let e = entry { deck.sheet = .replace(e.name) }
        case "delete": askDelete(); case "guard": guardOpen = true; case "test": test()
        case "confirm": if let e = deck.pendingDelete { reallyDelete(e) }
        case "print": if let n = deck.entries.last?.name { pick(n, printing: true) }
        case _ where s.hasPrefix("press="): ConsoleHarness.send(String(s.dropFirst(6)))
        case _ where s.hasPrefix("fly="):       // hold a cartridge part way, to look at the path
            let t = CGFloat(Double(s.dropFirst(4)) ?? 0.5)
            for i in movers.indices { movers[i].p = movers[i].name == picked ? t : 1 - t }
        case "rename": if let e = entry { deck.renaming = e }
        default: if s.hasPrefix("hover=") { hovered = String(s.dropFirst(6)) }
        }
    }
    #endif

    // MARK: plates

    @ViewBuilder private func plates(_ m: Metrics) -> some View {
        let small = m.size.height < 620
        ZStack {
            if plateUp {
                tone.shade.mix(with: tone.ink, by: tone.dark ? 0 : 0.3).opacity(tone.dark ? 0.55 : 0.46).contentShape(Rectangle())
                    .onTapGesture { if deck.pendingDelete != nil { deck.pendingDelete = nil } }
                    .transition(calm ? .identity : .opacity)
            }
            Group {
                if let e = deck.pendingDelete {
                    AskPlate(title: "Delete \(deck.title(e.name))?", message: "This removes \(e.name) from your \(deck.place). You can't undo it.", confirm: "Delete") { deck.pendingDelete = nil } action: { reallyDelete(e) }
                } else if case .add = deck.sheet {
                    KeyPlate(deck: deck, replacing: nil, compact: small) { pick($0, printing: true) }
                } else if case .replace(let n) = deck.sheet {
                    KeyPlate(deck: deck, replacing: n, compact: small) { pick($0, printing: true) }
                }
            }
            .transition(calm ? .identity : tone.reach < 1 ? .offset(y: 40).combined(with: .opacity) : .move(edge: .bottom).combined(with: .opacity))
        }
        .frame(width: m.size.width, height: m.size.height)
        .animation(tone.spring(0.34, 0.2), value: plateUp)
    }
}

/// Carries a cartridge along its path. Height above the surface grows mid-flight and
/// the spring's overshoot pushes it up into the contacts before it settles.
private struct Flight: ViewModifier, Animatable {
    var p: CGFloat, eject: CGFloat
    let from: CGRect, to: CGRect, floor: CGFloat, reach: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(p, eject) } set { p = newValue.first; eject = newValue.second }
    }
    func body(content: Content) -> some View {
        let c = min(max(p, 0), 1), lift = sin(.pi * c) * reach
        let a = min(max((c - 0.12) / 0.80, 0), 1), across = a * a * (3 - 2 * a)
        let size = (from.width + (to.width - from.width) * c) / to.width * (1 + 0.05 * lift)
        let over = p > 1 ? (p - 1) * 55 : 0          // overshoot becomes a short push, not a long slide
        let x = from.midX + (to.midX - from.midX) * across
        let y = from.midY + (to.midY - from.midY) * c - over + (p < 0 ? -p * 40 : 0)
        let h = to.height * size, lip = from.minY + from.height * (1 - CartridgeView.buried)
        let shown = p < 0.3 ? min(max((lip - (y - h / 2)) / h, 0), 1) : 1       // still partly down in the slot
        let fall = eject * eject * (floor - to.minY + 60) - sin(min(eject * 3, 1) * .pi) * 16
        return content
            .cast(6.5 + 20 * lift + 26 * eject)
            .mask(alignment: .top) { Rectangle().padding(.horizontal, -90).padding(.top, -90).padding(.bottom, shown < 1 ? to.height * (1 - shown) : -140) }
            .scaleEffect(size)
            .rotationEffect(.degrees(Double(eject) * 15 + Double(lift) * (to.midX < from.midX ? -3 : 3)))
            .position(x: x, y: y + fall)
    }
}

/// One place in the tray: the cartridge, the slit it stands in, and its printed status.
private struct SlotView: View {
    @Environment(\.tone) private var tone
    let name: String, title: String, status: Status, width: CGFloat
    let away: Bool, docked: Bool, proud: Bool, hovered: Bool
    static let head: CGFloat = 10
    /// Height of the printed status line.
    static func foot(_ scale: CGFloat) -> CGFloat { 22 + max(0, scale - 1) * 14 }

    var body: some View {
        let h = width * CartridgeView.ratio, stand = h * (1 - CartridgeView.buried)
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                Outline(width: width, stand: stand).padding(.top, Self.head).opacity(away ? 1 : 0)
                if away {
                    VStack(spacing: 3) {
                        Text(title).legend(max(13, width * 0.085), \.soft, weight: .bold, lines: tone.tangles ? 1 : 2).multilineTextAlignment(.center)
                        if docked { Text("In the reader").legend(11.5, \.accentInk) }
                    }.frame(width: width - 12, height: stand).padding(.top, Self.head)
                }
                Slit(width: width).padding(.top, Self.head + stand - 5)
                if !away {
                    CartridgeView(name: name, title: title, width: width)
                        .rotationEffect(.degrees(proud ? -2.2 : 0), anchor: .bottomTrailing)
                        .offset(y: (proud ? -6 : 0) + (hovered ? -6 * tone.reach : 0))
                        .brightness(hovered && tone.still ? 0.05 : 0)
                        .cast(hovered ? 11 : 6.5)
                        .padding(.top, Self.head)
                        .mask(alignment: .top) { Rectangle().frame(height: Self.head + stand + 30).padding(.horizontal, -30).offset(y: -30) }
                }
            }
            .frame(width: width, height: Self.head + stand + 6, alignment: .top)
            HStack(spacing: 6) {
                Lamp(light: status.light, size: 8, blink: status.light == .warn)
                Text(status.word).legend(12)
            }.frame(width: width + 14, height: Self.foot(tone.scale))
        }.frame(width: width)
    }
}

private struct Slit: View {
    @Environment(\.tone) private var tone
    let width: CGFloat
    var body: some View {
        Recess(shape: Capsule(), color: tone.slit, depth: 3).frame(width: width + 12, height: 10)
    }
}

/// Shallow outline molded into the tray where a cartridge belongs.
private struct Outline: View {
    @Environment(\.tone) private var tone
    let width: CGFloat, stand: CGFloat
    var body: some View {
        let u = width / 176
        UnevenRoundedRectangle(topLeadingRadius: 13 * u, topTrailingRadius: 13 * u, style: .continuous)
            .fill(tone.shade.opacity(tone.dark ? 0.16 : 0.035).shadow(.inner(color: tone.shade.opacity(tone.dark ? 0.6 : 0.28), radius: 2.5, x: 1, y: 2)))
            .frame(width: width, height: stand)
    }
}

private struct BlankSlot: View {
    @Environment(\.tone) private var tone
    let width: CGFloat
    var body: some View {
        let stand = width * CartridgeView.ratio * (1 - CartridgeView.buried)
        ZStack(alignment: .top) {
            Outline(width: width, stand: stand).padding(.top, SlotView.head)
            Slit(width: width).padding(.top, SlotView.head + stand - 5)
        }
        .frame(width: width, height: SlotView.head + stand + 6 + SlotView.foot(tone.scale), alignment: .top).accessibilityHidden(true)
    }
}

private struct AddSlot: View {
    @Environment(\.tone) private var tone
    let width: CGFloat
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        let stand = width * CartridgeView.ratio * (1 - CartridgeView.buried)
        Button(action: action) {
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    Outline(width: width, stand: stand).padding(.top, SlotView.head)
                    Image(systemName: "plus").font(.system(size: width * 0.17, weight: .bold)).foregroundStyle(tone.accentInk)
                        .scaleEffect(hover ? 1 + 0.15 * tone.reach : 1)
                        .frame(height: stand).padding(.top, SlotView.head)
                    Slit(width: width).padding(.top, SlotView.head + stand - 5)
                }.frame(width: width, height: SlotView.head + stand + 6, alignment: .top)
                Text("Add a key").legend(12, \.accentInk).frame(height: SlotView.foot(tone.scale))
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(tone.spring(0.24, 0.45)) { hover = h } }
        .accessibilityLabel("Add a key")
    }
}
