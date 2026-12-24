import AppKit
import SwiftUI

/// Chosen fonts on the dot grid. A line is drawn very small, and its coverage becomes dot
/// brightness. Fonts that turn to mush at seven dots tall give way to the theme's own dots.
@MainActor struct DotType {
    /// A line of type as dots. `top` is how far its ink starts above the capital height.
    struct Raster { let w: Int, h: Int, top: Int; let px: [Float] }

    let tone: ConsoleTone
    private static var lines: [String: Raster] = [:], verdicts: [String: Bool] = [:], cells: [String: Int] = [:]

    // MARK: drawing type

    static func raster(_ s: String, _ face: Typeface, _ cap: Int, bold: Bool = false) -> Raster? {
        let key = "\(face.raw)|\(cap)|\(bold)|\(s)"
        if let hit = lines[key] { return hit }
        let weight: NSFont.Weight = bold ? .bold : .medium
        guard !s.isEmpty, let probe = face.nsFont(size: 100, weight: weight) else { return nil }
        let size = CGFloat(cap) * 100 / max(probe.capHeight, 30)
        guard let font = face.nsFont(size: size, weight: weight) else { return nil }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor.white]))
        let box = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        guard box.width.isFinite, box.width > 0, box.width < 4000 else { return nil }
        let w = Int(box.width.rounded(.up)) + 1, below = max(0, Int((-box.minY).rounded(.up))), above = max(cap, Int(box.maxY.rounded(.up))), h = above + below
        var raw = [UInt8](repeating: 0, count: w * h)
        guard let c = CGContext(data: &raw, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return nil }
        c.setAllowsFontSmoothing(false)
        c.textPosition = CGPoint(x: -box.minX, y: CGFloat(below))
        CTLineDraw(line, c)
        let r = Raster(w: w, h: h, top: above - cap, px: raw.map { v in let a = min(1, 1.15 * pow(Float(v) / 255, 0.6)); return a < 0.28 ? 0 : a })
        if lines.count > 700 { lines.removeAll() }     // values pass through one character at a time, never whole
        lines[key] = r
        return r
    }

    /// Solid strokes, sensible width, and look-alike letters that still differ.
    static func readable(_ face: Typeface, _ cap: Int) -> Bool {
        let key = "\(face.raw)|\(cap)"
        if let hit = verdicts[key] { return hit }
        var shapes: [Character: Raster] = [:]
        var ok = true
        for c in "aceonru0O8B5S6GEFTi1l" {
            guard let r = raster(String(c), face, cap), r.w <= cap * 13 / 10 + 1, r.h <= cap * 9 / 5 else { ok = false; break }
            let ink = r.px.filter { $0 > 0 }.sorted(by: >), strong = ink.prefix(max(1, ink.count / 2))
            if strong.reduce(0, +) / Float(strong.count) < 0.62 || r.px.filter({ $0 > 0.5 }).count < (("il1".contains(c)) ? cap / 2 : cap * 3 / 4) { ok = false; break }
            shapes[c] = r
        }
        func differ(_ a: Character, _ b: Character) -> Bool {
            guard let p = shapes[a], let q = shapes[b] else { return false }
            var d: Float = 0
            for y in 0..<max(p.h, q.h) { for x in 0..<max(p.w, q.w) {
                let i = x < p.w && y < p.h ? p.px[y * p.w + x] : 0, j = x < q.w && y < q.h ? q.px[y * q.w + x] : 0
                d += abs(i - j)
            } }
            return d >= Float(cap) * 0.28
        }
        ok = ok && [("a", "e"), ("c", "e"), ("o", "e"), ("8", "B"), ("5", "S"), ("6", "G"), ("6", "8"), ("n", "u"), ("E", "F")].allSatisfy { differ($0.0, $0.1) }
        // Strokes that keep falling between two dots look out of focus next to the theme's own.
        ok = ok && crisp(face, cap) >= (cap < 10 ? 0.62 : 0.42)
        verdicts[key] = ok
        return ok
    }

    /// The share of inked dots that are close to fully lit.
    static func crisp(_ face: Typeface, _ cap: Int) -> Double {
        var full = 0, all = 0
        for c in "aenou58BSGHNTkw" { if let r = raster(String(c), face, cap) { for v in r.px where v > 0 { all += 1; if v > 0.8 { full += 1 } } } }
        return all == 0 ? 0 : Double(full) / Double(all)
    }

    /// The user's font for a role at this size, when it holds up.
    func face(_ role: FontRole, _ cap: Int) -> Typeface? { tone.faces[role].flatMap { Self.readable($0, cap) ? $0 : nil } }

    private func line(_ s: String, _ role: FontRole) -> Raster? {
        if role == .code { return nil }     // set character by character, so stems land on whole dots
        if let f = face(role, 7) { return Self.raster(s, f, 7) }
        return s.allSatisfy(\.isASCII) || s.allSatisfy { $0.asciiValue != nil || "\u{1}\u{2}\u{3}\u{4}".contains($0) } ? nil : Self.raster(s, .sans, 7)
    }

    // MARK: small lines

    func width(_ s: String, _ role: FontRole) -> Int { role == .code ? s.count * cell(1) - 1 : line(s, role)?.w ?? Dots.width(s) }
    func fit(_ s: String, _ limit: Int, _ role: FontRole) -> String {
        if width(s, role) <= limit { return s }
        var t = s
        while !t.isEmpty && width(t + "...", role) > limit { t.removeLast() }
        return t + "..."
    }
    func wrap(_ s: String, _ limit: Int, _ role: FontRole = .label) -> [String] {
        var out: [String] = [], now = ""
        for word in s.split(separator: " ") {
            let next = now.isEmpty ? String(word) : now + " " + word
            if width(next, role) > limit && !now.isEmpty { out.append(now); now = String(word) } else { now = next }
        }
        return (now.isEmpty ? out : out + [now]).map { fit($0, limit, role) }
    }
    func draw(_ d: inout Dots, _ s: String, _ x: Int, _ y: Int, _ v: Float = 1, _ role: FontRole = .label) {
        if role == .code { for (i, c) in s.enumerated() { character(&d, c, x + i * cell(1), y, 1, v) } }
        else if let r = line(s, role) { d.stamp(r, x, y, v) } else { d.text(s, x, y, v) }
    }

    // MARK: titles

    /// The largest lettering that fits, in the chosen font or the engraved alphabet. Returns the row below it.
    @discardableResult func title(_ d: inout Dots, _ s: String, _ side: Int, _ sizes: [CGFloat] = [3, 2.5, 2, 1.5]) -> Int {
        let chosen = tone.faces[.label]
        if chosen == nil && ConsoleEngraving.covers(s) {
            for unit in sizes where Dots.engravedWidth(s, unit) <= side && (unit < 3 || d.h >= 90) {
                d.engrave(s, 5, 4, unit: unit)
                return 4 + Int(6 * unit + Dots.pen(unit) + (s.contains { "gjpqy".contains($0) } ? 2 * unit : 0))
            }
        }
        let tall = d.h >= 90 ? 25 : 18
        for cap in sizes.map({ Int($0 * 6) + 1 }) + [8] {
            if let r = Self.raster(s, chosen ?? .rounded, cap, bold: true), r.w <= side, r.h <= tall { d.stamp(r, 5, 3 + r.top, 1); return 3 + r.h }
        }
        if width(s, .label) <= side { draw(&d, s, 5, 7); return 16 }
        // Too long, or a script with sweeping strokes: shorten it at a size that can still be read.
        var t = s
        let face = chosen.flatMap { Self.readable($0, 10) ? $0 : nil } ?? .rounded
        while t.count > 1, let r = Self.raster(t == s ? s : t + "\u{2026}", face, 10, bold: true) {
            if r.w <= side { d.stamp(r, 5, 4 + r.top, 1); return 4 + r.h }
            t.removeLast()
        }
        return 15
    }

    // MARK: key values

    /// Columns one character takes at this size (1 or 2).
    func cell(_ size: Int) -> Int {
        guard let f = face(.code, 7 * size) else { return 6 * size }
        let key = "\(f.raw)|\(size)"
        if let hit = Self.cells[key] { return hit }
        if let font = f.nsFont(size: 100, weight: .medium), font.isFixedPitch || f == .mono {    // keep the font's own rhythm
            let c = max(6 * size, Int((font.maximumAdvancement.width / font.capHeight * CGFloat(7 * size)).rounded()))
            Self.cells[key] = c
            return c
        }
        let widest = "mwMW@08AGQ".compactMap { Self.raster(String($0), f, 7 * size)?.w }.max() ?? 5 * size
        let c = min(max(widest + 1, 6 * size), 8 * size)
        Self.cells[key] = c
        return c
    }
    func character(_ d: inout Dots, _ c: Character, _ x: Int, _ y: Int, _ size: Int, _ v: Float) {
        if let f = face(.code, 7 * size), let r = Self.raster(String(c), f, 7 * size) { d.stamp(r, x + max(0, (cell(size) - 1 - r.w) / 2), y, v) }
        else if size == 2 { d.large(c, x, y, v) } else { d.text(String(c), x, y, mono: true, v) }
    }
}

extension Dots {
    /// `y` is the row of the capital height. Values below zero ink dark on a lit band.
    mutating func stamp(_ r: DotType.Raster, _ x: Int, _ y: Int, _ v: Float) {
        for j in 0..<r.h { for i in 0..<r.w {
            let a = r.px[j * r.w + i]
            guard a > 0 else { continue }
            let now = self[x + i, y - r.top + j]
            self[x + i, y - r.top + j] = v <= 0 ? now * (1 - a) + v * a : max(now, v * a)
        } }
    }
}
