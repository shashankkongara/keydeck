import AppKit
import Combine
import LocalAuthentication
import SwiftUI

/// App state. Views read this and call its methods; they never touch files,
/// the clipboard, the network or Touch ID directly.
@MainActor final class Deck: ObservableObject {
    enum Sheet: Identifiable, Equatable {
        case add, replace(String), importKeys([ImportCandidate])
        var id: String {
            switch self { case .add: "add"; case .replace(let n): "r-\(n)"; case .importKeys: "import" }
        }
    }
    enum Panel { case palette, radar, locked, vault }

    @Published private(set) var entries: [KeyEntry] = []
    @Published private(set) var info: [String: KeyInfo] = [:]
    @Published private(set) var testing: Set<String> = []
    @Published private(set) var revealed: String?
    @Published private(set) var toast: String?
    @Published private(set) var lastCopied: String?    // name of the key just copied, for a moment
    @Published private(set) var unlocked = false
    /// False until Touch ID lets someone in. While false no key is loaded, not even its name.
    @Published private(set) var isOpen: Bool
    @Published private(set) var refused = false        // the last try to open was cancelled or failed
    @Published var vault = VaultState.off              // changed only by DeckVault.swift
    @Published var vaultTrouble: VaultTrouble?         // set together with .trouble(message)
    @Published var plainCopies: [URL] = []
    @Published var plainFile: URL?                     // a plain keys file that appeared while the vault is on
    @Published var plainFileUnread: [Int] = []         // its lines that KeyDeck can't account for, which keep the file
    @Published var previousCopy: Date?                 // from when the version before is, when the vault itself can't be read
    @Published var lockReason: String?                 // why the last try to unlock failed; nil when the person just cancelled
    @Published var saveNeedsNewCode = false            // set when a save, import or absorb was refused with .needsNewCode; the screens clear it
    @Published var vaultUnreadNow = false              // in trouble only because the file can't be read right now, not because of what's in it
    @Published var keptVaults: [URL] = []              // vaults KeyDeck set aside. An old code may still open them
    @Published var savesSinceCopy: Int?                // changes since saveVaultCopy; nil when there never was a copy, or no vault
    @Published var lastCopyDate: Date?
    @Published var codeIsOlder = false                 // an older copy is open, and only the code from back then opens it
    @Published var plainFileClashes: [String] = []     // names in both with different values; filled only while open
    @Published private(set) var celebrate = 0          // bumps on save, import, successful test
    @Published private(set) var scan: ScanProgress?    // non-nil while scanning
    @Published private(set) var report: ScanReport?
    @Published private(set) var locked: [LockedKey] = []     // lines KeyDeck can't read or edit for certain
    @Published private(set) var skippedNames: [String] = []   // several-line values an import had to leave out
    @Published var error: String?
    @Published var note: String?                       // worth knowing, but nothing went wrong; the screens clear it
    @Published var sheet: Sheet?
    @Published var panel: Panel?
    @Published var pendingDelete: KeyEntry?
    @Published var renaming: KeyEntry?

    private(set) var file: KeyFile
    let isDemo: Bool
    let vaultPlace: VaultPlace?              // where the vault is or would be; nil in demo mode, which only pretends
    var works = VaultWorks()            // used only by DeckVault.swift
    private let meta: KeyMeta
    private let tester: KeyTester
    private var copiedChange: Int?
    #if DEV
    /// Made-up keys never touch the real clipboard.
    private lazy var clipboard: NSPasteboard = isDemo ? NSPasteboard(name: .init("local.keydeck.demo")) : .general
    #else
    private let clipboard = NSPasteboard.general
    #endif
    private var hideTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var lockTask: Task<Void, Never>?
    private var scanTask: Task<Void, Never>?
    private var scanNumber = 0
    private let prefs = Prefs.shared
    private var watching = Set<AnyCancellable>()

    private let ask: @MainActor (String) async -> Bool
    private let gated: Bool
    private(set) var gate = 0                // changes on every lock, so an answer given before it doesn't count
    private var asking = false
    private var awayTask: Task<Void, Never>?

    static func touchID(_ reason: String) async -> Bool {
        whyNot = nil
        do { return try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) }
        catch { whyNot = Person.meaning(error); return false }
    }
    private static var whyNot: VaultError?      // about the last prompt

    init(file: KeyFile, meta: KeyMeta, tester: KeyTester = KeyTester(), vaultPlace: VaultPlace? = nil, isDemo: Bool = false, gated: Bool? = nil, ask: @escaping @MainActor (String) async -> Bool = Deck.touchID) {
        self.gated = gated ?? !isDemo; self.ask = ask; isOpen = !(gated ?? !isDemo)
        self.file = file; self.meta = meta; self.tester = tester; self.vaultPlace = vaultPlace; self.isDemo = isDemo
        info = meta.load(); lookForVault(); reload()
        prefs.$order.dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in self?.reload() }.store(in: &watching)
        prefs.$hideAfter.dropFirst().sink { [weak self] _ in self?.hide() }.store(in: &watching)
        prefs.$lockAfter.dropFirst().sink { [weak self] _ in self?.askAgain() }.store(in: &watching)
        // Leaving the Mac locks KeyDeck too.
        let space = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            space.publisher(for: n).receive(on: RunLoop.main).sink { [weak self] _ in self?.lock() }.store(in: &watching)
        }
        DistributedNotificationCenter.default().publisher(for: .init("com.apple.screenIsLocked"))
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.lock() }.store(in: &watching)
    }

    /// What to call a key on screen: the user's own label, or the service.
    func title(_ name: String) -> String { info[name]?.label ?? Provider.of(name).title }

    /// "Claude key", or a person's own label in quotes, so "Work key" doesn't become "Work key key".
    private func keyPhrase(_ name: String, yours: Bool = false) -> String {
        if let l = info[name]?.label { return "“\(l)”" }
        return (yours ? "your " : "") + Provider.of(name).title + " key"
    }

    func setLabel(_ name: String, _ text: String) {
        guard isOpen else { return }
        let t = String(text.trimmingCharacters(in: .whitespacesAndNewlines).filter { !$0.isNewline }.prefix(40))
        if KeyImport.looksLikeKey(t) { error = "That looks like a key, not a name, so it wasn't used."; return }
        var i = info[name] ?? KeyInfo()
        i.label = t.isEmpty || t == Provider.of(name).title ? nil : t
        info[name] = i; meta.save(info); reload()
    }

    private func arranged(_ all: [KeyEntry]) -> [KeyEntry] {
        func rank(_ e: KeyEntry) -> Int {
            if case .rejected? = info[e.name]?.lastTest { return 0 }
            return Provider.of(e.name).problem(with: e.value) != nil ? 1 : 2
        }
        let i = Array(all.enumerated())
        switch prefs.order {
        case .file: return all
        case .name: return i.sorted { let c = title($0.element.name).localizedStandardCompare(title($1.element.name)); return c == .orderedSame ? $0.offset < $1.offset : c == .orderedAscending }.map(\.element)
        case .newest: return i.sorted { (info[$0.element.name]?.changed ?? .distantPast, -$0.offset) > (info[$1.element.name]?.changed ?? .distantPast, -$1.offset) }.map(\.element)
        case .attention: return i.sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
        }
    }

    static func standard() -> Deck {
        #if DEV
        return demo()       // test builds always get made-up keys, and can't open the real file
        #else
        // Only the installed app may open the real file.
        guard Bundle.main.bundleIdentifier == RealPaths.app else { FileHandle.standardError.write(Data("KeyDeck has to be started as an app.\n".utf8)); exit(1) }
        Hardening.start()
        let r = RealPaths()
        return Deck(file: r.plain, meta: KeyMeta(url: r.vault.deletingLastPathComponent().appendingPathComponent("info.json")),
                    vaultPlace: VaultPlace(vault: r.vault, plain: r.plain, memory: r.memory, chip: PatientChip(MacChip()), prompts: r.prompts))
        #endif
    }

    #if DEV
    /// Made-up keys in a temporary folder. No Touch ID and no network. For screenshots and testing.
    static func demo() -> Deck {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("keydeck-demo-\(UUID().uuidString)")
        let f = KeyFile(url: dir.appendingPathComponent("keys.env"), notesURL: nil)
        func fake(_ p: String, _ n: Int) -> String { p + String((0..<n).map { _ in "abcdefghjkmnpqrstuvwxyz23456789".randomElement()! }) }
        for (n, v) in [("ANTHROPIC_API_KEY", fake("sk-ant-fake-", 80)), ("GEMINI_API_KEY", fake("AIzaFake", 31)),
                       ("INSTAGRAM_ACCESS_TOKEN", fake("EABfake", 180)), ("OPENAI_API_KEY", "oops-wrong-paste"),
                       ("GITHUB_TOKEN", fake("ghp_fake", 32)), ("TELEGRAM_API_ID", "1234567"),
                       ("TELEGRAM_API_HASH", String(repeating: "0123456789abcdef", count: 2)), ("STRIPE_API_KEY", fake("sk_" + "test_", 40))] {
            try? f.set(name: n, value: v)
        }
        let state = ProcessInfo.processInfo.environment["KEYDECK_VAULT"], shut = ["needsCode", "swapped", "damaged", "unread"].contains(state)
        let d = Deck(file: f, meta: KeyMeta(url: dir.appendingPathComponent("info.json")), isDemo: true, gated: shut) { _ in true }
        d.pretendState(state)
        let day = 86_400.0
        d.info = ["ANTHROPIC_API_KEY": KeyInfo(changed: .now - 2 * day, lastTest: .works("Accepted by Anthropic"), testedAt: .now - 3600),
                  "GEMINI_API_KEY": KeyInfo(changed: .now - 40 * day, lastTest: .works("Accepted by Google"), testedAt: .now - 7200),
                  "GITHUB_TOKEN": KeyInfo(changed: .now - 200 * day, lastTest: .rejected("GitHub didn't accept this key"), testedAt: .now - day)]
        return d
    }
    #endif

    /// `mine` names keys this app just changed. Any other changed value was edited elsewhere,
    /// so what we knew about the old value no longer applies.
    func reload(mine: Set<String> = []) {
        guard isOpen, stillThere() else { return }
        let before = Dictionary(entries.map { ($0.name, $0.value) }, uniquingKeysWith: { $1 })
        do { let c = try file.contents(); entries = arranged(c.entries); locked = c.locked } catch {
            if vault == .on, vaultPlace != nil, error is VaultError { lock(); lookForVault() }      // it can't be read with the key in hand any more
            if !vaultInTrouble { self.error = words(error) }
            return
        }
        let stamp = file.modified
        var stale = Set<String>()
        if before.isEmpty, mine.isEmpty {      // first look: was the file edited while KeyDeck was closed?
            if !isDemo, let stamp, stamp != prefs.seenFile { stale = Set(info.keys) }
        } else {
            stale = Set(entries.filter { e in before[e.name].map { $0 != e.value } ?? false }.map(\.name)).subtracting(mine)
        }
        // A key that left the file and comes back may hold a new value, so old results don't wait for it.
        let present = Set(entries.map(\.name))
        stale.formUnion(info.filter { !present.contains($0.key) && ($0.value.lastTest != nil || $0.value.testedAt != nil) }.map(\.key))
        if !stale.isEmpty {
            for n in stale { info[n]?.lastTest = nil; info[n]?.testedAt = nil; if !before.isEmpty { info[n]?.changed = nil } }
            meta.save(info)
            entries = arranged(entries)
        }
        if let stamp, !isDemo { prefs.seenFile = stamp }
        if let r = revealed, stale.contains(r) || !entries.contains(where: { $0.name == r }) { hide() }
        lookAround()
    }

    /// Whether a save may go ahead. Another KeyDeck may have moved the keys meanwhile.
    private var canSave: Bool { isOpen && stillThere() }
    func use(_ f: KeyFile) { file = f }
    /// The same keys are in another file now, so nothing known about them is out of date.
    func sameKeys(in f: KeyFile) { file = f; if let m = f.modified, !isDemo { prefs.seenFile = m }; reload(mine: Set(entries.map(\.name))) }

    // MARK: editing

    /// Returns an error message, or nil once saved.
    @discardableResult func save(_ name: String, _ value: String) -> String? {
        guard canSave else { return "KeyDeck is locked." }
        guard !refusesSave() else { return VaultError.needsNewCode.message }
        // A name reaches CLAUDE.md, so a key pasted in the wrong box must never become one.
        if KeyImport.looksLikeKey(name) { return "That looks like a key, not a name. Paste it in the key box instead." }
        do { try file.set(name: name, value: value) } catch { return words(error) }
        info[name] = KeyInfo(changed: .now, label: info[name]?.label); meta.save(info)
        hide(); reload(mine: [name]); celebrate += 1; show("\(keyPhrase(name)) saved")
        return nil
    }

    /// Saves what it can. Returns a message for each key that failed.
    func importAll(_ items: [ImportCandidate]) -> [String] {
        guard canSave else { return ["KeyDeck is locked."] }
        guard !refusesSave() else { return [VaultError.needsNewCode.message] }      // all or nothing, so it can simply be repeated
        var failed: [String] = [], ready: [KeyEntry] = []
        for c in items {
            if KeyImport.looksLikeKey(c.name) { failed.append("One key has another key as its name. Give it a proper name.") }
            else { ready.append(KeyEntry(name: c.name, value: c.value)) }
        }
        var bad = Set<String>()
        do {
            for (name, why) in try file.set(many: ready) {
                bad.insert(name); failed.append("\(name.isEmpty ? "Unnamed key" : name): \(words(why))")
            }
        } catch { return failed + [words(error)] }
        let saved = Set(ready.map(\.name)).subtracting(bad)
        for n in saved { info[n] = KeyInfo(changed: .now, label: info[n]?.label) }
        meta.save(info); reload(mine: saved)
        if !saved.isEmpty { celebrate += 1; show(saved.count == 1 ? "1 key imported" : "\(saved.count) keys imported") }
        return failed
    }

    func delete(_ name: String) {
        guard canSave else { return }
        let phrase = keyPhrase(name)
        do { try file.delete(name: name); VaultStep.reach(.keyDeleted); forgetDeleted(); info[name] = nil; meta.save(info); show("\(phrase) deleted") }
        catch { self.error = words(error) }
        hide(); reload()
    }

    /// Reads the clipboard because the user pressed Command-V, or opens a dropped file's text.
    func offerImport(_ text: String?) {
        guard isOpen, let text, !text.isEmpty else { return }
        let found = KeyImport.candidates(from: text)
        skippedNames = KeyImport.skipped(from: text)
        if !found.isEmpty { panel = nil; sheet = .importKeys(found) }
        else if skippedNames.isEmpty { show("No keys found in that") }
        else { show(skippedNames.count == 1 ? "\(skippedNames[0]) can't be imported safely" : "\(skippedNames.count) lines were found, but none can be imported safely") }
    }
    func pasteFromClipboard() { offerImport(clipboard.string(forType: .string)) }

    /// Whether saving under this name replaces something, including a line that isn't shown.
    func holds(_ name: String) -> Bool { entries.contains { $0.name == name } || locked.contains { $0.name == name } }

    // MARK: showing and copying

    func toggleReveal(_ e: KeyEntry) async {
        if revealed == e.name { hide(); return }
        guard await unlock("show \(keyPhrase(e.name, yours: true))"), entries.contains(e) else { return }
        revealed = e.name
        hideTask?.cancel()
        hideTask = Task { try? await Task.sleep(for: .seconds(prefs.hideAfter)); if !Task.isCancelled { revealed = nil } }
    }

    func hide() { hideTask?.cancel(); revealed = nil }

    func copy(_ e: KeyEntry) async {
        guard await unlock("copy \(keyPhrase(e.name, yours: true))"), entries.contains(e) else { return }
        putOnClipboard(e.value); lastCopied = e.name
    }

    /// On this Mac only, hidden from clipboard histories, and cleared after a while and on quit.
    func putOnClipboard(_ secret: String) {
        let pb = clipboard
        pb.prepareForNewContents(with: .currentHostOnly)     // never to other devices through Handoff
        pb.setString(secret, forType: .string)
        pb.setString("", forType: .init("org.nspasteboard.ConcealedType"))
        let change = pb.changeCount
        copiedChange = change
        show("Copied. Clipboard clears in \(prefs.clearAfter) seconds")
        let wait = prefs.clearAfter
        let awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Clearing a copied key")
        Task {
            defer { ProcessInfo.processInfo.endActivity(awake) }
            try? await Task.sleep(for: .seconds(wait)); if copiedChange == change { clearClipboard() } }
    }

    var clipboardNow: (change: Int, text: String?) { (clipboard.changeCount, clipboard.string(forType: .string)) }

    /// Clears the clipboard only if it still holds the key copied from here.
    func clearClipboard() {
        if let c = copiedChange, clipboard.changeCount == c { clipboard.clearContents() }
        copiedChange = nil
    }

    // MARK: the lock

    /// Asks who's there, then loads the keys. `briefly` is for the menu bar, where no window is open to close again.
    func open(briefly: Bool = false) async {
        guard !isOpen, !asking else { return }
        asking = true; defer { asking = false }
        let mine = gate
        lockReason = nil
        if lookForVault() {
            guard await openVault() else { if mine == gate { refused = true }; return }
        } else {
            if case .trouble(let why) = vault { refused = true; lockReason = why; return }
            let ok = await ask("open your keys")
            guard mine == gate else { return }
            if !ok, let w = Self.whyNot, w.kind != .cancelled { lockReason = w.message }
            guard ok, !lookForVault(), !vaultInTrouble else { refused = true; return }
        }
        letIn(briefly: briefly)
    }

    /// Only after the person was checked.
    func letIn(briefly: Bool = false) {
        refused = false; lockReason = nil; isOpen = true
        if prefs.lockAfter > 0 { stayUnlocked() }
        reload()
        if briefly { lock(after: 60) }
    }

    /// Asks the person, without anything being opened or shown. False when KeyDeck locked meanwhile.
    func confirmPerson(_ reason: String) async -> Bool { let mine = gate, ok = await ask(reason); return ok && mine == gate }

    /// The person came to KeyDeck, by opening its window or switching to it. Asks once: cancelling, or
    /// locking by hand, doesn't bring the prompt straight back.
    func arrived() { awayTask?.cancel(); reload(); if !isOpen, !asking, !refused { Task { await open() } } }

    /// Shuts KeyDeck and forgets every key it had loaded.
    func lock() {
        gate += 1
        askAgain(); awayTask?.cancel()
        guard gated else { return }
        closeVault()
        scanTask?.cancel(); scanNumber += 1; scan = nil; report = nil
        sheet = nil; panel = nil; pendingDelete = nil; renaming = nil; error = nil; note = nil; skippedNames = []
        entries = []; locked = []; testing = []; toast = nil; lastCopied = nil
        refused = false; isOpen = false
    }

    func lock(after seconds: Int) {
        awayTask?.cancel()
        guard gated, isOpen else { return }
        let seconds = showsCode ? max(seconds, 600) : seconds       // time to put the recovery code somewhere safe
        awayTask = Task { try? await Task.sleep(for: .seconds(seconds)); if !Task.isCancelled { lock() } }
    }

    /// The next key shown or copied needs Touch ID again.
    private func askAgain() { lockTask?.cancel(); unlocked = false; hide() }

    private func stayUnlocked() {
        unlocked = true
        lockTask?.cancel()
        lockTask = Task { try? await Task.sleep(for: .seconds(prefs.lockAfter)); if !Task.isCancelled { unlocked = false } }
    }

    private func unlock(_ reason: String) async -> Bool {
        guard isOpen else { return false }
        if unlocked || (isDemo && !gated) { return true }
        let mine = gate
        let ok = await ask(reason)
        guard mine == gate, isOpen else { return false }       // the Mac was locked while it was asking
        if ok && prefs.lockAfter > 0 { stayUnlocked() }
        return ok
    }

    // MARK: testing against the service

    func test(_ e: KeyEntry) async {
        guard isOpen, KeyTester.canTest(e.name), !testing.contains(e.name) else { return }
        testing.insert(e.name)
        let r: TestResult
        if isDemo { try? await Task.sleep(for: .seconds(1)); r = Provider.of(e.name).problem(with: e.value) == nil ? .works("Demo key accepted") : .rejected("Demo key refused") }
        else { r = await tester.test(e, all: entries) }
        testing.remove(e.name)
        guard entries.contains(e) else { return }     // replaced or deleted meanwhile
        var i = info[e.name] ?? KeyInfo(); i.lastTest = r; i.testedAt = .now
        info[e.name] = i; meta.save(info)
        if case .works = r { celebrate += 1 }
    }

    // MARK: Leak Radar

    /// Each scan has a number, so a replaced scan can't touch the new one's state.
    func startScan(_ folder: URL) {
        guard isOpen else { return }
        scanTask?.cancel(); report = nil; scan = ScanProgress()
        scanNumber += 1
        let number = scanNumber, entries = entries, own = file.url
        let update: @MainActor @Sendable (ScanProgress) -> Void = { [weak self] p in
            if let self, self.scanNumber == number, self.scan != nil { self.scan = p }
        }
        scanTask = Task { [weak self] in
            let r = await LeakScanner.scan(folder: folder, entries: entries, ignoring: own) { p in
                Task { await update(p) }
            }
            guard let self, self.scanNumber == number else { return }
            self.scan = nil; self.report = r     // a cancelled scan still shows what it found
        }
    }
    func cancelScan() { scanTask?.cancel() }

    func show(_ text: String) {
        withAnimation(.snappy) { toast = text }; lastCopied = nil
        toastTask?.cancel()
        toastTask = Task { try? await Task.sleep(for: .seconds(3)); if !Task.isCancelled { withAnimation(.snappy) { toast = nil }; lastCopied = nil } }
    }
}
