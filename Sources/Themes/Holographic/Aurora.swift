import MetalKit
import SwiftUI

/// Living background: curtains of light behind slow ink. `energy` 0...1 briefly brightens it (unlock, save):
/// raise it and lower it again, and the background handles the easing.
struct AuroraBackground: View {
    var tint: [Color] = []      // hovered card's colors, or empty
    var energy: Double = 0
    var style = Backdrop.follow
    @ObservedObject private var metal = LookMetal.shared
    @Pace private var pace

    init(tint: [Color] = [], energy: Double = 0, style: Backdrop = .follow) { self.tint = style == .follow && !tint.isEmpty ? tint : style.colors; self.energy = energy; self.style = style }

    var body: some View {
        ZStack {
            StillInk(tint: tint)
            if let m = metal.aurora {
                AuroraMetalView(metal: m, a: (tint.first ?? .gray).linear, b: (tint.last ?? .gray).linear,
                                energy: Float(min(max(energy, 0), 1)), curtains: style.curtains, pace: Float(pace.amount))
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Shown until the shader is ready, and in its place if Metal isn't available.
private struct StillInk: View {
    let tint: [Color]
    var body: some View {
        let a = tint.first ?? .gray, b = tint.last ?? .gray
        ZStack {
            Color(.sRGB, red: 0.035, green: 0.045, blue: 0.075)
            LinearGradient(colors: [b.opacity(0.10), a.opacity(0.17), .clear], startPoint: .topLeading, endPoint: .bottom)
            RadialGradient(colors: [b.opacity(0.13), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 620)
        }
        .animation(.easeInOut(duration: 0.6), value: tint)
    }
}

private struct AuroraMetalView: NSViewRepresentable {
    let metal: LookMetal.Aurora
    let a, b: SIMD4<Float>
    let energy: Float
    let curtains, pace: Float

    func makeNSView(context: Context) -> AuroraNSView { AuroraNSView(metal: metal, a: a, b: b) }
    func updateNSView(_ view: AuroraNSView, context: Context) { view.aim(a: a, b: b, energy: energy, curtains: curtains, pace: pace) }
    static func dismantleNSView(_ view: AuroraNSView, coordinator: ()) { view.isPaused = true; view.delegate = nil }
}

final class AuroraNSView: MTKView, MTKViewDelegate {
    private struct Uniforms { var view, wave, a, b: SIMD4<Float> }

    private let metal: LookMetal.Aurora
    private var ink: MTLTexture?
    private var a, b, goalA, goalB: SIMD4<Float>
    private var energy: Float = 0, goalEnergy: Float = 0
    private var time: Float = 40, wave: Float = 99
    private var last: CFTimeInterval?
    private var pace: Float = 1, curtains: Float = 1, goalCurtains: Float = 1
    private var still: Bool { pace == 0 }
    private var shown = false, aimed = false

    init(metal: LookMetal.Aurora, a: SIMD4<Float>, b: SIMD4<Float>) {
        self.metal = metal; self.a = a; self.b = b; goalA = a; goalB = b
        super.init(frame: .zero, device: metal.device)
        colorPixelFormat = .bgra8Unorm
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        preferredFramesPerSecond = 30
        framebufferOnly = true
        enableSetNeedsDisplay = true
        isPaused = true
        alphaValue = 0
        delegate = self
        let center = NotificationCenter.default
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            center.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
    }
    required init(coder: NSCoder) { fatalError("not used") }

    // Clicks always go to what's in front.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var acceptsFirstResponder: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        let names = [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification]
        for name in names {
            center.removeObserver(self, name: name, object: nil)
            if let window { center.addObserver(self, selector: #selector(refresh), name: name, object: window) }
        }
        refresh()
    }

    func aim(a: SIMD4<Float>, b: SIMD4<Float>, energy: Float, curtains: Float, pace: Float) {
        guard a != goalA || b != goalB || energy != goalEnergy || curtains != goalCurtains || pace != self.pace || !aimed else { return }
        if energy > goalEnergy + 0.05, pace > 0 { wave = 0 }
        goalA = a; goalB = b; goalEnergy = energy; goalCurtains = curtains; self.pace = pace
        if !aimed { self.curtains = curtains; aimed = true }      // the first picture is already right
        refresh()
    }

    private var onScreen: Bool {
        guard let window else { return false }
        return window.occlusionState.contains(.visible) && !window.isMiniaturized
    }
    private var settled: Bool {
        simd_distance(a, goalA) < 0.002 && simd_distance(b, goalB) < 0.002 && abs(energy - goalEnergy) < 0.004 && abs(curtains - goalCurtains) < 0.004
    }

    /// Runs while the window can be seen and the app is active. Otherwise draws one settled frame and stops.
    /// Under Reduce Motion the picture is frozen; it only runs for as long as a color takes to fade.
    @objc private func refresh() {
        let run = onScreen && NSApp.isActive && !(still && settled)
        if run {
            if isPaused { last = nil }
            enableSetNeedsDisplay = false
            isPaused = false
        } else {
            isPaused = true
            enableSetNeedsDisplay = true
            // A window that opens behind others still gets its first frame, for Mission Control and the Dock.
            if onScreen || !shown {
                if !NSApp.isActive { a = goalA; b = goalB; curtains = goalCurtains; energy = 0; wave = 99 }
                needsDisplay = true
            }
        }
    }

    private func step() {
        let now = CACurrentMediaTime(), dt = Float(min(now - (last ?? now), 0.1))
        last = now
        time += dt * pace; wave += dt * pace
        let k = 1 - exp(-dt * 3.2)
        a += (goalA - a) * k
        b += (goalB - b) * k
        curtains += (goalCurtains - curtains) * k
        energy += (goalEnergy - energy) * (1 - exp(-dt * (goalEnergy > energy ? 9 : 1.6)))
        if still && settled && !isPaused { a = goalA; b = goalB; curtains = goalCurtains; energy = goalEnergy; DispatchQueue.main.async { [weak self] in self?.refresh() } }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { needsDisplay = true }

    func draw(in view: MTKView) {
        guard bounds.width > 1, bounds.height > 1, window != nil, onScreen || !shown else { return }
        if !isPaused { step() }
        // The ink is soft, so it's drawn at one pixel per point or less, then enlarged.
        let shrink = min(1, (900_000 / (bounds.width * bounds.height)).squareRoot())
        let w = max(1, Int(bounds.width * shrink)), h = max(1, Int(bounds.height * shrink))
        if ink?.width != w || ink?.height != h {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: w, height: h, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
            ink = metal.device.makeTexture(descriptor: d)
        }
        guard let ink, let commands = metal.queue.makeCommandBuffer() else { return }
        var u = Uniforms(view: SIMD4(Float(bounds.width), Float(bounds.height), time, energy), wave: SIMD4(wave, curtains, 0, 0), a: a, b: b)

        let first = MTLRenderPassDescriptor()
        first.colorAttachments[0].texture = ink
        first.colorAttachments[0].loadAction = .dontCare
        first.colorAttachments[0].storeAction = .store
        guard let e = commands.makeRenderCommandEncoder(descriptor: first) else { return }
        e.setRenderPipelineState(metal.ink)
        e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()

        guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
              let f = commands.makeRenderCommandEncoder(descriptor: pass) else { commands.commit(); return }
        f.setRenderPipelineState(metal.finish)
        f.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        f.setFragmentTexture(ink, index: 0)
        f.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        f.endEncoding()
        commands.present(drawable)
        commands.commit()
        if !shown {
            shown = true
            NSAnimationContext.runAnimationGroup { $0.duration = still ? 0 : 0.5; animator().alphaValue = 1 }
        }
    }
}
