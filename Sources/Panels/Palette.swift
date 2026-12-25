import SwiftUI

/// Command-K search and actions.
struct PaletteView: View {
    @ObservedObject var deck: Deck
    let close: () -> Void
    @State private var query: String
    @State private var selected: String?
    @State private var pointer = NSEvent.mouseLocation     // rows only follow a pointer that has moved
    @FocusState private var searching: Bool
    @Environment(\.skin) private var skin
    @Environment(\.openSettings) private var openSettings

    init(deck: Deck, close: @escaping () -> Void, query: String = "") {
        self.deck = deck; self.close = close; _query = State(initialValue: query)
    }

    // MARK: rows

    private struct Row: Identifiable {
        enum Kind { case key(KeyEntry), command(PaletteCommand) }
        let kind: Kind
        var titleHits: [Int] = [], nameHits: [Int] = []
        var id: String {
            switch kind { case .key(let e): "key-\(e.name)"; case .command(let c): "command-\(c.rawValue)" }
        }
    }

    private var keyRows: [Row] {
        Fuzzy.search(deck.entries, query, title: deck.title).map { Row(kind: .key($0.entry), titleHits: $0.titleHits, nameHits: $0.nameHits) }
    }

    private var commandRows: [Row] {
        PaletteCommand.allCases.compactMap { c -> (Int, Row)? in
            if c == .locked, deck.locked.isEmpty { return nil }
            if c == .savedVault, deck.vault != .off { return nil }
            // Looking for a key that isn't shown finds the reason instead.
            let words = c == .locked ? c.keywords + " " + deck.locked.map { $0.name + " " + Provider.of($0.name).title }.joined(separator: " ") : c.keywords
            guard let m = Fuzzy.match(query, title: c.title, name: words) else { return nil }
            return (m.score, Row(kind: .command(c), titleHits: m.titleHits))
        }
        .enumerated().sorted { ($0.element.0, $1.offset) > ($1.element.0, $0.offset) }.map(\.element.1)
    }

    private struct Results {
        var keys: [Row], commands: [Row], nothing: Bool
        var rows: [Row] { keys + commands }
    }

    private var results: Results {
        let keys = keyRows, found = commandRows, nothing = keys.isEmpty && found.isEmpty
        return Results(keys: keys, commands: nothing ? [Row(kind: .command(.add))] : found, nothing: nothing)
    }

    /// Worked out afresh for every key press. SwiftUI can run a shortcut's older closure, and that
    /// must never act on a key that was selected a moment ago.
    private var currentRow: Row? { let r = results.rows; return r.first { $0.id == selected } ?? r.first }
    private var currentKey: KeyEntry? { if case .key(let e)? = currentRow?.kind { return e }; return nil }

    var body: some View {
        let r = results, keys = r.keys, commands = r.commands, nothing = r.nothing
        let current = r.rows.first { $0.id == selected } ?? r.rows.first

        VStack(spacing: 0) {
            search
            SkinRule()
            HStack(spacing: 0) {
                list(keys: keys, commands: commands, nothing: nothing, current: current)
                SkinRule(vertical: true)
                detail(current).frame(width: 236 + 30 * (skin.scale - 1) * 4)
            }
        }
        .padding(skin.theme == .rack ? 10 : 0)
        .frame(width: 640).frame(minHeight: 392, maxHeight: 440 * max(1, skin.scale))
        .clipShape(RoundedRectangle(cornerRadius: skin.radius, style: .continuous))
        .skinSurface(glow: glow(current))
        .background { Button("Close", action: close).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Find a key or command")
        .onAppear { searching = true }
        .task { try? await Task.sleep(for: .milliseconds(60)); searching = true }
        .onChange(of: query) {
            selected = nil
        }
        .catchesKeys(query, focused: true) { _ in handOver() }
        .onChange(of: current?.id) { announce(current) }
    }

    private func glow(_ row: Row?) -> [Color] {
        if case .key(let e)? = row?.kind { return Provider.of(e.name).colors }
        return skin.haze
    }

    private func announce(_ row: Row?) {
        guard let row else { return }
        switch row.kind {
        case .key(let e): AccessibilityNotification.Announcement("\(deck.title(e.name)) key").post()
        case .command(let c): AccessibilityNotification.Announcement(c.title).post()
        }
    }

    // MARK: search field

    private var search: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.system(size: skin.s(17), weight: .semibold)).foregroundStyle(skin.soft)
            TextField("", text: $query, prompt: Text("Find a key or command").foregroundStyle(skin.soft))
                .textFieldStyle(.plain).font(skin.body(19, .medium)).keyField()
                .focused($searching)
                .onSubmit { if PastedKey.find(query) != nil { handOver() } else if let r = currentRow { perform(r) } }
                .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
                    move(press.key == .downArrow ? 1 : -1); return .handled
                }
                .accessibilityLabel("Find a key or command")
            Button(action: close) { SkinCap("esc") }.buttonStyle(.plain).help("Close").accessibilityLabel("Close")
        }
        .padding(.horizontal, 20).frame(height: skin.s(58))
    }

    /// A key isn't a search. Offers to save it instead.
    private func handOver() { let text = query; query = ""; close(); deck.offerImport(text) }

    private func move(_ by: Int) {
        let rows = results.rows
        guard !rows.isEmpty else { return }
        let i = rows.firstIndex { $0.id == selected } ?? 0
        pointer = NSEvent.mouseLocation
        selected = rows[(i + by + rows.count) % rows.count].id
    }

    // MARK: results

    private func list(keys: [Row], commands: [Row], nothing: Bool, current: Row?) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if nothing {
                        VStack(alignment: .leading, spacing: 4) {
                            SkinHeading("Nothing matches “\(query)”", 16)
                            Text("Try a service or part of a name, or add it as a new key.").font(skin.body(12)).foregroundStyle(skin.soft)
                                .fixedSize(horizontal: false, vertical: true)
                        }.padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 14)
                    } else if deck.entries.isEmpty && query.isEmpty {
                        Text("No keys yet. Add one to get started.").font(skin.body(13)).foregroundStyle(skin.soft)
                            .padding(.horizontal, 10).padding(.vertical, 12)
                    }
                    if !keys.isEmpty { heading("Keys") }
                    ForEach(keys) { row($0, current) }
                    if !commands.isEmpty && !nothing { heading("Commands").padding(.top, keys.isEmpty ? 0 : 8) }
                    ForEach(commands) { row($0, current) }
                }.padding(8)
            }
            .scrollIndicators(.automatic)
            .onChange(of: selected) { if let selected { proxy.scrollTo(selected) } }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func heading(_ s: String) -> some View {
        SkinText(s, .label, 12, .semibold).foregroundStyle(skin.soft).accessibilityAddTraits(.isHeader).padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 3)
    }

    private func row(_ r: Row, _ current: Row?) -> some View {
        let on = r.id == current?.id
        return Button { selected = r.id; perform(r) } label: {
            HStack(spacing: 11) {
                switch r.kind {
                case .key(let e):
                    let p = Provider.of(e.name)
                    KeyChip(provider: p, size: skin.s(32))
                    VStack(alignment: .leading, spacing: 1) {
                        SkinText(deck.title(e.name), .label, 14, .medium, hits: r.titleHits, tint: p.colors.first)
                        SkinText(e.name, .code, 11, hits: r.nameHits, tint: p.colors.first).foregroundStyle(skin.soft)
                    }
                    Spacer(minLength: 4)
                    status(e)
                case .command(let c):
                    Image(systemName: c.symbol).font(.system(size: skin.s(13), weight: .semibold)).frame(width: skin.s(32), height: skin.s(32))
                        .background(RoundedRectangle(cornerRadius: skin.corner(9), style: .continuous).fill(skin.veil.opacity(0.1)))
                    SkinText(c.title, .label, 14, .medium, hits: r.titleHits)
                    Spacer(minLength: 4)
                    if let s = c.shortcut { SkinCap(s) }
                }
            }
            .padding(.horizontal, 9).frame(height: skin.s(46)).contentShape(Rectangle())
            .background { if on { SkinSelection(colors: glow(r)) } }
        }
        .buttonStyle(.plain).id(r.id)
        .onContinuousHover { phase in
            guard case .active = phase, NSEvent.mouseLocation != pointer else { return }
            pointer = NSEvent.mouseLocation
            if selected != r.id { selected = r.id }
        }
        .accessibilityLabel(label(r)).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func label(_ r: Row) -> String {
        switch r.kind {
        case .key(let e): "Copy \(deck.title(e.name)) key, \(e.name)"
        case .command(let c): c.title
        }
    }

    @ViewBuilder private func status(_ e: KeyEntry) -> some View {
        if deck.testing.contains(e.name) { ProgressView().controlSize(.small) }
        else if let s = KeyVerdict.of(e, deck.info[e.name]), s.needsAttention {
            Image(systemName: s.symbol).font(.system(size: skin.s(12))).foregroundStyle(s.tone.color(skin)).help(s.text)
        }
    }

    // MARK: the selected row

    @ViewBuilder private func detail(_ row: Row?) -> some View {
        switch row?.kind {
        case .key(let e): keyDetail(e)
        case .command(let c):
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: c.symbol).font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(LinearGradient(colors: skin.iris, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 60, height: 60).background(RoundedRectangle(cornerRadius: skin.corner(16), style: .continuous).fill(skin.veil.opacity(0.08)))
                SkinHeading(c.title, 18)
                Text(c.detail).font(skin.body(13)).foregroundStyle(skin.soft).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                PaletteAction(title: c.verb, symbol: c.symbol, caps: "↩", primary: true) { run(c) }
            }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        case nil: Color.clear
        }
    }

    /// The picture goes first when room is short, so every action stays in reach.
    private func keyDetail(_ e: KeyEntry) -> some View {
        ViewThatFits(in: .vertical) {
            keyColumn(e, picture: true)
            keyColumn(e, picture: false)
            ScrollView { keyColumn(e, picture: false) }
        }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func keyColumn(_ e: KeyEntry, picture: Bool) -> some View {
        let shown = deck.revealed == e.name
        return VStack(alignment: .leading, spacing: 0) {
            if picture { KeyToken(provider: Provider.of(e.name), title: deck.title(e.name)) }
            VStack(alignment: .leading, spacing: 4) {
                if deck.testing.contains(e.name) {
                    HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("Asking \(Provider.of(e.name).title)") }
                } else if let s = KeyVerdict.of(e, deck.info[e.name]) {
                    Label(s.text, systemImage: s.symbol).foregroundStyle(s.tone.color(skin)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                if let d = deck.info[e.name]?.changed {
                    Text("Saved \(Theme.ago(d, .now))").foregroundStyle(skin.soft)
                }
            }.font(skin.body(12)).padding(.horizontal, 4).padding(.top, picture ? 9 : 2)
            Spacer(minLength: 6)
            VStack(spacing: 1) {
                PaletteAction(title: "Copy", symbol: "doc.on.doc", caps: "↩", primary: true) { onKey(copy) }
                PaletteAction(title: shown ? "Hide" : "Show", symbol: shown ? "eye.slash" : "eye", caps: "⌘↩") { onKey { e in close(); Task { await deck.toggleReveal(e) } } }
                    .keyboardShortcut(.return, modifiers: .command)
                if KeyTester.canTest(e.name) {
                    PaletteAction(title: "Test", symbol: "bolt", caps: "⌘T") { onKey { e in Task { await deck.test(e) } } }
                        .keyboardShortcut("t").disabled(deck.testing.contains(e.name))
                }
                PaletteAction(title: "Rename", symbol: "character.cursor.ibeam", caps: "⌘E") { onKey { e in close(); deck.renaming = e } }
                    .keyboardShortcut("e")
                PaletteAction(title: "Replace", symbol: "arrow.triangle.2.circlepath", caps: "⌘R") { onKey { e in close(); deck.sheet = .replace(e.name) } }
                    .keyboardShortcut("r")
                PaletteAction(title: "Delete", symbol: "trash", caps: "⌘D") { onKey { e in close(); deck.pendingDelete = e } }
                    .keyboardShortcut("d")
            }
        }
    }

    // MARK: doing things. `close()` clears deck.panel, so it always runs before a new surface is set.

    private func perform(_ r: Row) {
        switch r.kind { case .key(let e): copy(e); case .command(let c): run(c) }
    }

    private func onKey(_ act: (KeyEntry) -> Void) { if let e = currentKey { act(e) } }

    private func copy(_ e: KeyEntry) { close(); Task { await deck.copy(e) } }

    private func run(_ c: PaletteCommand) {
        close()
        switch c {
        case .add: deck.sheet = .add
        case .paste: deck.pasteFromClipboard()
        case .radar: deck.panel = .radar
        case .lock: deck.lock()
        case .settings: openSettings()
        case .locked: deck.panel = .locked
        case .savedVault: VaultFlow.shared.chooseCopy(deck) { if let why = $0 { deck.error = why } }
        }
    }
}

enum PaletteCommand: String, CaseIterable {
    case add, paste, radar, lock, settings, locked, savedVault
    var title: String {
        switch self { case .add: "Add a key"; case .paste: "Paste keys"; case .radar: "Leak Radar"; case .lock: "Lock now"; case .settings: "Settings"; case .locked: "Keys that need a look"; case .savedVault: "Open a saved vault" }
    }
    var verb: String {
        switch self { case .add: "Add a key"; case .paste: "Paste"; case .radar: "Open Leak Radar"; case .lock: "Lock now"; case .settings: "Open settings"; case .locked: "See why"; case .savedVault: "Choose the file" }
    }
    var keywords: String {
        switch self { case .add: "new create"; case .paste: "import env clipboard"; case .radar: "scan find copies security"; case .lock: "touch id hide"; case .settings: "theme font appearance preferences customize motion"; case .locked: "missing problem broken line file hidden"; case .savedVault: "restore backup copy recovery code new mac encrypted" }
    }
    var detail: String {
        switch self {
        case .add: "Save a key for a service. Your agents can then find it by name."
        case .paste: "Reads one key or a whole .env file from the clipboard. You check everything before it's saved."
        case .radar: "Looks through a folder for copies of your keys, so you know if one has slipped out."
        case .lock: "Hides any key on screen and asks for Touch ID again before the next copy."
        case .settings: "Choose a theme and fonts, and decide how long keys stay visible or copied."
        case .savedVault: "Use the copy of your vault that you saved, with your recovery code. Good for a new Mac."
        case .locked: "Some lines can't be read or changed for certain. See which, and why."
        }
    }
    var symbol: String {
        switch self { case .add: "plus"; case .paste: "doc.on.clipboard"; case .radar: "dot.radiowaves.left.and.right"; case .lock: "lock.fill"; case .settings: "slider.horizontal.3"; case .locked: "exclamationmark.triangle"; case .savedVault: "externaldrive" }
    }
    /// Matches the menu shortcuts in App.swift.
    var shortcut: String? {
        switch self { case .add: "⌘N"; case .paste: "⇧⌘V"; case .radar: "⇧⌘R"; case .lock: "⌘L"; case .settings: "⌘,"; case .locked, .savedVault: nil }
    }
}

// MARK: - Search

/// Subsequence matching that favours word starts and unbroken runs.
enum Fuzzy {
    struct Hit { let score: Int, titleHits: [Int], nameHits: [Int] }

    /// `title` is what a key is called on screen. The service's own name still finds a renamed key.
    static func search(_ entries: [KeyEntry], _ query: String, title: (String) -> String = { Provider.of($0).title }) -> [(entry: KeyEntry, titleHits: [Int], nameHits: [Int])] {
        entries.enumerated().compactMap { i, e in found(query, e, title(e.name)).map { (i, e, $0) } }
            .sorted { ($0.2.score, $1.0) > ($1.2.score, $0.0) }
            .map { ($0.1, $0.2.titleHits, $0.2.nameHits) }
    }

    private static func found(_ query: String, _ e: KeyEntry, _ title: String) -> Hit? {
        if let h = match(query, title: title, name: e.name) { return h }
        let service = Provider.of(e.name).title
        return service == title ? nil : match(query, title: service, name: e.name).map { Hit(score: $0.score, titleHits: [], nameHits: $0.nameHits) }
    }

    /// Every word of the query has to appear in the title or the name. An empty query matches everything.
    static func match(_ query: String, title: String, name: String) -> Hit? {
        var score = 0, inTitle = Set<Int>(), inName = Set<Int>()
        for word in query.split(whereSeparator: \.isWhitespace) {
            let t = find(Array(word), in: Array(title)), n = find(Array(word), in: Array(name))
            guard t != nil || n != nil else { return nil }
            score += max((t?.score ?? 0) + (t == nil ? 0 : 6), n?.score ?? 0)
            inTitle.formUnion(t?.hits ?? []); inName.formUnion(n?.hits ?? [])
        }
        return Hit(score: score, titleHits: inTitle.sorted(), nameHits: inName.sorted())
    }

    static func find(_ q: [Character], in text: [Character]) -> (score: Int, hits: [Int])? {
        let n = q.count, m = text.count
        guard n > 0, n <= m else { return nil }
        let low = text.map { $0.lowercased() }, want = q.map { $0.lowercased() }
        func start(_ j: Int) -> Bool {
            j == 0 || !text[j - 1].isLetter && !text[j - 1].isNumber || text[j].isUppercase && text[j - 1].isLowercase
        }
        let none = Int.min / 2
        var best = [[Int]](repeating: .init(repeating: none, count: m), count: n), from = [[Int]](repeating: .init(repeating: -1, count: m), count: n)
        for i in 0..<n {
            for j in i..<m where low[j] == want[i] {
                let here = 16 + (start(j) ? (i == 0 ? 14 : 10) : 0)
                if i == 0 { best[i][j] = here + (j == 0 ? 4 : 0); continue }
                for k in (i - 1)..<j where best[i - 1][k] > none {
                    let s = best[i - 1][k] + here + (k == j - 1 ? 9 : -4 - (j - k - 1))
                    if s > best[i][j] { best[i][j] = s; from[i][j] = k }
                }
            }
        }
        guard var j = best[n - 1].indices.max(by: { best[n - 1][$0] < best[n - 1][$1] }) else { return nil }
        let score = best[n - 1][j]
        guard score >= n * 20 else { return nil }           // letters scattered through a long name aren't a match
        var hits: [Int] = []
        for i in stride(from: n - 1, through: 0, by: -1) { hits.append(j); j = from[i][j] }
        return (score + (n == m ? 20 : 0), hits.reversed())
    }
}

// MARK: - Pieces

/// Plain-language state of a key: what its format or last test says.
struct KeyVerdict {
    enum Tone { case good, warn, bad
        func color(_ s: PanelSkin) -> Color { switch self { case .good: s.good; case .warn: s.warn; case .bad: s.bad } }
    }
    let text: String, symbol: String, tone: Tone, needsAttention: Bool

    static func of(_ e: KeyEntry, _ info: KeyInfo?) -> KeyVerdict? {
        switch info?.lastTest {
        case .works(let s): return .init(text: s, symbol: "checkmark.circle.fill", tone: .good, needsAttention: false)
        case .rejected(let s): return .init(text: s, symbol: "xmark.octagon.fill", tone: .bad, needsAttention: true)
        case .unknown(let s): return .init(text: s, symbol: "questionmark.circle.fill", tone: .warn, needsAttention: false)
        case nil: break
        }
        return Provider.of(e.name).problem(with: e.value).map { .init(text: $0, symbol: "exclamationmark.triangle.fill", tone: .warn, needsAttention: true) }
    }
}

private struct PaletteAction: View {
    let title: String, symbol: String, caps: String
    var primary = false
    let action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.skin) private var skin
    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: skin.s(12), weight: .medium)).frame(width: 18)
                SkinText(title, .label, 13, primary ? .semibold : .medium)
                Spacer(minLength: 0)
                SkinCap(caps)
            }
            .padding(.leading, 8).padding(.trailing, 6).frame(height: skin.s(29)).contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: skin.corner(9), style: .continuous).fill(skin.veil.opacity(hover ? 0.15 : primary ? 0.08 : 0)))
        }
        .buttonStyle(.plain).opacity(enabled ? 1 : 0.5).onHover { hover = $0 }.accessibilityLabel(title)
    }
}
