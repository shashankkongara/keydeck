import AVFoundation

/// Small mechanical noises, synthesized when first needed. Silent unless switched on.
@MainActor enum Click {
    enum Kind: CaseIterable { case down, up, dock, flick }
    private static var players: [Kind: AVAudioPlayer] = [:]

    static func play(_ k: Kind) {
        guard Prefs.shared.flag(ConsoleOptions.sound) else { return }
        if players[k] == nil { players[k] = try? AVAudioPlayer(data: wav(k)) }
        guard let p = players[k] else { return }
        p.volume = 0.35; p.currentTime = 0; p.play()
    }

    static func wav(_ k: Kind) -> Data {
        // Ringing partials (Hz, decay per second, level) plus a burst of filtered noise.
        let (partials, noise, noiseDecay, length): ([(Double, Double, Double)], Double, Double, Double) = switch k {
        case .down: ([(190, 60, 0.55), (1150, 170, 0.22)], 0.40, 420, 0.09)
        case .up: ([(320, 90, 0.30), (2100, 260, 0.16)], 0.25, 600, 0.06)
        case .dock: ([(110, 34, 0.75), (430, 80, 0.30), (1700, 210, 0.16)], 0.45, 260, 0.16)
        case .flick: ([(720, 150, 0.35), (2900, 330, 0.16)], 0.35, 700, 0.05)
        }
        let rate = 44_100.0, n = Int(rate * length)
        var rng = Seeded(UInt64(n)), low = 0.0
        var pcm = Data(capacity: n * 2)
        for i in 0..<n {
            let t = Double(i) / rate
            low += 0.45 * (Double(rng.next() % 2000) / 1000 - 1 - low)
            var v = low * noise * exp(-t * noiseDecay)
            for (f, d, a) in partials { v += a * exp(-t * d) * sin(2 * .pi * f * t) }
            v *= min(1, Double(i) / 20) * min(1, Double(n - i) / 200)
            withUnsafeBytes(of: Int16(max(-1, min(1, v)) * 30_000).littleEndian) { pcm.append(contentsOf: $0) }
        }
        var d = Data()
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        d += Data("RIFF".utf8); u32(36 + pcm.count); d += Data("WAVEfmt ".utf8); u32(16); u16(1); u16(1)
        u32(44_100); u32(88_200); u16(2); u16(16); d += Data("data".utf8); u32(pcm.count)
        return d + pcm
    }
}
