/// Shader source, compiled at run time. Colors are linear until the last step.
enum Shaders {
    static let common = """
    #include <metal_stdlib>
    using namespace metal;

    static float hash(float2 p) {
        float3 q = fract(float3(p.xyx) * 0.1031);
        q += dot(q, q.yzx + 33.33);
        return fract((q.x + q.y) * q.z);
    }
    static float noise(float2 p) {
        float2 i = floor(p), f = fract(p);
        f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
        return mix(mix(hash(i), hash(i + float2(1, 0)), f.x),
                   mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), f.x), f.y);
    }
    static float fbm(float2 p) {
        float v = 0.0, a = 0.5;
        for (int i = 0; i < 4; i++) { v += a * noise(p); p = float2x2(1.6, 1.2, -1.2, 1.6) * p + 7.3; a *= 0.5; }
        return v;
    }
    static float luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }
    // Bends brightness toward a ceiling without changing the hue, so text on top stays readable.
    static float3 ceiling(float3 c, float top) {
        float l = max(luma(c), 1e-5), knee = top * 0.45;
        return l < knee ? c : c * ((knee + (top - knee) * (1.0 - exp(-(l - knee) / (top - knee)))) / l);
    }
    static float3 vivid(float3 c, float amount) { return max(mix(float3(luma(c)), c, amount), 0.0); }
    static float3 encode(float3 c) {
        c = saturate(c);
        return select(1.055 * pow(c, 1.0 / 2.4) - 0.055, c * 12.92, c <= 0.0031308);
    }

    """

    static let aurora = """
    struct Out { float4 position [[position]]; float2 uv; };
    struct In {
        float4 view;    // width, height (points), time, energy
        float4 wave;    // seconds since the last swell began, how bright the curtains are
        float4 a, b;
    };

    vertex Out fullscreen(uint id [[vertex_id]]) {
        float2 p = float2((id << 1) & 2, id & 2);
        Out o; o.position = float4(p * 2.0 - 1.0, 0, 1); o.uv = float2(p.x, 1.0 - p.y);
        return o;
    }

    // One hanging curtain of light: a bright folded hem, with rays that fade as they rise.
    // Returns brightness, and height above the hem.
    static float2 curtain(float2 p, float t, float seed, float hem, float reach) {
        float x = p.x + seed * 3.7;
        float fold = 0.17 * sin(x * 1.7 + t * 0.10 + seed) + 0.075 * sin(x * 4.1 - t * 0.13 + seed * 2.0)
                   + 0.13 * (noise(float2(x * 2.2 - t * 0.05, seed * 9.0 + t * 0.03)) - 0.5);
        float h = hem + fold - p.y;
        // Rays lean and bunch together where the curtain folds.
        float u = x + 0.12 * sin(x * 4.1 - t * 0.13 + seed * 2.0) + 0.10 * h * sin(x * 1.3 + seed);
        float broad = noise(float2(u * 5.0 + t * 0.07, seed + t * 0.05));
        float fine = noise(float2(u * 26.0 - t * 0.12, seed * 3.0 + t * 0.11));
        float hair = noise(float2(u * 85.0 + t * 0.05, seed * 5.0 + h * 1.5));
        float rays = pow(broad, 2.4) * (0.22 + 1.35 * fine * fine) * (0.55 + 0.9 * hair) * 1.5;
        float tall = reach * (0.25 + 1.0 * broad * broad + 0.35 * fine);
        float body = smoothstep(-0.012, 0.010, h) * exp(-max(h, 0.0) / tall);
        float lip = exp(-pow((h - 0.006) / 0.014, 2.0));
        float spill = exp(-max(-h, 0.0) / 0.10) * step(h, 0.0) * 0.07 * broad * broad;
        return float2(body * rays * 1.9 + lip * (0.10 + 1.5 * rays) + spill, h);
    }

    fragment float4 ink(Out in [[stage_in]], constant In &u [[buffer(0)]]) {
        float t = u.view.z, energy = u.view.w;
        float2 p = in.uv * u.view.xy / 720.0;       // same scale at every window size
        float height = u.view.y / 720.0;
        float2 centre = 0.5 * u.view.xy / 720.0;

        // Ink: smoke folded through itself, slowly.
        float2 q = float2(fbm(p * 1.5 + float2(0, t * 0.020)), fbm(p * 1.5 + float2(5.2, 1.3 - t * 0.016)));
        float2 r = float2(fbm(p * 1.7 + 2.6 * q + float2(1.7, 9.2) + t * 0.013), fbm(p * 1.7 + 2.6 * q + float2(8.3, 2.8) - t * 0.011));
        float smoke = fbm(p * 1.4 + 2.4 * r);

        float3 a = u.a.rgb, b = u.b.rgb;
        float3 cool = float3(0.0022, 0.0032, 0.0066);
        float3 c = cool * (0.55 + 0.9 * smoke);
        c += mix(b, a, smoothstep(0.3, 0.7, q.x)) * 0.060 * pow(smoothstep(0.34, 0.80, smoke), 2.0);

        // Three curtains at different depths, bent a little by the ink in front of them.
        float2 w = p + (r - 0.5) * 0.10;
        float2 far  = curtain(w * 1.25, t * 0.8, 0.31, height * 1.25 * 0.34, 0.24);
        float2 mid  = curtain(w,        t,       1.77, height * 0.62,        0.26);
        float2 near = curtain(w * 0.72, t * 1.2, 4.13, height * 0.72 * 1.04, 0.30);
        float lift = (1.0 + 1.6 * energy) * u.wave.y;
        c += mix(mix(a, b, 0.6), b, saturate(far.y * 3.0)) * far.x * 0.075 * lift;
        c += mix(a, b, saturate(mid.y * 2.2)) * mid.x * 0.30 * (0.45 + 1.1 * smoke) * lift;
        c += mix(a, b, saturate(near.y * 1.6)) * near.x * 0.13 * (0.35 + 1.3 * r.x) * lift;

        // A swell also sends one ring of light outward through the ink.
        float age = u.wave.x;
        if (age < 2.4) {
            float ring = length(p - centre + (r - 0.5) * 0.22) - age * 0.95;
            c += mix(a, b, 0.4) * exp(-pow(ring / 0.10, 2.0)) * 0.16 * exp(-age * 1.5) * (0.5 + smoke);
        }

        // The edges sink into the dark.
        float2 e = in.uv - 0.5;
        c *= 1.0 - 0.75 * smoothstep(0.12, 0.62, dot(e, e) * 1.25);
        return float4(ceiling(vivid(c, 1.35), 0.054), 1);
    }

    // Upscales the ink and adds grain at full resolution, which also hides banding.
    fragment float4 finish(Out in [[stage_in]], constant In &u [[buffer(0)]], texture2d<float> tex [[texture(0)]]) {
        constexpr sampler s(filter::linear, address::clamp_to_edge);
        float3 c = encode(tex.sample(s, in.uv).rgb);
        float2 px = floor(in.position.xy);
        float g = hash(px + 17.0) + hash(px + 91.7) - 1.0;
        return float4(c + g * (0.010 + 0.022 * luma(c)), 1);
    }
    """

    static let foil = """
    struct FoilIn {
        float4 frame;   // width, height, radius, margin
        float4 state;   // tilt x, tilt y, lift, pixels per point
        float4 a, b;    // colors. a.w is the foil strength, 1 as designed. b.w is the engraving
    };

    static float card(float2 c, float2 half_, float radius) {
        float r = min(radius * 1.18, min(half_.x, half_.y));
        float2 q = abs(c) - half_ + r;
        float2 m = max(q, 0.0);
        float corner = pow(pow(m.x, 2.5) + pow(m.y, 2.5), 0.4);     // softer than a circle, like the system's corners
        return min(max(q.x, q.y), 0.0) + corner - r;
    }

    static float3 spectrum(float x) {
        float3 c = 0.5 + 0.5 * cos(6.28318 * (x + float3(0.0, 0.33, 0.67)));
        return c * c;
    }

    // The provider's own colors, turned a little around the wheel as the light moves. Grays stay silvery.
    static float3 iridescent(float3 a, float3 b, float x) {
        float3 c = mix(a, b, 0.5 + 0.5 * cos(6.28318 * x));
        // Reds lean to magenta and greens to teal, since the other way is mud when it's this dark.
        float top = max(max(c.r, max(c.g, c.b)), 1e-4), wave = sin(6.28318 * x * 0.7 + 0.6), k = 0.57735;
        float red = saturate((c.r - max(c.g, c.b)) / top * 1.6), green = saturate((c.g - max(c.r, c.b)) / top * 1.6);
        float t = wave * mix(0.80, 0.50, max(red, green)) - 0.42 * red + 0.48 * green;
        float3 turned = c * cos(t) + cross(float3(k), c) * sin(t) + k * dot(float3(k), c) * (1.0 - cos(t));
        return max(turned, 0.0) * 1.25 + spectrum(x * 0.9) * 0.10;
    }

    // Banknote-style engraving: rings that ripple into twisting petals, never touching.
    static float engraving(float2 p, int kind) {
        if (kind == 1) return (p.y + 8.0 * sin(p.x * 0.050) + 4.0 * sin(p.x * 0.093 + p.y * 0.030 + 1.0)) / 5.5;
        if (kind == 3) return (sin(p.x * 0.082 + p.y * 0.047) + sin(p.x * 0.082 - p.y * 0.047)) * 2.9;
        float r = length(p), th = atan2(p.y, p.x);
        if (kind == 2) return th * 13.3690 + 0.9 * sin(r * 0.040);      // 84 rays, bending a little
        float swell = min(r * 0.085, 13.0);
        return (r + swell * sin(th * 12.0 + r * 0.045) + swell * 0.35 * sin(th * 20.0 - r * 0.06)) / 5.5;
    }

    kernel void foil(device uint *out [[buffer(0)]], constant FoilIn &u [[buffer(1)]], constant uint &width [[buffer(2)]],
                     uint2 id [[thread_position_in_grid]]) {
        float2 size = u.frame.xy; float margin = u.frame.w, scale = u.state.w;
        uint2 px = uint2(round((size + 2.0 * margin) * scale));
        if (id.x >= px.x || id.y >= px.y) return;
        float2 pos = (float2(id) + 0.5) / scale - margin;
        float2 half_ = size * 0.5, c = pos - half_, uv = pos / size;
        float2 tilt = u.state.xy; float lift = u.state.z;
        float3 A = u.a.rgb, B = u.b.rgb;

        float d = card(c, half_, u.frame.z), in_ = -d;
        float2 k = float2(0.5, 0);
        float2 rimN = normalize(float2(card(c + k.xy, half_, u.frame.z) - card(c - k.xy, half_, u.frame.z),
                                       card(c + k.yx, half_, u.frame.z) - card(c - k.yx, half_, u.frame.z)) + 1e-5);

        // The light sits over the pointer. At rest it waits beyond the top left corner.
        float2 light = mix(float2(-0.75, -1.0), tilt * 0.95, lift) * half_;
        float3 L = normalize(float3(light - c, 0.42 * size.x));
        float3 H = normalize(L + float3(-tilt * 0.30, 1.0));

        // Card stock.
        float3 body = float3(0.0050, 0.0056, 0.0090);
        body += A * 0.060 * exp(-2.1 * length((uv - float2(0.02, 0.0)) * float2(1.0, 0.75)));
        body += B * 0.075 * exp(-2.4 * length((uv - float2(1.0, 1.05)) * float2(1.0, 0.8)));

        // Engraving, seen through the laminate: it slides against the tilt.
        float2 rose = pos - float2(size.x * 0.97, size.y * 0.06) + tilt * 5.0;
        int kind = int(u.b.w + 0.5);
        float power = u.a.w;
        float e0 = engraving(rose, kind);
        float2 g = float2(engraving(rose + float2(0.4, 0), kind) - e0, engraving(rose + float2(0, 0.4), kind) - e0) / 0.4;
        if (kind == 2) g -= round(g * 0.4 / 84.0) * 84.0 / 0.4;         // where the angle wraps around
        float slope = max(length(g), 1e-3), away = abs(fract(e0) - 0.5) / slope;     // points to the nearest line
        float2 n = g / slope;
        float line = 1.0 - smoothstep(0.18, 0.18 + 1.3 / scale, away);
        float gleam = pow(saturate(1.0 - pow(dot(float2(-n.y, n.x), H.xy) * 2.1, 2.0)), 8.0);   // like the light on a disc
        float3 hue = iridescent(A, B, dot(n, H.xy) * 1.5 + length(rose) * 0.0040);
        float3 engraved = line * hue * (0.030 + gleam * (0.12 + 0.55 * lift)) + hue * gleam * (0.008 + 0.050 * lift);
        engraved *= exp(-pow(length(rose) / (size.x * (kind == 1 || kind == 3 ? 0.85 : 0.62)), 2.0));
        if (kind == 2) engraved *= smoothstep(4.0, 26.0, length(rose));
        engraved *= kind == 4 ? 0.0 : mix(0.6, 1.0, power);

        // Broad foil bands that slide with the pointer.
        float s = dot(uv - 0.5, float2(1.05, 0.55 * size.y / size.x + 0.25)) - tilt.x * 0.55 - tilt.y * 0.30;
        float ripple = 0.05 * sin(uv.y * 5.0 + uv.x * 3.0 + tilt.x * 1.5);
        float band = pow(0.5 + 0.5 * cos(6.28318 * (s + ripple) * 1.35), 6.0);
        float brush = 0.75 + 0.5 * noise(float2(dot(pos, float2(0.80, 0.60)) * 0.9, dot(pos, float2(-0.60, 0.80)) * 0.035));
        float3 sheen = iridescent(A, B, s * 1.35 + 0.1);
        float3 foil = sheen * band * brush * (0.016 + 0.150 * lift);

        // One narrow streak of true rainbow, where the light splits.
        float split = s + ripple - 0.16;
        foil += spectrum(split * 4.2 + 0.05) * exp(-pow(split / 0.085, 2.0)) * brush * (0.006 + 0.085 * lift);

        // Glints: each fleck faces its own way and flashes when the tilt finds it.
        float2 cell = floor(pos / 8.0), at = fract(pos / 8.0) - 0.5;
        float2 rnd = float2(hash(cell + 3.1), hash(cell + 71.7));
        float2 face = float2(hash(cell + 19.3), hash(cell + 43.9)) * 2.4 - 1.2;
        float flash = exp(-9.0 * dot(face - tilt, face - tilt)) * step(0.45, rnd.x);
        float2 off = (at - (rnd - 0.5) * 0.7) * 8.0;
        float star = exp(-dot(off, off) * 2.2) + 0.35 * exp(-abs(off.x) * 1.1 - abs(off.y) * 6.0) + 0.35 * exp(-abs(off.y) * 1.1 - abs(off.x) * 6.0);
        float3 glint = mix(spectrum(rnd.y), float3(1), 0.45) * star * flash * lift * smoothstep(0.30, 0.65, uv.x);

        // Soft glare under the pointer.
        float2 gl = (c - light) / (0.50 * size.x);
        float3 glare = mix(float3(1), A, 0.45) * exp(-dot(gl, gl) * 2.6) * 0.050 * lift;

        float3 col = ceiling(vivid(body + engraved + foil * power + glare, 1.25), 0.056) + glint * 0.35 * min(power, 1.4);

        // Foil frame and lit edge, outside the area text uses.
        float facing = saturate(0.5 + 0.5 * dot(rimN, normalize(light + 1e-3)));
        float run = atan2(c.y / half_.y, c.x / half_.x) / 6.28318;
        float3 metal = mix(spectrum(run * 2.0 + tilt.x * 0.5 - tilt.y * 0.35), iridescent(A, B, 0.5 * sin(run * 12.56637) + tilt.x * 0.4), 0.60);
        float aa = 0.75 / scale;
        float frame = smoothstep(1.4 - aa, 1.4 + aa, in_) * (1.0 - smoothstep(4.4 - aa, 4.4 + aa, in_));
        col += frame * metal * (0.035 + pow(facing, 3.0) * (0.09 + 0.42 * lift)) * mix(0.55, 1.0, power);
        float hairline = exp(-pow((in_ - 5.0) / 0.45, 2.0));
        col *= 1.0 - 0.45 * hairline;
        float rim = 1.0 - smoothstep(0.7, 1.5, in_);
        col = mix(col, mix(A, float3(1), 0.55) * (0.05 + pow(facing, 4.0) * (0.30 + 0.65 * lift)), rim);

        // Shadow and colored glow in the margin.
        float cover = 1.0 - smoothstep(-aa, aa, d);
        float edge = max(card(c - float2(0, 5.0), half_, u.frame.z), 0.0);
        float fade = smoothstep(margin, margin * 0.45, max(d, 0.0));
        float shade = 0.42 * exp(-edge / 8.0) * fade;
        float halo = (0.05 + 0.42 * lift * (0.45 + 0.55 * facing)) * exp(-max(d, 0.0) / 9.0) * fade;
        float3 haloHue = mix(A, B, saturate(0.5 + 0.5 * dot(rimN, float2(0.6, 0.8))));

        float dither = (hash(float2(id) + 5.0) + hash(float2(id) + 57.0) - 1.0) / 255.0;
        float3 card_ = saturate(encode(col) + dither * 1.6);
        float4 under = float4(encode(haloHue) * halo, saturate(shade + halo * 0.5));
        under.rgb = min(under.rgb, under.a);
        out[id.y * width + id.x] = pack_float_to_unorm4x8(mix(under, float4(card_, 1), cover));
    }
    """
}
