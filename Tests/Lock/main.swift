// Tries to get at keys while KeyDeck is locked. Made-up keys and a pretend Touch ID.
import AppKit

@MainActor final class Finger { var answer = true, asked = 0, wait: CheckedContinuation<Void, Never>?, slow = false
    func ask(_ why: String) async -> Bool { asked += 1; if slow { await withCheckedContinuation { wait = $0 } }; return answer } }
var fails = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   \(what)" : "FAIL \(what)"); if !ok { fails += 1 } }

@MainActor func run() async {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kd-lock-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appendingPathComponent("keys.env"), text = "A_KEY='fake-value-one'\nB_KEY='fake-value-two'\nODD=a b\n"
    try! text.write(to: url, atomically: true, encoding: .utf8)
    func file() -> String { try! String(contentsOf: url, encoding: .utf8) }
    let f = Finger()
    let d = Deck(file: KeyFile(url: url, notesURL: nil), meta: KeyMeta(url: dir.appendingPathComponent("i.json")), isDemo: true, gated: true, ask: f.ask)
    let a = KeyEntry(name: "A_KEY", value: "fake-value-one"), board = NSPasteboard(name: .init("local.keydeck.demo"))
    func pause() async { try? await Task.sleep(for: .milliseconds(60)) }

    func shut(_ when: String) async {
        d.reload(); check(!d.isOpen && d.entries.isEmpty && d.locked.isEmpty, "\(when): no keys are loaded, even after a reload")
        board.clearContents(); let before = f.asked
        await d.copy(a); await d.toggleReveal(a); await d.test(a)
        check(board.string(forType: .string) == nil && d.revealed == nil && d.testing.isEmpty && f.asked == before, "\(when): can't copy, show or test")
        check(d.save("A_KEY", "changed-value") != nil && !d.importAll([ImportCandidate(name: "C_KEY", value: "another-value")]).isEmpty, "\(when): can't save or import")
        d.delete("A_KEY"); d.setLabel("A_KEY", "Mine"); d.offerImport("C_KEY=abcdef123456"); d.startScan(dir)
        check(file() == text && d.sheet == nil && d.scan == nil && d.title("A_KEY") != "Mine", "\(when): can't delete, rename, paste or scan")
    }

    await shut("at launch")
    f.answer = false; await d.open(); check(!d.isOpen && d.refused, "a refused finger keeps it locked"); await shut("after a refusal")
    let n = f.asked; d.arrived(); await pause(); check(f.asked == n, "cancelling doesn't bring the prompt straight back")
    f.answer = true; await d.open(); check(d.isOpen && d.entries.count == 2 && d.locked.count == 1, "the right finger loads the keys")
    await d.toggleReveal(a); check(d.revealed == "A_KEY", "a key can be shown")
    d.sheet = .add; d.panel = .palette; d.pendingDelete = a; d.renaming = a
    d.lock(); check(d.revealed == nil && d.sheet == nil && d.panel == nil && d.pendingDelete == nil && d.renaming == nil, "locking closes everything"); await shut("after locking")

    f.slow = true; let late = Task { await d.open() }; await pause(); d.lock(); f.wait?.resume(); await late.value
    check(!d.isOpen, "an answer given before the Mac locked doesn't count")
    let two = f.asked; let x = Task { await d.open() }; await pause(); let y = Task { await d.open() }; await pause(); check(f.asked == two + 1, "only one prompt at a time")
    f.wait?.resume(); await x.value; await y.value; check(d.isOpen, "and it still opens")
    f.slow = false; d.lock(); await d.open(); d.lock(after: 1); try? await Task.sleep(for: .milliseconds(1300)); await shut("after being away")
    await d.open(); d.lock(after: 1); d.arrived(); try? await Task.sleep(for: .milliseconds(1300)); check(d.isOpen, "coming back in time keeps it open")
    NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil); await pause(); await shut("after sleep")
    await d.open(); let entry = d.entries.first!; Prefs.shared.lockAfter = 0; d.lock(); await d.open(); let z = f.asked
    await d.copy(entry); await d.copy(entry); check(f.asked == z + 2, "“every time” asks for each copy")
    check(d.save("A_KEY", "fake-value-new") == nil && file().contains("fake-value-new"), "saving works once open")
    board.clearContents(); try? FileManager.default.removeItem(at: dir)
}
Task { @MainActor in await run(); print(fails == 0 ? "LOCK TESTS PASSED" : "\(fails) FAILED"); exit(fails == 0 ? 0 : 1) }
RunLoop.main.run()
