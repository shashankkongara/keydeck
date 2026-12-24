#if DEV
import AppKit
import SwiftUI

/// Test states for screenshots, in demo mode only. RACK_STATE also keeps the window behind
/// everything else and never activates the app.
@MainActor enum RackHarness {
    static let env = ProcessInfo.processInfo.environment
    static let on = env["KEYDECK_DEMO"] == "1" && env["RACK_STATE"] != nil
    static let state = on ? env["RACK_STATE"]! : ""
    static let key = env["RACK_KEY"] ?? "ANTHROPIC_API_KEY"
    /// Runs the normal on-screen drawing path in a nearly transparent, click-through window, to measure it without showing it.
    static let live = on && env["RACK_LIVE"] == "1"
    static let probe = env["RACK_PROBE"]
    static var size: CGSize {
        guard let p = env["RACK_SIZE"]?.split(separator: "x").compactMap({ Double($0) }), p.count == 2 else { return CGSize(width: 1040, height: 720) }
        return CGSize(width: p[0], height: p[1])
    }
    struct Hands { let select: (String?) -> Void, lift: (String?) -> Void, pointer: (CGPoint?) -> Void, state: () -> String }

    /// Settings come from the environment: RACK_FONT="title=Didot,label=Impact", RACK_SET="wall=brick,light=1.3", RACK_SCALE, RACK_MOTION.
    static func settings(_ p: Prefs) {
        func pairs(_ k: String) -> [(String, String)] { (env[k] ?? "").split(separator: ",").compactMap { let a = $0.split(separator: "=", maxSplits: 1).map(String.init); return a.count == 2 ? (a[0], a[1]) : nil } }
        for (r, f) in pairs("RACK_FONT") { for role in FontRole.allCases where r == role.rawValue || r == "all" { p.setFace(role, ["rounded", "serif", "sans", "mono", "theme"].contains(f) ? Typeface(f) : .family(f)) } }
        for (o, v) in pairs("RACK_SET") { if let opt = RackOptions.all.first(where: { $0.id == "rack.\(o)" }) { p.set(opt, Double(v).map { .number($0) } ?? .text(v)) } }
        if let s = env["RACK_SCALE"].flatMap(Double.init) { p.textScale = s }
        if let m = env["RACK_MOTION"].flatMap(Motion.init(rawValue:)) { p.motion = m }
    }
    private static var started = false
    static func start(_ deck: Deck, _ hands: Hands) {
        guard on, !started else { return }; started = true
        settings(.shared)
        Task {
            seed(deck); RackScene.mark("seeded, \(deck.entries.count) keys"); try? await Task.sleep(for: .seconds(1.2))
            @MainActor func entry() -> KeyEntry? { deck.entries.first { $0.name == key } }
            switch state {
            case "select": hands.select(key)
            case "lift": hands.lift(key)
            case "shown": hands.lift(key); if let e = entry() { await deck.toggleReveal(e) }
            case "reveal": if let e = entry() { await deck.toggleReveal(e) }
            case "rename": hands.lift(key); deck.renaming = entry()
            case "add", "find", "paste", "pastename": deck.sheet = .add
            case "replace": deck.sheet = .replace(key)
            case "delete": deck.pendingDelete = entry()
            case "toast": deck.show("Copied. Clipboard clears in 45 seconds")
            case "keys": await HarnessScript.run(deck, hands.state)
            case "churn": await HarnessScript.churn(deck, select: hands.select, lift: hands.lift)
            case "settings": await HarnessScript.settings(.shared, hands)
            case "switch":
                for t in [AppTheme.console, .rack, .orbit, .rack] { Prefs.shared.theme = t; RackScene.mark("theme \(t.rawValue)"); try? await Task.sleep(for: .seconds(2.5)) }
                Prefs.shared.theme = .console; try? await Task.sleep(for: .seconds(10)); RackScene.mark("away 10 s")
            case "tour":      // down the whole wall and back, then every key lifted once
                for e in deck.entries + deck.entries.reversed() { hands.select(e.name); try? await Task.sleep(for: .milliseconds(90)) }
                RackScene.mark("toured")
                for e in deck.entries.prefix(12) { hands.lift(e.name); try? await Task.sleep(for: .milliseconds(450)) }
                hands.lift(nil); RackScene.mark("lifted 12")
            case "resize":
                for z in [CGSize(width: 1300, height: 860), CGSize(width: 720, height: 520), CGSize(width: 900, height: 640), RackHarness.size] { NSApp.windows.first { $0.contentView != nil && $0.isVisible }?.setContentSize(z); try? await Task.sleep(for: .milliseconds(180)) }
            case "leave": try? await Task.sleep(for: .seconds(3)); Prefs.shared.theme = .console; RackScene.mark("left")
            case "stir":
                try? await Task.sleep(for: .seconds(6)); RackScene.mark("stirring")
                for i in 0..<300 { hands.pointer(CGPoint(x: 520 + 480 * sin(Double(i) / 14), y: 260)); try? await Task.sleep(for: .milliseconds(33)) }
                hands.pointer(nil); RackScene.mark("stirred")
            default: break
            }
        }
    }
    private static func seed(_ deck: Deck) {
        guard deck.isDemo else { return }
        if let n = env["RACK_COUNT"].flatMap(Int.init) {
            for e in deck.entries.dropFirst(n) { deck.delete(e.name) }
            let have = Set(deck.entries.map(\.name)), extra = Provider.known.map(\.id).filter { !have.contains($0) }
            for x in extra.prefix(max(0, n - deck.entries.count)) { deck.save(x, (Provider.of(x).prefixes.first ?? "fake-") + String(repeating: "demo", count: 10)) }
        }
        if env["RACK_LABELS"] == "1" {
            for (n, t) in [("ANTHROPIC_API_KEY", "Research assistant, production"), ("GEMINI_API_KEY", "翻訳サービス"), ("INSTAGRAM_ACCESS_TOKEN", "Photo account"), ("OPENAI_API_KEY", "Donaudampfschifffahrtsgesellschaft"),
                           ("GITHUB_TOKEN", "مفتاح العمل"), ("TELEGRAM_API_ID", "Мой телеграм бот"), ("STRIPE_API_KEY", "Shop 🛍 payments, EU and UK accounts")] { deck.setLabel(n, t) }
        }
    }
}

struct RackTestWindow: NSViewRepresentable {
    final class V: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, RackHarness.on else { return }
            NSApp.setActivationPolicy(.accessory); window.setContentSize(RackHarness.size)
            if RackHarness.live { window.alphaValue = CGFloat(Double(RackHarness.env["RACK_ALPHA"] ?? "0.01")!); window.ignoresMouseEvents = true; window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]; window.level = .floating; window.orderFrontRegardless(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { window.orderFrontRegardless() }; return }
            window.orderBack(nil); DispatchQueue.main.async { window.orderBack(nil) }
        }
    }
    func makeNSView(context: Context) -> NSView { V() }
    func updateNSView(_ v: NSView, context: Context) {}
}
#endif
