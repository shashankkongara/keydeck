import SwiftUI

/// The Orbit theme's own choices. Settings shows them in this order.
enum OrbitOptions {
    static let speed = ThemeOption(id: "orbit.speed", title: "Orbit speed", help: "At the usual setting, a full circuit takes five minutes. Pointing at a world always slows it.",
                                   kind: .slider(0...4, low: "Stopped", high: "Fast"), fallback: .number(1))
    static let sun = ThemeOption(id: "orbit.sun", title: "Sun", help: "Its light falls on every world.", kind: .choice([
        .init(id: "warm", title: "Warm", swatch: [Color(hex: 0xFFF3DC), Color(hex: 0xFFC27A)]), .init(id: "white", title: "White", swatch: [Color(hex: 0xFFFFFF), Color(hex: 0xDCE4F0)]),
        .init(id: "red", title: "Red dwarf", swatch: [Color(hex: 0xFFB487), Color(hex: 0xC8401C)]), .init(id: "blue", title: "Blue giant", swatch: [Color(hex: 0xE6F0FF), Color(hex: 0x6C9CFF)]),
    ]), fallback: .text("warm"))
    static let stars = ThemeOption(id: "orbit.stars", title: "Stars", kind: .slider(0...2, low: "None", high: "Many"), fallback: .number(1))
    static let lines = ThemeOption(id: "orbit.lines", title: "Orbit lines", kind: .choice([
        .init(id: "trails", title: "Fading trails"), .init(id: "even", title: "Even lines"), .init(id: "off", title: "None"),
    ]), fallback: .text("trails"))
    static let status = ThemeOption(id: "orbit.status", title: "Status beside worlds", help: "Shown where there's room. A key that needs a look always has a sign.", kind: .choice([
        .init(id: "all", title: "Every key"), .init(id: "problems", title: "Only problems"), .init(id: "off", title: "Signs only"),
    ]), fallback: .text("all"))
    static let detail = ThemeOption(id: "orbit.detail", title: "Surface detail", help: "Lower is easier on older Macs and on the battery.", kind: .choice([
        .init(id: "high", title: "High"), .init(id: "medium", title: "Medium"), .init(id: "low", title: "Low"),
    ]), fallback: .text("high"))
    static let all = [speed, sun, stars, lines, status, detail]
}
