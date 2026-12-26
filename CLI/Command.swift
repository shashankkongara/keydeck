import Foundation

/// What the command works with. main.swift has the real ones; tests bring their own.
struct World {
    let vault: URL, plain: KeyFile, memory: VaultMemory, chip: ChipKeys
    let ask: (String, PromptStop) throws -> Void        // for the plain file, which has no chip key
    let isHere: () -> Bool
    let prompts: PromptLog
    var patience = 60.0
    var notice: (String) -> () -> Void = { _ in {} }    // shows the question where the prompt may be hidden, until the answer is called
}

/// KeyDeck's own exit codes, chosen away from the ones programs often use. The command's own code is passed on as it is.
enum Exit: Int32 {
    case usage = 64, refused = 110, timedOut = 111, nobody = 112, unknownKey = 113, vault = 114, noKeys = 115, failed = 116, paused = 117, cantRun = 126, notFound = 127
}

struct Command {
    let world: World
    static let help = """
    keydeck runs a command with keys from KeyDeck, after you approve it with Touch ID.

      keydeck run [--keys A,B] [--keep-env NAME] [--] command args…
                       run a command with those keys in its environment
      keydeck list     list the names of your keys
      keydeck help

    Without --keys the command gets all of your keys, so name the ones it needs.
    Settings that can make a command run other code or send requests elsewhere, such as
    PYTHONPATH, NODE_OPTIONS, HTTPS_PROXY and OPENAI_BASE_URL, are left out. --keep-env keeps one.
    Keys are hidden in the command's output, unless it goes straight to a terminal.
    There is no command that prints a key. To see one, open KeyDeck.

    Exit codes: 110 refused, 111 nobody answered, 112 nobody can be asked (locked screen or
    remote login), 113 no key with that name, 114 the vault can't be used, 115 no keys yet,
    116 KeyDeck couldn't do it, 117 asked too often, so wait 30 seconds, 126 not a program, 127 command not found, 64 wrong usage.
    Any other code is the command's own.

    """

    func run(_ args: [String]) -> Never {
        switch args.first {
        case nil, "help", "--help", "-h": print(Self.help, terminator: ""); exit(0)
        case "list":
            guard args.count == 1 else { fail(.usage, "keydeck list takes nothing else.") }
            let names = found().names
            for n in names { print(n) }
            exit(0)
        case "run": start(Array(args.dropFirst()))
        default: fail(.usage, "There's no “\(PromptText.short(PromptText.clean(args[0]), 40))” command. Try: keydeck help")
        }
    }

    private func fail(_ code: Exit, _ why: String) -> Never { note(why); exit(code.rawValue) }
    private func note(_ s: String) { FileHandle.standardError.write(Data("keydeck: \(s)\n".utf8)) }
    private func fail(_ e: Error) -> Never {
        guard let v = e as? VaultError else { fail(.failed, e.localizedDescription) }
        switch v.kind {
        case .cancelled: fail(.refused, "Not approved, so the command wasn't run.")
        case .timedOut: fail(.timedOut, v == .timedOut ? "Nobody answered the Touch ID prompt, so the command wasn't run." : "\(v.message) The command wasn't run.")
        case .paused: fail(.paused, v.message)
        case .nobody: fail(.nobody, "Touch ID isn't possible right now, because the screen is locked or this is a remote login. The command wasn't run.")
        case .other: fail(.failed, v.message)
        default: fail(.vault, v.message)
        }
    }

    // MARK: finding the keys

    private enum Source { case vault(VaultFile), plain }

    /// Names only. The vault isn't open yet, so they're checked again once it is.
    private func found() -> (source: Source, names: [String]) {
        do {
            if let (d, _) = try PrivateFile.read(PrivateFile.target(of: world.vault)) {
                let f = try VaultFile(d)
                guard !world.memory.isEmpty else { fail(.vault, "KeyDeck hasn't opened this vault on this Mac yet. Open KeyDeck once, then try again.") }
                try f.checkChipPart(world.chip, noted: world.memory.check(f.header) ?? [])
                return (.vault(f), f.header.names.filter(KeyFile.validName))
            }
            guard world.memory.isEmpty else { throw VaultError.missing }
            let c = try world.plain.contents()
            return (.plain, c.entries.map(\.name) + c.locked.filter { !$0.shown }.map(\.name))
        } catch { fail(error) }
    }

    /// Asks the person, then reads the values. One keydeck at a time.
    private func unlock(_ source: Source, _ reason: String) throws -> [KeyEntry] {
        guard world.isHere() else { throw VaultError.nobody }
        return try world.prompts.turn(wait: world.patience) {
            guard world.isHere() else { throw VaultError.nobody }
            let stop = PromptStop(), done = DispatchSemaphore(value: 0), w = world
            let hideNotice = world.notice(reason)
            defer { hideNotice() }
            nonisolated(unsafe) var result: Result<[KeyEntry], Error> = .failure(VaultError.timedOut)
            DispatchQueue.global(qos: .userInitiated).async {
                result = Result {
                    guard case .vault(let f) = source else {
                        try w.ask(reason, stop)
                        guard w.memory.isEmpty else { throw VaultError.changed }
                        return try w.plain.contents().entries
                    }
                    let (session, text) = try f.open(w.chip, noted: w.memory.check(f.header) ?? [], reason: reason, stop: stop)
                    defer { session.close() }
                    switch try w.memory.check(f.header, session) {
                    case .never: throw VaultError.swapped
                    case .older, .olderCode: self.note("This is an older copy of your vault than KeyDeck last used, so a key may be out of date.")
                    case .yes: break
                    }
                    return try KeyFile.text(text).keys().compactMap { k in k.item.value.map { KeyEntry(name: k.item.name, value: $0) } }
                }
                done.signal()
            }
            // The chip has a limit of its own, which also tells a missing answer from a chip that hangs.
            guard done.wait(timeout: .now() + w.patience + (w.memory.isEmpty ? 0 : 10)) == .success else { stop.stop(); throw VaultError.timedOut }
            return try result.get()
        }
    }

    // MARK: run

    private func start(_ args: [String]) -> Never {
        var rest = args[...], wanted: [String]?, keep = Set<String>()
        while let a = rest.first, a.hasPrefix("-") {
            rest.removeFirst()
            if a == "--" { break }
            if a == "--keep-env" || a.hasPrefix("--keep-env=") {
                guard let n = a == "--keep-env" ? rest.popFirst() : String(a.dropFirst(11)), KeyFile.validName(n) else { fail(.usage, "--keep-env needs the name of one setting, such as --keep-env PYTHONPATH") }
                keep.insert(n); continue
            }
            var list: String?
            if a == "--keys" { list = rest.popFirst() } else if a.hasPrefix("--keys=") { list = String(a.dropFirst(7)) } else { fail(.usage, "There's no \(PromptText.short(PromptText.clean(a), 40)) option. Try: keydeck help") }
            guard wanted == nil else { fail(.usage, "Use --keys once, with commas between the names.") }
            var seen = Set<String>()
            let names = (list ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && seen.insert($0).inserted }
            guard !names.isEmpty else { fail(.usage, "--keys needs at least one name, such as --keys OPENAI_API_KEY") }
            wanted = names
        }
        let command = Array(rest)
        guard command.first?.isEmpty == false else { fail(.usage, "Add the command to run, such as: keydeck run --keys OPENAI_API_KEY -- python3 main.py") }
        let program: Program
        do { program = try Program(command) } catch let p as Program.Problem { fail(p.notFound ? .notFound : .cantRun, p.why) } catch { fail(error) }

        let (source, names) = found()
        func check(_ have: [String]) {
            let gone = (wanted ?? []).filter { !have.contains($0) }
            // A mistyped name could be a pasted key, so only something that looks like a name is repeated.
            if !gone.isEmpty { fail(.unknownKey, gone.allSatisfy { $0.range(of: "\\A[A-Z][A-Z0-9_]{0,59}\\z", options: .regularExpression) != nil } ? "KeyDeck has no key called \(gone.joined(separator: ", ")). Try: keydeck list" : "One of those isn't the name of a key. Try: keydeck list") }
        }
        check(names)
        guard !names.isEmpty else { fail(.noKeys, "There are no keys yet. Add one in KeyDeck.") }
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        let folder = getcwd(nil, 0).map { p in defer { free(p) }; return String(cString: p) } ?? "a folder that's gone"
        let around = Surroundings.sort(keep: keep, home: home)
        let reason = PromptText.reason(keys: wanted ?? names, all: wanted == nil, kept: around.kept, readBy: program.readBy, folder: folder, home: home, command: command, program: program.named)

        let all: [KeyEntry]
        do { all = try unlock(source, reason) } catch { fail(error) }
        guard (try? Program(command)) == program else { fail(.failed, "The program, or the one that reads it, changed while the prompt was open, so it wasn't run. If that was you, try again.") }
        func list(_ n: [String]) -> String { n.prefix(20).map { PromptText.short(PromptText.clean($0), 60) }.joined(separator: ", ") + (n.count > 20 ? " and \(n.count - 20) more" : "") }
        let left = around.out.isEmpty ? "" : "Left out of the command's environment: \(list(around.out)). Use --keep-env NAME if it needs one."
        let odd = around.odd.isEmpty ? "" : "Unusual, but passed on: \(list(around.odd))."
        if !left.isEmpty || !odd.isEmpty { note([left, odd].filter { !$0.isEmpty }.joined(separator: " ")) }
        let keys = wanted.map { w in all.filter { w.contains($0.name) } } ?? all
        for n in wanted ?? names where !keys.contains(where: { $0.name == n }) {
            if wanted != nil { fail(.unknownKey, "\(n) is in KeyDeck, but its line can't be read for certain. Fix it in KeyDeck first.") }
            note("\(PromptText.short(n, 60)) was left out, because its line can't be read for certain.")
        }
        launch(program, keys, without: Set(around.out), home: home)
    }

    private func environment(_ keys: [KeyEntry], without: Set<String>, home: String) -> [UnsafeMutablePointer<CChar>?] {
        let new = without.union(keys.map(\.name))
        var out: [UnsafeMutablePointer<CChar>?] = [], p = environ
        while let e = p.pointee {
            p += 1
            let n = strchr(e, 61).map { UnsafePointer($0) - UnsafePointer(e) } ?? Int(strlen(e))
            if !new.contains(String(decoding: UnsafeRawBufferPointer(start: e, count: n), as: UTF8.self)) { out.append(strdup(e)) }
        }
        if without.contains("HOME"), !keys.contains(where: { $0.name == "HOME" }) { out.append(strdup("HOME=\(home)")) }
        return out + keys.map { strdup("\($0.name)=\($0.value)") } + [nil]
    }

    private func launch(_ what: Program, _ keys: [KeyEntry], without: Set<String>, home: String) -> Never {
        let program = what.path, env = environment(keys, without: without, home: home), argv = what.arguments.map { strdup($0) } + [nil]
        // A script without a first line saying what runs it goes to the shell, as everywhere else.
        let shell: [UnsafeMutablePointer<CChar>?] = [strdup("/bin/sh"), strdup(program)] + argv.dropFirst()
        func why(_ e: Int32) -> Never { fail(e == ENOENT ? .notFound : .cantRun, "\(PromptText.short(PromptText.clean(program), 80)) couldn't be started: \(String(cString: strerror(e))).") }

        let hide = [STDOUT_FILENO, STDERR_FILENO].filter { isatty($0) == 0 }
        if hide.isEmpty {
            execve(program, argv, env)
            if errno == ENOEXEC { execve("/bin/sh", shell, env) }
            why(errno)
        }

        let short = keys.filter { $0.value.utf8.count < Needles.shortest }.map(\.name)
        if !short.isEmpty { note("\(short.joined(separator: ", ")) is too short to hide in the output.") }
        guard let needles = Needles(keys.map { ($0.name, $0.value) }) else { fail(.failed, "These keys are too long to hide in the output. Name fewer of them with --keys.") }

        var actions: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions); posix_spawnattr_init(&attributes)
        var pumps: [(read: Int32, to: Int32)] = [], ends: [Int32] = []
        for fd in hide {
            var p: [Int32] = [0, 0]
            guard pipe(&p) == 0 else { fail(.failed, "The command's output couldn't be connected.") }
            // Above 9, so a closed stdin or stdout of our own can't end up in the way.
            let r = fcntl(p[0], F_DUPFD_CLOEXEC, 10), w = fcntl(p[1], F_DUPFD_CLOEXEC, 10); close(p[0]); close(p[1])
            guard r >= 0, w >= 0 else { fail(.failed, "The command's output couldn't be connected.") }
            posix_spawn_file_actions_adddup2(&actions, w, fd)
            pumps.append((r, fd)); ends.append(w)
        }

        // Signals that were ignored stay ignored, for us and for the command.
        let passOn = [SIGINT, SIGTERM, SIGHUP, SIGQUIT, SIGUSR1, SIGUSR2, SIGALRM].filter { var a = sigaction(); sigaction($0, nil, &a); return a.__sigaction_u.__sa_handler.map { unsafeBitCast($0, to: Int.self) } != 1 }
        var all = sigset_t(), before = sigset_t(), fresh = sigset_t()
        sigemptyset(&all); sigemptyset(&fresh)
        for s in passOn { sigaddset(&all, s); sigaddset(&fresh, s) }
        var pipeWas = sigaction(); sigaction(SIGPIPE, nil, &pipeWas)
        if pipeWas.__sigaction_u.__sa_handler.map({ unsafeBitCast($0, to: Int.self) }) != 1 { sigaddset(&fresh, SIGPIPE) }
        pthread_sigmask(SIG_BLOCK, &all, &before)
        signal(SIGPIPE, SIG_IGN)
        Relay.install(passOn)
        posix_spawnattr_setsigdefault(&attributes, &fresh); posix_spawnattr_setsigmask(&attributes, &before)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_START_SUSPENDED))
        let tell = Watcher.start()
        if tell < 0 { note("If keydeck is forced to quit, the command may keep running.") }

        var pid: pid_t = 0, e = posix_spawn(&pid, program, &actions, &attributes, argv, env)
        if e == ENOEXEC { e = posix_spawn(&pid, "/bin/sh", &actions, &attributes, shell, env) }
        guard e == 0 else { why(e) }
        for p in env { if let p { memset(p, 0, strlen(p)) } }       // the command has its own copy now
        ends.forEach { close($0) }
        // It only starts once the watcher knows about it.
        if tell >= 0 { _ = write(tell, &pid, 4) }
        Relay.child.pointee = pid
        kill(pid, SIGCONT)
        pthread_sigmask(SIG_SETMASK, &before, nil)

        let ended = Ended(), group = DispatchGroup()
        for p in pumps { group.enter(); Thread.detachNewThread { Self.pump(p.read, p.to, Redactor(needles), ended); group.leave() } }
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0, errno == EINTR {}
        Relay.child.pointee = 0
        ended.now()
        group.wait()
        if tell >= 0 { var done: UInt8 = 1; _ = write(tell, &done, 1) }
        let sig = status & 0x7f
        if sig == 0 { exit(status >> 8 & 0xff) }
        // Ended by a signal: end the same way, so whoever started us sees what happened.
        signal(sig, SIG_DFL)
        var only = sigset_t(); sigemptyset(&only); sigaddset(&only, sig); pthread_sigmask(SIG_UNBLOCK, &only, nil)
        kill(getpid(), sig)
        usleep(200_000)
        exit(128 + sig)
    }

    private final class Ended: @unchecked Sendable {
        private let lock = NSLock(); private var at: UInt64?
        func now() { lock.withLock { at = DispatchTime.now().uptimeNanoseconds } }
        var seconds: Double? { lock.withLock { at.map { Double(DispatchTime.now().uptimeNanoseconds - $0) / 1e9 } } }
    }

    private static func pump(_ from: Int32, _ to: Int32, _ filter: Redactor, _ ended: Ended) {
        var filter = filter, out: [UInt8] = [], buffer = [UInt8](repeating: 0, count: 65_536), quiet = 0.0
        defer { close(from) }       // a command that goes on writing gets the usual broken pipe
        func send() -> Bool {
            defer { out.removeAll(keepingCapacity: true) }
            return out.withUnsafeBytes { b in
                var n = 0
                while n < b.count {
                    let w = write(to, b.baseAddress! + n, b.count - n)
                    if w >= 0 { n += w; continue }
                    if errno == EAGAIN { var p = pollfd(fd: to, events: Int16(POLLOUT), revents: 0); poll(&p, 1, 1000); continue }
                    if errno != EINTR { return false }
                }
                return true
            }
        }
        while true {
            var p = pollfd(fd: from, events: Int16(POLLIN), revents: 0)
            let ready = poll(&p, 1, 200)
            if ready < 0, errno == EINTR { continue }
            if ready == 0 {
                quiet += 0.2
                filter.idle(&out)
                guard send() else { return }
                // The command is done, but something it left running still holds its output open.
                if ended.seconds != nil, quiet >= 1 { break }
                continue
            }
            if let s = ended.seconds, s > 5 { break }
            quiet = 0
            let n = read(from, &buffer, buffer.count)
            if n < 0, errno == EINTR || errno == EAGAIN { continue }
            if n <= 0 { break }
            buffer.withUnsafeBytes { filter.feed(.init(rebasing: $0[0..<n]), &out) }
            guard send() else { return }
        }
        filter.finish(&out)
        _ = send()
    }
}

/// Hands signals sent to keydeck on to the command. What the terminal sends (Control-C) reaches the command by itself.
private enum Relay {
    nonisolated(unsafe) static let child: UnsafeMutablePointer<pid_t> = { let p = UnsafeMutablePointer<pid_t>.allocate(capacity: 1); p.pointee = 0; return p }()
    static func install(_ signals: [Int32]) {
        _ = child       // made now, because a signal handler may not
        for s in signals {
            var a = sigaction()
            a.__sigaction_u.__sa_sigaction = { s, info, _ in if let i = info, i.pointee.si_pid != 0, Relay.child.pointee > 0 { let e = errno; kill(Relay.child.pointee, s); errno = e } }
            a.sa_flags = SA_SIGINFO | SA_RESTART
            sigemptyset(&a.sa_mask)
            sigaction(s, &a, nil)
        }
    }
}
