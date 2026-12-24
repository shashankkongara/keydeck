import AppKit
import Metal
import QuartzCore
import SwiftUI
import simd

/// What the sky should be showing. Views change this; the sky eases towards it.
struct SkyState: Equatable {
    struct World: Equatable { let name: String, title: String, status: OrbitKeyStatus }
    enum Focus: Equatable { case all, key(String), draft }
    /// The settings that change how the sky is drawn.
    struct Look: Equatable {
        var lettering = "theme", scale = 1.0, gentle = false
        var speed: Float = 1, stars: Float = 1
        var lines = "trails", sun = "warm", status = "all", detail = "high"
    }
    var look = Look()
    var worlds: [World] = []
    var focus: Focus = .all
    var hovered: String?
    var fading: String?            // waiting for a delete to be confirmed
    var clearing: String?          // being given a key that looks right
    var draftName = ""
    var draftForm: Float = 0
    var left: CGFloat = 180        // width of the index
    var readout: CGFloat = 340     // right edge of the text column
    var calm = false
    var active = true
}

private struct CamU { var right, up, back, pos, vp, misc: SIMD4<Float> }
private struct BodyU { var rect, view, light, ax, ay, az, c0, c1, c2, c3, atmo, ring, fx: SIMD4<Float> }
private struct PathU { var a, b, color, own: SIMD4<Float> }
private struct TagU { var rect, uv, color, vp: SIMD4<Float> }

/// The sun's edge, middle, spots and glow, and the light it throws on the worlds.
private struct SunLight {
    var edge, core, spot, glow, light: SIMD4<Float>; var size: Float
    static func named(_ s: String) -> SunLight {
        switch s {
        case "white": .init(edge: [0.90, 0.94, 1, 0], core: [1, 1, 1, 0], spot: [0.55, 0.56, 0.62, 0], glow: [0.80, 0.87, 1, 0], light: [0.97, 1, 1.06, 0], size: 0.94)
        case "red": .init(edge: [0.80, 0.17, 0.04, 0], core: [1, 0.46, 0.20, 0], spot: [0.34, 0.18, 0.12, 0], glow: [0.88, 0.24, 0.08, 0], light: [1.14, 0.76, 0.55, 0], size: 0.80)
        case "blue": .init(edge: [0.40, 0.60, 1, 0], core: [0.84, 0.92, 1, 0], spot: [0.66, 0.74, 0.92, 0], glow: [0.30, 0.50, 1, 0], light: [0.80, 0.96, 1.28, 0], size: 1)
        default: .init(edge: [1, 0.86, 0.66, 0], core: [1, 0.93, 0.80, 0], spot: [0.52, 0.36, 0.24, 0], glow: [1, 0.72, 0.44, 0], light: [1, 1, 1, 0], size: 1)
        }
    }
    /// Moves part of the way to another sun. Returns false once there.
    mutating func ease(to t: SunLight, _ k: Float) -> Bool {
        let far = simd_length(core - t.core) + simd_length(glow - t.glow) + simd_length(light - t.light) + abs(size - t.size)
        if far < 0.004 || k >= 1 { self = t; return false }
        edge += (t.edge - edge) * k; core += (t.core - core) * k; spot += (t.spot - spot) * k; glow += (t.glow - glow) * k; light += (t.light - light) * k; size += (t.size - size) * k
        return true
    }
}

// MARK: - Metal

final class SkyRenderer {
    let device: MTLDevice, queue: MTLCommandQueue
    fileprivate let body, sun, star, path, tag, logo: MTLRenderPipelineState
    static let format = MTLPixelFormat.bgra8Unorm_srgb

    init?() {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { return nil }
        do {
            let lib = try d.makeLibrary(source: OrbitShaders.source, options: nil)
            func pipe(_ v: String, _ f: String) throws -> MTLRenderPipelineState {
                let p = MTLRenderPipelineDescriptor(); p.vertexFunction = lib.makeFunction(name: v); p.fragmentFunction = lib.makeFunction(name: f)
                let c = p.colorAttachments[0]!; c.pixelFormat = Self.format; c.isBlendingEnabled = true
                c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha
                c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                return try d.makeRenderPipelineState(descriptor: p)
            }
            body = try pipe("bodyV", "bodyF"); sun = try pipe("bodyV", "sunF"); star = try pipe("starV", "starF"); path = try pipe("pathV", "pathF"); tag = try pipe("tagV", "tagF"); logo = try pipe("tagV", "logoF")
        } catch { return nil }
        device = d; queue = q
    }

    /// A small still picture of a world, for the index.
    func portrait(_ s: WorldSpec, storm: Bool, points: CGFloat, scale: CGFloat = 2) -> NSImage? {
        let px = Int(points * scale), rowBytes = (px * 4 + 255) & ~255
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.format, width: px, height: px, mipmapped: false)
        td.usage = .renderTarget; td.storageMode = .private
        guard let t = device.makeTexture(descriptor: td), let buf = device.makeBuffer(length: rowBytes * px, options: .storageModeShared), let cb = queue.makeCommandBuffer() else { return nil }
        let rp = MTLRenderPassDescriptor(); rp.colorAttachments[0].texture = t; rp.colorAttachments[0].loadAction = .clear; rp.colorAttachments[0].storeAction = .store
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return nil }
        let half = Float(px) / 2, r = half / (s.kind == .ringed ? 2.0 : 1.06)
        var u = Self.uniforms(s, center: SIMD2(half, half), radius: r, viewport: SIMD2(half * 2, half * 2), time: 0,
                              light: simd_normalize(SIMD3(-0.55, 0.45, 0.72)), fill: 0.10, pole: simd_normalize(SIMD3(sin(-s.tilt), cos(s.tilt), 0.36)), spin: s.seed, storm: storm ? 1 : 0, form: 1, alpha: 1, flash: 0)
        e.setRenderPipelineState(body); e.setVertexBytes(&u, length: MemoryLayout<BodyU>.stride, index: 0); e.setFragmentBytes(&u, length: MemoryLayout<BodyU>.stride, index: 0)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4); e.endEncoding()
        guard let b = cb.makeBlitCommandEncoder() else { return nil }
        b.copy(from: t, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: px, height: px, depth: 1), to: buf, destinationOffset: 0, destinationBytesPerRow: rowBytes, destinationBytesPerImage: rowBytes * px)
        b.endEncoding(); cb.commit(); cb.waitUntilCompleted()
        let data = Data(bytes: buf.contents(), count: rowBytes * px)
        guard let prov = CGDataProvider(data: data as CFData),
              let cg = CGImage(width: px, height: px, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: prov, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: points, height: points))
    }

    fileprivate static func uniforms(_ s: WorldSpec, center: SIMD2<Float>, radius r: Float, viewport: SIMD2<Float>, time: Float, light: SIMD3<Float>, fill: Float,
                                     pole: SIMD3<Float>, spin: Float, storm: Float, form: Float, alpha: Float, flash: Float, sunlight: SIMD4<Float> = [1, 1, 1, 0]) -> BodyU {
        let y = simd_normalize(pole), ref = abs(y.z) < 0.9 ? SIMD3<Float>(0, 0, 1) : SIMD3(1, 0, 0)
        let e1 = simd_normalize(simd_cross(y, ref)), e2 = simd_cross(e1, y), c = cos(spin), n = sin(spin)
        let air = linear(s.air), reach = form < 0.999 ? max(2.5, s.reach) : s.reach
        func lit(_ i: Int) -> SIMD4<Float> { var c = linear(s.colors[i]); c.w = sunlight[i]; return c }
        return BodyU(rect: SIMD4(center.x, center.y, r * reach + 2, r), view: SIMD4(viewport.x, viewport.y, time, log2(max(r, 1))),
                     light: SIMD4(light, fill), ax: SIMD4(e1 * c + e2 * n, Float(s.kind.rawValue)), ay: SIMD4(y, s.seed), az: SIMD4(e2 * c - e1 * n, 0),
                     c0: lit(0), c1: lit(1), c2: lit(2), c3: lit(3),
                     atmo: SIMD4(air.x, air.y, air.z, s.airStrength), ring: s.ring, fx: SIMD4(storm, form, alpha, flash))
    }
}

// MARK: - Moving values

private struct Eased {
    var x: Float, v: Float = 0
    init(_ x: Float) { self.x = x }
    /// Critically damped, so it can be redirected mid-flight without a jolt.
    mutating func step(_ to: Float, _ w: Float, _ dt: Float) {
        let d = x - to, e = exp(-w * dt), t = (v + w * d) * dt
        x = to + (d + t) * e; v = (v - w * t) * e
        if abs(x - to) < 1e-4 * max(1, abs(to)), abs(v) < 1e-3 * max(1, abs(to)) { x = to; v = 0 }
    }
    mutating func snap(_ to: Float) { x = to; v = 0 }
}

private final class Body {
    let name: String; var spec: WorldSpec; var world: SkyState.World?
    var a = Eased(100), phase = Eased(0), radius = Eased(20), hover = Eased(0), form = Eased(1), alpha = Eased(1), storm = Eased(0), dim = Eased(0), named = Eased(1)
    var orbit = Orbit(); var nudge = SIMD3<Float>(0, 0, 0)      // what remains of the way from its last orbit
    var spin: Float; var leaving = false; var placed = false; var clash = false
    var screen = SIMD2<Float>(0, 0), px: Float = 0, depth: Float = 1, tagRect = CGRect.zero
    init(_ n: String) { name = n; spec = WorldSpec.of(n); spin = spec.seed * 2 }
}

/// Where a name's parts are in the textures, and their sizes in points.
private struct Label {
    var title: CGRect, status: CGRect, mark: CGRect?, logo: CGRect?
    var logoSide: Float
    var size: SIMD2<Float> { SIMD2(Float(title.width), Float(title.height)) }
    var statusSize: SIMD2<Float> { SIMD2(Float(status.width), Float(status.height)) }
    var lead: Float { logo == nil ? 0 : logoSide + 3 }                         // room for the logo before the words
    var trail: Float { mark.map { Float($0.width) + 3 } ?? 0 }                 // room for a warning sign after a lone name
    func half(_ two: Bool) -> SIMD2<Float> {
        two ? SIMD2(lead + max(size.x, statusSize.x), size.y + statusSize.y) / 2 : SIMD2(lead + size.x + trail, max(size.y, logo == nil ? 0 : logoSide)) / 2
    }
}

// MARK: - The view

final class SkyNSView: NSView {
    var onHover: ((String?) -> Void)?, onPick: ((String) -> Void)?, onKey: ((NSEvent) -> Bool)?, onReady: ((SkyRenderer?) -> Void)?
    private var renderer: SkyRenderer?
    private var state = SkyState()
    private var bodies: [String: Body] = [:]
    private var draft = Body("NEW_KEY")
    private var plan = SkyPlan(), planned = false, planToken = 0, planSize = CGSize.zero, planNames: [String] = []
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var time: Float = 0, course: Float = 0
    private var rate = Eased(1), reveal = Eased(0)
    private var tx = Eased(0), ty = Eased(0), tz = Eased(0), dist = Eased(log(1000)), yaw = Eased(0), pitch = Eased(0.5), roll = Eased(0), ox = Eased(0), oy = Eased(0), near = Eased(0)
    private var atlas: MTLTexture?, logos: MTLTexture?, labels: [String: Label] = [:], atlasSize = CGSize.zero
    private let metal = CAMetalLayer()
    private var focusBody: Body?
    private var zoom = Eased(log(1000)), sunSize = Eased(50)      // eased, so a new plan never jumps
    private var sun = SunLight.named("warm")
    private var labelLimit: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true; layerContentsRedrawPolicy = .never
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let r = SkyRenderer()
            DispatchQueue.main.async { self?.ready(r) }
        }
    }
    required init?(coder: NSCoder) { nil }
    override func makeBackingLayer() -> CALayer { metal }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }

    private func ready(_ r: SkyRenderer?) {
        renderer = r; onReady?(r)
        guard let r else { return }
        metal.device = r.device; metal.pixelFormat = SkyRenderer.format; metal.framebufferOnly = true; metal.isOpaque = true
        sun = .named(state.look.sun)
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB); metal.maximumDrawableCount = 3
        metal.backgroundColor = CGColor(gray: 0, alpha: 1)
        resized(); makeAtlas(); replan(); wake()
    }

    // MARK: changes from outside

    func apply(_ s: SkyState) {
        guard s != state else { return }
        let old = state; state = s
        if s.worlds != old.worlds {
            let names = Set(s.worlds.map(\.name))
            for w in s.worlds {
                let b = bodies[w.name] ?? { let b = Body(w.name); bodies[w.name] = b; if planned { b.form = Eased(0.02) }; return b }()
                b.world = w; b.leaving = false
            }
            for (n, b) in bodies where !names.contains(n) { b.leaving = true }
        }
        let retext = s.worlds != old.worlds || s.look.lettering != old.look.lettering || s.look.scale != old.look.scale
        if retext { makeAtlas() }
        if retext && s.worlds.sorted(by: { $0.name < $1.name }) != old.worlds.sorted(by: { $0.name < $1.name }) || s.look.lettering != old.look.lettering || s.look.scale != old.look.scale
            || s.look.status != old.look.status || s.left != old.left { replan() }
        if s.draftName != old.draftName { draft.spec = s.draftName.isEmpty ? SkyNSView.dust : WorldSpec.of(s.draftName) }
        if s.focus == .draft, old.focus != .draft { draft.form = Eased(s.draftForm); draft.spin = 1 }
        wake()
    }
    private static let dust: WorldSpec = { var w = WorldSpec.of("GITHUB"); w.colors = [0x8A7867, 0x5B4A3D, 0xC9B7A0, 0]; w.airStrength = 0; w.size = 0.9; return w }()

    // MARK: size and layout

    private var fine: Float = 1
    private var scale: Float { Float(window?.backingScaleFactor ?? 2) }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); resized(); if s != planSize { replan() }; wake() }
    override func viewDidChangeBackingProperties() { resized(); makeAtlas(); wake() }
    private func resized() {
        // Close to a world there are no names to keep sharp, so lower detail also means fewer pixels.
        fine = near.x < 0.6 || state.look.detail == "high" ? 1 : state.look.detail == "medium" ? 0.72 : 0.5
        let s = CGFloat(scale * fine); metal.contentsScale = s
        let d = CGSize(width: max(1, bounds.width * s), height: max(1, bounds.height * s)); if metal.drawableSize != d { metal.drawableSize = d }
    }

    private func replan() {
        guard bounds.width > 50, bounds.height > 50, !labels.isEmpty || state.worlds.isEmpty else { return }
        if abs(widestLabel - labelLimit) > 1 { makeAtlas() }
        planToken += 1; let token = planToken, was = planned ? plan : nil, allow = state.look.status == "all" ? 2 : state.look.status == "problems" ? 1 : 0
        let items = state.worlds.map { w -> SkyPlan.Item in
            let s = WorldSpec.of(w.name), l = labels[w.name]
            return .init(name: w.name, size: s.size, reach: s.reach, alone: l?.half(false) ?? SIMD2(50, 8), full: l?.half(true) ?? SIMD2(50, 16), warn: w.status.tone == .warning)
        }
        let area = CGRect(x: state.left + 10, y: 26, width: bounds.width - state.left - 26, height: bounds.height - 44)
        let wait = planned ? 0.12 : 0
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, token == self.planToken else { return }
            let began = CACurrentMediaTime(), p = SkyPlan.make(items, area: area, allow: allow, was: was)
            DispatchQueue.main.async {
                guard token == self.planToken else { return }
                self.plan = p; self.planSize = self.bounds.size
                #if DEV
                OrbitHarness.note("planned in \(Int((CACurrentMediaTime() - began) * 1000)) ms"); OrbitHarness.planned(p)
                #endif
                for (n, o) in p.orbits {
                    guard let b = self.bodies[n] else { continue }
                    let from = self.position(b), turned = b.orbit.w - o.w; b.orbit = o
                    if !b.placed || !self.planned { b.placed = true; b.a.snap(o.a); b.phase.snap(o.phase); b.radius.snap(p.radii[n]!) }
                    else { b.phase.x = o.phase + remainder(b.phase.x + turned - o.phase, 2 * .pi); b.nudge = .zero; b.nudge = from - self.position(b) }
                }
                if !self.planned { self.planned = true; self.snapCamera() }
                self.wake()
            }
        }
    }

    // MARK: names

    private var widestLabel: CGFloat {
        let n = state.worlds.count, room = max(200, bounds.width - state.left)
        return min(n > 12 ? 118 : 200, room * (n > 12 ? 0.20 : n <= 4 ? 0.36 : room < 640 ? 0.225 : 0.27))
    }

    /// Names are drawn once into a texture, then only moved. Each is measured by its real ink, so no font is clipped or runs into another.
    private func makeAtlas() {
        guard let renderer else { return }
        labelLimit = widestLabel
        let s = CGFloat(scale), width: CGFloat = 900; var x: CGFloat = 2, y: CGFloat = 2, row: CGFloat = 0
        labels = [:]
        struct Job { let line: CTLine?, icon: NSImage?, rect: CGRect, base: CGPoint }
        var jobs: [Job] = [], marks: [String] = []
        func add(_ text: String, _ font: NSFont, _ icon: NSImage?, _ limit: CGFloat) -> CGRect {
            let iw = icon.map { $0.size.width + (text.isEmpty ? 0 : 4) } ?? 0
            var line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.white]))
            if CTLineGetTypographicBounds(line, nil, nil, nil) > limit - iw {
                line = CTLineCreateTruncatedLine(line, limit - iw, .end, CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: [.font: font, .foregroundColor: NSColor.white]))) ?? line
            }
            let wide = CTLineGetTypographicBounds(line, nil, nil, nil); var ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            if ink.isNull || ink.isInfinite { ink = .zero }
            let em = font.pointSize, up = max(ink.maxY, min(font.ascender, em * 0.98)), down = max(-ink.minY, min(-font.descender, em * 0.24)), left = min(0, ink.minX)
            let tw = text.isEmpty ? 0 : max(wide, ink.maxX) - left, w = ceil(tw + iw) + 4, h = ceil(max(text.isEmpty ? 0 : up + down, icon?.size.height ?? 0))
            if x + w > width { x = 2; y += row + 3; row = 0 }
            let r = CGRect(x: x, y: y, width: w, height: h); x += w + 3; row = max(row, h)
            jobs.append(Job(line: text.isEmpty ? nil : line, icon: icon, rect: r, base: CGPoint(x: r.minX + 2 + iw - left, y: r.midY + (up - down) / 2))); return r
        }
        let titleFont = OrbitType.ns(.label, state.worlds.count > 12 ? 12 : 13.5, .medium), statusFont = OrbitType.ns(.label, 11.5), big = CGFloat(state.look.scale)
        for w in state.worlds {
            func icon(_ size: CGFloat) -> NSImage? {
                w.status.symbol == "circle" ? nil : NSImage(systemSymbolName: w.status.symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size * big, weight: .semibold))
            }
            let t = add(w.title, titleFont, nil, labelLimit), u = add(w.status.short, statusFont, icon(9), labelLimit * 1.3), m = w.status.tone == .warning ? add("", statusFont, icon(10), 40) : nil
            let side = (15 * big).rounded(); var g: CGRect?
            if BrandIcons.has(w.name) { g = CGRect(x: CGFloat(marks.count) * (side + 2) + 1, y: 1, width: side, height: side); marks.append(w.name) }
            labels[w.name] = Label(title: t, status: u, mark: m, logo: g, logoSide: Float(side))
        }
        makeLogos(marks, renderer, s, (15 * big).rounded())
        atlasSize = CGSize(width: width, height: y + row + 4)
        let pw = Int(width * s), ph = Int(atlasSize.height * s)
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.translateBy(x: 0, y: CGFloat(ph)); ctx.scaleBy(x: s, y: -s)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        for j in jobs {
            if let i = j.icon {
                let r = CGRect(x: j.rect.minX + 2, y: j.rect.midY - i.size.height / 2, width: i.size.width, height: i.size.height)
                ctx.saveGState(); ctx.clip(to: r); i.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                ctx.setBlendMode(.sourceAtop); ctx.setFillColor(.white); ctx.fill(r); ctx.restoreGState()
            }
            if let l = j.line { ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1); ctx.textPosition = j.base; CTLineDraw(l, ctx) }
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let raw = ctx.data else { return }
        // White letters are already right. Only colored pixels, from an emoji, need converting to linear light.
        let p = raw.assumingMemoryBound(to: UInt8.self), end = pw * ph * 4; var i = 0
        while i < end {
            let a = p[i + 3]
            if a != 0, p[i] != a || p[i + 1] != a || p[i + 2] != a {
                for c in 0..<3 { let v = min(1, Float(p[i + c]) / Float(a)); p[i + c] = UInt8(min(255, Self.toLinear(v) * Float(a) + 0.5)) }
            }
            i += 4
        }
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: pw, height: ph, mipmapped: false)
        guard let t = renderer.device.makeTexture(descriptor: td) else { return }
        t.replace(region: MTLRegionMake2D(0, 0, pw, ph), mipmapLevel: 0, withBytes: raw, bytesPerRow: pw * 4); atlas = t
    }
    private static func toLinear(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }

    private var logoSize = CGSize(width: 1, height: 1)
    /// One strip of logos at their exact size in pixels, converted so their edges blend cleanly.
    private func makeLogos(_ names: [String], _ renderer: SkyRenderer, _ s: CGFloat, _ points: CGFloat) {
        logos = nil; guard !names.isEmpty else { return }
        let side = Int((points * s).rounded()), cell = points + 2
        let w = Int(cell * CGFloat(names.count) * s) + 2, h = Int(cell * s) + 2; logoSize = CGSize(width: CGFloat(w) / s, height: CGFloat(h) / s)
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: w, height: h, mipmapped: false)
        guard let t = renderer.device.makeTexture(descriptor: td) else { return }
        let table = (0..<256).map { Self.toLinear(Float($0) / 255) }
        var strip = [Float16](repeating: 0, count: w * h * 4)
        for (i, n) in names.enumerated() {
            guard let img = BrandIcons.pixels(for: n, style: BrandIcons.visibleStyle(for: n, onDark: true), size: side),
                  let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: side, height: side))
            guard let p = ctx.data?.assumingMemoryBound(to: UInt8.self) else { continue }
            let x0 = Int(((CGFloat(i) * cell + 1) * s).rounded()), y0 = Int(s.rounded())
            for y in 0..<side { for x in 0..<side {
                let o = (y * side + x) * 4, a = Float(p[o + 3]) / 255, d = ((y + y0) * w + x + x0) * 4
                guard a > 0, d + 3 < strip.count else { continue }
                for c in 0..<3 { strip[d + c] = Float16(table[min(255, Int(Float(p[o + c]) / a + 0.5))] * a) }
                strip[d + 3] = Float16(a)
            } }
        }
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: strip, bytesPerRow: w * 8); logos = t
    }

    // MARK: running

    private var visible: Bool {
        #if DEV
        if OrbitHarness.forceVisible { return window != nil }
        #endif
        return window?.occlusionState.contains(.visible) ?? false
    }

    #if DEV
    deinit { OrbitHarness.note("sky released") }
    #endif

    override func viewDidMoveToWindow() {
        NotificationCenter.default.removeObserver(self)
        link?.invalidate(); link = nil
        guard let window else { metal.drawableSize = CGSize(width: 1, height: 1); return }      // another theme is showing
        NotificationCenter.default.addObserver(self, selector: #selector(wake), name: NSWindow.didChangeOcclusionStateNotification, object: window)
        window.makeFirstResponder(self)
        let l = displayLink(target: self, selector: #selector(tick)); l.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        l.isPaused = true; l.add(to: .main, forMode: .common); link = l
        resized(); wake()
    }

    /// Once the camera has arrived, a world only turns, by less than a pixel a frame. Drawing it 12 times a second looks the same.
    private var quiet = false
    private func pace(quiet q: Bool) {
        guard q != quiet else { return }; quiet = q
        link?.preferredFrameRateRange = q ? CAFrameRateRange(minimum: 10, maximum: 15, preferred: 12) : CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
    }

    /// Starts drawing again. If nothing should move, draws one settled frame instead.
    @objc func wake() {
        guard renderer != nil, planned else { return }
        pace(quiet: false)
        if !visible || state.calm { settle(); draw() } else if link?.isPaused == true { last = CACurrentMediaTime(); link?.isPaused = false }
    }

    @objc private func tick() {
        guard visible, !state.calm else { link?.isPaused = true; return }
        let now = CACurrentMediaTime(); if now - last < (quiet ? 1.0 / 12.5 : state.look.detail == "low" ? 1.0 / 20.5 : 1.0 / 31) { return }
        let dt = Float(min(now - last, 0.1)); last = now
        #if DEV
        lastStep = dt
        #endif
        let moving = step(dt); draw(); pace(quiet: !moving)
        if !state.active, !moving { link?.isPaused = true }      // the sky rests while you work elsewhere
    }

    private func targets() -> (SIMD3<Float>, Float, Float, Float, Float, SIMD2<Float>, Float) {
        let W = Float(bounds.width), H = Float(bounds.height)
        var body: Body?
        switch state.focus {
        case .all: break
        case .key(let n): body = bodies[n]
        case .draft: body = draft
        }
        focusBody = body
        guard let b = body else { return (.zero, log(plan.distance), 0, plan.pitch, 0, plan.center, 0) }
        let P = b === draft ? draftPosition : position(b), ringed = b.spec.kind == .ringed || (b === draft && state.draftForm < 0.6)
        let R = ringed ? H * 0.30 : H * 0.51, rw = max(baseRadius(b), 1), edge = Float(state.readout) + 30
        let x = ringed ? max(edge + R * 1.24, min(W - R * 0.55, edge + R * 1.6)) : edge + R
        let sunYaw = atan2(-P.x, -P.z)
        return (P, log(plan.distance * rw / R), sunYaw + (ringed ? 1.12 : 1.68), -0.30, ringed ? 0.86 : 0.10, SIMD2(x, H * (ringed ? 0.50 : 0.54)), 1)
    }
    private var draftPosition: SIMD3<Float> { SIMD3(-plan.distance * 0.26, 0, plan.distance * 0.30) }
    private func baseRadius(_ b: Body) -> Float { b === draft ? 30 : b.radius.x }
    private func position(_ b: Body) -> SIMD3<Float> { var o = b.orbit; o.a = b.a.x; o.phase = b.phase.x; return o.position(course) + b.nudge }

    private func snapCamera() {
        let (p, d, y, pi, r, o, n) = targets()
        tx.snap(p.x); ty.snap(p.y); tz.snap(p.z); dist.snap(d); yaw.snap(y); pitch.snap(pi); roll.snap(r); ox.snap(o.x); oy.snap(o.y); near.snap(n)
        zoom.snap(log(plan.distance)); sunSize.snap(plan.sun); _ = sun.ease(to: .named(state.look.sun), 1)
    }

    private func goals(_ b: Body) -> (hover: Float, form: Float, alpha: Float, storm: Float, dim: Float) {
        (state.hovered == b.name ? 1 : 0, b.leaving ? 0 : 1, b.leaving ? 0 : 1, b.world?.status.badFormat == true && state.clearing != b.name ? 1 : 0, state.fading == b.name ? 1 : 0)
    }

    private func settle() {
        for (n, b) in bodies {
            if b.leaving { bodies[n] = nil; continue }
            let g = goals(b); b.nudge = .zero; b.a.snap(b.orbit.a); b.phase.snap(b.orbit.phase); b.radius.snap(plan.radii[n] ?? 20)
            b.hover.snap(g.hover); b.form.snap(g.form); b.alpha.snap(g.alpha); b.storm.snap(g.storm); b.dim.snap(g.dim)
        }
        draft.form.snap(state.draftForm); rate.snap(0); reveal.snap(1); snapCamera()
    }

    private func step(_ dt: Float) -> Bool {
        let focused = state.focus != .all
        let slow: Float = state.look.gentle ? 0.5 : 1
        let goal: Float = !state.active || focused ? 0 : state.look.speed * slow * (state.hovered != nil ? 0.06 : 1)
        rate.step(goal, state.hovered != nil ? 7 : 3, dt); reveal.step(1, 3, dt)
        let live: Float = state.active ? slow : max(0, min(slow, rate.x))
        course -= dt * rate.x * 2 * .pi / 300                          // one circuit in five minutes
        if abs(course) > 2 * .pi { course = remainder(course, 2 * .pi) }
        time += dt * live
        for (n, b) in bodies {
            let g = goals(b)
            b.a.step(b.orbit.a, 2.4, dt); b.phase.step(b.orbit.phase, 2.4, dt); b.radius.step(plan.radii[n] ?? b.radius.x, 2.4, dt)      // a new plan is a slow drift
            b.nudge *= exp(-2.4 * dt)
            b.hover.step(g.hover, 13, dt); b.form.step(g.form, b.leaving ? 4 : 2.2, dt); b.alpha.step(g.alpha, b.leaving ? 3 : 8, dt); b.storm.step(g.storm, 2.6, dt); b.dim.step(g.dim, 7, dt); b.named.step(b.clash ? 0 : 1, 9, dt)
            b.spin += dt * live * (0.045 - 0.031 * near.x)
            if b.leaving, b.alpha.x < 0.01 { bodies[n] = nil }
        }
        draft.form.step(state.draftForm, 3.2, dt); draft.spin += dt * 0.014 * live
        // The camera. Between two worlds it pulls back on its own, because distance follows how far there is to go.
        let (p, d, y, pi, r, o, n) = targets(), w: Float = state.look.gentle ? 4.4 : 6.4
        zoom.step(log(plan.distance), w, dt); sunSize.step(plan.sun, w, dt); let changing = sun.ease(to: .named(state.look.sun), 1 - exp(-4 * dt))
        tx.step(p.x, w, dt); ty.step(p.y, w, dt); tz.step(p.z, w, dt)
        let far = simd_length(SIMD3(tx.x, ty.x, tz.x) - p)
        dist.step(max(d, n > 0 ? log(max(far * 0.55, 1)) : d), w, dt)
        let yt = n > 0 ? yaw.x + remainder(y - yaw.x, 2 * .pi) : remainder(0 - yaw.x, 2 * .pi) + yaw.x
        yaw.step(yt, w, dt); pitch.step(pi, w, dt); roll.step(r, w, dt); ox.step(o.x, w, dt); oy.step(o.y, w, dt); near.step(n, w, dt)
        return changing || abs(dist.v) > 0.002 || rate.x > 0.004 || abs(near.v) > 0.002 || abs(yaw.v) > 0.002 || abs(ox.v) > 0.5 || abs(draft.form.v) > 0.004 || bodies.values.contains { abs($0.form.v) + abs($0.hover.v) + abs($0.dim.v) + abs($0.storm.v) + abs($0.named.v) + abs($0.phase.v) > 0.004 || abs($0.a.v) > 0.2 }
    }

    // MARK: drawing

    private func draw() {
        resized()
        guard let renderer, bounds.width > 1, let drawable = metal.nextDrawable(), let cb = renderer.queue.makeCommandBuffer() else { return }
        let rp = MTLRenderPassDescriptor(); rp.colorAttachments[0].texture = drawable.texture; rp.colorAttachments[0].loadAction = .clear; rp.colorAttachments[0].storeAction = .store
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0.0009, green: 0.0011, blue: 0.0018, alpha: 1)
        guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
        encode(e, renderer); e.endEncoding();
        #if DEV
        cb.addCompletedHandler { OrbitHarness.gpu($0.gpuEndTime - $0.gpuStartTime) }; OrbitHarness.frame()
        #endif
        cb.present(drawable); cb.commit()
    }

    #if DEV
    private var lastStep: Float = 0.033
    /// GPU milliseconds per frame at full speed, drawing the current view over and over.
    func bench() -> Double {
        guard let renderer else { return 0 }
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: SkyRenderer.format, width: Int(metal.drawableSize.width), height: Int(metal.drawableSize.height), mipmapped: false)
        td.usage = .renderTarget; td.storageMode = .private
        guard let t = renderer.device.makeTexture(descriptor: td) else { return 0 }
        var last = [MTLCommandBuffer]()
        for i in 0..<160 {
            guard let cb = renderer.queue.makeCommandBuffer() else { return 0 }
            let rp = MTLRenderPassDescriptor(); rp.colorAttachments[0].texture = t; rp.colorAttachments[0].loadAction = .clear; rp.colorAttachments[0].storeAction = .store
            guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return 0 }
            encode(e, renderer); e.endEncoding(); cb.commit(); if i >= 100 { last.append(cb) }
            if i % 20 == 19 { cb.waitUntilCompleted() }
        }
        last.last?.waitUntilCompleted(); return (last.last!.gpuEndTime - last.first!.gpuStartTime) * 1000 / Double(last.count)
    }
    #endif

    private func encode(_ e: MTLRenderCommandEncoder, _ r: SkyRenderer) {
        let s = scale * fine, vp = SIMD2(Float(metal.drawableSize.width), Float(metal.drawableSize.height)), f = exp(zoom.x), look = state.look
        let cy = cos(yaw.x), sy = sin(yaw.x), cp = cos(pitch.x), sp = sin(pitch.x)
        let back = SIMD3(cp * sy, sp, cp * cy), r0 = SIMD3(cy, 0, -sy), u0 = simd_cross(back, r0), cr = cos(roll.x), sr = sin(roll.x)
        let right = r0 * cr + u0 * sr, up = u0 * cr - r0 * sr, D = exp(dist.x)
        let eye = SIMD3(tx.x, ty.x, tz.x) + back * D
        let c = SIMD2(ox.x, oy.x), shown = reveal.x, all = 1 - near.x
        func place(_ P: SIMD3<Float>) -> (SIMD2<Float>, Float) {
            let v = P - eye, z = -simd_dot(v, back); return (c + SIMD2(simd_dot(v, right), -simd_dot(v, up)) * f / max(z, 0.5), z)
        }
        let sunAt = place(.zero)
        var cam = CamU(right: SIMD4(right, f * s), up: SIMD4(up, 0), back: SIMD4(back, 0), pos: SIMD4(eye, 0), vp: SIMD4(vp.x, vp.y, c.x * s, c.y * s),
                       misc: SIMD4(s, shown * (1 - 0.45 * near.x), sunAt.1, (Float(state.left) + (Float(state.readout) + 6 - Float(state.left)) * near.x) * s))
        e.setRenderPipelineState(r.star); e.setVertexBytes(&cam, length: MemoryLayout<CamU>.stride, index: 0)
        e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: max(1, Int(7000 * look.stars)))

        func paths(_ side: Float) {
            guard all > 0.01, look.lines != "off" || state.hovered != nil else { return }
            e.setRenderPipelineState(r.path); e.setVertexBytes(&cam, length: MemoryLayout<CamU>.stride, index: 0)
            for b in bodies.values where b.placed {
                let o = b.orbit, lift = b.hover.x, base: Float = bodies.count > 12 ? 0.10 : 0.15
                let k = ((look.lines == "off" ? 0 : base) + 0.30 * lift) * all * all * shown * b.alpha.x
                var u = PathU(a: SIMD4(b.a.x, o.e, o.w, o.inc), b: SIMD4(o.node, course + b.phase.x, side, 1.0 * s), color: SIMD4(0.80, 0.80, 0.78, k), own: SIMD4(b.screen.x * s, b.screen.y * s, b.px * s * (b.spec.kind == .ringed ? 1.3 : 0.99), look.lines == "even" ? 1 : 0))
                e.setVertexBytes(&u, length: MemoryLayout<PathU>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<PathU>.stride, index: 0)
                e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 402)
            }
        }
        func quad(_ u: inout BodyU, _ p: MTLRenderPipelineState) {
            e.setRenderPipelineState(p); e.setVertexBytes(&u, length: MemoryLayout<BodyU>.stride, index: 0); e.setFragmentBytes(&u, length: MemoryLayout<BodyU>.stride, index: 0)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }

        var list: [(Body, SIMD3<Float>)] = bodies.values.filter(\.placed).map { b in
            var P = position(b); P += (eye - P) * ((look.gentle ? 0.12 : 0.24) * b.hover.x * all); return (b, P)      // pointed at: comes towards you
        }
        if near.x > 0.01, state.focus == .draft || focusBody === draft { list.append((draft, draftPosition)) }
        #if DEV
        for (b, P) in list { OrbitHarness.moved(simd_distance(place(P).0, b.screen), lastStep) }
        #endif
        for (b, P) in list { let (q, z) = place(P); b.screen = q; b.depth = z; b.px = f * baseRadius(b) / max(z, 0.5) }
        list.sort { $0.0.depth > $1.0.depth }

        func world(_ b: Body, _ P: SIMD3<Float>) {
            let main = b === focusBody; var alpha = shown * b.alpha.x * (main ? 1 : all * all)
            if b === draft { alpha *= near.x }
            guard b.depth > baseRadius(b) * 1.02, alpha > 0.004 else { return }
            let toSun = simd_normalize(-P), fill = 0.46 * all
            var L = SIMD3(simd_dot(toSun, right), simd_dot(toSun, up), simd_dot(toSun, back)) + SIMD3(0, 0.10 * all, fill); L = simd_normalize(L)
            let t = b.spec.tilt, pole = SIMD3(sin(t) * 0.94, cos(t), sin(t) * 0.34)
            var pv = SIMD3(simd_dot(pole, right), simd_dot(pole, up), simd_dot(pole, back))
            let want: SIMD3<Float> = b.spec.kind == .ringed || b === draft ? SIMD3(0.70, 0.60, 0.40) : SIMD3(0.30, 0.90, 0.26)
            pv = simd_normalize(pv * (1 - near.x) + simd_normalize(want) * near.x)
            let px = b.px * s, dim = 1 - 0.72 * b.dim.x
            var u = SkyRenderer.uniforms(b.spec, center: b.screen * s, radius: px, viewport: vp, time: time, light: L, fill: 0.012 + 0.05 * all + 0.05 * b.hover.x, pole: pv, spin: b.spin,
                                         storm: b.storm.x, form: max(0, min(1, b.form.x)), alpha: alpha, flash: state.calm ? 0 : look.gentle ? 0.4 : 1, sunlight: sun.light)
            u.view.w = max(1, u.view.w - (look.detail == "low" ? 2.2 : look.detail == "medium" ? 1.1 : 0))
            if b.storm.x > 0 { let g = SIMD4<Float>(0.30, 0.27, 0.22, 0.45), w = b.storm.x * 0.85; u.atmo = u.atmo * (1 - w) + g * w }
            if b.dim.x > 0 { u.light.w *= dim; for k in [\BodyU.c0, \.c1, \.c2, \.c3, \.atmo] { let w = u[keyPath: k].w; u[keyPath: k] *= dim; u[keyPath: k].w = w } }
            quad(&u, r.body)
        }

        paths(-1)
        for (b, P) in list where b.depth >= sunAt.1 { world(b, P) }
        if sunAt.1 > 5, all > 0.02 {
            let R = f * sunSize.x * sun.size / sunAt.1 * s
            var u = BodyU(rect: SIMD4(sunAt.0.x * s, sunAt.0.y * s, R * 7, R), view: SIMD4(vp.x, vp.y, time, log2(R)), light: .zero, ax: .zero, ay: .zero, az: .zero, c0: sun.edge, c1: sun.core, c2: sun.glow, c3: sun.spot, atmo: .zero, ring: .zero, fx: SIMD4(0, 1, shown * all * all, 0))
            quad(&u, r.sun)
        }
        paths(1)
        for (b, P) in list where b.depth < sunAt.1 { world(b, P) }

        // Names, last, so nothing ever covers them.
        guard let atlas, all > 0.02 else { return }
        var used: [CGRect] = []
        for (b, _) in list.reversed() {
            guard let l = labels[b.name], !b.leaving, b.world != nil else { b.tagRect = .zero; continue }
            let two = plan.withStatus.contains(b.name) || b.hover.x > 0.5 || state.hovered == b.name
            let half = l.half(two)
            let (off, side) = SkyPlan.labelOffset(away: b.screen - sunAt.0, half: half, radius: b.px, ringed: b.spec.kind == .ringed)
            var at = b.screen + off
            at.x = max(Float(state.left) + half.x + 4, min(Float(bounds.width) - half.x - 6, at.x)); at.y = max(half.y + 6, min(Float(bounds.height) - half.y - 6, at.y))
            b.tagRect = CGRect(x: CGFloat(at.x - half.x), y: CGFloat(at.y - half.y), width: CGFloat(half.x * 2), height: CGFloat(half.y * 2))
            if state.hovered != b.name { b.clash = used.contains { $0.insetBy(dx: 1, dy: 2).intersects(b.tagRect) } } else { b.clash = false }
            if !b.clash { used.append(b.tagRect) }
            let focusFade: Float = state.hovered == nil || state.hovered == b.name ? 1 : 0.55
            let a = shown * all * all * b.alpha.x * (state.calm ? (b.clash ? 0 : 1) : b.named.x) * min(1, max(0, b.form.x * 1.5 - 0.4)) * focusFade
            // `x` is the middle of the piece, in points
            func put(_ rect: CGRect, _ size: SIMD2<Float>, _ x: Float, _ y: Float, _ color: SIMD4<Float>, logo: Bool = false) {
                let sheet = logo ? logoSize : atlasSize, h = size / 2 * s
                let uv = SIMD4(Float(rect.minX / sheet.width), Float(rect.minY / sheet.height), Float(rect.maxX / sheet.width), Float(rect.maxY / sheet.height))
                var t = TagU(rect: SIMD4(x * s, y * s, h.x, h.y), uv: uv, color: color, vp: SIMD4(vp.x, vp.y, 8 * s, 0.86))
                if logo { e.setRenderPipelineState(r.logo); e.setFragmentTexture(logos, index: 0) } else { e.setRenderPipelineState(r.tag); e.setFragmentTexture(atlas, index: 0) }
                e.setVertexBytes(&t, length: MemoryLayout<TagU>.stride, index: 0); e.setFragmentBytes(&t, length: MemoryLayout<TagU>.stride, index: 0)
                e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }
            let warn = b.world!.status.tone == .warning, amber = SIMD4<Float>(0.93, 0.50, 0.16, a), white = SIMD4<Float>(0.90, 0.89, 0.86, a)
            let tail = two ? 0 : l.trail, unit = l.lead + l.size.x + tail                    // logo, name and any sign move as one
            let left = at.x - side * (half.x - unit / 2) - unit / 2, ty = two ? at.y - half.y + l.size.y / 2 : at.y
            if two {
                put(l.status, l.statusSize, at.x - side * (half.x - l.statusSize.x / 2) + l.lead * (1 + side) / 2, at.y + half.y - l.statusSize.y / 2, warn ? amber : SIMD4(0.46, 0.47, 0.48, a))
            }
            put(l.title, l.size, left + l.lead + l.size.x / 2, ty, white)
            if tail > 0, let m = l.mark { put(m, SIMD2(Float(m.width), Float(m.height)), left + unit - Float(m.width) / 2, ty, amber) }
            if let g = l.logo, logos != nil {
                let k = l.logoSide; put(g, SIMD2(k, k), left + k / 2, ty + 0.5, SIMD4(repeating: a), logo: true)
            }
        }
    }

    // MARK: pointer and keys

    private func world(at p: CGPoint) -> String? {
        guard state.focus == .all, near.x < 0.3 else { return nil }
        var best: (String, CGFloat)?
        for b in bodies.values where b.placed && !b.leaving {
            let d = hypot(p.x - CGFloat(b.screen.x), p.y - CGFloat(b.screen.y)) - max(CGFloat(b.px), 14)
            let t = b.tagRect.insetBy(dx: -6, dy: -4).contains(p) ? 0 : CGFloat.greatestFiniteMagnitude, v = min(d, t)
            if v < 9, v < (best?.1 ?? .greatestFiniteMagnitude) { best = (b.name, v) }
        }
        return best?.0
    }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self)); super.updateTrackingAreas()
    }
    private var pointed: String?
    private func point(_ n: String?) { guard n != pointed else { return }; pointed = n; onHover?(n) }
    override func mouseMoved(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil), n = p.x < state.left ? nil : world(at: p)
        point(n); if n != nil { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
    }
    override func mouseExited(with e: NSEvent) { point(nil) }
    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        if let n = world(at: convert(e.locationInWindow, from: nil)) { onPick?(n) } else { window?.performDrag(with: e) }
    }
    override func keyDown(with e: NSEvent) { if onKey?(e) != true { super.keyDown(with: e) } }
}

struct SkyView: NSViewRepresentable {
    let state: SkyState
    let model: OrbitModel
    func makeNSView(context: Context) -> SkyNSView {
        let v = SkyNSView(); v.onHover = { model.pointAt($0) }; v.onPick = { model.pick($0) }; v.onKey = { model.key($0) }; v.onReady = { model.skyReady($0) }
        model.sky = v; v.setAccessibilityElement(false); v.apply(state); return v
    }
    func updateNSView(_ v: SkyNSView, context: Context) { v.apply(state) }
}
