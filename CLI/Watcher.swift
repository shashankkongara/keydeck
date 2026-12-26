import Foundation

/// A second, tiny keydeck that stops the command when keydeck itself was killed and couldn't. It gets no keys.
enum Watcher {
    private static let word = "--watch-command"

    /// First thing in main. Never returns in the watching copy.
    static func runIfAsked() {
        guard CommandLine.arguments.dropFirst().elementsEqual([word]) else { return }
        for s in [SIGINT, SIGTERM, SIGHUP, SIGQUIT] { signal(s, SIG_IGN) }
        var pid: pid_t = 0
        guard read(0, &pid, 4) == 4, pid > 1 else { exit(0) }
        let q = kqueue()
        func on(_ id: Int, _ filter: Int32, _ what: UInt32) -> Bool { var k = kevent(ident: UInt(id), filter: Int16(filter), flags: UInt16(EV_ADD), fflags: what, data: 0, udata: nil); return kevent(q, &k, 1, nil, 0, nil) == 0 }
        // Watching the command as well, so its number is never used after it ended.
        guard q >= 0, on(Int(pid), EVFILT_PROC, UInt32(NOTE_EXIT)), on(0, EVFILT_READ, 0) else { exit(0) }
        func ended(_ seconds: Int) -> Bool {
            var k = kevent(), t = timespec(tv_sec: seconds, tv_nsec: 0)
            return kevent(q, nil, 0, &k, 1, &t) == 1 && k.filter == Int16(EVFILT_PROC)
        }
        var k = kevent()
        while kevent(q, nil, 0, &k, 1, nil) < 0, errno == EINTR {}
        var done: UInt8 = 0
        guard k.filter == Int16(EVFILT_READ), read(0, &done, 1) == 0 else { exit(0) }      // it ended, or keydeck said it's done
        close(0)
        kill(pid, SIGTERM)
        if !ended(2) { kill(pid, SIGKILL) }
        exit(0)
    }

    /// Starts the watcher. Returns where to tell it about the command, or -1.
    static func start() -> Int32 { copy(word)?.tell ?? -1 }

    /// Starts keydeck again for a small job, with nothing but a pipe to it: no keys, settings, output or open files.
    static func copy(_ job: String) -> (tell: Int32, pid: pid_t)? {
        var p: [Int32] = [0, 0], size: UInt32 = 4096, path = [CChar](repeating: 0, count: 4096)
        guard _NSGetExecutablePath(&path, &size) == 0, pipe(&p) == 0 else { return nil }
        let end = fcntl(p[0], F_DUPFD_CLOEXEC, 10), tell = fcntl(p[1], F_DUPFD_CLOEXEC, 10)
        close(p[0]); close(p[1])
        defer { close(end) }
        var a: posix_spawn_file_actions_t?, b: posix_spawnattr_t?
        posix_spawn_file_actions_init(&a); posix_spawnattr_init(&b)
        posix_spawn_file_actions_adddup2(&a, end, 0)
        posix_spawn_file_actions_addopen(&a, 1, "/dev/null", O_WRONLY, 0); posix_spawn_file_actions_addopen(&a, 2, "/dev/null", O_WRONLY, 0)
        // A session of its own, so what stops keydeck's group doesn't stop it too.
        posix_spawnattr_setflags(&b, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))
        var pid: pid_t = 0
        guard posix_spawn(&pid, path, &a, &b, [strdup("keydeck"), strdup(job), nil], [nil]) == 0 else { close(tell); return nil }
        return (tell, pid)
    }
}
