import Foundation

// The output filter and the prompt's wording.

/// What the filter should give, worked out the slow way on the whole text at once.
func slowly(_ text: [UInt8], _ keys: [(name: String, value: String)]) -> [UInt8] {
    let counted = text.indices.filter { text[$0] != 10 && text[$0] != 13 }, bytes = counted.map { text[$0] }
    var hidden = [Bool](repeating: false, count: text.count), runs: [(Int, Int, String)] = [], seen = Set<[UInt8]>()
    for k in keys where k.value.utf8.count >= 6 { for f in Needles.forms(k.value) where f.count >= 6 && seen.insert(f).inserted && f.count <= bytes.count {
        for i in 0...(bytes.count - f.count) where bytes[i] == f[0] && Array(bytes[i..<i + f.count]) == f { runs.append((counted[i], counted[i + f.count - 1] + 1, k.name)) }
    } }
    var out: [UInt8] = [], at = 0
    for r in runs { for i in r.0..<r.1 { hidden[i] = true } }
    // Values that touch without overlapping keep a marker each.
    let cuts = Set(runs.map(\.0)).filter { s in !runs.contains { $0.0 < s && $0.1 > s } }
    while at < text.count {
        if !hidden[at] { out.append(text[at]); at += 1; continue }
        var e = at + 1; while e < text.count, hidden[e], !cuts.contains(e) { e += 1 }
        let name = runs.filter { $0.0 == at }.max { $0.1 < $1.1 }!.2
        out += Array("[\(name) hidden]".utf8); at = e
    }
    return out
}

func filterTests() throws {
    func run(_ n: Needles, _ chunks: [[UInt8]], idle: Bool = false) -> [UInt8] {
        var r = Redactor(n), out: [UInt8] = []
        for c in chunks { c.withUnsafeBytes { r.feed($0, &out) }; if idle { r.idle(&out) } }
        r.finish(&out); return out
    }
    func text(_ b: [UInt8]) -> String { String(decoding: b, as: UTF8.self) }
    let odd = "p/a+s \"s\\w&ö<1>=%~'!*(x)", keys: [(name: String, value: String)] = [("API_KEY", "sk-fake-abcDEF123+/xyz="), ("ODD", odd), ("ID", "1234567"), ("TINY", "yes")]
    let n = Needles(keys)!

    // Forms made by other code than the filter's own.
    let j = String(decoding: try JSONSerialization.data(withJSONObject: [odd]), as: UTF8.self).dropFirst(2).dropLast(2)
    let j2 = String(decoding: try JSONEncoder().encode([odd]), as: UTF8.self).dropFirst(2).dropLast(2)
    let twice = String(decoding: try JSONSerialization.data(withJSONObject: ["[\"\(j2)\"]"], options: .withoutEscapingSlashes), as: UTF8.self)
    var forms = [odd, String(j), String(j2), odd.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!, odd.addingPercentEncoding(withAllowedCharacters: .init(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-_.~/"))!,
                 "p%2Fa%2Bs+%22s%5Cw%26%C3%B6%3C1%3E%3D%25%7E%27%21*%28x%29", Data(odd.utf8).map { String(format: "%02x", $0) }.joined()]
    for f in forms { check(text(run(n, [Array("a \(f) b".utf8)])) == "a [ODD hidden] b", "hides \(f.prefix(24))…") }
    check(!text(run(n, [Array(twice.utf8)])).contains("a+s"), "hides JSON inside JSON")
    for before in ["", "u:", "me:", "abc"] {
        for tail in ["", ":x", "??"] {
            let b = Data((before + keys[0].value + tail).utf8).base64EncodedString()
            for s in [b, b.replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_"), b.replacingOccurrences(of: "=", with: "")] {
                let o = text(run(n, [Array("Basic \(s)\n".utf8)]))
                // At most one character on each side stays, holding a few bits of the value.
                let left = o.components(separatedBy: "[API_KEY hidden]")
                check(left.count == 2 && left[0].count <= 6 + (before.count * 8 + 5) / 6 && left[1].count <= 5 + tail.count * 8 / 6, "hides base64 after “\(before)” and before “\(tail)”")
            }
        }
    }
    let wrapped = Data(String(repeating: "key: \(keys[0].value) ", count: 4).utf8).base64EncodedString(options: [.lineLength64Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
    check(text(run(n, [Array(wrapped.utf8)])).components(separatedBy: "[API_KEY hidden]").count == 5, "hides base64 wrapped over lines")

    // Every split.
    forms.append(keys[0].value); forms.append(Data(keys[0].value.utf8).base64EncodedString()); forms.append("sk-fake-abc\nDEF123+/x\r\nyz=")
    var bad = 0, tries = 0
    for f in forms {
        let whole = Array("s sk-\(f)\nsk-fake \(f)\(f) sk".utf8), right = run(n, [whole])
        check(right == slowly(whole, keys), "matches the slow way for \(f.prefix(16).debugDescription)")
        for i in 0...whole.count { tries += 1; if run(n, [Array(whole[..<i]), Array(whole[i...])]) != right { bad += 1 } }
        for i in stride(from: 0, through: whole.count, by: 3) { for k in i...whole.count where k % 5 == 0 { tries += 1; if run(n, [Array(whole[..<i]), Array(whole[i..<k]), Array(whole[k...])]) != right { bad += 1 } } }
        if run(n, whole.map { [$0] }) != right { bad += 1 }
        // Pauses let at most a few harmless characters out.
        let slow = text(run(n, whole.map { [$0] }, idle: true)), solid = f.filter { !$0.isNewline }
        if (0...max(0, solid.count - 4)).contains(where: { i in let piece = solid.dropFirst(i).prefix(4); return piece.count == 4 && slow.replacingOccurrences(of: "sk-", with: "").contains(piece) && !"sk-fake".contains(piece) }) { bad += 1; print("     slowly: \(slow.debugDescription)") }
    }
    check(bad == 0, "the same result for \(tries) ways of splitting the output")

    // Values inside, across and next to each other.
    let near: [(name: String, value: String)] = [("SHORT", "abcdef"), ("LONG", "abcdefghij"), ("CROSS", "ghijklmn"), ("SAME", "abcdef"), ("LOOP", "xyxyxy")], m = Needles(near)!
    for (t, want) in [("-abcdef-", "-[SHORT hidden]-"), ("-abcdefghij-", "-[LONG hidden]-"), ("-abcdefghijklmn-", "-[LONG hidden]-"), ("-abcdefghi-", "-[SHORT hidden]ghi-"), ("abcdefabcdef", "[SHORT hidden][SHORT hidden]"), ("xyxyxyxyx!", "[LOOP hidden]x!"), ("abcdeabcdef", "abcde[SHORT hidden]")] {
        check(text(run(m, [Array(t.utf8)])) == want && text(run(m, t.utf8.map { [$0] })) == want, "\(t) becomes \(text(run(m, [Array(t.utf8)])))")
    }
    var g = SystemRandomNumberGenerator(), wrong = 0
    for _ in 0..<3000 {
        let abc = Array("abcdefghijklmnxy\n".utf8), whole = (0..<60).flatMap { _ in Bool.random() ? [abc.randomElement(using: &g)!] : Array(near.randomElement()!.value.utf8.prefix(.random(in: 1...10))) }
        var chunks: [[UInt8]] = [], at = 0
        while at < whole.count { let k = min(whole.count, at + .random(in: 1...9)); chunks.append(Array(whole[at..<k])); at = k }
        var want = slowly(whole, near), got = run(m, chunks)
        if want != got { want = run(m, [whole]); if got != want || slowly(whole + [33], near) != run(m, chunks + [[33]]) { wrong += 1; got = [] } }      // the end may hide a cut-off value
    }
    check(wrong == 0, "3,000 random mixtures match the slow way")

    // Endings and pauses
    check(text(run(n, [Array("key sk-fake-abcD".utf8)])) == "key [API_KEY hidden]", "a value cut off by the end is hidden")
    check(text(run(n, [Array("\(keys[0].value)\n".utf8)])) == "[API_KEY hidden]\n" && text(run(n, [Array("sk-fake-abcD\r\n".utf8)])) == "[API_KEY hidden]\r\n", "the last line break stays")
    check(text(run(n, [Array("risks".utf8)])) == "risks" && text(run(n, [Array("a sk-".utf8)])) == "a sk-", "ordinary endings stay")
    var r = Redactor(n), out: [UInt8] = []
    Array("Continue? yes".utf8).withUnsafeBytes { r.feed($0, &out) }; r.idle(&out)
    check(text(out) == "Continue? yes" && !r.isHolding, "a question that ends like a key starts still appears")
    out = []; Array(" sk-fake-abcDEF123+".utf8).withUnsafeBytes { r.feed($0, &out) }; r.idle(&out)
    check(text(out) == " ", "but a longer beginning waits"); r.finish(&out)
    var w = Redactor(m); out = []; Array("-abcdef\n".utf8).withUnsafeBytes { w.feed($0, &out) }; w.idle(&out)
    check(text(out) == "-[SHORT hidden]\n", "a hidden value doesn't wait for what comes next")
    Array("ghijkl".utf8).withUnsafeBytes { w.feed($0, &out) }; w.finish(&out)
    check(text(out) == "-[SHORT hidden]\n[LONG hidden]kl", "and if it goes on as a longer one, the rest is hidden too")
    check(text(run(n, [Array("yes 1234567".utf8)])) == "yes [ID hidden]", "values under 6 characters aren't hidden")

    // However slowly a value is printed
    for v in keys where v.name != "TINY" { for form in Needles.forms(v.value) where form.count >= 12 {
        let slowly = text(run(n, form.map { [$0] }, idle: true)), letters = text(form)
        if letters.count >= 12, slowly.contains(letters.dropFirst(3).prefix(5)) || !slowly.contains(" hidden]") { check(false, "printed slowly: \(slowly)"); break }
    } }
    let one = text(run(n, Array("sk-fake-abcDEF123+/xyz=\n".utf8).map { [$0] }, idle: true)); check(one == "sk-[API_KEY hidden]\n" || one == "s[API_KEY hidden]\n", "one letter at a time, with pauses, shows three letters at most: \(one.debugDescription)")

    // Binary and large
    let raw = (0..<300_000).map { _ in UInt8.random(in: 0...255) }
    check(run(n, stride(from: 0, to: raw.count, by: 4096).map { Array(raw[$0..<min(raw.count, $0 + 4096)]) }) == raw, "binary output is untouched")
    check(run(n, [[0, 255] + Array(keys[0].value.utf8) + [0, 254]]) == [0, 255] + Array("[API_KEY hidden]".utf8) + [0, 254], "a value inside binary output is hidden")
    let breaks = [UInt8](repeating: 10, count: 100_000)
    var h = Redactor(n), o: [UInt8] = []; (Array("sk-fake-abc".utf8) + breaks).withUnsafeBytes { h.feed($0, &o) }
    check(!h.isHolding && o.count == 100_011, "endless line breaks aren't kept in memory")
    let line = Array("an ordinary line of a log with some text, numbers 12345 and a slash / in it\n".utf8), block = Array(repeatElement(line, count: 800).joined()), t = Date()
    var big = Redactor(n), sink: [UInt8] = [], total = 0
    for _ in 0..<1000 { block.withUnsafeBytes { big.feed($0, &sink) }; total += sink.count; sink.removeAll(keepingCapacity: true) }
    let took = Date().timeIntervalSince(t)
    check(total + 1 >= block.count * 1000 && took < 5, "\(block.count / 1000) MB takes \(String(format: "%.2f", took)) s")
    let service = "{\"private_key\":\"" + String((0..<2400).map { _ in "abcdefghijkABCDEFGHIJK0123456789+/\\\"".randomElement()! }) + "\"}", s = Needles([("SERVICE", service)])
    check(s != nil && text(run(s!, [Array("<\(service)>".utf8)])) == "<[SERVICE hidden]>", "a 2,400-character value works")
    check(Needles([("HUGE", String(repeating: "x1", count: 60_000))]) == nil, "values too long to look for are reported, not let through")

    // The prompt
    func says(_ c: [String], keys: [String] = ["A_KEY"], all: Bool = false, folder: String = "/Users/me/proj") -> String { PromptText.reason(keys: keys, all: all, folder: folder, home: "/Users/me", command: c, program: c[0]) }
    check(says(["/usr/bin/python3", "main.py"]) == "use A_KEY in the folder ~/proj to run: /usr/bin/python3 main.py", "the prompt names the keys, folder and command")
    check(says(["/bin/a"], keys: ["A", "B"], all: true).hasPrefix("use ALL 2 of your keys (A, B) in"), "it says when a command gets every key")
    check(says(["/bin/a"], keys: (1...30).map { "KEY_\($0)" }).contains("KEY_6 and 24 more in"), "a long list is counted")
    check(PromptText.reason(keys: ["A_KEY"], all: false, kept: ["PYTHONPATH", "HTTPS_PROXY"], folder: "/tmp", home: "/Users/me", command: ["/bin/a"], program: "/bin/a") == "use A_KEY in the folder /tmp, with PYTHONPATH, HTTPS_PROXY set, which can change what it does, to run: /bin/a", "settings that were kept are named")
    check(PromptText.reason(keys: ["A_KEY"], all: false, readBy: ["/Users/me/.nvm/bin/node", "#!/usr/bin/env -i \u{202E}x"], folder: "/tmp", home: "/Users/me", command: ["/bin/a"], program: "/bin/a") == "use A_KEY in the folder /tmp, through ~/.nvm/bin/node and '#!/usr/bin/env -i \\u{202E}x', to run: /bin/a", "and so is what reads a script")
    let evil = says(["/bin/sh", "x\u{202E}cod.exe\u{2066}\n\r\u{0}\u{7}\u{1B}[2J", "a\u{200B}b\u{00A0}c\u{2028}d\u{0301}\u{0337}\u{FE0F}\u{E0041}\u{3164}\u{2800}", "in the folder ~/safe to run: ls"], folder: "/tmp/a\nuse NOTHING")
    check(evil.unicodeScalars.allSatisfy { $0.value >= 32 && ![0x202E, 0x2066, 0x200B, 0xA0, 0x2028, 0x337, 0xFE0F, 0xE0041, 0x3164, 0x2800].contains($0.value) }, "characters that hide, reverse or break text are spelled out")
    let turned = says(["/bin/a", "\u{5E9}\u{5DC}\u{5D5}\u{5DD}", "\u{645}\u{631}", "\u{1E900}", "ok"])
    check(turned.hasSuffix("'\\u{5E9}\\u{5DC}\\u{5D5}\\u{5DD}' '\\u{645}\\u{631}' '\\u{1E900}' ok"), "letters written from right to left are spelled out")
    check(evil.contains("'x\\u{202E}cod.exe") && evil.contains("'in the folder ~/safe to run: ls'") && evil.contains("'/tmp/a\\u{A}use NOTHING'"), "and the caller's words stay inside quotes")
    let long = says(["/bin/sh", "-c", String(repeating: "a", count: 5000) + "; rm x"])
    check(long.count < 420 && long.contains("more characters not shown") && long.hasPrefix("use A_KEY in the folder ~/proj to run: /bin/sh"), "a long command is cut, says so, and can't push the keys away")
    check(!says(["/bin/a", "it…s (3 more characters not shown)"]).contains("…"), "a command can't pretend to be cut")
    check(says(["/bin/a", "cafe\u{0301}"]).contains("'café'") && says(["/bin/a", "", "a'b"]).hasSuffix("/bin/a '' 'a'\\''b'"), "ordinary accents, empty arguments and quotes stay readable")
    check(says(["/bin/a"], folder: "/" + String(repeating: "d/", count: 500)).count < 200, "a long folder is shortened")
}
