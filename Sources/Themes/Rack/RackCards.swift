import SwiftUI

/// A registration card with a walnut sign across the top. The heading is real cast lettering.
struct Card<C: View>: View {
    let title: String, width: CGFloat
    @ViewBuilder var content: C
    @ObservedObject private var prefs = Prefs.shared
    @Environment(\.displayScale) private var px
    @State private var sign: CGImage?
    var body: some View {
        let look = RackLook(prefs), font = look.font(.heading, Art.titleFont), id = "\(title)|\(font.fontName)|\(look.scale)|\(width)|\(px)"
        VStack(spacing: 0) {
            ZStack {
                LinearGradient(colors: [Color(hex: 0x4A2A16), Color(hex: 0x2C170B)], startPoint: .top, endPoint: .bottom)
                if let sign { Image(decorative: sign, scale: px).resizable() }
                else { RackText(text: title, own: Art.titleFont, role: .heading, size: 28, color: Color(hex: 0xE9BE70), width: width - 64, height: 42) }
            }
            .frame(width: width, height: 52).clipShape(UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5))
            .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityAddTraits(.isHeader)
            .task(id: id) {
                let (t, w, p, s) = (title, width, px, look.scale)
                let made = await withCheckedContinuation { c in RackStore.queue.async { c.resume(returning: Lettering.sign(t, font: font, scale: s, width: w, height: 52, px: p)) } }
                if !Task.isCancelled { sign = made }
            }
            content.padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 14).frame(width: width)
        }
        .foregroundStyle(RackInk.dark).background { Paper() }.environment(\.colorScheme, .light).tint(Color(hex: 0x8A5A1E))
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
    }
}

struct Ruled: ViewModifier {
    var bad = false
    func body(content: Content) -> some View {
        content.textFieldStyle(.plain).padding(.vertical, 5).overlay(alignment: .bottom) { Rectangle().fill(bad ? RackInk.red : RackInk.line).frame(height: 1.2) }
    }
}

/// A service's logo on the ground where it shows best.
struct LogoChip: View {
    let name: String, size: CGFloat
    var body: some View { BrandIcon(name, style: BrandIcons.visibleStyle(for: name, onDark: false)).foregroundStyle(RackInk.dark).frame(width: size, height: size) }
}

/// Adds or replaces a key. While you choose a service, the key beside the card turns into that service's key.
struct RackKeyCard: View {
    @ObservedObject var deck: Deck
    let replacing: String?, layout: RackLayout
    let draft: (String) -> Void
    @State private var search = ""
    @State private var name = ""
    @State private var value = ""
    @State private var error: String?
    @State private var moved: PastedKey?       // a key pasted among the names was put where it belongs
    @State private var agreed = false          // to replacing a key that already has this name
    @FocusState private var field: Int?

    /// The exact name it will be saved under.
    private var clean: String { KeyName.forSaving(name) }
    private var target: String { replacing ?? clean }
    private var exists: Bool { replacing == nil && deck.entries.contains { $0.name == clean } }
    private var key: String { value.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var found: [Provider] { search.trimmingCharacters(in: .whitespaces).isEmpty ? Provider.known : Services.search(search) }
    private var tileW: CGFloat { (layout.tagRect.width - 48 - 20) / 3 }
/// Messages with advice in them. They get as many lines as they need, above the buttons, and the list gives up the room.
    private var long: String? { error ?? moved?.note ?? (exists ? (agreed ? "The key you have now is removed when you save" : "You already have \(clean). Replace it, or pick another name") : nil) }
    private var longH: CGFloat {
        guard let long else { return 0 }
        let z = max(11, Prefs.shared.scaled(12.5)), f = Prefs.shared.nsFont(.label, z, .semibold) ?? NSFont(name: "AvenirNext-DemiBold", size: z) ?? .systemFont(ofSize: z)
        return (long as NSString).boundingRect(with: CGSize(width: layout.tagRect.width - 48 - 26, height: 900), options: .usesLineFragmentOrigin, attributes: [.font: f]).height + 14
    }
    private var gridH: CGFloat { min(176, max(56, layout.size.height - RackSize.header - 336 - longH)) }

    var body: some View {
        let r = layout.tagRect
        Card(title: replacing.map { "Replace the \(deck.title($0)) key" } ?? "Hang a new key", width: r.width) {
            VStack(alignment: .leading, spacing: 9) {
                if replacing == nil { services; nameField }
                VStack(alignment: .leading, spacing: 0) {
                    small(replacing == nil ? "Key" : "New key")
                    SecureField("", text: $value, prompt: Text("Paste it here").foregroundStyle(RackInk.soft)).font(.system(size: 14, design: .monospaced)).keyField().focused($field, equals: 2).modifier(Ruled(bad: check?.bad == true)).onSubmit(save).accessibilityLabel("Key")
                }
                if long != nil { message.font(RackInk.ui(12.5)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 2) }
                HStack(spacing: 10) {
                    if long == nil { message.font(RackInk.ui(12.5)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading) } else { Spacer(minLength: 0) }
                    Button { deck.sheet = nil } label: { stamp("Cancel") }.buttonStyle(BrassButton(quiet: true)).keyboardShortcut(.cancelAction)
                    Button(action: save) { stamp(replacing != nil || agreed ? "Replace key" : exists ? "Replace it" : "Save key") }.buttonStyle(BrassButton()).keyboardShortcut(exists && !agreed ? nil : .defaultAction).disabled(key.isEmpty || target.isEmpty)
                }.frame(height: 38).padding(.top, 3)
            }
        }
        .position(x: r.midX, y: replacing != nil ? r.midY : RackSize.header + (layout.size.height - RackSize.header) / 2)
        .savesAgain(if: error != nil, save)
        .onAppear {
            field = replacing == nil ? 0 : 2
            #if DEV
            if RackHarness.state == "add" { name = "MISTRAL_API_KEY"; value = String(repeating: "demo", count: 9) }
            if let e = RackHarness.env["RACK_ERROR"] { Task { try? await Task.sleep(for: .seconds(0.3)); error = e } }
            if RackHarness.state.hasPrefix("paste") {     // a made-up key in the wrong box
                let made = "sk-ant-api03-" + String((0..<60).map { _ in "abcdefghjkmnpqrstuvwxyzABCDEFGH23456789".randomElement()! })
                Task {
                    if RackHarness.state == "paste" { search = made } else { name = made }
                    try? await Task.sleep(for: .seconds(0.4))
                    RackScene.mark("search \(search.count) letters, name \(name == "ANTHROPIC_API_KEY" ? name : "\(name.count) letters"), hidden box has it \(value == made), focus \(field ?? -1)")
                }
            }
            if RackHarness.state == "find" { search = "go"; name = "weather" }
            #endif
        }
        .onChange(of: name) {
            error = nil; agreed = false
            if field == 1, !name.isEmpty { moved = nil }
            draft(PastedKey.find(name) == nil ? clean : "")      // a key is never drawn, not even as teeth
        }
        .onChange(of: value) { _, v in
            error = nil; agreed = false
            if replacing == nil, name.isEmpty { name = KeyImport.guessName(v.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
    }

    /// Puts a key found in a box anyone can read into the hidden one.
    private func take(_ k: PastedKey) {
        moved = k; search = ""
        if PastedKey.find(name) != nil || !k.name.isEmpty { name = k.name }
        if !k.value.isEmpty { value = k.value; field = 2 }
    }
    /// True when there was such a key, so what was asked for has to wait.
    private func rescued() -> Bool {
        guard let k = PastedKey.find(search) ?? (replacing == nil ? PastedKey.find(name) : nil) else { return false }
        take(k); return true
    }

    private var services: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(RackInk.soft).accessibilityHidden(true)
                TextField("", text: $search, prompt: Text("Find a service").foregroundStyle(RackInk.soft)).textFieldStyle(.plain).font(RackInk.ui(14)).lineLimit(1).frame(height: 22).keyField().focused($field, equals: 0)
                    .catchesKeys(search, focused: field == 0, take: take)
                    .onSubmit { if rescued() { return }; if let p = found.first { pick(p) } else { field = 1 } }.accessibilityLabel("Find a service")
            }.padding(.vertical, 4).overlay(alignment: .bottom) { Rectangle().fill(RackInk.line).frame(height: 1.2) }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 3), spacing: 5) { ForEach(found) { p in tile(p) } }.padding(.vertical, 1).padding(.trailing, 10)
                if found.isEmpty { Text("No service by that name. Type your own name below").font(RackInk.ui(12.5)).foregroundStyle(RackInk.soft).padding(.top, 14) }
            }.frame(height: gridH)
        }
    }
    private func tile(_ p: Provider) -> some View {
        let on = Provider.canonical(clean) == p.id, have = deck.entries.contains { $0.name == p.id }
        return Button { pick(p) } label: {
            HStack(spacing: 7) { LogoChip(name: p.id, size: 20); RackText(text: p.title, size: 12, width: tileW - (have ? 72 : 52), height: 24, align: .left); Spacer(minLength: 0); if have { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(RackInk.green) } }
                .padding(.horizontal, 7).frame(height: 32)
                .background { RoundedRectangle(cornerRadius: 5).fill(.white.opacity(on ? 0.85 : 0.38)) }
                .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(on ? Color(hex: 0x8A5A1E) : RackInk.line.opacity(0.55), lineWidth: on ? 2 : 0.8) }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(have ? "\(p.title), already saved" : p.title).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func small(_ t: String) -> some View { RackText(text: t, own: "AvenirNext-Bold", size: 12, color: RackInk.soft, height: 17).accessibilityHidden(true) }
    private func pick(_ p: Provider) { if rescued() { return }; name = p.id; field = 2 }

    private var nameField: some View {
        HStack(alignment: .bottom, spacing: 9) {
            Group { if clean.isEmpty { Image(systemName: "key.fill").foregroundStyle(RackInk.soft) } else { LogoChip(name: clean, size: 28) } }.frame(width: 30, height: 32)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    small("Name")
                    if !clean.isEmpty, clean != name, PastedKey.find(name) == nil { RackText(text: "Saved as \(clean)", own: "AvenirNext-DemiBold", size: 12, color: RackInk.green, width: 260, height: 17, align: .left) }
                }
                TextField("", text: $name, prompt: Text("Or type your own, like WEATHER_API_KEY").foregroundStyle(RackInk.soft)).font(RackInk.code(13.5)).lineLimit(1).frame(height: 24).keyField().focused($field, equals: 1).modifier(Ruled())
                    .catchesKeys(name, focused: field == 1, take: take).onSubmit { if !rescued() { field = 2 } }.accessibilityLabel("Name")
            }
        }
    }

    @ViewBuilder private var message: some View {
        if let error { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(RackInk.red) }
        else if let moved { Label(moved.note, systemImage: "info.circle").foregroundStyle(moved.value.isEmpty ? RackInk.red : RackInk.green) }
        else if exists, let long { Label(long, systemImage: "arrow.triangle.2.circlepath").foregroundStyle(RackInk.red) }
        else if let c = check { Label(c.text, systemImage: c.bad ? "exclamationmark.triangle.fill" : "checkmark").foregroundStyle(c.bad ? RackInk.red : RackInk.green) }
        else { Text("Saved only on this Mac").foregroundStyle(RackInk.soft) }
    }
    private var check: (text: String, bad: Bool)? {
        guard !key.isEmpty, !target.isEmpty else { return nil }
        let p = Provider.of(target)
        if let w = p.problem(with: key) { return (w + ". You can still save it", true) }
        return p.checksFormat ? ("Looks right", false) : nil
    }
    private func save() {
        if replacing == nil, rescued() { return }
        if !key.isEmpty, target.isEmpty { field = 1; return }
        guard !key.isEmpty, !target.isEmpty, PastedKey.find(target) == nil else { return }
        if exists, !agreed { agreed = true; return }
        if let e = deck.save(target, key) { error = e } else { value = ""; deck.sheet = nil }
    }
}

struct DeleteCard: View {
    var place = "keys file"
    let title: String, entry: KeyEntry, layout: RackLayout, cancel: () -> Void, confirm: () -> Void
    var body: some View {
        Card(title: "Delete \(title)?", width: 400) {
            VStack(alignment: .leading, spacing: 18) {
                Text("This removes \(Text(entry.name).font(RackInk.code(13))) from your \(place). You can't undo it here. The key itself keeps working until you turn it off with \(Provider.of(entry.name).title).")
                    .font(RackInk.ui(14, .medium)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Spacer()
                    Button(action: cancel) { stamp("Keep it") }.buttonStyle(BrassButton(quiet: true)).keyboardShortcut(.cancelAction)
                    Button(action: confirm) { stamp("Delete", RackInk.foil) }.buttonStyle(BrassButton(danger: true))
                }
            }
        }
        .background { Color.black.opacity(0.35).frame(width: 6000, height: 6000).allowsHitTesting(false) }
        .position(x: layout.size.width / 2, y: layout.size.height / 2 + 10)
    }
}

@MainActor private func stamp(_ t: String, _ c: Color = RackInk.dark) -> some View { RackText(text: t, own: "AvenirNext-Bold", size: 13.5, color: c, height: 26) }

struct BrassButton: ButtonStyle {
    var quiet = false, danger = false
    @Environment(\.isEnabled) private var on
    func makeBody(configuration c: Configuration) -> some View {
        let r = RoundedRectangle(cornerRadius: 6)
        c.label.padding(.horizontal, 16).frame(height: 32)
            .background {
                if quiet { r.strokeBorder(RackInk.soft.opacity(0.7), lineWidth: 1.2) }
                else {
                    r.fill(LinearGradient(colors: danger ? [Color(hex: 0xA5291B), Color(hex: 0x7C170C)] : [Color(hex: 0xF4D694), Color(hex: 0xD9AC5E), Color(hex: 0xC4934A)], startPoint: .top, endPoint: .bottom))
                        .overlay { r.strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .black.opacity(0.3)], startPoint: .top, endPoint: .bottom), lineWidth: 1) }
                        .shadow(color: .black.opacity(c.isPressed ? 0.15 : 0.4), radius: c.isPressed ? 0.5 : 2, y: c.isPressed ? 0.5 : 1.5)
                }
            }
            .opacity(on ? (c.isPressed ? 0.85 : 1) : 0.55).contentShape(Rectangle())
    }
}
