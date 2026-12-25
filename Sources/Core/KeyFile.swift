import Foundation

struct KeyEntry: Identifiable, Equatable {
    let name: String
    let value: String
    var id: String { name }
}

/// A key that is in the file but can't be shown, or can't be changed here.
struct LockedKey: Identifiable, Equatable {
    let name: String
    let line: Int
    let why: String      // finishes "NAME, on line 4, …"
    let shown: Bool      // true when its value is known, so it's also in `load()`
    var replaceable = false  // it has its line to itself, so `set` and `delete` still work: they replace or remove the whole line
    var id: String { name }
}

enum KeyFileError: LocalizedError, Equatable {
    case badName, emptyValue, badValue, unreadable, writeFailed(String)
    case locked(LockedKey), busy, unsafe
    var errorDescription: String? {
        switch self {
        case .badName: return "Names can use letters, numbers and underscores, and can't start with a number."
        case .emptyValue: return "Paste a key first."
        case .badValue: return "That key contains a quote or a line break. Copy it again and make sure you only got the key."
        case .unreadable: return "The keys file couldn't be read, so nothing was changed."
        case .writeFailed(let why): return "The keys file couldn't be saved: \(why)"
        case .locked(let k): return "\(k.name), on line \(k.line) of the keys file, \(k.why). Change it in a text editor. Nothing was changed."
        case .busy: return "Another program is changing the keys file. Nothing was changed. Try again in a moment."
        case .unsafe: return "Something else in the keys file would have changed too, so nothing was saved. Edit the file in a text editor."
        }
    }
}

/// Turns a file's bytes into env text and back. The plain file needs none; the vault has one.
protocol KeyCodec {
    /// `file` is nil when there is none.
    func read(_ file: Data?) throws -> Data
    func write(_ text: Data, over old: Data?) throws -> Data
    /// Just before `old` is replaced, while no other KeyDeck can save.
    func keep(_ old: Data) throws
}
extension KeyCodec { func keep(_ old: Data) throws {} }

/// Reads and edits a NAME='value' file. Every edit re-reads the file first, changes only its own
/// bytes, and checks before saving that everything else still reads the same.
struct KeyFile {
    let url: URL
    let notesURL: URL?   // agent instructions holding an "- Available names:" line
    var codec: KeyCodec?

    /// When the file last changed on disk.
    var modified: Date? { (try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path))?[.modificationDate] as? Date }

    static func parse(_ line: String) -> KeyEntry? {
        guard let i = EnvText(Array(line.utf8)).segments.first?.items.first, let v = i.value else { return nil }
        return KeyEntry(name: i.name, value: v)
    }

    static func validName(_ n: String) -> Bool {
        // Not a regex with "$": that also accepts a trailing line break.
        guard let first = n.utf8.first, !(48...57).contains(first) else { return false }
        return n.utf8.allSatisfy { $0 == 95 || (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }
    }

    // MARK: reading

    /// Every key whose value is certain. Later lines win, matching how env loaders read duplicates.
    func load() throws -> [KeyEntry] { try contents().entries }

    /// The keys, and the ones whose value isn't certain. Those that aren't `replaceable` need a text editor.
    func contents() throws -> (entries: [KeyEntry], locked: [LockedKey]) {
        let target = PrivateFile.target(of: url)
        PrivateFile.sweep(target.deletingLastPathComponent())
        let file = try PrivateFile.read(target)?.0
        if file == nil, codec == nil { return ([], []) }
        let keys = try text(file).keys()
        return (keys.compactMap { k in k.item.value.map { KeyEntry(name: k.item.name, value: $0) } }, keys.compactMap(Self.locked))
    }

    private func text(_ file: Data?) throws -> EnvText { try Self.text(codec?.read(file) ?? file ?? Data()) }

    static func text(_ d: Data) throws -> EnvText {
        guard String(validating: d, as: UTF8.self) != nil else { throw KeyFileError.unreadable }
        return EnvText([UInt8](d))
    }

    private static func locked(_ k: EnvText.Found) -> LockedKey? {
        k.item.block.map { LockedKey(name: k.item.name, line: k.line, why: $0.words, shown: k.item.value != nil, replaceable: k.item.line != nil) }
    }

    // MARK: editing

    func set(name: String, value: String) throws {
        if let e = try set(many: [KeyEntry(name: name, value: value)]).first?.error { throw e }
    }

    /// Saves several keys in one write and returns the ones that couldn't be saved. Throws when nothing could be written.
    @discardableResult func set(many items: [KeyEntry]) throws -> [(name: String, error: KeyFileError)] {
        var good: [KeyEntry] = [], failed: [(name: String, error: KeyFileError)] = []
        for i in items {
            let v = i.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !Self.validName(i.name) { failed.append((i.name, .badName)) }
            else if v.isEmpty { failed.append((i.name, .emptyValue)) }
            else if v.rangeOfCharacter(from: CharacterSet.newlines.union(CharacterSet(charactersIn: "'\0"))) != nil { failed.append((i.name, .badValue)) }
            else { good.append(KeyEntry(name: i.name, value: v)) }
        }
        guard !good.isEmpty else { return failed }
        var refused: [(name: String, error: KeyFileError)] = []
        try edit { text in
            refused = []
            var at = Dictionary(uniqueKeysWithValues: text.keys().map { ($0.item.name, $0) }), changed = false
            for e in good {
                if let k = at[e.name], let l = Self.locked(k), !l.replaceable { refused.append((e.name, .locked(l))); continue }
                guard text.set(e.name, e.value, at: at[e.name]?.segment) else { throw KeyFileError.unsafe }
                let n = at[e.name]?.segment ?? text.segments.count - 1
                at[e.name] = .init(item: text.segments[n].items[0], segment: n, line: 0)
                changed = true
            }
            return changed
        }
        return failed + refused
    }

    func delete(name: String) throws {
        try edit { text in
            if let k = text.keys().first(where: { $0.item.name == name }), let l = Self.locked(k), !l.replaceable { throw KeyFileError.locked(l) }
            var drop = Set<Int>()
            for (i, s) in text.segments.enumerated() {
                if s.touches.contains(name) { throw KeyFileError.locked(LockedKey(name: name, line: s.line, why: EnvText.Block.section.words, shown: false)) }
                guard let item = s.items.first(where: { $0.name == name }) else { continue }
                if let b = item.block, item.line == nil { throw KeyFileError.locked(LockedKey(name: name, line: s.line, why: b.words, shown: item.value != nil)) }
                drop.insert(i)
            }
            text.remove(drop)
            return !drop.isEmpty
        }
    }

    /// Reads, changes and saves in one go. Starts over when another program saved in between.
    private func edit(_ change: (inout EnvText) throws -> Bool) throws {
        let until = PrivateFile.deadline()       // for the file and the notes together
        do {
            try PrivateFile.update(url, until: until) { old in
                var text = try text(old)
                guard try change(&text) else { return nil }
                guard text.survivesReading() else { throw KeyFileError.unsafe }
                guard let codec else { return Data(text.bytes) }
                let new = try codec.write(Data(text.bytes), over: old)
                if let old { try codec.keep(old) }
                return new
            }
        } catch let e as KeyFileError { throw e } catch let e as VaultError { throw e } catch { throw KeyFileError.writeFailed(error.localizedDescription) }
        syncNotes(until)
    }

    // MARK: notes

    /// Keeps the agents' list of key names current. Writes names only, never values,
    /// and leaves anything else on that line alone.
    private func syncNotes(_ until: UInt64) {
        guard let notesURL, let data = try? Data(contentsOf: PrivateFile.target(of: url)), let text = try? text(data) else { return }
        let names = text.keys().map(\.item.name)
        try? PrivateFile.update(notesURL, create: false, keepMode: true, until: until) { old in
            guard let old, let s = String(validating: old, as: UTF8.self) else { return nil }
            var lines = TextLine.split(s)
            guard let i = lines.firstIndex(where: { $0.text.hasPrefix(Self.notesHead) }) else { return nil }
            let new = Self.notesLine(lines[i].text, names)
            guard new != lines[i].text else { return nil }
            lines[i].text = new
            return Data(TextLine.join(lines).utf8)
        }
    }

    private static let notesHead = "- Available names:"
    /// Swaps the names in the list, also when they're joined by "and" or stand in brackets. A remark behind a name,
    /// like "(main)", stays with it. Everything after the list stays too.
    private static func notesLine(_ line: String, _ names: [String]) -> String {
        let rest = String(line.dropFirst(notesHead.count))
        // Names without ` ` around them must look like one, so "API keys are in the file" isn't taken for a name.
        let one = "(?:`[^`]+`|[A-Z][A-Z0-9]*_[A-Z0-9_]*(?![A-Za-z0-9_])|[A-Z][A-Z0-9]*(?=\\s*(?:,|$|\\.(?:\\s|$))|\\s+and\\s))", between = "\\s*\\((?!`)[^()`]*\\)(?=\\s*(?:,|and\\s|&))"
        // A remark at the very end belongs to the last name only when other names have one too.
        let remark = rest.range(of: between, options: .regularExpression) == nil ? "" : "(?:\(between)|\\s*\\((?!`)[^()`]*\\)(?=\\s*$))?"
        let join = "(?:\\s*,\\s*(?:and\\s+)?|\\s+and\\s+|\\s*&\\s*|\\s+)", item = "\(one)\(remark)", many = "\(item)(?:\(join)\(item))*"
        let list = rest.range(of: "\\A\\s*(?:none yet|\\(\(many)\\)|\\[\(many)\\]|\(many)(?:\\s*\\((?:`[^`]+`(?:,\\s*)?)+\\))?)", options: .regularExpression)
        let old = list.map { String(rest[$0]) } ?? "", tail = list.map { String(rest[$0.upperBound...]) } ?? rest
        let shown = names.map { n -> String in
            let r = old.range(of: "(?:`\(n)`|(?<![A-Za-z0-9_])\(n))\(remark)", options: .regularExpression).map { String(old[$0]) } ?? ""
            return "`\(n)`" + (r.firstIndex(of: "(").map { " " + r[$0...] } ?? "")
        }
        let gap = list == nil && !tail.isEmpty && tail.first != " " ? " " : ""
        return "\(notesHead) \(names.isEmpty ? "none yet" : shown.joined(separator: ", "))\(gap)\(tail)"
    }
}

/// A line and the exact ending it had, so files with Windows line endings stay that way.
struct TextLine {
    var text: String
    var end: String

    static func split(_ s: String) -> [TextLine] {
        // Works on bytes: Swift treats "\r\n" as a single character.
        var out: [TextLine] = [], line: [UInt8] = []
        func text(_ b: [UInt8]) -> String { String(decoding: b, as: UTF8.self) }
        for b in s.utf8 {
            guard b == 10 else { line.append(b); continue }
            let crlf = line.last == 13
            if crlf { line.removeLast() }
            out.append(TextLine(text: text(line), end: crlf ? "\r\n" : "\n")); line = []
        }
        if !line.isEmpty { out.append(TextLine(text: text(line), end: "")) }
        return out
    }
    static func join(_ lines: [TextLine]) -> String { lines.map { $0.text + $0.end }.joined() }
}

/// Writes files only the user can read: private from the moment they exist, then swapped in one step.
enum PrivateFile {
    static func write(_ data: Data, to url: URL) throws { try update(url) { _ in data } }

    /// Which version of a file was read.
    struct Stamp: Equatable {
        let inode: UInt64, size: Int64, seconds: Int, nanoseconds: Int
        init(_ s: stat) { inode = s.st_ino; size = s.st_size; seconds = s.st_mtimespec.tv_sec; nanoseconds = s.st_mtimespec.tv_nsec }
        static func of(_ path: String) throws -> Stamp? {
            var s = stat()
            if lstat(path, &s) == 0 {
                guard s.st_mode & S_IFMT == S_IFREG else { throw KeyFileError.unreadable }     // reading a pipe would never end
                return Stamp(s)
            }
            guard errno == ENOENT else { throw KeyFileError.unreadable }
            return nil
        }
    }

    /// nil when there is no file. Throws when there is one that can't be read.
    static func read(_ target: URL) throws -> (Data, Stamp)? {
        for _ in 0..<20 {
            guard let before = try Stamp.of(target.path) else { return nil }
            guard let d = try? Data(contentsOf: target) else { throw KeyFileError.unreadable }
            if try Stamp.of(target.path) == before { return (d, before) }
        }
        throw KeyFileError.busy
    }

    /// Reads a file, lets `change` make the new contents (nil means leave it), and swaps them in.
    /// KeyDecks take turns through a lock on the folder. If any other program saved meanwhile, it starts over
    /// with that program's version. Gives up at `until`, so the app never hangs.
    static func update(_ url: URL, create: Bool = true, keepMode: Bool = false, until deadline: UInt64 = deadline(), _ change: (Data?) throws -> Data?) throws {
        let fm = FileManager.default, target = target(of: url), dir = target.deletingLastPathComponent()
        if create, !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        let lock = open(dir.path, O_RDONLY | O_CLOEXEC)
        defer { if lock >= 0 { close(lock) } }     // closing lets go of the lock
        func late() -> Bool { DispatchTime.now().uptimeNanoseconds > deadline }
        var locked = lock >= 0
        while lock >= 0, flock(lock, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK || errno == EINTR else { locked = false; break }      // this disk has no locks
            if late() { throw KeyFileError.busy }
            usleep(.random(in: 500...4000))
        }
        if locked { removeLeftovers(dir) }
        while true {
            let old = try read(target)
            guard let new = try change(old?.0) else { return }
            if try swap(new, target, old?.1, keepMode: keepMode) { return }
            if late() { throw KeyFileError.busy }
            usleep(.random(in: 500...4000))
        }
    }

    /// Does something while no KeyDeck is saving in this folder. Not to be nested with `update` in the same folder.
    static func alone<T>(in dir: URL, until deadline: UInt64 = deadline(), _ work: () throws -> T) throws -> T {
        let lock = open(dir.path, O_RDONLY | O_CLOEXEC)
        defer { if lock >= 0 { close(lock) } }
        while lock >= 0, flock(lock, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK || errno == EINTR else { break }      // this disk has no locks
            if DispatchTime.now().uptimeNanoseconds > deadline { throw KeyFileError.busy }
            usleep(.random(in: 500...4000))
        }
        return try work()
    }

    /// Puts a file in place in one step, whatever was there. Only inside `alone` or `update`, as it doesn't look for other savers.
    static func replace(_ data: Data, at url: URL) throws {
        let tmp = url.deletingLastPathComponent().appendingPathComponent(prefix + UUID().uuidString)
        try fresh(data, at: tmp)
        guard rename(tmp.path, url.path) == 0 else { let e = errno; unlink(tmp.path); throw KeyFileError.writeFailed(String(cString: strerror(e))) }
    }
    /// A new private file, complete on the disk. Never writes over one.
    static func fresh(_ data: Data, at url: URL) throws {
        let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw KeyFileError.writeFailed(errno == EEXIST ? "there's already a file with that name." : "\(String(cString: strerror(errno))).") }
        let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do { try h.write(contentsOf: data); try h.synchronize(); try h.close() } catch { unlink(url.path); throw KeyFileError.writeFailed(error.localizedDescription) }
    }

    /// Waits until a file and its folder's list are really on the disk, not just on their way there.
    static func settle(_ url: URL) throws {
        for p in [url.path, url.deletingLastPathComponent().path] {
            let fd = open(p, O_RDONLY | O_CLOEXEC)
            guard fd >= 0 else { throw KeyFileError.unreadable }
            defer { close(fd) }
            guard fcntl(fd, F_FULLFSYNC) == 0 || fsync(fd) == 0 else { throw KeyFileError.writeFailed(String(cString: strerror(errno))) }
        }
    }

    static func deadline() -> UInt64 { DispatchTime.now().uptimeNanoseconds + 400_000_000 }

    /// Removes copies left by a KeyDeck that was killed while saving, if nobody is saving now.
    static func sweep(_ dir: URL) {
        guard !leftovers(dir).isEmpty else { return }
        let lock = open(dir.path, O_RDONLY | O_CLOEXEC)
        guard lock >= 0 else { return }
        defer { close(lock) }
        if flock(lock, LOCK_EX | LOCK_NB) == 0 { removeLeftovers(dir) }
    }

    /// Only files with KeyDeck's own naming, that are plain files of this user and older than a minute.
    private static func leftovers(_ dir: URL, olderThan age: Int = stale) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { n in
            guard n.hasPrefix(prefix), n.range(of: "\\A\\.keydeck-[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}\\z", options: .regularExpression) != nil else { return false }
            var s = stat()
            guard lstat(dir.appendingPathComponent(n).path, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_uid == getuid() else { return false }
            return max(s.st_mtimespec.tv_sec, s.st_ctimespec.tv_sec) < time(nil) - age
        }
    }
    /// `olderThan: -2` takes all of them, which is safe only inside `alone`.
    static func removeLeftovers(_ dir: URL, olderThan age: Int = stale) { for n in leftovers(dir, olderThan: age) { unlink(dir.appendingPathComponent(n).path) } }
    private static let prefix = ".keydeck-"
    nonisolated(unsafe) static var stale = 60      // seconds; tests change it

    /// False when the file is no longer the version that was read.
    private static func swap(_ data: Data, _ target: URL, _ read: Stamp?, keepMode: Bool) throws -> Bool {
        var mode: mode_t = 0o600, s = stat()
        if keepMode, stat(target.path, &s) == 0 { mode = s.st_mode & 0o777 }
        let tmp = target.deletingLastPathComponent().appendingPathComponent(prefix + UUID().uuidString)
        let fd = open(tmp.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw KeyFileError.writeFailed("the folder isn't writable.") }
        var done = false
        defer { if !done { unlink(tmp.path) } }
        let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try h.write(contentsOf: data)
        if mode != 0o600 { fchmod(fd, mode) }
        // Finder tags, the chosen app and the like move to the new version.
        let from = read == nil ? -1 : open(target.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        if from >= 0 { fcopyfile(from, fd, nil, copyfile_flags_t(COPYFILE_XATTR)); close(from) }
        try h.synchronize()
        try h.close()
        guard try Stamp.of(target.path) == read else { return false }
        if read == nil {        // must not replace a file that appeared just now
            if renamex_np(tmp.path, target.path, UInt32(RENAME_EXCL)) == 0 { done = true; return true }
            if errno == EEXIST { return false }
            guard errno == ENOTSUP || errno == EINVAL else { throw KeyFileError.writeFailed(String(cString: strerror(errno))) }
        }
        // Trade places instead of replacing, then look at what came out. If that isn't the version that
        // was read, another program saved a moment ago: give its version back and start over.
        let mine = try Stamp.of(tmp.path)
        func trade() -> Bool { renamex_np(tmp.path, target.path, UInt32(RENAME_SWAP)) == 0 }
        if trade() {
            if try Stamp.of(tmp.path) == read {
                usleep(1000)        // a program that opened the old version just before may still be adding to it
                if try Stamp.of(tmp.path) == read { return true }      // the old version is removed on the way out
            }
            if trade(), try Stamp.of(tmp.path) != mine { _ = trade() }
            return false
        }
        if errno == ENOENT { return false }
        guard errno == ENOTSUP || errno == EINVAL else { throw KeyFileError.writeFailed(String(cString: strerror(errno))) }
        guard rename(tmp.path, target.path) == 0 else { throw KeyFileError.writeFailed(String(cString: strerror(errno))) }
        done = true
        return true
    }

    /// Follows links, including one whose file doesn't exist yet, so a link is never replaced by a file.
    static func target(of url: URL) -> URL {
        var u = url
        for _ in 0..<16 {
            guard let to = try? FileManager.default.destinationOfSymbolicLink(atPath: u.path) else { break }
            u = URL(fileURLWithPath: to, relativeTo: u.deletingLastPathComponent()).absoluteURL
        }
        return u.resolvingSymlinksInPath()
    }
}
