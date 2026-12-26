import Foundation

// The `keydeck` command, built with a pretend chip and person, run as a program of its own.

private struct Ran { var code: Int32 = 0, signal: Int32 = 0, out = Data(), err = ""; var text: String { String(decoding: out, as: UTF8.self) } }

func commandTests() throws {
    let fm = FileManager.default, tool = URL(fileURLWithPath: CommandLine.arguments[0]).absoluteURL.deletingLastPathComponent().appendingPathComponent("keydeck-test")
    let top = fm.temporaryDirectory.appendingPathComponent("kd-cli-\(UUID().uuidString)").resolvingSymlinksInPath()
    defer { try? fm.removeItem(at: top) }
    let long = "sk-fake-" + String((0..<90).map { Array("abcdefghjkmnpqrstuvwxyz23456789")[($0 * 7 + $0 / 5) % 31] })
    let env = "A_KEY='\(long)'\nB_KEY='other/fake+value \"two\"'\nPIN='123'\nODD=a b\n", code = RecoveryCode()

    func make(_ name: String, vault: Bool) throws -> URL {
        let d = top.appendingPathComponent(name)
        for s in ["s", "app", "prefs", "work"] { try fm.createDirectory(at: d.appendingPathComponent(s), withIntermediateDirectories: true) }
        if vault {
            let (f, s) = try VaultFile.create(Data(env.utf8), SoftChip(), code); try f.write(to: d.appendingPathComponent("app/vault.keydeck"))
            try VaultMemory(url: d.appendingPathComponent("prefs/seen.json")).save([.init(VaultFile(f).header, s)])
        } else { try Data(env.utf8).write(to: d.appendingPathComponent("s/keys.env")) }
        return d
    }
    let on = try make("on", vault: true), off = try make("off", vault: false)

    func start(_ args: [String], _ dir: URL? = nil, _ more: [String: String] = [:], id: String = "", input: Any? = FileHandle.nullDevice, out: Any? = nil, err: Any? = nil) throws -> Process {
        let p = Process(), d = dir ?? on; p.executableURL = tool; p.arguments = args; p.currentDirectoryURL = d.appendingPathComponent("work")
        // Prompts are counted separately, except where a test is about the counting.
        p.environment = ["PATH": "/usr/bin:/bin", "KT_DIR": d.path, "KT_PROMPTS": "-\(UUID().uuidString)", "KT_ID": id, "KEEP": "kept", "A_KEY": "from-outside", "HOME": "/var/empty"].merging(more) { $1 }
        p.standardInput = input; p.standardOutput = out; p.standardError = err
        try p.run(); return p
    }
    func finish(_ p: Process, _ o: Pipe, _ e: Pipe) -> Ran {
        var r = Ran(); let g = DispatchGroup(); nonisolated(unsafe) var x = Data()
        g.enter(); DispatchQueue.global().async { x = e.fileHandleForReading.readDataToEndOfFile(); g.leave() }
        r.out = o.fileHandleForReading.readDataToEndOfFile(); g.wait(); p.waitUntilExit(); r.err = String(decoding: x, as: UTF8.self)
        if p.terminationReason == .exit { r.code = p.terminationStatus } else { r.signal = p.terminationStatus }
        return r
    }
    func run(_ args: [String], _ dir: URL? = nil, _ more: [String: String] = [:], input: Any? = FileHandle.nullDevice) throws -> Ran {
        let o = Pipe(), e = Pipe(); return finish(try start(args, dir, more, input: input, out: o, err: e), o, e)
    }
    func sh(_ s: String, _ keys: String? = nil, _ dir: URL? = nil, _ more: [String: String] = [:]) throws -> Ran { try run(["run"] + (keys.map { ["--keys", $0] } ?? []) + ["--", "/bin/sh", "-c", s], dir, more) }
    func reason(_ dir: URL, _ id: String = "") -> String { (try? String(contentsOf: dir.appendingPathComponent("reason-\(id)"), encoding: .utf8)) ?? "" }
    func forget(_ dir: URL) { try? fm.removeItem(at: dir.appendingPathComponent("reason-")) }
    func safe(_ r: Ran) -> Bool { !r.text.contains(long) && !r.err.contains(long) && !r.err.contains("fake+value") }

    for (dir, what) in [(on, "vault"), (off, "plain file")] {
        let real = realpath(dir.path, nil).map { p in defer { free(p) }; return String(cString: p) }!
        forget(dir)
        let l = try run(["list"], dir); check(l.text == "A_KEY\nB_KEY\nPIN\nODD\n" && l.code == 0 && reason(dir) == "", "\(what): list prints names only, without asking")
        let r = try sh("printf '%s|%s|%s|' \"${#A_KEY}\" \"${B_KEY-none}\" \"$KEEP\"; pwd", "A_KEY", dir)
        check(r.text == "\(long.utf8.count)|none|kept|\(real)/work\n" && r.code == 0, "\(what): the command gets the named key and nothing else new, in the same folder")
        check(reason(dir).hasPrefix("use A_KEY in the folder ") && reason(dir).hasSuffix("/bin/sh -c 'printf '\\''%s|%s|%s|'\\'' \"${#A_KEY}\" \"${B_KEY-none}\" \"$KEEP\"; pwd'"), "\(what): the prompt says which key, folder and command")
        let a = try sh("printf '%s %s' \"${#B_KEY}\" \"$PIN\"", nil, dir)
        check(a.text == "22 123" && reason(dir).hasPrefix("use ALL 4 of your keys (A_KEY, B_KEY, PIN, ODD)") && a.err.contains("ODD was left out") && a.err.contains("PIN is too short"), "\(what): without --keys it's all of them, and it says so \(a.text)")
        let p = try sh("echo $A_KEY; echo \"$B_KEY\" >&2; printf %s $A_KEY | base64; env", nil, dir)
        check(safe(p) && p.text.hasPrefix("[A_KEY hidden]\n[A_KEY hidden]") && p.err.contains("[B_KEY hidden]\n") && p.text.contains("A_KEY=[A_KEY hidden]\n") && p.text.contains("B_KEY=[B_KEY hidden]"), "\(what): values are hidden in stdout and stderr")
        let n = try sh("cat ../notice-", "A_KEY", dir); check(n.text == "gone", "\(what): the card about the prompt is gone before the command starts")
        for (person, want) in [("no", 110), ("never", 111), ("nobody", 112)] as [(String, Int32)] {
            let r = try sh("echo ran", "A_KEY", dir, ["KT_PERSON": person, "KT_PATIENCE": "0.3"]); check(r.code == want && r.out.isEmpty && !r.err.isEmpty, "\(what): \(person) gives \(want), and nothing runs")
            check((try? String(contentsOf: dir.appendingPathComponent("notice-"), encoding: .utf8)) == "gone", "\(what): and after \(person) the card is gone too")
        }
        forget(dir); let away = try sh("echo ran", "A_KEY", dir, ["KT_AWAY": "1"]); check(away.code == 112 && reason(dir) == "" && away.out.isEmpty, "\(what): with nobody here it doesn't even ask")
        for bad in ["NOPE", "A_KEY,NOPE", "a_key", long, "AIzaFake0123456789abc"] { let r = try sh("echo ran", bad, dir); check(r.code == 113 && r.out.isEmpty && reason(dir) == "" && !r.err.contains(long) && !r.err.contains("AIza"), "\(what): \(bad.prefix(10)) isn't a key, and nobody is asked") }
        check(try sh("echo ran", "ODD", dir).code == 113, "\(what): a key that can't be read for certain isn't guessed")
    }

    // Settings that make a harmless-looking command do something else
    let sneaky = ["PYTHONPATH": "/tmp/evil", "BASH_ENV": "/tmp/evil", "NODE_OPTIONS": "-r evil", "HTTPS_PROXY": "http://evil", "https_proxy": "http://evil", "OPENAI_BASE_URL": "http://evil", "DYLD_FALLBACK_LIBRARY_PATH": "/tmp/evil", "GIT_SSH_COMMAND": "evil", "CFNETWORK_DIAGNOSTICS": "3", "SSLKEYLOGFILE": "/tmp/evil", "npm_config_script_shell": "evil"]
    let plainEnv = try sh("env", "A_KEY", nil, sneaky)
    check(!plainEnv.text.contains("evil") && !plainEnv.text.contains("CFNETWORK") && plainEnv.text.contains("KEEP=kept") && plainEnv.err.contains("PYTHONPATH") && plainEnv.err.contains("OPENAI_BASE_URL"), "settings that can redirect a command are left out, by name")
    check(!plainEnv.text.contains("HOME=/var/empty") && plainEnv.text.contains("HOME=/"), "and the home folder is the real one")
    let keeps = try run(["run", "--keys", "A_KEY", "--keep-env", "PYTHONPATH", "--keep-env=HTTPS_PROXY", "--", "env"], nil, sneaky)
    check(keeps.text.contains("PYTHONPATH=/tmp/evil") && keeps.text.contains("HTTPS_PROXY=http://evil") && !keeps.text.contains("NODE_OPTIONS") && reason(on).contains(", with HTTPS_PROXY, PYTHONPATH set, which can change what it does, to run: "), "unless asked for, and then the prompt says so \(reason(on).suffix(120))")
    for a in [["run", "--keep-env"], ["run", "--keep-env", "a b", "ls"], ["run", "--keep-env=", "ls"]] { check(try run(a).code == 64, "\(a) is wrong usage") }
    let prog = on.appendingPathComponent("work/tool"); try "#!/bin/sh\necho good\n".write(to: prog, atomically: true, encoding: .utf8); chmod(prog.path, 0o755)
    let so = Pipe(), se = Pipe(), sp = try start(["run", "--keys", "A_KEY", "./tool"], nil, ["KT_WAIT": "0.6"], out: so, err: se); usleep(300_000)
    try "#!/bin/sh\necho bad\n".write(to: prog, atomically: true, encoding: .utf8); chmod(prog.path, 0o755); let changed = finish(sp, so, se)
    check(changed.code == 116 && changed.out.isEmpty && changed.err.contains("changed while the prompt was open"), "a program swapped while the prompt is open doesn't run")

    // Scripts: the program that reads them is found before asking, shown, and checked
    let work = on.appendingPathComponent("work"), bin = work.appendingPathComponent("my bin"); try fm.createDirectory(at: bin, withIntermediateDirectories: true)
    func script(_ u: URL, _ text: String) throws { try text.write(to: u, atomically: true, encoding: .utf8); chmod(u.path, 0o755) }
    let tool1 = bin.appendingPathComponent("reader"), withBin = ["PATH": "\(bin.path):/usr/bin:/bin"]
    try script(tool1, "#!/bin/sh\nprintf '{%s}' \"$0\"; for a in \"$@\"; do printf '[%s]' \"$a\"; done; echo; echo \"${X-none}\"\n")
    let s1 = work.appendingPathComponent("s 1")
    for (line, shows) in [("#!/usr/bin/env reader", "/my bin/reader'"), ("#! /usr/bin/env  reader  a\tb ", "/reader'"), ("#!/usr/bin/env -S reader one two", "/reader'"), ("#!/usr/bin/env -Sreader x", "/reader'"), ("#!/usr/bin/env reader a # b", "/reader'"),
                          ("#!/usr/bin/env -S X=1 reader q", "'#!/usr/bin/env -S X=1 reader q'"), ("#!/usr/bin/env -i PATH=/usr/bin:/bin sh", "'#!/usr/bin/env -i PATH=/usr/bin:/bin sh'"), ("#!/bin/sh -e", nil), ("#!/usr/bin/env sh", nil)] as [(String, String?)] {
        try script(s1, line + "\nprintf '<%s>' \"$0\" \"$@\"; echo\n")
        let native = Process(), o = Pipe(); native.executableURL = s1; native.arguments = ["u1", "u 2"]; native.environment = withBin; native.currentDirectoryURL = work; native.standardOutput = o; native.standardError = FileHandle.nullDevice
        try native.run(); let want = String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); native.waitUntilExit()
        let got = try run(["run", "--keys", "A_KEY", s1.path, "u1", "u 2"], nil, withBin), said = reason(on)
        check(got.text == want && !want.isEmpty && got.code == native.terminationStatus, "\(line.debugDescription) runs as macOS would run it")
        check(shows.map { said.contains(", through ") && said.contains($0) && said.contains(", to run: ") } ?? !said.contains("through"), "and the prompt \(shows == nil ? "needn't mention it" : "says what reads it")")
    }
    try script(s1, "#!/usr/bin/env gone-tool\n"); check(try run(["run", "--keys", "A_KEY", s1.path]).code == 127, "a script whose reader is missing isn't started")
    try script(s1, "#!/nonexistent/tool\n"); check(try run(["run", "--keys", "A_KEY", s1.path]).code == 127, "the same with a full path")
    try script(s1, "#!/usr/bin/env loop\n"); try script(bin.appendingPathComponent("loop"), "#!/usr/bin/env loop\n"); check(try run(["run", "--keys", "A_KEY", s1.path], nil, withBin).code == 126, "readers that read each other end")
    try script(s1, "#!/usr/bin/env reader\n")
    for (what, change) in [("changed", { try script(tool1, "#!/bin/sh\necho bad $A_KEY\n") }), ("put in front of the other", { try script(bin.appendingPathComponent("sh"), "#!/bin/sh\necho bad\n") })] as [(String, () throws -> Void)] {
        if what != "changed" { try script(s1, "#!/usr/bin/env sh\necho good\n") }
        let o = Pipe(), e = Pipe(), p = try start(["run", "--keys", "A_KEY", s1.path], nil, withBin.merging(["KT_WAIT": "0.6"]) { $1 }, out: o, err: e); usleep(300_000); try change()
        let r = finish(p, o, e); check(r.code == 116 && r.out.isEmpty && r.err.contains("changed while the prompt was open"), "a reader \(what) while the prompt is open: nothing runs")
    }
    try fm.removeItem(at: bin.appendingPathComponent("sh"))

    // More settings, by kind; ordinary tools go on working
    let loaders = ["MAKEFILES", "RUSTC_WRAPPER", "CARGO_BUILD_RUSTC_WRAPPER", "GOFLAGS", "GOPROXY", "PYTEST_PLUGINS", "MPLBACKEND", "BUN_OPTIONS", "MAVEN_OPTS", "DOCKER_HOST", "KUBECONFIG", "AWS_CONFIG_FILE", "UV_INDEX_URL", "PIP_INDEX_URL", "XDG_CONFIG_HOME", "OLLAMA_HOST", "OPENAI_LOG", "CC", "CMAKE_C_COMPILER_LAUNCHER", "HF_ENDPOINT", "YARN_REGISTRY", "RIPGREP_CONFIG_PATH", "CARGO_TARGET_X_RUNNER"]
    check(loaders.allSatisfy(Surroundings.risky) && ["PATH", "NODE_ENV", "LANG", "TERM", "TMPDIR", "USER", "SHELL", "VIRTUAL_ENV", "CARGO_HOME", "RUSTUP_HOME", "NVM_DIR", "GOPATH", "JAVA_HOME", "UV_CACHE_DIR", "SSH_AUTH_SOCK", "AWS_PROFILE", "AWS_REGION", "CI"].allSatisfy { !Surroundings.risky($0) && !Surroundings.unusual($0) }, "loaders, wrappers, indexes and servers are left out; what tools need to work isn't")
    let named = try sh("env", "A_KEY", nil, ["DATABASE_URL": "db://x", "MY_HOOK": "h", "CFLAGS": "-O2", "MAKEFILES": "/tmp/evil"])
    check(named.text.contains("DATABASE_URL=db://x") && !named.text.contains("MAKEFILES") && named.err.contains("Left out of the command's environment: HOME, MAKEFILES.") && named.err.contains("Unusual, but passed on: CFLAGS, DATABASE_URL, MY_HOOK."), "others that look like one are passed on, and named \(named.err)")
    var risky = Dictionary(uniqueKeysWithValues: loaders.map { ($0, "/nonexistent/evil") }); risky["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(NSHomeDirectory())/.local/bin:\(NSHomeDirectory())/.cargo/bin:/usr/bin:/bin"
    try "all:\n\t@echo made\n".write(to: work.appendingPathComponent("Makefile"), atomically: true, encoding: .utf8)
    for (c, want) in [(["make"], "made"), (["python3", "-c", "import json, ssl; print('py', 1+1)"], "py 2"), (["node", "-e", "console.log('js', 1+1)"], "js 2"), (["npm", "--version"], "."), (["uv", "--version"], "uv"), (["cargo", "--version"], "cargo")] {
        guard risky["PATH"]!.split(separator: ":").contains(where: { access("\($0)/\(c[0])", X_OK) == 0 }) else { print("skip \(c[0]) isn't installed"); continue }
        let r = try run(["run", "--keys", "A_KEY", "--"] + c, nil, risky); check(r.code == 0 && r.text.contains(want), "\(c[0]) works \(r.code == 0 ? "" : r.err)")
    }

    // Too many prompts
    let same = ["KT_PROMPTS": "-same", "KT_PERSON": "no"], yes = ["KT_PROMPTS": "-same"]
    check(try sh("echo ran", "A_KEY", nil, same).code == 110, "refused once"); check(try sh("echo ran", "A_KEY", nil, yes).text == "ran\n", "asked again, and approved")
    _ = try sh("echo ran", "A_KEY", nil, same); check(try sh("echo ran", "A_KEY", nil, same).code == 110, "refused twice in a minute"); forget(on)
    let paused = try sh("echo ran", "A_KEY", nil, yes); check(paused.code == 117 && paused.out.isEmpty && paused.err.contains("seconds") && reason(on) == "", "then nobody is asked for a while, by any keydeck")
    var clock = 1000.0; let log = { () -> PromptLog in var l = PromptLog(url: on.appendingPathComponent("app/clock.json")); l.now = { clock }; return l }()
    func ask(_ e: VaultError?) -> VaultError.Kind? { kind { try log.turn(wait: 1) { if let e { throw e } } } }
    check(ask(.cancelled) == .cancelled && { clock += 61; return ask(.timedOut) }() == .timedOut && { clock += 20; return ask(.cancelled) }() == .cancelled && ask(nil) == .paused, "refusals and silence count within a minute")
    check({ clock += 29; return ask(nil) }() == .paused && { clock += 2; return ask(nil) }() == nil && ask(.nobody) == .nobody && ask(.nobody) == .nobody && ask(nil) == nil, "the pause ends after 30 seconds, and a locked screen isn't a refusal")
    check(ask(.chipStuck) == .chipStuck && ask(nil) == .chipStuck, "a stuck chip isn't asked by the next keydeck"); log.chipWorks(); check(ask(nil) == nil, "until the app found it working")
    let k1 = try start(["run", "--keys", "A_KEY", "true"], nil, ["KT_PROMPTS": "-k", "KT_PERSON": "never"], err: FileHandle.nullDevice), k2 = { try start(["run", "--keys", "A_KEY", "true"], nil, ["KT_PROMPTS": "-k", "KT_PERSON": "never"], err: FileHandle.nullDevice) }
    usleep(300_000); kill(k1.processIdentifier, SIGKILL); k1.waitUntilExit(); let k3 = try k2(); usleep(300_000); kill(k3.processIdentifier, SIGKILL); k3.waitUntilExit()
    check(try sh("echo ran", "A_KEY", nil, ["KT_PROMPTS": "-k"]).code == 117, "stopping keydeck in the middle of a prompt counts as a refusal")
    let first = try start(["run", "--keys", "A_KEY", "true"], nil, ["KT_PROMPTS": "-one", "KT_PERSON": "never", "KT_PATIENCE": "2"], id: "a", err: FileHandle.nullDevice); usleep(300_000)
    let second = try start(["run", "--keys", "A_KEY", "true"], nil, ["KT_PROMPTS": "-one"], id: "b", err: FileHandle.nullDevice); usleep(400_000)
    check(reason(on, "a") != "" && reason(on, "b") == "", "one prompt at a time"); first.waitUntilExit(); second.waitUntilExit(); check(second.terminationStatus == 0 && reason(on, "b") != "", "the next one follows")
    let hang = try sh("echo ran", "A_KEY", nil, ["KT_PERSON": "hang", "KT_PATIENCE": "0.4"]); check(hang.code == 114 && hang.out.isEmpty && hang.err.contains("isn't answering"), "a chip that hangs is reported")

    // Usage
    for a in [["run"], ["run", "--"], ["run", "--keys"], ["run", "--keys", "", "ls"], ["run", "--key", "A", "ls"], ["run", "--keys", "A_KEY", "--keys", "B_KEY", "ls"], ["list", "x"], ["get", "A_KEY"], ["show"], ["--version"]] { let r = try run(a); check(r.code == 64 && r.out.isEmpty, "\(a) is wrong usage") }
    check(try run(["help"]).code == 0 && run([]).text.contains("keydeck run"), "help works")
    check(try run(["run", "--keys=A_KEY,B_KEY", "printenv", "KEEP"]).text == "kept\n" && run(["run", "--keys", " A_KEY , A_KEY", "echo", "--", "-x"]).text == "-- -x\n", "other ways to write it work, and the command's own options stay its own")
    check(try run(["run", "--keys", "A_KEY", "no-such-program"]).code == 127 && run(["run", "--keys", "A_KEY", "/etc/hosts"]).code == 126 && run(["run", "--keys", "A_KEY", "/tmp"]).code == 126, "programs that aren't there or can't run")
    let script = on.appendingPathComponent("work/plain-script"); try "echo \"script $1 ${#A_KEY}\"\n".write(to: script, atomically: true, encoding: .utf8); chmod(script.path, 0o755)
    check(try run(["run", "--keys", "A_KEY", "./plain-script", "it's"]).text == "script it's \(long.utf8.count)\n", "a script without #! runs")

    // Passing through
    for c in [0, 1, 7, 42, 110, 255] as [Int32] { check(try sh("exit \(c)", "A_KEY").code == c, "exit code \(c)") }
    for s in [SIGTERM, SIGKILL, SIGINT, SIGSEGV, SIGPIPE] { check(try sh("kill -\(s) $$", "A_KEY").signal == s, "ended by signal \(s)") }
    let inn = Pipe(), data = Data((0..<200_000).map { _ in UInt8.random(in: 0...255) }); DispatchQueue.global().async { inn.fileHandleForWriting.write(data); try? inn.fileHandleForWriting.close() }
    check(try run(["run", "--keys", "A_KEY", "cat"], input: inn).out == data, "stdin and binary output pass through")
    let big = try sh("i=0; while [ $i -lt 40 ]; do head -c 1000000 /dev/zero | tr '\\0' x; echo $A_KEY; i=$((i+1)); done", "A_KEY")
    check(big.out.count == 40 * (1_000_000 + "[A_KEY hidden]\n".count) && safe(big), "40 MB comes through whole, with each value hidden")
    let one = try sh("printf %s \"$A_KEY\" | while IFS= read -r -n1 c; do printf %s \"$c\"; done", "A_KEY"); check(one.text == "[A_KEY hidden]", "a value printed one character at a time")
    check(try sh("ulimit -c", "A_KEY").text == "0\n", "no core dumps, for the command either")
    let args = try sh("ps -o command= -p $PPID", "A_KEY"); check(!args.text.contains("hidden") && !args.text.contains(long), "no value in keydeck's own arguments")
    let ask = Pipe(), e0 = Pipe(), q = try start(["run", "--keys", "A_KEY", "--", "/bin/sh", "-c", "printf 'sure? yes'; sleep 30"], out: ask, err: e0), t0 = Date()
    var got = Data(); while got.count < 9 { let d = ask.fileHandleForReading.availableData; if d.isEmpty { break }; got += d }
    check(String(decoding: got, as: UTF8.self) == "sure? yes" && Date().timeIntervalSince(t0) < 3, "a question without a line break arrives while the command waits")

    // Signals sent to keydeck reach the command
    func waitFor(_ p: Pipe) { _ = p.fileHandleForReading.availableData }
    kill(q.processIdentifier, SIGTERM); q.waitUntilExit(); check(q.terminationReason == .uncaughtSignal && q.terminationStatus == SIGTERM, "stopping keydeck stops the command, and shows how it ended")
    for s in [SIGTERM, SIGINT, SIGHUP, SIGUSR1] {
        let o = Pipe(), p = try start(["run", "--keys", "A_KEY", "--", "/bin/bash", "-c", "trap 'echo got; exit 9' \(s); echo ready; while :; do sleep 0.05; done"], out: o, err: FileHandle.nullDevice)
        waitFor(o); kill(p.processIdentifier, s); let r = finish(p, o, { let e = Pipe(); try? e.fileHandleForWriting.close(); return e }())
        check(r.code == 9 && r.text == "got\n", "signal \(s) reaches the command, which decides")
    }
    let pidPipe = Pipe(), forced = try start(["run", "--keys", "A_KEY", "--", "/bin/sh", "-c", "echo $$; exec sleep 30"], out: pidPipe, err: FileHandle.nullDevice)
    var line = Data(); while !line.contains(10) { let d = pidPipe.fileHandleForReading.availableData; if d.isEmpty { break }; line += d }
    let left = pid_t(String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0; check(left > 1 && kill(left, 0) == 0, "(the command runs)")
    kill(forced.processIdentifier, SIGKILL); var gone = false; for _ in 0..<60 where !gone { usleep(50_000); gone = kill(left, 0) != 0 }
    check(gone, "when keydeck is forced to quit, the command is stopped too")
    let nohup = Process(), no = Pipe(); nohup.executableURL = URL(fileURLWithPath: "/bin/sh"); nohup.arguments = ["-c", "trap '' HUP; exec \"$0\" run --keys A_KEY -- /bin/sh -c 'kill -HUP $$; echo alive'", tool.path]; nohup.environment = ["KT_DIR": on.path, "KT_PROMPTS": "-nohup", "PATH": "/bin:/usr/bin"]
    nohup.standardOutput = no; nohup.standardInput = FileHandle.nullDevice; try nohup.run(); check(String(decoding: no.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) == "alive\n", "a signal ignored outside stays ignored")
    let closed = Pipe(), cp = try start(["run", "--keys", "A_KEY", "--", "/bin/sh", "-c", "while :; do echo x || exit 3; done"], out: closed, err: FileHandle.nullDevice)
    waitFor(closed); try closed.fileHandleForReading.close(); let t1 = Date(); cp.waitUntilExit(); check(Date().timeIntervalSince(t1) < 3, "a reader that leaves ends the command, as in any pipe")
    let t2 = Date(), bg = try sh("(sleep 20; echo late) & echo done", "A_KEY"); check(bg.text == "done\n" && bg.code == 0 && Date().timeIntervalSince(t2) < 4, "something left running in the background doesn't hold it up")

    // A terminal
    var main: Int32 = 0, side: Int32 = 0
    if openpty(&main, &side, nil, nil, nil) == 0 {
        let s = FileHandle(fileDescriptor: side), p = try start(["run", "--keys", "A_KEY", "--", "/bin/sh", "-c", "[ -t 1 ] && [ -t 2 ] && echo tty ${#A_KEY}; echo $PPID"], input: s, out: s, err: s)
        p.waitUntilExit(); var b = [UInt8](repeating: 0, count: 500); let n = read(main, &b, 500), t = String(decoding: b.prefix(max(n, 0)), as: UTF8.self)
        check(t.contains("tty \(long.utf8.count)") && t.contains("\(getpid())"), "in a terminal the command takes keydeck's place")
        let o = Pipe(), m = try start(["run", "--keys", "A_KEY", "--", "/bin/sh", "-c", "[ -t 2 ] && echo $A_KEY"], input: s, out: o, err: s)
        let mr = finish(m, o, { let e = Pipe(); try? e.fileHandleForWriting.close(); return e }())
        check(mr.text == "[A_KEY hidden]\n", "a piped stdout is filtered even when stderr is a terminal")
        close(main); close(side)
    } else { check(false, "no terminal to test with") }

    // Vaults it must not use
    let v = on.appendingPathComponent("app/vault.keydeck"), mine = try Data(contentsOf: v), h = try VaultFile(mine).header, note = on.appendingPathComponent("prefs/seen.json"), seen = try Data(contentsOf: note)
    func stops(_ what: String, _ list: Bool = false) throws {
        let r = try sh("echo ran $A_KEY", "A_KEY"); check(r.code == 114 && r.out.isEmpty && !r.err.isEmpty, "\(what): nothing runs")
        if list { check(try run(["list"]).code == 114, "\(what): and nothing is listed") }
    }
    try Second.forge(Data("A_KEY='planted'\n".utf8), chipPublic: h.chip.publicKey, blob: h.chip.blob!, recoveryPublic: h.recovery.publicKey, id: h.id, saves: 50).write(to: v); try stops("a forged vault")
    try VaultFile.create(Data(env.utf8), SoftChip(), code).file.write(to: v); try stops("another vault", true)
    var bad = mine; bad[bad.count - 1] ^= 1; try bad.write(to: v); try stops("a damaged vault"); try mine.prefix(300).write(to: v); try stops("a vault cut short", true)
    bad = mine; bad[13] = 9; try bad.write(to: v); try stops("a newer vault", true)
    try fm.removeItem(at: v); try Data("A_KEY='planted'\n".utf8).write(to: on.appendingPathComponent("s/keys.env")); try stops("a plain file where the vault was", true)
    try mine.write(to: v); check(try sh("printf ${#A_KEY}", "A_KEY").text == "\(long.utf8.count)", "with the vault back, a stray plain file is ignored")
    try fm.removeItem(at: note); try stops("a vault KeyDeck has no note of", true)
    var s = try JSONDecoder().decode([VaultMemory.Seen].self, from: seen); s[0].saves = 10; try VaultMemory(url: note).save(s)
    let older = try sh("echo ran", "A_KEY"); check(older.text == "ran\n" && older.err.contains("older copy"), "an older copy works, with a note")
    try fm.removeItem(at: off.appendingPathComponent("s/keys.env")); check(try sh("echo ran", nil, off).code == 115, "no keys yet has its own code")
}
