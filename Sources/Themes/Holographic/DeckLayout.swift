import SwiftUI

/// Decides how big cards are and where each one sits. Cards grow to fill the
/// room when all of them fit; otherwise they settle at a readable size and scroll.
struct DeckMetrics: Equatable {
    static let aspect: CGFloat = 1.36
    let count: Int
    let columns: Int
    let card: CGSize
    let gap: CGFloat
    let width: CGFloat
    let scrolls: Bool

    /// `cards` is the size setting. Larger text asks for slightly larger cards.
    init(count: Int, in size: CGSize, cards: String = "fit", textScale: Double = 1) {
        let n = max(1, count), gap: CGFloat = 18, room = CGFloat(1 + (textScale - 1) * 0.5)
        let minWidth: CGFloat = (cards == "small" ? 178 : cards == "large" ? 262 : 196) * room
        let maxWidth: CGFloat = max(minWidth, cards == "small" ? 196 : cards == "large" ? 350 : n <= 3 ? 310 : 286)
        var best: (cols: Int, w: CGFloat) = (1, 0)
        for cols in 1...n {
            let rows = CGFloat((n + cols - 1) / cols)
            let w = min(maxWidth, (size.width - gap * CGFloat(cols - 1)) / CGFloat(cols), (size.height - gap * (rows - 1)) / rows / Self.aspect)
            if w > best.w + 0.5 { best = (cols, w) }
        }
        scrolls = best.w < minWidth
        if scrolls {
            let cols = min(n, max(1, Int((size.width + gap) / (minWidth + gap))))
            best = (cols, min(cards == "small" ? 196 : cards == "large" ? 330 : 250, (size.width - gap * CGFloat(cols - 1)) / CGFloat(cols)))
        }
        self.count = count; self.gap = gap; columns = best.cols; width = size.width
        let w = max(120, best.w.rounded(.down))
        card = CGSize(width: w, height: (w * Self.aspect).rounded(.down))
    }

    var rows: Int { (count + columns - 1) / max(1, columns) }
    var height: CGFloat { CGFloat(rows) * card.height + CGFloat(max(0, rows - 1)) * gap }

    /// Every row is centered, so a short last row reads as a hand of cards.
    func origin(_ i: Int) -> CGPoint {
        let row = i / columns, inRow = min(columns, count - row * columns)
        let rowWidth = CGFloat(inRow) * card.width + CGFloat(inRow - 1) * gap
        return CGPoint(x: (width - rowWidth) / 2 + CGFloat(i % columns) * (card.width + gap), y: CGFloat(row) * (card.height + gap))
    }

    enum Move { case left, right, up, down }

    /// The card reached from `i`, or nil at the edge.
    func neighbor(of i: Int, _ move: Move) -> Int? {
        switch move {
        case .left: return i > 0 ? i - 1 : nil
        case .right: return i < count - 1 ? i + 1 : nil
        case .up, .down:
            let row = i / columns + (move == .down ? 1 : -1)
            guard row >= 0, row < rows else { return nil }
            let x = origin(i).x
            return (row * columns..<min(count, (row + 1) * columns)).min { abs(origin($0).x - x) < abs(origin($1).x - x) }
        }
    }
}

struct DeckLayout: Layout {
    let metrics: DeckMetrics
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: metrics.width, height: metrics.height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, s) in subviews.enumerated() {
            let o = metrics.origin(i)
            s.place(at: CGPoint(x: bounds.minX + o.x, y: bounds.minY + o.y), proposal: ProposedViewSize(metrics.card))
        }
    }
}

/// Deals a card from a pile below the window into its place.
struct DealIn: ViewModifier {
    let dealt: Bool
    let index: Int
    let from: CGSize
    @Pace private var pace

    func body(content: Content) -> some View {
        let away = !dealt && pace != .still
        content
            .rotationEffect(.degrees(away ? Double(index % 5 - 2) * 9 * pace.amount : 0))
            .scaleEffect(away ? 1 - 0.3 * pace.amount : 1)
            .offset(away ? CGSize(width: from.width * pace.amount, height: from.height * pace.amount) : .zero)
            .opacity(dealt ? 1 : 0)
            .animation(pace == .still ? .easeOut(duration: 0.2) : pace.spring(0.42, bounce: 0.22)?.delay(Double(min(index, 11)) * 0.028), value: dealt)
    }
}
