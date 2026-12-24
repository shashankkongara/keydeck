import SwiftUI

/// The Holographic theme's own choices. Settings shows them in this order.
enum HoloOptions {
    static let background = ThemeOption(id: "holographic.background", title: "Background", kind: .choice([
        .init(id: "follow", title: "Follow the card", swatch: [Color(hex: 0xF0A070), Color(hex: 0x6FA8FF), Color(hex: 0x4FD1A5)]),
        .init(id: "aurora", title: "Aurora", swatch: Backdrop.aurora.colors),
        .init(id: "dusk", title: "Dusk", swatch: Backdrop.dusk.colors),
        .init(id: "ink", title: "Deep ink", swatch: [Color(hex: 0x2A3042), Color(hex: 0x0A0C13)]),
    ]), fallback: .text("follow"))
    static let foil = ThemeOption(id: "holographic.foil", title: "Foil", help: "How much color breaks out when a card catches the light",
                                  kind: .slider(0...1, low: "Soft", high: "Bright"), fallback: .number(0.5))
    static let engraving = ThemeOption(id: "holographic.engraving", title: "Engraving", kind: .choice([
        .init(id: "petals", title: "Petals"), .init(id: "waves", title: "Waves"), .init(id: "rays", title: "Rays"),
        .init(id: "diamonds", title: "Diamonds"), .init(id: "none", title: "Plain"),
    ]), fallback: .text("petals"))
    static let tilt = ThemeOption(id: "holographic.tilt", title: "Tilt", help: "How far a card leans toward the pointer",
                                  kind: .slider(0...1, low: "Flat", high: "Steep"), fallback: .number(0.5))
    static let cards = ThemeOption(id: "holographic.cards", title: "Card size", kind: .choice([
        .init(id: "small", title: "Small"), .init(id: "fit", title: "Fit the window"), .init(id: "large", title: "Large"),
    ]), fallback: .text("fit"))
    static let ages = ThemeOption(id: "holographic.ages", title: "Show how old each key is", kind: .toggle, fallback: .flag(true))

    static let all: [ThemeOption] = [background, foil, engraving, tilt, cards, ages]
}

/// What the background is made of.
enum Backdrop: String {
    case follow, aurora, dusk, ink
    /// The colors with no card in hand.
    var colors: [Color] {
        switch self {
        case .follow, .aurora: [Color(.sRGB, red: 0.16, green: 0.66, blue: 0.62), Color(.sRGB, red: 0.20, green: 0.34, blue: 0.80)]
        case .dusk: [Color(hex: 0xF08A5D), Color(hex: 0x8A3FA8)]
        case .ink: [Color(hex: 0x3A4866), Color(hex: 0x2A2F4A)]
        }
    }
    /// How brightly the curtains of light show. Deep ink has only its smoke.
    var curtains: Float { self == .ink ? 0 : 1 }
}

/// How much may move, from the setting and the system's Reduce Motion together.
@propertyWrapper struct Pace: DynamicProperty {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @ObservedObject private var prefs = Prefs.shared
    var wrappedValue: Motion { reduce ? .still : prefs.motion }
}

extension Motion {
    /// Speeds and distances are multiplied by this.
    var amount: Double { self == .full ? 1 : self == .gentle ? 0.45 : 0 }
    /// A spring for things that move. Gentle takes longer and never overshoots. Still jumps.
    func spring(_ duration: Double, bounce: Double = 0) -> Animation? {
        switch self { case .full: .spring(duration: duration, bounce: bounce); case .gentle: .spring(duration: duration * 1.5, bounce: 0); case .still: nil }
    }
}

/// One line in a font the person may have chosen. Its box depends only on the size, so a very tall font can't push the layout around:
/// tall fonts come out smaller, long text shrinks a little, then shortens.
struct HoloText: View {
    let text: String
    let role: FontRole
    let size: CGFloat
    var weight: NSFont.Weight = .regular
    var cut: Text.TruncationMode = .tail
    @ObservedObject private var prefs = Prefs.shared

    init(_ text: String, _ role: FontRole = .label, _ size: CGFloat, _ weight: NSFont.Weight = .regular, cut: Text.TruncationMode = .tail) {
        self.text = text; self.role = role; self.size = size; self.weight = weight; self.cut = cut
    }

    var body: some View {
        let font = Self.nsFont(role, size, weight)
        Text(text).font(Font(font as CTFont)).lineLimit(1).truncationMode(cut).minimumScaleFactor(0.72)
            .fixedSize(horizontal: false, vertical: true)
            .offset(y: Self.lift(font))
            .frame(height: Self.height(size))
    }

    /// Puts the middle of the capitals in the middle of the line, where the system's fonts already have it.
    static func lift(_ f: NSFont) -> CGFloat { f.capHeight > 0 ? ((f.capHeight - (f.ascender + f.descender)) / 2).rounded() : 0 }

    @MainActor static func height(_ size: CGFloat) -> CGFloat { ceil(Prefs.shared.scaled(size) * 1.24) }

    /// The person's font or the theme's, at the chosen text size, made smaller when its lines are unusually tall.
    @MainActor static func nsFont(_ role: FontRole, _ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        let s = Prefs.shared.scaled(size)
        guard let f = Prefs.shared.nsFont(role, s, weight) else {
            return role == .code ? .monospacedSystemFont(ofSize: s, weight: weight) : .systemFont(ofSize: s, weight: weight)
        }
        // Swashes rarely use the whole line, so up to 1.9 times the size is let through.
        let tall = (f.ascender - f.descender) / s
        return tall > 1.9 ? NSFont(descriptor: f.fontDescriptor, size: s * max(0.62, 1.9 / tall)) ?? f : f
    }
    @MainActor static func font(_ role: FontRole, _ size: CGFloat, _ weight: NSFont.Weight = .regular) -> Font { Font(nsFont(role, size, weight) as CTFont) }
}

/// A symbol and a word in the label font, for buttons.
struct HoloLabel: View {
    let text: String, symbol: String?
    init(_ text: String, _ symbol: String? = nil) { self.text = text; self.symbol = symbol }
    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol) }
            HoloText(text, .label, 13, .semibold)
        }
    }
}
