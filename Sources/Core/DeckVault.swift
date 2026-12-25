import CryptoKit
import Foundation

enum VaultState: Equatable { case off, settingUp, on, trouble(String) }

/// needsCode: this Mac's chip can't open the vault. swapped: it isn't the vault KeyDeck last used. damaged: it can't be read, or is gone.
enum VaultTrouble: Equatable { case needsCode, swapped, damaged }

/// What Deck holds for the vault. Everything secret in here goes when KeyDeck locks.
struct VaultWorks {
    var session: VaultSession?
    var building: (file: Data, session: VaultSession)?      // being set up, not proven yet
    var copied: (change: Int, sum: Data)?   // the recovery code put on the clipboard, as a hash
    var chipFailed = false          // Touch ID didn't work for another reason than being cancelled
    var newCode: Data?              // the public half of a new recovery code that wasn't confirmed yet
    var stop: PromptStop?           // the prompt on screen now
    var busy = false
    var setup = 0                   // changes when a setup starts or ends, so a late answer doesn't count
    var note: String?               // to say once KeyDeck is open
    var stray: PlainFile?
    var seen: VaultMemory.Seen?
    var looked = false              // for other plain copies, since it opened
    var accepted = false            // the person keeps an older copy with its old code for now
    #if DEV
    var pretend: RecoveryCode?      // demo mode
    #endif
}

/// Moving into, out of and around the encrypted vault. See VAULT.md.
///
/// KeyDeck can lock at any await. So every method notes `gate` and `works.setup` before waiting, gives up if either
/// changed, and does all its file work afterwards in one go, where nothing can come in between.
extension Deck {
    var vaultFile: URL { vaultPlace?.vault ?? file.url.deletingLastPathComponent().appendingPathComponent("vault.keydeck") }
    var vaultIsMissing: Bool { if case .trouble = vault, let place = vaultPlace { return !place.hasVault }; return false }
    var vaultInTrouble: Bool { if case .trouble = vault { return true }; return false }
    /// A recovery code is on screen, or should be.
    var showsCode: Bool { vault == .settingUp || works.newCode != nil }

    /// Waits for work that asks the person or takes a moment, away from the main thread.
    private func away<T>(_ work: @escaping @Sendable () throws -> T) async -> Result<T, Error> {
        await withCheckedContinuation { c in DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: Result { try work() }) } }
    }
    private static func plain(_ e: Error) -> VaultError { e as? VaultError ?? VaultError(e.localizedDescription) }
    /// About the vault file or KeyDeck's note: not being able to read it now is something else than what's in it being wrong.
    private static func aboutVault(_ e: Error) -> VaultError {
        if let k = e as? KeyFileError, k == .unreadable || k == .busy { return .unreadable }
        return plain(e)
    }
    private static let isBusy = VaultError("KeyDeck is still busy with the vault. Try again in a moment.")
    private static let isLocked = VaultError("KeyDeck is locked.")

    /// Error text for the screens. In the vault there's no line to change in a text editor.
    func words(_ e: Error) -> String {
        if vault == .on, case KeyFileError.locked(let k)? = e as? KeyFileError { return "\(k.name) \(k.why), so KeyDeck can't change it. Turn the vault off to fix it in a text editor. Nothing was changed." }
        return e.localizedDescription
    }

    private func trouble(_ e: Error) {
        let e = Self.aboutVault(e)
        vaultUnreadNow = e.kind == .unreadable
        switch e.kind { case .otherChip, .chipStuck: vaultTrouble = .needsCode; case .swapped, .forged: vaultTrouble = .swapped; default: vaultTrouble = .damaged }
        vault = .trouble(e.message)
        // Offered only when KeyDeck knows it's a version of the person's own vault.
        previousCopy = vaultTrouble == .needsCode ? nil : vaultPlace?.previousVersion()?.date
    }
    private func set(_ s: VaultState) { vaultTrouble = nil; if vaultUnreadNow { vaultUnreadNow = false }; if previousCopy != nil { previousCopy = nil }; if vault != s { vault = s } }
    /// Why KeyDeck stayed locked. Someone who cancelled knows why.
    private func failed(_ e: Error) {
        let e = Self.aboutVault(e)
        guard e.kind != .cancelled else { return }
        works.chipFailed = true; lockReason = e.message
        if ![.nobody, .timedOut].contains(e.kind) { trouble(e) }
    }

    /// An older copy is open, and the person hasn't decided about its code. Nothing new goes into it until then.
    var mustDecideCode: Bool { codeIsOlder && !works.accepted }
    /// The person knows that the old code can still open this copy. Lasts until KeyDeck locks.
    func acceptOlderCode() { if isOpen, codeIsOlder { works.accepted = true; saveNeedsNewCode = false } }
    /// True, and says so to the screens, when a save has to wait for that decision.
    func refusesSave() -> Bool { if mustDecideCode { saveNeedsNewCode = true }; return mustDecideCode }

    private func lookForKept() { let k = vaultPlace?.keptVaults() ?? []; if k != keptVaults { keptVaults = k } }
    private func countSinceCopy(_ h: VaultFile.Header?) {
        let n = h == nil ? nil : (try? vaultPlace?.memory.load())?.first, since = n?.copied.map { max(0, h!.saves - $0) }
        if savesSinceCopy != since { savesSinceCopy = since }
        if h != nil, lastCopyDate != n?.copiedAt { lastCopyDate = n?.copiedAt }
    }

    // MARK: opening and locking

    /// While KeyDeck is closed: tidies up after a crash, and sees whether there's a vault that can be opened.
    @discardableResult func lookForVault() -> Bool {
        guard let place = vaultPlace, !isOpen else { return false }
        defer { lookForKept() }
        do {
            guard try place.sortOut() else { set(.off); plainFile = nil; use(place.plain); return false }
            use(place.file(ClosedVault()))
            let f = try place.read()
            try place.ready(f)          // the chip doesn't hear about a vault that fails this
            set(.on)
            plainFile = f.header.move == nil && place.hasPlain ? place.plain.url : nil
            return true
        } catch { use(place.file(ClosedVault())); trouble(error); return false }
    }

    /// Another KeyDeck may have moved the keys. Then this one locks, and starts again from what's there now.
    func stillThere() -> Bool {
        guard let place = vaultPlace, (vault == .on) != place.hasVault else { return true }
        lock(); lookForVault()
        return false
    }

    /// The chip itself decides. Nothing is shown or saved before the vault was recognized.
    func openVault() async -> Bool {
        guard let place = vaultPlace, !works.busy else { return false }
        let mine = gate, stop = PromptStop()
        do {
            let f = try place.read()
            works.stop = stop
            let r = await away { try place.open(f, "open your keys", stop) }
            guard mine == gate, !isOpen else { (try? r.get())?.session.close(); return false }
            works.stop = nil
            let (session, text) = try r.get()
            try accept(session, text, f.header)
            return true
        } catch { failed(error); return false }
    }

    private static let older = "This is an older copy of your vault, so recent changes may be missing. If you didn't put it back from a backup yourself, someone else may have."
    private static let olderCode = "This is an older copy of your vault, from before your newest recovery code. Only the code you had when this copy was made opens it. Someone who has the old code could read keys you add now, so make a new code first. If you didn't put this copy back yourself, someone else may have."
    private static let unknown = "This is the first time KeyDeck has opened this vault here. That's normal after using a saved copy or moving to another Mac. If you did neither, someone may have put it there, so check your keys before you add new ones."

    /// Recognizes an opened vault by KeyDeck's note, and only then makes it the one in use.
    private func accept(_ session: VaultSession, _ text: Data, _ header: VaultFile.Header) throws {
        guard let place = vaultPlace else { return }
        do {
            switch try place.memory.check(header, session) {
            case .yes: break
            case .never: works.note = Self.unknown
            case .older: works.note = Self.older
            case .olderCode: works.note = Self.olderCode
            }
        } catch { session.close(); throw error }
        takeIn(session, text, header)
    }

    private func takeIn(_ session: VaultSession, _ text: Data, _ header: VaultFile.Header) {
        guard let place = vaultPlace else { return }
        set(.on); works.looked = false; works.seen = .init(header, session); works.chipFailed = false
        do { try place.memory.remember(header, session) } catch { works.note = [works.note, error.localizedDescription].compactMap { $0 }.joined(separator: "\n\n") }
        codeIsOlder = place.memory.needsOlderCode(header)
        place.matchPrevious(header)
        if (try? place.sortOut(session, text, header.move)) ?? true {
            works.session = session; use(place.file(session))
            if !VaultPlace.exists(place.previous) || place.previousHasDeleted(header) { place.backUp(session) }
        } else {        // turning the vault off had only the last step left
            session.close(); works.seen = nil; plainFile = nil; codeIsOlder = false; set(.off); use(place.plain)
        }
    }

    /// Part of every lock. A copy of the data key that is still in use somewhere stops working too.
    func closeVault() {
        works.stop?.stop(); works.stop = nil
        works.session?.close(); works.session = nil
        works.newCode = nil; works.copied = nil; works.stray = nil; works.seen = nil; works.looked = false; works.note = nil
        plainFileClashes = []; plainFileUnread = []; plainCopies = []; codeIsOlder = false; saveNeedsNewCode = false; works.accepted = false
        savesSinceCopy = nil; lastCopyDate = nil
        if vault == .settingUp {
            endSetup()
            works.note = "Setting up the vault stopped because KeyDeck locked, and nothing was moved. The recovery code you saw won't work for anything. Start again to get a new one."
        }
        if vault == .on, let place = vaultPlace { use(place.file(ClosedVault())) }
    }

    /// After every reload: what changed around the vault since the last look.
    func lookAround() {
        if let n = works.note { works.note = nil; note = n }
        lookForKept()
        guard let place = vaultPlace, vault == .on, let session = works.session else { return }
        if let h = try? place.read(session).header {
            let now = VaultMemory.Seen(h, session)
            if let was = works.seen, now.saves < was.saves { note = Self.older }
            if works.seen != now { works.seen = now; try? place.memory.remember(h, session) }
            countSinceCopy(h)
        }
        let hidden = Set(locked.filter { !$0.shown }.map(\.name))
        works.stray = place.stray(entries, unclear: Array(hidden))
        let url = works.stray?.url, clashes = works.stray?.clashes.map(\.name) ?? []
        if plainFile != url { plainFile = url }
        if plainFileClashes != clashes { plainFileClashes = clashes }
        if plainFileUnread != works.stray?.unread ?? [] { plainFileUnread = works.stray?.unread ?? [] }
        if !works.looked { works.looked = true; plainCopies = place.copies(of: entries) }
    }

    // MARK: moving in

    /// Makes the vault next to the plain file and returns the recovery code to show. Nothing is moved yet.
    func beginVault() async -> Result<String, VaultError> {
        guard isOpen else { return .failure(Self.isLocked) }
        guard !works.busy else { return .failure(Self.isBusy) }
        if vault == .settingUp { cancelVault() }
        guard stillThere(), vault == .off else { return .failure(.init("The vault is already on.")) }
        let code = RecoveryCode()
        works.setup += 1; set(.settingUp)
        guard let place = vaultPlace else {
            #if DEV
            works.pretend = code; return .success(code.grouped)
            #else
            set(.off); return .failure(Self.isLocked)
            #endif
        }
        works.busy = true; defer { works.busy = false }
        let mine = gate, setup = works.setup
        let r = await away { try place.build(code) }
        guard mine == gate, setup == works.setup else { (try? r.get())?.session.close(); return .failure(.cancelled) }
        do {
            let b = try r.get()
            works.building = b
            try place.keep(b.file)
            return .success(code.grouped)
        } catch { endSetup(); return .failure(Self.plain(error)) }
    }

    /// Opens the new vault with the typed code and with Touch ID, then moves the keys.
    /// Afterwards `.settingUp` means the same code can be typed again, and `.off` means starting over.
    func finishVault(typedCode: String) async -> VaultError? {
        guard isOpen else { return Self.isLocked }
        guard !works.busy else { return Self.isBusy }
        guard vault == .settingUp else { return .init("Start setting up the vault first.") }
        guard let place = vaultPlace else {
            #if DEV
            return pretendFinish(typedCode)
            #else
            return Self.isLocked
            #endif
        }
        guard let b = works.building else { endSetup(); return .init("Start again to get a new code.") }
        works.busy = true; defer { works.busy = false }
        let mine = gate, setup = works.setup, stop = PromptStop()
        do {
            let code = try RecoveryCode(typed: typedCode), f = try VaultFile(b.file)
            works.stop = stop
            let made = [f.header.chip.digest]
            let r = await away { [try f.open(code).text, try f.open(place.chip, noted: made, reason: "check that you can open your new vault", stop: stop).text] }
            guard mine == gate, setup == works.setup, vault == .settingUp else { return .cancelled }
            works.stop = nil
            let texts = try r.get()
            let second = try place.moveIn(b.file, b.session, texts)
            works.building = nil; works.copied = nil; works.setup += 1; works.session = b.session; works.looked = false
            set(.on); sameKeys(in: place.file(b.session))
            if second { note = "Your keys are in the vault. The old plain file also had a second name somewhere on this disk (a hard link), and that one still holds your keys. Leak Radar can find it." }
            return nil
        } catch {
            let e = Self.plain(error)
            switch e.kind {
            case .cancelled, .nobody, .timedOut, .typo: break
            case .wrongCode: return .init("That isn't the code KeyDeck just showed you.", .wrongCode)
            default: endSetup()
            }
            return e
        }
    }

    func cancelVault() { if vault == .settingUp { endSetup() } }

    private func endSetup() {
        works.stop?.stop(); works.stop = nil
        works.building?.session.close(); works.building = nil; works.copied = nil; works.setup += 1
        #if DEV
        works.pretend = nil
        #endif
        if let place = vaultPlace { try? FileManager.default.removeItem(at: place.pending) }
        set(.off)
    }

    // MARK: the recovery code

    /// Opens the vault with the code instead of Touch ID, whenever KeyDeck is locked: because this Mac's chip can't, because
    /// it isn't the vault KeyDeck last used, or because the person prefers it.
    func recover(code typed: String) async -> VaultError? {
        guard !works.busy else { return Self.isBusy }
        guard let place = vaultPlace else {
            #if DEV
            return pretendRecover(typed)
            #else
            return Self.isLocked
            #endif
        }
        guard !isOpen else { return nil }
        guard place.hasVault else { return .missing }
        works.busy = true; defer { works.busy = false }
        works.stop?.stop(); works.stop = nil
        let mine = gate
        do {
            let code = try RecoveryCode(typed: typed), f = try place.read()
            let r = await away { try f.open(code) }
            guard mine == gate, !isOpen else { (try? r.get())?.session.close(); return .cancelled }
            let (session, text) = try r.get()
            // Anyone can lock a made-up vault to the public half of this code, so the code alone doesn't prove it's genuine.
            var known = VaultMemory.Known.never
            do { known = try place.memory.check(f.header, session) } catch let e as VaultError where e.kind == .forged {
                session.close(); trouble(e); lockReason = e.message
                return e
            } catch {}      // another vault, which its own code just opened
            var notes = known == .older ? [Self.older] : known == .olderCode ? [Self.olderCode] : []
            if works.chipFailed || (try? place.ready(f)) == nil {
                // Blocks for five seconds at most.
                let made = await away {
                    try place.adopt(session)
                    try place.memory.remember(place.read(session).header, session)
                }
                guard mine == gate, !isOpen else { session.close(); return .cancelled }
                switch made {
                case .success: notes.append("Touch ID opens your vault on this Mac again. Copies of the vault you saved earlier still open with the code they were made with.")
                case .failure(let e): notes.append("Your recovery code opened the vault, but Touch ID couldn't be set up for it, so you'll need the code again next time. \(e.localizedDescription)")
                }
            }
            if !notes.isEmpty { works.note = notes.joined(separator: "\n\n") }
            takeIn(session, text, (try? place.read(session).header) ?? f.header)
            letIn()
            return nil
        } catch {
            var e = Self.aboutVault(error)
            if e.kind == .wrongCode, let h = try? place.read().header, place.memory.needsOlderCode(h) { e = .olderCode }
            if mine == gate, [.damaged, .newer].contains(e.kind) { trouble(e) }
            return e
        }
    }

    /// Goes back to the version before the last save, when the vault itself can't be read. That one is kept under another name.
    /// Asks for Touch ID, or takes the code when that can't work.
    func openPreviousCopy(code typed: String? = nil) async -> VaultError? {
        guard !works.busy else { return Self.isBusy }
        guard !isOpen else { return nil }
        guard let place = vaultPlace else {
            #if DEV
            set(.on); letIn(); return nil
            #else
            return Self.isLocked
            #endif
        }
        guard previousCopy != nil, let p = place.previousVersion() else { return .init("There's no earlier version to go back to.", .missing) }
        works.busy = true; defer { works.busy = false }
        let mine = gate, stop = PromptStop()
        do {
            let code = try typed.map(RecoveryCode.init(typed:))
            works.stop = stop
            let r = await away { try code.map { try p.file.open($0) } ?? place.open(p.file, "open the earlier version of your keys", stop) }
            guard mine == gate, !isOpen else { (try? r.get())?.session.close(); return .cancelled }
            works.stop = nil
            let (session, text) = try r.get()
            do {
                guard try place.memory.check(p.file.header, session) != .never else { throw VaultError.swapped }
                try place.install(p.bytes)
            } catch { session.close(); throw error }
            takeIn(session, text, p.file.header)
            works.note = "This is your vault from before the last change. Check whether anything is missing. The file that couldn't be read is still there, under another name."
            letIn()
            return nil
        } catch {
            let e = Self.aboutVault(error)
            if e.kind != .cancelled { lockReason = e.message }
            return e
        }
    }

    /// Saves the encrypted vault somewhere else and reads it back. It opens only with the recovery code of this moment.
    func saveVaultCopy(to url: URL, replacing: Bool = false) -> VaultError? {
        guard isOpen else { return Self.isLocked }
        guard let place = vaultPlace else {
            #if DEV
            if !replacing, FileManager.default.fileExists(atPath: url.path) { return .init("There's already a file called \(url.lastPathComponent). Choose another name.", .exists) }
            return (try? Data("Made-up vault\n".utf8).write(to: url)) == nil ? .init("The copy couldn't be saved.") : nil
            #else
            return Self.isLocked
            #endif
        }
        guard vault == .on, let session = works.session else { return .init("Finish setting up the vault first.") }
        do {
            let saves = try place.saveCopy(session, to: url, replacing: replacing)
            try? place.memory.copied(saves)
            countSinceCopy(try? place.read(session).header)
            return nil
        } catch { return Self.plain(error) }
    }

    /// Puts a saved copy back as the vault. It shows nothing and trusts nothing: opening it is a separate step with all the usual checks.
    @discardableResult func useVaultCopy(from url: URL) -> VaultError? {
        guard !works.busy, vault != .settingUp else { return Self.isBusy }
        guard let place = vaultPlace else {
            #if DEV
            set(.on); return nil
            #else
            return Self.isLocked
            #endif
        }
        do {
            let bytes = try VaultPlace.readChosen(url)
            guard bytes.starts(with: VaultFile.magic) else { throw VaultError("\(url.lastPathComponent) isn't a KeyDeck vault. Choose a copy of vault.keydeck.", .notAVault) }
            do { try VaultFile(bytes).checkStructure() } catch let e as VaultError where e.kind == .damaged {
                throw VaultError("\(url.lastPathComponent) is damaged, so nothing was changed. Try another copy.", .damaged)
            }
            if try PrivateFile.read(place.vaultFile)?.0 != bytes {
                // Without a vault, the keys are in the plain file. They mustn't end up hidden behind another vault.
                if !place.hasVault, try VaultPlace.exists(place.aside) || !place.plainIsEmpty() {
                    throw VaultError("Your plain keys file still holds keys, so the saved vault wasn't put in place. Nothing was changed.", .plainInUse)
                }
                try place.install(bytes)
            }
            lock(); lockReason = nil; works.chipFailed = false
            lookForVault()
            return nil
        } catch { return Self.plain(error) }
    }

    /// A code to show. The old one keeps working until this one is confirmed.
    func newRecoveryCode() async -> Result<String, VaultError> {
        guard isOpen else { return .failure(Self.isLocked) }
        guard !works.busy else { return .failure(Self.isBusy) }
        guard vault == .on else { return .failure(.init("The vault is off.")) }
        let code = RecoveryCode()
        guard let session = works.session else {
            #if DEV
            works.pretend = code; works.newCode = Data(); return .success(code.grouped)
            #else
            return .failure(Self.isLocked)
            #endif
        }
        do { works.newCode = try code.key(for: session.id).publicKey.x963Representation } catch { return .failure(Self.plain(error)) }
        return .success(code.grouped)
    }

    /// Asks for Touch ID on the new copy, which proves the person and the copy at once, then puts it in place.
    func confirmNewRecoveryCode(typed: String) async -> VaultError? {
        guard isOpen else { return Self.isLocked }
        guard !works.busy else { return Self.isBusy }
        guard let expected = works.newCode else { return .init("Ask for a new code first.") }
        guard let place = vaultPlace, let old = works.session else {
            #if DEV
            return pretendConfirm(typed)
            #else
            return Self.isLocked
            #endif
        }
        works.busy = true; defer { works.busy = false }
        let mine = gate, stop = PromptStop()
        do {
            let code = try RecoveryCode(typed: typed)
            guard try code.key(for: old.id).publicKey.x963Representation == expected else { return .init("That isn't the code KeyDeck just showed you.", .wrongCode) }
            let (header, new) = try place.read(old).rekeyed(code), probe = Data("KeyDeck".utf8), trial = try VaultFile(new.write(probe, header))
            works.stop = stop
            let made = [trial.header.chip.digest]      // the blob in use here, wrapped anew
            let r = await away { [try trial.open(code), try trial.open(place.chip, noted: made, reason: "start using your new recovery code", stop: stop)] }
            let ways = try? r.get()
            ways?.forEach { $0.session.close() }
            guard mine == gate, works.newCode == expected, isOpen else { new.close(); return .cancelled }
            works.stop = nil
            _ = try r.get()
            guard let ways, ways.allSatisfy({ $0.text == probe && $0.session.mark == new.mark }) else { new.close(); return .damaged }
            do { try place.use(header, new, instead: old) } catch { new.close(); throw error }
            old.close(); works.newCode = nil; works.copied = nil; works.session = new; works.seen = nil; codeIsOlder = false; saveNeedsNewCode = false; works.accepted = false
            sameKeys(in: place.file(new))
            return nil
        } catch { return Self.plain(error) }
    }

    /// Forgets a new code that wasn't confirmed. The old one stays.
    func dropNewRecoveryCode() { if works.newCode != nil { works.newCode = nil; works.copied = nil; works.stop?.stop(); works.stop = nil } }

    /// Only the code on screen now.
    func copyRecoveryCode(_ code: String) {
        guard showsCode, isOpen else { return }
        putOnClipboard(code)
        works.copied = (clipboardNow.change, Data(SHA256.hash(data: Data(code.utf8))))
    }
    /// So the screens can refuse to have the code pasted straight back, which would prove nothing about it being saved.
    var clipboardHoldsShownCode: Bool {
        guard let c = works.copied, showsCode, clipboardNow.change == c.change, let t = clipboardNow.text else { return false }
        return Data(SHA256.hash(data: Data(t.utf8))) == c.sum
    }

    // MARK: moving out

    /// Writes the plain file back and removes the vault. When the vault file is gone, starts without it.
    func turnOffVault() async -> VaultError? {
        guard !works.busy else { return Self.isBusy }
        guard let place = vaultPlace else { set(.off); plainFile = nil; plainFileUnread = []; plainCopies = []; return nil }
        works.busy = true; defer { works.busy = false }
        if vaultIsMissing {
            guard await confirmPerson("start without the vault") else { return .cancelled }
            guard vaultIsMissing, !isOpen else { return .cancelled }
            do { try place.memory.forget() } catch { return Self.plain(error) }
            lookForVault()
            if vault == .off { letIn() }
            return nil
        }
        guard isOpen, vault == .on, let session = works.session else { return Self.isLocked }
        let mine = gate, stop = PromptStop()
        do {
            let f = try place.read(session)
            works.stop = stop
            let r = await away { try place.open(f, "turn off the vault and keep your keys in a plain file", stop).session.close() }
            guard mine == gate, isOpen, vault == .on else { return .cancelled }
            works.stop = nil
            try r.get()
            try place.moveOut(session)
            session.close(); works.session = nil; works.newCode = nil; works.seen = nil; works.stray = nil
            plainFile = nil; plainFileClashes = []; plainFileUnread = []; plainCopies = []; codeIsOlder = false; saveNeedsNewCode = false; works.accepted = false
            savesSinceCopy = nil; lastCopyDate = nil
            set(.off); sameKeys(in: place.plain)
            return nil
        } catch {
            if !place.hasVault || place.memory.isEmpty { lock(); lookForVault() }        // it stopped near the end, so start from what's there
            return Self.plain(error)
        }
    }

    // MARK: plain files that shouldn't be there

    /// Adds the plain file's keys that the vault doesn't have. A name in both with different values needs the person's
    /// choice: `replacing` takes the plain file's value, `keepingVault` the vault's. The file goes only when nothing in it would be lost.
    func absorbPlainFile(replacing: Set<String> = [], keepingVault: Set<String> = []) async -> VaultError? {
        guard isOpen, stillThere(), vault == .on else { return Self.isLocked }
        guard !works.busy else { return Self.isBusy }
        guard let place = vaultPlace else { plainFile = nil; plainFileClashes = []; plainFileUnread = []; return nil }
        guard let shown = works.stray else { return .init("There's no plain keys file any more.") }
        guard !refusesSave() else { return .needsNewCode }
        reload()
        guard let p = works.stray, p.bytes == shown.bytes, p.clashes == shown.clashes else { return .init("The plain keys file just changed. Look at it again first.", .changed) }
        let undecided = p.clashes.filter { replacing.contains($0.name) == keepingVault.contains($0.name) }.map(\.name)
        let take = p.new + p.clashes.filter { replacing.contains($0.name) && !undecided.contains($0.name) }
        do {
            let failed = take.isEmpty ? [] : importAll(take.map { ImportCandidate(name: $0.name, value: $0.value) })
            if !failed.isEmpty { return .init(failed.joined(separator: "\n") + "\nThe plain file is still there.") }
            if !undecided.isEmpty { return .init("Choose which value to keep for \(undecided.joined(separator: ", ")). The plain file is still there.") }
            if !p.isText { return .init("The plain file isn't ordinary text, so KeyDeck left it alone.") }
            if !p.unread.isEmpty { return .init("\(Self.lines(p.unread)) of the plain file may hold something that isn't in the vault, so the file is still there. Look at it in a text editor. If nothing in it matters, you can delete the file.") }
            // Look at both once more rather than trusting what was just done.
            let have = Dictionary(try file.contents().entries.map { ($0.name, $0.value) }, uniquingKeysWith: { $1 })
            guard let last = place.stray(try file.contents().entries), last.bytes == p.bytes, take.allSatisfy({ have[$0.name] == $0.value }), last.new.isEmpty, last.unread.isEmpty,
                  last.clashes.allSatisfy({ keepingVault.contains($0.name) }), try place.deleteStray(last) else { reload(); return .init("The plain keys file just changed. Look at it again first.", .changed) }
            reload()
            return nil
        } catch { reload(); return Self.plain(error) }
    }

    /// "Line 3", "Lines 3, 5 to 8 and 12". Only numbers, as a line may hold a key.
    private static func lines(_ all: [Int]) -> String {
        var runs: [(Int, Int)] = []
        for n in all.sorted() { if let l = runs.last, n <= l.1 + 1 { runs[runs.count - 1].1 = max(l.1, n) } else { runs.append((n, n)) } }
        let shown = runs.prefix(8).map { $0.0 == $0.1 ? "\($0.0)" : "\($0.0) to \($0.1)" }, more = runs.count > 8
        let list = more ? shown.joined(separator: ", ") + " and others" : shown.count > 1 ? shown.dropLast().joined(separator: ", ") + " and " + shown.last! : shown.first ?? ""
        return (all.count == 1 ? "Line " : "Lines ") + list
    }

    /// After a deletion, so the key isn't in the version before either. If KeyDeck stops first, the next unlock does it.
    func forgetDeleted() { if let place = vaultPlace, vault == .on, let session = works.session { place.backUp(session) } }

    /// Deletes for good, not to the Trash, where they'd still be readable. Only files KeyDeck listed: plain copies, the plain
    /// file, and vaults it set aside, also after the vault was turned off.
    @discardableResult func deleteCopies(_ urls: [URL]) -> VaultError? {
        guard isOpen else { return Self.isLocked }
        var failed: [String] = []
        for u in urls {
            if u == plainFile {
                guard let place = vaultPlace, let p = works.stray else { plainFile = nil; plainFileClashes = []; plainFileUnread = []; continue }
                if (try? place.deleteStray(p)) != true { failed.append(u.lastPathComponent) }
                continue
            }
            var s = stat()
            // Looked at again now, not when the list was made.
            let kept = keptVaults.contains(u)
            guard kept ? vaultPlace?.keptVaults().contains(u) == true || !VaultPlace.exists(u) : plainCopies.contains(u), lstat(u.path, &s) == 0 ? s.st_mode & S_IFMT == S_IFREG && unlink(u.path) == 0 : errno == ENOENT else { failed.append(u.lastPathComponent); continue }
            plainCopies.removeAll { $0 == u }
        }
        lookForKept()
        reload()
        return failed.isEmpty ? nil : .init("\(failed.joined(separator: ", ")) couldn't be deleted. It may have changed just now, or be protected.")
    }

    // MARK: demo mode

    #if DEV

    /// Test builds only: KEYDECK_VAULT=on, plain, needsCode, swapped or damaged shows that state with made-up keys.
    func pretendState(_ s: String?) {
        switch s {
        case "on", "plain":
            set(.on)
            if s == "plain" { plainFile = file.url; plainFileClashes = ["OPENAI_API_KEY"] }
        case "needsCode": trouble(VaultError.otherChip)
        case "swapped": trouble(VaultError.swapped)
        case "damaged": trouble(VaultError.damaged)
        case "unread": trouble(VaultError.unreadable)
        case "older": set(.on); codeIsOlder = true; note = Self.olderCode
        default: break
        }
    }

    // Only the steps, with made-up keys: no vault file, no chip and no encryption.
    private func pretendCheck(_ typed: String) -> VaultError? {
        do { return try RecoveryCode(typed: typed).grouped == works.pretend?.grouped ? nil : .init("That isn't the code KeyDeck just showed you.", .wrongCode) } catch { return Self.plain(error) }
    }
    private func pretendFinish(_ typed: String) -> VaultError? {
        if let e = pretendCheck(typed) { return e }
        let copy = file.url.deletingLastPathComponent().appendingPathComponent("keys.backup.env")
        try? PrivateFile.write(Data("OPENAI_API_KEY='made-up-old-value'\n".utf8), to: copy)
        works.setup += 1; set(.on); plainCopies = [copy]
        return nil
    }
    private func pretendRecover(_ typed: String) -> VaultError? {
        do { _ = try RecoveryCode(typed: typed) } catch { return Self.plain(error) }
        set(.on); letIn()
        return nil
    }
    private func pretendConfirm(_ typed: String) -> VaultError? {
        if let e = pretendCheck(typed) { return e }
        works.newCode = nil; codeIsOlder = false; saveNeedsNewCode = false; works.accepted = false
        return nil
    }
    #endif
}
