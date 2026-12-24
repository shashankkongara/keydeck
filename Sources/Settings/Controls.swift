import SwiftUI

/// A slider in the theme's dress. Drag, click the track, or use the arrow keys.
struct SkinSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step = 0.0                      // 0 moves freely
    var low = "", high = ""
    var mark: Double? = nil             // the usual setting, shown as a notch
    var spoken: (Double) -> String = { "\(Int(($0 * 100).rounded())) percent" }
    @FocusState private var focused: Bool
    @State private var held = false
    @Environment(\.skin) private var skin

    private func share(_ v: Double) -> CGFloat { CGFloat((v - range.lowerBound) / (range.upperBound - range.lowerBound)) }
    private func set(_ v: Double) {
        var n = min(max(v, range.lowerBound), range.upperBound)
        if step > 0 { n = (n / step).rounded() * step }
        if let mark, abs(share(n) - share(mark)) < 0.025 { n = mark }       // settles on the usual setting
        if n != value { value = n }
    }
    private func nudge(_ way: Double) {
        let by = step > 0 ? step : (range.upperBound - range.lowerBound) / 20
        var n = value + way * by
        if step > 0 { n = (n / step).rounded() * step }
        value = min(max(n, range.lowerBound), range.upperBound)
    }

    var body: some View {
        HStack(spacing: 11) {
            if !low.isEmpty { Text(low).font(skin.body(12)).foregroundStyle(skin.soft).fixedSize() }
            GeometryReader { g in
                let knob: CGFloat = skin.theme == .orbit ? 14 : 20, run = g.size.width - knob, x = share(value) * run
                ZStack(alignment: .leading) {
                    Capsule().fill(skin.isLight ? AnyShapeStyle(skin.tone.well.shadow(.inner(color: .black.opacity(0.35), radius: 1.5, y: 1))) : AnyShapeStyle(Color.black.opacity(0.45)))
                        .overlay(Capsule().strokeBorder(skin.veil.opacity(0.2), lineWidth: 0.75))
                        .frame(height: skin.theme == .orbit ? 3 : 7)
                    Capsule().fill(LinearGradient(colors: skin.iris, startPoint: .leading, endPoint: .trailing)).frame(width: x + knob / 2, height: skin.theme == .orbit ? 2 : 5).padding(.leading, 1)
                    if let mark { Capsule().fill(skin.soft).frame(width: 2, height: 5).offset(x: share(mark) * run + knob / 2 - 1, y: 12) }
                    face.frame(width: knob, height: knob)
                        .overlay(Circle().strokeBorder(skin.mark, lineWidth: focused ? 2 : 0).padding(-4))
                        .scaleEffect(held ? 1.12 : 1).offset(x: x)
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                    held = true; set(range.lowerBound + Double((d.location.x - knob / 2) / run) * (range.upperBound - range.lowerBound))
                }.onEnded { _ in held = false })
            }
            .frame(minWidth: 120).frame(height: 28)
            .focusable().focused($focused).focusEffectDisabled()
            .onKeyPress(keys: [.leftArrow, .downArrow, .rightArrow, .upArrow], phases: [.down, .repeat]) { k in nudge(k.key == .leftArrow || k.key == .downArrow ? -1 : 1); return .handled }
            if !high.isEmpty { Text(high).font(skin.body(12)).foregroundStyle(skin.soft).fixedSize() }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(spoken(value))
        .accessibilityAdjustableAction { nudge($0 == .increment ? 1 : -1) }
    }

    @ViewBuilder private var face: some View {
        switch skin.theme {
        case .holographic: Circle().fill(.white).shadow(color: .black.opacity(0.5), radius: 3, y: 1)
        case .orbit: Circle().fill(RadialGradient(colors: skin.sun, center: .center, startRadius: 0, endRadius: 8)).shadow(color: skin.sun[1].opacity(0.8), radius: 6)
        case .console: Circle().fill(LinearGradient(colors: [.white, skin.tone.key], startPoint: .top, endPoint: .bottom)).overlay(Circle().strokeBorder(.black.opacity(0.18))).shadow(color: .black.opacity(0.35), radius: 2, y: 1.5)
        case .rack: Circle().fill(LinearGradient(colors: [Color(hex: 0xFFE9B8), Color(hex: 0xC4934A)], startPoint: .topLeading, endPoint: .bottomTrailing)).overlay(Circle().strokeBorder(Color(hex: 0x6E4718))).shadow(color: .black.opacity(0.5), radius: 2, y: 1.5)
        }
    }
}

/// On or off. The knob carries a check, so the state isn't color alone.
struct SkinSwitch: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View { Face(on: c.$isOn, label: c.label) }
    private struct Face<L: View>: View {
        @Binding var on: Bool
        let label: L
        @FocusState private var focused: Bool
        @Environment(\.skin) private var skin
        var body: some View {
            Button { on.toggle() } label: {
                ZStack(alignment: on ? .trailing : .leading) {
                    Capsule().fill(on ? AnyShapeStyle(LinearGradient(colors: skin.isLight ? [skin.tone.accent, skin.tone.accent] : skin.iris.reversed(), startPoint: .leading, endPoint: .trailing)) : AnyShapeStyle(skin.isLight ? skin.tone.track : Color.black.opacity(0.5)))
                        .overlay(Capsule().strokeBorder(skin.veil.opacity(on ? 0.1 : 0.4)))
                    Circle().fill(on || skin.isLight ? .white : skin.soft).shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
                        .overlay { if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(Color(hex: 0x24211C)) } }
                        .frame(width: 18, height: 18).padding(3)
                }
                .frame(width: 42, height: 24).contentShape(Rectangle())
                .animation(skin.still ? nil : .snappy(duration: 0.18), value: on)
            }.buttonStyle(.plain).focused($focused)
                .accessibilityRepresentation { Toggle(isOn: $on) { label } }
        }
    }
}

/// Pick one of a few, each a small tile with an optional swatch. Wraps onto more lines when it must.
struct SkinChoice<ID: Hashable>: View {
    struct Item { let id: ID, title: String; var swatch: [Color] = []; var symbol: String? = nil }
    let title: String
    let items: [Item]
    let chosen: ID
    let pick: (ID) -> Void
    @Environment(\.skin) private var skin

    var body: some View {
        Flow(spacing: 7) { ForEach(items, id: \.id) { Tile(item: $0, on: $0.id == chosen, pick: pick) } }
            .accessibilityElement(children: .contain).accessibilityLabel(title)
    }

    private struct Tile: View {
        let item: Item, on: Bool, pick: (ID) -> Void
        @State private var hover = false
        @Environment(\.skin) private var skin
        var body: some View {
            Button { pick(item.id) } label: {
                HStack(spacing: 8) {
                    if !item.swatch.isEmpty {
                        Circle().fill(item.swatch.count == 1 ? AnyShapeStyle(item.swatch[0]) : AnyShapeStyle(LinearGradient(colors: item.swatch, startPoint: .topLeading, endPoint: .bottomTrailing)))
                            .overlay(Circle().strokeBorder(skin.veil.opacity(0.35))).frame(width: 17, height: 17)
                    }
                    if let s = item.symbol { Image(systemName: s).font(.system(size: skin.s(12), weight: .semibold)).frame(width: 16) }
                    SkinText(item.title, .label, 13, on ? .semibold : .medium)
                    if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(skin.isLight ? skin.mark : skin.text) }
                }
                .padding(.horizontal, 11).frame(height: skin.s(32))
                .background { if on { SkinSelection(radius: skin.corner(10)) } else { SkinTile(hover: hover, radius: skin.corner(10)) } }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).fixedSize().onHover { hover = $0 }
            .accessibilityLabel(item.title).accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}

/// Lays views out in lines, starting a new one when the width runs out.
struct Flow: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let p = place(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width.map { min($0, p.size.width) } ?? p.size.width, height: p.size.height)
    }
    func placeSubviews(in r: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, at) in zip(subviews, place(r.width, subviews).at) { v.place(at: CGPoint(x: r.minX + at.x, y: r.minY + at.y), proposal: ProposedViewSize(width: min(v.sizeThatFits(.unspecified).width, r.width), height: nil)) }
    }
    private func place(_ width: CGFloat, _ views: Subviews) -> (at: [CGPoint], size: CGSize) {
        var at: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, wide: CGFloat = 0
        for v in views {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += line + spacing; line = 0 }
            at.append(CGPoint(x: x, y: y)); x += s.width + spacing; line = max(line, s.height); wide = max(wide, x - spacing)
        }
        return (at, CGSize(width: wide, height: y + line))
    }
}
