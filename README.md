# KeyDeck

A Mac app for the API keys your scripts and AI agents use. It keeps them in an encrypted vault or a plain env file, locks behind Touch ID, and comes in four very different looks.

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
- **Locked until you open it** with Touch ID or your Mac password. No key is loaded before that, and KeyDeck locks again when you close it, step away, or your Mac sleeps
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

KeyDeck can keep your keys in one of two ways.

### The encrypted vault (recommended)

Turn it on in Settings > Privacy. Your keys are encrypted with a key held in your Mac's security chip, and only Touch ID or your Mac password opens them. The plain text file is removed once KeyDeck has opened the vault both ways and compared every key.

You'll get a **recovery code** during setup, and KeyDeck offers to **save a copy of the vault**. Keep both somewhere other than this Mac. If the Mac is lost or erased, you need the code *and* a copy of the vault to get your keys back. The copy is encrypted, so iCloud Drive or a USB stick is fine, but it doesn't update by itself: save a new one after you add keys.

On a new Mac, choose **Open a saved vault…** in KeyDeck and enter the code.

Scripts and AI agents ask for keys with the `keydeck` command, and you approve each time:

```bash
keydeck run --keys OPENAI_API_KEY -- python3 main.py
```

If a game or another full-screen window hides the Touch ID prompt, a KeyDeck card above everything shows what is being asked.

The program gets the keys as environment variables. When something other than a terminal reads the output, such as an AI agent, KeyDeck looks for your keys in it and hides the ones it recognizes. That prevents accidents, but a program can still disguise a key on purpose, so approve only commands you trust. It also leaves out settings that could redirect a program or run hidden code with your keys, such as `HTTPS_PROXY` and `OPENAI_BASE_URL`, and lists what it left out. Keep one with `--keep-env NAME`. [VAULT.md](VAULT.md) lists what the filter misses. `keydeck list` shows the names of your keys, and no command prints a key. Settings > Privacy can add the command to your terminal and has instructions to copy into `CLAUDE.md`.

### A plain file

Without the vault, keys are saved in `~/.secrets/keys.env`. Only your Mac user account can read the file, but that includes **every program and agent you run**.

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
- **What the vault protects:** your stored keys. A program, a backup or someone who copies the file can't read them.
- **Approve with care:** other programs can also show a Touch ID prompt and ask for the vault. Approve only when you've just done something in KeyDeck or started a command yourself.
- **What it can't do:** take back a key you've given to a program, stop harmful software that already controls your Mac, or remove old copies of the plain file from backups. If a key was in a plain file, making a new one at its service is the only complete cure.
- **What Leak Radar checks:** readable text files as they are now. It doesn't look through Git history, or in folders such as `node_modules` and `build`.

The full design is in [VAULT.md](VAULT.md). It hasn't had a professional security audit.

## Code

| Folder | Purpose |
|---|---|
| `Sources/Core` | The keys file, testing, import, Leak Radar, settings and logos |
| `Sources/Themes` | The four themes |
| `Sources/Panels`, `Sources/Settings` | Search, Leak Radar, import, menu bar and the Settings window |
| `CLI` | The `keydeck` command |
| `Tests` | Tests, using made-up keys |

`./dev.sh <folder>` makes a test build that uses only made-up keys and a private clipboard. `./practice.sh` builds a separate app for trying the vault with real Touch ID and made-up keys. [How it works](docs/HOW-IT-WORKS.md), [lessons learned](docs/LESSONS.md), the [design rules](DESIGN.md), the [design guide](docs/design/README.md) for using these looks in another app, and [files for a Claude project](docs/claude-project/README.md) explain the rest.

## Logos

Service logos belong to their owners and are shown only to identify each service. KeyDeck isn't affiliated with or endorsed by any of them. Sources and licenses are in [Icons/SOURCES.md](Icons/SOURCES.md).
