import AppKit
import SwiftUI

/// The Dock icon while KeyDeck runs, in the chosen theme. Holographic is the app's own icon.
enum ThemeIcon {
    @MainActor static func image(_ t: AppTheme) -> NSImage? {
        guard t != .holographic else { return nil }
        let r = ImageRenderer(content: Face(theme: t).frame(width: 512, height: 512))
        r.scale = 2
        return r.nsImage
    }

    struct Face: View {
        let theme: AppTheme
        var body: some View {
            let tile = RoundedRectangle(cornerRadius: 93, style: .continuous)
            ZStack { switch theme { case .orbit: orbit; case .console: console; default: rack } }
                .frame(width: 412, height: 412).clipShape(tile)
                .overlay(tile.strokeBorder(LinearGradient(colors: [.white.opacity(theme == .console ? 0.95 : 0.45), .white.opacity(0.05), .black.opacity(0.15)], startPoint: .top, endPoint: .bottom), lineWidth: 2))
                .background { tile.fill(.black).shadow(color: .black.opacity(0.45), radius: 14, y: 6) }
                .frame(width: 512, height: 512)
        }

        private var orbit: some View {
            ZStack {
                RadialGradient(colors: [Color(hex: 0x232A3C), Color(hex: 0x05060A)], center: .center, startRadius: 0, endRadius: 290)
                Canvas { ctx, size in
                    var rng = Seeded(3)
                    for _ in 0..<60 { let d = CGFloat.random(in: 1...3.4, using: &rng); ctx.fill(Path(ellipseIn: CGRect(x: .random(in: 0...size.width, using: &rng), y: .random(in: 0...size.height, using: &rng), width: d, height: d)), with: .color(.white.opacity(.random(in: 0.2...0.8, using: &rng)))) }
                }
                ring.mask(alignment: .top) { Rectangle().frame(height: 206) }.rotationEffect(.degrees(-20))
                World(colors: [Color(hex: 0xF7A871), Color(hex: 0xB9482F)]).frame(width: 214, height: 214)
                Keyhole().fill(Color(hex: 0x140A08)).frame(width: 58, height: 96)
                ring.mask(alignment: .bottom) { Rectangle().frame(height: 206) }.rotationEffect(.degrees(-20))
            }
        }
        private var ring: some View {
            ZStack {
                Ellipse().strokeBorder(LinearGradient(colors: [Color(hex: 0xFFE9C4), Color(hex: 0xC79A62)], startPoint: .leading, endPoint: .trailing), lineWidth: 15).frame(width: 356, height: 104)
                Ellipse().strokeBorder(Color(hex: 0xFFF1DA).opacity(0.5), lineWidth: 4).frame(width: 308, height: 78)
            }.frame(width: 412, height: 412)
        }

        private var console: some View {
            ZStack {
                LinearGradient(colors: [Color(hex: 0xFBF8F1), Color(hex: 0xDCD4C4)], startPoint: .topLeading, endPoint: .bottomTrailing)
                CartridgeView(name: "", title: "", width: 262).overlay(alignment: .top) {
                    Image(systemName: "key.fill").font(.system(size: 112, weight: .bold)).foregroundStyle(Color(hex: 0x2442F5)).rotationEffect(.degrees(-45)).padding(.top, 58)
                }.shadow(color: Color(hex: 0x3D2C14).opacity(0.45), radius: 14, x: 8, y: 14)
            }
        }

        private var rack: some View {
            ZStack {
                LinearGradient(colors: [Color(hex: 0x7B4A29), Color(hex: 0x3A1F0F)], startPoint: .top, endPoint: .bottom)
                Image(decorative: SkinGrain.wood, scale: 1).resizable(resizingMode: .tile)
                Image(systemName: "key.fill").font(.system(size: 236, weight: .bold))
                    .foregroundStyle(LinearGradient(colors: [Color(hex: 0xFFF0C4), Color(hex: 0xF0C67A), Color(hex: 0xA87233)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .shadow(color: .black.opacity(0.7), radius: 10, x: 8, y: 14)
            }
        }
    }

    private struct Keyhole: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path(ellipseIn: CGRect(x: r.minX, y: r.minY, width: r.width, height: r.width))
            p.move(to: CGPoint(x: r.midX - r.width * 0.2, y: r.minY + r.width * 0.7)); p.addLine(to: CGPoint(x: r.midX + r.width * 0.2, y: r.minY + r.width * 0.7))
            p.addLine(to: CGPoint(x: r.midX + r.width * 0.36, y: r.maxY)); p.addLine(to: CGPoint(x: r.midX - r.width * 0.36, y: r.maxY)); p.closeSubpath()
            return p
        }
    }
}
