import SwiftUI

/// A small drawing of a theme with the user's own keys, fonts and options in it.
/// `time` moves it a little; at 0 it rests.
struct ThemePicture: View {
    struct Key: Identifiable { let id: String, title: String }
    let theme: AppTheme
    let keys: [Key]
    var time = 0.0
    @ObservedObject private var prefs = Prefs.shared

    static let size = CGSize(width: 320, height: 196)

    var body: some View {
        Group {
            switch theme { case .holographic: holographic; case .orbit: orbit; case .console: console; case .rack: rack }
        }
        .frame(width: Self.size.width, height: Self.size.height).clipped()
        .accessibilityHidden(true).allowsHitTesting(false)
    }

    private func provider(_ i: Int) -> Provider { Provider.of(keys[i % keys.count].id) }
    /// A name in the user's label font, fitted to a fixed small size.
    private func name(_ s: String, _ size: CGFloat, _ own: Font? = nil) -> some View {
        let f = prefs.nsFont(.label, 100, .bold).map { $0.withSize(size * FontFit.of($0).shrink) }
        return Text(s).font(f.map { Font($0 as CTFont) } ?? own ?? .system(size: size, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
            .fixedSize(horizontal: false, vertical: true).offset(y: f.map { -($0.ascender + $0.descender - $0.capHeight) / 2 } ?? 0).frame(height: size * 1.25)
    }

    // MARK: Holographic

    private var holographic: some View {
        let tint = (Backdrop(rawValue: prefs.text(HoloOptions.background)) ?? .follow).colors
        return ZStack(alignment: .topLeading) {
            Color(hex: 0x080C18)
            Ellipse().fill(tint[0].opacity(0.55)).frame(width: 210, height: 120).blur(radius: 38).offset(x: -40 + 14 * sin(time * 0.6), y: 60)
            Ellipse().fill((tint.last ?? .blue).opacity(0.55)).frame(width: 230, height: 130).blur(radius: 40).offset(x: 150 - 14 * sin(time * 0.5), y: -20)
            SkinWordmark(theme: .holographic, cap: 11).offset(x: 14, y: 11)
            Capsule().fill(.white.opacity(0.1)).overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.5)).frame(width: 66, height: 13).offset(x: 188, y: 13)
            Capsule().fill(.white).frame(width: 44, height: 13).offset(x: 262, y: 13)
            ForEach(0..<8, id: \.self) { i in card(i).offset(x: 14 + CGFloat(i % 4) * 74.5, y: 40 + CGFloat(i / 4) * 104) }
        }
    }

    private func card(_ i: Int) -> some View {
        let p = provider(i), a = p.colors.first ?? .white, b = p.colors.last ?? .gray, shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let glint = 0.5 + 0.35 * sin(time * 1.4 + Double(i) * 0.7)
        return VStack(alignment: .leading, spacing: 4) {
            ServiceMark(provider: p, size: 25).frame(maxWidth: .infinity).padding(.top, 9)
            name(keys[i % keys.count].title, 9).foregroundStyle(.white).padding(.top, 3)
            Capsule().fill(.black.opacity(0.4)).overlay(alignment: .leading) { HStack(spacing: 2) { ForEach(0..<9, id: \.self) { _ in Circle().fill(.white.opacity(0.6)).frame(width: 2, height: 2) } }.padding(.leading, 5) }.frame(height: 9)
            Capsule().fill(a).frame(width: 32, height: 10).padding(.top, 5)
        }
        .padding(.horizontal, 7).frame(width: 68, height: 96, alignment: .top)
        .background {
            shape.fill(LinearGradient(colors: [b.mix(with: .black, by: 0.35), b.mix(with: .black, by: 0.72)], startPoint: .top, endPoint: .bottom))
            shape.fill(LinearGradient(stops: [.init(color: .clear, location: glint - 0.28), .init(color: Color(hex: 0x8FE3FF).opacity(0.35), location: glint - 0.08), .init(color: Color(hex: 0xFFB1D2).opacity(0.4), location: glint), .init(color: Color(hex: 0xFFD9A0).opacity(0.3), location: glint + 0.08), .init(color: .clear, location: glint + 0.28)], startPoint: .topLeading, endPoint: .bottomTrailing)).blendMode(.plusLighter)
        }
        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.65), a.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.4), radius: 5, y: 3)
    }

    // MARK: Orbit

    private var orbit: some View {
        let sun = PanelSkin.of(.orbit).sun, c = CGPoint(x: 203, y: 97), count = min(keys.count, 6)
        let lines = prefs.text(OrbitOptions.lines) != "off", stars = prefs.number(OrbitOptions.stars), speed = min(prefs.number(OrbitOptions.speed), 3)
        return ZStack(alignment: .topLeading) {
            Color(hex: 0x030406)
            Canvas { ctx, size in
                var rng = Seeded(5)
                for _ in 0..<Int(70 * stars) {
                    let d = CGFloat.random(in: 0.5...1.4, using: &rng)
                    ctx.fill(Path(ellipseIn: CGRect(x: .random(in: 0...size.width, using: &rng), y: .random(in: 0...size.height, using: &rng), width: d, height: d)), with: .color(.white.opacity(.random(in: 0.2...0.8, using: &rng))))
                }
                if lines { for i in 0..<count { let r = radius(i); ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r.width, y: c.y - r.height, width: r.width * 2, height: r.height * 2)), with: .color(.white.opacity(0.22)), lineWidth: 0.6) } }
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - 42, y: c.y - 42, width: 84, height: 84)), with: .radialGradient(Gradient(colors: [sun[1].opacity(0.7), .clear]), center: c, startRadius: 8, endRadius: 42))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - 13, y: c.y - 13, width: 26, height: 26)), with: .radialGradient(Gradient(colors: [.white, sun[0], sun[1]]), center: c, startRadius: 0, endRadius: 14))
            }
            ForEach(0..<count, id: \.self) { i in
                let r = radius(i), a = Double(i) * 2.4 + 0.5 + time * 0.25 * speed / (1 + Double(i) * 0.35), d: CGFloat = [13, 17, 22, 26, 19, 15][i]
                World(colors: provider(i).colors).frame(width: d, height: d).position(x: c.x + r.width * cos(a), y: c.y + r.height * sin(a))
            }
            VStack(alignment: .leading, spacing: 7) {
                SkinWordmark(theme: .orbit, cap: 12).padding(.bottom, 4)
                ForEach(0..<min(keys.count, 7), id: \.self) { i in
                    HStack(spacing: 5) { ServiceMark(provider: provider(i), size: 8); name(keys[i].title, 8, .system(size: 8, weight: .medium)).foregroundStyle(Color(hex: 0xF1EEE7)) }.frame(height: 10)
                }
            }.frame(width: 74, alignment: .leading).padding(.leading, 13).padding(.top, 12)
        }
    }
    private func radius(_ i: Int) -> CGSize { let r = 33 + CGFloat(i) * 13; return CGSize(width: r, height: r * 0.6 + 10) }

    // MARK: Console

    private var console: some View {
        let tone = ConsoleTone(prefs, reduceMotion: true), lit = Color(hex: tone.display.lit), shown = Int(time / 2.5) % keys.count
        return ZStack(alignment: .topLeading) {
            LinearGradient(colors: [tone.faceHi, tone.face, tone.faceLo], startPoint: .topLeading, endPoint: .bottomTrailing)
            SkinWordmark(theme: .console, cap: 11).offset(x: 14, y: 3)
            keyTop(tone.key, tone.side, 40, 13).offset(x: 176, y: 9)
            keyTop(tone.key, tone.side, 40, 13).offset(x: 221, y: 9)
            keyTop(tone.accent, tone.accentLo, 40, 13).offset(x: 266, y: 9)
            Rectangle().fill(tone.shade.opacity(0.25)).frame(height: 1).offset(y: 30)
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(tone.bay).frame(width: 74, height: 68).offset(x: 14, y: 40)
            cartridge(shown, 64).offset(x: 19, y: 45)
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(hex: tone.display.glass)).overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.black.opacity(0.4)))
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(keys[shown].title).font(.system(size: 15, weight: .bold, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.5)
                        Text(keys[shown].id).font(.system(size: 6.5, weight: .medium, design: .monospaced)).lineLimit(1)
                        HStack(spacing: 2.5) { ForEach(0..<16, id: \.self) { _ in Rectangle().frame(width: 3.5, height: 5) } }.opacity(0.85)
                    }.foregroundStyle(lit).shadow(color: tone.display.paper ? .clear : lit.opacity(0.6), radius: 3).padding(9)
                }
                .frame(width: 128, height: 68).offset(x: 97, y: 40)
            keyTop(tone.accent, tone.accentLo, 72, 34).overlay { Text("Copy").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(tone.onAccent).offset(y: -1) }.offset(x: 234, y: 40)
            HStack(spacing: 6) { ForEach(0..<3, id: \.self) { i in keyTop(i == 2 ? Color(hex: 0xD3262B) : tone.key, i == 2 ? Color(hex: 0x8C1216) : tone.side, 20, 24) } }.offset(x: 234, y: 82)
            ForEach(0..<5, id: \.self) { i in cartridge(i + 1, 53).offset(x: 14 + CGFloat(i) * 60, y: 124) }
            VStack(spacing: 0) { Capsule().fill(tone.slit).frame(width: 294, height: 4).padding(.leading, 13); Rectangle().fill(tone.face).frame(height: 30) }.offset(y: 168)
        }
        .environment(\.tone, tone)
    }
    /// Drawn at full size and scaled down, so its printing keeps its shape.
    private func cartridge(_ i: Int, _ w: CGFloat) -> some View {
        let k = keys[i % keys.count]
        return CartridgeView(name: k.id, title: k.title, width: 176).scaleEffect(w / 176, anchor: .topLeading).frame(width: w, height: w * CartridgeView.ratio, alignment: .topLeading)
    }
    private func keyTop(_ top: Color, _ side: Color, _ w: CGFloat, _ h: CGFloat) -> some View {
        let r = RoundedRectangle(cornerRadius: 4, style: .continuous)
        return r.fill(LinearGradient(colors: [top.mix(with: .white, by: 0.18), top], startPoint: .top, endPoint: .bottom)).overlay(r.strokeBorder(.white.opacity(0.35), lineWidth: 0.5)).frame(width: w, height: h - 2).padding(.bottom, 2)
            .background { r.fill(side).padding(.top, 2) }.shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
    }

    // MARK: Rack

    private var rack: some View {
        var wall = [Color(hex: 0xD9BC93), Color(hex: 0xA98458)]
        if case .choice(let all) = RackOptions.wall.kind, let c = all.first(where: { $0.id == prefs.text(RackOptions.wall) }), c.swatch.count == 2 { wall = c.swatch }
        let lamp = prefs.number(RackOptions.light)
        return ZStack(alignment: .topLeading) {
            RadialGradient(colors: [wall[0], wall[1], wall[1].mix(with: .black, by: 0.45)], center: .init(x: 0.45, y: 0.3), startRadius: 0, endRadius: 230)
            beam(34)
            SkinWordmark(theme: .rack, cap: 13).frame(width: 320).offset(y: 5)
            beam(13).offset(y: 34)
            beam(13).offset(y: 122)
            ForEach(0..<10, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5).fill(LinearGradient(colors: [Color(hex: 0xF6D795), Color(hex: 0xC08C42)], startPoint: .top, endPoint: .bottom))
                    .overlay { Text(keys[i % keys.count].id).font(.system(size: 4.5, weight: .bold)).foregroundStyle(Color(hex: 0x3A220E)).lineLimit(1).padding(.horizontal, 3) }
                    .frame(width: 54, height: 8).offset(x: 9 + CGFloat(i % 5) * 62, y: i < 5 ? 36.5 : 124.5)
            }
            ForEach(0..<10, id: \.self) { i in hanging(i).offset(x: 9 + CGFloat(i % 5) * 62, y: i < 5 ? 45 : 133) }
            Color.black.opacity(max(0, (1 - lamp) * 0.5))
        }
    }
    private func beam(_ h: CGFloat) -> some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x6B4023), Color(hex: 0x3A1F0F)], startPoint: .top, endPoint: .bottom)
            Image(decorative: SkinGrain.wood, scale: 2).resizable(resizingMode: .tile).opacity(0.9)
        }.frame(width: 320, height: h).overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.55)).frame(height: 1) }.shadow(color: .black.opacity(0.55), radius: 4, y: 3)
    }
    private func hanging(_ i: Int) -> some View {
        let p = provider(i), b = p.colors.last ?? .gray, style = prefs.text(RackOptions.tag), paper = style == "paper"
        let hide = paper ? Color(hex: 0xEBD9B2) : style == "enamel" ? b : b.mix(with: Color(hex: 0x2A1408), by: 0.42), ink = paper ? Color(hex: 0x2E1B0C) : Color(hex: 0xFFE9BE)
        let metal: [Color] = switch prefs.text(RackOptions.metal) { case "silver": [Color(hex: 0xF4F3F0), Color(hex: 0x9A9CA2)]; case "iron": [Color(hex: 0x8C8682), Color(hex: 0x35312F)]
            case "brass": [Color(hex: 0xF3D28A), Color(hex: 0x9C6C30)]; default: i % 2 == 0 ? [Color(hex: 0xF3D28A), Color(hex: 0x9C6C30)] : [Color(hex: 0xEEF0F4), Color(hex: 0x8D93A0)] }
        let steel = LinearGradient(colors: metal, startPoint: .topLeading, endPoint: .bottomTrailing)
        return VStack(spacing: -2) {
            Circle().fill(steel).frame(width: 5, height: 5)
            ZStack { Circle().strokeBorder(steel, lineWidth: 2.5); Circle().fill(Color(hex: 0xF6EAD0)).padding(4); BrandIcon(p.id, style: BrandIcons.visibleStyle(for: p.id, onDark: false)).foregroundStyle(Color(hex: 0x24150A)).padding(6) }.frame(width: 26, height: 26)
            RoundedRectangle(cornerRadius: 3).fill(LinearGradient(colors: [hide.mix(with: .white, by: 0.1), hide.mix(with: .black, by: 0.2)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 2).inset(by: 2).stroke(ink.opacity(0.6), style: StrokeStyle(lineWidth: 0.6, dash: [2, 1.5])))
                .overlay { name(keys[i % keys.count].title, 9, .custom("Baskerville-Bold", fixedSize: 9.5)).foregroundStyle(ink).padding(.horizontal, 5) }
                .frame(width: 52, height: 22).padding(.top, 3)
            UnevenRoundedRectangle(bottomLeadingRadius: 1, bottomTrailingRadius: 1).fill(steel).frame(width: 11, height: 14).overlay(alignment: .trailing) { VStack(spacing: 2) { ForEach(0..<3, id: \.self) { _ in Rectangle().fill(.black.opacity(0.45)).frame(width: 5, height: 1.5) } } }
        }
        .frame(width: 54).shadow(color: .black.opacity(0.45), radius: 3, x: 3, y: 4)
        .rotationEffect(.degrees(sin(time * 1.3 + Double(i) * 0.9) * (time == 0 ? 0 : 2.5)), anchor: .top)
    }
}
