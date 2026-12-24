import AppKit
import SceneKit

/// Makes the parts of the wall. Runs on RackStore.queue, away from the main thread, and hands over finished nodes.
enum RackBuilder {
    struct Fixtures { let wall: SCNNode, beam: SCNNode, plates: [SCNNode] }
    struct Tag { let node: SCNNode, note: SCNNode?, plate: SCNMaterial }

    // MARK: materials

    static func wallMat(_ kind: String, _ w: CGFloat, _ h: CGFloat, px: CGFloat) -> SCNMaterial {
        let (rough, bump, fall, shade): (CGFloat, CGFloat, UInt32, Double) = switch kind {
        case "walnut": (0.45, 0.8, 0x4A2814, 0.3)
        case "baize": (0.98, 0.7, 0x1F4F38, 0.2)
        case "brick": (0.92, 0.9, 0x8A4A34, 0.18)
        default: (0.93, 0.85, 0x9A7650, 0.16)
        }
        let m = Mats.textured(RackStore.surfaces.wall(kind, px: px), fallback: fall, rough: rough, bump: bump)
        m.diffuse.mipFilter = .none; m.normal.mipFilter = .none
        let t = SCNMatrix4MakeScale(w / 1000, h / 1000, 1); m.diffuse.contentsTransform = t; m.normal.contentsTransform = t
        Mats.shade(m, shade)
        if kind == "walnut" { m.clearCoat.contents = 0.2; m.clearCoatRoughness.contents = 0.35 }
        return m
    }
    static func walnut(shift: CGFloat = 0) -> SCNMaterial {
        let m = Mats.textured(RackStore.surfaces.walnut, fallback: 0x4A2814, rough: 0.42, bump: 0.6)
        Mats.shade(m, 0.3); m.clearCoat.contents = 0.25; m.clearCoatRoughness.contents = 0.3
        let t = SCNMatrix4MakeTranslation(0.37 * shift, 0.21 * shift, 0); m.diffuse.contentsTransform = t; m.normal.contentsTransform = t
        return m
    }
    static func tagMat(_ c: Any?, _ kind: String, fine: Bool = false) -> SCNMaterial {
        let m = Mats.pbr(c, metal: 0, rough: kind == "enamel" ? 0.3 : kind == "paper" ? 0.95 : 0.52)
        Mats.shade(m, kind == "enamel" ? 0.6 : 0.4)
        if kind == "enamel" { m.clearCoat.contents = 0.8; m.clearCoatRoughness.contents = 0.07 }
        else if let l = fine ? RackStore.surfaces.fineLeather : RackStore.surfaces.leather {
            m.normal.contents = l.1; m.normal.intensity = kind == "paper" ? 0.10 : 0.55
            if kind == "leather" { m.multiply.contents = l.0 } else { m.multiply.contents = NSColor(white: 0.93, alpha: 1) }
            for q in [m.multiply, m.normal] { q.wrapS = .repeat; q.wrapT = .repeat; q.mipFilter = .linear; q.maxAnisotropy = 8; q.contentsTransform = SCNMatrix4MakeScale(0.9, 0.44, 1) }
        }
        m.diffuse.mipFilter = .linear; m.diffuse.maxAnisotropy = 16
        return m
    }

    // MARK: rails, hooks, plates, beam

    private static let rail: [V2] = Shape2.rounded([V2(-18.5, 0), V2(-18.5, 7), V2(-16, 8), V2(-14, 12), V2(12.5, 12), V2(14, 10.6), V2(15.4, 10.6), V2(16.4, 13), V2(18.5, 13), V2(18.5, 0)], 1.3, closed: false, n: 5)

    static func fixtures(_ l: RackLayout, _ look: RackLook, px: CGFloat) -> Fixtures {
        let root = SCNNode(), beam = SCNNode(); var plates: [SCNNode] = []
        let s = Float(l.scale), W = Float(l.size.width), H = Float(l.contentH), top = Float(l.size.height) / 2
        func y(_ v: CGFloat) -> Float { top - Float(v) }
        let back = SCNNode(geometry: SCNPlane(width: CGFloat(W + 500), height: CGFloat(H + 700)))
        back.geometry?.materials = [wallMat(look.wall, CGFloat(W + 500), CGFloat(H + 700), px: px)]; back.simdPosition = V3(0, top - H / 2, 0); back.castsShadow = false
        root.addChildNode(back)
        for r in 0..<l.rows {
            var m = Mesh(); m.molding(rail.map { $0 * s }, from: -W / 2 - 200, to: W / 2 + 200, tile: 760 * s)
            let n = SCNNode(geometry: m.geometry([walnut(shift: CGFloat(r))]))
            n.simdPosition = V3(0, y(l.top + CGFloat(r) * l.cellH + (RackSize.railTop + RackSize.railH / 2) * l.scale), 0)
            root.addChildNode(n)
        }
        let hook = RackStore.shape("hook") { KeyModel.hook().geometry! }, (w, ph) = plateSize(l.scale)
        var pm = Mesh(groups: 2); pm.detail = 0.6
        pm.slab(Shape2.roundRect(Float(w), Float(ph), 3 * s, n: 5), thick: 1.6 * s, bevel: 0.5 * s, front: 0, edge: 1, back: 1)
        for x in [-1, 1] as [Float] { pm.g = 1; pm.ball(V3(x * (Float(w) / 2 - 5 * s), 0, 0.7 * s), r: 1.7 * s, squash: 0.6) }
        let blank = pm.geometry([])
        // Plates for keys are lettered when they come near the visible part of the wall.
        let bare = plateMat(plate("", look, l.scale, px)), add = plateMat(plate("Add a key", look, l.scale, px, spoken: true))
        for i in 0..<l.slots {
            let c = l.cell(i), x = Float(c.midX - l.size.width / 2), h = SCNNode(geometry: hook)
            h.simdPosition = V3(x, y(c.minY + RackSize.hookY * l.scale), 24 * s); h.simdScale = V3(repeating: s); root.addChildNode(h)
            let g = blank.copy() as! SCNGeometry; g.materials = [i == l.count ? add : bare, Mats.brass]
            let n = SCNNode(geometry: g); n.castsShadow = false
            n.simdPosition = V3(x, y(c.minY + (RackSize.railTop + 17) * l.scale), 12.7 * s)
            root.addChildNode(n); plates.append(n)
        }
        if let v = l.shelf { root.addChildNode(furniture(W, y(v))) }

        // The beam across the top carries the sign and the main buttons. It stays put while the wall scrolls.
        let bh = Float(RackSize.header)
        let prof: [V2] = Shape2.rounded([V2(0, 0), V2(0, 20), V2(3, 23), V2(6, 24), V2(8, 31), V2(bh + 60, 31)], 1.6, closed: false)
        var m = Mesh(); m.molding(prof, from: -W / 2 - 200, to: W / 2 + 200, tile: 900)
        let b = SCNNode(geometry: m.geometry([walnut()])); b.simdPosition = V3(0, top - bh, 0); beam.addChildNode(b)
        if let f = look.chosen(.title) {
            let (n, _) = Lettering.cast("KeyDeck", f, cap: 27, box: CGSize(width: RackSize.sign, height: 46), tracking: 0.6, depth: 4.5, bevel: 1.15)
            n.simdPosition = V3(0, top - 30, 35); beam.addChildNode(n)
        } else { let mark = Lettering.wordmark(cap: 27); mark.simdPosition = V3(0, top - 47, 36); beam.addChildNode(mark) }
        return Fixtures(wall: root, beam: beam, plates: plates)
    }

    private static func plateSize(_ s: CGFloat) -> (CGFloat, CGFloat) { (140 * s, 19 * max(s, 0.95)) }
    static func plate(_ text: String, _ look: RackLook, _ s: CGFloat, _ px: CGFloat, spoken: Bool = false) -> MTLTexture? {
        let (w, h) = plateSize(s)
        return Art.plate(text, font: look.font(spoken ? .label : .code, Art.plateFont), w: w, h: h, px: px * 1.5, size: max(11, 11.4 * s) * look.scale)
    }
    static func plateMat(_ t: MTLTexture?) -> SCNMaterial {
        let m = Mats.pbr(t, metal: 1, rough: 0.52); Mats.engraved(m); m.diffuse.mipFilter = .linear; m.diffuse.maxAnisotropy = 16
        return m
    }

    /// Paneling, a shelf and the desk bell, for a wall with only a key or two on it.
    private static func furniture(_ W: Float, _ y: Float) -> SCNNode {
        let n = SCNNode(), low: Float = 700
        let panel = SCNNode(geometry: SCNPlane(width: CGFloat(W + 500), height: CGFloat(low))), m = walnut(shift: 3)
        let t = SCNMatrix4Mult(SCNMatrix4MakeScale(CGFloat(low / 420), CGFloat((W + 500) / 330), 1), SCNMatrix4MakeRotation(.pi / 2, 0, 0, 1)); m.diffuse.contentsTransform = t; m.normal.contentsTransform = t
        panel.geometry?.materials = [m]; panel.simdPosition = V3(0, y - low / 2, 3); n.addChildNode(panel)
        let count = max(3, Int((W / 230).rounded())), pw = W / Float(count)
        var f = Mesh()
        for i in -1...count {
            let o = Shape2.roundRect(pw - 44, 320, 3, n: 3).moved(V2((Float(i) + 0.5) * pw - W / 2, -36 - 160))
            f.tube(o.lifted(4), closed: true, r: 4.2, depth: 3.4, sides: 12); f.tube(o.map { ($0 - V2((Float(i) + 0.5) * pw - W / 2, -196)) * V2(1 - 18 / (pw - 44), 1 - 18 / 320) + V2((Float(i) + 0.5) * pw - W / 2, -196) }.lifted(3.4), closed: true, r: 1.6, sides: 8)
        }
        let frames = SCNNode(geometry: f.geometry([walnut(shift: 5)])); frames.simdPosition = V3(0, y, 0); n.addChildNode(frames)
        var s = Mesh(); s.molding(Shape2.rounded([V2(-20, 0), V2(-20, 8), V2(-14, 12), V2(-9, 26), V2(-9, 58), V2(0, 60), V2(0.2, 58), V2(0.2, 0)], 2.2, closed: false, n: 5), from: -W / 2 - 200, to: W / 2 + 200, tile: 800)
        let shelf = SCNNode(geometry: s.geometry([walnut(shift: 1)])); shelf.simdPosition = V3(0, y, 0); n.addChildNode(shelf)
        var b = Mesh(groups: 2)
        b.g = 1; b.lathe(Shape2.rounded([V2(27, 0), V2(27, 3), V2(24, 5.5), V2(19, 6.5), V2(5, 7.5)], 1.2, closed: false, n: 4), segs: 64)
        let dome = (0...22).map { i -> V2 in let a = Float(i) / 22 * .pi / 2; return V2(max(0.01, cos(a) * 22), 9.5 + sin(a) * 15) }
        b.g = 0; b.lathe([V2(20.5, 8.2), V2(22.6, 8.4)] + dome, segs: 64)
        b.lathe(Shape2.rounded([V2(2.2, 24), V2(2.2, 28), V2(5, 28.4), V2(5, 30.6), V2(0.01, 31.4)], 0.6, closed: false, n: 4))
        let bell = SCNNode(geometry: b.geometry([Mats.satin(0xE9BE70, 0.16), Mats.pbr(NSColor(hex: 0x1A0F08), metal: 0, rough: 0.4)]))
        bell.simdPosition = V3(W * 0.27, y + 0.2, 32); n.addChildNode(bell)
        return n
    }

    // MARK: keys and tags

    /// `scale` is pixels per key unit. A medallion is at most 36 units across.
    static func medalPixels(_ scale: CGFloat) -> Int { let n = 36 * scale; return n <= 100 ? 128 : n <= 220 ? 256 : 512 }
    /// The lettering for one key: tag, note and plate. Pure drawing, so many can be made at once.
    struct Print { let front, note, plate: MTLTexture? }
    static func print(_ name: String, title: String, _ st: RackKeyStatus, _ style: RackKeyStyle, _ look: RackLook, s: CGFloat, px: CGFloat) -> Print {
        let hue = look.tag == "enamel" ? RackKeyStyle.bright(style.enamel) : style.leather, (w, h) = noteSize(s)
        return Print(front: Art.tagFront(name: name, title: title, status: st, leather: hue, look: look, s: s, px: px * 1.5),
                     note: st.kind == .format ? Art.note(st.long, font: look.font(.label, Art.plateFont), w: w * s, h: h * s, px: px * 1.5, size: max(11, 10.6 * s) * look.scale) : nil, plate: plate(name, look, s, px))
    }
    private static func noteSize(_ s: CGFloat) -> (CGFloat, CGFloat) { (max(88, 84 / s), max(34, 32 / s)) }

    static func tag(_ print: Print, _ st: RackKeyStatus, _ style: RackKeyStyle, _ look: RackLook, s: CGFloat) -> Tag {
        let root = SCNNode(), hw = RackSize.tagW, hh = RackSize.tagH
        let slab = RackStore.shape("tag") {
            var m = Mesh(groups: 3); m.detail = 0.6; m.slab(Shape2.roundRect(hw, hh, 7.5, n: 8), thick: 3, bevel: 1.1, front: 0, edge: 1, back: 2)
            return m.geometry([])
        }
        let g = slab.copy() as! SCNGeometry, hue = look.tag == "enamel" ? RackKeyStyle.bright(style.enamel) : style.leather
        let rim = look.paper ? NSColor(hex: 0x9A7F50) : NSColor(hex: hue).blended(withFraction: 0.45, of: .black)
        g.materials = [tagMat(print.front, look.tag),
                       look.tag == "enamel" ? Mats.brass : edge(rim), edge(rim)]
        root.addChildNode(SCNNode(geometry: g))
        let eye = RackStore.shape("eye") { var e = Mesh(); e.detail = 0.4; e.tube(Shape2.circle(3.0, V2(0, hh / 2 - 6), n: 28).lifted(1.5), closed: true, r: 1.15); return e.geometry([Mats.brass]) }
        root.addChildNode(SCNNode(geometry: eye))
        let plate = plateMat(print.plate)
        guard st.kind == .format else { return Tag(node: root, note: nil, plate: plate) }
        let (w, h) = noteSize(s), note = SCNNode()
        var m = Mesh(); m.sheet(w: Float(w), h: Float(h), curl: 5)
        let mat = Mats.pbr(print.note, metal: 0, rough: 0.95); Mats.shade(mat, 0.3)
        mat.isDoubleSided = true; mat.diffuse.mipFilter = .linear; mat.diffuse.maxAnisotropy = 16
        let n = SCNNode(geometry: m.geometry([mat])); n.simdPosition = V3(0, 3, 0); note.addChildNode(n)
        var pin = Mesh(); pin.detail = 0.5; pin.ball(V3(0, 0, 2.4), r: 2.6); note.addChildNode(SCNNode(geometry: pin.geometry([Mats.brass])))
        return Tag(node: root, note: note, plate: plate)
    }

    private static func edge(_ c: NSColor?) -> SCNMaterial { RackStore.shared("edge \(c?.description ?? "")") { Mats.pbr(c, metal: 0, rough: 0.6) } }

    /// What a key needs only while it's held up close: a finer cut, a sharper logo, and the back of its tag.
    struct Closeup { let parts: KeyModel.Parts, back: SCNMaterial? }
    static func closeup(_ name: String, _ style: RackKeyStyle, _ look: RackLook?, pixels: CGFloat) -> Closeup {
        Closeup(parts: KeyModel.parts(name: name, style: style, pixels: medalPixels(pixels), fine: true),
                back: look.map { tagMat(Art.tagBack($0.tag == "enamel" ? RackKeyStyle.bright(style.enamel) : style.leather, $0.tag), $0.tag, fine: true) })
    }

    /// The loop of cord around a key's neck. The tag's own origin is its center.
    static func cord() -> SCNGeometry {
        RackStore.shape("cord") {
        var c = Mesh(); c.detail = 0.6; let top = RackSize.tagH / 2 - 6
        for x in [-1, 1] as [Float] {
            let p = [V2(6.4, 17), V2(6.2, 14), V2(4.2, 9), V2(1.4, 3), V2(0, -1.4)], z: [Float] = [-4, 1, 3.4, 3.2, 1.6]
            c.tube((0..<5).map { V3(x * p[$0].x, top + p[$0].y, z[$0]) }, closed: false, r: 1.05, sides: 10)
        }
        c.tube(Shape2.bezier(V2(-6.6, 0), V2(-6.6, 8.6), V2(6.6, 8.6), V2(6.6, 0)).map { V3($0.x, top + 17, $0.y - 4) }, closed: false, axis: V3(0, 1, 0), r: 1.05, sides: 10)
        let g = c.geometry([Mats.pbr(NSColor(hex: 0x3A2212), metal: 0, rough: 0.8)])
        return g
        }
    }
    /// The bright rim around a selected key's tag.
    static func rim() -> SCNGeometry {
        RackStore.shape("rim") {
        var b = Mesh(); b.detail = 0.5; b.tube(Shape2.dense(Shape2.roundRect(RackSize.tagW + 1.6, RackSize.tagH + 1.6, 8.2, n: 8), closed: true, step: 4).lifted(), closed: true, r: 1.5)
        let glow = Mats.metal(0xFFD58A, 0.3); glow.emission.contents = NSColor(hex: 0xC98A3A); glow.emission.intensity = 0.55
        return b.geometry([glow])
        }
    }

    // MARK: fittings on the back of a lifted tag

    struct Kit { let node = SCNNode(), shutter = SCNNode(); var buttons: [SCNNode] = [] }

    /// Paper behind a sliding shutter, a brass frame and five buttons.
    static func kit() -> Kit {
        var k = Kit(); let B = RackSize.back, w = RackSize.window
        func at(_ r: CGRect, _ z: Float) -> V3 { V3(Float(r.midX - B.width / 2), Float(B.height / 2 - r.midY), z) }
        let paper = SCNNode(geometry: SCNPlane(width: w.width, height: w.height))
        paper.geometry?.materials = [Mats.pbr(NSColor(hex: 0xC3B69B), metal: 0, rough: 0.95)]; paper.simdPosition = at(w, 0.8); k.node.addChildNode(paper)
        var fm = Mesh(); fm.tube(Shape2.dense(Shape2.roundRect(Float(w.width) + 5, Float(w.height) + 5, 6), closed: true, step: 6).lifted(), closed: true, r: 4, depth: 3.6)
        let frame = SCNNode(geometry: fm.geometry([Mats.satin(0xD9AE62, 0.30)])); frame.simdPosition = at(w, 1.5); k.node.addChildNode(frame)
        // Shutter: narrow brass slats that gather at the right-hand side.
        var sm = Mesh(); let slats = 27, sw = Float(w.width) / Float(slats)
        for i in 0..<slats { sm.slab(Shape2.roundRect(sw - 0.4, Float(w.height), 1.2, n: 3), at: V3(-(Float(i) + 0.5) * sw, 0, 0), thick: 3, bevel: 1.4) }
        k.shutter.geometry = sm.geometry([Mats.satin(0xC99F58, 0.34)])
        k.shutter.simdPosition = at(CGRect(x: w.maxX, y: w.minY, width: 0, height: w.height), 2.6); k.node.addChildNode(k.shutter)
        var ring = Mesh(); ring.tube(Shape2.circle(11, n: 48).lifted(), closed: true, r: 3.6)
        let eye = SCNNode(geometry: ring.geometry([Mats.brass])); eye.simdPosition = V3(0, Float(B.height) / 2 - 23.6, 1); k.node.addChildNode(eye)
        for i in 0..<5 {
            let r = RackSize.button(i); var m = Mesh()
            m.slab(Shape2.roundRect(Float(r.width), Float(r.height), 7, n: 8), thick: 5, bevel: 1.8)
            let b = SCNNode(geometry: m.geometry([Mats.satin(i == 1 ? 0xF0C87E : 0xCBA566, 0.28)]))
            b.simdPosition = at(r, 3); k.node.addChildNode(b); k.buttons.append(b)
        }
        let f = RackSize.tagW / Float(B.width)
        k.node.simdScale = V3(f, f, f); k.node.simdEulerAngles = V3(0, .pi, 0); k.node.simdPosition = V3(0, 0, -1.5); k.node.isHidden = true
        return k
    }
}
