import SwiftUI

struct FontPane: View {
    @ObservedObject var prefs: Prefs
    @Binding var open: FontRole?
    @Environment(\.skin) private var skin

    var body: some View {
        VStack(spacing: 10) {
            ForEach(FontRole.allCases) { r in RoleTile(role: r, prefs: prefs, open: open == r) { withAnimation(skin.still ? nil : .snappy(duration: 0.22)) { open = open == r ? nil : r } } }
        }
        SectionTitle("Text size")
        SettingGroup {
            VStack(alignment: .leading, spacing: 12) {
                SkinSlider(title: "Text size", value: $prefs.textScale, range: Prefs.scaleRange, step: 0.05, low: "Smaller", high: "Larger", mark: 1, spoken: { "\(Int(($0 * 100).rounded())) percent" })
                HStack(spacing: 12) {
                    KeyChip(provider: Provider.of("ANTHROPIC_API_KEY"), size: skin.s(32))
                    VStack(alignment: .leading, spacing: 1) {
                        SkinText("Claude", .label, 14, .semibold)
                        SkinText("ANTHROPIC_API_KEY", .code, 11).foregroundStyle(skin.soft)
                    }
                    Spacer()
                    Text("\(Int((prefs.textScale * 100).rounded()))%").font(skin.body(13, .medium)).monospacedDigit().foregroundStyle(skin.soft)
                }
            }.padding(.vertical, 14)
        }
    }
}

/// One use of type: a sample as it looks now, and the ways to change it.
private struct RoleTile: View {
    let role: FontRole
    @ObservedObject var prefs: Prefs
    let open: Bool
    let toggle: () -> Void
    @State private var hover = false
    @Environment(\.skin) private var skin

    private var title: String { switch role { case .title: "App name"; case .heading: "Headings"; case .label: "Names and buttons"; case .code: "Keys and code" } }

    var body: some View {
        let face = prefs.face(role), gone = face != .theme && face.nsFont(size: 12) == nil
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 3) {
                        SkinText(title, .label, 13, .semibold)
                        Text(FontLibrary.title(face)).font(skin.body(12)).foregroundStyle(skin.soft).lineLimit(1)
                    }.frame(width: 150 + 40 * (skin.scale - 1), alignment: .leading)
                    sample.frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)).foregroundStyle(skin.soft).rotationEffect(.degrees(open ? 180 : 0))
                }
                .padding(.horizontal, 16).frame(height: 74).contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { hover = $0 }
            .accessibilityLabel("\(title), \(FontLibrary.title(face))").accessibilityHint(open ? "Closes the list of fonts" : "Opens the list of fonts")
            if gone { note("\(FontLibrary.title(face)) isn't installed any more, so the theme's own font is used.", "info.circle").padding(.horizontal, 16).padding(.bottom, 12) }
            if role == .code { warning(face).padding(.horizontal, 16) }
            if open {
                SkinRule()
                FontPicker(role: role, prefs: prefs).padding(16)
            }
        }
        .background(SkinTile(hover: hover && !open, radius: skin.corner(14)))
        .clipShape(RoundedRectangle(cornerRadius: skin.corner(14), style: .continuous))
    }

    @ViewBuilder private var sample: some View {
        switch role {
        case .title: SkinWordmark(theme: skin.theme, cap: 24)
        case .heading: SkinHeading("Your deck is ready", 23, lit: true)
        case .label:
            HStack(spacing: 11) {
                KeyChip(provider: Provider.of("GEMINI_API_KEY"), size: 32)
                SkinText("Gemini", .label, 17, .semibold)
                Label("Works", systemImage: "checkmark.circle.fill").font(skin.body(13, .medium)).foregroundStyle(skin.good).fixedSize()
                SkinButton("Copy", symbol: "doc.on.doc", .main, small: true) {}.disabled(false).allowsHitTesting(false)
            }
        case .code:
            VStack(alignment: .leading, spacing: 3) {
                SkinText("OPENAI_API_KEY", .code, 15, .medium)
                SkinText("sk-demo-0O1lI-5S8B-qzXvR7", .code, 13).foregroundStyle(skin.soft)
            }
        }
    }

    @ViewBuilder private func warning(_ face: Typeface) -> some View {
        if let pair = FontLibrary.lookalikes(face) {
            note("In this font, \(pair) are hard to tell apart. Copying a key always gives the right characters.", "eye.trianglebadge.exclamationmark").padding(.bottom, 12)
        }
    }

    private func note(_ s: String, _ symbol: String) -> some View {
        Label(s, systemImage: symbol).font(skin.body(12)).foregroundStyle(skin.warn).fixedSize(horizontal: false, vertical: true)
    }
}

private struct FontPicker: View {
    let role: FontRole
    @ObservedObject var prefs: Prefs
    @ObservedObject private var library = FontLibrary.shared
    @State private var query = ""
    @State private var cursor: String?
    @State private var everything = false       // for code, show fonts whose letters vary in width too
    @FocusState private var typing: Bool
    @Environment(\.skin) private var skin

    private var found: [FontLibrary.Family] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return library.families.filter { (role != .code || everything || $0.fixed || !q.isEmpty) && (q.isEmpty || $0.name.localizedCaseInsensitiveContains(q)) }
    }

    var body: some View {
        let now = prefs.face(role), found = found
        VStack(alignment: .leading, spacing: 14) {
            Flow(spacing: 7) { ForEach([Typeface.theme] + FontLibrary.picks(role), id: \.self) { t in FaceTile(face: t, on: t == now) { prefs.setFace(role, t) } } }
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(skin.soft)
                    TextField("", text: $query, prompt: Text(library.families.isEmpty ? "Reading your fonts" : "Search all \(library.families.count) fonts").foregroundStyle(skin.soft)).textFieldStyle(.plain).font(skin.body(13))
                        .focused($typing).accessibilityLabel("Search all fonts")
                        .onSubmit { if let n = cursor ?? (query.isEmpty ? nil : self.found.first?.name) { prefs.setFace(role, .family(n)) } }
                        .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { k in
                            let all = self.found
                            guard !all.isEmpty else { return .handled }
                            let i = all.firstIndex { $0.name == cursor } ?? (k.key == .downArrow ? -1 : all.count)
                            cursor = all[min(max(i + (k.key == .downArrow ? 1 : -1), 0), all.count - 1)].name
                            return .handled
                        }
                }.modifier(SkinField(on: typing, height: 32))
                if role == .code {
                    HStack(spacing: 8) {
                        Text("Any width").font(skin.body(12)).foregroundStyle(skin.soft)
                        Toggle("Show fonts whose letters vary in width", isOn: $everything).toggleStyle(SkinSwitch()).labelsHidden()
                    }.fixedSize().help("Also list fonts whose letters vary in width. Long keys are easier to compare when every letter is as wide as the next.")
                }
            }
            ScrollViewReader { scroller in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(found) { f in FamilyRow(family: f, code: role == .code, on: now == .family(f.name), cursor: cursor == f.name) { cursor = f.name; prefs.setFace(role, .family(f.name)) }.id(f.name) }
                        if found.isEmpty && !library.families.isEmpty { Text("No font has that name.").font(skin.body(13)).foregroundStyle(skin.soft).padding(.vertical, 18) }
                    }.padding(5)
                }
                .onChange(of: cursor) { if let cursor { scroller.scrollTo(cursor) } }
                .onChange(of: query) { cursor = nil }
                .onChange(of: library.families.count, initial: true) { if case .family(let n) = now { scroller.scrollTo(n, anchor: .center) } }
            }
            .frame(height: 210)
            .background(RoundedRectangle(cornerRadius: skin.corner(10), style: .continuous).fill(skin.isLight ? Color.white.opacity(0.55) : .black.opacity(0.22)))
            .overlay(RoundedRectangle(cornerRadius: skin.corner(10), style: .continuous).strokeBorder(skin.line))
        }
        .onAppear { library.load() }
    }
}

/// A suggested font, written in itself.
private struct FaceTile: View {
    let face: Typeface, on: Bool, pick: () -> Void
    @State private var hover = false
    @Environment(\.skin) private var skin
    var body: some View {
        Button(action: pick) {
            HStack(spacing: 7) {
                if face == .theme { Image(systemName: "paintpalette").font(.system(size: 12, weight: .semibold)); Text("Theme's own").font(skin.body(13, .semibold)) }
                else { InFace(text: FontLibrary.title(face), face: face, size: 15) }
                if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(skin.mark) }
            }
            .padding(.horizontal, 12).frame(height: 34).contentShape(Rectangle())
            .background { if on { SkinSelection(radius: skin.corner(10)) } else { SkinTile(hover: hover, radius: skin.corner(10)) } }
        }
        .buttonStyle(.plain).fixedSize().onHover { hover = $0 }
        .accessibilityLabel(FontLibrary.title(face)).accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct FamilyRow: View {
    let family: FontLibrary.Family, code: Bool, on: Bool, cursor: Bool, pick: () -> Void
    @State private var hover = false
    @Environment(\.skin) private var skin
    var body: some View {
        Button(action: pick) {
            HStack(spacing: 10) {
                InFace(text: family.name, face: .family(family.name), size: 15)
                Spacer(minLength: 8)
                if code && !family.fixed { Text("Letters vary in width").font(skin.body(11)).foregroundStyle(skin.soft).fixedSize() }
                if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(skin.mark) }
            }
            .padding(.horizontal, 10).frame(height: 32).contentShape(Rectangle())
            .background { if on { SkinSelection(radius: skin.corner(8)) } else if hover || cursor { RoundedRectangle(cornerRadius: skin.corner(8), style: .continuous).fill(skin.veil.opacity(cursor ? 0.18 : 0.09)) } }
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .accessibilityLabel(family.name).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Text in a given font, brought to an even size and height so very tall or tiny faces sit in the same row.
private struct InFace: View {
    let text: String, face: Typeface, size: CGFloat
    var body: some View {
        if let f = face.nsFont(size: 100) {
            let g = f.withSize(size * FontFit.of(f).shrink)
            Text(text).font(Font(g as CTFont)).lineLimit(1).fixedSize(horizontal: false, vertical: true)
                .offset(y: -(g.ascender + g.descender - g.capHeight) / 2).frame(height: size * 1.3)
        } else { Text(text).font(.system(size: size)).lineLimit(1) }
    }
}
