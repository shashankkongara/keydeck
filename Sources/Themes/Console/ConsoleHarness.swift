#if DEV
import AppKit
import SwiftUI

/// Switches for captures and checks. They only do anything with made-up keys.
///   KEYDECK_QUIET=1            stay behind other windows and never activate
///   KEYDECK_SIZE=720x520       window size
///   KEYDECK_STATE=a,b,c        steps to run after launch, see below
///   KEYDECK_TYPED, KEYDECK_VALUE   prefilled text in the add sheet
@MainActor enum ConsoleHarness {
    private static let env = ProcessInfo.processInfo.environment
    static let on = env["KEYDECK_DEMO"] == "1"
    static let quiet = on && env["KEYDECK_QUIET"] == "1"
    /// Keeps the lamps blinking while the window is covered, to measure their cost.
    static let forceShowing = on && env["KEYDECK_SHOWING"] == "1"
    static var typed: String { on ? env["KEYDECK_TYPED"] ?? "" : "" }
    static var typedValue: String { on ? env["KEYDECK_VALUE"] ?? "" : "" }

    ///   KEYDECK_PREFS="title=family:Didot;scale=1.25;motion=still;console.casing=graphite"
    static func applyPrefs() { (env["KEYDECK_PREFS"] ?? "").split(separator: ";").forEach { set(String($0)) } }
    static func set(_ pair: String) {
        let kv = pair.split(separator: "=", maxSplits: 1).map(String.init), p = Prefs.shared
        guard on, kv.count == 2 else { return }
        switch kv[0] {
        case "fonts": FontRole.allCases.forEach { p.setFace($0, Typeface(kv[1])) }
        case "scale": p.textScale = Double(kv[1]) ?? 1
        case "motion": p.motion = Motion(rawValue: kv[1]) ?? .full
        case "order": p.order = KeyOrder(rawValue: kv[1]) ?? .file
        case "theme": p.theme = AppTheme(rawValue: kv[1]) ?? .console
        default:
            if let r = FontRole(rawValue: kv[0]) { p.setFace(r, Typeface(kv[1])) }
            guard let o = ConsoleOptions.all.first(where: { $0.id == kv[0] }) else { return }
            switch o.kind { case .toggle: p.set(o, .flag(kv[1] == "1")); case .slider: p.set(o, .number(Double(kv[1]) ?? 0)); case .choice: p.set(o, .text(kv[1])) }
        }
    }

    /// Contrast of every text color on every surface it's used on, lowest first.
    static func audit() {
        var rows: [(Double, String)] = []
        for c in ConsoleTone.casings {
            for a in ConsoleTone.accents {
                var t = ConsoleTone(); t.casing = c; t.accentID = a
                rows.append((min(ConsoleTone.contrast(t.accentInkHex, c.face), ConsoleTone.contrast(t.accentInkHex, c.lo)), "\(c.id) \(a.id) lettering"))
            }
            for (n, v) in [("hi", c.hi), ("face", c.face), ("lo", c.lo), ("bay", c.bay)] { rows.append((ConsoleTone.contrast(c.ink, v), "\(c.id) ink on \(n)")); if n != "bay" { rows.append((ConsoleTone.contrast(c.soft, v), "\(c.id) soft on \(n)")) } }
            rows.append((ConsoleTone.contrast(ConsoleTone.printInk, c.key), "\(c.id) print on key")); rows.append((ConsoleTone.contrast(ConsoleTone.printInk, ConsoleTone.mix(c.side, c.key, 0.55)), "\(c.id) soft print on bar"))
        }
        for a in ConsoleTone.accents { rows.append((max(ConsoleTone.contrast(0xFFFFFF, a.hex), ConsoleTone.contrast(ConsoleTone.printInk, a.hex)), "\(a.id) key")) }
        for d in ConsoleTone.displays { for v in [0.68, 1] { let k = d.paper ? 0.36 + 0.64 * v : v; rows.append((ConsoleTone.contrast(ConsoleTone.mix(d.rest, d.lit, k), d.rest), "\(d.id) dots at \(v)")) } }
        for r in rows.sorted(by: { $0.0 < $1.0 }).prefix(14) { print(String(format: "%.2f", r.0), r.1) }
        for f in ["Didot", "Zapfino", "Impact", "Menlo", "Courier New", "Georgia", "Futura", "American Typewriter", "Chalkduster", "Helvetica Neue", "Avenir Next", "Monaco", "SF Mono", "PT Mono", "Verdana", "Andale Mono", "Silom"] {
            print(f, "7:", DotType.readable(.family(f), 7), DotType.crisp(.family(f), 7), "14:", DotType.readable(.family(f), 14), DotType.crisp(.family(f), 14))
        }
        for t in [Typeface.serif, .sans, .mono, .rounded] { print(t.raw, "7:", DotType.readable(t, 7), DotType.crisp(t, 7), "14:", DotType.readable(t, 14), DotType.crisp(t, 14)) }
    }

    static func place(_ w: NSWindow) {
        guard on else { return }
        if let s = env["KEYDECK_SIZE"]?.split(separator: "x").compactMap({ Double($0) }), s.count == 2 { w.setContentSize(.init(width: s[0], height: s[1])) }
        if quiet { w.orderBack(nil) }
    }

    /// Sends a real key event to this app's own window.
    static func send(_ key: String) {
        guard on, let w = NSApp.windows.max(by: { $0.frame.width < $1.frame.width }) else { return }
        let keys: [String: (UInt16, String)] = ["left": (123, "\u{F702}"), "right": (124, "\u{F703}"), "down": (125, "\u{F701}"), "up": (126, "\u{F700}"),
                                                "space": (49, " "), "return": (36, "\r"), "delete": (51, "\u{7F}"), "esc": (53, "\u{1B}"), "cmd-n": (45, "n"), "cmd-del": (51, "\u{7F}")]
        guard let (code, chars) = keys[key] else { return }
        let arrow = (123...126).contains(code)
        for t in [NSEvent.EventType.keyDown, .keyUp] {
            guard let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: key.hasPrefix("cmd") ? .command : arrow ? [.function, .numericPad] : [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: w.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) else { continue }
            if t == .keyDown && key.hasPrefix("cmd") && w.performKeyEquivalent(with: e) { continue }
            w.sendEvent(e)
        }
    }

    /// Runs one step at a time: keys20, keys1, keys0, select:NAME, show, copy, add, replace, delete, confirm, wait, key:right ...
    static func run(_ deck: Deck, select: @escaping (String) -> Void, press: @escaping (String) -> Void) async {
        guard on, let steps = env["KEYDECK_STATE"]?.split(separator: ",").map(String.init) else { return }
        for step in steps {
            let p = step.split(separator: ":", maxSplits: 1).map(String.init)
            switch p[0] {
            case "keys20":
                for n in ["SLACK_BOT_TOKEN", "HF_TOKEN", "GROQ_API_KEY", "MISTRAL_API_KEY", "ELEVENLABS_API_KEY", "OPENROUTER_API_KEY", "VERCEL_TOKEN", "MY_OPENAI_WORK_KEY", "FIGMA_ACCESS_TOKEN", "WEATHER_API_KEY", "XAI_API_KEY", "PINECONE_API_KEY"] { deck.save(n, "made-up-\(n.lowercased())-0123456789") }
            case "keys": for n in p[1].split(separator: "+") { deck.save(String(n), "made-up-0123456789") }
            case "known":
                let r = p[1].split(separator: "-").compactMap { Int($0) }
                for k in Provider.known[r[0]..<min(r[1], Provider.known.count)] { deck.save(k.id, "made-up-0123456789") }
            case "import": deck.offerImport("OPENAI_API_KEY=sk-made-up-0123456789abcdef\nCOHERE_API_KEY=madeup0123456789\nWEATHER_API_KEY=abc0123456789")
            case "bare": deck.offerImport("gsk_madeup0123456789abcdefghij0123456789")
            case "keys1": for e in deck.entries.dropFirst() { deck.delete(e.name); try? await Task.sleep(for: .milliseconds(40)) }
            case "keys0": for e in deck.entries { deck.delete(e.name); try? await Task.sleep(for: .milliseconds(40)) }
            case "set": set(p[1])
            case "label": let kv = p[1].split(separator: "=", maxSplits: 1).map(String.init); deck.setLabel(kv[0], kv[1])
            case "audit": audit(); fflush(stdout)
            case "select": select(p[1])
            case "wait": try? await Task.sleep(for: .seconds(Double(p.count > 1 ? p[1] : "1") ?? 1))
            case "save": deck.save(p[1], "made-up-0123456789")
            default: press(step)
            }
            try? await Task.sleep(for: .milliseconds(120))
        }
    }
}
#endif
