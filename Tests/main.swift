import Foundation
if let i = CommandLine.arguments.firstIndex(of: "fuzz") {     // tests fuzz 20000
    try runLongFuzz(CommandLine.arguments.dropFirst(i + 1).first.flatMap { Int($0) } ?? 20_000)
    print(fails == 0 ? "ALL PASSED" : "\(fails) FAILED"); exit(fails == 0 ? 0 : 1)
}
let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("kd-\(UUID().uuidString)")
let f = dir.appendingPathComponent("s/keys.env"), n = dir.appendingPathComponent("notes.md")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
try "# Notes\n- Available names: `OLD`\n- keep me\n".write(to: n, atomically: true, encoding: .utf8)
let k = KeyFile(url: f, notesURL: n)
func text() -> String { (try? String(contentsOf: f, encoding: .utf8)) ?? "" }
func throwsError(_ b: () throws -> Void) -> Bool { do { try b(); return false } catch { return true } }

check(try k.load().isEmpty, "missing file loads as empty")
try k.set(name: "A_KEY", value: "  fake-1\n")
check(text() == "A_KEY='fake-1'\n", "creates file and trims pasted whitespace")
let mode = { (p: String) in (try! FileManager.default.attributesOfItem(atPath: p)[.posixPermissions] as! NSNumber).intValue }
check(mode(f.path) == 0o600 && mode(f.deletingLastPathComponent().path) == 0o700, "file and folder are private")

let original = "\n# my comment\nexport B=\"two words\"\nC=plain # note\nweird line\nA_KEY='x=y=='\n\nD='1'\nD='2'\n"
try original.write(to: f, atomically: true, encoding: .utf8)
let e = try k.load()
check(e.map(\.name) == ["B","C","A_KEY","D"], "reads every style in order")
check(e.map(\.value) == ["two words","plain","x=y==","2"], "reads values, last duplicate wins")
try k.set(name: "A_KEY", value: "new")
check(text() == original.replacingOccurrences(of: "x=y==", with: "new"), "edit changes only that line")
check(mode(f.path) == 0o600, "edit restores private permissions")
try k.delete(name: "D")
check(!text().contains("D=") && text().contains("weird line") && text().contains("# my comment"), "delete removes only that key")
let before = text()
check(throwsError { try k.set(name: "A_KEY", value: "a'b") }, "rejects quotes")
check(throwsError { try k.set(name: "A_KEY", value: "a\nb") }, "rejects line breaks")
check(throwsError { try k.set(name: "1BAD", value: "a") }, "rejects bad names")
check(throwsError { try k.set(name: "A_KEY", value: "  ") }, "rejects empty")
check(text() == before, "rejected edits leave the file alone")
let notes = try String(contentsOf: n, encoding: .utf8)
check(notes == "# Notes\n- Available names: `B`, `C`, `A_KEY`\n- keep me\n", "agent notes list names only")
try Data([0xff, 0xfe, 0x41]).write(to: f)
check(try throwsError { try k.set(name: "Z", value: "1") } && Data(contentsOf: f).count == 3, "unreadable file is never overwritten")
check(try FileManager.default.contentsOfDirectory(atPath: f.deletingLastPathComponent().path) == ["keys.env"], "no temporary files left")
try FileManager.default.removeItem(at: dir)
try await runCoreTests()
try runSafetyTests()
print(fails == 0 ? "ALL PASSED" : "\(fails) FAILED"); exit(fails == 0 ? 0 : 1)
