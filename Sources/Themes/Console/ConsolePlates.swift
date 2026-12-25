import SwiftUI

/// A separate molded part that rises over the device for a focused job.
struct ConsolePlate<C: View>: View {
    @Environment(\.tone) private var tone
    var width: CGFloat
    @ViewBuilder var content: C
    var body: some View {
        let r = RoundedRectangle(cornerRadius: 22, style: .continuous)
        content
            .frame(width: width)
            .background {
                r.fill(tone.side.mix(with: tone.shade, by: tone.dark ? 0.75 : 0.12)).offset(x: 1.5, y: 5).cast(24)
                r.fill(LinearGradient(colors: [tone.faceHi, tone.face, tone.faceLo], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(decorative: Grain.image, scale: 2).resizable(resizingMode: .tile).opacity(tone.grain * 1.7).clipShape(r)
                r.strokeBorder(LinearGradient(colors: [tone.dark ? .white.opacity(0.4) : .white, .white.opacity(tone.dark ? 0.08 : 0.4), tone.shade.opacity(0.25)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
            }
    }
}

struct Field<C: View>: View {
    @Environment(\.tone) private var tone
    var title: String
    @ViewBuilder var content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).legend(13)
            content.textFieldStyle(.plain).font(tone.font(.code, min(14 * tone.scale, 16), .regular)).foregroundStyle(ConsoleTone.print).tint(tone.accent)
                .environment(\.colorScheme, .light)        // the field is pale on every casing
                .padding(.horizontal, 12).frame(height: 38)
                .background(Recess(shape: RoundedRectangle(cornerRadius: 10, style: .continuous), color: Color(hex: 0xFBF9F3), depth: 2.5))
        }
    }
}

/// Add or replace. The cartridge beside the form prints itself as you type.
struct KeyPlate: View {
    @ObservedObject var deck: Deck
    let replacing: String?
    var compact: Bool
    var saved: (String) -> Void
    @Environment(\.tone) private var tone
    @State private var typed = ""
    @State private var value = ""
    @State private var error: String?
    @State private var moved: PastedKey?        // a key pasted among the names was put where it belongs
    @State private var spot = 0                 // highlighted search result
    @FocusState private var focus: Int?

    private static let popular = ["ANTHROPIC_API_KEY", "OPENAI_API_KEY", "GEMINI_API_KEY", "GITHUB_TOKEN", "HF_TOKEN", "OPENROUTER_API_KEY", "GROQ_API_KEY", "MISTRAL_API_KEY", "DEEPSEEK_API_KEY",
                                  "ELEVENLABS_API_KEY", "REPLICATE_API_TOKEN", "PERPLEXITY_API_KEY", "XAI_API_KEY", "COHERE_API_KEY", "STRIPE_API_KEY", "SUPABASE_SERVICE_ROLE_KEY", "VERCEL_TOKEN", "SLACK_BOT_TOKEN", "NOTION_API_KEY"]
    /// Popular services first, then the core's own order.
    private static let ranked: [Provider] = popular.compactMap { id in Provider.known.first { $0.id == id } } + Provider.known.filter { !popular.contains($0.id) }

    private var query: String { typed.trimmingCharacters(in: .whitespaces) }
    private var name: String {
        if let replacing { return replacing }
        if query.isEmpty { return "" }
        if let p = Provider.known.first(where: { $0.title.lowercased() == query.lowercased() }) { return p.id }
        return KeyName.forSaving(query)
    }
    private var service: Provider { Provider.of(name) }
    /// A key that's already saved keeps the name you gave it.
    private var title: String { name.isEmpty ? "" : deck.title(name) }
    private var exists: Bool { replacing == nil && deck.entries.contains { $0.name == name } }
    private var clean: String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Names that start with the text, then names with a word that does, then anything containing it.
    private var results: [Provider] {
        let have = Set(deck.entries.map { Provider.canonical($0.name) }), q = query.lowercased()
        if q.isEmpty || Provider.known.contains(where: { $0.title.lowercased() == q }) { return Self.ranked.filter { !have.contains($0.id) } + Self.ranked.filter { have.contains($0.id) } }
        func rank(_ p: Provider) -> Int? {
            let t = p.title.lowercased(), id = p.id.lowercased()
            if t.hasPrefix(q) { return 0 }
            if t.split(separator: " ").contains(where: { $0.hasPrefix(q) }) || id.hasPrefix(q) || id.replacingOccurrences(of: "_", with: " ").hasPrefix(q) { return 1 }
            return t.contains(q) || id.contains(q) || p.service == service.service && service.service != nil ? 2 : nil
        }
        return Self.ranked.enumerated().compactMap { i, p in rank(p).map { (p, $0, i) } }.sorted { ($0.1, $0.2) < ($1.1, $1.2) }.map(\.0)
    }

    var body: some View {
        ConsolePlate(width: compact ? 640 : 760) {
            HStack(spacing: 0) {
                printer.frame(width: compact ? 206 : 250)
                Rectangle().fill(tone.shade.opacity(tone.dark ? 0.7 : 0.28)).frame(width: 1)
                Rectangle().fill(tone.edge).frame(width: 1)
                form.padding(compact ? 20 : 26)
            }.fixedSize(horizontal: false, vertical: true)
        }
        .onAppear {
            #if DEV
            typed = ConsoleHarness.typed; value = ConsoleHarness.typedValue
            #endif
            focus = 1        // hidden, so pasting straight away is safe, and the key often names its service
        }
        .savesAgain(if: error != nil, save)
        .onChange(of: value) { error = nil; recognize() }
        .onChange(of: typed) {
            error = nil; spot = 0
            if !typed.isEmpty, focus == 0, PastedKey.find(typed) == nil { moved = nil }
        }
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
    }

    private var printer: some View {
        let w: CGFloat = compact ? 146 : 178
        return VStack(spacing: 16) {
            ZStack(alignment: .top) {
                Recess(shape: RoundedRectangle(cornerRadius: 16, style: .continuous), depth: 6)
                CartridgeView(name: name, title: title, width: w, printed: name.isEmpty ? 0 : 1)
                    .cast(7).padding(.top, 48)
                    .animation(tone.still ? nil : .linear(duration: 0.35 * tone.pace), value: name.isEmpty)
                // The print head bridges the bay.
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(tone.bar)
                    .overlay(HStack(spacing: 6) {
                        Lamp(light: name.isEmpty ? .off : .info, size: 7)
                        Text(name.isEmpty ? "Blank" : "Ready to print").legend(11, nil).foregroundStyle(ConsoleTone.print)
                    }.padding(.horizontal, 6))
                    .frame(height: 24).cast(7).padding(.horizontal, -6).padding(.top, 16)
            }
            .frame(width: w + 28, height: w * CartridgeView.ratio + 68)
            Text(name.isEmpty ? "The label prints as you type" : name)
                .legend(11.5, \.soft, role: name.isEmpty ? .label : .code, weight: .medium, lines: 2)
                .multilineTextAlignment(.center).truncationMode(.middle).padding(.horizontal, 14)
                .frame(height: 30, alignment: .top)
        }.padding(.vertical, 24)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: compact ? 12 : 16) {
            Heading(replacing == nil ? "Add a key" : "Replace \(title)", cap: 21, fit: compact ? 380 : 430)
            if replacing == nil {
                VStack(alignment: .leading, spacing: 8) {
                    Field(title: "Service or name") { search }
                    shelf
                }
            }
            Field(title: replacing == nil ? "Key" : "New key") { SecureField("", text: $value, prompt: Text("Paste it here").foregroundStyle(ConsoleTone.printSoft)).keyField().focused($focus, equals: 1).onSubmit(save) }
            check.frame(minHeight: 34, alignment: .top)
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                Spacer()
                Button { deck.sheet = nil } label: { Text("Cancel").legend(14, nil) }
                    .buttonStyle(ConsoleKeyStyle(corner: 11, travel: 5)).frame(width: 96, height: 48).keyboardShortcut(.cancelAction)
                Button(action: save) { Text(replacing != nil || exists ? "Replace key" : "Save key").legend(14, nil) }
                    .buttonStyle(ConsoleKeyStyle(kind: .accent, corner: 11, travel: 5)).frame(width: 132, height: 48)
                    .keyboardShortcut(.defaultAction).disabled(name.isEmpty || clean.isEmpty)
            }
        }
    }

    private var search: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .semibold)).foregroundStyle(ConsoleTone.printSoft)
            TextField("", text: $typed, prompt: Text("Search \(Provider.known.count) services, or type a name").foregroundStyle(ConsoleTone.printSoft))
                .font(tone.font(.label, min(14 * tone.scale, 16), .medium))
                .keyField().focused($focus, equals: 0)
                .catchesKeys(typed, focused: focus == 0, take: take)
                .accessibilityLabel("Service or name")
                .onSubmit { if rescued() { return }; if !query.isEmpty, results.indices.contains(spot), picks { choose(results[spot]) } else if !query.isEmpty { focus = 1 } }
                .onKeyPress(.downArrow) { step(2) }.onKeyPress(.upArrow) { step(-2) }
            if !typed.isEmpty {
                Button { typed = ""; focus = 0 } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(ConsoleTone.printSoft) }.buttonStyle(.plain).accessibilityLabel("Clear")
            }
        }
    }

    /// Whether Return should take the highlighted result rather than the text as typed.
    private var picks: Bool { spot > 0 || results.first.map { $0.title.lowercased().hasPrefix(query.lowercased()) } == true }
    private func step(_ by: Int) -> KeyPress.Result {
        guard !results.isEmpty else { return .ignored }
        spot = min(max(0, spot + by), results.count - 1); return .handled
    }
    /// Puts a key found among the names where it belongs.
    private func take(_ k: PastedKey) {
        if !k.value.isEmpty { value = k.value; focus = 1 }
        moved = k; typed = k.named ? k.name : ""
        if !k.named { recognize() }
    }
    private func rescued() -> Bool { guard let k = PastedKey.find(typed) else { return false }; take(k); return true }
    private func choose(_ p: Provider) { _ = rescued(); typed = p.title; focus = 1 }

    /// A little drawer of services to pick from.
    private var shelf: some View {
        let r = RoundedRectangle(cornerRadius: 11, style: .continuous), list = results, saved = Set(deck.entries.map(\.name))
        return ScrollViewReader { scroller in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 2), spacing: 6) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, p in
                        ServiceTile(provider: p, chosen: p.id == name, lit: !query.isEmpty && i == spot && picks && p.id != name, saved: saved.contains(p.id)) { choose(p) }.id(p.id)
                    }
                }.padding(7)
            }
            .overlay {
                if list.isEmpty { Text("Not in the list, and that's fine.\nIt will be saved as \(name).").legend(12.5, weight: .medium, lines: 3).multilineTextAlignment(.center).padding(10) }
            }
            .frame(height: compact ? 102 : 140)
            .background(Recess(shape: r, depth: 3)).clipShape(r)
            .onChange(of: name) { if list.contains(where: { $0.id == name }) { scroller.scrollTo(name) } }
            .onChange(of: spot) { if list.indices.contains(spot) { scroller.scrollTo(list[spot].id) } }
        }
    }

    @ViewBuilder private var check: some View {
        if let error { line(.bad, error) }
        else if let moved { line(.info, moved.note + (name.isEmpty && !moved.value.isEmpty ? " Now choose its service." : "")) }
        else if clean.isEmpty { line(.off, exists ? "You already have this key. Saving replaces it." : "Stored in your \(deck.place), on this Mac only.") }
        else if !name.isEmpty, let why = service.problem(with: clean) { line(.warn, why + ". You can still save it.") }
        else if service.vouches(for: clean) { line(.fair, "Format looks right." + (exists ? " Saving replaces the old key." : "")) }
        else { line(.off, "No known format to check for this one.") }
    }
    private func line(_ l: Status.Light, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Lamp(light: l, size: 8).alignmentGuide(.firstTextBaseline) { $0[.bottom] }
            Text(t).legend(13, weight: .medium, lines: 3).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Fills in the service when a pasted key gives itself away.
    private func recognize() {
        guard replacing == nil, query.isEmpty, clean.count >= 16 else { return }
        let guess = KeyImport.guessName(clean)
        if !guess.isEmpty { typed = Provider.known.first { $0.id == guess }?.title ?? guess }
    }

    private func save() {
        if rescued() { return }
        if name.isEmpty, !clean.isEmpty { focus = 0; return }
        guard !name.isEmpty, !clean.isEmpty, PastedKey.find(name) == nil else { return }
        let n = name
        if let why = deck.save(n, clean) { error = why; return }
        value = ""; deck.sheet = nil; saved(n)
    }
}

private struct ServiceTile: View {
    @Environment(\.tone) private var tone
    let provider: Provider, chosen: Bool, lit: Bool, saved: Bool
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        let r = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Button(action: action) {
            HStack(spacing: 9) {
                BrandIcon(provider.id, style: BrandIcons.visibleStyle(for: provider.id, onDark: false)).foregroundStyle(ConsoleTone.print).frame(width: 20, height: 20)
                Text(provider.title).legend(13, nil).foregroundStyle(ConsoleTone.print)
                Spacer(minLength: 0)
                if saved { Text("Saved").legend(11, nil, weight: .medium).foregroundStyle(ConsoleTone.printSoft) }
            }
            .padding(.horizontal, 9).frame(height: 32)
            .background(r.fill(chosen || hover ? ConsoleTone.paper : Color(hex: 0xF5F2EA)).overlay(r.strokeBorder(chosen || lit ? tone.accent : .black.opacity(0.14), lineWidth: chosen ? 2 : lit ? 1.5 : 1)).cast(1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).onHover { hover = $0 }
        .accessibilityLabel(provider.title + (saved ? ", already saved" : "")).accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

struct AskPlate: View {
    var title: String, message: String, confirm: String
    var cancel: () -> Void
    var action: () -> Void
    var body: some View {
        ConsolePlate(width: 440) {
            VStack(alignment: .leading, spacing: 12) {
                Heading(title, cap: 19, fit: 380)
                Text(message).legend(14, \.soft, weight: .medium, lines: 5).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Spacer()
                    Button(action: cancel) { Text("Keep it").legend(14, nil) }
                        .buttonStyle(ConsoleKeyStyle(corner: 11, travel: 5)).frame(width: 104, height: 48).keyboardShortcut(.cancelAction)
                    Button(action: action) {
                        HStack(spacing: 7) { Text(confirm).legend(14, nil); Text("⌘⌫").font(.system(size: 12, weight: .semibold)) }.padding(.horizontal, 6)
                    }
                    .buttonStyle(ConsoleKeyStyle(kind: .danger, corner: 11, travel: 5)).frame(width: 150, height: 48)
                    .keyboardShortcut(.delete, modifiers: .command)
                }.padding(.top, 8)
            }.padding(26)
        }
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
    }
}
