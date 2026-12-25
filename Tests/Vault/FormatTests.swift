import CommonCrypto
import CryptoKit
import Foundation
import Security

// The file format, checked against a second implementation that shares no code with KeyDeck, and against every kind of damage.

let sample = "# mine\nexport A_KEY=\"fake-value-one\"\nB_KEY='fake-value-two'\r\nODD=a b\n"

/// Reads a vault using VAULT.md alone: Security for the curve, CommonCrypto for HMAC and AES, and the rest written out.
enum Second {
    static func hmac(_ k: Data, _ d: Data) -> Data {
        var o = Data(count: 32)
        o.withUnsafeMutableBytes { o in k.withUnsafeBytes { k in d.withUnsafeBytes { d in CCHmac(CCHmacAlgorithm(kCCHmacAlgSHA256), k.baseAddress, k.count, d.baseAddress, d.count, o.baseAddress) } } }
        return o
    }
    static func hkdf(_ ikm: Data, _ salt: Data, _ info: Data, _ n: Int = 32) -> Data {
        let prk = hmac(salt, ikm); var t = Data(), o = Data(), i: UInt8 = 1
        while o.count < n { t = hmac(prk, t + info + [i]); o += t; i += 1 }
        return o.prefix(n)
    }
    static func aes(_ k: Data, _ block: [UInt8]) -> [UInt8] {
        var o = [UInt8](repeating: 0, count: 16), n = 0
        _ = k.withUnsafeBytes { CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode), $0.baseAddress, k.count, nil, block, 16, &o, 16, &n) }
        return o
    }
    /// AES-GCM as in NIST SP 800-38D. Returns nil when the tag is wrong.
    static func gcm(_ k: Data, _ iv: Data, _ input: Data, aad: Data, tag: Data?) -> (Data, Data)? {
        let h = aes(k, [UInt8](repeating: 0, count: 16)); var c = Array(iv) + [0, 0, 0, 1]
        func bump() { for i in (12..<16).reversed() { c[i] &+= 1; if c[i] != 0 { break } } }
        let first = aes(k, c); var out = Data(), inp = Array(input), at = 0
        while at < inp.count { bump(); let s = aes(k, c); for j in 0..<min(16, inp.count - at) { out.append(inp[at + j] ^ s[j]) }; at += 16 }
        inp = tag == nil ? Array(out) : inp       // the hash is over the sealed text
        var y = [UInt8](repeating: 0, count: 16)
        func times() {
            var z = [UInt8](repeating: 0, count: 16), v = h
            for i in 0..<128 {
                if y[i / 8] >> (7 - i % 8) & 1 == 1 { for j in 0..<16 { z[j] ^= v[j] } }
                let low = v[15] & 1
                for j in (1..<16).reversed() { v[j] = v[j] >> 1 | v[j - 1] << 7 }
                v[0] >>= 1; if low == 1 { v[0] ^= 0xe1 }
            }
            y = z
        }
        func mix(_ d: [UInt8]) { var i = 0; while i < d.count { for j in 0..<min(16, d.count - i) { y[j] ^= d[i + j] }; times(); i += 16 } }
        mix(Array(aad)); mix(inp)
        let bits = [aad.count * 8, inp.count * 8].flatMap { n in (0..<8).map { UInt8(n >> (56 - 8 * $0) & 255) } }
        mix(bits)
        let t = Data((0..<16).map { y[$0] ^ first[$0] })
        if let tag, tag != t { return nil }
        return (out, t)
    }
    static func ecdh(_ raw: Data, _ pub: Data, _ peer: Data) -> Data? {
        let a = [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom] as [CFString: Any]
        guard let k = SecKeyCreateWithData(pub + raw as CFData, a.merging([kSecAttrKeyClass: kSecAttrKeyClassPrivate]) { $1 } as CFDictionary, nil),
              let p = SecKeyCreateWithData(peer as CFData, a.merging([kSecAttrKeyClass: kSecAttrKeyClassPublic]) { $1 } as CFDictionary, nil) else { return nil }
        return SecKeyCopyKeyExchangeResult(k, .ecdhKeyExchangeStandard, p, [:] as CFDictionary, nil) as Data?
    }
    static func parts(_ f: Data) -> (head: Data, json: [String: Any], id: Data, body: Data) {
        let n = f[14..<18].reduce(0) { $0 << 8 | Int($1) }, j = try! JSONSerialization.jsonObject(with: f[18..<18 + n]) as! [String: Any]
        return (Data(f[..<(18 + n)]), j, UUID(uuidString: j["id"] as! String)!.bytes, Data(f[(18 + n)...]))
    }
    static func unseal(_ k: Data, _ b: Data, _ aad: Data) -> Data? { gcm(k, Data(b.prefix(12)), Data(b.dropFirst(12).dropLast(16)), aad: aad, tag: Data(b.suffix(16)))?.0 }

    /// `raw`: the private key as 32 bytes. Gives the text and the data key.
    static func open(_ f: Data, _ purpose: String, raw: Data) -> (text: Data, key: Data)? {
        let p = parts(f), l = p.json[purpose] as! [String: Any], w = l["wrapped"] as! [String: String]
        func b(_ s: Any?) -> Data { Data(base64Encoded: s as! String)! }
        let e = b(w["ephemeral"]), pub = b(l["publicKey"]), context = Data("KeyDeck vault v1 \(purpose) ".utf8) + p.id
        guard let z = ecdh(raw, pub, e), let key = unseal(hkdf(z, e + pub, context), b(w["box"]), context), let text = unseal(key, p.body, p.head) else { return nil }
        return (text, key)
    }
    static func recoveryKey(_ code: String, _ id: Data) -> Data { hkdf(Data(code.filter { $0 != "-" }.prefix(26).utf8), id, Data("KeyDeck vault v1 recovery key".utf8) + [0]) }

    /// A complete vault made by "another program", from public values only when `like` is given: what a forger can do.
    static func forge(_ text: Data, like: Data? = nil, chipPublic: Data, blob: Data, recoveryPublic: Data, id: UUID, key: SymmetricKey = SymmetricKey(size: .bits256), saves: Int = 1, version: UInt8 = 1, mac: Data = SoftChip().here) -> Data {
        func wrap(_ purpose: String, _ to: Data) -> [String: String] {
            let e = P256.KeyAgreement.PrivateKey(), ep = e.publicKey.x963Representation, context = Data("KeyDeck vault v1 \(purpose) ".utf8) + id.bytes
            let z = try! e.sharedSecretFromKeyAgreement(with: .init(x963Representation: to)).withUnsafeBytes { Data($0) }
            let iv = Data((0..<12).map { _ in UInt8.random(in: 0...255) }), s = gcm(hkdf(z, ep + to, context), iv, key.withUnsafeBytes { Data($0) }, aad: context, tag: nil)!
            return ["ephemeral": ep.base64EncodedString(), "box": (iv + s.0 + s.1).base64EncodedString()]
        }
        var chipPart: [String: Any] = ["blob": blob.base64EncodedString(), "publicKey": chipPublic.base64EncodedString(), "wrapped": wrap("chip", chipPublic)]
        let macHere = Data(SHA256.hash(data: mac + id.bytes)), w = chipPart["wrapped"] as! [String: String]
        var sum = Data("KeyDeck vault v1 chip part".utf8)
        for part in [blob, chipPublic, Data(base64Encoded: w["ephemeral"]!)!, Data(base64Encoded: w["box"]!)!, macHere] { sum += [0, 0, UInt8(part.count >> 8), UInt8(part.count & 255)] + part }
        chipPart["mac"] = macHere.base64EncodedString(); chipPart["sum"] = Data(SHA256.hash(data: sum)).base64EncodedString()
        let j: [String: Any] = ["id": id.uuidString, "names": VaultFile.names(text), "saves": saves,
                                "chip": chipPart,
                                "recovery": ["publicKey": recoveryPublic.base64EncodedString(), "wrapped": wrap("recovery", recoveryPublic)] as [String: Any]]
        let json = try! JSONSerialization.data(withJSONObject: j), n = json.count
        let head = Data("KEYDECKVAULT".utf8) + [0, version, UInt8(n >> 24 & 255), UInt8(n >> 16 & 255), UInt8(n >> 8 & 255), UInt8(n & 255)] + json
        let iv = Data((0..<12).map { _ in UInt8.random(in: 0...255) }), s = gcm(key.withUnsafeBytes { Data($0) }, iv, text, aad: head, tag: nil)!
        return head + iv + s.0 + s.1
    }
}

func hex(_ s: String) -> Data { var d = Data(), i = s.startIndex; while i < s.endIndex { let n = s.index(i, offsetBy: 2); d.append(UInt8(s[i..<n], radix: 16)!); i = n }; return d }
func kind(_ b: () throws -> Void) -> VaultError.Kind? { do { try b(); return nil } catch { return (error as? VaultError)?.kind ?? .other } }

func formatTests() throws {
    let chip = SoftChip(), code = RecoveryCode(), text = Data(sample.utf8)
    let (file, session) = try VaultFile.create(text, chip, code), v = try VaultFile(file), blob = v.header.chip.blob!

    // The second implementation itself, against published answers.
    check(Second.hkdf(hex("0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b"), hex("000102030405060708090a0b0c"), hex("f0f1f2f3f4f5f6f7f8f9"), 42) == hex("3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865"), "HKDF matches RFC 5869, test 1")
    let zero = Second.gcm(Data(count: 32), Data(count: 12), Data(count: 16), aad: Data(), tag: nil)!
    check(zero.0 == hex("cea7403d4d606b6e074ec5d3baf39d18") && zero.1 == hex("d0d1c8a799996bf0265b98b5d48ab919"), "AES-256-GCM matches the published test 14")
    let g = Second.gcm(hex("feffe9928665731c6d6a8f9467308308feffe9928665731c6d6a8f9467308308"), hex("cafebabefacedbaddecaf888"),
                       hex("d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a721c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b39"), aad: hex("feedfacedeadbeeffeedfacedeadbeefabaddad2"), tag: nil)!
    check(g.1 == hex("76fc6ece0f4e1768cddf8853bb2d551b"), "and test 16, which has a header")

    // Each reads what the other wrote.
    let byChip = Second.open(file, "chip", raw: blob.dropFirst(4)), byCode = Second.open(file, "recovery", raw: Second.recoveryKey(code.grouped, v.header.id.bytes))
    check(byChip?.text == text && byCode?.text == text && byChip?.key == byCode?.key, "a second implementation opens KeyDeck's vault both ways")
    check(session.mark == Second.hkdf(byChip!.key, v.header.id.bytes, Data("KeyDeck vault v1 mark".utf8)), "and works out the same mark")
    let id = UUID(), k = P256.KeyAgreement.PrivateKey(), r = try code.key(for: id)
    check(r.rawRepresentation == Second.recoveryKey(code.grouped, id.bytes), "the code gives the same key in both")
    let theirs = try VaultFile(Second.forge(text, chipPublic: k.publicKey.x963Representation, blob: Data("SOFT".utf8) + k.rawRepresentation, recoveryPublic: r.publicKey.x963Representation, id: id))
    check(try theirs.open(code).text == text && theirs.open(chip, noted: nil, reason: "x", stop: PromptStop()).text == text, "KeyDeck opens a vault the second implementation wrote")

    // A vault from the first version, so later ones keep opening it.
    let old = try VaultFile(Data(base64Encoded: fixture)!)
    check(try old.open(RecoveryCode(typed: fixtureCode)).text == text && old.open(chip, noted: nil, reason: "x", stop: PromptStop()).text == text, "a saved version 1 vault still opens both ways")
    let first = try VaultFile(Data(base64Encoded: practiceFixture)!)
    check(try first.open(RecoveryCode(typed: practiceCode)).text == text && kind { _ = try first.open(chip, noted: nil, reason: "x", stop: PromptStop()) } == .otherChip, "one from before the chip part had a checksum opens with its code, and the chip isn't asked")

    // Contents
    check(v.header.names == ["A_KEY", "B_KEY", "ODD"] && v.header.move == .in, "names can be read without opening it")
    check(file.range(of: Data("fake-value".utf8)) == nil && file.range(of: blob) == nil, "no value is readable in the file")
    let again = try session.write(text, over: file)
    check(again.suffix(text.count + 28) != file.suffix(text.count + 28) && Set([file, again].map { Second.parts($0).body.prefix(12) }).count == 2, "every save uses a new nonce")
    check(try VaultFile(again).header.saves == 2 && session.read(again) == text, "every save counts up")

    // Damage. Nothing may open, or be taken for a wrong code or a cancelled prompt.
    func ways(_ d: Data) -> [VaultError.Kind?] {
        [kind { _ = try VaultFile(d).open(code) }, kind { _ = try VaultFile(d).open(chip, noted: nil, reason: "x", stop: PromptStop()) }, kind { _ = try session.read(d) }]
    }
    var opened = 0, odd = Set<String>()
    for i in file.indices { for bit in [UInt8(1), 0x20, 0x80] {
        var d = file; d[i] ^= bit
        for (n, w) in ways(d).enumerated() { if w == nil { opened += 1 }; if w == .cancelled || w == .typo || w == .other { odd.insert("\(n) \(i) \(w!)") } }
    } }
    check(opened == 0 && odd.isEmpty, "changing any of the \(file.count) bytes keeps it shut, both ways and while open \(odd.prefix(3))")
    check((0..<file.count).allSatisfy { ways(Data(file.prefix($0))).allSatisfy { $0 != nil } }, "cut off at any length it stays shut")
    check(ways(file + [0]).allSatisfy { $0 == .damaged || $0 == .changed } && ways(Data()).allSatisfy { $0 == .damaged } && ways(Data(sample.utf8)).allSatisfy { $0 == .damaged }, "extra bytes, an empty file and a plain file are refused")

    // Every header field swapped for another vault's, or for a changed one.
    let other = try VaultFile.create(Data("A_KEY='other'\n".utf8), chip, code).file, a = Second.parts(file), b = Second.parts(other)
    func rebuilt(_ j: [String: Any]) -> Data { let d = try! JSONSerialization.data(withJSONObject: j, options: [.sortedKeys, .withoutEscapingSlashes]), n = d.count; return Data("KEYDECKVAULT".utf8) + [0, 1, 0, 0, UInt8(n >> 8), UInt8(n & 255)] + d + a.body }
    check(rebuilt(a.json) == file, "rebuilding the header unchanged gives the same file")
    var fields: [([String], Any)] = [(["saves"], 9), (["names"], ["A_KEY"]), (["move"], "out"), (["extra"], 1), (["id"], b.json["id"]!)]
    for l in ["chip", "recovery"] {
        let o = b.json[l] as! [String: Any], w = o["wrapped"] as! [String: Any]
        fields += [([l], o), ([l, "publicKey"], o["publicKey"]!), ([l, "wrapped"], w), ([l, "wrapped", "box"], w["box"]!), ([l, "wrapped", "ephemeral"], w["ephemeral"]!)]
        if l == "chip" { for k in ["blob", "mac", "sum"] { fields.append(([l, k], o[k]!)) } }
    }
    func put(_ j: [String: Any], _ path: ArraySlice<String>, _ v: Any?) -> [String: Any] {
        var j = j; let k = path.first!
        j[k] = path.count == 1 ? v : put(j[k] as! [String: Any], path.dropFirst(), v); return j
    }
    for (path, value) in fields {
        check(ways(rebuilt(put(a.json, path[...], value))).allSatisfy { $0 != nil }, "header field \(path.joined(separator: ".")) can't be changed")
        if path != ["extra"] { check(ways(rebuilt(put(a.json, path[...], nil))).allSatisfy { $0 != nil }, "or left out") }
    }
    check(ways(Second.parts(file).head + b.body).allSatisfy { $0 != nil } && ways(b.head + a.body).allSatisfy { $0 != nil }, "one vault's header doesn't open another's keys")
    for n in [2, 3, 255] as [UInt8] { var d = file; d[13] = n; check(ways(d).allSatisfy { $0 == .newer }, "version \(n) says to update KeyDeck") }
    var v0 = file; v0[13] = 0; check(ways(v0).allSatisfy { $0 == .damaged }, "version 0 is refused")
    var huge = file; for i in 14..<18 { huge[i] = 255 }; check(ways(huge).allSatisfy { $0 == .damaged }, "an impossible header length is refused")

    // The chip must never see a part that was altered: the real one can hang the Mac.
    var reached = 0; let strangers = chip.strangers      // the saved vaults above were made by another
    let digest = [v.header.chip.digest], askedBefore = chip.asked.count
    for i in file.indices { for bit in [UInt8(1), 0x40] {
        var d = file; d[i] ^= bit
        guard let f = try? VaultFile(d) else { continue }
        for noted in [nil, digest] as [[Data]?] { if (try? f.checkChipPart(chip, noted: noted)) != nil, f.header.chip != v.header.chip { reached += 1 } }
    } }
    check(reached == 0 && chip.strangers == strangers, "no single changed byte gets a damaged key to the chip")
    let elsewhere = SoftChip(); elsewhere.here = Data("another Mac".utf8)
    check(kind { _ = try v.open(elsewhere, noted: nil, reason: "x", stop: PromptStop()) } == .otherChip && elsewhere.asked.isEmpty, "on another Mac the chip isn't asked at all")
    check(kind { _ = try v.open(chip, noted: [Data(count: 32)], reason: "x", stop: PromptStop()) } == .otherChip && chip.asked.count == askedBefore, "nor when the note doesn't know the chip part")
    var swapped = a.json; swapped["chip"] = b.json["chip"]
    check(kind { _ = try VaultFile(rebuilt(swapped)).open(chip, noted: digest, reason: "x", stop: PromptStop()) } == .otherChip && chip.asked.count == askedBefore, "nor about another vault's chip part, however well made")

    // A chip that doesn't answer
    let slow = SoftChip(); let (sf, _) = try VaultFile.create(text, slow, code), sv = try VaultFile(sf)
    slow.answer = .hang; let patient = PatientChip(slow, prompt: 0.3, quick: 0.3, grace: 0.2), t0 = Date()
    check(kind { _ = try sv.open(patient, noted: nil, reason: "x", stop: PromptStop()) } == .chipStuck && Date().timeIntervalSince(t0) < 1.5 && patient.isStuck, "a chip that hangs is given up on")
    slow.answer = .yes; let n = slow.asked.count
    check(kind { _ = try sv.open(patient, noted: nil, reason: "x", stop: PromptStop()) } == .chipStuck && kind { _ = try patient.make() } == .chipStuck && slow.asked.count == n, "and not asked again")
    slow.answer = .never; check(kind { _ = try sv.open(PatientChip(slow, prompt: 0.3, grace: 0.5), noted: nil, reason: "x", stop: PromptStop()) } == .timedOut, "a person who doesn't answer isn't taken for a stuck chip")
    slow.answer = .hang; check(kind { _ = try PatientChip(slow, quick: 0.2, grace: 0.1).make() } == .chipStuck, "making a key has a limit too")
    let halt = PromptStop(); slow.answer = .never; DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { halt.stop() }
    check(kind { _ = try sv.open(PatientChip(slow, prompt: 5), noted: nil, reason: "x", stop: halt) } == .cancelled, "a prompt taken away counts as cancelled")

    setenv("CFNETWORK_DIAGNOSTICS", "3", 1); Hardening.quietNetwork(); check(getenv("CFNETWORK_DIAGNOSTICS") == nil, "network logging is switched off")

    // Codes
    let typed = code.grouped, bare = typed.replacingOccurrences(of: "-", with: "")
    func opens(_ s: String) -> Bool { (try? v.open(RecoveryCode(typed: s)).text) == text }
    check(typed.range(of: "\\A([0-9A-HJKMNP-TV-Z]{4}-){6}[0-9A-HJKMNP-TV-Z]{4}\\z", options: .regularExpression) != nil, "the code is seven groups of four")
    check([bare, typed.lowercased(), " \(typed)\n", bare.map { "\($0) " }.joined(), typed.replacingOccurrences(of: "-", with: "\u{2013}"), typed.replacingOccurrences(of: "-", with: "\u{00A0}"), "\u{200B}\(typed)\u{202C}",
           String(String.UnicodeScalarView(bare.unicodeScalars.map { Unicode.Scalar($0.value + 0xFEE0)! }))].allSatisfy(opens), "any case, spacing, dashes and wide letters work")
    check(opens(typed.replacingOccurrences(of: "0", with: "o").replacingOccurrences(of: "1", with: "l")) && opens(typed.replacingOccurrences(of: "0", with: "O").replacingOccurrences(of: "1", with: "I")), "O for 0 and I or L for 1 work")
    var missed = 0, wrong = 0, tries = 0
    let c = Array(bare), letters = RecoveryCode.alphabet.map { Character(UnicodeScalar($0)) }
    for i in c.indices { for l in letters where l != c[i] {
        var x = c; x[i] = l; tries += 1
        switch kind({ _ = try v.open(RecoveryCode(typed: String(x))) }) { case .typo: break; case .wrongCode: missed += 1; default: wrong += 1 }
    } }
    for i in 1..<c.count where c[i] != c[i - 1] { var x = c; x.swapAt(i, i - 1); tries += 1; switch kind({ _ = try v.open(RecoveryCode(typed: String(x))) }) { case .typo: break; case .wrongCode: missed += 1; default: wrong += 1 } }
    check(wrong == 0 && missed < 12, "all \(tries) single typing mistakes are refused, \(tries - missed) of them as a typing mistake")
    check(["", "A", String(bare.dropLast()), bare + "0", "U" + bare.dropFirst(), "é" + bare.dropFirst(), String(repeating: "💥", count: 28)].allSatisfy { s in kind { _ = try RecoveryCode(typed: s) } == .typo }, "wrong lengths and characters are refused")
    check(kind { _ = try v.open(RecoveryCode()) } == .wrongCode, "another valid code is refused")
    let many = (0..<2000).map { _ in RecoveryCode().grouped }
    check(Set(many).count == 2000 && Set(many.joined()).subtracting("-").count == 32 && many.allSatisfy { (try? RecoveryCode(typed: $0).grouped) == $0 }, "codes are all different and use every letter")

    // Sessions
    let before = session.mark; session.close()
    check(kind { _ = try session.read(file) } == .cancelled && kind { _ = try session.write(text, over: file) } == .cancelled && session.mark == before, "a closed session reads and writes nothing")

    func means(_ d: String, _ c: Int, _ under: Error? = nil) -> VaultError.Kind? { Person.meaning(NSError(domain: d, code: c, userInfo: under.map { [NSUnderlyingErrorKey: $0] } ?? [:]))?.kind }
    let la = "com.apple.LocalAuthentication"
    check([-1, -2, -3, -9].allSatisfy { means(la, $0) == .cancelled } && [-4, -5, -1004].allSatisfy { means(la, $0) == .nobody } && means("CryptoTokenKit", -4) == .cancelled && means(NSOSStatusErrorDomain, -128) == .cancelled
          && means("X", 1, NSError(domain: la, code: -2)) == .cancelled && means("CryptoTokenKit", -3) == nil, "every way a prompt can end is told apart")
}
