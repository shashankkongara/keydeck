# Console: a desktop device that reads cartridges

Code: `Sources/Themes/Console`. File names in brackets below are in that folder unless a path is given. Sizes are in points at a 1040 x 720 window, unless it says dots.

## 1. The idea

The window is the front of a well-made plastic device. Every saved item is a cartridge standing in a tray. Pick one and it slides into the reader, and a dot-matrix display shows what's on it. It should feel bright, solid and pleasant to press, like a real object with one job.

## 2. What you see

![The Console main screen](images/console.jpg)

- **Top strip.** The KeyDeck name set into the casing, with the y drawn as a key. Then speaker holes with a small sound switch, and four keys: Find, Leak Radar, Add key and Settings.
- **Reader.** On the left, a hollow bay holds the chosen cartridge under a pale bar, the "jaw", with a blue lamp and the word Loaded.
- **Display.** Dark glass with amber dots. It shows the name, the technical name, the logo, a row of blocks for the hidden value, and two status lines.
- **Controls.** A big blue Copy key, a sprung switch for showing the value, two small keys, and Delete under a clear cover.
- **Tray.** Cartridges stand in dark slits, each with a lamp and two or three words below. One leans, because its format looks wrong. The chosen one leaves an outline that says "In the reader".

![Two cartridges changing places](images/console-flight.jpg)

*Halfway through a change. Gemini goes back to its slot while Stripe comes up. The display has already changed.*

![A graphite casing with a green display and the delete cover lifted](images/console-dark.jpg)

*The same device in graphite, with a marigold accent and a green display. The delete cover is open.*

## 3. Building blocks

From back to front (`ConsoleDeckView.swift`):

| Layer | What it adds |
|---|---|
| Casing gradient, upper left to lower right | The curve of a lit plastic shell |
| Grain, a tiled 160-pixel picture | Stops the gradient looking like a screen |
| Seams | Divide the casing into molded parts, without boxes |
| Hollows: bay, display, slits, key wells | Say where things belong |
| Raised parts: keys, switch knob, cartridges | Say what can be pressed or moved |
| Moving cartridges | Drawn above the whole face, so they can cross any border |
| The jaw | Drawn above the moving cartridges, so a cartridge slides under it |
| Plate for adding, replacing or deleting | A separate molded part over a dimmed face |

## 4. Color and light

### One light

One lamp lights everything from the upper left. All raised and sunken parts follow it, through two shared helpers (`ConsoleTheme.swift`, `ConsoleTone.swift`):

- **Raised parts use `cast(h)`**, where `h` is the height above the surface. It draws two shadows to the lower right. The tight one has opacity 0.30, blur 0.32h and offset 0.18h, 0.34h. The wide one has opacity 0.17, blur 1.25h and offset 0.55h, 1.15h. On dark casings both are 1.7 times stronger.
- **Sunken parts use `Recess`**: an inner shadow under the upper-left edge, and a lit rim along the lower right. The rim is white at 0.95 on pale plastic and 0.15 on dark, because dark plastic throws back much less light.

Typical heights: small key 4.5, cartridge in the tray 6.5, hovered cartridge 11, cartridge in flight up to 26.5, plate 24.

Raised parts also get a thin edge that runs from white at the upper left to a faint dark at the lower right. Shadows use the casing's own `shade` color, not plain black.

A **seam** is two 1-point lines: a dark one (shade at 0.42, or 0.75 on dark casings) and the lit rim color below it.

### Casings

| | Shell: light, middle, far | Hollows: well, bay, track, slit | Print: main, soft | Shade | Keys: top, side |
|---|---|---|---|---|---|
| Cream | `F7F4EC` `EDE8DD` `E0D9CB` | `CFC7B6` `C4BBA8` `8F8673` `53493A` | `2A251E` `5A5246` | `3D2C14` | `F7F4EC` `B9AF9C` |
| Sage | `DFE7D9` `CFD9C8` `BECAB6` | `AEBBA5` `A4B29B` `74826B` `3B4634` | `1D261B` `3F4B38` | `1C2B15` | `F3F6ED` `98A78F` |
| Rose | `F8E5E0` `F0D5CF` `E3C2BB` | `D4B0A8` `CBA59C` `A0766D` `563730` | `331E1A` `623D37` | `4A1F18` | `FDF4F1` `C2998F` |
| Sky | `E1EBF3` `CFDCE8` `BCCBDA` | `AABBCB` `9FB1C3` `6E8295` `33414D` | `1A2430` `3B4A59` | `13273B` | `F4F8FB` `91A4B7` |
| Graphite | `4B4E54` `3D4045` `2F3136` | `27292D` `232529` `17181B` `111214` | `F3F1EB` `C6C4BD` | `000000` | `DFDCD4` `8D897F` |
| Midnight | `303D69` `243055` `1A2342` | `151C36` `131931` `0D1224` `090D1B` | `F0F3FC` `BCC5E0` | `00000A` | `DFE3F0` `7F88A8` |

These stay the same on every casing: label paper `FCFAF4`, dark print `2A251E`, soft print `5A5246`, danger `D3262B` with side `8C1216`. Keys and labels are always pale with dark print, so only text printed directly on the casing has to change.

### Accents and how they stay readable

| Accent | Key color | Side (36% black) | Text on the key | Lettering on cream | Lettering on graphite |
|---|---|---|---|---|---|
| Cobalt | `2442F5` | `172A9D` | white | `2442F5` | `A0ABEF` |
| Emerald | `0A7D55` | `065036` | white | `106B4A` | `8ABDA8` |
| Violet | `6D2FE0` | `461E8F` | white | `6D2FE0` | `BDA3E7` |
| Magenta | `C91A70` | `811148` | white | `B11C64` | `E29BBA` |
| Marigold | `F7B500` | `9E7400` | dark print | `725714` | `F7B500` |

Two rules do the work, so any accent fits any casing (`ConsoleTone.swift`):

1. **Text on an accent key** is white if white reaches a contrast of 4.5:1. Otherwise it's the dark print color.
2. **Accent-colored lettering on the casing** starts as the pure accent. It moves toward the casing's ink in 5% steps until it reaches 4.6:1 against both the middle and the far shell color.

The built-in check in `ConsoleHarness.swift` covers casing text, lettering, print on keys, and the two main brightness levels of display text. Its lowest result is 4.61:1.

### Displays

| Display | Glass | Dot at rest | Dot lit |
|---|---|---|---|
| Amber | `17110A` | `261B10` | `FFB432` |
| Green | `07120B` | `0E2216` | `6CFF9A` |
| Ice blue | `070E16` | `101E2C` | `A5E1FF` |
| Paper | `C9C7BA` | `D0CEC1` | `24221E` |

### Lamps

A lamp is a small ball of light: a radial gradient from white to its color, centered at 36%, 30%, with a thin dark rim and a blurred glow of the same color (`Lamp` in `ConsoleTheme.swift`).

| Meaning | Color | Behavior | Words beside it |
|---|---|---|---|
| Tested and works | `1FBF5B` | Glows | Worked 1 hr ago |
| Format is right, not tested | `74C98C` | Paler, no glow | Looks right |
| Needs a look, or testing now | `FF9D00` | Glows and blinks | Check format, Testing |
| Refused | `F03A34` | Glows | Refused |
| Unknown | gray, `E2DBCD` to `9F9584` | Unlit | Not checked |
| Information | `3F63FF` | Glows | Loaded |

A lamp in the tray always has words beside it, so color never carries the meaning alone.

### Service colors

Each service colors its own cartridge body, label pattern and a faint tint of the label paper, and nothing else. Claude is `E2673B`, Gemini `3F6DF2`, Instagram `E43C83`, OpenAI `17976F`, GitHub `454D60`, Stripe `6E52F0`. For others, the body is the service's darker color with 16% of its lighter one, and the pattern's background is the lighter color with 66% white. A generator started from the name picks the pattern, so it never changes for that name (`Look` in `ConsoleCartridge.swift`).

## 5. Lettering

**The theme's own alphabet** (`ConsoleLettering.swift`) is made of paths, as if one round cutter had engraved it. Each letter is a few straight runs on a grid: capitals 6 units tall, small letters 4, tails 2 below the line. Corners are arcs with a radius of 1.35 units. Letters are 1.95 units apart. An "h" is just `0,6 0,0` and `0,4 3.2,4 3.2,0`. One path serves both the casing and the display.

**Debossed enamel.** Headings and the name look cut into the plastic and filled with paint. Draw the same outline up to five times:

1. In the lit rim color, moved 0.6 right and 1 down. This is the far edge catching light.
2. In shade at 0.35, moved 0.35 left and 0.5 up. This is the near edge in shadow. On dark casings: 0.8, and 0.8 up.
3. For a chosen font only, a 0.4-point outline in the ink color (0.7 on dark), because its strokes may be hairlines.
4. The fill, with a slightly darker top.
5. Inside the fill, an inner shadow of black at 0.55, blur 0.8, offset 0.4, 0.8. On dark casings it's only 0.12, because shading pale enamel would swallow thin strokes.

**The name, with a key in the y** (`ConsoleWordmark`). With one unit as `u` and a pen of 1.34u:

1. Draw "Ke" and "Deck" in ink, with 0.3u and 0.45u of extra room around the y.
2. Draw the left cup of the y: down 4u, around a 1.35u corner, across 3.2u.
3. Draw its right stem 4u above the line and 4u below. That's the blade of the key.
4. Add two teeth pointing left, 2.35u and 4u below the line, 2.5u and 1.7u long. Each is 0.72 pens thick.
5. Join these shapes into one outline, so no seams show, and fill it with the accent lettering color.

**Small print** on the casing uses the system's rounded face, semibold, mostly 11 to 13 points.

**A chosen font gets the same material.** Its glyph outlines are taken from the font and drawn as enamel. In the name, the y keeps the accent color but has no teeth. Text is fitted by its real ink, not its nominal size, so swashes aren't cut off. If it's still too wide at the smallest size, the middle is shortened. On labels, the theme's own type gets narrower before it gets smaller.

![A small window with a sky casing, paper display, Futura and large text](images/console-small.jpg)

*A small window with Futura, 125% text and the paper display. The title is plotted in Futura. The small lines keep the theme's own dots, because Futura isn't readable there.*

## 6. Shapes and layout

Everything scales from one number: `s = min(width / 1040, height / 720)`, kept between 0.69 and 1.35 (`Metrics`). The smallest window is 720 x 520.

| Part | At 1040 x 720 | At 720 x 520 |
|---|---|---|
| Top strip | 50 high | 50 high |
| Side margin / gap | 26 / 20 | 18 / 14 |
| Reader row height | 212 | 174 |
| Cartridge in the reader | 190 x 177 | 142 x 132 |
| Controls column | 252 | 180 |

| Part | Corner radius |
|---|---|
| Plate | 22 |
| Bay | 17 |
| Copy key | 15 |
| Display | 14, or 11 when small |
| Small keys | 11 |
| Top strip keys | 9 |
| Slits, lamps, switch tracks | Fully round |

A well's radius is its key's radius plus 3, so the gap around the key stays even.

**The cartridge** is drawn on a 176 x 164 grid and scaled as a whole. The top corners have a radius of 13, the bottom ones 8. In order from the back:

1. The same shape in the body color with 42% black, moved 2.2 right and 3 down. This is the thickness.
2. The body, from 13% lighter at the upper left to 13% darker at the lower right, with a 1.4 edge.
3. Grip ribs, five on each side: a dark line with a thin light line beside it.
4. The contacts: a 68 x 11 dark opening `1E1912` with nine gold bars, 4.2 x 7, from `FFE7A0` to `D49A2C`.
5. The label: 154 x 112 with a radius of 6. The top 80 is the picture and the bottom 32 is the name.
6. Two molded lines near the foot, which the slot hides until the cartridge is lifted.

**The label picture** has the logo on paper tinted 7% with the body color. A band of pattern takes the right 30%. Patterns are flat shapes, like a screen print: sunrise, overlapping circles, shutter, rings, branch, Morse code, weave, stripes or blocks. GitHub gets a branch, and one Telegram key spells K E Y in Morse. A service without a logo gets the pattern across the whole picture.

**The slot** hides the lowest 15% of the cartridge. It's a dark capsule, 10 high and 12 wider than the cartridge, with a faint outline above it for an empty place.

**The problem state** rotates the cartridge 2.2 degrees counterclockwise around its lower-right corner and lifts it 6 points, as if it isn't pushed in. In the reader it sits 5 points low, so it doesn't reach the contacts.

**Fitting 1 to 30 items.** Try 5 to 12 columns and at least two rows. Keep the count that gives the widest cartridge, up to 250. Always include one Add place, and fill the rest of the grid with empty slots so the tray looks complete. If cartridges would be under 100 wide, keep them readable and scroll.

| Items | 1040 x 720 | 720 x 520 |
|---|---|---|
| 1 to 9 | 5 columns, 181 wide | 5 columns, 101 wide |
| 11 | 6 columns, 148 wide | 6 columns, 101 wide |
| 20 | 7 columns, 114 wide | 5 columns, 101 wide, scrolls |
| 30 | 7 columns, 124 wide, scrolls | 5 columns, 101 wide, scrolls |

These come from the formula with normal text size and no notice bar at the bottom.

## 7. Motion

Springs are given as duration and bounce.

| What moves | Trigger | Timing | Why |
|---|---|---|---|
| Cartridge to the reader | Choosing it | Spring 0.36 s, 0.26 | The overshoot pushes it into the contacts |
| Previous cartridge back | At the same moment | Spring 0.36 s, 0.14 | Less bounce, so the new one leads |
| Jaw opens 4 points, then shuts | 0.15 s after choosing | 0.10 s ease-out, then spring 0.22 s, 0.6 at 0.26 s | Ends the move with a click |
| Display switches on, top to bottom | New item | 0.32 s | Like a screen being redrawn |
| Value decodes | Showing it | 0.38 s | Blocks turn into characters, left to right |
| Key goes down | Press | 0.05 s, linear | Feels immediate |
| Key comes up | Release | Spring 0.26 s, 0.5 | A springy return |
| Show switch down / back | Show / hide | Spring 0.18 s, 0.15 / 0.42 s, 0.55 | Pushed firmly, then flies back |
| Delete cover, 98 degrees | Click | Spring 0.36 s, 0.3 open, 0.45 shut | A hinged lid |
| Cartridge rises 6 points | Pointer over it | Spring 0.24 s, 0.45 | Shows it can be taken |
| Cartridge sinks 18 points | Delete question appears | Spring 0.30 s, 0.4 | Already half out |
| Cartridge pops up 16, then falls | Deleted | 0.55 s, linear time, squared fall, 15 degrees | Gravity |
| Label prints in 16 steps | Saved | 0.8 s after 0.28 s | A print head moves in lines |
| Amber lamp blinks | Needs a look | 0.65 s on, 0.65 s off | Draws the eye |
| Plate rises from below | Add, replace, delete | Spring 0.34 s, 0.2 | A part placed on top |

Pressing Return holds the drawn Copy key down for 0.11 s, so the keyboard moves the real key too.

**Gentle:** springs lose their bounce and take 1.7 times as long. Lifts, leans and key travel shrink to 45%. The plate slides 40 points and fades in instead of crossing the window.

**Still, and the system's Reduce Motion:** nothing travels. The cartridge is simply in the reader, a pressed key darkens by 16%, a hovered cartridge brightens by 5%, and lamps stay lit.

## 8. How the hard parts are made

### Plastic, hollows and keys with travel

The grain is random black and white specks, at most 5% strong (13 of 255), made once and tiled at double density. Everything else is gradients and shadows that agree on one light.

A key has four parts: a well, a darker side, a cap, and the empty space the cap moves through. When pressed, the cap moves down by its full travel, the side gets shorter and the shadow almost disappears. Travel is 9 for Copy, 5 for small keys and 3 in the top strip. The code below needs macOS 15 or later.

```swift
import SwiftUI

extension View {
    /// Shadow of a part standing `h` points above the surface: a tight one and a wide one, both to the lower right.
    func cast(_ h: CGFloat, _ shade: Color, dark: Bool = false) -> some View {
        let s = dark ? 1.7 : 1.0
        return shadow(color: shade.opacity(0.30 * s), radius: h * 0.32, x: h * 0.18, y: h * 0.34)
            .shadow(color: shade.opacity(0.17 * s), radius: h * 1.25, x: h * 0.55, y: h * 1.15)
    }
}

/// A hollow: dark under its upper-left edge, a lit rim along the lower right.
struct Recess<S: InsettableShape>: View {
    var shape: S, color: Color, shade: Color, depth: CGFloat = 4, dark = false
    var body: some View {
        shape.fill(color.shadow(.inner(color: shade.opacity(dark ? 0.7 : 0.42), radius: depth, x: depth * 0.4, y: depth * 0.85))
                        .shadow(.inner(color: shade.opacity(0.30), radius: 0.8, x: 0.4, y: 0.8)))
            .overlay(shape.inset(by: -0.75).stroke(LinearGradient(colors: [shade.opacity(0.22), .clear, .white.opacity(dark ? 0.15 : 0.95)],
                                                                  startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
    }
}

/// A key with travel: a cap that sinks over a darker skirt, inside a well.
struct TravelKey: ButtonStyle {
    var top: Color, side: Color, well: Color, shade: Color, corner: CGFloat = 12, travel: CGFloat = 6
    func makeBody(configuration c: Configuration) -> some View {
        let r = RoundedRectangle(cornerRadius: corner, style: .continuous), sink = c.isPressed ? travel : 0
        return c.label.frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                r.fill(LinearGradient(colors: [top.mix(with: .white, by: 0.16), top, top.mix(with: .black, by: 0.05)], startPoint: .topLeading, endPoint: .bottomTrailing))
                r.strokeBorder(LinearGradient(colors: [.white.opacity(0.85), .white.opacity(0.15), .black.opacity(0.16)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
            }
            .padding(.bottom, travel).offset(y: sink)
            .background { r.fill(side).padding(.top, travel + sink * 0.7).cast(sink > 0 ? 1.5 : travel * 0.9, shade) }
            .padding(3).background(Recess(shape: RoundedRectangle(cornerRadius: corner + 3, style: .continuous), color: well, shade: shade, depth: 2.5))
            .animation(c.isPressed ? .linear(duration: 0.05) : .spring(duration: 0.26, bounce: 0.5), value: c.isPressed)
    }
}
```

**The sprung switch** is a knob, 42% of the track's height, over a nine-part zigzag line. The zigzag always runs from the knob to the bottom of the track, so it squashes by itself as the knob moves down. **The guarded delete** is a red key under a see-through cover. The cover turns around its top edge with `rotation3DEffect` (perspective 0.3), and only then can the red key be pressed. It shuts by itself after 6 seconds. Pressing Delete still asks once more.

### The dot-matrix display

Think of it as a tiny picture with one pixel per dot, blown up behind a sheet with round holes.

1. **Pixel grid.** One dot is 2 points wide, and always a whole number of screen pixels. The number of columns and rows comes from the room available.
2. **Draw into the grid.** Each dot has a brightness from 0 to 1: title 1, technical name 0.72, second status line 0.68, blocks 0.42, dividing line 0.25. The number of blocks comes from the space available, never from the hidden value, so it gives nothing away.
3. **Color it** from the rest color to the lit color. Enlarge it without smoothing.
4. **Mask it** with a sheet in the glass color. Each cell has a round hole with a radius of 0.46 of the cell, with soft edges.
5. **Glow.** Add a copy blurred by 3.5 points, at 0.42 strength, in a mode that only adds light. For a full-width message it drops to 0.16.
6. **Glass.** A diagonal white sheen, from 0.13 to 0.045, stops sharply at 30%.

**Its own alphabet** comes in two sizes. Small text uses a 5 x 8 dot pattern per character. Titles plot the engraved alphabet from section 5, with every point moved to a whole dot and a pen 2 to 4 dots wide.

**A logo as dots.** Draw it at four times the size, then average each 4 x 4 block into coverage and brightness. Keep dots with coverage above 0.42. Brighter parts get more lit dots, using a 4 x 4 ordered pattern (`0 8 2 10 / 12 4 14 6 / 3 11 1 9 / 15 7 13 5`), and the rest glow at 0.2. One-color logos are solid. Logos are 46 dots wide, or 27 on a small display, where there are too few dots for shading and only two levels are used.

**A chosen font as dots.** Draw the line very small and turn its coverage into brightness. The curve in the code below lifts half-covered dots and removes faint ones.

```swift
import AppKit
import SwiftUI

/// One line of any font as dot brightness, 0 to 1. `cap` is the height of a capital, in dots.
func dots(_ s: String, font name: String, cap: Int) -> (w: Int, h: Int, px: [Float])? {
    guard let probe = NSFont(name: name, size: 100), let font = NSFont(name: name, size: CGFloat(cap) * 100 / max(probe.capHeight, 30)) else { return nil }
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor.white]))
    let box = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    guard box.width > 0, box.width < 4000 else { return nil }
    let w = Int(box.width.rounded(.up)) + 1, below = max(0, Int((-box.minY).rounded(.up))), h = max(cap, Int(box.maxY.rounded(.up))) + below
    var raw = [UInt8](repeating: 0, count: w * h)
    guard let c = CGContext(data: &raw, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return nil }
    c.setAllowsFontSmoothing(false)
    c.textPosition = CGPoint(x: -box.minX, y: CGFloat(below))
    CTLineDraw(line, c)
    // Lift the half-covered dots, drop the faintest ones.
    return (w, h, raw.map { v in let a = min(1, 1.15 * pow(Float(v) / 255, 0.6)); return a < 0.28 ? 0 : a })
}

/// `frame` has one pixel per dot, colored from rest to lit. `mask` is glass-colored with a round hole per dot,
/// drawn at real screen pixels. `pitch` is a whole number of screen pixels.
struct DotScreen: View {
    let frame: CGImage, mask: CGImage, pitch: CGFloat, paper: Bool
    @Environment(\.displayScale) private var scale
    var body: some View {
        Image(decorative: frame, scale: 1).interpolation(.none).resizable()
            .frame(width: CGFloat(frame.width) * pitch, height: CGFloat(frame.height) * pitch)
            .overlay(Image(decorative: mask, scale: scale).interpolation(.none))
            .overlay(Image(decorative: frame, scale: 1).interpolation(.low).resizable().blur(radius: 3.5).opacity(paper ? 0 : 0.42).blendMode(.plusLighter))
            .transaction { $0.animation = nil }     // dots switch, they don't fade
    }
}
```

**The readability check** decides whether a chosen font may set small lines (7 dots tall) and values (7 or 14). It plots 21 test characters and refuses the font if any of these fail (`ConsoleDotType.swift`):

- Letters aren't too wide or too tall for the line.
- The stronger half of the ink averages at least 0.62 brightness, with enough bright dots per letter.
- Look-alikes still differ, such as 8 and B, 5 and S, 6 and G, a and e.
- Enough of the ink is nearly full brightness: 62% at small sizes, 42% at larger ones.

A refused font gives way to the theme's own dots. In a test run, Helvetica Neue, Monaco and PT Mono passed at 7 dots. Futura, Georgia and Menlo passed only at 14. Zapfino failed at both. Titles use any font that fits, and skip this check unless they have to be shortened.

**The paper version** swaps the roles: dark dots on a pale sheet, no glow. Dim text is strengthened with `0.36 + 0.64 * v`, because pale gray print is harder to read than dim light. The logo's shading is reversed.

### A cartridge moving into the reader

One value, `p`, runs from 0 in the slot to 1 in the reader. Everything else is worked out from it, so an interrupted move turns around smoothly.

- **Up first, then across.** Height follows `p` directly. Sideways movement waits until 12% and is done by 92%.
- **Lift** is `sin(π p)`. It adds a larger shadow, 5% size and a 3-degree lean, all greatest halfway.
- **The slot hides the foot** during the first 30%, through a mask.
- **Overshoot** past 1 becomes a short upward push into the contacts.
- **Order.** The arriving cartridge is drawn on top of the leaving one, and the jaw on top of both.

```swift
import SwiftUI

/// p runs 0 (in the slot) to 1 (in the reader). `reach` is 1, 0.45 for gentle motion, 0 for none.
struct Flight: ViewModifier, Animatable {
    var p: CGFloat
    let from: CGRect, to: CGRect, reach: CGFloat, buried: CGFloat      // buried: share of the part hidden in the slot, 0.15 here
    var animatableData: CGFloat { get { p } set { p = newValue } }
    func body(content: Content) -> some View {
        let c = min(max(p, 0), 1), lift = sin(.pi * c) * reach
        let a = min(max((c - 0.12) / 0.80, 0), 1), across = a * a * (3 - 2 * a)        // sideways starts late, ends early
        let size = (from.width + (to.width - from.width) * c) / to.width * (1 + 0.05 * lift)
        let over = p > 1 ? (p - 1) * 55 : 0                                            // overshoot is a short push, not a slide
        let x = from.midX + (to.midX - from.midX) * across
        let y = from.midY + (to.midY - from.midY) * c - over + (p < 0 ? -p * 40 : 0)
        let h = to.height * size, lip = from.minY + from.height * (1 - buried)
        let shown = p < 0.3 ? min(max((lip - (y - h / 2)) / h, 0), 1) : 1              // the slot still hides the foot
        return content                                                                 // drawn at the size of `to`
            .shadow(color: .black.opacity(0.25), radius: 6.5 + 20 * lift, x: 2 + 10 * lift, y: 4 + 20 * lift)
            .mask(alignment: .top) { Rectangle().padding(.horizontal, -90).padding(.top, -90).padding(.bottom, shown < 1 ? to.height * (1 - shown) : -140) }
            .scaleEffect(size)
            .rotationEffect(.degrees(Double(lift) * (to.midX < from.midX ? -3 : 3)))
            .position(x: x, y: y)
    }
}
```

### Click sounds made in code

There are no sound files. Each click is a few fading tones plus a very short burst of noise (`ConsoleClick.swift`). They play at 0.35 volume, only if switched on. They are off by default.

| Sound | Tones: Hz, decay, level | Noise: level, decay | Length |
|---|---|---|---|
| Key down | 190, 60, 0.55 and 1150, 170, 0.22 | 0.40, 420 | 0.09 s |
| Key up | 320, 90, 0.30 and 2100, 260, 0.16 | 0.25, 600 | 0.06 s |
| Cartridge docks | 110, 34, 0.75 and 430, 80, 0.30 and 1700, 210, 0.16 | 0.45, 260 | 0.16 s |
| Switch, cover | 720, 150, 0.35 and 2900, 330, 0.16 | 0.35, 700 | 0.05 s |

```swift
import Foundation

/// A mono 16-bit WAV: ringing tones (Hz, decay per second, level) plus a burst of soft noise.
func click(tones: [(Double, Double, Double)], noise: Double, noiseDecay: Double, length: Double) -> Data {
    let rate = 44_100.0, n = Int(rate * length)
    var low = 0.0, pcm = Data(capacity: n * 2)
    for i in 0..<n {
        let t = Double(i) / rate
        low += 0.45 * (Double.random(in: -1...1) - low)                      // simple low-pass filter
        var v = low * noise * exp(-t * noiseDecay)
        for (f, decay, level) in tones { v += level * exp(-t * decay) * sin(2 * .pi * f * t) }
        v *= min(1, Double(i) / 20) * min(1, Double(n - i) / 200)            // no pop at either end
        withUnsafeBytes(of: Int16(max(-1, min(1, v)) * 30_000).littleEndian) { pcm.append(contentsOf: $0) }
    }
    var d = Data()
    func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
    func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
    d += Data("RIFF".utf8); u32(36 + pcm.count); d += Data("WAVEfmt ".utf8); u32(16); u16(1); u16(1)
    u32(44_100); u32(88_200); u16(2); u16(16); d += Data("data".utf8); u32(pcm.count)
    return d + pcm
}
// Key down: click(tones: [(190, 60, 0.55), (1150, 170, 0.22)], noise: 0.40, noiseDecay: 420, length: 0.09)
```

## 9. Performance

`docs/LESSONS.md` and `DESIGN.md` have no measured numbers for Console. For this chapter, an unoptimized test build with 8 items was left idle for 20 seconds with a lamp blinking. It used about 0.3% of one processor core and 165 MB of memory. That is one reading, not a benchmark.

What keeps it light:

- Nothing redraws all the time. There is no 3D and no shader.
- Lamps blink by a timer every 0.65 s, and stop when the window is hidden.
- The display redraws only when its content changes, about 30 times a second during the two short effects, and when the countdown changes, once a second.
- The grain, dot mask, logos, plotted lines and glyph outlines are made once and reused, with limits on the larger stores.

## 10. Mistakes to avoid

- **Shadows from different directions.** Use only the two helpers. One stray shadow breaks the object.
- **Strengthening the grain past its limit.** Opacity here is the slider times 1.7, and opacity stops at 1. In test pictures the slider changed nothing visible between 0.6 and 1. For a rougher surface, raise the strength inside the grain picture.
- **Fading the dots.** Dots switch. Turn off inherited animation on the display.
- **Dots that aren't whole screen pixels.** They shimmer and look uneven. Round the dot size first.
- **Trusting any font at 7 dots.** Many turn to mush, so test them.
- **Shading pale enamel on dark plastic** as strongly as dark enamel on pale. Thin strokes vanish.
- **Letting overshoot slide the cartridge past the reader.** Turn it into a small push.
- **Covering printed words.** A cartridge with a problem sits 5 points lower in the reader and hides the top of "Rename" at the default size. Leave more room there.
- **Mixing up "Looks right" and "Worked".** One is only a format check, the other a real test. The lamps differ too.
- **Judging only the default view.** Check the smallest window, the largest text and odd fonts (`docs/LESSONS.md`).

## 11. Use it in another app

**Keep:** one light, raised and sunken parts with a meaning, one reader for one chosen item, a display that tells you what's loaded, and words beside every lamp.

**Change:** the shape of the cartridge, the engraved letter in the name, the label patterns, the casing and accent, and what the largest key does.

**Don't copy:** service logos without permission, the KeyDeck name or its key-shaped y. Leave out the guarded cover where nothing serious can be lost.

| Part | Music library | Budget app | Habit tracker |
|---|---|---|---|
| Cartridge | An album, as a cassette with a cover | An account or envelope | A habit |
| Label pattern | Made from the album's name | One per spending category | One per habit |
| Reader | A tape deck | A card reader | A stamping machine |
| Display | Track, time, level bars | Balance and what's left | Streak and the last 7 days |
| Big key | Play | Add spending | Done today |
| Sprung switch | Hold to preview | Show or hide amounts | Skip today |
| Guarded cover | Remove an album | Close an account | Reset a streak |
| Lamps | Downloaded, missing | On track, close, over | Done, due, missed |
| Leaning cartridge | File not found | Over budget | Missed yesterday |
| Letter in the name | A letter with a tape reel | A letter with a coin slot | A letter with a check mark |

## 12. A ready-to-paste prompt

> Build the main screen of a [music library] app as the front of a well-made plastic desktop device. Use SwiftUI, light casing, no pictures of plastic: draw everything with shapes, gradients and shadows.
>
> One light from the upper left. Casing gradient #F7F4EC to #EDE8DD to #E0D9CB with fine grain (at most 5%). Text #2A251E, soft text #5A5246, shadow color #3D2C14, accent #2442F5. A part standing h points high casts two shadows: opacity 0.30, blur 0.32h, offset (0.18h, 0.34h), and opacity 0.17, blur 1.25h, offset (0.55h, 1.15h). Hollows have an inner shadow at the upper left and a white rim at the lower right. Divide areas with seams, one dark and one light line.
>
> Layout at 1040 x 720: a 50-point top strip, then a 212-point row with a reader bay (cartridge 190 x 177), a dot-matrix display, and a 252-point control column with one large accent key. Below, a tray of cartridges in dark slits, 5 or more columns, scrolling below 100 points wide.
>
> Cartridges are 176 x 164 with gold contacts, grip ribs and a paper label holding a picture, a band of flat pattern and the name. The slot hides the lowest 15%. An item with a problem leans 2.2 degrees.
>
> Choosing one moves it into the reader: spring 0.36 s, bounce 0.26, up first and then across, with a growing shadow, ending in a small push. The old one returns at the same time.
>
> Display: 2-point round dots, #FFB432 on #17110A, unlit dots #261B10, soft glow, no smoothing, no fading. Keys sink in 0.05 s and spring back in 0.26 s.
>
> Lamps always have words beside them. Keep text contrast at 4.5:1 or more. Support the keyboard, VoiceOver and Reduce Motion, where nothing travels. Make it work at 720 x 520.
