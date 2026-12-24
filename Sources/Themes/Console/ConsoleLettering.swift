import SwiftUI

/// KeyDeck's own alphabet, drawn the way a pantograph engraves a panel: one round
/// cutter following straight runs with evenly rounded turns. Six units tall, four
/// for small letters. The same skeletons are cut into the casing, printed as
/// headings, and plotted dot by dot on the display.
enum ConsoleEngraving {
    struct Glyph { let width: CGFloat; let runs: [[CGPoint]]; let closed: Bool }

    // Runs are split by "/", points by spaces, y grows upward from the baseline.
    private static let source: [Character: String] = [
        "a": "0.2,4 3.2,4 3.2,0 0,0 0,2.1 3.2,2.1", "b": "0,6 0,0/0,0 3.2,0 3.2,4 0,4", "c": "3.1,4 0,4 0,0 3.1,0",
        "d": "3.2,6 3.2,0/3.2,0 0,0 0,4 3.2,4", "e": "0,2 3.2,2 3.2,4 0,4 0,0 3.0,0", "f": "2.5,6 0.9,6 0.9,0/0,4 2.3,4",
        "g": "3.2,0 0,0 0,4 3.2,4/3.2,4 3.2,-2 0.3,-2", "h": "0,6 0,0/0,4 3.2,4 3.2,0", "i": "0,4 0,0/0,6 0,6", "j": "1.3,4 1.3,-2 0,-2/1.3,6 1.3,6",
        "k": "0,6 0,0/3.0,4 0.2,1.8/1.3,2.7 3.2,0", "l": "0,6 0,0 1.3,0", "m": "0,4 0,0/0,4 5.2,4 5.2,0/2.6,4 2.6,0", "n": "0,4 0,0/0,4 3.2,4 3.2,0",
        "o": "O0,0 0,4 3.2,4 3.2,0", "p": "0,4 0,-2/0,4 3.2,4 3.2,0 0,0", "q": "3.2,4 3.2,-2/3.2,4 0,4 0,0 3.2,0", "r": "0,4 0,0/0,2.6 0,4 2.2,4",
        "s": "3.0,4 0,4 0,2 3.2,2 3.2,0 0.2,0", "t": "0.9,5.6 0.9,0 2.5,0/0,4 2.3,4", "u": "0,4 0,0 3.2,0/3.2,4 3.2,0", "v": "0,4 1.7,0/3.4,4 1.7,0",
        "w": "0,4 0,0 5.2,0 5.2,4/2.6,3.4 2.6,0", "x": "0,4 3.2,0/3.2,4 0,0", "y": "0,4 0,0 3.2,0/3.2,4 3.2,-2 0.3,-2", "z": "0,4 3.2,4/3.2,4 0,0/0,0 3.2,0",
        "A": "0,0 0,6 3.8,6 3.8,0/0,2.6 3.8,2.6", "B": "0,6 0,0/0,6 3.4,6 3.4,3.1 0,3.1/3.0,3.1 3.8,3.1 3.8,0 0,0", "C": "3.7,6 0,6 0,0 3.7,0", "D": "0,6 0,0/0,6 3.8,6 3.8,0 0,0",
        "E": "3.4,6 0,6 0,0 3.4,0/0,3.1 2.9,3.1", "F": "3.4,6 0,6 0,0/0,3.1 2.9,3.1", "G": "3.7,6 0,6 0,0 3.8,0 3.8,3 2.2,3", "H": "0,6 0,0/3.8,6 3.8,0/0,3.1 3.8,3.1",
        "I": "0,6 0,0", "J": "3.2,6 3.2,0 0,0 0,1.6", "K": "0,6 0,0/3.7,6 0.2,2.7/1.6,4.0 3.9,0", "L": "0,6 0,0 3.2,0", "M": "0,0 0,6 5.4,6 5.4,0/2.7,6 2.7,1.5", "N": "0,6 0,0/0,6 3.8,6 3.8,0",
        "O": "O0,0 0,6 3.8,6 3.8,0", "P": "0,6 0,0/0,6 3.8,6 3.8,2.7 0,2.7", "Q": "O0,0 0,6 3.8,6 3.8,0/2.5,1.5 4.2,-0.6", "R": "0,6 0,0/0,6 3.8,6 3.8,2.7 0,2.7/2.0,2.7 3.9,0",
        "S": "3.6,6 0,6 0,3.1 3.8,3.1 3.8,0 0.2,0", "T": "0,6 4,6/2,6 2,0", "U": "0,6 0,0 3.8,0 3.8,6", "V": "0,6 2,0/4,6 2,0", "W": "0,6 0,0 5.4,0 5.4,6/2.7,4.5 2.7,0", "X": "0,6 3.8,0/3.8,6 0,0",
        "Y": "0,6 0,2.8 3.8,2.8 3.8,6/1.9,2.8 1.9,0", "Z": "0,6 3.8,6/3.8,6 0,0/0,0 3.8,0",
        "0": "O0,0 0,6 3.4,6 3.4,0/1.7,3 1.7,3", "1": "0,4.9 1.4,6/1.4,6 1.4,0", "2": "0,6 3.4,6 3.4,3.1 0,3.1 0,0 3.4,0", "3": "0,6 3.4,6 3.4,0 0,0/0.8,3.1 3.4,3.1", "4": "0,6 0,2.4 3.4,2.4/3.4,6 3.4,0",
        "5": "3.4,6 0,6 0,3.1 3.4,3.1 3.4,0 0,0", "6": "3.2,6 0,6 0,0 3.4,0 3.4,3.1 0,3.1", "7": "0,6 3.4,6/3.4,6 1.4,0", "8": "O0,0 0,6 3.4,6 3.4,0/0,3.1 3.4,3.1", "9": "3.4,3.1 0,3.1 0,6 3.4,6 3.4,0 0.2,0",
        "?": "0,6 3.2,6 3.2,3.1 1.6,3.1 1.6,2/1.6,0 1.6,0", ".": "0,0 0,0", ",": "0.4,0 0,-1.2", "-": "0,2.4 2.2,2.4", "_": "0,-0.4 3.2,-0.4", "'": "0,6 0,4.9", "&": "3.6,0 0,0 0,3.1 3,3.1/3.4,6 0.4,6 0.4,3.1/2.4,3.1 2.4,0",
    ]
    private static let glyphs: [Character: Glyph] = source.mapValues { s in
        let closed = s.hasPrefix("O")
        let runs = s.drop { $0 == "O" }.split(separator: "/").map { $0.split(separator: " ").map { p -> CGPoint in
            let n = p.split(separator: ",").compactMap { Double($0) }; return CGPoint(x: n[0], y: n[1])
        } }
        return Glyph(width: runs.joined().map(\.x).max() ?? 0, runs: runs, closed: closed)
    }

    static func covers(_ s: String) -> Bool { s.allSatisfy { $0 == " " || glyphs[$0] != nil } }
    static let tracking: CGFloat = 1.95
    static func units(_ s: String) -> CGFloat { s.reduce(-tracking) { $0 + ($1 == " " ? 1.3 : (glyphs[$1]?.width ?? 0)) + tracking } }

    /// The cutter's path. `snap` moves every point onto a whole dot for the display.
    static func path(_ s: String, unit: CGFloat, origin: CGPoint, snap: Bool = false) -> Path {
        var p = Path(), x: CGFloat = 0
        for c in s {
            guard let g = glyphs[c] else { x += 1.3 + tracking; continue }
            let gx = snap ? (x * unit).rounded() : x * unit
            func at(_ q: CGPoint) -> CGPoint {
                snap ? CGPoint(x: origin.x + gx + (q.x * unit).rounded(), y: origin.y - (q.y * unit).rounded()) : CGPoint(x: origin.x + gx + q.x * unit, y: origin.y - q.y * unit)
            }
            for (i, run) in g.runs.enumerated() { add(&p, run.map(at), radius: 1.35 * unit, closed: g.closed && i == 0) }
            x += g.width + tracking
        }
        return p
    }

    private static func add(_ p: inout Path, _ q: [CGPoint], radius: CGFloat, closed: Bool) {
        let n = q.count
        func gap(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
        if closed {
            p.move(to: CGPoint(x: (q[n - 1].x + q[0].x) / 2, y: (q[n - 1].y + q[0].y) / 2))
            for i in 0..<n { p.addArc(tangent1End: q[i], tangent2End: q[(i + 1) % n], radius: radius) }
            p.closeSubpath(); return
        }
        p.move(to: q[0])
        for i in 1..<max(1, n - 1) { p.addArc(tangent1End: q[i], tangent2End: q[i + 1], radius: min(radius, gap(q[i - 1], q[i]) * (i == 1 ? 1 : 0.5), gap(q[i], q[i + 1]) * (i == n - 2 ? 1 : 0.5))) }
        // A dot is a run that goes nowhere; nudge it so the round cap is drawn.
        p.addLine(to: q[n - 1] == q[0] && n == 2 ? CGPoint(x: q[0].x + 0.01, y: q[0].y) : q[n - 1])
    }
}

/// Outlines of any installed font, so chosen typefaces are cut into the casing like the theme's own.
@MainActor enum GlyphOutline {
    struct Cutting { let pieces: [(at: Int, path: Path)], box: CGRect }
    private static var cache: [String: Cutting?] = [:]

    /// nil when some glyph has no outline, such as an emoji. Pieces know which character they came from.
    static func cut(_ text: String, _ font: NSFont) -> Cutting? {
        let key = "\(font.fontName)|\(font.pointSize)|\(text)"
        if let hit = cache[key] { return hit }
        if cache.count > 200 { cache.removeAll() }
        let made = make(text, font)
        cache[key] = made
        return made
    }

    private static func make(_ text: String, _ font: NSFont) -> Cutting? {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        var out: [(Int, Path)] = [], box = CGRect.null
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let n = CTRunGetGlyphCount(run), all = CFRange(location: 0, length: n)
            let f = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
            if CTFontGetSymbolicTraits(f).contains(.traitColorGlyphs) { return nil }
            var g = [CGGlyph](repeating: 0, count: n), at = [CGPoint](repeating: .zero, count: n), from = [CFIndex](repeating: 0, count: n)
            CTRunGetGlyphs(run, all, &g); CTRunGetPositions(run, all, &at); CTRunGetStringIndices(run, all, &from)
            for i in 0..<n {
                var flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: at[i].x, ty: -at[i].y)
                guard let p = CTFontCreatePathForGlyph(f, g[i], &flip), !p.isEmpty else { continue }    // spaces
                out.append((from[i], Path(p))); box = box.union(p.boundingBoxOfPath)
            }
        }
        return out.isEmpty ? nil : Cutting(pieces: out, box: box)
    }

    /// Shrinks to fit the space, by real ink rather than nominal size, then shortens the middle if it must.
    /// With `level`, the box always leaves room for tall and hanging letters, so neighbors share a baseline.
    static func fit(_ text: String, _ size: CGFloat, width: CGFloat, height: CGFloat, least: CGFloat = 11, level: Bool = false, _ font: (CGFloat) -> NSFont?) -> Cutting? {
        func cut(_ s: String, _ f: NSFont) -> Cutting? {
            guard let c = Self.cut(s, f), level, let ref = Self.cut("Ag", f)?.box else { return Self.cut(s, f) }
            let top = min(c.box.minY, ref.minY), bottom = max(c.box.maxY, ref.maxY)
            return Cutting(pieces: c.pieces, box: CGRect(x: c.box.minX, y: top, width: c.box.width, height: bottom - top))
        }
        guard let f = font(size), let first = cut(text, f) else { return nil }
        let want = size * min(1, width / first.box.width, height / first.box.height), z = max(least, (want * 4).rounded(.down) / 4)
        guard let g = font(z), var now = cut(text, g) else { return nil }
        var keep = text.count
        while now.box.width > width + 1, keep > 3 {
            keep = min(keep - 1, Int(CGFloat(keep) * width / now.box.width) + 1)
            guard let c = cut(String(text.prefix((keep + 1) / 2)) + "\u{2026}" + String(text.suffix(keep / 2)), g) else { return nil }
            now = c
        }
        return now
    }
}

extension GlyphOutline.Cutting {
    /// The whole line, moved so its ink starts at the corner of its box.
    var line: Path { pieces.reduce(into: Path()) { $0.addPath($1.path) }.offsetBy(dx: -box.minX, dy: -box.minY) }
}

private struct Cut: Shape {
    let path: Path
    func path(in r: CGRect) -> Path { path.offsetBy(dx: r.minX, dy: r.minY) }
}

/// A panel heading: cut into the casing and filled with enamel, in the chosen font or the theme's own alphabet.
struct Heading: View {
    @Environment(\.tone) private var tone
    let text: String
    let cap: CGFloat, fit: CGFloat
    /// The lettering shrinks when it would be wider than `fit`.
    init(_ text: String, cap: CGFloat = 16, fit: CGFloat = 420) { self.text = text; self.cap = cap; self.fit = fit }

    var body: some View {
        let cap = cap * tone.scale, own = tone.faces[.heading] == nil && ConsoleEngraving.covers(text)
        let room = fit * 7 / (ConsoleEngraving.units(text) + 1.18)
        Group {
            if own && room >= 10 {
                let unit = min(cap, room) / 7, pen = unit * 1.18
                Enamel(path: ConsoleEngraving.path(text, unit: unit, origin: .init(x: pen / 2, y: 6 * unit + pen / 2)).strokedPath(.init(lineWidth: pen, lineCap: .round, lineJoin: .round)), color: tone.ink)
                    .frame(width: ConsoleEngraving.units(text) * unit + pen, height: 8.4 * unit + pen)
            } else if let c = GlyphOutline.fit(text, cap * 1.42, width: fit, height: cap * 1.9, font) {
                Enamel(path: c.line, color: tone.ink, fine: true)
                    .frame(width: c.box.width, height: c.box.height)
            } else {
                Text(text).font(tone.font(.heading, cap * 1.3, .bold)).foregroundStyle(tone.ink).lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: fit, alignment: .leading)
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(text).accessibilityAddTraits(.isHeader)
    }
    private func font(_ z: CGFloat) -> NSFont? { tone.faces[.heading]?.nsFont(size: z, weight: .bold) ?? Typeface.rounded.nsFont(size: z, weight: .heavy) }
}

/// Enamel sitting just below the surface: shaded on the upper left, casing lit on the lower right.
private struct Enamel: View {
    @Environment(\.tone) private var tone
    let path: Path, color: Color
    var fine = false        // a chosen font may have hairlines, which need a little more ink
    var body: some View {
        ZStack {
            Cut(path: path).fill(tone.edge).offset(x: 0.6, y: 1)
            Cut(path: path).fill(tone.shade.opacity(tone.dark ? 0.8 : 0.35)).offset(x: -0.35, y: tone.dark ? -0.8 : -0.5)
if fine { Cut(path: path).stroke(color, lineWidth: tone.dark ? 0.7 : 0.4) }
            // Pale enamel in dark plastic keeps its full brightness; shading it would swallow thin strokes.
            Cut(path: path).fill(LinearGradient(colors: [color.mix(with: .black, by: tone.dark ? 0 : 0.12), color], startPoint: .top, endPoint: .bottom).shadow(.inner(color: .black.opacity(tone.dark ? 0.12 : 0.55), radius: 0.8, x: 0.4, y: 0.8)))
        }
    }
}

/// The name on the case. The stem of the y is a key: it runs down past the line
/// and its teeth are cut in the one bright color on the device.
/// In a chosen font the y keeps the color.
struct ConsoleWordmark: View {
    @Environment(\.tone) private var tone
    var room: CGFloat = 150
    private var cap: CGFloat { min(20, room * 7 / (ConsoleEngraving.units("KeyDeck") + 2.1)) }
    private func outlines() -> (Path, Path) {
        let u = cap / 7, pen = u * 1.34, o = CGPoint(x: pen / 2, y: 6 * u + pen / 2), t = ConsoleEngraving.tracking
        let y0 = o.x + (ConsoleEngraving.units("Ke") + t + 0.3) * u, right = y0 + 3.2 * u
        func cut(_ p: Path, _ w: CGFloat = 1) -> Path { p.strokedPath(.init(lineWidth: pen * w, lineCap: .round, lineJoin: .round)) }
        let dark: Path = {
            var p = cut(ConsoleEngraving.path("Ke", unit: u, origin: o))
            p.addPath(cut(ConsoleEngraving.path("Deck", unit: u, origin: .init(x: y0 + (3.2 + t + 0.45) * u, y: o.y))))
            return p
        }()
        let key: Path = {
            var bow = Path()        // the open cup of the y
            bow.move(to: .init(x: y0, y: o.y - 4 * u)); bow.addArc(tangent1End: .init(x: y0, y: o.y), tangent2End: .init(x: right, y: o.y), radius: 1.35 * u); bow.addLine(to: .init(x: right, y: o.y))
            var blade = Path()
            blade.move(to: .init(x: right, y: o.y - 4 * u)); blade.addLine(to: .init(x: right, y: o.y + 4.0 * u))
            var p = cut(bow).union(cut(blade))
            for (dy, len) in [(2.35, 2.5), (4.0, 1.7)] {
                p = p.union(Path(roundedRect: CGRect(x: right - len * u, y: o.y + dy * u - pen * 0.36, width: len * u, height: pen * 0.72), cornerRadius: pen * 0.18))
            }
            return p
        }()
        return (dark, key)
    }

    var body: some View {
        Group {
            if let face = tone.faces[.title], let c = GlyphOutline.fit("KeyDeck", 27, width: room, height: 38, least: 8, { face.nsFont(size: $0, weight: .bold) }) {
                ZStack {
                    Enamel(path: part(c) { $0 != 2 }, color: tone.ink, fine: true)
                    Enamel(path: part(c) { $0 == 2 }, color: tone.accentInk, fine: true)
                }.frame(width: c.box.width, height: c.box.height)
            } else {
                let (dark, key) = outlines(), u = cap / 7, pen = u * 1.34
                ZStack {
                    Enamel(path: dark, color: tone.ink)
                    Enamel(path: key, color: tone.accentInk)
                }
                .frame(width: (ConsoleEngraving.units("KeyDeck") + 0.75) * u + pen, height: 10 * u + pen * 1.5)
                .padding(.top, 7)       // the key hangs below the line
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("KeyDeck").accessibilityAddTraits(.isHeader)
    }
    private func part(_ c: GlyphOutline.Cutting, _ want: (Int) -> Bool) -> Path {
        c.pieces.filter { want($0.at) }.reduce(into: Path()) { $0.addPath($1.path) }.offsetBy(dx: -c.box.minX, dy: -c.box.minY)
    }
}

extension Dots {
    /// The engraved alphabet, plotted on the dot grid.
    mutating func engrave(_ s: String, _ x: Int, _ y: Int, unit: CGFloat, _ v: Float = 1) {
        let pen = Self.pen(unit), half: CGFloat = pen == 3 ? 0.5 : 0
        var raw = [UInt8](repeating: 0, count: w * h)
        guard let c = CGContext(data: &raw, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return }
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1)
        c.setStrokeColor(gray: 1, alpha: 1); c.setLineWidth(pen); c.setLineCap(.square); c.setLineJoin(.round)
        c.addPath(ConsoleEngraving.path(s, unit: unit, origin: CGPoint(x: CGFloat(x) + (pen / 2).rounded(.down) + half, y: CGFloat(y) + 6 * unit + (pen / 2).rounded(.down) + half), snap: true).cgPath)
        c.strokePath()
        for i in 0..<(w * h) where raw[i] > 40 { self[i % w, i / w] = max(self[i % w, i / w], v * min(1, Float(raw[i]) / 200)) }
    }
    static func pen(_ unit: CGFloat) -> CGFloat { unit >= 3 ? 4 : unit > 2 ? 3 : 2 }
    static func engravedWidth(_ s: String, _ unit: CGFloat) -> Int { Int((ConsoleEngraving.units(s) * unit + pen(unit)).rounded(.up)) + 1 }
}
