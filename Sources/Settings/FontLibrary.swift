import AppKit
import SwiftUI

/// The fonts on this Mac that can set KeyDeck's text. Read once, away from the main thread, the first time they're needed.
@MainActor final class FontLibrary: ObservableObject {
    static let shared = FontLibrary()
    struct Family: Identifiable, Sendable { let name: String, fixed: Bool; var id: String { name } }
    @Published private(set) var families: [Family] = []
    private var started = false

    func load() {
        guard !started else { return }
        started = true
        Task.detached(priority: .userInitiated) {
            let all = (CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? []).compactMap(Self.read).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            await MainActor.run { self.families = all }
        }
    }

    /// nil for fonts made of symbols, and for those without the letters in most key names.
    nonisolated private static func read(_ name: String) -> Family? {
        let symbols = ["webdings", "wingdings", "dingbats", "ornaments", "emoji", "symbol", "braille", "lastresort"]
        guard !name.hasPrefix("."), !symbols.contains(where: name.lowercased().contains) else { return nil }
        let f = CTFontCreateWithFontDescriptor(CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: name] as CFDictionary), 20, nil)
        let traits = CTFontGetSymbolicTraits(f)
        guard traits.rawValue >> 28 != 12, (CTFontCopyFamilyName(f) as String) == name else { return nil }     // class 12 is "symbolic"
        let text = Array("imKeyDckoprstABCXYZ0189_".utf16)
        var glyphs = [CGGlyph](repeating: 0, count: text.count), widths = [CGSize](repeating: .zero, count: 2)
        guard CTFontGetGlyphsForCharacters(f, text, &glyphs, text.count) else { return nil }
        CTFontGetAdvancesForGlyphs(f, .horizontal, glyphs, &widths, 2)
        return Family(name: name, fixed: traits.contains(.traitMonoSpace) || abs(widths[0].width - widths[1].width) < 0.01)
    }

    // MARK: suggestions

    static func picks(_ role: FontRole) -> [Typeface] {
        let names: [String] = switch role {
        case .title: ["Didot", "Futura", "Baskerville", "American Typewriter", "Copperplate", "Rockwell", "Bodoni 72", "Phosphate", "Chalkduster", "Snell Roundhand", "Zapfino", "Impact", "Optima", "Marker Felt"]
        case .heading: ["Didot", "Futura", "Baskerville", "Avenir Next", "Hoefler Text", "Rockwell", "American Typewriter", "Gill Sans", "Copperplate", "Optima", "Bodoni 72", "Noteworthy"]
        case .label: ["Avenir Next", "Helvetica Neue", "Gill Sans", "Optima", "Futura", "Georgia", "Palatino", "Verdana", "Charter", "American Typewriter"]
        case .code: ["Menlo", "Monaco", "Courier New", "Andale Mono", "PT Mono"]
        }
        let system: [Typeface] = role == .code ? [.mono] : [.rounded, .serif, .sans, .mono]
        return system + names.filter(installed).map { .family($0) }
    }
    private static func installed(_ n: String) -> Bool { NSFontManager.shared.availableMembers(ofFontFamily: n)?.isEmpty == false }

    static func title(_ t: Typeface) -> String {
        switch t { case .theme: "Theme's own"; case .rounded: "SF Rounded"; case .serif: "New York"; case .sans: "SF Pro"; case .mono: "SF Mono"; case .family(let f): f }
    }

    // MARK: look-alike characters

    private static var checked: [String: String?] = [:]

    /// Names the characters this font makes hard to tell apart, or nil. Compares their drawn shapes.
    static func lookalikes(_ t: Typeface) -> String? {
        if let hit = checked[t.raw] { return hit }
        guard let f = t.nsFont(size: 64) else { return nil }
        var bad: [String] = []
        for (a, b) in [("0", "O"), ("l", "1"), ("l", "I")] where alike(a, b, f) > 0.80 { bad.append(a == "l" && b == "I" ? "l and I" : "\(a) and \(b)") }
        let text = bad.isEmpty ? nil : bad.count == 1 ? bad[0] : bad.dropLast().joined(separator: ", ") + ", or " + bad.last!
        checked[t.raw] = text
        return text
    }

    /// Shared ink over all ink, with both characters centered: 1 when they're the same shape.
    static func alike(_ a: String, _ b: String, _ f: NSFont) -> Double {
        let n = 96
        func ink(_ s: String) -> [UInt8] {
            var px = [UInt8](repeating: 0, count: n * n)
            px.withUnsafeMutableBytes { raw in
                guard let c = CGContext(data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return }
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: NSColor.white]))
                let box = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
                c.textPosition = CGPoint(x: CGFloat(n) / 2 - box.midX, y: 24); CTLineDraw(line, c)
            }
            return px
        }
        let x = ink(a), y = ink(b)
        // A slash or dot inside the zero settles it, however alike the outlines are.
        func core(_ px: [UInt8]) -> Int {
            let rows = (0..<n).filter { r in (0..<n).contains { px[r * n + $0] > 128 } }
            guard let top = rows.first, let foot = rows.last else { return 0 }
            let m = (top + foot) / 2
            return (m - 3...m + 3).reduce(0) { t, r in t + (n / 2 - 3...n / 2 + 3).reduce(0) { $0 + Int(px[r * n + $1]) } }
        }
        if a == "0", abs(core(x) - core(y)) > 49 * 90 { return 0 }
        var both = 0, any = 0
        for i in x.indices { both += Int(min(x[i], y[i])); any += Int(max(x[i], y[i])) }
        return any == 0 ? 0 : Double(both) / Double(any)
    }
}
