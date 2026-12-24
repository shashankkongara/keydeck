import AppKit
import SwiftUI

/// Fonts for Orbit. A chosen font is used as it is, except that very tall ones, such as Zapfino,
/// are made smaller until their letters fit the space an ordinary font needs.
@MainActor enum OrbitType {
    static func ns(_ role: FontRole, _ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        let p = Prefs.shared, s = p.scaled(size)
        guard let f = p.nsFont(role, s, weight) else { return role == .code ? .monospacedSystemFont(ofSize: s, weight: weight) : .systemFont(ofSize: s, weight: weight) }
        let k = fit(f)
        return k == 1 ? f : NSFont(descriptor: f.fontDescriptor, size: s * k) ?? f
    }
    static func ui(_ role: FontRole, _ size: CGFloat, _ weight: NSFont.Weight = .regular) -> Font { Font(ns(role, size, weight) as CTFont) }

    /// How far to move a line so its capitals sit in the middle, as fonts divide the space above and below very differently.
    static func lift(_ role: FontRole, _ size: CGFloat, _ weight: NSFont.Weight = .regular) -> CGFloat {
        guard Prefs.shared.face(role) != .theme else { return 0 }
        let f = ns(role, size, weight); return (f.capHeight - f.ascender - f.descender) / 2
    }

    /// Longer sentences stay in the system font when the chosen one needs huge lines.
    static func prose(_ size: CGFloat) -> Font {
        let f = ns(.label, size)
        return (f.ascender - f.descender + f.leading) / Prefs.shared.scaled(size) > 1.55 ? .system(size: Prefs.shared.scaled(size)) : Font(f as CTFont)
    }

    private static var fits: [String: CGFloat] = [:]
    private static func fit(_ f: NSFont) -> CGFloat {
        if let hit = fits[f.fontName] { return hit }
        let probe = f.withSize(100), line = CTLineCreateWithAttributedString(NSAttributedString(string: "HÅbdfgjpqy", attributes: [.font: probe]))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds).height / 100
        let k = ink > 1.62 && ink.isFinite ? max(0.62, 1.62 / ink) : 1
        fits[f.fontName] = k; return k
    }
}

/// A line of text as outlines, in any font and alphabet. y points down, and the ink starts at zero.
struct OrbitOutline {
    let path: CGPath, size: CGSize
    let round: CGPath?            // the outer curve of the D in KeyDeck, for the small body to follow

    @MainActor private static var cache: [String: OrbitOutline?] = [:]

    /// nil when a character has no outline, such as an emoji.
    @MainActor static func make(_ s: String, _ font: NSFont) -> OrbitOutline? {
        let key = "\(font.fontName) \(font.pointSize) \(s)"
        if let hit = cache[key] { return hit }
        if cache.count > 200 { cache.removeAll() }
        let r = build(s, font); cache[key] = r; return r
    }

    private static func build(_ s: String, _ font: NSFont) -> OrbitOutline? {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font])), all = CGMutablePath()
        let marked = (s as NSString).range(of: "D").location; var curve: CGPath?
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let n = CTRunGetGlyphCount(run); guard n > 0 else { continue }
            var g = [CGGlyph](repeating: 0, count: n), p = [CGPoint](repeating: .zero, count: n), at = [CFIndex](repeating: 0, count: n)
            CTRunGetGlyphs(run, CFRange(), &g); CTRunGetPositions(run, CFRange(), &p); CTRunGetStringIndices(run, CFRange(), &at)
            let f = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            if CTFontGetSymbolicTraits(f).contains(.traitColorGlyphs) { return nil }
            for i in 0..<n {
                var t = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: p[i].x, ty: -p[i].y)
                guard let c = CTFontCreatePathForGlyph(f, g[i], &t) else { continue }      // a space
                all.addPath(c); if at[i] == marked { curve = c }
            }
        }
        let solid = all.normalized(using: .winding), box = solid.boundingBoxOfPath      // joins overlapping strokes, so only true edges are engraved
        guard !box.isNull, box.width > 0.5, box.height > 0.5 else { return nil }
        var home = CGAffineTransform(translationX: -box.minX, y: -box.minY)
        return OrbitOutline(path: solid.copy(using: &home) ?? solid, size: box.size, round: curve.flatMap { outer($0.normalized(using: .winding)) }?.copy(using: &home))
    }

    /// The same curve as short lines, starting at its rightmost point.
    private static func fromTheRight(_ c: CGPath) -> CGPath {
        var pts: [CGPoint] = [], at = CGPoint.zero
        c.applyWithBlock { e in
            let q = e.pointee.points
            func along(_ f: (CGFloat) -> CGPoint) { for i in 1...10 { pts.append(f(CGFloat(i) / 10)) } }
            let a = at
            switch e.pointee.type {
            case .moveToPoint, .addLineToPoint: pts.append(q[0]); at = q[0]
            case .addQuadCurveToPoint: let b = q[0], z = q[1]; along { t in let u = 1 - t; return CGPoint(x: u * u * a.x + 2 * u * t * b.x + t * t * z.x, y: u * u * a.y + 2 * u * t * b.y + t * t * z.y) }; at = z
            case .addCurveToPoint: let b = q[0], d = q[1], z = q[2]
                along { t in let u = 1 - t, k = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t); return CGPoint(x: k.0 * a.x + k.1 * b.x + k.2 * d.x + k.3 * z.x, y: k.0 * a.y + k.1 * b.y + k.2 * d.y + k.3 * z.y) }; at = z
            default: break
            }
        }
        guard let i = pts.indices.max(by: { pts[$0].x < pts[$1].x }) else { return c }
        let out = CGMutablePath(); out.addLines(between: Array(pts[i...] + pts[..<i])); out.closeSubpath(); return out
    }

    /// The largest closed curve in a letter.
    private static func outer(_ p: CGPath) -> CGPath? {
        p.componentsSeparated(using: .winding).max { $0.boundingBoxOfPath.width * $0.boundingBoxOfPath.height < $1.boundingBoxOfPath.width * $1.boundingBoxOfPath.height }.map { c in
            var parts: [CGMutablePath] = []
            c.applyWithBlock { e in
                let q = e.pointee.points
                switch e.pointee.type {
                case .moveToPoint: let m = CGMutablePath(); m.move(to: q[0]); parts.append(m)
                case .addLineToPoint: parts.last?.addLine(to: q[0])
                case .addQuadCurveToPoint: parts.last?.addQuadCurve(to: q[1], control: q[0])
                case .addCurveToPoint: parts.last?.addCurve(to: q[2], control1: q[0], control2: q[1])
                case .closeSubpath: parts.last?.closeSubpath()
                @unknown default: break
                }
            }
            return parts.max { $0.boundingBoxOfPath.width < $1.boundingBoxOfPath.width }.map(fromTheRight) ?? c
        }
    }
}

/// A single line drawn from outlines. It shrinks to fit the width it's given and never clips a swash.
struct OrbitInscription: View {
    enum Cut { case engraved, solid }
    let text: String, font: NSFont, cut: Cut
    var tallest: CGFloat = .infinity

    var body: some View {
        if let o = OrbitOutline.make(text, font) {
            let k = min(1, tallest / o.size.height), lw: CGFloat = cut == .engraved ? min(1.1, max(0.75, o.size.height * k * 0.030)) : 0
            let w = o.size.width * k + lw * 2, h = o.size.height * k + lw * 2
            Canvas { ctx, size in
                let z = min(size.width / w, size.height / h)
                let p = Path(o.path).applying(CGAffineTransform(a: k * z, b: 0, c: 0, d: k * z, tx: lw * z, ty: lw * z))
                if cut == .solid { ctx.fill(p, with: .foreground) }
                else {
                    ctx.drawLayer { $0.opacity = 0.16; $0.fill(p, with: .foreground) }
                    ctx.stroke(p, with: .foreground, style: StrokeStyle(lineWidth: lw, lineJoin: .round))
                }
            }
            .aspectRatio(w / h, contentMode: .fit).frame(maxWidth: w, maxHeight: h)
            .accessibilityElement().accessibilityLabel(text)
        } else {
            Text(text).font(Font(font as CTFont)).lineLimit(1).minimumScaleFactor(0.4)
        }
    }
}
