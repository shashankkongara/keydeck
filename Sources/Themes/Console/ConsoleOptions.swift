import SwiftUI

/// The Console theme's own choices. Settings shows them in this order.
enum ConsoleOptions {
    static let casing = ThemeOption(id: "console.casing", title: "Casing", kind: .choice(ConsoleTone.casings.map { c in
        .init(id: c.id, title: c.title, swatch: [Color(hex: c.hi), Color(hex: c.lo)])
    }), fallback: .text("cream"))
    static let accent = ThemeOption(id: "console.accent", title: "Accent", help: "The Copy key and other main buttons", kind: .choice(ConsoleTone.accents.map { a in
        .init(id: a.id, title: a.title, swatch: [Color(hex: a.hex)])
    }), fallback: .text("cobalt"))
    static let display = ThemeOption(id: "console.display", title: "Display", kind: .choice(ConsoleTone.displays.map { d in
        .init(id: d.id, title: d.title, swatch: [Color(hex: d.glass), Color(hex: d.lit)])
    }), fallback: .text("amber"))
    static let patterns = ThemeOption(id: "console.patterns", title: "Label patterns", help: "A band of artwork beside each logo", kind: .toggle, fallback: .flag(true))
    static let grain = ThemeOption(id: "console.grain", title: "Surface", kind: .slider(0...1, low: "Smooth", high: "Textured"), fallback: .number(0.6))
    static let sound = ThemeOption(id: "console.sound", title: "Click sounds", help: "Soft clicks from keys and cartridges", kind: .toggle, fallback: .flag(false))
    static let all: [ThemeOption] = [casing, accent, display, patterns, grain, sound]
}
