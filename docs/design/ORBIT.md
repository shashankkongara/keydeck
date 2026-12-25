# Orbit

## 1. The idea

Orbit is a quiet planetarium. Every item is its own world, circling one sun in the dark. It aims for calm: slow movement, a lot of black, and the feeling that each item is a place you can visit.

## 2. What you see

![The main screen: a list on the left, eight worlds circling a sun on the right](images/orbit.jpg)

On the left is a plain list that never moves: the app's name in thin engraved letters, a one-line summary, every item with its logo, and four actions at the bottom. It stays in the same place "whatever the sky is doing", as the code puts it. You never have to chase a planet to do your work.

The rest of the window is the sky. A glowing sun sits near the middle. Around it are tilted paths, and on each path one world with its logo, name and status beside it. The worlds differ in kind as well as color: a cracked lava world, a deep blue ice giant, a cratered moon, a ringed giant.

An item that looks wrong is wrapped in turning grey cloud with lightning inside. In the picture that's OpenAI. An item that was tested and refused, like GitHub, keeps its normal surface and gets an amber sign. The sign and the words appear in both cases, so color or weather never carries the message alone.

Click a world and the camera flies to it. It grows until it fills the right side, lit from one side, and its details appear between the list and the world.

![Left: a problem item up close, with its readout. Right: a ringed world](images/orbit-focus.jpg)

## 3. Building blocks

Drawn from back to front (`OrbitSky.swift`, `encode`):

| Layer | What it adds |
|---|---|
| 1. Night, `#030406` | Not pure black. It has a trace of blue |
| 2. Up to 7,000 stars by default | Depth and stillness. Two in five are spread evenly, the rest form a tilted band like our galaxy |
| 3. The far half of every path | The part behind the sun |
| 4. Worlds behind the sun, farthest first | Correct overlap |
| 5. The sun and its glow | The light source, on a square 7 sun radii to each side |
| 6. The near half of every path | The part in front of the sun |
| 7. Worlds in front of the sun, farthest first | Correct overlap |
| 8. Names, logos and signs | "Last, so nothing ever covers them" |
| 9. The list and the readout | Ordinary interface text and buttons, not part of the drawing |

Layers 1 to 8 are one Metal view. There are no 3D models: each world is a flat square, and a small program on the graphics chip works out what a ball would look like at each pixel. That gives a perfectly round edge at any size.

## 4. Color and light

### Interface colors

From `OrbitDeckView.swift` (`OrbitInk`) and `OrbitReadout.swift`. Contrast is calculated against the night color.

| Use | Value | Contrast |
|---|---|---|
| Background | `#030406` | |
| Main text, filled buttons | `#F1EEE7`, a warm white | 17.7:1 |
| Second text | `#A9A9A6` | 8.7:1 |
| Quiet text, placeholders | `#8A8B8B` | 6.0:1 |
| List rows at rest | `#CFCDC8` | 12.9:1 |
| Needs a look | `#F0B062`, amber | 10.8:1 |
| Delete | `#F08A72`, soft red | 8.4:1 |
| Fields and shared panels | `#0B0D11` (fields at 90%) | |
| Fine lines | white at 14%, 0.75 points wide | |

"The color in this app comes from the worlds" is the comment above these values. Keep the interface to warm white, grey and amber.

### The sun

There are four suns to choose from (`SunLight` in `OrbitSky.swift`). The first four values are linear color, as the shader uses them; swatches are the pairs shown in Settings.

| Sun | Edge | Middle | Glow | Light on worlds | Size | Swatches |
|---|---|---|---|---|---|---|
| Warm (default) | 1, 0.86, 0.66 | 1, 0.93, 0.80 | 1, 0.72, 0.44 | 1, 1, 1 | 1 | `#FFF3DC` `#FFC27A` |
| White | 0.90, 0.94, 1 | 1, 1, 1 | 0.80, 0.87, 1 | 0.97, 1, 1.06 | 0.94 | `#FFFFFF` `#DCE4F0` |
| Red dwarf | 0.80, 0.17, 0.04 | 1, 0.46, 0.20 | 0.88, 0.24, 0.08 | 1.14, 0.76, 0.55 | 0.80 | `#FFB487` `#C8401C` |
| Blue giant | 0.40, 0.60, 1 | 0.84, 0.92, 1 | 0.30, 0.50, 1 | 0.80, 0.96, 1.28 | 1 | `#E6F0FF` `#6C9CFF` |

"Light on worlds" multiplies the daylight on every surface and ring, so changing the sun changes the whole scene. Lava keeps its own glow, because that light isn't the sun's.

Every world is lit from where the sun really is. In the overview there are two small cheats: the light is bent towards the viewer (0.46) and up (0.10), so you never look at a row of black discs, and the night side gets a faint fill of 0.062. Both go away as the camera flies to a world. Up close the night side has a fill of only 0.012.

### The worlds

There are eight kinds on seven surface recipes (a ringed giant is a calmer banded giant plus rings). Each has four colors whose meaning depends on the kind, an air color with a strength, a size, a tilt and a seed. These examples are from `OrbitWorlds.swift`:

| Kind | Example | Colors in order | Meaning of the colors | Air, strength |
|---|---|---|---|---|
| Banded giant | Instagram | `#B4553F` `#EBC08E` `#A23F5C` `#C23A3A` | two bands, streaks, great spot | `#F3A878`, 0.55 |
| Ice giant | Gemini | `#2B55B8` `#5F95E6` `#E4EEFC` `#173577` | two tones, thin cloud, dark spot | `#79A9FF`, 0.95 |
| Moon | GitHub | `#A7A9AD` `#54575E` `#DADCDF` | high ground, dark plains, fresh craters | none |
| Ice moon | Telegram | `#B9C4C6` `#EFEDE6` `#8A5540` `#DDB99A` | two tones of ice, cracks, patches | `#BBD8E6`, 0.22 |
| Lava | Claude | `#2B1A15` `#9A5138` `#E0531F` `#FFB46A` | two tones of crust, crack glow, hottest glow | `#F2925E`, 0.55 |
| Desert | Mistral | `#C4702A` `#EDB35E` `#9A4318` `#F6E4C4` | two tones of sand, dark regions, polar caps | `#F3BC74`, 0.70 |
| Ocean | OpenAI | `#062B33` `#15766F` `#4E7A4A` `#8F8A5C` | deep and shallow sea, two tones of land | `#7ED8C4`, 0.95 |
| Ringed giant | Stripe | `#8E93B4` `#D9D3C6` `#B8AEA0` `#E8DCC4` | two bands, then the two ring tones | `#C9CBE8`, 0.45 |

![Every known service's world, side by side](images/orbit-worlds.jpg)

More than 80 services have a world picked by hand, some with a small joke: a cratered moon for Moonshot, dunes for Mistral, a forest for Black Forest Labs. Anything else gets one of 11 ready-made worlds, chosen from a hash of its name, so the same name always gets the same world. A second key of the same service gets the same kind of world with a new seed, a little more tilt and 94% of the size.

Service colors aren't pasted onto the interface. They become rock, cloud and water. The exact brand color appears only in the logo, which turns white if it would vanish on black.

### Keeping text readable

- Behind each name lies a soft shadow of 86% black that fades out over about 8 points. The letters stay clear over a world or a path.
- No stars are drawn behind the list or the readout. They fade in over 46 points beyond it.
- When you point at one world, the other names drop to 55%.

## 5. Lettering

**The wordmark** is drawn with strokes, not set in a font (`OrbitEngraving.swift`). All sizes are shares of the capital height, 25 points in the list:

1. Draw the K as a key standing on its teeth: a small ring on top, a shaft, two short teeth at the foot, and two arcs as arms.
2. Draw e, y, c and k from circles with a radius of about 0.30 and straight lines. The gap between most letters is 0.21.
3. Draw the D as a full circle of radius 0.5. Its right side and a straight stem are the letter, in the normal stroke. Its left side is the rest of an orbit, in a hairline at 55%.
4. Stroke with 0.068 of the capital height, round ends, ink 96%, 94%, 90%. The hairline is 0.022, and never thinner than 0.75 points.
5. Put a small copper ball on the circle, one fifth of the capital height across. A radial gradient runs `#FFE6B8`, `#ED9E5C`, `#9E4C29`, brightest at the upper left. A dark disc 1.7 times as wide sits under it, so the line seems to pass behind.
6. Move the ball once round in 60 seconds.

**Headings** use a small alphabet of single strokes, "like the engraving on an astronomical instrument". Capitals are 1 high, small letters 0.62, letters are 0.215 apart and a space is 0.26 wide. The stroke is 0.066 to 0.10 of the capital height: thinner for large headings, thicker for small ones. Under the main heading runs a scale like the edge of a dial: a tick every 5 points, 3, 5 or 7 points long.

If a heading contains a character that isn't in the alphabet, the whole heading is set in a light system font. Never mix the two in one line.

**A chosen font** gets the same material. Its letters are turned into outlines, overlapping strokes are joined, and the edge is drawn as a line of 3% of the height (between 0.75 and 1.1 points) over a 16% fill. Headings with capitals under 15 points are filled solid, "where outlines would blur". Size is matched by capital height, so a new font looks as large as the old one. In the wordmark, the ball follows the outer edge of that font's own D.

![A chosen font, Didot, cut in the same material, beside a world that is still forming](images/orbit-forming.jpg)

Everything else is the system font: 40 light for the name in the readout, 15 medium for its status, 13 for rows and buttons, 12.5 for sentences and 13.5 medium for names in the sky. Codes use the system's fixed-width font.

## 6. Shapes and layout

| Part | Size in points |
|---|---|
| Window | opens at 1040 × 720, smallest 720 × 520 |
| List | 208 wide, or 184 when the window is narrower than 860 |
| Gap before the readout | 40, or 22 when narrow |
| Readout | 47.5% of the remaining width, at most 344 |
| List row | 27 high, corners 6, 1 apart |
| Button | 32 high, corners 7, 8 apart |
| Field | 34 high, corners 7 |
| Shared panels | corners 12, a 0.75 line at 26% white and a second hairline 4 inside it |

The readout has no card behind it; it sits straight on the night. One button is filled, the rest are outlined.

### The system of worlds

All of this is in `OrbitLayout.swift`. `R` is the size of the system, `n` the number of items.

| Value | Rule |
|---|---|
| Sun radius | 0.145 × R, kept between 24 and 56 (15% smaller above 14 items) |
| World radius | (0.315 × R ÷ √n + 3), at most 60, times the world's own size (0.74 to 1.36 for the known services, ringed ones × 0.80) |
| Paths | nested ellipses, eccentricity 0.055, each turned 0.16 radians from the last, so they never cross. Small worlds start inside, giants outside |
| Tilt towards the viewer | 0.32 + 0.50 × height ÷ width, kept between 0.46 and 0.84 radians, plus up to 0.4 when crowded |
| Camera distance | 3.1 × R, which gives gentle perspective: near worlds are larger |

`R` is then adjusted, up to five times, until every world and name stays inside the window for the whole circuit.

What happens as items are added:

| Items | Beside each world |
|---|---|
| 0 | The sun alone, with "No keys yet" and one button |
| 1 to 12 in a wide window | Logo, name and status, if there's room |
| 1 to 12 in a small window | Status only for problems |
| 13 or more | Logo and name, with a sign for problems. Names are 12 points and at most 118 wide |

Long names end in "…". Beyond about 20 items the sky gets crowded. Names start taking turns, and a name can briefly cover another world. The list still shows them all.

## 7. Motion

Most movement uses one kind of spring with no bounce (section 8). Its only setting is a speed, `w`. It covers 90% of the way in 3.9 ÷ `w` seconds and 99% in 6.6 ÷ `w`. The values are from `OrbitSky.swift`, `OrbitReadout.swift` and `OrbitModel.swift`. The last column describes the effect; words in quotes are from the code's comments.

| What moves | When | Speed or time | Effect |
|---|---|---|---|
| All worlds go round | In the overview. They stop while you visit one | One circuit in 5 minutes | Movement you notice only when you look for it |
| A world turns on its axis | Always | 0.045 radians a second, 0.014 up close | Up close, "less than a pixel a frame" |
| The sky slows to 6% | Pointing at a world | `w` 7 | The target holds still for your click |
| The world comes 24% closer and its path brightens | Pointing at it or its row | `w` 13 (90% in 0.3 s) | Shows what you'll pick |
| The camera flies | Choosing a world | `w` 6.4 (90% in 0.6 s, 99% in 1.0 s) | You see where the item went |
| Names, paths and other worlds fade | During the flight | They follow the camera | One thing to look at |
| The readout appears | With the flight | 0.22 s, ease out | Readable before the flight ends |
| A hidden value comes into focus | Show | Blur 9 to 0 in 0.28 s, ease out | "Like a telescope finding focus" |
| A world forms from dust | Adding an item | `w` 3.2 while typing, 2.2 after saving | The form's progress, made visible |
| Clouds clear | A good value is typed for a problem item | `w` 2.6 | The fix shows at once |
| Lightning | A problem item | A flash about every 1.1 s, in a new place | Light inside the cloud |
| The world darkens to 28% | Delete is asked | `w` 7 | You see what's about to go |
| A world shrinks and fades | Deleted | `w` 4 and 3 | It leaves instead of vanishing |
| Worlds drift to a new arrangement | Added, removed, resized | `w` 2.4, after a wait of 0.12 s | "A new plan never jumps" |
| The sun changes color | A new sun is chosen | 98% in 1 s | The light changes on every world too |
| The ball on the D | Always | 60 s a turn | Moved by the system, "so it costs the app nothing" |

Adding has five steps: 0.04 (dust, no service yet), 0.16 (pointing at a service), 0.40 (named), 0.55 (the value looks wrong) and 0.86 (it looks right). The last part to 1 happens when it's saved. The young world grows from 34% of its size, glows like molten rock and cools.

**Calm versions**

- **Gentle:** the sky moves at half speed, the camera's speed drops to 4.4, a pointed-at world comes only 12% closer, and lightning is 40% as bright.
- **Still**, also used for Reduce Motion: nothing moves. Each change is drawn once, as a finished picture, and lightning is off. The ball on the D stops.

## 8. How the hard parts are made

### A world on a flat square

In plain words: for each pixel, work out which point of a ball you'd be looking at. Turn that point with the world, ask a noise function what the ground is like there, then light it from the sun. The noise is three-dimensional, so there is no seam and no picture wrapped around a globe.

This shader is a complete, smaller version of `bodyF` in `OrbitShaders.swift`. It draws the banded kind with day, night and air. Draw 4 points as a triangle strip into an sRGB target, blending with one and one minus source alpha. Pass linear colors, and make the square 1.26 times the radius plus 2 pixels.

```metal
#include <metal_stdlib>
using namespace metal;
struct World { float4 rect, light, right, pole, front, colorA, colorB, air; };
// rect: centre px, half size px, radius px. light.xyz: towards the sun in view space.
// right, pole, front: the world's own axes in view space. air: rgb and strength.
struct VO { float4 pos [[position]]; float2 uv; };

static float hash(int3 i) { uint3 v = uint3(i + 32768) * 1664525u + 1013904223u; v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y; v ^= v >> 16; v.x += v.y * v.z; return float(v.x >> 8) / 8388607.5 - 1.0; }
static float noise(float3 p) {
    int3 i = int3(floor(p)); float3 f = p - float3(i), u = f * f * f * (f * (f * 6 - 15) + 10); float s = 0;
    for (int k = 0; k < 8; k++) { int3 c = int3(k & 1, (k >> 1) & 1, k >> 2); float3 w = mix(1 - u, u, float3(c)); s += w.x * w.y * w.z * hash(i + c); }
    return s;
}
static float fbm(float3 p, float octaves) {              // more octaves only when the world is large on screen
    float s = 0, a = 0.5;
    for (int k = 0; k < 8; k++) { float w = clamp(octaves - k, 0.0, 1.0); if (w <= 0) break; s += a * w * noise(p); p = p.yzx * 2.03 + 17; a *= 0.5; }
    return s;
}
vertex VO worldV(uint id [[vertex_id]], constant World& u [[buffer(0)]], constant float2& view [[buffer(1)]]) {
    float2 c = float2(id & 1, id >> 1) * 2 - 1, px = u.rect.xy + c * u.rect.z;
    return { float4(px.x / view.x * 2 - 1, 1 - px.y / view.y * 2, 0, 1), float2(c.x, -c.y) * u.rect.z / u.rect.w };
}
fragment float4 worldF(VO in [[stage_in]], constant World& u [[buffer(0)]]) {
    float r = length(in.uv), px = 1 / u.rect.w, cover = smoothstep(1 + px, 1 - px, r);
    float2 s = in.uv * min(1.0, 0.9995 / max(r, 1e-4));
    float3 n = float3(s, sqrt(1 - dot(s, s))), L = u.light.xyz;
    float3 p = float3(dot(n, u.right.xyz), dot(n, u.pole.xyz), dot(n, u.front.xyz));       // the same point on the turning world
    float sun = dot(n, L), night = smoothstep(-0.06, -0.34, sun), detail = log2(u.rect.w) - 5 * night;
    float warp = fbm(p * float3(1.7, 4, 1.7), detail - 2.4), y = p.y + 0.12 * warp;
    float band = noise(float3(1.3, y * 5.2, 2)) + 0.55 * noise(float3(4.1, y * 12.5, 5));
    float3 c = mix(u.colorA.rgb, u.colorB.rgb, smoothstep(-0.26, 0.28, band)) * (1 + 0.4 * fbm(p * float3(3, 20, 3) + warp, detail - 4));
    float day = saturate((sun + 0.16) / 1.16) * smoothstep(-0.18, 0.10, sun), limb = mix(1.0, pow(n.z, 0.42), 0.75);
    c *= day * 1.75 * limb + 0.012;                                                          // the night side is nearly black, never quite
    float lit = smoothstep(-0.30, 0.55, sun);
    c = mix(c, u.air.rgb * lit * 0.95, saturate(pow(1 - n.z, 3.2) * u.air.w * 0.7));          // air, seen edge on
    c *= (1 + c * 0.06) / (1 + c * 0.42);                                                     // soft shoulder for highlights
    float beyond = max(r - 1, 0.0), h = 0.0045 + 0.0075 * u.air.w;                           // and a thin glow past the edge
    float glow = (exp(-beyond / h) * 0.5 + exp(-beyond / (h * 4)) * 0.085) * u.air.w * smoothstep(-0.45, 0.75, dot(float3(in.uv / max(r, 1e-4), 0.05), L)) * smoothstep(0.24, 0.05, beyond);
    return float4(c * cover + u.air.rgb * glow * (1 - cover), cover);                         // premultiplied, linear light
}
```

What the full version adds:

- **Other surfaces.** Moons use rounded cells with a crater in about 60% of them, at two to four sizes. Ice moons use 22 great circles, bent slightly, as cracks. Lava uses noise folded into ridges, with the sharpest ridges glowing. Deserts add dunes and canyons. Oceans cut the noise at a sea level and lay cloud on top.
- **Relief.** The height of the ground bends the light. For worlds under 169 pixels in radius the height is measured at two extra points. Larger ones use the graphics chip's own pixel differences, which cost less.
- **Rings.** For each pixel, find where the ring's plane lies: `z = -(N.x * x + N.y * y) / N.z`, where `N` is the pole. The distance from the center, `r`, picks the ring's density from noise between 1.32 and 2.24 radii, with a narrow dark gap at 70% of the way out. The ring is in front of the ball where its `z` is larger.
- **Two shadows.** The world shades the ring where a ring point `q` has `dot(q, L) < 0` and its distance from the sun's line through the center is under about 1. The ring shades the world: from surface point `n`, go `t = -dot(n, N) / dot(L, N)`, and if `t > 0`, multiply the daylight by `1 - 0.82 * density(length(n + L * t))`.
- **Storms.** Three cyclones twist the point before the noise is read, by up to 3 radians at their centers and fading outwards. The cloud runs from near black to pale grey (0.022, 0.024, 0.027 to 0.66, 0.60, 0.50, linear). It covers the surface and its glow, and the air turns grey.
- **The sun.** The same ball with fine grain and a darker, redder edge: color × `pow(n.z, (0.06, 0.12, 0.24))`. The glow, with `x` as the distance past the edge in sun radii, is mainly `0.52 * exp(-26x) + 0.30 * exp(-4.2x) + 0.032 / (0.16 + x * x)`, with slow, uneven rays.
- **Dither.** Half a step of noise either way before writing the color. It keeps dark gradients from showing bands.

### Names that don't meet

In plain words: all worlds take the same five minutes to go round. So the whole future is one circuit, and it can be checked in advance. For every pair of worlds, add up how much their names would overlap during a circuit, for each of 72 possible head starts. Then slide each world along its path until the total is zero.

This is a reduced version of `SkyPlan`. It checks names against names, without perspective. A plan is good when `left` is 0.

```swift
import Foundation
import simd

struct Item { var orbit: Float, radius: Float, half: SIMD2<Float> }      // path size, world radius, half the name's size

/// A starting angle for each world, so that names don't meet at any of 72 moments of the shared circuit.
/// `left` is the overlap that couldn't be avoided. Above zero, use bigger paths, smaller worlds or shorter names.
func plan(_ items: [Item], tilt: Float) -> (angles: [Float], left: Float) {
    let N = 72, n = items.count, gap: Float = 7
    func name(_ i: Int, _ s: Int) -> SIMD2<Float> {                      // middle of the name, on the side away from the sun
        let a = Float(s) / Float(N) * 2 * .pi, world = SIMD2(cos(a), sin(a) * sin(tilt)) * items[i].orbit, away = simd_normalize(world)
        let x = max(-1, min(1, away.x / 0.62)), y = (1 - x * x).squareRoot() * (away.y < 0 ? -1 : 1), h = items[i].half
        return world + SIMD2(x * (items[i].radius + gap + h.x), y * (items[i].radius + gap * 0.6 + h.y))
    }
    let at = (0..<n).map { i in (0..<N).map { name(i, $0) } }
    var cost = [Float](repeating: 0, count: n * n * N)                   // every pair, at every difference in angle, over the whole circuit
    for i in 0..<n { for j in 0..<n where i != j { for d in 0..<N { for t in 0..<N {
        let away = abs(at[i][t] - at[j][(t + d) % N]), room = items[i].half + items[j].half + SIMD2(8, 3) - away
        if room.x > 0, room.y > 0 { cost[(i * n + j) * N + d] += min(room.x, room.y) + 1 }
    } } } }
    func total(_ i: Int, _ mine: Int, _ all: [Int]) -> Float { (0..<n).reduce(0) { $1 == i ? $0 : $0 + cost[(i * n + $1) * N + (all[$1] - mine + N) % N] } }
    var best = [Int](), left = Float.infinity
    for round in 0..<30 where left > 0 {                                 // golden-angle start, then random ones
        var a = (0..<n).map { round == 0 ? Int(Float($0) * 0.381966 * Float(N)) % N : Int.random(in: 0..<N) }
        for _ in 0..<8 { for i in 0..<n { a[i] = (0..<N).min { total(i, $0, a) < total(i, $1, a) }! } }      // move one world at a time to its best place
        let sum = (0..<n).reduce(0) { $0 + total($1, a[$1], a) } / 2
        if sum < left { left = sum; best = a }
    }
    return (best.map { Float($0) / Float(N) * 2 * .pi }, left)
}
```

The full version also checks names against worlds, uses true perspective, moves names clear of rings, and tries 24 orders of the worlds. It stops searching for better orders after 0.35 seconds. If names still meet, it tries smaller worlds, then fewer status lines. When nothing works, names that would touch take turns: the nearer world keeps its name and the other fades out until there's room.

A name always sits on the side away from the sun. It slides from one side to the other as the world goes round, instead of jumping.

If a new plan would keep the present order at nearly the same size (86% or more), the present order wins, so the worlds hardly move.

### The flight

In plain words: the camera has a target, a distance, two angles and a roll. Each follows its goal like a well-damped door closer. You can pick another world halfway and it simply bends towards it. The distance goal also depends on how far there is left to go, so the camera pulls back by itself on a long trip.

```swift
import Foundation
import simd

struct Eased {                                       // critically damped: no overshoot, and a new target never causes a jolt
    var x: Float, v: Float = 0
    mutating func step(to target: Float, speed w: Float, dt: Float) {
        let d = x - target, e = exp(-w * dt), t = (v + w * d) * dt
        x = target + (d + t) * e; v = (v - w * t) * e
    }
}

struct Camera {
    var at = [Eased](repeating: Eased(x: 0), count: 3)       // the point it looks at
    var distance = Eased(x: log(1000)), yaw = Eased(x: 0), pitch = Eased(x: 0.65)
    /// Flies to a world until it fills `radius` points on screen. `focal` is the focal length in points.
    mutating func fly(to world: SIMD3<Float>, size: Float, radius: Float, focal: Float, dt: Float) {
        for i in 0..<3 { at[i].step(to: world[i], speed: 6.4, dt: dt) }
        let left = simd_length(SIMD3(at[0].x, at[1].x, at[2].x) - world)
        distance.step(to: max(log(focal * size / radius), log(max(left * 0.55, 1))), speed: 6.4, dt: dt)      // far to go: pull back first
        let side = atan2(-world.x, -world.z) + 1.68                 // the sun at (0, 0, 0) stays off to one side, so half the world is lit
        yaw.step(to: yaw.x + remainder(side - yaw.x, 2 * .pi), speed: 6.4, dt: dt)                         // the short way round
        pitch.step(to: -0.30, speed: 6.4, dt: dt)
    }
}
```

Call `fly` once per frame. Smoothing the logarithm of the distance makes the zoom feel even. The focal length equals the overview's camera distance, so a path of 200 units reaches about 200 points from the sun.

An ordinary world ends with a radius of 51% of the window height, its left edge 30 points past the readout, and is partly cut off by the window. A ringed world is smaller (30%), rolled by 0.86 radians and seen at a different angle to the sun (1.12 instead of 1.68), so the whole curve of the rings shows.

### Engraved letters

Two functions: a stroke letter built from circles and lines, and the same material for any font. Add `import AppKit`.

```swift
/// One stroke per letter part. A capital is 1 high and small letters are 0.62, with y pointing up.
func letter(_ c: Character) -> (path: CGPath, width: CGFloat)? {
    let p = CGMutablePath(); let turn = CGFloat.pi / 180
    func line(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) { p.move(to: CGPoint(x: a.0, y: a.1)); p.addLine(to: CGPoint(x: b.0, y: b.1)) }
    func arc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ from: CGFloat, _ to: CGFloat, join: Bool = false) {
        let start = CGPoint(x: x + r * cos(from * turn), y: y + r * sin(from * turn))
        if join { p.addLine(to: start) } else { p.move(to: start) }
        p.addArc(center: CGPoint(x: x, y: y), radius: r, startAngle: from * turn, endAngle: to * turn, clockwise: to < from)
    }
    switch c {
    case "o": arc(0.31, 0.31, 0.31, 0, 360); return (p, 0.62)
    case "d": arc(0.31, 0.31, 0.31, 0, 360); line((0.62, 1), (0.62, 0)); return (p, 0.62)
    case "e": line((0, 0.31), (0.62, 0.31)); arc(0.31, 0.31, 0.31, 0, 316, join: true); return (p, 0.62)
    case "n": line((0, 0.62), (0, 0)); arc(0.27, 0.35, 0.27, 180, 0); p.addLine(to: CGPoint(x: 0.54, y: 0)); return (p, 0.54)
    default: return nil                              // then set the whole heading in a light system font instead
    }
}

/// A chosen font in the same material: true outer edges, a faint fill and a fine line.
func engrave(_ text: String, _ font: NSFont, at origin: CGPoint, in ctx: CGContext, ink: CGColor) {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font])), all = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let n = CTRunGetGlyphCount(run), f = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
        var g = [CGGlyph](repeating: 0, count: n), at = [CGPoint](repeating: .zero, count: n)
        CTRunGetGlyphs(run, CFRange(), &g); CTRunGetPositions(run, CFRange(), &at)
        for i in 0..<n { var t = CGAffineTransform(translationX: origin.x + at[i].x, y: origin.y + at[i].y); if let c = CTFontCreatePathForGlyph(f, g[i], &t) { all.addPath(c) } }
    }
    let edge = all.normalized(using: .winding)       // joins overlapping strokes, so no line crosses a letter
    ctx.addPath(edge); ctx.setFillColor(ink.copy(alpha: 0.16)!); ctx.fillPath()
    ctx.addPath(edge); ctx.setStrokeColor(ink); ctx.setLineWidth(min(1.1, max(0.75, edge.boundingBoxOfPath.height * 0.03))); ctx.setLineJoin(.round); ctx.strokePath()
}
```

Scale a letter by the capital height you want, move on by its width plus 0.215, and stroke it with round ends and joins. The other letters are in `OrbitEngraving.swift`. An emoji has no outline, so check for color fonts first and set such text normally.

## 9. Performance

What was done:

- **Frame rate follows need.** 30 frames a second in the overview. Once the camera has arrived, 12, because "a world only turns, by less than a pixel a frame". The low setting asks for 20 and got 15 when measured.
- **It stops.** If another app is in front, the sky eases to rest and drawing ends. If the window is hidden, drawing stops at once. Leaving the theme releases the view.
- **Detail follows size.** Noise is added in layers, and the number of layers depends on the world's size in pixels. The night side gets up to five fewer (lava, which glows, about one). Ground under full cloud is worked out roughly.
- **Lower settings mean fewer pixels.** Medium and low draw a close-up at 72% and 50% resolution. The overview stays sharp because it has names in it.
- **Names are drawn once** into a texture, then only moved. Planning runs in the background. The ball on the D is moved by the system.

`LESSONS.md` and `DESIGN.md` hold no measurements for Orbit, only the shared rule of 30 frames a second at most. These were measured for this chapter on an M5 Pro, in a 1040 × 720 window at double resolution, with other work running. Each is a single run:

| Drawing time per frame, at full load | High | Medium | Low |
|---|---|---|---|
| Overview, 8 worlds | 0.57 ms | 0.45 ms | 0.39 ms |
| Close-up, cratered moon | 2.30 ms | 0.96 ms | 0.41 ms |
| Close-up, stormy ocean world | 2.24 ms | 1.15 ms | 0.52 ms |
| Close-up, banded giant | 1.66 ms | 0.80 ms | 0.36 ms |

| Situation, in normal use | Frames a second | Graphics chip busy |
|---|---|---|
| Overview | 29.7 | 12.6% |
| Overview, low detail | 15.0 | 4.3% |
| Close-up | 12.0 | 11.0% |
| In the background, or Still | 0 | 0% |

In normal use a frame takes longer than in the first table (4.2 ms in the overview), probably because the chip runs slower when it has little to do.

| Items | 1 | 3 | 8 | 12 | 16 | 20 | 25 | 30 |
|---|---|---|---|---|---|---|---|---|
| Planning time | under 1 ms | 2 ms | 21 ms | 208 ms | 168 ms | 404 ms | 821 ms | 841 ms |
| Room for every name | yes | yes | yes | yes | yes | yes | no | no |

In the smallest window, 8 items fit and 20 don't.

## 10. Mistakes to avoid

- **Promising that names never overlap.** Plan for it, but also handle the case where it can't be done. Above about 20 items names take turns.
- **Judging the planner in a slow test build.** It works against the clock. Without compiler optimization, 8 items took about 450 ms instead of 21, and 20 items no longer found a clean plan.
- **Giving each world its own circuit time.** It's truer to nature, but then there is no short circuit to check in advance.
- **Trusting a font's stated height.** Measure the real ink. Zapfino reaches far beyond its line. Orbit shrinks such fonts to as little as 62%.
- **Snapping to a new layout.** Remember how far each world was from its new place and let that distance shrink to zero.
- **Reading pixel differences inside a branch.** At the edge of the ball the result is garbage. Work out the surface direction for every pixel, and hold it just inside the edge (0.9995).
- **Using pixel differences for relief on small worlds.** They come in blocks of 2 × 2 pixels, and it shows.
- **Mixing up color spaces.** Do all the light in linear color. Emoji in a name texture need converting too, or they look wrong beside white letters.
- **Making the sky the only way in.** Moving targets are hard to click. Keep the list, arrow keys, type-to-find and Escape.
- **Waiting for a picture that never comes.** Shaders are compiled at launch, and that can fail. Then say "This Mac can't draw the sky, but every key is in the list." Hidden windows draw nothing either.
- **Letting large text break the readout.** When it outgrows a small window, let it scroll.

## 11. Use it in another app

Orbit suits a small number of things that matter, up to about 20, in an app people look at calmly. For hundreds of items, show groups as worlds.

| Part | Music library | Budget | Habit tracker |
|---|---|---|---|
| A world | An album or playlist | A spending category | A habit |
| Kind of world | Genre | Type: home, food, travel | Body, mind, home |
| World colors | Taken from the cover, softened | One palette per type | Chosen by the person |
| Size | Number of plays | Share of the budget | Length of the streak |
| Distance from the sun | How long since you played it | How soon it's due | How often it's done |
| Storm | A file is missing | Over the limit | Several days missed |
| A forming world | An album being imported | A category being set up | The first week |
| Sun | What's playing | Income | Today |
| Readout | Tracks and play button | Amount left and recent payments | Calendar and "Done today" |

Size and distance carry no information in KeyDeck; they only make the sky look good. If you give them a meaning, keep the range of sizes narrow (0.7 to 1.4 works here), say in words what they mean, and test the planner again, because fixed distances leave it less freedom.

**Keep:** one light source that everything obeys, mostly empty black, the still list beside the moving sky, one shared circuit time, the flight, and words next to every sign.

**Change:** the world palettes, what a storm means, the headings' alphabet if your app needs other letters, and the sun's color as your accent.

**Don't copy:** the key-shaped K and the KeyDeck name, the worlds made for particular companies, and their logos. Skip this style for tools where speed matters more than mood, for dense tables and for light rooms: there is no light version.

## 12. A ready-to-paste prompt

> Build the main screen of a [music library] app as a quiet planetarium. Each [album] is its own world circling one sun. Use at most 20 items.
>
> **Look.** Background #030406. Text #F1EEE7, second text #A9A9A6, warnings #F0B062. No other interface colors: the color comes from the worlds. Use the system font at 13 points. Draw headings with a thin single stroke (7% of capital height, round ends), built from circles and lines, like engraving on an old instrument. Corners 7, hairlines white at 14%.
>
> **Layout.** A fixed 208-point list on the left with every item, a status sign and actions at the bottom. The sky fills the rest.
>
> **Sky.** Draw each world in a fragment shader on a flat square: sphere normal from the pixel, 3D noise for the surface, daylight from the sun's true direction, a nearly black night side, and thin colored air at the edge. Make several kinds: banded giant, ringed giant, ice giant, cratered moon, lava, desert and ocean. The same item always gets the same world. The sun is warm (#FFF3DC to #FFC27A) with a soft glow. Paths are thin tilted ellipses that never cross.
>
> **Names.** Put each name on the side away from the sun. All worlds share one five-minute circuit. Choose starting angles in advance so names don't overlap at any moment. If that's impossible, fade one of the two.
>
> **Motion.** Critically damped springs. Pointing at a world slows the sky to 6% and brings it closer. Clicking flies the camera to it in about 0.6 seconds, until it fills the right side, lit from one side, with details in a 344-point column beside it. Problem items are wrapped in grey storm clouds and also have a sign and words.
>
> **Care.** 30 frames a second, 12 once the camera rests, none when hidden or in the background. With Reduce Motion, draw one still picture per change. Everything works from the keyboard.
