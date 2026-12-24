import SwiftUI

/// A small monochrome frame buffer: one value from 0 to 1 per dot.
struct Dots {
    let w: Int, h: Int
    private(set) var px: [Float]
    init(_ w: Int, _ h: Int) { self.w = max(1, w); self.h = max(1, h); px = .init(repeating: 0, count: self.w * self.h) }

    subscript(x: Int, y: Int) -> Float {
        get { x >= 0 && y >= 0 && x < w && y < h ? px[y * w + x] : 0 }
        set { if x >= 0 && y >= 0 && x < w && y < h { px[y * w + x] = newValue } }
    }
    mutating func fill(_ x: Int, _ y: Int, _ fw: Int, _ fh: Int, _ v: Float) {
        guard fw > 0, fh > 0 else { return }
        for j in y..<(y + fh) { for i in x..<(x + fw) { self[i, j] = v } }
    }

    mutating func blocks(_ x: Int, _ y: Int, _ n: Int) { for i in 0..<n { fill(x + i * 7, y, 5, 6, 0.42) } }

    static func columns(_ c: Character, mono: Bool) -> [UInt8] {
        let g = Self.glyph(c)
        if mono { return g }
        if c == " " { return [0, 0, 0] }
        let first = g.firstIndex { $0 != 0 } ?? 0, last = g.lastIndex { $0 != 0 } ?? 0
        return Array(g[first...last])
    }
    static func width(_ s: String, mono: Bool = false) -> Int {
        s.reduce(0) { $0 + columns($1, mono: mono).count + 1 } - (s.isEmpty ? 0 : 1)
    }

    mutating func text(_ s: String, _ x0: Int, _ y: Int, mono: Bool = false, _ v: Float = 1) {
        var x = x0
        for c in s {
            let cols = Self.columns(c, mono: mono)
            for i in 0..<cols.count { for j in 0..<8 where cols[i] >> UInt8(j) & 1 == 1 { self[x + i, y + j] = v } }
            x += cols.count + 1
        }
    }

    /// One character at twice the size, with diagonals rounded instead of stepped.
    mutating func large(_ c: Character, _ x: Int, _ y: Int, _ v: Float = 1) {
        let cols = Self.columns(c, mono: true)
        func on(_ i: Int, _ j: Int) -> Bool { i >= 0 && i < 5 && j >= 0 && j < 8 && cols[i] >> UInt8(j) & 1 == 1 }
        for i in 0..<5 { for j in 0..<8 {
            let p = on(i, j), up = on(i, j - 1), rt = on(i + 1, j), lf = on(i - 1, j), dn = on(i, j + 1)
            let q = [lf == up && lf != dn && up != rt ? up : p, up == rt && up != lf && rt != dn ? rt : p,
                     dn == lf && dn != rt && lf != up ? lf : p, rt == dn && rt != up && dn != lf ? dn : p]
            for k in 0..<4 where q[k] { self[x + i * 2 + k % 2, y + j * 2 + k / 2] = v }
        } }
    }

    func image(_ ink: ConsoleTone.Display) -> CGImage {
        func parts(_ c: UInt32) -> [Float] { [16, 8, 0].map { Float(c >> UInt32($0) & 255) } }
        let lo = parts(ink.rest), hi = parts(ink.lit)
        var out = [UInt8](repeating: 255, count: w * h * 4)
        for i in 0..<(w * h) {
            var v = min(1, max(0, px[i]))
            if ink.paper && v > 0.2 { v = 0.36 + 0.64 * v }     // pale gray print is harder to read than dim light
            for k in 0..<3 { out[i * 4 + k] = UInt8(lo[k] + (hi[k] - lo[k]) * v) }
        }
        return cgImage(out, w, h)
    }

    // Five columns per character, lowest bit at the top. Eighth row holds descenders.
    private static func glyph(_ c: Character) -> [UInt8] {
        switch c {
        case "\u{1}": return [0x10, 0x20, 0x10, 0x08, 0x04]
        case "\u{2}": return [0, 0x5F, 0x5F, 0, 0]
        case "\u{3}": return [0x08, 0x08, 0x08, 0x08, 0x08]
        case "\u{4}": return [0x22, 0x14, 0x08, 0x14, 0x22]
        default: break
        }
        guard let a = c.asciiValue, a >= 32, a < 127 else { return [0x02, 0x01, 0x59, 0x09, 0x06] }
        let i = Int(a - 32) * 5
        return Array(font[i..<(i + 5)])
    }
    private static let font: [UInt8] = [
        0,0,0,0,0, 0,0,0x5F,0,0, 0,7,0,7,0, 0x14,0x7F,0x14,0x7F,0x14, 0x24,0x2A,0x7F,0x2A,0x12, 0x23,0x13,0x08,0x64,0x62, 0x36,0x49,0x56,0x20,0x50, 0,0,0x07,0,0,
        0,0x1C,0x22,0x41,0, 0,0x41,0x22,0x1C,0, 0x2A,0x1C,0x7F,0x1C,0x2A, 8,8,0x3E,8,8, 0,0x80,0x60,0,0, 8,8,8,8,8, 0,0x60,0x60,0,0, 0x20,0x10,8,4,2,
        0x3E,0x51,0x49,0x45,0x3E, 0,0x42,0x7F,0x40,0, 0x72,0x49,0x49,0x49,0x46, 0x21,0x41,0x49,0x4D,0x33, 0x18,0x14,0x12,0x7F,0x10, 0x27,0x45,0x45,0x45,0x39, 0x3C,0x4A,0x49,0x49,0x31, 0x41,0x21,0x11,9,7,
        0x36,0x49,0x49,0x49,0x36, 0x46,0x49,0x49,0x29,0x1E, 0,0,0x14,0,0, 0,0x40,0x34,0,0, 0,8,0x14,0x22,0x41, 0x14,0x14,0x14,0x14,0x14, 0,0x41,0x22,0x14,8, 2,1,0x59,9,6,
        0x3E,0x41,0x5D,0x59,0x4E, 0x7C,0x12,0x11,0x12,0x7C, 0x7F,0x49,0x49,0x49,0x36, 0x3E,0x41,0x41,0x41,0x22, 0x7F,0x41,0x41,0x41,0x3E, 0x7F,0x49,0x49,0x49,0x41, 0x7F,9,9,9,1, 0x3E,0x41,0x41,0x51,0x73,
        0x7F,8,8,8,0x7F, 0,0x41,0x7F,0x41,0, 0x20,0x40,0x41,0x3F,1, 0x7F,8,0x14,0x22,0x41, 0x7F,0x40,0x40,0x40,0x40, 0x7F,2,0x1C,2,0x7F, 0x7F,4,8,0x10,0x7F, 0x3E,0x41,0x41,0x41,0x3E,
        0x7F,9,9,9,6, 0x3E,0x41,0x51,0x21,0x5E, 0x7F,9,0x19,0x29,0x46, 0x26,0x49,0x49,0x49,0x32, 1,1,0x7F,1,1, 0x3F,0x40,0x40,0x40,0x3F, 0x1F,0x20,0x40,0x20,0x1F, 0x3F,0x40,0x38,0x40,0x3F,
        0x63,0x14,8,0x14,0x63, 3,4,0x78,4,3, 0x61,0x51,0x49,0x45,0x43, 0,0x7F,0x41,0x41,0, 2,4,8,0x10,0x20, 0,0x41,0x41,0x7F,0, 4,2,1,2,4, 0x40,0x40,0x40,0x40,0x40,
        0,1,2,4,0, 0x20,0x54,0x54,0x54,0x78, 0x7F,0x48,0x44,0x44,0x38, 0x38,0x44,0x44,0x44,0x28, 0x38,0x44,0x44,0x48,0x7F, 0x38,0x54,0x54,0x54,0x18, 8,0x7E,9,1,2, 0x18,0xA4,0xA4,0xA4,0x7C,
        0x7F,8,4,4,0x78, 0,0x44,0x7D,0x40,0, 0x40,0x80,0x84,0x7D,0, 0x7F,0x10,0x28,0x44,0, 0,1,0x3F,0x40,0x40, 0x7C,4,0x78,4,0x78, 0x7C,8,4,4,0x78, 0x38,0x44,0x44,0x44,0x38,
        0xFC,0x24,0x24,0x24,0x18, 0x18,0x24,0x24,0x24,0xFC, 0x7C,8,4,4,8, 0x48,0x54,0x54,0x54,0x24, 4,0x3F,0x44,0x40,0x20, 0x3C,0x40,0x40,0x20,0x7C, 0x1C,0x20,0x40,0x20,0x1C, 0x3C,0x40,0x30,0x40,0x3C,
        0x44,0x28,0x10,0x28,0x44, 0x1C,0xA0,0xA0,0xA0,0x7C, 0x44,0x64,0x54,0x4C,0x44, 0,8,0x36,0x41,0, 0,0,0x7F,0,0, 0,0x41,0x36,8,0, 4,2,4,8,4,
    ]
}

/// What the display has to say. The value is only here while the key is shown.
struct ConsoleReadout: Equatable {
    var name = "", title = "", status = "", age = ""
    var icon: Character = "\u{3}"
    var value: String?
    var toast: String?
    var count = 0
    var total = 20          // seconds a key stays shown
}

@MainActor enum Screen {
    /// `wake` and `decode` run 0 to 1. `left` is the seconds until the key hides itself.
    static func draw(_ r: ConsoleReadout, _ w: Int, _ h: Int, _ tone: ConsoleTone, wake: Double, decode: Double, left: Int) -> Dots {
        var d = Dots(w, h)
        let type = DotType(tone: tone), x = 5, room = w - 10
        var footer = 0, header = 0
        if r.name.isEmpty {
            let y = type.title(&d, r.count == 0 ? "No keys yet" : "Ready", room) + 8
            for (i, l) in type.wrap("Add a key to print its first cartridge.", room).enumerated() { type.draw(&d, l, x, y + i * 10, 0.75) }
        } else if let value = r.value { header = shown(&d, type, r, value, decode, left) - 2 }
        else {
            // The logo stands beside the name; on a small display only the title makes room for it.
            let big = h >= 90, art = logo(r.name, big ? 46 : 27, tone.display.paper), side = room - (art.map { $0.w + 8 } ?? 0)
            if let art { for j in 0..<art.h { for i in 0..<art.w { d[w - 5 - art.w + i, 4 + j] = art[i, j] } } }
            let status = Array(type.wrap(r.status, room - 9).prefix(2)), rule = h - 16 - status.count * 10
            footer = h - rule
            var y = max(heading(&d, type, r, side, !big && status.count > 1 ? [2, 1.5] : [3, 2.5, 2, 1.5], full: room, clear: (art?.h ?? 0) + 6), big ? 0 : status.count > 1 ? 32 : 41) + (big ? 5 : 1)
            // The value, as blocks. Always the same number, so it says nothing about the key.
            let n = (big ? side : room) / 7
            for row in 0..<2 where y + 7 <= rule { d.blocks(x, y, row == 0 ? n : n * 2 / 3); y += 8 }
            d.fill(x, rule, room, 1, 0.25)
            d.text(String(r.icon), x, rule + 5)
            for (i, l) in status.enumerated() { type.draw(&d, l, x + 9, rule + 5 + i * 10) }
            type.draw(&d, type.fit(r.age, room - 9, .label), x + 9, h - 10, 0.68)
        }
        if let t = r.toast {
            // Takes over the status lines. While a key is shown it never covers the key itself.
            let lines = type.wrap(t, room), over = r.value != nil && lines.count > 1
            let band = max(lines.count * 10 + 4, r.value == nil ? footer : over ? header : 0), top = over ? 0 : h - band
            d.fill(0, top, w, band, 0.94)
            for (i, l) in lines.enumerated() { type.draw(&d, l, x, top + (band - lines.count * 10 + 3) / 2 + i * 10, -0.12) }
        }
        if wake < 1 {
            let edge = Int(wake * Double(h + 6))
            for y in 0..<h { for i in 0..<w {
                if y > edge { d[i, y] = 0 } else if y > edge - 3 { d[i, y] = max(d[i, y], 0.55) }
            } }
        }
        return d
    }

    private static func heading(_ d: inout Dots, _ type: DotType, _ r: ConsoleReadout, _ side: Int, _ sizes: [CGFloat], full: Int, clear: Int = 0) -> Int {
        var y = type.title(&d, r.title, side, sizes) + (d.h >= 90 ? 5 : 4)
        if type.width(r.name, .code) > side { y = max(y, clear) }      // too wide to stand beside the logo
        type.draw(&d, type.fit(r.name, full, .code), 5, y, 0.72, .code)
        return y + 9
    }

    /// How a shown key is laid out: characters in groups of four, alternately bright and
    /// softer, so a long key can be followed and compared. Short keys get double-size type.
    private struct Spread {
        let size: Int, per: Int, gap: Int, line: Int, count: Int, cell: Int
        init(_ size: Int, _ line: Int, _ count: Int, _ room: Int, _ cell: Int) {
            self.size = size; self.line = line; self.count = count; self.cell = cell
            let groups = max(1, (room + 2) / (4 * cell + 2))
            per = groups * 4; gap = groups > 1 ? min(3 * size, (room - per * cell + size) / (groups - 1)) : 0
        }
        var rows: Int { (count + per - 1) / per }
        var height: Int { rows * line }
        func spot(_ i: Int) -> (x: Int, y: Int) { let c = i % per; return (c * cell + c / 4 * gap, i / per * line) }
    }

    /// Returns the row where the key starts.
    private static func shown(_ d: inout Dots, _ type: DotType, _ r: ConsoleReadout, _ value: String, _ decode: Double, _ left: Int) -> Int {
        let chars = Array(value), room = d.w - 10, foot = 13, one = type.cell(1)
        var probe = Dots(d.w, d.h)
        let full = heading(&probe, type, r, room, [2.5, 2, 1.5], full: room) + 5, slim = 17
        let options = [Spread(2, 19, chars.count, room, type.cell(2))] + [11, 10, 9].map { Spread(1, $0, chars.count, room, one) }
        let pick = options.first { $0.height <= d.h - slim - foot }
        let spread = pick ?? options[3], top = pick != nil && spread.height <= d.h - full - foot ? full : slim
        if top == full { d = probe } else { type.draw(&d, type.fit(r.name, room, .code), 5, 5, 0.72, .code) }
        // A key too long for the glass turns its pages while it's shown.
        let fits = max(1, (d.h - top - foot) / spread.line) * spread.per, pages = pick == nil ? (chars.count + fits - 1) / fits : 1
        let page = max(0, r.total - left) / max(2, r.total / pages) % pages, first = page * fits, visible = min(fits, chars.count - first)
        let done = Int(decode * Double(visible + 8))
        for i in 0..<visible {
            let at = spread.spot(i), x = 5 + at.x, y = top + at.y
            let real = i < done - 8 || decode >= 1, level: Float = (i % spread.per / 4) % 2 == 0 ? 1 : 0.68
            if real || i < done { type.character(&d, real ? chars[first + i] : "#%&=+*<>/\\".randomElement()!, x, y, spread.size, level) }
            else { d.fill(x, y, 5 * spread.size, 6 * spread.size, 0.42) }
        }
        let note = pages > 1 ? "Part \(page + 1) of \(pages), " : "", tw = type.width(note + "hides in \(r.total) s", .label)
        type.draw(&d, type.fit(note + (note.isEmpty ? "Hides" : "hides") + " in \(left) s", room, .label), 5, d.h - 10, 0.68)
        let x0 = 5 + tw + 6, cell = (d.w - 5 - x0) / 20
        if cell > 1 { for i in 0..<20 { d.fill(x0 + i * cell, d.h - 9, cell - 1, 5, i * r.total < left * 20 ? 0.85 : 0.16) } }
        return top
    }

    private static var logos: [String: Dots] = [:]
    /// The service's logo as a halftone: its shape in dots, its colors as dot density.
    private static func logo(_ name: String, _ n: Int, _ paper: Bool) -> Dots? {
        let key = "\(name) \(n) \(paper)"
        if let hit = logos[key] { return hit }
        let k = 4, big = n * k
        guard let img = BrandIcons.pixels(for: name, style: .color, size: big) else { return nil }
        var raw = [UInt8](repeating: 0, count: big * big * 4)
        guard let c = CGContext(data: &raw, width: big, height: big, bitsPerComponent: 8, bytesPerRow: big * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(img, in: CGRect(x: 0, y: 0, width: big, height: big))
        var ink = [Float](repeating: 0, count: n * n), tone = ink
        for y in 0..<n { for x in 0..<n {
            var a: Float = 0, l: Float = 0
            for j in 0..<k { for i in 0..<k {
                let p = ((y * k + j) * big + x * k + i) * 4
                a += Float(raw[p + 3]); l += 0.30 * Float(raw[p]) + 0.59 * Float(raw[p + 1]) + 0.11 * Float(raw[p + 2])
            } }
            ink[y * n + x] = a / Float(255 * k * k); tone[y * n + x] = a > 0 ? l / a : 0
        } }
        let solid = (0..<n * n).filter { ink[$0] > 0.9 }.map { tone[$0] }.sorted()
        let lo = solid.isEmpty ? 0 : solid[solid.count / 50], hi = solid.isEmpty ? 1 : solid[solid.count - 1 - solid.count / 50]
        let bayer: [Float] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
        var d = Dots(n, n)
        for y in 0..<n { for x in 0..<n where ink[y * n + x] > 0.42 {
            // One-color logos are solid. Otherwise the darkest part still keeps nearly half its dots.
            let part = min(1, max(0, (tone[y * n + x] - lo) / (hi - lo))), t = hi - lo < 0.12 ? 1 : 0.45 + 0.6 * (paper ? 1 - part : part)
            if n < 36 { d[x, y] = t > 0.72 ? 1 : 0.4; continue }     // too few dots for a halftone
            d[x, y] = t > (bayer[(y % 4) * 4 + x % 4] + 0.5) / 16 ? 1 : 0.2
        } }
        if logos.count > 200 { logos.removeAll() }
        logos[key] = d
        return d
    }
}

/// Amber dot matrix behind dark glass.
struct DotDisplay: View {
    let readout: ConsoleReadout
    var small = false
    @Environment(\.displayScale) private var scale
    @Environment(\.tone) private var tone
    @State private var wake = 1.0
    @State private var decode = 1.0
    @State private var left = 20

    var body: some View {
        GeometryReader { geo in
            let pad: CGFloat = small ? 9 : 12
            // Larger text means larger dots, where there's room for them.
            let per = max(2, Int((2 * scale * (small ? 1 : max(1, tone.scale))).rounded())), pitch = CGFloat(per) / scale
            let cols = max(40, Int((geo.size.width - pad * 2) / pitch)), rows = max(40, Int((geo.size.height - pad * 2) / pitch))
            let img = Screen.draw(readout, cols, rows, tone, wake: wake, decode: decode, left: left).image(tone.display)
            let size = CGSize(width: CGFloat(cols) * pitch, height: CGFloat(rows) * pitch)
            let glass = RoundedRectangle(cornerRadius: small ? 11 : 14, style: .continuous)
            ZStack {
                Recess(shape: glass, color: Color(hex: tone.display.glass), depth: 6)
                Image(decorative: img, scale: 1).interpolation(.none).resizable().frame(width: size.width, height: size.height)
                    .overlay(Image(decorative: DotMask.image(cols, rows, per, tone.display.glass), scale: scale).interpolation(.none))
                    .overlay(Image(decorative: img, scale: 1).interpolation(.low).resizable().blur(radius: 3.5).opacity(tone.display.paper ? 0 : readout.toast == nil ? 0.42 : 0.16).blendMode(.plusLighter))
                // The same light as everything else, reflected in the glass.
                glass.fill(LinearGradient(stops: [.init(color: .white.opacity(0.13), location: 0), .init(color: .white.opacity(0.045), location: 0.30), .init(color: .clear, location: 0.302)],
                                          startPoint: .topLeading, endPoint: .init(x: 0.85, y: 1.35)))
                glass.strokeBorder(LinearGradient(colors: [.black.opacity(0.6), .white.opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            }
            .allowsHitTesting(false)
            .transaction { $0.animation = nil }     // dots switch, they don't fade
        }
        .task(id: readout.name) { await run(0.32) { wake = $0 } }
        .task(id: readout.value == nil) {
            guard readout.value != nil else { decode = 1; return }
            let start = Date.now
            left = readout.total
            await run(0.38) { decode = $0 }
            while !Task.isCancelled && left > 0 {
                try? await Task.sleep(for: .milliseconds(500))
                left = max(0, readout.total - Int(Date.now.timeIntervalSince(start)))
            }
        }
    }

    private func run(_ length: Double, _ step: (Double) -> Void) async {
        guard !tone.still else { step(1); return }
        let start = Date.now
        while !Task.isCancelled {
            let t = Date.now.timeIntervalSince(start) / (length * tone.pace)
            step(min(1, t))
            if t >= 1 { return }
            try? await Task.sleep(for: .milliseconds(33))
        }
        step(1)
    }
}

/// Opaque sheet with a round hole over every dot.
@MainActor private enum DotMask {
    private static var cache: (key: [Int], image: CGImage)?
    static func image(_ cols: Int, _ rows: Int, _ per: Int, _ glass: UInt32) -> CGImage {
        let key = [cols, rows, per, Int(glass)]
        if let c = cache, c.key == key { return c.image }
        var tile = [UInt8](repeating: 0, count: per * per)
        let c = Double(per) / 2, r = Double(per) * 0.46
        for y in 0..<per { for x in 0..<per {
            let d = hypot(Double(x) + 0.5 - c, Double(y) + 0.5 - c)
            tile[y * per + x] = UInt8(max(0, min(1, d - r + 0.5)) * 255)
        } }
        let w = cols * per, h = rows * per
        var px = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let a = tile[(y % per) * per + x % per], i = (y * w + x) * 4, f = Double(a) / 255
            px[i] = UInt8(Double(glass >> 16 & 255) * f); px[i + 1] = UInt8(Double(glass >> 8 & 255) * f); px[i + 2] = UInt8(Double(glass & 255) * f); px[i + 3] = a
        } }
        let img = cgImage(px, w, h)
        cache = (key, img)
        return img
    }
}
