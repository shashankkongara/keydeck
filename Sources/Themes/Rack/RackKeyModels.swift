import AppKit
import SceneKit

/// What makes one service's key its own: bow, metal, enamel and leather.
struct RackKeyStyle: Equatable {
    enum Bow: Int { case sunburst, star, lens, rosette, branch, plane, bars, trefoil, heart, crown, wheel, quatrefoil, oval }
    var bow: Bow
    var metal: UInt32, rough: CGFloat
    var enamel: UInt32
    var leather: UInt32

    /// Bow and metal belong to the service. Enamel and leather come from its own colors.
    static func of(_ name: String) -> RackKeyStyle {
        let p = Provider.of(name), id = p.service ?? name
        func make(_ b: Bow, _ metal: UInt32, _ rough: CGFloat = 0.25, _ enamel: UInt32, _ leather: UInt32) -> RackKeyStyle { .init(bow: b, metal: metal, rough: rough, enamel: enamel, leather: leather) }
        switch id {
        case "claude": return make(.sunburst, 0xF0A585, 0.27, 0xCF4A2A, 0x7C2C17)
        case "gemini": return make(.star, 0x9FB4E6, 0.24, 0x2450E0, 0x1C3277)
        case "instagram": return make(.lens, 0xF7BBA4, 0.25, 0xD42468, 0x8A1B45)
        case "openai": return make(.rosette, 0xE6BC6A, 0.28, 0x0C7F5B, 0x0F4635)
        case "github": return make(.branch, 0x969BA8, 0.30, 0x2B2F38, 0x24272E)
        case "telegram": return make(.plane, name.hasSuffix("HASH") ? 0xE3C68C : 0xD6D6D2, 0.22, 0x1893D6, 0x11557C)
        case "stripe": return make(.bars, 0xEDEBE6, 0.19, 0x5644E0, 0x3A2A86)
        default:
            let h = seed(id), metals: [UInt32] = [0xE6BC6A, 0xD6D6D2, 0xF0A585, 0xE3C68C, 0x969BA8, 0xF7BBA4]
            let c = NSColor(p.colors[1]).usingColorSpace(.sRGB) ?? .brown
            return make(Bow(rawValue: Int(h % 13)) ?? .oval, metals[Int(h >> 9) % metals.count], 0.25, hex(c, light: 0.16), hex(c, light: 0.045))
        }
    }
    /// Enamel is glossier and stronger than leather, but still dark enough for cream lettering.
    static func bright(_ h: UInt32) -> UInt32 { hex(NSColor(hex: h), light: 0.085) }
    /// The same hue, dark enough for gold lettering to stand out.
    private static func hex(_ c: NSColor, light: CGFloat) -> UInt32 {
        func lin(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        func enc(_ v: CGFloat) -> UInt32 { UInt32(max(0, min(255, (v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055) * 255))) }
        let r = lin(c.redComponent), g = lin(c.greenComponent), b = lin(c.blueComponent), y = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let k = y > light ? light / y : 1, lift: CGFloat = 0.012
        return enc(r * k + lift) << 16 | enc(g * k + lift) << 8 | enc(b * k + lift)
    }
    /// The same key in the metal the user chose for all of them.
    static func of(_ name: String, metal: String) -> RackKeyStyle {
        var s = name.isEmpty ? blank : of(name)
        switch metal { case "brass": s.metal = 0xE6BC6A; s.rough = 0.25; case "silver": s.metal = 0xEDEBE6; s.rough = 0.2; case "iron": s.metal = 0x6A625C; s.rough = 0.46; default: break }
        return s
    }
    static let blank = RackKeyStyle(bow: .oval, metal: 0xC9C5BC, rough: 0.34, enamel: 0x8B8478, leather: 0x4A3A2C)
    /// Stable across launches. Only ever fed a key's name.
    static func seed(_ s: String) -> UInt32 { s.utf8.reduce(2166136261) { ($0 ^ UInt32($1)) &* 16777619 } }
}

extension NSColor {
    convenience init(hex: UInt32, _ a: CGFloat = 1) {
        self.init(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
    }
}

enum Mats {
    static func pbr(_ c: Any?, metal: CGFloat, rough: CGFloat) -> SCNMaterial {
        let m = SCNMaterial(); m.lightingModel = .physicallyBased
        m.diffuse.contents = c; m.metalness.contents = metal; m.roughness.contents = rough
        return m
    }
    /// Handled metal: polish varies, faint scratches, and tarnish that gathers in patches.
    static let handled: [SCNShaderModifierEntryPoint: String] = [
        .geometry: "#pragma varyings\nfloat3 op;\n#pragma body\nout.op = _geometry.position.xyz;",
        .surface: """
        float wh(float3 p){ p=fract(p*.3183099+.1); p*=17.; return fract(p.x*p.y*p.z*(p.x+p.y+p.z)); }
        float wn(float3 x){ float3 i=floor(x),f=fract(x); f=f*f*(3-2*f);
          return mix(mix(mix(wh(i),wh(i+float3(1,0,0)),f.x),mix(wh(i+float3(0,1,0)),wh(i+float3(1,1,0)),f.x),f.y),
                     mix(mix(wh(i+float3(0,0,1)),wh(i+float3(1,0,1)),f.x),mix(wh(i+float3(0,1,1)),wh(i+float3(1,1,1)),f.x),f.y),f.z); }
        #pragma body
        float3 q = in.op;
        float big = wn(q*.16+3.)*.6 + wn(q*.42)*.4;
        float fine = wn(q*float3(2.6,1.1,2.6));
        float hair = wn(float3(q.x*7.+q.y*3.,q.y*.5-q.x*.3,q.z*3.));
        _surface.roughness = clamp(_surface.roughness + (big-.5)*.24 + (fine-.5)*.10 + smoothstep(.80,.95,hair)*.12, .08, 1.);
        _surface.diffuse.rgb *= mix(float3(.62,.55,.50), float3(1.), smoothstep(.10,.42,big));
        """]
    static func metal(_ hex: UInt32, _ rough: CGFloat) -> SCNMaterial {
        RackStore.shared("metal \(hex) \(rough)") { let m = pbr(NSColor(hex: hex), metal: 1, rough: rough); m.shaderModifiers = handled; return m }
    }
    /// How much of the room's own light reaches a surface. Low on the wall, so the lamp makes the picture.
    /// The amount is a uniform, so every surface shares one compiled shader.
    static func shade(_ m: SCNMaterial, _ k: Double) {
        m.shaderModifiers = shading; m.setValue(NSNumber(value: k), forKey: "shade")
    }
    /// Brass with dark letters needs only the one picture: ink is told from metal by how dark it is. `lit` brightens a chosen key's plate.
    static func engraved(_ m: SCNMaterial) { m.shaderModifiers = engraving; m.setValue(NSNumber(value: 0.0), forKey: "lit") }
    private static let engraving: [SCNShaderModifierEntryPoint: String] = [.surface: """
        #pragma arguments
        float lit;
        #pragma body
        float3 c = _surface.diffuse.rgb;
        _surface.metalness = .62 * smoothstep(.03, .32, dot(c, float3(.30, .59, .11)));
        _surface.emission.rgb = c * lit;
        """]
    private static let shading: [SCNShaderModifierEntryPoint: String] = [.surface: "#pragma arguments\nfloat shade;\n#pragma body\n_surface.ambientOcclusion = shade;"]
    /// Clean, evenly finished metal for the fittings people read and press.
    static func satin(_ hex: UInt32, _ rough: CGFloat) -> SCNMaterial { pbr(NSColor(hex: hex), metal: 1, rough: rough) }
    static func enamel(_ hex: UInt32) -> SCNMaterial {
        RackStore.shared("enamel \(hex)") {
            let m = pbr(NSColor(hex: hex), metal: 0, rough: 0.32)
            m.clearCoat.contents = 1.0; m.clearCoatRoughness.contents = 0.06
            return m
        }
    }
    static let brass = metal(0xD9AE62, 0.32)
    static func textured(_ t: (MTLTexture, MTLTexture)?, fallback: UInt32, rough: CGFloat, bump: CGFloat) -> SCNMaterial {
        let m = pbr(t?.0 ?? NSColor(hex: fallback) as Any, metal: 0, rough: rough)
        if let t { m.normal.contents = t.1; m.normal.intensity = bump }
        for q in [m.diffuse, m.normal] { q.wrapS = .repeat; q.wrapT = .repeat; q.mipFilter = .linear; q.maxAnisotropy = 8 }
        return m
    }
}

/// Key space: the hook wire is at the origin, the key hangs down to about y = -172.
enum KeyModel {
    static let neck: Float = -70, tip: Float = -172, bowY: Float = -36

    /// A key is a body shared by every key with the same bow, its own teeth, and a medallion.
    struct Parts { let body: SCNGeometry, extras: [SCNNode] }

    /// `fine` is for a key held up close. It's built when needed and not kept.
    static func parts(name: String, style: RackKeyStyle, pixels: Int, fine: Bool = false) -> Parts {
        func cut() -> SCNGeometry {
            var m = Mesh(groups: 2); m.detail = fine ? 1 : 0.5
            m.tube(Shape2.circle(6.3, V2(0, -4.2)).lifted(), closed: true, r: 1.75)
            bow(&m, style.bow); shaft(&m)
            return m.geometry([])
        }
        let body = (fine ? cut() : RackStore.shape("bow \(style.bow)", cut)).copy() as! SCNGeometry, metal = Mats.metal(style.metal, style.rough)
        body.materials = [metal, Mats.enamel(style.enamel)]
        var t = Mesh(); t.detail = fine ? 1 : 0.5; bit(&t, RackKeyStyle.seed(name))
        let teeth = SCNNode(geometry: t.geometry([metal]))
        return Parts(body: body, extras: name.isEmpty ? [teeth] : [teeth, medallion(name: name, style: style, pixels: pixels)])
    }

    private static func shaft(_ m: inout Mesh) {
        // Bottom to top: rounded tip, long barrel, two turned beads, then the collar under the bow.
        let raw: [V2] = [V2(0.01, -172), V2(2.6, -172), V2(3.7, -169), V2(3.7, -141), V2(4.9, -140.4), V2(5.1, -138.6), V2(3.8, -137.6), V2(3.5, -136.4),
                         V2(3.4, -85), V2(4.4, -84), V2(4.4, -82), V2(3.6, -81), V2(3.6, -76), V2(5.4, -74.6), V2(6.6, -72), V2(5.4, -69.6), V2(4.0, -68.6),
                         V2(4.2, -67.6), V2(6.9, -66.2), V2(7.2, -64.2), V2(5.2, -62.8), V2(3.6, -61.5), V2(3.2, -58)]
        m.g = 0; m.lathe(Shape2.rounded(raw, 0.9, closed: false, n: m.detail < 1 ? 2 : 5))
    }

    private static func bit(_ m: inout Mesh, _ seed: UInt32) {
        var s = seed | 1
        func next() -> Float { s ^= s << 13; s ^= s >> 17; s ^= s << 5; return Float(s % 1000) / 1000 }
        let top: Float = -143, h: Float = 24, rows = 5, step = h / Float(rows)
        m.slab(Shape2.roundRect(11, h, 0.8, n: 3), at: V3(6.4, top - h / 2, 0), thick: 4.4, bevel: 0.55)
        var last: Float = -1
        for i in 0..<rows {
            var len = 7 + (next() * 4).rounded(.down) * 3.4
            if len == last { len = len > 12 ? len - 6.8 : len + 6.8 }
            last = len
            m.slab(Shape2.roundRect(len + 4, step - (i % 2 == 0 ? 0.7 : 1.5), 0.6, n: 3), at: V3(9 + (len + 4) / 2 - 2, top - step * (Float(i) + 0.5), 0), thick: 4.4, bevel: 0.5)
        }
        let y = top - h * (0.3 + 0.4 * next())
        m.slab(Shape2.roundRect(3, 6, 0.8, n: 3), at: V3(9 + 16.5, y, 0), thick: 4.4, bevel: 0.5)
        m.slab(Shape2.roundRect(17, 1.8, 0.5, n: 3), at: V3(16, y, 0), thick: 4.0, bevel: 0.4)
    }

    /// Shape and place of the enamel medallion that carries the service's logo.
    private static func seat(_ kind: RackKeyStyle.Bow) -> (r: Float, at: V2, square: Bool) {
        switch kind {
        case .sunburst: (16, .zero, false)
        case .star: (14.5, .zero, false)
        case .lens: (17.5, .zero, true)
        case .rosette: (15, .zero, false)
        case .branch: (18, .zero, false)
        case .plane: (14.5, V2(0, -5), false)
        case .bars: (16, .zero, false)
        case .trefoil: (14, .zero, false)
        case .heart: (14.5, V2(0, 3), false)
        case .crown: (13.5, V2(0, -4), true)
        case .wheel: (15, .zero, false)
        case .quatrefoil: (15.5, .zero, false)
        case .oval: (17.5, .zero, false)
        }
    }

    private static func bow(_ m: inout Mesh, _ kind: RackKeyStyle.Bow) {
        let c = V2(0, bowY), s = seat(kind)
        func ring(_ pts: [V2], _ r: Float = 2.7, _ d: Float? = nil, z: Float = 0) { m.g = 0; m.tube(pts.moved(c).lifted(z), closed: true, r: r, depth: d ?? r * 0.92) }
        func rod(_ pts: [V2], _ r: Float, z: Float = 0) { m.g = 0; m.tube(pts.moved(c).lifted(z), closed: false, r: r) }
        func gem(_ pts: [V2], at o: V2 = .zero, thick: Float = 4.2, dome: Float = 1.6) {
            m.slab(pts, at: V3(c.x + o.x, c.y + o.y, 0), thick: thick, bevel: 0.5, dome: dome, front: 1, edge: 1, back: 1)
        }
        func ball(_ p: V2, _ r: Float) { m.g = 0; m.ball(V3(c.x + p.x, c.y + p.y, 0), r: r) }
        func dir(_ d: Float) -> V2 { let a = d * .pi / 180; return V2(cos(a), sin(a)) }

        // The bezel that holds the medallion.
        let rim = s.square ? Shape2.dense(Shape2.roundRect(s.r * 2 + 1.6, s.r * 2 + 1.6, s.r * 0.52), closed: true) : Shape2.circle(s.r + 0.8)
        ring(rim.moved(s.at), 1.7, 3.0)

        switch kind {
        case .sunburst:
            for i in 0..<16 {
                let d = dir(Float(i) * 22.5), long = i % 2 == 0, a = d * 16, b = d * (long && i != 4 ? 29.5 : 24.5)
                let n = m.detail < 1 ? 3 : 12, pts = (0...n).map { a + (b - a) * Float($0) / Float(n) }
                m.g = 0; m.tube(pts.moved(c).lifted(), closed: false, a: { 2.7 - 1.7 * $0 }, b: { 2.0 - 1.1 * $0 }); ball(b, 1.05)
            }
        case .star:
            var pts: [V2] = []
            for q in 0..<4 { let a = dir(Float(q) * 90) * 31, b = dir(Float(q + 1) * 90) * 31; pts += Shape2.bezier(a, a * 0.42, b * 0.42, b, n: 18).dropLast() }
            ring(Shape2.dense(Shape2.rounded(pts, 2.2, closed: true, n: 5), closed: true, step: 0.9), 2.4, 2.5)
        case .lens:
            ring(Shape2.dense(Shape2.roundRect(52, 52, 16), closed: true), 2.6)
            for d in [45, 135, 225, 315] as [Float] { rod([dir(d) * 21, dir(d) * 25, dir(d) * 30], 1.6) }
        case .rosette:
            for i in 0..<6 {
                let a = Float(i) * 60 + 30, u = dir(a), v = V2(-u.y, u.x), o = u * 16.5
                let pts = (0..<60).map { k -> V3 in
                    let t = Float(k) / 60 * 2 * .pi, q = o + u * cos(t) * 11.5 + v * sin(t) * 9.6 + c
                    return V3(q.x, q.y, sin(t) * 1.5)
                }
                m.g = 0; m.tube(pts, closed: true, r: 1.95)
            }
        case .branch:
            ring(Shape2.circle(26.5), 2.7)
            for d in [30, 150, 270] as [Float] { rod([dir(d) * 19, dir(d) * 23, dir(d) * 26], 1.8) }
            for d in [30, 150] as [Float] { ball(dir(d) * 26.5, 4.4) }
        case .plane:
            ring(Shape2.dense(Shape2.rounded([V2(0, 29), V2(-29, -24), V2(0, -15), V2(29, -24)], 5, closed: true), closed: true), 2.5)
            rod([V2(0, 26), V2(0, 18), V2(0, 10)], 1.7); rod([V2(0, -14), V2(0, -20), V2(0, -26)], 2.8)
        case .bars:
            ring(Shape2.dense(Shape2.roundRect(50, 56, 23), closed: true), 2.7)
            for d in [55, 125, 235, 305] as [Float] { rod([dir(d) * 17, dir(d) * 21, dir(d) * 26], 1.6) }
            for d in [0, 180] as [Float] { ball(dir(d) * 21, 2.6) }
        case .trefoil:
            for d in [90, 210, 330] as [Float] { ring(Shape2.circle(11.5, dir(d) * 16.5), 2.5) }
        case .heart:
            var h = Shape2.bezier(V2(0, 20), V2(9, 34), V2(36, 26), V2(28, 2)); h += Shape2.bezier(V2(28, 2), V2(23, -13), V2(8, -18), V2(0, -27)).dropFirst()
            let full = h + h.reversed().dropFirst().dropLast().map { V2(-$0.x, $0.y) }
            ring(Shape2.dense(Array(full.reversed()), closed: true), 2.7); rod([V2(0, -12), V2(0, -18), V2(0, -26)], 1.7)
        case .crown:
            ring(Shape2.dense(Shape2.rounded(Array([V2(-28, 20), V2(-14, 13), V2(0, 28), V2(14, 13), V2(28, 20), V2(21, -21), V2(-21, -21)].reversed()), 3.5, closed: true), closed: true), 2.5)
            for p in [V2(-29, 22), V2(29, 22)] { ball(p, 3.8) }
            rod([V2(0, -20), V2(0, -23), V2(0, -26)], 3)
        case .wheel:
            ring(Shape2.circle(26.5), 2.7)
            for i in 0..<8 { let d = dir(Float(i) * 45 + 22.5); rod([d * 16, d * 21, d * 26], 1.5); ball(d * 26.5, 3.6) }
        case .quatrefoil:
            ring(Shape2.polar(220) { 21.5 + 7 * abs(cos(2 * $0)) }, 2.7)
            for i in 0..<4 { let d = dir(Float(i) * 90 + 45); rod([d * 16, d * 19, d * 22], 1.6) }
        case .oval:
            ring(Shape2.circle(27, sx: 0.9), 2.8)
            for d in [90, 270] as [Float] { rod([dir(d) * 18, dir(d) * 22, dir(d) * 26], 1.8) }
        }
    }

    /// The logo, fired into enamel and set in the bow.
    static func medallion(name: String, style: RackKeyStyle, pixels: Int) -> SCNNode {
        let s = seat(style.bow)
        let g = RackStore.shape("medal \(style.bow)") {
            var m = Mesh(groups: 2); m.flat = true
            m.slab(s.square ? Shape2.roundRect(s.r * 2, s.r * 2, s.r * 0.48) : Shape2.circle(s.r), thick: 5.4, bevel: 0.5, dome: 1.1, front: 0, edge: 1, back: 1)
            return m.geometry([])
        }.copy() as! SCNGeometry
        let face = RackStore.shared("face \(Provider.of(name).service ?? name)|\(style.enamel)|\(pixels)") { () -> SCNMaterial in
            let art = Art.medal(name, enamel: style.enamel, pixels: pixels), face = Mats.pbr(art.color, metal: 0, rough: 0.34)
            if let r = art.relief { face.normal.contents = r; face.normal.intensity = 0.8 }
            face.clearCoat.contents = 0.6; face.clearCoatRoughness.contents = 0.08
            for q in [face.diffuse, face.normal] { q.mipFilter = .linear; q.maxAnisotropy = 16 }
            Mats.shade(face, 0.42); face.multiply.contents = NSColor(white: 0.90, alpha: 1)     // sits in lamp light, so true colors need headroom
            return face
        }
        g.materials = [face, Mats.enamel(style.enamel)]
        let n = SCNNode(geometry: g); n.simdPosition = V3(s.at.x, bowY + s.at.y, 0.3)
        return n
    }

    static func hook() -> SCNNode {
        var m = Mesh(); m.detail = 0.45
        // Backplate on the rail, then a J of round wire reaching towards the room.
        m.lathe(Shape2.rounded([V2(8.2, 0), V2(8.2, 1.6), V2(6.8, 2.4), V2(5.2, 2.8), V2(4.4, 4.4), V2(3, 5), V2(0.01, 5.2)], 0.6, closed: false, n: 4), at: V3(0, 9, -12), facing: true)
        let j = [V2(9, -9), V2(8.4, -3), V2(4.6, -1.5), V2(0, 0)]        // (y, z)
        var c = Shape2.bezier(j[0], V2(9.2, -3), V2(0.2, -8), V2(0, -1))
        c += Shape2.bezier(V2(0, -1), V2(-0.2, 5), V2(3, 8.5), V2(8, 8.6)).dropFirst()
        m.tube(c.map { V3(0, $0.x, $0.y) }, closed: false, axis: V3(1, 0, 0), r: 2.0)
        m.ball(V3(0, 9.4, 8.7), r: 3.2)
        return SCNNode(geometry: m.geometry([Mats.brass]))
    }
}
