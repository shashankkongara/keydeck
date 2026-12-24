import Foundation

struct Leak: Identifiable, Equatable, Sendable {
    let keyName: String
    let file: URL
    let line: Int
    let trackedByGit: Bool
    var id: String { "\(file.path):\(line):\(keyName)" }
}

struct ScanProgress: Equatable, Sendable { var filesChecked = 0; var folder = "" }
struct ScanReport: Equatable, Sendable {
    var leaks: [Leak] = []; var filesChecked = 0; var skipped = 0; var cancelled = false
    var gitUnchecked = false  // git couldn't say for some folders, so `trackedByGit` may be missing there
    var truncated = false     // stopped early because there were too many copies to list
}

/// Looks for exact copies of saved keys inside a folder. Never outputs a value.
struct LeakScanner {
    static let minLength = 12, maxFileSize = 5_000_000, maxLeaks = 500, maxPerFile = 20

    /// Big folders of other people's code or build output. Git's own files are left out too.
    private static let heavy: Set<String> = [
        ".git", ".hg", ".svn", "node_modules", ".build", "build", "DerivedData", "Library", "Pods", ".venv", "venv", "__pycache__",
        ".gradle", ".npm", ".cargo", ".rustup",
    ]
    private static let heavyEndings = [".app", ".photoslibrary", ".musiclibrary", ".tvlibrary", ".xcarchive"]

    static func scan(folder: URL, entries: [KeyEntry], ignoring: URL,
                     progress: @escaping @Sendable (ScanProgress) -> Void) async -> ScanReport {
        let stop = Flag()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                // A thread of its own: this blocks on the disk, which the async pool shouldn't.
                DispatchQueue.global(qos: .userInitiated).async {
                    done.resume(returning: run(folder, entries, ignoring, stop, progress))
                }
            }
        } onCancel: { stop.set() }
    }

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock(); private var on = false
        func set() { lock.withLock { on = true } }
        var isSet: Bool { lock.withLock { on } }
    }

    private struct Hit { let name: String, path: String, line: Int }

    private static func run(_ folder: URL, _ entries: [KeyEntry], _ ignoring: URL, _ stop: Flag,
                            _ progress: @Sendable (ScanProgress) -> Void) -> ScanReport {
        var report = ScanReport()
        let keys = entries.filter { $0.value.count >= minLength }.map { (name: $0.name, bytes: Array($0.value.utf8)) }
        guard !keys.isEmpty, let root = realPath(folder.path), !stop.isSet else { report.cancelled = stop.isSet; return report }
        // Results use the path the user chose, even when it goes through a link.
        func shown(_ path: String) -> String { root == "/" ? path : folder.path + path.dropFirst(root.count) }
        var own = stat()
        let ownPath = realPath(ignoring.path), hasOwn = stat(ignoring.path, &own) == 0

        guard let rootArg = strdup(root) else { return report }
        defer { free(rootArg) }
        var argv: [UnsafeMutablePointer<CChar>?] = [rootArg, nil]
        guard let tree = fts_open(&argv, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { report.skipped = 1; return report }
        defer { fts_close(tree) }
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: maxFileSize + 1, alignment: 16)
        defer { buffer.deallocate() }

        var hits: [Hit] = [], folderNow = root, last = DispatchTime.now().uptimeNanoseconds
        progress(ScanProgress(filesChecked: 0, folder: folder.path))
        while !stop.isSet, let item = fts_read(tree) {
            let kind = Int32(item.pointee.fts_info)
            // Files that live only in iCloud would have to be downloaded first.
            let away = item.pointee.fts_statp.map { $0.pointee.st_flags & UInt32(SF_DATALESS) != 0 } ?? false
            if kind == FTS_D {
                let path = String(cString: item.pointee.fts_path), name = (path as NSString).lastPathComponent
                if item.pointee.fts_level > 0, away || heavy.contains(name) || heavyEndings.contains(where: name.hasSuffix) {
                    fts_set(tree, item, FTS_SKIP)
                } else { folderNow = path }
            } else if kind == FTS_DNR || kind == FTS_ERR || kind == FTS_NS {
                report.skipped += 1
            } else if kind == FTS_F, let info = item.pointee.fts_statp?.pointee {
                let mine = hasOwn && info.st_ino == own.st_ino && info.st_dev == own.st_dev
                if mine, info.st_nlink == 1 || String(cString: item.pointee.fts_path) == ownPath { continue }
                if away || info.st_size > maxFileSize { report.skipped += 1; continue }
                guard let n = read(item.pointee.fts_path, into: buffer), memchr(buffer, 0, min(n, 8192)) == nil else { report.skipped += 1; continue }
                report.filesChecked += 1
                for key in keys where n >= key.bytes.count {
                    for line in lines(of: key.bytes, in: buffer, count: n) {
                        hits.append(Hit(name: key.name, path: String(cString: item.pointee.fts_path), line: line))
                    }
                }
                if hits.count >= maxLeaks { hits.removeLast(hits.count - maxLeaks); report.truncated = true; break }
            }
            let now = DispatchTime.now().uptimeNanoseconds
            if now - last > 100_000_000 { last = now; progress(ScanProgress(filesChecked: report.filesChecked, folder: shown(folderNow))) }
        }
        report.cancelled = stop.isSet
        progress(ScanProgress(filesChecked: report.filesChecked, folder: shown(folderNow)))
        let (tracked, unsure) = report.cancelled ? ([], false) : Git.tracked(Set(hits.map(\.path)), stop: { stop.isSet })
        report.gitUnchecked = unsure
        report.leaks = hits.map { Leak(keyName: $0.name, file: URL(fileURLWithPath: shown($0.path)), line: $0.line, trackedByGit: tracked.contains($0.path)) }
        report.cancelled = stop.isSet
        return report
    }

    private static func realPath(_ p: String) -> String? {
        guard let r = realpath(p, nil) else { return nil }
        defer { free(r) }
        return String(cString: r)
    }

    /// nil when the file can't be read or has grown past the limit.
    private static func read(_ path: UnsafePointer<CChar>, into buffer: UnsafeMutableRawPointer) -> Int? {
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var n = 0
        while n <= maxFileSize {
            let got = Darwin.read(fd, buffer + n, maxFileSize + 1 - n)
            if got == 0 { return n }
            if got < 0 { if errno == EINTR { continue }; return nil }
            n += got
        }
        return nil
    }

    /// The numbers of the lines holding the key, each once.
    private static func lines(of key: [UInt8], in buffer: UnsafeMutableRawPointer, count: Int) -> [Int] {
        var out: [Int] = [], from = 0, line = 1, counted = 0
        while out.count < maxPerFile, count - from >= key.count, let at = memmem(buffer + from, count - from, key, key.count) {
            let offset = buffer.distance(to: UnsafeMutableRawPointer(mutating: at))
            while counted < offset, let nl = memchr(buffer + counted, 10, offset - counted) { line += 1; counted = buffer.distance(to: nl) + 1 }
            counted = max(counted, offset)
            if out.last != line { out.append(line) }
            // Go on from the next line.
            guard let nl = memchr(buffer + offset, 10, count - offset) else { break }
            from = buffer.distance(to: nl) + 1
        }
        return out
    }
}

/// Asks git which files a repository tracks. The repository may be untrusted, so nothing in its settings can run.
private enum Git {
    /// For everything together, so many slow or broken repositories can't hold up a scan.
    static let limit = 8.0

    static func tracked(_ files: Set<String>, stop: @escaping () -> Bool) -> (Set<String>, unsure: Bool) {
        var roots: [String: [String]] = [:]
        for f in files { if let r = root(of: f) { roots[r, default: []].append(f) } }
        guard !roots.isEmpty else { return ([], false) }
        guard installed else { return ([], true) }
        var out: Set<String> = [], unsure = false
        let end = DispatchTime.now() + limit
        for (root, inside) in roots.sorted(by: { $0.key < $1.key }) where !stop() {
            // One hanging repository gets a share, so the ones after it still have a chance.
            guard DispatchTime.now() < end, let list = list(root, until: min(end, .now() + limit / 4), stop) else { unsure = true; continue }
            let base = root == "/" ? "/" : root + "/"
            for f in inside where list.contains(String(f.dropFirst(base.count))) { out.insert(f) }
        }
        return (out, unsure && !stop())
    }

    private static func root(of file: String) -> String? {
        var dir = (file as NSString).deletingLastPathComponent
        while true {
            if access((dir as NSString).appendingPathComponent(".git"), F_OK) == 0 { return dir }
            if dir == "/" || dir.isEmpty { return nil }
            dir = (dir as NSString).deletingLastPathComponent
        }
    }

    /// Without the developer tools, running git would pop up an installer.
    private static let installed: Bool = run("/usr/bin/xcode-select", ["-p"], in: "/", until: .now() + 2, stop: { false }) != nil

    private static func list(_ root: String, until: DispatchTime, _ stop: @escaping () -> Bool) -> Set<String>? {
        run("/usr/bin/git", ["--no-pager", "--no-optional-locks", "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null",
                             "-c", "safe.bareRepository=explicit", "-c", "protocol.allow=never", "ls-files", "-z", "--cached"], in: root, until: until, stop: stop)
            .map { Set($0.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }) }
    }

    private static func run(_ tool: String, _ arguments: [String], in dir: String, until deadline: DispatchTime, stop: @escaping () -> Bool) -> Data? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: tool); p.arguments = arguments
        p.currentDirectoryURL = URL(fileURLWithPath: dir)
        // A clean environment: no inherited GIT_ settings, no user or system git settings.
        p.environment = ["PATH": "/usr/bin:/bin", "HOME": "/var/empty", "LC_ALL": "C", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
                         "GIT_OPTIONAL_LOCKS": "0", "GIT_NO_LAZY_FETCH": "1", "GIT_TERMINAL_PROMPT": "0", "GIT_PAGER": "cat"]
        p.standardInput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; p.standardOutput = out
        guard (try? p.run()) != nil else { return nil }
        let limit = DispatchSource.makeTimerSource(queue: .global())
        limit.setEventHandler { if stop() || DispatchTime.now() > deadline, p.isRunning { kill(p.processIdentifier, SIGKILL) } }
        limit.schedule(deadline: .now() + 0.05, repeating: 0.05); limit.resume()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit(); limit.cancel()
        return p.terminationReason == .exit && p.terminationStatus == 0 ? data : nil
    }
}
