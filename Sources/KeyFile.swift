import Foundation

struct KeyEntry: Identifiable, Equatable {
    let name: String
    let value: String
    var id: String { name }
}

enum KeyFileError: LocalizedError {
    case badName, emptyValue, badValue, unreadable, writeFailed(String)
    var errorDescription: String? {
        switch self {
        case .badName: return "Names can use letters, numbers and underscores, and can't start with a number."
        case .emptyValue: return "Paste a key first."
        case .badValue: return "That key contains a quote or a line break. Copy it again and make sure you only got the key."
        case .unreadable: return "The keys file couldn't be read, so nothing was changed."
        case .writeFailed(let why): return "The keys file couldn't be saved: \(why)"
        }
    }
}

/// Reads and edits a NAME='value' file. Every edit re-reads the file first and
/// leaves comments, blank lines and unknown lines exactly as they were.
struct KeyFile {
    let url: URL
    let notesURL: URL?   // agent instructions holding an "- Available names:" line

    static func parse(_ line: String) -> KeyEntry? {
        var s = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { return nil }
        if s.hasPrefix("export ") { s = String(s.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
        guard let eq = s.firstIndex(of: "=") else { return nil }
        let name = String(s[..<eq]).trimmingCharacters(in: .whitespaces)
        guard validName(name) else { return nil }
        var v = String(s[s.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
        if let q = v.first, q == "'" || q == "\"" {
            let rest = v.dropFirst()
            if let end = rest.firstIndex(of: q) { v = String(rest[..<end]) }
        } else if let hash = v.range(of: " #") {
            v = String(v[..<hash.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        return KeyEntry(name: name, value: v)
    }

    static func validName(_ n: String) -> Bool {
        n.range(of: "^[A-Za-z_][A-Za-z0-9_]*$", options: .regularExpression) != nil
    }

    private func readText() throws -> String {
        guard FileManager.default.fileExists(atPath: url.path) else { return "" }
        guard let d = try? Data(contentsOf: url), let s = String(data: d, encoding: .utf8) else { throw KeyFileError.unreadable }
        return s.replacingOccurrences(of: "\r\n", with: "\n")
    }

    /// Later lines win, matching how env loaders read duplicates.
    func load() throws -> [KeyEntry] {
        var out: [KeyEntry] = []
        for line in try readText().components(separatedBy: "\n") {
            guard let e = Self.parse(line) else { continue }
            if let i = out.firstIndex(where: { $0.name == e.name }) { out[i] = e } else { out.append(e) }
        }
        return out
    }

    func set(name: String, value raw: String) throws {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.validName(name) else { throw KeyFileError.badName }
        guard !value.isEmpty else { throw KeyFileError.emptyValue }
        guard value.rangeOfCharacter(from: CharacterSet.newlines.union(CharacterSet(charactersIn: "'\0"))) == nil else { throw KeyFileError.badValue }
        var lines = try readText().components(separatedBy: "\n")
        let new = "\(name)='\(value)'"
        if let i = lines.lastIndex(where: { Self.parse($0)?.name == name }) {
            lines[i] = new
        } else {
            while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
            lines += [new, ""]
        }
        try write(lines)
    }

    func delete(name: String) throws {
        var lines = try readText().components(separatedBy: "\n")
        lines.removeAll { Self.parse($0)?.name == name }
        try write(lines)
    }

    private func write(_ lines: [String]) throws {
        let fm = FileManager.default
        let target = url.resolvingSymlinksInPath()
        let dir = target.deletingLastPathComponent()
        do {
            if !fm.fileExists(atPath: dir.path) {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            }
            let opener = Self.xattr(target, "com.apple.LaunchServices.OpenWith")
            // Private from the moment it exists, then swapped in one step.
            let tmp = dir.appendingPathComponent(".keydeck-\(UUID().uuidString)")
            guard fm.createFile(atPath: tmp.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
                throw KeyFileError.writeFailed("the folder isn't writable.")
            }
            do {
                let h = try FileHandle(forWritingTo: tmp)
                try h.write(contentsOf: Data(lines.joined(separator: "\n").utf8))
                try h.synchronize()
                try h.close()
                guard rename(tmp.path, target.path) == 0 else { throw KeyFileError.writeFailed(String(cString: strerror(errno))) }
            } catch { try? fm.removeItem(at: tmp); throw error }
            if let opener { _ = opener.withUnsafeBytes { setxattr(target.path, "com.apple.LaunchServices.OpenWith", $0.baseAddress, opener.count, 0, 0) } }
        } catch let e as KeyFileError { throw e } catch { throw KeyFileError.writeFailed(error.localizedDescription) }
        syncNotes()
    }

    private static func xattr(_ u: URL, _ key: String) -> Data? {
        let n = getxattr(u.path, key, nil, 0, 0, 0)
        guard n > 0 else { return nil }
        var d = Data(count: n)
        let r = d.withUnsafeMutableBytes { getxattr(u.path, key, $0.baseAddress, n, 0, 0) }
        return r == n ? d : nil
    }

    /// Keeps the agents' list of key names current. Writes names only, never values.
    private func syncNotes() {
        guard let notesURL, let names = try? load().map(\.name),
              let text = try? String(contentsOf: notesURL, encoding: .utf8) else { return }
        var lines = text.components(separatedBy: "\n")
        guard let i = lines.firstIndex(where: { $0.hasPrefix("- Available names:") }) else { return }
        let list = names.isEmpty ? "none yet" : names.map { "`\($0)`" }.joined(separator: ", ")
        let new = "- Available names: \(list)"
        guard lines[i] != new else { return }
        lines[i] = new
        try? lines.joined(separator: "\n").write(to: notesURL.resolvingSymlinksInPath(), atomically: true, encoding: .utf8)
    }
}
