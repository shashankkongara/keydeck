import Foundation

/// Every way a value is likely to turn up in output, and how to find all of them in one pass.
final class Needles: @unchecked Sendable {
    static let shortest = 6, tooMany = 300_000
    let names: [String]
    fileprivate var next: [Int32] = [], width = 1, kind = [UInt8](repeating: 0, count: 256)     // where each byte leads from each state
    fileprivate var depth: [Int32] = [0], found: [Int32] = [0], foundName: [Int32] = [0], owner: [Int32] = [0]
    fileprivate(set) var longest = 1, smallest = Int.max

    /// nil when the values are too long to look for.
    init?(_ keys: [(name: String, value: String)]) {
        names = keys.map(\.name)
        var all: [(bytes: [UInt8], name: Int)] = [], seen = Set<[UInt8]>()
        for (i, k) in keys.enumerated() where k.value.utf8.count >= Self.shortest {
            for f in Self.forms(k.value) where f.count >= Self.shortest && seen.insert(f).inserted { all.append((f, i)) }
        }
        guard all.reduce(0, { $0 + $1.bytes.count }) <= Self.tooMany else { return nil }
        for a in all { for b in a.bytes where kind[Int(b)] == 0 { kind[Int(b)] = UInt8(width); width += 1 } }      // 0: in none of them
        next = [Int32](repeating: 0, count: width)
        for a in all {
            var s = 0
            for b in a.bytes {
                let at = s * width + Int(kind[Int(b)])
                if next[at] == 0 {
                    next[at] = Int32(depth.count)
                    depth.append(depth[s] + 1); found.append(0); foundName.append(0); owner.append(Int32(a.name))
                    next.append(contentsOf: repeatElement(0, count: width))
                }
                s = Int(next[at])
            }
            found[s] = depth[s]; foundName[s] = Int32(a.name)
            longest = max(longest, a.bytes.count); smallest = min(smallest, a.bytes.count)
        }
        // Aho-Corasick: from every state, where to go on when the next byte doesn't fit.
        var fall = [Int32](repeating: 0, count: depth.count), queue: [Int] = next[0..<width].filter { $0 != 0 }.map(Int.init), q = 0
        while q < queue.count {
            let s = queue[q]; q += 1
            let f = Int(fall[s])
            if found[s] == 0 { found[s] = found[f]; foundName[s] = foundName[f] }
            for c in 1..<max(width, 1) {
                let to = Int(next[s * width + c])
                if to != 0 { fall[to] = next[f * width + c]; queue.append(to) } else { next[s * width + c] = next[f * width + c] }
            }
        }
    }

    static func forms(_ value: String) -> Set<[UInt8]> {
        let v = Array(value.utf8)
        var out: Set<[UInt8]> = [v]
        // Base64 depends on what comes before the value, so all three positions. The first and last character can hold neighbors' bits.
        for pad in 0..<3 {
            let b = Array(Data([UInt8](repeating: 0, count: pad) + v).base64EncodedString().utf8), from = [0, 2, 3][pad], sure = (pad + v.count) * 8 / 6
            guard from < sure else { continue }
            for part in [Array(b[from..<sure]), Array(b[from...].prefix { $0 != 61 }), Array(b[from...])] {
                out.insert(part); out.insert(part.map { $0 == 43 ? 45 : $0 == 47 ? 95 : $0 })
            }
        }
        // Percent encoding: strict, as JavaScript does it, keeping slashes, keeping what's allowed in a whole address, and forms.
        let plain = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.".utf8)
        for extra in ["~", "", "~!*'()", "~/", "/", "~!*'();/?:@&=+$,#", "*"] {
            let safe = plain.union(extra.utf8)
            for digits in ["0123456789ABCDEF", "0123456789abcdef"].map({ Array($0.utf8) }) { for space in [Array("%20".utf8), [43]] {
                out.insert(v.flatMap { b in safe.contains(b) ? [b] : b == 32 ? space : [37, digits[Int(b >> 4)], digits[Int(b & 15)]] })
            } }
        }
        // JSON, also inside another JSON string, with the optional escapes some programs add.
        var styles: [(Bool, Bool, Bool, Bool)] = []
        for slash in [false, true] { for wide in [false, true] { for web in [false, true] { for upper in [false, true] { styles.append((slash, wide, web, upper)) } } } }
        let once = Set(styles.map { json(value, $0.0, $0.1, $0.2, $0.3) })
        for o in once { out.insert(Array(o.utf8)); for s in styles { out.insert(Array(json(o, s.0, s.1, s.2, s.3).utf8)) } }
        for quote in ["&#39;", "&#x27;", "&apos;", "'"] { for double in ["&quot;", "&#34;", "\""] {
            var h = value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            h = h.replacingOccurrences(of: "\"", with: double).replacingOccurrences(of: "'", with: quote)
            out.insert(Array(h.utf8))
        } }
        out.insert(v.flatMap { Array(String(format: "%02x", $0).utf8) }); out.insert(v.flatMap { Array(String(format: "%02X", $0).utf8) })
        // Line breaks are skipped while looking, so a value wrapped over lines is found too.
        return Set(out.map { $0.filter { $0 != 10 && $0 != 13 } })
    }

    private static func json(_ s: String, _ slash: Bool, _ wide: Bool, _ web: Bool, _ upper: Bool) -> String {
        var o = ""
        func code(_ u: UInt16) { o += "\\u" + String(format: upper ? "%04X" : "%04x", u) }
        for c in s.unicodeScalars {
            switch c {
            case "\"": o += "\\\""
            case "\\": o += "\\\\"
            case "/" where slash: o += "\\/"
            case "\t": o += "\\t"
            case "\n": o += "\\n"
            case "\r": o += "\\r"
            case "<" where web, ">" where web, "&" where web, "'" where web: code(UInt16(c.value))
            case _ where c.value < 32 || c.value == 127 && wide || c.value > 127 && wide: for u in String(c).utf16 { code(u) }
            default: o.unicodeScalars.append(c)
            }
        }
        return o
    }
}

/// Passes output through and puts `[NAME hidden]` where a value was. Holds back only bytes that could still turn into one.
struct Redactor {
    let needles: Needles
    private var state = 0, breaks = 0
    private var held: [UInt8] = [], base = 0, pos = 0           // held[0] is byte number `base`; `pos` bytes were read
    private var places: [Int], count = 0                       // where the last bytes that count were, as line breaks don't
    private var cover: [(start: Int, end: Int, name: Int)] = []
    private var lastHidden = (0, 0)

    init(_ n: Needles) { needles = n; places = [Int](repeating: 0, count: n.longest + 1) }

    mutating func feed(_ chunk: UnsafeRawBufferPointer, _ out: inout [UInt8]) {
        held.append(contentsOf: chunk)
        let n = needles, width = n.width, room = places.count
        n.next.withUnsafeBufferPointer { next in n.kind.withUnsafeBufferPointer { kind in n.found.withUnsafeBufferPointer { found in
            for b in chunk {
                pos += 1
                if b == 10 || b == 13 {
                    breaks += 1
                    if breaks > 4 { state = 0 }     // a gap this wide isn't one wrapped value
                    continue
                }
                breaks = 0
                state = Int(next[state * width + Int(kind[Int(b)])])
                if state == 0 { continue }
                places[count % room] = pos - 1; count += 1
                if found[state] > 0 { hide(places[(count - Int(found[state])) % room], pos, Int(n.foundName[state])) }
            }
        } } }
        flush(state == 0 ? pos : start(Int(n.depth[state])), &out)
    }

    private func start(_ depth: Int) -> Int { max(base, places[(count - depth) % places.count]) }

    private mutating func hide(_ from: Int, _ to: Int, _ name: Int) {
        var c = (start: max(from, base), end: to, name: name)
        while let l = cover.last, l.end > c.start { if l.start < c.start { c.start = l.start; c.name = l.name }; cover.removeLast() }
        cover.append(c)
        lastHidden = (c.start == base && lastHidden.1 >= base ? min(lastHidden.0, c.start) : c.start, c.end)
    }

    /// Lets go of everything before `safe`.
    private mutating func flush(_ safe: Int, _ out: inout [UInt8]) {
        var at = base, used = 0
        for c in cover {
            guard c.start < safe else { break }
            out.append(contentsOf: held[(at - base)..<(c.start - base)]); at = c.start
            guard c.end <= safe else { break }
            out.append(contentsOf: "[\(needles.names[c.name]) hidden]".utf8); at = c.end; used += 1
        }
        cover.removeFirst(used)
        if cover.first.map({ $0.start >= safe }) ?? true, at < safe { out.append(contentsOf: held[(at - base)..<(safe - base)]); at = safe }
        held.removeFirst(at - base); base = at
    }

    /// Nothing came for a while. What's hidden already goes out as its marker, so a program that waits after printing a key
    /// isn't stuck, and so do the first letters of what may become a value, so a prompt ending in "s" isn't either. Letters
    /// that went out earlier count too: however slowly a value is printed, at most three of its letters in a row appear.
    mutating func idle(_ out: inout [UInt8]) {
        guard state != 0 else { return }
        let shown = (1...Int(needles.depth[state])).filter { k in let p = places[(count - k) % places.count]; return !(lastHidden.0 <= p && p < lastHidden.1) }.count
        if shown <= min(3, needles.smallest / 4) { flush(pos, &out) }
    }

    /// The end. A value that was cut off is hidden as well once it's long enough to be one.
    mutating func finish(_ out: inout [UInt8]) {
        if state != 0, needles.depth[state] >= 8 { hide(start(Int(needles.depth[state])), places[(count - 1) % places.count] + 1, Int(needles.owner[state])) }
        state = 0
        flush(pos, &out)
    }
    var isHolding: Bool { !held.isEmpty }
}
