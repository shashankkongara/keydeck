import SwiftUI

/// A key with real travel: a cap standing on a darker skirt, sinking into a well.
struct ConsoleKeyStyle: ButtonStyle {
    enum Kind { case plain, accent, danger }
    var kind = Kind.plain
    var corner: CGFloat = 12
    var travel: CGFloat = 6
    var held = false                    // pressed from the keyboard

    func makeBody(configuration c: Configuration) -> some View {
        KeyBody(style: self, down: c.isPressed || held, label: c.label)
    }

    private struct KeyBody<L: View>: View {
        let style: ConsoleKeyStyle, down: Bool, label: L
        @Environment(\.isEnabled) private var enabled
        @Environment(\.tone) private var tone
        @State private var hover = false
        var body: some View {
            let r = RoundedRectangle(cornerRadius: style.corner, style: .continuous), t = style.travel
            // With motion off the cap stays put and darkens instead.
            let sink = down ? t * tone.reach : 0, dim = down && tone.still
            let (top, side, ink): (Color, Color, Color) = switch style.kind {
            case .plain: (tone.key, tone.side, ConsoleTone.print)
            case .accent: (tone.accent, tone.accentLo, tone.onAccent)
            case .danger: (ConsoleTone.danger, ConsoleTone.dangerLo, .white)
            }
            label
                .foregroundStyle(ink)
                .opacity(enabled ? 1 : 0.8)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .background {
                    r.fill(LinearGradient(colors: [top.mix(with: .white, by: hover && !down ? 0.26 : 0.16), top, top.mix(with: .black, by: 0.05)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    r.fill(.black.opacity(dim ? 0.16 : 0))
                    r.strokeBorder(LinearGradient(colors: [.white.opacity(0.85), .white.opacity(0.15), .black.opacity(0.16)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
                }
                .padding(.bottom, t)
                .offset(y: sink)
                .background {
                    r.fill(LinearGradient(colors: [side.mix(with: .white, by: 0.1), side.mix(with: .black, by: 0.18)], startPoint: .top, endPoint: .bottom))
                        .padding(.top, t + sink * 0.7)
                        .cast(sink > 0 ? 1.5 : t * 0.9)
                }
                .saturation(enabled ? 1 : 0.45)
                .padding(3)
                .background(Recess(shape: RoundedRectangle(cornerRadius: style.corner + 3, style: .continuous), depth: 2.5))
                .contentShape(Rectangle())
                .onHover { hover = $0 }
                .animation(tone.still ? nil : down ? .linear(duration: 0.05 * tone.pace) : tone.spring(0.26, 0.5), value: down)
                .onChange(of: down) { Click.play(down ? .down : .up) }
        }
    }
}

struct CopyKey: View {
    @Environment(\.tone) private var tone
    var copied: Bool, held: Bool, s: CGFloat
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    // Light pipe set into the cap.
                    Capsule().fill(copied ? Color(hex: 0xD9FFE4) : tone.accentLo.opacity(0.75))
                        .frame(width: 26 * max(s, 0.8), height: 7)
                        .shadow(color: copied ? Color(hex: 0x8CFFB0) : .clear, radius: 6)
                        .overlay(Capsule().strokeBorder(.black.opacity(0.25), lineWidth: 0.8))
                    Spacer(minLength: 0)
                    Text("return").legend(11, nil).opacity(0.9)
                }
                Spacer(minLength: 0)
                Text(copied ? "Copied" : "Copy").legend(max(30 * s, 21), nil, weight: .bold)
                    .frame(maxWidth: .infinity, maxHeight: max(44 * s, 32), alignment: .leading)
            }
            .padding(.horizontal, 14 * s).padding(.top, 13 * s).padding(.bottom, 9 * s)
            .transaction { $0.animation = nil }
        }
        .buttonStyle(ConsoleKeyStyle(kind: .accent, corner: 15 * max(s, 0.8), travel: 9 * max(s, 0.8), held: held))
        .accessibilityLabel("Copy key")
    }
}

/// A slider you push down against a spring. It flies back up when the key hides.
struct ShowSwitch: View {
    var on: Bool, s: CGFloat
    var action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @Environment(\.tone) private var tone

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                GeometryReader { g in
                    let w = min(g.size.width, 48 * max(s, 0.85)), h = g.size.height, knob = h * 0.42, slot = w * 0.62
                    ZStack(alignment: .top) {
                        Recess(shape: Capsule(), color: tone.track, depth: 5).frame(width: slot)
                        SwitchParts(p: on ? 1 : 0, height: h, knob: knob, width: w, slot: slot)
                    }
                    .frame(maxWidth: .infinity)
                    .animation(tone.spring(on ? 0.18 : 0.42, on ? 0.15 : 0.55), value: on)
                }
                HStack(spacing: 5) {
                    Lamp(light: on ? .warn : .off, size: 7)
                    Text(on ? "Shown" : "Show").legend(12)
                }.frame(height: 15 * tone.scale)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.55)
        .onChange(of: on) { Click.play(.flick) }
        .accessibilityLabel(on ? "Hide key" : "Show key")
    }
}

private struct SwitchParts: View, Animatable {
    @Environment(\.tone) private var tone
    var p: CGFloat
    var height: CGFloat, knob: CGFloat, width: CGFloat, slot: CGFloat
    var animatableData: CGFloat { get { p } set { p = newValue } }
    var body: some View {
        let travel = height - knob - 14, y = 4 + travel * p
        ZStack(alignment: .top) {
            Path { q in
                let top = y + knob - 3, bottom = height - 5, n = 9, cx = width / 2, r = slot * 0.27
                q.move(to: .init(x: cx - r, y: top))
                for i in 1...n { q.addLine(to: .init(x: cx + (i % 2 == 0 ? -r : r), y: top + (bottom - top) * CGFloat(i) / CGFloat(n))) }
            }
            .stroke(LinearGradient(colors: [Color(hex: 0xF2EEE4), Color(hex: 0xA79E8C)], startPoint: .leading, endPoint: .trailing), style: .init(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            .shadow(color: .black.opacity(0.4), radius: 1, x: 0.5, y: 1)
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(LinearGradient(colors: [tone.key.mix(with: .white, by: 0.7), tone.key, tone.key.mix(with: tone.side, by: 0.5)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(LinearGradient(colors: [.white, .black.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
                .overlay {
                    VStack(spacing: 4) {
                        ForEach(0..<3, id: \.self) { _ in
                            Capsule().fill(.black.opacity(0.3)).frame(width: width * 0.52, height: 2)
                                .overlay(alignment: .bottom) { Capsule().fill(.white).frame(height: 0.8).offset(y: 1) }
                        }
                    }
                }
                .frame(width: width, height: knob).cast(5).offset(y: y)
        }
        .frame(width: width, height: height, alignment: .top)
    }
}

/// Small key with its name printed underneath.
struct SmallKey: View {
    var title: String, symbol: String, s: CGFloat
    var lamp: Status.Light?
    var blink = false
    var action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @Environment(\.tone) private var tone
    var body: some View {
        VStack(spacing: 5) {
            Button(action: action) {
                Image(systemName: symbol).font(.system(size: 18 * max(s, 0.8), weight: .semibold)).opacity(enabled ? 1 : 0.4)
            }
            .buttonStyle(ConsoleKeyStyle(corner: 11 * max(s, 0.85), travel: 5))
            .accessibilityLabel(title)
            HStack(spacing: 5) {
                if let lamp { Lamp(light: lamp, size: 7, blink: blink) }
                Text(title).legend(12, enabled ? \.ink : \.soft)
            }.frame(height: 15 * tone.scale).accessibilityHidden(true)
        }
    }
}

/// Delete sits under a clear hinged cover. Lift the cover, then press.
struct GuardedDelete: View {
    @Binding var open: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.tone) private var tone
    var s: CGFloat
    var action: () -> Void

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Button(action: action) {
                    Image(systemName: "eject.fill").font(.system(size: 17 * max(s, 0.8), weight: .bold))
                }
                .buttonStyle(ConsoleKeyStyle(kind: .danger, corner: 11 * max(s, 0.85), travel: 5))
                .allowsHitTesting(open)
                .accessibilityLabel("Delete key").accessibilityHidden(!open)
                Button { flip(true) } label: { cover }
                    .buttonStyle(.plain)
                    .rotation3DEffect(.degrees(open ? 98 : 0), axis: (1, 0, 0), anchor: .top, perspective: 0.3)
                    .allowsHitTesting(!open)
                    .accessibilityLabel("Lift the delete cover").accessibilityHidden(open)
            }
            Text("Delete").legend(12, enabled ? \.ink : \.soft).frame(height: 15 * tone.scale).accessibilityHidden(true)
        }
        .task(id: open) {
            guard open else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { flip(false) }
        }
    }

    func flip(_ up: Bool) {
        Click.play(.flick)
        withAnimation(tone.spring(0.36, up ? 0.3 : 0.45)) { open = up }
    }

    private var cover: some View {
        let r = RoundedRectangle(cornerRadius: 13 * max(s, 0.85), style: .continuous)
        return r.fill(LinearGradient(stops: [.init(color: .white.opacity(0.72), location: 0), .init(color: .white.opacity(0.30), location: 0.42), .init(color: .white.opacity(0.16), location: 0.43), .init(color: .white.opacity(0.34), location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(r.strokeBorder(LinearGradient(colors: [.white, .white.opacity(0.5), .black.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.6))
            .overlay(alignment: .top) {     // hinge
                HStack { ForEach(0..<2, id: \.self) { i in
                    if i == 1 { Spacer() }
                    Capsule().fill(LinearGradient(colors: [Color(hex: 0xF4F0E6), Color(hex: 0x8D8473)], startPoint: .top, endPoint: .bottom)).frame(width: 13, height: 6)
                } }.padding(.horizontal, 9).offset(y: -2)
            }
            .overlay(alignment: .bottom) {  // finger lip
                Capsule().fill(.white.opacity(0.85)).frame(width: 24, height: 4).cast(2).padding(.bottom, 5)
            }
            .cast(4, 0.8)
            .contentShape(Rectangle())
    }
}

/// Speaker holes and a switch for the clicks. It's the same setting as the one in Settings.
struct SoundSwitch: View {
    @ObservedObject private var prefs = Prefs.shared
    @Environment(\.tone) private var tone
    var body: some View {
        let on = prefs.flag(ConsoleOptions.sound)
        Button { prefs.set(ConsoleOptions.sound, .flag(!on)); Click.play(.flick) } label: {
            HStack(spacing: 9) {
                Canvas { g, z in
                    for y in 0..<4 { for x in 0..<7 {
                        let p = CGPoint(x: 2.5 + CGFloat(x) * 5.4 + (y % 2 == 1 ? 2.7 : 0), y: 3 + CGFloat(y) * 5)
                        g.fill(Path(ellipseIn: CGRect(x: p.x - 1.1, y: p.y - 0.6, width: 3.2, height: 3.2)), with: .color(tone.edge))
                        g.fill(Path(ellipseIn: CGRect(x: p.x - 1.5, y: p.y - 1.5, width: 3.2, height: 3.2)), with: .color(tone.shade.opacity(0.78)))
                    } }
                }.frame(width: 41, height: 21)
                ZStack(alignment: on ? .trailing : .leading) {
                    Recess(shape: Capsule(), color: on ? tone.accent : tone.well, depth: 2).frame(width: 30, height: 16)
                    Circle().fill(LinearGradient(colors: [.white, tone.key], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 13, height: 13).cast(2).padding(.horizontal, 1.5)
                }
                .animation(tone.spring(0.22, 0.35), value: on)
                Text(on ? "Clicks on" : "Clicks off").legend(12, \.soft)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Click sounds").accessibilityValue(on ? "On" : "Off")
    }
}
