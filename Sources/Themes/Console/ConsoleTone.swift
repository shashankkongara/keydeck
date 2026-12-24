import AppKit
import SwiftUI

/// Everything about the device that Settings can change, worked out once and handed
/// down through the environment, so a change repaints exactly what uses it.
struct ConsoleTone: Equatable {
    struct Casing: Equatable {
        let id: String, title: String
        let hi: UInt32, face: UInt32, lo: UInt32        // the shell, lit corner to far corner
        let well: UInt32, bay: UInt32, track: UInt32, slit: UInt32   // hollows, shallow to deep
        let ink: UInt32, soft: UInt32, shade: UInt32
        let key: UInt32, side: UInt32                   // plain keys and their skirts
        var dark = false
    }
    static let casings: [Casing] = [
        .init(id: "cream", title: "Cream", hi: 0xF7F4EC, face: 0xEDE8DD, lo: 0xE0D9CB, well: 0xCFC7B6, bay: 0xC4BBA8, track: 0x8F8673, slit: 0x53493A, ink: 0x2A251E, soft: 0x5A5246, shade: 0x3D2C14, key: 0xF7F4EC, side: 0xB9AF9C),
        .init(id: "sage", title: "Sage", hi: 0xDFE7D9, face: 0xCFD9C8, lo: 0xBECAB6, well: 0xAEBBA5, bay: 0xA4B29B, track: 0x74826B, slit: 0x3B4634, ink: 0x1D261B, soft: 0x3F4B38, shade: 0x1C2B15, key: 0xF3F6ED, side: 0x98A78F),
        .init(id: "rose", title: "Rose", hi: 0xF8E5E0, face: 0xF0D5CF, lo: 0xE3C2BB, well: 0xD4B0A8, bay: 0xCBA59C, track: 0xA0766D, slit: 0x563730, ink: 0x331E1A, soft: 0x623D37, shade: 0x4A1F18, key: 0xFDF4F1, side: 0xC2998F),
        .init(id: "sky", title: "Sky", hi: 0xE1EBF3, face: 0xCFDCE8, lo: 0xBCCBDA, well: 0xAABBCB, bay: 0x9FB1C3, track: 0x6E8295, slit: 0x33414D, ink: 0x1A2430, soft: 0x3B4A59, shade: 0x13273B, key: 0xF4F8FB, side: 0x91A4B7),
        .init(id: "graphite", title: "Graphite", hi: 0x4B4E54, face: 0x3D4045, lo: 0x2F3136, well: 0x27292D, bay: 0x232529, track: 0x17181B, slit: 0x111214, ink: 0xF3F1EB, soft: 0xC6C4BD, shade: 0x000000, key: 0xDFDCD4, side: 0x8D897F, dark: true),
        .init(id: "midnight", title: "Midnight", hi: 0x303D69, face: 0x243055, lo: 0x1A2342, well: 0x151C36, bay: 0x131931, track: 0x0D1224, slit: 0x090D1B, ink: 0xF0F3FC, soft: 0xBCC5E0, shade: 0x00000A, key: 0xDFE3F0, side: 0x7F88A8, dark: true),
    ]
    struct Accent: Equatable { let id: String, title: String, hex: UInt32 }
    static let accents: [Accent] = [
        .init(id: "cobalt", title: "Cobalt", hex: 0x2442F5), .init(id: "emerald", title: "Emerald", hex: 0x0A7D55), .init(id: "violet", title: "Violet", hex: 0x6D2FE0),
        .init(id: "magenta", title: "Magenta", hex: 0xC91A70), .init(id: "marigold", title: "Marigold", hex: 0xF7B500),
    ]
    /// Dots are drawn from `rest` to `lit`. Paper is the odd one out: dark ink on a pale sheet, with no glow.
    struct Display: Equatable { let id: String, title: String, glass: UInt32, rest: UInt32, lit: UInt32; var paper = false }
    static let displays: [Display] = [
        .init(id: "amber", title: "Amber", glass: 0x17110A, rest: 0x261B10, lit: 0xFFB432), .init(id: "green", title: "Green", glass: 0x07120B, rest: 0x0E2216, lit: 0x6CFF9A),
        .init(id: "ice", title: "Ice blue", glass: 0x070E16, rest: 0x101E2C, lit: 0xA5E1FF), .init(id: "paper", title: "Paper", glass: 0xC9C7BA, rest: 0xD0CEC1, lit: 0x24221E, paper: true),
    ]

    var casing = casings[0], accentID = accents[0], display = displays[0]
    var patterns = true, grain = 0.6
    var scale: CGFloat = 1
    var motion = Motion.full
    var faces: [FontRole: Typeface] = [:]

    init() {}
    @MainActor init(_ p: Prefs, reduceMotion: Bool) {
        casing = Self.casings.first { $0.id == p.text(ConsoleOptions.casing) } ?? casing
        accentID = Self.accents.first { $0.id == p.text(ConsoleOptions.accent) } ?? accentID
        display = Self.displays.first { $0.id == p.text(ConsoleOptions.display) } ?? display
        patterns = p.flag(ConsoleOptions.patterns); grain = p.number(ConsoleOptions.grain)
        scale = p.textScale; motion = reduceMotion ? .still : p.motion
        // A family that has been removed counts as the theme's own lettering.
        for r in FontRole.allCases where p.nsFont(r, 12) != nil { faces[r] = p.face(r) }
    }

    // MARK: colors

    var dark: Bool { casing.dark }
    var face: Color { Color(hex: casing.face) }
    var faceHi: Color { Color(hex: casing.hi) }
    var faceLo: Color { Color(hex: casing.lo) }
    var well: Color { Color(hex: casing.well) }
    var bay: Color { Color(hex: casing.bay) }
    var track: Color { Color(hex: casing.track) }
    var slit: Color { Color(hex: casing.slit) }
    var ink: Color { Color(hex: casing.ink) }
    var soft: Color { Color(hex: casing.soft) }
    var shade: Color { Color(hex: casing.shade) }
    var key: Color { Color(hex: casing.key) }
    var side: Color { Color(hex: casing.side) }
    /// The lit rim of a hollow. Dark plastic throws back much less light.
    var edge: Color { .white.opacity(dark ? 0.15 : 0.95) }
    /// Raised pale bars: the reader's jaw and the print head.
    var bar: LinearGradient { LinearGradient(colors: [.white, key, side.mix(with: key, by: 0.55)], startPoint: .top, endPoint: .bottom) }
    var accent: Color { Color(hex: accentID.hex) }
    var accentLo: Color { Color(hex: Self.mix(accentID.hex, 0, 0.36)) }
    var onAccent: Color { Color(hex: Self.contrast(0xFFFFFF, accentID.hex) >= 4.5 ? 0xFFFFFF : Self.printInk) }
    /// The accent as lettering on the casing, moved toward the ink until it reads well.
    var accentInk: Color { Color(hex: accentInkHex) }
    var accentInkHex: UInt32 {
        for t in stride(from: 0.0, through: 1, by: 0.05) {
            let c = Self.mix(accentID.hex, casing.ink, t)
            if min(Self.contrast(c, casing.face), Self.contrast(c, casing.lo)) >= 4.6 { return c }
        }
        return casing.ink
    }

    // The same on every casing: keys, labels and paper are always pale with dark print.
    static let printInk: UInt32 = 0x2A251E
    static let print = Color(hex: printInk), printSoft = Color(hex: 0x5A5246), paper = Color(hex: 0xFCFAF4)
    static let danger = Color(hex: 0xD3262B), dangerLo = Color(hex: 0x8C1216)

    static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
        [16, 8, 0].reduce(0) { out, s in out | UInt32((Double(a >> UInt32(s) & 255) * (1 - t) + Double(b >> UInt32(s) & 255) * t).rounded()) << UInt32(s) }
    }
    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func lum(_ c: UInt32) -> Double {
            func lin(_ s: UInt32) -> Double { let v = Double(c >> s & 255) / 255; return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * lin(16) + 0.7152 * lin(8) + 0.0722 * lin(0)
        }
        let x = lum(a), y = lum(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    // MARK: motion

    var still: Bool { motion == .still }
    /// How far things travel: hover, lift, key travel.
    var reach: CGFloat { motion == .full ? 1 : motion == .gentle ? 0.45 : 0 }
    var pace: Double { motion == .gentle ? 1.7 : 1 }
    func spring(_ duration: Double, _ bounce: Double) -> Animation? {
        switch motion { case .full: .spring(duration: duration, bounce: bounce); case .gentle: .smooth(duration: duration * 1.7); case .still: nil }
    }

    // MARK: type

    /// The chosen font for a role, sized so that its small letters are about as large as the
    /// system's and its tall strokes don't run into the next line. nil means the theme's own.
    func nsFont(_ role: FontRole, _ size: CGFloat, _ weight: NSFont.Weight = .semibold) -> NSFont? {
        guard let face = faces[role], let f = face.nsFont(size: size, weight: weight) else { return nil }
        guard case .family = face, f.xHeight > 0 else { return f }
        let even = min(max(0.52 * size / f.xHeight, 0.88), 1.2), room = max(0.66, 1.75 * size / max(1, f.ascender - f.descender))
        return face.nsFont(size: size * min(even, room), weight: weight)
    }
    /// Two lines of a script with sweeping strokes would tangle.
    var tangles: Bool { nsFont(.label, 20).map { $0.ascender - $0.descender > 28 } ?? false }
    func font(_ role: FontRole, _ size: CGFloat, _ weight: NSFont.Weight = .semibold) -> Font {
        if let f = nsFont(role, size, weight) { return Font(f as CTFont) }
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        if role == .code { return Font(NSFont.monospacedSystemFont(ofSize: size, weight: .medium) as CTFont) }
        return Font((base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base) as CTFont)
    }
}

private struct ToneKey: EnvironmentKey { static let defaultValue = ConsoleTone() }
extension EnvironmentValues {
    var tone: ConsoleTone { get { self[ToneKey.self] } set { self[ToneKey.self] = newValue } }
}

/// Printed text in the user's font and size. A single line steps down in size before it's ever cut.
private struct Printed: ViewModifier {
    @Environment(\.tone) private var tone
    let role: FontRole, size: CGFloat, weight: NSFont.Weight, color: KeyPath<ConsoleTone, Color>?, lines: Int?
    func body(content: Content) -> some View {
        if let color { sized(content).foregroundStyle(tone[keyPath: color]) } else { sized(content) }
    }
    @ViewBuilder private func sized(_ content: Content) -> some View {
        let z = max(size * tone.scale, 11)
        if lines == 1 {
            ViewThatFits(in: .horizontal) {
                ForEach([1, 0.92, 0.84, 0.76, 0.68], id: \.self) { k in content.font(tone.font(role, z * k, weight)).lineLimit(1).fixedSize() }
                content.font(tone.font(role, z * 0.68, weight)).lineLimit(1).fixedSize(horizontal: false, vertical: true)
            }
        } else {
            content.font(tone.font(role, z, weight)).lineLimit(lines).minimumScaleFactor(0.62).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Shadow of something standing `h` points above the surface.
private struct Cast: ViewModifier {
    @Environment(\.tone) private var tone
    let h: CGFloat, strength: Double
    func body(content: Content) -> some View {
        let s = strength * (tone.dark ? 1.7 : 1)
        content.shadow(color: tone.shade.opacity(0.30 * s), radius: h * 0.32, x: h * 0.18, y: h * 0.34)
            .shadow(color: tone.shade.opacity(0.17 * s), radius: h * 1.25, x: h * 0.55, y: h * 1.15)
    }
}

extension View {
    func cast(_ h: CGFloat, _ strength: Double = 1) -> some View { modifier(Cast(h: h, strength: strength)) }
    /// Small print. `nil` keeps whatever color the surroundings set.
    func legend(_ size: CGFloat = 12, _ color: KeyPath<ConsoleTone, Color>? = \.ink, role: FontRole = .label, weight: NSFont.Weight = .semibold, lines: Int? = 1) -> some View {
        modifier(Printed(role: role, size: size, weight: weight, color: color, lines: lines))
    }
}
