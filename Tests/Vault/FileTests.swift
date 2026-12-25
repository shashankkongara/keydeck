import AppKit

// Vault files on disk: the editing rules, savers at the same time, and KeyDeck killed at every step of a move.

@MainActor final class Bench {
    let dir: URL, chip = SoftChip(), notes: URL, plain: URL, vault: URL, seen: URL
    var person = true
    var app: URL { dir.appendingPathComponent("app") }
    var keptFiles: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: app.path)) ?? []).filter { $0.hasPrefix("vault.kept") }.sorted() }
    /// A vault of its own, saved as a copy, with its code.
    func savedCopy(_ name: String = "copy.keydeck") async throws -> (URL, String) {
        let (d, c) = try await on(), u = dir.appendingPathComponent(name)
        if let e = d.saveVaultCopy(to: u) { throw e }
        d.lock(); return (u, c)
    }
    init(_ at: URL? = nil, _ text: String? = sample) throws {
        dir = at ?? FileManager.default.temporaryDirectory.appendingPathComponent("kd-vault-\(UUID().uuidString)").resolvingSymlinksInPath()
        plain = dir.appendingPathComponent("s/keys.env"); vault = dir.appendingPathComponent("app/vault.keydeck"); seen = dir.appendingPathComponent("prefs/seen.json"); notes = dir.appendingPathComponent("CLAUDE.md")
        if at == nil {
            for d in ["s", "app", "prefs"] { try FileManager.default.createDirectory(at: dir.appendingPathComponent(d), withIntermediateDirectories: true) }
            if let text { try Data(text.utf8).write(to: plain) }
            try "- Available names: `OLD`\n".write(to: notes, atomically: true, encoding: .utf8)
        }
    }
    var place: VaultPlace { VaultPlace(vault: vault, plain: KeyFile(url: plain, notesURL: notes), memory: VaultMemory(url: seen), chip: patient) }
    lazy var patient = PatientChip(chip, prompt: 20, quick: 2, grace: 0.3)
    func deck() -> Deck { Deck(file: place.plain, meta: KeyMeta(url: dir.appendingPathComponent("app/info.json")), vaultPlace: place, isDemo: true, gated: true) { [unowned self] _ in self.person } }
    func has(_ u: URL) -> Bool { FileManager.default.fileExists(atPath: u.path) }
    var plainText: String? { try? String(contentsOf: plain, encoding: .utf8) }
    /// Nothing readable anywhere, apart from what's named.
    func readable(_ value: String = "fake-value") -> [String] {
        (FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []).filter { (try? Data(contentsOf: $0))?.range(of: Data(value.utf8)) != nil }.map(\.lastPathComponent).sorted()
    }
    /// An open deck with the vault on, and its code.
    func on() async throws -> (Deck, String) {
        let d = deck(); await d.open()
        let code = try await d.beginVault().get()
        if let e = await d.finishVault(typedCode: code) { throw e }
        return (d, code)
    }
    func done() { try? FileManager.default.removeItem(at: dir) }
}

/// Runs in a program of its own, which stops itself at the given step.
@MainActor func crash(_ a: [String]) async {
    let b = try! Bench(URL(fileURLWithPath: a[3])), scene = a[1], step = VaultStep(rawValue: a[2])!
    VaultStep.reached = { if $0 == step { kill(getpid(), SIGKILL); sleep(5) } }
    func ready() { }
    let d = b.deck(); await d.open()
    switch scene {
    case "in": let c = try! await d.beginVault().get(); try! c.write(to: b.dir.appendingPathComponent("code"), atomically: true, encoding: .utf8); _ = await d.finishVault(typedCode: c)
    case "out": _ = await d.turnOffVault()
    case "save": _ = d.save("LATE", "value-late")
    case "delete": d.delete("B_KEY")
    case "copy": d.lock(); _ = d.useVaultCopy(from: b.dir.appendingPathComponent("copy.keydeck"))
    default: let c = try! await d.newRecoveryCode().get(); try! c.write(to: b.dir.appendingPathComponent("code2"), atomically: true, encoding: .utf8); _ = await d.confirmNewRecoveryCode(typed: c)
    }
    exit(3)     // the step never came
}

@MainActor func fileTests() async throws {
    // The same rules as for the plain file
    do {
        let b = try Bench(), (d, _) = try await b.on(), s = d.works.session!, f = b.place.file(s)
        func text() throws -> String { String(decoding: try s.read(Data(contentsOf: b.vault)), as: UTF8.self) }
        check(try text() == sample, "the vault holds the plain file's exact bytes")
        try f.set(name: "A_KEY", value: "changed-1")
        check(try text() == sample.replacingOccurrences(of: "\"fake-value-one\"", with: "'changed-1'"), "an edit changes only its own bytes")
        try f.set(name: "NEW_KEY", value: "x"); try f.delete(name: "B_KEY")
        check(try f.contents().entries.map(\.name) == ["A_KEY", "NEW_KEY"] && f.contents().locked.map(\.name) == ["ODD"], "add, delete and locked lines work")
        check(try VaultFile(Data(contentsOf: b.vault)).header.names == ["A_KEY", "ODD", "NEW_KEY"], "the names in the header follow")
        check(try String(contentsOf: b.notes, encoding: .utf8) == "- Available names: `A_KEY`, `ODD`, `NEW_KEY`\n", "and so does the line in CLAUDE.md")
        let was = try Data(contentsOf: b.vault)
        check(throwsAny { try f.set(name: "A_KEY", value: "a'b") } && throwsAny { try f.set(name: "9", value: "a") } && (try? Data(contentsOf: b.vault)) == was, "a refused edit leaves the vault alone")
        let mode = try FileManager.default.attributesOfItem(atPath: b.vault.path)[.posixPermissions] as! Int, folder = try FileManager.default.attributesOfItem(atPath: b.vault.deletingLastPathComponent().path)[.posixPermissions] as! Int
        check(mode == 0o600 && folder == 0o700, "the vault and its folder are private")
        try was.dropLast().write(to: b.vault)
        check(throwsAny { try f.set(name: "A_KEY", value: "z") } && throwsAny { try f.delete(name: "A_KEY") } && (try? Data(contentsOf: b.vault)) == was.dropLast(), "a damaged vault is never written over")
        try FileManager.default.removeItem(at: b.vault)
        check(throwsAny { try f.set(name: "A_KEY", value: "z") } && throwsAny { _ = try f.contents() } && !b.has(b.vault), "a missing vault isn't read as empty or made anew")
        b.done()
    }

    // Many savers, each with a session of its own, as two KeyDecks would have
    do {
        let b = try Bench(), (d, code) = try await b.on(), place = b.place, raw = try Data(contentsOf: b.vault)
        let sessions = try (0..<6).map { _ in try VaultFile(raw).open(RecoveryCode(typed: code)).session }
        let left: Int = await withCheckedContinuation { c in DispatchQueue.global().async {
            let lost = NSLock(); nonisolated(unsafe) var n = 0
            DispatchQueue.concurrentPerform(iterations: 6) { i in
                let f = place.file(sessions[i])
                for k in 0..<12 { var ok = false; for _ in 0..<40 where !ok { ok = (try? f.set(name: "T\(i)_\(k)", value: "v\(i)-\(k)")) != nil }; if !ok { lost.withLock { n += 1 } } }
            }
            c.resume(returning: n)
        } }
        d.reload(); let all = Dictionary(uniqueKeysWithValues: d.entries.map { ($0.name, $0.value) })
        check(left == 0 && (0..<6).allSatisfy { i in (0..<12).allSatisfy { all["T\(i)_\($0)"] == "v\(i)-\($0)" } } && all["A_KEY"] == "fake-value-one", "72 saves from six places at once all arrive")
        check(try VaultFile(Data(contentsOf: b.vault)).header.saves >= 73 && FileManager.default.contentsOfDirectory(atPath: b.vault.deletingLastPathComponent().path).allSatisfy { !$0.hasPrefix(".keydeck-") }, "each counted, and nothing is left behind")
        b.done()
    }

    // Killed at every step
    let scenes: [(String, [VaultStep])] = [("in", [.pendingWritten, .proven, .noted, .vaultInPlace, .plainSetAside, .plainCompared, .plainDeleted, .remembered, .inDone]),
                                           ("out", [.markedOut, .plainWritten, .plainChecked, .forgotten, .previousDeleted, .vaultDeleted]), ("code", [.newCodeRemembered, .newCodeWritten, .newCodeDone]),
                                           ("save", [.previousKept]), ("delete", [.keyDeleted]), ("copy", [.incomingWritten, .copyInPlace, .oldNamed])]
    check(Set(scenes.flatMap(\.1)) == Set(VaultStep.allCases), "every step of every move is covered")
    var jobs: [(String, VaultStep, Bench, String?, Process)] = []
    for (scene, steps) in scenes { for step in steps {
        let b = try Bench(); var code: String?
        if scene != "in" { let (d, c) = try await b.on(); code = c; if scene == "copy" { check(d.saveVaultCopy(to: b.dir.appendingPathComponent("copy.keydeck")) == nil && d.save("NEWER", "value-newer") == nil, "(a copy, and a newer vault)") }; d.lock() }
        let p = Process(); p.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]).absoluteURL; p.arguments = ["crash", scene, step.rawValue, b.dir.path]; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run(); jobs.append((scene, step, b, code, p))
    } }
    for (scene, step, b, first, p) in jobs {
        while p.isRunning { try await Task.sleep(for: .milliseconds(10)) }
        if scene == "copy" {
            let copy = try Data(contentsOf: b.dir.appendingPathComponent("copy.keydeck")), d = b.deck(); await d.open()
            let newer = d.entries.contains { $0.name == "NEWER" }, keptOnes = try b.keptFiles.map { try VaultFile(Data(contentsOf: b.app.appendingPathComponent($0))).open(RecoveryCode(typed: first!)).text }
            check(p.terminationStatus == SIGKILL && d.isOpen && d.vault == .on && newer == (step == .incomingWritten) && !b.has(b.place.incoming) && copy.count > 0
                  && (newer || keptOnes.contains { String(decoding: $0, as: UTF8.self).contains("NEWER") }), "killed at copy.\(step.rawValue): opens with \(newer ? "the vault from before" : "the copy, and the vault from before is kept")")
            b.done(); continue
        }
        if scene == "delete" {
            check((try? VaultFile(Data(contentsOf: b.place.previous)).header.names.contains("B_KEY")) == true, "(the version before still has the deleted key)")
            let d = b.deck(); await d.open()
            let now = try VaultFile(Data(contentsOf: b.place.previous)).open(RecoveryCode(typed: first!)).text
            check(p.terminationStatus == SIGKILL && d.isOpen && d.entries.map(\.name) == ["A_KEY"] && !String(decoding: now, as: UTF8.self).contains("B_KEY") && String(decoding: now, as: UTF8.self).contains("fake-value-one"), "killed at delete.\(step.rawValue): the next unlock takes the deleted key out of the version before")
            b.done(); continue
        }
        let killed = p.terminationReason == .uncaughtSignal && p.terminationStatus == SIGKILL
        let hadPlain = b.has(b.plain), hadVault = b.has(b.vault), set = b.has(b.place.aside)
        let d = b.deck(); await d.open()
        let text = (try? d.file.contents().entries.map(\.value)) ?? []
        let whole = d.isOpen && text == ["fake-value-one", "fake-value-two"] && d.entries.count == 2 && d.locked.map(\.name) == ["ODD"]
        let one = d.vault == .on ? b.has(b.vault) && b.readable() == [] : d.vault == .off && b.readable() == ["keys.env"] && b.plainText == sample && !b.has(b.vault) && !b.has(b.seen)
        let clean = !b.has(b.place.pending) && !b.has(b.place.aside) && d.plainFile == nil && d.plainCopies.isEmpty
        let expected: Bool
        switch scene {
        case "in": expected = (d.vault == .on) == ![.pendingWritten, .proven, .noted].contains(step)
        case "out": expected = (d.vault == .on) == [.markedOut].contains(step)
        default: expected = d.vault == .on
        }
        check(killed && whole && one && clean && expected, "killed at \(scene).\(step.rawValue) (left \([hadPlain ? "plain" : nil, set ? "aside" : nil, hadVault ? "vault" : nil].compactMap { $0 }.joined(separator: "+"))): opens with every key, \(d.vault == .on ? "in the vault" : "in the plain file"), and tidied up \(killed && whole && one && clean && expected ? "" : "\(killed) \(whole) \(one) \(clean) \(expected) \(d.vault) \(b.readable())")")
        if d.vault == .on {
            check(try VaultFile(Data(contentsOf: b.vault)).header.move == nil && d.save("AFTER", "z-value") == nil, "and it can be saved to")
            // Whichever code belongs to what's on disk opens it, and only that one.
            let new = try? String(contentsOf: b.dir.appendingPathComponent(scene == "in" ? "code" : "code2"), encoding: .utf8), f = try VaultFile(Data(contentsOf: b.vault))
            let codes = [first, new].compactMap { $0 }, work = codes.filter { c in (try? f.open(RecoveryCode(typed: c))) != nil }
            check(work == [scene == "in" ? new! : scene == "code" && step != .newCodeRemembered ? new! : first!], "exactly one code opens it")
            d.lock(); await d.open(); check(d.isOpen && d.error == nil && d.note == nil && d.entries.count == 3 && !d.codeIsOlder && b.keptFiles.isEmpty && (try? VaultFile(Data(contentsOf: b.place.previous)).header.recovery) == (try? VaultFile(Data(contentsOf: b.vault)).header.recovery), "and it opens again without a warning")
        }
        b.done()
    }
    do {        // cut short in the middle of writing the plain file back
        let b = try Bench(); let (d, _) = try await b.on(); d.lock()
        var h = try VaultFile(Data(contentsOf: b.vault)); let s = try h.open(b.chip, noted: nil, reason: "", stop: PromptStop()).session; var x = h.header; x.move = .out
        try s.write(Data(sample.utf8), x).write(to: b.vault); h = try VaultFile(Data(contentsOf: b.vault))
        try sample.write(to: b.dir.appendingPathComponent("s/.keydeck-\(UUID().uuidString)"), atomically: false, encoding: .utf8)
        await d.open(); check(h.header.move == .out && d.isOpen && d.vault == .on && b.readable() == [], "a half-written plain file is cleaned up too")
        b.done()
    }
    let gone = try Bench(); let (g, _) = try await gone.on(); g.lock()
    try FileManager.default.moveItem(at: gone.vault, to: gone.dir.appendingPathComponent("kept")); try "X_KEY='planted'\n".write(to: gone.plain, atomically: true, encoding: .utf8)
    let h = gone.deck(); await h.open()
    check(!h.isOpen && h.vaultTrouble == .damaged && h.vaultIsMissing && h.entries.isEmpty, "a vault that vanished isn't quietly replaced by a plain file")
    gone.done()
}
func throwsAny(_ b: () throws -> Void) -> Bool { do { try b(); return false } catch { return true } }
