import AppKit

enum BrandStyle { case color, mono }   // mono takes the foreground color

/// The official logo of the service behind an env name. The artwork comes from Icons/ by way of BrandIconData.
/// Every logo sits centered in a square, sized so that wide, thin and solid marks look equally large.
enum BrandIcons {
    static func has(_ envName: String) -> Bool { mark(envName) != nil }

    /// Drawn fresh at whatever size it's shown. The mono one is a template image.
    static func image(for envName: String, style: BrandStyle) -> NSImage? {
        guard let id = Provider.of(envName).service, let m = marks[id] else { return nil }
        return lock.withLock {
            if let hit = images[Key(id: id, style: style, size: 0)] { return hit }
            let image = NSImage(size: NSSize(width: 256, height: 256), flipped: false) { rect in
                guard let c = NSGraphicsContext.current?.cgContext else { return false }
                m.draw(in: c, rect: rect, style: style, ink: .black)
                return true
            }
            image.isTemplate = style == .mono
            images[Key(id: id, style: style, size: 0)] = image
            return image
        }
    }

    /// A square sRGB bitmap with premultiplied alpha, for SceneKit and Metal textures. The mono one is white, ready to be tinted.
    static func pixels(for envName: String, style: BrandStyle, size: Int) -> CGImage? {
        guard (1...4096).contains(size), let id = Provider.of(envName).service, let m = marks[id] else { return nil }
        let key = Key(id: id, style: style, size: size)
        if let hit = lock.withLock({ bitmaps[key] }) { return hit }
        guard let image = m.bitmap(size, style) else { return nil }
        lock.withLock { if bitmaps.count > 300 { bitmaps.removeAll() }; bitmaps[key] = image }
        return image
    }

    /// The color logo has dark parts that would vanish on a dark card.
    static func needsLightBackdrop(_ envName: String) -> Bool { mark(envName)?.dark ?? false }
    /// The color logo has pale parts that would vanish on a light card.
    static func needsDarkBackdrop(_ envName: String) -> Bool { mark(envName)?.pale ?? false }
    /// Color where it can be seen well, otherwise the single-color version.
    static func visibleStyle(for envName: String, onDark: Bool) -> BrandStyle {
        (onDark ? needsLightBackdrop(envName) : needsDarkBackdrop(envName)) ? .mono : .color
    }

    /// Services that have a logo, by the names `Provider.service` uses.
    static var services: Set<String> { Set(marks.keys) }

    private struct Key: Hashable { let id: String, style: BrandStyle, size: Int }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var images: [Key: NSImage] = [:]
    nonisolated(unsafe) private static var bitmaps: [Key: CGImage] = [:]
    private static func mark(_ envName: String) -> BrandMark? { Provider.of(envName).service.flatMap { marks[$0] } }
    private static let marks: [String: BrandMark] = {
        var out: [String: BrandMark] = [:]
        for line in BrandIconData.text.split(separator: "\n") { if let m = BrandMark(line: line) { out[m.id] = m } }
        return out
    }()
}

/// One line of BrandIconData: "id|D or P flags|color fit|color SVG", then "|mono fit|mono SVG" when the single-color version is its own drawing.
final class BrandMark: @unchecked Sendable {
    /// Where the ink is inside the drawing, and how much of the square it should fill.
    struct Fit { var ink: CGRect, scale: CGFloat }
    let id: String, dark: Bool, pale: Bool
    private let color: (Fit, String), mono: (Fit, String)?
    private let lock = NSLock()
    private var parsed: [String: BrandSVG] = [:]

    init?(line: Substring) {
        let p = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard p.count == 4 || p.count == 6, let fit = Self.fit(p[2]) else { return nil }
        id = p[0]; dark = p[1].contains("D"); pale = p[1].contains("P"); color = (fit, p[3])
        if p.count == 6 { guard let f = Self.fit(p[4]) else { return nil }; mono = (f, p[5]) } else { mono = nil }
    }

    init(id: String, dark: Bool = false, pale: Bool = false, color: (Fit, String), mono: (Fit, String)? = nil) {
        self.id = id; self.dark = dark; self.pale = pale; self.color = color; self.mono = mono
    }

    private static func fit(_ s: String) -> Fit? {
        let n = s.split(separator: " ").compactMap { Double($0) }
        return n.count == 5 && n[2] > 0 && n[3] > 0 ? Fit(ink: CGRect(x: n[0], y: n[1], width: n[2], height: n[3]), scale: n[4]) : nil
    }

    func draw(in c: CGContext, rect: CGRect, style: BrandStyle, ink: CGColor) {
        let (fit, text) = style == .mono ? mono ?? color : color
        let known: BrandSVG? = lock.withLock {
            if let hit = parsed[text] { return hit }
            let svg = try? BrandSVG(text); parsed[text] = svg
            return svg
        }
        guard let svg = known else { return }
        let side = min(rect.width, rect.height) * fit.scale, s = side / max(fit.ink.width, fit.ink.height)
        c.saveGState(); defer { c.restoreGState() }
        c.translateBy(x: rect.midX, y: rect.midY); c.scaleBy(x: s, y: -s); c.translateBy(x: -fit.ink.midX, y: -fit.ink.midY)
        svg.draw(in: c, ink: style == .mono ? ink : nil)
    }

    func bitmap(_ size: Int, _ style: BrandStyle) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        draw(in: c, rect: CGRect(x: 0, y: 0, width: size, height: size), style: style, ink: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        return c.makeImage()
    }
}

/// Reads the small, harmless part of SVG that logos need and refuses everything else: no scripts, styles, links, images, text,
/// entities or event handlers. (The system's own SVG drawing gets some compact arcs and gradients wrong.)
final class BrandSVG: NSObject, XMLParserDelegate {
    struct Refused: Error { let why: String }
    private enum Paint { case plain(CGColor, white: Bool), blend(CGGradient, CGPoint, CGPoint, relative: Bool) }
    private struct Layer { let path: CGPath, rule: CGPathFillRule, fill: String, alpha: CGFloat, mode: CGBlendMode }
    private(set) var box = CGRect.zero
    private var layers: [Layer] = [], paints: [String: Paint] = [:]

    private static let allowed: [String: Set<String>] = [
        "svg": ["xmlns", "viewBox"], "defs": [], "g": ["fill", "fill-rule"],
        "path": ["d", "fill", "fill-rule", "fill-opacity", "style"], "ellipse": ["cx", "cy", "rx", "ry", "fill", "fill-opacity"],
        "linearGradient": ["id", "x1", "x2", "y1", "y2", "gradientUnits"], "stop": ["offset", "stop-color", "stop-opacity"],
    ]
    private static let modes: [String: CGBlendMode] = ["mix-blend-mode:screen": .screen, "mix-blend-mode:overlay": .overlay]
    private static let names: [String: UInt32] = ["black": 0, "white": 0xFFFFFF, "red": 0xFF0000, "gold": 0xFFD700]

    // Only used while reading
    private var problem: String?, open: [(name: String, fill: String?, rule: String?)] = []
    private var ramp: (id: String, a: CGPoint, b: CGPoint, relative: Bool, colors: [CGColor], stops: [CGFloat])?

    init(_ text: String) throws {
        super.init()
        guard text.utf8.count <= 64_000 else { throw Refused(why: "too large") }
        // No document types, entities, comments, CDATA or processing instructions.
        for bad in ["<!", "<?", "&"] where text.contains(bad) { throw Refused(why: "contains \(bad)") }
        let p = XMLParser(data: Data(text.utf8)); p.delegate = self; p.shouldResolveExternalEntities = false
        let ok = p.parse()
        if let problem { throw Refused(why: problem) }
        guard ok, !layers.isEmpty, box.width > 0, box.height > 0 else { throw Refused(why: "not a drawing") }
        for l in layers where l.fill.hasPrefix("url(") && paints[l.fill] == nil { throw Refused(why: "missing gradient") }
    }

    /// Draws in the SVG's own coordinates, top left origin. With `ink`, everything takes that color and white parts are cut out.
    func draw(in c: CGContext, ink: CGColor?) {
        c.beginTransparencyLayer(auxiliaryInfo: nil); defer { c.endTransparencyLayer() }
        for l in layers {
            let paint = paints[l.fill]
            c.saveGState(); c.setAlpha(l.alpha); c.setBlendMode(ink == nil ? l.mode : .normal)
            c.addPath(l.path)
            if let ink {
                if case .plain(_, true)? = paint { c.setBlendMode(.clear) }
                c.setFillColor(ink); c.fillPath(using: l.rule)
            } else if case .plain(let color, _)? = paint {
                c.setFillColor(color); c.fillPath(using: l.rule)
            } else if case .blend(let g, var a, var b, let relative)? = paint {
                c.clip(using: l.rule)
                if relative {
                    let r = l.path.boundingBoxOfPath
                    c.translateBy(x: r.minX, y: r.minY); c.scaleBy(x: r.width, y: r.height)
                }
                if a == b { a.x -= 1e-6; b.x += 1e-6 }
                c.drawLinearGradient(g, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            c.restoreGState()
        }
    }

    // MARK: Reading

    private func refuse(_ p: XMLParser, _ why: String) { if problem == nil { problem = why }; p.abortParsing() }

    func parser(_ p: XMLParser, foundCharacters s: String) {
        if s.contains(where: { !$0.isWhitespace }) { refuse(p, "text") }
    }

    func parser(_ p: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        open.removeLast()
        if name == "linearGradient", let r = ramp {
            ramp = nil
            guard r.colors.count > 1, let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: r.colors as CFArray, locations: r.stops) else { return refuse(p, "gradient") }
            paints["url(#\(r.id))"] = .blend(g, r.a, r.b, relative: r.relative)
        }
    }

    func parser(_ p: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
        guard let ok = Self.allowed[name] else { return refuse(p, "element \(name)") }
        if let bad = a.keys.first(where: { !ok.contains($0) }) { return refuse(p, "attribute \(bad)") }
        guard open.isEmpty == (name == "svg"), open.count < 8 else { return refuse(p, "structure") }
        let fill = a["fill"] ?? open.last?.fill, rule = a["fill-rule"] ?? open.last?.rule
        open.append((name, fill, rule))
        guard rule == nil || rule == "evenodd" || rule == "nonzero" else { return refuse(p, "fill rule") }
        func number(_ k: String, _ or: CGFloat = 0) -> CGFloat? {
            guard let s = a[k] else { return or }
            let v = s.hasSuffix("%") ? Double(s.dropLast()).map { $0 / 100 } : Double(s)
            return v.flatMap { $0.isFinite && abs($0) < 1e6 ? CGFloat($0) : nil }
        }
        func add(_ path: CGPath) {
            let f = fill ?? "black"
            if f == "none" { return }
            if !f.hasPrefix("url(#") {
                guard let c = Self.color(f, 1) else { return refuse(p, "fill") }
                paints[f] = .plain(c, white: ["white", "#fff", "#ffffff"].contains(f.lowercased()))
            } else if f.range(of: "\\Aurl\\(#[A-Za-z0-9_-]+\\)\\z", options: .regularExpression) == nil { return refuse(p, "fill") }
            guard let alpha = number("fill-opacity", 1), (0...1).contains(alpha) else { return refuse(p, "opacity") }
            var mode = CGBlendMode.normal
            if let s = a["style"] { guard let m = Self.modes[s] else { return refuse(p, "style") }; mode = m }
            layers.append(Layer(path: path, rule: rule == "evenodd" ? .evenOdd : .winding, fill: f, alpha: alpha, mode: mode))
        }
        switch name {
        case "svg":
            let n = (a["viewBox"] ?? "").split(separator: " ").compactMap { Double($0) }
            guard n.count == 4, n.allSatisfy({ $0.isFinite && abs($0) < 1e5 }), a["xmlns"] == nil || a["xmlns"] == "http://www.w3.org/2000/svg" else { return refuse(p, "header") }
            box = CGRect(x: n[0], y: n[1], width: n[2], height: n[3])
        case "path":
            guard let d = a["d"], let path = SVGPath.read(d) else { return refuse(p, "path") }
            add(path)
        case "ellipse":
            guard let x = number("cx"), let y = number("cy"), let rx = number("rx"), let ry = number("ry"), rx > 0, ry > 0 else { return refuse(p, "ellipse") }
            add(CGPath(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2), transform: nil))
        case "linearGradient":
            guard ramp == nil, let id = a["id"], let x1 = number("x1"), let y1 = number("y1"), let x2 = number("x2", 1), let y2 = number("y2") else { return refuse(p, "gradient") }
            guard ["userSpaceOnUse", "objectBoundingBox", nil].contains(a["gradientUnits"]) else { return refuse(p, "gradient") }
            ramp = (id, CGPoint(x: x1, y: y1), CGPoint(x: x2, y: y2), a["gradientUnits"] != "userSpaceOnUse", [], [])
        case "stop":
            guard var r = ramp, let at = number("offset"), let alpha = number("stop-opacity", 1), let c = Self.color(a["stop-color"] ?? "black", alpha) else { return refuse(p, "stop") }
            r.stops.append(min(max(at, r.stops.last ?? 0), 1)); r.colors.append(c); ramp = r
        default: break
        }
    }

    private static func color(_ s: String, _ alpha: CGFloat) -> CGColor? {
        var hex = s == "currentColor" ? 0 : names[s]
        if hex == nil, s.hasPrefix("#") {
            var h = String(s.dropFirst())
            if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
            if h.count == 6, h.allSatisfy(\.isHexDigit) { hex = UInt32(h, radix: 16) }
        }
        return hex.map { CGColor(srgbRed: CGFloat($0 >> 16 & 255) / 255, green: CGFloat($0 >> 8 & 255) / 255, blue: CGFloat($0 & 255) / 255, alpha: alpha) }
    }
}

/// SVG path data to a CGPath, including arcs with their flags run together.
private enum SVGPath {
    static func read(_ d: String) -> CGPath? {
        let s = Array(d.utf8), out = CGMutablePath()
        var i = 0, cmd: UInt8 = 0, at = CGPoint.zero, start = CGPoint.zero, handle: CGPoint?, last: UInt8 = 0

        func gap() { while i < s.count, s[i] == 32 || s[i] == 44 || (9...13).contains(s[i]) { i += 1 } }
        func number() -> CGFloat? {
            gap(); let from = i
            if i < s.count, s[i] == 45 || s[i] == 43 { i += 1 }
            var dot = false
            while i < s.count {
                if (48...57).contains(s[i]) { i += 1 } else if s[i] == 46, !dot { dot = true; i += 1 }
                else if s[i] | 32 == 101, i > from, i + 1 < s.count { i += 1; if s[i] == 45 || s[i] == 43 { i += 1 }; dot = true } else { break }
            }
            guard let v = Double(String(decoding: s[from..<i], as: UTF8.self)), v.isFinite, abs(v) < 1e6 else { return nil }
            return v
        }
        func flag() -> Bool? { gap(); guard i < s.count, s[i] == 48 || s[i] == 49 else { return nil }; i += 1; return s[i - 1] == 49 }

        while true {
            gap()
            guard i < s.count else { break }
            let letter = s[i] | 32
            if (97...122).contains(letter) { cmd = s[i]; i += 1 } else if cmd == 0 || cmd | 32 == 122 { return nil }
            let rel = cmd >= 97, kind = cmd | 32
            func point() -> CGPoint? {
                guard let x = number(), let y = number() else { return nil }
                return rel ? CGPoint(x: at.x + x, y: at.y + y) : CGPoint(x: x, y: y)
            }
            if out.isEmpty, kind != 109 { return nil }
            let mirror = { (_ same: [UInt8]) -> CGPoint in
                guard same.contains(last), let h = handle else { return at }
                return CGPoint(x: 2 * at.x - h.x, y: 2 * at.y - h.y)
            }
            var next: CGPoint?
            switch kind {
            case 109: guard let p = point() else { return nil }; out.move(to: p); at = p; start = p; cmd = rel ? 108 : 76
            case 108: guard let p = point() else { return nil }; out.addLine(to: p); at = p
            case 104: guard let v = number() else { return nil }; at.x = rel ? at.x + v : v; out.addLine(to: at)
            case 118: guard let v = number() else { return nil }; at.y = rel ? at.y + v : v; out.addLine(to: at)
            case 99, 115:
                guard let a = kind == 99 ? point() : mirror([99, 115]), let b = point(), let p = point() else { return nil }
                out.addCurve(to: p, control1: a, control2: b); next = b; at = p
            case 113, 116:
                guard let a = kind == 113 ? point() : mirror([113, 116]), let p = point() else { return nil }
                out.addQuadCurve(to: p, control: a); next = a; at = p
            case 97:
                guard let rx = number(), let ry = number(), let turn = number(), let large = flag(), let sweep = flag(), let p = point() else { return nil }
                arc(out, at, p, abs(rx), abs(ry), turn * .pi / 180, large, sweep); at = p
            case 122: out.closeSubpath(); at = start
            default: return nil
            }
            handle = next; last = kind
        }
        return out.isEmpty ? nil : out
    }

    /// The endpoint form from the SVG specification, drawn as a turned and stretched circle.
    private static func arc(_ out: CGMutablePath, _ a: CGPoint, _ b: CGPoint, _ rx0: CGFloat, _ ry0: CGFloat, _ turn: CGFloat, _ large: Bool, _ sweep: Bool) {
        if a == b { return }
        guard rx0 > 0, ry0 > 0 else { return out.addLine(to: b) }
        let c = cos(turn), s = sin(turn), dx = (a.x - b.x) / 2, dy = (a.y - b.y) / 2
        let x = c * dx + s * dy, y = c * dy - s * dx
        let grow = max(1, sqrt(x * x / (rx0 * rx0) + y * y / (ry0 * ry0))), rx = rx0 * grow, ry = ry0 * grow
        let den = rx * rx * y * y + ry * ry * x * x
        let k = (large == sweep ? -1 : 1) * sqrt(max(0, (rx * rx * ry * ry - den) / den))
        let cx = k * rx * y / ry, cy = -k * ry * x / rx
        let from = atan2((y - cy) / ry, (x - cx) / rx), to = atan2((-y - cy) / ry, (-x - cx) / rx)
        var sweepBy = to - from
        if sweep, sweepBy < 0 { sweepBy += 2 * .pi } else if !sweep, sweepBy > 0 { sweepBy -= 2 * .pi }
        let t = CGAffineTransform(translationX: c * cx - s * cy + (a.x + b.x) / 2, y: s * cx + c * cy + (a.y + b.y) / 2).rotated(by: turn).scaledBy(x: rx, y: ry)
        out.addRelativeArc(center: .zero, radius: 1, startAngle: from, delta: sweepBy, transform: t)
    }
}
