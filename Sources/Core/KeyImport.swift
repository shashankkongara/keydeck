import Foundation

struct ImportCandidate: Identifiable, Equatable {
    let id = UUID().uuidString   // steady while the name is being edited, and holds nothing secret
    var name: String             // may be empty when the service can't be guessed
    let value: String
    init(name: String, value: String) { self.name = name; self.value = value }
    static func == (a: Self, b: Self) -> Bool { a.name == b.name && a.value == b.value }
}

enum KeyImport {
    static let maxBytes = 1_000_000, maxKeys = 500

    /// Accepts one bare key, or a whole .env file's text.
    static func candidates(from text: String) -> [ImportCandidate] { read(text).keys }

    /// Names in the text whose line wasn't taken, and never a value: a value over several lines, one whose quote never closes,
    /// one that refers to another name, an ordinary setting such as PORT=3000. Empty lines and placeholders aren't listed.
    static func skipped(from text: String) -> [String] { read(text).skipped }

    private static func read(_ text: String) -> (keys: [ImportCandidate], skipped: [String]) {
        guard text.utf8.count <= maxBytes else { return ([], []) }
        // Notes and chat apps turn straight quotes into curly ones.
        var t = text
        for (odd, plain) in [("\u{FEFF}", ""), ("\u{201C}", "\""), ("\u{201D}", "\""), ("\u{2018}", "'"), ("\u{2019}", "'")] where t.utf8.count > t.unicodeScalars.count {
            t = t.replacingOccurrences(of: odd, with: plain)
        }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if let key = bareKey(t) { return ([ImportCandidate(name: guessName(key), value: key)], []) }

        // The same reader as the keys file, so a value over several lines is never cut to its first one.
        var order: [String] = [], all: [String: [EnvText.Item]] = [:]
        for s in EnvText(Array(t.utf8), .paste).segments {
            for i in s.items { if all[i.name] == nil { order.append(i.name) }; all[i.name, default: []].append(i) }
        }
        var keys: [ImportCandidate] = [], skipped: [String] = []
        for name in order {
            if keys.count >= maxKeys { if skipped.count < maxKeys { skipped.append(name) }; continue }
            // The last one wins, unless it's only a placeholder.
            for item in all[name]!.reversed().prefix(20) {
                switch judge(item) {
                case .ignore: continue
                case .skip: skipped.append(name)
                case .take(let v): keys.append(ImportCandidate(name: name, value: v))
                }
                break
            }
        }
        return (keys, skipped)
    }

    private enum Verdict { case ignore, skip, take(String) }

    private static func judge(_ i: EnvText.Item) -> Verdict {
        let known = services.contains(Provider.canonical(i.name)), env = known || i.name.count > 2 && !i.name.utf8.contains { (97...122).contains($0) }
        let secret = known || i.name.uppercased().range(of: "KEY|TOKEN|SECRET|PASS|PWD|PIN|AUTH|CRED", options: .regularExpression) != nil
        // "x = 5 is the answer" is a sentence, not a setting.
        let no: Verdict = i.loose && !env ? .ignore : .skip
        guard let v = i.value else { return no }
        if v.isEmpty { return .ignore }
        if v.contains(where: \.isNewline) || v.contains("'") || v.contains("-----BEGIN") && !v.contains("-----END") { return no }
        if i.bare {
            if v.hasPrefix("$") || v.contains("${") || v.contains("$(") || v.contains("`") || v.hasSuffix("\\") { return no }     // worked out from something else
            if v.contains(where: \.isWhitespace), !env || v.range(of: "\\s[A-Za-z_][A-Za-z0-9_]*=", options: .regularExpression) != nil { return no }
            // The start of something that goes on below, such as JSON over several lines.
            if v.filter({ $0 == "\"" }).count % 2 == 1 || v.hasPrefix("{") && !v.hasSuffix("}") || v.hasPrefix("[") && !v.hasSuffix("]") { return no }
        }
        if Provider.isPlaceholder(v) { return .ignore }
        if !secret, v.count < 6 || v.count < 16 && v.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) }) { return no }     // PORT=3000, env=production
        return known || v.count >= 4 ? .take(v) : no
    }

    private static let services = Set(Provider.known.map(\.id))

    /// The usual name for a key's service, or "" when more than one service could have made it.
    static func guessName(_ key: String) -> String {
        if key.hasPrefix("xoxp-") { return "SLACK_USER_TOKEN" }
        if key.hasPrefix("xapp-") { return "SLACK_APP_TOKEN" }
        if key.hasPrefix("pk_live_") || key.hasPrefix("pk_test_") { return "STRIPE_PUBLISHABLE_KEY" }
        if let p = Provider.clearOwner(of: key) { return p.id }
        // These starts are short, so the rest has to fit too.
        for (pattern, name) in [("(AKIA|ASIA)[A-Z0-9]{12,}", "AWS_ACCESS_KEY_ID"), ("AQ\\.[A-Za-z0-9_-]{30,}", "GEMINI_API_KEY"),
                                ("EA[A-Za-z0-9]{60,}", "INSTAGRAM_ACCESS_TOKEN"), ("IG[A-Za-z0-9_-]{60,}", "INSTAGRAM_ACCESS_TOKEN"),
                                ("sk_[0-9a-f]{48}", "ELEVENLABS_API_KEY")] where matches(key, pattern) { return name }
        return ""
    }

    // MARK: a key where a name belongs

    /// True when text typed or pasted as a name is really a key, also after it was turned
    /// into name form (SK_ANT_API03_…). Real names such as MY_OPENAI_KEY_2 are fine.
    static func looksLikeKey(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.utf8.count >= 12 else { return false }
        if t.contains("-----BEGIN") || t.uppercased().hasPrefix("BEGIN_") && t.uppercased().contains("PRIVATE_KEY_") { return true }
        // NAME=value and quoted text: look at each piece. "." and "-" stay, because keys contain them.
        for piece in t.prefix(8192).split(whereSeparator: { $0.isWhitespace || "=\"'`,;:".contains($0) }) {
            let up = String(piece.uppercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "_" })
            let chunks = up.split(separator: "_").map { Array($0.utf8) }.map { wordy($0) ? [] : $0 }
            if chunks.contains(where: { random($0, need: 0) }) || uuid(chunks) || matches(up, "A[KS]IA[A-Z0-9]{16}") && up.contains(where: \.isNumber) { return true }
            if up.count >= 30, chunks.reduce(0, { $0 + ($1.count < 6 ? 0 : turns($1)) }) >= 3 { return true }     // a jumble broken up by "/" or "-"
            guard let start = starts.first(where: { up.hasPrefix($0.text) && up.count > $0.text.count }) else { continue }
            // After a start that keys are known by, a shorter jumble is enough.
            let rest = start.open ? up.dropFirst(start.text.count) : up[...]
            if rest.split(separator: "_").contains(where: { !wordy(Array($0.utf8)) && random(Array($0.utf8), need: start.sure ? 2 : 1) }) { return true }
        }
        return false
    }

    /// Known key starts in name form, longest first. `open` ones end with a separator, `sure` ones never begin a real name.
    private static let starts: [(text: String, open: Bool, sure: Bool)] = {
        let raw = Set(Provider.known.flatMap { $0.prefixes + $0.hints } + ["re_", "sk-or-", "ya29."]).subtracting(["EA", "IG"])
        let sure = ["SK_ANT_", "SK_PROJ_", "SK_SVCACCT_", "SK_ADMIN_", "SK_OR_", "SK_LIVE_", "SK_TEST_", "RK_LIVE_", "RK_TEST_", "PK_LIVE_", "PK_TEST_", "GHP_", "GHO_", "GHS_", "GHU_", "XOXB_", "XOXP_", "GSK_", "GLPAT_", "PPLX_", "TVLY_", "NVAPI_"]
        return raw.map { s in
            let up = s.uppercased().replacingOccurrences(of: "[^A-Z0-9]", with: "_", options: .regularExpression)
            return (up, up.hasSuffix("_"), sure.contains(where: up.hasPrefix))
        }.sorted { ($0.0.count, $1.0) > ($1.0.count, $0.0) }
    }()

    /// Letters and digits jumbled together, the way words never are. `need` is 0 with no other sign, 1 after a known start, 2 after a certain one.
    private static func random(_ c: [UInt8], need: Int) -> Bool {
        let digits = c.filter { $0 < 58 }.count, turns = turns(c)
        if c.count >= 40 || c.count >= 32 && digits > 0 && digits < c.count || c.count >= 24 && turns >= 1 || c.count >= 16 && turns >= 2 { return true }
        if need >= 1, c.count >= 20 || c.count >= 8 && turns >= 1 { return true }
        return need >= 2 && (c.count >= 16 || c.count >= 8 && digits > 0 && digits < c.count)
    }

    /// Mostly one long run of letters that could be read out loud, such as THIRDPARTYINTEGRATION2024TOKEN.
    private static func wordy(_ c: [UInt8]) -> Bool {
        let letters = c.filter { $0 >= 58 }.count
        guard let run = c.split(whereSeparator: { $0 < 58 }).max(by: { $0.count < $1.count }), run.count >= 10, run.count * 5 >= letters * 3 else { return false }
        let vowels = Set("AEIOUY".utf8), clump = run.split(whereSeparator: vowels.contains).map(\.count).max() ?? 0
        return clump <= 4 && run.filter(vowels.contains).count * 10 >= run.count * 3
    }

    /// How often a digit is followed by a letter.
    private static func turns(_ c: [UInt8]) -> Int { zip(c, c.dropFirst()).filter { $0 < 58 && $1 >= 58 }.count }

    private static func uuid(_ c: [[UInt8]]) -> Bool {
        guard c.count == 5, c.map(\.count) == [8, 4, 4, 4, 12] else { return false }
        return c.joined().allSatisfy { $0 < 58 || (65...70).contains($0) }
    }

    private static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: "\\A(?:\(pattern))\\z", options: .regularExpression) != nil
    }

    /// One unbroken string that looks machine-made, without quotes around it.
    private static func bareKey(_ text: String) -> String? {
        var s = text
        if let q = s.first, "'\"`".contains(q), s.count > 2, s.last == q { s = String(s.dropFirst().dropLast()) }
        guard (16...4096).contains(s.utf8.count), matches(s, "[A-Za-z0-9._~+/=:|-]+"), !s.contains("://"), !Provider.isPlaceholder(s) else { return nil }
        // NAME=value belongs to the .env reader. Trailing "=" is only padding.
        if let eq = s.firstIndex(of: "="), s[eq...].contains(where: { $0 != "=" }) { return nil }
        if !guessName(s).isEmpty || s.hasPrefix("sk-") || s.hasPrefix("secret_") { return s }
        if matches(s, "[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}") { return s }
        guard !s.hasPrefix("/"), !s.hasPrefix("~"), !s.hasPrefix("."), s.range(of: "[A-Za-z0-9]{16}", options: .regularExpression) != nil,
              s.contains(where: \.isNumber), s.contains(where: \.isLetter) else { return nil }
        return s
    }
}
