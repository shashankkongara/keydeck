import AppKit

/// Puts `keydeck` where Terminal looks for commands, as a link to the copy inside the app.
struct CommandLink {
    enum State: Equatable { case notIncluded, absent, linked, moved, taken }
    var app = Bundle.main.bundleURL
    var home = RealPaths.home

    var tool: URL { app.appendingPathComponent("Contents/Helpers/keydeck") }
    var link: URL { home.appendingPathComponent(".local/bin/keydeck") }

    var state: State {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: tool.path) else { return .notIncluded }
        guard let kind = try? fm.attributesOfItem(atPath: link.path)[.type] as? FileAttributeType else { return .absent }     // looks at the link itself
        guard kind == .typeSymbolicLink, let to = try? fm.destinationOfSymbolicLink(atPath: link.path) else { return .taken }
        if to == tool.path { return .linked }
        return to.hasSuffix("/KeyDeck.app/Contents/Helpers/keydeck") ? .moved : .taken       // ours, from before the app was moved
    }

    /// Returns what went wrong, or nil. Never replaces anything but an old link of KeyDeck's own.
    func make() -> String? {
        let fm = FileManager.default
        switch state {
        case .linked: return nil
        case .notIncluded: return "This copy of KeyDeck doesn't include the command."
        case .taken: return "Something else named keydeck is already in ~/.local/bin, so nothing was changed."
        case .absent, .moved: break
        }
        do {
            try fm.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
            if state == .moved { try fm.removeItem(at: link) }
            try fm.createSymbolicLink(at: link, withDestinationURL: tool)       // fails if anything has appeared there meanwhile
            return nil
        } catch { return "The command couldn't be added: \(error.localizedDescription)" }
    }

    static let pathLine = "export PATH=\"$HOME/.local/bin:$PATH\""
    static let example = "keydeck run --keys OPENAI_API_KEY -- python3 main.py"
    static let instructions = """
    # API keys

    - Get my keys only through KeyDeck. To run something that needs one, start it with `keydeck run`:
      `keydeck run --keys OPENAI_API_KEY -- python3 main.py`
    - It sets the keys as environment variables for that one command. Name only the keys it needs, separated by commas. Without `--keys` it asks for all of them.
    - I approve each run with Touch ID. If it exits with 110 (refused), 111 (nobody answered) or 112 (nobody can be asked), stop and tell me. Don't look for another way to get the key.
    - 117 means it asked me too often. Don't retry. Wait, and check with me first.
    - It leaves out settings that could send a key elsewhere or load other code, such as `HTTPS_PROXY` and `OPENAI_BASE_URL`, and lists what it left out. Some build settings are among them, such as `CC`, `RUSTFLAGS` and private package indexes. If the command really needs one, tell me why before you add `--keep-env NAME`.
    - Run it without a terminal of its own (no pseudo-terminal). Then most keys that show up in the output are replaced with `[NAME hidden]`. It can miss some, so never print them on purpose.
    - `keydeck list` shows the names of my keys, never the keys.
    - Never ask me to paste a key, and never print, save or commit one.
    """
}
