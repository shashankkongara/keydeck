import CryptoKit
import Foundation

// The real security chip. Never part of a normal test run: ./build.sh chip
// Only keys the chip just made itself, unaltered, with prompts switched off, and the whole program gives up after 5 seconds.
// Sending the chip a damaged or foreign key can hang the Mac's chip service until a restart, so nothing here ever does.
alarm(5)
signal(SIGALRM) { _ in _ = write(2, "The chip didn't answer within 5 seconds. Restart the Mac before trying again.\n", 78); _exit(1) }
var fails = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   \(what)" : "FAIL \(what)"); if !ok { fails += 1 } }
let chip = PatientChip(MacChip(quiet: true), prompt: 3, quick: 3, grace: 0.5), code = RecoveryCode(), text = Data("A_KEY='made-up'\n".utf8)
do {
    let (file, session) = try VaultFile.create(text, chip, code), f = try VaultFile(file)
    print("     the chip's blob has \(f.header.chip.blob!.count) bytes")
    check((try? f.checkStructure()) != nil && chip.mac(f.header.id) == f.header.chip.mac && chip.mac(UUID()) != f.header.chip.mac, "a vault made here is whole and names this Mac")
    do { _ = try f.open(chip, noted: [f.header.chip.digest], reason: "test", stop: PromptStop()); check(false, "the chip refuses its key without a person") }
    catch { check((error as? VaultError)?.kind == .nobody, "the chip refuses its key without a person") }
    check(try f.open(code).text == text && session.read(file) == text, "the code still opens it")
} catch { check(false, "stopped: \(error.localizedDescription)") }
print(fails == 0 ? "CHIP TESTS PASSED" : "\(fails) FAILED"); exit(fails == 0 ? 0 : 1)
