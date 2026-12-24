import SwiftUI
import UniformTypeIdentifiers

/// Reads dropped text or files away from the main thread, up to 1 MB each.
enum Dropped {
    static let limit = 1_000_000
    enum Problem: Error { case tooBig, notText, unreadable
        var message: String {
            switch self {
            case .tooBig: "That's over 1 MB, too big for a keys file"
            case .notText: "That isn't a text file"
            case .unreadable: "That file couldn't be read"
            }
        }
    }

    static func text(from item: NSItemProvider) async -> Result<String, Problem> {
        if item.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            let url: URL? = await withCheckedContinuation { c in _ = item.loadObject(ofClass: URL.self) { u, _ in c.resume(returning: u) } }
            guard let url else { return .failure(.unreadable) }
            return await Task.detached { read(url) }.value
        }
        let s: String? = await withCheckedContinuation { c in _ = item.loadObject(ofClass: String.self) { t, _ in c.resume(returning: t) } }
        guard let s else { return .failure(.notText) }
        return s.utf8.count > limit ? .failure(.tooBig) : .success(s)
    }

    static func read(_ url: URL) -> Result<String, Problem> {
        guard (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
              let h = try? FileHandle(forReadingFrom: url) else { return .failure(.unreadable) }
        defer { try? h.close() }
        guard let d = try? h.read(upToCount: limit + 1) else { return .success("") }
        if d.count > limit { return .failure(.tooBig) }
        return String(data: d, encoding: .utf8).map { .success($0) } ?? .failure(.notText)
    }
}

/// Accepts a keys file, or text, dropped anywhere on the window. Not while a form or panel is open.
struct KeysDrop: DropDelegate {
    let open: Bool
    @Binding var over: Bool
    let take: ([NSItemProvider]) -> Void
    private static let kinds: [UTType] = [.fileURL, .plainText]

    func validateDrop(info: DropInfo) -> Bool { open && info.hasItemsConforming(to: Self.kinds) }
    func dropEntered(info: DropInfo) { over = open }
    func dropExited(info: DropInfo) { over = false }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: open ? .copy : .forbidden) }
    func performDrop(info: DropInfo) -> Bool {
        over = false
        let items = info.itemProviders(for: Self.kinds)
        guard open, !items.isEmpty else { return false }
        take(items); return true
    }
}

/// What the window says while something is held over it.
struct DropHint: View {
    @Environment(\.skin) private var skin
    var body: some View {
        let edge = RoundedRectangle(cornerRadius: skin.radius, style: .continuous)
        ZStack {
            Rectangle().fill(skin.base.opacity(0.94))
            edge.strokeBorder(skin.mark, style: StrokeStyle(lineWidth: skin.theme == .orbit ? 1.25 : 2.5, lineCap: .round, dash: skin.theme == .orbit ? [2, 7] : [11, 9]))
                .padding(16).padding(.top, 24)
            VStack(spacing: 14) {
                art.frame(height: 116)
                SkinHeading("Drop to add keys", 28)
                Text("You choose what to save next").font(skin.body(14)).foregroundStyle(skin.soft)
            }.fixedSize()
        }
        .ignoresSafeArea().allowsHitTesting(false)
        .accessibilityElement(children: .ignore).accessibilityLabel("Drop to add keys")
    }

    @ViewBuilder private var art: some View {
        switch skin.theme {
        case .holographic:
            ZStack { ForEach([-1, 1, 0], id: \.self) { i in
                let c = [[Color(hex: 0xFF8F70), Color(hex: 0xD9386E)], skin.iris, [Color(hex: 0x74B6FF), Color(hex: 0x3B4FE3)]][i + 1]
                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(LinearGradient(colors: c, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.white.opacity(0.6)))
                    .overlay { if i == 0 { Image(systemName: "arrow.down").font(.system(size: 28, weight: .heavy)).foregroundStyle(skin.base) } }
                    .frame(width: 70, height: 98).rotationEffect(.degrees(Double(i) * 17), anchor: .bottom)
            } }
        case .orbit:
            ZStack {
                Ellipse().strokeBorder(.white.opacity(0.35), lineWidth: 1).frame(width: 210, height: 62)
                World(colors: skin.sun.reversed()).frame(width: 74, height: 74)
                Image(systemName: "arrow.down").font(.system(size: 26, weight: .bold)).foregroundStyle(skin.base)
            }
        case .console:
            CartridgeView(name: "", title: "", width: 120).overlay { Image(systemName: "arrow.down").font(.system(size: 34, weight: .heavy)).foregroundStyle(skin.tone.accent).offset(y: 3) }
        case .rack:
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(LinearGradient(colors: [Color(hex: 0x8C3A20), Color(hex: 0x5A2010)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).inset(by: 6).stroke(Color(hex: 0xF0D9A8).opacity(0.8), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [5, 4])))
                .overlay { Image(systemName: "arrow.down").font(.system(size: 34, weight: .heavy)).foregroundStyle(skin.mark) }
                .frame(width: 150, height: 88).shadow(color: .black.opacity(0.5), radius: 6, x: 3, y: 5)
        }
    }
}
