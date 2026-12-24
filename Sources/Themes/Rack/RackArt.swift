import AppKit
import SceneKit
import simd

/// Everything with lettering on it, drawn at the pixel size it's shown at so names stay crisp.
enum Art {
    static let titleFont = "Baskerville-Bold", plateFont = "AvenirNextCondensed-DemiBold"
    static let foil = NSColor(hex: 0xFFE9BE)

    static func image(_ w: CGFloat, _ h: CGFloat, px: CGFloat, _ draw: (CGContext) -> Void) -> CGImage? {
        guard let c = CGContext(data: nil, width: Int((w * px).rounded()), height: Int((h * px).rounded()), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.scaleBy(x: px, y: px)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        draw(c)
        NSGraphicsContext.restoreGraphicsState()
        return c.makeImage()
    }

    /// The same, straight into a GPU texture, so no copy stays behind in the app's own memory.
    static func texture(_ w: CGFloat, _ h: CGFloat, px: CGFloat, _ draw: (CGContext) -> Void) -> MTLTexture? {
        let W = Int((w * px).rounded()), H = Int((h * px).rounded()), row = W * 4
        guard W > 0, H > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var bytes = [UInt8](repeating: 0, count: row * H)
        return bytes.withUnsafeMutableBytes { b in
            guard let c = CGContext(data: b.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: row, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            c.scaleBy(x: px, y: px)
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            draw(c); NSGraphicsContext.restoreGraphicsState(); c.flush()
            return RackGPU.upload(b.baseAddress!, W, H, .rgba8Unorm_srgb)
        }
    }

    static func symbol(_ name: String, size: CGFloat, color: NSColor) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .bold).applying(.init(paletteColors: [color])))
    }

    /// The ground of a tag: burnished stitched leather, bordered enamel, or manila card.
    static func ground(_ w: CGFloat, _ h: CGFloat, _ hex: UInt32, _ kind: String, inset: CGFloat, stitch: CGFloat, hole: CGFloat? = nil) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        let all = CGRect(x: 0, y: 0, width: w, height: h)
        func round(_ d: CGFloat, _ lw: CGFloat, _ col: NSColor) { let p = NSBezierPath(roundedRect: all.insetBy(dx: d, dy: d), xRadius: inset, yRadius: inset); p.lineWidth = lw; col.setStroke(); p.stroke() }
        switch kind {
        case "enamel":
            NSColor(hex: hex).setFill(); c.fill(all)
            round(inset * 0.95, max(1, stitch * 0.5), NSColor(hex: 0xF6E7C6)); round(inset * 1.45, max(0.5, stitch * 0.2), NSColor(hex: 0xF6E7C6, 0.7))
        case "paper":
            NSColor(hex: 0xD9C294).setFill(); c.fill(all)
            for i in 0..<6 { round(CGFloat(i) * inset * 0.12, inset * 0.35, NSColor(hex: 0x6B4A20, 0.05)) }
            round(inset * 0.95, max(0.7, stitch * 0.3), NSColor(hex: hex, 0.85))
            if let hole { NSColor(hex: hex).setFill(); NSBezierPath(ovalIn: CGRect(x: w / 2 - hole, y: h - hole * 2.05, width: hole * 2, height: hole * 2)).fill() }
        default:
            NSColor(hex: hex).setFill(); c.fill(all)
            for i in 0..<10 { let k = CGFloat(i) / 10 * inset; round(k / 2, inset * 0.5, .black.withAlphaComponent(0.055)) }
            for (dy, col, lw) in [(-stitch * 0.35, NSColor.black.withAlphaComponent(0.6), stitch * 0.6), (0, NSColor(hex: 0xE7C894), stitch * 0.42)] as [(CGFloat, NSColor, CGFloat)] {
                let p = NSBezierPath(roundedRect: all.insetBy(dx: inset, dy: inset).offsetBy(dx: 0, dy: dy), xRadius: inset, yRadius: inset)
                p.lineWidth = lw; p.lineCapStyle = .round; p.setLineDash([stitch * 1.5, stitch * 1.25], count: 2, phase: 0); col.setStroke(); p.stroke()
            }
        }
    }

    /// The front of a room tag: logo, then name and status. `s` is points per tag unit.
    static func tagFront(name: String, title: String, status: RackKeyStatus, leather hex: UInt32, look: RackLook, s: CGFloat, px: CGFloat) -> MTLTexture? {
        let w = CGFloat(RackSize.tagW) * s, h = CGFloat(RackSize.tagH) * s, ink = NSColor(hex: look.ink), sunk = look.tag == "leather"
        return texture(w, h, px: px) { c in
            ground(w, h, hex, look.tag, inset: 4.2 * s, stitch: max(1.5, 1.7 * s), hole: 7 * s)
            let logo = 24 * s, box = CGRect(x: 9.5 * s, y: h * 0.45 - logo / 2, width: logo, height: logo)
            if look.paper, let i = BrandIcons.image(for: name, style: BrandIcons.visibleStyle(for: name, onDark: false)) {
                if BrandIcons.visibleStyle(for: name, onDark: false) == .color { i.draw(in: box) } else { stamp(i, box, ink) }
            } else if let i = BrandIcons.image(for: name, style: .mono) {
                if sunk { stamp(i, box.offsetBy(dx: 0, dy: 0.8), .black.withAlphaComponent(0.55)) }
                stamp(i, box, ink)
            } else { RackType.draw(RackType.set(String(title.prefix(1)).uppercased(), look.font(.label, titleFont), cap: 15 * s, in: box), c, ink, pressed: sunk) }
            let x0 = box.maxX + 4.5 * s, room = w - x0 - 8 * s
            for p in RackType.block(title, look.font(.label, titleFont), cap: 13.6 * s * look.scale, in: CGRect(x: x0, y: 19 * s, width: room, height: 27.5 * s), floor: 12) { RackType.draw(p, c, ink, pressed: sunk) }
            let tint = look.paper ? status.dark : status.tint, z = max(11, 10 * s * look.scale)
            let row = CGRect(x: x0 + z * 0.95, y: 6.2 * s, width: room - z * 1.1, height: 11.6 * s)
            var t = RackType.set(status.short, RackType.small(look.font(.label, "AvenirNext-DemiBold"), "AvenirNext-DemiBold", cap: z * 0.7, height: row.height), cap: z * 0.7, in: row)
            let icon = symbol(status.symbol, size: z * 0.8, color: tint), iw = (icon?.size.width ?? 0) + z * 0.22
            t = t.moved(min(iw / 2 - z * 0.475, x0 + room - t.ink.maxX))
            RackType.draw(t, c, tint, pressed: sunk)
            if let icon { icon.draw(in: CGRect(x: max(x0 - 1, t.ink.minX - iw), y: t.origin.y + t.cap / 2 - icon.size.height / 2, width: icon.size.width, height: icon.size.height)) }
        }
    }

    /// Draws a template image in one color.
    private static func stamp(_ i: NSImage, _ r: CGRect, _ color: NSColor) {
        guard let c = NSGraphicsContext.current?.cgContext, let k = image(r.width, r.height, px: 4, { _ in i.draw(in: CGRect(origin: .zero, size: r.size)) }) else { return }
        c.saveGState(); c.clip(to: r, mask: alpha(k) ?? k); c.setFillColor(color.cgColor); c.fill(r); c.restoreGState()
    }
    /// Turns an image's alpha into a clip mask.
    private static func alpha(_ i: CGImage) -> CGImage? {
        guard let c = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        let r = CGRect(x: 0, y: 0, width: i.width, height: i.height)
        c.setFillColor(gray: 0, alpha: 1); c.fill(r)
        // White where the image is opaque
        guard let white = image(CGFloat(i.width), CGFloat(i.height), px: 1, { k in k.draw(i, in: r); k.setBlendMode(.sourceIn); k.setFillColor(gray: 1, alpha: 1); k.fill(r) }) else { return nil }
        c.draw(white, in: r); return c.makeImage()
    }

    /// Enamel ground plus the official logo, and a shallow relief so its edges catch the lamp.
    static func medal(_ name: String, enamel: UInt32, pixels n: Int) -> Medal {
        let p = Provider.of(name), id = "\(p.service ?? String(p.title.prefix(1)))|\(enamel)|\(n)"
        return RackStore.shared(id) { fire(name, p, enamel, n) }
    }
    private static func fire(_ name: String, _ p: Provider, _ enamel: UInt32, _ n: Int) -> Medal {
        let S = CGFloat(n), logo = S * 0.74, box = CGRect(x: (S - logo) / 2, y: (S - logo) / 2, width: logo, height: logo)
        let ground: NSColor, style: BrandStyle
        if BrandIcons.visibleStyle(for: name, onDark: false) == .color { ground = NSColor(hex: 0xF4EBD8); style = .color }
        else if BrandIcons.visibleStyle(for: name, onDark: true) == .color { ground = NSColor(hex: 0x17130F); style = .color }
        else { ground = NSColor(hex: enamel); style = .mono }
        func mark(_ k: CGContext) {
            if let i = BrandIcons.pixels(for: name, style: style, size: Int(logo.rounded(.up))) { k.draw(i, in: box) }
            else { RackType.draw(RackType.set(String(p.title.prefix(1)).uppercased(), NSFont(name: titleFont, size: 100)!, cap: S * 0.42, in: box, floor: 4), k, .white) }
        }
        let color = texture(S, S, px: 1) { k in
            (BrandIcons.has(name) ? ground : NSColor(hex: enamel)).setFill(); k.fill(CGRect(x: 0, y: 0, width: S, height: S)); mark(k)
        }
        return Medal(color, image(S, S, px: 1) { mark($0) }.flatMap(alpha).flatMap(relief))
    }
    private static func relief(_ g: CGImage) -> MTLTexture? {
        let w = g.width, h = g.height, soft = max(1, w * 3 / 512), steep = 3 * Float(w) / 512     // the same slope at any size
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        c.draw(g, in: CGRect(x: 0, y: 0, width: w, height: h))
        let raw = c.data!.assumingMemoryBound(to: UInt8.self)
        var v = (0..<w * h).map { Float(raw[$0]) / 255 }
        for pass in 0..<4 {     // soften the step into a slope
            var o = v; let d = pass % 2 == 0 ? 1 : w
            for i in soft * d..<(w * h - soft * d) { var t: Float = 0; for k in -soft...soft { t += v[i + k * d] }; o[i] = t / Float(2 * soft + 1) }
            v = o
        }
        var px = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let l = v[y * w + max(0, x - 1)], r = v[y * w + min(w - 1, x + 1)], u = v[max(0, y - 1) * w + x], d = v[min(h - 1, y + 1) * w + x]
            let q = simd_normalize(SIMD3<Float>((l - r) * steep, (d - u) * steep, 1)), i = (y * w + x) * 4
            px[i] = UInt8((q.x * 0.5 + 0.5) * 255); px[i + 1] = UInt8((q.y * 0.5 + 0.5) * 255); px[i + 2] = UInt8((q.z * 0.5 + 0.5) * 255)
        } }
        return px.withUnsafeBytes { RackGPU.upload($0.baseAddress!, w, h, .rgba8Unorm) }
    }

    /// The back of a tag. Its fittings are modeled, its words are live text.
    static func tagBack(_ hex: UInt32, _ kind: String) -> MTLTexture? {
        texture(480, 228, px: 2) { _ in ground(480, 228, hex, kind, inset: 10, stitch: 4) }
    }

    /// Dark enamel letters in brass. See Mats.engraved for how the two are told apart.
    static func plate(_ text: String, font: NSFont, w: CGFloat, h: CGFloat, px: CGFloat, size: CGFloat) -> MTLTexture? {
        texture(w, h, px: px) { c in
            NSColor(hex: 0xD4AB62).setFill(); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
            let ink = NSColor(hex: 0x100802)
            ink.setStroke(); let b = NSBezierPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h).insetBy(dx: h * 0.12, dy: h * 0.12), xRadius: 2, yRadius: 2)
            b.lineWidth = max(0.5, h * 0.028); b.stroke()
            guard !text.isEmpty else { return }
            let font = RackType.small(font, plateFont, cap: size * 0.6, height: h * 0.66)
            RackType.draw(RackType.set(text, font, cap: size * 0.71, in: CGRect(x: h * 0.62, y: h * 0.17, width: w - h * 1.24, height: h * 0.66), floor: 10.5, kern: 0.4), c, ink)
        }
    }

    static func note(_ text: String, font: NSFont, w: CGFloat, h: CGFloat, px: CGFloat, size: CGFloat) -> MTLTexture? {
        texture(w, h, px: px) { c in
            NSColor(hex: 0xF2E7CC).setFill(); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
            let font = RackType.small(font, plateFont, cap: size * 0.71, height: h * 0.36)
            for p in RackType.block(text, font, cap: size * 0.71 / 0.8, in: CGRect(x: 5, y: h * 0.09, width: w - 10, height: h * 0.76), floor: min(11, size)) { RackType.draw(p, c, NSColor(hex: 0x7A1710)) }
        }
    }
}

/// One honest status line per key, shared by the wall, the tag and VoiceOver.
struct RackKeyStatus: Equatable {
    enum Kind { case good, format, refused, plain }
    var kind: Kind, short: String, long: String

    static func of(_ e: KeyEntry, _ info: KeyInfo?) -> RackKeyStatus {
        let p = Provider.of(e.name)
        if let why = p.problem(with: e.value) { return .init(kind: .format, short: "Check format", long: why) }
        switch info?.lastTest {
        case .works(let d): return .init(kind: .good, short: "Works", long: d + ago(info?.testedAt))
        case .rejected(let d): return .init(kind: .refused, short: "Refused", long: d + ago(info?.testedAt))
        case .unknown(let d): return .init(kind: .plain, short: "Not confirmed", long: d)
        case nil: return !p.checksFormat ? .init(kind: .plain, short: "Saved", long: "There's no known format to check")
                                            : .init(kind: .good, short: "Looks right", long: "The format looks right. Not tested yet")
        }
    }
    private static func ago(_ d: Date?) -> String {
        guard let d else { return "" }
        let f = RelativeDateTimeFormatter(); return "\nTested " + f.localizedString(for: d, relativeTo: .now)
    }
    var symbol: String { switch kind { case .good: "checkmark"; case .format: "exclamationmark.triangle.fill"; case .refused: "xmark"; case .plain: "minus" } }
    /// The same colors for printing on card.
    var dark: NSColor { switch kind { case .good: NSColor(hex: 0x24500F); case .format: NSColor(hex: 0x7A3E00); case .refused: NSColor(hex: 0x8A1406); case .plain: NSColor(hex: 0x4A3520) } }
    var tint: NSColor { switch kind { case .good: NSColor(hex: 0xE4F2C4); case .format: NSColor(hex: 0xFFE08A); case .refused: NSColor(hex: 0xFFC2B0); case .plain: NSColor(hex: 0xEBDDC4) } }
}


extension Provider {
    /// True only when there's a firm format to compare with, so "Looks right" always means something.
    var checksFormat: Bool { (!prefixes.isEmpty || pattern != nil) && Provider.known.contains { $0.id == Provider.canonical(id) } }
}
