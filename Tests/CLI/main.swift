import CryptoKit
import Foundation

// The `keydeck` command with made-up files, a pretend chip and a pretend person. For tests only; never part of the app.
Watcher.runIfAsked()
let env = ProcessInfo.processInfo.environment, dir = URL(fileURLWithPath: env["KT_DIR"]!)
let chip = SoftChip(); chip.answer = SoftChip.Answer(rawValue: env["KT_PERSON"] ?? "yes")!
struct Telling: ChipKeys {      // notes what the prompt said
    func mac(_ id: UUID) -> Data { chip.mac(id) }
    func make() throws -> (blob: Data, publicKey: P256.KeyAgreement.PublicKey) { try chip.make() }
    func agree(_ b: Data, with o: P256.KeyAgreement.PublicKey, reason: String, stop: PromptStop) throws -> SharedSecret { tell(reason); return try chip.agree(b, with: o, reason: reason, stop: stop) }
}
let patience = Double(env["KT_PATIENCE"] ?? "20")!
func tell(_ s: String) { defer { if let w = env["KT_WAIT"].flatMap(Double.init) { usleep(UInt32(w * 1e6)) } }; try! s.write(to: dir.appendingPathComponent("reason-\(env["KT_ID"] ?? "")"), atomically: true, encoding: .utf8) }
Hardening.start()
Command(world: World(vault: dir.appendingPathComponent("app/vault.keydeck"), plain: KeyFile(url: dir.appendingPathComponent("s/keys.env"), notesURL: nil),
                     memory: VaultMemory(url: dir.appendingPathComponent("prefs/seen.json")), chip: PatientChip(Telling(), prompt: patience, quick: 1, grace: 0.5), ask: { reason, stop in
    tell(reason)
    switch chip.answer { case .yes: return; case .never: while !stop.isStopped { usleep(5000) }; throw VaultError.cancelled; case .nobody: throw VaultError.nobody; default: throw VaultError.cancelled }
}, isHere: { env["KT_AWAY"] == nil }, prompts: PromptLog(url: dir.appendingPathComponent("app/prompts\(env["KT_PROMPTS"] ?? "").json")), patience: patience, notice: { reason in
    let f = dir.appendingPathComponent("notice-\(env["KT_ID"] ?? "")")
    try! "shown \(reason)".write(to: f, atomically: true, encoding: .utf8)
    return { try! "gone".write(to: f, atomically: true, encoding: .utf8) }
})).run(Array(CommandLine.arguments.dropFirst()))
