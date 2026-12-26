# Lessons from building KeyDeck

Mistakes already made and facts already measured, so nobody has to learn them twice.

## Security

- **A lock in the app doesn't protect a plain file.** Touch ID on the window means little while any program can read `keys.env`. That gap is why the vault exists. Never tell anyone that nobody can get in.
- **Never send the security chip altered or foreign key data.** One changed length byte in a Secure Enclave key blob hung macOS's chip service (`ctkd`) for every program until a restart. Check a blob's hash, structure and origin before the chip sees it, and give every call a time limit.
- **The chip does enforce the person.** With `.userPresence` it refuses with LAError -1004 when nobody is asked, also for an ad hoc signed program. But any program of the same user can ask it with a prompt of its own. Only a paid developer certificate can tie the key to one app.
- **Opening isn't proof of the right vault.** Its public keys are readable, and anyone can encrypt to them, so a forged vault can open with the person's own finger and code. KeyDeck remembers a mark derived from the secret data key.
- **A new recovery code needs a new data key.** Otherwise the old code and an old copy open everything saved later.
- **A recovery code alone restores nothing.** People need the code and a copy of the vault, so saving a copy and putting it back must both be easy.
- **Never delete what you don't fully understand.** An early version deleted a stray plain file although it held lines it couldn't read. Now one unclear line keeps the file.
- **A key gets pasted in the name box.** Names are written to `CLAUDE.md` and shown in lists, so key-like names are refused everywhere and the text moves to the hidden field.
- **Services accept each other's shapes.** Without a full pattern per service, a test could have sent one company's key to another.
- **Prompts can be honest and still mislead.** `PYTHONPATH`, `BASH_ENV`, a changed `PATH` or a swapped script can turn a harmless-looking command into a thief. See `CLI/Surroundings.swift` and `CLI/Program.swift`.
- **An output filter prevents accidents, not theft.** Say so.
- **The clipboard travels.** Use `prepareForNewContents(with: .currentHostOnly)`, or Handoff takes a copied key to other devices.

## Files

- Env files in the wild have CRLF endings, `export`, comments after values, several-line private keys, `'it'\''s'`, two keys on one line and quotes that never close. Compare with a real shell on thousands of random files instead of trusting hand-picked cases.
- Shells, python-dotenv and Node disagree about unquoted values with `#`, backslashes or quotes. When they disagree, don't show a value.
- Agents edit the same file. Without a lock and a version check, 53 of 200 parallel saves survived; with them, 200 of 200.

## Swift and macOS

- **`MenuBarExtra(isInserted:)`** writes the same value back after every update. Publishing it again loops at 97% CPU. Demo builds have no menu bar item, so check the real app.
- **Hidden windows draw nothing.** SceneKit never renders its first frame while covered or on another Space, which looked like a broken theme.
- **SwiftUI re-renders hovered cards in software** if the whole card changes. Moving only the foil took the pointer cost from about 50% of a core to 18%.
- **The offline Metal compiler may be missing.** Shaders are compiled at launch with `makeLibrary(source:)`, and there's a plain fallback.
- **3D memory grows quietly.** Rack went from 515 MB to 212 MB by sizing textures to the screen, sharing them between keys, dropping CPU copies and building only the visible rows.
- **The Touch ID prompt sits at window level 1000.** It shows over native full screen and follows a change of Space, but a window at the shielding level, as some games use, hides it completely. The prompt's window belongs to `coreautha`, so its level can't be changed. Measured on macOS 27.3.
- **The Touch ID prompt takes focus,** so hiding keys on focus loss can undo a reveal that was just approved. See the comment in `App.swift`.
- **Editing sources during a build** can mix two versions of a type and crash at run time. Rebuild cleanly before hunting such a crash.
- Apple's SVG reader draws several logos wrongly, so `BrandIcons` has its own small one that refuses anything unusual.
- Password suggestions cover secure fields. `.keyField()` in `SafeFields.swift` turns off every kind of help.
- Text selection, window restoration and demo switches are easy ways to leak. All are off in the shipped app.

## Design

- One strong idea per theme, carried through lettering, sheets, empty states and motion, beats effects on top of a grid.
- Decorated headings must not hurt results. A sliced heading style made "4 copies found" look crossed out.
- "Looks right" (format) and "Works" (tested) are different claims. Keep the words apart.
- Every step that explains something needs a Back button. The first person to use the vault setup missed it at once.
- A test copy must look different from the real app. Two windows with the same name caused the only mix-up in the practice run.
- Judge real captures at the smallest window, the largest text and with odd fonts, not just the default.

## Working method that paid off

- Fix the interfaces first, then let several people or agents build at once, each owning separate files.
- Have someone who didn't build it try to break it, twice. Each round found ways to lose or leak keys that all tests had passed.
- Take a protection out and see whether a test notices.
- Before real keys: a practice run with a real finger, the real chip and made-up keys, including getting back in from a saved copy.

## Not checked yet

A second Mac, a macOS update or changed Mac password with a vault in place, `keydeck` over ssh and with a locked screen on real hardware, VoiceOver from start to finish, and a truly full disk. There has been no professional security audit.
