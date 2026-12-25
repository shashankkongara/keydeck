import SwiftUI

/// The plate beside the world you've flown to.
struct OrbitReadout: View {
    @ObservedObject var deck: Deck
    @ObservedObject var model: OrbitModel
    let entry: KeyEntry
    let calm: Bool
    let room: CGFloat, width: CGFloat            // space it may use
    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        // Large text or a tall font can outgrow a small window. Then this scrolls.
        ViewThatFits(in: .vertical) { content; ScrollView(.vertical) { content.padding(.bottom, 10) }.scrollIndicators(.never) }
    }

    private var content: some View {
        let p = Provider.of(entry.name), title = deck.title(entry.name), s = OrbitKeyStatus(entry, deck.info[entry.name]), shown = deck.revealed == entry.name, asking = deck.pendingDelete?.name == entry.name
        return VStack(alignment: .leading, spacing: 0) {
            Button { model.pick(nil) } label: {
                HStack(spacing: 6) { Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold)); Text("All keys").font(OrbitType.ui(.label, 12.5)).offset(y: OrbitType.lift(.label, 12.5)).lineLimit(1).fixedSize(horizontal: false, vertical: true).frame(height: 15) }
                    .foregroundStyle(OrbitInk.second).padding(.vertical, 5).padding(.trailing, 8).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Back to the whole sky (Esc)").padding(.bottom, 12)

            HStack(spacing: 13) {
                if BrandIcons.has(entry.name) { OrbitLogo(entry.name).frame(width: 34, height: 34) }
                let big = OrbitType.ns(.label, 40, .light), space = width - 26 - 13 - (BrandIcons.has(entry.name) ? 47 : 0)
                if (OrbitOutline.make(title, big)?.size.width ?? (title as NSString).size(withAttributes: [.font: big]).width) * 0.62 < space {
                    OrbitInscription(text: title, font: big, cut: .solid, tallest: 50).layoutPriority(1).foregroundStyle(OrbitInk.text).accessibilityAddTraits(.isHeader)
                } else {        // a long name of the user's own takes two lines
                    Text(title).font(OrbitType.ui(.label, 20)).foregroundStyle(OrbitInk.text).lineLimit(2).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true).layoutPriority(1).help(title).accessibilityAddTraits(.isHeader)
                }
                Button { model.rename(entry) } label: { Image(systemName: "pencil").font(.system(size: 13)).frame(width: 26, height: 26).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(OrbitInk.second).help("Rename").accessibilityLabel("Rename \(title)")
                Spacer(minLength: 0)
            }.frame(minHeight: 52)
            Text(entry.name).font(OrbitType.ui(.code, 12.5)).offset(y: OrbitType.lift(.code, 12.5)).foregroundStyle(OrbitInk.second).lineLimit(1).minimumScaleFactor(0.6).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(height: prefs.scaled(16)).padding(.top, 2)
            OrbitGraduation().padding(.top, 13).padding(.bottom, 13)

            HStack(spacing: 7) {
                if deck.testing.contains(entry.name) { ProgressView().controlSize(.small); Text("Checking").font(OrbitType.ui(.label, 15, .medium)).offset(y: OrbitType.lift(.label, 15, .medium)) }
                else {
                    if s.symbol != "circle" { Image(systemName: s.symbol).font(.system(size: 12, weight: .semibold)) }
                    Text(s.short).font(OrbitType.ui(.label, 15, .medium)).offset(y: OrbitType.lift(.label, 15, .medium)).lineLimit(1).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
                }
            }.frame(height: prefs.scaled(19)).foregroundStyle(s.tone == .warning ? OrbitInk.warn : OrbitInk.text)
            Text(s.detail).font(OrbitType.prose(12.5)).foregroundStyle(s.tone == .warning ? Color(hex: 0xD9CDBB) : OrbitInk.second).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            Text(age).font(OrbitType.prose(12.5)).foregroundStyle(OrbitInk.second).padding(.top, 4)

            HStack(alignment: .firstTextBaseline) {
                Engraved("Key", cap: 11, weight: 0.10).foregroundStyle(OrbitInk.text)
                Spacer()
                if shown { Text("Hides after \(prefs.hideAfter) seconds").font(OrbitType.ui(.label, 11)).offset(y: OrbitType.lift(.label, 11)).lineLimit(1).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true).frame(height: 14).foregroundStyle(OrbitInk.third) }
            }.padding(.top, 20).padding(.bottom, 7)
            value(shown)

            if asking { confirm(title) } else { actions(p, shown).padding(.top, 14) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var age: String {
        guard let d = deck.info[entry.name]?.changed else { return "Age not known" }
        return d.ago == "just now" ? "Saved just now" : "Saved \(d.ago)"
    }

    private func value(_ shown: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            if shown {
                ScrollView(.vertical) {
                    Text(entry.value).font(OrbitType.ui(.code, 12.5)).foregroundStyle(OrbitInk.text).lineSpacing(3)      // not selectable: that would get past Touch ID and the clipboard timer
                        .frame(maxWidth: .infinity, alignment: .leading).accessibilityLabel("The key is on screen")
                }
                .scrollBounceBehavior(.basedOnSize).fixedSize(horizontal: false, vertical: entry.value.count < 90)
                .transition(calm ? .identity : .modifier(active: Focusing(blur: 9), identity: Focusing(blur: 0)))   // like a telescope finding focus
            } else {
                Text(String(repeating: "•", count: 22)).font(.system(size: 13, design: .monospaced)).tracking(1.5).foregroundStyle(OrbitInk.third).lineLimit(1).accessibilityLabel("Hidden")
                    .transition(.opacity)
            }
        }
        .animation(calm ? nil : .easeOut(duration: 0.28), value: shown)
        .padding(.horizontal, 12).padding(.vertical, 10).frame(maxWidth: .infinity, minHeight: 38, maxHeight: min(118 * max(1, prefs.textScale), max(54, room - 352 * prefs.textScale)), alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .clipped()
        .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x0B0D11).opacity(0.9)))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(OrbitInk.line, lineWidth: 0.75))
    }

    private func actions(_ p: Provider, _ shown: Bool) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button(deck.lastCopied == entry.name ? "Copied" : "Copy") { model.copy(entry) }.buttonStyle(OrbitPlate(kind: .main, wide: true)).help("Return")
                Button(shown ? "Hide" : "Show") { model.show(entry) }.buttonStyle(OrbitPlate(wide: true)).help("Space")
            }
            HStack(spacing: 8) {
                if KeyTester.canTest(entry.name) { Button("Test") { model.test(entry) }.buttonStyle(OrbitPlate(wide: true)).disabled(deck.testing.contains(entry.name)).help("Ask \(p.shownTitle) whether this key works") }
                Button("Replace") { model.startReplace(entry) }.buttonStyle(OrbitPlate(wide: true))
                Button("Delete") { model.askDelete(entry) }.buttonStyle(OrbitPlate(wide: true)).help("Delete")
            }
        }
    }

    private func confirm(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Engraved("Delete this key?", cap: 15, weight: 0.085).foregroundStyle(OrbitInk.text)
            Text("\(title) will be removed from your \(deck.place). You can't undo this.").font(OrbitType.prose(12.5)).foregroundStyle(OrbitInk.second).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            HStack(spacing: 8) {
                Button("Keep it") { withAnimation(calm ? nil : .easeOut(duration: 0.2)) { deck.pendingDelete = nil }; model.focusSky() }.buttonStyle(OrbitPlate(wide: true))
                Button("Delete key") { model.confirmDelete() }.buttonStyle(OrbitPlate(kind: .danger, wide: true))
            }.padding(.top, 12)
        }.padding(.top, 18).transition(.opacity)
    }
}

private struct Focusing: ViewModifier {
    let blur: CGFloat
    func body(content: Content) -> some View { content.blur(radius: blur).opacity(blur > 0 ? 0 : 1) }
}

/// Adding or replacing a key. The world beside it takes shape as the details arrive.
struct OrbitKeyForm: View {
    @ObservedObject var deck: Deck
    @ObservedObject var model: OrbitModel
    let replacing: String?
    let room: CGFloat            // height the form may use
    @State private var problem: String?
    @FocusState private var typing: Bool
    @ObservedObject private var prefs = Prefs.shared

    private var name: String { replacing ?? model.cleanName }
    private var value: String { model.draftValue.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var named: Bool { KeyFile.validName(name) }
    private var exists: Bool { replacing == nil && deck.entries.contains { $0.name == name } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Engraved(replacing == nil ? "Add a key" : "Replace this key", cap: 25, weight: 0.066).foregroundStyle(OrbitInk.text)
            OrbitGraduation().padding(.top, 8).padding(.bottom, 16)
            if replacing == nil && !model.picked {
                ServiceSearch(deck: deck, model: model, listHeight: min(326 * max(1, prefs.textScale), max(150, room - 262 - (prefs.textScale - 1) * 60)))
                Button("Cancel") { model.closeForm() }.buttonStyle(OrbitPlate(wide: true)).keyboardShortcut(.cancelAction).padding(.top, 12)
            } else { details }
        }
        .savesAgain(if: problem != nil, save)
        .onChange(of: model.draftValue) { problem = nil }
    }

    @ViewBuilder private var details: some View {
        let p = Provider.of(name), title = replacing.map(deck.title) ?? p.shownTitle
        HStack(spacing: 12) {
            if BrandIcons.has(name) { OrbitLogo(name).frame(width: 28, height: 28) }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(OrbitType.ui(.label, 17, .medium)).offset(y: OrbitType.lift(.label, 17, .medium)).foregroundStyle(OrbitInk.text).lineLimit(1).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true).frame(height: prefs.scaled(21))
                Text(name).font(OrbitType.ui(.code, 12.5)).offset(y: OrbitType.lift(.code, 12.5)).foregroundStyle(OrbitInk.second).lineLimit(1).minimumScaleFactor(0.6).fixedSize(horizontal: false, vertical: true).frame(height: prefs.scaled(16))
            }
            Spacer(minLength: 0)
            if replacing == nil { Button("Change") { withAnimation(model.calm ? nil : .easeOut(duration: 0.18)) { model.picked = false } }.buttonStyle(.plain).font(OrbitType.ui(.label, 12.5, .medium)).offset(y: OrbitType.lift(.label, 12.5, .medium)).lineLimit(1).fixedSize().foregroundStyle(OrbitInk.text).padding(6).contentShape(Rectangle()).accessibilityLabel("Change the service") }
        }.padding(.bottom, exists ? 8 : 18)
        if exists { Text("You already have this one. Saving replaces it.").font(OrbitType.prose(12)).foregroundStyle(OrbitInk.warn).padding(.bottom, 16) }

        Engraved(replacing == nil ? "Key" : "New key", cap: 11, weight: 0.10).foregroundStyle(OrbitInk.text).padding(.bottom, 7)
        SecureField("", text: $model.draftValue, prompt: Text("Paste it here").foregroundStyle(OrbitInk.third)).textFieldStyle(.plain).keyField().focused($typing)
            .font(OrbitType.ui(.code, 13)).modifier(Slot(on: typing)).onSubmit(save).accessibilityLabel("Key")
            .task { await model.takeFocus { typing = $0 } }
        let note = valueNote(p)
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let s = note.symbol { Image(systemName: s).font(.system(size: 10.5, weight: .semibold)) }
            Text(note.text).fixedSize(horizontal: false, vertical: true)
        }.font(OrbitType.prose(12)).foregroundStyle(note.warn ? OrbitInk.warn : OrbitInk.second).frame(minHeight: 32, alignment: .topLeading).padding(.top, 8)

        HStack(spacing: 8) {
            Button("Cancel") { model.closeForm() }.buttonStyle(OrbitPlate(wide: true)).keyboardShortcut(.cancelAction)
            Button(replacing == nil && !exists ? "Save key" : "Replace key", action: save).buttonStyle(OrbitPlate(kind: .main, wide: true)).keyboardShortcut(.defaultAction).disabled(!named || value.isEmpty)
        }.padding(.top, 10)
    }

    private func valueNote(_ p: Provider) -> (symbol: String?, text: String, warn: Bool) {
        if let problem { return ("exclamationmark.triangle.fill", problem, true) }
        if value.isEmpty { return (nil, "It stays hidden as you paste.", false) }
        if let m = model.moved { return ("info.circle", m.note, false) }
        if let why = p.problem(with: value) { return ("exclamationmark.triangle.fill", "\(why). You can still save it.", true) }
        return p.hasFormat ? ("checkmark", "Looks right", false) : (nil, "There's no known format to check for this one.", false)
    }

    private func save() {
        guard named, !value.isEmpty, PastedKey.find(name) == nil else { return }
        if let e = deck.save(name, value) { problem = e; return }
        let stay = replacing
        model.closeForm(); if stay == nil { model.pick(nil) }
    }
}

/// Finds a service by name, popular ones first, or takes any name you type.
private struct ServiceSearch: View {
    @ObservedObject var deck: Deck
    @ObservedObject var model: OrbitModel
    let listHeight: CGFloat
    @State private var at = 0
    @State private var keyed = 0
    @ObservedObject private var prefs = Prefs.shared
    @FocusState private var focus: Box?
    private enum Box { case key, name }

    private struct Hit: Identifiable { let id: String, title: String, custom: Bool; var heading: String? }
    private static let popular = 22          // Provider.known starts with the ones people use most
    private static let all: [Provider] = Array(Provider.known.prefix(popular)) + Provider.known.dropFirst(popular).sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }

    private var query: String { model.draftName.trimmingCharacters(in: .whitespaces) }
    private var hits: [Hit] {
        let q = query.lowercased()
        if q.isEmpty {
            let mine = Set(deck.entries.map(\.name)), top = Set(Self.all.prefix(Self.popular).map(\.id))
            func part(_ heading: String, _ keep: (Provider) -> Bool) -> [Hit] {
                Self.all.filter(keep).enumerated().map { Hit(id: $1.id, title: $1.title, custom: false, heading: $0 == 0 ? heading : nil) }
            }
            return part("Popular") { top.contains($0.id) && !mine.contains($0.id) } + part("All the others") { !top.contains($0.id) && !mine.contains($0.id) } + part("Already saved") { mine.contains($0.id) }
        }
        let tight = q.filter { $0.isLetter || $0.isNumber }
        func rank(_ p: Provider) -> Int? {
            let t = p.title.lowercased(), flat = t.filter { $0.isLetter || $0.isNumber }
            if t == q || p.id.lowercased() == q { return 0 }
            if t.hasPrefix(q) || !tight.isEmpty && flat.hasPrefix(tight) { return 1 }
            if t.split(separator: " ").contains(where: { $0.hasPrefix(q) }) || p.id.lowercased().hasPrefix(q) { return 2 }
            if t.contains(q) || p.id.lowercased().contains(q) || tight.count > 2 && flat.contains(tight) { return 3 }
            return nil
        }
        var out = Self.all.enumerated().compactMap { i, p in rank(p).map { ($0, i, p) } }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map { Hit(id: $0.2.id, title: $0.2.title, custom: false) }
        let own = KeyName.forSaving(query)
        if KeyFile.validName(own), !out.contains(where: { $0.id == own }) {
            let h = Hit(id: own, title: Provider.of(own).title, custom: true)
            if query.contains("_") { out.insert(h, at: 0) } else { out.append(h) }      // a full name was clearly meant as typed
        }
        return out
    }
    var body: some View {
        let hits = hits
        VStack(alignment: .leading, spacing: 0) {
            // The key comes first and is hidden, so pasting straight away is safe. It often names its own service.
            SecureField("", text: $model.draftValue, prompt: Text("Paste the key here").foregroundStyle(OrbitInk.third)).textFieldStyle(.plain).keyField().focused($focus, equals: .key)
                .font(OrbitType.ui(.code, 13)).modifier(Slot(on: focus == .key)).accessibilityLabel("Key").onSubmit { focus = .name }
                .onKeyPress(.downArrow) { focus = .name; return .handled }
            Text(model.moved.map { $0.note + (model.draftValue.isEmpty ? "" : " Now pick its service.") } ?? (model.draftValue.isEmpty ? "Or find its service first." : "Now pick its service."))
                .font(OrbitType.prose(12)).foregroundStyle(OrbitInk.second).lineLimit(2).fixedSize(horizontal: false, vertical: true).padding(.top, 7).padding(.bottom, 12)
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(OrbitInk.second)
                TextField("", text: $model.draftName, prompt: Text("Search services or type a name").foregroundStyle(OrbitInk.third)).textFieldStyle(.plain).keyField().focused($focus, equals: .name).font(OrbitType.ui(.label, 13))
                    .catchesKeys(model.draftName, focused: focus == .name) { take($0) }
                    .onSubmit { if let k = PastedKey.find(model.draftName) { take(k) } else if hits.indices.contains(at) { choose(hits[at]) } }.accessibilityLabel("Search services or type a name")
                    .onKeyPress(.downArrow) { step(1, hits); return .handled }.onKeyPress(.upArrow) { step(-1, hits); return .handled }
            }.modifier(Slot(on: focus == .name))
            ScrollViewReader { scroll in
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(hits.enumerated()), id: \.element.id) { i, h in
                            if let t = h.heading {
                                Engraved(t, cap: 10, weight: 0.10).foregroundStyle(OrbitInk.text).padding(.leading, 9).padding(.top, i == 0 ? 4 : 14).padding(.bottom, 3)
                            }
                            row(h, i).id(h.id)
                        }
                        if hits.isEmpty { Text("Names use letters, numbers and underscores, and can't start with a number.").font(OrbitType.prose(12)).foregroundStyle(OrbitInk.warn).fixedSize(horizontal: false, vertical: true).padding(9) }
                    }.padding(.vertical, 6)
                }
                .frame(height: listHeight)
                .mask(VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 8); Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16) })
                .onChange(of: keyed) { let h = self.hits; if h.indices.contains(at) { scroll.scrollTo(h[at].id) } }      // only for arrow keys, so the list never moves under the pointer
                .onChange(of: model.draftName) { at = 0; if let f = self.hits.first { scroll.scrollTo(f.id, anchor: .bottom) } }
            }.padding(.top, 4)
        }
        .onAppear { light(hits) }.task { await model.takeFocus { _ in focus = model.draftValue.isEmpty ? .key : .name } }
        .onChange(of: model.draftValue) { if model.draftValue.isEmpty { model.moved = nil }; model.recognize() }
        .onChange(of: at) { light(self.hits) }.onChange(of: model.draftName) { light(self.hits) }
    }

    private func row(_ h: Hit, _ i: Int) -> some View {
        Button { choose(h) } label: {
            HStack(spacing: 10) {
                Group { if BrandIcons.has(h.id) { OrbitLogo(h.id) } else { Image(systemName: "key.fill").font(.system(size: 12)).foregroundStyle(OrbitInk.second) } }.frame(width: 18, height: 18)
                if h.custom {
                    Text("Use \(Text(h.id).font(OrbitType.ui(.code, 12)))").font(OrbitType.ui(.label, 13)).lineLimit(1).truncationMode(.middle).fixedSize(horizontal: false, vertical: true)
                } else { Text(h.title).font(OrbitType.ui(.label, 13)).offset(y: OrbitType.lift(.label, 13)).lineLimit(1).fixedSize(horizontal: false, vertical: true) }
                Spacer(minLength: 0)
                if deck.entries.contains(where: { $0.name == h.id }) { Text("Saved").font(OrbitType.ui(.label, 11)).offset(y: OrbitType.lift(.label, 11)).lineLimit(1).fixedSize().foregroundStyle(OrbitInk.third) }
            }
        }.buttonStyle(OrbitRowStyle(on: i == at)).onHover { if $0 { at = i } }
    }

    private func step(_ d: Int, _ h: [Hit]) { if !h.isEmpty { at = min(max(at + d, 0), h.count - 1); keyed += 1 } }
    private func light(_ h: [Hit]) { let n = h.indices.contains(at) && !query.isEmpty || at > 0 && h.indices.contains(at) ? h[at].id : nil; if model.lit != n { model.lit = n } }
    private func take(_ k: PastedKey) { model.rescue(k); focus = .name }
    private func choose(_ h: Hit) {
        if let k = PastedKey.find(model.draftName) { model.rescue(k); if h.custom { return } }      // the key is kept, and the service clicked still counts
        withAnimation(model.calm ? nil : .easeOut(duration: 0.18)) { model.draftName = h.id; model.picked = true }
    }
}

private struct Slot: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        content.foregroundStyle(OrbitInk.text).padding(.horizontal, 11).frame(height: (34 * max(1, Prefs.shared.textScale * 0.94)).rounded())
            .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x0B0D11).opacity(0.9)))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(on ? 0.62 : 0.20), lineWidth: on ? 1 : 0.75))
    }
}
