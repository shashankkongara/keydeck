import Foundation
import simd

struct Orbit: Equatable {
    var a: Float = 100, e: Float = 0, w: Float = 0, inc: Float = 0, node: Float = 0
    var phase: Float = 0
    func position(_ M0: Float) -> SIMD3<Float> {
        let M = M0 + phase, th = M + 2 * e * sin(M) + 1.25 * e * e * sin(2 * M)
        let r = a * (1 - e * e) / (1 + e * cos(th)), ps = th + w
        return SIMD3(r * cos(ps), r * sin(ps - node) * sin(inc), r * sin(ps))
    }
}

/// Places every world on its own path so that names never touch, at any moment of the full circuit.
/// All paths share one period, which makes the whole circuit checkable in advance.
struct SkyPlan {
    struct Item { let name: String; let size: Float; let reach: Float; let alone: SIMD2<Float>, full: SIMD2<Float>; let warn: Bool }      // half sizes of a name without and with its status
    var orbits: [String: Orbit] = [:]
    var radii: [String: Float] = [:]
    var sun: Float = 50
    var pitch: Float = 0.5
    var distance: Float = 1000
    var center = SIMD2<Float>(0, 0)
    var withStatus: Set<String> = []
    var reach: Float = 0           // size of the whole system
    var leftover: Float = 0        // overlap that couldn't be planned away

    static let gap: Float = 7

    /// Centre of a name beside its world, always on the side facing away from the sun.
    static func labelOffset(away d: SIMD2<Float>, half h: SIMD2<Float>, radius r0: Float, ringed: Bool = false) -> (SIMD2<Float>, Float) {
        let len = max(simd_length(d), 0.001), dir = d / len
        let sx = max(-1, min(1, dir.x / 0.62)), sy = (1 - sx * sx).squareRoot() * (dir.y < 0 ? -1 : 1)
        let r = ringed ? r0 * (1.45 + 0.62 * abs(sx)) : r0        // clear of the rings too
        var c = SIMD2(sx * (r + gap + h.x), sy * (r + gap * 0.6 + h.y))
        for _ in 0..<2 {
            let q = SIMD2(max(abs(c.x) - h.x, 0), max(abs(c.y) - h.y, 0)), dist = simd_length(q), want = r + gap * 0.6
            if dist < want { c += simd_normalize(c) * (want - dist) }
        }
        return (c, sx)
    }

    /// `allow`: 2 for a status under every name, 1 for problems only, 0 for none.
    /// `was` is the plan on screen. If the same arrangement still works, the worlds hardly have to move.
    static func make(_ raw: [Item], area: CGRect, allow: Int = 2, was: SkyPlan? = nil) -> SkyPlan {
        guard !raw.isEmpty else { var p = SkyPlan(); p.center = SIMD2(Float(area.midX), Float(area.midY)); p.distance = 1100; p.sun = 58; return p }
        // Small worlds inside and giants outside to begin with, then other orders if names would meet.
        var orders = [raw.sorted { $0.size * $0.reach == $1.size * $1.reach ? $0.name < $1.name : $0.size * $0.reach < $1.size * $1.reach }]
        orders.append(orders[0].sorted { $0.alone.x < $1.alone.x }); orders.append(orders[0].sorted { $0.alone.x > $1.alone.x })
        var rng: UInt64 = 0x2545F4914F6CDD1D
        func rand(_ m: Int) -> Int { rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17; return Int(rng % UInt64(m)) }
        func mixed(_ o: [Item], _ swaps: Int) -> [Item] { var o = o; for _ in 0..<swaps { o.swapAt(rand(o.count), rand(o.count)) }; return o }
        while orders.count < 24 { orders.append(mixed(orders[orders.count % 3], max(1, raw.count / 2))) }
        var best: (plan: SkyPlan, order: [Item])?
        // Prefer a status under every name; failing that, only under the ones that need a look; failing that, a sign beside them.
        let roomy = raw.count <= 12 && area.width > 640
        let all: [(mode: Int, shrink: Float, lift: Float)] = roomy ? [(2, 1, 0), (2, 0.86, 0.06), (1, 1, 0), (0, 0.9, 0)]
            : raw.count <= 12 ? [(1, 1, 0.16), (1, 0.84, 0.2), (0, 0.9, 0.2), (0, 0.74, 0.3)] : [(0, 1, 0.2), (0, 0.85, 0.3), (0, 0.7, 0.4)]
        let tries = all.map { (mode: min($0.mode, allow), shrink: $0.shrink, lift: $0.lift) }, start = Date()
        let known = was.flatMap { w in raw.allSatisfy { w.orbits[$0.name] != nil } ? raw.sorted { w.orbits[$0.name]!.a < w.orbits[$1.name]!.a } : nil }
        func late(_ t: Double) -> Bool { Date().timeIntervalSince(start) > t }
        for t in tries {
            var fit: (plan: SkyPlan, order: [Item])?
            let same = known.map { attempt($0, area, t.mode, t.shrink, t.lift, was) }
            for (i, o) in orders.enumerated() where i == 0 || !late(0.35) {
                var p = attempt(o, area, t.mode, t.shrink, t.lift); if i == 0 { p.reach *= 1.06 }      // giants outside, unless something else is clearly bigger
                if p.leftover < 0.5, p.reach > fit?.plan.reach ?? 0 { fit = (p, o) }
                if best == nil || p.leftover < best!.plan.leftover { best = (p, o) }
            }
            if let same, same.leftover < 0.5, same.reach > (fit?.plan.reach ?? 0) * 0.86 { return same }
            if let fit { return fit.plan }
        }
        // Very crowded: keep improving the closest one for a moment. Any names that still meet take turns, see SkyNSView.
        let end = Date().addingTimeInterval(0.45), t = tries.last!
        var now = attempt(best!.order, area, t.mode, t.shrink, t.lift), order = best!.order
        while now.leftover >= 0.5, Date() < end, !late(1) {
            let o = mixed(order, 1 + rand(2)), p = attempt(o, area, t.mode, t.shrink, t.lift)
            if p.leftover <= now.leftover { now = p; order = o }
        }
        return now.leftover < best!.plan.leftover ? now : best!.plan
    }

    private static func attempt(_ items: [Item], _ area: CGRect, _ mode: Int, _ shrink: Float, _ lift: Float, _ was: SkyPlan? = nil) -> SkyPlan {
        let n = items.count, W = Float(area.width), H = Float(area.height)
        var p = SkyPlan(); p.withStatus = Set(items.filter { mode == 2 || mode == 1 && $0.warn }.map(\.name))
        p.pitch = max(0.46, min(0.84, 0.32 + 0.50 * H / W)) + lift      // seen from higher up when crowded
        var R = W * 0.40
        let half: [SIMD2<Float>] = items.map { p.withStatus.contains($0.name) ? $0.full : $0.alone }
        let N = 72, sp = sin(p.pitch), cp = cos(p.pitch)
        var box = [Float](repeating: 0, count: n * N * 5)      // world x y, name x y, radius
        var lo = SIMD2<Float>(0, 0), hi = lo
        var orbits: [Orbit] = [], rad: [Float] = []

        // Shrink or grow until every world and name stays inside the window for the whole circuit.
        for _ in 0..<5 {
            p.distance = R * 3.1
            p.sun = max(24, min(56, R * 0.145)) * (n > 14 ? 0.85 : 1)
            let base = min(60, R * 0.315 / Float(n).squareRoot() + 3) * shrink
            rad = items.map { base * $0.size * ($0.reach > 2 ? 0.80 : 1) }
            orbits = (0..<n).map { k in
                let f = n == 1 ? Float(0.62) : ((Float(k) + 0.62) / (Float(n) - 0.38)).squareRoot()
                let inner = p.sun * 1.5 + rad[0] + 10
                var o = Orbit(); o.a = inner + (R - inner) * max(0, (f - 0.28) / 0.72)
                if n == 1 { o.a = R * 0.72 }
                o.e = 0.055; o.w = 0.6 + Float(k) * 0.16; o.inc = 0.030 * sin(Float(k) * 0.9 + 1); o.node = Float(k) * 0.35      // nested, never crossing
                return o
            }
            lo = SIMD2(repeating: .greatestFiniteMagnitude); hi = -lo
            for i in 0..<n { for s in 0..<N {
                let P = orbits[i].position(Float(s) / Float(N) * 2 * .pi)
                let depth = p.distance - (P.y * sp + P.z * cp), k = p.distance / depth
                let q = SIMD2(P.x * k, (P.z * sp - P.y * cp) * k), r = rad[i] * k
                let (off, _) = labelOffset(away: q, half: half[i], radius: r, ringed: items[i].reach > 2)
                let b = (i * N + s) * 5
                box[b] = q.x; box[b + 1] = q.y; box[b + 2] = q.x + off.x; box[b + 3] = q.y + off.y; box[b + 4] = r
                let l = q + off, wr = r * min(items[i].reach, 1.9)
                lo = simd_min(lo, simd_min(l - half[i], q - SIMD2(wr, r))); hi = simd_max(hi, simd_max(l + half[i], q + SIMD2(wr, r)))
            } }
            let size = hi - lo
            let sx = (W - size.x) / 2, sy = (H - size.y) / 2
            let step = min(sx, sy / sp)
            if abs(step) < 2 { break }
            R = max(70, R + step * 0.95)
        }
        p.reach = R; p.center = SIMD2(Float(area.midX), Float(area.midY)) - (lo + hi) / 2
        for (i, it) in items.enumerated() { p.radii[it.name] = rad[i] }

        // Cost of every pair at every phase difference, then a search over phases.
        // How far a world and its name can reach from the world's centre.
        let near: [Float] = (0..<n).map { i in (0..<N).reduce(0) { max($0, box[(i * N + $1) * 5 + 4]) } * (items[i].reach > 2 ? 2.1 : 1) + gap * 2 }
        let widest = (0..<n).map { near[$0] + half[$0].x * 2 }, tallest = (0..<n).map { near[$0] + half[$0].y * 2 }
        var cost = [Float](repeating: 0, count: n * n * N)
        box.withUnsafeBufferPointer { B in cost.withUnsafeMutableBufferPointer { C in
            func over(_ dx: Float, _ dy: Float, _ w: Float, _ h: Float) -> Float {
                let x = w - abs(dx), y = h - abs(dy); return x > 0 && y > 0 ? min(x, y) + 1 : 0
            }
            func touch(_ dx: Float, _ dy: Float, _ h: SIMD2<Float>, _ r: Float) -> Float {
                let x = max(abs(dx) - h.x, 0), y = max(abs(dy) - h.y, 0), d = (x * x + y * y).squareRoot(); return d < r ? r - d : 0
            }
            for i in 0..<n { for j in (i + 1)..<max(n, i + 1) { for d in 0..<N {
                var c: Float = 0
                let hi = half[i], hj = half[j], farX = widest[i] + widest[j] + 8, farY = tallest[i] + tallest[j] + 8
                for t in 0..<N {
                    let a = (i * N + t) * 5, b = (j * N + (t + d) % N) * 5
                    let gx = B[a] - B[b]; if gx > farX || gx < -farX { continue }      // nowhere near each other
                    let gy = B[a + 1] - B[b + 1]; if gy > farY || gy < -farY { continue }
                    c += 4 * over(B[a + 2] - B[b + 2], B[a + 3] - B[b + 3], hi.x + hj.x + 8, hi.y + hj.y + 3)
                    c += 2 * touch(B[a + 2] - B[b], B[a + 3] - B[b + 1], hi, B[b + 4] + 3)
                    c += 2 * touch(B[a] - B[b + 2], B[a + 1] - B[b + 3], hj, B[a + 4] + 3)
                }
                C[(i * n + j) * N + d] = c; C[(j * n + i) * N + (N - d) % N] = c
            } } }
        } }
        var rng: UInt64 = 88172645463325252
        func rand(_ m: Int) -> Int { rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17; return Int(rng % UInt64(m)) }
        let before = was.map { w in items.map { it -> Int in Int(((w.orbits[it.name]?.phase ?? 0) / (2 * .pi) * Float(N)).rounded() + Float(8 * N)) % N } }
        var bestPh = [Int](repeating: 0, count: n), bestCost = Float.greatestFiniteMagnitude
        cost.withUnsafeBufferPointer { C in
            for round in 0..<30 {
                var ph = round == 0 && before != nil ? before! : (0..<n).map { k in round == 0 ? Int(Float(k) * 0.381966 * Float(N)) % N : rand(N) }
                for _ in 0..<8 {
                    var changed = false
                    for i in 0..<n {
                        var bc = Float.greatestFiniteMagnitude, bp = ph[i]
                        for f in 0..<N {
                            var c: Float = 0
                            for j in 0..<n where j != i { c += C[(i * n + j) * N + (ph[j] - f + N) % N] }
                            if f == ph[i] { c -= 0.01 }
                            if c < bc { bc = c; bp = f }
                        }
                        if bp != ph[i] { ph[i] = bp; changed = true }
                    }
                    if !changed { break }
                }
                var total: Float = 0
                for i in 0..<n { for j in 0..<n where j > i { total += C[(i * n + j) * N + (ph[j] - ph[i] + N) % N] } }
                if total < bestCost { bestCost = total; bestPh = ph }
                if total <= 0 { break }
            }
        }
        p.leftover = bestCost
        for i in 0..<n { orbits[i].phase = Float(bestPh[i]) / Float(N) * 2 * .pi; p.orbits[items[i].name] = orbits[i] }
        return p
    }
}
