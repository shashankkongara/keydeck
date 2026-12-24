import AppKit
import SceneKit
import SwiftUI

/// One key on the wall and the state of its swing.
@MainActor final class Rig {
    let name: String
    var style = RackKeyStyle.blank, status: RackKeyStatus?
    let key = SCNNode(), tag = SCNNode(), face = SCNNode(), cord = SCNNode(), rim = SCNNode(), note = SCNNode()
    var hook = V3.zero, scale: Float = 1
    var ang: Float = 0, vel: Float = 0, tagAng: Float = 0, tagVel: Float = 0
    var sel: Float = 0, lift: Float = 0, liftV: Float = 0, turn: Float = 1
    var fall: Float = 0, fallV: Float = 0, gone = false, drop: Float = 0
    var shapeID = "", artID = ""
    /// Crooked keys lean towards the middle of the window, so they never swing past its edge.
    var rest: Float { status?.kind == .format ? (hook.x > 1 ? -0.2 : 0.2) : 0 }
    init(_ name: String) { self.name = name; for n in [face, cord, rim] { tag.addChildNode(n) }; rim.isHidden = true; rim.castsShadow = false }

    private var plain: KeyModel.Parts?, back: SCNMaterial?
    private(set) var plate: SCNMaterial?
    private(set) var close = false      // wearing its close-up parts
    /// Swaps in freshly built parts without touching where the key is or how it's swinging.
    func wear(_ p: KeyModel.Parts) { plain = p; close = false; put(p) }
    private func put(_ p: KeyModel.Parts?) {
        key.geometry = p?.body; key.childNodes.forEach { $0.removeFromParentNode() }; p?.extras.forEach { key.addChildNode($0) }
    }
    private var tagGeometry: SCNGeometry? { face.childNodes.first?.childNodes.first?.geometry }
    func wear(_ c: RackBuilder.Closeup) {
        close = true; put(c.parts)
        if let g = tagGeometry, let b = c.back { if back == nil { back = g.materials[2] }; g.materials[2] = b }
    }
    /// Back to the light version once it's hanging again.
    func plainAgain() {
        guard close, let plain else { return }
        close = false; put(plain)
        if let g = tagGeometry, let back { g.materials[2] = back }; back = nil
    }
    func wear(_ t: RackBuilder.Tag) {
        if close { plainAgain() }
        face.childNodes.forEach { $0.removeFromParentNode() }; face.addChildNode(t.node)
        note.childNodes.forEach { $0.removeFromParentNode() }; if let n = t.note { note.addChildNode(n) }
        plate = t.plate
    }
    /// Far from the visible part of the wall a key is only a place on its hook.
    var near = true { didSet { for n in [key, tag, note] where n.isHidden == near { n.isHidden = !near } } }
    func strip() {
        guard plain != nil || plate != nil else { return }
        plain = nil; plate = nil; back = nil; close = false; put(nil); shapeID = ""; artID = ""
        for n in [face, note] { n.childNodes.forEach { $0.removeFromParentNode() } }
    }
}

final class QuietSCNView: SCNView {
    #if DEV
    deinit { print("view freed"); fflush(stdout) }
    #endif
    var onVisibility: (() -> Void)?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }        // SwiftUI handles the pointer
    override var acceptsFirstResponder: Bool { false }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        if let window { NotificationCenter.default.addObserver(self, selector: #selector(changed), name: NSWindow.didChangeOcclusionStateNotification, object: window) }
        onVisibility?()
    }
    @objc private func changed() { onVisibility?() }
}

/// Owns the 3D wall. Parts are built off the main thread and swapped in together. Frames are drawn only while something moves.
@MainActor final class RackScene: NSObject {
    /// What the wall should show. Anything that differs from what it does show gets rebuilt.
    struct Want: Equatable {
        struct Key: Equatable { let name, title: String, status: RackKeyStatus }
        var size: CGSize, px: CGFloat, keys: [Key], look: RackLook
        var layout: RackLayout { RackLayout(size: size, count: keys.count) }
    }

    private(set) var view: QuietSCNView! = QuietSCNView(frame: .zero, options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
    private let scene = SCNScene(), wall = SCNNode(), camera = SCNNode(), veil = SCNNode(), lamp = SCNNode(), fill = SCNNode(), beam = SCNNode(), slack = SCNNode()
    private var kit: RackBuilder.Kit?, fixtures: RackBuilder.Fixtures?, fixtureID = ""
    private var rigs: [String: Rig] = [:], leaving: [Rig] = [], order: [String] = []
    private var bare: SCNMaterial?, stale = false, row = 0
    private var want: Want?, building = false, closed = false, ready = false
    private(set) var layout = RackLayout(size: CGSize(width: 1040, height: 720), count: 8)
    private var link: CADisplayLink?, last: CFTimeInterval = 0
    private let dist: Float = 1500

    var still = false { didSet { if still != oldValue { wake() } } }      // no movement at all
    private var gentle: Bool { want?.look.motion == .gentle }
    var selected: String? { didSet { if selected != oldValue { wake() } } }
    var lifted: String? { didSet { if lifted != oldValue { settled = false; onSettle?(false); focusLifted(); wake() } } }
    var shown = false { didSet { if shown != oldValue { wake() } } }
    var pressed: Int? { didSet { if pressed != oldValue { wake() } } }
    var onSettle: ((Bool) -> Void)?
    /// Called once, when there's a real picture to show.
    var onReady: (() -> Void)?
    private var settled = false
    private var pointer: CGPoint?, pointerT: CFTimeInterval = 0
    private var look = SIMD2<Float>.zero, lookTo = SIMD2<Float>.zero, turnKey = SIMD2<Float>.zero
    private var shut: Float = 0, scroll: CGFloat = 0
    private var idleTicks = 0, hiddenDraw = false, photo: NSImageView?, sinceReveal = 0
    static let draftName = "\u{0}draft"
    #if DEV
    nonisolated static let born = ProcessInfo.processInfo.systemUptime
    static func mark(_ s: String) { if RackHarness.on { print("\(String(format: "%.2f", ProcessInfo.processInfo.systemUptime - born)) s  \(s)"); fflush(stdout) } }
    private(set) var frames = 0
    private let counter = DrawCounter()
    #endif

    override init() {
        super.init()
        #if DEV
        Self.mark("scene made"); if RackHarness.live { view.delegate = counter }
        #endif
        view.backgroundColor = NSColor(hex: 0x2A1A0E)
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 30
        view.rendersContinuously = false
        (view.layer as? CAMetalLayer)?.maximumDrawableCount = 2      // 30 frames a second doesn't need a third
        view.onVisibility = { [weak self] in self?.visibilityChanged() }
        buildLights()
    }

    /// Stops drawing and lets go of everything on the GPU. The theme calls this when it leaves the screen.
    func close() {
        closed = true; stop(); onSettle = nil; onReady = nil; view.onVisibility = nil; view.delegate = nil
        // SwiftUI and AppKit can hold on to the last view for a long time, so shrink its buffers before letting go.
        photo?.removeFromSuperview(); photo = nil
        view.pointOfView = nil; view.scene = SCNScene(); view.antialiasingMode = .none
        view.setFrameSize(NSSize(width: 2, height: 2)); _ = view.snapshot()
        view.scene = nil; view = nil
        scene.lightingEnvironment.contents = nil; lamp.childNodes.forEach { $0.light = nil }; camera.camera = nil
        for n in [wall, beam] { n.childNodes.forEach { $0.removeFromParentNode() } }
        rigs = [:]; leaving = []; order = []; fixtures = nil; bare = nil; kit = nil; slack.geometry = nil
        Self.openCount -= 1
        // A moment's grace, so flicking between themes doesn't rebuild everything each time.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            guard Self.openCount == 0 else { return }
            RackStore.queue.async { RackStore.purge() }
            #if DEV
            Self.mark("purged")
            #endif
        }
    }
    private static var openCount = 0
    func open() { Self.openCount += 1 }

    #if DEV
    deinit { print("scene freed"); fflush(stdout) }
    #endif

    // MARK: light

    private func buildLights() {
        let cam = SCNCamera()
        cam.zNear = 200; cam.zFar = 4000
        cam.wantsHDR = true; cam.wantsExposureAdaptation = false
        cam.vignettingIntensity = 0.55; cam.vignettingPower = 0.9
        camera.camera = cam; camera.simdPosition = V3(0, 0, dist)
        for n in [wall, camera, veil, lamp, fill, beam] { scene.rootNode.addChildNode(n) }

        // One shaded lamp, sampled at several points so shadows sharpen at the contact and soften with distance.
        let n = 4      // each costs a pass over the scene, and four already look the same as six
        for i in 0..<n {
            let l = SCNLight(); l.type = .spot
            l.castsShadow = true; l.shadowMode = .forward; l.shadowMapSize = CGSize(width: 1024, height: 1024)
            l.shadowRadius = 1.6; l.shadowSampleCount = 12; l.shadowColor = NSColor(white: 0, alpha: 1); l.shadowBias = 0.6
            l.zNear = 300; l.zFar = 3600
            let k = SCNNode(); k.light = l
            let a = Float(i) * 2.39996, r = 105 * sqrt((Float(i) + 0.5) / Float(n))
            k.simdPosition = V3(cos(a) * r, sin(a) * r, 0)
            lamp.addChildNode(k)
        }
        // Light coming back off the room, without shadows, so corners stay readable.
        let f = SCNLight(); f.type = .directional; f.color = NSColor(srgbRed: 1, green: 0.74, blue: 0.52, alpha: 1)
        fill.light = f; fill.simdEulerAngles = V3(-0.25, 0.65, 0)

        // A dark pane that dims the wall behind a lifted key.
        let v = SCNMaterial(); v.lightingModel = .constant; v.diffuse.contents = NSColor(hex: 0x0D0603); v.writesToDepthBuffer = false
        veil.geometry = SCNPlane(width: 4000, height: 3000); veil.geometry?.materials = [v]
        veil.simdPosition = V3(0, 0, 100); veil.opacity = 0; veil.castsShadow = false; veil.renderingOrder = 5; veil.isHidden = true
        slack.isHidden = true; wall.addChildNode(slack)
    }

    private func aimLights(_ l: RackLook) {
        let W = Float(layout.size.width), H = Float(layout.size.height)
        camera.camera?.fieldOfView = CGFloat(2 * atan(H / 2 / dist)) * 180 / .pi
        lamp.simdPosition = V3(-W * 0.36, H * 0.5 + 420, 1080)
        lamp.simdLook(at: V3(-W * 0.10, H * 0.08, 0))
        let reach = atan(hypot(W, H) * 0.60 / simd_length(lamp.simdPosition)) * 180 / .pi
        let d = CGFloat(simd_length(lamp.simdPosition))      // brightness falls off with distance, so match it to the window
        // Dark walls drink light, so they get a stronger lamp.
        let gains: [String: Double] = ["walnut": 1.25, "baize": 1.3, "brick": 1.12]
        let wallGain: Double = gains[l.wall] ?? 1, w = l.warmth
        func blend(_ cool: Double, _ mid: Double, _ warm: Double) -> CGFloat {
            CGFloat(w < 0.5 ? cool + (mid - cool) * w * 2 : mid + (warm - mid) * (w * 2 - 1))
        }
        let color = NSColor(srgbRed: 1, green: blend(0.95, 0.86, 0.74), blue: blend(0.90, 0.69, 0.44), alpha: 1)
        let power = 3.1 * CGFloat(l.light * wallGain) * d * d / CGFloat(lamp.childNodes.count)
        for n in lamp.childNodes {
            n.light?.color = color; n.light?.intensity = power
            n.light?.spotOuterAngle = CGFloat(reach) * 2.35; n.light?.spotInnerAngle = 4
        }
        fill.light?.intensity = 55 * CGFloat(l.light * wallGain)
        scene.lightingEnvironment.intensity = 1.35 * CGFloat(pow(l.light, 0.7))
    }

    // MARK: keeping up with what's wanted

    /// Builds the close-up parts for the lifted key and swaps them in while it's still on its way up.
    private func focusLifted() {
        guard let n = lifted, let r = rigs[n], !r.close, let w = want else { return }
        let style = r.style, look = w.look, scale = layout.liftedKey.scale * w.px
        RackStore.build { RackBuilder.closeup(n, style, look, pixels: scale) } then: { [weak self] c in
            guard let self, !self.closed, self.lifted == n, let r = self.rigs[n], !r.close, r.style == style, self.want?.look == look else { return }
            r.wear(c); self.wake()
        }
    }

    func show(_ w: Want) {
        guard w != want, !closed, w.size.width > 50 else { return }; want = w; refresh() }

    private struct Job { var fixtures = false, room = false, keys: [(key: Want.Key, shape: Bool, tag: Bool)] = [] }
    private static func shapeID(_ k: Want.Key, _ w: Want, _ l: RackLayout) -> String { "\(w.look.metal)|\(k.name)|\(RackBuilder.medalPixels(l.scale * w.px))" }
    private static func artID(_ k: Want.Key, _ w: Want, _ l: RackLayout) -> String { "\(k.title)|\(k.status.short)|\(k.status.long)|\(w.look.forKeys)|\(l.scale)|\(w.px)" }
    private static func fixtureID(_ w: Want) -> String { "\(w.size)|\(w.px)|\(w.look.forFixtures)|\(w.keys.count)" }

    /// Rows on screen and one either side get their parts. They keep them until they're two rows away, so small scrolls cost nothing.
    private func reach(_ i: Int, _ l: RackLayout, rows: CGFloat) -> Bool {
        let c = l.cell(i), m = l.cellH * rows
        return c.maxY > scroll + RackSize.header - m && c.minY < scroll + l.size.height + m
    }

    private func refresh() {
        guard !building else { stale = true; return }
        guard !closed, let w = want else { return }
        stale = false
        let l = w.layout; var job = Job(); job.fixtures = fixtureID != Self.fixtureID(w); job.room = !ready
        for (i, k) in w.keys.enumerated() where k.name == lifted || reach(i, l, rows: 1) {
            let r = rigs[k.name], s = r?.shapeID != Self.shapeID(k, w, l), t = r?.artID != Self.artID(k, w, l)
            if s || t { job.keys.append((k, s, t)) }
        }
        guard job.fixtures || !job.keys.isEmpty else { apply(w, l, nil, nil, nil, [:], [:]); return }
        building = true
        RackStore.build {
            // Compiling and running the texture shaders takes as long as everything else, so do both at once.
            let surfaces = DispatchGroup()
            DispatchQueue.global(qos: .userInitiated).async(group: surfaces) { RackStore.surfaces.warm(w.look.wall, px: w.px) }
            var prints = [RackBuilder.Print?](repeating: nil, count: job.keys.count), cuts = [KeyModel.Parts?](repeating: nil, count: job.keys.count)
            prints.withUnsafeMutableBufferPointer { p in cuts.withUnsafeMutableBufferPointer { q in
                nonisolated(unsafe) let out = p, shaped = q
                DispatchQueue.concurrentPerform(iterations: job.keys.count) { i in
                    let (k, s, t) = job.keys[i], style = RackKeyStyle.of(k.name, metal: w.look.metal)
                    if s { shaped[i] = KeyModel.parts(name: k.name, style: style, pixels: RackBuilder.medalPixels(l.scale * w.px)) }
                    if t { out[i] = RackBuilder.print(k.name, title: k.title, k.status, style, w.look, s: l.scale, px: w.px) }
                }
            } }
            surfaces.wait()
            let room = job.room ? RackStore.surfaces.room : nil, kit = job.room ? RackBuilder.kit() : nil
            let fx = job.fixtures ? RackBuilder.fixtures(l, w.look, px: w.px) : nil
            var shapes: [String: KeyModel.Parts] = [:], tags: [String: RackBuilder.Tag] = [:]
            for (i, (k, _, _)) in job.keys.enumerated() {
                let style = RackKeyStyle.of(k.name, metal: w.look.metal)
                shapes[k.name] = cuts[i]
                if let p = prints[i] { tags[k.name] = RackBuilder.tag(p, k.status, style, w.look, s: l.scale) }
            }
            return (room: room, kit: kit, fx: fx, shapes: shapes, tags: tags, cord: RackBuilder.cord(), rim: RackBuilder.rim())
        } then: { [weak self] m in
            guard let self, !self.closed else { return }
            self.building = false
            if let room = m.room { self.scene.lightingEnvironment.contents = room }
            if let kit = m.kit { self.kit = kit }
            self.apply(w, l, m.fx, m.cord, m.rim, m.shapes, m.tags)
            if self.want != w || self.stale { self.refresh() }
        }
    }

    private func apply(_ w: Want, _ l: RackLayout, _ fx: RackBuilder.Fixtures?, _ cord: SCNGeometry?, _ rim: SCNGeometry?,
                       _ shapes: [String: KeyModel.Parts], _ tags: [String: RackBuilder.Tag]) {
        SCNTransaction.begin(); SCNTransaction.animationDuration = 0; SCNTransaction.disableActions = true
        layout = l; aimLights(w.look)
        // Scrolled keys and notes pass behind the beam, so it comes forward, and shrinks to match so it looks the same.
        let ahead: Float = l.scrolls ? 40 : 0, away = dist + 24 * Float(l.scale) - 31
        beam.simdPosition = V3(0, 0, ahead); beam.simdScale = V3((away - ahead) / away, (away - ahead) / away, 1)
        if let fx {
            fixtures?.wall.removeFromParentNode(); fixtures?.beam.removeFromParentNode()
            wall.addChildNode(fx.wall); beam.addChildNode(fx.beam); fixtures = fx; fixtureID = Self.fixtureID(w)
            bare = w.keys.isEmpty ? nil : fx.plates[0].geometry?.materials[0]
        }
        let names = w.keys.map(\.name), first = !ready
        for n in order where !names.contains(n) { if let r = rigs.removeValue(forKey: n) { r.gone = true; r.vel += 0.8; leaving.append(r) } }
        var settle: [Rig] = []
        for (i, k) in w.keys.enumerated() {
            let r = rigs[k.name] ?? {
                let r = Rig(k.name); rigs[k.name] = r
                r.cord.geometry = cord; r.rim.geometry = rim
                for n in [r.key, r.tag, r.note] { wall.addChildNode(n) }
                if first { r.vel = still ? 0 : Float.random(in: 0.25...0.6) * (Bool.random() ? 1 : -1) * (gentle ? 0.5 : 1); settle.append(r) }
                else if let d = rigs.removeValue(forKey: Self.draftName) { r.lift = d.lift; r.turn = 0; r.vel = 1.2; discard(d) }
                else { r.drop = still ? 0 : 1; r.vel = still ? 0 : 1 }
                return r
            }()
            r.status = k.status; r.scale = Float(l.scale); r.style = .of(k.name, metal: w.look.metal)
            if let s = shapes[k.name] { r.wear(s); r.shapeID = Self.shapeID(k, w, l) }
            if let t = tags[k.name] { r.wear(t); r.artID = Self.artID(k, w, l) }
            r.hook = hookPoint(i)
            if k.name != lifted, r.lift == 0, !reach(i, l, rows: 2) { r.strip() }
            r.near = !r.artID.isEmpty
            if let r = rigs[k.name], let g = fixtures?.plates[i].geometry { if let p = r.plate { g.materials[0] = p } else if fx == nil, let bare { g.materials[0] = bare } }
        }
        for r in settle { r.ang = r.rest }
        order = names
        if let d = rigs[Self.draftName] { d.scale = Float(l.scale); d.hook = hookPoint(min(order.count, l.slots - 1)) }
        SCNTransaction.commit()
        focusLifted()       // new parts replace a lifted key's close-up ones
        #if DEV
        Self.mark("applied \(names.count) keys, \(shapes.count) shapes, \(tags.count) tags, fixtures \(fx != nil)")
        #endif
        guard first else { wake(); return }
        ready = true
        #if DEV
        Self.mark("parts built")
        #endif
        frame(CACurrentMediaTime())     // everything in place before anything is drawn
        view.scene = scene; view.pointOfView = camera
        view.prepare([scene]) { [weak self] _ in DispatchQueue.main.async {
            #if DEV
            Self.mark("prepared")
            #endif
            self?.wake()
        } }
    }

    private func hookPoint(_ i: Int) -> V3 {
        let c = layout.cell(i), s = Float(layout.scale)
        return V3(Float(c.midX - layout.size.width / 2), Float(layout.size.height / 2 - (c.minY + RackSize.hookY * layout.scale)), 24 * s)
    }
    private func discard(_ r: Rig) { r.key.removeFromParentNode(); r.tag.removeFromParentNode(); r.note.removeFromParentNode() }

    /// The unlabeled key that takes shape beside the card while someone adds one.
    func draft(_ name: String?) {
        guard let name, let w = want else { drafting = nil; if let d = rigs.removeValue(forKey: Self.draftName) { d.gone = true; leaving.append(d) }; wake(); return }
        let n = KeyFile.validName(name) ? name : ""
        guard drafting != n else { return }; drafting = n
        let style = RackKeyStyle.of(n, metal: w.look.metal), scale = layout.liftedKey.scale * w.px
        RackStore.build { RackBuilder.closeup(n, style, nil, pixels: scale) } then: { [weak self] c in
            guard let self, !self.closed, self.drafting == n else { return }      // typed past it already
            let old = self.rigs[Self.draftName], d = old ?? Rig(Self.draftName)
            if old == nil {
                d.scale = Float(self.layout.scale); d.hook = self.hookPoint(min(self.order.count, self.layout.slots - 1))
                d.lift = self.still ? 1 : 0.55; self.wall.addChildNode(d.key); self.rigs[Self.draftName] = d
            } else if d.style != style, !self.still { d.vel += self.gentle ? 0.5 : 1.3 }
            d.style = style; d.wear(c); self.wake()
        }
    }
    private var drafting: String?

    // MARK: motion

    func pointerMoved(_ p: CGPoint?) {
        let now = CACurrentMediaTime()
        guard let p else { pointer = nil; lookTo = .zero; wake(); return }
        if let q = pointer, now - pointerT < 0.15, now > pointerT, lifted == nil, !still {
            let v = Float((p.x - q.x) / (now - pointerT)), s = layout.scale, push: Float = gentle ? 0.4 : 1
            for (i, n) in order.enumerated() {
                guard let r = rigs[n], r.lift < 0.05 else { continue }
                let c = layout.cell(i).offsetBy(dx: 0, dy: -scroll), hx = c.midX, hy = c.minY + RackSize.hookY * s
                guard p.y > hy, p.y < hy + 176 * s, min(p.x, q.x) - 24 * s < hx, max(p.x, q.x) + 24 * s > hx else { continue }
                let lever = Float((p.y - hy) / (176 * s))
                r.vel += push * max(-0.9, min(0.9, v * 0.00075 * (0.3 + lever))); r.vel = max(-1.7 * push, min(1.7 * push, r.vel))
            }
        }
        pointer = p; pointerT = now
        if !still { lookTo = SIMD2(Float(p.x / layout.size.width - 0.5), Float(0.5 - p.y / layout.size.height)) * (gentle ? 0.4 : 1); wake() }
    }
    func scrolled(_ v: CGFloat) {
        guard v != scroll else { return }; scroll = v; wake()
        let r = Int(v / layout.cellH * 2); if r != row { row = r; refresh() }
    }

    private var visible: Bool { view?.window?.occlusionState.contains(.visible) == true }
    private func visibilityChanged() { if visible { wake() } else { stop() } }
    private func stop() { link?.invalidate(); link = nil }

    func wake() {
        idleTicks = 0
        guard ready, !closed, view.scene != nil, view.window != nil else { return }
        guard visible else { return drawHidden() }
        guard link == nil else { return }
        let l = view.displayLink(target: self, selector: #selector(tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)
        l.add(to: .main, forMode: .common); link = l; last = 0
    }

    /// macOS draws nothing for a covered window. So that uncovering it (or capturing it) never shows an empty wall,
    /// settle everything at once and leave a photograph in place.
    private func drawHidden() {
        guard !hiddenDraw else { return }; hiddenDraw = true
        #if DEV
        let wait = RackHarness.on ? 0.05 : 0.8
        #else
        let wait = 0.8      // a window that's just opening counts as covered for a moment
        #endif
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            self.hiddenDraw = false
            guard !self.closed, self.view.window != nil else { return }
            if self.visible { return self.wake() }
            self.rushing = true; for _ in 0..<60 where self.frame(CACurrentMediaTime()) {}; self.rushing = false
            #if DEV
            if !RackHarness.live, let p = RackHarness.probe { self.probe(p) }
            #endif
            let i = self.photo ?? NSImageView(frame: self.view.bounds)
            i.image = self.view.snapshot(); i.imageScaling = .scaleAxesIndependently; i.autoresizingMask = [.width, .height]; i.frame = self.view.bounds
            if self.photo == nil { self.view.addSubview(i); self.photo = i }
            self.sinceReveal = 0; self.reveal()
        }
    }
    private var rushing = false
    private func reveal() {
        guard let f = onReady else { return }; onReady = nil; f()
        #if DEV
        Self.mark("first picture")
        #endif
    }

    @objc private func tick(_ l: CADisplayLink) {
        let busy = frame(l.timestamp)
        view.needsDisplay = true     // SceneKit doesn't notice every change on its own, so ask for exactly one frame per tick
        sinceReveal += 1
        if sinceReveal == 2 { reveal() }
        if sinceReveal > 3, photo != nil { photo?.removeFromSuperview(); photo = nil }
        #if DEV
        frames += 1
        #endif
        if busy || sinceReveal < 5 { idleTicks = 0 } else { idleTicks += 1; if idleTicks > 3 { stop()
            #if DEV
            if RackHarness.live { Self.mark("idle after \(frames) frames, drawn \(counter.drawn)"); frames = 0 }
            #endif
        } }
    }

    /// Moves everything on by one step. Returns whether anything is still moving.
    @discardableResult private func frame(_ now: CFTimeInterval) -> Bool {
        let dt = last == 0 ? 1 / 30 : Float(min(0.05, max(0, now - last))), calm = still || rushing; last = now
        var busy = false
        SCNTransaction.begin(); SCNTransaction.animationDuration = 0; SCNTransaction.disableActions = true
        let up = lifted.flatMap { rigs[$0] } ?? rigs[Self.draftName]
        let lookGoal = up == nil && !calm ? lookTo : .zero, dl = lookGoal - look
        if simd_length(dl) > 0.0008 { look = calm ? lookGoal : look + dl * (1 - exp(-7 * dt)); busy = true } else { look = lookGoal }
        let near = 24 * Float(layout.scale)
        camera.simdPosition = V3(look.x * 74, look.y * 46, dist + near)
        camera.simdLook(at: V3(0, 0, near))
        wall.simdPosition = V3(0, Float(scroll), 0)
        let tk = up == nil || calm ? .zero : lookTo
        if simd_length(tk - turnKey) > 0.001 { turnKey = calm ? tk : turnKey + (tk - turnKey) * (1 - exp(-8 * dt)); busy = true }

        for r in Array(rigs.values) + leaving where r.near { step(r, dt, near, calm, &busy) }
        leaving.removeAll { r in
            guard r.fall < -Float(layout.size.height) * 1.2 || calm || (r.name == Self.draftName && r.lift < 0.02) else { return false }
            discard(r); return true
        }

        let depth = min(1, max(0, (Array(rigs.values) + leaving).map(\.lift).max() ?? 0))
        veil.isHidden = depth < 0.01; veil.opacity = CGFloat(depth) * 0.5
        let c = camera.camera!, soft = depth > 0.02
        if c.wantsDepthOfField != soft { c.wantsDepthOfField = soft }
        if soft { c.focusDistance = CGFloat(dist - 300 * depth); c.fStop = 0.0002; c.focalBlurSampleCount = 24; c.apertureBladeCount = 7 }

        let open: Float = shown ? 1 : 0
        if abs(open - shut) > 0.001 { shut += (open - shut) * (calm ? 1 : 1 - exp(-(gentle ? 8 : 15) * dt)); busy = true } else { shut = open }
        kit?.shutter.simdScale = V3(1 - 0.945 * shut, 1, 1)
        for (i, b) in (kit?.buttons ?? []).enumerated() { let t: Float = pressed == i ? 1.2 : 3; if b.simdPosition.z != t { b.simdPosition.z = t } }
        SCNTransaction.commit()
        #if DEV
        if RackHarness.on, !rushing, let p = RackHarness.probe, lifted != nil || !leaving.isEmpty { probe(p) }
        #endif
        if let r = up, !settled, abs(1 - r.lift) < 0.012, abs(r.liftV) < 0.15 { settled = true; onSettle?(true) }
        return busy
    }

    private func step(_ r: Rig, _ dt: Float, _ near: Float, _ calm: Bool, _ busy: inout Bool) {
        let up = r.name == Self.draftName ? !r.gone : r.name == lifted
        // Lift: a firm spring, a touch under critical so it lands with weight. Gentle is slower and never overshoots.
        let goal: Float = up ? 1 : 0
        if calm { if r.lift != goal { r.lift = goal; r.liftV = 0; busy = true } }
        else if abs(goal - r.lift) > 0.0008 || abs(r.liftV) > 0.004 {
            let (k, d): (Float, Float) = gentle ? (90, 21) : (230, 27)
            for _ in 0..<3 { let h = dt / 3; r.liftV += ((goal - r.lift) * k - r.liftV * d) * h; r.lift += r.liftV * h }
            busy = true
        } else { r.lift = goal; r.liftV = 0 }
        if r.lift == 0 { r.turn = 1; if r.close, !up { r.plainAgain() } }
        let chosen: Float = r.name == selected && lifted == nil ? 1 : 0
        if abs(chosen - r.sel) > 0.002 { r.sel += (chosen - r.sel) * (calm ? 1 : 1 - exp(-14 * dt)); busy = true } else { r.sel = chosen }

        // Swing: key on the hook, tag on the key.
        let rest = r.rest * (1 - min(1, max(0, r.lift)))
        if calm { if r.ang != rest || r.vel != 0 { busy = true }; r.vel = 0; r.ang = rest; r.tagVel = 0; r.tagAng = 0; r.drop = 0 }
        else if abs(r.vel) > 0.010 || abs(r.ang - rest) > 0.0018 || abs(r.tagVel) > 0.012 || abs(r.tagAng) > 0.0018 {
            let drag: Float = gentle ? 2.8 : 1.9
            for _ in 0..<3 {
                let h = dt / 3, acc = -(r.ang - rest) * 34 - r.vel * (drag + 8 * r.lift)
                r.vel += acc * h; r.ang += r.vel * h
                r.tagVel += (-r.tagAng * 62 - r.tagVel * 2.6 - acc * 0.55) * h; r.tagAng += r.tagVel * h
            }
            busy = true
        } else { r.vel = 0; r.ang = rest; r.tagVel = 0; r.tagAng = 0 }
        if r.gone && r.name != Self.draftName { r.fallV -= 2600 * dt; r.fall += r.fallV * dt; busy = true }
        if r.drop > 0 { r.drop = max(0, r.drop - dt * (gentle ? 1.8 : 3.2)); busy = true }

        let l = layout, s = r.scale * (1 + 0.045 * r.sel), z: Float = 300
        let mag = (dist - z) / dist     // shrink, so on-screen size is exact at the lifted depth
        func world(_ x: CGFloat, _ yy: CGFloat) -> V3 { V3(Float(x - l.size.width / 2) * mag, Float(l.size.height / 2 - yy) * mag - Float(scroll), z + near) }
        let e = min(1.02, max(0, r.lift)), arc = sin(min(1, e) * .pi), hold = r.drop * r.drop
        let hook = r.hook + V3(0, r.fall + hold * 26, (10 * r.sel + hold * 60) * r.scale)
        let lk = l.liftedKey
        r.key.simdPosition = hook + (world(lk.x, lk.top) - hook) * e + V3(0, arc * 26, arc * 30)
        r.key.simdScale = V3(repeating: s + (Float(lk.scale) * mag - s) * e)
        let yaw = (-0.40 + turnKey.x * 0.9) * e, pitch = -turnKey.y * 0.35 * e
        r.key.simdOrientation = simd_quatf(angle: r.ang + 0.07 * e, axis: V3(0, 0, 1)) * simd_quatf(angle: yaw, axis: V3(0, 1, 0)) * simd_quatf(angle: pitch, axis: V3(1, 0, 0))

        guard r.name != Self.draftName else { return }
        let q = simd_quatf(angle: r.ang, axis: V3(0, 0, 1)), ta = r.ang + r.tagAng - r.rest * 0.45
        let tq = simd_quatf(angle: ta * max(0, 1 - e), axis: V3(0, 0, 1))
        let hang = hook + q.act(V3(0, KeyModel.neck * s, 7.5 * s)) + tq.act(V3(0, -(RackSize.tagH / 2 + 11) * s, 0))
        let t = l.tagRect, S = Float(t.width) / RackSize.tagW * mag
        r.tag.simdPosition = hang + (world(t.midX, t.midY) - hang) * e + V3(0, arc * 18, arc * 40)
        r.tag.simdScale = V3(repeating: s + (S - s) * e)
        r.tag.simdOrientation = tq * simd_quatf(angle: .pi * e * r.turn, axis: V3(0, 1, 0))
        r.rim.isHidden = r.sel < 0.02 || e > 0.3
        r.rim.simdScale = V3(1, 1, max(0.05, r.sel))
        r.cord.isHidden = e > 0.08
        if let i = order.firstIndex(of: r.name), let p = fixtures?.plates, i < p.count { p[i].geometry?.firstMaterial?.setValue(NSNumber(value: r.sel * 0.42), forKey: "lit") }
        // Note: tucked over the bit, swinging with the key.
        if r.status?.kind == .format {
            r.note.simdPosition = hook + q.act(V3((r.rest < 0 ? -4 : 4) * s, -143.5 * s, 10 * s)); r.note.simdScale = V3(repeating: s)
            r.note.simdOrientation = simd_quatf(angle: r.ang * 0.35 + (r.rest < 0 ? 0.09 : -0.09), axis: V3(0, 0, 1)); r.note.opacity = CGFloat(max(0, 1 - e * 5))
        }
        guard let kit else { return }
        if e > 0.02 && !r.gone && r.turn == 1 && (up || kit.node.parent === r.tag) {
            if kit.node.parent !== r.tag { kit.node.removeFromParentNode(); r.tag.addChildNode(kit.node) }
            kit.node.isHidden = false; slack.isHidden = false; drawSlack(r, e)
        } else if kit.node.parent === r.tag { kit.node.removeFromParentNode(); kit.node.isHidden = true; slack.isHidden = true }
    }

    /// The cord between a lifted key and its tag, rebuilt as they move apart.
    private func drawSlack(_ r: Rig, _ e: Float) {
        let k = r.key.simdTransform, t = r.tag.simdTransform
        func pt(_ m: simd_float4x4, _ v: V3) -> V3 { let q = m * SIMD4(v, 1); return V3(q.x, q.y, q.z) }
        let ks = r.key.simdScale.x, a = pt(k, V3(3, KeyModel.neck - 8, 4.6)), b = pt(t, V3(0, RackSize.tagH / 2 - 6, -2.4)), d = b - a
        let c1 = a + V3(d.x * 0.28, 62 * e, 34 * e), c2 = b + V3(-d.x * 0.30, 128 * e, 22 * e)
        let pts = (0...40).map { i -> V3 in
            let f = Float(i) / 40, u = 1 - f, p = a * (u * u * u) + c1 * (3 * u * u * f)
            return p + c2 * (3 * u * f * f) + b * (f * f * f)
        }
        var m = Mesh(); m.tube(pts, closed: false, axis: simd_normalize(V3(0.02, 0.03, 1)), r: 1.1 * (r.scale + (1.7 - r.scale) * e), sides: 12)
        // The loop around the neck of the key
        let n = Shape2.circle(5.0, n: 28).map { pt(k, V3($0.x, KeyModel.neck - 8, $0.y)) }
        m.tube(n, closed: true, axis: simd_normalize(V3(k.columns.1.x, k.columns.1.y, k.columns.1.z)), r: ks * 0.8, sides: 10)
        slack.geometry = m.geometry([cordMat])
    }
    private lazy var cordMat = Mats.pbr(NSColor(hex: 0x4A2B16), metal: 0, rough: 0.75)

    #if DEV
    private var probed = 0
    /// Saves frames caught in motion.
    private func probe(_ path: String) {
        probed += 1
        if [2, 4, 6, 9].contains(probed), let t = view.snapshot().tiffRepresentation, let b = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) { try? b.write(to: URL(fileURLWithPath: "\(path)-\(probed).png")) }
    }
    #endif
}

struct RackView: NSViewRepresentable {
    let rack: RackScene, want: RackScene.Want      // passed here because onChange skips values that change twice in one frame
    func makeNSView(context: Context) -> SCNView { rack.view ?? QuietSCNView() }
    func updateNSView(_ v: SCNView, context: Context) { rack.show(want) }
}

#if DEV
/// Counts frames SceneKit really draws, for measuring.
private final class DrawCounter: NSObject, SCNSceneRendererDelegate, @unchecked Sendable {
    var drawn = 0
    func renderer(_ r: SCNSceneRenderer, didRenderScene s: SCNScene, atTime t: TimeInterval) { drawn += 1 }
}
#endif
