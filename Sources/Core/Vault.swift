import CoreGraphics
import CryptoKit
import Foundation
import LocalAuthentication
import Security

// The encrypted vault: its file format, its two keys and an open session. VAULT.md explains the design.
// Everything here fails closed: a file that isn't exactly right gives an error and is never written over.

struct VaultError: LocalizedError, Equatable {
    /// `cancelled` means the person said no, so there's nothing to report to them.
    enum Kind { case other, cancelled, timedOut, nobody, typo, wrongCode, otherChip, damaged, newer, swapped, forged, missing, changed
        case olderCode      // the vault here is an older copy, which needs the code from back then
        case plainInUse     // the plain file holds keys, so a saved vault wasn't put in its place
        case exists         // there's already a file with that name
        case notAVault      // the chosen file isn't one
        case chipStuck      // the security chip doesn't answer until the Mac restarts
        case paused         // too many refused prompts just now
        case needsNewCode   // an older copy is open, whose code someone else may have
        case unreadable     // the file can't be read right now; its contents may be fine
    }
    let message: String, kind: Kind
    init(_ m: String, _ k: Kind = .other) { message = m; kind = k }
    var errorDescription: String? { message }

    static let cancelled = VaultError("That was cancelled, so nothing changed.", .cancelled)
    static let timedOut = VaultError("Nobody answered in time, so nothing changed.", .timedOut)
    static let nobody = VaultError("Touch ID isn't possible right now, because the screen is locked or nobody is signed in at this Mac.", .nobody)
    static let otherChip = VaultError("Touch ID isn't set up for this vault on this Mac yet. That's normal on a new Mac, or after this one was erased, reinstalled or repaired. Enter your recovery code once, and Touch ID works again.", .otherChip)
    static let damaged = VaultError("The vault file is damaged or was altered, so it wasn't opened and nothing was changed. Put vault.keydeck back from a backup.", .damaged)
    static let newer = VaultError("This vault was made by a newer KeyDeck. Update KeyDeck to open it. Nothing was changed.", .newer)
    static let swapped = VaultError("This isn't the vault KeyDeck last used. If you put it there yourself, unlock it with that vault's own recovery code. If you didn't, someone may have swapped the file, so put vault.keydeck back from a backup.", .swapped)
    static let forged = VaultError("This vault carries your vault's name but wasn't made by KeyDeck. Another program may have put it there. No keys were taken from it. Put vault.keydeck back from a backup.", .forged)
    static let unreadable = VaultError("The vault file can't be read right now. Another program may be using it, or KeyDeck isn't allowed to open it. That says nothing bad about your keys. Check again in a moment.", .unreadable)
    static let needsNewCode = VaultError("This is an older copy of your vault. Someone who has the old code could read keys you add now. Make a new recovery code first.", .needsNewCode)
    static let missing = VaultError("The vault file is gone. Put vault.keydeck back from a backup.", .missing)
    static let changed = VaultError("The vault was changed by another KeyDeck. Lock KeyDeck and open it again.", .changed)
    static let typo = VaultError("There's a typing mistake in that code. Check it against what you wrote down.", .typo)
    static let wrongCode = VaultError("That code is typed correctly, but it doesn't open this vault. If the vault came from a backup or a saved copy, use the code you had when that copy was made.", .wrongCode)
    static let olderCode = VaultError("This is an older copy of your vault, from before your newest recovery code. Use the code you had when this copy was made.", .olderCode)
    static let chipStuck = VaultError("This Mac's security chip isn't answering. Restart your Mac and try again, or unlock with your recovery code.", .chipStuck)
}

// MARK: - The two things only a real Mac and a real person can do

/// Stops a prompt that is on screen.
final class PromptStop: @unchecked Sendable {
    private let lock = NSLock()
    private var action: (() -> Void)?, stopped = false
    var isStopped: Bool { lock.withLock { stopped } }
    func whenStopped(_ a: @escaping () -> Void) {
        let now = lock.withLock { action = a; return stopped }
        if now { a() }
    }
    func stop() { lock.withLock { stopped = true; return action }?() }
}

/// Private keys that never leave the security chip. `blob` means something only to the chip that made it.
///
/// A blob that was altered can hang the Mac's chip service until a restart. So a blob reaches `agree` only after
/// `VaultFile.checkChipPart`, and only on the Mac that made it.
protocol ChipKeys: Sendable {
    /// Tells this Mac apart from others, without saying which one it is.
    func mac(_ id: UUID) -> Data
    func make() throws -> (blob: Data, publicKey: P256.KeyAgreement.PublicKey)
    /// Asks the person, then lets the chip do its part. Blocks until they answer.
    func agree(_ blob: Data, with other: P256.KeyAgreement.PublicKey, reason: String, stop: PromptStop) throws -> SharedSecret
}

/// The Secure Enclave. It refuses to use the key until Touch ID or the Mac's password was given, whatever the app says.
struct MacChip: ChipKeys {
    var quiet = false       // never shows a prompt; for checking that the chip refuses

    func mac(_ id: UUID) -> Data {
        var u = [UInt8](repeating: 0, count: 16), wait = timespec(tv_sec: 2, tv_nsec: 0)
        _ = gethostuuid(&u, &wait)
        return Data(SHA256.hash(data: Data("KeyDeck vault v1 mac".utf8) + id.bytes + u))
    }

    func make() throws -> (blob: Data, publicKey: P256.KeyAgreement.PublicKey) {
        guard SecureEnclave.isAvailable else { throw VaultError("The vault needs a Mac with a security chip.") }
        guard let rules = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, [.privateKeyUsage, .userPresence], nil),
              let k = try? SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: rules) else { throw VaultError("This Mac's security chip couldn't make a key. Check that your Mac has a password, then try again.") }
        return (k.dataRepresentation, k.publicKey)
    }

    func agree(_ blob: Data, with other: P256.KeyAgreement.PublicKey, reason: String, stop: PromptStop) throws -> SharedSecret {
        let c = LAContext(); c.localizedReason = reason; c.interactionNotAllowed = quiet
        stop.whenStopped { c.invalidate() }
        guard !stop.isStopped else { throw VaultError.cancelled }
        do { return try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: blob, authenticationContext: c).sharedSecretFromKeyAgreement(with: other) }
        catch { throw stop.isStopped ? .cancelled : Person.meaning(error) ?? VaultError.otherChip }
    }
}

/// Waits only so long for the chip. When it doesn't even answer after the prompt was taken away, it's stuck, and it isn't
/// asked again until this program starts anew: every further call would hang too.
final class PatientChip: ChipKeys, @unchecked Sendable {
    private let chip: ChipKeys, prompt: Double, quick: Double, grace: Double
    private let lock = NSLock()
    private var stuck = false
    init(_ chip: ChipKeys, prompt: Double = 60, quick: Double = 5, grace: Double = 3) { self.chip = chip; self.prompt = prompt; self.quick = quick; self.grace = grace }
    var isStuck: Bool { lock.withLock { stuck } }

    func mac(_ id: UUID) -> Data { chip.mac(id) }
    func make() throws -> (blob: Data, publicKey: P256.KeyAgreement.PublicKey) { try limited(quick, PromptStop()) { [chip] in try chip.make() } }
    func agree(_ blob: Data, with other: P256.KeyAgreement.PublicKey, reason: String, stop: PromptStop) throws -> SharedSecret {
        try limited(prompt, stop) { [chip] in try chip.agree(blob, with: other, reason: reason, stop: stop) }
    }

    private final class Answer<T>: @unchecked Sendable { let done = DispatchSemaphore(value: 0); var value: Result<T, Error>? }
    private func limited<T>(_ seconds: Double, _ stop: PromptStop, _ work: @escaping @Sendable () throws -> T) throws -> T {
        guard !isStuck else { throw VaultError.chipStuck }
        let a = Answer<T>(), end = DispatchTime.now() + seconds
        Thread.detachNewThread { a.value = Result { try work() }; a.done.signal() }
        while !stop.isStopped, DispatchTime.now() < end { if a.done.wait(timeout: min(end, .now() + 0.05)) == .success { return try a.value!.get() } }
        let late = !stop.isStopped
        stop.stop()
        guard a.done.wait(timeout: .now() + grace) == .success else { lock.withLock { stuck = true }; throw VaultError.chipStuck }
        throw late ? VaultError.timedOut : .cancelled
    }
}

enum Person {
    /// What a failed prompt means, or nil when it wasn't about the person.
    static func meaning(_ error: Error) -> VaultError? {
        let e = error as NSError
        if e.domain == "CryptoTokenKit", e.code == -4 { return .cancelled }      // TKError.canceledByUser
        if e.domain == NSOSStatusErrorDomain, [-128, Int(errSecAuthFailed)].contains(e.code) { return .cancelled }
        if e.domain == NSOSStatusErrorDomain, e.code == Int(errSecInteractionNotAllowed) { return .nobody }
        guard e.domain == LAError.errorDomain else { return (e.userInfo[NSUnderlyingErrorKey] as? Error).flatMap(meaning) }
        switch LAError.Code(rawValue: e.code) {
        case .notInteractive, .systemCancel: return .nobody
        case .passcodeNotSet, .touchIDNotAvailable, .touchIDNotEnrolled: return VaultError("Touch ID and the Mac's password aren't available, so nothing was opened.", .nobody)
        default: return .cancelled
        }
    }

    /// False on a locked screen and in a remote login, where a prompt would reach nobody, or the wrong person.
    static var isHere: Bool {
        var id = SecuritySessionId(), about = SessionAttributeBits()
        guard SessionGetInfo(callerSecuritySession, &id, &about) == errSecSuccess, about.contains(.sessionHasGraphicAccess),
              let s = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return s["CGSSessionScreenIsLocked"] as? Bool != true && s[kCGSessionOnConsoleKey as String] as? Bool != false
    }
}

// MARK: - Recovery code

/// 130 random bits and a 10-bit checksum as 28 characters. Leaves out I, L, O and U, which are easy to misread.
struct RecoveryCode {
    static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ".utf8), secretLength = 26, length = 28
    private let secret: [UInt8]      // 26 characters of the alphabet

    init() { secret = (0..<Self.secretLength).map { _ in Self.alphabet.randomElement()! } }      // the system's secure generator

    /// Accepts any case, spacing and dashes, and the letters people confuse.
    init(typed: String) throws {
        var c: [UInt8] = []
        for s in typed.precomposedStringWithCompatibilityMapping.uppercased().unicodeScalars {
            switch s {
            case "O": c.append(48)
            case "I", "L": c.append(49)
            case _ where s.isASCII && Self.alphabet.contains(UInt8(s.value)): c.append(UInt8(s.value))
            case _ where s.properties.isWhitespace || s.properties.generalCategory == .dashPunctuation || s.properties.generalCategory == .format || "_.\u{2212}".unicodeScalars.contains(s): continue
            default: throw VaultError.typo
            }
        }
        guard c.count == Self.length else { throw VaultError("A recovery code has \(Self.length) letters and numbers. This one has \(c.count).", .typo) }
        secret = Array(c.prefix(Self.secretLength))
        guard Self.check(secret) == Array(c.suffix(2)) else { throw VaultError.typo }
    }

    private static func check(_ s: [UInt8]) -> [UInt8] {
        let h = Array(SHA256.hash(data: Data("KeyDeck recovery code v1:".utf8) + s).prefix(2))
        return [alphabet[Int(h[0] >> 3)], alphabet[Int(h[0] & 7) << 2 | Int(h[1] >> 6)]]
    }

    /// Seven groups of four.
    var grouped: String {
        let all = secret + Self.check(secret)
        return stride(from: 0, to: Self.length, by: 4).map { String(decoding: all[$0..<$0 + 4], as: UTF8.self) }.joined(separator: "-")
    }

    /// The key this code stands for in one vault. In another vault it's another key.
    func key(for id: UUID) throws -> P256.KeyAgreement.PrivateKey {
        for n in UInt8(0)...9 {      // about one candidate in four billion isn't a valid key
            let raw = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: secret), salt: id.bytes, info: Data("KeyDeck vault v1 recovery key".utf8) + [n], outputByteCount: 32)
            if let k = raw.withUnsafeBytes({ try? P256.KeyAgreement.PrivateKey(rawRepresentation: $0) }) { return k }
        }
        throw VaultError.damaged
    }
}

extension UUID { var bytes: Data { withUnsafeBytes(of: uuid) { Data($0) } } }

// MARK: - File

/// `KEYDECKVAULT`, version (2 bytes), header length (4 bytes), header (JSON), then nonce, sealed text and tag.
struct VaultFile {
    struct Wrapped: Codable, Equatable { var ephemeral: Data, box: Data }
    struct Lock: Codable, Equatable {
        var blob: Data?         // only the chip has one
        var publicKey: Data
        var wrapped: Wrapped
        var mac: Data?          // only the chip: which Mac made it, as ChipKeys.mac
        var sum: Data?          // only the chip: SHA-256 of the rest, to notice damage before the chip sees any of it

        var digest: Data {
            var d = Data("KeyDeck vault v1 chip part".utf8)
            for part in [blob ?? Data(), publicKey, wrapped.ephemeral, wrapped.box, mac ?? Data()] {
                for shift in [24, 16, 8, 0] { d.append(UInt8(part.count >> shift & 255)) }
                d += part
            }
            return Data(SHA256.hash(data: d))
        }
        static func chip(_ k: (blob: Data, publicKey: P256.KeyAgreement.PublicKey), _ mac: Data, _ w: Wrapped) -> Lock {
            var l = Lock(blob: k.blob, publicKey: k.publicKey.x963Representation, wrapped: w, mac: mac); l.sum = l.digest; return l
        }
        func rewrapped(_ w: Wrapped) -> Lock { var l = self; l.wrapped = w; l.sum = l.digest; return l }
        /// Lengths, and points that are really on the curve.
        var isWhole: Bool {
            wrapped.box.count == 60 && [publicKey, wrapped.ephemeral].allSatisfy { $0.count == 65 && (try? P256.KeyAgreement.PublicKey(x963Representation: $0)) != nil }
        }
    }
    enum Move: String, Codable { case `in`, out }
    struct Header: Codable, Equatable {
        var id: UUID
        var names: [String]     // for listing and prompts while it's closed
        var saves: Int          // goes up with every save, so an older copy can be told apart
        var move: Move?         // set while keys are being moved, so a crash can be cleaned up
        var chip: Lock, recovery: Lock
    }

    static let magic = Data("KEYDECKVAULT".utf8), version: UInt16 = 1, limit = 16_000_000
    let header: Header
    fileprivate let head: Data      // every byte before the sealed part, exactly as in the file
    fileprivate let body: Data

    init(_ all: Data) throws {
        let all = Data(all), start = Self.magic.count + 6
        guard all.count <= Self.limit, all.count > start, all.prefix(Self.magic.count) == Self.magic else { throw VaultError.damaged }
        let v = UInt16(all[start - 6]) << 8 | UInt16(all[start - 5])
        guard v == Self.version else { throw v > Self.version ? VaultError.newer : .damaged }
        let n = all[start - 4..<start].reduce(0) { $0 << 8 | Int($1) }
        guard n <= all.count - start - 28, let h = try? JSONDecoder().decode(Header.self, from: all[start..<start + n]), h.chip.blob != nil, h.saves >= 0, h.saves < 1 << 50 else { throw VaultError.damaged }
        header = h; head = Data(all[..<(start + n)]); body = Data(all[(start + n)...])
    }

    /// Everything that can be checked without a key. For a file from elsewhere.
    func checkStructure() throws {
        guard header.chip.isWhole, header.recovery.isWhole, let b = header.chip.blob, (32...4096).contains(b.count), header.chip.sum == header.chip.digest else { throw VaultError.damaged }
    }

    /// Has to pass before the chip sees the blob. `noted` are the chip parts KeyDeck used for this vault; nil without a note.
    /// Passing says nothing about whether the vault is genuine: only `VaultMemory` does.
    func checkChipPart(_ chip: ChipKeys, noted: [Data]?) throws {
        let digest = header.chip.digest
        guard header.chip.sum != nil else { throw VaultError.otherChip }        // from before there was a sum, so it can't be checked
        if let noted, !noted.contains(digest) { throw header.chip.sum == digest ? VaultError.otherChip : .damaged }
        try checkStructure()
        guard header.chip.mac == chip.mac(header.id) else { throw VaultError.otherChip }
    }

    fileprivate func open(_ key: SymmetricKey) throws -> Data {
        guard let box = try? AES.GCM.SealedBox(combined: body), let text = try? AES.GCM.open(box, using: key, authenticating: head) else { throw VaultError.damaged }
        return text
    }

    fileprivate static func seal(_ text: Data, _ header: Header, _ key: SymmetricKey) throws -> Data {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let json = try? e.encode(header) else { throw VaultError.damaged }
        var head = magic + [UInt8(version >> 8), UInt8(version & 255)]
        for shift in [24, 16, 8, 0] { head.append(UInt8(json.count >> shift & 255)) }
        head += json
        guard let box = try AES.GCM.seal(text, using: key, authenticating: head).combined, head.count + box.count <= limit else { throw VaultError("That's too much for the vault to hold. Nothing was changed.") }
        return head + box
    }

    // MARK: wrapping the data key

    enum Purpose: String { case chip, recovery }

    private static func wrapKey(_ s: SharedSecret, _ p: Purpose, _ id: UUID, ephemeral: Data, to: Data) -> (key: SymmetricKey, context: Data) {
        let context = Data("KeyDeck vault v\(version) \(p.rawValue) ".utf8) + id.bytes
        return (s.hkdfDerivedSymmetricKey(using: SHA256.self, salt: ephemeral + to, sharedInfo: context, outputByteCount: 32), context)
    }

    fileprivate static func wrap(_ key: SymmetricKey, _ p: Purpose, _ id: UUID, to: P256.KeyAgreement.PublicKey) throws -> Wrapped {
        let e = P256.KeyAgreement.PrivateKey(), mine = e.publicKey.x963Representation
        let w = wrapKey(try e.sharedSecretFromKeyAgreement(with: to), p, id, ephemeral: mine, to: to.x963Representation)
        guard let box = try key.withUnsafeBytes({ try AES.GCM.seal($0, using: w.key, authenticating: w.context) }).combined else { throw VaultError.damaged }
        return Wrapped(ephemeral: mine, box: box)
    }

    /// `agree` turns the ephemeral key into the shared secret, in the chip or with the recovery key.
    fileprivate func unwrap(_ p: Purpose, _ agree: (P256.KeyAgreement.PublicKey) throws -> SharedSecret) throws -> SymmetricKey {
        let l = p == .chip ? header.chip : header.recovery
        guard l.isWhole, let e = try? P256.KeyAgreement.PublicKey(x963Representation: l.wrapped.ephemeral), let box = try? AES.GCM.SealedBox(combined: l.wrapped.box) else { throw VaultError.damaged }
        let w = Self.wrapKey(try agree(e), p, header.id, ephemeral: l.wrapped.ephemeral, to: l.publicKey)
        guard let raw = try? AES.GCM.open(box, using: w.key, authenticating: w.context) else { throw VaultError.damaged }
        return SymmetricKey(data: raw)
    }

    // MARK: ways in

    /// Asks for Touch ID. Blocks, so not on the main thread.
    func open(_ chip: ChipKeys, noted: [Data]?, reason: String, stop: PromptStop) throws -> (session: VaultSession, text: Data) {
        try checkChipPart(chip, noted: noted)
        return try enter(unwrap(.chip) { try chip.agree(header.chip.blob!, with: $0, reason: reason, stop: stop) })
    }

    func open(_ code: RecoveryCode) throws -> (session: VaultSession, text: Data) {
        let k = try code.key(for: header.id)
        guard k.publicKey.x963Representation == header.recovery.publicKey else { throw VaultError.wrongCode }
        return try enter(unwrap(.recovery) { try k.sharedSecretFromKeyAgreement(with: $0) })
    }

    private func enter(_ key: SymmetricKey) throws -> (session: VaultSession, text: Data) { (VaultSession(key, header.id), try open(key)) }

    // MARK: making and changing

    static func create(_ text: Data, _ chip: ChipKeys, _ code: RecoveryCode) throws -> (file: Data, session: VaultSession) {
        let id = UUID(), key = SymmetricKey(size: .bits256), c = try chip.make(), r = try code.key(for: id).publicKey
        let h = Header(id: id, names: names(text), saves: 1, move: .in,
                       chip: .chip(c, chip.mac(id), try wrap(key, .chip, id, to: c.publicKey)),
                       recovery: Lock(blob: nil, publicKey: r.x963Representation, wrapped: try wrap(key, .recovery, id, to: r)))
        return (try seal(text, h, key), VaultSession(key, id))
    }

    /// Two new copies of a new data key: one for a new code, one for the same chip. An old code then opens old copies only.
    func rekeyed(_ code: RecoveryCode) throws -> (header: Header, session: VaultSession) {
        let key = SymmetricKey(size: .bits256), r = try code.key(for: header.id).publicKey
        guard let c = try? P256.KeyAgreement.PublicKey(x963Representation: header.chip.publicKey) else { throw VaultError.damaged }
        var h = header
        h.chip = h.chip.rewrapped(try Self.wrap(key, .chip, h.id, to: c))
        h.recovery = Lock(blob: nil, publicKey: r.x963Representation, wrapped: try Self.wrap(key, .recovery, h.id, to: r))
        return (h, VaultSession(key, h.id))
    }

    static func names(_ text: Data) -> [String] { EnvText([UInt8](text)).keys().map(\.item.name) }
}

/// Holds the data key while the vault is open. After `close()` every copy of a KeyFile that uses it is locked too.
final class VaultSession: KeyCodec, @unchecked Sendable {
    let id: UUID
    let mark: Data          // made from the data key, so nobody without that key can make a vault that matches
    var previous: URL?      // where every save first puts the version it replaces
    private let lock = NSLock()
    private var key: SymmetricKey?

    fileprivate init(_ k: SymmetricKey, _ id: UUID) {
        key = k; self.id = id
        mark = HKDF<SHA256>.deriveKey(inputKeyMaterial: k, salt: id.bytes, info: Data("KeyDeck vault v1 mark".utf8), outputByteCount: 32).withUnsafeBytes { Data($0) }
    }

    func close() { lock.withLock { key = nil } }
    private func current() throws -> SymmetricKey {
        guard let k = lock.withLock({ key }) else { throw VaultError("KeyDeck is locked.", .cancelled) }
        return k
    }

    func read(_ file: Data?) throws -> Data {
        guard let file else { throw VaultError.missing }
        let f = try VaultFile(file), k = try current()
        guard f.header.id == id else { throw VaultError.changed }
        do { return try f.open(k) } catch { throw VaultError.changed }
    }

    /// Keeps the header of the file it replaces, apart from the names and the counter.
    func write(_ text: Data, over old: Data?) throws -> Data {
        guard let old else { throw VaultError.missing }
        return try write(text, VaultFile(old).header)
    }
    func write(_ text: Data, _ from: VaultFile.Header) throws -> Data {
        guard from.id == id else { throw VaultError.changed }
        var h = from; h.names = VaultFile.names(text); h.saves += 1
        return try VaultFile.seal(text, h, current())
    }
    func keep(_ old: Data) throws { if let previous { try PrivateFile.replace(old, at: previous); VaultStep.reach(.previousKept) } }
    /// For a new chip key, after the recovery code.
    func wrapped(for c: P256.KeyAgreement.PublicKey) throws -> VaultFile.Wrapped { try VaultFile.wrap(current(), .chip, id, to: c) }
}

/// Stands in for the session while the vault is closed.
struct ClosedVault: KeyCodec {
    func read(_ file: Data?) throws -> Data { throw VaultError("KeyDeck is locked.", .cancelled) }
    func write(_ text: Data, over old: Data?) throws -> Data { throw VaultError("KeyDeck is locked.", .cancelled) }
}

// MARK: - What KeyDeck remembers about its vault

/// Not secret. Lets the app and the `keydeck` command notice a vault that was swapped, forged or rolled back, and a chip part
/// that isn't exactly the one KeyDeck made. The file sits apart from the vault, so replacing the vault's folder doesn't replace this too.
struct VaultMemory {
    struct Seen: Codable, Equatable {
        var id: UUID, recovery: Data, mark: Data, saves: Int
        var chips: [Data]?      // digests of the chip parts this Mac made for it
        var code: Int?          // goes up with every new recovery code
        var pending: Bool?      // a new code that is being put in place
        var setup: Bool?        // a vault that is being put in place
        var copied: Int?        // `saves` when the person last saved a copy
        var copiedAt: Date?
        init(_ h: VaultFile.Header, _ s: VaultSession) { id = h.id; recovery = h.recovery.publicKey; mark = s.mark; saves = h.saves; chips = [h.chip.digest] }
        func matches(_ o: Seen) -> Bool { id == o.id && recovery == o.recovery && mark == o.mark }
        var number: Int { code ?? 0 }
    }
    /// older: an earlier save. olderCode: from before the newest recovery code.
    enum Known: Equatable { case never, yes, older, olderCode }
    static let most = 8
    let url: URL

    /// The vault in use comes first, then earlier states of it. Empty when there's no vault to remember.
    func load() throws -> [Seen] {
        guard let (d, _) = try PrivateFile.read(PrivateFile.target(of: url)) else { return [] }
        guard let s = try? JSONDecoder().decode([Seen].self, from: d), !s.isEmpty else { throw VaultError("KeyDeck's note about which vault is yours is damaged. Unlock with your recovery code.", .swapped) }
        return s
    }
    /// Only when it's certain that there's none, not when it can't be looked at.
    var isEmpty: Bool { access(url.path, F_OK) != 0 && errno == ENOENT }
    func save(_ s: [Seen]) throws {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .prettyPrinted]
        do { try PrivateFile.write(e.encode(s), to: url) } catch { throw VaultError("KeyDeck couldn't save its note about the vault in \(url.deletingLastPathComponent().path). \(error.localizedDescription)") }
    }
    func forget() throws {
        guard unlink(url.path) == 0 || errno == ENOENT else { throw VaultError("KeyDeck's note about the vault couldn't be removed.") }
    }

    /// Makes this the vault in use. Earlier states of the same vault stay known, so a backup of one can still be opened.
    func remember(_ h: VaultFile.Header, _ session: VaultSession) throws {
        var now = Seen(h, session)
        let old = (try? load()) ?? [], all = old.filter { $0.id == h.id }
        let was = all.first { $0.matches(now) }, last = was ?? all.first      // after a new code, the last copy is still the last copy
        now.copied = last?.copied; now.copiedAt = last?.copiedAt
        now.code = was?.code ?? (all.map(\.number).max().map { $0 + 1 } ?? 0)
        let rest = all.filter { !$0.matches(now) && $0.pending != true }.sorted { $0.number > $1.number }
        let new = [now] + rest.prefix(Self.most - 1)
        if new != old { try save(new) }
    }

    /// The person has a copy of the vault as it is now.
    func copied(_ saves: Int, at: Date = .now) throws {
        var s = try load()
        guard !s.isEmpty else { return }
        s[0].copied = saves; s[0].copiedAt = at
        try save(s)
    }

    private func entry(_ h: VaultFile.Header, _ s: [Seen]) -> Seen? { s.first { $0.id == h.id && $0.recovery == h.recovery.publicKey } }
    /// Before asking for Touch ID: is this a vault KeyDeck knows? Gives the chip parts that belong to it, or nil without a note.
    @discardableResult func check(_ h: VaultFile.Header) throws -> [Data]? {
        let s = try load()
        guard !s.isEmpty else { return nil }
        guard let e = entry(h, s) else { throw VaultError.swapped }
        return e.chips ?? []
    }
    /// After it opened, and before anything in it is shown or used.
    func check(_ h: VaultFile.Header, _ session: VaultSession) throws -> Known {
        try check(h)
        let s = try load(), now = Seen(h, session)
        guard !s.isEmpty else { return .never }
        guard let was = s.first(where: { $0.matches(now) }) else { throw VaultError.forged }
        if needsOlderCode(h, s) { return .olderCode }
        return now.saves < was.saves ? .older : .yes
    }
    func needsOlderCode(_ h: VaultFile.Header, _ s: [Seen]? = nil) -> Bool {
        let s = s ?? (try? load()) ?? []
        guard let e = entry(h, s), e.pending != true else { return false }
        return s.contains { $0.id == h.id && $0.pending != true && $0.number > e.number }
    }
}

enum VaultStep: String, CaseIterable {
    case pendingWritten, proven, noted, vaultInPlace, plainSetAside, plainCompared, plainDeleted, remembered, inDone
    case markedOut, plainWritten, plainChecked, forgotten, previousDeleted, vaultDeleted
    case newCodeRemembered, newCodeWritten, newCodeDone
    case previousKept, keyDeleted, incomingWritten, copyInPlace, oldNamed

    #if VAULT_TESTS
    nonisolated(unsafe) static var reached: (VaultStep) -> Void = { _ in }
    #endif
    /// Tests stop the program here. In the app this does nothing.
    @inline(__always) static func reach(_ s: VaultStep) {
        #if VAULT_TESTS
        reached(s)
        #endif
    }
}

// MARK: - Shared by the app and the command

/// Where the real files are. The home folder comes from the user account, not from an environment variable.
struct RealPaths {
    let plain: KeyFile, vault: URL, memory: VaultMemory, prompts: PromptLog

    #if PRACTICE
    /// practice.sh builds a copy with made-up keys that keeps everything in one folder of its own. Never shipped.
    static let app = "local.keydeck.practice"
    static let home = account.appendingPathComponent("KeyDeck Practice", isDirectory: true)
    #else
    static let app = "local.keydeck.app"
    static let home = account
    #endif
    private static let account = getpwuid(getuid()).map { URL(fileURLWithPath: String(cString: $0.pointee.pw_dir), isDirectory: true) } ?? FileManager.default.homeDirectoryForCurrentUser

    init() {
        let home = Self.home
        plain = KeyFile(url: home.appendingPathComponent(".secrets/keys.env"), notesURL: home.appendingPathComponent(".claude/CLAUDE.md"))
        vault = home.appendingPathComponent("Library/Application Support/KeyDeck/vault.keydeck")
        memory = VaultMemory(url: home.appendingPathComponent("Library/Preferences/local.keydeck.vault.json"))
        prompts = PromptLog(url: vault.deletingLastPathComponent().appendingPathComponent("prompts.json"))
    }
}

/// Shared by every `keydeck` that runs. Lets one ask at a time, and pauses after two refusals, so a program can't wear a person down.
struct PromptLog {
    private struct Log: Codable { var refused: [Double] = [], until: Double?, stuck: String? }
    static let window = 60.0, pause = 30.0
    let url: URL
    var now: () -> Double = { Date().timeIntervalSince1970 }

    /// Changes with every restart of the Mac.
    static let boot: String = {
        var n = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &n, nil, 0) == 0, n > 1 else { return "?" }
        var b = [CChar](repeating: 0, count: n)
        return sysctlbyname("kern.bootsessionuuid", &b, &n, nil, 0) == 0 ? String(cString: b) : "?"
    }()

    private func load() -> Log { (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Log.self, from: $0) } ?? Log() }
    private func save(_ l: Log) { if let d = try? JSONEncoder().encode(l) { try? PrivateFile.write(d, to: url) } }

    /// Waits for other prompts to be answered, then runs `ask`. A prompt counts as refused until it's approved, so stopping
    /// keydeck in the middle of one doesn't get around the pause.
    func turn<T>(wait: Double, _ ask: () throws -> T) throws -> T {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let lock = open(url.path + ".lock", O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600), end = DispatchTime.now() + wait
        defer { if lock >= 0 { close(lock) } }
        while lock >= 0, flock(lock, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK || errno == EINTR else { break }
            if DispatchTime.now() > end { throw VaultError("Another Touch ID prompt from keydeck is still open.", .timedOut) }
            usleep(20_000)
        }
        var l = load(); let t = now()
        if l.stuck == Self.boot { throw VaultError.chipStuck }
        if let u = l.until, u > t, u <= t + Self.pause { throw VaultError("Two requests were just turned down or not answered, so keydeck waits before asking again. Try again in \(Int((u - t).rounded(.up))) seconds, and only if the person wants this.", .paused) }
        let before = l.refused.filter { $0 <= t && $0 > t - Self.window }
        l = Log(refused: before + [t], until: before.isEmpty ? nil : t + Self.pause)       // in case this program is stopped before it can say more
        save(l)
        do {
            let r = try ask()
            save(Log())
            return r
        } catch {
            switch (error as? VaultError)?.kind {
            case .cancelled, .timedOut: l = before.isEmpty ? Log(refused: [now()]) : Log(until: now() + Self.pause)
            case .chipStuck: l = Log(refused: before, stuck: Self.boot)
            default: l = Log(refused: before)
            }
            save(l)
            throw error
        }
    }
    func chipHangs() { var l = load(); l.stuck = Self.boot; save(l) }
    /// The chip answered the app, so it works again.
    func chipWorks() { if load().stuck != nil { save(Log()) } }
}

enum Hardening {
    /// CFNETWORK_DIAGNOSTICS makes the system write requests, with the keys in them, to its log. It's read before the first connection.
    static func quietNetwork() { for e in ProcessInfo.processInfo.environment.keys where e.hasPrefix("CFNETWORK_") { unsetenv(e) } }

    /// No debugger may attach, and a crash leaves no copy of the memory on disk. Programs started from here inherit the second.
    static func start() {
        quietNetwork()
        typealias Trace = @convention(c) (CInt, pid_t, UnsafeMutableRawPointer?, CInt) -> CInt
        if let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "ptrace") { _ = unsafeBitCast(f, to: Trace.self)(31, 0, nil, 0) }      // PT_DENY_ATTACH
        var l = rlimit()
        if getrlimit(RLIMIT_CORE, &l) == 0 { l.rlim_cur = 0; setrlimit(RLIMIT_CORE, &l) }
    }
}
