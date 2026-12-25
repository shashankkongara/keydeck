import AppKit
import SwiftUI

extension Deck {
    /// What to call the place keys are kept: they're no longer in a file anyone can open once the vault is on.
    var place: String { vault == .on ? "vault" : "keys file" }
    var inTrouble: Bool { if case .trouble = vault { return true }; return false }
}

// MARK: - The bar under a theme

/// One quiet line with its own room under the theme, so it never covers anything.
struct NoticeBar: View {
    let title, line, action: String
    let open: () -> Void
    var putAway: (() -> Void)? = nil        // nil when it belongs there as long as it's true
    var symbol = "exclamationmark.triangle.fill"
    var calm = false
    @State private var hover = false
    @Environment(\.skin) private var skin

    var body: some View {
        HStack(spacing: 0) {
            Button(action: open) {
                HStack(spacing: 8) {
                    Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(calm ? skin.mark : skin.warn)
                    SkinText(title, .label, 12, .semibold).fixedSize()
                    Text(line).font(skin.body(12)).foregroundStyle(skin.soft).lineLimit(1)
                    Spacer(minLength: 8)
                    SkinText(action, .label, 12, .semibold).fixedSize().foregroundStyle(skin.mark)
                }
                .padding(.leading, 16).padding(.trailing, 10).frame(maxHeight: .infinity).contentShape(Rectangle())
                .background(skin.veil.opacity(hover ? 0.08 : 0))
            }
            .buttonStyle(.plain).onHover { hover = $0 }
            .accessibilityLabel("\(title). \(line). \(action)")
            if let putAway {
                Button(action: putAway) { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(skin.soft).frame(width: 34).frame(maxHeight: .infinity).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help("Hide this").accessibilityLabel("Hide this notice")
            }
        }
        .frame(height: min(skin.s(30), 32))      // at 720x520 a theme still gets its full 520
        .background { skin.base.overlay(Color.black.opacity(skin.isLight ? 0.05 : 0.2)) }
        .overlay(alignment: .top) { SkinRule() }
    }
}

/// The most important thing to say, and only that: a stray plain file, then lines that need a look, then the offer to encrypt.
struct DeckNotice: View {
    @ObservedObject var deck: Deck
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var locked = LockedNotice.shared
    @ObservedObject private var stray = StrayNotice.shared
    @ObservedObject private var copy = CopyReminder.shared
    @State private var complaint: String?
    @ObservedObject private var flow = VaultFlow.shared

    var body: some View {
        if deck.isOpen && !deck.inTrouble {
            if let f = deck.plainFile, deck.vault == .on, stray.hidden != f {
                NoticeBar(title: "A plain keys file has appeared", line: "Any program can read it", action: "Sort it out", open: { VaultFlow.shared.start(.plainFile, deck) }, putAway: { stray.hidden = f })
            } else if locked.shows(deck.locked) {
                LockedBar(locked: deck.locked, open: { deck.panel = .locked }, putAway: { locked.putAway(deck.locked) })
            } else if deck.vault == .on, deck.codeIsOlder, deck.panel != .vault {
                NoticeBar(title: "This is an older copy of your vault", line: "Someone who has the old code could read keys you add now", action: "Make a new code", open: { flow.start(.newCode, deck) }, symbol: "key.viewfinder")
            } else if deck.vault == .on, deck.panel != .vault, let line = copy.line(deck) {
                NoticeBar(title: copy.due ? "Save a copy of your vault" : "Save a new copy of your vault", line: line, action: "Save a copy", open: { flow.saveCopy(deck, alert: true) }, putAway: { copy.putAway(deck) }, symbol: "externaldrive.badge.plus", calm: true)
            } else if deck.vault == .off, deck.entries.isEmpty, deck.locked.isEmpty {
                // Someone with a new Mac sees an empty deck first.
                NoticeBar(title: "Did you save a vault before?", line: complaint ?? "Open the copy with your recovery code", action: "Open a saved vault…", open: { flow.chooseCopy(deck) { complaint = $0 } }, symbol: "externaldrive", calm: complaint == nil)
            } else if deck.vault == .off, !prefs.vaultOfferSeen, !deck.entries.isEmpty {
                NoticeBar(title: "Your keys are in a plain text file", line: "Any program you run can read it", action: "Encrypt them", open: { prefs.vaultOfferSeen = true; VaultFlow.shared.start(.moveIn, deck) },
                          putAway: { prefs.vaultOfferSeen = true }, symbol: "lock.shield", calm: true)
            }
        }
    }
}

@MainActor final class StrayNotice: ObservableObject {
    static let shared = StrayNotice()
    @Published var hidden: URL?         // put away until it goes and comes back, or KeyDeck restarts
}

// MARK: - When the vault won't open

/// Takes the place of the lock screen. Nothing can be shown or added from here.
struct VaultTroubleScreen: View {
    @ObservedObject var deck: Deck
    let message: String
    var actions: VaultActions? = nil
    @State private var typed = ""
    @State private var visible = true
    @State private var working = false
    @State private var problem: String?
    @State private var leavingVault = false     // asking whether to start without a vault that's gone
    @State private var earlierByCode = false    // the chip couldn't open the earlier version
    @State private var entering = false         // for a swapped file, the code box waits behind a choice
    @Environment(\.skin) private var skin

    private var kind: VaultTrouble { deck.vaultTrouble ?? .damaged }

    var body: some View {
        ViewThatFits(in: .vertical) { page; ScrollView { page } }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { SkinMaterial(glow: kind == .needsCode ? skin.haze : [skin.warn, skin.haze[1]]).ignoresSafeArea() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in visible = false }
            .accessibilityElement(children: .contain).accessibilityLabel(title)
    }

    // Two causes share a state with a more common one, and need other words.
    private var forged: Bool { message == VaultError.forged.message }
    private var unsure: Bool { kind == .swapped && !forged && message != VaultError.swapped.message }
    private var tooNew: Bool { message == VaultError.newer.message }

    private var title: String {
        switch kind {
        case .needsCode: "Enter your recovery code"
        case .swapped: forged ? "KeyDeck didn't make this vault" : unsure ? "Is this your vault?" : "This isn't the vault you used last"
        case .damaged: deck.vaultUnreadNow ? "Your vault can't be read right now" : deck.vaultIsMissing ? "Your vault file is gone" : tooNew ? "This vault needs a newer KeyDeck" : "Your vault can't be read"
        }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            VaultHeading(title, symbol: kind == .needsCode ? "key.viewfinder" : kind == .swapped ? "exclamationmark.shield" : "doc.questionmark", warn: kind != .needsCode)
            switch kind {
            case .needsCode:
                if message != VaultError.otherChip.message { VaultText(message) } else { VaultText("Your vault is here, but this Mac can't open it by itself. That's normal on a new Mac, or after a repair or reset. Your code opens it and sets up Touch ID again on this Mac.") }
                code
            case .swapped where forged:
                VaultText("You did nothing wrong, and your code is fine. But this file only looks like your vault. Another program may have put it there, so KeyDeck didn't open it and took no keys from it.")
                VaultText(deck.previousCopy == nil ? "If you saved a copy of your vault, use that. You can also put vault.keydeck back from a backup." : "Your own vault from before is still here. You can also use a copy you saved.")
                earlier
                VaultProblem(problem, safe: "Nothing was changed.")
                VaultButtons { finder; useSaved; check }
            case .swapped where unsure:
                VaultText(message)
                VaultText("Your own code opens only your own vault.")
                code
            case .swapped:
                VaultText("The vault file has been exchanged for a different one. KeyDeck won't open it or add keys to it until you say it's yours.")
                VStack(alignment: .leading, spacing: 13) {
                    VaultPoint("arrow.counterclockwise", "Did you put it there?", "Restoring a backup or copying the vault from another Mac does this. Open it with the recovery code that belongs to that vault.")
                    VaultPoint("hand.raised", "If you didn't", "Someone may have swapped it to catch keys you add. Don't enter a code. Use the copy you saved, or put your own vault.keydeck back from a backup. This file is kept under another name.")
                }.padding(.top, 16)
                if entering { code } else { earlier; VaultProblem(problem, safe: "Nothing was changed."); VaultButtons { SkinButton("I put it there") { entering = true }; useSaved; check } }
            case .damaged where deck.vaultUnreadNow:
                VaultText(message)
                earlier
                VaultProblem(problem, safe: "Nothing was changed.")
                VaultButtons { finder; check }.disabled(working)
            case .damaged where deck.vaultIsMissing:
                VaultText("It should be at \(VaultWords.path(deck.vaultFile)), but it isn't there any more.")
                VStack(alignment: .leading, spacing: 13) {
                    VaultPoint("trash", "Look in the Trash first", "If it's there, choose Put Back, then check again here.")
                    VaultPoint("externaldrive", "Did you save a copy?", "Look in iCloud Drive or on a USB stick. Its name ends in .keydeck. You'll need your recovery code if it's from another Mac.")
                    VaultPoint("externaldrive.badge.timemachine", "Then in your backups", "The file is called vault.keydeck. Choose it with Use a saved copy.")
                }.padding(.top, 16)
                earlier
                VaultProblem(problem, safe: "Nothing was deleted.")
                if leavingVault {
                    Text("Start without the vault? This doesn't bring your keys back. KeyDeck starts again with an empty plain file.").font(skin.body(13, .semibold)).fixedSize(horizontal: false, vertical: true).padding(.top, 18)
                    VaultButtons { SkinButton("Start without it", .danger) { leavingVault = false; startWithout() }; SkinButton("Go back", .main) { leavingVault = false }.keyboardShortcut(.defaultAction) }
                } else {
                    VaultButtons { SkinButton("Start without it…") { leavingVault = true }; useSaved; check }.disabled(working)
                }
            case .damaged:
                VaultText(message)
                if !tooNew { VaultText("If you saved a copy, use that. The damaged file is kept under another name. Your recovery code can't repair it, but it opens a good copy.") }
                earlier
                VaultProblem(problem, safe: "Nothing was deleted.")
                VaultButtons { finder; useSaved; check }.disabled(working)
            }
        }
        .padding(30).frame(width: 600, alignment: .leading)
    }

    /// KeyDeck keeps the version before the last save, for when the file itself is broken.
    @ViewBuilder private var earlier: some View {
        if let d = deck.previousCopy {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    SkinText("KeyDeck kept an earlier version", .label, 14, .semibold)
                    Text("It's from \(d.sane.formatted(date: .long, time: .shortened)). Changes you made after that will be missing. \(deck.vaultIsMissing ? "" : "The file that's there now is kept under another name.")").font(skin.body(13)).foregroundStyle(skin.soft).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
                let off = working || earlierByCode && typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if deck.vaultUnreadNow { SkinButton("Open it", small: true) { openEarlier() }.disabled(off) }
                else { SkinButton("Open it", .main) { openEarlier() }.keyboardShortcut(.defaultAction).disabled(off) }
            }.padding(13).background(SkinTile()).padding(.top, 16)
            if earlierByCode { CodeField(text: $typed, visible: visible) { openEarlier() }.disabled(working).padding(.top, 16) }
        }
    }

    @ViewBuilder private var code: some View {
        CodeField(text: $typed, visible: visible) { open() }.disabled(working).padding(.top, 18)
        if !visible { SkinButton("Show what I typed", symbol: "eye", small: true) { visible = true }.padding(.top, 10) }
        VaultProblem(problem, safe: "The vault file wasn't changed.")
        if working { HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Opening your vault").font(skin.body(13)).foregroundStyle(skin.soft) }.padding(.top, 16) }
        VaultButtons {
            finder
            if kind == .needsCode { useSaved }
            if entering { SkinButton("Back") { entering = false; typed = ""; problem = nil } }
            SkinButton("Open the vault", .main) { open() }.keyboardShortcut(.defaultAction).disabled(working || typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    /// For the copy saved in iCloud Drive or on a USB stick.
    private var useSaved: some View { SkinButton("Use a saved copy…", symbol: "externaldrive") { problem = nil; VaultFlow.shared.chooseCopy(deck) { problem = $0 } } }
    private var finder: some View { SkinButton("Show in Finder", symbol: "folder") { NSWorkspace.shared.activateFileViewerSelecting([deck.vaultFile]) } }
    /// Looks at the file again, for when the right one has been put back.
    @ViewBuilder private var check: some View {
        let act = { problem = nil; Task { await deck.open() }; return }
        if deck.previousCopy != nil && kind != .needsCode && !deck.vaultUnreadNow { SkinButton("Check again", action: act) } else { SkinButton("Check again", .main, action: act).keyboardShortcut(.defaultAction) }
    }

    private func open() {
        guard !working, !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        problem = nil; working = true
        Task {
            let e = await doer.recover(typed)
            // When the code shows the vault isn't genuine, the page itself changes to say so.
            let told = e?.kind == .forged && deck.vault == .trouble(VaultError.forged.message)
            problem = told ? nil : e?.shown; working = false
            if e == nil || told { typed = ""; entering = false }
        }
    }
    private func openEarlier() {
        guard !working else { return }
        problem = nil; working = true
        Task {
            let e = await doer.openPrevious(earlierByCode ? typed : nil)
            problem = e?.shown; working = false
            if let k = e?.kind, [.otherChip, .chipStuck, .olderCode].contains(k) { earlierByCode = true }      // the code can still open it
            if e == nil { typed = "" }
        }
    }
    private func startWithout() {
        guard !working else { return }
        problem = nil; working = true
        Task { problem = await doer.turnOff()?.shown; working = false }
    }
    private var doer: VaultActions { actions ?? VaultFlow.shared.actions ?? .real(deck) }
}
