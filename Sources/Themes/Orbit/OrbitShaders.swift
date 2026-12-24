/// Compiled when the app starts, because the offline Metal compiler may not be installed.
enum OrbitShaders {
    static let source = #"""
#include <metal_stdlib>
using namespace metal;

// ---------- shared ----------
struct Cam  { float4 right, up, back, pos, vp, misc; };          // right.w focal px, vp = w h cx cy
struct Body {
    float4 rect;      // centre px, quad half size px, radius px
    float4 view;      // viewport px, time, log2(radius px)
    float4 light;     // towards the sun, in view space; w = fill light
    float4 ax, ay, az;// surface axes in view space; w = kind, seed, spare
    float4 c0, c1, c2, c3;
    float4 atmo;      // rgb, strength
    float4 ring;      // inner, outer, density, seed
    float4 fx;        // storm, form, alpha, flash
};
struct VO { float4 pos [[position]]; float2 uv; };

static float3 toLin(float3 c) { return select(pow((c + 0.055) / 1.055, 2.4), c / 12.92, c <= 0.04045); }
static float3 toS(float3 c)   { c = max(c, 0.0); return select(1.055 * pow(c, 1.0 / 2.4) - 0.055, c * 12.92, c <= 0.0031308); }
static float ign(float2 p)    { return fract(52.9829189 * fract(dot(p, float2(0.06711056, 0.00583715)))); }
static float3 dither(float3 c, float2 px) { return toLin(toS(c) + (ign(px) - 0.5) / 255.0); }

static uint3 pcg(uint3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    return v;
}
static float3 hash3(float3 p) { return float3(pcg(uint3(int3(floor(p)) + 32768)) >> 8) / 16777215.0; }
static float3 grad(int3 i)    { return float3(pcg(uint3(i + 32768)) >> 8) / 8388607.5 - 1.0; }

static float noise(float3 p) {
    int3 i = int3(floor(p)); float3 f = p - float3(i);
    float3 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    #define G(x,y,z) dot(grad(i + int3(x,y,z)), f - float3(x,y,z))
    return mix(mix(mix(G(0,0,0), G(1,0,0), u.x), mix(G(0,1,0), G(1,1,0), u.x), u.y),
               mix(mix(G(0,0,1), G(1,0,1), u.x), mix(G(0,1,1), G(1,1,1), u.x), u.y), u.z);
}
constant float3x3 R3 = float3x3(float3(0.00, 0.80, 0.60), float3(-0.80, 0.36, -0.48), float3(-0.60, -0.48, 0.64));

// Octaves follow the size on screen, so small worlds stay smooth and large ones gain detail.
static float fbm(float3 p, float lod, float cap) {
    float o = clamp(lod, 1.0, cap), s = 0.0, a = 0.5;
    for (int k = 0; k < 8; k++) {
        float w = clamp(o - float(k), 0.0, 1.0); if (w <= 0.0) break;
        s += a * w * noise(p); p = R3 * p * 2.03; a *= 0.5;
    }
    return s;
}
static float ridged(float3 p, float lod, float cap) {
    float o = clamp(lod, 1.0, cap), s = 0.0, a = 0.5, prev = 1.0;
    for (int k = 0; k < 7; k++) {
        float w = clamp(o - float(k), 0.0, 1.0); if (w <= 0.0) break;
        float n = 1.0 - abs(noise(p)) * 2.0; n = n * n; s += a * w * n * prev; prev = n; p = R3 * p * 2.07; a *= 0.5;
    }
    return s;
}

struct Surf { float3 alb; float h; float spec; float3 emit; float soft; };

static float2 craters(float3 p, float s, float seed) {          // height, brightness
    float3 q = p * s, c = floor(q); float h = 0.0, b = 0.0;
    for (int x = -1; x <= 1; x++) for (int y = -1; y <= 1; y++) for (int z = -1; z <= 1; z++) {
        float3 cell = c + float3(x, y, z), r = hash3(cell + seed);
        if (r.x > 0.62) continue;
        float3 ctr = cell + 0.5 + (hash3(cell + seed + 71.0) - 0.5) * 0.7;
        float rad = mix(0.07, 0.50, r.y * r.y * r.y), d = length(q - ctr) / rad;
        if (d > 2.4) continue;
        float old = mix(0.35, 1.0, r.z);                         // older craters are worn down
        float f = d < 1.0 ? mix(-0.42, 0.24, smoothstep(0.30, 1.0, d)) : 0.24 * exp(-(d - 1.0) * 3.6) * smoothstep(2.4, 1.6, d);
        h += f * rad * old;
        b += (smoothstep(2.4, 1.0, d) * 0.42 - smoothstep(1.0, 0.7, d) * 0.60) * r.z * r.z;
    }
    return float2(h / s, b);
}

static Surf surface(int kind, float3 p, constant Body& u, float t, float L) {
    Surf o; o.h = 0; o.spec = 0; o.emit = 0; o.soft = 0.05;
    float seed = u.ay.w; float3 sp = p + seed * 7.31;
    float3 c0 = u.c0.rgb, c1 = u.c1.rgb, c2 = u.c2.rgb, c3 = u.c3.rgb;

    if (kind == 0 || kind == 7) {                                // banded giant
        float calm = kind == 7 ? 0.45 : 1.0;
        float w1 = fbm(sp * float3(1.7, 4.0, 1.7) + float3(t * 0.01, 0, 0), L - 2.4, 5);
        float w2 = fbm(sp * float3(3.4, 11.0, 3.4) + w1 * 1.7, L - 3.4, 7);
        float3 s = normalize(float3(0.62, -0.37, 0.70)); float3 dv = p - s; dv.y *= 2.0;
        float sd = length(dv), spot = calm > 0.9 ? smoothstep(0.30, 0.20, sd) : 0.0;
        float edge = calm > 0.9 ? exp(-pow((sd - 0.29) * 17.0, 2.0)) : 0.0;
        float lat = p.y + (0.085 * w1 + 0.065 * w2) * calm + edge * 0.02;
        float b = noise(float3(1.3, lat * 5.2, seed)) + 0.55 * noise(float3(4.1, lat * 12.5, seed + 3.0));
        float fine = fbm(float3(p.x * 2.2, lat * 30.0, p.z * 2.2) + float3(w2 * 1.6, w1, seed), L - 4.2, 6);
        float3 c = mix(c0, c1, smoothstep(-0.26, 0.28, b));
        c = mix(c, c2, smoothstep(0.10, 0.48, noise(float3(9.2, lat * 8.3, seed + 8.0))) * 0.85);
        c *= 1.0 + fine * 0.75 * mix(calm, 1.0, 0.4) + w2 * 0.5 * calm;
        float sw = fbm(float3(atan2(dv.y, dv.x) * 1.3 + sd * 22.0, sd * 16.0, seed), L - 4.0, 4);
        c = mix(c, c3 * (1.0 + sw * 0.6), spot * 0.9);
        c = mix(c, c1 * 1.12, edge * 0.45);
        c *= mix(1.0, 0.62, smoothstep(0.55, 1.0, abs(p.y)));
        o.alb = c; o.soft = 0.16; return o;
    }
    if (kind == 1) {                                             // ice giant
        float w1 = fbm(sp * float3(1.2, 3.0, 1.2), L - 2.0, 5);
        float lat = p.y + w1 * 0.10;
        float b = noise(float3(2.0, lat * 4.0, seed));
        float3 c = mix(c0, c1, smoothstep(-0.5, 0.5, b + p.y * 0.35));
        float haze = fbm(float3(p.x * 1.6, lat * 17.0, p.z * 1.6) + seed + w1, L - 4.0, 5);
        c *= 1.0 + haze * 0.30;
        float cir = fbm(float3(p.x * 2.6, lat * 24.0, p.z * 2.6) + float3(seed + w1 * 2.0, 0, t * 0.01), L - 4.4, 5);
        float zone = exp(-pow((p.y + 0.36) * 7.0, 2.0)) + exp(-pow((p.y - 0.30) * 9.0, 2.0)) * 0.8;
        c = mix(c, c2, smoothstep(0.06, 0.34, cir) * zone * 0.85);
        float3 dv = p - normalize(float3(0.55, -0.24, 0.80)); dv.y *= 2.1;
        c = mix(c, c3, smoothstep(0.26, 0.12, length(dv)) * 0.75);
        o.alb = c; o.soft = 0.20; return o;
    }
    if (kind == 2) {                                             // cratered moon
        float low = fbm(sp * 1.35, L - 1.4, 6), fine = fbm(sp * 9.0, L - 4.2, 5);
        float3 c = mix(c1, c0, smoothstep(-0.13, 0.13, low));
        float2 a = craters(p, 2.6, seed) , b = craters(p, 6.2, seed + 11.0);
        float hh = a.x * 1.0 + b.x * 0.9, br = a.y + b.y * 0.7;
        if (L > 6.6) { float2 d = craters(p, 14.0, seed + 23.0); hh += d.x * 0.9; br += d.y * 0.6; }
        if (L > 8.2) { float2 d = craters(p, 33.0, seed + 41.0); hh += d.x * 0.8; br += d.y * 0.4; }
        c *= 1.0 + fine * 0.35 + br * 0.34;
        o.alb = mix(c, c2, smoothstep(0.35, 0.8, br) * 0.25);
        o.h = hh * 1.1 + fine * 0.014 + low * 0.05; return o;
    }
    if (kind == 3) {                                             // ice moon
        float low = fbm(sp * 1.6, L - 1.7, 6), fine = fbm(sp * 11.0, L - 4.4, 5);
        // Long fractures: great arcs bent slightly by the terrain, as on Europa.
        float wob = noise(sp * 1.1) * 0.20 + noise(sp * 3.1 + 5.0) * 0.045 + fine * 0.012, lines = 0.0, dark = 0.0;
        float px = exp2(-L), thin = smoothstep(5.0, 8.5, L);
        for (int i = 0; i < 22; i++) {
            float3 r = hash3(float3(i, seed * 10.0, 5.0)), k = hash3(float3(i, seed * 10.0, 17.0));
            float3 nrm = normalize(r - 0.5 + 1e-3); bool major = i < 7;
            if (!major && thin <= 0.0) break;
            float d = abs(dot(p, nrm) - (k.x - 0.5) * 1.3 - wob * (0.5 + k.y));
            float3 along = normalize(cross(nrm, float3(0.3, 1.0, 0.2))); float reach = smoothstep(-0.35, 0.25, dot(p, along) + (k.z - 0.5) * 0.9);
            float wd = (major ? 0.011 + 0.012 * k.y : 0.0035) + px * 0.9;
            float a = smoothstep(wd, wd * 0.25, d) * reach * (major ? 0.85 : 0.55 * thin);
            lines = max(lines, a); if (major) dark = max(dark, exp(-d * d / (wd * wd * 9.0)) * reach * 0.30);
        }
        lines = saturate(lines + dark);
        float3 c = mix(c0, c1, smoothstep(-0.16, 0.20, low)) * (1.0 + fine * 0.28);
        c = mix(c, c2, lines);
        c = mix(c, c3, smoothstep(0.12, 0.30, fbm(sp * 2.6 + 4.0, L - 2.6, 5)) * 0.45);
        o.alb = c; o.h = low * 0.03 + fine * 0.010 - lines * 0.004; o.spec = 0.30; return o;
    }
    if (kind == 4) {                                             // lava world
        float3 wq = sp * 1.5 + 0.55 * float3(fbm(sp * 2.0, L - 2.0, 4), fbm(sp * 2.0 + 7.0, L - 2.0, 4), fbm(sp * 2.0 + 13.0, L - 2.0, 4));
        float r = ridged(wq * 1.7, L - 2.6, 7), plate = fbm(sp * 5.0, L - 3.2, 6);
        float basin = smoothstep(0.02, 0.26, fbm(sp * 1.25 + 3.0, L - 1.5, 5));
        float crack = smoothstep(0.60, 0.98, r + basin * 0.24);
        float core = smoothstep(0.84, 1.12, r + basin * 0.26);
        float3 c = mix(c0, c1, smoothstep(-0.2, 0.25, plate + (r - 0.4) * 0.2));
        o.alb = c * (1.0 - crack * 0.6);
        float pulse = 0.88 + 0.12 * sin(t * 0.5 + noise(sp * 2.0) * 9.0);
        o.emit = (c2 * crack * crack * 0.95 + c3 * core * 2.1) * pulse;
        o.h = plate * 0.05 - crack * 0.02; return o;
    }
    if (kind == 5) {                                             // desert world
        float low = fbm(sp * 1.5, L - 1.6, 7), mid = fbm(sp * 4.0 + low * 1.6, L - 3.0, 6);
        float dune = fbm(float3(p.x * 6.0, p.y * 20.0, p.z * 6.0) + mid * 3.0 + seed, L - 5.0, 4);
        float3 c = mix(c0, c1, smoothstep(-0.18, 0.2, low + mid * 0.4));
        c = mix(c, c2, smoothstep(0.02, 0.26, mid - low * 0.3) * 0.55);
        c *= 1.0 + dune * 0.30;
        float canyon = smoothstep(0.90, 0.985, 1.0 - abs(noise(sp * 1.7 + mid * 0.5)) * 2.0) * smoothstep(0.0, 0.2, low + 0.1);
        c *= 1.0 - canyon * 0.45;
        float2 k = craters(p, 4.5, seed + 5.0);
        float cap = smoothstep(0.80, 0.86, abs(p.y) + mid * 0.16 + low * 0.08);
        o.alb = mix(c * (1.0 + k.y * 0.16), c3, cap);
        o.h = low * 0.10 + mid * 0.055 + dune * 0.008 - canyon * 0.03 + k.x * 0.5; o.soft = 0.08; return o;
    }
    // 6: ocean world
    float low = fbm(sp * 1.45, L - 1.5, 7), fine = fbm(sp * 6.0, L - 3.6, 5);
    float e = low + 0.03 + fine * 0.05, land = smoothstep(0.0, 0.015, e);
    float3 sea = mix(c0, c1, smoothstep(-0.16, 0.0, e));
    float3 gr = mix(c2, c3, smoothstep(0.03, 0.20, e + fine * 0.2)) * (1.0 + fine * 0.5);
    float cap = smoothstep(0.84, 0.90, abs(p.y) + fine * 0.1 + low * 0.1);
    float3 c = mix(mix(sea, gr, land), float3(0.80, 0.85, 0.88), cap);
    float3 cq = sp * float3(1.8, 2.8, 1.8) + float3(t * 0.012, 0, 0);
    float cw = fbm(cq, L - 2.6, 6), cl = smoothstep(0.02, 0.30, fbm(cq * 1.3 + cw * 2.2, L - 2.9, 6));
    o.alb = mix(c, float3(0.86, 0.88, 0.90), cl * 0.88);
    o.spec = (1.0 - land) * (1.0 - cl) * (1.0 - cap) * 0.9; o.h = land * e * 0.16 * (1.0 - cl); o.soft = 0.12; return o;
}

// Thick, turning cloud for a key that looks wrong.
static Surf stormy(Surf o, float3 p, constant Body& u, float t, float L) {
    float storm = u.fx.x; if (storm < 0.001) return o;
    float eye = 0.0, arm = 0.0; float3 q = p;
    float3 at[3] = { normalize(float3(-0.55, 0.30, 0.78)), normalize(float3(0.42, -0.42, 0.80)), normalize(float3(0.75, 0.45, -0.50)) };
    for (int i = 0; i < 3; i++) {                                // cyclones wind the cloud around themselves
        float3 a = at[i]; float d = length(p - a), sz = i == 0 ? 3.4 : 4.6, w = exp(-d * d * sz) * (i == 1 ? -2.6 : 3.0), c = cos(w), sn = sin(w);
        q = q * c + cross(a, q) * sn + a * dot(a, q) * (1.0 - c);
        eye = max(eye, exp(-d * d * 900.0 / sz)); arm = max(arm, exp(-d * d * sz));
    }
    float tt = t * 0.02; float3 s = q * float3(1.5, 3.4, 1.5) + u.ay.w * 5.0;
    float w = fbm(s + float3(tt, 0, 0), L - 2.4, 5), f = fbm(s * 1.7 + w * 2.6 + float3(0, 0, tt), L - 3.0, 6), g = fbm(s * float3(2.2, 4.0, 2.2) + f * 2.4 + w * 2.0 + 4.0, L - 4.0, 5);
    float bank = smoothstep(-0.34, 0.36, w * 0.9 + f * 0.8 + g * 0.35 + arm * 0.12);
    float3 c = mix(float3(0.022, 0.024, 0.027), float3(0.21, 0.19, 0.165), smoothstep(0.05, 0.66, bank));
    c = mix(c, float3(0.66, 0.60, 0.50), smoothstep(0.58, 1.0, bank)) * (1.0 + g * 0.5);
    c = mix(c, float3(0.015), eye * 0.9);
    float k = storm * saturate(0.97 + f * 0.35);
    o.alb = mix(o.alb, max(c, 0.0), k); o.spec *= 1.0 - k; o.emit *= 1.0 - k; o.h = mix(o.h, (bank * 0.020 + g * 0.002) * mix(1.0, 0.45, smoothstep(7.0, 8.0, L)), storm); o.soft = mix(o.soft, 0.14, storm);
    return o;
}

static float4 over(float4 top, float4 under) { return top + under * (1.0 - top.a); }

static float ringDensity(float r, constant Body& u) {
    float a = u.ring.x, b = u.ring.y, px = exp2(-u.view.w);
    float x = (r - a) / (b - a);
    float body = smoothstep(-px * 1.5, px * 1.5, r - a) * smoothstep(-px * 1.5, px * 1.5, b - r);
    if (body <= 0.0) return 0.0;
    float L = u.view.w;
    float d = 0.70 + 0.55 * noise(float3(x * 7.0, u.ring.w, 0.5)) + 0.45 * noise(float3(x * 26.0, u.ring.w, 3.5)) * smoothstep(4.5, 6.5, L)
            + 0.35 * noise(float3(x * 90.0, u.ring.w, 7.5)) * smoothstep(6.5, 8.0, L);
    d *= mix(0.30, 1.0, smoothstep(0.0, 0.32, x));
    d *= 1.0 - 0.92 * smoothstep(0.022 + px, 0.010, abs(x - 0.70));
    d *= mix(1.0, 0.62, smoothstep(0.72, 0.76, x));
    return saturate(d) * body * u.ring.z;
}

vertex VO bodyV(uint vid [[vertex_id]], constant Body& u [[buffer(0)]]) {
    float2 c = float2(vid & 1, vid >> 1) * 2.0 - 1.0, px = u.rect.xy + c * u.rect.z;
    VO o; o.pos = float4(px.x / u.view.x * 2.0 - 1.0, 1.0 - px.y / u.view.y * 2.0, 0, 1);
    o.uv = float2(c.x, -c.y) * u.rect.z / u.rect.w; return o;
}

fragment float4 bodyF(VO in [[stage_in]], constant Body& u [[buffer(0)]]) {
    float2 uv = in.uv; float t = u.view.z, px = 1.0 / u.rect.w;
    float3 L = u.light.xyz, N = u.ay.xyz;
    float form = u.fx.y, storm = u.fx.x;
    float grow = mix(0.34, 1.0, smoothstep(0.0, 1.0, form)), heat = 1.0 - smoothstep(0.35, 1.0, form);

    // --- rings, or the dust a new world forms from
    float4 ringC = 0; float ringZ = -1e3; bool hasRing = u.ring.z > 0.0 && form > 0.6;
    if ((hasRing || form < 0.999) && abs(N.z) > 0.01) {
        ringZ = -(N.x * uv.x + N.y * uv.y) / N.z;
        float3 q = float3(uv, ringZ); float r = length(q);
        float along = dot(q, L), miss = length(q - along * L);
        float sh = along < 0.0 ? smoothstep(0.965, 1.03, miss / grow) : 1.0;
        if (hasRing) {
            float d = ringDensity(r, u) * smoothstep(0.6, 1.0, form);
            float same = smoothstep(-0.12, 0.12, dot(N, L) * sign(N.z));
            float lit = mix(0.30, 1.0, same) * (0.50 + 0.6 * abs(dot(N, L)));
            float3 c = mix(u.c2.rgb, u.c3.rgb, saturate(0.5 + noise(float3(r * 9.0, 2.0, u.ring.w)))) * lit * (sh * 0.98 + 0.02) * 1.35 * float3(u.c0.w, u.c1.w, u.c2.w);
            ringC = float4(c * d, d * 0.94);
        }
        if (form < 0.999) {
            float ang = atan2(dot(q, u.az.xyz), dot(q, u.ax.xyz));
            float sw = t * 0.09 / max(r, 0.35) + log(max(r, 0.05)) * 3.2;
            float3 dq = float3(cos(ang - sw), sin(ang - sw), 0) * r * 2.3 + float3(0, 0, u.ay.w * 3.0);
            float n = fbm(dq * float3(1.0, 1.0, 1.0), u.view.w - 2.5, 6) + 0.6 * fbm(dq * 3.4 + 4.0, u.view.w - 3.8, 5);
            float env = smoothstep(2.45, 0.9, r) * smoothstep(grow * 0.75, grow * 1.35, r);
            float d = saturate(0.30 + n * 1.5) * env * (1.0 - smoothstep(0.45, 1.0, form));
            float warm = exp(-r * 1.25);
            float3 c = mix(u.c1.rgb, float3(0.42, 0.36, 0.31), 0.55) * (0.22 + 0.5 * sh / (0.6 + r)) + float3(1.0, 0.46, 0.17) * warm * 1.1;
            float4 dust = float4(c * d, d * 0.85);
            ringC = over(dust, ringC);
        }
    }

    // --- the world itself
    float2 s = uv / grow; float rr = length(s), spx = px / grow;
    float cov = smoothstep(1.0 + spx, 1.0 - spx, rr);
    float4 ball = 0; float zS = -1e3;
    float3 atm = u.atmo.rgb; float as = u.atmo.w;
    // Kept outside the branch so the screen derivatives below stay valid at the limb.
    float2 sc = s * min(1.0, 0.9995 / max(rr, 1e-4));
    float3 n = float3(sc, sqrt(max(1.0 - dot(sc, sc), 1e-5)));
    float3 p = float3(dot(n, u.ax.xyz), dot(n, u.ay.xyz), dot(n, u.az.xyz));
    if (rr < 1.0 + spx * 4.0) {
        zS = n.z * grow;
        int kind = int(u.ax.w + 0.5); bool relief = (kind >= 2 && kind <= 6) || storm > 0.001;
        // On the night side there's little to see, so little is worked out.
        float night = smoothstep(-0.06, -0.34, dot(n, L)), lod = u.view.w - night * (kind == 4 ? 1.2 : 5.0);
        bool hidden = storm > 0.995;                              // under full cloud the ground needs no detail
        Surf o = stormy(surface(kind, p, u, t, hidden ? min(lod, 4.0) : lod), p, u, t, lod);
        float3 nb = n;
        if (relief && u.rect.w < 169.0) {                           // small worlds: measured relief, no blocks
            float e = 1.6 / (u.rect.w * grow); float3 T = normalize(float3(n.z, 0.0, -n.x) + float3(1e-5, 0, 0)), B = cross(n, T);
            float3 nt = normalize(n + T * e), nq = normalize(n + B * e);
            float3 pt = float3(dot(nt, u.ax.xyz), dot(nt, u.ay.xyz), dot(nt, u.az.xyz)), pq = float3(dot(nq, u.ax.xyz), dot(nq, u.ay.xyz), dot(nq, u.az.xyz));
            float ht = stormy(surface(kind, pt, u, t, lod), pt, u, t, lod).h, hq = stormy(surface(kind, pq, u, t, lod), pq, u, t, lod).h;
            nb = normalize(n - (T * (ht - o.h) + B * (hq - o.h)) / e * 1.3 * smoothstep(0.05, 0.35, n.z));
        } else if (relief) {                                      // large ones: screen derivatives are cheaper
            float3 dpx = dfdx(n), dpy = dfdy(n); float hx = dfdx(o.h), hy = dfdy(o.h);
            float3 r1 = cross(dpy, n), r2 = cross(n, dpx); float det = dot(dpx, r1);
            nb = normalize(abs(det) * n - sign(det) * (hx * r1 + hy * r2) * 1.7 * smoothstep(0.02, 0.22, n.z) + n * 1e-9);
        }
        float gl = dot(n, L), nl = dot(nb, L);
        float day = saturate((nl + o.soft) / (1.0 + o.soft)) * smoothstep(-o.soft - 0.02, 0.10, gl);
        float limb = mix(1.0, pow(max(n.z, 0.0), 0.42), o.soft > 0.1 ? 0.75 : 0.18);
        // ring shadow across the surface
        if (hasRing) {
            float dn = dot(L, N), pn = dot(n, N), tt = -pn / (abs(dn) < 1e-3 ? 1e-3 : dn);
            if (tt > 0.0) day *= 1.0 - 0.82 * ringDensity(length(n + L * tt), u);
        }
        float3 warmEdge = mix(float3(1.0), float3(1.0, 0.62, 0.42), as * exp(-pow((gl - 0.04) * 7.0, 2.0)) * 0.8);
        float3 sunlight = float3(u.c0.w, u.c1.w, u.c2.w);
        float3 c = o.alb * sunlight * (day * 1.75 * warmEdge * limb + u.light.w * (0.35 + 0.65 * n.z));
        float3 hv = normalize(L + float3(0, 0, 1));
        c += o.spec * pow(saturate(dot(nb, hv)), 70.0) * smoothstep(0.0, 0.15, gl) * float3(1.0, 0.93, 0.82) * 1.1;
        c += o.emit * mix(1.0, 0.55, saturate(gl * 1.4));
        if (storm > 0.001 && u.fx.w > 0.0) {                      // lightning inside the cloud
            float k = floor(t * 0.9), f = fract(t * 0.9); float3 h = hash3(float3(k, u.ay.w, 3.0)), h2 = hash3(float3(k, u.ay.w, 9.0));
            float a = h.x * 6.283, rad = 0.2 + 0.62 * h.y; float3 at = normalize(float3(cos(a) * rad, sin(a) * rad, 0.65));
            float env = exp(-f * 7.0) + 0.6 * exp(-abs(f - 0.22) * 22.0) * step(0.4, h2.x);
            float d = length(n - at); float tex = 0.35 + 1.5 * smoothstep(-0.1, 0.35, fbm(p * 5.0 + k, u.view.w - 3.4, 5) + 0.1);
            c += float3(1.0, 0.90, 0.74) * env * exp(-d * d * 13.0) * tex * 1.5 * storm * u.fx.w;
        }
        if (heat > 0.0) {                                         // still molten
            float w = fbm(p * 2.0 + u.ay.w, u.view.w - 2.0, 5), r = ridged(p * 3.4 + w * 1.4 + u.ay.w, u.view.w - 3.2, 6);
            float3 m = mix(float3(0.10, 0.028, 0.012), float3(1.5, 0.52, 0.13), smoothstep(0.38, 1.02, r + heat * 0.24)) * (0.55 + 0.6 * n.z);
            c = mix(c, m + c * 0.25, saturate(heat * 1.15));
        }
        float fres = pow(1.0 - n.z, 3.2), air = smoothstep(-0.30, 0.55, gl);
        c = mix(c, atm * air * 0.95, saturate(fres * as * 0.70)); c += atm * pow(1.0 - n.z, 8.0) * air * as * 0.35;
        c = c * (1.0 + c * 0.06) / (1.0 + c * 0.42);
        ball = float4(c, 1.0) * cov;
    }
    // air glowing beyond the limb
    if (rr > 0.985) {
        float2 e = s / rr; float air = smoothstep(-0.45, 0.75, dot(float3(e, 0.05), L));
        float x = max(rr - 1.0, 0.0), hgt = 0.0045 + 0.0075 * as + spx * 0.6;
        float g = (exp(-x / hgt) * 0.50 + exp(-x / (hgt * 4.0)) * 0.085) * as * air * smoothstep(0.24, 0.05, x) * (1.0 - cov);
        ball += float4(atm * g, 0.0);
        if (heat > 0.0) ball += float4(float3(1.0, 0.42, 0.14) * exp(-x * 5.0) * 0.35 * heat * (1.0 - cov) * smoothstep(1.4, 0.4, x), 0.0);
    }
    float4 outC = ringZ > zS || rr > 1.0 + spx ? over(ringC, ball) : over(ball, ringC);
    outC *= u.fx.z;
    if (outC.a < 0.002 && max3(outC.r, outC.g, outC.b) < 0.0004) discard_fragment();
    outC.rgb = dither(outC.rgb, in.pos.xy);
    return outC;
}

// ---------- the sun ----------
fragment float4 sunF(VO in [[stage_in]], constant Body& u [[buffer(0)]]) {
    float r = length(in.uv), px = 1.0 / u.rect.w, t = u.view.z; float cov = smoothstep(1.0 + px, 1.0 - px, r);
    float4 o = 0;
    if (r < 1.0 + px) {
        float2 s = in.uv * min(1.0, 0.9995 / max(r, 1e-4)); float3 n = float3(s, sqrt(max(1.0 - dot(s, s), 0.0)));
        float a = t * 0.02; float3 p = float3(n.x * cos(a) + n.z * sin(a), n.y, n.z * cos(a) - n.x * sin(a));
        float g = fbm(p * 9.0 + float3(0, t * 0.03, 0), u.view.w - 3.8, 5), big = fbm(p * 2.2 + 4.0, u.view.w - 2.0, 4);
        float mu = n.z; float3 dark = pow(float3(max(mu, 0.10)), float3(0.06, 0.12, 0.24));
        float3 c = mix(u.c0.rgb, u.c1.rgb, smoothstep(0.0, 0.6, mu)) * dark * (1.04 + g * 0.26 + big * 0.18);
        c = mix(c, c * u.c3.rgb, smoothstep(0.34, 0.46, fbm(p * 3.1 + 11.0, u.view.w - 2.6, 4)) * 0.4);
        o = float4(c, 1.0) * cov;
    }
    float x = max(r - 1.0, 0.0), ang = atan2(in.uv.y, in.uv.x);
    float ray = 1.0 + 0.30 * noise(float3(cos(ang) * 2.4, sin(ang) * 2.4, t * 0.02)) + 0.16 * noise(float3(cos(ang) * 7.0, sin(ang) * 7.0, 5.0 + t * 0.03));
    float edge = smoothstep(u.rect.z * px, u.rect.z * px * 0.35, r);
    float3 glow = u.c2.rgb * (exp(-x * 26.0) * 0.52 + exp(-x * 4.2) * 0.30 * ray) + u.c2.rgb * 0.040 / (0.16 + x * x) * edge * ray * 0.8 + mix(u.c2.rgb, float3(0.8), 0.4) * exp(-x * 0.62) * 0.030 * edge;
    o.rgb += glow * (1.0 - cov); o *= u.fx.z; o.rgb = dither(o.rgb, in.pos.xy);
    return o;
}

// ---------- stars ----------
struct SO { float4 pos [[position]]; float size [[point_size]]; float3 c; };
vertex SO starV(uint vid [[vertex_id]], constant Cam& m [[buffer(0)]]) {
    float3 h = hash3(float3(vid, 3, 7)), k = hash3(float3(vid, 11, 29));
    float3 d;
    if (vid % 5u < 2u) { float z = h.x * 2 - 1, a = h.y * 6.2831853; d = float3(sqrt(1 - z * z) * cos(a), z, sqrt(1 - z * z) * sin(a)); }
    else {              // the denser band of our own galaxy
        float a = h.y * 6.2831853, g = (h.x + k.x + k.y - 1.5) * 0.36;
        d = normalize(float3(cos(a), g, sin(a))); d = normalize(float3(d.x * 0.53 - d.y * 0.848, d.x * 0.848 + d.y * 0.53, d.z));
    }
    float z = -dot(d, m.back.xyz); SO o;
    float x = dot(d, m.right.xyz), y = dot(d, m.up.xyz), f = m.right.w;
    float2 px = float2(m.vp.z + f * x / max(z, 1e-3), m.vp.w - f * y / max(z, 1e-3));
    o.pos = z > 0.05 ? float4(px.x / m.vp.x * 2 - 1, 1 - px.y / m.vp.y * 2, 0, 1) : float4(4, 4, 0, 1);
    float mag = pow(h.z, 9.0); float s = m.misc.x;
    o.size = (1.25 + mag * 1.9) * s;
    float3 tint = mix(float3(0.72, 0.82, 1.0), float3(1.0, 0.84, 0.66), smoothstep(0.35, 0.95, k.z));
    float clear = smoothstep(m.misc.w, m.misc.w + 46.0 * s, px.x);      // no stars behind words
    o.c = clear * tint * (0.020 + 0.075 * h.z * h.z + mag * 0.75) * m.misc.y; return o;
}
fragment float4 starF(SO in [[stage_in]], float2 pc [[point_coord]]) {
    float d = length(pc - 0.5) * 2.0; return float4(in.c * smoothstep(1.0, 0.1, d), 0.0);
}

// ---------- orbit paths ----------
struct Path { float4 a, b, color, own; };   // a: size, eccentricity, perihelion, tilt; b: node, mean anomaly, side (-1 far, 1 near), width px
struct PO { float4 pos [[position]]; float e; float a; float z; float side [[flat]]; };
static float3 orbitPos(float M, constant Path& o) {
    float e = o.a.y, th = M + 2.0 * e * sin(M) + 1.25 * e * e * sin(2.0 * M);
    float r = o.a.x * (1.0 - e * e) / (1.0 + e * cos(th)), ps = th + o.a.z;
    return float3(r * cos(ps), r * sin(ps - o.b.x) * sin(o.a.w), r * sin(ps));
}
static float4 project(float3 P, constant Cam& m) {
    float3 v = P - m.pos.xyz; float z = -dot(v, m.back.xyz), f = m.right.w;
    return float4(m.vp.z * z + f * dot(v, m.right.xyz), m.vp.w * z - f * dot(v, m.up.xyz), z, 0);
}
vertex PO pathV(uint vid [[vertex_id]], constant Cam& m [[buffer(0)]], constant Path& o [[buffer(1)]]) {
    float k = float(vid >> 1) / 200.0, M = o.b.y + k * 6.2831853;
    float4 A = project(orbitPos(M, o), m), B = project(orbitPos(M + 0.01, o), m);
    float2 a = A.xy / max(A.z, 1.0), b = B.xy / max(B.z, 1.0), d = normalize(b - a + 1e-5), nrm = float2(-d.y, d.x);
    float sd = float(vid & 1) * 2.0 - 1.0; a += nrm * sd * o.b.w;
    PO r; float z = max(A.z, 0.0);
    r.pos = float4((a.x / m.vp.x * 2 - 1) * z, (1 - a.y / m.vp.y * 2) * z, 0, z);
    r.e = sd; r.a = mix(0.17 + 0.83 * exp(-k * 5.5), 0.62, o.own.w); r.z = A.z - m.misc.z; r.side = o.b.z; return r;
}
fragment float4 pathF(PO in [[stage_in]], constant Path& o [[buffer(0)]]) {
    if (in.z * in.side > 0.0 || distance(in.pos.xy, o.own.xy) < o.own.z) discard_fragment();
    float w = 1.0 - smoothstep(0.25, 1.0, abs(in.e));
    return float4(o.color.rgb * in.a * w * o.color.a, 0.0);
}

// ---------- names and logos ----------
struct Tag { float4 rect, uv, color, vp; };   // rect: centre and half size in px
struct TO { float4 pos [[position]]; float2 q; float2 half_; float2 uv; };
vertex TO tagV(uint vid [[vertex_id]], constant Tag& u [[buffer(0)]]) {
    float2 c = float2(vid & 1, vid >> 1) * 2.0 - 1.0, h = u.rect.zw + u.vp.z, px = u.rect.xy + c * h;
    TO o; o.pos = float4(px.x / u.vp.x * 2 - 1, 1 - px.y / u.vp.y * 2, 0, 1); o.q = c * h; o.half_ = u.rect.zw;
    o.uv = mix(u.uv.xy, u.uv.zw, (c * h / u.rect.zw) * 0.5 + 0.5); return o;
}
fragment float4 tagF(TO in [[stage_in]], constant Tag& u [[buffer(0)]], texture2d<float> tex [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_zero);
    float2 d = max(abs(in.q) - in.half_ * 0.72, 0.0); float shade = exp(-dot(d, d) / (u.vp.z * u.vp.z * 0.30)) * u.vp.w;
    bool inside = all(abs(in.q) <= in.half_);
    float4 c = inside ? tex.sample(s, in.uv) : float4(0.0);      // white letters take the color; an emoji keeps its own
    c *= u.color.a; float k = shade * u.color.a;
    return float4(c.rgb * u.color.rgb, c.a + k * (1.0 - c.a));
}
fragment float4 logoF(TO in [[stage_in]], constant Tag& u [[buffer(0)]], texture2d<float> tex [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_zero);
    return any(abs(in.q) > in.half_) ? float4(0) : tex.sample(s, in.uv) * u.color;      // premultiplied, linear
}
"""#
}
