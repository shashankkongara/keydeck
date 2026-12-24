import SceneKit
import simd

typealias V2 = SIMD2<Float>
typealias V3 = SIMD3<Float>

/// Small mesh builder. Everything on the wall is swept, turned or beveled here so
/// edges are round enough to catch light the way cast metal does.
struct Mesh {
    var p: [V3] = [], n: [V3] = [], uv: [V2] = []
    var groups: [[UInt32]]
    var g = 0
    var detail: Float = 1       // below 1 for keys on the wall, where a rounded edge is only a few pixels across
    var flat = false     // faces the room with upright artwork: gives normal maps one steady direction

    init(groups: Int = 1) { self.groups = Array(repeating: [], count: groups) }

    private mutating func grid(rows: Int, cols: Int, base: Int, flip: Bool = false) {
        for i in 0..<rows - 1 { for j in 0..<cols - 1 {
            let a = UInt32(base + i * cols + j), b = a + 1, c = a + UInt32(cols), d = c + 1
            groups[g] += flip ? [a, b, c, b, d, c] : [a, c, b, b, c, d]
        } }
    }

    /// Sweeps an ellipse along a flat curve. `axis` is the normal of the plane the curve lies in.
    mutating func tube(_ pts: [V3], closed: Bool, axis: V3 = V3(0, 0, 1), sides: Int = 20,
                       a: (Float) -> Float, b: (Float) -> Float) {
        let sides = max(6, Int(Float(sides) * detail)), pts = detail < 1 && pts.count >= 40 ? stride(from: 0, to: pts.count, by: 2).map { pts[$0] } + (closed || pts.count % 2 == 1 ? [] : [pts[pts.count - 1]]) : pts
        let c = pts.count, base = p.count, rows = closed ? c + 1 : c
        for k in 0..<rows {
            let i = k % c
            let prev = closed ? pts[(i + c - 1) % c] : pts[max(0, i - 1)]
            let next = closed ? pts[(i + 1) % c] : pts[min(c - 1, i + 1)]
            let t = simd_normalize(next - prev)
            let side = simd_normalize(simd_cross(axis, t)), up = simd_normalize(simd_cross(t, side))
            let f = Float(k) / Float(rows - 1), ra = a(f), rb = b(f)
            for s in 0...sides {
                let th = Float(s) / Float(sides) * 2 * .pi
                p.append(pts[i] + side * cos(th) * ra + up * sin(th) * rb)
                n.append(simd_normalize(side * cos(th) / ra + up * sin(th) / rb))
                uv.append(V2(Float(s) / Float(sides), f * 6))
            }
        }
        grid(rows: rows, cols: sides + 1, base: base, flip: true)
    }
    mutating func tube(_ pts: [V3], closed: Bool, axis: V3 = V3(0, 0, 1), r: Float, depth: Float? = nil, sides: Int = 20) {
        tube(pts, closed: closed, axis: axis, sides: sides, a: { _ in r }, b: { _ in depth ?? r })
        if !closed { ball(pts[0], r: r, squash: (depth ?? r) / r); ball(pts[pts.count - 1], r: r, squash: (depth ?? r) / r) }
    }

    /// Turned on a lathe around Y (or around Z when `facing`). Profile runs along (radius, height).
    mutating func lathe(_ prof: [V2], at c: V3 = .zero, facing: Bool = false, segs: Int = 48) {
        let base = p.count, m = prof.count, segs = max(16, Int(Float(segs) * detail))
        for i in 0..<m {
            let d = prof[min(m - 1, i + 1)] - prof[max(0, i - 1)]
            let nn = simd_normalize(V2(d.y, -d.x))
            for s in 0...segs {
                let th = Float(s) / Float(segs) * 2 * .pi
                var q = V3(prof[i].x * cos(th), prof[i].y, prof[i].x * sin(th)), k = V3(nn.x * cos(th), nn.y, nn.x * sin(th))
                if facing { q = V3(q.x, -q.z, q.y); k = V3(k.x, -k.z, k.y) }
                p.append(q + c); n.append(k); uv.append(V2(Float(s) / Float(segs), Float(i) / Float(m - 1)))
            }
        }
        grid(rows: m, cols: segs + 1, base: base, flip: false)
    }

    mutating func ball(_ c: V3, r: Float, squash: Float = 1) {
        let base = p.count, rows = detail < 1 ? 9 : 14, cols = detail < 1 ? 14 : 22
        for i in 0..<rows { for j in 0..<cols {
            let a = Float(i) / Float(rows - 1) * .pi, b = Float(j) / Float(cols - 1) * 2 * .pi
            let d = V3(sin(a) * cos(b), cos(a), sin(a) * sin(b))
            p.append(c + d * V3(r, r, r * squash)); n.append(simd_normalize(d / V3(1, 1, squash)))
            uv.append(V2(Float(j) / Float(cols - 1), Float(i) / Float(rows - 1)))
        } }
        grid(rows: rows, cols: cols, base: base, flip: true)
    }

    /// A flat piece cut to `outline` (counter-clockwise, star-shaped around its center) with
    /// rounded edges. Front, edge and back can go to different material groups.
    mutating func slab(_ outline: [V2], at c: V3 = .zero, thick: Float, bevel: Float, dome: Float = 0,
                       front: Int = 0, edge: Int = 0, back: Int = 0) {
        let m = outline.count, lo = outline.reduce(V2(1e9, 1e9), simd_min), hi = outline.reduce(V2(-1e9, -1e9), simd_max)
        let mid = (lo + hi) / 2
        func tex(_ q: V2, _ mirrored: Bool) -> V2 {
            let t = (q - lo) / (hi - lo); return V2(mirrored ? 1 - t.x : t.x, 1 - t.y)
        }
        var out: [V2] = []
        for i in 0..<m {
            let d = outline[(i + 1) % m] - outline[(i + m - 1) % m]
            out.append(simd_normalize(V2(d.y, -d.x)))
        }
        func face(_ z: Float, _ dir: Float, _ group: Int) {
            g = group
            let rings = dome > 0 ? (detail < 1 ? 4 : 7) : 1, base = p.count
            for r in 0...rings {
                let f = Float(r) / Float(rings)
                for i in 0...m {
                    let k = i % m, inner = outline[k] - out[k] * bevel
                    let q = mid + (inner - mid) * f
                    p.append(c + V3(q.x, q.y, z + dir * dome * (1 - f * f)))
                    let slope = dome * 2 * f / max(1, simd_length(inner - mid))
                    let o = simd_length(inner - mid) > 0 ? simd_normalize(inner - mid) : V2(0, 1)
                    n.append(simd_normalize(V3(o.x * slope, o.y * slope, dir)))
                    uv.append(tex(q, dir < 0))
                }
            }
            grid(rows: rings + 1, cols: m + 1, base: base, flip: dir < 0)
        }
        let h = thick / 2
        face(h, 1, front); face(-h, -1, back)
        g = edge
        let base = p.count, steps = detail < 1 ? 2 : 5
        var rows = 0
        for half in 0..<2 { for s in 0...steps {
            let a = Float(s) / Float(steps) * .pi / 2
            let (o, z, nz): (Float, Float, Float) = half == 0
                ? (sin(a), h - bevel + cos(a) * bevel, cos(a)) : (cos(a), -h + bevel - sin(a) * bevel, -sin(a))
            let nr: Float = half == 0 ? sin(a) : cos(a)
            for i in 0...m {
                let k = i % m, q = outline[k] - out[k] * bevel * (1 - o)
                p.append(c + V3(q.x, q.y, z)); n.append(simd_normalize(V3(out[k].x * nr, out[k].y * nr, nz)))
                uv.append(tex(q, false))
            }
            rows += 1
        } }
        grid(rows: rows, cols: m + 1, base: base)
        g = 0
    }

    /// Extrudes a (height, depth) profile along X, for rails and the beam across the top.
    mutating func molding(_ prof: [V2], from x0: Float, to x1: Float, tile: Float) {
        let base = p.count, m = prof.count; var len: Float = 0
        for i in 0..<m {
            if i > 0 { len += simd_length(prof[i] - prof[i - 1]) }
            let d = simd_normalize(prof[min(m - 1, i + 1)] - prof[max(0, i - 1)])
            for x in [x0, x1] { p.append(V3(x, prof[i].x, prof[i].y)); n.append(V3(0, -d.y, d.x)); uv.append(V2(x / tile, len / (tile / 4))) }
        }
        grid(rows: m, cols: 2, base: base, flip: true)
    }

    /// A thin sheet with a gentle curl, for paper.
    mutating func sheet(w: Float, h: Float, curl: Float) {
        let c = 16, base = p.count
        for i in 0...c { for j in 0...c {
            let u = Float(j) / Float(c), v = Float(i) / Float(c)
            let z = curl * (pow(v, 2.4) + 0.5 * pow(max(0, u - 0.5) * 2, 2) * v)
            let dv = curl * 2.4 * pow(v, 1.4) / h, du = curl * 2 * max(0, u - 0.5) * 2 * v / w
            p.append(V3((u - 0.5) * w, -v * h, z)); n.append(simd_normalize(V3(-du, dv, 1))); uv.append(V2(u, v))
        } }
        grid(rows: c + 1, cols: c + 1, base: base)
    }

    /// Packs position, normal and texture coordinate together, 32 bytes a corner, with short indices where they fit.
    func geometry(_ mats: [SCNMaterial]) -> SCNGeometry {
        var v = [Float](); v.reserveCapacity(p.count * 8)
        for i in 0..<p.count { v += [p[i].x, p[i].y, p[i].z, n[i].x, n[i].y, n[i].z, uv[i].x, uv[i].y] }
        let d = v.withUnsafeBytes { Data($0) }
        func source(_ k: SCNGeometrySource.Semantic, _ size: Int, _ at: Int, _ data: Data, _ stride: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: data, semantic: k, vectorCount: p.count, usesFloatComponents: true, componentsPerVector: size, bytesPerComponent: 4, dataOffset: at * 4, dataStride: stride)
        }
        var src = [source(.vertex, 3, 0, d, 32), source(.normal, 3, 3, d, 32), source(.texcoord, 2, 6, d, 32)]
        if flat {
            let t = [SIMD4<Float>](repeating: SIMD4(1, 0, 0, 1), count: p.count)
            src.append(source(.tangent, 4, 0, t.withUnsafeBytes { Data($0) }, 16))
        }
        let small = p.count < 65536
        let g = SCNGeometry(sources: src, elements: groups.map { small ? SCNGeometryElement(indices: $0.map { UInt16($0) }, primitiveType: .triangles) : SCNGeometryElement(indices: $0, primitiveType: .triangles) })
        g.materials = mats
        return g
    }
}

// MARK: outlines

enum Shape2 {
    static func circle(_ r: Float, _ c: V2 = .zero, n: Int = 72, sx: Float = 1) -> [V2] {
        (0..<n).map { let a = Float($0) / Float(n) * 2 * .pi; return c + V2(cos(a) * r * sx, sin(a) * r) }
    }
    static func polar(_ n: Int = 180, _ f: (Float) -> Float) -> [V2] {
        (0..<n).map { let a = Float($0) / Float(n) * 2 * .pi; return V2(cos(a), sin(a)) * f(a) }
    }
    static func roundRect(_ w: Float, _ h: Float, _ r: Float, n: Int = 10) -> [V2] {
        var out: [V2] = []
        for (i, c) in [V2(w / 2 - r, h / 2 - r), V2(-w / 2 + r, h / 2 - r), V2(-w / 2 + r, -h / 2 + r), V2(w / 2 - r, -h / 2 + r)].enumerated() {
            for k in 0...n { let a = (Float(i) + Float(k) / Float(n)) * .pi / 2; out.append(c + V2(cos(a), sin(a)) * r) }
        }
        return out
    }
    /// Rounds the corners of a polyline with small curves so highlights roll over them.
    static func rounded(_ pts: [V2], _ r: Float, closed: Bool, n: Int = 7) -> [V2] {
        var out: [V2] = []; let c = pts.count
        for i in 0..<c {
            if !closed && (i == 0 || i == c - 1) { out.append(pts[i]); continue }
            let q = pts[i], a = pts[(i + c - 1) % c] - q, b = pts[(i + 1) % c] - q
            let d = min(r, simd_length(a) * 0.48, simd_length(b) * 0.48)
            let s = q + simd_normalize(a) * d, e = q + simd_normalize(b) * d
            for k in 0...n { let t = Float(k) / Float(n); out.append(s * (1 - t) * (1 - t) + q * 2 * t * (1 - t) + e * t * t) }
        }
        return out
    }
    static func dense(_ pts: [V2], closed: Bool, step: Float = 1.2) -> [V2] {
        var out: [V2] = []
        for i in 0..<(closed ? pts.count : pts.count - 1) {
            let a = pts[i], b = pts[(i + 1) % pts.count], k = max(1, Int(simd_length(b - a) / step))
            for j in 0..<k { out.append(a + (b - a) * Float(j) / Float(k)) }
        }
        if !closed { out.append(pts[pts.count - 1]) }
        return out
    }
    static func bezier(_ a: V2, _ b: V2, _ c: V2, _ d: V2, n: Int = 24) -> [V2] {
        (0...n).map { let t = Float($0) / Float(n), u = 1 - t
            let x = a * (u * u * u) + b * (3 * u * u * t); return x + c * (3 * u * t * t) + d * (t * t * t) }
    }
}
extension Array where Element == V2 {
    func lifted(_ z: Float = 0, _ c: V2 = .zero) -> [V3] { map { V3($0.x + c.x, $0.y + c.y, z) } }
    func moved(_ c: V2) -> [V2] { map { $0 + c } }
    func scaled(_ s: Float) -> [V2] { map { $0 * s } }
}
