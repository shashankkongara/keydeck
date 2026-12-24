# KeyDeck

A Mac app for the API keys your scripts and AI agents use. It edits a plain `NAME='value'` env file, so you never have to open that file in a text editor, and it comes in four very different looks.

![The four KeyDeck themes with made-up keys](docs/themes.png)

*All keys in the pictures are made up.*

## Four themes

| Theme | What it's like |
|---|---|
| **Holographic** | Foil trading cards that tilt and catch the light |
| **Orbit** | A quiet planetarium with a world for every key |
| **Console** | A bright desktop device that reads your keys from cartridges |
| **Rack** | The key wall behind an old hotel's front desk |

Switch in Settings (⌘,). Each theme has its own options, and you can choose any font on your Mac for the app name, headings, buttons and keys, along with text size and how much things move.

## What it does

- **Add, replace, rename and delete keys** without worrying about quotes or formatting
- **Show or copy a key** after Touch ID or your Mac password. Shown keys hide again, and copied keys clear from the clipboard and stay on this Mac
- **Test a key** with its own service to see whether it still works
- **Recognize services**: more than 80 are known, most with their logo
- **Paste or drop** a key or a whole `.env` file to import it
- **Find anything** with ⌘K, or copy a key from the menu bar
- **Leak Radar** checks a folder you choose for exact copies of your keys, and shows the file and line but never the key

## Build and install

You need macOS 15 or later and Xcode or its Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/shashankkongara/keydeck.git
cd keydeck
./build.sh
cp -R build/KeyDeck.app /Applications/
```

`build.sh` runs the tests, then builds the app and signs it for use on your own Mac. The app isn't notarized by Apple, so build it yourself rather than sharing the built copy.

## Where keys are stored

Keys are saved in `~/.secrets/keys.env`. KeyDeck writes the file so that only your Mac user account can read it, and creates it when you save your first key.

In Python (after `pip install python-dotenv`):

```python
from pathlib import Path
from dotenv import load_dotenv

load_dotenv(Path.home() / ".secrets/keys.env")
```

In Node:

```bash
node --env-file="$HOME/.secrets/keys.env" app.js
```

KeyDeck never guesses. If it can't be sure how to read or change a line, such as two keys on one line or a quote that never closes, it leaves the line alone and tells you which one needs a look. Keys that run over several lines can't be added or imported in the app.

### Telling Claude Code which keys exist

If `~/.claude/CLAUDE.md` has a line starting with `- Available names:`, KeyDeck keeps the list on it up to date. It writes key names only, never values.

## Privacy and security

- **Going online:** KeyDeck connects to the internet only when you click Test, and sends that key only to its own service. Services that can't be checked harmlessly have no Test button.
- **What Touch ID protects:** only what KeyDeck shows and copies. **The keys file is plain text**, so any program or agent running as you can read it. That is what lets your scripts use the keys, but it means KeyDeck is not an encrypted vault. Use keys with low spending limits, and keep your most sensitive passwords in a password manager.
- **What Leak Radar checks:** readable text files as they are now. It doesn't look through Git history, or in folders such as `node_modules` and `build`.

## Code

| Folder | Purpose |
|---|---|
| `Sources/Core` | The keys file, testing, import, Leak Radar, settings and logos |
| `Sources/Themes` | The four themes |
| `Sources/Panels`, `Sources/Settings` | Search, Leak Radar, import, menu bar and the Settings window |
| `Tests` | Tests, using made-up keys |

`./dev.sh <folder>` makes a test build that uses only made-up keys and a private clipboard. `DESIGN.md` has the design rules.

## Logos

Service logos belong to their owners and are shown only to identify each service. KeyDeck isn't affiliated with or endorsed by any of them. Sources and licenses are in [Icons/SOURCES.md](Icons/SOURCES.md).
