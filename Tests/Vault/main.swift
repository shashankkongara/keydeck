import AppKit

// Tests for the vault and the command. Made-up keys and a pretend chip. Run one part, or all: vaulttests [format|files|deck|filter|cli]
setvbuf(stdout, nil, _IOLBF, 0)
var fails = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   \(what)" : "FAIL \(what)"); if !ok { fails += 1 } }
let arguments = Array(CommandLine.arguments.dropFirst()), part = arguments.first ?? "all"
let began = Date()

Task { @MainActor in
    do {
        switch part {
        case "fixture": printFixture()
        case "crash": await crash(arguments)
        default:
            for (name, run) in [("format", formatTests), ("filter", filterTests), ("filter", noticeTests), ("cli", commandTests)] as [(String, () throws -> Void)] where part == name || part == "all" { try run() }
            if part == "files" || part == "all" { try await fileTests() }
            if part == "deck" || part == "all" { try await deckTests() }
        }
    } catch { check(false, "stopped by an error: \(error)") }
    print(fails == 0 ? "PASSED \(part) in \(String(format: "%.1f", Date().timeIntervalSince(began))) s" : "\(fails) FAILED in \(part)")
    exit(fails == 0 ? 0 : 1)
}
RunLoop.main.run()

func printFixture() {
    let code = RecoveryCode(), f = try! VaultFile.create(Data(sample.utf8), SoftChip(), code).file
    print("let fixtureCode = \"\(code.grouped)\"\nlet fixture = \"\(f.base64EncodedString())\"")
}
