import AppKit
import CoreText
import SwiftUI

// Lettering for the Holographic look. Everything is an outline: the wordmark is drawn here from scratch, and
// headings are a typeface's outlines stacked in foil, like the edge of a deck. A font chosen in Settings gets the
// same foil. Nothing animates by itself. The light follows the pointer, so at rest it costs nothing, and with
// motion off it stays where it is.

/// Where the light falls on the lettering, 0...1 across and down the window.
@MainActor final class FoilLight: ObservableObject {
    static let shared = FoilLight()
    static let rest = CGPoint(x: 0.3, y: 0.35)
    @Published private(set) var at = rest

    func move(to p: CGPoint) {
        let p = CGPoint(x: min(max(p.x, 0), 1), y: min(max(p.y, 0), 1))
        if abs(p.x - at.x) + abs(p.y - at.y) > 0.006 { at = p }
    }
}

private struct TracksFoilLight: ViewModifier {
    @State private var size = CGSize.zero
    @Pace private var pace
    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .onContinuousHover(coordinateSpace: .local) { phase in
                guard pace != .still, case .active(let p) = phase, size.width > 0, size.height > 0 else { return }
                FoilLight.shared.move(to: CGPoint(x: p.x / size.width, y: p.y / size.height))
            }
    }
}

extension View {
    /// Put once on the root of a window or sheet, so its lettering catches light from the pointer.
    func tracksFoilLight() -> some View { modifier(TracksFoilLight()) }
}

/// Pale silver that breaks into color where the light lands. Bright enough to read on dark at any angle.
private enum Foil {
    static let hues: [SIMD3<Double>] = [[1, 0.60, 0.84], [1, 0.80, 0.48], [0.56, 1, 0.80], [0.46, 0.84, 1], [0.72, 0.66, 1]]
    static let silver = SIMD3<Double>(0.93, 0.95, 1)

    /// `strength` is how much color this piece takes.
    static func shading(_ rect: CGRect, light: CGPoint, phase: Double, strength: Double = 1, turns: Double = 1.9) -> GraphicsContext.Shading {
        let glint = 0.12 + light.x * 0.76
        let stops = (0...18).map { i -> Gradient.Stop in
            let x = Double(i) / 18, d = (x - glint) / 0.36
            let turn = (x - glint) * turns + light.y * 0.6 + phase + 10, at = (turn - turn.rounded(.down)) * Double(hues.count)
            let n = Int(at) % hues.count, f = at - at.rounded(.down)
            let hue = hues[n] * (1 - f) + hues[(n + 1) % hues.count] * f
            let much = strength * (0.16 + 0.78 * exp(-d * d))
            let c = silver * (1 - much) + hue * much
            return .init(color: Color(.sRGB, red: c.x, green: c.y, blue: c.z), location: x)
        }
        return .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY + rect.width * 0.18))
    }
}

// MARK: wordmark

/// "KeyDeck". Its D is a card with a keyhole through it, and two more cards fan out behind.
struct DeckWordmark: View {
    /// Height of the capitals. The y hangs a little below.
    var height: CGFloat = 24
    @ObservedObject private var light = FoilLight.shared
    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        if prefs.face(.title) == .theme { drawn }
        else {
            // In a chosen font: the same stacked foil, in the same height, and never much wider than the drawn one.
            StackedLetters(text: "KeyDeck", size: height * 1.32, font: { prefs.nsFont(.title, $0, .heavy) }, light: light.at, calm: nil)
                .frame(maxWidth: height * 7.6, alignment: .leading).fixedSize(horizontal: true, vertical: false)
                .frame(height: height * (Mark.top + Mark.bottom) / 100)
                .accessibilityElement(children: .ignore).accessibilityLabel("KeyDeck").accessibilityAddTraits(.isHeader)
        }
    }

    private var drawn: some View {
        let at = light.at, k = height / 100
        return Canvas { context, _ in
            context.scaleBy(x: k, y: k)
            context.translateBy(x: 0, y: Mark.top)
            let all = CGRect(x: 0, y: 0, width: Mark.width, height: 100)
            for p in Mark.pieces {
                context.opacity = p.opacity
                context.fill(p.path, with: Foil.shading(p.local ? p.path.boundingRect : all, light: at, phase: p.phase, strength: p.strength))
            }
        }
        .frame(width: Mark.width * k, height: (Mark.top + Mark.bottom) * k)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("KeyDeck")
        .accessibilityAddTraits(.isHeader)
    }
}

/// The wordmark's outlines, on a grid where capitals are 100 tall and small letters 70.
private enum Mark {
    struct Piece { let path: Path; var phase = 0.0, strength = 0.85, opacity = 1.0; var local = false }
    static let top: CGFloat = 6, bottom: CGFloat = 130
    private static let stroke: CGFloat = 22, slit: CGFloat = 4.5

    private static func poly(_ p: [(CGFloat, CGFloat)], dx: CGFloat = 0) -> CGPath {
        let c = CGMutablePath(); c.addLines(between: p.map { CGPoint(x: $0.0 + dx, y: $0.1) }); c.closeSubpath(); return c
    }

    /// A thick arc in degrees, clockwise on screen from `a` to `b`.
    private static func arc(_ c: CGPoint, _ a: CGFloat, _ b: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.addArc(center: c, radius: 36 - stroke / 2, startAngle: a * .pi / 180, endAngle: b * .pi / 180, clockwise: false)
        return p.copy(strokingWithWidth: stroke, lineCap: .butt, lineJoin: .round, miterLimit: 4)
    }

    private static func e(_ x: CGFloat) -> CGPath {
        let c = CGPoint(x: x + 36, y: 65)
        let bar = CGPath(rect: CGRect(x: x + 16, y: 58, width: 56, height: 15), transform: nil)
        let round = CGPath(ellipseIn: CGRect(x: x, y: 29, width: 72, height: 72), transform: nil)
        return arc(c, 48, 360).union(bar.intersection(round))
    }

    /// The D's outline: a card, square at the spine and round at the other side.
    private static func card(_ x: CGFloat) -> CGPath {
        let p = CGMutablePath(), w: CGFloat = 86
        p.move(to: CGPoint(x: x, y: 50))
        p.addArc(tangent1End: CGPoint(x: x, y: 0), tangent2End: CGPoint(x: x + 40, y: 0), radius: 9)
        p.addArc(tangent1End: CGPoint(x: x + w, y: 0), tangent2End: CGPoint(x: x + w, y: 50), radius: 46)
        p.addArc(tangent1End: CGPoint(x: x + w, y: 100), tangent2End: CGPoint(x: x + 40, y: 100), radius: 46)
        p.addArc(tangent1End: CGPoint(x: x, y: 100), tangent2End: CGPoint(x: x, y: 50), radius: 9)
        p.closeSubpath()
        return p
    }

    private static func turned(_ p: CGPath, _ degrees: CGFloat, _ about: CGPoint) -> CGPath {
        var t = CGAffineTransform(translationX: about.x, y: about.y).rotated(by: degrees * .pi / 180).translatedBy(x: -about.x, y: -about.y)
        return p.copy(using: &t)!
    }
    private static func grown(_ p: CGPath, _ by: CGFloat) -> CGPath {
        p.union(p.copy(strokingWithWidth: by * 2, lineCap: .round, lineJoin: .round, miterLimit: 4))
    }

    private static let d: CGFloat = 254, after: CGFloat = 384
    static let width: CGFloat = after + 222

    static let pieces: [Piece] = {
        let front = card(d), pivot = CGPoint(x: d + 4, y: 104)
        let second = turned(card(d + 9), 7, pivot), third = turned(card(d + 18), 14, pivot)
        let hole = CGPath(ellipseIn: CGRect(x: d + 25, y: 22, width: 32, height: 32), transform: nil)
            .union(poly([(35, 44), (47, 44), (53, 78), (29, 78)], dx: d))
        return [
            Piece(path: Path(third.subtracting(grown(second, slit)).subtracting(grown(front, slit))), phase: 0.62, strength: 1.2, opacity: 0.8),
            Piece(path: Path(second.subtracting(grown(front, slit))), phase: 0.36, strength: 1.2, opacity: 0.92),
            Piece(path: Path(CGPath(rect: CGRect(x: 0, y: 0, width: stroke, height: 100), transform: nil))),
            Piece(path: Path(poly([(27, 50), (59, 0), (88, 0), (56, 50), (90, 100), (61, 100)])), phase: 0.2),
            Piece(path: Path(e(93)), phase: 0.08),
            Piece(path: Path(poly([(0, 30), (26, 30), (42, 76), (31, 106)], dx: 169).union(poly([(48, 30), (74, 30), (36, 130), (10, 130)], dx: 169))), phase: 0.26),
            Piece(path: Path(front.subtracting(hole)), phase: 0.5, strength: 1.05, local: true),
            Piece(path: Path(e(after)), phase: 0.08),
            Piece(path: Path(arc(CGPoint(x: after + 112, y: 65), 48, 312)), phase: 0.18),
            Piece(path: Path(CGPath(rect: CGRect(x: after + 144, y: 0, width: stroke, height: 100), transform: nil))),
            Piece(path: Path(poly([(27, 65), (49, 30), (77, 30), (55, 65), (79, 100), (50, 100)], dx: after + 144)), phase: 0.2),
        ]
    }()
}

// MARK: headings

/// A heading in stacked foil. One line; shrinks a little, then shortens, when room is tight.
/// Uses the font chosen for `role` and the chosen text size, so callers give the plain design size.
///
///     DeckHeading("Add a key")                                     // titles of sheets and panels, 22 points
///     DeckHeading("4 copies found", style: .calm)                  // anything that reports a result
///     DeckHeading(title, size: 18, style: .calm, tint: color, role: .label)   // the name of a key
struct DeckHeading: View {
    enum Style { case foil, calm }
    let text: String
    let size: CGFloat
    let style: Style
    let tint: Color      // the foot of a calm heading's first letter
    let role: FontRole
    @ObservedObject private var prefs = Prefs.shared

    init(_ text: String, size: CGFloat = 22, style: Style = .foil, tint: Color = .white.opacity(0.8), role: FontRole = .heading) {
        self.text = text; self.size = size; self.style = style; self.tint = tint; self.role = role
    }

    var body: some View {
        let font: (CGFloat) -> NSFont? = { prefs.nsFont(role, $0, style == .calm ? .semibold : .heavy) }
        Group {
            if style == .foil { Lit(text: text, size: prefs.scaled(size), font: font) }
            else { StackedLetters(text: text, size: prefs.scaled(size), font: font, light: FoilLight.rest, calm: tint) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isHeader)
    }

    /// Only the foil style follows the light, so a deck full of card titles stays still.
    private struct Lit: View {
        let text: String
        let size: CGFloat
        let font: (CGFloat) -> NSFont?
        @ObservedObject private var light = FoilLight.shared
        var body: some View { StackedLetters(text: text, size: size, font: font, light: light.at, calm: nil) }
    }
}

/// Draws one line of outlines: silver on top, with thin sheets of colored foil showing at the lower right. `calm` draws white alone.
private struct StackedLetters: View {
    let text: String
    let size: CGFloat
    let font: (CGFloat) -> NSFont?      // nil means the theme's own
    let light: CGPoint
    let calm: Color?

    var body: some View {
        let face = Letters.face(size, calm != nil, font), whole = Letters.line(text, size, face)
        let box = ceil(size * 1.25), spill = ceil(size * 0.5), sheets = calm != nil || whole.thin ? 0 : size >= 26 ? 2 : 1
        let step = max(1.1, size * 0.062), slit = max(0.55, size * 0.028), more = CGFloat(sheets) * step
        if whole.plain {
            // Emoji and the like have no outline.
            Text(text).font(Font(face as CTFont)).lineLimit(1).minimumScaleFactor(0.7).frame(height: box).foregroundStyle(.white)
        } else {
            Canvas { context, room in
                let (l, k) = Letters.fit(text, size, face, width: room.width - 2 * spill - more)
                context.translateBy(x: spill, y: spill + (box - box * k) / 2)
                context.scaleBy(x: k, y: k)
                let rect = CGRect(x: 0, y: 0, width: l.width, height: box)
                if let calm {
                    context.fill(l.all, with: .color(.white))
                    context.fill(l.foot, with: .color(calm))
                    return
                }
                context.drawLayer { c in
                    for i in stride(from: sheets, to: 0, by: -1) {
                        let far = CGFloat(i) * step, near = far - step
                        c.blendMode = .normal
                        c.fill(l.all.offsetBy(dx: far, dy: far), with: Foil.shading(rect, light: light, phase: 0.3 * Double(i), strength: 1.3, turns: 1.1))
                        // A dark slit, so each sheet reads as an edge and not as a blur.
                        let above = l.all.offsetBy(dx: near, dy: near)
                        c.blendMode = .destinationOut
                        c.fill(above, with: .color(.black))
                        c.stroke(above, with: .color(.black), style: StrokeStyle(lineWidth: 2 * slit, lineJoin: .round))
                    }
                    c.blendMode = .normal
                    c.fill(l.all, with: Foil.shading(rect, light: light, phase: 0.05, strength: sheets == 0 ? 1.1 : 0.55, turns: 1.1))
                }
            }
            .padding(-spill)
            .frame(minWidth: min(40, whole.width), idealWidth: whole.width + more, maxWidth: whole.width + more)
            .frame(height: box)
            .alignmentGuide(.firstTextBaseline) { _ in whole.baseline }
            .alignmentGuide(.lastTextBaseline) { _ in whole.baseline }
        }
    }
}

/// Turns a line of text into outlines that sit inside a box 1.25 times the size, whatever the font.
@MainActor private enum Letters {
    final class Line {
        let all, foot: Path             // foot: the lower corner of the first letter
        let width, baseline: CGFloat
        let plain: Bool                 // something in it has no outline
        let thin: Bool                  // hairlines and scripts: sheets behind them would only be noise
        init(all: Path, foot: Path, width: CGFloat, baseline: CGFloat, plain: Bool, thin: Bool) {
            self.thin = thin; self.all = all; self.foot = foot; self.width = width; self.baseline = baseline; self.plain = plain
        }
    }
    private static let cache: NSCache<NSString, Line> = { let c = NSCache<NSString, Line>(); c.countLimit = 600; return c }()

    /// The chosen font, sized so its capitals match the theme's. Otherwise the system's typeface, set wide.
    static func face(_ size: CGFloat, _ calm: Bool, _ font: (CGFloat) -> NSFont?) -> NSFont {
        if let f = font(size), f.capHeight > 0 {
            let k = min(max(0.705 * size / f.capHeight, 0.8), 1.25)
            return NSFont(descriptor: f.fontDescriptor, size: size * k) ?? f
        }
        return .systemFont(ofSize: size, weight: calm ? .bold : .heavy, width: calm ? NSFont.Width(NSFont.Width.expanded.rawValue * 0.5) : .expanded)
    }

    static func fit(_ text: String, _ size: CGFloat, _ font: NSFont, width: CGFloat) -> (Line, CGFloat) {
        let whole = line(text, size, font)
        if whole.width <= width + 0.5 { return (whole, 1) }
        let k = max(0.72, width / whole.width)
        return (line(text, size, font, limit: width / k), k)
    }

    static func line(_ text: String, _ size: CGFloat, _ font: NSFont, limit: CGFloat? = nil) -> Line {
        let limit = limit.map { max(1, $0.rounded(.down)) }
        let key = "\(font.fontName)|\(font.pointSize)|\(size)|\(limit ?? 0)|\(text)" as NSString
        if let l = cache.object(forKey: key) { return l }
        var l = make(text, size, font, limit)
        // Swashes and slants can stick out past the advance widths that truncation goes by.
        if let limit, l.width > limit + 0.5 { l = make(text, size, font, max(1, limit - (l.width - limit))) }
        cache.setObject(l, forKey: key)
        return l
    }

    private static func make(_ text: String, _ size: CGFloat, _ font: NSFont, _ limit: CGFloat?) -> Line {
        func typeset(_ s: String) -> CTLine { CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font])) }
        var line = typeset(text)
        if let limit, CTLineGetTypographicBounds(line, nil, nil, nil) > limit { line = CTLineCreateTruncatedLine(line, Double(limit), .end, typeset("…")) ?? typeset("…") }
        let letters = CGMutablePath(), blank = CharacterSet.whitespacesAndNewlines
        var first: CGPath?, plain = false
        let source = text as NSString
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let n = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: n), at = [CGPoint](repeating: .zero, count: n), from = [CFIndex](repeating: 0, count: n)
            CTRunGetGlyphs(run, CFRange(), &glyphs); CTRunGetPositions(run, CFRange(), &at); CTRunGetStringIndices(run, CFRange(), &from)
            let f = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            if CTFontGetSymbolicTraits(f).contains(.traitColorGlyphs) { plain = true }
            for i in 0..<n {
                guard let g = CTFontCreatePathForGlyph(f, glyphs[i], nil), !g.isEmpty else {
                    if from[i] < source.length, let u = UnicodeScalar(source.character(at: from[i])), !blank.contains(u), CTFontGetBoundingRectsForGlyphs(f, .default, [glyphs[i]], nil, 1).width > 0 { plain = true }
                    continue
                }
                var place = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: at[i].x, ty: 0)
                guard let g = g.copy(using: &place) else { continue }
                if first == nil { first = g }
                letters.addPath(g)
            }
        }
        // The usual baseline, unless the ink would leave the box. Then it's moved, and made smaller if it's taller than the box.
        let box = size * 1.25, ink = letters.isEmpty ? CGRect(x: 0, y: -size * 0.7, width: 0, height: size * 0.7) : letters.boundingBoxOfPath
        let k = min(1, box * 1.08 / max(ink.height, 1))
        var baseline = size * 0.955
        baseline = min(max(baseline, -ink.minY * k - box * 0.12), box * 0.98 - ink.maxY * k)     // swashes may rise, not hang into the next line
        let left = min(0, ink.minX), right = max(CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line), ink.maxX)
        let put = CGAffineTransform(translationX: -left * k, y: baseline).scaledBy(x: k, y: k)

        var foot = Path()
        if let first {
            let b = first.boundingBoxOfPath, y = -font.xHeight * 0.17, rise = tan(14 * CGFloat.pi / 180), half = CGMutablePath()
            half.addLines(between: [CGPoint(x: b.minX - 1, y: y), CGPoint(x: b.maxX + 1, y: y - (b.width + 2) * rise), CGPoint(x: b.maxX + 1, y: b.maxY + 1), CGPoint(x: b.minX - 1, y: b.maxY + 1)])
            half.closeSubpath()
            if b.maxY > y - b.width * rise { foot = Path(first.intersection(half)).applying(put) }
        }
        return Line(all: Path(letters).applying(put), foot: foot, width: ceil((right - left) * k), baseline: baseline, plain: plain, thin: thickness(letters) * k < size * 0.075)
    }

    /// The average stroke width: twice the area over the length of the outline.
    private static func thickness(_ path: CGPath) -> CGFloat {
        var area: CGFloat = 0, length: CGFloat = 0, start = CGPoint.zero, at = CGPoint.zero
        func go(_ p: CGPoint) { area += (at.x * p.y - p.x * at.y) / 2; length += hypot(p.x - at.x, p.y - at.y); at = p }
        path.flattened(threshold: 0.2).applyWithBlock { e in
            switch e.pointee.type {
            case .moveToPoint: start = e.pointee.points[0]; at = start
            case .addLineToPoint: go(e.pointee.points[0])
            case .closeSubpath: go(start)
            default: break
            }
        }
        return length > 0 ? 2 * abs(area) / length : 0
    }
}
