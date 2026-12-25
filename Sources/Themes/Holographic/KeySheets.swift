import SwiftUI

/// Shared look for the sheets: ink with a wash of the service's colors.
private struct SheetFace: ViewModifier {
    let colors: [Color]
    func body(content: Content) -> some View {
        content.foregroundStyle(.white)
            .background {
                ZStack {
                    Theme.panel
                    RadialGradient(colors: [(colors.first ?? .clear).opacity(0.3), .clear], center: .topLeading, startRadius: 0, endRadius: 420)
                }.animation(.easeOut(duration: 0.25), value: colors)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.14)))
            .shadow(color: .black.opacity(0.5), radius: 30, y: 14)
            .tracksFoilLight()
            .preferredColorScheme(.dark)
    }
}

private struct FieldFace: ViewModifier {
    var on = false
    func body(content: Content) -> some View {
        content.textFieldStyle(.plain).padding(.horizontal, 12).frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.black.opacity(0.4)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(on ? 0.75 : 0.22), lineWidth: on ? 1.5 : 1))
    }
}

private struct SheetNote: View {
    let text, symbol: String
    let color: Color
    var body: some View {
        Label { Text(text).font(HoloText.font(.label, 12)) } icon: { Image(systemName: symbol).font(.system(size: 12)) }.foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }
}

/// The services offered in the add sheet, most used first, then by what they're for.
enum Services {
    struct Group: Identifiable { let title: String; let items: [Provider]; var id: String { title } }

    static let groups: [Group] = {
        let plan: [(String, [String])] = [
            ("Popular", ["OPENAI_API_KEY", "ANTHROPIC_API_KEY", "GEMINI_API_KEY", "OPENROUTER_API_KEY", "GROQ_API_KEY", "MISTRAL_API_KEY", "DEEPSEEK_API_KEY", "HF_TOKEN",
                         "PERPLEXITY_API_KEY", "XAI_API_KEY", "ELEVENLABS_API_KEY", "GITHUB_TOKEN"]),
            ("More AI models", ["COHERE_API_KEY", "TOGETHER_API_KEY", "FIREWORKS_API_KEY", "CEREBRAS_API_KEY", "REPLICATE_API_TOKEN", "DASHSCOPE_API_KEY", "MOONSHOT_API_KEY", "MINIMAX_API_KEY",
                                "ZAI_API_KEY", "NVIDIA_API_KEY", "AZURE_OPENAI_API_KEY", "AWS_BEARER_TOKEN_BEDROCK", "GOOGLE_API_KEY", "GOOGLE_VERTEX_API_KEY", "OLLAMA_API_KEY",
                                "SAMBANOVA_API_KEY", "DEEPINFRA_API_KEY", "VOYAGE_API_KEY", "JINA_API_KEY"]),
            ("Image, video and voice", ["STABILITY_API_KEY", "BFL_API_KEY", "FAL_KEY", "RUNWAYML_API_SECRET", "LUMAAI_API_KEY", "DEEPGRAM_API_KEY", "ASSEMBLYAI_API_KEY", "CARTESIA_API_KEY"]),
            ("Agents and data", ["LANGSMITH_API_KEY", "LLAMA_CLOUD_API_KEY", "LANGFUSE_SECRET_KEY", "PINECONE_API_KEY", "WEAVIATE_API_KEY", "QDRANT_API_KEY", "TAVILY_API_KEY", "EXA_API_KEY",
                                 "FIRECRAWL_API_KEY", "SERPER_API_KEY", "BRAVE_API_KEY", "BROWSERBASE_API_KEY", "E2B_API_KEY", "WANDB_API_KEY"]),
            ("Social and messaging", ["INSTAGRAM_ACCESS_TOKEN", "META_ACCESS_TOKEN", "YOUTUBE_API_KEY", "X_BEARER_TOKEN", "SPOTIFY_CLIENT_SECRET", "TELEGRAM_API_ID", "TELEGRAM_API_HASH",
                                      "TELEGRAM_BOT_TOKEN", "SLACK_BOT_TOKEN", "DISCORD_BOT_TOKEN"]),
        ]
        let placed = Set(plan.flatMap(\.1))
        var out = plan.map { title, ids in Group(title: title, items: ids.compactMap { id in Provider.known.first { $0.id == id } }) }
        // Whatever isn't placed above, including services added later.
        out.insert(Group(title: "Developer tools", items: Provider.known.filter { !placed.contains($0.id) }), at: 4)
        return out
    }()

    /// Names that start with the text come first. Env names match too.
    static func search(_ text: String) -> [Provider] {
        let q = text.trimmingCharacters(in: .whitespaces).lowercased(), key = KeyName.normalize(text).uppercased()
        guard !q.isEmpty else { return [] }
        func rank(_ p: Provider) -> Int? {
            let t = p.title.lowercased()
            if t.hasPrefix(q) { return 0 }
            if t.split(separator: " ").contains(where: { $0.hasPrefix(q) }) { return 1 }
            if !key.isEmpty, p.id.hasPrefix(key) { return 2 }
            return q.count > 1 && (t.contains(q) || !key.isEmpty && p.id.contains(key)) ? 3 : nil
        }
        return groups.flatMap(\.items).enumerated().compactMap { i, p in rank(p).map { ($0, i, p) } }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
    }
}

/// Add a key, or replace one. Shows the card you're making as you go.
struct KeySheet: View {
    let deck: Deck
    @ObservedObject private var prefs = Prefs.shared
    @State private var target: String?         // the key being replaced
    @State private var query = ""              // finds a service, or becomes the key's own name
    @State private var choice: String?         // the name picked: a service's usual one, or the person's own
    @State private var picked = false          // the person chose, so stop guessing
    @State private var value = ""
    @State private var error: String?
    @State private var moved: PastedKey?       // a key pasted among the names was put where it belongs
    @FocusState private var focus: Field?
    private enum Field { case search, value }

    init(deck: Deck, replacing: String?, query: String = "") {
        self.deck = deck; _target = State(initialValue: replacing); _query = State(initialValue: query)
    }

    private var saved: Set<String> { Set(deck.entries.map(\.name)) }
    private var name: String { target ?? choice ?? "" }
    private var clean: String { value.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var exists: Bool { target == nil && saved.contains(name) }
    private var provider: Provider {
        name.isEmpty ? Provider(id: "", title: "New key", symbol: "key.fill", colors: [Color(hex: 0x8C97AD), Color(hex: 0x353D50)], prefixes: [], minLength: 0) : Provider.of(name)
    }

    /// Someone replacing "Work Claude" sees that name. A long one is left to the card, so the title still says what this does.
    private var title: String { target.map(deck.title) ?? provider.title }
    private var heading: String { target == nil ? "Add a key" : title.count > 16 ? "Replace this key" : "Replace your \(title) key" }

    var body: some View {
        HStack(alignment: .top, spacing: 26) {
            preview
            VStack(alignment: .leading, spacing: 12) {
                DeckHeading(heading)
                if target == nil { search; services }
                SecureField("Paste the key here", text: $value).font(HoloText.font(.code, 13))
                    .keyField()
                    .focused($focus, equals: .value).modifier(FieldFace(on: focus == .value)).onSubmit(save)
                    .accessibilityLabel("Key")
                note.frame(minHeight: 32, alignment: .top)
                HStack(spacing: 10) {
                    Spacer()
                    Button(action: close) { HoloLabel("Cancel") }.buttonStyle(Glass()).keyboardShortcut(.cancelAction)
                    if exists {
                        Button { target = name; error = nil; focus = .value } label: { HoloLabel("Replace it instead") }.buttonStyle(Pill(tint: Theme.warn))
                    } else {
                        Button(action: save) { HoloLabel(target == nil ? "Save key" : "Replace key") }.buttonStyle(Pill(tint: provider.colors.first))
                            .keyboardShortcut(.defaultAction).disabled(name.isEmpty || clean.isEmpty)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 238).fixedSize(horizontal: false, vertical: true).padding(26).frame(maxWidth: 712)
        .modifier(SheetFace(colors: provider.colors))
        .accessibilityElement(children: .contain).accessibilityLabel(heading).accessibilityAddTraits(.isModal)
        .onAppear { focus = .value; if !query.isEmpty { typed() } }
        .savesAgain(if: error != nil, save)
        .onChange(of: value) { error = nil; guess() }
        .onChange(of: query) { typed() }
    }

    private var preview: some View {
        SampleCard(provider: provider, size: CGSize(width: 170, height: 238), raise: 30) {
            VStack(alignment: .leading, spacing: 2) {
                DeckHeading(title, size: 18, style: .calm, tint: provider.colors.first ?? .white, role: .label)
                HoloText(name.isEmpty ? "Pick a service" : name, name.isEmpty ? .label : .code, 11, cut: .middle).foregroundStyle(.white.opacity(0.8))
            }
        }
        .animation(.snappy(duration: 0.25), value: provider.id)
        .accessibilityHidden(true)
    }

    private var search: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.dim)
            TextField("", text: $query, prompt: Text("Find a service, or type your own name").foregroundStyle(Theme.dim)).font(HoloText.font(.label, 13))
                .textFieldStyle(.plain).keyField().focused($focus, equals: .search)
                .catchesKeys(query, focused: focus == .search, take: take)
                .onSubmit { if rescued() { return }; if choice == nil, let p = Services.search(query).first { pick(p.id) } else { focus = .value } }
                .accessibilityLabel("Find a service, or type your own name")
            if !query.isEmpty {
                Button { query = ""; focus = .search } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.dim) }
                    .buttonStyle(.plain).help("Clear").accessibilityLabel("Clear")
            }
        }
        .modifier(FieldFace(on: focus == .search))
    }

    private var services: some View {
        let own = KeyName.forSaving(query), found = Services.search(query)
        return ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if own.isEmpty && found.isEmpty {
                        ForEach(Services.groups) { g in
                            let left = g.items.filter { !saved.contains($0.id) }
                            if !left.isEmpty { section(g.title) { ForEach(left) { tile($0).id($0.id) } } }
                        }
                    } else {
                        if !found.isEmpty { section(found.count == 1 ? "1 service" : "\(found.count) services") { ForEach(found) { tile($0).id($0.id) } } }
                        if !own.isEmpty && !found.contains(where: { $0.id == own }) { ownName(own) }
                    }
                }.padding(.horizontal, 1).padding(.bottom, 4).frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: choice) { if !picked, let choice { scroller.scrollTo(choice, anchor: .center) } }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: 178)
    }

    private func section(_ title: String, @ViewBuilder _ tiles: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HoloText(title, .heading, 12, .semibold).foregroundStyle(Theme.dim).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 3), spacing: 7) { tiles() }
        }
    }

    private func tile(_ p: Provider) -> some View {
        let on = choice == p.id, have = saved.contains(p.id)
        return Button { pick(p.id) } label: {
            HStack(spacing: 8) {
                KeyChip(provider: p, size: 26)
                HoloText(p.title, .label, 12, .medium)
                Spacer(minLength: 0)
                if have { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.good) }
            }
            .modifier(TileFace(on: on, color: p.colors.first ?? .white))
        }
        .buttonStyle(.plain).help(have ? "\(p.id) is already saved" : p.id)
        .accessibilityLabel(have ? "\(p.title), already saved" : p.title).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func ownName(_ own: String) -> some View {
        let p = Provider.of(own), on = choice == own
        return Button { pick(own) } label: {
            HStack(spacing: 8) {
                KeyChip(provider: p, size: 26)
                HoloText("Use the name", .label, 12, .medium).fixedSize()
                HoloText(own, .code, 12, cut: .middle)
                Spacer(minLength: 0)
            }
            .modifier(TileFace(on: on, color: p.colors.first ?? .white))
        }
        .buttonStyle(.plain).id(own).accessibilityLabel("Use the name \(own)").accessibilityAddTraits(on ? .isSelected : [])
    }

    private struct TileFace: ViewModifier {
        let on: Bool, color: Color
        @State private var hover = false
        func body(content: Content) -> some View {
            let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
            content.padding(.leading, 6).padding(.trailing, 9).frame(height: 38)
                .background(shape.fill(on ? color.opacity(0.24) : .white.opacity(hover ? 0.13 : 0.07)))
                .overlay(shape.strokeBorder(on ? color : .clear, lineWidth: 1.5))
                .contentShape(Rectangle()).onHover { hover = $0 }
        }
    }

    @ViewBuilder private var note: some View {
        if let error { SheetNote(text: error, symbol: "xmark.octagon.fill", color: Theme.bad) }
        else if let moved { SheetNote(text: moved.note + (name.isEmpty && !moved.value.isEmpty ? " Now pick its service." : ""), symbol: "info.circle", color: Theme.warn) }
        else if exists { SheetNote(text: "You already have \(name). Replace it, or pick another name.", symbol: "exclamationmark.triangle.fill", color: Theme.warn) }
        else if !clean.isEmpty, !name.isEmpty, let p = provider.problem(with: clean) { SheetNote(text: "\(p). You can still save it.", symbol: "exclamationmark.triangle.fill", color: Theme.warn) }
        else if target != nil { SheetNote(text: "Your old key is removed from your \(deck.place) when you save.", symbol: "info.circle", color: Theme.dim) }
        else if name.isEmpty { SheetNote(text: "Paste a key and KeyDeck picks the service if it knows it.", symbol: "info.circle", color: Theme.dim) }
        else { SheetNote(text: "Your agents will find it as \(name).", symbol: "info.circle", color: Theme.dim) }
    }

    private func pick(_ id: String) { _ = rescued(); choice = id; picked = true; error = nil; focus = .value }

    /// Puts a key found among the names where it belongs.
    private func take(_ k: PastedKey) {
        if !k.value.isEmpty { value = k.value; focus = .value }
        moved = k; picked = false; choice = nil; query = k.named ? k.name : ""
    }
    /// True when there was such a key, so what was asked for has to wait.
    private func rescued() -> Bool { guard let k = PastedKey.find(query) else { return false }; take(k); return true }

    /// What's typed is a name of its own when it has an underscore or matches no service. Otherwise it's a search.
    private func typed() {
        error = nil
        if !query.isEmpty, focus == .search { moved = nil }
        let own = KeyName.forSaving(query)
        if own.isEmpty { if picked { choice = nil; picked = false }; guess(); return }
        if picked, choice == own { return }
        let found = Services.search(query), isName = query.contains("_") || found.isEmpty
        // One clear match shows its card straight away.
        let match = found.count == 1 ? found.first : found.first { $0.title.lowercased() == query.trimmingCharacters(in: .whitespaces).lowercased() }
        choice = isName ? own : match?.id; picked = isName
        if choice == nil { guess() }
    }

    /// Picks the service from how the key starts, until the person picks one.
    private func guess() {
        guard target == nil, !picked, !clean.isEmpty else { return }
        let id = KeyImport.guessName(clean)
        if !id.isEmpty { choice = id }
    }

    private func save() {
        if rescued() { return }
        if name.isEmpty, !clean.isEmpty { focus = .search; return }
        guard !name.isEmpty, !clean.isEmpty, !exists, PastedKey.find(name) == nil else { return }
        error = deck.save(name, clean)
        if error == nil { close() }
    }
    private func close() { value = ""; deck.sheet = nil }
}
