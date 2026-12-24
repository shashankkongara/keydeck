import Foundation

// The keys file is edited in place, so nothing else in it may change. The shell itself is the judge here.
// Made-up values only. Run the program with "fuzz 20000" for a longer random run.

private let fm = FileManager.default

/// Reads env files with the real shell. Each file is loaded in its own subshell with no commands available.
enum Shell {
    static func read(_ files: [URL], names: [String], in dir: URL) -> [[String: String]] {
        let script = """
        for f in "$@"; do ( set +e; PATH=/nonexistent; for n in $NAMES; do unset $n; done; source "$f" >/dev/null 2>&1 </dev/null
        for n in $NAMES; do if [ -n "${!n+x}" ]; then printf '%s\\1%s\\2' "$n" "${!n}"; fi; done ) ; printf '\\3'; done
        """
        let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["--noprofile", "--norc", "-c", script, "bash"] + files.map(\.path); p.currentDirectoryURL = dir
        p.environment = ["NAMES": names.joined(separator: " "), "LC_ALL": "en_US.UTF-8"]
        p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        try! p.run(); let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return d.split(separator: 3, omittingEmptySubsequences: false).dropLast().map { file in
            var r: [String: String] = [:]
            for pair in file.split(separator: 2) { let b = pair.split(separator: 1, maxSplits: 1, omittingEmptySubsequences: false); r[String(decoding: b[0], as: UTF8.self)] = String(decoding: b[1], as: UTF8.self) }
            return r
        }
    }
}

func runSafetyTests() throws {
    let dir = fm.temporaryDirectory.appendingPathComponent("kd-safe-\(UUID().uuidString)").resolvingSymlinksInPath()
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    var t = Date()
    func lap(_ what: String) { if CommandLine.arguments.contains("times") { print("     \(what): \(String(format: "%.2f", Date().timeIntervalSince(t))) s") }; t = Date() }
    try editing(dir); lap("editing"); try writers(dir); lap("writers"); try notes(dir); importing(); lap("importing"); names(); try clamps(dir); lap("names")
    try fuzz(dir, 600); lap("fuzz")
}

func runLongFuzz(_ n: Int) throws {
    let dir = fm.temporaryDirectory.appendingPathComponent("kd-fuzz-\(UUID().uuidString)").resolvingSymlinksInPath()
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    try fuzz(dir, n)
}

// MARK: the review's cases

private func editing(_ dir: URL) throws {
    let f = dir.appendingPathComponent("k.env"), k = KeyFile(url: f, notesURL: nil)
    func put(_ s: String) { try! Data(s.utf8).write(to: f) }
    func got() -> String { String(decoding: (try? Data(contentsOf: f)) ?? Data(), as: UTF8.self) }
    func seen() -> [String: String] { Dictionary(uniqueKeysWithValues: ((try? k.load()) ?? []).map { ($0.name, $0.value) }) }
    func shell(_ names: String...) -> [String: String] { Shell.read([f], names: names, in: dir)[0] }
    /// The edit is refused with a helpful message and the file is untouched.
    func refuses(_ b: () throws -> Void) -> Bool {
        let before = got()
        do { try b(); return false } catch { return got() == before && error.localizedDescription.contains("text editor") }
    }

    let conf = "FIRST='one'\nCONF=\"[x]\nhost=db\nport=5\n\"\nLAST='zz'\n"
    put(conf)
    check(seen() == ["FIRST": "one", "CONF": "[x]\nhost=db\nport=5\n", "LAST": "zz"] && seen() == shell("FIRST", "CONF", "host", "port", "LAST"), "lines inside a value aren't keys")
    try k.set(name: "CONF", value: "new"); check(got() == "FIRST='one'\nCONF='new'\nLAST='zz'\n", "replacing a value with NAME= lines inside")
    put(conf); try k.delete(name: "CONF"); check(got() == "FIRST='one'\nLAST='zz'\n", "deleting it")

    let js = "FIRST='one'\nGCP=\"{\n  \\\"type\\\": \\\"svc\\\",\n  \\\"id\\\": \\\"x\\\"\n}\"\nLAST='zz'\nMORE='yy'\n"
    put(js); check(seen() == ["FIRST": "one", "LAST": "zz", "MORE": "yy"] && (try? k.contents().locked.map(\.replaceable)) == [true], "escaped quotes over several lines")
    try k.delete(name: "GCP"); check(got() == "FIRST='one'\nLAST='zz'\nMORE='yy'\n", "deleting a value with escaped quotes")
    put(js); try k.set(name: "GCP", value: "new"); check(shell("FIRST", "GCP", "LAST", "MORE") == ["FIRST": "one", "GCP": "new", "LAST": "zz", "MORE": "yy"], "replacing it")

    for line in ["export A=1 B=2", "A='1'; B='2'", "A=1 B=2"] {
        put(line + "\nC=3\n")
        check(seen() == ["C": "3"] && refuses { try k.set(name: "A", value: "9") } && refuses { try k.delete(name: "B") } && (try? k.contents().locked.map(\.replaceable)) == [false, false], "two on a line are left alone: \(line)")
        try k.set(name: "C", value: "4"); check(got() == line + "\nC='4'\n", "their neighbour can be edited")
    }
    // Not certain, but alone on the line: never shown, and the whole line can be replaced or deleted.
    for (text, after) in [("A=two words", ""), ("A=My App Name # mine", " # mine"), ("A=https://x.com/?a=1&b=2", ""), ("A=p@ss(1)", ""), ("A=pa$$word", ""), ("A=$B", ""), ("A=\"x${B}y\"", ""), ("A=a#b", ""), ("A='abc'#note", ""), ("A={\"a\":\"b c\"}", ""), ("A=ab;cd", ""),
                          ("A=C:\\x\\y", ""), ("A=~/x", ""), ("A=it's", ""), ("A='it'\\''s'", ""), ("A='abc'def", ""), ("A=\"a\\nb\" # c", " # c"), ("A=`x` # y", " # y"), ("A=x|y", ""), ("A=abc\u{A0}", ""), ("A = My App", ""), ("A=\"a # b\" c", ""), ("A=(1 2)", "")] {
        for end in ["\n", "\r\n"] {
            let whole = "Z='26'\(end)\(text)\(end)# end\(end)"; put(whole)
            let l = try k.contents().locked
            var ok = seen() == ["Z": "26"] && l.count == 1 && l[0].name == "A" && l[0].line == 2 && !l[0].shown && l[0].replaceable
            try k.set(name: "A", value: "9"); ok = ok && got() == "Z='26'\(end)A='9'\(after)\(end)# end\(end)" && seen()["A"] == "9"
            put(whole); try k.delete(name: "A"); ok = ok && got() == "Z='26'\(end)# end\(end)"
            put(whole); try k.set(name: "Z", value: "27"); ok = ok && got() == whole.replacingOccurrences(of: "26", with: "27")
            check(ok, "uncertain, but the whole line can go: \(text)")
        }
    }
    for (text, why) in [("A=1\rB=2\rC=3\r", "bare returns"), ("A=abc\\\ndef\n", "a line that goes on"), ("A=$(cat <<X\nB=5\nX\n)\n", "a command over several lines"), ("A='oops\n", "an open quote"), ("A='1'\nA+=2\n", "a later line"),
                        ("if true; then\nA=1\nfi\nA='2'\nunset A\n", "a script"), ("A=1; echo hi\n", "a command after it"), ("A=x && B=2\n", "a command joined to it"), ("A=-----BEGIN K-----\nProc-Type: 4\n\nx\n", "the start of a private key"), ("A='a\nB=1'x\n", "quotes over several lines")] {
        put("Z='26'\n" + text)
        check(seen() == ["Z": "26"] && refuses { try k.set(name: "A", value: "9") } && refuses { try k.delete(name: "A") }, "not shown and not edited: \(why)")
        let locked = try k.contents().locked
        check(locked.map(\.name) == ["A"] && !locked[0].shown && !locked[0].replaceable && locked[0].line >= 2, "and named as needing a text editor")
        try k.set(name: "Z", value: "27"); check(got() == "Z='27'\n" + text, "the key above it can still be edited")
    }
    put("B='1'\nA=x\\\nB=2\nabcDEF==\n"); check(seen().isEmpty, "a key that some readers find again further down isn't certain")
    // What the shell, python-dotenv and Node's parseEnv read, looked up once with the real ones.
    for (text, value) in [("A=x=y==", "x=y=="), ("A=\"a'b\"", "a'b"), ("A='say \"x\"' # it's", "say \"x\""), ("A=\"a#b $ 100% \\d\"", "a#b $ 100% \\d"), ("A=a", "a"), (" export A=é/:@,+%!*[x]", "é/:@,+%!*[x]"), ("A=\"l1\nB=2\n\"", "l1\nB=2\n"), ("A=''", "")] {
        put(text + "\n"); check(seen() == ["A": value] && seen() == shell("A"), "everyone agrees on: \(text.replacingOccurrences(of: "\n", with: " "))")
    }
    put("A='='\nB=''\n"); check(seen() == ["A": "=", "B": ""], "a value that is only an equals sign")
    put("P='a\nb'x\nA='1'\nC=; unset A\ndeclare F=2\nF= echo\n"); check(seen().isEmpty, "unset further along a line counts, and so does a value set by script")
    put("Z='1'\ncat <<X\nB='2'\n"); check(seen() == ["Z": "1"], "nothing is certain below a <<WORD that never ends")
    do { try k.set(name: "N", value: "1"); check(false, "and nothing is added there") } catch { check(got() == "Z='1'\ncat <<X\nB='2'\n", "and nothing is added there") }
    put("A='oops\nB='1'\nC='2'\n"); try k.set(name: "C", value: "3"); check(got() == "A='oops\nB='1'\nC='3'\n", "keys below a stray quote stay editable")
    put("export A='1'\nA='2' # keep\n"); try k.set(name: "A", value: "3"); check(got() == "export A='1'\nA='3' # keep\n", "the last duplicate is the one changed")
    put("A='1'\r\nP='x\r\nA=5\r\n'\r\n"); check(seen() == ["A": "1", "P": "x\nA=5\n"], "Windows line endings inside a value")
    try k.set(name: "A", value: "2"); check(got() == "A='2'\r\nP='x\r\nA=5\r\n'\r\n", "stay as they were")

    // Many at once
    put("A='1'\nB='x'; B=y\n# end\n")
    let failed = try k.set(many: [KeyEntry(name: "A", value: "2"), KeyEntry(name: "B", value: "x"), KeyEntry(name: "N", value: "3"), KeyEntry(name: "1", value: "x"), KeyEntry(name: "N", value: "4"), KeyEntry(name: "Q", value: "a\nb")])
    check(got() == "A='2'\nB='x'; B=y\n# end\nN='4'\n" && failed.map(\.name) == ["1", "Q", "B"], "several keys in one write, with the ones that failed")
    put(""); let t = Date()
    let none = try k.set(many: (0..<500).map { KeyEntry(name: "K\($0)", value: String(repeating: "x", count: 60)) })
    let took = Date().timeIntervalSince(t); check(none.isEmpty && seen().count == 500 && took < 0.5, "500 keys in \(String(format: "%.3f", took)) s")
}

private func writers(_ dir: URL) throws {
    let home = dir.appendingPathComponent("busy"), f = home.appendingPathComponent("k.env"), k = KeyFile(url: f, notesURL: nil)
    try k.set(name: "FIRST", value: "1")
    let group = DispatchGroup(), lock = NSLock(); nonisolated(unsafe) var saved = 1
    for t in 0..<4 { DispatchQueue.global().async(group: group) { for i in 0..<50 { while (try? k.set(name: "T\(t)_\(i)", value: "v")) == nil {}; lock.withLock { saved += 1 } } } }
    group.wait()
    check(try k.load().count == 201 && saved == 201, "200 saves from four writers are all kept")
    // A program that knows nothing of the lock, saving the way editors do.
    nonisolated(unsafe) var outside = 0
    DispatchQueue.global().async(group: group) {
        for i in 0..<60 {
            while true {
                guard let (d, s) = try? PrivateFile.read(f) else { continue }
                let tmp = home.appendingPathComponent("other"); try! (d + Data("O\(i)='v'\n".utf8)).write(to: tmp)
                if (try? PrivateFile.Stamp.of(f.path)) == s, rename(tmp.path, f.path) == 0 { outside += 1; break }
            }
            usleep(1500)
        }
    }
    DispatchQueue.global().async(group: group) { for i in 0..<60 { try? k.set(name: "I\(i)", value: "v"); usleep(1000) } }
    group.wait()
    let all = try k.load().map(\.name); check(all.filter { $0.hasPrefix("O") }.count == 60, "never loses what another program saved (it kept \(all.filter { $0.hasPrefix("I") }.count) of our 60)")
    check(try fm.contentsOfDirectory(atPath: home.path) == ["k.env"], "no stray files left")

    // Someone holds the lock: give up with a clear message, soon.
    let fd = open(home.path, O_RDONLY); flock(fd, LOCK_EX)
    let t = Date(); var said = ""
    do { try k.set(name: "LATE", value: "1") } catch { said = error.localizedDescription }
    let took = Date().timeIntervalSince(t); close(fd)
    check(said.contains("Another program") && took < 0.6, "a busy file is reported after \(String(format: "%.1f", took)) s")
    try k.set(name: "LATE", value: "1"); check(try k.load().last?.name == "LATE", "and works again afterwards")
    // The file changes in every attempt.
    var n = 0; said = ""
    do { try PrivateFile.update(f) { old in n += 1; try Data("X\(n)='\(n)'\n".utf8).write(to: f); return old } } catch { said = error.localizedDescription }
    check(said.contains("Another program") && n > 1 && (try? k.load().map(\.name)) == ["X\(n)"], "a file that never holds still is left alone")
    check(try fm.contentsOfDirectory(atPath: home.path) == ["k.env"], "with nothing left behind")

    // Copies left by a KeyDeck that was killed
    func leave(_ name: String, old: Bool = true) { let u = home.appendingPathComponent(name); try! Data("K='1'".utf8).write(to: u) }
    let ours = ".keydeck-" + UUID().uuidString, links = ".keydeck-" + UUID().uuidString, others = [".keydeck-notes", ".keydeck-" + UUID().uuidString.lowercased(), ".keydeck-" + UUID().uuidString + ".txt", "keydeck-" + UUID().uuidString]
    ([ours] + others).forEach { leave($0) }; try fm.createSymbolicLink(atPath: home.appendingPathComponent(links).path, withDestinationPath: "k.env")
    func there() -> Set<String> { Set((try? fm.contentsOfDirectory(atPath: home.path)) ?? []) }
    let before = there(); _ = try k.load(); try k.set(name: "S", value: "1"); check(there() == before, "a fresh copy may still be in use, so it stays")
    PrivateFile.stale = -1; defer { PrivateFile.stale = 60 }
    let held = open(home.path, O_RDONLY); flock(held, LOCK_EX); _ = try k.load(); check(there() == before, "nothing is removed while someone is saving"); close(held)
    _ = try k.load(); check(there() == before.subtracting([ours]), "an old one is removed, and nothing that only looks similar")
    leave(ours); try k.set(name: "S", value: "2"); check(there() == before.subtracting([ours]), "also when saving")

    // Finder tags and other attributes, and things that aren't files
    let tag = Data("mine".utf8); _ = tag.withUnsafeBytes { setxattr(f.path, "com.apple.metadata:_kMDItemUserTags", $0.baseAddress, 4, 0, 0) }
    try k.set(name: "S", value: "3"); check(getxattr(f.path, "com.apple.metadata:_kMDItemUserTags", nil, 0, 0, 0) == 4, "Finder tags stay on the file")
    let pipe = home.appendingPathComponent("pipe"); mkfifo(pipe.path, 0o600); check((try? KeyFile(url: pipe, notesURL: nil).load()) == nil, "a pipe is refused, not waited for")
}

private func notes(_ dir: URL) throws {
    let f = dir.appendingPathComponent("n.env"), n = dir.appendingPathComponent("CLAUDE.md"), k = KeyFile(url: f, notesURL: n)
    func after(_ line: String, _ env: String) throws -> String {
        try Data("# Mine\n\(line)\nrest\n".utf8).write(to: n); chmod(n.path, 0o644); try Data(env.utf8).write(to: f)
        try k.set(name: "Z", value: "2")
        let s = String(decoding: try Data(contentsOf: n), as: UTF8.self)
        return s.hasPrefix("# Mine\n") && s.hasSuffix("\nrest\n") ? String(s.dropFirst(7).dropLast(6)) : "BROKEN \(s)"
    }
    check(try after("- Available names: `OLD`. Ask me before using any of them.", "A='1'\n") == "- Available names: `A`, `Z`. Ask me before using any of them.", "other words on the names line stay")
    for (line, env, want) in [("- Available names: `OLD`, `B` (ask first)", "", "- Available names: `Z` (ask first)"),
                              ("- Available names: none yet", "", "- Available names: `Z`"),
                              ("- Available names: OLD, OTHER_KEY", "", "- Available names: `Z`"),
                              ("- Available names: `OLD` and `B`. Ask first.", "", "- Available names: `Z`. Ask first."),
                              ("- Available names: (`OLD`, `B`) here", "", "- Available names: `Z` here"),
                              ("- Available names: `OLD` (`B`)", "", "- Available names: `Z`"),
                              ("- Available names: `A` (main), `OLD` (backup)", "A='1'\n", "- Available names: `A` (main), `Z`"),
                              ("- Available names: `OLD`, `B`, and `C`", "", "- Available names: `Z`"),
                              ("- Available names: API keys are in the file", "", "- Available names: `Z` API keys are in the file"),
                              ("- Available names: see the file", "", "- Available names: `Z` see the file")] {
        let got = try after(line, env); check(got == want, "names line: \(line) becomes \(got)")
    }
    check(try after("- Available names:", "CONF=\"x\nsecretuser=hunter2\n\"\nP=-----BEGIN K-----\nabcDEF==\n-----END K-----\n") == "- Available names: `CONF`, `P`, `Z`", "lines inside values never reach the notes")
    var s = stat(); stat(n.path, &s); check(s.st_mode & 0o777 == 0o644, "the notes keep their permissions")
}

private func importing() {
    let size = CommandLine.arguments.contains("full") ? 1.0 : 0.15     // of a megabyte
    let pem = "-----BEGIN PRIVATE KEY-----\nMIIabc\nabcDEF==\n-----END PRIVATE KEY-----"
    func of(_ s: String) -> ([String], [String]) { (KeyImport.candidates(from: s).map(\.name), KeyImport.skipped(from: s)) }
    for q in ["\"", "'"] { check(of("SSH_KEY=\(q)\(pem)\(q)\nOTHER_KEY=abcdef123\n") == (["OTHER_KEY"], ["SSH_KEY"]), "a private key is skipped, not cut short") }
    check(of("SSH_KEY=\(pem)\nOTHER_KEY=abcdef123\n") == (["OTHER_KEY"], ["SSH_KEY"]), "nor without quotes")
    check(of("SSH_KEY=\"-----BEGIN PRIVATE KEY-----\nMIIabc\nabcDEF==\nOTHER_KEY=abcdef123") == (["OTHER_KEY"], ["SSH_KEY"]), "nor when its end is missing")
    check(of("SSH_KEY='-----BEGIN PRIVATE KEY-----'\nA_KEY='abcdef12") == ([], ["SSH_KEY", "A_KEY"]), "BEGIN without END, and an open quote")
    check(of("A_KEY=abcdef123\nA_KEY='abc\ndef'\n") == ([], ["A_KEY"]), "an older value isn't offered in place of one that can't be")
    check(of("export A_KEY=abcdef1 B_KEY=abcdef2\nDB_URL=postgres://u:p@h/db?a=1&b=2\n") == (["A_KEY", "B_KEY", "DB_URL"], []) && KeyImport.candidates(from: "DB_URL=postgres://u:p@h/db?a=1&b=2").first?.value == "postgres://u:p@h/db?a=1&b=2", "whole values, also with & in them")
    check(of("Here's what you need, and don't lose it:\nOPENAI_API_KEY=abcdefgh1234\nThat's it") == (["OPENAI_API_KEY"], []), "apostrophes around a key don't hide it")
    for v in ["{\"apiKey\":\"abc123\",\"id\":\"x\"}", "p@ss word12", "ab$cdefgh", "sk-proj-" + "abc$def", "C:\\keys\\a.json", "ab(cd)efgh", "abc;def=1", "a#b1234", "~/keys.json"] {
        check(KeyImport.candidates(from: "X=1\nMY_SECRET=\(v) # note\nY=2") == [ImportCandidate(name: "MY_SECRET", value: v)], "pasted exactly as written: \(v)")
    }
    check(of("A_KEY={\n\"a\": \"b\"\n}\nB_KEY=it's\nC_KEY=$(cat x)\nD_KEY=${X}y\nPORT=3000\nNODE_ENV=production\nE_KEY='abc'#n\nPIN_KEY=1234\nF_KEY=\nG_KEY=<yours>\nA_NAME=My App Name\nH_KEY=\"a\\nb\"\nJ_KEY=\"{\\\"a\\\":1}\"")
          == (["PIN_KEY", "A_NAME", "J_KEY"], ["A_KEY", "B_KEY", "C_KEY", "D_KEY", "PORT", "NODE_ENV", "E_KEY", "H_KEY"]), "every other named line is listed")
    check(of("env=production").0.isEmpty && of("team=alpha").0.isEmpty && of("x = 5 apples") == ([], []) && KeyImport.candidates(from: "J_KEY=\"{\\\"a\\\":1}\"").first?.value == "{\"a\":1}", "settings aren't keys")
    for (what, s) in [("short lines", String(repeating: "A=1\n", count: Int(size * 249_000))), ("30,000 keys", (0..<Int(size * 30_000)).map { "KEY_NAME_\($0)=abcdefgh1234\($0)" }.joined(separator: "\n")), ("open quotes", String(repeating: "A=\"" + String(repeating: "a ", count: 20) + "\n", count: Int(size * 22_000))),
                      ("one long line", "A=" + String(repeating: "a #", count: Int(size * 330_000))), ("open brackets", String(repeating: "A=$(\n", count: Int(size * 160_000))), ("mixed quotes", String(repeating: "A=\"'\n", count: Int(size * 160_000))), ("one quote each", String(repeating: "A=\"x\n", count: Int(size * 190_000))), ("odd quotes", String(repeating: "A='\nB=\"\n", count: Int(size * 120_000))), ("heredocs", String(repeating: "cat <<X\n", count: Int(size * 120_000))),
                      ("different heredocs", (0..<Int(size * 70_000)).map { "cat <<X\($0)\n" }.joined()), ("double heredocs", String(repeating: "cat <<X <<Y\n", count: Int(size * 80_000)) + "Y\nX\n"), ("if lines", String(repeating: "if x\n", count: Int(size * 190_000))), ("if lines with one fi", String(repeating: "if x\n", count: Int(size * 190_000)) + "fi\n"),
                      ("functions", String(repeating: "f() {\n", count: Int(size * 160_000))), ("BEGIN lines", String(repeating: "-----BEGIN\nabcd\n", count: Int(size * 60_000))), ("BEGIN values", String(repeating: "A=\"-----BEGIN\n", count: Int(size * 60_000))), ("backticks", String(repeating: "A=`\n", count: Int(size * 240_000))), ("text and backticks", String(repeating: "x `\n", count: Int(size * 240_000))),
                      ("apostrophes", String(repeating: "it's\n", count: Int(size * 190_000))), ("brackets in text", String(repeating: "x $(\n", count: Int(size * 190_000))), ("nested quotes", String(repeating: "x \"$(\n", count: Int(size * 160_000))), ("going on", String(repeating: "A=b\\\n", count: Int(size * 190_000))), ("plain keys", String(repeating: "KEY_NAME='abcdefgh'\n", count: Int(size * 48_000)))] {
        var t = Date(); _ = KeyImport.candidates(from: s); let paste = Date().timeIntervalSince(t)
        t = Date(); let e = EnvText(Array(s.utf8)); _ = e.keys(); let file = Date().timeIntervalSince(t)
        check(paste < 2 && file < 2 && e.bytes.count == s.utf8.count, "\(size) MB of \(what): read in \(String(format: "%.2f", file)) s, imported in \(String(format: "%.2f", paste)) s")
    }
}

private func names() {
    var seed = Seeded(7), missed: [String] = []
    let an = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789", hex = "0123456789abcdef"
    func form(_ s: String) -> String { String(s.uppercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "_" }) }
    for (start, n, from) in [("sk-ant-api03-", 90, an + "-_"), ("sk-" + "proj-", 80, an + "-_"), ("sk-", 48, an), ("sk-", 32, hex), ("ghp" + "_", 36, an), ("github_pat_", 60, an), ("gsk_", 52, an), ("hf_", 34, an), ("r8_", 37, an), ("", 32, hex), ("sk_", 48, hex), ("AKIA", 16, "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"), ("EAA", 150, an)] {
        for _ in 0..<50 {
            let key = start + String((0..<n).map { _ in from.randomElement(using: &seed)! })
            if !KeyImport.looksLikeKey(key) || !KeyImport.looksLikeKey(form(key)) { missed.append(start) }
        }
    }
    check(missed.isEmpty, "keys typed as names are noticed, also in name form \(Set(missed))")
    check(KeyImport.looksLikeKey("SK_ANT_API03_ABCDEF123") && KeyImport.looksLikeKey("OPENAI_API_KEY=abcd1efgh2jklm3nop"), "short and assigned ones too")
    let fine = Provider.known.map(\.id) + ["MY_OPENAI_KEY_2", "AWS_S3_BUCKET_US_EAST_1", "GITHUB_PAT_WORK_2024", "SK_LIVE_KEY_2024", "HF_TOKEN_WORK_2", "OAUTH2_CLIENT_SECRET", "SECRET_KEY_BASE", "NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY", "hf_token", "npm_token_2024",
                                                "myOpenaiKeyForWork2", "GOOGLE_APPLICATION_CREDENTIALS", "LLAMA_3_1_405B_KEY", "My Claude key", "BASE64_ENCODED_KEY", "SSH_PRIVATE_KEY", "INTERNATIONALIZATION_TOKEN", "ACCOUNT20240101_KEY", "SK_TEST_KEY", ""]
    let more = ["FW_AUTHENTICATIONSERVICE", "SG_INTERNATIONALPAYMENTS", "AUTH0_K8S_E2B_M2M_SHARED_SECRET", "THIRDPARTYINTEGRATION2024TOKEN", "NOTIFICATIONSERVICEAPIKEY1V2", "INTERNATIONALPAYMENTGATEWAYSERVICE2", "AUTH0_OAUTH2_M2M_K8S_CLIENT_KEY", "H100CLUSTERACCESS", "env=production", "Stripe: live=yes", "Project alpha2 beta3 gamma4", "Key from 2026-12-24T08:30"]
    check(more.filter(KeyImport.looksLikeKey).isEmpty, "nor long words and labels \(more.filter(KeyImport.looksLikeKey))")
    check(fine.filter(KeyImport.looksLikeKey).isEmpty, "real names aren't \(fine.filter(KeyImport.looksLikeKey))")
}

private func clamps(_ dir: URL) throws {
    let u = dir.appendingPathComponent("i.json")
    try Data(#"{"A":{"changed":-1e300,"testedAt":1e300,"label":"\#(String(repeating: "L", count: 5000))"},"B":{"changed":5,"label":"a\nb"}}"#.utf8).write(to: u)
    let i = KeyMeta(url: u).load()
    check(i["A"] == KeyInfo(label: String(repeating: "L", count: 40)) && i["B"] == KeyInfo(changed: Date(timeIntervalSinceReferenceDate: 5), label: "ab"), "impossible dates and long labels are cut down")
}

// MARK: random files

struct Seeded: RandomNumberGenerator {
    var s: UInt64
    init(_ n: UInt64) { s = n }
    mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
}

private let fuzzNames = ["A", "B", "C", "D", "E", "F", "host", "NEW"]

private func randomFile(_ g: inout Seeded) -> String {
    func pick<T>(_ a: [T]) -> T { a.randomElement(using: &g)! }
    func many(_ a: [String], _ n: ClosedRange<Int>) -> String { (0..<Int.random(in: n, using: &g)).map { _ in pick(a) }.joined() }
    let plain = ["a", "Z", "9", "-", "_", ".", "/", "+", "=", ":", "%", "#", "@", ",", "é"]
    func value() -> String {
        switch Int.random(in: 0..<20, using: &g) {
        case 0..<5: return "'" + many(plain + [" ", " #", "\"", "\\", "$", "`", ";", "&"], 0...8) + "'"
        case 5..<9: return "\"" + many(plain + [" ", " #", "'", "\\\"", "\\\\", "\\$", "\\`", "\\n", "$ ", ";"], 0...8) + "\""
        case 9..<13: return pick(["a", "x1", "sk-9"]) + many(plain, 0...6)
        case 13: return "'" + many(["l1\n", "host=db\n", "\n", "  B=7\n", "# c\n", "\"", "x"], 1...5) + "'"
        case 14: return "\"" + many(["l1\n", "host=db\n", "\\\"", "C='3'\n", "'", "x\\\ny", "abcDEF==\n"], 1...5) + "\""
        case 15: return pick(["'it'\\''s'", "'a'b\"c\"", "x'y z'", "\"a\"'b'", "'a\nB=1'x", "''"])
        case 16: return pick(["$X", "${X}y", "$(echo 1)", "`echo 1`", "\"$X\"", "\"a$(echo \"b c\")\"", "(1 2)", "$'a\\'b'", "~", "a\\b", "a\\\nB=2", "x&y=1", "a|b", "a<b", "$(\nB=5\n)"])
        case 17: return "\"-----BEGIN K-----\nMIIab\nabcDEF==\n-----END K-----\""
        default: return ""
        }
    }
    func line() -> String {
        let n = pick(Array(fuzzNames.prefix(7)))
        switch Int.random(in: 0..<24, using: &g) {
        case 0: return ""
        case 1: return pick(["# don't \"touch\"", "#A='1'", "  # x", "#"])
        case 2: return pick(["weird line", "echo \"x\nA=5\n\"", "unset B", "export A", "C+=x", "if true; then\n C=3\nfi", "f() {\n D=4\n}", "cat <<X\nB=5\nit's\nX", "[ -n \"$NOPE\" ] || E=6", "declare F=2", ": 'a\nA=9'", "é=1", "=", "set -a", "for i in 1; do D=8; done"])
        case 3: return "\(n)=\(value()); \(pick(["B='2'", "echo hi", "", "# c", "unset A"]))"
        case 4: return pick(["export ", ""]) + "\(n)=\(value()) \(pick(["C='3'", "D=4 E=5", "word", "echo"]))"
        case 5 where Int.random(in: 0..<4, using: &g) == 0: return pick(["\(n)='oops", "\(n)=\"oops", "it's odd", "\(n)=$(oops"])
        default: return pick(["", "", "", "export ", "  ", "export  ", "\t"]) + "\(n)=\(value())" + pick(["", "", "", " # note", "  ", "\t# it's", "#x"])
        }
    }
    let s = (0..<Int.random(in: 1...9, using: &g)).map { _ in line() }.joined(separator: "\n")
    return s + (Bool.random(using: &g) ? "\n" : "")
}

/// Any bytes at all: reading never crashes, loses a byte, or changes on a second look.
private func scramble(_ count: Int) {
    var g = Seeded(UInt64(count)), bad = 0
    let bits = ["A", "B=", "=", " ", "'", "\"", "\\", "\n", "\r\n", "\r", "$(", ")", "${", "}", "`", "<<X", "X", "#", ";", "&", "export ", "if ", "fi", "{", "(", "-----BEGIN", "-----END", "unset A", "\0", "é", "\u{FEFF}", "$", "~"].map { Array($0.utf8) }
    for _ in 0..<count {
        var b = (0..<Int.random(in: 0...14, using: &g)).flatMap { _ in bits.randomElement(using: &g)! }
        for mode in [EnvText.Mode.file, .paste] { let t = EnvText(b, mode); if t.bytes != b || !EnvText(b).survivesReading() { bad += 1 }; _ = t.keys() }
        var t = EnvText(b); _ = t.set("NEWNAME", "v", at: nil)
        if t.survivesReading(), EnvText(t.bytes).keys().last(where: { $0.item.name == "NEWNAME" })?.item.value != "v" { bad += 1 }
        b.removeAll()
    }
    check(bad == 0, "\(count) scrambled texts read without losing a byte")
}

private func fuzz(_ dir: URL, _ count: Int) throws {
    scramble(count * 10)
    let work = dir.appendingPathComponent("w"); try fm.createDirectory(at: work, withIntermediateDirectories: true)
    var g = Seeded(count == 600 ? 2026 : UInt64.random(in: 0...UInt64.max)), wrong: [String] = [], kept = 0, refused = 0, shown = 0, lockedCount = 0, silent = 0, start = 0
    let first = g.s
    func say(_ what: String, _ a: String, _ b: String = "") { wrong.append("\(what)\n       \(a.debugDescription)\n       \(b.debugDescription)") }
    while start < count {
        struct Case { let before: String, after: String, name: String, new: String?, done: Bool, now: [KeyEntry], entries: [KeyEntry], locked: [LockedKey] }
        var cases: [Case] = [], files: [URL] = []
        for i in start..<min(count, start + 150) {
            var text = randomFile(&g); let windows = Int.random(in: 0..<5, using: &g) == 0
            if windows { text = text.replacingOccurrences(of: "\n", with: "\r\n") }
            let u = work.appendingPathComponent("\(i).env"), k = KeyFile(url: u, notesURL: nil)
            try Data(text.utf8).write(to: u)
            let c = try k.contents(), name = fuzzNames.randomElement(using: &g)!, new: String? = Int.random(in: 0..<3, using: &g) == 0 ? nil : "NEW #\"$x`\\ v"
            var done = true
            do { if let new { try k.set(name: name, value: new) } else { try k.delete(name: name) } } catch { done = false }
            let after = String(decoding: try Data(contentsOf: u), as: UTF8.self)
            if !done, after != text { say("refused but changed", text, after) }
            if windows, text.contains("\r\n"), after.replacingOccurrences(of: "\r\n", with: "").utf8.contains(10) { say("lost a Windows line ending", text, after) }
            if done { kept += 1 } else { refused += 1 }
            // Every other key reads the same. One that was uncertain only because of the replaced lines may become certain.
            let now = done ? try k.load() : c.entries, unsure = Set(c.locked.map(\.name))
            if now.filter({ $0.name != name && !unsure.contains($0.name) }) != c.entries.filter({ $0.name != name }) { say("changing \(name) changed what KeyDeck shows", text, after) }
            cases.append(Case(before: text, after: after, name: name, new: new, done: done, now: now, entries: c.entries, locked: c.locked))
            // The shell reads a copy with plain line endings.
            for (tag, t) in [("a", text), ("b", after)] { let v = work.appendingPathComponent("\(i).\(tag)"); try Data(t.replacingOccurrences(of: "\r\n", with: "\n").utf8).write(to: v); files.append(v) }
        }
        let truth = Shell.read(files, names: fuzzNames, in: work)
        for (i, c) in cases.enumerated() {
            let before = truth[2 * i], after = truth[2 * i + 1]
            // The shell can't load a file with an open quote or bracket past that point. KeyDeck shows the lines below it, so there only KeyDeck's own reading is compared.
            let broken = c.locked.contains { $0.why.contains("never closes") } || c.before.contains("oops") || c.before.contains("it's odd")
            for e in c.entries { shown += 1; if !broken, before[e.name] != e.value, before[e.name] != nil || !c.before.contains("\(e.name)= ") {     // "A= b" is for env loaders, not the shell
                 say("shows \(e.name) as \(e.value.debugDescription), the shell says \((before[e.name] ?? "nothing").debugDescription)", c.before) } }
            lockedCount += c.locked.count
            for n in before.keys where !broken && !c.entries.contains(where: { $0.name == n }) && !c.locked.contains(where: { $0.name == n }) { silent += 1 }
            guard c.done else { continue }
            for e in c.now where !broken && after[e.name] != e.value && (after[e.name] != nil || !c.after.contains("\(e.name)= ")) { say("after changing \(c.name) shows \(e.name) as \(e.value.debugDescription), the shell says \((after[e.name] ?? "nothing").debugDescription)", c.before, c.after) }
            for n in fuzzNames where !broken && n != c.name && before[n] != after[n] { say("changing \(c.name) changed \(n)", c.before, c.after) }
            if !broken, after[c.name] != c.new, before[c.name] != nil || c.new != nil { say("\(c.name) became \((after[c.name] ?? "nothing").debugDescription)", c.before, c.after) }
        }
        try? fm.removeItem(at: work); try fm.createDirectory(at: work, withIntermediateDirectories: true)
        start += 150
    }
    check(wrong.isEmpty, "\(count) random files against the shell: \(kept) edited, \(refused) refused, \(shown) values shown, \(lockedCount) set aside, \(silent) set only by script lines")
    for w in wrong.prefix(6) { print("     " + w) }
    if !wrong.isEmpty { print("     \(wrong.count) problems, seed \(first)") }
}
