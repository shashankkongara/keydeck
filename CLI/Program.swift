import Foundation

/// What will really run, worked out before asking: the program, and for a script the program that reads it, found the way
/// macOS finds it. keydeck then starts exactly these files, so nothing is looked up again after the person approved.
struct Program: Equatable {
    struct Problem: Error { let notFound: Bool, why: String }
    /// Which version of a file this is.
    struct Stamp: Equatable {
        let path: String
        private let parts: [Int64]
        init?(_ path: String) {
            var s = stat()
            guard stat(path, &s) == 0 else { return nil }
            self.path = path
            parts = [Int64(s.st_dev), Int64(bitPattern: s.st_ino), s.st_size, Int64(s.st_mtimespec.tv_sec), Int64(s.st_mtimespec.tv_nsec), Int64(s.st_ctimespec.tv_sec), Int64(s.st_ctimespec.tv_nsec)]
        }
    }

    let named: String               // the file the command names
    private(set) var path: String   // the file to start
    private(set) var arguments: [String]
    private(set) var stamps: [Stamp] = []
    private(set) var readBy: [String] = []      // what the prompt should mention: programs from unusual places, or a first line too odd to follow

    init(_ command: [String]) throws {
        named = try Self.find(command[0], or: "\(Self.shown(command[0])) wasn't found.")
        path = named; arguments = command
        try stamp(named)
        // A script can be read by a program that is a script itself, as with pyenv.
        for _ in 0..<4 {
            guard let line = Self.firstLine(path) else { return }
            guard let line, let first = line.first else { oddly(path); return }
            var words = line, name = first
            let script = path
            if first == "/usr/bin/env" {
                try stamp(first)
                words.removeFirst()
                if words.first == "-S" { words.removeFirst() } else if let w = words.first, w.hasPrefix("-S") { words[0] = String(w.dropFirst(2)) }
                // Options, settings and quotes change what env does. It runs as written then, and the prompt shows the line.
                guard let tool = words.first, !tool.hasPrefix("-"), !words.contains(where: { $0.contains(where: "'\"\\$".contains) }), !tool.contains("=") else { oddly(script); return }
                name = tool
            }
            let reader = try Self.find(name, or: "\(Self.shown(script)) needs \(Self.shown(name)), which wasn't found.")
            path = reader; arguments = [name] + words.dropFirst() + [script] + arguments.dropFirst()
            try stamp(reader)
            if !Self.standard(reader) { readBy.append(reader) }
        }
        throw Problem(notFound: false, why: "\(Self.shown(named)) is started by too many scripts in a row.")
    }

    private mutating func oddly(_ script: String) { if let l = Self.rawLine(script) { readBy.append(l) } }
    private mutating func stamp(_ p: String) throws {
        guard let s = Stamp(p) else { throw Problem(notFound: true, why: "\(Self.shown(p)) wasn't found.") }
        stamps.append(s)
    }
    static func shown(_ s: String) -> String { PromptText.short(PromptText.clean(s), 80) }

    /// Only places that macOS itself keeps others from writing to.
    private static func standard(_ p: String) -> Bool { ["/bin/", "/sbin/", "/usr/bin/", "/usr/sbin/", "/usr/libexec/", "/System/"].contains(where: p.hasPrefix) && !p.contains("/../") }

    /// The same search the shell and env do.
    private static func find(_ name: String, or missing: String) throws -> String {
        func runs(_ p: String) -> Bool { var s = stat(); return stat(p, &s) == 0 && s.st_mode & S_IFMT == S_IFREG && access(p, X_OK) == 0 }
        if name.contains("/") {
            guard access(name, F_OK) == 0 else { throw Problem(notFound: true, why: missing) }
            guard runs(name) else { throw Problem(notFound: false, why: "\(shown(name)) isn't a program that can be run.") }
            return name
        }
        let path = getenv("PATH").map { String(cString: $0) } ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        for d in path.split(separator: ":", omittingEmptySubsequences: false) {
            let p = d.isEmpty ? "./\(name)" : "\(d)/\(name)"
            if runs(p) { return p }
        }
        throw Problem(notFound: true, why: missing)
    }

    private static func start(_ p: String) -> [UInt8]? {
        let fd = open(p, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var b = [UInt8](repeating: 0, count: 512)
        let n = read(fd, &b, b.count)
        return n >= 2 && b[0] == 35 && b[1] == 33 ? Array(b[2..<n]) : nil      // #!
    }
    /// As macOS reads it: up to the line break or a "#", split at blanks. Nil when it isn't a script; a nil inside when the line is too long.
    private static func firstLine(_ p: String) -> [String]?? {
        guard let b = start(p) else { return .none }
        guard let end = b.firstIndex(where: { $0 == 10 || $0 == 35 }) else { return .some(nil) }
        return .some(b[..<end].split(whereSeparator: { $0 == 32 || $0 == 9 }).map { String(decoding: $0, as: UTF8.self) })
    }
    private static func rawLine(_ p: String) -> String? { start(p).map { "#!" + String(decoding: $0.prefix { $0 != 10 }, as: UTF8.self) } }
}
