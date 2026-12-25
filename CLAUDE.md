# KeyDeck

Mac app for API keys, with an encrypted vault, four themes and the `keydeck` command. Read `docs/HOW-IT-WORKS.md` first, `docs/LESSONS.md` before changing anything, `VAULT.md` before touching the vault or the command, and `DESIGN.md` before touching a view. `docs/design/` has a chapter on how each theme is made.

## Rules
- Never read, open or list a person's real keys: `~/.secrets`, `~/Library/Application Support/KeyDeck`, `~/Library/Preferences/local.keydeck.vault.json`. Use made-up keys and temporary folders.
- Key values never reach logs, errors, titles, accessibility text, saved metadata, URLs or arguments.
- Network code only in `KeyTester`, only from a click on Test, only to that key's own service.
- Never send the security chip altered or foreign data. It can hang the Mac's chip service until a restart. Normal tests use the pretend chip.
- Views call `Deck`. They don't touch files, the clipboard, the network or Touch ID.
- When a file can't be understood for certain, keep it and say so. Never guess, never delete.
- Don't promise more than the code delivers.

## Commands
- `./build.sh` runs all tests and builds `build/KeyDeck.app`; `./build.sh test` runs only the tests.
- `./dev.sh <folder> shot` makes a quick build with made-up keys and captures it.
- `./practice.sh` builds a separate app for trying the vault with real Touch ID and made-up keys.

## Before you finish
- Add a test that fails without your change, and run `./build.sh`.
- Look at real captures in all four themes, at 720x520, with text size 1.25 and an unusual font.
- Update `VAULT.md`, `docs/` and `README.md` if behavior changed, and the version in `build.sh` for a release.
- Search what you publish for real keys, names and account details.
