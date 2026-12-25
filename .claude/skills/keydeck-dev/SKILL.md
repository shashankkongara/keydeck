---
name: keydeck-dev
description: Build, change, debug, test, explain or release KeyDeck, the Mac app that keeps API keys for scripts and AI agents (SwiftUI app with an encrypted vault, Touch ID, four themes and the keydeck command). Repo github.com/shashankkongara/keydeck, installed at /Applications/KeyDeck.app. Use whenever someone mentions KeyDeck, their keys app, keys.env, the vault, a recovery code, vault.keydeck, "keydeck run", Leak Radar, the Holographic, Orbit, Console or Rack theme, a key that won't show, save, test or import, or wants a new feature, service logo, design change or release of this app, even if they don't name it.
---

# KeyDeck

Read this before changing anything. Then `docs/HOW-IT-WORKS.md` for the code, `docs/LESSONS.md` for mistakes already made, `VAULT.md` before touching the vault or the command, and `DESIGN.md` before touching a view. `docs/design/` explains how each theme is made, with exact values, and how to use its look in another app.

## Where things are (24 Dec 2026, version 3.0)

| | |
|---|---|
| Repo | `https://github.com/shashankkongara/keydeck`, branch `main`, **public**. The source of truth |
| Working copy | Look for `~/Documents/Projects/keydeck`. If it isn't there, clone it. The app was first built in a temporary session folder, so don't rely on that one |
| Installed app | `/Applications/KeyDeck.app`, bundle id and settings domain `local.keydeck.app`, ad hoc signed with the hardened runtime |
| The command | `/Applications/KeyDeck.app/Contents/Helpers/keydeck`, possibly linked as `~/.local/bin/keydeck` |
| Real keys | The plain file `~/.secrets/keys.env`, or the vault in `~/Library/Application Support/KeyDeck/`. **Never read, open, print, copy or commit either.** To see which is in use, only check whether the files exist |

## Hard rules

1. Made-up keys only, in temporary folders. Never the real files, never a real provider from a test.
2. Never send the security chip altered or foreign data, and never raise a real Touch ID prompt without telling the person first. Normal tests use the pretend chip.
3. Key values never reach logs, errors, titles, accessibility text, metadata, URLs or arguments.
4. If a line or file can't be understood for certain, keep it and say so.
5. Don't quit the person's KeyDeck without need. Quit it politely, never with `pkill`, and never stop processes you didn't start.
6. Don't promise that nobody can get in. Say what the vault can't do.

## Getting a key for a task

Use the command, name only the keys the task needs, and tell the person that a prompt is coming:

```bash
keydeck run --keys GEMINI_API_KEY -- python3 main.py
```

It works with the vault and with the plain file. `keydeck list` shows names. Nothing prints a key. Exit code 110 means refused, 111 nobody answered, 112 nobody can be asked, 117 asked too often: stop and talk to the person, don't retry.

## Changing the app

1. Pull `main` and read the documents above.
2. Make the change. Core changes need a test that fails without them.
3. `./dev.sh <temp folder> shot` for a quick look with made-up keys. Check all four themes at 720x520 and 1040x720, text size 1.25, and one odd font such as Zapfino.
4. `./build.sh` (2 to 3 minutes) runs every test and builds the app. `./build.sh test` is faster.
5. For anything about the vault, also `./practice.sh`: a separate yellow-labelled app with real Touch ID and made-up keys in `~/KeyDeck Practice`.
6. For security work, ask a fresh reviewer that hasn't seen the change to attack it, and fix what it finds.
7. Update `VAULT.md`, `docs/`, `README.md` and the version in `build.sh`.

## Installing on this Mac

Build, check that `/Applications/KeyDeck.app` isn't running or quit it politely, keep a copy of the old one, replace it with `ditto`, check the signature, open it, and make sure a window appears. Compare the size and date of the keys file before and after: installing must not change it.

## Publishing

Ask first. The repo is public: search the changes for real keys, names, accounts and local paths, also in pictures and in commit history. Commit with the GitHub noreply address. After pushing, clone fresh and build it.

## Often needed

- **"There's no option to encrypt":** two KeyDecks may be open, or an old version is installed.
- **A key is missing:** look for the "needs a look" bar. The line can't be read for certain and is still safe in the file.
- **Test refuses a key:** its shape matches another service's, or it's an older format. That's on purpose.
- **Touch ID hangs or passkeys fail:** the chip service may be stuck. A restart fixes it.
- **An app stopped finding keys after the move to the vault:** it read the plain file. Give it its own copy in its settings, or start it with `keydeck run`.
- **97% CPU:** look at values written back in `MenuBarExtra`.
