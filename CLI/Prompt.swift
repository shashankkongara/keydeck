import Foundation

/// The sentence in the Touch ID prompt. The command, its arguments and the folder can come from anyone, so none of them can
/// break the line, reverse it, hide a part or pass for KeyDeck's own words.
enum PromptText {
    /// Finishes "keydeck is trying to …". What KeyDeck knows comes first, and what the caller chose comes last.
    static func reason(keys: [String], all: Bool, kept: [String] = [], readBy: [String] = [], folder: String, home: String, command: [String], program: String) -> String {
        let shown = keys.prefix(6).map { short($0, 40) }.joined(separator: ", "), more = keys.count > 6 ? " and \(keys.count - 6) more" : ""
        let what = all ? "use ALL \(keys.count) of your keys (\(shown)\(more))" : "use \(shown)\(more)"
        var words = [quoted(tilde(program, home))] + command.dropFirst().map(quoted)
        if words.count > 200 { words = Array(words.prefix(200)) + ["…"] }
        let extra = kept.isEmpty ? "" : ", with \(kept.prefix(3).map { short(clean($0), 40) }.joined(separator: ", "))\(kept.count > 3 ? " and \(kept.count - 3) more" : "") set, which can change what it does"
        // Paths of programs, or a script's own first line, which then stands in quotes like everything a caller could have written.
        let by = readBy.isEmpty ? "" : ", through " + readBy.prefix(2).map { middle(quoted(tilde($0, home)), 90) }.joined(separator: " and ") + (readBy.count > 2 ? " and \(readBy.count - 2) more" : "")
        let end = extra.isEmpty && by.isEmpty ? "" : ","
        return "\(what) in the folder \(middle(quoted(tilde(folder, home)), 70))\(extra)\(by)\(end) to run: \(short(words.joined(separator: " "), 180))"
    }

    /// Letters written from right to left turn the text around them, even without a direction character.
    private static let rightToLeft: [ClosedRange<UInt32>] = [0x590...0x8FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF]

    /// Characters that move, hide, turn around or stack text are written out as codes.
    static func clean(_ s: String) -> String {
        var o = ""
        for c in s.precomposedStringWithCanonicalMapping.unicodeScalars {
            let p = c.properties
            switch p.generalCategory {
            case .control, .format, .surrogate, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator, .nonspacingMark, .enclosingMark, .spacingMark: o += "\\u{\(String(c.value, radix: 16, uppercase: true))}"
            case .spaceSeparator where c != " ": o += "\\u{\(String(c.value, radix: 16, uppercase: true))}"
            case _ where rightToLeft.contains { $0.contains(c.value) }: o += "\\u{\(String(c.value, radix: 16, uppercase: true))}"
            case _ where p.isDefaultIgnorableCodePoint || c.value == 0x2800 || c.value == 0x2026: o += "\\u{\(String(c.value, radix: 16, uppercase: true))}"      // blank Braille, and an ellipsis that could pass for KeyDeck's own
            default: o.unicodeScalars.append(c)
            }
        }
        return o
    }

    private static let safe = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_@%+=:,./~-".unicodeScalars)
    /// In quotes unless it's one plain word, so it can't look like more than one argument or like the sentence around it.
    static func quoted(_ s: String) -> String {
        let c = clean(s)
        return !c.isEmpty && c.unicodeScalars.allSatisfy(safe.contains) ? c : "'" + c.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
    static func short(_ s: String, _ n: Int) -> String {
        s.count <= n ? s : "\(s.prefix(n))… (\(s.count - n) more characters not shown)"
    }
    private static func middle(_ s: String, _ n: Int) -> String { s.count <= n ? s : "\(s.prefix(n / 2))…\(s.suffix(n / 2))" }
    private static func tilde(_ p: String, _ home: String) -> String { p == home ? "~" : p.hasPrefix(home + "/") ? "~" + p.dropFirst(home.count) : p }
}
