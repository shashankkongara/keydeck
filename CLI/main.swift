import Foundation
import LocalAuthentication

// The `keydeck` command as it ships: the real files, the real chip and a real person. Nothing can change that from outside.
Watcher.runIfAsked()
Notice.runIfAsked()
Hardening.start()
let paths = RealPaths()
Command(world: World(vault: paths.vault, plain: paths.plain, memory: paths.memory, chip: PatientChip(MacChip()), ask: { reason, stop in
    let c = LAContext(), done = DispatchSemaphore(value: 0)
    stop.whenStopped { c.invalidate() }
    nonisolated(unsafe) var answer: Result<Void, Error> = .failure(VaultError.cancelled)
    c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, e in
        answer = ok ? .success(()) : .failure(e.flatMap(Person.meaning) ?? .cancelled)
        done.signal()
    }
    done.wait()
    try answer.get()
}, isHere: { Person.isHere }, prompts: paths.prompts, notice: Notice.start)).run(Array(CommandLine.arguments.dropFirst()))
