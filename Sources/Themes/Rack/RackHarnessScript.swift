#if DEV
import AppKit

/// Drives the app with its own key events, sent only to its own window, and prints names and states (never values).
@MainActor enum HarnessScript {
    /// Rapid adding, replacing, deleting, selecting and lifting, to shake out crashes.
    static func churn(_ deck: Deck, select: (String?) -> Void, lift: (String?) -> Void) async {
        guard RackHarness.on, deck.isDemo else { return }
        for i in 0..<60 {
            let extra = ["MISTRAL_API_KEY", "GROQ_API_KEY", "CHURN_\(i % 7)_KEY", "HF_TOKEN"][i % 4]
            switch i % 6 {
            case 0, 1: deck.save(extra, "fake-" + String(repeating: "demo", count: 9))
            case 2: select(deck.entries.randomElement()?.name)
            case 3: lift(deck.entries.randomElement()?.name); if let e = deck.entries.randomElement() { await deck.toggleReveal(e) }
            case 4: if deck.entries.count > 1, let e = deck.entries.randomElement() { deck.delete(e.name) }
            default: lift(nil); deck.sheet = i % 12 == 5 ? .add : nil
            }
            try? await Task.sleep(for: .milliseconds(i % 5 == 0 ? 0 : 90))
        }
        while let e = deck.entries.first { deck.delete(e.name) }      // down to an empty wall and back
        try? await Task.sleep(for: .milliseconds(200)); deck.save("OPENAI_API_KEY", "sk-" + String(repeating: "demo", count: 9))
        try? await Task.sleep(for: .milliseconds(400)); print("churn done, \(deck.entries.count) keys"); fflush(stdout)
    }

    /// Changes every setting while a key is lifted, then while the wall is showing. Selection must survive.
    static func settings(_ p: Prefs, _ hands: RackHarness.Hands) async {
        hands.lift("STRIPE_API_KEY")
        for step in 0..<2 {
            for o in RackOptions.all {
                if case .choice(let c) = o.kind { for v in c { p.set(o, .text(v.id)); try? await Task.sleep(for: .milliseconds(120)) } }
                if case .slider(let r, _, _) = o.kind { for i in 0...6 { p.set(o, .number(r.lowerBound + (r.upperBound - r.lowerBound) * Double(i) / 6)); try? await Task.sleep(for: .milliseconds(40)) } }
            }
            for f in ["Zapfino", "Impact", "Didot", "Menlo"] { for r in FontRole.allCases { p.setFace(r, .family(f)) }; try? await Task.sleep(for: .milliseconds(150)) }
            for s in [0.9, 1.25, 1] { p.textScale = s; try? await Task.sleep(for: .milliseconds(100)) }
            for m in Motion.allCases { p.motion = m; try? await Task.sleep(for: .milliseconds(80)) }
            RackScene.mark("settings pass \(step): \(hands.state())"); p.resetAppearance()
            if step == 0 { hands.lift(nil); hands.select("GITHUB_TOKEN") }
        }
    }

    static func run(_ deck: Deck, _ state: @escaping () -> String) async {
        guard RackHarness.on, let w = NSApp.windows.first(where: { $0.contentView != nil && $0.isVisible }) else { return }
        func key(_ label: String, _ code: UInt16, _ ch: String, cmd: Bool = false) async {
            for t in [NSEvent.EventType.keyDown, .keyUp] {
                if let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: cmd ? .command : [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code) {
                    if cmd, t == .keyDown, w.performKeyEquivalent(with: e) { continue }
                    w.sendEvent(e)
                }
            }
            try? await Task.sleep(for: .seconds(0.9)); print("\(label): \(state())"); fflush(stdout)
        }
        defer { print("script done, \(deck.entries.count) keys"); fflush(stdout) }
        func arrow(_ u: Int) -> String { String(UnicodeScalar(u)!) }
        await key("right", 124, arrow(NSRightArrowFunctionKey)); await key("right", 124, arrow(NSRightArrowFunctionKey))
        await key("down", 125, arrow(NSDownArrowFunctionKey)); await key("space", 49, " ")
        await key("left", 123, arrow(NSLeftArrowFunctionKey)); await key("space", 49, " "); await key("space", 49, " ")
        await key("escape", 53, "\u{1b}"); await key("delete", 51, "\u{7f}"); await key("escape", 53, "\u{1b}")
        // After each shared panel closes, the arrow keys must reach the wall again.
        var turn = false
        for (what, open, shut) in [("error", { deck.error = "Test" }, { deck.error = nil }), ("search", { deck.panel = .palette }, { deck.panel = nil }), ("radar", { deck.panel = .radar }, { deck.panel = nil }),
                                   ("rename", { deck.renaming = deck.entries[0] }, { deck.renaming = nil }), ("add", { deck.sheet = .add }, { deck.sheet = nil }),
                                   ("import", { deck.offerImport("MISTRAL_API_KEY=" + String(repeating: "demo", count: 9)) }, { deck.sheet = nil }), ("delete", { deck.pendingDelete = deck.entries[0] }, { deck.pendingDelete = nil })] as [(String, () -> Void, () -> Void)] {
            open(); try? await Task.sleep(for: .seconds(0.6)); shut(); try? await Task.sleep(for: .seconds(0.6))
            turn.toggle(); await key("after \(what), \(turn ? "right" : "left")", turn ? 124 : 123, arrow(turn ? NSRightArrowFunctionKey : NSLeftArrowFunctionKey))
        }
        await key("return", 36, "\r")
        await key("cmd-n", 45, "n", cmd: true)
        print("save error: \(deck.save("MISTRAL_API_KEY", "fake-demo-demo-demo") ?? "none")"); deck.sheet = nil
        try? await Task.sleep(for: .seconds(1)); print("after save: \(state())")
        deck.delete("STRIPE_API_KEY"); try? await Task.sleep(for: .seconds(1.5)); print("after delete: \(state())"); fflush(stdout)
    }
}
#endif
