// Draws the app icon: a fanned deck of holographic cards, the front one with a key cut into it.
// Usage: icon <folder.iconset>
import AppKit
import SwiftUI

let out = CommandLine.arguments[1]
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func c(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
}
func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath { RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: r).cgPath }

/// Everything is laid out on a 1024 grid. Small sizes get fewer, bigger, plainer shapes.
func draw(_ g: CGContext, _ px: Int) {
    let dot = px == 16, tiny = px <= 32, small = px <= 64
    g.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    let body = tiny ? CGRect(x: 64, y: 64, width: 896, height: 896) : CGRect(x: 100, y: 100, width: 824, height: 824)
    let tile = rounded(body, body.width * 0.225)

    if !tiny {
        g.saveGState()
        g.setShadow(offset: CGSize(width: 0, height: -12 * CGFloat(px) / 1024), blur: 28 * CGFloat(px) / 1024, color: c(0, 0.45))
        g.addPath(tile); g.setFillColor(c(0x0C0E16)); g.fillPath()
        g.restoreGState()
    }

    g.saveGState()
    g.addPath(tile); g.clip()
    g.drawLinearGradient(gradient([(0, c(0x2B2F52)), (0.55, c(0x141729)), (1, c(0x090A12))]), start: CGPoint(x: 512, y: body.maxY), end: CGPoint(x: 512, y: body.minY), options: [])
    for (x, y, r, col) in [(250.0, 640.0, 430.0, UInt32(0xFF7A59)), (790, 660, 440, 0x3E7BFF), (512, 860, 380, 0xB46BFF)] {
        g.drawRadialGradient(gradient([(0, c(col, 0.42)), (1, c(col, 0))]), startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
    }

    let size = tiny ? CGSize(width: 400, height: 580) : CGSize(width: 336, height: 484)
    let pivot = CGPoint(x: 512, y: tiny ? 150 : 186)
    let radius: CGFloat = tiny ? 76 : 58
    func card(_ degrees: CGFloat, _ lift: CGFloat, _ size: CGSize, _ paint: (CGRect) -> Void) {
        let r = CGRect(x: -size.width / 2, y: 50 + lift, width: size.width, height: size.height)
        g.saveGState()
        g.translateBy(x: pivot.x, y: pivot.y); g.rotate(by: degrees * .pi / 180)
        g.saveGState()
        g.setShadow(offset: CGSize(width: 0, height: -10 * CGFloat(px) / 1024), blur: (tiny ? 50 : 34) * CGFloat(px) / 1024, color: c(0x05060C, 0.6))
        g.addPath(rounded(r, radius)); g.setFillColor(c(0x10121C)); g.fillPath()
        g.restoreGState()
        g.saveGState(); g.addPath(rounded(r, radius)); g.clip(); paint(r); g.restoreGState()
        if !small {     // light caught on the edge
            g.addPath(rounded(r.insetBy(dx: 2.5, dy: 2.5), radius - 2.5)); g.setLineWidth(5); g.replacePathWithStrokedPath(); g.clip()
            g.drawLinearGradient(gradient([(0, c(0xFFFFFF, 0.85)), (0.45, c(0xFFFFFF, 0.12)), (1, c(0xFFFFFF, 0.4))]), start: CGPoint(x: r.minX, y: r.maxY), end: CGPoint(x: r.maxX, y: r.minY), options: [])
        }
        g.restoreGState()
    }
    func plain(_ a: UInt32, _ b: UInt32) -> (CGRect) -> Void {
        { r in
            g.drawLinearGradient(gradient([(0, c(a)), (1, c(b))]), start: CGPoint(x: r.minX, y: r.maxY), end: CGPoint(x: r.maxX, y: r.minY), options: [])
            if !small {
                g.setBlendMode(.softLight)
                g.drawLinearGradient(gradient([(0.05, c(0xFFFFFF, 0)), (0.22, c(0xFFFFFF, 0.75)), (0.3, c(0xFFFFFF, 0.1)), (0.42, c(0xFFFFFF, 0.5)), (0.6, c(0xFFFFFF, 0))]), start: CGPoint(x: r.minX, y: r.maxY), end: CGPoint(x: r.maxX, y: r.minY), options: [])
            }
        }
    }

    if tiny {
        card(dot ? 29 : 25, 0, size, plain(0xFFB45E, 0xF0503C)); card(dot ? -29 : -25, 0, size, plain(0x5FD0FF, 0x3355E8))
    } else {
        card(28.5, 0, size, plain(0xFFC35C, 0xF07A2E)); card(-28.5, 0, size, plain(0x55E3C0, 0x1590A8))
        card(14.5, 18, size, plain(0xFF8F70, 0xD9386E)); card(-14.5, 18, size, plain(0x74B6FF, 0x3B4FE3))
    }
    card(0, dot ? -8 : tiny ? 10 : 34, dot ? CGSize(width: 512, height: 640) : size) { r in
        // Foil: pale color turning around the card, with bands of light across it.
        turn(around: CGPoint(x: r.midX + 20, y: r.midY - 40), reach: 700, from: 0.6, [0x9FE8FF, 0xB3B6FF, 0xF3A8F0, 0xFFC0B0, 0xFFF0B8, 0xB4F5D8])
        if !small {
            for (at, w, a) in [(0.2, 0.09, 0.65), (0.36, 0.04, 0.45), (0.74, 0.12, 0.5)] as [(CGFloat, CGFloat, CGFloat)] {
                g.drawLinearGradient(gradient([(at - w, c(0xFFFFFF, 0)), (at, c(0xFFFFFF, a)), (at + w, c(0xFFFFFF, 0))]), start: CGPoint(x: r.minX, y: r.maxY), end: CGPoint(x: r.maxX, y: r.minY), options: [])
            }
        }
        if dot { pixelKey(r) } else { key(at: CGPoint(x: r.midX, y: r.midY), scale: tiny ? 1.45 : 1.06) }
    }
    g.restoreGState()

    if !small {     // rim light on the tile
        g.saveGState()
        g.addPath(rounded(body.insetBy(dx: 2, dy: 2), body.width * 0.225 - 2)); g.setLineWidth(4); g.replacePathWithStrokedPath(); g.clip()
        g.drawLinearGradient(gradient([(0, c(0xFFFFFF, 0.42)), (0.4, c(0xFFFFFF, 0.05)), (1, c(0xFFFFFF, 0.1))]), start: CGPoint(x: 512, y: body.maxY), end: CGPoint(x: 512, y: body.minY), options: [])
        g.restoreGState()
    }

    /// At 16 pixels the key is placed on whole pixels, 64 units each, so it stays crisp.
    func pixelKey(_ r: CGRect) {
        g.setFillColor(c(0x14132B))
        for (x, y, w, h) in [(3, 8, 2, 1), (3, 5, 2, 1), (2, 6, 1, 2), (5, 6, 1, 2), (3, 1, 2, 4), (5, 1, 1, 1), (5, 3, 1, 1)] {
            g.fill(CGRect(x: r.minX + CGFloat(x) * 64, y: r.minY + CGFloat(y) * 64, width: CGFloat(w) * 64, height: CGFloat(h) * 64))
        }
        g.setFillColor(c(0x14132B, 0.5))     // softened corners of the bow
        for (x, y) in [(2, 8), (5, 8), (2, 5), (5, 5)] { g.fill(CGRect(x: r.minX + CGFloat(x) * 64, y: r.minY + CGFloat(y) * 64, width: 64, height: 64)) }
    }

    /// Colors blended around a point.
    func turn(around p: CGPoint, reach: CGFloat, from start: CGFloat, _ colors: [UInt32]) {
        let n = 360
        for i in 0..<n {
            let f = CGFloat(i) / CGFloat(n) * CGFloat(colors.count), a = colors[Int(f)], b = colors[(Int(f) + 1) % colors.count], t = f - floor(f)
            func mix(_ s: UInt32) -> CGFloat { (CGFloat(a >> s & 255) * (1 - t) + CGFloat(b >> s & 255) * t) / 255 }
            let from = start + CGFloat(i) * 2 * .pi / CGFloat(n), to = from + 2.6 * 2 * .pi / CGFloat(n)     // overlap hides the seams
            g.setFillColor(CGColor(srgbRed: mix(16), green: mix(8), blue: mix(0), alpha: 1))
            g.move(to: p); g.addLine(to: CGPoint(x: p.x + cos(from) * reach, y: p.y + sin(from) * reach)); g.addLine(to: CGPoint(x: p.x + cos(to) * reach, y: p.y + sin(to) * reach)); g.fillPath()
        }
    }

    func key(at p: CGPoint, scale: CGFloat) {
        let k = CGMutablePath()
        k.addEllipse(in: CGRect(x: -82, y: 10, width: 164, height: 164))
        let shaft = CGMutablePath()
        shaft.addRoundedRect(in: CGRect(x: -23, y: -176, width: 46, height: 210), cornerWidth: 16, cornerHeight: 16)
        let teeth = CGMutablePath()
        teeth.addRoundedRect(in: CGRect(x: -10, y: -170, width: 84, height: 42), cornerWidth: 12, cornerHeight: 12)
        teeth.addRoundedRect(in: CGRect(x: -10, y: -102, width: 64, height: 42), cornerWidth: 12, cornerHeight: 12)
        let hole = CGPath(ellipseIn: CGRect(x: -34, y: 58, width: 68, height: 68), transform: nil)
        let shape = k.union(shaft).union(teeth).subtracting(hole)
        g.saveGState()
        g.translateBy(x: p.x - 6 * scale, y: p.y); g.scaleBy(x: scale, y: scale)
        if !small {     // a bright lower lip makes it read as cut into the card
            g.saveGState(); g.translateBy(x: 0, y: -5); g.addPath(shape); g.setFillColor(c(0xFFFFFF, 0.8)); g.fillPath(); g.restoreGState()
        }
        g.addPath(shape); g.clip()
        g.drawLinearGradient(gradient([(0, c(0x0B0D18)), (1, c(0x2D2A5E))]), start: CGPoint(x: 0, y: 174), end: CGPoint(x: 0, y: -176), options: [])
        g.restoreGState()
    }
}

for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    let g = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    g.setAllowsAntialiasing(true); g.interpolationQuality = .high
    draw(g, px)
    let png = NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!
    try! png.write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png"))
}
