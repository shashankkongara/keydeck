#if DEV
import AppKit
import SwiftUI

/// Only for screenshots and tests, and only with the made-up demo keys. Off unless ORBIT_STATE is set.
@MainActor enum OrbitHarness {
    nonisolated static let env = ProcessInfo.processInfo.environment
    nonisolated static let on = env["KEYDECK_DEMO"] == "1" && env["ORBIT_STATE"] != nil
    nonisolated static let rest = env["ORBIT_REST"] != nil          // behave as a real background window
    nonisolated static let forceVisible = on && !rest
    nonisolated(unsafe) static var frames = 0
    nonisolated(unsafe) private static var gpuTime = 0.0
    private nonisolated static let gate = NSLock()
    nonisolated static func gpu(_ t: Double) { gate.withLock { gpuTime += t } }
    nonisolated static func gpuTotal() -> Double { gate.withLock { gpuTime } }
    nonisolated static func frame() { if on { frames += 1 } }

    nonisolated static func note(_ s: String) { if on { print(s); fflush(stdout) } }
    nonisolated static func planned(_ p: SkyPlan) { note("plan: overlap \(p.leftover), status lines \(p.withStatus.count), reach \(Int(p.reach))") }

    /// ORBIT_FONT=Didot for every role, or ORBIT_FONTS="label=Impact,title=serif". Families may be given by name.
    static func settings(_ m: OrbitModel) {
        let p = Prefs.shared, plain = ["theme", "rounded", "serif", "sans", "mono"]
        func face(_ s: String) -> Typeface { Typeface(plain.contains(s) ? s : "family:" + s) }
        if let f = env["ORBIT_FONT"] { for r in FontRole.allCases { p.setFace(r, face(f)) } }
        for x in (env["ORBIT_FONTS"] ?? "").split(separator: ",") { let q = x.split(separator: "=").map(String.init); if q.count == 2, let r = FontRole(rawValue: q[0]) { p.setFace(r, face(q[1])) } }
        if let s = env["ORBIT_SCALE"].flatMap(Double.init) { p.textScale = s }
        if let s = env["ORBIT_MOTION"].flatMap(Motion.init(rawValue:)) { p.motion = s }
        for x in (env["ORBIT_OPT"] ?? "").split(separator: ",") {
            let q = x.split(separator: "=").map(String.init)
            if q.count == 2, let o = OrbitOptions.all.first(where: { $0.id == "orbit." + q[0] }) { p.set(o, Double(q[1]).map { .number($0) } ?? .text(q[1])) }
        }
        for x in (env["ORBIT_LABELS"] ?? "").split(separator: ";") { let q = x.split(separator: "=").map(String.init); if q.count == 2 { m.deck.setLabel(q[0], q[1]) } }
    }

    static func memory() -> Int {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
        _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return Int(i.phys_footprint >> 20)
    }

    static func prepare() { if on { NSApplication.shared.setActivationPolicy(.accessory) } }

    private static var ran = false
    nonisolated(unsafe) private static var farthest: Float = 0
    nonisolated static func moved(_ d: Float, _ dt: Float) { farthest = max(farthest, d / max(dt, 0.01)) }      // the fastest any world moved
    static func run(_ m: OrbitModel) {
        guard on, !ran else { return }; ran = true
        settings(m)
        let d = m.deck, state = env["ORBIT_STATE"]!, more = (env["ORBIT_MORE"]?.split(separator: ",").map(String.init)) ?? ["AWS_SECRET_ACCESS_KEY", "SUPABASE_KEY", "VERCEL_TOKEN", "SLACK_BOT_TOKEN", "NOTION_API_KEY", "SPOTIFY_CLIENT_SECRET", "CLOUDFLARE_API_TOKEN",
                    "REPLICATE_API_TOKEN", "HF_TOKEN", "WEATHER_API_KEY", "FIGMA_ACCESS_TOKEN", "LINEAR_API_KEY"]
        if let n = Int(env["ORBIT_KEYS"] ?? "") {
            for x in more.prefix(max(0, n - 8)) { _ = d.save(x, "demo-only-not-a-key") }
            while d.entries.count > n, let l = d.entries.last { d.delete(l.name) }
        }
        if let w = NSApp.windows.max(by: { $0.frame.width < $1.frame.width }) {
            let p = (env["ORBIT_SIZE"] ?? "1040x720").split(separator: "x").compactMap { Double($0) }
            w.setFrame(NSRect(x: w.frame.minX, y: w.frame.maxY - p[1], width: p[0], height: p[1]), display: true); w.orderBack(nil)
        }
        let name = env["ORBIT_KEY"] ?? "ANTHROPIC_API_KEY", e = d.entries.first { $0.name == name }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            switch state {
            case "hover": m.pointAt(name)
            case "select": m.pick(name)
            case "shown": if let e { m.show(e) }
            case "delete": if let e { m.askDelete(e) }
            case "replace": if let e { m.startReplace(e) }
            case "add":
                m.startAdd(); m.draftName = env["ORBIT_NAME"] ?? ""
                m.draftValue = env["ORBIT_VALUE"] ?? ""; m.picked = env["ORBIT_PICKED"] != nil
            case "tour":           // steps through keys, to check the flight
                m.pick(name); DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { m.pick(d.entries[2].name) }
            case "gallery":        // every service's world on one sheet
                guard let r = m.renderer, let path = env["ORBIT_OUT"] else { return }
                var seen = Set<String>(); let all = Provider.known.filter { seen.insert($0.service ?? $0.id).inserted }
                let cols = 12, cell = 118.0, rows = (all.count + cols - 1) / cols, img = NSImage(size: NSSize(width: Double(cols) * cell, height: Double(rows) * (cell + 16)), flipped: true) { b in
                    NSColor.black.setFill(); b.fill()
                    for (i, p) in all.enumerated() {
                        let x = Double(i % cols) * cell, y = Double(i / cols) * (cell + 16)
                        r.portrait(WorldSpec.of(p.id), storm: false, points: cell - 14)?.draw(in: NSRect(x: x + 7, y: y + 4, width: cell - 14, height: cell - 14), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                        (p.title as NSString).draw(at: NSPoint(x: x + 8, y: y + cell - 6), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.white])
                    }
                    return true
                }
                if let t = img.tiffRepresentation, let b = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) { try? b.write(to: URL(fileURLWithPath: path)); print("gallery", all.count) ; fflush(stdout) }
            case "switch":         // to another theme and back, to see that everything stops and is released
                for (t, theme) in [(1.5, AppTheme.console), (6, .orbit), (9, .console)] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + t) { let a = frames; Prefs.shared.theme = theme; print("theme", theme.rawValue, "frames", a); fflush(stdout)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { print("  2 s later: frames", frames - a, "memory", memory(), "MB"); fflush(stdout) } }
                }
            case "bench":
                var jobs: [(String?, String)] = []
                for k in [nil, "OPENAI_API_KEY", "GITHUB_TOKEN", "TELEGRAM_API_HASH", "INSTAGRAM_ACCESS_TOKEN"] { for q in ["high", "medium", "low"] { jobs.append((k, q)) } }
                @MainActor func next() {
                    guard !jobs.isEmpty else { print("done"); fflush(stdout); return }; let (k, q) = jobs.removeFirst()
                    m.pick(k); Prefs.shared.set(OrbitOptions.detail, .text(q))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { print(k ?? "overview", q, String(format: "%.2f ms", m.sky?.bench() ?? 0)); fflush(stdout); next() }
                }
                next()
            case "jump":
                let p = Prefs.shared, steps: [(String, () -> Void)] = [("nothing", {}), ("size 1.25", { p.textScale = 1.25 }), ("Impact", { p.setFace(.label, .family("Impact")) }), ("size 0.9", { p.textScale = 0.9 }), ("own font", { p.setFace(.label, .theme) }),
                    ("no status", { p.set(OrbitOptions.status, .text("off")) }), ("status", { p.set(OrbitOptions.status, .text("all")) }), ("red sun", { p.set(OrbitOptions.sun, .text("red")) }), ("long label", { d.setLabel(name, "Work account for the design team") })]
                for (i, s) in steps.enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5 + Double(i) * 2.5) { farthest = 0; let from = frames; s.1()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.3) { print("\(s.0): fastest \(Int(farthest)) points a second, \(frames - from) frames"); fflush(stdout) } } }
            case "live":           // changes settings while a key is selected
                m.pick(name)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { let p = Prefs.shared
                    for r in FontRole.allCases { p.setFace(r, .family("Didot")) }; p.textScale = 1.2; p.set(OrbitOptions.sun, .text("blue"))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { print("still selected:", m.selected ?? "none"); fflush(stdout) }
                }
            case "keys": Task { await keys(m) }
            case "search": Task { await search(m) }
            default: break
            }
        }
        if env["ORBIT_FPS"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { let a = frames, t = Date(), g = gpuTotal(); DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                let s = Date().timeIntervalSince(t), n = Double(frames - a), u = gpuTotal() - g
                print(String(format: "%.1f fps, %.2f ms GPU per frame, GPU busy %.1f%%", n / s, u * 1000 / max(n, 1), u / s * 100)); fflush(stdout) } }
        }
    }

    /// Sends real key events to the window and prints what changed. Never copies and never prints a value.
    private static func keys(_ m: OrbitModel) async {
        guard let w = m.sky?.window else { return }
        let d = m.deck
        func press(_ what: String, _ code: UInt16, _ chars: String = "") async {
            for t in [NSEvent.EventType.keyDown, .keyUp] {
                if let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) { w.sendEvent(e) }
            }
            try? await Task.sleep(for: .milliseconds(350))
            print("\(what): selected \(m.selected ?? "none"), shown \(d.revealed ?? "none"), deleting \(d.pendingDelete?.name ?? "none"), keys \(d.entries.count)\(d.sheet == nil && d.panel == nil && d.renaming == nil ? "" : ", something is open") \(w.firstResponder === m.sky ? "" : "(sky not focused)")"); fflush(stdout)
        }
        await press("right", 124, "\u{F703}"); await press("down", 125, "\u{F701}"); await press("left", 123, "\u{F702}")
        await press("space", 49, " "); await press("space", 49, " "); await press("space", 49, " "); await press("right hides it", 124, "\u{F703}")
        let before = NSPasteboard.general.changeCount; await press("return copies", 36, "\r"); print("just copied:", d.lastCopied ?? "none", "- message:", d.toast ?? "none", "- real clipboard untouched:", NSPasteboard.general.changeCount == before)
        if let e = m.selectedEntry { m.test(e) }; try? await Task.sleep(for: .milliseconds(1400)); print("test:", d.info[m.selected ?? ""]?.lastTest != nil ? "result shown" : "nothing")
        await press("type s", 1, "s"); await press("delete", 51, "\u{7F}"); await press("escape", 53, "\u{1B}"); await press("delete", 51, "\u{7F}")
        m.confirmDelete(); await press("confirmed, then right", 124, "\u{F703}")
        m.startAdd(); m.draftName = "groq api-key"; m.draftValue = "demo-only-value"; print("name becomes", m.cleanName)
        print("save error:", d.save(m.cleanName, m.draftValue) ?? "none"); m.closeForm(); try? await Task.sleep(for: .milliseconds(400))
        await press("after add, escape", 53, "\u{1B}"); await press("left wraps", 123, "\u{F702}")
        print("bad name:", d.save("9BAD", "x") ?? "none"); fflush(stdout)
    }

    /// Types into the Add form with real key events, picks with the arrow keys and saves.
    private static func search(_ m: OrbitModel) async {
        guard let w = m.sky?.window else { return }
        func send(_ code: UInt16, _ c: String) async {
            for t in [NSEvent.EventType.keyDown, .keyUp] {
                if let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code) { w.sendEvent(e) }
            }
            try? await Task.sleep(for: .milliseconds(180))
        }
        m.startAdd()
        for _ in 0..<8 { try? await Task.sleep(for: .milliseconds(250)); print("focus:", w.firstResponder.map { String(describing: type(of: $0)) } ?? "nothing", w.firstResponder is NSTextView) }
        print("focus:", w.firstResponder.map { String(describing: type(of: $0)) } ?? "nothing")
        func enter(_ t: String) async { (w.firstResponder as? NSTextView)?.insertText(t, replacementRange: NSRange(location: NSNotFound, length: 0)); try? await Task.sleep(for: .milliseconds(250)) }
        func command(_ c: Selector) async { (w.firstResponder as? NSTextView)?.doCommand(by: c); try? await Task.sleep(for: .milliseconds(300)) }
        await enter("deep")
        func fields(_ v: NSView) -> Int { (v is NSTextField ? 1 : 0) + v.subviews.map(fields).reduce(0, +) }
        print("visible:", w.occlusionState.contains(.visible), "text fields:", w.contentView.map(fields) ?? -1, "same window:", NSApp.windows.filter { $0.contentView != nil && $0.frame.width > 300 }.count); print("typed:", m.draftName, "- pointing at", m.lit ?? "none")
        await send(125, "\u{F701}"); print("down event: pointing at", m.lit ?? "none"); await command(#selector(NSResponder.moveDown(_:))); print("down command: pointing at", m.lit ?? "none")
        await command(#selector(NSResponder.insertNewline(_:))); print("return: picked", m.picked, m.cleanName)
        await enter("demo1234567890demo1234"); print("key typed:", m.draftValue.count, "characters")
        await command(#selector(NSResponder.insertNewline(_:)))
        print("saved:", m.deck.entries.contains { $0.name == m.cleanName }, "- form closed:", m.deck.sheet == nil, "- keys:", m.deck.entries.count); fflush(stdout)
        for _ in 0..<2 { try? await Task.sleep(for: .milliseconds(500)); print("focus after saving:", w.firstResponder.map { String(describing: Swift.type(of: $0)) } ?? "nothing") }
        await send(124, "\u{F703}"); print("right:", m.selected ?? "none"); await send(53, "\u{1B}"); print("escape:", m.selected ?? "none")
        m.startAdd(); try? await Task.sleep(for: .milliseconds(700)); m.closeForm(); try? await Task.sleep(for: .milliseconds(600)); await send(124, "\u{F703}"); print("cancelled, then right:", m.selected ?? "none")
        m.startAdd(); m.closeForm(); try? await Task.sleep(for: .milliseconds(600)); print("instant open and close, sheet:", m.deck.sheet.map { $0.id } ?? "none", "focus:", w.firstResponder.map { String(describing: Swift.type(of: $0)) } ?? "nothing"); fflush(stdout)
    }
}
#endif
