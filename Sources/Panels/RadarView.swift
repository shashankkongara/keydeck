import AppKit
import SwiftUI

/// Leak Radar: scan a chosen folder for copies of saved keys.
struct RadarView: View {
    @ObservedObject var deck: Deck
    let close: () -> Void
    @State private var folder: URL?

    var body: some View {
        let long = deck.entries.filter { $0.value.count >= LeakScanner.minLength }, short = deck.entries.filter { $0.value.count < LeakScanner.minLength }
        RadarPanel(stage: stage, title: deck.title, keys: long.map { Provider.of($0.name) }, tooShort: short.map { Provider.of($0.name) }, folder: folder,
                   choose: choose, again: folder.map { f in { deck.startScan(f) } }, cancel: deck.cancelScan, close: close)
    }

    private var stage: RadarPanel.Stage {
        if let s = deck.scan { return .scanning(s) }
        if let r = deck.report { return .done(r) }
        return .ready
    }

    private func choose() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = false
        p.message = "Choose a folder to check for copies of your keys"; p.prompt = "Check folder"
        p.directoryURL = folder
        let done: (NSApplication.ModalResponse) -> Void = { r in
            guard r == .OK, let url = p.url else { return }
            folder = url; deck.startScan(url)
        }
        if let w = NSApp.keyWindow { p.beginSheetModal(for: w, completionHandler: done) } else { p.begin(completionHandler: done) }
    }
}

/// Draws one moment of a scan from plain values.
struct RadarPanel: View {
    enum Stage: Equatable { case ready, scanning(ScanProgress), done(ScanReport) }
    let stage: Stage
    var title: (String) -> String = { Provider.of($0).title }
    let keys: [Provider]            // the ones the scan looks for
    var tooShort: [Provider] = []   // saved, but too short to look for without false alarms
    let folder: URL?
    let choose: () -> Void
    let again: (() -> Void)?
    let cancel, close: () -> Void
    @Environment(\.skin) private var skin

    var body: some View {
        Group {
            if case .done(let r) = stage, !r.leaks.isEmpty { LeakList(report: r, title: title, folder: folder, choose: choose, again: again) }
            else { scope }
        }
        .padding(skin.theme == .rack ? 7 : 0)
        .frame(width: 640).frame(minHeight: 400, maxHeight: 436 * max(1, skin.scale))
        .overlay(alignment: .topTrailing) {
            Button(action: close) { SkinCap("esc") }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
                .help("Close").accessibilityLabel("Close Leak Radar").padding(20)
        }
        .skinSurface(glow: glow)
        .accessibilityElement(children: .contain).accessibilityLabel("Leak Radar")
    }

    private var glow: [Color] {
        guard case .done(let r) = stage else { return skin.haze }
        if !r.leaks.isEmpty { return [skin.bad, Color(hex: 0xC2417A)] }
        return isClear ? [skin.good, skin.haze[0]] : skin.haze
    }

    /// Only a finished scan that actually read something counts as all clear.
    private var isClear: Bool {
        if case .done(let r) = stage { return r.leaks.isEmpty && !r.cancelled && r.filesChecked > 0 }
        return false
    }

    private var scope: some View {
        HStack(spacing: 20) {
            RadarScope(keys: keys, mode: mode, title: title).frame(width: 340, height: 340)
            VStack(alignment: .leading, spacing: 0) { words }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.leading, 14).padding(.trailing, 26)
    }

    private var mode: RadarScope.Mode {
        if case .scanning(let p) = stage { return .sweeping(p.filesChecked) }
        return isClear ? .clear : .resting
    }

    @ViewBuilder private var words: some View {
        switch stage {
        case .ready:
            head("Leak Radar")
            say(keys.isEmpty && !tooShort.isEmpty ? "Your keys are too short to look for without false alarms." : keys.isEmpty ? "Add a key first. Then Leak Radar can look for copies of it in a folder."
                             : "Checks a folder for exact copies of your keys, so you know if one has slipped out.")
            if !keys.isEmpty { SkinButton("Choose a folder", .main, action: choose).keyboardShortcut(.defaultAction).padding(.top, 20) }
            note("Looks at readable text files as they are now. \(limits)")
        case .scanning(let p):
            Text(p.filesChecked, format: .number).font(skin.font(.heading, 42, .bold)).monospacedDigit()
                .contentTransition(.numericText(value: Double(p.filesChecked))).animation(skin.still ? nil : .snappy(duration: 0.25), value: p.filesChecked)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(p.filesChecked == 1 ? "file checked" : "files checked").font(skin.body(15, .medium))
            Text(p.folder.isEmpty ? "Starting" : Self.short(p.folder)).font(skin.quietCode(11)).foregroundStyle(skin.soft)
                .lineLimit(2, reservesSpace: true).truncationMode(.middle).padding(.top, 12).help(p.folder)
                .accessibilityLabel("Checking \(p.folder)")
            SkinButton("Stop", action: cancel).padding(.top, 16)
        case .done(let r):
            if isClear {
                head("No copies found")
                say("There are no exact copies of your \(keys.count == 1 ? "key" : "keys") in \(folder.map { "“\($0.lastPathComponent)”" } ?? "that folder").")
            } else if r.cancelled {
                head("Scan stopped"); say("Nothing found so far, but not everything was checked.")
            } else {
                head("Nothing to check"); say("There are no readable text files in that folder.")
            }
            Text(RadarPanel.tally(r)).font(skin.body(13)).foregroundStyle(skin.soft).padding(.top, 10)
            HStack(spacing: 8) {
                SkinButton("Another folder", .main, action: choose)
                if let again { SkinButton("Check again", action: again) }
            }.padding(.top, 20)
            note("Covers readable text files as they are now. \(limits)")
        }
    }

    /// What a clean result doesn't promise.
    private var limits: String {
        let base = "It doesn't check Git history, or folders like node_modules and build."
        switch tooShort.count {
        case 0: return base
        case 1: return base + " Your \(title(tooShort[0].id)) is too short to look for."
        default: return base + " \(tooShort.count) of your keys are too short to look for."
        }
    }

    static func tally(_ r: ScanReport) -> String {
        let files = r.filesChecked == 1 ? "1 file checked" : "\(r.filesChecked.formatted()) files checked"
        return r.skipped == 0 ? files : "\(files), \(r.skipped.formatted()) skipped"
    }

    static func short(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }

    private func head(_ s: String) -> some View { SkinHeading(s, 24, lit: s == "Leak Radar") }
    private func say(_ s: String) -> some View {
        Text(s).font(skin.body(14)).foregroundStyle(skin.text.opacity(0.92)).lineSpacing(3).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
    }
    private func note(_ s: String) -> some View {
        Text(s).font(skin.body(12)).foregroundStyle(skin.soft).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 20)
    }
}

// MARK: - The scope

/// The keys being looked for sit around the rim. While scanning, a foil sweep passes over them
/// and lights a speck for the files read so far.
struct RadarScope: View {
    enum Mode: Equatable { case resting, sweeping(Int), clear }
    let keys: [Provider]
    let mode: Mode
    var title: (String) -> String = { Provider.of($0).title }
    @Environment(\.skin) private var skin
    private var calm: Bool { skin.still }
    @Environment(\.controlActiveState) private var active
    @State private var started = Date.now

    private var sweeping: Bool { if case .sweeping = mode { return true }; return false }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !sweeping || calm || active == .inactive)) { t in
            Canvas { ctx, size in draw(ctx, size, sweeping && !calm ? t.date.timeIntervalSince(started) * (skin.motion == .full ? 1.7 : 0.8) + 0.9 : 0.9) }
        }
        .overlay {
            if mode == .clear {
                Image(systemName: "checkmark").font(.system(size: 40, weight: .bold)).foregroundStyle(skin.isLight ? .white : skin.base)
                    .frame(width: 92, height: 92)
                    .background(Circle().fill(LinearGradient(colors: [skin.bright.mix(with: .white, by: 0.3), skin.bright], startPoint: .top, endPoint: .bottom)))
                    .shadow(color: skin.bright.opacity(0.5), radius: 26)
                    .transition(calm ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(calm ? .easeOut(duration: 0.2) : .spring(duration: 0.38, bounce: 0.3), value: mode == .clear)
        .accessibilityHidden(true)
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ angle: Double) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2), rim = min(size.width, size.height) / 2 - 27
        func disc(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) }
        func at(_ a: Double, _ r: CGFloat) -> CGPoint { CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r) }
        /// 1 just after the sweep has passed, falling to 0 before it comes round again.
        func lit(_ a: Double) -> Double {
            let behind = (angle - a).truncatingRemainder(dividingBy: 2 * .pi)
            return pow(1 - (behind < 0 ? behind + 2 * .pi : behind) / (2 * .pi), 2.6)
        }
        let look = RadarLook(skin), edge = mode == .clear ? look.clear : look.ring

        ctx.fill(disc(rim), with: .radialGradient(Gradient(colors: look.disc), center: c, startRadius: 0, endRadius: rim))
        for f in [0.27, 0.52, 0.77] { ctx.stroke(disc(rim * f), with: .color(edge.opacity(look.grid)), lineWidth: 1) }
        var cross = Path()
        for q in 0..<4 { let a = Double(q) * .pi / 2; cross.move(to: at(a, rim * 0.06)); cross.addLine(to: at(a, rim)) }
        ctx.stroke(cross, with: .color(edge.opacity(look.grid * 0.55)), lineWidth: 1)
        for i in 0..<72 where i % 6 != 0 {
            let a = Double(i) * .pi / 36
            var tick = Path(); tick.move(to: at(a, rim - 5)); tick.addLine(to: at(a, rim - 1))
            ctx.stroke(tick, with: .color(edge.opacity(sweeping && !calm ? 0.18 + 0.6 * lit(a) : 0.2)), lineWidth: 1)
        }

        if mode != .clear && !(sweeping && calm) {
            let k = sweeping ? 1.0 : 0.45
            let tail = Gradient(stops: [.init(color: .clear, location: 0), .init(color: .clear, location: 0.58),
                                        .init(color: look.tail[0].opacity(0.22 * k), location: 0.74), .init(color: look.tail[1].opacity(0.34 * k), location: 0.86),
                                        .init(color: look.tail[2].opacity(0.55 * k), location: 0.95), .init(color: look.tail[3].opacity(0.85 * k), location: 1)])
            var glow = ctx; glow.blendMode = look.pale ? .normal : .plusLighter
            glow.fill(disc(rim), with: .conicGradient(tail, center: c, angle: .radians(angle)))
            var hand = Path(); hand.move(to: c); hand.addLine(to: at(angle, rim))
            glow.stroke(hand, with: .linearGradient(Gradient(colors: [look.speck.opacity(0.15), look.speck.opacity(0.95 * k)]), startPoint: c, endPoint: at(angle, rim)), lineWidth: 1.5)
        }

        if case .sweeping(let files) = mode {
            // A new speck for every doubling or so, up to 44, always in the same places.
            for i in 0..<min(44, Int(log2(Double(files) + 1) * 4)) {
                func chance(_ k: Double) -> Double { let x = sin(Double(i + 1) * k) * 43758.5453; return x - floor(x) }
                let a = chance(12.9898) * 2 * .pi, r = rim * (0.12 + 0.74 * sqrt(chance(78.233)))
                let b = calm ? 0.5 : lit(a), p = at(a, r), s = 1.4 + 1.6 * b
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - s * 3, y: p.y - s * 3, width: s * 6, height: s * 6)), with: .radialGradient(Gradient(colors: [look.tail[3].opacity(0.45 * b), .clear]), center: p, startRadius: 0, endRadius: s * 3))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - s, y: p.y - s, width: s * 2, height: s * 2)), with: .color(look.speck.opacity(0.12 + 0.88 * b)))
            }
        }

        let ends = mode == .clear && skin.theme != .rack && skin.theme != .console ? [look.clear, look.rim[0], look.clear] : look.rim + [look.rim[0]]
        ctx.stroke(disc(rim + look.width / 2 - 0.75), with: .conicGradient(Gradient(colors: ends), center: c, angle: .degrees(-90)), lineWidth: look.width)
        if look.width > 3 {
            ctx.stroke(disc(rim - 0.5), with: .color(.black.opacity(0.45)), lineWidth: 1)
            ctx.stroke(disc(rim + look.width - 1), with: .color(.black.opacity(skin.isLight ? 0.18 : 0.4)), lineWidth: 1)
        }
        ctx.fill(disc(3), with: .color(look.speck.opacity(mode == .clear ? 0 : 0.9)))

        let shown = Array(keys.prefix(14))
        for (i, p) in shown.enumerated() {
            let a = -Double.pi / 2 + Double(i) * 2 * .pi / Double(shown.count), b = sweeping && !calm ? lit(a) : mode == .resting ? 0.35 : 0.6, o = at(a, rim + look.width / 2 - 0.75)
            let first = p.colors.first ?? .white, last = p.colors.last ?? .white, box = CGRect(x: o.x - 13, y: o.y - 13, width: 26, height: 26)
            ctx.fill(Path(ellipseIn: box.insetBy(dx: -13, dy: -13)), with: .radialGradient(Gradient(colors: [first.opacity(0.75 * b), .clear]), center: o, startRadius: 9, endRadius: 26))
            if look.paper {
                ctx.fill(Path(ellipseIn: box.insetBy(dx: -1, dy: -1)), with: .color(Color(hex: 0xFBF5E6)))
                ctx.stroke(Path(ellipseIn: box.insetBy(dx: -1, dy: -1)), with: .color(skin.theme == .rack ? Color(hex: 0xC8934A) : last), lineWidth: 2)
            } else {
                ctx.fill(Path(ellipseIn: box.insetBy(dx: -3, dy: -3)), with: .color(skin.base))
                ctx.fill(Path(ellipseIn: box), with: .linearGradient(Gradient(colors: [last.opacity(0.5), last.opacity(0.2)]), startPoint: box.origin, endPoint: CGPoint(x: box.maxX, y: box.maxY)))
                ctx.stroke(Path(ellipseIn: box.insetBy(dx: 0.5, dy: 0.5)), with: .color(first.opacity(0.8)), lineWidth: 1)
            }
            let ink = look.paper ? Color(hex: 0x24150A) : .white
            // A ready-made bitmap, because this is redrawn many times a second during a scan.
            if let logo = BrandIcons.pixels(for: p.id, style: look.paper ? BrandIcons.visibleStyle(for: p.id, onDark: false) : ServiceMark.style(p), size: 64) {
                ctx.draw(Image(decorative: logo, scale: 1).interpolation(.high), in: CGRect(x: o.x - 8.5, y: o.y - 8.5, width: 17, height: 17))
            } else if p.symbol == "key.fill", let letter = title(p.id).first {
                ctx.draw(Text(String(letter)).font(.system(size: 13, weight: .heavy, design: .rounded)).foregroundStyle(ink), at: o)
            } else {
                ctx.draw(Text(Image(systemName: p.symbol)).font(.system(size: 11, weight: .bold)).foregroundStyle(ink), at: o)
            }
        }
    }
}

/// The scope's instrument: foil glass, a star chart, the device's display, or a brass compass.
private struct RadarLook {
    var disc = [Color(hex: 0x1D2338), Color(hex: 0x0A0C14)]
    var ring = Color.white, grid = 0.13
    var tail = [Color(hex: 0x6C4DFF), Color(hex: 0xC96BFF), Color(hex: 0x6FA0FF), Color(hex: 0x8FE3FF)]     // from the far end to the hand
    var speck = Color.white, clear: Color, rim: [Color], width: CGFloat = 1.5
    var paper = false       // logos on paper
    var pale = false        // dark marks on a light scope

    init(_ s: PanelSkin) {
        clear = s.good; rim = s.iris
        switch s.theme {
        case .holographic: break
        case .orbit:
            disc = [Color(hex: 0x14161B), Color(hex: 0x050608)]; grid = 0.2
            tail = [s.sun[1].mix(with: .black, by: 0.5), s.sun[1].mix(with: .black, by: 0.2), s.sun[1], s.sun[0]]
            rim = [.white.opacity(0.75), .white.opacity(0.3), .white.opacity(0.6), .white.opacity(0.3)]; width = 1
        case .console:
            let d = s.tone.display, lit = Color(hex: d.lit)
            disc = [Color(hex: d.rest), Color(hex: d.glass)]; ring = lit; grid = d.paper ? 0.3 : 0.26; tail = [lit, lit, lit, lit]; speck = lit; clear = lit
            rim = [s.tone.track, s.tone.slit, s.tone.track, s.tone.well]; width = 8; paper = true; pale = d.paper
        case .rack:
            disc = [Color(hex: 0x3F2413), Color(hex: 0x1B0E06)]; ring = Color(hex: 0xF0C67A); grid = 0.3
            tail = [Color(hex: 0x8A4A1C), Color(hex: 0xC07A2C), Color(hex: 0xF0B050), Color(hex: 0xFFE6AE)]; speck = Color(hex: 0xFFF0CC); clear = ring
            rim = [Color(hex: 0xFFE3A6), Color(hex: 0x9C6C30), Color(hex: 0xF0C67A), Color(hex: 0x7E5424)]; width = 7; paper = true
        }
    }
}

// MARK: - Findings

private struct LeakList: View {
    let report: ScanReport
    let title: (String) -> String
    let folder: URL?
    let choose: () -> Void
    let again: (() -> Void)?
    @Environment(\.skin) private var skin

    private struct Found: Identifiable {
        let file: URL, leaks: [Leak]
        var id: String { file.path }
        var inGit: Bool { leaks.contains(where: \.trackedByGit) }
    }

    /// Files in Git come first, because those copies travel.
    private var files: [Found] {
        Dictionary(grouping: report.leaks, by: \.file)
            .map { Found(file: $0.key, leaks: $0.value.sorted { ($0.line, $0.keyName) < ($1.line, $1.keyName) }) }
            .sorted { $0.inGit != $1.inGit ? $0.inGit : $0.file.path.localizedStandardCompare($1.file.path) == .orderedAscending }
    }

    var body: some View {
        let files = files, inGit = files.filter(\.inGit).count
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 21, weight: .semibold)).foregroundStyle(skin.isLight ? .white : skin.base)
                    .frame(width: 46, height: 46)
                    .background(RoundedRectangle(cornerRadius: skin.corner(14), style: .continuous).fill(LinearGradient(colors: [skin.warn, skin.bad], startPoint: .topLeading, endPoint: .bottomTrailing)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    SkinHeading(headline(files.count), 20)
                    Text(urgency(inGit)).font(skin.body(13)).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 60)
            }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 14)
            SkinRule()
            ScrollView { LazyVStack(spacing: 10) { ForEach(files) { card($0) } }.padding(14) }
            SkinRule()
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Make a new key at the provider and turn off the old one. Then have your code get it from KeyDeck, with keydeck run.")
                        .font(skin.body(13, .medium)).fixedSize(horizontal: false, vertical: true)
                    Text("\(RadarPanel.tally(report)). Doesn't cover Git history, or folders like node_modules and build.")
                        .font(skin.body(11)).foregroundStyle(skin.soft).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                VStack(spacing: 6) {
                    if let again { SkinButton("Check again", .main, action: again) }
                    SkinButton("Another folder", small: true, action: choose)
                }
            }.padding(.horizontal, 20).padding(.vertical, 14)
        }
    }

    private func headline(_ files: Int) -> String {
        let n = report.leaks.count, place = files == 1 ? "1 file" : "\(files.formatted()) files"
        if report.truncated { return "First \(n.formatted()) copies, in \(place)" }
        return "\(n.formatted()) \(n == 1 ? "copy" : "copies") found in \(place)\(report.cancelled ? " so far" : "")"
    }
    private func urgency(_ inGit: Int) -> String {
        let git = inGit == 1 ? "One file is in Git. Replace its keys first." : "\(inGit) files are in Git. Replace their keys first."
        if report.gitUnchecked && !report.cancelled {
            return (report.truncated ? "There are more. " : "") + (inGit > 0 ? "\(inGit == 1 ? "One file is" : "\(inGit) files are") in Git, maybe more. Some folders couldn't be checked." : "Git couldn't be checked for some folders, so these may be in it.")
        }
        if report.cancelled { return inGit > 0 ? git : "The scan was stopped, so there may be more. Git wasn't checked." }
        if report.truncated { return "There are more. " + (inGit > 0 ? git : "Clear these, then check again.") }
        return inGit > 0 ? git : "Anyone who gets \(files.count == 1 ? "this file" : "these files") can use the \(report.leaks.count == 1 ? "key" : "keys")."
    }

    private func card(_ f: Found) -> some View {
        let shape = RoundedRectangle(cornerRadius: skin.corner(14), style: .continuous)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        SkinText(f.file.lastPathComponent, .label, 14, .semibold)
                        if f.inGit {
                            Label("In Git", systemImage: "arrow.triangle.branch").labelStyle(.titleAndIcon)
                                .font(.system(size: skin.s(11), weight: .bold)).foregroundStyle(skin.isLight ? .white : skin.base)
                                .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(skin.bad)).fixedSize()
                                .help("This file is tracked by Git, so copies may already be elsewhere")
                        }
                    }
                    Text(place(f.file)).font(skin.quietCode(11)).foregroundStyle(skin.soft)
                        .lineLimit(1).truncationMode(.middle).help(f.file.path)
                }.accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                SkinButton("Show in Finder", symbol: "folder", small: true) { NSWorkspace.shared.activateFileViewerSelecting([f.file]) }
                    .accessibilityLabel("Show \(f.file.lastPathComponent) in Finder")
            }
            ForEach(f.leaks) { l in
                let p = Provider.of(l.keyName)
                HStack(spacing: 9) {
                    KeyChip(provider: p, size: skin.s(25))
                    SkinText(title(l.keyName), .label, 13, .medium).layoutPriority(1)
                    SkinText(l.keyName, .code, 11).foregroundStyle(skin.soft)
                    Spacer(minLength: 8)
                    Text("Line \(l.line)").font(skin.body(12, .medium)).monospacedDigit().fixedSize()
                }.accessibilityElement(children: .combine)
            }
        }
        .padding(12)
        .background(shape.fill(skin.isLight ? Color.white.opacity(0.55) : skin.veil.opacity(0.06)))
        .overlay(shape.strokeBorder(f.inGit ? skin.bad.opacity(0.6) : skin.veil.opacity(0.14)))
    }

    /// The path inside the chosen folder when it's known, otherwise from home.
    private func place(_ file: URL) -> String {
        let dir = file.deletingLastPathComponent().path
        if let folder, dir == folder.path || dir.hasPrefix(folder.path + "/") { return folder.lastPathComponent + dir.dropFirst(folder.path.count) }
        return RadarPanel.short(dir)
    }
}
