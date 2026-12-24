import AppKit
import SwiftUI

struct Metrics {
    let size: CGSize
    let s: CGFloat                       // 1 at 1040x720, about 0.69 at 720x520
    init(_ size: CGSize) {
        self.size = size
        s = min(max(min(size.width / 1040, size.height / 720), 0.69), 1.35)
    }
    var strip: CGFloat { 50 }
    var margin: CGFloat { (26 * s).rounded() }
    var gap: CGFloat { (20 * s).rounded() }
    var dock: CGSize { CGSize(width: dockWidth, height: (dockWidth * CartridgeView.ratio).rounded()) }
    private var dockWidth: CGFloat { max((190 * s).rounded(), 142) }
    var readerHeight: CGFloat { max((212 * s).rounded(), 174) }
    var controls: CGFloat { max((252 * s).rounded(), 180) }
}

// One lamp lights the whole device, from the upper left. Every shadow in the
// theme comes from `cast` or `Recess`, so they always agree with each other.

/// A hollow pressed into the surface: dark under its upper-left edge, lit along the lower right.
struct Recess<S: InsettableShape>: View {
    @Environment(\.tone) private var tone
    var shape: S
    var color: Color? = nil
    var depth: CGFloat = 4
    var body: some View {
        shape
            .fill((color ?? tone.well).shadow(.inner(color: tone.shade.opacity(tone.dark ? 0.7 : 0.42), radius: depth, x: depth * 0.4, y: depth * 0.85))
                .shadow(.inner(color: tone.shade.opacity(0.30), radius: 0.8, x: 0.4, y: 0.8)))
            .overlay(shape.inset(by: -0.75).stroke(
                LinearGradient(colors: [tone.shade.opacity(0.22), .clear, tone.edge], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
    }
}

/// Fine molded-plastic grain, made once.
enum Grain {
    static let image: CGImage = {
        let n = 160
        var rng = Seeded(7)
        var px = [UInt8](repeating: 0, count: n * n * 4)
        for i in 0..<(n * n) {
            let v = Double(rng.next() % 1000) / 1000
            let a = UInt8(abs(v - 0.5) * 2 * 13)
            let c: UInt8 = v > 0.5 ? a : 0
            px[i * 4] = c; px[i * 4 + 1] = c; px[i * 4 + 2] = c; px[i * 4 + 3] = a
        }
        return cgImage(px, n, n)
    }()
}

func cgImage(_ px: [UInt8], _ w: Int, _ h: Int) -> CGImage {
    CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: CGDataProvider(data: Data(px) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
}

/// Same name, same numbers, every launch.
struct Seeded: RandomNumberGenerator {
    private var x: UInt64
    init(_ s: UInt64) { x = s &+ 0x9E3779B97F4A7C15 }
    init(_ s: String) { self.init(s.utf8.reduce(0xcbf29ce484222325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100000001b3 }) }
    mutating func next() -> UInt64 {
        x = x &+ 0x9E3779B97F4A7C15
        var z = x
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// Two hairlines: the gap between two molded parts and the lit edge below it.
struct Seam: View {
    @Environment(\.tone) private var tone
    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(tone.shade.opacity(tone.dark ? 0.75 : 0.42)).frame(height: 1)
            Rectangle().fill(tone.edge).frame(height: 1)
        }
    }
}

// MARK: status

extension Provider {
    /// True only when there's a known format and the value has it.
    func vouches(for value: String) -> Bool { !(prefixes.isEmpty && pattern == nil) && matchesFormat(value) && value.count >= minLength }
}

struct Status: Equatable {
    enum Light { case good, fair, warn, bad, off, info }
    let light: Light
    let word: String        // printed by the lamp
    let detail: String      // shown on the display
    let icon: Character

    @MainActor static func of(_ e: KeyEntry, _ deck: Deck) -> Status {
        let p = Provider.of(e.name)
        if deck.testing.contains(e.name) { return .init(light: .warn, word: "Testing", detail: "Testing with \(p.title)", icon: "\u{3}") }
        if let why = p.problem(with: e.value) {
            return .init(light: .warn, word: "Check format", detail: why, icon: "\u{2}")
        }
        let i = deck.info[e.name]
        let when = i?.testedAt.map { " " + ago($0) } ?? ""
        switch i?.lastTest {
        case .works: return .init(light: .good, word: "Worked\(when)", detail: "Test worked\(when)", icon: "\u{1}")
        case .rejected(let why): return .init(light: .bad, word: "Refused", detail: why, icon: "\u{4}")
        case .unknown(let why): return .init(light: .off, word: "Test unclear", detail: why, icon: "\u{3}")
        case nil: break
        }
        return p.vouches(for: e.value) ? .init(light: .fair, word: "Looks right", detail: "Format looks right", icon: "\u{1}")
            : .init(light: .off, word: "Not checked", detail: "No format to check", icon: "\u{3}")
    }

    static func ago(_ d: Date) -> String {
        let s = max(0, Date.now.timeIntervalSince(d.sane))
        switch s {
        case ..<90: return "just now"
        case ..<3300: return "\(max(1, Int((s / 60).rounded()))) min ago"
        case ..<79_200: return "\(max(1, Int((s / 3600).rounded()))) hr ago"
        case ..<129_600: return "1 day ago"
        default: return "\(Int((s / 86400).rounded())) days ago"
        }
    }
}

struct Lamp: View {
    var light: Status.Light
    var size: CGFloat = 9
    var blink = false
    @Environment(\.tone) private var tone
    @Environment(\.windowShowing) private var showing

    var body: some View {
        if blink && !tone.still && showing {
            let beat = 0.65 * tone.pace
            TimelineView(.periodic(from: .init(timeIntervalSinceReferenceDate: 0), by: beat)) { c in
                bulb(on: Int(c.date.timeIntervalSinceReferenceDate / beat) % 2 == 0)
            }
        } else { bulb(on: true) }
    }

    private var tint: Color {
        switch light {
        case .good: Color(hex: 0x1FBF5B); case .fair: Color(hex: 0x74C98C)
        case .warn: Color(hex: 0xFF9D00); case .bad: Color(hex: 0xF03A34); case .off: Color(hex: 0xB9B09F); case .info: Color(hex: 0x3F63FF)
        }
    }

    private func bulb(on: Bool) -> some View {
        let lit = on && light != .off
        return Circle()
            .fill(RadialGradient(colors: lit ? [.white, tint, tint] : light == .off ? [Color(hex: 0xE2DBCD), Color(hex: 0x9F9584)] : [tint.mix(with: .white, by: 0.45), tint.mix(with: tone.shade, by: 0.45)],
                                 center: .init(x: 0.36, y: 0.3), startRadius: 0, endRadius: size * 0.75))
            .overlay(Circle().strokeBorder(tone.shade.opacity(0.45), lineWidth: 0.8))
            .frame(width: size, height: size)
            .background(Circle().fill(tone.shade.opacity(0.18)).padding(-1.8))
            .background(Circle().fill(tint.opacity(lit && light != .fair ? 0.6 : 0)).blur(radius: size * 0.5).padding(-size * 0.35))
    }
}

// MARK: window visibility

private struct ShowingKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var windowShowing: Bool { get { self[ShowingKey.self] } set { self[ShowingKey.self] = newValue } }
}

/// Reports whether any part of the window can be seen, so blinking stops when it can't.
struct WindowWatcher: NSViewRepresentable {
    var changed: (Bool) -> Void
    final class Probe: NSView {
        var changed: ((Bool) -> Void)?
        private var token: NSObjectProtocol?
        override func viewDidMoveToWindow() {
            token.map(NotificationCenter.default.removeObserver)
            guard let window else { return }
            #if DEV
            ConsoleHarness.place(window)
            #endif
            token = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] n in
                self?.changed?((n.object as? NSWindow)?.occlusionState.contains(.visible) ?? true)
            }
        }
        deinit { token.map(NotificationCenter.default.removeObserver) }
    }
    func makeNSView(context: Context) -> Probe { let v = Probe(); v.changed = changed; return v }
    func updateNSView(_ v: Probe, context: Context) { v.changed = changed }
}
