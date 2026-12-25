# Holographic: foil trading cards over a living background

Values were checked against the code in `Sources/Themes/Holographic`. File names in brackets say where each one lives. Sizes are in points.

## 1. The idea

Every key is a collectible foil card. Move the pointer and the card tilts, light slides across the foil, and the room behind takes on that card's color. It aims for the pleasure of turning a rare card in your hand, while the app still feels instant and trustworthy.

It is one idea done properly, not many effects at once (`DESIGN.md`). The color comes from the cards, and everything else stays dark and quiet.

## 2. What you see

![The Holographic main window: eight foil cards over a dark aurora, with the Telegram API ID card lit](images/holographic.jpg)

- **Top left:** the KeyDeck name in silver foil. Its D is a card with a keyhole, and two more cards fan out behind it. The number of keys sits below.
- **Top right:** search, Leak Radar and settings on dark glass, then one bright white button, Add key.
- **Middle:** the deck. Each card has an age badge, a large logo, a name, the variable name, a dark window of dots, a status and its buttons.
- **The lit card:** Telegram API ID in the picture. It leans, a rainbow streak crosses it, its edge brightens and it glows.
- **Behind:** slow curtains of light in dark ink.
- **Bottom:** a promise about privacy and two keyboard hints. The strip under it belongs to the app, not to this theme.

## 3. Building blocks

From back to front:

| Layer | What it adds | File |
|---|---|---|
| Still ink | Plain gradients, seen until the shader is ready or if it fails | `Aurora.swift` |
| Aurora | Smoke, three curtains of light, film grain | `Aurora.swift`, `Shaders.swift` |
| Card shadow and glow | Drawn in a 22-point margin around each card | `Shaders.swift` |
| Card stock | Near black, with the service's first color at the top left and second at the bottom right | `Shaders.swift` |
| Engraving | Fine banknote lines that catch light | `Shaders.swift` |
| Foil | Broad color bands, one rainbow streak, tiny glints, soft glare | `Shaders.swift` |
| Frame and rim | A 3-point foil frame and a thin lit edge | `Shaders.swift` |
| Artwork | A dark pool, a ring of the service's color, the logo with a shadow | `KeyCard.swift` |
| Content | Text, the value window and the buttons | `KeyCard.swift` |
| Burst | Flecks of foil after a save or a successful test | `Holo.swift` |

The card surface, from stock to rim, is one picture made by one shader. The text on top is ordinary, sharp interface text.

## 4. Color and light

### Fixed colors

| Use | Value |
|---|---|
| Ink, for dark glass and text on bright buttons | `#0C0E16` |
| Form background | `#151823` |
| Shared panel background | `#10121C` |
| Good, warning, bad | `#74E3B5`, `#FFC871`, `#FF9A90` |
| Main button | white to `#D9DEEA`, top to bottom |
| Secondary text | white at 68% |
| Variable names, status details | white at 78%, 74% |
| Links and selection in panels | `#8FE3FF` |
| Panel iridescence | `#8FE3FF`, `#A9B4FF`, `#FFB1D2`, `#FFD9A0` |
| Lettering silver | `#EDF2FF` |
| Lettering foil hues | `#FF99D6`, `#FFCC7A`, `#8FFFCC`, `#75D6FF`, `#B8A8FF` |

(`DeckTheme.swift`, `Skin.swift`, `DeckLettering.swift`)

### Background choices

| Choice | Two colors |
|---|---|
| Follow the card (default), when no card has been lit | `#29A89E`, `#3357CC` |
| Aurora | the same two, always |
| Dusk | `#F08A5D`, `#8A3FA8` |
| Deep ink | `#3A4866`, `#2A2F4A`, smoke only, no curtains |

(`HoloOptions.swift`)

### Service colors

Each service has **two colors: a light one and a deep one**. That pair is all a card needs. Some examples from `Provider.swift`:

| Service | Light | Deep |
|---|---|---|
| Claude | `#F0A070` | `#C8553D` |
| Gemini | `#6FA8FF` | `#3D5BE0` |
| Instagram | `#F9A03F` | `#D6336C` |
| OpenAI | `#4FD1A5` | `#15805F` |
| GitHub | `#9AA5B8` | `#4A5468` |
| Stripe | `#9A93FF` | `#5046D8` |

The pair colors the stock, foil, engraving, frame, glow, sparks and background. The light color also fills the Copy button and the eye. Text on a tinted button turns dark or white, depending on the button's brightness.

Yellow and orange turn brown when darkened. Before shading, warm colors lose up to 62% of their green, so they glow like embers instead (`LookMetal.swift`).

### Where the light comes from

- **On a card at rest,** the light waits beyond the top left corner, at (-0.75, -1.0), where 1 is half the card's size.
- **On a lit card,** it sits over the pointer. The rim facing it is brightest.
- **On lettering,** it follows the pointer across the whole window. It rests at 30% across, 35% down.

The card's shadow is black at up to 42%, dropped 5 points and fading over about 8. The glow fades over about 9 points and rises from 5% to as much as 47% strength when lit, most on the side facing the light.

### How text stays readable on foil

1. **The foil has a brightness limit.** However strong the light, the surface is bent toward a luminance of 0.056 without changing hue. The background's limit is 0.054.
2. **The brightest parts keep out of the way.** The frame and rim may pass the limit, but they lie in the outer 5 points, where there is no text. Glints appear only toward the right of the card and are tiny.
3. **The value has its own window,** filled with black at 55%.
4. **Status always has a symbol and a word,** never color alone.

At the foil's limit, contrast works out to 9.9:1 for white, 5.6:1 for text at 68%, 6.3:1 for good, 6.5:1 for warning and 4.9:1 for bad. The brief asks for at least 4.5:1. The colored ring behind the logo is added on top of this limit, so check names near it when an item's color is very pale.

## 5. Lettering

![The wordmark, a stacked-foil heading and a calm heading, with the pointer on the left and on the right](images/holographic-lettering.jpg)

All of it is outlines filled with a gradient (`DeckLettering.swift`). The gradient is mostly silver and breaks into color around the light.

### The wordmark

Draw it on a grid where capitals are 100 units tall and small letters 70. Straight stems and arcs are 22 thick.

1. Draw K, e, y, e, c and k from simple straight pieces and thick arcs.
2. Draw the D as a card, 86 wide and 100 tall. Round its left corners by 9 and its right corners by 46.
3. Cut a keyhole: a circle 32 wide, 25 from the left and 22 from the top, joined to a wedge that widens down to 78.
4. Copy the card twice. Shift the copies 9 and 18 to the right. Turn them 7 and 14 degrees around a point just below the D's bottom left corner.
5. Cut each front card out of the ones behind, with a 4.5-unit dark slit around it.
6. Fill each piece with foil at a different phase. The front D gets its own full gradient, so it's the most colorful. The back cards are 92% and 80% opaque.

In the header, capitals are 24 points tall and the name is about 145 wide.

### Headings

- **Foil headings** are for forms and the empty deck. The system font, heavy and expanded, sits on one sheet of colored foil, or two from 26 points up. Each sheet shows at the lower right with a dark slit between.
- **Calm headings** are for card names and results. Plain white, bold and slightly wide. Only the foot of the first letter takes the service's color, below a line that rises 14 degrees. They never follow the light, so a full deck stays still.

Smaller text uses the plain system font. Variable names and values use its monospaced design.

### A chosen font gets the same material

1. Turn the font's letters into outlines.
2. Scale it so its capitals match the theme's, 0.705 times the size. Stay between 80% and 125%.
3. Fit it in a line box 1.25 times the size. Move the baseline if swashes would leave the box.
4. Stack the same foil. If the average stroke is thinner than 7.5% of the size, skip the sheets, because behind hairlines and scripts they are only noise.
5. When space is tight, shrink to 72% at most, then shorten with an ellipsis.
6. Emoji have no outline, so draw such a line as normal white text.

## 6. Shapes and layout

| Part | Value |
|---|---|
| Window | 1040 × 720 at first, 720 × 520 at least |
| Card shape | height is 1.36 times the width, corner radius 22 |
| Gap between cards, side margin | 18, 26 |
| Padding inside a card | 16 on cards 250 wide or more, otherwise 12 |
| Card name | 22 on wide cards, otherwise 18 |
| Variable name, status, detail | 11, 12, 11 |
| Logo | up to half the card's width |
| Value window | at least 36 or 32 tall, radius 10 |
| Buttons | capsules, 34 tall. Test is 26 |
| Keyboard focus ring | white, 2.5 thick, 6 outside the card, radius 27 |
| Footer | 38 tall |
| Forms | radius 20, padding 26, up to 712 wide |

(`DeckLayout.swift`, `KeyCard.swift`, `DeckView.swift`, `DeckTheme.swift`, `KeySheets.swift`)

### Grid rules

1. Try every number of columns and keep the one that gives the biggest cards.
2. Cap the width at 286, or 310 for three cards or fewer.
3. If the best width is under 196, stop fitting. Use as many columns as fit at 196, let cards grow to 250, and scroll.
4. Center every row, so a short last row reads as a hand of cards.

| Items | What happens |
|---|---|
| 0 | A fan of five sample cards, a heading and two buttons |
| 1 or 2 | The cards, plus a dashed place that says "Add a key" |
| 3 to about 8 | All cards fit a default window |
| About 9 to 30 | Four columns that scroll at the default size, three at the smallest |

Where fitting ends depends on the space left. In the picture, the strip at the bottom is enough to make eight cards scroll. A Small setting starts at 178 and a Large one at 262. The deck fades over 12 points at its top and bottom edges.

In a narrow header, search shrinks first and Leak Radar becomes a symbol. Then search does too, then Add key.

## 7. Motion

![Six moments of the decode effect, and the foil burst at three times](images/holographic-moments.jpg)

| What moves | Trigger | Full motion | Why |
|---|---|---|---|
| Card tilt, up to 7° | Pointer moves | Interactive spring, response 0.22, damping 0.78 | Feels held in the hand |
| Card growth, 1.8% | Pointer enters | Same spring | Lifts it from the deck |
| Card settling | Pointer leaves | Spring, response 0.5, damping 0.55 | A small wobble |
| Card lit by keyboard, leaning (-0.22, -0.42) | Arrow keys | Spring, response 0.4, damping 0.68 | Foil still catches light |
| Background color | A card is lit | Closes the gap at rate 3.2 per second, about 95% in 0.9 s | The room follows the card |
| Background swell | Save, import, passed test | Held 0.45 s, rises at rate 9, falls at 1.6. One ring travels out for 2.4 s | A shared "it worked" |
| Dealing in | The deck appears | Spring 0.42 s, bounce 0.22, 0.028 s apart up to the twelfth card | A deck being dealt |
| Decode | Show key | 0.5 s, ease out | Dots become the key |
| Hiding | Hide key | 0.16 s, ease in | Hiding should be quick |
| Foil burst, 64 flecks | A key changes, or a test passes | 1.25 s | A small reward |
| Grid changes | Add, delete, resize | Spring 0.35 s, bounce 0.15 or 0.1 | Cards slide to new places |
| Empty deck fans open | Appears | Spring 0.55 s, bounce 0.3, after 0.1 s | Shows the idea at once |
| Form | Opens | 0.2 s, from 97% size | Quick and quiet |

**Dealing in:** each card starts in a pile below the middle of the window, at 70% size, invisible and turned by -18, -9, 0, 9 or 18 degrees. The twelfth card starts 0.31 s after the first, and later cards start with it.

**The burst:** flecks are spread evenly around a circle with some jitter, so they never clump. Distance is `reach × speed × (1 - e^(-4.2t))`, with a fall of `70t²` points. Each fleck is a small diamond whose width follows `|cos(turn)|`. It flashes white when it faces you, at `|cos(turn)|^8`. Reach is 48% of the card's longer side, at most 260.

### Calm versions

| | Gentle | Still, or the system's Reduce Motion |
|---|---|---|
| Tilt | Half the angle, slower, no wobble | None. The card only lights to 35%, over 0.2 s |
| Background | 45% speed, half the swell | Frozen. Colors still fade, then it stops |
| Decode | 0.8 s | Instant |
| Dealing in | 45% of the distance, no bounce | A 0.2 s fade |
| Burst | A soft glow, no flecks | The same soft glow |
| Lettering light | Follows the pointer | Stays in place |

## 8. How the hard parts are made

The code below is shortened from the theme and was compiled on its own. What the shaders, the decode and the lettering draw was compared with the original. Shader colors are linear, not sRGB.

### The foil card

![Foil at rest and with the pointer left, middle and right, then four other engravings](images/holographic-foil.jpg)

In plain words: the shader knows two things, where the pointer is (`tilt`, from -1 to 1 each way) and how lit the card is (`lift`, from 0 to 1). It builds the card in this order:

1. **Stock.** Near black, with a soft wash of each color in opposite corners.
2. **Engraving.** Rings around the top right corner that ripple into petals. Each line shines only where it runs the right way for the light, like the shine on a disc. The pattern slides 5 points against the tilt, so it seems to lie under a clear layer.
3. **Bands.** Diagonal stripes whose position shifts by `0.55 × tilt.x + 0.30 × tilt.y`. Their hue is the card's own two colors, turned a little around the wheel.
4. **One narrow rainbow.** Only here does the full spectrum show, so it stays special.
5. **Glare,** a soft spot under the pointer.
6. **The brightness limit.** Everything so far is held down for the text.
7. **Frame, rim and glow,** added after the limit.

Helpers first:

```metal
#include <metal_stdlib>
using namespace metal;
struct FoilIn { float4 frame, state, a, b; };  // size, radius, margin | tilt x and y, lift, pixels per point | two linear colors

static float card(float2 c, float2 h, float r) { float2 q = abs(c) - h + r; return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r; }
static float3 spectrum(float x) { float3 c = 0.5 + 0.5 * cos(6.28318 * (x + float3(0, 0.33, 0.67))); return c * c; }
static float3 shift(float3 a, float3 b, float x) {   // the item's two colors, turned around the color wheel as x changes
    float3 c = mix(a, b, 0.5 + 0.5 * cos(6.28318 * x)); float top = max(max(c.r, max(c.g, c.b)), 1e-4), k = 0.57735;
    float red = saturate((c.r - max(c.g, c.b)) / top * 1.6), green = saturate((c.g - max(c.r, c.b)) / top * 1.6);
    float t = sin(6.28318 * x * 0.7 + 0.6) * mix(0.80, 0.50, max(red, green)) - 0.42 * red + 0.48 * green;
    return max(c * cos(t) + cross(float3(k), c) * sin(t) + k * dot(float3(k), c) * (1 - cos(t)), 0.0) * 1.25 + spectrum(x * 0.9) * 0.10;
}
static float petals(float2 p) {
    float r = length(p), th = atan2(p.y, p.x), swell = min(r * 0.085, 13.0);
    return (r + swell * sin(th * 12 + r * 0.045) + swell * 0.35 * sin(th * 20 - r * 0.06)) / 5.5;
}
// Boosts the color a little, then bends brightness toward a limit without changing the hue.
static float3 ceiling(float3 c, float top, float vivid) {
    float3 eye = float3(0.2126, 0.7152, 0.0722); c = max(mix(float3(dot(c, eye)), c, vivid), 0.0);
    float l = max(dot(c, eye), 1e-5), knee = top * 0.45;
    return l < knee ? c : c * ((knee + (top - knee) * (1 - exp(-(l - knee) / (top - knee)))) / l);
}
```

Then the card. It writes to a buffer that becomes a picture:

```metal
kernel void foil(device uint *out [[buffer(0)]], constant FoilIn &u [[buffer(1)]], constant uint &width [[buffer(2)]], uint2 id [[thread_position_in_grid]]) {
    float2 size = u.frame.xy, mid = size / 2, tilt = u.state.xy; float margin = u.frame.w, lift = u.state.z, scale = u.state.w;
    uint2 px = uint2(round((size + 2 * margin) * scale)); if (id.x >= px.x || id.y >= px.y) return;
    float2 pos = (float2(id) + 0.5) / scale - margin, uv = pos / size, c = pos - mid; float3 A = u.a.rgb, B = u.b.rgb;
    float d = card(c, mid, u.frame.z), in = -d;
    float2 light = mix(float2(-0.75, -1.0), tilt * 0.95, lift) * mid;   // over the pointer, or waiting past the top left
    float3 H = normalize(normalize(float3(light - c, 0.42 * size.x)) + float3(-tilt * 0.30, 1));
    float3 col = float3(0.005, 0.0056, 0.009) + A * 0.060 * exp(-2.1 * length((uv - float2(0.02, 0)) * float2(1, 0.75)))   // stock
               + B * 0.075 * exp(-2.4 * length((uv - float2(1, 1.05)) * float2(1, 0.8)));
    float2 rose = pos - size * float2(0.97, 0.06) + tilt * 5; float e = petals(rose);   // engraving
    float2 g = float2(petals(rose + float2(0.4, 0)) - e, petals(rose + float2(0, 0.4)) - e) / 0.4; float slope = max(length(g), 1e-3);
    float line = 1 - smoothstep(0.18, 0.18 + 1.3 / scale, abs(fract(e) - 0.5) / slope), across = dot(float2(-g.y, g.x) / slope, H.xy) * 2.1;
    float gleam = pow(saturate(1 - across * across), 8.0); float3 hue = shift(A, B, dot(g / slope, H.xy) * 1.5 + length(rose) * 0.004);
    col += (line * hue * (0.030 + gleam * (0.12 + 0.55 * lift)) + hue * gleam * (0.008 + 0.050 * lift)) * exp(-pow(length(rose) / (size.x * 0.62), 2.0));
    float s = dot(uv - 0.5, float2(1.05, 0.55 * size.y / size.x + 0.25)) - tilt.x * 0.55 - tilt.y * 0.30 + 0.05 * sin(uv.y * 5 + uv.x * 3 + tilt.x * 1.5);
    col += shift(A, B, s * 1.35 + 0.1) * pow(0.5 + 0.5 * cos(6.28318 * s * 1.35), 6.0) * (0.016 + 0.150 * lift);  // bands
    col += spectrum((s - 0.16) * 4.2 + 0.05) * exp(-pow((s - 0.16) / 0.085, 2.0)) * (0.006 + 0.085 * lift);   // one rainbow streak
    float2 near = (c - light) / (0.5 * size.x); col += mix(float3(1), A, 0.45) * exp(-dot(near, near) * 2.6) * 0.050 * lift;  // glare
    col = ceiling(col, 0.056, 1.25);   // text stays readable
    float facing = saturate(0.5 + 0.5 * dot(normalize(c / mid), normalize(light + 1e-3)));   // frame and rim, above the limit
    col += step(1.4, in) * step(in, 4.4) * mix(shift(A, B, tilt.x * 0.4), spectrum(atan2(c.y, c.x) / 3.14159), 0.4) * (0.035 + pow(facing, 3.0) * (0.09 + 0.42 * lift));
    col = mix(col, mix(A, float3(1), 0.55) * (0.05 + pow(facing, 4.0) * (0.30 + 0.65 * lift)), 1 - smoothstep(0.7, 1.5, in));
    float3 rgb = select(1.055 * pow(saturate(col), 1 / 2.4) - 0.055, col * 12.92, col <= 0.0031308);
    float glow = (0.05 + 0.42 * lift * (0.45 + 0.55 * facing)) * exp(-max(d, 0.0) / 9) * smoothstep(margin, margin * 0.45, max(d, 0.0));
    out[id.y * width + id.x] = pack_float_to_unorm4x8(mix(float4(pow(A, 1 / 2.2) * glow, glow), float4(rgb, 1), 1 - smoothstep(-0.75 / scale, 0.75 / scale, d)));
}
```

This version leaves out the glints, the brushed texture, the dark hairline inside the frame, the drop shadow and the dithering. The original also has four more surfaces: waves, rays, diamonds and plain. The Foil setting multiplies bands and streak by 0 to 2.

The tilt is a small wrapper. `surface` must be an animatable view that draws the foil from the two values:

```swift
struct Tilts<Surface: View>: ViewModifier {
    var maxTilt = 7.0
    @ViewBuilder let surface: (CGPoint, Double) -> Surface   // tilt -1...1, lift 0...1: draw only the foil from these
    @State private var pointer: CGPoint?
    @State private var size = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        let tilt = still ? .zero : pointer ?? .zero, lift = pointer == nil ? 0 : still ? 0.35 : 1
        content
            .background { surface(tilt, lift).allowsHitTesting(false) }
            .rotation3DEffect(.degrees(-tilt.y * maxTilt), axis: (1, 0, 0), perspective: 0.45)
            .rotation3DEffect(.degrees(tilt.x * maxTilt), axis: (0, 1, 0), perspective: 0.45)
            .scaleEffect(still ? 1 : 1 + 0.018 * lift)
            // Track the pointer on the flat frame, outside the tilt, or the card chases its own edge.
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let p):
                    guard size.width > 0, size.height > 0 else { return }
                    let next = CGPoint(x: min(max(p.x / size.width * 2 - 1, -1), 1), y: min(max(p.y / size.height * 2 - 1, -1), 1))
                    withAnimation(still ? .easeOut(duration: 0.2) : .interactiveSpring(response: 0.22, dampingFraction: 0.78)) { pointer = next }
                case .ended:
                    withAnimation(still ? .easeOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.55)) { pointer = nil }
                }
            }
    }
}
```

### The aurora that follows a card

In plain words: smoke is noise bent by more noise. In front of it hang three curtains, each with a bright wavy hem and rays that fade as they rise. The hem takes the first color, and the height takes the second.

```metal
static float hash(float2 p) { float3 q = fract(float3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
static float noise(float2 p) {
    float2 i = floor(p), f = fract(p); f = f * f * f * (f * (f * 6 - 15) + 10);
    return mix(mix(hash(i), hash(i + float2(1, 0)), f.x), mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), f.x), f.y);
}
static float fbm(float2 p) { float v = 0, a = 0.5; for (int i = 0; i < 4; i++) { v += a * noise(p); p = float2x2(1.6, 1.2, -1.2, 1.6) * p + 7.3; a *= 0.5; } return v; }

// x is brightness, y is the height above the hem
static float2 curtain(float2 p, float t, float seed, float hem, float reach) {
    float x = p.x + seed * 3.7, sway = sin(x * 4.1 - t * 0.13 + seed * 2);
    float h = hem + 0.17 * sin(x * 1.7 + t * 0.10 + seed) + 0.075 * sway + 0.13 * (noise(float2(x * 2.2 - t * 0.05, seed * 9 + t * 0.03)) - 0.5) - p.y;
    float u = x + 0.12 * sway + 0.10 * h * sin(x * 1.3 + seed);   // rays bunch where the cloth folds
    float broad = noise(float2(u * 5 + t * 0.07, seed + t * 0.05)), fine = noise(float2(u * 26 - t * 0.12, seed * 3 + t * 0.11));
    float hair = noise(float2(u * 85 + t * 0.05, seed * 5 + h * 1.5));
    float rays = pow(broad, 2.4) * (0.22 + 1.35 * fine * fine) * (0.55 + 0.9 * hair) * 1.5;
    float body = smoothstep(-0.012, 0.010, h) * exp(-max(h, 0.0) / (reach * (0.25 + broad * broad + 0.35 * fine)));
    return float2(body * rays * 1.9 + exp(-pow((h - 0.006) / 0.014, 2.0)) * (0.10 + 1.5 * rays), h);
}
// pos and size in points, t in seconds, energy 0 to 1, a and b linear colors. Returns a linear color.
static float3 aurora(float2 pos, float2 size, float t, float energy, float3 a, float3 b) {
    float2 p = pos / 720; float high = size.y / 720;
    float2 q = float2(fbm(p * 1.5 + float2(0, t * 0.020)), fbm(p * 1.5 + float2(5.2, 1.3 - t * 0.016)));   // smoke folded through itself
    float2 r = float2(fbm(p * 1.7 + 2.6 * q + float2(1.7, 9.2) + t * 0.013), fbm(p * 1.7 + 2.6 * q + float2(8.3, 2.8) - t * 0.011));
    float smoke = fbm(p * 1.4 + 2.4 * r), lift = 1 + 1.6 * energy;
    float3 c = float3(0.0022, 0.0032, 0.0066) * (0.55 + 0.9 * smoke) + mix(b, a, smoothstep(0.3, 0.7, q.x)) * 0.060 * pow(smoothstep(0.34, 0.80, smoke), 2.0);
    float2 w = p + (r - 0.5) * 0.10, far = curtain(w * 1.25, t * 0.8, 0.31, high * 0.425, 0.24);
    float2 mid = curtain(w, t, 1.77, high * 0.62, 0.26), near = curtain(w * 0.72, t * 1.2, 4.13, high * 0.749, 0.30);
    c += mix(mix(a, b, 0.6), b, saturate(far.y * 3)) * far.x * 0.075 * lift + mix(a, b, saturate(mid.y * 2.2)) * mid.x * 0.30 * (0.45 + 1.1 * smoke) * lift
       + mix(a, b, saturate(near.y * 1.6)) * near.x * 0.13 * (0.35 + 1.3 * r.x) * lift;
    float2 e = pos / size - 0.5; c *= 1 - 0.75 * smoothstep(0.12, 0.62, dot(e, e) * 1.25);   // the edges sink into the dark
    return ceiling(c, 0.054, 1.35);   // the same limit as the foil
}
```

It uses `ceiling` from the foil block. To make it follow a card:

1. Keep a current and a goal value for each color. On hover, change only the goal.
2. On every frame, add `(goal - current) × (1 - e^(-3.2 × dt))`.
3. When no card is lit, keep the last card's colors. The room doesn't snap back.
4. Draw it small and enlarge it. Then add fine grain at full size, which also hides banding.

### Dots that decode into a key

In plain words: a front sweeps from left to right. Behind it, letters are final. In a stretch seven characters wide, they are random. Ahead of it are dots, whose number shrinks or grows to the real length.

While hidden, the view gets no text at all, only dots. The random letters come from a seed of their own, so they say nothing about the key.

```swift
struct DecodeLine: View, Animatable {
    let text: String?   // nil while hidden, so the secret isn't in the view at all
    let room: Int   // characters that fit
    var progress: Double   // 0 hidden, 1 shown
    @State private var seed = UInt64.random(in: .min ... .max)
    var animatableData: Double { get { progress } set { progress = newValue } }
    private static let glyphs = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789#%&*+=/<>")

    var body: some View {
        let (clear, noise, dots) = parts
        Text("\(Text(verbatim: clear))\(Text(verbatim: noise + dots).foregroundStyle(.secondary))")
            .monospaced().lineLimit(1).contentTransition(.identity)
    }
    private var parts: (String, String, String) {
        let hidden = min(24, room), front = 7, p = min(max(progress, 0), 1)
        guard let text else {   // hiding: noise folds back into dots
            let n = Int((Double(hidden) * p).rounded())
            return ("", scramble(n, p), String(repeating: "•", count: hidden - n))
        }
        let line = Array(text.prefix(room))
        if p >= 1 { return (String(line), "", "") }
        let head = Int(p * Double(line.count + front)) - front   // seven scrambled letters run ahead of the clear ones
        let clear = max(0, head), noisy = max(0, min(line.count, head + front) - clear)
        let target = Int((Double(hidden) * (1 - p)).rounded(.up))   // the dots give way to the real length
        return (String(line.prefix(clear)), scramble(noisy, p), String(repeating: "•", count: max(0, min(hidden, target + clear + noisy) - clear - noisy)))
    }
    private func scramble(_ n: Int, _ p: Double) -> String {
        var s = seed &+ UInt64(p * 16) &* 0x9E37_79B9_7F4A_7C15   // new letters 16 times per decode, not on every frame
        return String((0..<max(0, n)).map { _ in
            s = s &+ 0x9E37_79B9_7F4A_7C15
            var z = (s ^ (s >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Self.glyphs[Int((z ^ (z >> 31)) % UInt64(Self.glyphs.count))]
        })
    }
}
```

Animate `progress` from 0 to 1 and pass the text only while shown. The original also shortens long keys in the middle and measures fonts with uneven letters.

### Stacked foil lettering

In plain words: draw the back sheet, erase the shape of the sheet above plus a thin border, and repeat. The erased border becomes a dark slit, so each sheet reads as an edge and not as a blur.

```swift
/// `letters` is a line of glyph outlines, `foil` gives the shading for a sheet: phase, then how much color.
func stackedFoil(_ context: inout GraphicsContext, _ letters: Path, size: CGFloat, foil: (Double, Double) -> GraphicsContext.Shading) {
    let sheets = size >= 26 ? 2 : 1, step = max(1.1, size * 0.062), slit = max(0.55, size * 0.028)
    context.drawLayer { c in
        for i in stride(from: sheets, to: 0, by: -1) {
            let far = CGFloat(i) * step, above = letters.offsetBy(dx: far - step, dy: far - step)
            c.blendMode = .normal
            c.fill(letters.offsetBy(dx: far, dy: far), with: foil(0.3 * Double(i), 1.3))
            c.blendMode = .destinationOut   // cut away the sheet above, and a dark slit around it
            c.fill(above, with: .color(.black))
            c.stroke(above, with: .color(.black), style: StrokeStyle(lineWidth: 2 * slit, lineJoin: .round))
        }
        c.blendMode = .normal
        c.fill(letters, with: foil(0.05, 0.55))   // the top sheet stays mostly silver
    }
}
/// Pale silver that breaks into color around the light. `light` is 0...1 across and down the window.
func foilShading(_ rect: CGRect, light: CGPoint, phase: Double, strength: Double, turns: Double = 1.1) -> GraphicsContext.Shading {
    let hues: [SIMD3<Double>] = [[1, 0.60, 0.84], [1, 0.80, 0.48], [0.56, 1, 0.80], [0.46, 0.84, 1], [0.72, 0.66, 1]]
    let glint = 0.12 + light.x * 0.76
    let stops = (0...18).map { i -> Gradient.Stop in
        let x = Double(i) / 18, d = (x - glint) / 0.36, turn = (x - glint) * turns + light.y * 0.6 + phase + 10
        let at = (turn - turn.rounded(.down)) * 5, n = Int(at) % 5, f = at - at.rounded(.down)
        let hue = hues[n] * (1 - f) + hues[(n + 1) % 5] * f, much = strength * (0.16 + 0.78 * exp(-d * d))
        let c = SIMD3(0.93, 0.95, 1) * (1 - much) + hue * much
        return .init(color: Color(.sRGB, red: c.x, green: c.y, blue: c.z), location: x)
    }
    return .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY + rect.width * 0.18))
}
```

## 9. Performance

| What was done | Result or limit |
|---|---|
| Only the foil picture changes under the pointer, in its own graphics layer. Otherwise SwiftUI redraws the whole card in software | Pointer cost fell from about 50% of a core to 18% (`docs/LESSONS.md`) |
| A card's foil is redrawn only while its tilt or light changes | At most 31 pictures a second, none at rest |
| The aurora runs at 30 frames a second, only while the window is visible and the app is active | Otherwise one settled frame, then it stops |
| The aurora is drawn at one pixel per point or less | At most 900,000 pixels, then enlarged |
| Only foil headings and the wordmark follow the light. Card names don't | A full deck of names stays still |
| Letter outlines are cached | Up to 600 lines |
| Shaders compile off the main thread | Gradients show until they're ready |

The other steps have no recorded measurements.

## 10. Mistakes to avoid

- **Don't track the pointer on the tilted card.** Its edge moves away from the pointer and the card chases itself. Track the flat frame outside the tilt.
- **Don't clip the card.** The glow reaches 22 points past its edge.
- **Don't decorate results.** An earlier sliced heading style made "4 copies found" look crossed out. Use calm headings for anything that reports something.
- **Don't let every heading follow the light.** With a full deck, everything would move at once.
- **Don't darken orange and yellow as they are.** They turn brown.
- **Don't turn reds and greens any way around the wheel.** Reds lean to magenta and greens to teal, because the other way is mud when it's this dark.
- **Don't count on a shader compiler at build time.** The theme compiles its shaders at launch and has a plain fallback.
- **Don't trust the advance width of a font.** Swashes stick out. Measure the outlines.
- **Don't drop the last frame.** When limiting redraws, always draw the final position, or the card stops slightly wrong.
- **Don't judge only the default.** Look at the smallest window, the largest text and odd fonts.

## 11. Use it in another app

| Part | Music library | Budget app | Habit tracker |
|---|---|---|---|
| A card is | An album | A spending category | A habit |
| Two colors from | The cover art | The category | The person's choice |
| Artwork | The cover, whole and undistorted | A simple symbol | A symbol |
| Dark window | Track name and length | The amount, hidden until asked for | The current streak |
| Decode effect | Leave it out | Shows a hidden amount | Leave it out |
| Status | Downloaded, or not | On track, close or over, in words | Done today, or not yet |
| Main button | Play | Add spending | Mark as done |
| Burst and swell | An album is added | A savings goal is reached | A habit is done |
| Lettering detail | The D becomes a record sleeve | A letter becomes a banknote | A letter becomes a calendar page |

**Keep:** two colors per item, dark stock, the brightness limit, one rainbow streak, light that answers the pointer, a background that follows the item, one bright main button, and the calm versions.

**Change:** the artwork, the engraving pattern, the card's proportions and the shape hidden in the wordmark. Choose an engraving that fits the subject, such as grooves for music. On a touch screen, use the finger or the device's tilt in place of the pointer.

**Don't copy:** the keyhole D, the KeyDeck name, or the service logos, which belong to their owners. Don't use the decode effect on something that was never hidden. Don't use foil for long lists or long text, because it suits things you pick up one at a time.

## 12. A ready-to-paste prompt

```text
Build the main screen of [app] as a deck of holographic trading cards. Each [item] is one card.

Background: near-black ink with three slow curtains of light, 30 fps, paused when hidden or inactive. Keep its luminance under 0.054. It fades to the lit card's two colors in about 0.9 s and keeps them afterwards. Resting colors: #29A89E and #3357CC.

Cards: height 1.36 x width, radius 22, gap 18. Pick the column count that gives the largest cards, 196 to 286 pt wide. Otherwise scroll. Center every row. Each item has a light and a deep color.

Card surface, one shader driven by tilt (-1 to 1) and lift (0 to 1): near-black stock with a color in two opposite corners; fine engraved lines around the top right that slide 5 pt against the tilt; diagonal bands in the item's own hues that follow the pointer; one narrow rainbow streak; soft glare under the pointer. Then limit luminance to 0.056 so white text stays readable. After the limit, add a 3 pt foil frame, a rim brightest toward the light, and a glow within 22 pt.

Hover: tilt up to 7 degrees, grow 1.8%, spring response 0.22, damping 0.78. Release: response 0.5, damping 0.55. Track the pointer on the untilted frame. Redraw only the foil, never the text.

Content: large artwork, bold white name, small details, a black 55% window for the main value, status as symbol plus word, one capsule button in the light color.

Type: system font. Large titles are heavy and expanded, in pale silver #EDF2FF with one or two foil sheets at the lower right, separated by dark slits. Results stay plain white.

Entrance: deal cards from a pile below the window, 0.42 s spring, 0.028 s apart. Success: 64 foil flecks, 1.25 s.

Reduce Motion: no tilt, frozen background, short fades. Support the keyboard and VoiceOver. Keep contrast at 4.5:1 or better.
```
