# The encrypted vault

A plain keys file can be read by any program running as the user. The vault replaces that file with an encrypted one that only opens when a person approves with Touch ID or the Mac's password.

## What it protects against, and what it doesn't
- **Protects:** the file being read, copied, backed up, synced or committed by any program, agent or person. A stolen copy is useless without this Mac's security chip and the person, or the recovery code.
- **Doesn't protect:**
  - keys already handed to a program the person approved. While that program runs, other programs of the same user can read its environment, and it can send the keys anywhere or print them in a form the output filter doesn't know
  - against a program that has been given control of the Mac (Accessibility, screen recording, admin rights) and waits for KeyDeck to be open
  - against a program that replaces KeyDeck itself, or puts another `keydeck` earlier in the search path. The app is signed only for this Mac, so nothing outside vouches for it
  - against a program that changes both the vault and KeyDeck's note about it (see "Is it the right vault?")
  - older plain copies in backups, or on the disk's free space and snapshots. Deleting a file doesn't erase it there
  - against a program that asks the chip for the vault's key itself. The key belongs to this Mac and user, not to KeyDeck: tying it to one app needs a paid developer certificate. Such a program can show its own Touch ID prompt, with any words. So approve a prompt only right after doing something in KeyDeck or starting a command yourself, and say so in the app
- **The recovery code alone brings nothing back.** It opens a copy of `vault.keydeck`, so there has to be one: from a backup, or saved with KeyDeck. A copy opens with the code from when it was made, so an old code may only be thrown away together with the old copies.
- Say this plainly to users. Never claim that nobody can get in.

## File
`~/Library/Application Support/KeyDeck/vault.keydeck`, private (0600, folder 0700), written with PrivateFile's lock, version check and atomic swap.

| Part | Content |
|---|---|
| 12 bytes | `KEYDECKVAULT` |
| 2 bytes | format version, big-endian, now 1 |
| 4 bytes | length of the header, big-endian |
| header | JSON, below |
| rest | 12-byte nonce, sealed text, 16-byte tag |

- **Body:** the whole env text, sealed with AES-256-GCM under a random 256-bit data key, a new random nonce each save, and every byte before it as authenticated data. EnvText's careful editing works on it unchanged.
- **Header (readable):** `id`, `names`, `saves` (goes up with every save), `move` (only while keys are being moved), `chip` {`blob`, `publicKey`, `wrapped`} and `recovery` {`publicKey`, `wrapped`}. The chip part also has `mac` (SHA-256 of this Mac's hardware id and the vault id) and `sum` (SHA-256 of the rest of that part). `wrapped` is {`ephemeral`, `box`}. Until the body has opened, nothing in the header is trusted: names are checked again before any value is used.
- **Chip key:** SecureEnclave.P256.KeyAgreement with [.privateKeyUsage, .userPresence], whenUnlockedThisDeviceOnly. The chip itself refuses (LAError -1004) without a person, also for an ad hoc signed program with the hardened runtime.
- **What the chip gets to see:** an altered blob can hang the Mac's chip service (ctkd) for every program until a restart. So before any call, the chip part must be one that KeyDeck's note lists, match its own `sum`, have the right lengths and valid points, and name this Mac. Otherwise KeyDeck asks for the recovery code. `mac` and `sum` could be written by anyone, so they only ever decide to leave the chip alone, never to trust a vault.
- **Time limits:** calls run away from the main thread, for 60 seconds with a prompt and 5 without. When the chip doesn't answer even after its prompt was taken away, it isn't asked again until KeyDeck starts anew, and by the command not before the Mac restarts or the app finds it working. The recovery code still opens the vault.
- **Wrapping:** ephemeral P256 ECDH, then HKDF-SHA256 with salt = ephemeral public key + receiver's public key and info = `KeyDeck vault v1 ` + `chip ` or `recovery ` + the 16 bytes of the vault id, then AES-256-GCM with the same info as authenticated data. One copy for the chip key, one for the recovery key.
- **Recovery code:** 130 random bits and a 10-bit checksum (from SHA-256), as 28 characters in seven groups of four. The alphabet is 0-9 and A-Z without I, L, O and U. Typing accepts any case, spaces, dashes and wide letters, O for 0, and I or L for 1. HKDF-SHA256 (salt: vault id, info: `KeyDeck vault v1 recovery key` + a counter byte) turns the first 26 characters into a P256 private key. Only its public key is stored. KeyDeck shows the code once and never saves or logs it, or puts it in accessibility announcements.
- Only CryptoKit, Security and LocalAuthentication. No home-made primitives. Unknown versions, truncated or altered files, and wrong codes fail closed with a clear message and never overwrite anything.

## Is it the right vault?
The public keys are readable, and anyone can encrypt to a public key. So a program can build a vault with the same id and keys that opens with the person's own finger **and** own recovery code, but with a data key that program knows. Opening is therefore no proof.

- KeyDeck keeps a note of its vault: id, recovery public key, `saves`, the digest of its chip part, and a **mark**, which is HKDF-SHA256 of the data key (salt: vault id, info: `KeyDeck vault v1 mark`). Without the data key nobody can make a vault with that mark, and the mark doesn't reveal the key. The same for up to 7 earlier states of the same vault, one for each recovery code.
- The note is `~/Library/Preferences/local.keydeck.vault.json`. The app and the `keydeck` command both read it, and only the app writes it. It's away from the vault, so replacing the vault's folder doesn't replace the note too.
- **Another id, or a recovery key the note doesn't know:** stops before asking for Touch ID (`swapped`). Only that vault's own code gets further, and then KeyDeck remembers it instead.
- **A known id and recovery key, but another mark:** a forgery. Refused, also with the right code.
- **A known vault with a chip part the note doesn't list:** the chip isn't asked, and KeyDeck asks for the code (`needsCode`). That's normal on a new Mac, or after one was erased, reinstalled or repaired, so the words are kind.
- **An earlier state, from before the newest recovery code:** opens with Touch ID and a note, and `codeIsOlder` is true: only the code from back then opens it. KeyDeck offers to make a new one. Someone who has the old code could read keys added now. So until a new code is confirmed, adding, replacing, importing and absorbing keys are refused as a whole (`.needsNewCode`), unless the person accepts it for this session (`acceptOlderCode()`). Deleting keys and changing labels always work.
- **Same mark, lower `saves`:** an older copy. It opens, and KeyDeck says so once.
- **No note:** normal after restoring a backup. The app opens the vault, says so and makes a note. The command refuses until the app has done that.
- **A note but no vault:** `damaged`, with `vaultIsMissing`. A plain file in its place is never used quietly.
- **Limit:** a program running as the user can edit or delete the note. Nothing better was found that an app without a paid developer certificate can use. The login keychain lets other programs delete an item without asking, and it would ask the person after every rebuild. So the note catches mistakes, restored folders and programs that don't know KeyDeck, not one written against it.

## Copies
- **`vault.previous.keydeck`**, next to the vault, is the encrypted version from before the last save, written in one step before each save. When the vault can't be read, because it's damaged or gone, KeyDeck offers this one with its date (`previousCopy`, `openPreviousCopy()`), after the same checks. The unreadable file stays under a dated name. After a key is deleted, this version is written again without it. If KeyDeck stops in between, the next unlock does that. A replaced value does stay in it until the next save. A new recovery code replaces the previous version, and turning the vault off deletes it, so nothing the old code opens is left here.
- **Saving a copy** (`saveVaultCopy`) writes the encrypted file to a place the person picks and reads it back. Never into KeyDeck's folder, through a link, or over a file without asking.
- **Putting one back** (`useVaultCopy`) reads the chosen file once, checks its whole structure, and trades it with the vault in one step. The vault that was there stays under a dated name (`vault.kept <date>.keydeck`), and the chosen file is never changed. Choosing a file proves nothing: afterwards the checks above decide. When the vault is off and the plain file holds keys, or anything that may be one, nothing changes (`plainInUse`).
- **`vault.kept <date>.keydeck`** are vaults KeyDeck set aside: the one that was there when a copy was put back, one that couldn't be read, or a newer or foreign previous version. **They still open with the code they were made with, also after a new code or after the vault is turned off, and they can hold keys that were deleted since.** KeyDeck lists them (`keptVaults`), so the screens can offer to delete them at those moments, and never deletes one by itself.
- KeyDeck's note keeps which save the last `saveVaultCopy` was, and when. `savesSinceCopy` lets the screens remind the person that a copy is out of date.
- Key names can be read in every copy without a code. Values can't.

## When the vault can't be read
Two different things, both `.damaged` for the screens:
- **Not right now** (`vaultUnreadNow` is true, kind `.unreadable`): no permission, in use, or a disk error, for the vault, its folder or KeyDeck's note. Nothing says the contents are bad. The first thing to offer is to check again, which is `open()`.
- **The contents are wrong** (`vaultUnreadNow` is false): damaged, cut short, altered or gone. Then the earlier version is the way back.

## Using it
- `KeyFile` has an optional codec, so load, set, delete, locked entries and concurrent-save rules are the same for both kinds of file. While open, the data key stays in memory so saves need no second prompt; `Deck.lock()` drops it, also for work still under way.
- With a vault, `Deck.open()` unlocks through the chip key itself, not through a yes or no in the app. Show and copy keep asking as they do for a plain file.
- KeyDeck can lock during any wait. Each step notes the lock count first, gives up if it changed, and then does its file work in one go.
- While a recovery code is on screen, being in another app locks KeyDeck after 10 minutes at the earliest, so there's time to store the code.

## Moving in, and out
`VaultPlace.swift` has the steps in order.
1. Build the vault from the plain file's exact bytes, as `vault.keydeck.new` in the vault's folder. Nothing is deleted yet.
2. Show the recovery code. The person confirms it by typing it back.
3. Prove both ways in: open it with Touch ID and with the typed code, and compare byte for byte with the plain file as it is now, and the new vault with what KeyDeck built. If either changed, start over.
4. Put the vault in place, marked `move: in`, and wait until it's really on the disk.
5. Set the plain file aside under another name, compare it once more, then delete it and KeyDeck's own leftovers. A program that saves a new file at that moment loses nothing.
6. List other likely copies in the same folder (such as `keys.backup.env`) and let the person choose. Say that backups may still hold old copies, and that replacing the keys at each service is the only complete cure.

- **What this can't prevent:** a program that already had the old plain file open can go on writing to it after it was deleted, and those changes are lost. Editors that save by making a new file aren't affected: that file is noticed.
- If KeyDeck can't write its note, setup stops before anything is moved.
- **A crash at any point** leaves a whole plain file or a proven vault. Without a vault, the next launch undoes everything. With one, the next unlock finishes: it deletes the plain file if it's still exactly the same, and otherwise treats it as a plain file that appeared. Tests kill the program at every step.
- **Out:** after Touch ID the vault is marked `move: out`, the plain file is written (private) and compared, the note is deleted, then the previous version, then the vault. When `vault.keydeck` is a link, the file it leads to is deleted too.
- **New recovery code:** makes a new data key too. Otherwise the old code and an old copy of the vault would open everything saved later. The new copy is proven with the typed code and Touch ID before it replaces the old one, and the note holds both marks while that happens.
- **New Mac or a reset chip:** the recovery code opens the vault and makes a new chip key.
- **A plain keys file that appears while the vault is on** is reported, with the names that differ. Never merged by itself. When in doubt, it stays: moving its keys in deletes it only if every line is blank, a plain comment, or a key that is in the vault with the same value or whose vault value the person chose. Anything else keeps the file, such as names with a dash or dot, `NAME: value`, keys inside `if`, `declare -x`, an earlier value of a name that's set twice, and comments that look like a key. KeyDeck gives the line numbers (`plainFileUnread`), never the contents. The person can still delete the file on purpose. Plain comments aren't kept.
- After moving, `~/.claude/CLAUDE.md` may still tell agents to read the plain file. KeyDeck changes only the list of names there, so the screens should tell the person to change the rest.

## The command: `keydeck`
A small program at `KeyDeck.app/Contents/Helpers/keydeck`, from `CLI/`.
- `keydeck run [--keys A,B] [--keep-env NAME] [--] command args…` asks for Touch ID, then runs the command with those keys as environment variables. Without `--keys` it asks for all of them and says so.
- **The prompt** says "keydeck is trying to use A in the folder ~/x to run: /full/path/program args". KeyDeck's words and the keys come first, the caller's last. Control, direction, invisible and stacking characters are written as codes, everything unusual is in quotes, and a cut command says how much isn't shown. The program is looked up before asking, so the prompt names the one that will run. Letters written from right to left are written as codes too, because they turn the text around them.
- **Scripts:** keydeck reads the first line and finds the program that reads the script the way macOS does, also `/usr/bin/env name` through `PATH`, `env -S`, and readers that are scripts themselves. When that program isn't in one of macOS's own folders, the prompt says "through ~/.nvm/…/node". That's normal for nvm, Homebrew and venvs, so it's shown, not refused. A first line with options or settings for `env` runs as it is, and the prompt shows the line.
- **Before and after:** the program, its readers and what `PATH` finds are looked at again after the approval. If anything is different, nothing runs. keydeck then starts exactly the files it checked. **Limit:** a script or other file named in the arguments (`python3 main.py`) isn't checked, nor what a program loads or starts later.
- **Settings left out of the command's environment**, because they can make a harmless-looking command run other code, send requests elsewhere, or log them. keydeck lists what it left out. `--keep-env NAME` keeps one, and then the prompt names it.
  - Shells: `BASH_ENV`, `ENV`, `ZDOTDIR`, `PROMPT_COMMAND`, `BASH_FUNC_*` and similar
  - Code and options loaded at the start: `DYLD_*`, `LD_*`, `PYTHON*`, `NODE_OPTIONS`, `NODE_PATH`, `BUN_OPTIONS`, `RUBYOPT`, `PERL5OPT`, `JAVA_TOOL_OPTIONS`, `MAVEN_OPTS`, `GRADLE_OPTS`, `CLASSPATH`, `DOTNET_STARTUP_HOOKS`, `VIMINIT` and similar
  - Plugins: `PYTEST_PLUGINS`, `MPLBACKEND`, `ANSIBLE_*`, `*_PLUGINS`
  - Compilers, build tools and wrappers: `MAKEFILES`, `MAKEFLAGS`, `CC`, `CXX`, `RUSTC`, `RUSTFLAGS`, `GOFLAGS`, `*_WRAPPER`, `*_LAUNCHER`, `*_RUNNER`, `*_LINKER`
  - Package indexes: `PIP_*`, `NPM_CONFIG_*`, `YARN_*`, `GOPROXY`, `CARGO_REGISTR*`, `*_INDEX_URL`, `*_REGISTRY`, `*_MIRROR`
  - Programs started by others: `GIT_*`, `EDITOR`, `PAGER`, `BROWSER`, `LESSOPEN`, `SSH_ASKPASS` and similar
  - Servers, certificates and logs: `*_PROXY`, `*_BASE_URL`, `*_API_URL`, `*_ENDPOINT`, `AWS_ENDPOINT_URL*`, `DOCKER_HOST`, `OLLAMA_HOST`, `SSL_CERT_*`, `OPENSSL_*`, `SSLKEYLOGFILE`, `CFNETWORK_*`, `OPENAI_LOG`
  - Where settings are read from: `XDG_CONFIG_*`, `KUBECONFIG`, `DOCKER_CONFIG`, `CURL_HOME`, `NETRC`, `*_CONFIG_FILE`, `*_CONFIG_PATH`
  - The complete list is in `CLI/Surroundings.swift`. Others that are only named like a loader, wrapper or server, such as `DATABASE_URL` or `CFLAGS`, are passed on, and keydeck names them on stderr. What tools need to work stays, such as `VIRTUAL_ENV`, `CARGO_HOME` and `NVM_DIR`.
  - `HOME`, when it isn't the account's own folder, is set back to it.
  - `PATH` stays, so a program that starts others by name still depends on it.
- **One prompt at a time**, across every `keydeck` that runs. After two refusals or unanswered prompts within a minute, nobody is asked for 30 seconds (exit code 117). Stopping keydeck during a prompt counts as a refusal. The record is `prompts.json` in KeyDeck's folder. **It's a courtesy, not a protection:** any program of the same user can delete it, or show a Touch ID prompt of its own. It stops well-meaning agents from asking again and again. The app's own prompts aren't counted, because they follow a click.
- **When the prompt is covered:** macOS draws the Touch ID prompt above normal and full-screen windows, at a height KeyDeck can't change. Some games put their window higher. So while keydeck asks, a small second process (`CLI/Notice.swift`) shows a card with the same question above everything, on each screen where the prompt can't be seen. The card gets the question and no keys, takes no clicks and approves nothing. It proves nothing either: any program can draw one like it. When it can't start, the prompt works as before.
- **When keydeck is forced to quit**, a small watcher process, which gets no keys, stops the command. Only the command itself, not what it started.
- `keydeck list` prints names only. `keydeck help`. There is deliberately no command that prints a key.
- Works with the plain file too, after a Touch ID check, so instructions don't depend on the vault.
- **When stdout or stderr isn't a terminal** (agents), that one passes through a streaming filter that puts `[KEY_NAME hidden]` for key values, also as base64 at any position, URL-encoded, JSON-escaped (also twice), HTML-escaped and hex, wrapped over lines, and split across chunks. Values under 6 characters aren't hidden, and it says so. However slowly a value is printed, at most three of its letters appear. **It misses** a value that's cut into pieces, reversed, encrypted, compressed, in another text encoding such as UTF-16, or encoded in a way not listed here. It prevents accidents. A program that wants to leak a key can.
- **In a terminal** the command takes keydeck's place and nothing is filtered. An agent that gives its commands a terminal gets unfiltered output.
- Exit codes, signals, stdin and working directory pass through. If something the command started keeps running in the background, keydeck stops waiting for its output about a second after the command ends.
- **Exit codes:** 64 wrong usage, 110 refused, 111 nobody answered (60 seconds), 112 nobody can be asked (locked screen, remote login), 113 no key with that name, 114 the vault can't be used, 115 no keys yet, 116 KeyDeck couldn't do it, 117 asked too often, 126 not a program, 127 not found.
- Never puts a value in arguments, files, logs or errors. No core dumps, also for the command. No debugger can attach to the app or the command. Both are signed with the hardened runtime.

## Interface for the screens (Sources/Core/DeckVault.swift)
Published:
- `deck.vault: VaultState`: `.off`, `.settingUp`, `.on`, `.trouble(String)`
- `deck.vaultTrouble: VaultTrouble?`, set together with `.trouble`: `.needsCode`, `.swapped`, `.damaged` (also when it's gone or made by a newer KeyDeck)
- `deck.plainCopies: [URL]`, filled after setup and after every unlock
- `deck.plainFile: URL?`, a plain keys file that appeared while the vault is on, and `deck.plainFileClashes: [String]`, names in both with different values, only while open
- `deck.plainFileUnread: [Int]`: lines of that file KeyDeck can't account for, only while open
- `deck.previousCopy: Date?`: the date of the version before, when the vault can't be read
- `deck.lockReason: String?`: why the last try to unlock failed. Nil after a plain cancel and after success.
- `deck.codeIsOlder: Bool`: the open vault needs a recovery code from before the newest one
- `deck.vaultUnreadNow: Bool`: in trouble only because the file can't be read right now
- `deck.saveNeedsNewCode: Bool`: a save, import or absorb was just refused with `.needsNewCode`. The screens set it back.
- `deck.keptVaults: [URL]`: vaults KeyDeck set aside, also while the vault is off
- `deck.savesSinceCopy: Int?` and `deck.lastCopyDate: Date?`: nil when no copy was ever saved, while locked and while the vault is off
- `deck.note: String?`: worth knowing, but nothing went wrong. The screens show it calmly and set it to nil. A lock clears it.

Calls:
- `beginVault() async -> Result<String, VaultError>`: the recovery code to show, grouped. Calling it again starts over with a new code.
- `finishVault(typedCode:) async -> VaultError?`: afterwards `.settingUp` means the same code can be typed again, `.off` means starting over
- `cancelVault()`
- `recover(code:) async -> VaultError?`: works whenever KeyDeck is locked, also in `.on`. `.olderCode` means the vault is an older copy that needs the code from back then. Can refuse a correct code when the vault is a forgery
- `newRecoveryCode() async -> Result<String, VaultError>`, then `confirmNewRecoveryCode(typed:) async -> VaultError?`, which asks for Touch ID, or `dropNewRecoveryCode()`. The old code works until confirmed.
- `copyRecoveryCode(_:)`: only while a code is on screen. This Mac only, concealed, cleared after a while and on quit.
- `turnOffVault() async -> VaultError?`: when `vaultIsMissing`, this starts without the vault
- `absorbPlainFile(replacing:keepingVault:) async -> VaultError?`: adds the keys the vault doesn't have. Names with different values need to be in one of the two sets.
- `acceptOlderCode()`: until KeyDeck locks. `codeIsOlder` stays true.
- `deleteCopies([URL]) -> VaultError?`: files from `plainCopies` or `keptVaults`, or `plainFile`, looked at again just before. For good, not to the Trash.
- `openPreviousCopy(code: String? = nil) async -> VaultError?`: with Touch ID, or with the code
- `saveVaultCopy(to:replacing:) -> VaultError?` (`.exists`), while open
- `useVaultCopy(from:) -> VaultError?` (`.notAVault`, `.damaged`, `.newer`, `.changed`, `.plainInUse`), also while locked. Leaves KeyDeck locked.
- `clipboardHoldsShownCode: Bool`: the clipboard still holds the code from `copyRecoveryCode`. Pasting that back proves nothing about it being saved.
- `vaultFile`, `vaultIsMissing`, `showsCode`
- `VaultError: LocalizedError` with short, plain messages and a `kind`. `.cancelled` needs no message on screen.

Demo mode exists only in test builds (`-D DEV`, which dev.sh sets) and only pretends: the same steps with made-up keys, and no vault file, chip or encryption. Test builds (`-D DEV`) show a state with `KEYDECK_VAULT=on`, `plain`, `needsCode`, `swapped`, `damaged`, `unread` or `older`.

## Tests
`./build.sh test`. The pretend chip and person are in `Tests/Vault/Pretend.swift`, outside everything that ships, and build.sh stops if any of it, or demo mode, is found in the app.

`./build.sh chip` is the only test that uses the real security chip. It never runs by itself. It uses only a throwaway key the chip just made, unaltered, with prompts switched off, and gives up after 5 seconds. **Never send the real chip an altered or foreign key, in a test or anywhere else.**
