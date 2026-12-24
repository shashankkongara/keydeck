import AppKit
import SwiftUI

/// KeyDeck's settings, dressed in the theme they change.
struct SettingsView: View {
    enum Pane: String, CaseIterable, Identifiable {
        case theme, fonts, motion, keys, privacy
        var id: String { rawValue }
        var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
        var symbol: String { switch self { case .theme: "paintpalette"; case .fonts: "textformat"; case .motion: "circle.dotted.and.circle"; case .keys: "key"; case .privacy: "lock" } }
    }

    @ObservedObject var deck: Deck
    @ObservedObject private var prefs = Prefs.shared
    @State private var pane: Pane
    @State private var role: FontRole?
    @State private var asking = false
    @State private var window: NSWindow?
    @FocusState private var onRail: Bool

    static let size = CGSize(width: 900, height: 680)

    init(deck: Deck, pane: Pane = .theme, role: FontRole? = nil) { self.deck = deck; _pane = State(initialValue: pane); _role = State(initialValue: role) }

    var body: some View {
        SettingsBody(deck: deck, prefs: prefs, pane: $pane, role: $role, asking: $asking)
            .frame(width: Self.size.width, height: Self.size.height)
            .skinned()
            .background { shortcuts }
            .background(WindowReader(window: $window))
            .onChange(of: window) { dress() }
            .preferredColorScheme(PanelSkin.now.isLight ? .light : .dark)
            .confirmationDialog("Reset how KeyDeck looks?", isPresented: $asking) {
                Button("Reset appearance", role: .destructive) { prefs.resetAppearance() }
            } message: { Text("Fonts, text size, motion and the options of all four themes go back to how they came. Your theme, your keys and your privacy settings stay as they are.") }
    }

    /// The theme runs to the window's edges, under the title bar.
    private func dress() {
        guard let w = window else { return }
        w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.styleMask.insert(.fullSizeContentView)
        w.isMovableByWindowBackground = true; w.title = "KeyDeck Settings"
    }

    private var shortcuts: some View {
        ForEach(Array(Pane.allCases.enumerated()), id: \.element) { i, p in Button(p.title) { pane = p }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)"))) }
            .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
    }
}

private struct SettingsBody: View {
    @ObservedObject var deck: Deck
    @ObservedObject var prefs: Prefs
    @Binding var pane: SettingsView.Pane
    @Binding var role: FontRole?
    @Binding var asking: Bool
    @Environment(\.skin) private var skin
    @FocusState private var onRail: Bool

    var body: some View {
        HStack(spacing: 0) {
            rail.frame(width: 178 + 60 * (skin.scale - 1))
            SkinRule(vertical: true)
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: 0).id("top")
                        SkinHeading(pane.title, 26, lit: true).padding(.bottom, 18)
                        switch pane {
                        case .theme: ThemePane(deck: deck, prefs: prefs)
                        case .fonts: FontPane(prefs: prefs, open: $role)
                        case .motion: MotionPane(prefs: prefs)
                        case .keys: KeysPane(deck: deck, prefs: prefs)
                        case .privacy: PrivacyPane(deck: deck, prefs: prefs)
                        }
                    }
                    .padding(.horizontal, 26).padding(.top, 34).padding(.bottom, 28).frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: pane) { scroller.scrollTo("top") }
            }
        }
        .ignoresSafeArea()
        .background { SkinMaterial().ignoresSafeArea() }
        .onAppear { onRail = true }
    }

    private var rail: some View {
        VStack(alignment: .leading, spacing: 3) {
            SkinWordmark(theme: skin.theme, cap: 17).frame(height: 32, alignment: .leading).padding(.leading, 10).padding(.bottom, 2)
            SkinText("Settings", .label, 12, .medium).foregroundStyle(skin.soft).padding(.leading, 11).padding(.bottom, 12)
            ForEach(SettingsView.Pane.allCases) { p in
                Button { pane = p } label: {
                    HStack(spacing: 10) {
                        Image(systemName: p.symbol).font(.system(size: skin.s(13), weight: .semibold)).frame(width: 20)
                        SkinText(p.title, .label, 14, pane == p ? .semibold : .medium)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10).frame(height: skin.s(36)).contentShape(Rectangle())
                    .background { if pane == p { SkinSelection() } }
                }
                .buttonStyle(.plain).accessibilityAddTraits(pane == p ? .isSelected : [])
            }
            Spacer()
            SkinButton("Reset appearance", small: true) { asking = true }.padding(.leading, 2)
        }
        .padding(.horizontal, 12).padding(.top, 46).padding(.bottom, 18)
        .frame(maxHeight: .infinity)
        .background { Color.black.opacity(skin.isLight ? 0.045 : 0.18) }
        .focusable().focused($onRail).focusEffectDisabled()
        .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { k in
            let all = SettingsView.Pane.allCases, i = all.firstIndex(of: pane)! + (k.key == .downArrow ? 1 : -1)
            if all.indices.contains(i) { pane = all[i] }
            return .handled
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Settings sections")
    }
}

// MARK: - Pieces the panes share

/// A setting: its name and a line about it on the left, its control on the right or below.
struct SettingRow<C: View>: View {
    let title: String
    var help: String? = nil
    var below = false
    @ViewBuilder let control: C
    @Environment(\.skin) private var skin
    var body: some View {
        let words = VStack(alignment: .leading, spacing: 3) {
            SkinText(title, .label, 14, .semibold)
            if let help { Text(help).font(skin.body(12)).foregroundStyle(skin.soft).lineSpacing(1.5).fixedSize(horizontal: false, vertical: true) }
        }
        Group {
            if below { VStack(alignment: .leading, spacing: 10) { words; control }.frame(maxWidth: .infinity, alignment: .leading) }
            else { HStack(alignment: .center, spacing: 20) { words.frame(maxWidth: .infinity, alignment: .leading); control } }
        }.padding(.vertical, 13).accessibilityElement(children: .contain)
    }
}

/// Rows on one plate, with a line between them.
struct SettingGroup<C: View>: View {
    @ViewBuilder let content: C
    @Environment(\.skin) private var skin
    var body: some View {
        Group(subviews: content) { rows in
            VStack(spacing: 0) { ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in if i > 0 { SkinRule() }; row } }
        }
        .padding(.horizontal, 16)
        .background(SkinTile(radius: skin.corner(14)))
    }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { SkinHeading(text, 17).padding(.top, 26).padding(.bottom, 12) }
}

// MARK: - Theme

struct ThemePane: View {
    let deck: Deck
    @ObservedObject var prefs: Prefs
    @Environment(\.skin) private var skin

    private var keys: [ThemePicture.Key] {
        let mine = deck.entries.prefix(10).map { ThemePicture.Key(id: $0.name, title: deck.title($0.name)) }
        let extra = ["ANTHROPIC_API_KEY", "GEMINI_API_KEY", "OPENAI_API_KEY", "GITHUB_TOKEN", "MISTRAL_API_KEY", "HF_TOKEN", "STRIPE_API_KEY", "GROQ_API_KEY"]
            .filter { n in !mine.contains { $0.id == n } }.map { ThemePicture.Key(id: $0, title: Provider.of($0).title) }
        return Array((mine + extra).prefix(10))
    }

    var body: some View {
        let keys = keys
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible())], spacing: 16) {
            ForEach(AppTheme.allCases) { t in ThemeTile(theme: t, keys: keys, on: prefs.theme == t) { prefs.theme = t } }
        }
        let options = ThemeHost.options(prefs.theme)
        if !options.isEmpty {
            SectionTitle("\(prefs.theme.title) options")
            SettingGroup { ForEach(options) { OptionRow(option: $0, prefs: prefs) } }.id(prefs.theme)
        }
    }
}

private struct ThemeTile: View {
    let theme: AppTheme, keys: [ThemePicture.Key], on: Bool
    let pick: () -> Void
    @State private var hover = false
    @State private var began = Date.now
    @Environment(\.skin) private var skin
    @Environment(\.controlActiveState) private var active

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: skin.corner(13), style: .continuous)
        Button(action: pick) {
            VStack(alignment: .leading, spacing: 9) {
                // Moves only under the pointer, so an open Settings window costs nothing.
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !hover || skin.still || active == .inactive)) { t in
                    ThemePicture(theme: theme, keys: keys, time: hover && !skin.still ? t.date.timeIntervalSince(began) * (skin.motion == .gentle ? 0.5 : 1) : 0)
                }
                .scaledToWidth(ThemePicture.size)
                .clipShape(shape).overlay(shape.strokeBorder(skin.veil.opacity(0.25)))
                .overlay { if on { shape.inset(by: -4).stroke(skin.mark, lineWidth: 2.5) } }
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        SkinText(theme.title, .label, 14, .semibold)
                        Text(theme.blurb).font(skin.body(12)).foregroundStyle(skin.soft).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 0)
                    if on { Image(systemName: "checkmark.circle.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(skin.mark) }
                }.padding(.horizontal, 2)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0; if $0 { began = .now } }
        .accessibilityLabel("\(theme.title). \(theme.blurb)").accessibilityAddTraits(on ? .isSelected : [])
    }
}

private extension View {
    /// Scales a fixed-size drawing to the width it's given.
    func scaledToWidth(_ size: CGSize) -> some View {
        Color.clear.aspectRatio(size.width / size.height, contentMode: .fit)
            .overlay { GeometryReader { g in self.scaleEffect(g.size.width / size.width, anchor: .topLeading).frame(width: g.size.width, height: g.size.height, alignment: .topLeading) } }
    }
}

/// Draws whatever a theme asks for.
private struct OptionRow: View {
    let option: ThemeOption
    @ObservedObject var prefs: Prefs
    var body: some View {
        switch option.kind {
        case .slider(let range, let low, let high):
            SettingRow(title: option.title, help: option.help) {
                let usual: Double? = { if case .number(let n) = option.fallback { return n }; return nil }()
                SkinSlider(title: option.title, value: Binding(get: { prefs.number(option) }, set: { prefs.set(option, .number($0)) }), range: range, low: low, high: high, mark: usual,
                           spoken: { "\(Int((($0 - range.lowerBound) / (range.upperBound - range.lowerBound) * 100).rounded())) percent" }).frame(width: 300)
            }
        case .toggle:
            SettingRow(title: option.title, help: option.help) {
                Toggle(option.title, isOn: Binding(get: { prefs.flag(option) }, set: { prefs.set(option, .flag($0)) })).toggleStyle(SkinSwitch()).labelsHidden()
            }
        case .choice(let all):
            SettingRow(title: option.title, help: option.help, below: true) {
                SkinChoice(title: option.title, items: all.map { .init(id: $0.id, title: $0.title, swatch: $0.swatch) }, chosen: prefs.text(option)) { prefs.set(option, .text($0)) }
            }
        }
    }
}

// MARK: - Motion

struct MotionPane: View {
    @ObservedObject var prefs: Prefs
    @Environment(\.skin) private var skin
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        VStack(spacing: 10) { ForEach(Motion.allCases) { m in RadioTile(title: title(m), line: line(m), on: prefs.motion == m, pick: { prefs.motion = m }) { MotionSample(motion: m) } } }
        if reduce {
            Label("Reduce Motion is on in your Mac's settings, so KeyDeck stays still whatever you choose here.", systemImage: "info.circle")
                .font(skin.body(13)).foregroundStyle(skin.soft).fixedSize(horizontal: false, vertical: true).padding(.top, 16)
        }
    }
    private func title(_ m: Motion) -> String { switch m { case .full: "Full"; case .gentle: "Gentle"; case .still: "Still" } }
    private func line(_ m: Motion) -> String {
        switch m { case .full: "Everything moves as it was designed to."; case .gentle: "Slower and smaller, and nothing bounces."; case .still: "Nothing moves. Changes happen at once." }
    }
}

/// One of a few big choices, with a small picture of what it does.
struct RadioTile<P: View>: View {
    let title: String, line: String, on: Bool
    let pick: () -> Void
    @ViewBuilder let picture: P
    @State private var hover = false
    @Environment(\.skin) private var skin
    var body: some View {
        Button(action: pick) {
            HStack(spacing: 16) {
                picture.accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    SkinText(title, .label, 15, .semibold)
                    Text(line).font(skin.body(13)).foregroundStyle(skin.soft).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 17, weight: .semibold)).foregroundStyle(on ? skin.mark : skin.soft.opacity(0.7))
            }
            .padding(.horizontal, 16).padding(.vertical, 13).contentShape(Rectangle())
            .background { if on { SkinSelection(radius: skin.corner(14)) } else { SkinTile(hover: hover, radius: skin.corner(14)) } }
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .accessibilityLabel("\(title). \(line)").accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A dot on a track, moving the way this setting moves things.
private struct MotionSample: View {
    let motion: Motion
    @Environment(\.skin) private var skin
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.controlActiveState) private var active
    var body: some View {
        let fixed = motion == .still || reduce
        TimelineView(.animation(minimumInterval: 1 / 30, paused: fixed || active == .inactive)) { t in
            Canvas { ctx, size in
                let mid = size.height / 2, run = size.width - 26
                var track = Path(); track.move(to: CGPoint(x: 13, y: mid)); track.addLine(to: CGPoint(x: 13 + run, y: mid))
                ctx.stroke(track, with: .color(skin.veil.opacity(0.28)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                let s = t.date.timeIntervalSinceReferenceDate, x: Double = fixed ? 0.5 : motion == .full ? 0.5 + 0.5 * sin(s * 2.6) : 0.5 + 0.22 * sin(s * 1.0)
                for g in (0..<(fixed ? 1 : motion == .full ? 6 : 3)).reversed() {
                    let back = motion == .full ? 0.5 + 0.5 * sin((s - Double(g) * 0.035) * 2.6) : 0.5 + 0.22 * sin((s - Double(g) * 0.05) * 1.0), p = g == 0 ? x : back
                    ctx.fill(Path(ellipseIn: CGRect(x: 13 + run * p - 8, y: mid - 8, width: 16, height: 16)), with: .color(skin.mark.opacity(g == 0 ? 1 : 0.16)))
                }
            }
        }.frame(width: 112, height: 34)
    }
}

// MARK: - Keys

struct KeysPane: View {
    let deck: Deck
    @ObservedObject var prefs: Prefs
    @Environment(\.skin) private var skin

    var body: some View {
        VStack(spacing: 8) {
            ForEach(KeyOrder.allCases) { o in
                let (title, line, symbol) = words(o)
                RadioTile(title: title, line: line, on: prefs.order == o, pick: { prefs.order = o }) {
                    Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(skin.text).frame(width: 30)
                }
            }
        }.accessibilityElement(children: .contain).accessibilityLabel("Order of your keys")
        SectionTitle("Menu bar")
        SettingGroup {
            SettingRow(title: "Show KeyDeck in the menu bar", help: "Find and copy a key from any app, even with this window closed.") {
                Toggle("Show KeyDeck in the menu bar", isOn: $prefs.menuBar).toggleStyle(SkinSwitch()).labelsHidden()
            }
        }
    }
    private func words(_ o: KeyOrder) -> (String, String, String) {
        switch o {
        case .file: ("As in the file", "The order they have in your keys file.", "doc.plaintext")
        case .name: ("By name", "A to Z, using the names you see.", "textformat.abc")
        case .newest: ("Newest first", "Keys you added or replaced lately come first.", "clock")
        case .attention: ("Needs attention first", "Refused keys, then keys whose format looks wrong.", "exclamationmark.triangle")
        }
    }
}

// MARK: - Privacy

struct PrivacyPane: View {
    let deck: Deck
    @ObservedObject var prefs: Prefs
    @Environment(\.skin) private var skin

    var body: some View {
        SettingGroup {
            SettingRow(title: "Hide a shown key after", help: "It also hides when you switch to another app.", below: true) {
                choice("Hide a shown key after", Prefs.hideChoices, prefs.hideAfter) { prefs.hideAfter = $0 }
            }
            SettingRow(title: "Clear the clipboard after", help: "Only if the key you copied is still there. It's also cleared when you quit.", below: true) {
                choice("Clear the clipboard after", Prefs.clearChoices, prefs.clearAfter) { prefs.clearAfter = $0 }
            }
            SettingRow(title: "Ask for Touch ID again after", help: "Showing or copying a key needs Touch ID or your Mac's password.", below: true) {
                choice("Ask for Touch ID again after", Prefs.lockChoices, prefs.lockAfter) { prefs.lockAfter = $0; deck.lock() }
            }
        }
        SectionTitle("Where your keys are")
        SettingGroup {
            HStack(spacing: 14) {
                Image(systemName: "doc.text").font(.system(size: 20, weight: .medium)).foregroundStyle(skin.mark).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text((deck.file.url.path as NSString).abbreviatingWithTildeInPath).font(skin.quietCode(13)).lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(deck.file.url.path)
                    Text("A text file on this Mac. KeyDeck sends a key only to its own service, and only when you test it.").font(skin.body(12)).foregroundStyle(skin.soft).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                SkinButton("Show in Finder", symbol: "folder", small: true) { NSWorkspace.shared.activateFileViewerSelecting([deck.file.url]) }
            }.padding(.vertical, 14)
        }
    }

    private func choice(_ title: String, _ all: [Int], _ now: Int, _ set: @escaping (Int) -> Void) -> some View {
        SkinChoice(title: title, items: all.map { .init(id: $0, title: Self.span($0)) }, chosen: now, pick: set)
    }
    static func span(_ s: Int) -> String {
        switch s { case 0: "Every time"; case 60: "1 minute"; case let s where s >= 120: "\(s / 60) minutes"; default: "\(s) seconds" }
    }
}
