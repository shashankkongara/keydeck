import SwiftUI

/// The Rack theme's own choices. Settings shows them in this order.
enum RackOptions {
    static let wall = ThemeOption(id: "rack.wall", title: "Wall", kind: .choice([
        .init(id: "plaster", title: "Plaster", swatch: [Color(hex: 0xD9BC93), Color(hex: 0xA98458)]),
        .init(id: "walnut", title: "Dark walnut", swatch: [Color(hex: 0x7A4A2A), Color(hex: 0x3A1F10)]),
        .init(id: "baize", title: "Green baize", swatch: [Color(hex: 0x2F6B4A), Color(hex: 0x123524)]),
        .init(id: "brick", title: "Brick", swatch: [Color(hex: 0xB06A4C), Color(hex: 0x6E3826)]),
    ]), fallback: .text("plaster"))
    static let metal = ThemeOption(id: "rack.metal", title: "Keys", help: "Each service has its own metal unless you choose one for all.", kind: .choice([
        .init(id: "service", title: "By service", swatch: [Color(hex: 0xF0A585), Color(hex: 0x9FB4E6), Color(hex: 0xE6BC6A)]),
        .init(id: "brass", title: "All brass", swatch: [Color(hex: 0xF3D28A), Color(hex: 0xB98A3C)]),
        .init(id: "silver", title: "All silver", swatch: [Color(hex: 0xF4F3F0), Color(hex: 0xA9ABB0)]),
        .init(id: "iron", title: "Aged iron", swatch: [Color(hex: 0x7C7672), Color(hex: 0x35312F)]),
    ]), fallback: .text("service"))
    static let tag = ThemeOption(id: "rack.tag", title: "Room tags", kind: .choice([
        .init(id: "leather", title: "Leather", swatch: [Color(hex: 0x8C3A20), Color(hex: 0x5A2010)]),
        .init(id: "enamel", title: "Enamel", swatch: [Color(hex: 0x3B62D8), Color(hex: 0x1C3277)]),
        .init(id: "paper", title: "Paper", swatch: [Color(hex: 0xF1E2C0), Color(hex: 0xD2B888)]),
    ]), fallback: .text("leather"))
    static let light = ThemeOption(id: "rack.light", title: "Lamp", kind: .slider(0.65...1.4, low: "Dim", high: "Bright"), fallback: .number(1))
    static let warmth = ThemeOption(id: "rack.warmth", title: "Lamp color", kind: .slider(0...1, low: "Daylight", high: "Candle"), fallback: .number(0.5))

    static let all: [ThemeOption] = [wall, metal, tag, light, warmth]
}

/// Everything about the user's settings that the wall is built from, read once so building can happen off the main thread.
struct RackLook: Equatable, @unchecked Sendable {      // NSFont is immutable
    var wall, metal, tag: String
    var light, warmth: Double
    var scale: CGFloat
    var motion: Motion
    private var faces: [FontRole: NSFont] = [:]

    @MainActor init(_ p: Prefs) {
        wall = p.text(RackOptions.wall); metal = p.text(RackOptions.metal); tag = p.text(RackOptions.tag)
        light = p.number(RackOptions.light); warmth = p.number(RackOptions.warmth); scale = p.textScale; motion = p.motion
        for r in FontRole.allCases { faces[r] = p.nsFont(r, 100, r == .code ? .medium : .bold) }
    }

    /// The user's font for a role, or the theme's own.
    func font(_ r: FontRole, _ own: String) -> NSFont { faces[r] ?? NSFont(name: own, size: 100) ?? .boldSystemFont(ofSize: 100) }
    func chosen(_ r: FontRole) -> NSFont? { faces[r] }
    var paper: Bool { tag == "paper" }
    /// What lettering on a tag is printed in.
    var ink: UInt32 { paper ? 0x2E1B0C : 0xFFE9BE }

    // Which parts of the wall each setting touches, so only those are rebuilt.
    var forFixtures: String { "\(wall)|\(faceID(.title))|\(faceID(.label))|\(scale)" }
    var forKeys: String { "\(tag)|\(faceID(.label))|\(faceID(.code))|\(scale)" }
    private func faceID(_ r: FontRole) -> String { faces[r]?.fontName ?? "-" }
}
