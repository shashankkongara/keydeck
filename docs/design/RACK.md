# Rack

The key wall behind an old hotel's front desk. All values below come from `Sources/Themes/Rack` unless another file is named.

## 1. The idea

Every saved item is a real-looking metal key on a brass hook, with a leather room tag tied to it. You take a key down to use it and hang it back when you're done. The screen should feel warm, solid and a little nostalgic, like a quiet lobby in the evening.

## 2. What you see

![The key wall with eight made-up keys](images/rack.jpg)

A walnut beam runs across the top. Cast brass letters stand on it, and the K's stem is a small key. The buttons beside the name look like slots cut into the wood.

Below are wooden rails with engraved brass plates. Under each plate is a hook, and on it hangs a key. Its top (the bow) has a different shape for each service, with the service's logo in enamel. The leather tag carries the logo again, the name and a status: a symbol and a word.

One key hangs crooked with a paper note pinned to it, because its format looks wrong. Bare hooks at the end invite you to add another.

Click a key and it lifts off its hook towards you. Its tag turns over and becomes a control panel, while the wall behind goes dim and out of focus.

![A key taken down, with its tag turned over](images/rack-lifted.jpg)

## 3. Building blocks

From back to front. Depth is in points, measured from the wall.

| Layer | Depth | What it adds |
|---|---|---|
| Wall plane (plaster, dark walnut, green baize or brick) | 0 | The room, and something for shadows to fall on |
| Walnut rails, extruded from a molding profile | 0 to 13 × scale | Order, and bright edges where the lamp hits |
| Brass plates with dark lettering | 12.7 × scale | The exact technical name |
| Hooks, keys, cords, tags and paper notes | 24 × scale | The items |
| Walnut beam and cast name | 0 to 36 | Title and main buttons; moves 40 forward when the wall scrolls so keys pass behind it |
| Dark pane, only while a key is lifted | 100 | Covers the wall with `0D0603` at 50% |
| Lifted key and turned tag | about 300 | The one thing you're working with |
| SwiftUI text and buttons | on top | Sharp live words, clicks, keyboard and VoiceOver |

The 3D view never receives clicks. Invisible SwiftUI buttons lie over the hooks. So clicks, the keyboard and VoiceOver work as in any other app.

With one row and more than 96 points free below it, paneling, a shelf and a brass desk bell fill the lower part. A small collection then still looks furnished. A single key hangs mid-rail, not at the end. With no keys, "No keys yet" appears over the same room.

![One key, with paneling and the desk bell](images/rack-one-key.jpg)

## 4. Color and light

### Palette

| Use | Hex |
|---|---|
| Lettering on dark leather and wood | `FFE9BE` |
| Dark ink, secondary ink, on paper | `24150A`, `5B4128` |
| Paper, light to dark | `F9EED6` to `E9D9B8` |
| Problem, good, on paper | `8A1D12`, `2C5A1C` |
| Plate brass and its ink | `D4AB62`, `100802` |
| Hook brass; key brass; name on the beam | `D9AE62`; `E6BC6A`; face `FFD78C`, edge `C8964A` |
| Brass button, top to bottom | `F4D694`, `D9AC5E`, `C4934A` |
| Delete button | `A5291B` to `7C170C` |
| Status on leather: good, check, refused, neutral | `E4F2C4`, `FFE08A`, `FFC2B0`, `EBDDC4` |
| Shared panels (`Skin.swift`): base, text, soft text | `2E1A0E`, `F8EBD0`, `D6BF98` |

### Service colors

A service colors three things: metal, enamel and leather. The wall stays neutral.

| Service | Bow | Metal | Enamel | Leather |
|---|---|---|---|---|
| Claude | Sunburst | `F0A585` | `CF4A2A` | `7C2C17` |
| Gemini | Star | `9FB4E6` | `2450E0` | `1C3277` |
| Instagram | Lens | `F7BBA4` | `D42468` | `8A1B45` |
| OpenAI | Rosette | `E6BC6A` | `0C7F5B` | `0F4635` |
| GitHub | Branch | `969BA8` | `2B2F38` | `24272E` |
| Stripe | Bars | `EDEBE6` | `5644E0` | `3A2A86` |

Any other service gets a bow and metal from a hash of its name, so they never change. Its brand color is darkened in linear light until its luminance is at most 0.16 for enamel or 0.045 for leather. Then 0.012 is added to each channel. The hue survives and cream lettering stays readable.

The user can also choose one metal for all keys (brass `E6BC6A`, silver `EDEBE6`, aged iron `6A625C`) and tags in enamel or paper (`D9C294` with `2E1B0C` ink). Enamel tags are brighter, with a luminance of at most 0.085, which still gives cream lettering about 6 to 1.

By hex value, `FFE9BE` on the named leathers has a contrast of 6.8 to 12.6 to 1. Status colors have 5.2 to 12.7 to 1. The lamp changes this on screen, so check captures too.

### Light

There is one lamp, up and to the left, about 1,080 points in front of the wall. Its middle color is RGB 1, 0.86, 0.69. The user can move it from daylight (1, 0.95, 0.90) to candle (1, 0.74, 0.44), and its strength from 0.65 to 1.4.

- **Shadows.** The lamp is four small lights spread over a 105-point disc. Where an object touches the wall their shadows agree and look sharp. Further away they separate and look soft.
- **Fill.** A weak warm light without shadows (strength 55) keeps corners readable.
- **Reflections.** Metal reflects a painted lobby: shaded lamps, a tall cool window, shelves and a warm ceiling. It's a 512 × 256 image made in code.
- **Less room light on flat surfaces.** Wall, wood and tags take only 16 to 60% of the reflected light. So the lamp makes the picture.
- **Dark walls get a stronger lamp:** baize 1.3, walnut 1.25, brick 1.12.

## 5. Lettering

**The name on the beam** (`Lettering.wordmark`) has capitals 27 points high.

1. Turn the K's stem on a virtual lathe as a key shaft, 8.8% of the capital height in radius.
2. Put a three-ring bow above it and three teeth at the bottom left.
3. Draw the K's arm and leg by hand to match the serifs of the other letters.
4. Cast "eyDeck" from Baskerville Bold outlines, 15% of the capital height deep, with a rounded front edge of 4%.
5. Center the whole and stand it 36 points off the wall.

**A chosen font** is cast in the same brass, as the whole word. The K's key is left out. Outlines are built at 100 points and scaled down so curves stay smooth. Hairlines are thickened to at least 0.95 points, "the way a foundry would". The rounded edge is at most 36% of the thinnest stroke, or it would cross over itself. The recipe is in part 8.

**Sheet headings** ("Hang a new key") use the same casting on a small walnut board. It's rendered once to a picture 52 points high and reused. Emoji have no outline to cast, so they're left out.

**Tags and plates.** Tag names are Baskerville Bold with a dark copy 0.8 above and a faint light one 0.6 below, so they look pressed into the leather. Plates use Avenir Next Condensed Demi Bold. Other words use Avenir Next.

**Fitting any font** (`RackType.set`) works from the ink, not the font's stated size:

1. Ask for a capital height, so different fonts look equally large.
2. Shrink until swashes fit the height, then until the width fits, down to a floor of about 11 points.
3. Condense to 66% at most.
4. Only then shorten, by whole characters.

Tag names split into two lines when that is clearly larger. If a chosen font can't be read in a low row, that row keeps the theme's own font.

![The first 21 of 30 keys, with all thirteen bow shapes and a chosen script font cast in brass](images/rack-thirty-keys.jpg)

## 6. Shapes and layout

| Part | Size in points at scale 1 |
|---|---|
| Cell for one key | 156 × 240 |
| Rail | 37 high, starting 8 below the cell's top |
| Hook | 52 below the cell's top |
| Plate | 140 × 19 |
| Key | Hangs 172 below the hook; medallion 27 to 36 across |
| Tag | 122 × 58, radius 7.5, 3 thick |
| Beam | 62 high at every scale; 236 kept for the name |
| Turned tag | 480 × 228, scaled 0.9 to 1.2 |
| Its window; its buttons | 432 × 76; five of 80 × 35, 8 apart |
| Paper card, buttons on it | radius 5; radius 6, 32 high |

**Grid rule** (`RackLayout`): always plan for one more hook than there are keys. Try every number of rows, and keep the one where keys hang largest:

`scale = min(width / (columns × 156), height / (rows × 240), 1.72)`

If the best scale is under 0.88, stop shrinking and scroll. Then use as many columns as fit at 92% size, with a scale of at most 1.2. If there's room, up to three more columns of bare hooks are added.

| Keys | 1040 × 720 window | 720 × 520 window |
|---|---|---|
| 1 | 1 row, scale 1.72, bell | 1 row, 1.72 |
| 8 | 2 rows of 5, 1.32 | 2 rows of 5, 0.91 |
| 20 | 3 rows of 7, 0.91 | 6 rows of 4, 1.14, scrolls |
| 30 | 5 rows of 7, 0.95, scrolls | 8 rows of 4, 1.14, scrolls |

A notice bar at the bottom takes some height and can change these. 720 × 520 is the smallest window.

A lifted key is up to 600 points tall. It stands left of its tag, whose middle is at 54% of the height.

## 7. Motion

Keys and tags are simulated, not played back. "95%" is the time to cover 95% of the way, worked out from the rate in the code.

| What moves | Trigger | Values | Effect |
|---|---|---|---|
| Key swings on its hook | Pointer brushes past | Pull 34, drag 1.9: one swing takes 1.08 s. At top speed it reaches 13° and settles in about 5 s | Weight; the wall notices you |
| Tag swings on the key | The key's movement | Pull 62, drag 2.6, takes 55% of the key's acceleration | It lags, like something tied on |
| All keys sway a little | Theme opens | Random push of 0.25 to 0.6 | The room is alive |
| Chosen key | Pointer or arrow keys | 4.5% larger, 10 units forward, bright rim, plate glows; 95% in 0.21 s | Clear focus |
| Key lifts | Click, Space | Spring 230, damping 27, just under critical; lands in 0.40 s | It "lands with weight" |
| Tag turns over | With the lift | Half a turn, on an arc 18 up and 40 forward | The front is a label, the back is controls |
| Cord stretches | With the lift | A curve rebuilt every frame | Key and tag stay one object |
| Wall dims and blurs | With the lift | 50% dark, lens blur with 24 samples | Focus |
| Words on the tag | Lift has settled | Fade in 0.14 s, out 0.05 s | No live text over a moving tag |
| Lifted key turns | Pointer | Up to about 26° to each side, 10° up or down | Shows it's solid |
| View shifts | Pointer | Camera moves up to 37 sideways, 23 up or down; 95% in 0.43 s | Depth |
| Shutter slides | Show or hide | 27 brass slats gather to 5.5% width; 95% in 0.20 s. Text wipes in over 0.24 s, out in 0.08 s | Hiding is faster than showing |
| New key | Saved | From the add card it flies to its hook; otherwise it drops on in 0.31 s | You see where it went |
| Deleted key | Confirmed | Falls at 2,600 points/s², tilting | It's gone |

The swing, ready to reuse. It takes three small steps per frame:

```swift
struct Hanging {
    var angle: Float = 0, speed: Float = 0, tag: Float = 0, tagSpeed: Float = 0
    var rest: Float = 0                                    // 0.2 for a crooked key

    /// Call when the pointer crosses the key. `vx` is points per second, `lever` 0 at the hook, 1 at the tip.
    mutating func brush(_ vx: Float, lever: Float) {
        speed += max(-0.9, min(0.9, vx * 0.00075 * (0.3 + lever)))
        speed = max(-1.7, min(1.7, speed))
    }
    /// Returns false once it's at rest, so drawing can stop.
    mutating func step(_ dt: Float) -> Bool {
        guard abs(speed) > 0.010 || abs(angle - rest) > 0.0018 || abs(tagSpeed) > 0.012 || abs(tag) > 0.0018 else {
            speed = 0; angle = rest; tagSpeed = 0; tag = 0; return false
        }
        let h = dt / 3
        for _ in 0..<3 {
            let pull = -(angle - rest) * 34 - speed * 1.9
            speed += pull * h; angle += speed * h
            tagSpeed += (-tag * 62 - tagSpeed * 2.6 - pull * 0.55) * h; tag += tagSpeed * h
        }
        return true
    }
}
```

**Crooked keys** use the same code. The key's resting angle becomes 0.2 radians (11°), towards the middle of the window so it never swings past the edge. Its tag corrects by 45% of that and rests at about 6°. The note is pinned over the teeth and stays almost level.

**Gentle:** pointer pushes and view shifts are 40% as strong. The lift uses spring 90, damping 21 and never overshoots (about 0.9 s). Drag is 2.8, the opening sway is halved and the shutter takes about 0.4 s.

**Still, and Reduce Motion:** nothing moves. Keys hang straight, or crooked if there's a problem. A lifted key is simply there. Blur, dimming and the glow on a chosen key stay.

## 8. How the hard parts are made

Each excerpt is adapted from the theme, compiles for macOS 15 and was run in a small test scene. None needs a file from this project.

### One lamp, believable shadows

Use one scene unit per screen point and look straight at the wall. Then an item's place on screen is its place in the scene, and text textures can be drawn at their exact pixel size. Aim several lights from one lampshade. Multiply their strength by distance squared, to match it to the window.

```swift
import SceneKit

/// One unit is one point: an item's position on screen is its position in the scene.
func eveningLamp(in scene: SCNScene, size: CGSize, distance: Float = 1500) -> SCNNode {
    let W = Float(size.width), H = Float(size.height)
    let cam = SCNCamera(); cam.zNear = 200; cam.zFar = 4000
    cam.fieldOfView = CGFloat(2 * atan(H / 2 / distance)) * 180 / .pi
    cam.wantsHDR = true; cam.wantsExposureAdaptation = false
    cam.vignettingIntensity = 0.55; cam.vignettingPower = 0.9
    let eye = SCNNode(); eye.camera = cam; eye.simdPosition = [0, 0, distance]
    scene.rootNode.addChildNode(eye)

    let lamp = SCNNode(); lamp.simdPosition = [-W * 0.36, H * 0.5 + 420, 1080]
    scene.rootNode.addChildNode(lamp); lamp.simdLook(at: [-W * 0.10, H * 0.08, 0])
    let d = simd_length(lamp.simdPosition), reach = atan(hypot(W, H) * 0.60 / d) * 180 / .pi
    for i in 0..<4 {                                  // four lights stand in for one wide shade
        let l = SCNLight(); l.type = .spot
        l.color = NSColor(srgbRed: 1, green: 0.86, blue: 0.69, alpha: 1)
        l.intensity = 3.1 * CGFloat(d * d) / 4        // undo the falloff, so any window is equally bright
        l.spotInnerAngle = 4; l.spotOuterAngle = CGFloat(reach) * 2.35
        l.castsShadow = true; l.shadowMode = .forward; l.shadowColor = NSColor.black
        l.shadowMapSize = CGSize(width: 1024, height: 1024)
        l.shadowRadius = 1.6; l.shadowSampleCount = 12; l.shadowBias = 0.6
        l.zNear = 300; l.zFar = 3600
        let n = SCNNode(); n.light = l
        let a = Float(i) * 2.39996, r = 105 * sqrt((Float(i) + 0.5) / 4)     // golden angle, on a disc
        n.simdPosition = [cos(a) * r, sin(a) * r, 0]; lamp.addChildNode(n)
    }
    let fill = SCNNode(), f = SCNLight(); f.type = .directional; f.intensity = 55
    f.color = NSColor(srgbRed: 1, green: 0.74, blue: 0.52, alpha: 1)
    fill.light = f; fill.simdEulerAngles = [-0.25, 0.65, 0]; scene.rootNode.addChildNode(fill)
    return eye
}
```

Set `scene.lightingEnvironment.contents` to a painted room with a few bright shapes; metal looks dead without them. On matte materials, lower `_surface.ambientOcclusion` in a surface modifier so less of that room light reaches them.

### Materials made in code

A material here is two pictures: a color, and a relief that tells the lamp which way each spot faces. Both come from one height formula. Sample the height at a point, one step right and one step down. The differences are the slope. Noise that wraps around makes the picture repeat without a seam.

```swift
import Metal

let surfaceSource = """
#include <metal_stdlib>
using namespace metal;
static float h1(int2 p){ uint x=uint(p.x)*374761393u+uint(p.y)*668265263u; x=(x^(x>>13))*1274126177u; x^=x>>16; return float(x&0xffffffu)/16777215.0; }
static int2 wrap(int2 p,int2 m){ return ((p%m)+m)%m; }
static float vn(float2 p,int2 per){ int2 i=int2(floor(p)); float2 f=fract(p); f=f*f*f*(f*(f*6-15)+10);
  float a=h1(wrap(i,per)),b=h1(wrap(i+int2(1,0),per)),c=h1(wrap(i+int2(0,1),per)),d=h1(wrap(i+int2(1,1),per));
  return mix(mix(a,b,f.x),mix(c,d,f.x),f.y); }
static float fbm(float2 uv,int2 per,int oct){ float s=0,a=.5; for(int i=0;i<oct;i++){ s+=a*vn(uv*float2(per),per); per*=2; a*=.5; uv+=.37; } return s; }
static float3 srgb(float3 c){ c=saturate(c); return select(1.055*pow(c,1/2.4)-.055,c*12.92,c<=.0031308); }
static float height(float2 uv){                                  // trowel passes, ridges, fine grit
  float2 w=float2(fbm(uv,int2(3,3),4),fbm(uv+.5,int2(3,3),4))-.5, q=uv+w*.16;
  float t=fbm(float2(q.x*.8+q.y*.2,q.y),int2(5,9),4), ridge=1-abs(fbm(q,int2(6,8),3)*2-1);
  return t*7+pow(ridge,5)*1.6+fbm(uv,int2(90,90),3)*.75+vn(uv*620,int2(620))*.16; }
kernel void plaster(texture2d<float,access::write> color [[texture(0)]],
                    texture2d<float,access::write> relief [[texture(1)]], uint2 g [[thread_position_in_grid]]){
  float2 r=float2(color.get_width(),color.get_height()), uv=(float2(g)+.5)/r; float e=1/r.x, k=r.x/2048*1.5;
  float h=height(uv), hx=height(uv+float2(e,0)), hy=height(uv+float2(0,e));
  float3 a=mix(float3(.50,.375,.250),float3(.70,.565,.405),smoothstep(.25,.72,fbm(uv,int2(3,4),6)));
  color.write(float4(srgb(a),1),g);                              // read back through an sRGB view
  relief.write(float4(normalize(float3(-(hx-h)*k,(hy-h)*k,1))*.5+.5,1),g); }
"""

func plaster(_ device: MTLDevice, size n: Int = 1536) throws -> (color: MTLTexture, relief: MTLTexture) {
    let lib = try device.makeLibrary(source: surfaceSource, options: nil)
    let pipe = try device.makeComputePipelineState(function: lib.makeFunction(name: "plaster")!)
    func blank(_ f: MTLPixelFormat) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: n, height: n, mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite, .pixelFormatView]; d.storageMode = .private
        return device.makeTexture(descriptor: d)!
    }
    let c = blank(.rgba8Unorm), r = blank(.rgb10a2Unorm)
    let cb = device.makeCommandQueue()!.makeCommandBuffer()!, e = cb.makeComputeCommandEncoder()!
    e.setComputePipelineState(pipe); e.setTexture(c, index: 0); e.setTexture(r, index: 1)
    e.dispatchThreads(MTLSize(width: n, height: n, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    e.endEncoding(); cb.commit()
    return (c.makeTextureView(pixelFormat: .rgba8Unorm_srgb)!, r)
}
```

The other surfaces change only the height formula and the colors:

| Material | What the height is made of | Roughness, relief |
|---|---|---|
| Plaster | Trowel passes × 7, ridges × 1.6, fine grit, small pits | 0.93, 0.85 |
| Walnut (rails, beam) | Warped growth rings, sine to the power 1.7, long fibers, dark open pores | 0.42, 0.6, thin clear coat |
| Dark walnut wall | Seven upright boards with arched grain and dark seams | 0.45, 0.8 |
| Green baize | Two layers of fine wool noise | 0.98, 0.7 |
| Brick | 10 × 28 bricks, every second row shifted half, worn limewash | 0.92, 0.9 |
| Leather | Cell noise at 46 and 110 cells: ridges between the two nearest points | 0.52, 0.55 |
| Paper | The leather relief at 10% | 0.95, 0.10 |
| Enamel tag | Flat color under a glossy clear coat (0.8, roughness 0.07) | 0.3 |

Metal has no pictures. It's a plain color with metalness 1 and roughness 0.19 to 0.46. A surface modifier adds 3D noise from the key's own coordinates: polish varies by ±0.12, faint scratches add up to 0.12, and tarnish darkens patches to about 55%.

Plates need only one picture. A modifier reads how dark each spot is: dark means ink, bright means metal.

### Keys built from sweeps, turnings and a name

Everything has rounded edges, so it catches light the way cast metal does.

1. **Bow:** pull a circle along a flat curve. A rounded square, six overlapping loops, a heart, a crown or 16 tapering spikes make 13 bows. Wire radius is about 2.5 units.
2. **Shaft:** spin a 23-point profile around the vertical axis: rounded tip, long barrel, beads and a collar.
3. **Teeth:** five flat bars with beveled edges. Their lengths come from the item's *name*, never its secret.
4. **Medallion:** a slightly domed disc in a raised bezel. The logo is drawn on cream, near-black or the service's own enamel, whichever shows it best. A softened copy of its shape gives the relief, so its edges catch the lamp.
5. **Tag:** the logo is stamped in one color, with a dark copy 0.8 above it.

```swift
import SceneKit

struct Sweep {
    var p: [SIMD3<Float>] = [], n: [SIMD3<Float>] = [], idx: [UInt32] = []

    /// Pulls a circle along a flat, closed curve. The ends of each ring share normals, so light rolls over it.
    mutating func ring(_ pts: [SIMD2<Float>], z: Float = 0, r: Float, sides: Int = 16) {
        let base = UInt32(p.count), c = pts.count
        for k in 0...c {
            let a = pts[(k + c - 1) % c], b = pts[(k + 1) % c], q = pts[k % c], t = simd_normalize(b - a)
            for s in 0...sides {
                let th = Float(s) / Float(sides) * 2 * .pi
                let d = SIMD3(-t.y * cos(th), t.x * cos(th), sin(th))
                p.append(SIMD3(q.x, q.y, z) + d * r); n.append(d)
            }
        }
        let w = UInt32(sides + 1)
        for i in 0..<UInt32(c) { for j in 0..<UInt32(sides) {
            let a = base + i * w + j; idx += [a, a + 1, a + w, a + 1, a + w + 1, a + w]
        } }
    }
    func geometry(_ m: SCNMaterial) -> SCNGeometry {
        let g = SCNGeometry(sources: [.init(vertices: p.map { SCNVector3($0) }), .init(normals: n.map { SCNVector3($0) })],
                            elements: [.init(indices: idx, primitiveType: .triangles)])
        g.materials = [m]; return g
    }
}

/// Five tooth lengths from a name. The same name always gives the same key. Never feed it a secret.
func teeth(_ name: String) -> [Float] {
    var s = name.utf8.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 } | 1, last: Float = -1
    return (0..<5).map { _ in
        s ^= s << 13; s ^= s >> 17; s ^= s << 5
        var len = 7 + (Float(s % 1000) / 1000 * 4).rounded(.down) * 3.4         // 7, 10.4, 13.8 or 17.2
        if len == last { len = len > 12 ? len - 6.8 : len + 6.8 }               // no two equal neighbors
        last = len; return len
    }
}
```

### Letters cast in brass

Take a font's outlines, merge and thicken them, and give the front edge a round profile.

```swift
import AppKit
import CoreText
import SceneKit

/// Casts a word in brass from any installed font. `cap` is the height of a capital in points.
func castBrass(_ text: String, _ font: NSFont, cap: CGFloat, depth: CGFloat = 4.5, bevel: CGFloat = 1.15) -> SCNNode {
    let big = NSFont(descriptor: font.fontDescriptor, size: 100)!, k = big.capHeight / cap     // built large, shown small
    func line(_ s: String) -> CTLine { CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: big])) }
    let word = CGMutablePath()
    for run in CTLineGetGlyphRuns(line(text)) as! [CTRun] {
        let n = CTRunGetGlyphCount(run), f = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
        var g = [CGGlyph](repeating: 0, count: n), p = [CGPoint](repeating: .zero, count: n)
        CTRunGetGlyphs(run, CFRange(), &g); CTRunGetPositions(run, CFRange(), &p)
        for i in 0..<n {
            var t = CGAffineTransform(translationX: p[i].x, y: p[i].y)
            if let o = CTFontCreatePathForGlyph(f, g[i], &t) { word.addPath(o) }
        }
    }
    guard !word.isEmpty else { return SCNNode() }
    var path = word.normalized(using: .winding)                    // joined scripts become one piece
    let hair = CTLineGetBoundsWithOptions(line("—"), .useGlyphPathBounds).height, thin = 0.95 * k
    if hair < thin { path = path.union(path.copy(strokingWithWidth: thin - hair, lineCap: .round, lineJoin: .round, miterLimit: 2), using: .winding) }
    let b = NSBezierPath(cgPath: path); b.flatness = 0.4
    let shape = SCNShape(path: b, extrusionDepth: depth * k)
    shape.chamferMode = .front; shape.chamferRadius = min(bevel * k, max(thin, hair) * 0.36)
    let round = NSBezierPath(); round.move(to: NSPoint(x: 0, y: 1)); round.flatness = 0.02
    round.curve(to: NSPoint(x: 1, y: 0), controlPoint1: NSPoint(x: 0.5, y: 0.98), controlPoint2: NSPoint(x: 0.98, y: 0.5))
    shape.chamferProfile = round
    func brass(_ c: NSColor, _ metal: CGFloat, _ rough: CGFloat) -> SCNMaterial {
        let m = SCNMaterial(); m.lightingModel = .physicallyBased
        m.diffuse.contents = c; m.metalness.contents = metal; m.roughness.contents = rough; return m
    }
    let face = brass(NSColor(srgbRed: 1, green: 0.843, blue: 0.549, alpha: 1), 0.85, 0.32)     // FFD78C
    let edge = brass(NSColor(srgbRed: 0.784, green: 0.588, blue: 0.290, alpha: 1), 1, 0.36)    // C8964A
    shape.materials = [face, edge, face]
    let node = SCNNode(geometry: shape); node.scale = SCNVector3(1 / k, 1 / k, 1 / k); return node
}
```

### The turned tag

The shutter, frame, ring and buttons are 3D parts on the tag's back. The SwiftUI words over them use the same sizes (`RackSize`), so both line up. The secret is never drawn into the 3D scene. It's live text, uncovered as the shutter opens.

## 9. Performance

Rack's memory went from **515 MB to 212 MB** (`docs/LESSONS.md`). What did it:

- **Textures at the size they're shown.** Medallions are 128, 256 or 512 pixels. Walls are 1536, or 1024 on ordinary screens.
- **Sharing.** Keys with the same bow share one body, and equal logos and metals share one material. A shared material disappears with its last user.
- **No copies in the app's memory.** Pictures are drawn, moved to private graphics memory and dropped.
- **Only visible rows, plus one.** Parts are removed once a key is two rows away.
- **Detail on demand.** Keys on the wall are cut at half detail. The fine version exists only while a key is held.
- **Letting go.** Only one wall is kept, and everything is released 4 seconds after leaving the theme.

**First picture.** Building happens off the main thread. Texture shaders compile while names and keys are made in parallel, because the shaders take as long as everything else. Surfaces share one compiled shader with an adjustable value. A blurred, painted version of the same room stands in until two real frames are drawn, then fades in 0.18 s.

For this chapter, five test runs on an M5 Pro took 0.33 to 0.54 s from creating the scene to the first picture with eight keys, and two runs that went on to thirty keys took 0.82 and 0.86 s. That was the hidden-window test mode. The earlier time isn't recorded. A normal test run used 243 MB after 15 seconds, with a peak of 526 MB while starting. The conditions behind the 212 MB aren't recorded, so measure your own.

**Drawing.** At most 30 frames a second, and none once everything rests. Four shadow lights "already look the same as six", and each costs a pass over the scene.

## 10. Mistakes to avoid

- **Trusting a covered window.** macOS draws nothing for it, so the first frame never came and the theme looked broken. Settle everything at once and leave a still picture in place.
- **Changing SceneKit from a background thread without a transaction.** A part's first state can arrive after a newer change. Wrap the work, then commit and flush.
- **Expecting SceneKit to notice every change.** Ask for one frame per tick.
- **Bevels deeper than the thinnest stroke.** Letters turn inside out.
- **Testing only with your own font.** Zapfino's swashes decide the height, and some alphabets need whole-character shortening.
- **Shrinking forever.** Below a readable size, scroll.
- **Leaning the wrong way.** Crooked keys at the edge must lean inwards.
- **Forgetting to let go.** The system can keep the last 3D view for a long time. Shrink its buffers and empty the scene when leaving.
- **Drawing anything from a secret.** While someone types, a pasted key must not even become teeth.

## 11. Use it in another app

**Keep:** one lamp and its shadows, a quiet wall with colorful items, real weight, a problem you can see in the object's posture, and ordinary words on top. **Change:** the object, the wall, the name and its twist. **Don't copy:** the KeyDeck name and its key-shaped K, or the service logos, which belong to their owners.

| Part | Music library | Budget app | Habit tracker |
|---|---|---|---|
| The place | A record shop's listening wall | A shopkeeper's back office | A workshop's tool board |
| An item | A sleeve on a ledge | An envelope on a brass clip | A tool on a peg |
| Plate | Artist | Category | Habit |
| Item color | Cover art | Category color | Handle color |
| Choosing | The sleeve lifts and the record slides out | The envelope comes down and turns over | The tool comes to hand, its tag turns |
| Shutter hides | Private notes | The balance | The journal entry |
| A problem | Sleeve sits crooked with a note: "File missing" | Overstuffed, crooked: "42 over" | Hangs crooked: "Missed 3 days" |
| Empty place | A bare ledge | A bare clip | A painted outline of the tool |
| One item | A turntable on the shelf | A desk calculator | A workbench with a vise |

This style suits 1 to about 30 items people care about. For hundreds of rows or dense numbers, use a list and keep the materials for headings and panels. `Skin.swift` does that without any 3D: a small leather or wood grain tile, a brass gradient border and a stitched line.

## 12. A ready-to-paste prompt

> Build the main screen of [app name], a [platform] app for [who] to [main task]. Style: a real wall in an old, warmly lit room, in true 3D with physically based materials. Each [item] is a solid object hanging on a brass hook, with a leather tag showing its logo, name and a status (symbol plus word). Above it is an engraved brass plate.
>
> Scene: camera straight at the wall, 1 unit = 1 point, 1,500 away. One lamp, up and left, color (1, 0.86, 0.69), made of 4 shadow lights on a 105-point disc, plus weak warm fill. Metal reflects a painted room with lamps and a window. Generate plaster, walnut and leather in code as color plus relief; no stock textures.
>
> Colors: lettering FFE9BE, ink 24150A, brass D9AE62, paper F9EED6 to E9D9B8, wood panels 2E1A0E. Keep the wall neutral and let items bring color, darkened to a luminance of 0.045 on leather. Titles: Baskerville Bold, cast in brass with rounded edges. Plates: a condensed sans.
>
> Layout: cells 156 × 240, a 62-point beam on top, always one empty hook. Choose the row count that makes items largest, up to 1.72 times. Below 0.88, scroll.
>
> Motion: items swing when the pointer brushes past (pull 34, drag 1.9). Choosing lifts the item in 0.4 s (spring 230, damping 27), turns its tag over to show the actions, and dims and blurs the wall. A problem hangs crooked by 11° with a paper note. Cap at 30 frames a second and stop drawing at rest. Include a version without motion.
>
> Put live text, buttons, keyboard control and screen reader labels over the scene. Show 1, 8 and 30 items, an empty wall and a problem. Capture it, criticize it, and improve it three times.
