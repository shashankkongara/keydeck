import AppKit
import SwiftUI

/// The color of the plastic and the picture on the label.
struct Look {
    enum Art { case sunrise, twins, shutter, rings, branch, morse, weave, stripes, blocks }
    let shell: UInt32
    let art: Art
    let ground: UInt32
    let inks: [UInt32]

    static func of(_ name: String) -> Look {
        let n = name.uppercased()
        if n.hasPrefix("ANTHROPIC") || n.hasPrefix("CLAUDE") { return .init(shell: 0xE2673B, art: .sunrise, ground: 0xF7BC85, inks: [0xD54A22, 0xF08A4B, 0xFFF1DA, 0x7A2412]) }
        if n.hasPrefix("GEMINI") || n.hasPrefix("GOOGLE") { return .init(shell: 0x3F6DF2, art: .twins, ground: 0xCFE1FF, inks: [0x2A4FE0, 0x63BDFF, 0x10206E]) }
        if n.hasPrefix("INSTAGRAM") { return .init(shell: 0xE43C83, art: .shutter, ground: 0xFFC85C, inks: [0xE43C83, 0xFF7A45, 0x8E35C4, 0xFFF3DC]) }
        if n.hasPrefix("OPENAI") { return .init(shell: 0x17976F, art: .rings, ground: 0xC4EEDA, inks: [0x0D6B4E, 0x27B386, 0x07382A]) }
        if n.hasPrefix("GITHUB") { return .init(shell: 0x454D60, art: .branch, ground: 0xDFE4EE, inks: [0x2A3142, 0xFF6A55, 0x35B98F, 0xF5B82E]) }
        if n.hasPrefix("TELEGRAM") {
            return n.contains("HASH") ? .init(shell: 0x0E86B8, art: .weave, ground: 0x0A4F73, inks: [0x86E0FF, 0xFFF3DC, 0x2FB2E6])
                : .init(shell: 0x23A9DC, art: .morse, ground: 0xC6ECFB, inks: [0x0A5A84, 0xFF7A45])
        }
        if n.hasPrefix("STRIPE") { return .init(shell: 0x6E52F0, art: .stripes, ground: 0x2B1F78, inks: [0x8E78FF, 0xFF7FBE, 0xFFC94F, 0xE9E3FF]) }
        // Everyone else gets their own colors from the core, and a pattern that never changes for that name.
        let p = Provider.of(name)
        let lo = NSColor(p.colors.last ?? .gray).usingColorSpace(.sRGB) ?? .gray, hi = NSColor(p.colors.first ?? .gray).usingColorSpace(.sRGB) ?? .gray
        func hex(_ c: NSColor?) -> UInt32 { guard let c else { return 0 }; return UInt32(c.redComponent * 255) << 16 | UInt32(c.greenComponent * 255) << 8 | UInt32(c.blueComponent * 255) }
        var r = Seeded(n)
        let arts: [Art] = p.service == nil ? [.blocks] : [.sunrise, .rings, .weave, .stripes, .blocks, .twins, .blocks]
        return .init(shell: hex(lo.blended(withFraction: 0.16, of: hi)), art: arts[Int(r.next() % UInt64(arts.count))], ground: hex(hi.blended(withFraction: 0.66, of: .white)),
                     inks: [hex(lo), hex(hi), hex(lo.blended(withFraction: 0.55, of: .black))])
    }

    /// Flat shapes only, like a screen print.
    func paint(_ g: inout GraphicsContext, _ z: CGSize, seed: String) {
        let w = z.width, h = z.height
        func ink(_ i: Int) -> GraphicsContext.Shading { .color(Color(hex: inks[i % inks.count])) }
        func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
        g.fill(Path(CGRect(origin: .zero, size: z)), with: .color(Color(hex: ground)))
        switch art {
        case .sunrise:
            let c = CGPoint(x: w * 0.5, y: h)
            for (i, r) in [0.98, 0.78, 0.58, 0.38].enumerated() { g.fill(disc(c.x, c.y, h * r), with: ink([1, 0, 3, 2][i])) }
        case .twins:
            let r = h * 0.38, a = disc(w * 0.5 - r * 0.58, h * 0.5, r), b = disc(w * 0.5 + r * 0.58, h * 0.5, r)
            g.fill(a, with: ink(0)); g.fill(b, with: ink(1)); g.fill(a.intersection(b), with: ink(2))
        case .shutter:
            let c = CGPoint(x: w * 0.5, y: h * 0.5), R = w * 0.62, r = h * 0.21
            for i in 0..<6 {
                let a = Double(i) * .pi / 3 - 0.3
                func p(_ t: Double, _ q: CGFloat) -> CGPoint { .init(x: c.x + cos(t) * q, y: c.y + sin(t) * q) }
                var b = Path(); b.move(to: p(a, r)); b.addLine(to: p(a + 0.62, R * 1.6)); b.addLine(to: p(a + 1.68, R * 1.6)); b.addLine(to: p(a + .pi / 3, r)); b.closeSubpath()
                g.fill(b, with: ink(i % 3))
            }
            var hex = Path()
            for i in 0..<6 { let a = Double(i) * .pi / 3 - 0.3; let q = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r); i == 0 ? hex.move(to: q) : hex.addLine(to: q) }
            g.fill(hex, with: ink(3))
        case .rings:
            for (i, r) in [0.42, 0.27].enumerated() {
                var p = Path()
                p.addArc(center: .init(x: w * 0.5, y: h * 0.5), radius: h * r, startAngle: .degrees([-20, 150][i]), endAngle: .degrees([270, 440][i]), clockwise: false)
                g.stroke(p, with: ink(i), style: .init(lineWidth: h * 0.095, lineCap: .round))
            }
            g.fill(disc(w * 0.5, h * 0.5, h * 0.09), with: ink(2))
        case .branch:
            let y0 = h * 0.72, y1 = h * 0.28, t = h * 0.075
            var trunk = Path(); trunk.move(to: .init(x: -4, y: y0)); trunk.addLine(to: .init(x: w + 4, y: y0))
            var limb = Path(); limb.move(to: .init(x: w * 0.2, y: y0))
            limb.addCurve(to: .init(x: w * 0.46, y: y1), control1: .init(x: w * 0.36, y: y0), control2: .init(x: w * 0.3, y: y1))
            limb.addLine(to: .init(x: w * 0.6, y: y1))
            limb.addCurve(to: .init(x: w * 0.84, y: y0), control1: .init(x: w * 0.76, y: y1), control2: .init(x: w * 0.7, y: y0))
            g.stroke(trunk, with: ink(0), lineWidth: t); g.stroke(limb, with: ink(0), lineWidth: t)
            for (x, y, c) in [(0.2, y0, 1), (0.53, y1, 2), (0.84, y0, 3)] {
                g.fill(disc(w * x, y, h * 0.135), with: ink(0)); g.fill(disc(w * x, y, h * 0.075), with: ink(c))
            }
        case .morse:
            // K E Y, as a telegraph would send it.
            let rows: [[CGFloat]] = [[3, 1, 3], [1], [3, 1, 3, 3]], u = w * 0.062, t = h * 0.145
            for (r, row) in rows.enumerated() {
                let total = row.reduce(0, +) * u + CGFloat(row.count - 1) * u
                var x = (w - total) / 2
                for d in row {
                    g.fill(Path(roundedRect: CGRect(x: x, y: h * (0.22 + 0.28 * CGFloat(r)) - t / 2, width: max(d * u, t), height: t), cornerRadius: t / 2), with: ink(r == 1 ? 1 : 0))
                    x += (d + 1) * u
                }
            }
        case .weave:
            let t = h * 0.15
            for (i, y) in [0.33, 0.67].enumerated() { g.fill(Path(CGRect(x: 0, y: h * y - t / 2, width: w, height: t)), with: ink(i == 0 ? 0 : 2)) }
            for (i, x) in [0.38, 0.62].enumerated() {
                var p = Path(); p.move(to: .init(x: w * x + h * 0.12, y: -4)); p.addLine(to: .init(x: w * x - h * 0.12, y: h + 4))
                g.stroke(p, with: ink(1), lineWidth: t)
                let y = h * [0.33, 0.67][i]
                g.fill(Path(CGRect(x: w * x - t, y: y - t / 2, width: t * 2, height: t)), with: ink(i == 0 ? 0 : 2))
            }
        case .stripes:
            for i in 0..<5 {
                var p = Path(); let x = w * (0.04 + 0.25 * CGFloat(i))
                p.move(to: .init(x: x + h * 0.4, y: -8)); p.addLine(to: .init(x: x - h * 0.4, y: h + 8))
                g.stroke(p, with: ink(i), lineWidth: w * 0.125)
            }
        case .blocks:
            var r = Seeded(seed); let cols = 4, rows = 2, u = max(w / CGFloat(cols), h / CGFloat(rows))
            let ox = (w - u * CGFloat(cols)) / 2, oy = (h - u * CGFloat(rows)) / 2
            for y in 0..<rows { for x in 0..<cols {
                let q = CGRect(x: ox + CGFloat(x) * u, y: oy + CGFloat(y) * u, width: u + 0.4, height: u + 0.4), c = ink(Int(r.next() % 3)), c2 = ink(Int(r.next() % 3))
                switch r.next() % 5 {
                case 0: g.fill(Path(q), with: c); g.fill(disc(q.midX, q.midY, u * 0.28), with: .color(Color(hex: ground)))
                case 1, 2:
                    let k = Int(r.next() % 4), corner = CGPoint(x: k % 2 == 0 ? q.minX : q.maxX, y: k < 2 ? q.minY : q.maxY)
                    g.fill(Path(q).intersection(disc(corner.x, corner.y, u)), with: c)
                case 3: g.fill(disc(q.midX, q.midY, u * 0.36), with: c)
                default:
                    var t = Path(); t.move(to: .init(x: q.minX, y: q.maxY)); t.addLine(to: .init(x: q.maxX, y: q.maxY)); t.addLine(to: .init(x: q.maxX, y: q.minY)); t.closeSubpath()
                    g.fill(t, with: c2)
                }
            } }
        }
    }
}

/// The printed picture: the service's own logo on clean paper, with a band of pattern beside it.
/// Services without a logo get the pattern across the whole label.
struct LabelArt: View {
    @Environment(\.tone) private var tone
    let name: String
        var body: some View {
        GeometryReader { g in
            let z = g.size, look = Look.of(name), band: CGFloat = tone.patterns ? 0.30 : 0
            if BrandIcons.has(name) {
                HStack(spacing: 0) {
                    BrandIcon(name, style: BrandIcons.visibleStyle(for: name, onDark: false))
                        .foregroundStyle(ConsoleTone.print)
                        .frame(width: z.height * 0.86, height: z.height * 0.86)
                        .frame(width: z.width * (1 - band), height: z.height)
                        .background(ConsoleTone.paper.mix(with: Color(hex: look.shell), by: 0.07))
                    if band > 0 {
                        Canvas { c, b in
                            c.translateBy(x: -z.width * 0.34, y: 0)     // the middle of the pattern
                            look.paint(&c, CGSize(width: z.width, height: b.height), seed: name)
                        }.frame(width: z.width * band).clipped()
                    }
                }
            } else if tone.patterns {
                Canvas { c, z in look.paint(&c, z, seed: name) }
            } else {
                BrandIcon(name).foregroundStyle(Color(hex: look.shell)).frame(height: z.height * 0.62).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(ConsoleTone.paper.mix(with: Color(hex: look.shell), by: 0.07))
            }
        }
    }
}

/// A chunky molded cartridge. Everything scales from its width (176 is full size).
struct CartridgeView: View, Animatable {
    @Environment(\.tone) private var tone
    let name: String
    var title: String
    var width: CGFloat
    var printed: CGFloat = 1        // how much of the label has been printed
    var animatableData: CGFloat { get { printed } set { printed = newValue } }

    static let ratio: CGFloat = 164 / 176
    static let buried: CGFloat = 0.15   // share of the height that sits down in the slot

    var body: some View {
        let u = width / 176, h = width * Self.ratio
        let look = Look.of(name), shell = name.isEmpty ? Color(hex: 0xB8AF9E) : Color(hex: look.shell)
        let body = UnevenRoundedRectangle(topLeadingRadius: 13 * u, bottomLeadingRadius: 8 * u, bottomTrailingRadius: 8 * u, topTrailingRadius: 13 * u, style: .continuous)
        ZStack(alignment: .top) {
            // Thickness, seen on the side away from the light.
            body.fill(shell.mix(with: .black, by: 0.42)).offset(x: 2.2 * u, y: 3 * u)
            body.fill(LinearGradient(colors: [shell.mix(with: .white, by: 0.13), shell, shell.mix(with: .black, by: 0.13)], startPoint: .topLeading, endPoint: .bottomTrailing))
            body.strokeBorder(LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0.12), .black.opacity(0.22)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: max(1, 1.4 * u))
            grip(u, shell).padding(.top, 8 * u)
            label(u, look).padding(.top, 27 * u)
            // Molded step near the foot.
            VStack(spacing: 2.6 * u) {
                ForEach(0..<2, id: \.self) { _ in
                    Capsule().fill(.black.opacity(0.22)).frame(width: 132 * u, height: 1.6 * u)
                        .overlay(alignment: .bottom) { Capsule().fill(.white.opacity(0.28)).frame(height: 0.7).offset(y: 0.8) }
                }
            }.padding(.top, 148 * u)
        }
        .frame(width: width, height: h, alignment: .top)
    }

    private func grip(_ u: CGFloat, _ shell: Color) -> some View {
        HStack(spacing: 9 * u) {
            ribs(u)
            RoundedRectangle(cornerRadius: 3 * u).fill(Color(hex: 0x1E1912).shadow(.inner(color: .black, radius: 2 * u, y: 1.5 * u)))
                .overlay {
                    HStack(spacing: 2.4 * u) {
                        ForEach(0..<9, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 0.8 * u)
                                .fill(LinearGradient(colors: [Color(hex: 0xFFE7A0), Color(hex: 0xD49A2C)], startPoint: .top, endPoint: .bottom))
                                .frame(width: 4.2 * u, height: 7 * u)
                        }
                    }
                }
                .frame(width: 68 * u, height: 11 * u)
            ribs(u)
        }
    }

    private func ribs(_ u: CGFloat) -> some View {
        HStack(spacing: 3.4 * u) {
            ForEach(0..<5, id: \.self) { _ in
                Capsule().fill(.black.opacity(0.24)).frame(width: 2.2 * u, height: 11 * u)
                    .overlay(alignment: .trailing) { Capsule().fill(.white.opacity(0.30)).frame(width: 0.8 * u).offset(x: 1 * u) }
            }
        }
    }

    private func label(_ u: CGFloat, _ look: Look) -> some View {
        let w = 154 * u, h = 112 * u, artH = 80 * u
        let steps = (printed * 16).rounded(.down) / 16          // the head moves in lines, not smoothly
        let paper = RoundedRectangle(cornerRadius: 6 * u, style: .continuous)
        return ZStack(alignment: .top) {
            paper.fill(ConsoleTone.paper)
            VStack(spacing: 0) {
                if !name.isEmpty { LabelArt(name: name).frame(height: artH) } else { Color.clear.frame(height: artH) }
                name(plate: 32 * u, u).foregroundStyle(ConsoleTone.print)
                    .padding(.horizontal, 7 * u)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .mask(alignment: .top) { Rectangle().frame(height: h * steps) }
            if printed > 0 && printed < 1 {
                Rectangle().fill(tone.accent).frame(height: max(2, 3 * u)).offset(y: h * steps - 1)
            }
        }
        .frame(width: w, height: h)
        .clipShape(paper)
        .overlay(paper.strokeBorder(LinearGradient(colors: [.black.opacity(0.35), .black.opacity(0.08), .white.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
    }

    /// The printed title. The theme's type narrows before it shrinks; a chosen font is fitted by its
    /// real ink, so swashes and tall strokes stay on the label.
    @ViewBuilder private func name(plate: CGFloat, _ u: CGFloat) -> some View {
        let z = min(max(17 * u, 12.5) * tone.scale, 21 * max(u, 0.72)), room = 140 * u
        if let face = tone.faces[.label], let c = GlyphOutline.fit(title, z * 1.08, width: room, height: plate - 3 * u, least: 9, level: true, { face.nsFont(size: $0, weight: .bold) }) {
            c.line.fill(ConsoleTone.print).frame(width: c.box.width, height: c.box.height)
        } else {
            let tight = max(z * 0.8, 12)
            ViewThatFits(in: .horizontal) {
                Text(title).font(.system(size: z, weight: .bold, design: .rounded)).lineLimit(1).fixedSize()
                // Only the plain system type has narrow cuts, so long names switch to it.
                Text(title).font(.system(size: z, weight: .bold).width(.condensed)).lineLimit(1).fixedSize()
                Text(title).font(.system(size: tight, weight: .bold).width(.compressed)).lineLimit(1).fixedSize()
                Text(title).font(.system(size: 12, weight: .bold).width(.condensed)).lineLimit(plate >= 29 ? 2 : 1).lineSpacing(-1).truncationMode(.middle)
            }.frame(maxHeight: plate)
        }
    }
}
