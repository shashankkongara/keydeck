# The KeyDeck design guide

How KeyDeck's four themes were designed and built, written so you can use the same approach, or the same looks, in another app.

| Chapter | The idea | Good starting point for |
|---|---|---|
| [Holographic](HOLOGRAPHIC.md) | Foil trading cards that catch the light | Collections, dashboards, anything with 3 to 30 items people like to see at once |
| [Orbit](ORBIT.md) | A quiet planetarium with a world for every item | Few, important items; calm apps; showing how things relate |
| [Console](CONSOLE.md) | A bright desktop device that reads cartridges | Tools people use often; choosing one item and doing something with it |
| [Rack](RACK.md) | The key wall behind an old hotel's front desk | Keepsakes, archives, warm and personal apps |

![All four themes with made-up keys](../themes.png)

Each chapter explains the look in plain words first and gives exact values and recipes after. Each ends with a prompt you can paste into an AI tool to build something new in that style.

## The method in one page

1. **Pick one physical idea, not a style.** "Dark mode with gradients" gives you decoration. "A key wall behind a hotel desk" answers hundreds of small questions: what is an item (a key), what is choosing (lifting it off the hook), what is a problem (it hangs crooked with a note), what is empty (a bare hook), what is a heading (brass letters).
2. **Let the idea do the work of the interface.** Each state gets an answer from inside the idea:

   | State | Holographic | Orbit | Console | Rack |
   |---|---|---|---|---|
   | An item | A foil card | A world | A cartridge | A key on a hook |
   | Choosing it | It tilts to you and lights up | The camera flies to it | It clicks into the reader | It lifts off the hook |
   | Showing its secret | Dots decode into text | A readout beside the world | The dot display lights up | A brass shutter slides open |
   | A problem | A clear warning on the card | A storm covers it | It sits crooked, a lamp blinks | It hangs crooked with a paper note |
   | Adding one | A card preview fills in | A world forms from dust | A label is printed | A new key is cut and hung |

3. **Keep words and controls ordinary.** The fantasy is in the material. Names, statuses and buttons stay plain, readable and in the same places people expect. A status is never shown by color alone.
4. **Carry it through everything**, or it looks like wallpaper: lettering, sheets, search, settings, the empty state, errors, the menu bar, the app icon.
5. **Judge real pictures, harshly.** Capture the running app, look at it at full size, name what looks cheap, fix it, repeat. Most of the quality came from the fourth to tenth look, not the first.

## What all four share

**Light.** Every theme has one main light and never breaks its rule: foil light follows the pointer, the sun sits in the middle, daylight falls on the device from above, an evening lamp hangs over the wall. Shadows, highlights and lettering all obey it. This does more for realism than detail does.

**Color.** The room is quiet and the items bring the color. Each service has a pair of colors taken from its brand. The theme's own palette stays small: a base, a soft text color, an accent, and colors for good, warning and bad.

**Lettering.** The app's name is drawn for each theme, with one small idea in it: a card with a keyhole as the D, a body circling the D, a key in the y, a key as the stem of the K. Headings are a calmer relative of the name. Plain text stays in a system font. When someone picks their own font, its outlines get the theme's material, so any font looks like it belongs.

**Motion.** Movement explains something: where an item went, what was chosen, that something worked. Things have weight, so they start fast and settle, often with a small overshoot. Direct responses are quick: a pressed key in Console goes down in 0.05 seconds, and its cartridge springs into the reader with a 0.36-second spring. Larger moves can take longer. Keep those rare.

**Three levels of motion.** Full is as designed. Gentle is slower and smaller. Still has no movement, and is also used when the system asks for reduced motion. Design Still on purpose: it has to look finished, not switched off.

**Energy.** Ambient animation is capped at 30 frames a second and stops when the window is hidden. The moving backgrounds of Holographic and Orbit also rest while another app is in front. Leaving a theme releases its memory.

## Building it so themes can change

- **One state, many looks.** A single object holds the data and actions. Themes only read it and call it, so a new look can't break how things work.
- **A small skin for shared panels.** Search, dialogs and settings are built once and dressed through a handful of values: surface, base, text, accent, status colors, corner radius, heading style. Settings appears in each theme without being written four times.
- **Options as data.** Each theme lists its choices (a slider, a toggle or a set of swatches) and the settings window draws them. Adding an option takes a line.
- **Four font roles**: the app name, headings, names and buttons, and code. Any installed font can arrive, so text is measured, shrunk a little and then shortened, never clipped.
- **Real sizes only.** Everything was checked at the smallest window, the largest text and with difficult fonts (Zapfino is thin and tall, Impact is wide and heavy, Menlo is a code font).

## How to work through a new app

1. **Write the brief**: who uses it, the one thing they do most, how many items they have, what can go wrong.
2. **Find three to four physical ideas** that are truly different. For each, fill in the state table above. If an idea can't answer "what does a problem look like?", it isn't strong enough.
3. **Build each as a small working screen** with sample data, not a drawing. Motion and light can't be judged in a still.
4. **Choose, or keep several** as themes if the state is kept separate.
5. **Do the lettering early.** It sets the tone for everything else.
6. **Finish the unglamorous states**: nothing yet, one item, thirty items, errors, waiting, very long names, other alphabets.
7. **Check it calmly**: contrast (at least 4.5 to 1 for text), keyboard, VoiceOver, reduced motion, the smallest window, processor and memory use.
8. **Ask someone who didn't make it** to use it without help. They'll find in a minute what you've stopped seeing.

## A prompt to start with

Paste this into an AI tool, fill in the brackets, and add the chapter for the look you want.

> Design and build the main screen of [app name], a [platform] app for [who] to [main task]. A person usually has [number] items. Each item has [name, status, main action, other actions]. Things that can go wrong: [list].
>
> Use the attached design chapter as the visual direction, but translate its idea to this app instead of copying it. First, fill in this table for the new app: what is an item, what does choosing it look like, what does a problem look like, how is something added, and what does the empty state show. Show me the table before you build.
>
> Then build it with sample data. Keep names, statuses and buttons plain and readable. Use one main light and make every shadow obey it. Draw the app's name for this idea, with one small twist in a letter. Include the empty state, one item, eight and thirty items, a problem state, and a version without motion.
>
> Capture the running screen, criticize it honestly, and improve it at least three times before showing me. Tell me what you checked and what you didn't.

## Being fair to the sources

The themes, their artwork and their lettering were made for KeyDeck and drawn in code. The service logos aren't part of the design: they belong to their owners (see [the sources](../../Icons/SOURCES.md)). For a new app, reuse the ideas, methods and recipes, and draw your own name, marks and icon.
