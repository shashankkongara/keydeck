import SwiftUI

/// Orbit's few colors. The color in this app comes from the worlds.
enum OrbitInk {
    static let text = Color(hex: 0xF1EEE7)
    static let second = Color(hex: 0xA9A9A6)
    static let third = Color(hex: 0x8A8B8B)
    static let line = Color.white.opacity(0.14)
    static let warn = Color(hex: 0xF0B062)
    static let danger = Color(hex: 0xF08A72)
    static let night = Color(hex: 0x030406)
}

struct OrbitDeckView: View {
    @ObservedObject var deck: Deck
    @StateObject private var model: OrbitModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var activeState
    @ObservedObject private var prefs = Prefs.shared

    init(deck: Deck) {
        self.deck = deck
        _model = StateObject(wrappedValue: OrbitModel(deck: deck))
        #if DEV
        OrbitHarness.prepare()
        #endif
    }

    private var calm: Bool { reduceMotion || prefs.motion == .still }
    private var live: Bool {
        #if DEV
        if OrbitHarness.forceVisible { return true }
        #endif
        return activeState != .inactive
    }

    var body: some View {
        GeometryReader { geo in
            let index: CGFloat = (geo.size.width < 860 ? 184 : 208) + max(0, prefs.textScale - 1) * (geo.size.width < 860 ? 64 : 120)
            let gutter: CGFloat = geo.size.width < 860 ? 22 : 40
            let column = min(344, (geo.size.width - index) * 0.475)
            let top = max(30, (geo.size.height - 470 * max(1, prefs.textScale)) / 2)
            ZStack(alignment: .topLeading) {
                OrbitInk.night
                SkyView(state: sky(index: index, readout: index + gutter + column, active: live), model: model)
                OrbitIndex(deck: deck, model: model, live: live && !calm).frame(width: index)
                    .disabled(deck.sheet != nil)
                Group {
                    switch deck.sheet {
                    case .add: OrbitKeyForm(deck: deck, model: model, replacing: nil, room: geo.size.height - top - 26)
                    case .replace(let n): OrbitKeyForm(deck: deck, model: model, replacing: n, room: 0)
                    default: if let e = model.selectedEntry { OrbitReadout(deck: deck, model: model, entry: e, calm: calm, room: geo.size.height - top - 14, width: column).id(e.name).frame(maxHeight: geo.size.height - top - 14, alignment: .top) }
                    }
                }
                .frame(width: column, alignment: .leading)
                .padding(.leading, index + gutter).padding(.top, top)
                if deck.entries.isEmpty && deck.sheet == nil {
                    VStack(spacing: 14) {
                        Engraved("No keys yet", cap: 24)
                        Text("Add a key and it becomes the first world here.").font(OrbitType.prose(13)).foregroundStyle(OrbitInk.second)
                        Button("Add a key") { model.startAdd() }.buttonStyle(OrbitPlate(kind: .main)).padding(.top, 4)
                    }
                    .foregroundStyle(OrbitInk.text).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.leading, index).padding(.bottom, 64)
                }
                if !model.skyWorks && model.selected == nil && deck.sheet == nil {
                    Text("This Mac can't draw the sky, but every key is in the list.").font(OrbitType.prose(13)).foregroundStyle(OrbitInk.second)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.leading, index)
                }
                if let t = deck.toast {
                    Text(t).font(OrbitType.ui(.label, 13, .medium)).lineLimit(2).multilineTextAlignment(.center).foregroundStyle(OrbitInk.text)
                        .padding(.horizontal, 16).padding(.vertical, 9)
                        .background(Color(hex: 0x15171B), in: Capsule()).overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.5))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.leading, index).padding(.bottom, 22)
                        .transition(.opacity).allowsHitTesting(false)
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
        }
        .ignoresSafeArea()
        .frame(minWidth: 720, minHeight: 520)
        .preferredColorScheme(.dark)
        .onAppear {
            model.calm = calm
            #if DEV
            OrbitHarness.run(model)
            #endif
        }
        .onChange(of: calm) { model.calm = calm }
        .onChange(of: deck.entries) { model.refreshPortraits(); if model.selected != nil, model.selectedEntry == nil { model.pick(nil) } }
        .onChange(of: deck.sheet) { _, s in model.follow(sheet: s) }
        .onChange(of: deck.pendingDelete) { _, e in model.follow(key: e?.name) }
        .onChange(of: deck.revealed) { _, n in model.follow(key: n) }
        .onChange(of: deck.panel == nil && deck.renaming == nil && deck.error == nil && deck.note == nil) { _, clear in if clear, deck.sheet == nil { model.focusSky() } }
    }

    private func sky(index: CGFloat, readout: CGFloat, active: Bool) -> SkyState {
        var s = SkyState()
        s.worlds = deck.entries.map { .init(name: $0.name, title: deck.title($0.name), status: OrbitKeyStatus($0, deck.info[$0.name])) }
        if deck.sheet == .add { s.focus = .draft } else if let n = model.selected, model.selectedEntry != nil { s.focus = .key(n) }
        s.hovered = s.focus == .all ? model.hovered : nil
        s.fading = deck.pendingDelete?.name
        if case .replace(let n)? = deck.sheet {
            let v = model.draftValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !v.isEmpty, Provider.of(n).problem(with: v) == nil { s.clearing = n }
        }
        s.draftName = deck.sheet == .add && !model.picked ? model.lit ?? "" : KeyFile.validName(model.cleanName) ? model.cleanName : ""
        s.draftForm = model.draftForm
        s.left = index; s.readout = readout; s.calm = calm; s.active = active
        s.look = .init(prefs)
        return s
    }
}

private extension SkyState.Look {
    @MainActor init(_ p: Prefs) {
        self.init()
        lettering = p.face(.label).raw; scale = p.textScale; gentle = p.motion == .gentle
        speed = Float(p.number(OrbitOptions.speed)); stars = Float(p.number(OrbitOptions.stars))
        lines = p.text(OrbitOptions.lines); sun = p.text(OrbitOptions.sun); status = p.text(OrbitOptions.status); detail = p.text(OrbitOptions.detail)
    }
}

/// A service's official mark, in its own colors where they show on black and in white where they wouldn't.
struct OrbitLogo: View {
    let name: String
    init(_ name: String) { self.name = name }
    var body: some View { BrandIcon(name, style: BrandIcons.visibleStyle(for: name, onDark: true)).foregroundStyle(OrbitInk.text) }
}

/// Every key, always in the same place, whatever the sky is doing.
struct OrbitIndex: View {
    @ObservedObject var deck: Deck
    @ObservedObject var model: OrbitModel
    let live: Bool
    @ObservedObject private var prefs = Prefs.shared
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OrbitWordmark(cap: 25, moving: live, font: prefs.nsFont(.title, 100)).id(prefs.face(.title)).frame(width: OrbitWordmark.width(25), height: OrbitWordmark.height(25))
                .padding(.leading, 15).padding(.top, 38)
            Group {
            Text(summary).font(OrbitType.ui(.label, 11.5)).offset(y: OrbitType.lift(.label, 11.5)).lineLimit(1).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true).frame(height: 15).foregroundStyle(OrbitInk.second).padding(.leading, 20).padding(.trailing, 10).padding(.top, 4).padding(.bottom, 12)
            ScrollViewReader { scroll in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 1) {
                        ForEach(deck.entries) { e in OrbitIndexRow(deck: deck, model: model, entry: e).id(e.name) }
                    }.padding(.horizontal, 10)
                }
                .scrollIndicators(.never)
                .mask(VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 14) })
                .onChange(of: model.selected) { _, n in if let n { scroll.scrollTo(n) } }
            }
            VStack(alignment: .leading, spacing: 1) {
                tool("Add a key", "plus", "N") { model.startAdd() }
                tool("Find", "magnifyingglass", "K") { deck.panel = .palette }
                tool("Leak Radar", "dot.radiowaves.left.and.right", nil) { deck.panel = .radar }
                tool("Settings", "gearshape", ",") { openSettings() }
            }
            .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 14)
            }.opacity(deck.sheet != nil ? 0.45 : 1)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var summary: String {
        let n = deck.entries.count, bad = deck.entries.filter { OrbitKeyStatus($0, deck.info[$0.name]).tone == .warning }.count
        return "\(n) key\(n == 1 ? "" : "s")" + (bad == 0 ? "" : bad == 1 ? ", 1 needs a look" : ", \(bad) need a look")
    }

    private func tool(_ t: String, _ symbol: String, _ key: String?, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: 12)).frame(width: 20)
                Text(t).font(OrbitType.ui(.label, 13)).offset(y: OrbitType.lift(.label, 13)).lineLimit(1).minimumScaleFactor(0.75).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0)
                if let key { Text("⌘\(key)").font(.system(size: 11)).foregroundStyle(OrbitInk.third).accessibilityHidden(true) }
            }
        }.buttonStyle(OrbitRowStyle(on: false))
    }
}

struct OrbitIndexRow: View {
    @ObservedObject var deck: Deck
    @ObservedObject var model: OrbitModel
    let entry: KeyEntry
    @State private var over = false
    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        let s = OrbitKeyStatus(entry, deck.info[entry.name]), title = deck.title(entry.name), on = model.selected == entry.name
        ZStack(alignment: .trailing) {
            Button { model.pick(on ? nil : entry.name) } label: {
                HStack(spacing: 8) {
                    Group {      // a logo, or for anything without one, its own world
                        if BrandIcons.has(entry.name) { OrbitLogo(entry.name).padding(1.5) }
                        else if let i = model.portraits[entry.name + (s.badFormat ? "!" : "")] { Image(nsImage: i).resizable() }
                        else { Circle().fill(Provider.of(entry.name).colors[0]).padding(4) }
                    }.frame(width: 20, height: 20)
                    Text(title).font(OrbitType.ui(.label, 13, on ? .semibold : .regular)).offset(y: OrbitType.lift(.label, 13, on ? .semibold : .regular)).lineLimit(1).truncationMode(.tail).fixedSize(horizontal: false, vertical: true).padding(.leading, 1).frame(maxWidth: .infinity, alignment: .leading)
                    if !over { mark(s) }
                }
            }
            .buttonStyle(OrbitRowStyle(on: on, lit: over || model.hovered == entry.name))
            .help("\(title), \(entry.name)").accessibilityLabel("\(title), \(s.short)").accessibilityAddTraits(on ? .isSelected : [])
            if over {
                Button { model.copy(entry) } label: { Image(systemName: deck.lastCopied == entry.name ? "checkmark" : "doc.on.doc").font(.system(size: 11.5)).frame(width: 28, height: 26).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(OrbitInk.text).help("Copy this key").accessibilityLabel("Copy the \(title) key")
            }
        }
        .onHover { over = $0; model.pointAt($0 ? entry.name : (model.hovered == entry.name ? nil : model.hovered)) }
        .contextMenu {
            Button("Copy") { model.copy(entry) }
            Button(deck.revealed == entry.name ? "Hide" : "Show") { model.show(entry) }
            Button("Rename…") { model.rename(entry) }
            Button("Replace…") { model.startReplace(entry) }
            Divider()
            Button("Delete…", role: .destructive) { model.askDelete(entry) }
        }
    }

    @ViewBuilder private func mark(_ s: OrbitKeyStatus) -> some View {
        if s.symbol != "circle" {
            Image(systemName: s.symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(s.tone == .warning ? OrbitInk.warn : OrbitInk.second).help(s.short)
        }
    }
}

struct OrbitRowStyle: ButtonStyle {
    var on: Bool, lit = false
    @State private var over = false
    @ObservedObject private var prefs = Prefs.shared
    func makeBody(configuration c: Configuration) -> some View {
        c.label.foregroundStyle(on || lit || over ? OrbitInk.text : Color(hex: 0xCFCDC8))
            .padding(.horizontal, 8).frame(height: (27 * max(1, prefs.textScale)).rounded())
            .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(c.isPressed ? 0.16 : on ? 0.12 : lit || over ? 0.07 : 0)))
            .contentShape(Rectangle()).onHover { over = $0 }
    }
}

/// Buttons as small engraved plates: one filled, the rest outlined.
struct OrbitPlate: ButtonStyle {
    enum Kind { case main, plain, danger }
    var kind: Kind = .plain
    var wide = false
    @State private var over = false
    @Environment(\.isEnabled) private var enabled
    @ObservedObject private var prefs = Prefs.shared
    func makeBody(configuration c: Configuration) -> some View {
        let fill: Color = switch kind { case .main: OrbitInk.text; case .plain: .white; case .danger: OrbitInk.danger }
        let solid = kind != .plain
        c.label.font(OrbitType.ui(.label, 13, solid ? .semibold : .medium)).offset(y: OrbitType.lift(.label, 13, solid ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(0.6).fixedSize(horizontal: !wide, vertical: true)
            .foregroundStyle(solid ? OrbitInk.night : OrbitInk.text)
            .padding(.horizontal, wide ? 7 : 13).frame(maxWidth: wide ? .infinity : nil).frame(height: (32 * max(1, prefs.textScale * 0.94)).rounded())
            .background(RoundedRectangle(cornerRadius: 7).fill(fill.opacity(solid ? (c.isPressed ? 0.75 : over ? 1 : 0.92) : (c.isPressed ? 0.16 : over ? 0.10 : 0.04))))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(solid ? 0 : over ? 0.34 : 0.20), lineWidth: 0.75))
            .opacity(enabled ? 1 : 0.4).contentShape(Rectangle()).onHover { over = $0 }
    }
}
