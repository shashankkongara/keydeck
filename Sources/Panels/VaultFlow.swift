import AppKit
import SwiftUI

/// What the vault screens ask of Deck. Kept apart so the screens can be tried with a pretend vault.
@MainActor struct VaultActions {
    var begin, newCode: () async -> Result<String, VaultError>
    var finish, confirm, recover: (String) async -> VaultError?
    var turnOff: () async -> VaultError?
    var absorb: (_ replacing: Set<String>, _ keepingVault: Set<String>) async -> VaultError?
    var delete: ([URL]) -> VaultError?
    var cancel, dropNewCode: () -> Void
    var saveCopy: (URL, _ replacing: Bool) -> VaultError?
    var openPrevious: (_ code: String?) async -> VaultError?
    var useCopy: (URL) -> VaultError?

    static func real(_ d: Deck) -> VaultActions {
        .init(begin: { await d.beginVault() }, newCode: { await d.newRecoveryCode() },
              finish: { await d.finishVault(typedCode: $0) }, confirm: { await d.confirmNewRecoveryCode(typed: $0) }, recover: { await d.recover(code: $0) },
              turnOff: { await d.turnOffVault() }, absorb: { await d.absorbPlainFile(replacing: $0, keepingVault: $1) },
              delete: { d.deleteCopies($0) }, cancel: { d.cancelVault() }, dropNewCode: { d.dropNewRecoveryCode() },
              saveCopy: { d.saveVaultCopy(to: $0, replacing: $1) }, openPrevious: { await d.openPreviousCopy(code: $0) }, useCopy: { d.useVaultCopy(from: $0) })
    }
}

extension VaultError {
    /// Cancelling Touch ID is a choice, not a problem, so there's nothing to say about it.
    var shown: String? { kind == .cancelled ? nil : message }
}

/// When to remind the person that there's no copy of the vault elsewhere, or that it has fallen behind.
@MainActor final class CopyReminder: ObservableObject {
    static let shared = CopyReminder()
    private let store: UserDefaults? = Prefs.shared.isDemo ? nil : .standard
    @Published var due: Bool { didSet { store?.set(due, forKey: "vaultCopyDue") } }
    @Published private var quiet: Int? { didSet { store?.set(quiet, forKey: "vaultCopyQuiet") } }       // changes since the copy when the reminder was put away
    private var missed = 0
    private init() { due = store?.bool(forKey: "vaultCopyDue") ?? false; quiet = store?.object(forKey: "vaultCopyQuiet") as? Int }

    /// The line to show, or nil. A copy has fallen behind after five changes, or after one when it's over a month old.
    func line(_ d: Deck) -> String? {
        if due { return "Your recovery code needs one if this Mac is lost" }
        guard let n = d.savesSinceCopy, n > 0 else { return nil }
        if let quiet, n < quiet + 3 { return nil }
        guard n >= 5 || (d.lastCopyDate.map { $0.timeIntervalSinceNow < -30 * 86400 } ?? false) else { return nil }
        return n == 1 ? "Your saved copy is missing 1 change" : "Your saved copy is missing \(n) changes"
    }
    /// With no copy at all there's nothing to count from, so a few changes after it was put away it asks again.
    func changed(_ d: Deck) {
        guard !due, d.vault == .on, d.savesSinceCopy == nil else { return }
        missed += 1
        if missed >= 3 { missed = 0; due = true }
    }
    func putAway(_ d: Deck) { due = false; quiet = d.savesSinceCopy ?? 0 }
    func copied() { due = false; quiet = nil }
}

/// Walks someone through moving in, getting a new code, moving out, or dealing with a stray plain file.
/// The recovery code lives only here, and only while the steps that need it are open.
@MainActor final class VaultFlow: ObservableObject {
    static let shared = VaultFlow()
    enum Goal { case moveIn, newCode, turnOff, plainFile, copies, plainInWay }
    enum Step: Equatable { case about, before, working, code, type, copy, done, interrupted }

    @Published private(set) var goal = Goal.moveIn
    @Published private(set) var step = Step.about
    @Published private(set) var code = ""
    @Published var typed = ""
    @Published var visible = true                       // false once KeyDeck loses the keyboard, until the person asks again
    @Published var problem: String?
    @Published private(set) var startOver = false       // the code that was shown is no use any more
    @Published var leaving = false                      // asking whether to stop halfway
    @Published private(set) var outcome = ""            // how a stray plain file was dealt with
    @Published private(set) var copied: URL?            // where a copy of the vault was saved just now
    var actions: VaultActions?
    private var run = 0
    private(set) var loss: String?                      // a key that was being added when KeyDeck locked
    private var resume: Goal?
    private var wanted: (goal: Goal, at: Date)?

    /// From Settings: starts now, or as soon as the person unlocks KeyDeck.
    func ask(_ g: Goal, _ deck: Deck) { if deck.isOpen { start(g, deck) } else { wanted = (g, .now) } }

    func start(_ g: Goal, _ deck: Deck) {
        guard deck.isOpen, !busy else { return }
        wipe(); goal = g; step = .about; resume = nil; Prefs.shared.vaultOfferSeen = true
        if actions == nil { actions = .real(deck) }
        deck.panel = .vault
    }

    private func wipe() { run += 1; code = ""; typed = ""; problem = nil; startOver = false; leaving = false; visible = true; outcome = ""; copied = nil }

    /// Something would be lost by closing now.
    var halfway: Bool { step == .code || step == .type || (!code.isEmpty && (step == .about || step == .before)) }       // the last two: gone back to read
    var busy: Bool { step == .working }

    func next() {
        problem = nil; leaving = false
        if !code.isEmpty, step == .before || (goal == .newCode && step == .about) { step = .code; return }       // back from reading, with the same code
        switch (goal, step) {
        case (.moveIn, .about): step = .before
        case (.moveIn, .before), (.newCode, .about): prepare()
        case (_, .code): typed = ""; step = .type
        case (_, .copy): step = .done
        default: break
        }
    }

    /// One step back, to read something again. The code that was made stays good.
    func back() {
        problem = nil; leaving = false
        switch (goal, step) {
        case (.moveIn, .before), (.newCode, .code): step = .about
        case (.moveIn, .code): step = .before
        default: break
        }
    }

    func prepare() {
        guard let actions, !busy else { return }
        let moving = goal == .moveIn
        code = ""; typed = ""; problem = nil; startOver = false; step = .working
        work { await moving ? actions.begin() : actions.newCode() } then: { [self] r in
            switch r {
            case .success(let c): code = c; visible = NSApp.isActive || Self.always; step = .code
            case .failure(let e): problem = e.shown; step = moving ? .before : .about
            }
        }
    }

    func check(_ deck: Deck) {
        guard let actions, step == .type, typedLetters > 0 else { return }
        let t = typed, moving = goal == .moveIn
        problem = nil; step = .working
        work { await moving ? actions.finish(t) : actions.confirm(t) } then: { [self] e in
            guard let e else { code = ""; typed = ""; CopyReminder.shared.due = true; step = moving ? .copy : .done; if !moving { HeldSave.shared.codeWorks() }; return }
            problem = e.shown; step = .type
            if moving, deck.vault != .settingUp { code = ""; typed = ""; startOver = true }
        }
    }

    func showAgain() { step = .code; typed = ""; problem = nil }
    func turnOff() { simple("") { await $0.turnOff() } }
    func absorb(replacing: Set<String>, keeping: Set<String>, _ deck: Deck) {
        simple("moved") { a in
            let e = await a.absorb(replacing, keeping)
            // Refused until there's a new code. The choices made here are repeated afterwards.
            if e?.kind == .needsNewCode { HeldSave.shared.absorb = { [weak self] in self?.start(.plainFile, deck); self?.absorb(replacing: replacing, keeping: keeping, deck) }; return .cancelled }
            return e
        }
    }

    private func simple(_ word: String, _ act: @escaping (VaultActions) async -> VaultError?) {
        guard let actions, !busy else { return }
        problem = nil; step = .working
        work { await act(actions) } then: { [self] e in if let e { problem = e.shown; step = .about } else { outcome = word; step = .done } }
    }

    @discardableResult func delete(_ urls: [URL]) -> Bool {
        problem = actions?.delete(urls)?.shown
        if problem == nil, goal == .plainFile { outcome = "deleted"; step = .done }
        return problem == nil
    }

    /// Asks where, then saves the encrypted vault there. Used by the steps, Settings and the reminder.
    func saveCopy(_ deck: Deck, alert: Bool = false) {
        if actions == nil { actions = .real(deck) }
        let p = NSSavePanel()
        p.nameFieldStringValue = "KeyDeck vault \(Date.now.formatted(.iso8601.year().month().day())).keydeck"
        p.message = "Your keys are encrypted in it, so iCloud Drive or a USB stick is fine. Their names can be read."; p.prompt = "Save copy"; p.canCreateDirectories = true; p.isExtensionHidden = false
        let done: (NSApplication.ModalResponse) -> Void = { [weak self] r in
            guard r == .OK, let u = p.url else { return }
            self?.writeCopy(u, replacing: FileManager.default.fileExists(atPath: u.path))      // the panel has asked about replacing it
            if alert, let self, let why = self.problem { self.problem = nil; deck.error = why }      // the bar has no room to explain
        }
        if let w = NSApp.keyWindow { p.beginSheetModal(for: w, completionHandler: done) } else { p.begin(completionHandler: done) }
    }
    func writeCopy(_ u: URL, replacing: Bool) {
        problem = actions?.saveCopy(u, replacing)?.shown
        if problem == nil { copied = u; CopyReminder.shared.copied() }
    }

    /// Asks which saved vault to use. The file is only read; what happens next is up to the usual screens.
    /// `said` gets what went wrong, or nil.
    func chooseCopy(_ deck: Deck, said: @escaping (String?) -> Void) {
        let p = NSOpenPanel()
        p.canChooseFiles = true; p.canChooseDirectories = false; p.allowsMultipleSelection = false
        p.message = "Choose the copy of your vault. Its name ends in .keydeck."; p.prompt = "Use this copy"
        let done: (NSApplication.ModalResponse) -> Void = { [weak self] r in if r == .OK, let u = p.url { self?.useCopy(u, deck, said: said) } }
        if let w = NSApp.keyWindow { p.beginSheetModal(for: w, completionHandler: done) } else { p.begin(completionHandler: done) }
    }
    func useCopy(_ u: URL, _ deck: Deck, said: (String?) -> Void) {
        if actions == nil { actions = .real(deck) }
        guard let e = actions?.useCopy(u) else {
            said(nil)
            if !deck.isOpen, !deck.inTrouble { Task { await deck.open() } }      // the vault is in place, so ask for Touch ID or say what's missing
            return
        }
        if e.kind == .plainInUse, deck.isOpen { start(.plainInWay, deck); said(nil) } else { said(e.shown) }
    }

    private func work<T>(_ job: @escaping () async -> T, then: @escaping (T) -> Void) {
        run += 1; let mine = run
        Task { let r = await job(); if mine == run { then(r) } }
    }

    private func abandon() { if goal == .moveIn { actions?.cancel() } else if goal == .newCode { actions?.dropNewCode() } }

    /// Closes the panel. Halfway through, it asks first.
    func close(_ deck: Deck) {
        guard !busy else { return }
        if halfway, !startOver, !leaving { leaving = true; return }
        if halfway { abandon() }
        let done = goal == .newCode && step == .done
        wipe(); step = .about; deck.panel = nil
        HeldSave.shared.closed(deck, done: done)
    }

    /// Something else took the panel's place.
    func left() { if halfway { abandon() }; if !busy { wipe(); step = .about } }

    /// KeyDeck locked. Core drops a half-made vault or code by itself, so what was on screen stops working, and the person hears that next time.
    func locked() {
        if step == .code || step == .type || step == .working || step == .copy { resume = goal }
        wipe(); step = .about
    }
    func unlocked(_ deck: Deck) {
        let asked = wanted; wanted = nil
        loss = HeldSave.shared.takeLoss()
        if resume != .newCode, let loss { deck.note = [deck.note, loss].compactMap { $0 }.joined(separator: "\n\n") }
        guard let g = resume else {
            if let asked, asked.at.timeIntervalSinceNow > -120 { start(asked.goal, deck) }
            return
        }
        resume = nil
        // Locked during the last check: it may have finished all the same.
        let finished = g == .moveIn && deck.vault == .on || g == .turnOff && deck.vault == .off
        guard finished || g == .moveIn || g == .newCode else { return }
        if !finished, g == .moveIn { deck.note = nil }       // it says the same as this step, which also offers to start again
        goal = g; step = !finished ? .interrupted : g == .moveIn ? .copy : .done; deck.panel = .vault
    }

    /// The code in groups, however it arrives.
    var groups: [String] {
        let parts = code.split(whereSeparator: { "- \n".contains($0) }).map(String.init)
        if parts.count > 1 { return parts }
        let c = Array(code)
        return stride(from: 0, to: c.count, by: 4).map { String(c[$0..<min($0 + 4, c.count)]) }
    }
    var typedLetters: Int { typed.filter { $0.isLetter || $0.isNumber }.count }

    #if DEV
    static var always = false       // captures are taken with KeyDeck in the background
    #else
    static let always = false
    #endif
}
