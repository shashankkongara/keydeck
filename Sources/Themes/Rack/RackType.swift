import AppKit
import CoreText
import SwiftUI

/// Sets a line of type inside a box using its real ink, so any font fits: wide, hairline, or script with long swashes.
/// Sizes are asked for as cap heights, which makes fonts with very different proportions look equally large.
enum RackType {
    enum Align { case left, center, right }
    struct Placed { let line: CTLine, origin: CGPoint, size: CGFloat, cap: CGFloat, ink: CGRect, sx: CGFloat, whole: Bool
        func moved(_ dx: CGFloat) -> Placed { Placed(line: line, origin: CGPoint(x: origin.x + dx, y: origin.y), size: size, cap: cap, ink: ink.offsetBy(dx: dx, dy: 0), sx: sx, whole: whole) }
    }

    static func sized(_ f: NSFont, _ z: CGFloat) -> NSFont { NSFont(descriptor: f.fontDescriptor, size: z) ?? f.withSize(z) }
    private static func capRatio(_ f: NSFont) -> CGFloat { let r = f.capHeight / f.pointSize; return r > 0.2 && r < 1.2 ? r : 0.68 }

    static func line(_ s: String, _ f: NSFont, kern: CGFloat = 0) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f, .kern: kern, .init(kCTForegroundColorFromContextAttributeName as String): true]))
    }
    static func ink(_ l: CTLine) -> CGRect {
        let b = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds)
        var up: CGFloat = 0, down: CGFloat = 0
        let w = CTLineGetTypographicBounds(l, &up, &down, nil)
        return b.isNull || b.isEmpty || b.isInfinite ? CGRect(x: 0, y: -down, width: w, height: up + down) : b    // spaces and emoji have no outlines
    }

    /// `cap` is the wanted height of a capital. Shrinks to `floor` points, then condenses the letters a little,
    /// then shortens the text, and never leaves the box.
    static func set(_ s: String, _ font: NSFont, cap: CGFloat, in box: CGRect, floor: CGFloat = 11, align: Align = .center, kern: CGFloat = 0) -> Placed {
        let ratio = capRatio(font), narrowest: CGFloat = 0.66
        var z = max(floor, cap / ratio), text = s, sx: CGFloat = 1
        func measure() -> (CTLine, CGRect) { let l = line(text, sized(font, z), kern: kern); return (l, ink(l)) }
        var (l, k) = measure()
        if k.height > box.height { z *= box.height / k.height; (l, k) = measure() }      // swashes decide the height
        if k.width > box.width, z > floor { z = max(floor, z * box.width / k.width * 0.995); (l, k) = measure() }
        if k.width > box.width { sx = max(narrowest, box.width / k.width) }
        if k.width * sx > box.width + 0.5 {
            // Shorten by whole characters, so scripts that join up stay correct.
            var n = s.count
            while n > 1, k.width * sx > box.width { n -= 1; text = s.prefix(n).trimmingCharacters(in: .whitespaces) + "…"; (l, k) = measure() }
        }
        k = CGRect(x: k.minX * sx, y: k.minY, width: k.width * sx, height: k.height)
        let c = z * ratio
        let x: CGFloat = switch align { case .left: box.minX - k.minX; case .center: box.midX - k.midX; case .right: box.maxX - k.maxX }
        var y = box.midY - c / 2
        if y + k.maxY > box.maxY { y = box.maxY - k.maxY }
        if y + k.minY < box.minY { y = box.minY - k.minY }
        return Placed(line: l, origin: CGPoint(x: x, y: y), size: z, cap: c, ink: k.offsetBy(dx: x, dy: y), sx: sx, whole: text == s)
    }

    /// The user's font if it can still be read in a row this low, otherwise the theme's own. Judged by the font, not the words, so a screen stays consistent.
    static func small(_ font: NSFont, _ own: String, cap: CGFloat, height: CGFloat, least: CGFloat = 0.7) -> NSFont {
        set("Looks right, Check", font, cap: cap, in: CGRect(x: 0, y: 0, width: 9999, height: height), floor: 1).cap < max(cap * least, 5.8) ? NSFont(name: own, size: 100) ?? font : font
    }

    /// One line, or two when that keeps the words clearly larger.
    static func block(_ s: String, _ font: NSFont, cap: CGFloat, in box: CGRect, floor: CGFloat = 11, align: Align = .center) -> [Placed] {
        let one = set(s, font, cap: cap, in: box, floor: floor, align: align)
        let words = s.split(separator: " ").map(String.init)
        guard words.count > 1, one.cap < cap * 0.8 || one.size <= floor + 0.1 || one.sx < 1 else { return [one] }
        let f = sized(font, 20)
        let cut = (1..<words.count).min { a, b in widest(words, a, f) < widest(words, b, f) }!
        let half = box.height * 0.49, top = CGRect(x: box.minX, y: box.maxY - half, width: box.width, height: half), low = CGRect(x: box.minX, y: box.minY, width: box.width, height: half)
        let a = words[..<cut].joined(separator: " "), b = words[cut...].joined(separator: " ")
        var p = set(a, font, cap: cap * 0.8, in: top, floor: floor, align: align), q = set(b, font, cap: cap * 0.8, in: low, floor: floor, align: align)
        let c = min(p.cap, q.cap)
        if abs(p.cap - q.cap) > 0.2 { p = set(a, font, cap: c, in: top, floor: min(floor, p.size, q.size), align: align); q = set(b, font, cap: c, in: low, floor: min(floor, p.size, q.size), align: align) }
        if one.whole && one.sx == 1 && c < one.cap * 1.06 { return [one] }
        return c < 5.6 && one.cap > c ? [one] : [p, q]      // better shortened than too small to read
    }
    private static func widest(_ w: [String], _ cut: Int, _ f: NSFont) -> CGFloat {
        max(ink(line(w[..<cut].joined(separator: " "), f)).width, ink(line(w[cut...].joined(separator: " "), f)).width)
    }

    static func draw(_ p: Placed, _ c: CGContext, _ color: NSColor, pressed: Bool = false) {
        func put(_ dy: CGFloat, _ col: NSColor) {
            c.saveGState(); c.setFillColor(col.cgColor); c.translateBy(x: p.origin.x, y: p.origin.y + dy); c.scaleBy(x: p.sx, y: 1); c.textMatrix = .identity; c.textPosition = .zero; CTLineDraw(p.line, c); c.restoreGState()
        }
        if pressed { put(0.8, .black.withAlphaComponent(0.55)); put(-0.6, .white.withAlphaComponent(0.10)) }
        put(0, color)
    }

    /// Outlines of a line, overlaps removed and hairlines thickened to `thin`, ready to be cast.
    static func outline(_ s: String, _ font: NSFont, size: CGFloat, thin: CGFloat, kern: CGFloat = 0) -> CGPath {
        let l = line(s, sized(font, size), kern: kern), path = CGMutablePath()
        for run in CTLineGetGlyphRuns(l) as! [CTRun] {
            let n = CTRunGetGlyphCount(run), f = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
            var g = [CGGlyph](repeating: 0, count: n), p = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(), &g); CTRunGetPositions(run, CFRange(), &p)
            for i in 0..<n { var t = CGAffineTransform(translationX: p[i].x, y: p[i].y); if let c = CTFontCreatePathForGlyph(f, g[i], &t) { path.addPath(c) } }
        }
        guard !path.isEmpty else { return path }
        var out = path.normalized(using: .winding)
        // A vertical slice through a lowercase l is a fair guess at the thinnest stroke worth casting.
        let bar = ink(line("—", sized(font, size))).height
        if bar < thin { out = out.union(out.copy(strokingWithWidth: thin - bar, lineCap: .round, lineJoin: .round, miterLimit: 2), using: .winding) }
        return out
    }
}

/// Lettering in SwiftUI that uses the same fitting, so buttons and headings hold up in any font.
struct RackText: View {
    let text: String
    var own = "AvenirNext-DemiBold"
    var role: FontRole = .label
    var size: CGFloat                  // in the theme's own font; other fonts match its capitals
    var color: Color = RackInk.dark
    var width: CGFloat? = nil          // measured when nil
    var height: CGFloat? = nil
    var align: RackType.Align = .center
    var pressed = false, glow = false, lines = 1
    @ObservedObject private var prefs = Prefs.shared

    private static func capital(_ own: String) -> CGFloat { let f = NSFont(name: own, size: 100); return (f?.capHeight ?? 70) / 100 }

    var body: some View {
        let z = max(11, prefs.scaled(size)), cap = z * Self.capital(own), h = height ?? z * 1.5
        let mine = prefs.nsFont(role, 100, role == .code ? .medium : .bold).map { RackType.small($0, own, cap: cap, height: h / CGFloat(lines), least: 0.42) }
        let font = mine ?? NSFont(name: own, size: 100) ?? .boldSystemFont(ofSize: 100)
        let w = width ?? ceil(RackType.set(text, font, cap: cap, in: CGRect(x: 0, y: 0, width: 2000, height: h)).ink.width) + 2
        let ink = NSColor(color)
        Canvas { ctx, s in
            ctx.withCGContext { c in
                c.translateBy(x: 0, y: s.height); c.scaleBy(x: 1, y: -1)
                let box = CGRect(origin: .zero, size: s).insetBy(dx: 1, dy: 0)
                let set = lines > 1 ? RackType.block(text, font, cap: cap, in: box, align: align) : [RackType.set(text, font, cap: cap, in: box, align: align)]
                for p in set {
                    if glow { c.saveGState(); c.translateBy(x: 0, y: -0.8); RackType.draw(p, c, NSColor(hex: 0xFFE7B0, 0.55)); c.restoreGState() }
                    RackType.draw(p, c, ink, pressed: pressed)
                }
            }
        }
        .frame(width: max(1, w), height: h).accessibilityElement().accessibilityLabel(text)
    }
}
