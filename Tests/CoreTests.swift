import AppKit
import SwiftUI

// Only made-up keys, temporary folders and a mock network. Key-like strings are built
// at run time so nothing here looks like a real key to a secret scanner.
nonisolated(unsafe) var fails = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   \(what)" : "FAIL \(what)"); if !ok { fails += 1 } }

private let fm = FileManager.default
private let abc = Array("aB3dE5gH7jK9mN2pQ4sT6vW8xY1z")
private func fake(_ start: String, _ n: Int) -> String { start + String((0..<n).map { abc[($0 * 7 + $0 / 5) % abc.count] }) }
private let hex32 = String(repeating: "0a1b2c3d", count: 4), hex48 = String(repeating: "0a1b2c3d", count: 6)

func runCoreTests() async throws {
    let dir = fm.temporaryDirectory.appendingPathComponent("kd-core-\(UUID().uuidString)").resolvingSymlinksInPath()
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    try keyFile(dir); providers(); customNames(); logos(); imports(); try meta(dir)
    await tester()
    try await scanner(dir)
}

// MARK: KeyFile

private func keyFile(_ dir: URL) throws {
    let f = dir.appendingPathComponent("edit.env"), k = KeyFile(url: f, notesURL: nil)
    func put(_ s: String) throws { try Data(s.utf8).write(to: f) }
    func bytes() -> String { String(decoding: (try? Data(contentsOf: f)) ?? Data(), as: UTF8.self) }

    try put("A=1\r\n# note\r\nB='2'\r\n")
    try k.set(name: "B", value: "3")
    check(bytes() == "A=1\r\n# note\r\nB='3'\r\n", "edit keeps Windows line endings")
    try k.set(name: "C", value: "4")
    check(bytes() == "A=1\r\n# note\r\nB='3'\r\nC='4'\r\n", "new line uses the file's own line ending")
    check(try k.load().map(\.value) == ["1", "3", "4"], "Windows values have no stray return")
    try put("A=1\r\nB=2\nC=3")
    try k.set(name: "A", value: "x")
    check(bytes() == "A='x'\r\nB=2\nC=3", "mixed line endings stay mixed")
    try k.set(name: "C", value: "y")
    check(bytes() == "A='x'\r\nB=2\nC='y'", "last line without a line break stays that way")
    try put("A=1\nB=2")
    try k.set(name: "C", value: "3")
    check(bytes() == "A=1\nB=2\nC='3'\n", "adding after a last line without a line break")
    try put("A=1\n\n\n")
    try k.set(name: "B", value: "2")
    check(bytes() == "A=1\n\n\nB='2'\n", "adding keeps blank lines at the end")
    try put("  export A=old # mine\nB = \"b\"\t# note\n")
    try k.set(name: "A", value: "n1"); try k.set(name: "B", value: "n2")
    check(bytes() == "  export A='n1' # mine\nB='n2'\t# note\n", "edit keeps export and the comment after a value")
    try put("\u{FEFF}A=1\n")
    try k.set(name: "A", value: "2")
    check(try k.load() == [KeyEntry(name: "A", value: "2")] && bytes() == "\u{FEFF}A='2'\n", "file starting with a byte order mark")
    check(KeyFile.parse("A= # only a comment")?.value == "" && KeyFile.parse("A=a#b") == nil, "comments need a space before them")
    check(KeyFile.parse("A=\"a\\\"b\" # x") == nil && KeyFile.parse("export\tA='q'")?.value == "q", "escaped quotes are read differently elsewhere, and export with a tab")
    check(!KeyFile.validName("A\n") && !KeyFile.validName("") && !KeyFile.validName("É") && KeyFile.validName("_a9"), "names can't hide a line break")

    let pem = "-----BEGIN X-----\nabcDEF123\nzzz==\n-----END X-----"
    let notes = dir.appendingPathComponent("notes.md")
    try Data("- Available names: `x`\r\nend\r\n".utf8).write(to: notes)
    let kn = KeyFile(url: f, notesURL: notes)
    try put("P=\"\(pem)\"\nB=1\n")
    check(try k.load() == [KeyEntry(name: "P", value: pem), KeyEntry(name: "B", value: "1")], "private key over several lines is one entry")
    try kn.set(name: "B", value: "2")
    check(bytes() == "P=\"\(pem)\"\nB='2'\n", "editing another key leaves it alone")
    check(try Data(contentsOf: notes) == Data("- Available names: `P`, `B`\r\nend\r\n".utf8), "notes keep line endings and get names only")
    try k.set(name: "P", value: "short"); check(bytes() == "P='short'\nB='2'\n", "replacing it replaces all its lines")
    try put("P='\(pem)'\nB=1\n"); try k.delete(name: "P"); check(bytes() == "B=1\n", "deleting it leaves nothing behind")
    try put("P=\(pem)\nB=1\n"); check(try k.load().map(\.name) == ["B"], "unquoted private key lines never become names")
    try put("A='oops\nB='1'\nC='2'\n")
    check(try k.load().map(\.name) == ["B", "C"], "a stray quote doesn't swallow the keys below it")

    let real = dir.appendingPathComponent("real/keys.env"), link = dir.appendingPathComponent("link.env"), hop = dir.appendingPathComponent("hop.env")
    try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "real/keys.env")
    try fm.createSymbolicLink(atPath: hop.path, withDestinationPath: "link.env")
    func isLink(_ u: URL) -> Bool { (try? fm.destinationOfSymbolicLink(atPath: u.path)) != nil }
    try KeyFile(url: hop, notesURL: nil).set(name: "A", value: "1")
    check(isLink(link) && isLink(hop) && (try? String(contentsOf: real, encoding: .utf8)) == "A='1'\n", "link to a missing file creates the file, not a copy")
    try KeyFile(url: hop, notesURL: nil).set(name: "A", value: "2")
    check(isLink(hop) && (try? String(contentsOf: real, encoding: .utf8)) == "A='2'\n", "edit through links keeps the links")

    let gone = KeyFile(url: dir.appendingPathComponent("gone.env"), notesURL: nil)
    try gone.delete(name: "A"); check(!fm.fileExists(atPath: gone.url.path), "deleting from a missing file doesn't create one")
    let shut = dir.appendingPathComponent("shut"), inside = KeyFile(url: shut.appendingPathComponent("k.env"), notesURL: nil)
    try inside.set(name: "A", value: "1"); chmod(shut.path, 0)
    check((try? inside.load()) == nil, "a file that can't be reached isn't treated as empty"); chmod(shut.path, 0o700)
}

// MARK: Provider

private func providers() {
    check(Set(Provider.known.map(\.id)).count == Provider.known.count && Set(Provider.known.map(\.title)).count == Provider.known.count, "services are unique")
    check(Provider.known.allSatisfy { NSImage(systemSymbolName: $0.symbol, accessibilityDescription: nil) != nil }, "every symbol exists")
    check(Set(Provider.known.map(\.colors)).count == Provider.known.count, "every service has its own colors")
    let titles = ["WEATHER_API_KEY": "Weather", "MAPS_API_ID": "Maps API ID", "AWS_REGION_ID": "AWS Region ID", "MY_ACCESS_TOKEN": "My", "API_KEY": "API Key",
                  "CLIENT_SECRET": "Client Secret", "DJANGO_SECRET_KEY": "Django", "myKey": "MyKey", "_": "_", "STRIPE_SECRET_KEY": "Stripe"]
    for (n, t) in titles.sorted(by: { $0.key < $1.key }) { check(Provider.of(n).title == t, "title of \(n) is \(t)") }
    check(Provider.of("STRIPE_SECRET_KEY").id == "STRIPE_SECRET_KEY" && Provider.of("FOO_KEY") == Provider.of("FOO_KEY"), "ids follow the name")

    func ok(_ n: String, _ v: String) -> Bool { Provider.of(n).problem(with: v) == nil }
    let good = [("ANTHROPIC_API_KEY", fake("sk-ant-api03-", 90)), ("GEMINI_API_KEY", fake("AIza", 35)), ("GEMINI_API_KEY", fake("AQ.", 40)), ("OPENAI_API_KEY", fake("sk-proj-", 60)),
                ("TELEGRAM_API_ID", "1234567"), ("TELEGRAM_API_HASH", hex32), ("STRIPE_API_KEY", fake("rk_live_", 30)), ("GITHUB_TOKEN", String(repeating: "0a1b2", count: 8)),
                ("HF_TOKEN", fake("hf_", 34)), ("REPLICATE_API_TOKEN", hex32 + "0a1b2c3d"), ("ELEVENLABS_API_KEY", hex32), ("GROQ_API_KEY", fake("gsk_", 52)), ("MISTRAL_API_KEY", fake("", 32)),
                ("PERPLEXITY_API_KEY", fake("pplx-", 48)), ("DEEPSEEK_API_KEY", "sk-" + hex32), ("AWS_ACCESS_KEY_ID", "AKIA" + "ABCDEFGH23456789"), ("AWS_SECRET_ACCESS_KEY", fake("a/b+", 36)),
                ("SLACK_BOT_TOKEN", fake("xoxb-1-", 40)), ("DISCORD_BOT_TOKEN", fake("", 26) + ".abc123." + fake("", 38)), ("NOTION_API_KEY", fake("ntn_", 46)), ("NOTION_API_KEY", fake("secret_", 43)),
                ("VERCEL_TOKEN", fake("", 24)), ("CLOUDFLARE_API_TOKEN", fake("", 40)), ("ANYTHING", "x1")]
    for (n, v) in good { check(ok(n, v), "accepts a normal \(n)") }
    check(!ok("TELEGRAM_API_ID", "12a45") && !ok("TELEGRAM_API_HASH", "zz" + hex32.dropFirst(2)) && !ok("TELEGRAM_API_HASH", hex32 + "\n"), "Telegram formats are checked")
    check(Provider.of("OPENAI_API_KEY").problem(with: fake("sk-ant-api03-", 90)) == "Looks like a Claude key", "notices a key in the wrong place")
    check(Provider.of("MISTRAL_API_KEY").problem(with: fake("gsk_", 52)) == "Looks like a Groq key", "also where there's no format to check")
    check(ok("MY_OWN_THING", fake("sk-ant-", 90)), "unknown names never complain about the service")
    check(Provider.of("OPENAI_API_KEY").problem(with: "oops-wrong-paste") == "Doesn't look like an OpenAI key" && !ok("OPENAI_API_KEY", "sk-short"), "wrong and short values")
    check(!ok("FOO", "") && !ok("FOO", "your-key-here") && !ok("FOO", "<token>") && !ok("FOO", "xxxxxxxx"), "empty and placeholders")
}

// MARK: Custom names and logos

private func customNames() {
    let right = ["MY_OPENAI_KEY": ("openai", "OpenAI"), "OPENAI_API_KEY_2": ("openai", "OpenAI"), "CLAUDE_KEY_WORK": ("claude", "Claude"), "myOpenaiKey": ("openai", "OpenAI"), "NEXT_PUBLIC_OPENAI_KEY": ("openai", "OpenAI"),
                 "OPENAI_ORG_ID": ("openai", "OpenAI Org ID"), "AWS_REGION_ID": ("aws", "AWS Region ID"), "AZURE_OPENAI_KEY_2": ("azure", "Azure"), "GOOGLE_GEMINI_KEY": ("gemini", "Gemini"), "GOOGLE_MAPS_KEY": ("googlemaps", "Google Maps"),
                 "GOOGLE_API_KEY": ("google", "Google"), "MY_TOGETHER_API_KEY": ("together", "Together AI"), "LINEAR_KEY_2": ("linear", "Linear"), "EXA_KEY": ("exa", "Exa"), "X_BEARER_TOKEN": ("x", "X"), "TWITTER_API_KEY": ("x", "X"),
                 "META_ACCESS_TOKEN": ("meta", "Meta"), "TELEGRAM_BOT_TOKEN": ("telegram", "Telegram bot"), "HF_API_TOKEN": ("huggingface", "Hugging Face"), "SUPABASE_ANON_KEY": ("supabase", "Supabase public"), "GH_TOKEN": ("github", "GitHub"),
                 "STRIPE_WEBHOOK_SECRET": ("stripe", "Stripe Webhook Secret"), "HUGGING_FACE_TOKEN_OLD": ("huggingface", "Hugging Face"), "XAI_API_KEY": ("grok", "Grok"), "GROQ_KEY_WORK": ("groq", "Groq")]
    for (n, want) in right.sorted(by: { $0.key < $1.key }) {
        let p = Provider.of(n); check(p.service == want.0 && p.title == want.1 && p.id == n, "\(n) is \(want.1)")
    }
    for n in ["BRING_TOGETHER_KEY", "TOGETHER_WE_WIN", "META_TITLE_KEY", "META_KEY", "METADATA_TOKEN", "MAX_KEY", "X_OFFSET_KEY", "MY_X_KEY", "LINEAR_REGRESSION_KEY", "NONLINEAR_API_KEY", "EXAMPLE_KEY", "HEXA_KEY", "RESEND_EMAIL_TOKEN",
              "REPLICATE_DB_KEY", "STABILITY_TEST_KEY", "RUNWAY_LIGHTS_KEY", "OPENAIR_KEY", "SLACKER_TOKEN", "NOTIONAL_KEY", "SENTRY_GUARD_KEY", "BRAVE_NEW_KEY", "FALCON_KEY", "GROQUE_KEY", "OPENAI_GITHUB_TOKEN", "API_KEY", "WEATHER_API_KEY", "_"] {
        check(Provider.of(n).service == nil && !BrandIcons.has(n), "\(n) isn't taken for a service")
    }
    check(!KeyTester.canTest("MY_OPENAI_KEY") && !KeyTester.canTest("XAI_API_KEY") && !KeyTester.canTest("GOOGLE_API_KEY") && KeyTester.canTest("OPENAI_KEY"), "testing covers the same keys as before")
    func said(_ n: String, _ v: String) -> String? { Provider.of(n).problem(with: v) }
    check(said("MY_OPENAI_KEY", fake("sk-ant-", 90)) == nil && said("MY_OPENAI_KEY", "") == "Empty", "made-up names are never judged by format")
    check(["YOUTUBE_API_KEY", "GOOGLE_MAPS_API_KEY", "GOOGLE_API_KEY", "FIREBASE_API_KEY", "GEMINI_API_KEY"].allSatisfy { said($0, fake("AIza", 35)) == nil }, "Google services share a format")
    check(Provider.known.dropFirst(22).allSatisfy { said($0.id, fake("", 40)) == nil }, "no format complaints for newer services")
    check(said("COHERE_API_KEY", fake("tvly-", 32)) == "Looks like a Tavily key" && said("OPENAI_API_KEY", fake("sk-or-v1-", 60)) == "Looks like an OpenRouter key", "still notices a key in the wrong place")
}

private func logos() {
    let noLogo: Set<String> = ["exa", "sambanova", "serper", "e2b"]   // no current official logo in the collections, so they show a symbol
    let services = Set(Provider.known.compactMap(\.service))
    check(Provider.known.allSatisfy { $0.service != nil } && services.subtracting(BrandIcons.services) == noLogo && BrandIcons.services.isSubset(of: services), "every service has a logo or a known fallback")
    check(noLogo.allSatisfy { s in Provider.known.contains { $0.service == s && !BrandIcons.has($0.id) && BrandIcons.image(for: $0.id, style: .color) == nil } }, "services without a logo say so")

    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Icons")
    let files = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "svg" }.compactMap { try? String(contentsOf: $0, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) }
    check(files.count >= services.count - noLogo.count && files.allSatisfy { (try? BrandSVG($0)) != nil && BrandIconData.text.contains($0) }, "every file in Icons is safe and built in")

    func bytes(_ n: String, _ s: BrandStyle) -> [UInt8] { (BrandIcons.pixels(for: n, style: s, size: 48)?.dataProvider?.data as Data?).map { [UInt8]($0) } ?? [] }
    var looks: [[UInt8]: String] = [:], blank: [String] = [], twins: [String] = [], cut: [String] = []
    for s in BrandIcons.services.sorted() {
        let n = Provider.known.first { $0.service == s }!.id
        for style in [BrandStyle.color, .mono] {
            let px = bytes(n, style), alpha = stride(from: 3, to: px.count, by: 4).map { px[$0] }
            if alpha.filter({ $0 > 128 }).count < 150 || BrandIcons.image(for: n, style: style)?.isTemplate != (style == .mono) { blank.append("\(s) \(style)") }
            // Nothing solid may touch the edge of the square, or it was cut off.
            for i in alpha.indices where alpha[i] > 250 && (i < 48 || i >= 47 * 48 || i % 48 == 0 || i % 48 == 47) { cut.append(s); break }
        }
        let shape = bytes(n, .mono); if let other = looks[shape] { twins.append("\(s) = \(other)") }; looks[shape] = s
    }
    check(blank.isEmpty, "every logo draws in both styles \(blank)")
    check(twins.isEmpty, "no two services share a logo \(twins)")
    check(cut.isEmpty, "no logo is cut off \(cut)")
    check(BrandIcons.needsLightBackdrop("OPENAI_API_KEY") && !BrandIcons.needsLightBackdrop("SLACK_BOT_TOKEN") && BrandIcons.needsDarkBackdrop("WEAVIATE_API_KEY"), "knows which logos vanish on dark or light")
    check(BrandIcons.visibleStyle(for: "GITHUB_TOKEN", onDark: true) == .mono && BrandIcons.visibleStyle(for: "GITHUB_TOKEN", onDark: false) == .color, "picks a style that can be seen")
    check(BrandIcons.pixels(for: "OPENAI_API_KEY", style: .mono, size: 0) == nil && BrandIcons.pixels(for: "OPENAI_API_KEY", style: .mono, size: 33)?.width == 33, "bitmaps come in the size asked for")
    check(BrandIcons.image(for: "MY_OPENAI_KEY", style: .color) === BrandIcons.image(for: "OPENAI_API_KEY", style: .color), "logos are drawn once and shared")

    func reads(_ inside: String, head: String = "viewBox=\"0 0 9 9\"") -> Bool { (try? BrandSVG("<svg xmlns=\"http://www.w3.org/2000/svg\" \(head)>\(inside)</svg>")) != nil }
    let p = "<path d=\"M0 0h9v9z\"/>"
    check(reads(p) && reads("<path fill=\"#12f\" d=\"M1 1a2 2 0 014 0c1-1 2-.5.5.5z\"/>"), "plain drawings are read")
    for bad in ["<script>x</script>", "<path d=\"M0 0h9\" onload=\"x\"/>", "<image href=\"https://example.com/a.png\"/>", "<use href=\"#a\"/>", "<foreignObject/>", "<style>@import 'x';</style>", "<text>hi</text>", "hello",
                "<path d=\"M0 0h9\" style=\"fill:url(https://example.com)\"/>", "<path d=\"M0 0h9\" fill=\"url(https://example.com/a)\"/>", "<path d=\"M0 0h9\" fill=\"url(#gone)\"/>", "<a href=\"x\">\(p)</a>", "<filter id=\"f\"/>",
                "<path d=\"M0 0h9\" xlink:href=\"x\"/>", "<animate/>", "<!-- x -->", "<![CDATA[x]]>", "&lt;", "<path d=\"javascript:x\"/>", "<path d=\"M0 0h1e99\"/>", "<svg viewBox=\"0 0 1 1\"/>", ""] {
        check(!reads(bad.hasPrefix("<path") || bad.isEmpty ? bad : bad + p), "refuses \(bad.isEmpty ? "an empty drawing" : bad)")
    }
    check((try? BrandSVG("<!DOCTYPE svg [<!ENTITY a SYSTEM \"file:///etc/hosts\">]><svg viewBox=\"0 0 9 9\">\(p)</svg>")) == nil && !reads(p, head: "viewBox=\"0 0 9 9\" onclick=\"x\"")
          && !reads(String(repeating: p, count: 4000)) && (try? BrandSVG("<svg viewBox=\"0 0 9 9\">\(p)")) == nil, "refuses entities, event handlers, huge and broken files")
}

// MARK: KeyImport

private func imports() {
    func names(_ s: String) -> [String] { KeyImport.candidates(from: s).map(\.name) }
    let ant = fake("sk-ant-api03-", 90)
    check(KeyImport.candidates(from: "  \n\(ant)\n") == [ImportCandidate(name: "ANTHROPIC_API_KEY", value: ant)], "bare Claude key")
    for (v, n) in [(fake("sk-", 48), ""), (fake("sk-proj-", 60), "OPENAI_API_KEY"), (fake("AIza", 35), "GEMINI_API_KEY"), (fake("ghp_", 36), "GITHUB_TOKEN"), (fake("sk_live_", 30), "STRIPE_API_KEY"),
                   (fake("gsk_", 52), "GROQ_API_KEY"), (fake("hf_", 34), "HF_TOKEN"), (fake("xoxb-1-", 40), "SLACK_BOT_TOKEN"), (fake("xoxp-1-", 40), "SLACK_USER_TOKEN"), (fake("EA", 120), "INSTAGRAM_ACCESS_TOKEN"),
                   ("AKIA" + "ABCDEFGH23456789", "AWS_ACCESS_KEY_ID"), (hex32, ""), ("0a1b2c3d-0a1b-0a1b-0a1b-0a1b2c3d0a1b", ""), (fake("", 40) + "==", ""), (fake("sk_", 30), "")] {
        check(KeyImport.candidates(from: v) == [ImportCandidate(name: n, value: v)], "bare key: \(v.prefix(6))… is \(n.isEmpty ? "left unnamed" : n)")
    }
    check(KeyImport.candidates(from: "\u{201C}\(ant)\u{201D}").first?.value == ant, "curly quotes are removed")
    for s in ["", "Hello there, this is ordinary text.", "Remember: E = mc^2 and x = 5.", "https://example.com/a/b?token=abcdefgh12345678", "someone@example.com", "supercalifragilisticexpialidocious",
              "some-long-file-name-from-2024", "/Users/someone/Documents/abcdefgh12345678ijkl", "result = everything we hoped for\nand more = better", "01234567890123456789", "your-api-key-goes-here-1234567890",
              "let key = \"abc\"", "Meeting notes\n\n- buy milk\n- call Sam at 5"] { check(names(s).isEmpty, "nothing in: \(s.prefix(30).replacingOccurrences(of: "\n", with: " "))") }
    let env = "\u{FEFF}# keys\r\nexport OPENAI_API_KEY=\"\(fake("sk-", 48))\"\r\nEMPTY=\r\nGROQ_API_KEY=your-key-here\r\n#OLD_KEY=\(fake("", 30))\r\nTELEGRAM_API_ID=12345\r\nPORT=3000\r\nDEBUG=true\r\nMINE='first-one'\r\nPASS='two words'\r\nMINE='second-one'\r\n"
    let got = KeyImport.candidates(from: env)
    check(got.map(\.name) == ["OPENAI_API_KEY", "TELEGRAM_API_ID", "MINE", "PASS"], "reads a .env file and leaves out the rest")
    check(got.first { $0.name == "MINE" }?.value == "second-one" && got.first { $0.name == "PASS" }?.value == "two words", "last duplicate wins")
    check(names("OPENAI_API_KEY=\(fake("sk-", 48))") == ["OPENAI_API_KEY"], "a single line of a .env file")
    check(names(String(repeating: "A_KEY=abcdefgh\n", count: 80_000)).isEmpty && names((0..<900).map { "K\($0)=abcdefg1" }.joined(separator: "\n")).count == KeyImport.maxKeys, "size is limited")
    var c = ImportCandidate(name: "A", value: ant); let id = c.id; c.name = "B"
    check(c.id == id && !id.contains(ant), "identity survives a rename and has no key in it")
}

// MARK: KeyMeta

private func meta(_ dir: URL) throws {
    let u = dir.appendingPathComponent("App/info.json"), m = KeyMeta(url: u)
    check(m.load().isEmpty, "no history yet")
    let all = ["A": KeyInfo(changed: .now, lastTest: .works("Accepted by X"), testedAt: .now), "B": KeyInfo(lastTest: .unknown("You're offline")), "C": KeyInfo()]
    m.save(all); check(m.load() == all, "history survives a round trip")
    let mode = { (p: String) in (try? fm.attributesOfItem(atPath: p)[.posixPermissions] as? NSNumber)?.intValue }
    check(mode(u.path) == 0o600 && mode(u.deletingLastPathComponent().path) == 0o700, "history is private")
    chmod(u.path, 0o644); m.save(all); check(mode(u.path) == 0o600, "saving makes it private again")
    check(try fm.contentsOfDirectory(atPath: u.deletingLastPathComponent().path) == ["info.json"], "no temporary history files")
    try Data("{\"A\":{\"changed\":5},\"B\":{\"lastTest\":{\"nope\":1}},\"C\":7}".utf8).write(to: u)
    check(m.load() == ["A": KeyInfo(changed: Date(timeIntervalSinceReferenceDate: 5))], "damaged records are dropped, good ones kept")
    try Data("{oops".utf8).write(to: u); check(m.load().isEmpty, "damaged file loads as empty")
    m.save(all); check(m.load() == all, "and can be saved over")
}

// MARK: KeyTester

private final class Mock: URLProtocol {
    nonisolated(unsafe) static var answer: (Int, String) = (200, "{}")
    nonisolated(unsafe) static var error: URLError.Code?
    nonisolated(unsafe) static var redirect: String?
    nonisolated(unsafe) static var seen: [URLRequest] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.seen.append(request)
        if let e = Self.error { client?.urlProtocol(self, didFailWithError: URLError(e)); return }
        if let to = Self.redirect, request.url?.absoluteString != to {
            let r = HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: nil, headerFields: ["Location": to])!
            var next = request; next.url = URL(string: to)
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: r)
            client?.urlProtocol(self, didReceive: r, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self); return
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: Self.answer.0, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.answer.1.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

private enum Kind { case works, rejected, unknown }
private func kind(_ r: TestResult) -> (Kind, String) { switch r { case .works(let s): (.works, s); case .rejected(let s): (.rejected, s); case .unknown(let s): (.unknown, s) } }

private func tester() async {
    let config = KeyTester.privateSession.configuration
    check(config.urlCache == nil && config.httpCookieStorage == nil && config.urlCredentialStorage == nil && config.timeoutIntervalForRequest <= 15, "default session keeps nothing and gives up quickly")
    config.protocolClasses = [Mock.self]
    let t = KeyTester(session: URLSession(configuration: config))
    func ask(_ n: String, _ v: String, _ status: Int = 200, _ body: String = "{\"ok\":true,\"result\":{\"status\":\"active\"}}") async -> (Kind, String) {
        Mock.answer = (status, body); Mock.seen = []
        let r = kind(await t.test(KeyEntry(name: n, value: v), all: []))
        if r.1.contains(v) || r.1.contains("SECRET-BODY") { check(false, "\(n) message leaks") }
        return r
    }

    // name, key, method, host and path, header, what comes before the key
    let calls: [(String, String, String, String, String, String)] = [
        ("ANTHROPIC_API_KEY", fake("sk-ant-api03-", 90), "GET", "api.anthropic.com/v1/models", "Authorization", "Bearer "),
        ("GEMINI_API_KEY", fake("AIza", 35), "GET", "generativelanguage.googleapis.com/v1beta/models", "x-goog-api-key", ""),
        ("INSTAGRAM_ACCESS_TOKEN", fake("EA", 180), "GET", "graph.facebook.com/v25.0/me", "Authorization", "Bearer "),
        ("OPENAI_API_KEY", fake("sk-proj-", 60), "GET", "api.openai.com/v1/models", "Authorization", "Bearer "),
        ("GITHUB_TOKEN", fake("ghp_", 36), "GET", "api.github.com/user", "Authorization", "Bearer "),
        ("STRIPE_API_KEY", fake("sk_test_", 40), "GET", "api.stripe.com/v1/balance", "Authorization", "Bearer "),
        ("HF_TOKEN", fake("hf_", 34), "GET", "huggingface.co/api/whoami-v2", "Authorization", "Bearer "),
        ("REPLICATE_API_TOKEN", fake("r8_", 37), "GET", "api.replicate.com/v1/account", "Authorization", "Bearer "),
        ("ELEVENLABS_API_KEY", "sk_" + hex48, "GET", "api.elevenlabs.io/v1/user", "xi-api-key", ""),
        ("GROQ_API_KEY", fake("gsk_", 52), "GET", "api.groq.com/openai/v1/models", "Authorization", "Bearer "),
        ("MISTRAL_API_KEY", fake("", 32), "GET", "api.mistral.ai/v1/models", "Authorization", "Bearer "),
        ("PERPLEXITY_API_KEY", fake("pplx-", 48), "GET", "api.perplexity.ai/v1/models", "Authorization", "Bearer "),
        ("DEEPSEEK_API_KEY", "sk-" + hex32, "GET", "api.deepseek.com/models", "Authorization", "Bearer "),
        ("SLACK_BOT_TOKEN", fake("xoxb-1-", 40), "POST", "slack.com/api/auth.test", "Authorization", "Bearer "),
        ("DISCORD_BOT_TOKEN", fake("M", 25) + ".abc123." + fake("", 38), "GET", "discord.com/api/v10/users/@me", "Authorization", "Bot "),
        ("NOTION_API_KEY", fake("ntn_", 46), "GET", "api.notion.com/v1/users/me", "Authorization", "Bearer "),
        ("VERCEL_TOKEN", fake("vcp_", 40), "GET", "api.vercel.com/v2/user", "Authorization", "Bearer "),
        ("CLOUDFLARE_API_TOKEN", fake("cfut_", 48), "GET", "api.cloudflare.com/client/v4/user/tokens/verify", "Authorization", "Bearer "),
    ]
    for (n, v, method, place, header, scheme) in calls {
        let good = await ask(n, v), r = Mock.seen.first
        check(KeyTester.canTest(n) && good.0 == .works && Mock.seen.count == 1 && r?.httpMethod == method && r?.url?.scheme == "https"
              && "\(r?.url?.host ?? "")\(r?.url?.path ?? "")" == place && r?.value(forHTTPHeaderField: header) == scheme + v
              && r?.url?.absoluteString.contains(v) == false && r?.httpBody == nil && r?.httpBodyStream == nil
              && r?.allHTTPHeaderFields?.filter { $0.value.contains(v) }.count == 1, "\(n) asks \(place)")
        if n != "SLACK_BOT_TOKEN" {
            let bad = n == "GEMINI_API_KEY" ? await ask(n, v, 400, #"{"error":{"code":400,"status":"INVALID_ARGUMENT","details":[{"reason":"API_KEY_INVALID"}]}}"#)
                : await ask(n, v, 401, n == "INSTAGRAM_ACCESS_TOKEN" ? #"{"error":{"code":190,"message":"SECRET-BODY"}}"# : #"{"error":{"message":"SECRET-BODY"}}"#)
            check(bad.0 == .rejected, "\(n) refused")
        }
        let busy = await ask(n, v, 429, "{}").0, down = await ask(n, v, 503, "<html>SECRET-BODY").0, page = await ask(n, v, 200, "<html>Sign in").0
        check(busy == .unknown && down == .unknown && page == .unknown, "\(n) busy, down or behind a sign-in page is unknown")
    }
    _ = await ask("ANTHROPIC_API_KEY", calls[0].1); check(Mock.seen.first?.value(forHTTPHeaderField: "anthropic-version") != nil, "Anthropic version header")
    _ = await ask("NOTION_API_KEY", calls[15].1); check(Mock.seen.first?.value(forHTTPHeaderField: "Notion-Version") != nil, "Notion version header")

    let cases: [(String, String, Int, String, Kind, String)] = [
        ("OPENAI_API_KEY", calls[3].1, 403, #"{"error":{"message":"You have insufficient permissions for this operation. Missing scopes: api.model.read"}}"#, .works, "OpenAI key without that scope isn't invalid"),
        ("OPENAI_API_KEY", calls[3].1, 401, #"{"error":{"message":"Missing scopes: api.model.read"}}"#, .works, "same when it comes as 401"),
        ("OPENAI_API_KEY", calls[3].1, 403, #"{"error":{"code":"unsupported_country_region_territory"}}"#, .unknown, "blocked country is unknown"),
        ("OPENAI_API_KEY", calls[3].1, 401, #"{"error":{"message":"IP not authorized"}}"#, .unknown, "blocked address is unknown"),
        ("ELEVENLABS_API_KEY", "sk_" + hex48, 401, #"{"detail":{"status":"missing_permissions"}}"#, .works, "ElevenLabs limited key"),
        ("ELEVENLABS_API_KEY", "sk_" + hex48, 401, #"{"detail":{"code":"invalid_api_key"}}"#, .rejected, "ElevenLabs bad key"),
        ("PERPLEXITY_API_KEY", calls[11].1, 401, #"{"error":{"type":"insufficient_quota"}}"#, .unknown, "out of credit is unknown"),
        ("STRIPE_API_KEY", calls[5].1, 403, #"{"error":{"type":"invalid_request_error"}}"#, .works, "Stripe restricted key"),
        ("GITHUB_TOKEN", calls[4].1, 403, "{}", .unknown, "GitHub 403 is unknown"),
        ("VERCEL_TOKEN", calls[16].1, 403, #"{"error":{"code":"forbidden","invalidToken":true}}"#, .rejected, "Vercel 403 is a bad token"),
        ("ANTHROPIC_API_KEY", calls[0].1, 400, #"{"error":{"message":"This API key is not scoped to a workspace, so"}}"#, .works, "Anthropic organization key"),
        ("ANTHROPIC_API_KEY", calls[0].1, 400, #"{"error":{"details":{"error_code":"organization_on_hold"}}}"#, .rejected, "Anthropic key on hold"),
        ("ANTHROPIC_API_KEY", calls[0].1, 400, "{}", .unknown, "other Anthropic 400 is unknown"),
        ("GEMINI_API_KEY", calls[1].1, 403, #"{"error":{"details":[{"reason":"API_KEY_SERVICE_BLOCKED"}]}}"#, .unknown, "restricted Google key is unknown"),
        ("GEMINI_API_KEY", calls[1].1, 400, #"{"error":{"status":"FAILED_PRECONDITION"}}"#, .unknown, "other Google 400 is unknown"),
        ("INSTAGRAM_ACCESS_TOKEN", calls[2].1, 400, #"{"error":{"code":190,"error_subcode":463}}"#, .rejected, "expired Instagram token"),
        ("INSTAGRAM_ACCESS_TOKEN", calls[2].1, 403, #"{"error":{"code":200}}"#, .works, "Instagram token without that permission"),
        ("INSTAGRAM_ACCESS_TOKEN", calls[2].1, 400, #"{"error":{"code":4}}"#, .unknown, "Instagram limit"),
        ("SLACK_BOT_TOKEN", calls[13].1, 200, #"{"ok":false,"error":"invalid_auth"}"#, .rejected, "Slack says no with a 200"),
        ("SLACK_BOT_TOKEN", calls[13].1, 200, #"{"ok":false,"error":"internal_error"}"#, .unknown, "Slack trouble"),
        ("CLOUDFLARE_API_TOKEN", calls[17].1, 200, #"{"success":true,"result":{"status":"disabled"}}"#, .rejected, "Cloudflare disabled token"),
        ("CLOUDFLARE_API_TOKEN", fake("", 20) + "_" + fake("", 19), 401, "{}", .unknown, "older Cloudflare token may belong to an account"),
        ("MISTRAL_API_KEY", calls[10].1, 404, "{}", .unknown, "404 is unknown"),
    ]
    for (n, v, status, body, want, what) in cases { let got = await ask(n, v, status, body).0; check(got == want, what) }

    for (code, words) in [(URLError.Code.notConnectedToInternet, "You're offline"), (.timedOut, "didn't answer in time"), (.cannotFindHost, "Couldn't reach"), (.secureConnectionFailed, "Couldn't reach")] {
        Mock.error = code
        let r = await ask("GROQ_API_KEY", calls[9].1); check(r.0 == .unknown && r.1.contains(words), "network trouble: \(words)")
    }
    Mock.error = nil
    for to in ["https://evil.example/steal", "http://api.groq.com/openai/v1/models"] {
        Mock.redirect = to
        let r = await ask("GROQ_API_KEY", calls[9].1)
        check(r.0 == .unknown && Mock.seen.count == 1, "redirect refused: \(to)")
    }
    Mock.redirect = nil

    for (n, v, what) in [("OPENAI_API_KEY", calls[0].1, "a Claude key never goes to OpenAI"), ("OPENAI_API_KEY", "oops-wrong-paste", "a wrong paste isn't sent"), ("GROQ_API_KEY", fake("gsk_", 40) + "\nX: y", "line breaks can't reach a header"),
                         ("STRIPE_API_KEY", fake("pk_live_", 40), "publishable keys aren't tested"), ("INSTAGRAM_ACCESS_TOKEN", fake("IGAA", 150), "Instagram login tokens aren't sent to Facebook"),
                         ("MISTRAL_API_KEY", "your-key-here", "placeholders aren't sent"), ("SOMETHING", fake("", 30), "unknown services aren't contacted"),
                         ("TELEGRAM_API_HASH", hex32, "Telegram isn't contacted"), ("AWS_SECRET_ACCESS_KEY", fake("", 40), "AWS isn't contacted")] {
        let r = await ask(n, v); check(r.0 == .unknown && Mock.seen.isEmpty, what)
    }
    for (n, v, who) in [("GITHUB_TOKEN", String(repeating: "0a1b2", count: 8), "GitHub"), ("REPLICATE_API_TOKEN", String(repeating: "0a1b2", count: 8), "Replicate"), ("ELEVENLABS_API_KEY", hex32, "ElevenLabs"), ("CLOUDFLARE_API_TOKEN", fake("", 40), "Cloudflare")] {
        let r = await ask(n, v); check(r.0 == .unknown && r.1.contains("older \(who) key") && r.1.contains("wasn't sent") && Mock.seen.isEmpty, "an older \(who) key gets an honest answer")
    }
    let older = await ask("CLOUDFLARE_API_TOKEN", fake("", 25) + "-" + fake("", 14)); check(older.0 == .works, "an older Cloudflare token that can be told apart is tested")
    Mock.seen = []
    let twin = kind(await t.test(KeyEntry(name: "MISTRAL_API_KEY", value: fake("", 32)), all: [KeyEntry(name: "MISTRAL_API_KEY", value: fake("", 32)), KeyEntry(name: "TWILIO_AUTH_TOKEN", value: fake("", 32))]))
    check(twin.0 == .unknown && twin.1.contains("Twilio") && Mock.seen.isEmpty, "a key also saved for another service isn't sent")

    // Every service's key in every other service's place: nothing is sent but to its own company.
    let own = Dictionary(uniqueKeysWithValues: calls.map { ($0.0, $0.1) })
    let strays = [fake("sk-", 48), "AKIA" + "ABCDEFGH23456789", fake("a/b+", 36), fake("", 40), hex32, String(repeating: "0a1b2", count: 8), "1234567890:" + fake("", 35), fake("xai-", 80), fake("re_", 30), fake("lin_api_", 40),
                  "ey" + fake("", 40) + "." + fake("", 40) + "." + fake("", 40), fake("MII", 90), fake("xox", 40), fake("hf", 36), fake("sk_", 48), "hunter2hunter2"]
    var astray: [String] = []
    for (n, _) in own {
        for (m, v) in own where m != n { _ = await ask(n, v); if !Mock.seen.isEmpty { astray.append("\(m) to \(n)") } }
        for v in strays { _ = await ask(n, v); if !Mock.seen.isEmpty { astray.append("\(v.prefix(4)) to \(n)") } }
    }
    check(astray.isEmpty, "no key goes to another company \(astray)")
    check(!KeyTester.canTest("TELEGRAM_API_ID") && !KeyTester.canTest("AWS_ACCESS_KEY_ID") && !KeyTester.canTest("NOPE") && KeyTester.canTest("STRIPE_SECRET_KEY"), "canTest")
}

// MARK: LeakScanner

private final class Box: @unchecked Sendable { private let l = NSLock(); private var p: [ScanProgress] = []; func add(_ x: ScanProgress) { l.withLock { p.append(x) } }; var all: [ScanProgress] { l.withLock { p } } }

@discardableResult private func git(_ dir: URL, _ args: String...) throws -> Int32 {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/git"); p.currentDirectoryURL = dir
    p.arguments = ["-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false"] + args
    p.environment = ["PATH": "/usr/bin:/bin", "HOME": dir.path, "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"]
    p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
    try p.run(); p.waitUntilExit(); return p.terminationStatus
}

private func scanner(_ dir: URL) async throws {
    let root = dir.appendingPathComponent("scan me"), key = fake("sk-ant-api03-", 90), other = fake("ghp_", 36), short = "short-11chr"
    func put(_ path: String, _ data: Data) throws {
        let u = root.appendingPathComponent(path); try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try data.write(to: u)
    }
    func put(_ path: String, _ s: String) throws { try put(path, Data(s.utf8)) }
    let entries = [KeyEntry(name: "ONE", value: key), KeyEntry(name: "TWO", value: other), KeyEntry(name: "TINY", value: short)]
    try put("repo/tracked.txt", "a\nb\nkey=\(key) \(key)\n\n\(other)")
    try put("repo/sub/ünï.txt", key)
    try put("repo/.env", "ONE='\(key)'\r\nTWO='\(other)'\r\n")
    try put("repo/.gitignore", ".env\n")
    try put("repo/node_modules/x.js", key); try put(".build/x", key); try put("Library/x", key); try put(".claude/settings.json", "{\n\"k\":\"\(key)\"}")
    try put("clean.txt", "nothing \(key.dropLast()) \(short)"); try put("bin.dat", Data([1, 0, 2]) + Data(key.utf8))
    try put("big.log", Data(repeating: 97, count: 5_000_001)); try put("edge.log", Data(repeating: 97, count: 5_000_000 - key.utf8.count) + Data(key.utf8))
    try put("secrets/keys.env", "ONE='\(key)'\n"); try put("secrets/keys copy.env", "ONE='\(key)'\n")
    try fm.createSymbolicLink(at: root.appendingPathComponent("link.txt"), withDestinationURL: root.appendingPathComponent("repo/.env"))
    try fm.createSymbolicLink(at: root.appendingPathComponent("loop"), withDestinationURL: root)
    try fm.createSymbolicLink(at: dir.appendingPathComponent("mykeys"), withDestinationURL: root.appendingPathComponent("secrets/keys.env"))
    let repo = root.appendingPathComponent("repo"), ran = dir.appendingPathComponent("ran")
    try git(repo, "init", "-q"); try git(repo, "add", "tracked.txt", "sub", ".gitignore"); try git(repo, "commit", "-qm", "x")
    // A hostile repository: everything git might be told to run writes a marker.
    let trap = dir.appendingPathComponent("trap.sh"); try Data("#!/bin/sh\ntouch '\(ran.path)'\n".utf8).write(to: trap); chmod(trap.path, 0o755)
    for name in ["core.fsmonitor", "core.pager", "pager.ls-files", "core.sshCommand", "core.editor", "filter.x.clean", "filter.x.smudge", "alias.ls-files"] { try git(repo, "config", name, trap.path) }
    let hooks = dir.appendingPathComponent("hooks"); try fm.createDirectory(at: hooks, withIntermediateDirectories: true)
    for h in ["post-index-change", "post-checkout", "fsmonitor-watchman"] { try fm.copyItem(at: trap, to: hooks.appendingPathComponent(h)) }
    try git(repo, "config", "core.hooksPath", hooks.path); try put("repo/.git/info/attributes", "* filter=x\n")
    let sane = (try? git(repo, "status")) == 0 && fm.fileExists(atPath: ran.path); try? fm.removeItem(at: ran)

    let box = Box()
    let r = await LeakScanner.scan(folder: root, entries: entries, ignoring: dir.appendingPathComponent("mykeys")) { box.add($0) }
    let base = root.path + "/"
    let got = Set(r.leaks.map { "\($0.file.path.replacingOccurrences(of: base, with: "").precomposedStringWithCanonicalMapping):\($0.line):\($0.keyName):\($0.trackedByGit)" })
    let want: Set<String> = ["repo/tracked.txt:3:ONE:true", "repo/tracked.txt:5:TWO:true", "repo/sub/ünï.txt:1:ONE:true", "repo/.env:1:ONE:false", "repo/.env:2:TWO:false",
                             ".claude/settings.json:2:ONE:false", "edge.log:1:ONE:false", "secrets/keys copy.env:1:ONE:false"]
    check(got == want, "finds each copy once, with line and git state")
    if got != want { print("     extra:", got.subtracting(want).sorted(), "missing:", want.subtracting(got).sorted()) }
    check(r.skipped == 2 && !r.cancelled && !r.truncated && r.filesChecked == 8, "counts checked and skipped files (\(r.filesChecked), \(r.skipped))")
    check(sane && !fm.fileExists(atPath: ran.path), "a hostile repository can't run anything")
    check(!"\(r)\(box.all)".contains(key) && box.all.last?.filesChecked == r.filesChecked, "report and progress never hold a key")

    check(!r.gitUnchecked, "git could be asked about everything")
    let hang = dir.appendingPathComponent("hang")
    for n in ["a"] {       // settings that make git wait forever
        let h = hang.appendingPathComponent(n); try fm.createDirectory(at: h, withIntermediateDirectories: true)
        try git(h, "init", "-q"); try Data(key.utf8).write(to: h.appendingPathComponent("x")); mkfifo(h.appendingPathComponent("p").path, 0o600); try git(h, "config", "include.path", "../p")
    }
    let slow = Date(), stuck = await LeakScanner.scan(folder: hang, entries: entries, ignoring: dir) { _ in }
    check(stuck.leaks.count == 1 && stuck.gitUnchecked && Date().timeIntervalSince(slow) < 6, "repositories that hang git are given up on and said so")

    let library = await LeakScanner.scan(folder: root.appendingPathComponent("Library"), entries: entries, ignoring: dir) { _ in }
    check(library.leaks.count == 1, "a heavy folder is scanned when it's the one chosen")
    let none = await LeakScanner.scan(folder: root, entries: [entries[2]], ignoring: dir) { _ in }
    check(none.leaks.isEmpty && none.filesChecked == 0, "short values are never searched for")
    let missing = await LeakScanner.scan(folder: dir.appendingPathComponent("nope"), entries: entries, ignoring: dir) { _ in }
    check(missing == ScanReport(), "missing folder")
    try put("flood.log", String(repeating: key + "\n", count: 1000))
    let flood = await LeakScanner.scan(folder: root, entries: entries, ignoring: dir) { _ in }
    check(flood.leaks.filter { $0.file.lastPathComponent == "flood.log" }.count == LeakScanner.maxPerFile, "one noisy file can't fill the list")

    let many = dir.appendingPathComponent("many")
    for d in 0..<40 {
        let sub = many.appendingPathComponent("d\(d)"); try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        for f in 0..<100 { fm.createFile(atPath: sub.appendingPathComponent("f\(f)").path, contents: Data("\(key)\n".utf8)) }
    }
    let capped = await LeakScanner.scan(folder: many, entries: entries, ignoring: dir) { _ in }
    check(capped.leaks.count == LeakScanner.maxLeaks && capped.truncated, "the list is capped")
    let clean = [KeyEntry(name: "X", value: fake("nowhere-", 40))], box2 = Box(), start = Date()
    let whole = await LeakScanner.scan(folder: many, entries: clean, ignoring: dir) { box2.add($0) }
    let took = Date().timeIntervalSince(start)
    check(whole.filesChecked == 4000 && box2.all.count <= Int(took * 10) + 3, "4,000 files in \(String(format: "%.2f", took)) s with \(box2.all.count) progress updates")
    let job = Task { await LeakScanner.scan(folder: many, entries: clean, ignoring: dir) { _ in } }
    try await Task.sleep(for: .milliseconds(5)); job.cancel(); let asked = Date()
    let half = await job.value
    check(half.cancelled && half.filesChecked < 4000 && Date().timeIntervalSince(asked) < 0.2, "stops promptly when cancelled (\(half.filesChecked) files)")
    let early = Task { () -> ScanReport in withUnsafeCurrentTask { $0?.cancel() }; return await LeakScanner.scan(folder: many, entries: clean, ignoring: dir) { _ in } }
    let none2 = await early.value; check(none2.cancelled && none2.filesChecked == 0, "never starts when already cancelled")
}
