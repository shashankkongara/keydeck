import SwiftUI

extension View {
    /// Pointer-tracked 3D tilt, foil sheen, glare and glow for a card. Also draws the card's own surface,
    /// so callers supply only the content, with at least 12 points of padding to clear the foil frame.
    /// `isActive` holds the card lit without a pointer (keyboard focus, revealed).
    /// The glow reaches 22 points past the card, so don't clip it.
    func holoCard(colors: [Color], cornerRadius: CGFloat = 22, isActive: Bool = false) -> some View {
        modifier(HoloCard(colors: colors, cornerRadius: cornerRadius, isActive: isActive))
    }
}

@MainActor struct HoloCard: ViewModifier {
    let colors: [Color]
    var cornerRadius: CGFloat = 22
    var isActive = false
    /// Holds the tilt as if the pointer were here, from (-1, -1) top left to (1, 1) bottom right. For previews and captures.
    var fixedPointer: CGPoint?

    @State private var pointer: CGPoint?
    @State private var size: CGSize = .zero
    @Pace private var pace
    @ObservedObject private var prefs = Prefs.shared
    @Environment(\.controlActiveState) private var windowState

    private var reduceMotion: Bool { pace == .still }
    /// Degrees. The setting's middle is 7.
    private var maxTilt: Double { prefs.number(HoloOptions.tilt) * 14 * (pace == .gentle ? 0.5 : 1) }
    private var finish: SIMD2<Float> {
        let kinds = ["petals", "waves", "rays", "diamonds", "none"]
        return SIMD2(Float(prefs.number(HoloOptions.foil) * 2), Float(kinds.firstIndex(of: prefs.text(HoloOptions.engraving)) ?? 0))
    }

    private var tilt: CGPoint {
        if reduceMotion { return .zero }
        // Lit by the keyboard, the card leans a little, so the foil still catches light.
        return fixedPointer ?? pointer ?? (isActive ? CGPoint(x: -0.22, y: -0.42) : .zero)
    }
    private var lift: Double {
        let lit = fixedPointer != nil || pointer != nil
        if reduceMotion { return lit || isActive ? 0.35 : 0 }
        return lit ? 1 : isActive ? 0.75 : 0
    }

    func body(content: Content) -> some View {
        let tilt = tilt, lift = lift
        return content
            .background { HoloSurface(colors: colors, radius: cornerRadius, tilt: tilt, lift: lift, finish: finish).allowsHitTesting(false).accessibilityHidden(true) }
            .rotation3DEffect(.degrees(-tilt.y * maxTilt), axis: (1, 0, 0), perspective: 0.45)
            .rotation3DEffect(.degrees(tilt.x * maxTilt), axis: (0, 1, 0), perspective: 0.45)
            .scaleEffect(reduceMotion ? 1 : 1 + 0.018 * lift * (pace == .gentle ? 0.5 : 1))
            // Tracked on the flat frame, outside the tilt, so the card can't chase its own edge.
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let p):
                    guard size.width > 0, size.height > 0 else { return }
                    let next = CGPoint(x: min(max(p.x / size.width * 2 - 1, -1), 1), y: min(max(p.y / size.height * 2 - 1, -1), 1))
                    if reduceMotion {
                        if pointer == nil { withAnimation(.easeOut(duration: 0.2)) { pointer = .zero } }
                    } else {
                        withAnimation(.interactiveSpring(response: pace == .gentle ? 0.6 : 0.22, dampingFraction: pace == .gentle ? 1 : 0.78)) { pointer = next }
                    }
                case .ended: release()
                }
            }
            .onChange(of: windowState) { _, now in if now == .inactive { release() } }
            .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: pace == .gentle ? 0.7 : 0.4, dampingFraction: pace == .gentle ? 1 : 0.68), value: isActive)
    }

    private func release() {
        guard pointer != nil else { return }
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: pace == .gentle ? 0.8 : 0.5, dampingFraction: pace == .gentle ? 1 : 0.55)) { pointer = nil }
    }
}

/// The card's surface. SwiftUI interpolates tilt and lift, and the foil follows at up to 30 images a second. Nothing runs at rest.
private struct HoloSurface: View, Animatable {
    let colors: [Color]
    let radius: CGFloat
    var tilt: CGPoint
    var lift: Double
    let finish: SIMD2<Float>    // foil strength, engraving
    /// Where tilt and lift are heading. Not animated, so the last frame can be told apart and is always drawn.
    private let goal: SIMD3<Double>
    @ObservedObject private var metal = LookMetal.shared
    @State private var cache = Cache()
    @Environment(\.displayScale) private var scale

    private final class Cache { var input: FoilInput?; var image: CGImage?; var drawn: CFTimeInterval = 0 }
    private static let margin: CGFloat = 22

    init(colors: [Color], radius: CGFloat, tilt: CGPoint, lift: Double, finish: SIMD2<Float>) {
        self.finish = finish; self.colors = colors; self.radius = radius; self.tilt = tilt; self.lift = lift
        goal = SIMD3(tilt.x, tilt.y, lift)
    }

    var animatableData: AnimatablePair<CGPoint.AnimatableData, Double> {
        get { .init(tilt.animatableData, lift) }
        set { tilt.animatableData = newValue.first; lift = newValue.second }
    }

    var body: some View {
        GeometryReader { g in
            if let image = draw(g.size) {
                Image(decorative: image, scale: scale).resizable()
                    .frame(width: g.size.width + 2 * Self.margin, height: g.size.height + 2 * Self.margin)
                    .drawingGroup()     // its own GPU layer, or SwiftUI redraws the whole card in software on every frame
                    .offset(x: -Self.margin, y: -Self.margin)
            } else {
                plain
            }
        }
    }

    private func draw(_ size: CGSize) -> CGImage? {
        guard let foil = metal.foil, size.width > 8, size.height > 8 else { return nil }
        var a = (colors.first ?? .gray).linear, b = (colors.last ?? .gray).linear
        a.w = finish.x; b.w = finish.y
        let input = FoilInput(frame: SIMD4(Float(size.width), Float(size.height), Float(radius), Float(Self.margin)),
                              state: SIMD4(Float(tilt.x), Float(tilt.y), Float(min(max(lift, 0), 1)), Float(scale)), a: a, b: b)
        let now = CACurrentMediaTime()
        if let old = cache.input, let image = cache.image, old.frame == input.frame, old.a == a, old.b == b, old.state.w == input.state.w {
            let moving = goal != SIMD3(tilt.x, tilt.y, lift)
            if old.state == input.state || (moving && now - cache.drawn < 1.0 / 31) { return image }
        }
        guard let image = foil.image(input) else { return nil }
        cache.input = input; cache.image = image; cache.drawn = now
        return image
    }

    /// Without Metal: the same shape and colors, drawn with gradients.
    private var plain: some View {
        let a = colors.first ?? .gray, b = colors.last ?? .gray
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return shape.fill(Color(.sRGB, red: 0.075, green: 0.082, blue: 0.11))
            .overlay(shape.fill(LinearGradient(colors: [a.opacity(0.20), .clear, b.opacity(0.24)], startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(shape.fill(LinearGradient(colors: [.clear, a.opacity(0.10 * lift), .clear],
                                               startPoint: UnitPoint(x: tilt.x * 0.5, y: 0), endPoint: UnitPoint(x: 1 + tilt.x * 0.5, y: 1))))
            .overlay(shape.strokeBorder(LinearGradient(colors: [a.opacity(0.45 + 0.4 * lift), b.opacity(0.25 + 0.3 * lift)],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5))
            .shadow(color: a.opacity(0.35 * lift), radius: 12)
    }
}

/// Shows dots while hidden; decodes into `text` when `revealed` turns true.
/// Fills the width it's offered and shortens long text in the middle, by measuring when the font's letters differ in width.
struct DecodeText: View {
    let text: String
    let revealed: Bool
    @State private var progress: Double
    @State private var width: CGFloat = 0
    @State private var cell: CGFloat = 0
    let font: NSFont
    @Pace private var pace

    init(text: String, revealed: Bool, font: NSFont) {
        self.text = text; self.revealed = revealed; self.font = font
        _progress = State(initialValue: revealed ? 1 : 0)
    }

    var body: some View {
        Color.clear.frame(maxWidth: .infinity).frame(height: 1)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .overlay(alignment: .leading) {
                // Hidden means the text isn't passed on at all: only dots reach the view below.
                DecodeLine(text: revealed ? text : nil, room: revealed ? Self.room(text, font, width) : Self.dots(font, width), progress: progress)
                    .frame(width: max(width, 1), alignment: .leading).offset(y: HoloText.lift(font))
            }
            .font(Font(font as CTFont))
            .onChange(of: revealed) { _, now in
                let motion: Animation? = pace == .still ? nil : now ? .easeOut(duration: pace == .gentle ? 0.8 : 0.5) : .easeIn(duration: 0.16)
                withAnimation(motion) { progress = now ? 1 : 0 }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(revealed ? "Key shown" : "Key hidden")
    }

    private static func measure(_ s: String, _ font: NSFont) -> CGFloat { (s as NSString).size(withAttributes: [.font: font]).width }
    private static func dots(_ font: NSFont, _ width: CGFloat) -> Int { max(1, Int((width + 0.5) / max(measure("••••••••", font) / 8, 1))) }
    /// How many characters of `text` fit once it's shortened.
    private static func room(_ text: String, _ font: NSFont, _ width: CGFloat) -> Int {
        guard width > 0 else { return 1 }
        if font.isFixedPitch { return max(1, Int((width + 0.5) / max(measure("0", font), 1))) }
        var low = 1, high = min(text.count, 400)
        while low < high {
            let mid = (low + high + 1) / 2
            if measure(String(DecodeLine.shorten(text, to: mid)), font) <= width { low = mid } else { high = mid - 1 }
        }
        return low
    }
}

fileprivate struct DecodeLine: View, Animatable {
    let text: String?
    let room: Int
    var progress: Double
    /// Random per view, so the scramble has nothing to do with the text.
    @State private var seed = UInt64.random(in: .min ... .max)

    init(text: String?, room: Int, progress: Double) { self.text = text; self.room = room; self.progress = progress }

    var animatableData: Double { get { progress } set { progress = newValue } }

    private static let glyphs = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789#%&*+=/<>")
    private static let dots = 24, front = 7

    var body: some View {
        let (clear, noise, dots) = parts
        (Text(verbatim: clear) + Text(verbatim: noise).foregroundStyle(.secondary) + Text(verbatim: dots).foregroundStyle(.secondary))
            .contentTransition(.identity)
            .lineLimit(1)
            .minimumScaleFactor(0.5)        // while scrambling, a line in uneven letters can run long
            .fixedSize(horizontal: false, vertical: true)
    }

    private var parts: (String, String, String) {
        let hiddenCount = min(Self.dots, room)
        let p = min(max(progress, 0), 1)
        guard let text else {
            // Hiding: the text is already gone. Noise folds back into dots from the right.
            let n = Int((Double(hiddenCount) * p).rounded())
            return ("", scramble(n, p), String(repeating: "•", count: hiddenCount - n))
        }
        let line = Self.shorten(text, to: room)
        if p >= 1 { return (String(line), "", "") }
        let head = Int(p * Double(line.count + Self.front)) - Self.front
        let clear = max(0, head), noisy = max(0, min(line.count, head + Self.front) - clear)
        // The dots give way to the real length as the front passes.
        let target = Int((Double(hiddenCount) * (1 - p)).rounded(.up))
        return (String(line.prefix(clear)), scramble(noisy, p), String(repeating: "•", count: max(0, min(hiddenCount, target + clear + noisy) - clear - noisy)))
    }

    private func scramble(_ n: Int, _ p: Double) -> String {
        var s = seed &+ UInt64(p * 16) &* 0x9E37_79B9_7F4A_7C15
        return String((0..<max(0, n)).map { _ in
            s = s &+ 0x9E37_79B9_7F4A_7C15
            var z = s
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Self.glyphs[Int((z ^ (z >> 31)) % UInt64(Self.glyphs.count))]
        })
    }

    static func shorten(_ text: String, to room: Int) -> [Character] {
        let line = text.map { $0.isNewline ? " " : $0 }
        guard line.count > room else { return line }
        guard room > 2 else { return Array(line.prefix(room)) }
        let tail = (room - 1) / 2
        return line.prefix(room - 1 - tail) + ["…"] + line.suffix(tail)
    }
}

/// One-shot celebratory burst, fired whenever `trigger` changes: flecks of foil that tumble and catch the light.
/// Fills the space it's given and never takes clicks. Nothing is drawn or running between bursts.
struct SparkBurst: View {
    let trigger: Int
    let colors: [Color]
    @State private var burst: Burst?
    @Pace private var pace

    init(trigger: Int, colors: [Color]) { self.trigger = trigger; self.colors = colors }

    var body: some View {
        ZStack {
            Color.clear
            if let burst {
                TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
                    Canvas { context, size in
                        burst.draw(context, size, max(0, timeline.date.timeIntervalSince(burst.start)), colors.isEmpty ? [.white] : colors, calm: pace != .full)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: trigger) { burst = Burst() }
        .task(id: burst?.start) {
            guard burst != nil else { return }
            try? await Task.sleep(for: .seconds(Burst.length))
            if !Task.isCancelled { burst = nil }
        }
    }
}

struct Burst {
    static let length = 1.25
    private struct Fleck { let angle, speed, size, spin, phase, life: Double; let color: Int }

    let start: Date
    private let flecks: [Fleck]

    init(start: Date = .now) {
        self.start = start
        flecks = (0..<64).map { i in
            // Even around the circle with some jitter, so it never clumps to one side.
            Fleck(angle: (Double(i) + .random(in: -0.4...0.4)) / 64 * 2 * .pi, speed: .random(in: 0.35...1), size: .random(in: 2.5...7),
                  spin: .random(in: 7...16) * (Bool.random() ? 1 : -1), phase: .random(in: 0...6.28), life: .random(in: 0.65...1), color: i)
        }
    }

    func draw(_ context: GraphicsContext, _ size: CGSize, _ t: Double, _ colors: [Color], calm: Bool) {
        guard t < Self.length else { return }
        var context = context
        context.blendMode = .plusLighter
        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        let reach = min(max(size.width, size.height) * 0.48, 260)

        let glow = sin(min(t / 0.7, 1) * .pi) * (calm ? 0.30 : 0.24), r = reach * (calm ? 0.7 : 0.35 + 0.5 * min(t / 0.7, 1))
        if glow > 0 {
            context.fill(Path(ellipseIn: CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r)),
                         with: .radialGradient(Gradient(colors: [colors[0].opacity(glow), .clear]), center: centre, startRadius: 0, endRadius: r))
        }
        if calm { return }

        for f in flecks {
            let age = t / (Self.length * f.life)
            guard age < 1 else { continue }
            func at(_ t: Double) -> CGPoint {
                let out = reach * f.speed * (1 - exp(-4.2 * t))      // thrown hard, then air takes over
                return CGPoint(x: centre.x + cos(f.angle) * out, y: centre.y + sin(f.angle) * out + 70 * t * t)
            }
            let p = at(t), before = at(max(0, t - 0.045)), fade = min(1, (1 - age) * 2.2)
            let color = colors[f.color % colors.count]
            var trail = Path(); trail.move(to: before); trail.addLine(to: p)
            context.stroke(trail, with: .color(color.opacity(0.45 * fade)), style: StrokeStyle(lineWidth: f.size * 0.35, lineCap: .round))

            let turn = f.phase + f.spin * t, face = abs(cos(turn))      // edge-on, then flat to the light
            var fleck = context
            fleck.translateBy(x: p.x, y: p.y)
            fleck.rotate(by: .radians(f.phase + f.spin * 0.25 * t))
            let w = f.size * (0.25 + 0.75 * face), h = f.size * 1.5
            var shape = Path()
            shape.addLines([CGPoint(x: 0, y: -h / 2), CGPoint(x: w / 2, y: 0), CGPoint(x: 0, y: h / 2), CGPoint(x: -w / 2, y: 0)])
            shape.closeSubpath()
            fleck.fill(shape, with: .color(color.opacity(fade * (0.45 + 0.55 * face))))
            fleck.fill(shape, with: .color(.white.opacity(fade * pow(face, 8) * 0.85)))
        }
    }
}
