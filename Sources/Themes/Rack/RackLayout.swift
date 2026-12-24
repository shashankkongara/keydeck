import CoreGraphics
import Foundation

enum RackSize {
    static let tagW: Float = 122, tagH: Float = 58
    static let cell = CGSize(width: 156, height: 240)
    static let hookY: CGFloat = 52, railTop: CGFloat = 8, railH: CGFloat = 37
    static let header: CGFloat = 62, sign: CGFloat = 236
    /// The back of a tag, in its own units. The 3D fittings and the text over them share these.
    static let back = CGSize(width: 480, height: 228)
    static let window = CGRect(x: 24, y: 74, width: 432, height: 76)
    static func button(_ i: Int) -> CGRect { CGRect(x: 24 + CGFloat(i) * 88, y: 170, width: 80, height: 35) }
}

/// Where hooks go. Picks the row count that lets keys hang largest, and scrolls only when they'd get too small to read.
struct RackLayout: Equatable {
    var size: CGSize, count: Int
    var rows = 1, cols = 1, scale: CGFloat = 1, top: CGFloat = 0

    init(size: CGSize, count: Int) {
        self.size = size; self.count = count
        let w = max(300, size.width) - 8, h = max(200, size.height - RackSize.header), need = count + 1, c = RackSize.cell
        var best: (Int, Int, CGFloat) = (1, 1, 0)
        for r in 1...max(1, need) {
            let k = Int(ceil(Double(need) / Double(r))), s = min(w / (CGFloat(k) * c.width), h / (CGFloat(r) * c.height), 1.72)
            if s > best.2 + 0.001 { best = (r, k, s) }
        }
        if best.2 < 0.88 {
            let k = max(1, Int(w / (c.width * 0.92)))
            best = (Int(ceil(Double(need) / Double(k))), k, min(1.2, w / (CGFloat(k) * c.width)))
        }
        rows = best.0; scale = best.2
        cols = max(best.1, min(best.1 + 3, Int(w / (c.width * scale * 1.12))))
        top = RackSize.header + max(0, (h - CGFloat(rows) * c.height * scale) * (rows == 1 ? 0.30 : 0.5))
    }
    var slots: Int { rows * cols }
    var cellW: CGFloat { size.width / CGFloat(cols) }
    var cellH: CGFloat { RackSize.cell.height * scale }
    var contentH: CGFloat { max(size.height, top + CGFloat(rows) * cellH) }
    var scrolls: Bool { contentH > size.height + 1 }
    /// A single key hangs in the middle of its rail, not at the end.
    func slot(_ i: Int) -> Int { count == 1 && rows == 1 ? (i == 0 ? cols / 2 : i <= cols / 2 ? i - 1 : i) : i }
    /// With one row there's room below for paneling and a shelf, so a small collection still looks furnished.
    var shelf: CGFloat? { let free = size.height - (top + cellH); return rows == 1 && free > 96 ? size.height - max(84, free * 0.62) : nil }
    func cell(_ n: Int) -> CGRect { let i = slot(n); return CGRect(x: CGFloat(i % cols) * cellW, y: top + CGFloat(i / cols) * cellH, width: cellW, height: cellH) }

    // The lifted key and its tag
    var tagScale: CGFloat { max(0.9, min(1.2, (size.width - 220) / RackSize.back.width)) }
    var tagRect: CGRect {
        let w = RackSize.back.width * tagScale, h = RackSize.back.height * tagScale
        let keyCol = min(330, size.width - w - 24)
        let left = (size.width - keyCol - w) / 2 + keyCol - (size.width > 900 ? 20 : 0)
        return CGRect(x: left, y: size.height * 0.54 - h / 2, width: w, height: h)
    }
    var liftedKey: (x: CGFloat, top: CGFloat, scale: CGFloat) {
        let h = min(size.height - RackSize.header - 56, 600), s = h / 176
        return (tagRect.minX - min(165, tagRect.minX * 0.52), RackSize.header + (size.height - RackSize.header - h) / 2 + 4, s)
    }
}
