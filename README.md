# KeyDeck

A small, good-looking Mac app for the API keys your scripts and AI agents use. It edits a plain `NAME='value'` env file, so you never have to open that file in a text editor.

![KeyDeck showing four cards with made-up keys](docs/screenshot.png)

*The keys in this screenshot are fake.*

## What it does

- Shows each key as a card, with the value hidden
- Adds, replaces and deletes keys without you worrying about quotes or formatting
- Asks for Touch ID or your Mac password before showing or copying a key
- Hides a shown key after 20 seconds, and clears a copied key from the clipboard after 45
- Warns you when a Claude, Gemini, Instagram, OpenAI or GitHub key doesn't look right (format only; it doesn't contact the service)
- Leaves comments and any lines it doesn't recognize as they were

KeyDeck has no networking code.

## Build and install

You need macOS 14 or later and Xcode or its Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/shashankkongara/keydeck.git
cd keydeck
./build.sh
cp -R build/KeyDeck.app /Applications/
```

`build.sh` runs the tests first, then builds the app and signs it for local use. The app is not notarized by Apple, so build it yourself rather than sharing the built copy.

## Where keys are stored

Keys are saved in `~/.secrets/keys.env`. KeyDeck writes the file so that only your Mac user account can read it, and creates it when you save your first key.

To use the keys in Python (after `pip install python-dotenv`):

```python
from pathlib import Path
from dotenv import load_dotenv

load_dotenv(Path.home() / ".secrets/keys.env")
```

In Node:

```bash
node --env-file="$HOME/.secrets/keys.env" app.js
```

### Telling Claude Code which keys exist

If `~/.claude/CLAUDE.md` has a line starting with `- Available names:`, KeyDeck keeps it up to date. It writes key names only, never values. Without that line, it leaves the file alone.

## What Touch ID does and doesn't protect

Touch ID guards only what KeyDeck shows and copies. **The keys file is plain text**, so any program or agent running as you can read it. That is what lets your scripts use the keys, but it means KeyDeck is not an encrypted vault. Use keys with low spending limits, and keep your most sensitive passwords in a password manager.

## Code

| File | Purpose |
|---|---|
| `Sources/KeyFile.swift` | Reads and edits the keys file |
| `Sources/Deck.swift` | Touch ID, clipboard and app state |
| `Sources/Provider.swift` | Known services and their key formats |
| `Sources/Views.swift` | The interface |
| `Tests/main.swift` | File-handling tests, using fake keys |
| `Tests/snapshot.swift` | Draws the interface with fake keys |
