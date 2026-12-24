import SwiftUI

/// The live words over a lifted tag. The leather, brass and shutter underneath are modeled in the scene.
struct TagBack: View {
    @ObservedObject var deck: Deck
    @ObservedObject private var prefs = Prefs.shared
    let entry: KeyEntry, layout: RackLayout, still: Bool
    let press: (Int?) -> Void, putBack: () -> Void
    @State private var wipe: CGFloat = 0

    init(deck: Deck, entry: KeyEntry, layout: RackLayout, still: Bool, press: @escaping (Int?) -> Void, putBack: @escaping () -> Void) {
        self.deck = deck; self.entry = entry; self.layout = layout; self.still = still; self.press = press; self.putBack = putBack
    }

    private var k: CGFloat { layout.tagScale }
    private var open: Bool { deck.revealed == entry.name }
    private var known: Bool { KeyTester.canTest(entry.name) }
    private var paper: Bool { prefs.text(RackOptions.tag) == "paper" }

    var body: some View {
        let r = layout.tagRect, s = RackKeyStatus.of(entry, deck.info[entry.name]), ink = paper ? RackInk.dark : RackInk.foil, sunk = prefs.text(RackOptions.tag) == "leather"
        ZStack(alignment: .topLeading) {
            HStack(spacing: 9 * k) {
                BrandIcon(entry.name, style: paper ? BrandIcons.visibleStyle(for: entry.name, onDark: false) : .mono).frame(width: 40 * k, height: 40 * k).foregroundStyle(ink)
                    .shadow(color: .black.opacity(sunk ? 0.6 : 0), radius: 0.4, y: -0.8)
                VStack(alignment: .leading, spacing: 1) {
                    RackText(text: deck.title(entry.name), own: Art.titleFont, size: 24 * k, color: ink, width: 150 * k, height: 32 * k, align: .left, pressed: sunk).accessibilityAddTraits(.isHeader)
                    RackText(text: entry.name, own: Art.plateFont, role: .code, size: 12 * k, color: ink, width: 150 * k, height: 17 * k, align: .left)
                }
            }.frame(width: 200 * k, height: 50 * k, alignment: .leading).offset(x: 24 * k, y: 14 * k)

            let lines = s.long.split(separator: "\n").map(String.init), tint = Color(nsColor: paper ? s.dark : s.tint)
            VStack(alignment: .trailing, spacing: 0) {
                HStack(spacing: 4) {
                    Image(systemName: s.symbol).font(.system(size: 11 * k, weight: .bold)).foregroundStyle(tint)
                    RackText(text: deck.testing.contains(entry.name) ? "Testing" : s.short, own: "AvenirNext-Bold", size: 14 * k, color: tint, height: 20 * k)
                }.frame(maxWidth: 190 * k, alignment: .trailing)
                if lines.count > 1 { ForEach(lines, id: \.self) { RackText(text: $0, size: 11 * k, color: ink, width: 190 * k, height: 16 * k, align: .right) } }
                else { RackText(text: s.long, size: 11 * k, color: ink, width: 190 * k, height: 32 * k, align: .right, lines: 2) }
            }.frame(width: 190 * k, height: 54 * k, alignment: .trailing).offset(x: 264 * k, y: 12 * k)

            window
            buttons
            HStack(spacing: 10) {
                if let d = deck.info[entry.name]?.changed { RackText(text: "Changed \(d.formatted(.relative(presentation: .named)))", size: 12.5, color: RackInk.foil.opacity(0.85), height: 28).padding(.trailing, 4) }
                Button { deck.renaming = entry } label: { small("Rename", "pencil") }.help("Give this key your own name")
                Button(action: putBack) { small("Put back", "arrow.uturn.backward") }.help("Put it back on its hook (Escape)")
            }.buttonStyle(Inset()).frame(width: r.width).offset(y: r.height + 14)
        }
        .frame(width: r.width, height: r.height, alignment: .topLeading).position(x: r.midX, y: r.midY)
        .onChange(of: open, initial: true) { _, o in withAnimation(still ? nil : o ? .easeOut(duration: 0.24).delay(0.03) : .easeIn(duration: 0.08)) { wipe = o ? 1 : 0 } }
    }
    private func small(_ t: String, _ icon: String) -> some View {
        HStack(spacing: 5) { Image(systemName: icon).font(.system(size: 11, weight: .bold)); RackText(text: t, size: 12.5, color: RackInk.foil, height: 24) }.fixedSize()
    }

    private var window: some View {
        let w = RackSize.window
        return ZStack {
            if open {
                RackValue(value: entry.value, size: 13.5 * k).frame(width: (w.width - 50) * k, height: (w.height - 8) * k).padding(.trailing, 30 * k)
                    .mask(alignment: .leading) { Rectangle().scaleEffect(x: wipe, anchor: .leading) }
                    .accessibilityElement().accessibilityLabel("The key is showing on screen")
            } else {
                RackText(text: "Hidden. Press Space to show", own: "AvenirNext-Bold", size: 12.5 * k, width: 232 * k, height: 24 * k).padding(.horizontal, 6 * k).padding(.vertical, 2 * k)
                    .background { RoundedRectangle(cornerRadius: 4).fill(LinearGradient(colors: [Color(hex: 0xF0CC85), Color(hex: 0xD2A456)], startPoint: .top, endPoint: .bottom)).shadow(color: .black.opacity(0.55), radius: 1.5, y: 1.2) }
            }
        }
        .frame(width: w.width * k, height: w.height * k).contentShape(Rectangle()).onTapGesture { Task { await deck.toggleReveal(entry) } }
        .offset(x: w.minX * k, y: w.minY * k)
    }

    private var buttons: some View {
        ForEach(0..<5, id: \.self) { i in
            let r = RackSize.button(i), off = i == 2 && !known, words = [open ? "Hide" : "Show", "Copy", "Test", "Replace", "Delete"][i]
            Button { act(i) } label: {
                RackText(text: words, own: "AvenirNext-Bold", size: 13.5 * k, color: i == 4 ? Color(hex: 0x5E0B04) : Color(hex: 0x1C0F05), width: (r.width - 10) * k, height: (r.height - 8) * k, glow: true)
                    .frame(width: r.width * k, height: r.height * k).contentShape(Rectangle())
            }
            .buttonStyle(Stamped { press($0 ? i : nil) }).disabled(off).opacity(off ? 0.45 : 1)
            .help(off ? "This service can't be tested from here" : ["Show or hide the key (Space)", "Copy the key (Return)", "Ask the service if the key works", "Swap in a new key", "Delete the key"][i])
            .offset(x: r.minX * k, y: r.minY * k)
        }
    }
    private func act(_ i: Int) {
        switch i {
        case 0: Task { await deck.toggleReveal(entry) }
        case 1: Task { await deck.copy(entry) }
        case 2: Task { await deck.test(entry) }
        case 3: deck.sheet = .replace(entry.name)
        default: deck.pendingDelete = entry
        }
    }
}

/// Lettering stamped into a brass button. The button itself is in the scene and moves when pressed.
struct Stamped: ButtonStyle {
    let pressed: (Bool) -> Void
    func makeBody(configuration c: Configuration) -> some View { Face(c: c).onChange(of: c.isPressed) { _, p in pressed(p) } }
    private struct Face: View {
        let c: ButtonStyleConfiguration; @State private var over = false
        var body: some View {
            c.label.background { RoundedRectangle(cornerRadius: 7).fill(.white.opacity(over && !c.isPressed ? 0.22 : 0)).blendMode(.plusLighter).padding(1) }
                .offset(y: c.isPressed ? 0.8 : 0).onHover { over = $0 }
        }
    }
}

/// A shown key, wrapped anywhere and sized so all of it fits. Falls back to the usual font if the chosen one can't be read that small.
struct RackValue: View {
    let value: String, size: CGFloat
    @ObservedObject private var prefs = Prefs.shared
    var body: some View {
        let own = NSFont.monospacedSystemFont(ofSize: 100, weight: .medium), mine = prefs.nsFont(.code, 100, .medium), top = prefs.scaled(size)
        Canvas { ctx, s in
            let t = mine.flatMap { fitted($0, s, from: top, to: 10) } ?? fitted(own, s, from: top, to: 6)
            guard let t else { return }
            ctx.withCGContext { c in
                NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
                let h = t.boundingRect(with: CGSize(width: s.width, height: 9999), options: [.usesLineFragmentOrigin]).height
                t.draw(with: CGRect(x: 0, y: (s.height - h) / 2, width: s.width, height: h + 2), options: [.usesLineFragmentOrigin])
                NSGraphicsContext.restoreGraphicsState()
            }
        }
    }
    private func fitted(_ f: NSFont, _ s: CGSize, from: CGFloat, to: CGFloat) -> NSAttributedString? {
        let p = NSMutableParagraphStyle(); p.lineBreakMode = .byCharWrapping
        for z in stride(from: from, through: to, by: -0.5) {
            let t = NSAttributedString(string: value, attributes: [.font: RackType.sized(f, z), .paragraphStyle: p, .foregroundColor: NSColor(hex: 0x24150A)])
            if t.boundingRect(with: CGSize(width: s.width, height: 9999), options: [.usesLineFragmentOrigin]).height <= s.height { return t }
        }
        return nil
    }
}
