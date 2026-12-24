# KeyDeck 2.0 brief

KeyDeck is a Mac app that shows the API keys in an env file as a deck of cards. Version 2 should make people say "wow" and still feel instant and trustworthy.

## The idea: a deck of holographic cards
Each key is a collectible card. Tilt it with the pointer and foil light moves across it. Reveal it and the dots decode into the key. The room behind the deck is alive, picking up the color of the card you're on. One idea, done properly, rather than many effects at once.

- Dark, deep ink background; the color comes from the cards. Avoid flat purple-on-black as the whole identity: each provider's own colors lead.
- Type: SF Pro Rounded for titles, SF Mono for names and values. Few sizes. Nothing under 11 pt.
- Motion: springy, quick (under 0.4 s for anything the user waits on). Every effect has a calm version when Reduce Motion is on, and pauses when the window is hidden or inactive.
- Contrast: body text at least 4.5:1 over the moving background. Status is never color alone.
- Everything works from the keyboard and has a VoiceOver label.
- Words are plain, short and in sentence case. No jargon, no exclamation marks.

## Features
1. Holographic cards with tilt, foil, glare, decode animation
2. Live background that reacts to the hovered card and to saves
3. Command-K palette: find a key, copy, show, test, replace, add, open Leak Radar
4. Test key: asks the key's own provider whether it works, only on click
5. Smart add: paste (Command-V) or drop a .env file anywhere; services are recognized
6. Leak Radar: scan a chosen folder for copies of your keys; shows file and line, never the key
7. Menu bar: search and copy without opening the window

## Hard rules
- Key values never go to logs, print, error text, titles, accessibility labels, saved metadata, URLs or process arguments. Values on screen only while revealed.
- Network only in KeyTester, only from an explicit test, only to that key's provider.
- Views call `Deck`; they don't touch files, clipboard, network or Touch ID.
- macOS 15+, Swift 5 mode, no packages. The Metal compiler isn't installed: compile shader source at run time with `makeLibrary(source:)`, and fall back gracefully if that fails.
- Idle CPU stays low: cap animation at 30 fps and stop it when not visible.

## Working on KeyDeck
- Build and look at your changes with `./dev.sh <folder> shot`. Test builds use only made-up keys, a private clipboard and private settings.
- Never use real keys in tests, samples or pictures, and never contact a real service from a test.

# Themes and settings

KeyDeck has four themes in one app: Sources/Themes/{Holographic,Orbit,Console,Rack}. ThemeHost shows the chosen one. Sources/Core/Prefs.swift holds every setting and is shared: `Prefs.shared`, observe it with @ObservedObject. "The idea" above describes only the Holographic theme.

What every theme must do
- **Fonts.** The user can choose a typeface for four roles: title (the KeyDeck name), heading, label (service names, buttons, status) and code (env names, key values). `prefs.font(role, size, weight)` or `prefs.nsFont(...)` returns their font, or nil, which means draw the theme's own lettering. A chosen font has to look as if it belongs: keep the theme's material (foil, engraved, brass, dot matrix and so on) and apply it to the glyph outlines of the chosen font where the theme draws lettering itself. Any installed family can come back, including very wide, very thin or script ones, so measure, shrink and truncate; never clip or overlap. Titles in other alphabets must work too.
- **Text size.** Respect `prefs.scaled(_:)` or `prefs.textScale` (0.9 to 1.25) for text where the layout allows, without breaking it.
- **Motion.** Full: as designed. Gentle: slower and smaller. Still: no movement at all. Treat Still and the system's Reduce Motion the same way.
- **Names.** Show `deck.title(name)`, not `Provider.of(name).title`, wherever a saved key is named, because the user can give a key their own label. Add "Rename" (sets `deck.renaming = entry`) where the other actions are, at least in the context menu. When a label is set, the service should still be recognizable by its logo.
- **Live changes.** Every setting applies at once, without a restart, a lost selection or a flash.
- **Own options.** List about 4 to 6 choices that really change the theme's character in <Theme>Options.swift as ThemeOption values (slider, toggle or choice with color swatches), with sensible fallbacks. Settings draws them automatically. Read them with prefs.number/flag/text(option).
- **Shared panels.** ThemeHost supplies search (deck.panel == .palette), Leak Radar (.radar), the paste import sheet, rename, the error alert and Settings for all themes. Remove your own placeholders or copies of those; keep your own add, replace and delete screens. Your Find and Leak Radar buttons set deck.panel. Give the theme an obvious Settings button that calls the `openSettings` environment action.
- **Test code.** Harness and capture code goes inside `#if DEV`. dev.sh defines it; the shipped app doesn't.

Test environment: KEYDECK_THEME=orbit (and so on) picks the theme. Test builds always use made-up keys, a private clipboard and private settings. For other settings in captures, set Prefs.shared from your own `#if DEV` code.
