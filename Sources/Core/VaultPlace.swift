import CryptoKit
import Foundation

// Moves keys between the plain file and the vault. Each step leaves a working plain file or a proven vault on disk,
// so KeyDeck can be stopped anywhere. `sortOut` finishes or undoes what was left, on the next launch and the next unlock.
//
//   In:   vault.keydeck.new written > proven > noted > renamed to vault.keydeck, marked "in" > plain file set aside > compared > deleted > mark removed
//   Out:  vault marked "out" > plain file written > compared > note forgotten > previous version deleted > vault deleted
//   Copy: written as vault.incoming.keydeck > traded with vault.keydeck in one step > the old vault gets a dated name

/// A plain keys file found while the vault is on, compared with the vault.
struct PlainFile: Equatable {
    let url: URL, bytes: Data
    var new: [KeyEntry] = [], clashes: [KeyEntry] = []
    var unread: [Int] = []          // lines that hold something KeyDeck can't account for
    var isText = true
}

struct VaultPlace: @unchecked Sendable {      // constants only
    let vault: URL
    let plain: KeyFile
    let memory: VaultMemory
    let chip: ChipKeys
    var prompts: PromptLog?

    private var plainTarget: URL { PrivateFile.target(of: plain.url) }
    private var plainFolder: URL { plainTarget.deletingLastPathComponent() }
    /// Where the vault really is, when someone put a link there.
    var vaultFile: URL { PrivateFile.target(of: vault) }
    private var folder: URL { vaultFile.deletingLastPathComponent() }
    var pending: URL { folder.appendingPathComponent("vault.keydeck.new") }
    var previous: URL { folder.appendingPathComponent("vault.previous.keydeck") }
    var incoming: URL { folder.appendingPathComponent("vault.incoming.keydeck") }
    var aside: URL { plainFolder.appendingPathComponent(".\(plainTarget.lastPathComponent).keydeck-moving") }

    static func exists(_ u: URL) -> Bool { var s = stat(); return lstat(u.path, &s) == 0 }
    /// Also true when it can't be looked at, so that isn't taken for a vault that's gone.
    var hasVault: Bool { var s = stat(); return lstat(vaultFile.path, &s) == 0 || errno != ENOENT && errno != ENOTDIR }
    var hasPlain: Bool { Self.exists(plainTarget) }

    func read() throws -> VaultFile {
        guard let (d, _) = try PrivateFile.read(vaultFile) else { throw VaultError.missing }
        return try VaultFile(d)
    }
    /// Only a file this session can open, so its header is known to be genuine.
    func read(_ session: VaultSession) throws -> VaultFile {
        guard let (d, _) = try PrivateFile.read(vaultFile) else { throw VaultError.missing }
        _ = try session.read(d)
        return try VaultFile(d)
    }
    func file(_ codec: KeyCodec) -> KeyFile {
        (codec as? VaultSession)?.previous = previous
        return KeyFile(url: vault, notesURL: plain.notesURL, codec: codec)
    }
    /// Whether the chip may be asked about this vault. Throws why not.
    func ready(_ f: VaultFile) throws { try f.checkChipPart(chip, noted: memory.check(f.header)) }
    func open(_ f: VaultFile, _ reason: String, _ stop: PromptStop) throws -> (session: VaultSession, text: Data) {
        do {
            let r = try f.open(chip, noted: memory.check(f.header), reason: reason, stop: stop)
            prompts?.chipWorks()
            return r
        } catch let e as VaultError where e.kind == .chipStuck { prompts?.chipHangs(); throw e }
    }
    func plainBytes() throws -> Data? { try PrivateFile.read(plainTarget)?.0 }

    private func remove(_ u: URL) throws {
        guard unlink(u.path) == 0 || errno == ENOENT else { throw VaultError("\(u.lastPathComponent) couldn't be deleted: \(String(cString: strerror(errno))).") }
    }

    // MARK: after a crash

    /// Needs no key. Undoes a move that hadn't been proven, and says whether a vault is there.
    /// Throws `.missing` when KeyDeck knows of a vault that isn't there.
    func sortOut() throws -> Bool {
        try? remove(pending)
        // From a copy that was being put in place. It may be the vault from before, so it's kept.
        if Self.exists(incoming) { setAside(incoming) }
        PrivateFile.sweep(plainFolder)      // a save that was cut short may have left a readable copy, also from before the vault
        if hasVault { return true }
        if Self.exists(aside), !hasPlain { _ = renamex_np(aside.path, plainTarget.path, UInt32(RENAME_EXCL)) }
        guard !memory.isEmpty else { return false }
        // Noted, but never put in place, so the plain file was never touched.
        if let s = try? memory.load(), s.allSatisfy({ $0.setup == true }) { try memory.forget(); return false }
        throw VaultError.missing
    }

    /// The version before the last save belongs to this vault only while the same code opens it. One that's newer, or from
    /// another vault, gets a name of its own instead of being deleted.
    func matchPrevious(_ h: VaultFile.Header) {
        guard let (d, _) = try? PrivateFile.read(previous) else { return }
        if let p = try? VaultFile(d).header {
            if p.id == h.id, p.recovery.publicKey == h.recovery.publicKey, p.saves <= h.saves { return }
            let s = (try? memory.load()) ?? []
            func number(_ x: VaultFile.Header) -> Int? { s.first { $0.id == x.id && $0.recovery == x.recovery.publicKey }?.number }
            if p.id == h.id, let a = number(p), let b = number(h), a < b { try? remove(previous); return }
        }
        setAside(previous)
    }

    /// The vault files KeyDeck set aside, oldest first.
    func keptVaults() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix("vault.kept ") && $0.hasSuffix(".keydeck") }.sorted()
            .map { folder.appendingPathComponent($0) }.filter { var s = stat(); return lstat($0.path, &s) == 0 && s.st_mode & S_IFMT == S_IFREG }
    }

    /// A deleted key shouldn't live on in the version before. True when that one has a name the vault doesn't have any more.
    func previousHasDeleted(_ h: VaultFile.Header) -> Bool {
        guard let (d, _) = try? PrivateFile.read(previous), let p = try? VaultFile(d).header else { return false }
        return p.id == h.id && p.saves < h.saves && !Set(p.names).isSubset(of: h.names)
    }

    /// Gives a vault file a dated name of its own, next to the vault.
    @discardableResult func setAside(_ u: URL) -> URL? {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let name = "vault.kept \(f.string(from: .now))"
        for n in 1...50 {
            let to = folder.appendingPathComponent(name + (n == 1 ? "" : " \(n)") + ".keydeck")
            if renamex_np(u.path, to.path, UInt32(RENAME_EXCL)) == 0 { return to }
            if errno == ENOTSUP || errno == EINVAL, !Self.exists(to), rename(u.path, to.path) == 0 { return to }
            guard errno == EEXIST || Self.exists(to) else { return nil }
        }
        return nil
    }

    /// After the vault opened. Returns false when a move out was finished, so the plain file is the one in use.
    func sortOut(_ session: VaultSession, _ text: Data, _ move: VaultFile.Move?) throws -> Bool {
        if Self.exists(aside) {
            if try PrivateFile.read(aside)?.0 == text { try remove(aside) }
            else if !hasPlain { _ = renamex_np(aside.path, plainTarget.path, UInt32(RENAME_EXCL)) }
        }
        guard let move else { return true }
        try? PrivateFile.alone(in: plainFolder) { PrivateFile.removeLeftovers(plainFolder, olderThan: -2) }
        if hasPlain, try plainBytes() == text {
            if move == .out { try finishOut(); return false }
            _ = try deletePlain(text)
        }
        // Not there, or edited since: then it isn't part of the move any more, and the person decides about it.
        try unmark(session)
        return true
    }

    private func mark(_ m: VaultFile.Move?, _ session: VaultSession) throws {
        try PrivateFile.update(vault) { old in
            guard let old else { throw VaultError.missing }
            let text = try session.read(old)
            var h = try VaultFile(old).header; h.move = m
            return try session.write(text, h)
        }
    }
    private func unmark(_ session: VaultSession) throws { try mark(nil, session) }

    // MARK: in

    /// Seals the plain file's exact bytes next to where the vault will be. No plain file counts as an empty one.
    func build(_ code: RecoveryCode) throws -> (file: Data, session: VaultSession) {
        let text = try plainBytes() ?? Data()
        _ = try KeyFile.text(text)
        return try VaultFile.create(text, chip, code)
    }
    func keep(_ file: Data) throws {
        guard !hasVault else { throw VaultError("There's already a vault here. Lock KeyDeck and open it again.") }
        try? remove(pending)
        try PrivateFile.write(file, to: pending)
        chmod(vault.deletingLastPathComponent().path, 0o700)
        VaultStep.reach(.pendingWritten)
    }

    /// `texts` is what each way in gave. Puts the vault in place, then removes the plain file. Throws with everything undone.
    /// Returns true when the plain file has a second name on the disk, which KeyDeck can't find.
    func moveIn(_ file: Data, _ session: VaultSession, _ texts: [Data]) throws -> Bool {
        let startOver = VaultError("Your keys file changed while the vault was being set up, so nothing was moved. Start again to get a new code.", .changed)
        guard try PrivateFile.read(pending)?.0 == file else { throw VaultError("The new vault was changed by another program before it was finished, so nothing was moved. Start again to get a new code.", .changed) }
        let now = try plainBytes()
        guard !texts.isEmpty, texts.allSatisfy({ $0 == now ?? Data() }) else { throw startOver }
        try PrivateFile.settle(pending)
        VaultStep.reach(.proven)
        let header = try VaultFile(file).header
        var note = VaultMemory.Seen(header, session); note.setup = true
        do { try memory.save([note]) } catch { throw VaultError(error.localizedDescription + " Nothing was moved.") }
        VaultStep.reach(.noted)
        guard renamex_np(pending.path, vaultFile.path, UInt32(RENAME_EXCL)) == 0 else { let e = errno; try? memory.forget(); throw VaultError("The vault couldn't be put in place: \(String(cString: strerror(e))).") }
        VaultStep.reach(.vaultInPlace)
        var twoNames = false
        do {
            try PrivateFile.settle(vaultFile)
            if now != nil {
                guard let two = try deletePlain(texts[0]) else { throw startOver }
                twoNames = two
            } else if hasPlain { throw startOver }
        } catch {
            // The plain file is still whole, so the vault that was never used goes again.
            if hasPlain || now == nil { try? remove(vaultFile); try? memory.forget() }
            throw error
        }
        VaultStep.reach(.plainDeleted)
        // The vault is the only copy now, so nothing below may undo the move. The next unlock repeats what fails here.
        try? memory.remember(header, session)
        VaultStep.reach(.remembered)
        try? unmark(session)
        backUp(session)
        VaultStep.reach(.inDone)
        return twoNames
    }

    /// Makes the version before the last save the same as the vault, when there's none yet or its Touch ID key is out of date.
    func backUp(_ session: VaultSession) {
        if let h = try? read(session).header { matchPrevious(h) }      // another vault's earlier version isn't written over
        try? PrivateFile.alone(in: folder) {
            guard let d = try PrivateFile.read(vaultFile)?.0 else { return }
            _ = try session.read(d)
            try PrivateFile.replace(d, at: previous)
        }
    }

    /// Deletes the plain file only if it still holds exactly `text`. Moves it out of the way first, so a program that
    /// saves at that moment makes a new file, instead of losing its change. Nil when it held something else and was put back.
    private func deletePlain(_ text: Data) throws -> Bool? {
        let target = plainTarget, aside = aside
        return try PrivateFile.alone(in: plainFolder) {
            guard renamex_np(target.path, aside.path, UInt32(RENAME_EXCL)) == 0 else {
                if errno == EEXIST { throw VaultError("\(aside.lastPathComponent) is in the way in the keys folder. Move it somewhere else first.") }
                throw VaultError("The keys file couldn't be removed: \(String(cString: strerror(errno))).")
            }
            VaultStep.reach(.plainSetAside)
            usleep(1000)        // a program that opened it just before may still be writing
            var s = stat()
            guard let held = try? PrivateFile.read(aside)?.0, held == text, lstat(aside.path, &s) == 0 else {
                if renamex_np(aside.path, target.path, UInt32(RENAME_EXCL)) != 0 { throw VaultError("The keys file changed while it was being moved. The earlier version is in \(aside.lastPathComponent) in the same folder.") }
                return nil
            }
            VaultStep.reach(.plainCompared)
            do { try remove(aside) } catch { _ = renamex_np(aside.path, target.path, UInt32(RENAME_EXCL)); throw error }
            PrivateFile.removeLeftovers(plainFolder, olderThan: -2)
            return s.st_nlink > 1
        }
    }

    // MARK: out

    /// Writes the plain file back, checks it, then removes the vault.
    func moveOut(_ session: VaultSession) throws {
        guard !hasPlain else { throw VaultError("There's already a plain keys file. Move its keys into the vault or delete it, then try again.") }
        try mark(.out, session)
        VaultStep.reach(.markedOut)
        let text = try session.read(PrivateFile.read(vaultFile)?.0)
        var wrote = false
        do {
            try PrivateFile.update(plain.url) { old in
                guard old == nil else { throw VaultError("Another program just made a plain keys file. Move its keys into the vault or delete it, then try again.") }
                return text
            }
            wrote = true
            VaultStep.reach(.plainWritten)
            try PrivateFile.settle(plainTarget)
            guard try plainBytes() == text, try session.read(PrivateFile.read(vaultFile)?.0) == text else { throw VaultError("The vault changed while it was being turned off, so it's still on. Try again.") }
        } catch {
            if wrote { _ = try? deletePlain(text) }
            try? unmark(session)
            throw error
        }
        VaultStep.reach(.plainChecked)
        try finishOut()
    }
    private func finishOut() throws {
        try memory.forget()
        VaultStep.reach(.forgotten)
        try remove(previous)
        VaultStep.reach(.previousDeleted)
        // First the file itself, then the link that led to it.
        let link = vault
        try remove(vaultFile)
        try remove(link)
        VaultStep.reach(.vaultDeleted)
    }

    // MARK: a new code, or a new chip

    func use(_ h: VaultFile.Header, _ new: VaultSession, instead old: VaultSession) throws {
        let was = try memory.load()
        var next = VaultMemory.Seen(h, new); next.pending = true; next.copied = was.first?.copied; next.copiedAt = was.first?.copiedAt; next.code = (was.map(\.number).max() ?? 0) + 1
        // Both are known until the file is swapped, so a crash on either side leaves a vault KeyDeck recognizes.
        try memory.save(was + [next])
        VaultStep.reach(.newCodeRemembered)
        var kept = h
        do {
            try PrivateFile.update(vault) { file in
                let text = try old.read(file)
                kept.saves = try VaultFile(file!).header.saves
                return try new.write(text, kept)
            }
        } catch {
            try? was.isEmpty ? memory.forget() : memory.save(was)
            throw error
        }
        VaultStep.reach(.newCodeWritten)
        kept.saves += 1
        try? memory.remember(kept, new)
        backUp(new)         // so nothing the old code opens is left here
        VaultStep.reach(.newCodeDone)
    }

    /// The code opened this vault, on a Mac whose chip can't. Gives the vault a key in this chip.
    func adopt(_ session: VaultSession) throws {
        let c = try chip.make(), wrapped = try session.wrapped(for: c.publicKey)
        try PrivateFile.update(vault) { old in
            let text = try session.read(old)
            var h = try VaultFile(old!).header
            h.chip = .chip(c, chip.mac(h.id), wrapped)
            return try session.write(text, h)
        }
        backUp(session)
    }

    // MARK: plain copies

    /// The plain file that shouldn't be there, or nil, compared with what's in the vault.
    func stray(_ mine: [KeyEntry], unclear: [String] = []) -> PlainFile? {
        guard hasPlain else { return nil }
        guard let d = try? plainBytes(), let text = try? KeyFile.text(d) else { return PlainFile(url: plain.url, bytes: (try? plainBytes()) ?? Data(), unread: [1], isText: false) }
        let have = Dictionary(mine.map { ($0.name, $0.value) }, uniquingKeysWith: { $1 })
        var p = PlainFile(url: plain.url, bytes: d), last: [String: String] = [:]
        for k in text.keys() { last[k.item.name] = k.item.value }
        var seen = Set<String>()
        for s in text.segments {
            let first = s.line, lines = s.bytes.split(separator: 10, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
            // In doubt, the line counts as something that would be lost.
            guard s.items.count == 1, let item = s.items.first, item.block == nil, s.touches.isEmpty, let v = item.value else {
                for (n, l) in lines.enumerated() where !l.isEmpty && !(s.items.isEmpty && s.touches.isEmpty && Self.isPlainComment(l)) { p.unread.append(first + n) }
                continue
            }
            let after = String(decoding: s.bytes[min(item.span.upperBound, s.bytes.count)...], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if !after.isEmpty, !Self.isPlainComment(after) { p.unread.append(first); continue }
            if have[item.name] == v || v.isEmpty { continue }
            // Set twice: only the last one counts, so an earlier value would be lost. And some values can't be written back exactly.
            guard last[item.name] == v, v == v.trimmingCharacters(in: .whitespacesAndNewlines), !v.contains("'"), !v.contains(where: \.isNewline) else { p.unread.append(first); continue }
            guard seen.insert(item.name).inserted else { continue }
            let e = KeyEntry(name: item.name, value: v)
            if have[e.name] == nil, !unclear.contains(e.name) { p.new.append(e) } else { p.clashes.append(e) }
        }
        return p
    }

    /// A comment that holds no key: no NAME=value or NAME: value, and nothing that looks like a key by itself.
    static func isPlainComment(_ line: String) -> Bool {
        guard line.hasPrefix("#") else { return false }
        let t = line.drop { $0 == "#" || $0.isWhitespace }
        if t.range(of: "[A-Za-z0-9_.-]\\s*(=\\s*\\S|:\\s*[^\\s/]\\S{5,}\\s*$)", options: .regularExpression) != nil { return false }
        if KeyImport.looksLikeKey(String(t)) { return false }
        return !t.split(whereSeparator: \.isWhitespace).contains { w in
            w.count >= 16 && !w.contains("://") && !w.hasPrefix("/") && !w.hasPrefix("~") && w.contains(where: \.isNumber) && w.contains(where: \.isLetter)
        }
    }

    /// True when the plain file holds nothing but blank lines and plain comments.
    func plainIsEmpty() throws -> Bool {
        guard hasPlain else { return true }
        guard let d = try plainBytes(), let t = String(validating: d, as: UTF8.self) else { return false }
        return t.split(whereSeparator: \.isNewline).allSatisfy { let l = $0.trimmingCharacters(in: .whitespaces); return l.isEmpty || Self.isPlainComment(l) }
    }

    /// True when it was still the same file and is gone now.
    func deleteStray(_ p: PlainFile) throws -> Bool { try deletePlain(p.bytes) != nil }

    /// Files next to the plain one that hold one of these keys, or an older value under the same name.
    func copies(of mine: [KeyEntry]) -> [URL] {
        let names = Set(mine.map(\.name)), values = mine.map { Data($0.value.utf8) }.filter { $0.count >= LeakScanner.minLength }
        let all = ((try? FileManager.default.contentsOfDirectory(atPath: plainFolder.path)) ?? []).sorted().prefix(500)
        return all.map { plainFolder.appendingPathComponent($0) }.filter { u in
            var s = stat()
            guard u != plainTarget, lstat(u.path, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_size > 0, s.st_size <= 5_000_000,
                  s.st_flags & UInt32(SF_DATALESS) == 0, let d = try? Data(contentsOf: u), !d.starts(with: VaultFile.magic) else { return false }
            if values.contains(where: { d.range(of: $0) != nil }) { return true }
            guard s.st_size <= 200_000, let t = try? KeyFile.text(d) else { return false }
            return t.keys().contains { names.contains($0.item.name) }
        }
    }

    // MARK: copies of the vault

    /// The version before the last save, if it's one of the person's own by KeyDeck's note.
    func previousVersion() -> (file: VaultFile, bytes: Data, date: Date)? {
        guard let (d, at) = try? PrivateFile.read(previous), let f = try? VaultFile(d), (try? f.checkStructure()) != nil, (try? memory.check(f.header)) != nil, !memory.isEmpty else { return nil }
        return (f, d, Date(timeIntervalSince1970: Double(at.seconds)))
    }

    /// Reads a file someone chose, once, without trusting anything about it.
    static func readChosen(_ url: URL) throws -> Data {
        let name = url.lastPathComponent, fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ELOOP { throw VaultError("\(name) is a link. Choose the file it leads to.", .notAVault) }
            throw VaultError("\(name) couldn't be read: \(String(cString: strerror(errno))).", errno == EACCES || errno == EPERM ? .other : .notAVault)
        }
        defer { close(fd) }
        func look() throws -> (stat, PrivateFile.Stamp) { var s = stat(); guard fstat(fd, &s) == 0 else { throw VaultError("\(name) couldn't be read.") }; return (s, .init(s)) }
        let (s, before) = try look()
        guard s.st_mode & S_IFMT == S_IFREG else { throw VaultError("\(name) isn't a file. Choose a copy of vault.keydeck.", .notAVault) }
        guard s.st_size <= VaultFile.limit else { throw VaultError("\(name) is too big to be a KeyDeck vault.", .notAVault) }
        var d = Data(count: Int(s.st_size) + 1), n = 0
        while n < d.count {
            let got = d.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress! + n, $0.count - n) }
            if got < 0 { if errno == EINTR { continue }; throw VaultError("\(name) couldn't be read: \(String(cString: strerror(errno))).") }
            if got == 0 { break }
            n += got
        }
        VaultPlace.whileReading()
        guard n == Int(s.st_size), try look().1 == before else { throw VaultError("\(name) changed while it was being read. Try again in a moment.", .changed) }
        return d.prefix(n)
    }
    #if VAULT_TESTS
    nonisolated(unsafe) static var whileReading: () -> Void = {}
    #else
    @inline(__always) private static func whileReading() {}
    #endif

    /// Puts another vault in place in one step. The one that was there gets a dated name. The new one isn't trusted by this:
    /// opening it goes through the same checks as always.
    func install(_ bytes: Data) throws {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try PrivateFile.alone(in: folder, until: DispatchTime.now().uptimeNanoseconds + 2_000_000_000) {
            if Self.exists(incoming), setAside(incoming) == nil { throw VaultError("\(incoming.lastPathComponent) is in the way. Move it somewhere else first.") }
            try PrivateFile.fresh(bytes, at: incoming)
            VaultStep.reach(.incomingWritten)
            let target = vaultFile
            func fail() -> VaultError { let e = errno; try? remove(incoming); return VaultError("The vault couldn't be put in place: \(String(cString: strerror(e))).") }
            if hasVault {
                guard renamex_np(incoming.path, target.path, UInt32(RENAME_SWAP)) == 0 else { throw fail() }
                VaultStep.reach(.copyInPlace)
                setAside(incoming)          // it holds the old one now; if this fails, the next launch does it
                VaultStep.reach(.oldNamed)
            } else {
                guard renamex_np(incoming.path, target.path, UInt32(RENAME_EXCL)) == 0 else { throw fail() }
                VaultStep.reach(.copyInPlace)
            }
            try? PrivateFile.settle(target)
        }
    }

    /// Writes the encrypted vault somewhere else, and reads it back.
    /// Returns which save it is a copy of.
    func saveCopy(_ session: VaultSession, to url: URL, replacing: Bool) throws -> Int {
        guard let bytes = try PrivateFile.read(vaultFile)?.0 else { throw VaultError.missing }
        _ = try session.read(bytes)
        let to = url.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(url.lastPathComponent), name = url.lastPathComponent
        var s = stat(), own = stat(), dir = stat(), ours = stat()
        guard stat(to.deletingLastPathComponent().path, &dir) == 0 else { throw VaultError("That folder isn't there any more.") }
        guard stat(folder.path, &ours) != 0 || dir.st_ino != ours.st_ino || dir.st_dev != ours.st_dev else { throw VaultError("That's KeyDeck's own folder. Choose another place, best on another disk.") }
        if lstat(to.path, &s) == 0 {
            guard s.st_mode & S_IFMT == S_IFREG else { throw VaultError("\(name) is a folder or a link. Choose another name.") }
            guard lstat(vaultFile.path, &own) != 0 || s.st_ino != own.st_ino || s.st_dev != own.st_dev else { throw VaultError("That's the vault itself. Choose another name.") }
            guard replacing else { throw VaultError("There's already a file called \(name). Choose another name.", .exists) }
        }
        let tmp = to.deletingLastPathComponent().appendingPathComponent(".keydeck-" + UUID().uuidString)
        defer { unlink(tmp.path) }
        try PrivateFile.fresh(bytes, at: tmp)
        guard try Data(contentsOf: tmp) == bytes else { throw VaultError("The copy didn't come out right, so it was deleted. Try another disk.") }
        if replacing { guard rename(tmp.path, to.path) == 0 else { throw VaultError("The copy couldn't be saved: \(String(cString: strerror(errno))).") } }
        else if renamex_np(tmp.path, to.path, UInt32(RENAME_EXCL)) != 0 {
            if errno == EEXIST { throw VaultError("There's already a file called \(name). Choose another name.", .exists) }
            try PrivateFile.fresh(bytes, at: to)        // a disk that can't do it in one step
        }
        guard let back = try? Data(contentsOf: to), back == bytes, (try? session.read(back)) != nil else { throw VaultError("The copy couldn't be read back, so don't rely on it. Try another disk.") }
        try? PrivateFile.settle(to)
        return try VaultFile(bytes).header.saves
    }
}
