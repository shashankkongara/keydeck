import SwiftUI

/// Choose which pasted or dropped keys to save. Values stay hidden.
struct ImportPanel: View {
    private struct Row: Identifiable {
        let id: Int
        var name: String
        let value: String
        var on: Bool
        let first: String       // the name it came with
        /// A name from the file is kept. One typed here follows the same rule as everywhere else.
        var clean: String { name == first ? KeyName.normalize(name) : KeyName.forSaving(name) }
    }

    let deck: Deck
    let close: () -> Void
    private let skipped: [String]       // names only: keys in the text that KeyDeck can't store
    @State private var rows: [Row]
    @State private var failures: [String] = []
    @State private var notice = false       // a key was pasted as a name
    @FocusState private var focus: Int?
    @Environment(\.skin) private var skin

    init(deck: Deck, found: [ImportCandidate], skipped: [String] = [], close: @escaping () -> Void) {
        self.deck = deck; self.close = close; self.skipped = skipped
        _rows = State(initialValue: found.enumerated().map { i, c in
            let saved = deck.entries.first { $0.name == KeyName.normalize(c.name) }
            // Replacing is only on by default when it's the one thing being added.
            return Row(id: i, name: c.name, value: c.value, on: !deck.holds(KeyName.normalize(c.name)) || (found.count == 1 && saved?.value != c.value), first: c.name)
        })
    }

    private var chosen: [Row] { rows.filter(\.on) }
    private func repeated(_ r: Row) -> Bool { !r.clean.isEmpty && chosen.filter { $0.clean == r.clean }.count > 1 }
    private var ready: Bool { !chosen.isEmpty && !chosen.contains { $0.clean.isEmpty || repeated($0) || PastedKey.find($0.name) != nil } }
    private var replaces: Int { chosen.filter { deck.holds($0.clean) }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SkinHeading(rows.count == 1 ? "Found 1 key" : "Found \(rows.count) keys", 24)
            Text(rows.count == 1 ? "Check the name, then save it." : "Choose which ones to save. You can change the names.")
                .font(skin.body(13)).foregroundStyle(skin.soft).padding(.top, 6)
            ScrollView {
                VStack(spacing: 8) { ForEach($rows) { $r in line($r) } }.padding(2)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: min(CGFloat(rows.count) * (skin.s(66) + 8) - 4, 306)).padding(.top, 16)
            if !skipped.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Label(skipped.count == 1 ? "1 key can't be imported because it runs over several lines or isn't closed" : "\(skipped.count) keys can't be imported because they run over several lines or aren't closed", systemImage: "exclamationmark.triangle.fill")
                        .font(skin.body(12, .medium)).foregroundStyle(skin.warn).fixedSize(horizontal: false, vertical: true)
                    Text(skipped.prefix(6).joined(separator: ", ") + (skipped.count > 6 ? " and \(skipped.count - 6) more" : ""))
                        .font(skin.quietCode(11)).foregroundStyle(skin.soft).lineLimit(2).truncationMode(.tail).help(skipped.joined(separator: "\n"))
                }.padding(.top, 12)
            }
            if notice { Label("That was a key, not a name, so the box was put back as it was.", systemImage: "info.circle").font(skin.body(12)).foregroundStyle(skin.warn).padding(.top, 12) }
            if !failures.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(failures.count == 1 ? "1 key wasn't saved" : "\(failures.count) keys weren't saved").font(skin.body(13, .semibold))
                    ForEach(failures, id: \.self) { Text($0).font(skin.body(12)).fixedSize(horizontal: false, vertical: true) }
                }.foregroundStyle(skin.bad).padding(.top, 12)
            }
            HStack(spacing: 10) {
                if replaces > 0 {
                    Label(replaces == 1 ? "1 saved key will be replaced" : "\(replaces) saved keys will be replaced", systemImage: "arrow.triangle.2.circlepath")
                        .font(skin.body(12)).foregroundStyle(skin.warn)
                }
                Spacer()
                SkinButton("Cancel", action: close).keyboardShortcut(.cancelAction)
                SkinButton(chosen.count == 1 ? "Save 1 key" : "Save \(chosen.count) keys", .main, action: save).keyboardShortcut(.defaultAction).disabled(!ready)
            }.padding(.top, 18)
        }
        .padding(26).frame(width: 560)
        .skinSurface(glow: rows.first.map { Provider.of($0.clean).colors } ?? [])
        .accessibilityElement(children: .contain).accessibilityLabel("Import keys").accessibilityAddTraits(.isModal)
        .savesAgain(if: !failures.isEmpty, save)
        .task { try? await Task.sleep(for: .milliseconds(60)); focus = rows.first { $0.name.isEmpty }?.id }
    }

    private static let unknown = Provider(id: "", title: "", symbol: "key.fill", colors: [Color(hex: 0x8C97AD), Color(hex: 0x353D50)], prefixes: [], minLength: 0)

    private func line(_ r: Binding<Row>) -> some View {
        let row = r.wrappedValue, blank = row.clean.isEmpty, title = blank ? "Unknown service" : deck.title(row.clean)
        return HStack(spacing: 12) {
            Toggle("Save \(blank ? "this key" : title)", isOn: r.on).toggleStyle(SkinCheck()).labelsHidden()
            KeyChip(provider: blank ? Self.unknown : Provider.of(row.clean), size: 42)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    SkinText(title, .label, 14, .semibold)
                    Spacer(minLength: 4)
                    marker(row)
                }
                TextField("", text: r.name, prompt: Text("Give it a name").foregroundStyle(skin.soft)).font(skin.quietCode(12))
                    .focused($focus, equals: row.id).onSubmit {
                        if PastedKey.find(row.name) != nil { putBack(r); return }
                        if row.name != row.clean { r.wrappedValue.name = row.clean } else { save() }     // the exact name is seen before it's saved
                    }
                    .keyField().modifier(SkinField(on: focus == row.id, height: 26))
                    .catchesKeys(row.name, focused: focus == row.id) { _ in putBack(r) }
                    .onChange(of: row.name) { if row.name != row.first, PastedKey.find(row.name) == nil { notice = false } }
                    .accessibilityLabel("Name for \(blank ? "this key" : title)")
            }
        }
        .padding(.horizontal, 12).frame(height: skin.s(66))
        .background(SkinTile(hover: row.on))
        .opacity(row.on ? 1 : 0.8)
    }

    private func putBack(_ r: Binding<Row>) { r.wrappedValue.name = PastedKey.find(r.wrappedValue.first) == nil ? r.wrappedValue.first : ""; notice = true }

    @ViewBuilder private func marker(_ r: Row) -> some View {
        let saved = deck.entries.first { $0.name == r.clean }
        let (text, symbol, color): (String, String, Color) =
            r.clean.isEmpty ? ("Needs a name", "exclamationmark.triangle.fill", skin.warn)
            : r.on && repeated(r) ? ("Same name twice", "exclamationmark.triangle.fill", skin.bad)
            : r.clean != r.name ? ("Saves as \(r.clean)", "arrow.right", skin.soft)
            : saved?.value == r.value ? ("Already saved", "checkmark.circle", skin.soft)
            : deck.holds(r.clean) ? ("Replaces your saved key", "arrow.triangle.2.circlepath", skin.warn)
            : Provider.of(r.clean).problem(with: r.value).map { ($0, "exclamationmark.triangle.fill", skin.warn) }
            ?? ("New", "plus.circle", skin.good)
        Label(text, systemImage: symbol).font(skin.body(11, .medium)).foregroundStyle(color).lineLimit(1)
    }

    private func save() {
        guard ready else { return }
        failures = deck.importAll(chosen.map { ImportCandidate(name: $0.clean, value: $0.value) })
        if failures.isEmpty { close(); return }
        rows.removeAll { r in r.on && deck.entries.contains { $0.name == r.clean && $0.value == r.value } }
    }
}

/// A checkbox in the theme's colors.
struct SkinCheck: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View { Box(on: c.$isOn, label: c.label) }
    private struct Box<L: View>: View {
        @Binding var on: Bool
        let label: L
        @Environment(\.skin) private var skin
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
            Button { on.toggle() } label: {
                shape.fill(on ? AnyShapeStyle(skin.mark) : AnyShapeStyle(skin.field)).overlay(shape.strokeBorder(on ? .clear : skin.veil.opacity(0.5)))
                    .overlay { if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(skin.isLight ? .white : skin.base) } }
                    .frame(width: 19, height: 19).contentShape(Rectangle().inset(by: -6))
            }.buttonStyle(.plain).accessibilityRepresentation { Toggle(isOn: $on) { label } }
        }
    }
}
