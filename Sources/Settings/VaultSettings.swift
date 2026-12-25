import AppKit
import SwiftUI

/// Whether keys are encrypted, and what can be done about it. The steps themselves happen in the main window.
struct VaultSettings: View {
    @ObservedObject var deck: Deck
    @ObservedObject private var flow = VaultFlow.shared
    @State private var complaint: String?
    @Environment(\.skin) private var skin
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        SectionTitle("Where your keys are")
        SettingGroup {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: symbol).font(.system(size: 22, weight: .medium)).foregroundStyle(warn ? skin.warn : skin.mark).frame(width: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    SkinText(title, .label, 14, .semibold)
                    Text(line).font(skin.body(12)).foregroundStyle(skin.soft).lineSpacing(1.5).fixedSize(horizontal: false, vertical: true)
                    Text(VaultWords.path(file)).font(skin.quietCode(12)).lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(file.path)
                    if deck.vault == .on, !deck.plainCopies.isEmpty {
                        Text(deck.plainCopies.count == 1 ? "Another file next to the old one may still hold your keys." : "\(deck.plainCopies.count) files next to the old one may still hold your keys.").font(skin.body(12, .medium)).foregroundStyle(skin.warn).fixedSize(horizontal: false, vertical: true).padding(.top, 2)
                    }
                    choices.padding(.top, 6)
                    if deck.vault == .on { result } else if let complaint { Text(complaint).font(skin.body(12, .medium)).foregroundStyle(skin.warn).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 0)
            }.padding(.vertical, 14)
        }
    }

    private var file: URL { if case .off = deck.vault { return deck.file.url }; return deck.vaultFile }
    private var warn: Bool { deck.vault == .off || deck.inTrouble }
    private var symbol: String { switch deck.vault { case .off: "doc.text"; case .settingUp: "lock.rotation"; case .on: "lock.shield"; case .trouble: "exclamationmark.shield" } }
    private var title: String { switch deck.vault { case .off: "In a plain text file"; case .settingUp: "Moving into the vault"; case .on: "Encrypted in your vault"; case .trouble: "Your vault needs a look" } }
    private var line: String {
        switch deck.vault {
        case .off: "Any program you run can read this file. Encrypting it means Touch ID, your Mac's password or a recovery code is needed to open your keys. KeyDeck sends a key only to its own service, and only when you test it."
        case .settingUp: "Finish the steps in the main window. Until then your keys are still in the plain file."
        case .on: "The file is no use without Touch ID, your Mac's password or your recovery code. To get your keys back after losing this Mac, you need the code and a copy of the vault. A copy doesn't update by itself, so save a new one after you add or change keys. Your keys are encrypted in it, so iCloud Drive or a USB stick is fine. Their names can be read."
        case .trouble: "Open KeyDeck's main window to see what happened and what you can do."
        }
    }

    @ViewBuilder private var result: some View {
        if !deck.isOpen { Text("Unlock KeyDeck to save a copy.").font(skin.body(12)).foregroundStyle(skin.soft) }
        else if let u = flow.copied { Label("Saved as \(u.lastPathComponent)", systemImage: "checkmark.circle.fill").font(skin.body(12, .medium)).foregroundStyle(skin.good) }
        else if let p = flow.problem, deck.panel != .vault { Text(p).font(skin.body(12, .medium)).foregroundStyle(skin.warn).fixedSize(horizontal: false, vertical: true) }
    }

    @ViewBuilder private var choices: some View {
        Flow(spacing: 8) {
            switch deck.vault {
            case .off: SkinButton("Encrypt my keys…", symbol: "lock.shield", .main, small: true) { go(.moveIn) }; SkinButton("Open a saved vault…", symbol: "externaldrive", small: true) { front(); flow.chooseCopy(deck) { complaint = $0 } }
            case .settingUp: SkinButton("Show the steps", small: true) { front() }
            case .on:
                if !deck.plainCopies.isEmpty { SkinButton("See the copies…", .main, small: true) { go(.copies) } }
                SkinButton("Save a copy…", symbol: "square.and.arrow.down", deck.plainCopies.isEmpty ? .main : .quiet, small: true) { VaultFlow.shared.saveCopy(deck) }.disabled(!deck.isOpen)
                SkinButton("New recovery code…", small: true) { go(.newCode) }
                SkinButton("Turn encryption off…", small: true) { go(.turnOff) }
            case .trouble: SkinButton("Open KeyDeck", .main, small: true) { front() }
            }
            if !deck.keptVaults.isEmpty, deck.plainCopies.isEmpty || deck.vault == .off, !deck.inTrouble { SkinButton("Old vault files…", small: true) { go(.copies) } }
            SkinButton("Show in Finder", symbol: "folder", small: true) { NSWorkspace.shared.activateFileViewerSelecting([file]) }
        }
    }

    private func go(_ g: VaultFlow.Goal) { front(); VaultFlow.shared.ask(g, deck) }
    private func front() { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
}

/// The `keydeck` command: adding it, and telling agents about it.
struct CommandSettings: View {
    @ObservedObject var deck: Deck
    var command = CommandLink()
    @State private var state = CommandLink.State.absent
    @State private var problem: String?
    @Environment(\.skin) private var skin

    var body: some View {
        SectionTitle("For scripts and agents")
        SettingGroup {
            VStack(alignment: .leading, spacing: 10) {
                SkinText("Start them with keydeck run", .label, 14, .semibold)
                Text("Your Mac asks for Touch ID and names the command and the keys. If you approve, that one command gets them, and nothing is written to a file. Without --keys it asks for all your keys. \(VaultWords.approve)").font(skin.body(12)).foregroundStyle(skin.soft).lineSpacing(1.5).fixedSize(horizontal: false, vertical: true)
                code(CommandLink.example, "the example")
                Text("When an agent or script runs it, KeyDeck hides keys it recognizes in the output. It catches common accidents, not every form a key can take, and in a Terminal window nothing is hidden. A program you approve can still misuse a key.").font(skin.body(12)).foregroundStyle(skin.soft).lineSpacing(1.5).fixedSize(horizontal: false, vertical: true)
            }.padding(.vertical, 14)
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        SkinText("Add the command to Terminal", .label, 14, .semibold)
                        Text(about).font(skin.body(12)).foregroundStyle(state == .taken ? skin.warn : skin.soft).lineSpacing(1.5).fixedSize(horizontal: false, vertical: true)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if state == .linked { Label("Added", systemImage: "checkmark.circle.fill").font(skin.body(13, .semibold)).foregroundStyle(skin.good).fixedSize() }
                    else if state == .absent || state == .moved { SkinButton(state == .moved ? "Update the link" : "Add it", .main, small: true) { problem = command.make(); state = command.state } }
                }
                if let problem { Text(problem).font(skin.body(12, .medium)).foregroundStyle(skin.warn).fixedSize(horizontal: false, vertical: true) }
                if state == .linked {
                    Text("If Terminal says it can't find keydeck, add this line to the end of the file .zshrc in your home folder, then open a new Terminal window.").font(skin.body(12)).foregroundStyle(skin.soft).lineSpacing(1.5).fixedSize(horizontal: false, vertical: true)
                    code(CommandLink.pathLine, "the line")
                }
            }.padding(.vertical, 14)
            VStack(alignment: .leading, spacing: 10) {
                SkinText("Tell your agents", .label, 14, .semibold)
                Text(AgentNotes.exist ? "You have a ~/.claude/CLAUDE.md. If it mentions \(VaultWords.plain(deck)), replace those lines with this\(deck.vault == .on ? ", because that file is gone and your agents would keep looking for it" : ""). KeyDeck only keeps the list of key names there up to date. The rest is yours to change." : "Paste this where your agents read their instructions, such as a CLAUDE.md file.")
                    .font(skin.body(12)).foregroundStyle(skin.soft).lineSpacing(1.5).fixedSize(horizontal: false, vertical: true)
                code(CommandLink.instructions, "the instructions")
            }.padding(.vertical, 14)
        }
        .onAppear { state = command.state }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in state = command.state }
    }

    private var about: String {
        switch state {
        case .notIncluded: "This copy of KeyDeck doesn't include the command."
        case .absent: "Makes a link in ~/.local/bin, a folder in your home folder. Nothing else is changed."
        case .linked: "Terminal can use keydeck, through a link in ~/.local/bin."
        case .moved: "KeyDeck has been moved since the link in ~/.local/bin was made."
        case .taken: "Something else named keydeck is already in ~/.local/bin. KeyDeck won't replace it. Move or rename it first if you want this one."
        }
    }

    /// Text to copy, exactly as it should be pasted. None of it is secret.
    private func code(_ text: String, _ what: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(text).font(.system(size: 12, design: .monospaced)).lineSpacing(2.5).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            CopyText(text: text, deck: deck).accessibilityLabel("Copy \(what)")
        }
        .padding(11).background(RoundedRectangle(cornerRadius: skin.corner(9), style: .continuous).fill(skin.field))
        .overlay(RoundedRectangle(cornerRadius: skin.corner(9), style: .continuous).strokeBorder(skin.line))
    }
}
