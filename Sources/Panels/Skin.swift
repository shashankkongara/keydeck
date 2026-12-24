import AppKit
import SwiftUI

/// How the shared panels look in each theme: colors, corners and the user's fonts and text size.
/// It's a value, so a panel redraws as soon as any of them changes.
struct PanelSkin: Equatable {
    var theme: AppTheme = .holographic
    var faces: [FontRole: Typeface] = [:]
    var scale: CGFloat = 1
    var motion: Motion = .full
    var tone = ConsoleTone()                // Console's casing, accent and display follow the user's options
    var sun = [Color(hex: 0xFFF3DC), Color(hex: 0xFFC27A)]
    var still: Bool { motion == .still }

    @MainActor static var now: PanelSkin { of(Prefs.shared.theme) }
    @MainActor static func of(_ t: AppTheme, reduceMotion: Bool = false) -> PanelSkin {
        let p = Prefs.shared
        var s = PanelSkin(theme: t, faces: Dictionary(uniqueKeysWithValues: FontRole.allCases.map { ($0, p.face($0)) }), scale: p.textScale, motion: reduceMotion ? .still : p.motion)
        if t == .console { s.tone = ConsoleTone(p, reduceMotion: reduceMotion) }
        if t == .orbit, case .choice(let all) = OrbitOptions.sun.kind, let c = all.first(where: { $0.id == p.text(OrbitOptions.sun) }), c.swatch.count == 2 { s.sun = c.swatch }
        return s
    }

    private func pick<T>(_ holographic: T, _ orbit: T, _ console: T, _ rack: T) -> T {
        switch theme { case .holographic: holographic; case .orbit: orbit; case .console: console; case .rack: rack }
    }
    private func pick(_ h: UInt32, _ o: UInt32, _ c: UInt32, _ r: UInt32) -> Color { Color(hex: pick(h, o, c, r)) }
    /// Status colors for pale and for dark plastic.
    private func casing(_ light: UInt32, _ dark: UInt32) -> UInt32 { tone.dark ? dark : light }

    var isLight: Bool { theme == .console && !tone.dark }
    /// The panel's main color. Lettering on a bright button uses it too.
    var base: Color { pick(0x10121C, 0x0B0D11, tone.casing.face, 0x2E1A0E) }
    var text: Color { pick(0xFFFFFF, 0xF1EEE7, tone.casing.ink, 0xF8EBD0) }
    var soft: Color { pick(0xB3B4BB, 0xA9A9A6, tone.casing.soft, 0xD6BF98) }
    var good: Color { pick(0x74E3B5, 0xC6DCCB, casing(0x155A37, 0x8FE0B4), 0xB5D69A) }
    var warn: Color { pick(0xFFC871, 0xF0B062, casing(0x734200, 0xFFC871), 0xF7C76E) }
    var bad: Color { pick(0xFF9A90, 0xF08A72, casing(0x9C1519, 0xFFB5AD), 0xFFA38F) }
    var mark: Color { pick(Color(hex: 0x8FE3FF), sun[1], tone.accentInk, Color(hex: 0xF0C67A)) }        // what's chosen, and links
    /// A bright "all is well", for shapes rather than text.
    var bright: Color { isLight ? Color(hex: 0x2A9A63) : good }
    /// A wash that lifts or sinks a surface a little.
    var veil: Color { isLight ? tone.shade : theme == .rack ? Color(hex: 0xFFE3B0) : .white }
    var field: Color { isLight ? Color(hex: 0xFCFAF4) : .black.opacity(theme == .rack ? 0.34 : 0.4) }
    var line: Color { pick(Color.white.opacity(0.09), .white.opacity(0.14), tone.dark ? Color.white.opacity(0.14) : tone.shade.opacity(0.2), Color(hex: 0xE8BE74).opacity(0.3)) }
    var iris: [Color] {
        switch theme {
        case .holographic: [Color(hex: 0x8FE3FF), Color(hex: 0xA9B4FF), Color(hex: 0xFFB1D2), Color(hex: 0xFFD9A0)]
        case .orbit: sun
        case .console: [tone.accentInk, tone.accentInk]
        case .rack: [Color(hex: 0xFFE6AE), Color(hex: 0xD9AC5E)]
        }
    }
    /// The iris as a faint glow behind things.
    var haze: [Color] { pick([Color(hex: 0x7FD0FF), Color(hex: 0x8B63FF)], [sun[1], Color(hex: 0x6D7A8C)], [.clear, .clear], [Color(hex: 0xE8A94F), Color(hex: 0x7A3A18)]) }

    var radius: CGFloat { pick(22, 12, 24, 12) }
    var rowRadius: CGFloat { pick(12, 7, 11, 7) }
    func corner(_ r: CGFloat) -> CGFloat { r * pick(1, 0.6, 1, 0.6) }

    // MARK: type

    func s(_ size: CGFloat) -> CGFloat { size * scale }
    /// Fonts whose lines are no taller than usual can also set paragraphs. Others stay on names and buttons.
    func nsFont(_ role: FontRole, _ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont? {
        guard let f = faces[role]?.nsFont(size: 100, weight: weight) else { return nil }
        return f.withSize(s(size) * FontFit.of(f).shrink)
    }
    func font(_ role: FontRole, _ size: CGFloat, _ weight: NSFont.Weight = .regular) -> Font {
        nsFont(role, size, weight).map { Font($0 as CTFont) } ?? own(role, size, weight)
    }
    /// Sentences: the chosen label font when it can carry them, otherwise the theme's.
    func body(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> Font {
        if let f = faces[.label]?.nsFont(size: 100, weight: weight), FontFit.of(f).calm { return Font(f.withSize(s(size)) as CTFont) }
        return own(.label, size, weight)
    }
    /// Paths and other long code: the chosen code font when its lines are ordinary.
    func quietCode(_ size: CGFloat) -> Font {
        if let f = faces[.code]?.nsFont(size: 100), FontFit.of(f).calm { return Font(f.withSize(s(size)) as CTFont) }
        return .system(size: s(size), design: .monospaced)
    }
    private func own(_ role: FontRole, _ size: CGFloat, _ w: NSFont.Weight) -> Font {
        let weight: Font.Weight = w.rawValue >= NSFont.Weight.bold.rawValue ? .bold : w.rawValue >= NSFont.Weight.semibold.rawValue ? .semibold : w.rawValue >= NSFont.Weight.medium.rawValue ? .medium : .regular
        if role == .code { return .system(size: s(size), weight: weight, design: .monospaced) }
        switch theme {
        case .holographic, .console: return .system(size: s(size), weight: weight, design: role == .label && size < 14 ? .default : .rounded)
        case .orbit: return .system(size: s(size), weight: weight)
        case .rack: return role == .label ? .custom("Avenir Next", fixedSize: s(size)).weight(weight == .regular ? .medium : weight) : .custom("Baskerville-Bold", fixedSize: s(size) * 1.08)
        }
    }
}

/// Measured once per font: how far its letters reach, so tall scripts fit the same rows as plain type.
struct FontFit {
    let shrink: CGFloat     // brings a very tall face down to size
    let calm: Bool          // fit for sentences
    @MainActor private static var seen: [String: FontFit] = [:]
    static func of(_ f: NSFont) -> FontFit { MainActor.assumeIsolated { measure(f) } }
    @MainActor private static func measure(_ f: NSFont) -> FontFit {
        if let hit = seen[f.fontName] { return hit }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "KeyDgpfl", attributes: [.font: f]))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let tall = ink.height / f.pointSize, box = (f.ascender - f.descender) / f.pointSize
        let out = FontFit(shrink: max(0.72, min(1, 1.6 / max(tall, 0.1))), calm: box < 1.5 && tall < 1.25 && ink.width / f.pointSize < 6)
        seen[f.fontName] = out
        return out
    }
}

private struct SkinKey: EnvironmentKey { static let defaultValue = PanelSkin() }
extension EnvironmentValues { var skin: PanelSkin { get { self[SkinKey.self] } set { self[SkinKey.self] = newValue } } }

/// Dresses a panel or window in the current theme and follows every change.
private struct Skinned: ViewModifier {
    @ObservedObject private var prefs = Prefs.shared
    @Environment(\.accessibilityReduceMotion) private var reduce
    func body(content: Content) -> some View {
        let skin = PanelSkin.of(prefs.theme, reduceMotion: reduce)
        content.environment(\.skin, skin).environment(\.tone, skin.tone).environment(\.colorScheme, skin.isLight ? .light : .dark).foregroundStyle(skin.text).tint(skin.mark)
    }
}

extension View { func skinned() -> some View { modifier(Skinned()) } }

// MARK: - Text

/// One line in the user's font for its role, sitting at the same height whatever the font.
struct SkinText: View {
    let text: String, role: FontRole, size: CGFloat
    var weight: NSFont.Weight = .regular
    var hits: [Int] = [], tint: Color? = nil
    var cut: Text.TruncationMode = .middle
    @Environment(\.skin) private var skin

    init(_ text: String, _ role: FontRole = .label, _ size: CGFloat = 13, _ weight: NSFont.Weight = .regular, hits: [Int] = [], tint: Color? = nil, cut: Text.TruncationMode = .middle) {
        self.text = text; self.role = role; self.size = size; self.weight = weight; self.hits = hits; self.tint = tint; self.cut = cut
    }

    var body: some View {
        if let f = skin.nsFont(role, size, weight) {
            line(Font(f as CTFont)).fixedSize(horizontal: false, vertical: true)
                .offset(y: -(f.ascender + f.descender - f.capHeight) / 2)       // centers the capitals, not the line box
                .frame(height: (skin.s(size) * 1.25).rounded())
        } else { line(skin.font(role, size, weight)) }
    }

    private func line(_ font: Font) -> some View {
        Text(marked(font)).lineLimit(1).truncationMode(cut).minimumScaleFactor(0.8)
    }

    /// Matched letters stand out by weight and color, and the others step back a little.
    private func marked(_ font: Font) -> AttributedString {
        var out = AttributedString(text)
        out.font = font
        guard !hits.isEmpty else { return out }
        let set = Set(hits), color = (tint ?? skin.mark).mix(with: skin.text, by: skin.isLight ? 0.35 : 0.3)
        for (i, at) in out.characters.indices.enumerated().reversed() {
            let r = at..<out.characters.index(after: at)
            out[r].foregroundColor = set.contains(i) ? color : skin.soft
            if set.contains(i) { out[r].font = font.weight(.heavy); out[r].underlineStyle = skin.faces[role] == .theme || skin.faces[role] == nil ? nil : .single }
        }
        return out
    }
}

/// A heading in the theme's own lettering, or in the user's font made of the same material.
struct SkinHeading: View {
    let text: String
    var size: CGFloat = 22
    var lit = false         // Holographic only: foil that follows the light
    @Environment(\.skin) private var skin

    init(_ text: String, _ size: CGFloat = 22, lit: Bool = false) { self.text = text; self.size = size; self.lit = lit }

    var body: some View {
        Group {
            if skin.theme == .orbit {       // scales itself to the room it gets
                Engraved(text, cap: size * 0.72).foregroundStyle(skin.text).frame(maxHeight: skin.s(size) * 1.5, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            } else {
                ViewThatFits(in: .horizontal) {
                    native(size).fixedSize()
                    native(size * 0.8).fixedSize()
                    SkinText(text, .heading, size * 0.8, .bold)
                }
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(text).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func native(_ size: CGFloat) -> some View {
        switch skin.theme {
        case .holographic: DeckHeading(text, size: size, style: lit ? .foil : .calm)
        case .orbit: EmptyView()
        case .console: Heading(text, cap: size * 0.72)
        case .rack: Brass { SkinText(text, .heading, size, .bold) }
        }
    }
}

/// Cast brass lettering, lit from above.
struct Brass<C: View>: View {
    @ViewBuilder let content: C
    var body: some View {
        content.foregroundStyle(LinearGradient(colors: [Color(hex: 0xFFEBB8), Color(hex: 0xF0C67A), Color(hex: 0xC8934A)], startPoint: .top, endPoint: .bottom))
            .shadow(color: .black.opacity(0.7), radius: 1, x: 0.5, y: 1.5)
    }
}

/// The KeyDeck name as the theme draws it.
struct SkinWordmark: View {
    let theme: AppTheme, cap: CGFloat
    var body: some View {
        switch theme {
        case .holographic: DeckWordmark(height: cap)
        case .orbit: OrbitWordmark(cap: cap * 1.1, moving: false, font: Prefs.shared.nsFont(.title, 100)).id(Prefs.shared.face(.title)).frame(width: OrbitWordmark.width(cap * 1.1), height: OrbitWordmark.height(cap * 1.1))
        case .console: ConsoleWordmark().environment(\.tone, ConsoleTone(Prefs.shared, reduceMotion: true)).scaleEffect(cap / 20, anchor: .leading)
        case .rack:
            let f = Prefs.shared.nsFont(.title, 100, .bold) ?? NSFont(name: "Baskerville-Bold", size: 100) ?? .boldSystemFont(ofSize: 100)
            Brass { Text("KeyDeck").font(Font(f.withSize(cap * 100 / max(f.capHeight, 40)) as CTFont)).kerning(cap * 0.05).lineLimit(1).fixedSize() }
                .frame(height: cap * 1.6)
        }
    }
}

// MARK: - Surfaces

/// Grain made once on the processor, so a panel never has to start the 3D themes.
enum SkinGrain {
    static let wood = make(420, 210) { x, y in
        let warp = noise(x * 0.008, y * 0.05) * 5
        let rings = abs((y * 0.10 + warp).truncatingRemainder(dividingBy: 1) * 2 - 1)
        return 0.16 + 0.42 * rings * 0.6 + 0.30 * noise(x * 0.02, y * 0.7) - 0.18
    }
    static let leather = make(256, 256) { x, y in 0.12 + 0.5 * abs(noise(x * 0.22, y * 0.22) - 0.5) + 0.2 * abs(noise(x * 0.5, y * 0.5) - 0.5) }

    private static func hash(_ x: Int, _ y: Int) -> Double {
        var h = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263); h = (h ^ (h >> 13)) &* 1_274_126_177
        return Double((h ^ (h >> 16)) & 0xFFFF) / 65535
    }
    private static func noise(_ x: Double, _ y: Double) -> Double {
        let xi = Int(floor(x)), yi = Int(floor(y)), fx = x - floor(x), fy = y - floor(y), u = fx * fx * (3 - 2 * fx), v = fy * fy * (3 - 2 * fy)
        let a = hash(xi, yi), b = hash(xi + 1, yi), c = hash(xi, yi + 1), d = hash(xi + 1, yi + 1)
        return (a + (b - a) * u) * (1 - v) + (c + (d - c) * u) * v
    }
    /// Black with the given strength, to lay over a color.
    private static func make(_ w: Int, _ h: Int, _ f: (Double, Double) -> Double) -> CGImage {
        var px = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h { for x in 0..<w { px[(y * w + x) * 4 + 3] = UInt8(max(0, min(1, f(Double(x), Double(y)))) * 255) } }
        return cgImage(px, w, h)
    }
}

/// The material a panel is made of. `glow` is the color of what's selected.
struct SkinMaterial: View {
    var glow: [Color] = []
    @Environment(\.skin) private var skin
    var body: some View {
        let first = glow.first ?? skin.haze[0], last = glow.last ?? skin.haze[1]
        ZStack {
            switch skin.theme {
            case .holographic:
                skin.base
                RadialGradient(colors: [first.opacity(0.17), .clear], center: .topTrailing, startRadius: 0, endRadius: 420)
                RadialGradient(colors: [last.opacity(0.12), .clear], center: .bottomLeading, startRadius: 0, endRadius: 380)
            case .orbit:
                skin.base
                RadialGradient(colors: [first.opacity(0.13), .clear], center: .topTrailing, startRadius: 0, endRadius: 300)
                Canvas { ctx, size in
                    let c = CGPoint(x: size.width, y: 0)
                    for i in 0..<9 {
                        let r = 70 + CGFloat(i) * 62
                        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r * 1.5, y: c.y - r * 0.8, width: r * 3, height: r * 1.6)), with: .color(.white.opacity(0.055)), lineWidth: 0.75)
                    }
                    var rng = Seeded(11)
                    for _ in 0..<Int(size.width * size.height / 5200) {
                        let p = CGPoint(x: .random(in: 0...size.width, using: &rng), y: .random(in: 0...size.height, using: &rng)), d = CGFloat.random(in: 0.5...1.3, using: &rng)
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: d, height: d)), with: .color(.white.opacity(.random(in: 0.08...0.4, using: &rng))))
                    }
                }
            case .console:
                LinearGradient(colors: [skin.tone.faceHi, skin.tone.face, skin.tone.faceLo], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(decorative: Grain.image, scale: 2).resizable(resizingMode: .tile).opacity(skin.tone.grain * 1.7)
            case .rack:
                Color(hex: 0x4A2A17)
                Image(decorative: SkinGrain.leather, scale: 2).resizable(resizingMode: .tile)
                RadialGradient(colors: [Color(hex: 0xFFC878).opacity(0.13), .clear], center: .top, startRadius: 0, endRadius: 460)
                LinearGradient(colors: [.clear, .black.opacity(0.28)], startPoint: .top, endPoint: .bottom)
            }
        }
        .animation(skin.motion == .still ? nil : .easeOut(duration: 0.25), value: glow)
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

extension View {
    /// A floating panel in the theme's material, with its edge and shadow.
    func skinSurface(glow: [Color] = []) -> some View { modifier(SkinSurface(glow: glow)) }
}

private struct SkinSurface: ViewModifier {
    let glow: [Color]
    @Environment(\.skin) private var skin
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: skin.radius, style: .continuous)
        content.background {
            SkinMaterial(glow: glow).clipShape(shape)
                .shadow(color: .black.opacity(skin.isLight ? 0.35 : 0.55), radius: skin.isLight ? 24 : 40, y: skin.isLight ? 14 : 20)
        }
        .overlay { SkinEdge().allowsHitTesting(false).accessibilityHidden(true) }
    }
}

/// The rim of a panel: lit glass, a double hairline, a molded lip, or brass and stitching.
struct SkinEdge: View {
    @Environment(\.skin) private var skin
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: skin.radius, style: .continuous)
        switch skin.theme {
        case .holographic:
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.06), .white.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
        case .orbit:
            shape.strokeBorder(.white.opacity(0.26), lineWidth: 0.75)
            RoundedRectangle(cornerRadius: skin.radius - 4, style: .continuous).inset(by: 4).stroke(.white.opacity(0.08), lineWidth: 0.5)
        case .console:
            shape.strokeBorder(LinearGradient(colors: skin.tone.dark ? [.white.opacity(0.35), .white.opacity(0.06), .black.opacity(0.5)] : [.white, .white.opacity(0.3), skin.tone.shade.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
        case .rack:
            shape.strokeBorder(LinearGradient(colors: [Color(hex: 0xFFE3A6), Color(hex: 0xB98440), Color(hex: 0xE3B568), Color(hex: 0x7E5424)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2.5)
            RoundedRectangle(cornerRadius: skin.radius - 5, style: .continuous).inset(by: 6.5).stroke(.black.opacity(0.35), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [5, 4])).offset(y: 1)
            RoundedRectangle(cornerRadius: skin.radius - 5, style: .continuous).inset(by: 6.5).stroke(Color(hex: 0xD9B27A).opacity(0.75), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [5, 4]))
        }
    }
}

/// A dividing line: a hairline, or a molded seam.
struct SkinRule: View {
    var vertical = false
    @Environment(\.skin) private var skin
    var body: some View {
        ZStack {
            Rectangle().fill(skin.line)
            if skin.isLight { Rectangle().fill(skin.tone.edge).offset(x: vertical ? 1 : 0, y: vertical ? 0 : 1) }
        }
        .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1).padding(.horizontal, skin.theme == .rack && !vertical ? 12 : 0).padding(.vertical, skin.theme == .rack && vertical ? 0 : 0)
        .accessibilityHidden(true)
    }
}

/// What a chosen row or tile rests on.
struct SkinSelection: View {
    var colors: [Color] = []
    var radius: CGFloat? = nil
    @Environment(\.skin) private var skin
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius ?? skin.rowRadius, style: .continuous), a = colors.first ?? skin.mark, b = colors.last ?? skin.mark
        switch skin.theme {
        case .holographic:
            shape.fill(LinearGradient(colors: [a.opacity(0.26), b.opacity(0.09)], startPoint: .leading, endPoint: .trailing))
                .overlay(shape.strokeBorder(LinearGradient(colors: [a.opacity(0.55), .white.opacity(0.06)], startPoint: .topLeading, endPoint: .trailing)))
        case .orbit:
            shape.fill(.white.opacity(0.09)).overlay(shape.strokeBorder(.white.opacity(0.32), lineWidth: 0.75))
        case .console:
            shape.fill(skin.isLight ? Color(hex: 0xFDFBF6) : .white.opacity(0.13)).overlay(shape.strokeBorder(skin.tone.accentInk, lineWidth: 1.75)).shadow(color: .black.opacity(0.2), radius: 2, y: 1.5)
        case .rack:
            shape.fill(LinearGradient(colors: [Color(hex: 0xFFD98F).opacity(0.24), Color(hex: 0xFFD98F).opacity(0.12)], startPoint: .top, endPoint: .bottom))
                .overlay(shape.strokeBorder(Color(hex: 0xE8BE74).opacity(0.85), lineWidth: 1.2))
        }
    }
}

/// A text field's well.
struct SkinField: ViewModifier {
    var on = false
    var height: CGFloat = 34
    @Environment(\.skin) private var skin
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: skin.corner(10), style: .continuous)
        content.textFieldStyle(.plain).padding(.horizontal, 11).frame(height: skin.s(height))
            .background(shape.fill(skin.field.shadow(.inner(color: .black.opacity(skin.isLight ? 0.28 : 0.4), radius: 1.5, y: 1))))
            .overlay(shape.strokeBorder(on ? skin.mark : skin.veil.opacity(skin.isLight ? 0.3 : 0.22), lineWidth: on ? 1.5 : 1))
    }
}

/// A tile that isn't chosen.
struct SkinTile: View {
    var hover = false
    var radius: CGFloat? = nil
    @Environment(\.skin) private var skin
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius ?? skin.rowRadius, style: .continuous)
        shape.fill(skin.isLight ? Color.white.opacity(hover ? 0.85 : 0.5) : skin.veil.opacity(hover ? 0.13 : 0.06))
            .overlay(shape.strokeBorder(skin.veil.opacity(skin.isLight ? 0.18 : 0.12), lineWidth: skin.theme == .orbit ? 0.75 : 1))
    }
}

// MARK: - Buttons and keys

struct SkinButton: View {
    enum Kind { case main, quiet, danger }
    let title: String
    var symbol: String? = nil
    var kind = Kind.quiet
    var small = false
    let action: () -> Void
    @Environment(\.skin) private var skin

    init(_ title: String, symbol: String? = nil, _ kind: Kind = .quiet, small: Bool = false, action: @escaping () -> Void) {
        self.title = title; self.symbol = symbol; self.kind = kind; self.small = small; self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let symbol { Image(systemName: symbol).font(.system(size: skin.s(12), weight: .semibold)) }
                SkinText(title, .label, 13, .semibold)
            }
        }
        .buttonStyle(Face(kind: kind, small: small)).fixedSize().accessibilityLabel(title)
    }

    private struct Face: ButtonStyle {
        let kind: Kind, small: Bool
        func makeBody(configuration c: Configuration) -> some View { Plate(kind: kind, small: small, down: c.isPressed, label: c.label) }
    }

    private struct Plate<L: View>: View {
        let kind: Kind, small: Bool, down: Bool, label: L
        @State private var hover = false
        @Environment(\.skin) private var skin
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            let h = skin.s(small ? 28 : 33), r = RoundedRectangle(cornerRadius: skin.theme == .holographic ? h / 2 : skin.corner(10), style: .continuous)
            Group {
                switch skin.theme {
                case .holographic:
                    label.foregroundStyle(kind == .quiet ? skin.text : skin.base).padding(.horizontal, small ? 12 : 15).frame(height: h)
                        .background { if kind == .quiet { r.fill(.white.opacity(hover ? 0.2 : 0.1)).overlay(r.strokeBorder(.white.opacity(0.2))) } else { r.fill(kind == .danger ? skin.bad : hover ? .white : Color(hex: 0xECEFF6)) } }
                case .orbit:
                    label.foregroundStyle(kind == .quiet ? skin.text : skin.base).padding(.horizontal, small ? 11 : 14).frame(height: h)
                        .background { if kind == .quiet { r.fill(.white.opacity(hover ? 0.12 : 0.05)).overlay(r.strokeBorder(.white.opacity(hover ? 0.4 : 0.24), lineWidth: 0.75)) } else { r.fill((kind == .danger ? skin.bad : skin.text).opacity(hover ? 1 : 0.93)) } }
                case .console:
                    let k = skin.tone, top = kind == .main ? k.accent : kind == .danger ? Color(hex: 0xD3262B) : k.key, side = kind == .main ? k.accentLo : kind == .danger ? Color(hex: 0x8C1216) : k.side
                    let t: CGFloat = 3, sink = down ? t : 0
                    label.foregroundStyle(kind == .main ? k.onAccent : kind == .danger ? .white : Color(hex: 0x2A251E)).padding(.horizontal, small ? 12 : 15).frame(height: h - 1)
                        .background {
                            r.fill(LinearGradient(colors: [top.mix(with: .white, by: hover ? 0.24 : 0.13), top], startPoint: .top, endPoint: .bottom))
                                .overlay(r.strokeBorder(LinearGradient(colors: [.white.opacity(0.8), .black.opacity(0.14)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                        }
                        .offset(y: sink).padding(.bottom, t)
                        .background { r.fill(side).padding(.top, t).shadow(color: .black.opacity(0.28), radius: 2, y: 1.5) }
                case .rack:
                    label.foregroundStyle(kind == .main ? Color(hex: 0x24150A) : skin.text).padding(.horizontal, small ? 12 : 15).frame(height: h)
                        .background {
                            if kind == .quiet { r.fill(.black.opacity(hover ? 0.12 : 0.28)).overlay(r.strokeBorder(Color(hex: 0xE8BE74).opacity(0.6), lineWidth: 1)) }
                            else {
                                r.fill(LinearGradient(colors: kind == .danger ? [Color(hex: 0xA5291B), Color(hex: 0x7C170C)] : [Color(hex: 0xF8DDA0), Color(hex: 0xD9AC5E), Color(hex: 0xC4934A)], startPoint: .top, endPoint: .bottom))
                                    .overlay(r.strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .black.opacity(0.3)], startPoint: .top, endPoint: .bottom)))
                                    .brightness(hover ? 0.04 : 0).shadow(color: .black.opacity(0.4), radius: 2, y: 1.5)
                            }
                        }
                }
            }
            .opacity(!enabled ? 0.45 : down && skin.theme != .console ? 0.78 : 1).contentShape(Rectangle()).onHover { hover = $0 }
        }
    }
}

/// A keyboard key, drawn small. The visible hint for a shortcut.
struct SkinCap: View {
    let text: String
    init(_ text: String) { self.text = text }
    @Environment(\.skin) private var skin
    var body: some View {
        let r = RoundedRectangle(cornerRadius: skin.corner(6), style: .continuous)
        Text(text).font(.system(size: skin.s(11), weight: .semibold, design: .rounded)).foregroundStyle(skin.isLight ? skin.text : skin.text.opacity(0.85))
            .padding(.horizontal, 6).frame(minWidth: 21, minHeight: skin.s(19))
            .background { r.fill(skin.isLight ? Color.white : skin.veil.opacity(0.13)).overlay(r.strokeBorder(skin.veil.opacity(skin.isLight ? 0.28 : 0.12))) }
            .fixedSize().accessibilityHidden(true)
    }
}

// MARK: - Keys

/// A service's logo on the theme's own small ground.
struct KeyChip: View {
    let provider: Provider
    var size: CGFloat = 32
    @Environment(\.skin) private var skin
    var body: some View {
        let a = provider.colors.first ?? .white, b = provider.colors.last ?? .gray
        Group {
            switch skin.theme {
            case .holographic:
                let shape = RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
                ServiceMark(provider: provider, size: size * 0.64).frame(width: size, height: size).background {
                    shape.fill(skin.base)
                        .overlay(shape.fill(LinearGradient(colors: [b.opacity(0.42), b.opacity(0.16)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                        .overlay(shape.strokeBorder(LinearGradient(colors: [a.opacity(0.75), a.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.75))
                }
            case .orbit:
                ServiceMark(provider: provider, size: size * 0.6).frame(width: size, height: size)
                    .background { Circle().strokeBorder(.white.opacity(0.2), lineWidth: 0.75).padding(size * 0.03) }
            case .console, .rack:
                // Paper, so a dark logo shows as it is.
                let shape = RoundedRectangle(cornerRadius: skin.theme == .rack ? size / 2 : size * 0.24, style: .continuous)
                Group {
                    if !BrandIcons.has(provider.id), provider.symbol == "key.fill", let letter = provider.title.first { Text(String(letter)).font(.system(size: size * 0.5, weight: .heavy, design: .rounded)) }
                    else { BrandIcon(provider.id, style: BrandIcons.visibleStyle(for: provider.id, onDark: false)) }
                }.foregroundStyle(Color(hex: 0x24150A)).frame(width: size * 0.6, height: size * 0.6)
                    .frame(width: size, height: size).background {
                        shape.fill(Color(hex: skin.theme == .rack ? 0xF6EAD0 : 0xFDFBF6))
                            .overlay(shape.strokeBorder(skin.theme == .rack ? AnyShapeStyle(LinearGradient(colors: [Color(hex: 0xFFE3A6), Color(hex: 0x9C6C30)], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(b.opacity(0.75)), lineWidth: skin.theme == .rack ? 1.6 : 1.5))
                    }
            }
        }.accessibilityHidden(true)
    }
}

/// The chosen key as the theme shows keys: a foil card, a world, a cartridge or a leather tag.
struct KeyToken: View {
    let provider: Provider, title: String
    @Environment(\.skin) private var skin
    var body: some View {
        let a = provider.colors.first ?? .white, b = provider.colors.last ?? .gray, h: CGFloat = 104
        Group {
            switch skin.theme {
            case .holographic:
                VStack(alignment: .leading, spacing: 2) {
                    ServiceMark(provider: provider, size: 38); Spacer(minLength: 0); name(.white)
                }.padding(13).frame(maxWidth: .infinity, alignment: .leading).frame(height: h).holoCard(colors: provider.colors, cornerRadius: 14)
            case .orbit:
                HStack(spacing: 14) {
                    World(colors: provider.colors).frame(width: 78, height: 78)
                    VStack(alignment: .leading, spacing: 5) { ServiceMark(provider: provider, size: 20); name(skin.text) }
                    Spacer(minLength: 0)
                }.padding(.horizontal, 6).frame(height: h)
            case .console:
                HStack(spacing: 12) {
                    CartridgeView(name: provider.id, title: title, width: 100).frame(width: 100, height: 100 * CartridgeView.ratio)
                    VStack(alignment: .leading, spacing: 3) { name(skin.text) }
                    Spacer(minLength: 0)
                }.padding(.horizontal, 4).frame(height: h)
            case .rack: LeatherTag(provider: provider, a: a, b: b) { name(Color(hex: 0xFFE9BE)) }.frame(height: h)
            }
        }.accessibilityHidden(true)
    }
    private func name(_ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            SkinText(title, .label, 15, .bold).foregroundStyle(c)
            SkinText(provider.id, .code, 11, .medium).foregroundStyle(c.opacity(skin.isLight ? 0.8 : 0.85))
        }
    }
}

/// A small lit planet in a service's colors.
struct World: View {
    let colors: [Color]
    var body: some View {
        let a = colors.first ?? .white, b = colors.last ?? .gray
        GeometryReader { g in
            let d = min(g.size.width, g.size.height)
            Circle().fill(LinearGradient(stops: [.init(color: a, location: 0), .init(color: b, location: 0.3), .init(color: a.mix(with: .white, by: 0.2), location: 0.42), .init(color: b, location: 0.55), .init(color: a, location: 0.7), .init(color: b, location: 1)], startPoint: .init(x: 0.45, y: 0), endPoint: .init(x: 0.55, y: 1)))
                .overlay(Circle().fill(RadialGradient(colors: [.white.opacity(0.35), .clear, .black.opacity(0.55), .black.opacity(0.93)], center: .init(x: 0.3, y: 0.3), startRadius: 0, endRadius: d * 0.8)))
                .overlay(Circle().strokeBorder(LinearGradient(colors: [a.mix(with: .white, by: 0.5).opacity(0.8), .clear], startPoint: .topLeading, endPoint: .center), lineWidth: max(0.5, d * 0.012)))
                .frame(width: d, height: d).shadow(color: a.opacity(0.35), radius: d * 0.1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct LeatherTag<C: View>: View {
    let provider: Provider, a: Color, b: Color
    @ViewBuilder let name: C
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous), hide = b.mix(with: Color(hex: 0x2A1408), by: 0.45)
        HStack(spacing: 11) { KeyChip(provider: provider, size: 40); name; Spacer(minLength: 0) }
            .padding(.horizontal, 15).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                shape.fill(LinearGradient(colors: [hide.mix(with: .white, by: 0.08), hide.mix(with: .black, by: 0.25)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(Image(decorative: SkinGrain.leather, scale: 2).resizable(resizingMode: .tile).clipShape(shape))
                    .overlay(shape.inset(by: 6).stroke(Color(hex: 0xF0D9A8).opacity(0.75), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [5, 4])))
                    .shadow(color: .black.opacity(0.5), radius: 5, x: 2, y: 4)
            }
    }
}
