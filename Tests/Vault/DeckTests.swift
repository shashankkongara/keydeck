import AppKit
import CryptoKit

// KeyDeck itself with a vault: every way through the screens, and a lock in the middle of each one.

@MainActor func deckTests() async throws {
    func pause(_ ms: Int = 30) async { try? await Task.sleep(for: .milliseconds(ms)) }
    let values = ["fake-value-one", "fake-value-two"]

    // Setting up
    do {
        let b = try Bench(), d = b.deck()
        check(d.vault == .off && !b.has(b.vault), "starts without a vault")
        check(await d.beginVault() == .failure(.init("KeyDeck is locked.")), "can't be set up while locked")
        await d.open()
        try "A_KEY='older'\n".write(to: b.dir.appendingPathComponent("s/keys.backup.env"), atomically: true, encoding: .utf8)
        try "token = fake-value-two".write(to: b.dir.appendingPathComponent("s/notes.txt"), atomically: true, encoding: .utf8)
        try "nothing here".write(to: b.dir.appendingPathComponent("s/other.txt"), atomically: true, encoding: .utf8)
        let code = try await d.beginVault().get()
        check(d.vault == .settingUp && b.plainText == sample && b.has(b.place.pending) && !b.has(b.vault) && d.showsCode, "a new vault is built next to the plain file, which stays")
        check(await d.finishVault(typedCode: "abc")?.kind == .typo && d.vault == .settingUp, "a typing mistake can be corrected")
        check(await d.finishVault(typedCode: RecoveryCode().grouped)?.kind == .wrongCode && d.vault == .settingUp && b.chip.asked.isEmpty, "another code is refused, before asking for a finger")
        b.chip.answer = .no
        check(await d.finishVault(typedCode: code)?.kind == .cancelled && d.vault == .settingUp && b.plainText == sample, "cancelling Touch ID keeps everything, and the code")
        b.chip.answer = .yes; let asked = b.chip.asked.count
        check(await d.finishVault(typedCode: " " + code.lowercased()) == nil && d.vault == .on && b.chip.asked.count == asked + 1, "the typed code and one Touch ID finish it")
        check(!b.has(b.plain) && !b.has(b.place.pending) && b.readable("fake-value-one") == [], "no plain copy of the file is left")
        check(d.entries.map(\.value) == values && d.isOpen && d.file.url == b.vault && d.vaultFile == b.vault, "the keys are still there")
        check(d.plainCopies.map(\.lastPathComponent) == ["keys.backup.env", "notes.txt"], "other files with these keys are listed")
        check(d.deleteCopies([b.dir.appendingPathComponent("s/other.txt")]) != nil && b.has(b.dir.appendingPathComponent("s/other.txt")), "only listed files can be deleted")
        check(d.deleteCopies([d.plainCopies[0]]) == nil && d.plainCopies.count == 1 && !b.has(b.dir.appendingPathComponent("s/keys.backup.env")), "a chosen copy is deleted")

        // Everyday use
        check(d.save("C_KEY", "fake-value-three") == nil && b.readable("fake-value-three") == [] && !b.has(b.plain), "saving goes to the vault only")
        check(try String(contentsOf: b.notes, encoding: .utf8) == "- Available names: `A_KEY`, `B_KEY`, `ODD`, `C_KEY`\n", "CLAUDE.md lists the names")
        check(d.importAll([ImportCandidate(name: "D_KEY", value: "fake-value-four")]).isEmpty && d.entries.count == 4, "importing works")
        try "see fake-value-four".write(to: b.dir.appendingPathComponent("leak.txt"), atomically: true, encoding: .utf8)
        d.startScan(b.dir); for _ in 0..<100 where d.report == nil { await pause() }
        check(d.report.map { Set($0.leaks.map { "\($0.keyName) \($0.file.lastPathComponent)" }) } == ["D_KEY leak.txt", "B_KEY notes.txt"], "Leak Radar finds copies and leaves the vault out")
        d.delete("D_KEY"); check(d.entries.count == 3 && d.error == nil, "deleting works")
        let before = try VaultFile(Data(contentsOf: b.place.previous)).open(RecoveryCode(typed: code)).text
        let after = try d.works.session!.read(Data(contentsOf: b.vault)); check(before.range(of: Data("fake-value-four".utf8)) == nil && before == after, "and the key isn't in the version before either")
        check(d.save("ODD", "fixed-value") == nil, "a line that can't be read can be replaced")

        // Locking
        let held = d.file, session = d.works.session!
        d.lock()
        check(d.entries.isEmpty && d.vault == .on && !d.isOpen && throwsAny { _ = try held.contents() } && throwsAny { _ = try d.file.contents() } && throwsAny { _ = try session.read(Data(contentsOf: b.vault)) }, "locking drops the data key, also from copies in use")
        check(d.save("X", "y") != nil && !d.importAll([ImportCandidate(name: "X", value: "yy")]).isEmpty && d.deleteCopies([]) != nil && d.plainCopies.isEmpty, "nothing works while locked")
        for (n, e) in [("absorb", await d.absorbPlainFile()), ("turn off", await d.turnOffVault()), ("confirm a code", await d.confirmNewRecoveryCode(typed: code))] { check(e != nil && b.has(b.vault), "can't \(n) while locked") }
        b.chip.answer = .no; await d.open(); check(!d.isOpen && d.refused && d.vault == .on && d.entries.isEmpty, "a refused finger opens nothing")
        b.person = false; b.chip.answer = .yes; await d.open(); check(d.isOpen, "the chip decides, not a yes or no in the app")
        b.done()
    }

    // Results of testing a key against its service (pretended here) belong to the value, wherever it's kept
    do {
        let b = try Bench(nil, "OPENAI_API_KEY='sk-fake-0123456789abcdefghij'\n"), d = b.deck(); await d.open(); await d.test(d.entries[0])
        let tested = d.info["OPENAI_API_KEY"]?.lastTest, code = try await d.beginVault().get()
        check(await d.finishVault(typedCode: code) == nil && tested != nil && d.info["OPENAI_API_KEY"]?.lastTest == tested, "test results stay when the keys move")
        let again = try await d.newRecoveryCode().get(); check(await d.confirmNewRecoveryCode(typed: again) == nil && d.info["OPENAI_API_KEY"]?.lastTest == tested, "and with a new code")
        try b.place.file(d.works.session!).set(name: "OPENAI_API_KEY", value: "changed-elsewhere"); d.reload()
        check(d.info["OPENAI_API_KEY"]?.lastTest == nil && d.error == nil, "a value changed elsewhere loses its old result")
        b.done()
    }

    // Locking in the middle of every step
    do {
        let b = try Bench(), d = b.deck(); await d.open(); b.chip.slow = true
        let begin = Task { await d.beginVault() }; await b.chip.reached(); d.lock(); b.chip.go()
        check(await begin.value == .failure(.cancelled) && d.vault == .off && !b.has(b.place.pending) && b.plainText == sample, "locked while the vault is being made: nothing is left of it")
        b.chip.slow = false; await d.open(); let code = try await d.beginVault().get(); b.chip.slow = true
        let finish = Task { await d.finishVault(typedCode: code) }; await b.chip.reached(); d.lock(); b.chip.go()
        check(await finish.value == .cancelled && d.vault == .off && b.plainText == sample && !b.has(b.vault) && !b.has(b.place.pending), "locked while proving it: the plain file is still the one in use")
        b.chip.slow = false; await d.open()
        check(d.isOpen && d.error == nil && d.note?.contains("won't work") == true, "and KeyDeck says the code is void"); d.note = nil
        check(await d.finishVault(typedCode: code) != nil && d.vault == .off, "that code finishes nothing")
        let second = try await d.beginVault().get(); d.lock(); check(d.vault == .off && !b.has(b.place.pending), "locked while the code is on screen"); await d.open(); d.note = nil
        check(await d.recover(code: second) == nil && !b.has(b.vault) && d.vault == .off, "and it recovers nothing")
        let third = try await d.beginVault().get(); d.cancelVault(); check(d.vault == .off && !b.has(b.place.pending) && b.plainText == sample, "cancelling undoes it")
        _ = try await d.beginVault().get(); try Data("NEW='k'\n".utf8).write(to: b.plain); let fourth = try await d.beginVault().get()
        check(await d.finishVault(typedCode: third)?.kind == .wrongCode, "starting again makes an earlier code useless")
        try Data("NEW='changed'\n".utf8).write(to: b.plain)
        check(await d.finishVault(typedCode: fourth)?.kind == .changed && d.vault == .off && b.plainText == "NEW='changed'\n" && !b.has(b.vault), "a plain file that changed meanwhile stays, and it's off")
        let fifth = try await d.beginVault().get(); try Second.forge(Data(b.plainText!.utf8), chipPublic: P256.KeyAgreement.PrivateKey().publicKey.x963Representation, blob: Data(), recoveryPublic: P256.KeyAgreement.PrivateKey().publicKey.x963Representation, id: UUID()).write(to: b.place.pending)
        check(await d.finishVault(typedCode: fifth) != nil && d.vault == .off && b.has(b.plain) && !b.has(b.vault), "a vault swapped before it was finished is never used")
        try Data(sample.utf8).write(to: b.plain); d.lock(); await d.open()
        let sixth = try await d.beginVault().get(); check(await d.finishVault(typedCode: sixth) == nil, "and setting up still works afterwards")

        d.lock(); b.chip.slow = true
        let open = Task { await d.open() }; await b.chip.reached(); d.lock(); b.chip.go(); await open.value
        check(!d.isOpen && d.works.session == nil && d.entries.isEmpty, "locked while opening: an answer from before doesn't count")
        b.chip.slow = false; await d.open(); b.chip.slow = true
        let was = try Data(contentsOf: b.vault), fresh = try await d.newRecoveryCode().get()
        let confirm = Task { await d.confirmNewRecoveryCode(typed: fresh) }; await b.chip.reached(); d.lock(); b.chip.go()
        check(await confirm.value == .cancelled && (try? Data(contentsOf: b.vault)) == was && !d.showsCode, "locked while a new code is confirmed: the old one stays")
        b.chip.slow = false; await d.open(); check(await d.confirmNewRecoveryCode(typed: fresh) != nil, "and the new one is forgotten"); b.chip.slow = true
        let off = Task { await d.turnOffVault() }; await b.chip.reached(); d.lock(); b.chip.go()
        check(await off.value == .cancelled && !b.has(b.plain) && d.vault == .on, "locked while turning it off: it stays on"); b.chip.slow = false
        let recover = Task { await d.recover(code: sixth) }; await Task.yield(); d.lock(); let e = await recover.value
        check(e == .cancelled && !d.isOpen && d.works.session == nil, "locked while the recovery code is checked: it stays locked")
        await d.open(); check(d.isOpen && d.entries.map(\.value) == values, "and Touch ID still opens it")
        b.done()
    }

    // The recovery code
    do {
        let b = try Bench(), (d, code) = try await b.on(); d.lock()
        b.chip.here = Data("another Mac".utf8); let quiet = b.chip.asked.count; await d.open()
        check(!d.isOpen && d.vaultTrouble == .needsCode && d.vault != .on && b.chip.asked.count == quiet && d.lockReason == VaultError.otherChip.message && d.previousCopy == nil, "another Mac asks for the code, without asking its chip")
        check(await d.recover(code: "nope")?.kind == .typo && d.vaultTrouble == .needsCode, "a typo changes nothing")
        check(await d.recover(code: RecoveryCode().grouped)?.kind == .wrongCode && !d.isOpen, "a wrong code changes nothing")
        let old = try VaultFile(Data(contentsOf: b.vault)).header.chip
        check(await d.recover(code: code) == nil && d.isOpen && d.vault == .on && d.vaultTrouble == nil && d.entries.map(\.value) == values, "the right one opens it")
        check(try VaultFile(Data(contentsOf: b.vault)).header.chip != old, "with a new key in this chip")
        check(d.note?.contains("Touch ID opens your vault on this Mac again") == true, "and says so"); d.note = nil
        d.lock(); await d.open(); check(d.isOpen && d.error == nil && d.note == nil, "which Touch ID uses from then on")

        let copy = try Data(contentsOf: b.vault), new = try await d.newRecoveryCode().get(), asked = b.chip.asked.count
        check(try VaultFile(Data(contentsOf: b.vault)).open(RecoveryCode(typed: code)).text.count > 0 && b.chip.asked.count == asked, "a new code changes nothing until it's confirmed")
        check(await d.confirmNewRecoveryCode(typed: code)?.kind == .wrongCode, "the old code doesn't confirm it")
        b.chip.answer = .no; check(await d.confirmNewRecoveryCode(typed: new)?.kind == .cancelled && (try? Data(contentsOf: b.vault)) == copy, "nor does the code without a finger"); b.chip.answer = .yes
        d.dropNewRecoveryCode(); check(await d.confirmNewRecoveryCode(typed: new) != nil, "a dropped code is gone")
        let last = try await d.newRecoveryCode().get(), key = d.works.session!
        check(await d.confirmNewRecoveryCode(typed: last) == nil && d.entries.map(\.value) == values && d.save("E", "value-e") == nil, "the confirmed code takes over, and saving goes on")
        let now = try VaultFile(Data(contentsOf: b.vault))
        check(kind { _ = try now.open(RecoveryCode(typed: code)) } == .wrongCode && (try? now.open(RecoveryCode(typed: last))) != nil, "only the new code opens it")
        let leaked = try VaultFile(copy).open(RecoveryCode(typed: code)).session
        check(throwsAny { _ = try leaked.read(Data(contentsOf: b.vault)) } && throwsAny { _ = try key.read(Data(contentsOf: b.vault)) }, "an old copy and the old code don't open what was saved since")

        // An older copy of the same vault, and one from before the new code
        let before = try Data(contentsOf: b.vault); _ = d.save("F", "value-f"); try before.write(to: b.vault); d.lock(); await d.open()
        check(d.isOpen && d.error == nil && d.note?.contains("older copy") == true, "an older copy opens with a warning"); d.note = nil
        d.lock(); await d.open(); check(d.note == nil, "said once")
        _ = d.save("G", "value-g"); let g = try Data(contentsOf: b.vault); _ = d.save("H", "value-h"); try g.write(to: b.vault); d.reload()
        check(d.note?.contains("older copy") == true, "also when it's put back while KeyDeck is open"); d.note = nil
        // From before the new code
        try copy.write(to: b.vault); d.reload()
        check(!d.isOpen && d.vault == .on && d.entries.isEmpty, "one from before the new code locks KeyDeck")
        check(d.save("X", "zzzzzz") != nil && (try? Data(contentsOf: b.vault)) == copy, "and nothing is saved to it unseen")
        let e = await d.recover(code: last)
        check(e?.kind == .olderCode && e?.message.contains("when this copy was made") == true && !d.isOpen, "the present code doesn't open it, and KeyDeck says which one does")
        await d.open(); check(d.isOpen && d.codeIsOlder && d.note?.contains("before your newest recovery code") == true && d.entries.map(\.value) == values, "Touch ID opens it, with a note"); d.note = nil
        check(b.keptFiles.count == 1, "the newer version from before isn't deleted")
        // Nothing new goes in while someone else may have the code
        let still = try Data(contentsOf: b.vault), says = VaultError.needsNewCode.message
        check(d.note == nil && !d.saveNeedsNewCode && d.save("NEW", "value-new") == says && d.saveNeedsNewCode && d.save("A_KEY", "value-new") == says, "adding and replacing wait for a new code"); d.saveNeedsNewCode = false
        check(d.importAll([ImportCandidate(name: "I1", value: "value-1"), ImportCandidate(name: "I2", value: "value-2")]) == [says] && d.saveNeedsNewCode, "an import as a whole"); d.saveNeedsNewCode = false
        try "P1='value-p'\n".write(to: b.plain, atomically: true, encoding: .utf8); d.reload(); check(await d.absorbPlainFile() == .needsNewCode && d.saveNeedsNewCode && b.has(b.plain) && (try? Data(contentsOf: b.vault)) == still, "and a plain file, with nothing changed"); _ = d.deleteCopies([b.plain])
        d.error = nil; d.setLabel("A_KEY", "Mine"); check(d.title("A_KEY") == "Mine" && d.error == nil, "a label can still be changed"); d.setLabel("A_KEY", "")
        d.acceptOlderCode(); check(!d.saveNeedsNewCode && d.codeIsOlder && d.save("NEW", "value-new") == nil && d.importAll([ImportCandidate(name: "I1", value: "value-1")]).isEmpty, "until the person accepts it"); d.delete("NEW"); d.delete("I1")
        d.lock(); await d.open(); d.note = nil; check(d.codeIsOlder && d.save("NEW", "value-new") == says, "for this session only"); d.delete("B_KEY"); check(d.entries.map(\.name) == ["A_KEY"], "deleting is always possible"); d.acceptOlderCode(); _ = d.save("B_KEY", values[1])
        check(d.keptVaults.map(\.lastPathComponent) == b.keptFiles && !d.keptVaults.isEmpty, "vaults that were set aside are listed")
        d.lock(); check(await d.recover(code: code) == nil && d.isOpen && d.codeIsOlder, "the code from back then opens it too")
        let next = try await d.newRecoveryCode().get(); check(await d.confirmNewRecoveryCode(typed: next) == nil && !d.codeIsOlder, "a new code settles it"); d.note = nil
        check(d.save("AFTER", "value-after") == nil && !d.saveNeedsNewCode, "and saving works again"); d.delete("AFTER")
        d.lock(); await d.open(); check(d.isOpen && d.note == nil && !d.codeIsOlder, "for good"); d.lock()
        check(await d.recover(code: next) == nil && d.isOpen, "and it opens the vault")
        check(try VaultMemory(url: b.seen).load().count == 3, "earlier states stay in the note")
        for _ in 0..<10 { let c = try await d.newRecoveryCode().get(); if await d.confirmNewRecoveryCode(typed: c) != nil { check(false, "many new codes") } }
        check(try VaultMemory(url: b.seen).load().count == VaultMemory.most, "but not without end")
        b.done()
    }

    // Vaults made by someone else
    do {
        let b = try Bench(), (d, code) = try await b.on(); d.lock()
        let mine = try Data(contentsOf: b.vault), h = try VaultFile(mine).header, theirs = P256.KeyAgreement.PrivateKey()
        func forged(id: UUID? = nil, recovery: Data? = nil) -> Data { Second.forge(Data("A_KEY='planted-value'\n".utf8), chipPublic: h.chip.publicKey, blob: h.chip.blob!, recoveryPublic: recovery ?? h.recovery.publicKey, id: id ?? h.id, saves: 99) }
        try forged().write(to: b.vault)
        check((try? VaultFile(forged()).open(RecoveryCode(typed: code))) != nil && (try? VaultFile(forged()).open(b.chip, noted: nil, reason: "", stop: PromptStop())) != nil, "(anyone can make a vault that this person's code and finger open)")
        let n = b.chip.asked.count
        await d.open(); check(!d.isOpen && d.entries.isEmpty && b.chip.asked.count == n, "but KeyDeck doesn't ask the chip about a part it didn't make")
        check(await d.recover(code: code) == .forged && !d.isOpen && d.vaultTrouble == .swapped && d.vault == .trouble(VaultError.forged.message) && d.lockReason != nil, "and sees it isn't its own, even with the right code")
        check(d.previousCopy != nil, "and offers the version before")
        // Even with the right chip part in the note, the data key gives it away.
        var known = try VaultMemory(url: b.seen).load(); known[0].chips = [try VaultFile(Data(contentsOf: b.vault)).header.chip.digest]; let note = try Data(contentsOf: b.seen); try VaultMemory(url: b.seen).save(known)
        await d.open(); check(!d.isOpen && d.vault == .trouble(VaultError.forged.message) && b.chip.asked.count == n + 1, "the same when only the data key is different"); try note.write(to: b.seen)
        for (n, f) in [("another recovery key", forged(recovery: theirs.publicKey.x963Representation)), ("another id", forged(id: UUID()))] {
            try f.write(to: b.vault); let asked = b.chip.asked.count; await d.open()
            check(!d.isOpen && d.vaultTrouble == .swapped && b.chip.asked.count == asked && d.lockReason != nil, "\(n) is noticed before asking")
            check(await d.recover(code: code)?.kind == .wrongCode, "and the person's code doesn't open it")
        }
        try mine.write(to: b.vault); let again = b.deck(); await again.open(); check(again.isOpen && again.vault == .on && again.error == nil && again.note == nil && again.lockReason == nil, "the real one put back works at once"); again.lock()
        await d.open(); check(d.isOpen && d.vaultTrouble == nil, "also without a restart"); d.lock()
        try Data("[]".utf8).write(to: b.seen); let odd = b.deck(); check(odd.vaultTrouble == .swapped, "a damaged note counts as a stranger's vault")
        check(await odd.recover(code: code) == nil && odd.isOpen, "until the code is given"); odd.lock()
        try FileManager.default.removeItem(at: b.seen); let new = b.deck(); await new.open()
        check(new.isOpen && new.note?.contains("first time") == true && b.has(b.seen), "without a note it opens, and says so")
        for (n, bytes) in [("cut short", mine.prefix(400)), ("empty", Data()), ("plain text", Data(sample.utf8))] {
            new.lock(); try bytes.write(to: b.vault); await new.open()
            check(!new.isOpen && new.vaultTrouble == .damaged && (try? Data(contentsOf: b.vault)) == bytes, "a vault that is \(n) is refused and left alone")
            check(await new.recover(code: code)?.kind == .damaged && (try? Data(contentsOf: b.vault)) == bytes, "by the code too")
        }
        var next = mine; next[13] = 2; try next.write(to: b.vault); await new.open(); check(new.vault == .trouble(VaultError.newer.message), "a newer one says to update KeyDeck")
        b.done()
    }

    // Gone, moved and turned off
    do {
        let b = try Bench(), (d, code) = try await b.on(); let keep = try Data(contentsOf: b.vault)
        try FileManager.default.removeItem(at: b.vault)
        check(d.save("X", "zzzzzz") != nil && !b.has(b.plain) && !d.isOpen && d.vaultIsMissing && d.vaultTrouble == .damaged, "when the vault disappears, saving stops and no plain file is made")
        await d.open(); check(!d.isOpen, "and Touch ID opens nothing")
        check(await d.recover(code: code)?.kind == .missing, "nor does the code")
        b.person = false; check(await d.turnOffVault() == .cancelled && d.vaultIsMissing, "starting without it needs the person"); b.person = true
        try keep.write(to: b.vault); await d.open(); check(d.isOpen, "putting it back is enough")
        try FileManager.default.removeItem(at: b.vault); d.reload(); check(await d.turnOffVault() == nil && d.vault == .off && d.isOpen && d.entries.isEmpty && !b.has(b.seen), "or starting without it")
        check(d.save("X", "zzzzzz") == nil && b.plainText == "X='zzzzzz'\n", "in a plain file again")
        b.done()

        let c = try Bench(), (e, _) = try await c.on(); _ = e.save("N", "value-n")
        c.chip.answer = .no; check(await e.turnOffVault()?.kind == .cancelled && e.vault == .on && !c.has(c.plain), "turning it off needs the person"); c.chip.answer = .yes
        try "Z='1'\n".write(to: c.plain, atomically: true, encoding: .utf8); check(await e.turnOffVault() != nil && c.plainText == "Z='1'\n" && e.vault == .on, "it never writes over a plain file"); try FileManager.default.removeItem(at: c.plain)
        check(await e.turnOffVault() == nil && e.vault == .off && c.plainText == sample + "N='value-n'\n" && !c.has(c.vault) && !c.has(c.seen) && e.entries.count == 3 && e.isOpen, "turning it off writes the plain file back, exactly")
        check((try FileManager.default.attributesOfItem(atPath: c.plain.path)[.posixPermissions] as! Int) == 0o600, "privately")
        let again = try await e.beginVault().get(); check(await e.finishVault(typedCode: again) == nil, "and it can be turned on again")

        // Two KeyDecks
        e.lock(); let two = c.deck(); await two.open(); check(await two.turnOffVault() == nil, "one turns it off")
        await e.open(); check(e.vault == .off && e.isOpen, "the other follows"); let third = try await two.beginVault().get(); check(await two.finishVault(typedCode: third) == nil, "one turns it on")
        check(e.save("Q", "zzzzzz") != nil && !c.has(c.plain) && !e.isOpen && e.vault == .on, "the other locks instead of making a plain file")
        c.done()

        let n = try Bench(nil, nil), f = n.deck(); await f.open(); let first = try await f.beginVault().get()
        check(await f.finishVault(typedCode: first) == nil && f.vault == .on && f.entries.isEmpty && f.save("A", "value-a") == nil && !n.has(n.plain), "a vault can be made before there are any keys")
        n.done()
        let l = try Bench(); let real = l.dir.appendingPathComponent("dot.env"); try FileManager.default.moveItem(at: l.plain, to: real); try FileManager.default.createSymbolicLink(at: l.plain, withDestinationURL: real)
        link(real.path, l.dir.appendingPathComponent("twin").path)
        let (m, _) = try await l.on(); check(!l.has(real) && m.note?.contains("hard link") == true && l.readable() == ["twin"], "a linked file goes at its real place, and a second name on the disk is mentioned")
        l.done()
    }

    // A plain file that appears while the vault is on
    do {
        let b = try Bench(), (d, _) = try await b.on()
        func put(_ s: String) throws { try s.write(to: b.plain, atomically: true, encoding: .utf8); d.reload() }
        try put("NEW_ONE='fresh-value'\nA_KEY='fake-value-one'\n")
        check(d.plainFile == b.plain && d.plainFileClashes.isEmpty && !d.entries.contains { $0.name == "NEW_ONE" }, "it's noticed, and nothing is merged by itself")
        check(await d.absorbPlainFile() == nil && !b.has(b.plain) && d.plainFile == nil && d.entries.contains { $0.value == "fresh-value" }, "its keys move in and it's deleted")
        try put("A_KEY='different-1'\nB_KEY='different-2'\nMORE='value-more'\n")
        check(Set(d.plainFileClashes) == ["A_KEY", "B_KEY"], "different values are listed by name")
        let e = await d.absorbPlainFile(); check(e?.message.contains("A_KEY, B_KEY") == true && b.has(b.plain) && d.entries.first { $0.name == "A_KEY" }?.value == "fake-value-one" && d.entries.contains { $0.name == "MORE" }, "without a choice they stay as they are, and so does the file")
        check(await d.absorbPlainFile(replacing: ["A_KEY"])?.message.contains("B_KEY") == true && b.has(b.plain) && d.entries.first { $0.name == "A_KEY" }?.value == "different-1", "one choice isn't enough for two")
        check(await d.absorbPlainFile(replacing: ["B_KEY"], keepingVault: ["B_KEY"]) != nil && b.has(b.plain), "choosing both is no choice")
        check(await d.absorbPlainFile(keepingVault: ["B_KEY"]) == nil && !b.has(b.plain) && d.entries.first { $0.name == "B_KEY" }?.value == "fake-value-two", "keeping the vault's value lets the file go")
        try put("OTHER='value-other'\nWEIRD=a b\n")
        check(d.plainFileUnread == [2], "lines it can't account for are given as numbers")
        let odd = await d.absorbPlainFile(); check(odd?.message.hasPrefix("Line 2 of the plain file") == true && odd?.message.contains("WEIRD") == false && b.has(b.plain) && d.entries.contains { $0.name == "OTHER" }, "a line that can't be read keeps the file")
        let doubtful = ["STRIPE-KEY=abcdef", "api.key=abcdef", "1PASS_TOKEN=abcdef", "NAME: some-value", "if true; then\n  INSIDE='abcdef'\nfi", "declare -x DECLARED='abcdef'", "BEGIN=-----BEGIN PRIVATE KEY-----\nabcdefabcdef\n-----END PRIVATE KEY-----",
                        "user@example.com password", "# OLD_KEY=abcdef", "#export OLD='abcdef'", "# token: abcdef123", "# sk-proj-abcdefghijklmnop0123456789", "SAME='x' # was SAME='abcdef'", "TWICE='first'\nTWICE='second'", "JOINED='a'; ALSO='b'", "MULTI='two\nlines'", "unset NAME", "abcdef0123456789abcdef", "CMD=$(cat key)"]
        for line in doubtful {
            try put("# fine\n\nOTHER='value-other'\n\(line)\n"); let e = await d.absorbPlainFile()
            check(e != nil && b.has(b.plain) && d.plainFileUnread.first.map { $0 >= 4 } == true && !(e?.message.contains("abcdef") ?? true), "kept, by line number only: \(line.prefix(28).debugDescription) \(d.plainFileUnread)")
        }
        try put("# My keys\n#\n   # See https://example.com/docs/keys and ~/notes\n\nexport OTHER=\"value-other\"   # the main one\nEMPTY=\n\n"); check(d.plainFileUnread.isEmpty, "ordinary comments, blank lines and empty names are fine")
        check(await d.absorbPlainFile() == nil && !b.has(b.plain), "and don't keep the file")
        try put("X-KEY=1\n"); check(d.deleteCopies([b.plain]) == nil && !b.has(b.plain) && d.plainFileUnread.isEmpty, "the person can still delete it on purpose")
        try put("ODD='value-odd'\n"); check(d.plainFileClashes == ["ODD"], "so does one that the vault has but can't read")
        try put("A_KEY='seen'\n"); try "A_KEY='swapped-in'\n".write(to: b.plain, atomically: true, encoding: .utf8)
        check(await d.absorbPlainFile(replacing: ["A_KEY"])?.kind == .changed && d.entries.first { $0.name == "A_KEY" }?.value == "different-1", "a file that changed since it was shown has to be looked at again")
        try "A_KEY='swapped-again'\n".write(to: b.plain, atomically: true, encoding: .utf8); check(d.deleteCopies([b.plain]) != nil && b.has(b.plain), "also before it's deleted")
        check(d.deleteCopies([b.plain]) == nil && !b.has(b.plain) && d.plainFile == nil, "then it can be deleted")
        d.lock(); try "A_KEY='x'\n".write(to: b.plain, atomically: true, encoding: .utf8); d.lookForVault(); check(d.plainFile == b.plain && d.plainFileClashes.isEmpty, "while locked it's noticed, without names")
        b.done()
    }

    // The version before the last save
    do {
        let b = try Bench(), (d, code) = try await b.on(); check(b.has(b.place.previous), "a second version is there from the start")
        let mode = try FileManager.default.attributesOfItem(atPath: b.place.previous.path)[.posixPermissions] as! Int
        _ = d.save("ONE", "value-1"); let good = try Data(contentsOf: b.vault); _ = d.save("TWO", "value-2")
        check(mode == 0o600 && (try? Data(contentsOf: b.place.previous)) == good && b.readable() == [] && d.previousCopy == nil, "every save keeps the version it replaces, encrypted and private"); d.lock()
        var bad = try Data(contentsOf: b.vault); let n = bad.count; bad[n - 5] ^= 1; try bad.write(to: b.vault)
        await d.open(); check(!d.isOpen && d.vaultTrouble == .damaged && d.previousCopy.map { abs($0.timeIntervalSinceNow) < 60 } == true && d.lockReason == VaultError.damaged.message, "one changed bit: the version before is offered, with its date")
        check(await d.recover(code: code)?.kind == .damaged, "(the code can't read the damaged one either)")
        b.chip.answer = .no; check(await d.openPreviousCopy()?.kind == .cancelled && !d.isOpen && (try? Data(contentsOf: b.vault)) == bad && d.lockReason == VaultError.damaged.message, "it needs the person"); b.chip.answer = .yes
        check(await d.openPreviousCopy() == nil && d.isOpen && d.vault == .on && d.entries.map(\.name) == ["A_KEY", "B_KEY", "ONE"] && d.previousCopy == nil && d.lockReason == nil && d.note?.contains("before the last change") == true, "and opens"); d.note = nil
        check(b.keptFiles.count == 1 && (try? Data(contentsOf: b.app.appendingPathComponent(b.keptFiles[0]))) == bad, "the damaged file is kept under another name")
        check(d.save("THREE", "value-3") == nil, "and saving goes on"); d.lock(); await d.open(); check(d.isOpen && d.note == nil, "as before"); d.lock()
        // Damage anywhere, also where KeyDeck recognizes the vault
        let whole = try Data(contentsOf: b.vault); var lost: [Int] = []
        for i in stride(from: 0, to: whole.count, by: 97) { var x = whole; x[i] ^= 4; try x.write(to: b.vault); await d.open(); if d.isOpen || d.previousCopy == nil && d.vaultTrouble != .needsCode { lost.append(i) }; if d.isOpen { d.lock() } }
        check(lost.isEmpty && b.chip.strangers == 0, "wherever the damage is, there's a way back, and the chip never sees it \(lost)")
        try FileManager.default.removeItem(at: b.vault); await d.open(); check(d.vaultIsMissing && d.previousCopy != nil, "the same when the file is gone")
        check(await d.openPreviousCopy(code: "x")?.kind == .typo, "with the code"); check(await d.openPreviousCopy(code: code) == nil && d.isOpen, "it opens without Touch ID")
        let new = try await d.newRecoveryCode().get(); _ = await d.confirmNewRecoveryCode(typed: new)
        check(try kind { _ = try VaultFile(Data(contentsOf: b.place.previous)).open(RecoveryCode(typed: code)) } == .wrongCode, "after a new code, the old one opens no version here")
        check(await d.turnOffVault() == nil && !b.has(b.place.previous) && !b.has(b.vault), "and turning the vault off removes it"); b.done()
    }

    // Can't be read right now is something else than damaged
    do {
        let b = try Bench(), (d, code) = try await b.on(); d.lock()
        chmod(b.vault.path, 0); await d.open()
        check(!d.isOpen && d.vaultTrouble == .damaged && d.vaultUnreadNow && d.vault == .trouble(VaultError.unreadable.message) && d.lockReason == VaultError.unreadable.message && !d.vaultIsMissing, "no permission: it says it can't be read now, not that it's damaged")
        check(await d.recover(code: code)?.kind == .unreadable && d.vaultUnreadNow, "the same with the code")
        chmod(b.vault.path, 0o600); await d.open(); check(d.isOpen && !d.vaultUnreadNow && d.vaultTrouble == nil, "checking again is enough"); d.lock()
        chmod(b.app.path, 0); await d.open(); check(!d.isOpen && d.vaultUnreadNow && !d.vaultIsMissing, "a folder that can't be opened isn't a missing vault"); chmod(b.app.path, 0o700)
        chmod(b.dir.appendingPathComponent("prefs").path, 0); await d.open(); check(!d.isOpen && d.vaultUnreadNow, "nor is a note that can't be read a missing note"); chmod(b.dir.appendingPathComponent("prefs").path, 0o700)
        await d.open(); check(d.isOpen && d.note == nil, "and nothing was lost"); chmod(b.vault.path, 0); d.reload(); check(d.isOpen && d.entries.count == 2, "while open, the keys stay"); chmod(b.vault.path, 0o600); d.error = nil; d.lock()
        var bad = try Data(contentsOf: b.vault); bad[bad.count - 3] ^= 1; try bad.write(to: b.vault); await d.open(); check(d.vaultTrouble == .damaged && !d.vaultUnreadNow, "wrong contents are damage"); b.done()
    }

    // Vaults set aside, and how old the last copy is
    do {
        let b = try Bench(), (d, code) = try await b.on(), to = b.dir.appendingPathComponent("c.keydeck")
        check(d.savesSinceCopy == nil && d.lastCopyDate == nil && d.keptVaults.isEmpty, "no copy yet"); _ = d.save("ONE", "value-1"); check(d.savesSinceCopy == nil, "is nil, however much changes")
        check(d.saveVaultCopy(to: to) == nil && d.savesSinceCopy == 0 && d.lastCopyDate.map { abs($0.timeIntervalSinceNow) < 10 } == true, "0 right after one")
        _ = d.save("TWO", "value-2"); d.delete("TWO"); check(d.savesSinceCopy == 2, "every change counts"); d.lock(); await d.open(); check(d.savesSinceCopy == 2 && d.lastCopyDate != nil, "also after locking")
        let new = try await d.newRecoveryCode().get(); _ = await d.confirmNewRecoveryCode(typed: new); check((d.savesSinceCopy ?? 0) >= 3, "a new code is a change too"); check(d.saveVaultCopy(to: to, replacing: true) == nil && d.savesSinceCopy == 0, "until the next copy")
        let old = b.dir.appendingPathComponent("o.keydeck"); _ = d.saveVaultCopy(to: old); _ = d.save("THREE", "value-3"); _ = d.save("FOUR", "value-4"); check(d.useVaultCopy(from: old) == nil && d.keptVaults.count == 1, "putting a copy back sets the vault aside, listed at once"); await d.open(); d.note = nil
        check(d.keptVaults.count == 2 && d.entries.contains { $0.name == "ONE" }, "and the newer version before the last save isn't written over")
        let own = d.keptVaults[0], fake = b.app.appendingPathComponent("vault.kept fake.keydeck"), link = b.app.appendingPathComponent("vault.kept link.keydeck")
        try Data().write(to: fake); try FileManager.default.createSymbolicLink(at: link, withDestinationURL: b.vault)
        check(d.deleteCopies([fake]) != nil && b.has(fake) && d.deleteCopies([b.vault]) != nil && b.has(b.vault) && d.deleteCopies([b.place.previous]) != nil && b.has(b.place.previous), "only what was listed can be deleted, never the vault")
        check(!d.keptVaults.contains(link), "a link isn't listed"); try FileManager.default.removeItem(at: own); try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        check(d.deleteCopies([own]) != nil && b.has(own), "a file that turned into something else is left alone"); try FileManager.default.removeItem(at: own); d.reload()
        check(await d.turnOffVault() == nil && d.vault == .off && !d.keptVaults.isEmpty && d.savesSinceCopy == nil && d.lastCopyDate == nil, "after turning the vault off they're still listed")
        check(d.deleteCopies(d.keptVaults) == nil && d.keptVaults.isEmpty && b.keptFiles == ["vault.kept link.keydeck"], "and can be deleted"); _ = code; b.done()
    }

    // Why it stayed locked, and the code from the ordinary lock screen
    do {
        let b = try Bench(), (d, code) = try await b.on(); d.lock()
        b.chip.answer = .no; await d.open(); check(d.refused && d.lockReason == nil && d.vault == .on, "cancelling needs no explanation")
        b.chip.answer = .nobody; await d.open(); check(d.refused && d.lockReason == VaultError.nobody.message && d.vault == .on, "a Mac that can't ask says why")
        check(await d.recover(code: code) == nil && d.isOpen && d.lockReason == nil, "and the code opens it from there"); d.lock(); d.note = nil; b.chip.answer = .yes
        let made = try VaultFile(Data(contentsOf: b.vault)).header.chip; check(await d.recover(code: code) == nil && (try? VaultFile(Data(contentsOf: b.vault)).header.chip) == made && d.note == nil, "using the code by choice leaves Touch ID as it is"); d.lock()
        b.patient = PatientChip(b.chip, prompt: 0.3, quick: 0.3, grace: 0.2); let e = b.deck(); b.chip.answer = .never; await e.open()
        check(e.lockReason == VaultError.timedOut.message && e.vault == .on, "nobody answering"); b.chip.answer = .hang; await e.open()
        check(!e.isOpen && e.vaultTrouble == .needsCode && e.lockReason == VaultError.chipStuck.message, "a chip that hangs doesn't hang KeyDeck")
        b.chip.answer = .yes; let n = b.chip.asked.count; await e.open(); check(!e.isOpen && b.chip.asked.count == n, "and isn't asked again before a restart of KeyDeck")
        check(await e.recover(code: code) == nil && e.isOpen && e.note?.contains("need the code again") == true, "the code still opens it, and says what comes next"); e.lock()
        let f = b.deck(); b.patient = PatientChip(b.chip); let g = b.deck(); await g.open(); check(g.isOpen && !f.isOpen, "a new start asks the chip again"); g.lock()
        b.chip.answer = .hang; b.patient = PatientChip(b.chip, prompt: 0.3, quick: 0.3, grace: 0.2); let h = b.deck(); await h.open(); check(await h.turnOffVault() != nil && b.has(b.vault), "nothing else gets past it either")
        b.done()
        let m = try Bench(); let k = m.deck(); await k.open(); m.chip.answer = .hang; m.patient = PatientChip(m.chip, quick: 0.2, grace: 0.1); let z = m.deck(); await z.open(); let r = await z.beginVault()
        check(r == .failure(.chipStuck) && z.vault == .off && m.plainText == sample, "setting up with a stuck chip stops, and changes nothing"); m.done()
        let w = try Bench(), x = w.deck(); await x.open(); let c = try await x.beginVault().get(); try FileManager.default.removeItem(at: w.dir.appendingPathComponent("prefs")); try Data().write(to: w.dir.appendingPathComponent("prefs"))
        let why = await x.finishVault(typedCode: c); check(why?.message.contains("Nothing was moved") == true && x.vault == .off && w.plainText == sample && !w.has(w.vault), "when the note can't be written, setup says so and moves nothing"); w.done()
    }

    // Copies somewhere else
    do {
        let b = try Bench(), (d, code) = try await b.on(), to = b.dir.appendingPathComponent("My copy.keydeck")
        check(try d.saveVaultCopy(to: to) == nil && (try? Data(contentsOf: to)) == (try? Data(contentsOf: b.vault)) && (try FileManager.default.attributesOfItem(atPath: to.path)[.posixPermissions] as! Int) == 0o600, "a copy is saved, private and the same")
        let first = try Data(contentsOf: to); _ = d.save("LATER", "value-later")
        check(d.saveVaultCopy(to: to)?.kind == .exists && (try? Data(contentsOf: to)) == first, "never over another file by itself"); check(d.saveVaultCopy(to: to, replacing: true) == nil && (try? Data(contentsOf: to)) != first, "only when asked to")
        let link = b.dir.appendingPathComponent("link.keydeck"), folder = b.dir.appendingPathComponent("folder"); try FileManager.default.createSymbolicLink(at: link, withDestinationURL: b.vault); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let live = try Data(contentsOf: b.vault)
        for u in [link, folder, b.vault, b.app.appendingPathComponent("vault.previous.keydeck"), b.app.appendingPathComponent("x"), b.dir.appendingPathComponent("no/such/x")] { check(d.saveVaultCopy(to: u, replacing: true) != nil, "not to \(u.lastPathComponent)") }
        chmod(folder.path, 0o500); check(d.saveVaultCopy(to: folder.appendingPathComponent("x")) != nil, "nor where it isn't allowed"); chmod(folder.path, 0o700)
        check(try (try? Data(contentsOf: b.vault)) == live && FileManager.default.contentsOfDirectory(atPath: b.dir.path).allSatisfy { !$0.hasPrefix(".keydeck") }, "the vault is untouched and nothing is left behind")
        d.lock(); check(d.saveVaultCopy(to: b.dir.appendingPathComponent("y")) != nil, "nor while locked")

        // A new Mac: only the copy and the code
        let m = try Bench(nil, nil); m.chip.here = Data("new Mac".utf8); let e = m.deck()
        check(e.vault == .off && e.useVaultCopy(from: to) == nil && e.vaultTrouble == .needsCode && !e.isOpen && m.chip.asked.isEmpty && (try? Data(contentsOf: m.vault)) == (try? Data(contentsOf: to)), "a new Mac takes the copy and asks for the code, not the chip")
        check(await e.recover(code: code) == nil && e.isOpen && e.entries.contains { $0.name == "LATER" } && e.note?.contains("still open with the code") == true, "the code opens it"); e.note = nil
        e.lock(); await e.open(); check(e.isOpen && e.note == nil && m.chip.asked.count == 1, "and from then on Touch ID does"); e.lock(); m.done()

        // The same Mac: over a vault, an older one, a stranger's, a forgery
        await d.open(); let new = try await d.newRecoveryCode().get(); _ = await d.confirmNewRecoveryCode(typed: new); _ = d.save("NEWEST", "value-n"); let now = try Data(contentsOf: b.vault), chosen = try Data(contentsOf: to)
        check(d.useVaultCopy(from: to) == nil && !d.isOpen && d.vault == .on && (try? Data(contentsOf: to)) == chosen && b.keptFiles.contains { (try? Data(contentsOf: b.app.appendingPathComponent($0))) == now }, "over a vault: the old one is kept, the chosen file untouched, and KeyDeck locks")
        await d.open(); check(d.isOpen && d.codeIsOlder && d.note != nil, "a copy from before the new code opens with the note about it"); d.note = nil; d.lock()
        let o = try Bench(nil, "THEIRS='value-theirs'\n"); let (theirs, theirCode) = try await o.savedCopy(); let asked = b.chip.asked.count
        check(d.useVaultCopy(from: theirs) == nil && d.vaultTrouble == .swapped && !d.isOpen, "someone else's vault counts as swapped"); await d.open(); check(!d.isOpen && b.chip.asked.count == asked, "isn't given to the chip")
        check(await d.recover(code: code)?.kind == .wrongCode && !d.isOpen, "and doesn't open with the person's code"); check(await d.recover(code: theirCode) == nil && d.entries.map(\.name) == ["THEIRS"], "only with its own"); _ = d.save("X", "value-x"); d.lock(); o.done()
        check(b.keptFiles.contains { n in (try? VaultFile(Data(contentsOf: b.app.appendingPathComponent(n))).open(RecoveryCode(typed: new)).text).map { !String(decoding: $0, as: UTF8.self).contains("NEWEST") } == true }, "the earlier version of the vault from before is kept too")
        check(d.useVaultCopy(from: b.app.appendingPathComponent(b.keptFiles.first { (try? Data(contentsOf: b.app.appendingPathComponent($0))) == now }!)) == nil && d.vaultTrouble == .swapped, "going back is a swap too"); check(await d.recover(code: new) == nil && d.entries.contains { $0.name == "NEWEST" }, "which its own code settles"); d.lock()
        let h = try VaultFile(Data(contentsOf: b.vault)).header, fake = b.dir.appendingPathComponent("fake.keydeck")
        try Second.forge(Data("A_KEY='planted'\n".utf8), chipPublic: h.chip.publicKey, blob: h.chip.blob!, recoveryPublic: h.recovery.publicKey, id: h.id).write(to: fake)
        check(d.useVaultCopy(from: fake) == nil && !d.isOpen, "a forgery can be chosen"); check(await d.recover(code: new) == .forged && !d.isOpen, "but not opened"); check(b.chip.strangers == 0, "and no chip saw a key it hadn't made"); b.done()
    }
    do {        // files that can't be used
        let b = try Bench(), (d, _) = try await b.on(); let to = b.dir.appendingPathComponent("c.keydeck"); _ = d.saveVaultCopy(to: to); d.lock(); let good = try Data(contentsOf: to), live = try Data(contentsOf: b.vault), names = try FileManager.default.contentsOfDirectory(atPath: b.app.path).sorted()
        func put(_ x: Data) throws -> URL { let u = b.dir.appendingPathComponent("bad"); try x.write(to: u); return u }
        var flip = good; flip[good.count / 2] ^= 1; var newer = good; newer[13] = 7
        let link = b.dir.appendingPathComponent("l"); try FileManager.default.createSymbolicLink(at: link, withDestinationURL: to); let pipe = b.dir.appendingPathComponent("p"); mkfifo(pipe.path, 0o600)
        let huge = b.dir.appendingPathComponent("h"); FileManager.default.createFile(atPath: huge.path, contents: good); truncate(huge.path, 5_000_000_000)
        let shut = b.dir.appendingPathComponent("n"); try good.write(to: shut); chmod(shut.path, 0)
        for (what, u, want) in [("a flipped bit in the header", try put(flip), nil as VaultError.Kind?), ("a link", link, .notAVault), ("a folder", b.app, .notAVault), ("a pipe", pipe, .notAVault), ("a huge file", huge, .notAVault), ("no permission", shut, .other), ("nothing there", b.dir.appendingPathComponent("zzz"), .notAVault)] {
            let e = d.useVaultCopy(from: u); check(e != nil && (want == nil || e?.kind == want), "\(what) is refused")
        }
        for (what, x, want) in [("a plain file", Data(sample.utf8), VaultError.Kind.notAVault), ("an empty file", Data(), .notAVault), ("a cut one", good.prefix(300), .damaged), ("a newer one", newer, .newer)] { check(d.useVaultCopy(from: try put(x))?.kind == want, "\(what) is refused") }
        VaultPlace.whileReading = { try? (good + [1]).write(to: to) }; check(d.useVaultCopy(from: to)?.kind == .changed, "a file that changes while it's read is refused"); VaultPlace.whileReading = {}
        check((try? Data(contentsOf: b.vault)) == live && (try? FileManager.default.contentsOfDirectory(atPath: b.app.path).sorted()) == names && d.vault == .on, "and nothing changed"); chmod(shut.path, 0o600); b.done()

        let p = try Bench(), s = try await Bench(nil, "S='value-s'\n").savedCopy(), e = p.deck()
        check(e.useVaultCopy(from: s.0)?.kind == .plainInUse && p.plainText == sample && !p.has(p.vault) && e.vault == .off, "with keys in the plain file nothing changes")
        for doubt in ["X-KEY=abc\n", "# OLD='abc'\n"] { try Data(doubt.utf8).write(to: p.plain); check(e.useVaultCopy(from: s.0)?.kind == .plainInUse && p.has(p.plain), "also with something that may be one") }
        try Data("# my keys\n\n".utf8).write(to: p.plain); check(e.useVaultCopy(from: s.0) == nil && e.vault != .off && p.plainText == "# my keys\n\n", "an empty one is no obstacle, and stays"); p.done()
    }
    do {        // a vault that is a link
        let b = try Bench(); let (d, _) = try await b.on(); let real = b.dir.appendingPathComponent("elsewhere/v.keydeck"); d.lock()
        try FileManager.default.createDirectory(at: real.deletingLastPathComponent(), withIntermediateDirectories: true); try FileManager.default.moveItem(at: b.vault, to: real); try FileManager.default.createSymbolicLink(at: b.vault, withDestinationURL: real)
        await d.open(); check(d.isOpen && d.save("L", "value-l") == nil, "a vault behind a link works"); check(await d.turnOffVault() == nil && !b.has(real) && (try? FileManager.default.destinationOfSymbolicLink(atPath: b.vault.path)) == nil && (try? FileManager.default.contentsOfDirectory(atPath: real.deletingLastPathComponent().path)) == [], "turning it off leaves no encrypted file behind"); b.done()
    }

    // Demo mode only pretends
    do {
        let d = Deck.demo(), folder = d.file.url.deletingLastPathComponent(), keys = d.entries
        check(d.vaultPlace == nil && d.vaultFile.path.hasPrefix(folder.path), "demo mode has no vault, chip or real paths")
        let code = try await d.beginVault().get()
        check(await d.finishVault(typedCode: "x")?.kind == .typo && d.vault == .settingUp, "but its steps behave the same")
        check(await d.finishVault(typedCode: code) == nil && d.vault == .on && d.plainCopies.count == 1 && d.entries == keys, "to the end")
        d.copyRecoveryCode("x"); check(d.toast == nil, "a code is copied only while one is on screen")
        let new = try await d.newRecoveryCode().get(); d.copyRecoveryCode(new); let board = NSPasteboard(name: .init("local.keydeck.demo"))
        check(board.string(forType: .string) == new && board.types?.contains(.init("org.nspasteboard.ConcealedType")) == true, "and to demo mode's own clipboard")
        check(d.clipboardHoldsShownCode, "KeyDeck knows its own copy of the code")
        board.clearContents(); board.setString(new, forType: .string); check(!d.clipboardHoldsShownCode, "and tells it from the same text put there by something else")
        d.copyRecoveryCode(new); d.dropNewRecoveryCode(); check(!d.clipboardHoldsShownCode && d.works.copied == nil, "and forgets it with the code step")
        _ = try await d.newRecoveryCode().get(); d.copyRecoveryCode(new)
        d.clearClipboard(); check(board.string(forType: .string) == nil && d.lastCopied == nil, "which is cleared the same way")
        let again = try await d.newRecoveryCode().get()
        check(await d.confirmNewRecoveryCode(typed: again) == nil && d.deleteCopies(d.plainCopies) == nil && d.plainCopies.isEmpty, "a new code and deleting copies work")
        check(await d.turnOffVault() == nil && d.vault == .off && d.entries == keys && !FileManager.default.fileExists(atPath: d.vaultFile.path), "and it leaves no vault file")
        try? FileManager.default.removeItem(at: folder)
    }
}
