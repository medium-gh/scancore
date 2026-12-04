// Avatar frames (ProfileAvatar.qml): animated decorations drawn round a
// round avatar, like the titles, given by the owner on the website. The item
// is a square larger than the avatar; `inner` is the avatar's radius in the
// square's half-width (about 0.71), and everything is drawn outside it.
// `kind` picks the frame, in the order of lib/cosmetics.ts on the server:
// 0 aurora, 1 inferno, 2 frost, 3 neon, 4 galaxy, 5 sakura, 6 royal,
// 7 glitch, 8 void, 9 wraith (the owner's).
// The website draws the same frames from this file (tools/frame-shader-web.cjs
// makes its WebGL copy): change it here and run that.
// Rebuild frame.frag.qsb with resources/shaders/build.sh after changing it.
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;
    float kind;
    float inner;
    float pixel;
};

const float PI = 3.14159265;
const float TAU = 6.2831853;

float hash(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
               mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int k = 0; k < 4; k++) {
        v += a * noise(p);
        p = p * 2.03 + vec2(1.7, 9.2);
        a *= 0.5;
    }
    return v;
}

mat2 rot(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

// 1 inside [a, b], soft over `soft` at each side.
float band(float x, float a, float b, float soft) {
    return smoothstep(a - soft, a + soft, x) * (1.0 - smoothstep(b - soft, b + soft, x));
}

// Twinkling points on a grid of `cells` across.
float stars(vec2 p, float cells, float t, float density) {
    vec2 g = p * cells;
    vec2 id = floor(g);
    vec2 f = fract(g) - 0.5;
    float h = hash(id);
    if (h > density) return 0.0;
    vec2 at = vec2(hash(id + 3.1), hash(id + 7.7)) - 0.5;
    float d = length(f - at * 0.6);
    float twinkle = 0.5 + 0.5 * sin(t * (2.0 + 3.0 * h) + h * TAU);
    return smoothstep(0.12, 0.0, d) * twinkle;
}

vec4 aurora(vec2 p, float r, float d, float a, float t, float aa) {
    vec3 hue = 0.5 + 0.5 * cos(TAU * (a / TAU + t * 0.08 + vec3(0.0, 0.33, 0.67)));
    vec3 col = mix(vec3(0.2, 0.95, 0.6), vec3(0.6, 0.35, 1.0), hue.x);
    col = mix(col, vec3(0.3, 0.8, 1.0), hue.z * 0.5);
    float ring = band(d, 0.0, 0.06, aa);
    vec2 dir = p / max(r, 1e-4);
    float curtain = fbm(p * 3.0 + dir * t * 0.3 + vec2(t * 0.2, 0.0));
    curtain = smoothstep(0.3, 0.8, curtain);
    float rays = 0.5 + 0.5 * sin(a * 9.0 + fbm(p * 2.0 + t * 0.2) * 6.0 - t * 0.7);
    float reach = 0.08 + 0.24 * curtain * (0.6 + 0.4 * rays);
    float glow = d > 0.0 ? pow(1.0 - smoothstep(0.0, reach, d), 0.7) * (0.7 + 0.3 * curtain) : 0.0;
    float shine = 0.5 + 0.5 * sin(a * 3.0 - t * 1.6);
    vec3 c = mix(col, vec3(1.0), ring * shine * 0.35);
    c = mix(c, col * 1.25, glow * (1.0 - ring));
    float alpha = max(ring, glow * 0.9);
    return vec4(c, alpha);
}

vec4 inferno(vec2 p, float r, float d, float a, float t, float aa) {
    vec2 dir = p / max(r, 1e-4);
    float n = fbm(p * 5.5 - dir * t * 1.6 + vec2(0.0, -t * 0.4));
    float n2 = noise(p * 11.0 - dir * t * 2.6);
    float tongues = 0.5 + 0.5 * sin(a * 7.0 + n * 5.0 - t * 1.2);
    float h = 0.05 + 0.3 * smoothstep(0.3, 0.75, n) * (0.55 + 0.45 * tongues) + 0.04 * n2;
    if (d < -0.01) return vec4(0.0);
    float x = clamp(d / h, 0.0, 1.0);
    float flame = (1.0 - smoothstep(0.55, 1.0, x)) * smoothstep(-0.012, 0.004, d);
    vec3 c = mix(vec3(1.0, 0.95, 0.65), vec3(1.0, 0.55, 0.08), smoothstep(0.0, 0.35, x));
    c = mix(c, vec3(0.85, 0.12, 0.04), smoothstep(0.35, 0.9, x));
    float ember = stars(p + vec2(0.0, -t * 0.25), 18.0, t * 2.0, 0.08) * smoothstep(0.04, 0.12, d) * (1.0 - smoothstep(0.18, 0.28, d));
    vec3 col = c * flame + vec3(1.0, 0.7, 0.3) * ember;
    float alpha = clamp(flame + ember, 0.0, 1.0);
    return vec4(col / max(alpha, 1e-3), alpha);
}

vec4 frost(vec2 p, float r, float d, float a, float t, float aa) {
    float ring = band(d, 0.0, 0.045, aa);
    float n = 14.0;
    float sector = floor((a + PI) / TAU * n);
    float local = fract((a + PI) / TAU * n) - 0.5;
    float len = 0.07 + 0.19 * hash(vec2(sector, 1.0)) * (0.85 + 0.15 * sin(t * 1.5 + sector));
    float width = 0.3 * (1.0 - clamp(d / len, 0.0, 1.0));
    // Side branches on the long crystals.
    float branch = abs(fract(d * 22.0) - 0.5) < 0.12 && d > 0.05 && d < len * 0.8 ? 0.16 * (1.0 - d / len) : 0.0;
    width = max(width, branch * step(abs(local), branch + 0.02));
    float spike = d > 0.0 ? (1.0 - smoothstep(width - 0.04, width, abs(local))) * (1.0 - smoothstep(len - 0.01, len, d)) : 0.0;
    float sparkle = stars(p * rot(t * 0.05), 16.0, t * 1.5, 0.22) * smoothstep(0.0, 0.03, d) * (1.0 - smoothstep(0.14, 0.24, d));
    vec3 ice = mix(vec3(0.55, 0.85, 1.0), vec3(0.95, 0.99, 1.0), 0.5 + 0.5 * sin(a * 2.0 + t));
    float frosted = fbm(p * 9.0 + t * 0.05);
    vec3 col = mix(ice, vec3(1.0), frosted * 0.5);
    float glow = d > 0.0 ? exp(-d * 22.0) * 0.45 : 0.0;
    float alpha = clamp(max(max(ring, spike * 0.9), glow) + sparkle, 0.0, 1.0);
    return vec4(mix(col, vec3(1.0), sparkle), alpha);
}

vec4 neon(vec2 p, float r, float d, float a, float t, float aa) {
    float pulse = 0.75 + 0.25 * sin(t * 2.4);
    float d1 = abs(d - 0.018);
    float d2 = abs(d - 0.095);
    vec3 pink = vec3(1.0, 0.3, 0.85);
    vec3 cyan = vec3(0.2, 0.9, 1.0);
    float core1 = 1.0 - smoothstep(0.004, 0.004 + aa * 2.0, d1);
    float core2 = 1.0 - smoothstep(0.003, 0.003 + aa * 2.0, d2);
    float glow1 = exp(-d1 * 45.0) * pulse;
    float glow2 = exp(-d2 * 40.0) * (1.25 - pulse * 0.5) + (d > 0.0 ? exp(-d * 9.0) * 0.18 : 0.0);
    float runner = pow(max(0.0, cos(a - t * 2.2)), 60.0) + pow(max(0.0, cos(a + t * 1.7 + PI)), 60.0);
    vec3 col = pink * (glow1 + runner * 0.6) + cyan * glow2 + vec3(1.0) * (core1 + core2) * 0.85;
    float alpha = clamp(glow1 + glow2 + core1 + core2 + runner * 0.5 * exp(-d1 * 30.0), 0.0, 1.0);
    if (d < -0.012) alpha = 0.0;
    return vec4(col / max(alpha, 1e-3), alpha);
}

vec4 galaxy(vec2 p, float r, float d, float a, float t, float aa) {
    if (d < -0.012) return vec4(0.0);
    vec2 q = rot(t * 0.15 + 1.5 / (r + 0.3)) * p;
    float neb = fbm(q * 4.0 + vec2(t * 0.05, 0.0));
    float neb2 = fbm(q * 7.0 - vec2(0.0, t * 0.07));
    float body = 1.0 - smoothstep(0.06 + 0.2 * neb, 0.1 + 0.24 * neb, d);
    vec3 deep = vec3(0.08, 0.05, 0.25);
    vec3 col = mix(deep, vec3(0.45, 0.3, 1.0), smoothstep(0.3, 0.75, neb));
    col = mix(col, vec3(0.95, 0.45, 0.85), smoothstep(0.5, 0.85, neb2) * 0.7);
    float s = stars(q, 22.0, t, 0.3) + stars(p * rot(-t * 0.03), 13.0, t * 0.7, 0.12);
    float edge = exp(-abs(d - 0.004) * 90.0) * 0.6;
    col += vec3(1.0) * s + vec3(0.7, 0.75, 1.0) * edge;
    float alpha = clamp(body * 0.95 + s * smoothstep(0.32, 0.0, d) + edge, 0.0, 1.0);
    return vec4(col, alpha);
}

vec4 sakura(vec2 p, float r, float d, float a, float t, float aa) {
    float ring = band(d, 0.0, 0.035, aa);
    vec3 col = mix(vec3(1.0, 0.62, 0.8), vec3(1.0, 0.9, 0.95), 0.5 + 0.5 * sin(a * 4.0 - t));
    float alpha = ring;
    float petals = 0.0;
    vec3 petalCol = vec3(1.0, 0.72, 0.85);
    for (int i = 0; i < 9; i++) {
        float fi = float(i);
        float th = t * 0.3 + fi * TAU / 9.0 + 0.3 * sin(t * 0.9 + fi * 1.7);
        float rr = inner + 0.13 + 0.06 * sin(t * 1.1 + fi * 2.3);
        vec2 c = rr * vec2(cos(th), sin(th));
        vec2 q = rot(th + t * (0.8 + 0.2 * fi)) * (p - c);
        // A petal: an egg with a notch at its wide end.
        float e = length(vec2(q.x * 1.0, q.y * 1.6 + q.x * q.x * 1.2));
        float notch = smoothstep(0.024, 0.0, length(q - vec2(0.092, 0.0)));
        float petal = (1.0 - smoothstep(0.085 - aa, 0.085 + aa, e)) * (1.0 - notch);
        if (petal > petals) {
            petals = petal;
            petalCol = mix(vec3(1.0, 0.93, 0.97), vec3(0.98, 0.45, 0.7), smoothstep(-0.07, 0.09, q.x));
            petalCol *= 0.85 + 0.15 * smoothstep(0.02, 0.0, abs(q.y)) ;
        }
    }
    float glow = d > 0.0 ? exp(-d * 14.0) * 0.4 : 0.0;
    vec3 c = mix(mix(vec3(1.0, 0.6, 0.8), col, ring), petalCol, petals);
    return vec4(c, clamp(max(max(alpha, petals), glow), 0.0, 1.0));
}

// The crown's shape: 1 inside, in coordinates with its base's middle at 0
// and up positive.
float crown(vec2 q, float aa) {
    if (q.y < -0.01 || abs(q.x) > 0.2) return 0.0;
    float top = 0.055;
    float peak = max(max((1.0 - abs(q.x + 0.13) / 0.075) * 0.12, (1.0 - abs(q.x) / 0.075) * 0.15),
                     (1.0 - abs(q.x - 0.13) / 0.075) * 0.12);
    float body = (1.0 - smoothstep(top + peak - aa, top + peak + aa, q.y)) * (1.0 - smoothstep(0.17 - aa, 0.17 + aa, abs(q.x)))
               * smoothstep(-0.01, 0.0, q.y);
    float side = top + 0.12 + 0.012;
    float mid = top + 0.15 + 0.012;
    float nearest = min(min(length(q - vec2(-0.13, side)), length(q - vec2(0.0, mid))), length(q - vec2(0.13, side)));
    float balls = 1.0 - smoothstep(0.02 - aa, 0.02 + aa, nearest);
    return max(body, balls);
}

vec4 royal(vec2 p, float r, float d, float a, float t, float aa) {
    float w = 0.07;
    float ring = band(d, 0.0, w, aa);
    float bevel = cos((clamp(d / w, 0.0, 1.0) - 0.45) * PI);
    vec3 gold = mix(vec3(0.55, 0.33, 0.05), vec3(1.0, 0.84, 0.35), bevel);
    float sweep = pow(max(0.0, cos(a - t * 1.3)), 24.0);
    gold += vec3(1.0, 0.95, 0.8) * sweep * 0.8 * bevel;
    // Gems set in the band.
    float gems = 0.0;
    vec3 gemCol = vec3(0.0);
    for (int i = 0; i < 6; i++) {
        float th = float(i) * TAU / 6.0 - PI / 2.0;
        vec2 c = (inner + w * 0.5) * vec2(cos(th), sin(th));
        float g = 1.0 - smoothstep(0.019 - aa, 0.019 + aa, length(p - c));
        if (g > gems) {
            gems = g;
            gemCol = (i == 0 || i == 3) ? vec3(0.95, 0.15, 0.3) : (i == 1 || i == 4) ? vec3(0.2, 0.5, 1.0) : vec3(0.2, 0.85, 0.5);
            gemCol += vec3(0.6) * smoothstep(0.012, 0.0, length(p - c - vec2(-0.006, 0.006)));
        }
    }
    vec2 cq = (p - vec2(0.0, inner + w * 0.5)) / 1.45;
    float cr = crown(cq, aa / 1.45);
    vec3 crownCol = mix(vec3(0.75, 0.5, 0.1), vec3(1.0, 0.88, 0.4), smoothstep(0.0, 0.2, cq.y + cq.x * 0.3));
    crownCol += vec3(1.0, 0.95, 0.8) * pow(max(0.0, sin(cq.x * 14.0 - t * 2.0)), 16.0) * 0.6;
    float jewel = 1.0 - smoothstep(0.016 - aa, 0.016 + aa, length(cq - vec2(0.0, 0.03)));
    crownCol = mix(crownCol, vec3(0.95, 0.15, 0.3), jewel);
    float glow = d > 0.0 ? exp(-d * 24.0) * 0.35 : 0.0;
    vec3 col = mix(mix(gold, gemCol, gems), crownCol, cr);
    float alpha = max(max(ring, cr), glow);
    if (glow > ring && cr < 0.01) col = vec3(1.0, 0.8, 0.3);
    return vec4(col, clamp(alpha, 0.0, 1.0));
}

vec4 glitch(vec2 p, float r, float d, float a, float t, float aa) {
    float tick = floor(t * 10.0);
    float slice = floor((p.y + 1.0) * 14.0);
    float jump = hash(vec2(slice, tick)) > 0.86 ? (hash(vec2(tick, slice + 3.0)) - 0.5) * 0.12 : 0.0;
    vec2 q = p + vec2(jump, 0.0);
    float shift = 0.012 + 0.012 * hash(vec2(tick, 1.0));
    float rr = length(q + vec2(shift, 0.0)) - inner;
    float rg = length(q) - inner;
    float rb = length(q - vec2(shift, 0.0)) - inner;
    float w = 0.05;
    vec3 c = vec3(band(rr, 0.0, w, aa), band(rg, 0.008, w - 0.008, aa) * 0.9, band(rb, 0.0, w, aa));
    float scan = 0.75 + 0.25 * sin(p.y * 220.0 + t * 30.0);
    float blocks = hash(floor(q * 18.0) + tick) > 0.97 && rg > 0.0 && rg < 0.2 ? 1.0 : 0.0;
    c = c * scan + vec3(0.2, 1.0, 0.9) * blocks;
    float alpha = clamp(max(max(c.r, c.g), c.b), 0.0, 1.0);
    return vec4(c / max(alpha, 1e-3), alpha);
}

vec4 voidFrame(vec2 p, float r, float d, float a, float t, float aa) {
    if (d < -0.012) return vec4(0.0);
    vec2 q = rot(t * 0.7 + 2.2 / (r + 0.15)) * p;
    float swirl = fbm(q * 5.0);
    float arms = 0.5 + 0.5 * sin(atan(q.y, q.x) * 3.0 + r * 18.0 - t * 2.0);
    float disk = (1.0 - smoothstep(0.03, 0.3, d)) * smoothstep(0.25, 0.8, swirl * 0.7 + arms * 0.45);
    vec3 col = mix(vec3(0.35, 0.05, 0.6), vec3(1.0, 0.45, 0.9), smoothstep(0.4, 0.9, swirl));
    float photon = exp(-abs(d - 0.006) * 120.0);
    float shadow = (1.0 - smoothstep(0.0, 0.32, d)) * 0.6;
    col = col * disk + vec3(0.92, 0.85, 1.0) * photon;
    float alpha = clamp(max(max(disk, photon), shadow), 0.0, 1.0);
    return vec4(col / max(max(disk, photon), 1e-3) * max(disk, photon) / max(alpha, 1e-3), alpha);
}

float hash3(vec3 p) {
    p = fract(p * vec3(123.34, 456.21, 789.53));
    p += dot(p, p.yzx + 45.32);
    return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    vec3 u = f * f * (3.0 - 2.0 * f);
    float a = mix(mix(hash3(i), hash3(i + vec3(1.0, 0.0, 0.0)), u.x),
                  mix(hash3(i + vec3(0.0, 1.0, 0.0)), hash3(i + vec3(1.0, 1.0, 0.0)), u.x), u.y);
    float b = mix(mix(hash3(i + vec3(0.0, 0.0, 1.0)), hash3(i + vec3(1.0, 0.0, 1.0)), u.x),
                  mix(hash3(i + vec3(0.0, 1.0, 1.0)), hash3(i + vec3(1.0, 1.0, 1.0)), u.x), u.y);
    return mix(a, b, u.z);
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int k = 0; k < 3; k++) {
        v += a * noise3(p);
        p = p * 2.07 + vec3(1.7, 9.2, 3.1);
        a *= 0.5;
    }
    return v;
}

// Shadow wisps: thin pale ribbons of smoke winding round the avatar, two
// currents going opposite ways, bending in and out as they go, over a dark
// haze, with a silver rim and pale motes. Black and white only. The noise
// is taken round a circle (cos, sin of the angle), so the ribbons follow
// the edge with no seam, and its third axis is the distance out.
vec4 wraith(vec2 p, float r, float d, float a, float t, float aa) {
    if (d < -0.012) return vec4(0.0);
    float bend = 0.05 * sin(a * 3.0 + t * 0.8) + 0.035 * sin(a * 5.0 - t * 1.1);
    float dd = d - bend * smoothstep(0.0, 0.1, d);
    vec3 c1 = vec3(cos(a - t * 0.45) * 1.8, sin(a - t * 0.45) * 1.8, dd * 9.0 + t * 0.15);
    vec3 c2 = vec3(cos(a + t * 0.3) * 2.4, sin(a + t * 0.3) * 2.4, dd * 12.0 - t * 0.1 + 7.0);
    float r1 = 1.0 - abs(fbm3(c1) * 2.0 - 1.0);
    float r2 = 1.0 - abs(fbm3(c2) * 2.0 - 1.0);
    float ribbons = pow(r1, 7.0) + pow(r2, 9.0) * 0.7;
    float reach = 1.0 - smoothstep(0.03, 0.31, d);
    ribbons *= reach * smoothstep(-0.012, 0.01, d);
    float haze = (1.0 - smoothstep(0.0, 0.17, dd)) * (0.45 + 0.35 * fbm3(c1 * 0.6));
    vec3 col = mix(vec3(0.03, 0.03, 0.04), vec3(0.95, 0.96, 0.98), clamp(ribbons * 1.4, 0.0, 1.0));
    float rim = exp(-abs(d - 0.004) * 140.0) * (0.65 + 0.35 * sin(t * 1.7 + a * 2.0));
    float motes = stars(rot(t * 0.3) * p, 17.0, t * 1.3, 0.12) * smoothstep(0.03, 0.1, d) * (1.0 - smoothstep(0.24, 0.34, d));
    col = mix(col, vec3(1.0), clamp(rim + motes, 0.0, 1.0));
    float alpha = clamp(haze * 0.75 + ribbons + rim + motes, 0.0, 1.0);
    return vec4(col, alpha);
}

void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * 2.0;
    p.y = -p.y;
    float r = length(p);
    float d = r - inner;
    float a = atan(p.y, p.x);
    float t = time;
    float aa = max(pixel, 0.002);
    vec4 c;
    if (kind < 0.5) c = aurora(p, r, d, a, t, aa);
    else if (kind < 1.5) c = inferno(p, r, d, a, t, aa);
    else if (kind < 2.5) c = frost(p, r, d, a, t, aa);
    else if (kind < 3.5) c = neon(p, r, d, a, t, aa);
    else if (kind < 4.5) c = galaxy(p, r, d, a, t, aa);
    else if (kind < 5.5) c = sakura(p, r, d, a, t, aa);
    else if (kind < 6.5) c = royal(p, r, d, a, t, aa);
    else if (kind < 7.5) c = glitch(p, r, d, a, t, aa);
    else if (kind < 8.5) c = voidFrame(p, r, d, a, t, aa);
    else c = wraith(p, r, d, a, t, aa);
    // Nothing reaches past the square's edge.
    float a2 = c.a * (1.0 - smoothstep(0.96, 1.0, r));
    fragColor = vec4(clamp(c.rgb, 0.0, 1.0) * a2, a2) * qt_Opacity;
}
