import AppKit
import SwiftUI

/// Orbit's own lettering: single strokes built from circles and straight lines, like the
/// engraving on an astronomical instrument. Units are cap heights, with y pointing up.
enum OrbitEngraving {
    private struct Pen {
        let p = CGMutablePath()
        func line(_ pts: (Double, Double)...) {
            p.move(to: CGPoint(x: pts[0].0, y: pts[0].1)); for q in pts.dropFirst() { p.addLine(to: CGPoint(x: q.0, y: q.1)) }
        }
        /// Degrees, counter-clockwise when `b` is larger than `a`. Continues the current stroke if `join`.
        func arc(_ x: Double, _ y: Double, _ r: Double, _ a: Double, _ b: Double, join: Bool = false) {
            let s = CGPoint(x: x + r * cos(a * .pi / 180), y: y + r * sin(a * .pi / 180))
            if join { p.addLine(to: s) } else { p.move(to: s) }
            p.addArc(center: CGPoint(x: x, y: y), radius: r, startAngle: a * .pi / 180, endAngle: b * .pi / 180, clockwise: b < a)
        }
        func to(_ x: Double, _ y: Double) { p.addLine(to: CGPoint(x: x, y: y)) }
        func dot(_ x: Double, _ y: Double) { p.move(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x + 0.002, y: y)) }
    }

    /// Path and width of one letter, or nil if it hasn't been drawn.
    static func glyph(_ c: Character) -> (CGPath, Double)? {
        let d = Pen(); let w: Double
        switch c {
        case "a": d.arc(0.31, 0.31, 0.31, 0, 360); d.line((0.62, 0.62), (0.62, 0)); w = 0.62
        case "b": d.line((0, 1), (0, 0)); d.arc(0.31, 0.31, 0.31, 180, -180); w = 0.62
        case "c": d.arc(0.31, 0.31, 0.31, 46, 314); w = 0.54
        case "d": d.arc(0.31, 0.31, 0.31, 0, 360); d.line((0.62, 1), (0.62, 0)); w = 0.62
        case "e": d.line((0, 0.31), (0.62, 0.31)); d.arc(0.31, 0.31, 0.31, 0, 316, join: true); w = 0.62
        case "f": d.arc(0.32, 0.80, 0.20, 70, 180); d.to(0.12, 0); d.line((0, 0.62), (0.32, 0.62)); w = 0.34
        case "g": d.arc(0.31, 0.31, 0.31, 0, 360); d.line((0.62, 0.62), (0.62, -0.03)); d.arc(0.31, -0.03, 0.31, 0, -145, join: true); w = 0.62
        case "h": d.line((0, 1), (0, 0)); d.arc(0.27, 0.35, 0.27, 180, 0); d.to(0.54, 0); w = 0.54
        case "i": d.line((0, 0.62), (0, 0)); d.dot(0, 0.86); w = 0.0
        case "j": d.line((0.1, 0.62), (0.1, -0.12)); d.arc(-0.08, -0.12, 0.18, 0, -80, join: true); d.dot(0.1, 0.86); w = 0.1
        case "k": d.line((0, 1), (0, 0)); d.line((0.44, 0.62), (0, 0.22)); d.line((0.16, 0.366), (0.48, 0)); w = 0.48
        case "l": d.line((0, 1), (0, 0)); w = 0.0
        case "m": d.line((0, 0.62), (0, 0)); d.arc(0.22, 0.40, 0.22, 180, 0); d.to(0.44, 0); d.arc(0.66, 0.40, 0.22, 180, 0); d.to(0.88, 0); w = 0.88
        case "n": d.line((0, 0.62), (0, 0)); d.arc(0.27, 0.35, 0.27, 180, 0); d.to(0.54, 0); w = 0.54
        case "o": d.arc(0.31, 0.31, 0.31, 0, 360); w = 0.62
        case "p": d.line((0, 0.62), (0, -0.33)); d.arc(0.31, 0.31, 0.31, 180, -180); w = 0.62
        case "q": d.arc(0.31, 0.31, 0.31, 0, 360); d.line((0.62, 0.62), (0.62, -0.33)); w = 0.62
        case "r": d.line((0, 0.62), (0, 0)); d.arc(0.27, 0.35, 0.27, 180, 62); w = 0.36
        case "s": d.arc(0.20, 0.465, 0.155, 38, 270); d.arc(0.20, 0.155, 0.155, 90, -142, join: true); w = 0.38
        case "t": d.line((0.12, 0.88), (0.12, 0.17)); d.arc(0.29, 0.17, 0.17, 180, 282, join: true); d.line((0, 0.62), (0.32, 0.62)); w = 0.34
        case "u": d.line((0, 0.62), (0, 0.27)); d.arc(0.27, 0.27, 0.27, 180, 360, join: true); d.line((0.54, 0.62), (0.54, 0)); w = 0.54
        case "v": d.line((0, 0.62), (0.26, 0), (0.52, 0.62)); w = 0.52
        case "w": d.line((0, 0.62), (0.2, 0), (0.4, 0.62), (0.6, 0), (0.8, 0.62)); w = 0.8
        case "x": d.line((0, 0.62), (0.48, 0)); d.line((0.48, 0.62), (0, 0)); w = 0.48
        case "y": d.line((0, 0.62), (0, 0.27)); d.arc(0.27, 0.27, 0.27, 180, 360, join: true); d.line((0.54, 0.62), (0.54, -0.06)); d.arc(0.27, -0.06, 0.27, 0, -145, join: true); w = 0.54
        case "z": d.line((0, 0.62), (0.46, 0.62), (0, 0), (0.46, 0)); w = 0.46
        case "A": d.line((0, 0), (0.38, 1), (0.76, 0)); d.line((0.122, 0.32), (0.638, 0.32)); w = 0.76
        case "B": d.line((0, 0.54), (0.34, 0.54)); d.arc(0.34, 0.77, 0.23, -90, 90); d.to(0, 1); d.to(0, 0); d.to(0.36, 0); d.arc(0.36, 0.27, 0.27, -90, 90); w = 0.63
        case "C": d.arc(0.5, 0.5, 0.5, 46, 314); w = 0.86
        case "D": d.line((0.26, 0), (0, 0), (0, 1), (0.26, 1)); d.arc(0.26, 0.5, 0.5, 90, -90); w = 0.76
        case "E": d.line((0.52, 1), (0, 1), (0, 0), (0.52, 0)); d.line((0, 0.52), (0.44, 0.52)); w = 0.52
        case "F": d.line((0.52, 1), (0, 1), (0, 0)); d.line((0, 0.52), (0.44, 0.52)); w = 0.5
        case "G": d.arc(0.5, 0.5, 0.5, 46, 360); d.to(0.56, 0.5); w = 1
        case "H": d.line((0, 1), (0, 0)); d.line((0.68, 1), (0.68, 0)); d.line((0, 0.52), (0.68, 0.52)); w = 0.68
        case "I": d.line((0, 1), (0, 0)); w = 0
        case "K": d.line((0, 1), (0, 0)); d.line((0.58, 1), (0, 0.38)); d.line((0.2, 0.594), (0.62, 0)); w = 0.62
        case "L": d.line((0, 1), (0, 0), (0.48, 0)); w = 0.48
        case "M": d.line((0, 0), (0, 1), (0.42, 0.3), (0.84, 1), (0.84, 0)); w = 0.84
        case "N": d.line((0, 0), (0, 1), (0.7, 0), (0.7, 1)); w = 0.7
        case "O": d.arc(0.5, 0.5, 0.5, 0, 360); w = 1
        case "P": d.line((0, 0), (0, 1), (0.32, 1)); d.arc(0.32, 0.73, 0.27, 90, -90); d.to(0, 0.46); w = 0.59
        case "R": d.line((0, 0), (0, 1), (0.32, 1)); d.arc(0.32, 0.73, 0.27, 90, -90); d.to(0, 0.46); d.line((0.3, 0.46), (0.6, 0)); w = 0.6
        case "S": d.arc(0.28, 0.75, 0.25, 35, 270); d.arc(0.28, 0.25, 0.25, 90, -145, join: true); w = 0.54
        case "T": d.line((0, 1), (0.66, 1)); d.line((0.33, 1), (0.33, 0)); w = 0.66
        case "U": d.line((0, 1), (0, 0.32)); d.arc(0.32, 0.32, 0.32, 180, 360, join: true); d.to(0.64, 1); w = 0.64
        case "V": d.line((0, 1), (0.37, 0), (0.74, 1)); w = 0.74
        case "W": d.line((0, 1), (0.27, 0), (0.54, 1), (0.81, 0), (1.08, 1)); w = 1.08
        case "Y": d.line((0, 1), (0.36, 0.46), (0.72, 1)); d.line((0.36, 0.46), (0.36, 0)); w = 0.72
        case "?": d.arc(0.22, 0.77, 0.22, 170, -40); d.arc(0.40, 0.30, 0.20, 110, 180); d.dot(0.2, 0); w = 0.44
        case "'": d.line((0, 1), (0, 0.8)); w = 0
        case ".": d.dot(0, 0); w = 0
        case " ": w = 0.26
        default: return nil
        }
        return (d.p, w)
    }

    static func canDraw(_ s: String) -> Bool { s.allSatisfy { glyph($0) != nil } }

    static func line(_ s: String, cap: CGFloat) -> (CGPath, CGFloat) {
        let out = CGMutablePath(); var x = 0.0
        for c in s {
            guard let (g, w) = glyph(c) else { continue }
            out.addPath(g, transform: CGAffineTransform(a: cap, b: 0, c: 0, d: -cap, tx: x * cap, ty: cap))
            x += w + 0.215
        }
        return (out, CGFloat(max(0, x - 0.215)) * cap)
    }
}

/// A heading in the engraved alphabet, or the chosen heading font cut in fine outlines.
struct Engraved: View {
    let text: String
    var cap: CGFloat = 20
    var weight: CGFloat = 0.075
    @ObservedObject private var prefs = Prefs.shared
    init(_ text: String, cap: CGFloat = 20, weight: CGFloat = 0.075) { self.text = text; self.cap = cap; self.weight = weight }

    var body: some View {
        let cap = prefs.scaled(cap)
        Group {
            if let f = prefs.nsFont(.heading, 100, cap < 14 ? .medium : .regular) {
                // Matched by the height of its capitals. Small headings are filled in, where outlines would blur.
                OrbitInscription(text: text, font: f.withSize(cap * 100 / max(f.capHeight, 40)), cut: cap < 15 ? .solid : .engraved, tallest: cap * 1.75)
            } else if OrbitEngraving.canDraw(text) {
                let (path, w) = OrbitEngraving.line(text, cap: cap), lw = max(1, cap * weight), low = text.contains(where: "gjpqy".contains) ? cap * 0.36 : lw / 2
                let W = w + lw, H = cap + lw / 2 + low
                Canvas { ctx, size in
                    let z = min(size.width / W, size.height / H)
                    ctx.stroke(Path(path).applying(CGAffineTransform(a: z, b: 0, c: 0, d: z, tx: lw / 2 * z, ty: lw / 2 * z)), with: .foreground, style: StrokeStyle(lineWidth: lw * z, lineCap: .round, lineJoin: .round))
                }.aspectRatio(W / H, contentMode: .fit).frame(maxWidth: W, maxHeight: H)
            } else { OrbitInscription(text: text, font: .systemFont(ofSize: cap * 1.35, weight: .light), cut: .solid) }
        }
        .layoutPriority(1)
        .accessibilityElement(children: .ignore).accessibilityLabel(text).accessibilityAddTraits(.isHeader)
    }
}

/// The fine graduations found around a dial. Used once under each heading.
struct OrbitGraduation: View {
    var body: some View {
        Canvas { ctx, size in
            var fine = Path(), long = Path(); var x: CGFloat = 0.5, i = 0
            while x < size.width {
                if i % 10 == 0 { long.move(to: .init(x: x, y: 0)); long.addLine(to: .init(x: x, y: 7)) }
                else { fine.move(to: .init(x: x, y: 0)); fine.addLine(to: .init(x: x, y: i % 5 == 0 ? 5 : 3)) }
                x += 5; i += 1
            }
            ctx.stroke(fine, with: .color(.white.opacity(0.24)), lineWidth: 0.5)
            ctx.stroke(long, with: .color(.white.opacity(0.55)), lineWidth: 0.5)
        }
        .frame(height: 7).accessibilityHidden(true)
    }
}

/// The KeyDeck wordmark. The K is a key standing on its teeth; the D is a full orbit,
/// with a small body that takes a minute to go round. Core Animation moves it, so it costs the app nothing.
struct OrbitWordmark: NSViewRepresentable {
    var cap: CGFloat = 26
    var moving = true
    var font: NSFont?             // a chosen typeface, or nil for the drawn letters

    static func width(_ cap: CGFloat) -> CGFloat { cap * 5.20 }
    static func height(_ cap: CGFloat) -> CGFloat { cap * 1.44 }

    func makeNSView(context: Context) -> Mark { Mark(cap: cap, font: font) }
    func updateNSView(_ v: Mark, context: Context) { v.setMoving(moving) }
    func sizeThatFits(_ p: ProposedViewSize, nsView: Mark, context: Context) -> CGSize? { CGSize(width: Self.width(cap), height: Self.height(cap)) }

    final class Mark: NSView {
        private let body = CALayer(), strong = CAShapeLayer(), faint = CAShapeLayer()
        private let cap: CGFloat; private var moving = false
        private var orbitCentre = CGPoint.zero, orbitR: CGFloat = 0
        override var isFlipped: Bool { false }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }

        private var track: CGPath?

        init(cap: CGFloat, font: NSFont?) {
            self.cap = cap
            super.init(frame: CGRect(x: 0, y: 0, width: OrbitWordmark.width(cap), height: OrbitWordmark.height(cap)))
            wantsLayer = true
            if let font, let o = OrbitOutline.make("KeyDeck", font.withSize(100)) { cut(o) } else { draw() }
            setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel("KeyDeck")
        }

        /// The chosen font as fine outlines, with the small body following the edge of the D.
        private func cut(_ o: OrbitOutline) {
            let room = CGSize(width: bounds.width - 6, height: bounds.height + 9), k = min(room.width / o.size.width, room.height / o.size.height)
            var t = CGAffineTransform(a: k, b: 0, c: 0, d: -k, tx: 4, ty: (bounds.height + o.size.height * k) / 2)
            let ink = CGColor(srgbRed: 0.96, green: 0.94, blue: 0.90, alpha: 1)
            strong.path = o.path.copy(using: &t); strong.strokeColor = ink; strong.fillColor = ink.copy(alpha: 0.16); strong.lineWidth = 0.9; strong.lineJoin = .round
            layer?.addSublayer(strong)
            if let r = o.round?.copy(using: &t) { track = r; addBody(size: max(3.4, min(5, r.boundingBoxOfPath.height * 0.2))) }
        }

        private func draw() {
            let s = CGMutablePath(), base = 0.38, r = 0.30
            var x = 0.18
            func line(_ a: CGPoint, _ b: CGPoint) { s.move(to: a); s.addLine(to: b) }
            func pt(_ px: Double, _ py: Double) -> CGPoint { CGPoint(x: x + px, y: base + py) }
            func arc(_ cx: Double, _ cy: Double, _ r: Double, _ a: Double, _ b: Double, join: Bool = false) {
                let st = CGPoint(x: x + cx + r * cos(a * .pi / 180), y: base + cy + r * sin(a * .pi / 180))
                if join { s.addLine(to: st) } else { s.move(to: st) }
                s.addArc(center: pt(cx, cy), radius: r, startAngle: a * .pi / 180, endAngle: b * .pi / 180, clockwise: b < a)
            }
            // K: bow, shaft and teeth, with two arcs for arms
            arc(0, 0.885, 0.115, 270, 630); line(pt(0, 0.77), pt(0, 0))
            line(pt(0, 0.0), pt(-0.14, 0.0)); line(pt(0, 0.17), pt(-0.10, 0.17))
            arc(0, 1.0, 0.54, 270, 360); arc(0, -0.08, 0.54, 90, 8.5)
            x += 0.54 + 0.21
            func e() { line(pt(0, r), pt(r * 2, r)); arc(r, r, r, 0, 314, join: true); x += r * 2 + 0.21 }
            e()
            line(pt(0, 0.6), pt(0, 0.27)); arc(0.27, 0.27, 0.27, 180, 360, join: true); line(pt(0.54, 0.6), pt(0.54, -0.07)); arc(0.27, -0.07, 0.27, 0, -140, join: true)
            x += 0.54 + 0.46
            // D: the orbit's right side is the letter's curve
            let cx = 0.22, R = 0.5, a = acos(-cx / R) * 180 / .pi
            arc(cx, R, R, -a, a); s.closeSubpath()
            orbitCentre = CGPoint(x: (x + cx) * cap, y: (base + R) * cap); orbitR = R * cap
            let f = CGMutablePath(); f.addArc(center: CGPoint(x: x + cx, y: base + R), radius: R, startAngle: a * .pi / 180, endAngle: (360 - a) * .pi / 180, clockwise: false)
            x += cx + R + 0.20
            e()
            arc(r, r, r, 46, 314); x += r * 2 + 0.13
            line(pt(0, 1), pt(0, 0)); arc(0, 0.61, 0.32, 270, 358); arc(0, -0.03, 0.32, 90, 6)

            var t = CGAffineTransform(scaleX: cap, y: cap)
            for (l, p, w, o) in [(faint, f, 0.022, 0.55), (strong, s, 0.068, 1)] as [(CAShapeLayer, CGPath, CGFloat, Float)] {
                l.path = p.copy(using: &t); l.fillColor = nil; l.lineCap = .round; l.lineJoin = .round
                l.strokeColor = CGColor(srgbRed: 0.96, green: 0.94, blue: 0.90, alpha: 1); l.lineWidth = max(w * cap, 0.75); l.opacity = o
                layer?.addSublayer(l)
            }
            let orbit = CGMutablePath(); orbit.addArc(center: orbitCentre, radius: orbitR, startAngle: 0.72, endAngle: 0.72 + 2 * .pi, clockwise: false)
            track = orbit; addBody(size: cap * 0.20)
        }

        private func addBody(size d: CGFloat) {
            let halo = d * 1.7
            body.bounds = CGRect(x: 0, y: 0, width: halo, height: halo); body.cornerRadius = halo / 2
            body.backgroundColor = CGColor(srgbRed: 0.01, green: 0.012, blue: 0.02, alpha: 1)
            let dot = CAGradientLayer(); dot.type = .radial
            dot.colors = [CGColor(srgbRed: 1, green: 0.90, blue: 0.72, alpha: 1), CGColor(srgbRed: 0.93, green: 0.62, blue: 0.36, alpha: 1), CGColor(srgbRed: 0.62, green: 0.30, blue: 0.16, alpha: 1)]
            dot.startPoint = CGPoint(x: 0.36, y: 0.66); dot.endPoint = CGPoint(x: 1.05, y: 0)
            dot.frame = CGRect(x: (halo - d) / 2, y: (halo - d) / 2, width: d, height: d); dot.cornerRadius = d / 2; dot.masksToBounds = true
            body.addSublayer(dot); layer?.addSublayer(body)
            var first: CGPoint?; track?.applyWithBlock { if first == nil { first = $0.pointee.points[0] } }
            body.position = first ?? .zero
        }
        required init?(coder: NSCoder) { nil }

        override func viewDidChangeBackingProperties() {
            let s = window?.backingScaleFactor ?? 2
            func set(_ l: CALayer) { l.contentsScale = s; l.sublayers?.forEach(set) }
            if let layer { set(layer) }
        }

        func setMoving(_ on: Bool) {
            guard on != moving, let layer else { return }; moving = on
            if on {
                if let track, body.animation(forKey: "orbit") == nil {
                    let k = CAKeyframeAnimation(keyPath: "position")
                    k.path = track; k.calculationMode = .paced; k.duration = 60; k.repeatCount = .infinity; k.isRemovedOnCompletion = false
                    k.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
                    body.add(k, forKey: "orbit")
                }
                let paused = layer.timeOffset; layer.speed = 1; layer.timeOffset = 0; layer.beginTime = 0
                if paused > 0 { layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - paused }
            } else { let t = layer.convertTime(CACurrentMediaTime(), from: nil); layer.speed = 0; layer.timeOffset = t }
        }
    }
}
