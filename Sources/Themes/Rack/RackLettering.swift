import AppKit
import SceneKit

/// KeyDeck's sign lettering: cast brass capitals standing off the wood.
/// In the wordmark the stem of the K is a key, bow up and teeth down.
enum Lettering {
    /// Letters in any font with a rounded, cast-looking face, fitted into `box` and centered on the origin.
    /// Built large and scaled down so curves stay smooth. Fine strokes are thickened a little, the way a foundry would.
    static func cast(_ s: String, _ font: NSFont, cap: CGFloat, box: CGSize, tracking: CGFloat = 0, depth: CGFloat = 5, bevel: CGFloat = 1.3) -> (SCNNode, CGSize) {
        let p = RackType.set(s, font, cap: cap, in: CGRect(x: -box.width / 2, y: -box.height / 2, width: box.width, height: box.height), floor: 4, kern: tracking)
        let k: CGFloat = 100 / p.size, path = RackType.outline(s, font, size: 100, thin: 0.95 * k, kern: tracking * k)
        let holder = SCNNode(); guard !path.isEmpty else { return (holder, .zero) }
        let b = NSBezierPath(cgPath: path); b.flatness = 0.4
        let sh = SCNShape(path: b, extrusionDepth: depth * k)
        // Bevels deeper than the thinnest stroke would cross over themselves.
        let stroke = max(0.95 * k, RackType.ink(RackType.line("—", RackType.sized(font, 100))).height)
        sh.chamferRadius = min(bevel * k, stroke * 0.36); sh.chamferMode = .front
        let c = NSBezierPath(); c.move(to: NSPoint(x: 0, y: 1)); c.curve(to: NSPoint(x: 1, y: 0), controlPoint1: NSPoint(x: 0.5, y: 0.98), controlPoint2: NSPoint(x: 0.98, y: 0.5)); c.flatness = 0.02
        sh.chamferProfile = c; sh.materials = [face, edge, face]
        let n = SCNNode(geometry: sh); n.scale = SCNVector3(1 / k, 1 / k, 1 / k); n.position = SCNVector3(p.origin.x, p.origin.y, 0)
        holder.addChildNode(n)
        return (holder, p.ink.size)
    }
    private static let face: SCNMaterial = { let m = Mats.pbr(NSColor(hex: 0xFFD78C), metal: 0.85, rough: 0.32); return m }()
    private static let edge: SCNMaterial = { let m = Mats.pbr(NSColor(hex: 0xC8964A), metal: 1, rough: 0.36); return m }()

    /// "KeyDeck", centered on x = 0 with its baseline at y = 0. `cap` is the height of a capital.
    static func wordmark(cap: CGFloat) -> SCNNode {
        let u = Float(cap), root = SCNNode()
        var m = Mesh(); m.detail = 0.6
        // The key that makes the K's stem. The bow rises above the capitals and the teeth face left.
        let x: Float = u * 0.20, r = u * 0.088
        m.lathe(Shape2.rounded([V2(0.01, -0.30), V2(r * 0.8, -0.30), V2(r, 0.0), V2(r, u * 0.86), V2(r * 1.75, u * 0.88), V2(r * 1.75, u * 0.95), V2(r * 1.1, u * 0.97), V2(r * 1.6, u * 1.0), V2(r * 0.8, u * 1.05)], 0.4, closed: false, n: 4), at: V3(x, 0, 0))
        let bowR = u * 0.205, bc = V2(x, u * 1.05 + bowR)
        for d in [90, 210, 330] as [Float] {
            let a = d * .pi / 180
            m.tube(Shape2.circle(bowR * 0.52, bc + V2(cos(a), sin(a)) * bowR * 0.56, n: 40).lifted(), closed: true, r: u * 0.046, sides: 14)
        }
        for (i, len) in [0.20, 0.13, 0.20].enumerated() {
            m.slab(Shape2.roundRect(u * Float(len) + r, u * 0.082, u * 0.015, n: 3), at: V3(x - r - u * Float(len) / 2 + r / 2, u * (0.06 + 0.105 * Float(i)), 0), thick: u * 0.11, bevel: u * 0.02)
        }
        m.slab(Shape2.roundRect(u * 0.06, u * 0.29, u * 0.015, n: 3), at: V3(x - r - u * 0.02, u * 0.165, 0), thick: u * 0.11, bevel: u * 0.02)
        root.addChildNode(SCNNode(geometry: m.geometry([Mats.metal(0xF0C67A, 0.27)])))
        // Arm and leg, cut to match the serif of the other letters.
        let arms = NSBezierPath(), k: CGFloat = 100
        func P(_ a: Double, _ b: Double) -> NSPoint { NSPoint(x: a * k, y: b * k) }
        arms.move(to: P(0.27, 0.36)); arms.line(to: P(0.70, 0.90)); arms.curve(to: P(0.60, 0.955), controlPoint1: P(0.73, 0.94), controlPoint2: P(0.67, 0.955))
        arms.line(to: P(0.60, 1.0)); arms.line(to: P(0.98, 1.0)); arms.line(to: P(0.98, 0.955)); arms.curve(to: P(0.80, 0.89), controlPoint1: P(0.90, 0.95), controlPoint2: P(0.85, 0.94))
        arms.line(to: P(0.555, 0.60)); arms.line(to: P(0.89, 0.12)); arms.curve(to: P(1.04, 0.045), controlPoint1: P(0.94, 0.06), controlPoint2: P(0.98, 0.05))
        arms.line(to: P(1.04, 0)); arms.line(to: P(0.56, 0)); arms.line(to: P(0.56, 0.045)); arms.curve(to: P(0.64, 0.11), controlPoint1: P(0.65, 0.045), controlPoint2: P(0.67, 0.06))
        arms.line(to: P(0.42, 0.44)); arms.line(to: P(0.27, 0.26)); arms.close()
        arms.flatness = 0.4
        let a = SCNShape(path: arms, extrusionDepth: k * 0.15); a.chamferRadius = k * 0.035; a.chamferMode = .front; a.materials = [face, edge, face]
        let an = SCNNode(geometry: a); let q = cap / k; an.scale = SCNVector3(q, q, q); root.addChildNode(an)
        let font = NSFont(name: Art.titleFont, size: 100)!, z = cap / (font.capHeight / 100)
        let ink = RackType.ink(RackType.line("eyDeck", RackType.sized(font, z), kern: cap * 0.035)), w = ink.maxX
        let (rest, _) = cast("eyDeck", font, cap: cap, box: CGSize(width: 900, height: 900), tracking: cap * 0.035, depth: cap * 0.15, bevel: cap * 0.04)
        rest.position = SCNVector3(cap * 1.03 + ink.midX, cap / 2, 0); root.addChildNode(rest)
        root.pivot = SCNMatrix4MakeTranslation((cap * 1.03 + w) / 2, 0, 0)
        return root
    }

    /// A walnut sign board with cast letters, lit like the wall, for sheet headings. Call on the build queue.
    static func sign(_ text: String, font: NSFont, scale: CGFloat, width: CGFloat, height: CGFloat, px: CGFloat) -> CGImage? {
        // Emoji have no outline to cast.
        let text = String(text.unicodeScalars.filter { !($0.properties.isEmoji && $0.value > 0x238C) && $0.value != 0xFE0F && $0.value != 0x200D }).split(separator: " ").joined(separator: " ")
        let id = "\(text)|\(font.fontName)|\(scale)|\(width)|\(height)|\(px)"
        if let i = RackStore.signs[id] { return i }
        let surf = RackStore.surfaces
        guard let dev = surf.device else { return nil }
        let sc = SCNScene(); sc.background.contents = NSColor.black
        sc.lightingEnvironment.contents = surf.room
        let wood = Mats.textured(surf.walnut, fallback: 0x4A2814, rough: 0.42, bump: 0.6)
        let t = SCNMatrix4MakeScale(width / 700, height / 175, 1); wood.diffuse.contentsTransform = t; wood.normal.contentsTransform = t
        Mats.shade(wood, 0.35); wood.multiply.contents = NSColor(white: 0.72, alpha: 1); wood.clearCoat.contents = 0.2; wood.clearCoatRoughness.contents = 0.28
        let b = SCNNode(geometry: SCNPlane(width: width, height: height)); b.geometry?.materials = [wood]; sc.rootNode.addChildNode(b)
        let (n, _) = cast(text, font, cap: height * 0.37 * min(1.12, scale), box: CGSize(width: width - 64, height: height * 0.8), tracking: 0.4, depth: 4, bevel: 1.0)
        n.position = SCNVector3(0, 0, 5); sc.rootNode.addChildNode(n)
        var s = Mesh()
        for x in [-1, 1] as [Float] { s.lathe([V2(4.2, 0), V2(4.0, 1.2), V2(2.6, 2.2), V2(0.01, 2.6)], at: V3(x * Float(width / 2 - 15), 0, 0), facing: true, segs: 28) }
        sc.rootNode.addChildNode(SCNNode(geometry: s.geometry([Mats.brass])))
        for i in 0..<4 {
            let l = SCNLight(); l.type = .directional; l.intensity = 400; l.color = NSColor(srgbRed: 1, green: 0.80, blue: 0.58, alpha: 1)
            l.castsShadow = true; l.shadowMapSize = CGSize(width: 1024, height: 1024); l.shadowRadius = 1.2; l.shadowSampleCount = 12; l.shadowMode = .forward
            l.shadowColor = NSColor.black; l.orthographicScale = width * 0.7; l.zNear = 1; l.zFar = 1200
            let k = SCNNode(); k.light = l; k.position = SCNVector3(-190 + CGFloat(i % 2) * 24, 290 + CGFloat(i / 2) * 24, 420); k.look(at: SCNVector3(0, 0, 0)); sc.rootNode.addChildNode(k)
        }
        let c = SCNCamera(); c.usesOrthographicProjection = true; c.orthographicScale = height / 2; c.zNear = 1; c.zFar = 1000; c.wantsHDR = true; c.wantsExposureAdaptation = false
        let cn = SCNNode(); cn.camera = c; cn.position = SCNVector3(0, 0, 400); sc.rootNode.addChildNode(cn)
        let r = SCNRenderer(device: dev, options: nil); r.scene = sc; r.pointOfView = cn
        let img = r.snapshot(atTime: 0, with: CGSize(width: width * px, height: height * px), antialiasingMode: .multisampling4X).cgImage(forProposedRect: nil, context: nil, hints: nil)
        if RackStore.signs.count > 24 { RackStore.signs = [:] }
        RackStore.signs[id] = img
        return img
    }
}
