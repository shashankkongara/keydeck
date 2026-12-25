import CryptoKit
import Foundation

// Stand-ins for the security chip and the person. They exist only in the tests; nothing in Sources or CLI can reach them.

final class SoftChip: ChipKeys, @unchecked Sendable {
    enum Answer: String { case yes, no, nobody, never, otherChip, hang }
    private let lock = NSLock()
    private var _seen = Set<Data>(), _made = Set<Data>(), _here = Data("this Mac".utf8)
    private var _answer = Answer.yes, _asked: [String] = [], _slow = false
    private let gate = DispatchSemaphore(value: 0), waiting = DispatchSemaphore(value: 0)
    var answer: Answer { get { lock.withLock { _answer } } set { lock.withLock { _answer = newValue } } }
    var asked: [String] { lock.withLock { _asked } }
    /// Another value stands for another Mac.
    var here: Data { get { lock.withLock { _here } } set { lock.withLock { _here = newValue } } }
    func mac(_ id: UUID) -> Data { Data(SHA256.hash(data: here + id.bytes)) }
    /// Blobs it was asked about that it never made. The real chip may hang on those.
    var strangers: Int { lock.withLock { _seen.subtracting(_made).count } }
    /// Each step waits for `go`, so a test can act in the middle of it.
    var slow: Bool { get { lock.withLock { _slow } } set { lock.withLock { _slow = newValue } } }
    func go() { gate.signal() }
    private func pause() { if slow { waiting.signal(); gate.wait() } }
    /// Until a slow step is really waiting.
    func reached() async { await withCheckedContinuation { c in DispatchQueue.global().async { self.waiting.wait(); c.resume() } } }

    func make() throws -> (blob: Data, publicKey: P256.KeyAgreement.PublicKey) {
        pause()
        if answer == .hang { while true { sleep(100) } }
        let k = P256.KeyAgreement.PrivateKey(), blob = Data("SOFT".utf8) + k.rawRepresentation
        lock.withLock { _ = _made.insert(blob) }
        return (blob, k.publicKey)
    }

    func agree(_ blob: Data, with other: P256.KeyAgreement.PublicKey, reason: String, stop: PromptStop) throws -> SharedSecret {
        lock.withLock { _asked.append(reason); _ = _seen.insert(blob) }
        pause()
        switch answer {
        case .yes: break
        case .no: throw VaultError.cancelled
        case .nobody: throw VaultError.nobody
        case .never: while !stop.isStopped { usleep(5000) }; throw VaultError.cancelled
        case .otherChip: throw VaultError.otherChip
        case .hang: while true { sleep(100) }
        }
        guard blob.count == 36, blob.prefix(4) == Data("SOFT".utf8), let k = try? P256.KeyAgreement.PrivateKey(rawRepresentation: blob.dropFirst(4)) else { throw VaultError.otherChip }
        return try k.sharedSecretFromKeyAgreement(with: other)
    }
}
