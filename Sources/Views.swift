import SwiftUI

enum Theme {
    static let bg = LinearGradient(colors: [Color(hex: 0x171326), Color(hex: 0x0D0F1A)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let accent = LinearGradient(colors: [Color(hex: 0x9B7BFF), Color(hex: 0x6B46D9)], startPoint: .top, endPoint: .bottom)
    static let dim = Color.white.opacity(0.6)
}

struct EditTarget: Identifiable { let id = UUID(); let name: String? }

struct DeckView: View {
    @ObservedObject var deck: Deck
    @State private var editing: EditTarget?
    @State private var deleting: KeyEntry?

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("KeyDeck").font(.system(size: 26, weight: .bold, design: .rounded))
                    Text(deck.entries.count == 1 ? "1 key" : "\(deck.entries.count) keys").font(.system(size: 13)).foregroundStyle(Theme.dim)
                }
                Spacer()
                Button { editing = EditTarget(name: nil) } label: { Label("Add key", systemImage: "plus") }
                    .buttonStyle(Pill()).keyboardShortcut("n")
            }
            .padding(.horizontal, 26).padding(.top, 34).padding(.bottom, 18)

            if deck.entries.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "key.fill").font(.system(size: 40)).foregroundStyle(Theme.accent)
                    Text("No keys yet").font(.title3.bold())
                    Text("Add your first key and your agents can use it by name.").foregroundStyle(Theme.dim)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 290), spacing: 16)], spacing: 16) {
                        ForEach(deck.entries) { e in
                            KeyCard(entry: e, revealed: deck.revealed == e.name,
                                    reveal: { Task { await deck.toggleReveal(e) } },
                                    copy: { Task { await deck.copy(e) } },
                                    edit: { editing = EditTarget(name: e.name) },
                                    delete: { deleting = e })
                        }
                    }.padding(.horizontal, 26).padding(.bottom, 20)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "lock.fill")
                Text("Saved in a private file on this Mac. KeyDeck never goes online.")
                Spacer()
            }
            .font(.system(size: 11)).foregroundStyle(Theme.dim).padding(.horizontal, 26).padding(.vertical, 12)
        }
        .foregroundStyle(.white)
        .frame(minWidth: 680, maxWidth: .infinity, minHeight: 440, maxHeight: .infinity)
        .background(Theme.bg.ignoresSafeArea())
        .overlay(alignment: .bottom) {
            if let t = deck.toast {
                Text(t).font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Capsule().fill(Color(hex: 0x3A2F66)))
                    .padding(.bottom, 42).transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sheet(item: $editing) { t in EditSheet(deck: deck, original: t.name) }
        .confirmationDialog("Delete the \(deleting.map { Provider.of($0.name).title } ?? "") key?", isPresented: .init(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { e in
            Button("Delete key", role: .destructive) { deck.delete(e.name) }
        } message: { _ in Text("This removes it from your keys file and can't be undone. Anything using it will stop working.") }
        .alert("Something went wrong", isPresented: .init(get: { deck.error != nil }, set: { if !$0 { deck.error = nil } })) { Button("OK") {} } message: { Text(deck.error ?? "") }
        .preferredColorScheme(.dark)
    }
}

struct KeyCard: View {
    let entry: KeyEntry
    let revealed: Bool
    let reveal, copy, edit, delete: () -> Void
    @State private var hover = false

    var body: some View {
        let p = Provider.of(entry.name), problem = p.problem(with: entry.value)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: p.symbol).font(.system(size: 18, weight: .semibold))
                    .frame(width: 42, height: 42)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(LinearGradient(colors: p.colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.title).font(.system(size: 16, weight: .semibold, design: .rounded)).lineLimit(1)
                    Text(entry.name).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.dim).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
            }
            Text(revealed ? entry.value : String(repeating: "•", count: 24))
                .font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(revealed ? .white : Theme.dim)
                .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 9).fill(.black.opacity(0.3)))
                .accessibilityLabel(revealed ? "Key shown" : "Key hidden")
            HStack(spacing: 6) {
                Label(problem != nil ? "Check key" : p.prefixes.isEmpty ? "Saved" : "Looks right", systemImage: problem == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .medium)).lineLimit(1)
                    .foregroundStyle(problem == nil ? Color(hex: 0x6FE0B0) : Color(hex: 0xFFC46B))
                    .help(problem ?? "Checks the format only, not whether the service accepts it")
                Spacer(minLength: 4)
                icon(revealed ? "eye.slash" : "eye", revealed ? "Hide key" : "Show key", reveal)
                icon("doc.on.doc", "Copy key", copy)
                icon("pencil", "Replace key", edit)
                icon("trash", "Delete key", delete)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(hover ? 0.10 : 0.065)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(hover ? p.colors[0].opacity(0.6) : .white.opacity(0.08)))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }

    private func icon(_ s: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: s).font(.system(size: 12, weight: .medium)).frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.08))).contentShape(Rectangle())
        }.buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

struct EditSheet: View {
    let deck: Deck
    let original: String?
    @Environment(\.dismiss) private var dismiss
    @State private var choice = ""
    @State private var custom = ""
    @State private var value = ""
    @State private var error: String?

    private var available: [Provider] { Provider.known.filter { p in !deck.entries.contains { $0.name == p.id } } }
    private var name: String {
        if let original { return original }
        return choice.isEmpty ? custom.trimmingCharacters(in: .whitespaces).uppercased().replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: "-", with: "_") : choice
    }
    private var clean: String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(original.map { "Replace \(Provider.of($0).title) key" } ?? "Add a key").font(.system(size: 20, weight: .bold, design: .rounded))
            if original == nil {
                Picker("Service", selection: $choice) {
                    ForEach(available) { Text($0.title).tag($0.id) }
                    Text("Something else").tag("")
                }.pickerStyle(.menu)
                if choice.isEmpty {
                    TextField("Name, such as STRIPE_API_KEY", text: $custom).textFieldStyle(.roundedBorder)
                }
            }
            SecureField("Paste the key here", text: $value).textFieldStyle(.roundedBorder).onSubmit(save)
            Group {
                if let error { Label(error, systemImage: "xmark.octagon.fill").foregroundStyle(Color(hex: 0xFF8A80)) }
                else if !clean.isEmpty, let p = Provider.of(name).problem(with: clean) { Label("\(p). You can still save it.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color(hex: 0xFFC46B)) }
                else { Text(name.isEmpty ? "Your agents will use the name to find the key." : "Your agents will find it as \(name).").foregroundStyle(Theme.dim) }
            }.font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save key", action: save).buttonStyle(Pill()).keyboardShortcut(.defaultAction).disabled(name.isEmpty || clean.isEmpty)
            }
        }
        .foregroundStyle(.white).padding(24).frame(width: 420)
        .background(Color(hex: 0x1C1830)).preferredColorScheme(.dark)
        .onAppear { if original == nil { choice = available.first?.id ?? "" } }
    }

    private func save() {
        guard !clean.isEmpty else { return }
        if original == nil, deck.entries.contains(where: { $0.name == name }) {
            error = "\(name) already exists. Use the pencil on its card to replace it."; return
        }
        error = deck.save(name, value)
        if error == nil { dismiss() }
    }
}

struct Pill: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Capsule().fill(Theme.accent)).opacity(!enabled ? 0.4 : configuration.isPressed ? 0.75 : 1)
    }
}
