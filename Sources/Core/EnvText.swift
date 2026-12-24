import Foundation

/// Reads the text of an env file the way the shell does, and remembers exactly which bytes each value came from.
/// Anything it doesn't fully understand, or that the common .env readers for Python and Node would read
/// differently, is marked and its value isn't used. A value in single quotes is always taken as the shell reads it.
struct EnvText {
    /// Why a key can't be shown or changed here.
    enum Block: Equatable {
        case openQuote, tangled, spaces, calculated, backslash, needsQuotes, lineEndings, differs, section, laterLine, sharedLine
        var words: String {
            switch self {
            case .openQuote: return "has a quote that never closes"
            case .tangled: return "has quotes that run over several lines"
            case .spaces: return "has text after the value that isn't in quotes"
            case .calculated: return "is worked out from something else"
            case .backslash: return "has a backslash outside quotes"
            case .needsQuotes: return "has special characters that need quotes around the value"
            case .lineEndings: return "has unusual line endings or hidden characters"
            case .differs: return "is read differently by different programs"
            case .section: return "is set inside a block of script"
            case .laterLine: return "is changed again by a later line"
            case .sharedLine: return "shares its line with something else"
            }
        }
    }
    struct Item: Equatable {
        let name: String
        var value: String?       // nil when what the shell would read isn't certain
        var block: Block?        // nil when it can be edited
        var span: Range<Int>     // from "=" to the end of the value, counted within the segment
        var line: Range<Int>?    // from "=" to the end of the line or its comment, when the key has the line to itself, so it can be replaced whole
        var bare = false         // the value doesn't start with a quote
        var loose = false        // NAME = value, which some env loaders accept but the shell doesn't
    }
    /// One or more whole lines that belong together. All segments joined are the file, byte for byte.
    struct Segment: Equatable {
        var bytes: [UInt8]
        var line = 1
        var items: [Item] = []
        var touches: [String] = []   // names that a line which isn't a plain NAME=value may change
    }
    enum Mode { case file, paste }   // pasted text may be prose, so only quoted values can span lines

    private(set) var segments: [Segment] = []

    init(_ bytes: [UInt8], _ mode: Mode = .file) {
        var r = Reader(b: bytes, mode: mode)
        segments = r.read()
    }

    var bytes: [UInt8] { segments.flatMap(\.bytes) }

    struct Found { var item: Item; var segment: Int; var line: Int }

    /// What each name ends up as. Later lines win, matching how a shell reads duplicates.
    func keys() -> [Found] {
        var out: [Found] = [], at: [String: Int] = [:], touched = Set<String>()
        for (i, s) in segments.enumerated() {
            for item in s.items {
                var f = Found(item: item, segment: i, line: s.line)
                // Loaders and the shell would disagree about which of the two counts.
                if item.loose, at[item.name] != nil || touched.contains(item.name), item.block == nil { f.item.block = .differs; f.item.value = nil }
                if let k = at[item.name] { out[k] = f } else { at[item.name] = out.count; out.append(f) }
            }
            touched.formUnion(s.touches)
            for n in s.touches { if let k = at[n] { out[k].item.block = .laterLine; out[k].item.value = nil; out[k].item.line = nil } }
        }
        return out
    }

    // MARK: edits

    /// Changes only the value, or the whole line when the old value isn't certain, or adds a line at the end.
    /// `value` has no single quote or line break. False when the result wouldn't read back right.
    mutating func set(_ name: String, _ value: String, at known: Int?) -> Bool {
        let new = Array("='\(value)'".utf8), at: Int
        if let i = known, let item = segments[i].items.last(where: { $0.name == name }) {
            segments[i].bytes.replaceSubrange(item.block == nil ? item.span : item.line ?? item.span, with: new)
            at = i
        } else {
            let first = segments.first { $0.bytes.contains(10) }?.bytes ?? [], crlf = first.firstIndex(of: 10).map { $0 > 0 && first[$0 - 1] == 13 } ?? false, end: [UInt8] = crlf ? [13, 10] : [10]
            if let last = segments.indices.last, segments[last].bytes.last != 10 { segments[last].bytes += end }
            segments.append(Segment(bytes: Array(name.utf8) + new + end))
            at = segments.count - 1
        }
        let again = EnvText(segments[at].bytes).segments
        guard again.count == 1, let item = again[0].items.first, again[0].items.count == 1, item.name == name, item.value == value, item.block == nil else { return false }
        segments[at].items = again[0].items; segments[at].touches = again[0].touches
        return true
    }

    mutating func remove(_ which: Set<Int>) { segments = segments.enumerated().filter { !which.contains($0.offset) }.map(\.element) }

    /// True when reading this text afresh gives exactly these segments: every other key, comment and unknown line as it was.
    func survivesReading() -> Bool {
        let again = EnvText(bytes).segments
        guard again.count == segments.count else { return false }
        return zip(again, segments).allSatisfy { $0.bytes == $1.bytes && $0.items == $1.items && $0.touches == $1.touches }
    }
}

// MARK: - Reader

private struct Reader {
    typealias Block = EnvText.Block
    let b: [UInt8]
    let mode: EnvText.Mode
    private var i = 0, line = 1
    private var afterOpen = false       // below a quote that never closed
    private var noClose = false         // a "$(" ran to the end of the text once, so don't look again
    private var lost = false            // below a <<WORD whose end is missing, where the shell sees no keys at all
    private var wasted = 0              // bytes looked through for an end that never came
    private static let patience = 2_000_000

    init(b: [UInt8], mode: EnvText.Mode) { self.b = b; self.mode = mode }

    private struct Word { var end: Int; var value: [UInt8]?; var block: Block?; var parts = 1 }

    mutating func read() -> [EnvText.Segment] {
        var out: [EnvText.Segment] = []
        while i < b.count {
            let start = i
            var s = statement()
            if let end = privateKeyEnd(from: start, to: i) { i = end; for k in s.items.indices { s.items[k].value = nil; s.items[k].block = s.items[k].block ?? .spaces } }
            s.bytes = Array(b[start..<i]); s.line = line
            if s.items.count == 1, s.touches.isEmpty { s.items[0].line = wholeLine(s.items[0], start..<i) }
            if s.items.contains(where: { $0.block != nil }) {      // readers that stop at the line break see the lines below as keys
                var k = after(start)
                while k < i {
                    var n = skipBlanks(k); if b[n...].starts(with: Array("export ".utf8)) { n = skipBlanks(n + 7) }
                    if let e = nameEnd(n), at(skipBlanks(e)) == 61 { s.touches.append(text(n..<e)) }
                    k = after(k)
                }
            }
            for k in s.items.indices { s.items[k].span = s.items[k].span.lowerBound - start..<s.items[k].span.upperBound - start }
            line += s.bytes.reduce(0) { $0 + ($1 == 10 ? 1 : 0) }
            out.append(s)
        }
        return out
    }

    /// What to replace when a key has its line to itself, even if its value isn't certain. nil when something else is there too.
    private func wholeLine(_ item: EnvText.Item, _ r: Range<Int>) -> Range<Int>? {
        let eq = b[item.span.lowerBound...].firstIndex(of: 61)!, from = skipBlanks(eq + 1), quoted = [34, 39].contains(at(from)), start = r.lowerBound
        func out(_ end: Int) -> Range<Int> { item.span.lowerBound - start..<max(end, eq + 1) - start }
        var end = r.upperBound
        if end > start, b[end - 1] == 10 { end -= 1; if end > start, b[end - 1] == 13 { end -= 1 } }
        let one = !b[start..<end].contains(10), certain = item.block == nil || item.block == .differs && quoted
        if certain {                 // where it ends is known, only what's in it is read differently
            let e = item.span.upperBound, rest = skipBlanks(e)
            if e <= end, rest >= end || at(rest) == 35 && rest > e { return out(e) }
        }
        let body = min(from, end)..<end
        guard one, item.block != .openQuote || !quoted, !b[body].contains(13), !contains("-----BEGIN", body), !contains("&&", body), !contains("||", body), !contains("; ", body) else { return nil }
        if item.block == .openQuote, contains("$(", body) || contains("${", body) || contains("`", body) || contains("<<", body) { return nil }
        // Keep a comment, unless quotes make it unclear where it starts.
        var k = body.lowerBound
        while !quoted, k < end, b[k] != 34, b[k] != 39 {
            if b[k] == 35, k > eq + 1, blank(b[k - 1]) { while k > eq + 1, blank(b[k - 1]) { k -= 1 }; return out(k) }
            k += 1
        }
        while end > eq + 1, blank(b[end - 1]) { end -= 1 }
        return out(end)
    }

    // MARK: characters

    private func at(_ k: Int) -> UInt8 { k < b.count ? b[k] : 0 }
    private func blank(_ c: UInt8) -> Bool { c == 32 || c == 9 }
    private func newline(_ k: Int) -> Bool { k < b.count && (b[k] == 10 || b[k] == 13 && at(k + 1) == 10) }
    private func ends(_ k: Int) -> Bool { k >= b.count || newline(k) }
    private func skipBlanks(_ k: Int) -> Int { var k = k; while k < b.count, blank(b[k]) { k += 1 }; return k }
    private func lineEnd(_ k: Int) -> Int { b[min(k, b.count)...].firstIndex(of: 10) ?? b.count }   // on the line break, or the end
    private func after(_ k: Int) -> Int { min(b.count, lineEnd(k) + 1) }
    private static func letter(_ c: UInt8) -> Bool { c == 95 || (65...90).contains(c) || (97...122).contains(c) }
    private static func digit(_ c: UInt8) -> Bool { (48...57).contains(c) }
    private func nameEnd(_ k: Int) -> Int? {
        guard k < b.count, Self.letter(b[k]) else { return nil }
        var e = k; while e < b.count, Self.letter(b[e]) || Self.digit(b[e]) { e += 1 }
        return e
    }
    private func text(_ r: Range<Int>) -> String { String(decoding: b[r], as: UTF8.self) }
    private func contains(_ s: String, _ r: Range<Int>) -> Bool { firstRange(of: s, r) != nil }
    private func firstRange(of s: String, _ r: Range<Int>) -> Int? {
        b.withUnsafeBytes { p -> Int? in
            guard let base = p.baseAddress, let hit = memmem(base + r.lowerBound, r.count, s, s.utf8.count) else { return nil }
            return base.distance(to: UnsafeRawPointer(hit))
        }
    }

    // MARK: statements

    private mutating func statement() -> EnvText.Segment {
        var s = EnvText.Segment(bytes: [])
        var k = i
        if k == 0, b.starts(with: [0xEF, 0xBB, 0xBF]) { k = 3 }
        k = skipBlanks(k)
        if ends(k) || b[k] == 35 { i = after(k); return s }

        if lost || wasted > Self.patience { return plainLine(k) }

        var alone = true          // nothing but this one assignment on the line
        while true {
            guard let (item, word) = assignment(k, first: s.items.isEmpty) else {
                guard !s.items.isEmpty else { return unknown(k, s) }
                // Something else follows on the same line.
                let rest = unknown(k, EnvText.Segment(bytes: []))
                s.touches = rest.touches; alone = false; break
            }
            s.items.append(item)
            if word.block == .openQuote {
                // Can't tell where it ends, so only this line is set aside and reading goes on below it.
                for n in s.items.indices { s.items[n].value = nil; s.items[n].block = .openQuote }
                i = after(k); afterOpen = true; return s
            }
            k = skipBlanks(word.end)
            if ends(k) || (b[k] == 35 && k > word.end) { i = after(k); break }
            if b[k] == 59 {                               // A='1'; B='2'
                let next = k + 1
                k = skipBlanks(next)
                if ends(k) || b[k] == 35 { i = after(k); if alone { s.items[0].value = nil; s.items[0].block = s.items[0].block ?? .differs }; break }
                if alone, s.items[0].bare, k == next, nameEnd(k).map({ at(skipBlanks($0)) == 61 }) != true, unknown(k, EnvText.Segment(bytes: [])).touches.isEmpty {
                    s.items[0].value = nil; s.items[0].block = s.items[0].block ?? .needsQuotes      // A=one;two
                    return s
                }
                alone = false; continue
            }
            if k > word.end, let e = nameEnd(k), at(e) == 61 { alone = false; continue }      // export A=1 B=2
            // A=two words: the shell would run "words", so what was meant isn't certain.
            s.touches = unknown(k, EnvText.Segment(bytes: [])).touches
            for n in s.items.indices { s.items[n].value = nil; s.items[n].block = s.items[n].block ?? .spaces }
            return s
        }
        // The shell sees two keys in "export A=1 B=2", other readers one.
        if !alone { for n in s.items.indices { s.items[n].block = s.items[n].block ?? .sharedLine; if mode == .file { s.items[n].value = nil } } }
        return s
    }

    /// For a text so tangled that looking for ends takes too long: names only, nothing certain, nothing changed.
    private mutating func plainLine(_ start: Int) -> EnvText.Segment {
        var s = EnvText.Segment(bytes: []), k = start
        if b[k...].starts(with: Array("export ".utf8)) { k = skipBlanks(k + 7) }
        if let e = nameEnd(k), at(e) == 61, !ends(e + 1), at(e + 1) != 61 { s.items = [.init(name: text(k..<e), value: nil, block: .tangled, span: e..<e + 1)]; s.touches = [s.items[0].name] }
        i = after(start)
        return s
    }

    private mutating func assignment(_ start: Int, first: Bool) -> (EnvText.Item, Word)? {
        var k = start, export = false
        if b[k...].starts(with: Array("export".utf8)), blank(at(k + 6)) { k = skipBlanks(k + 6); export = true }
        guard k < b.count, let e = nameEnd(k) else { return nil }
        let eq = skipBlanks(e)
        guard at(eq) == 61, eq == e || first else { return nil }
        let loose = blank(at(eq + 1)) || eq > e
        var from = skipBlanks(eq + 1)
        if from > eq + 1, at(from) == 35 { from = eq + 1 }     // NAME= # comment
        let bare = at(from) != 34 && at(from) != 39
        var w = mode == .paste && bare ? pasted(from, export: export) : word(from)
        // A quoted value that runs over lines and then goes on may be two stray quotes.
        if w.block == .differs, w.parts > 1, b[from..<w.end].contains(10) { w.block = .tangled; afterOpen = true }
        if w.block == nil, let v = w.value {
            if from == eq + 1, loose, w.end == from { w.end = eq + 1 }
            // Below an open quote, "abcDEF==" is more likely a piece of a private key than a name.
            if bare, v == [61] || afterOpen && v.isEmpty { return nil }
        }
        // The shell reads "export A= b" and "A= B=2" as an empty A.
        if loose, w.block != .openQuote, w.end > from {
            if nameEnd(from).map({ at($0) == 61 }) == true { w.block = .spaces; w.end = eq + 1 } else if export { w.block = .spaces }
        }
        let value = w.block == nil ? w.value.flatMap { String(validating: $0, as: UTF8.self) } : nil
        return (EnvText.Item(name: text(k..<e), value: value, block: w.block, span: e..<max(w.end, eq + 1), bare: bare, loose: loose && value?.isEmpty == false), w)
    }

    /// In pasted text an unquoted value is everything up to the end of the line or its comment, exactly as written.
    private func pasted(_ from: Int, export: Bool) -> Word {
        if export {      // export A=1 B=2
            var k = from; while !ends(k), !blank(b[k]) { k += 1 }
            if let e = nameEnd(skipBlanks(k)), at(e) == 61 { return Word(end: k, value: Array(b[from..<k])) }
        }
        var end = from
        while !ends(end), !(b[end] == 35 && end > from && blank(b[end - 1])) { end += 1 }
        while end > from, blank(b[end - 1]) { end -= 1 }
        return Word(end: end, value: Array(b[from..<end]))
    }

    /// Reads one value: quoted and unquoted parts side by side, up to a space or the end of the line.
    private mutating func word(_ start: Int) -> Word {
        var k = start, v: [UInt8] = [], block: Block?, quotes = 0, bare = 0, differs = false
        func open() -> Word { Word(end: start, value: nil, block: .openQuote) }
        func mark(_ x: Block) { if block == nil { block = x } }
        loop: while k < b.count {
            let c = b[k]
            switch c {
            case 32, 9, 59: break loop
            case 10: break loop
            case 13: if at(k + 1) == 10 { break loop }; mark(.lineEndings); k += 1
            case 0: mark(.lineEndings); k += 1
            case 39:
                guard let e = b[(k + 1)...].firstIndex(of: 39) else { return open() }
                for j in k + 1..<e where !(b[j] == 13 && b[j + 1] == 10) { v.append(b[j]) }
                if hidden(k + 1..<e) { mark(.lineEndings) }
                k = e + 1; quotes += 1
            case 34:
                k += 1
                let from = k
                while true {
                    guard k < b.count else { return open() }
                    let d = b[k]
                    if d == 34 { break }
                    if d == 92 {
                        guard k + 1 < b.count else { return open() }
                        let n = b[k + 1]
                        // The shell, Python and Node each have their own list of these.
                        if newline(k + 1) || Array("\\$`nrtabfv'".utf8).contains(n) || n == 34 && mode == .file { differs = true }
                        if newline(k + 1) { k += n == 13 ? 3 : 2; continue }
                        if [34, 36, 92, 96].contains(n) { v.append(n) } else { v += [92, n] }
                        k += 2; continue
                    }
                    if d == 96 || d == 36 && expands(k + 1, quoted: true) {
                        mark(.calculated)
                        guard let e = skipExpansion(k) else { return open() }
                        k = e; continue
                    }
                    if !(d == 13 && at(k + 1) == 10) { v.append(d) }
                    k += 1
                }
                if hidden(from..<k) { mark(.lineEndings) }
                k += 1; quotes += 1
            case 92 where k > start && b[k - 1] == 39 && at(k + 1) == 39: v.append(39); k += 2; bare = 1     // 'it'\''s'
            case 92:
                mark(.backslash)
                k += newline(k + 1) && b[k + 1] == 13 ? 3 : 2
            case 96: mark(.calculated); guard let e = skipExpansion(k) else { return open() }; k = e
            case 36:
                guard expands(k + 1, quoted: false) else { v.append(c); k += 1; continue }
                mark(.calculated); guard let e = skipExpansion(k) else { return open() }; k = e
            case 40: mark(.calculated); guard let e = closing(k) else { return open() }; k = e
            case 38, 124, 60, 62, 41:
                if mode == .file { mark(.needsQuotes) }
                v.append(c); k += 1
            case 126 where k == start || b[k - 1] == 58: mark(.calculated); v.append(c); k += 1
            case 35: v.append(c); k += 1; bare = 1; differs = true      // A=a#b
            case 11, 12: mark(.lineEndings); k += 1
            default: v.append(c); k += 1; bare = 1
            }
        }
        if quotes + bare > 1 { differs = true }                          // 'a'b
        if quotes == 0, v.contains(where: { $0 >= 128 }), String(decoding: v, as: UTF8.self).unicodeScalars.contains(where: { $0.properties.isWhitespace || $0.properties.generalCategory == .format }) { mark(.lineEndings) }
        if differs { mark(.differs) }
        return Word(end: min(k, b.count), value: v, block: block, parts: quotes + bare)
    }

    /// A lone return or a zero byte inside a value.
    private func hidden(_ r: Range<Int>) -> Bool { r.contains { b[$0] == 0 || b[$0] == 13 && at($0 + 1) != 10 } }

    private func expands(_ k: Int, quoted: Bool) -> Bool {
        let c = at(k)
        return Self.letter(c) || Self.digit(c) || Array("{(@*#?$!-[".utf8).contains(c) || !quoted && (c == 39 || c == 34)
    }

    /// Past $NAME, ${…}, $(…), $'…' or `…`. nil when it never closes.
    private mutating func skipExpansion(_ k: Int) -> Int? {
        if b[k] == 96 {
            var j = k + 1
            while j < b.count { if b[j] == 96 { return j + 1 }; j += b[j] == 92 ? 2 : 1 }
            return nil
        }
        switch at(k + 1) {
        case 40, 123: return closing(k + 1)
        case 39:
            var j = k + 2
            while j < b.count { if b[j] == 39 { return j + 1 }; j += b[j] == 92 ? 2 : 1 }
            return nil
        case 34: return k + 1       // $"…" is read as a plain quote next
        default: return nameEnd(k + 1) ?? k + 2
        }
    }

    /// Past the bracket that closes the one at `k`, minding quotes inside.
    private mutating func closing(_ k: Int) -> Int? {
        if noClose { return nil }
        let open = b[k], close: UInt8 = open == 40 ? 41 : 125
        var j = k + 1, depth = 1
        while j < b.count {
            switch b[j] {
            case 92: j += 1
            case 39:
                guard let e = b[(j + 1)...].firstIndex(of: 39) else { noClose = true; return nil }
                j = e
            case 34:
                j += 1
                while j < b.count, b[j] != 34 { j += b[j] == 92 ? 2 : 1 }
            case open: depth += 1
            case close: depth -= 1; if depth == 0 { return j + 1 }
            default: break
            }
            j += 1
        }
        noClose = true; wasted += b.count - k
        return nil
    }

    // MARK: lines that aren't NAME=value

    private mutating func unknown(_ start: Int, _ s: EnvText.Segment) -> EnvText.Segment {
        var s = s
        if mode == .paste { i = after(start); return s }
        var end = section(start)
        if end == nil, b[start] == 40, let e = closing(start) { end = after(e) }
        if end == nil { end = logicalEnd(start) }
        if end == nil, unclosedQuote { afterOpen = true }
        i = end ?? after(start)
        // Which names could it change? Only matters when they were set above it.
        let body = start..<i, unexports = contains("-n", body)
        var k = body.lowerBound, declares = false      // after a word like unset, up to the end of that command
        while k < body.upperBound {
            guard let e = nameEnd(k) else { if [59, 10, 38, 124].contains(b[k]) { declares = false }; k += 1; continue }
            if at(e) == 61 || at(e) == 43 && at(e + 1) == 61 || declares { s.touches.append(text(k..<e)) }
            else if e - k <= 8, ["unset", "declare", "typeset", "readonly", "local", "read"].contains(text(k..<e)) || unexports && text(k..<e) == "export" { declares = true }
            k = e
        }
        return s
    }

    private var unclosedQuote = false

    /// Where the shell would say this command ends, or nil when something in it never closes.
    private mutating func logicalEnd(_ start: Int) -> Int? {
        var k = start, stops: [(word: [UInt8], tabs: Bool)] = [], ended = false
        defer { if !ended { wasted += min(k, b.count) - start } }
        unclosedQuote = false
        while k < b.count {
            switch b[k] {
            case 92: k += newline(k + 1) && b[k + 1] == 13 ? 3 : 2
            case 39:
                guard let e = b[(k + 1)...].firstIndex(of: 39) else { unclosedQuote = true; return nil }
                k = e + 1
            case 34:
                k += 1
                while k < b.count, b[k] != 34 {
                    if b[k] == 92 { k += 2 } else if b[k] == 96 || b[k] == 36 && at(k + 1) == 40 { guard let e = skipExpansion(k) else { return nil }; k = e } else { k += 1 }
                }
                guard k < b.count else { unclosedQuote = true; return nil }
                k += 1
            case 96: guard let e = skipExpansion(k) else { return nil }; k = e
            case 36 where at(k + 1) == 40 || at(k + 1) == 123 || at(k + 1) == 39: guard let e = skipExpansion(k) else { return nil }; k = e
            case 35 where k == start || blank(b[k - 1]) || b[k - 1] == 59: k = lineEnd(k)
            case 60 where at(k + 1) == 60 && at(k + 2) != 60 && (k == 0 || b[k - 1] != 60):
                var j = k + 2; let tabs = at(j) == 45; if tabs { j += 1 }
                j = skipBlanks(j)
                var w: [UInt8] = []
                while j < b.count, !blank(b[j]), b[j] != 10, b[j] != 13, ![59, 38, 124, 60, 62, 40, 41].contains(b[j]) { if ![39, 34, 92].contains(b[j]) { w.append(b[j]) }; j += 1 }
                if !w.isEmpty { stops.append((w, tabs)); if lastLines[w, default: -1] < j { lost = true; return nil } }
                k = j
            case 10:
                k += 1
                for stop in stops {
                    while true {
                        guard k < b.count else { return nil }
                        var l = Array(b[k..<lineEnd(k)]); if l.last == 13 { l.removeLast() }
                        if stop.tabs { l = Array(l.drop { $0 == 9 }) }
                        k = after(k)
                        if l == stop.word { break }
                    }
                }
                ended = true
                return k
            default: k += 1
            }
        }
        ended = true
        return b.count
    }

    /// Where each line's text is last seen, for finding the end of <<WORD without looking through the file each time.
    private lazy var lastLines: [[UInt8]: Int] = {
        var out: [[UInt8]: Int] = [:], k = 0
        while k < b.count {
            var l = b[k..<lineEnd(k)]; if l.last == 13 { l.removeLast() }
            if l.count < 200 { out[Array(l.drop { $0 == 9 })] = k; out[Array(l)] = k }
            k = after(k)
        }
        return out
    }()

    /// The start of the last line that could end a block.
    private lazy var lastCloser: Int = {
        var end = b.count
        while end > 0 {
            let start = b[..<(end - 1)].lastIndex(of: 10).map { $0 + 1 } ?? 0
            if words(start..<end).contains(where: Self.closers.contains) { return start }
            end = start
        }
        return -1
    }()
    private static let openers: Set<String> = ["if", "for", "while", "until", "case", "select", "{"], closers: Set<String> = ["fi", "done", "esac", "}"]
    private func words(_ r: Range<Int>) -> [String] { b[r].split { blank($0) || $0 == 59 || $0 == 13 || $0 == 10 }.map { String(decoding: $0, as: UTF8.self) } }

    /// The end of an if, loop, case, function or { } block that starts here. nil when none does, or it never ends.
    private mutating func section(_ start: Int) -> Int? {
        let openers = Self.openers, closers = Self.closers
        let head = words(start..<lineEnd(start))
        guard let w = head.first else { return nil }
        guard openers.contains(w) || w == "function" || w.contains("()") || head.count > 1 && head[1].hasPrefix("()") else { return nil }
        guard lastCloser >= start else { return nil }
        var depth = 0, k = start, opened = false
        while k < b.count {
            let l = words(k..<lineEnd(k)); k = after(k)
            if l.first?.hasPrefix("#") == true { continue }
            for w in l {
                if openers.contains(w) || w.hasSuffix("){") { depth += 1; opened = true }
                if closers.contains(w) { depth -= 1 }
            }
            if opened, depth <= 0 { return k }
        }
        wasted += b.count - start
        return nil
    }

    // MARK: private keys without quotes

    /// Lines of a private key can look like NAME=. They must never be read as names.
    private func privateKeyEnd(from start: Int, to end: Int) -> Int? {
        guard let begin = firstRange(of: "-----BEGIN", start..<end), end < b.count, !contains("-----END", begin..<end) else { return nil }
        var k = end
        while k < b.count {
            let e = lineEnd(k)
            if contains("-----END", k..<e) { return after(k) }
            var body = b[k..<e]; if body.last == 13 { body.removeLast() }
            while body.last == 61 { body.removeLast() }
            if contains(": ", k..<e), !b[k..<e].contains(61) { k = after(k); continue }       // Proc-Type: 4,ENCRYPTED
            guard !body.isEmpty, body.allSatisfy({ Self.letter($0) && $0 != 95 || Self.digit($0) || $0 == 43 || $0 == 47 }) else { break }
            k = after(k)
        }
        return k > end ? k : nil
    }
}
