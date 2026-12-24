import SwiftUI

/// What a card can honestly say about its key.
struct KeyStatus {
    let word, detail, help: String
    let symbol: String
    let color: Color

    init(entry: KeyEntry, provider p: Provider, info: KeyInfo?, now: Date) {
        let tested = info?.testedAt.map { "Tested \(Theme.ago($0, now))" }
        switch info?.lastTest {
        case .works(let why)?:
            (word, symbol, color) = ("Works", "checkmark.seal.fill", Theme.good)
            detail = tested ?? "Tested"; help = why
        case .rejected(let why)?:
            (word, symbol, color) = ("Not accepted", "xmark.octagon.fill", Theme.bad)
            detail = tested ?? "Tested"; help = why
        case .unknown(let why)?:
            (word, symbol, color) = ("No answer", "questionmark.circle.fill", Theme.warn)
            detail = tested ?? "Tested"; help = why
        case nil:
            if let problem = p.problem(with: entry.value) {
                (word, symbol, color) = ("Check this key", "exclamationmark.triangle.fill", Theme.warn)
                detail = problem.count <= 20 ? problem : "Unexpected format"; help = problem
            } else if p.prefixes.isEmpty && p.pattern == nil {
                (word, symbol, color) = ("Saved", "tray.and.arrow.down.fill", .white.opacity(0.85))
                detail = "Not tested yet"; help = "This service's keys have no fixed format to check"
            } else {
                (word, symbol, color) = ("Looks right", "checkmark.circle", Theme.good)
                detail = "Not tested yet"; help = "The format is right. This doesn't check whether the service accepts it"
            }
        }
    }
}

/// A service's logo, in color where that can be seen on dark and in white otherwise.
/// Without a logo it's the service's symbol, or the initial of a name KeyDeck doesn't know. Always whole and undistorted.
struct ServiceMark: View {
    let provider: Provider
    let size: CGFloat

    /// Color, unless the logo is so deep that it would sink into a dark card, like Qwen's blue.
    static func style(_ p: Provider) -> BrandStyle {
        guard BrandIcons.visibleStyle(for: p.id, onDark: true) == .color, let service = p.service else { return .mono }
        return lock.withLock {
            if let hit = styles[service] { return hit }
            let style: BrandStyle = brightness(p.id) < 0.12 ? .mono : .color
            styles[service] = style
            return style
        }
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var styles: [String: BrandStyle] = [:]

    /// How light the color logo is on average, 0...1, as the eye weighs it.
    static func brightness(_ name: String) -> Double {
        guard let data = BrandIcons.pixels(for: name, style: .color, size: 32)?.dataProvider?.data as Data? else { return 1 }
        var light = 0.0, ink = 0.0
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        for i in stride(from: 0, to: data.count - 3, by: 4) where data[i + 3] > 0 {
            let a = Double(data[i + 3]) / 255
            func part(_ k: Int) -> Double { linear(min(1, Double(data[i + k]) / 255 / a)) }
            light += a * (0.2126 * part(0) + 0.7152 * part(1) + 0.0722 * part(2)); ink += a
        }
        return ink > 0 ? light / ink : 1
    }

    var body: some View {
        Group {
            if BrandIcons.has(provider.id) {
                BrandIcon(provider.id, style: Self.style(provider))
            } else if provider.symbol == "key.fill", !provider.id.isEmpty, let letter = provider.title.first {
                Text(String(letter)).font(.system(size: size * 0.86, weight: .heavy, design: .rounded))
            } else {
                Image(systemName: provider.symbol).resizable().scaledToFit().fontWeight(.semibold).padding(size * 0.09)
            }
        }
        .foregroundStyle(.white).frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// The logo as a card's artwork, dark behind and ringed with the service's own light, so it stands out and the foil shows around it. While `lit`, a glint follows the pointer.
struct CardArt: View {
    let provider: Provider
    let size: CGSize
    var raise: CGFloat = 0  // moves the logo up to clear a title
    var lit = false

    var body: some View {
        let c = provider.colors, side = min(size.width * 0.5, size.height * 0.88)
        ZStack {
            RadialGradient(stops: [.init(color: Theme.ink.opacity(0.62), location: 0), .init(color: Theme.ink.opacity(0.42), location: 0.34),
                                   .init(color: (c.first ?? .gray).opacity(0.36), location: 0.62), .init(color: .clear, location: 1)],
                           center: .center, startRadius: 0, endRadius: size.width * 0.5)
                .frame(width: size.width, height: size.width)
            ServiceMark(provider: provider, size: side)
                .overlay { if lit { Glint().mask(ServiceMark(provider: provider, size: side)) } }
                .shadow(color: .black.opacity(0.5), radius: 9, y: 5)
        }
        .offset(y: -raise)
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private struct Glint: View {
        @ObservedObject private var light = FoilLight.shared
        var body: some View {
            let at = (light.at.x * 5 + light.at.y * 2).truncatingRemainder(dividingBy: 1) * 1.8 - 0.4
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white.opacity(0.42), location: 0.5), .init(color: .clear, location: 1)],
                           startPoint: UnitPoint(x: at - 0.3, y: 0.1), endPoint: UnitPoint(x: at + 0.3, y: 0.5))
        }
    }
}

/// A small foil card with a logo and nothing else to press, for previews.
struct SampleCard<Label: View>: View {
    let provider: Provider
    let size: CGSize
    var raise: CGFloat = 0
    @ViewBuilder let label: Label
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            CardArt(provider: provider, size: size, raise: raise)
            label.padding(14)
        }
        .frame(width: size.width, height: size.height)
        .holoCard(colors: provider.colors, cornerRadius: size.width * 0.11)
    }
}

struct KeyCard: View {
    struct Actions { let reveal, copy, test, replace, rename, delete: () -> Void }

    let entry: KeyEntry
    let title: String       // the person's own label, or the service
    let info: KeyInfo?
    let revealed: Bool
    let testing: Bool
    let focused: Bool
    let size: CGSize
    let now: Date
    let actions: Actions
    let hovering: (Bool) -> Void
    @State private var hover = false
    @State private var burst = 0
    @ObservedObject private var prefs = Prefs.shared
    @Pace private var pace

    private var provider: Provider { Provider.of(entry.name) }
    private var canTest: Bool { KeyTester.canTest(entry.name) }
    private var big: Bool { size.width >= 250 }

    var body: some View {
        let p = provider, status = KeyStatus(entry: entry, provider: p, info: info, now: now)
        let lead = p.colors.first ?? .white
        let badge = prefs.flag(HoloOptions.ages) ? info?.changed : nil
        let pad: CGFloat = big ? 16 : 12, name: CGFloat = big ? 22 : 18, gap: CGFloat = big ? 11 : 8
        let words = ceil(prefs.scaled(name) * 1.25) + 1 + HoloText.height(11) + valueHeight + statusHeight + 34 + 3 * gap + 1
        let top = pad + (prefs.flag(HoloOptions.ages) ? HoloText.height(11) + 2 : 0)     // room for a badge on every card, so logos line up
        let art = CGSize(width: size.width, height: max(36, size.height - top - pad - words))
        ZStack(alignment: .top) {
            CardArt(provider: p, size: art, lit: (hover || focused) && pace != .still).padding(.top, top)

            VStack(alignment: .leading, spacing: 0) {
                if let changed = badge {
                    HoloText(Theme.age(changed, now), .label, 11, .semibold)
                        .padding(.horizontal, 8).frame(height: HoloText.height(11) + 6)
                        .background(Capsule().fill(Theme.ink.opacity(0.62)))
                        .help("Last changed \(changed.sane.formatted(date: .long, time: .omitted))")
                }
                Spacer(minLength: 0)
                DeckHeading(title, size: name, style: .calm, tint: lead, role: .label).help(title)
                HoloText(entry.name, .code, 11, cut: .middle).foregroundStyle(.white.opacity(0.78)).padding(.top, 1)
                valueWindow(lead).padding(.top, gap)
                statusRow(status).padding(.top, gap)
                actionRow(lead).padding(.top, gap + 1)
            }
            .padding(pad)
        }
        .foregroundStyle(.white)
        .frame(width: size.width, height: size.height)
        .holoCard(colors: p.colors, cornerRadius: 22, isActive: hover || focused)
        .overlay {
            if focused {
                RoundedRectangle(cornerRadius: 27, style: .continuous).strokeBorder(.white, lineWidth: 2.5).padding(-6)
                    .allowsHitTesting(false)
            }
        }
        .overlay { SparkBurst(trigger: burst, colors: p.colors).allowsHitTesting(false).accessibilityHidden(true) }
        .zIndex(hover || focused ? 1 : 0)
        .onHover { hover = $0; hovering($0) }
        .contextMenu { menu }
        .onChange(of: info) { old, new in
            if let new, new.changed != old?.changed { burst += 1 }
            else if let new, new.testedAt != old?.testedAt, case .works = new.lastTest { burst += 1 }
        }
        .task {
            guard let c = info?.changed, abs(c.timeIntervalSinceNow) < 2 else { return }
            try? await Task.sleep(for: .milliseconds(250)); burst += 1
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(title), \(entry.name). \(testing ? "Testing" : "\(status.word). \(status.detail)")")
        .accessibilityActions { menu }
    }

    private var valueHeight: CGFloat { max(big ? 36 : 32, HoloText.height(12) + 14) }
    private var statusHeight: CGFloat { HoloText.height(12) + HoloText.height(11) + 1 }

    /// The key itself is the show and hide control.
    private func valueWindow(_ lead: Color) -> some View {
        Button(action: actions.reveal) {
            HStack(spacing: 8) {
                DecodeText(text: entry.value, revealed: revealed, font: HoloText.nsFont(.code, 12))
                    .foregroundStyle(.white.opacity(revealed ? 1 : 0.7))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: revealed ? "eye.slash.fill" : "eye.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(lead)
            }
            .padding(.horizontal, 10).frame(height: valueHeight)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.black.opacity(0.55)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(revealed ? lead.opacity(0.8) : .white.opacity(0.14)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(revealed ? "Hide key" : "Show key")
        .accessibilityLabel(revealed ? "Hide key" : "Show key")
    }

    private func statusRow(_ s: KeyStatus) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    if testing { ProgressView().controlSize(.mini) } else { Image(systemName: s.symbol).font(.system(size: 12, weight: .semibold)) }
                    HoloText(testing ? "Testing" : s.word, .label, 12, .semibold)
                }.foregroundStyle(testing ? .white : s.color)
                HoloText(testing ? "Asking the service" : s.detail, .label, 11).foregroundStyle(.white.opacity(0.74))
            }
            .help(s.help).accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if canTest && !testing {
                Button(action: actions.test) { HoloText("Test", .label, 13, .medium) }.buttonStyle(Glass(height: 26, padding: 10)).fixedSize()
                    .help("Send this key to its own service to see if it works")
                    .accessibilityLabel("Test key")
            }
        }.frame(height: statusHeight)
    }

    private func actionRow(_ lead: Color) -> some View {
        HStack(spacing: 7) {
            Button(action: actions.copy) {
                ViewThatFits(in: .horizontal) {
                    HoloLabel("Copy", "square.on.square").fixedSize()
                    HoloLabel("Copy").fixedSize()       // on a small card the word matters more than the symbol
                    Image(systemName: "square.on.square")
                }.frame(maxWidth: .infinity)
            }.buttonStyle(Pill(tint: lead)).help("Copy key").accessibilityLabel("Copy key")
            Button(action: actions.replace) { Image(systemName: "arrow.triangle.2.circlepath") }
                .buttonStyle(Glass(padding: 0)).help("Replace key").accessibilityLabel("Replace key")
            Button(action: actions.delete) { Image(systemName: "trash") }
                .buttonStyle(Glass(padding: 0, tint: Theme.bad)).help("Delete key").accessibilityLabel("Delete key")
        }
    }

    @ViewBuilder private var menu: some View {
        Button(revealed ? "Hide key" : "Show key", systemImage: revealed ? "eye.slash" : "eye", action: actions.reveal)
        Button("Copy key", systemImage: "square.on.square", action: actions.copy)
        if canTest { Button("Test key", systemImage: "checkmark.seal", action: actions.test).disabled(testing) }
        Divider()
        Button("Rename…", systemImage: "character.cursor.ibeam", action: actions.rename)
        Button("Replace key", systemImage: "arrow.triangle.2.circlepath", action: actions.replace)
        Button("Delete key", systemImage: "trash", role: .destructive, action: actions.delete)
    }
}

/// An empty place in the deck, shown while there are only a few cards.
struct EmptySlot: View {
    let size: CGSize
    let add: () -> Void
    @State private var hover = false
    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        Button(action: add) {
            VStack(spacing: 10) {
                Image(systemName: "plus").font(.system(size: 30, weight: .semibold))
                DeckHeading("Add a key", size: 18)
                Text("Or paste one with ⌘V,\nor drop a .env file here").font(HoloText.font(.label, 12)).fixedSize(horizontal: false, vertical: true).foregroundStyle(Theme.dim).multilineTextAlignment(.center)
            }
            .padding(14)
            .foregroundStyle(.white).frame(width: size.width, height: size.height)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.ink.opacity(hover ? 0.65 : 0.4)))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(hover ? 0.6 : 0.28), style: StrokeStyle(lineWidth: 1.5, dash: [7, 7])))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.animation(.easeOut(duration: 0.15), value: hover)
        .help("Add a key").accessibilityLabel("Add a key")
    }
}
