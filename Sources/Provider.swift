import SwiftUI

struct Provider: Identifiable, Hashable {
    let id: String          // env name
    let title: String
    let symbol: String
    let colors: [Color]
    let prefixes: [String]
    let minLength: Int

    static let known: [Provider] = [
        .init(id: "ANTHROPIC_API_KEY", title: "Claude", symbol: "sparkle", colors: [Color(hex: 0xF0A070), Color(hex: 0xC8553D)], prefixes: ["sk-ant-"], minLength: 60),
        .init(id: "GEMINI_API_KEY", title: "Gemini", symbol: "diamond.fill", colors: [Color(hex: 0x6FA8FF), Color(hex: 0x3D5BE0)], prefixes: ["AIza", "AQ."], minLength: 30),
        .init(id: "INSTAGRAM_ACCESS_TOKEN", title: "Instagram", symbol: "camera.fill", colors: [Color(hex: 0xF9A03F), Color(hex: 0xD6336C)], prefixes: ["EA", "IG"], minLength: 60),
        .init(id: "OPENAI_API_KEY", title: "OpenAI", symbol: "circle.hexagongrid.fill", colors: [Color(hex: 0x4FD1A5), Color(hex: 0x15805F)], prefixes: ["sk-"], minLength: 30),
        .init(id: "GITHUB_TOKEN", title: "GitHub", symbol: "chevron.left.forwardslash.chevron.right", colors: [Color(hex: 0x9AA5B8), Color(hex: 0x4A5468)], prefixes: ["ghp_", "github_pat_", "gho_"], minLength: 30),
    ]

    static func of(_ name: String) -> Provider {
        if let p = known.first(where: { $0.id == name }) { return p }
        let drop: Set<String> = ["API", "KEY", "TOKEN", "ACCESS", "SECRET"]
        let words = name.split(separator: "_").map(String.init)
        let kept = words.filter { !drop.contains($0.uppercased()) }
        let title = (kept.isEmpty ? words : kept).map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }.joined(separator: " ")
        return .init(id: name, title: title.isEmpty ? name : title, symbol: "key.fill", colors: [Color(hex: 0xB08CFF), Color(hex: 0x6B46D9)], prefixes: [], minLength: 0)
    }

    /// nil means the value looks right, or there is no known format to check.
    func problem(with value: String) -> String? {
        if value.isEmpty { return "Empty" }
        if value.lowercased().contains("your-key") { return "Still the placeholder" }
        if !prefixes.isEmpty && !prefixes.contains(where: value.hasPrefix) { return "Doesn't look like a \(title) key" }
        if value.count < minLength { return "Looks too short" }
        return nil
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}
