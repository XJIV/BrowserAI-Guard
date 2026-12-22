// The living picture, step 1: one dot per letter. Red channel = how bright, green = red or not.
// Step 2 (letters.hlsl) turns every dot into a letter. Compiled for Windows' own ps_3_0.
sampler2D src : register(s0);
sampler2D noiseMap : register(s1);     // 258 x 258 random dots, made by Picture.ps1 (edges repeat)
float4 c0 : register(c0);              // cells across, cells down, cell width, cell height
float4 c1 : register(c1);              // middle x, middle y, size, time
float4 c2 : register(c2);              // four state numbers, 0 to 1 (see each picture)
float4 c3 : register(c3);              // look x, look y, cos yaw, sin yaw
float4 c4 : register(c4);              // cos pitch, sin pitch, blink, spin
#define T c1.w
static const float TAU = 6.2831853;
static const float3 L = float3(-0.4615, 0.6019, 0.6521);

float2 rnd(float2 p) { return tex2Dlod(noiseMap, float4((frac(floor(p) / 256.0) * 256.0 + 1.5) / 258.0, 0, 0)).rg; }
float h21(float2 p) { return rnd(p).r; }
float2 smoothMap(float2 p) { float2 i = floor(p), f = p - i; f = f * f * (3.0 - 2.0 * f);
    return tex2Dlod(noiseMap, float4((frac(i / 256.0) * 256.0 + 1.5 + f) / 258.0, 0, 0)).rg; }
float n2(float2 p) { return smoothMap(p).r; }
float n3(float3 p) { float k = floor(p.z), f = p.z - k; f = f * f * (3.0 - 2.0 * f);
    float2 r = smoothMap(p.xy + k * float2(37, 17)); return lerp(r.r, r.g, f); }
float ell(float3 p, float3 r) { return (length(p / r) - 1.0) * min(r.x, min(r.y, r.z)); }
float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * 0.25; }
float3 toModel(float3 v) { float y = v.y * c4.x - v.z * c4.y, z = v.y * c4.y + v.z * c4.x; return float3(v.x * c3.z - z * c3.w, y, v.x * c3.w + z * c3.z); }
float3 toView(float3 p) { float x = p.x * c3.z + p.z * c3.w, z = -p.x * c3.w + p.z * c3.z; return float3(x, p.y * c4.x + z * c4.y, -p.y * c4.y + z * c4.x); }

// loose letters in the background, kept away from the picture
float2 ground(float2 c, float2 u, float dist, float bad) {
    float bx = floor(c.x / 4.0);
    float n = n2(u * float2(4, 7) + float2(63, 69)) * 0.62 + n2(u * float2(13, 22) + 140.0) * 0.38;
    float k = floor(T * 0.5 + h21(float2(bx, c.y)) * 9.0), a = smoothstep(1.02, 1.7, dist);
    float r = bad * step(0.72, h21(float2(bx + 55.0, c.y + 5.0)));
    float2 o = 0;
    if (h21(float2(bx + 3.0, c.y + k * 3.0)) > 0.99) o = float2(0.2 * a, 0);
    if (n > 0.63 && h21(float2(bx + k * 7.0, c.y)) > 0.3) o = float2((0.14 + (n - 0.63) * 2.0) * a, r);
    return o;
}
float2 draw(float2 c, float2 u);
float4 main(float2 uv : TEXCOORD) : COLOR {
    float2 c = min(floor(uv * c0.xy), c0.xy - 1.0);
    float2 u = float2((c.x + 0.5) * c0.z - c1.x, c1.y - (c.y + 0.5) * c0.w) / c1.z;
    return float4(saturate(draw(c, u)), 0, 1);
}

// Finds the surface, then measures its slope, in one loop (so the shape is compiled only once).
#define MARCH(SHAPE, uu, RAD, STEPS, EASE) \
    float z = -9.0, d0 = 0; float3 n = float3(0, 0, 1), hp = 0; int kind = 0; float4 mark = 0; \
    float qq = dot(uu, uu); \
    if (qq < RAD * RAD) { \
        float zz = sqrt(RAD * RAD - qq), endz = -zz, phase = 0; float3 g = 0; \
        [loop] for (int i = 0; i < STEPS; i++) { \
            float3 v = float3(uu, zz); \
            if (phase > 1.5) v += phase < 2.5 ? float3(0.012, 0, 0) : phase < 3.5 ? float3(0, 0.012, 0) : float3(0, 0, 0.012); \
            float4 m; int id; float3 p = toModel(v); float d = SHAPE(p, id, m); \
            if (phase < 0.5) { \
                if (d < 0.006) { phase = 2.0; z = zz; d0 = d; hp = p; kind = id; mark = m; } \
                else { zz -= max(0.008, d * EASE); if (zz < endz) break; } \
            } else { \
                if (phase < 2.5) g.x = d - d0; else if (phase < 3.5) g.y = d - d0; else g.z = d - d0; \
                phase += 1.0; if (phase > 4.5) break; \
            } } \
        n = normalize(g + 1e-5); }

// BrowserAI Guard: a brain. It fills up while Chrome downloads it, and a cage closes on it.
// c2 = trouble, how full, cage, asleep
#define BAD c2.x
#define LEVEL c2.y
#define CAGE c2.z
#define SLEEP c2.w
float brain(float3 p, out int id, out float4 m) {
    id = 0; float fold = 1.0; float3 q = float3(abs(p.x) - 0.25, p.y - 0.13, p.z);
    float d = smin(ell(q, float3(0.36, 0.5, 0.82)), ell(float3(q.x - 0.12, p.y + 0.12, p.z - 0.12), float3(0.26, 0.26, 0.42)), 0.12);
    float c = ell(p - float3(0, -0.4, -0.5), float3(0.42, 0.22, 0.3)); if (c < d) { d = c; id = 1; }
    float s = max(length(float2(p.x, p.z + 0.22 - (p.y + 0.4) * 0.2)) - 0.1, abs(p.y + 0.62) - 0.28); if (s < d) { d = s; id = 2; }
    if (d < 0.1) {
        if (id == 0) {
            float3 w = p * 4.6 + float3(9, 3, 5); w += 1.1 * float3(n3(p * 3.1 + 20.0), n3(p * 3.1 + 27.0), n3(p * 3.1 + 33.0));
            fold = smoothstep(0.02, 0.26, abs(n3(w + 40.0) - 0.5) * 2.0);
        } else if (id == 1) fold = smoothstep(0.1, 0.75, abs(sin(p.y * 40.0 + p.z * 6.0)));
        d += (1.0 - fold) * 0.06;
    }
    m = fold; return d;
}
float2 draw(float2 c, float2 u) {
    float drop = (1.0 - CAGE) * 2.6, front = 0, back = 0;
    if (CAGE > 0.02 && abs(u.x) < 1.06) {
        float R = 1.04, y = u.y - drop, dz = sqrt(max(0.0, 1.0 - u.x * u.x / R / R)), a = asin(clamp(u.x / R, -1.0, 1.0)) + 0.13, N = 16.0 / TAU, e = 0.12;
        float f = abs(frac(a * N + 0.5) - 0.5) / N * dz, b = abs(frac((TAU * 0.5 - a) * N + 0.5) - 0.5) / N * dz;
        if (y > -0.9 - e * dz && y < 0.92 - e * dz && f < 0.02) front = 0.95 - 0.4 * abs(u.x);
        if (y > -0.9 + e * dz && y < 0.92 + e * dz && b < 0.02) back = 0.26;
        float3 q = y - float3(0.92, 0.02, -0.9);
        float3 qf = abs(q + e * dz), qb = abs(q - e * dz);
        if (min(qf.x, min(qf.y, qf.z)) < 0.03) front = 0.88 + 0.12 * sin(u.x * 3.0 + T); else if (min(qb.x, min(qb.y, qb.z)) < 0.02) back = 0.32;
        float2 k = float2(u.x, y + 0.3);                                   // the lock
        if (abs(k.x) < 0.2 && k.y > -0.23 && k.y < 0.24) front = 0.04;
        if (abs(k.x) < 0.15 && abs(k.y + 0.05) < 0.13) front = (length(k + float2(0, 0.02)) < 0.035 || (abs(k.x) < 0.014 && k.y < 0.0 && k.y > -0.12)) ? 0.06 : 1.0;
        else if (abs(length(k - float2(0, 0.09)) - 0.1) < 0.024 && k.y > 0.07) front = 0.9;
    }
    float2 o; float top = -0.95 + 1.85 * LEVEL; float2 uu = u / 0.98;
    MARCH(brain, uu, 1.05, 60, 0.75)
    if (front > 0.0) o = float2(front, 0);
    else if (z > -5.0) {
        float fo = mark.x, h = h21(c + float2(0, floor(T * 7.0))), li = max(0.0, dot(n, L)), rim = pow(1.0 - saturate(n.z), 2.0);
        if (hp.y > top + (h21(float2(c.x, 9)) - 0.5) * 0.14) {
            float g = rim > 0.42 ? 0.34 : fo < 0.45 ? 0.2 : 0.0; if (h21(c + float2(0, floor(T * 1.5))) > 0.9) g = 0.4;
            o = float2(g * (0.75 + 0.25 * sin(T * 1.4 + hp.y * 6.0)), BAD);
        } else {
            float b = (0.2 + 0.8 * li) * lerp(0.14, 1.0, fo) + rim * 0.12; b *= 0.93 + 0.07 * sin(T * 3.0 + hp.z * 4.0);
            if (SLEEP < 0.5) b = max(b, smoothstep(0.68, 0.74, n3(hp * 3.2 + float3(T * 0.9, 60, 70.0 - T * 0.7))) * fo);
            if (abs(hp.y - top) < 0.05 && LEVEL < 0.98) b = 0.75 + h * 0.25;
            o = float2(max(0.05, b * (1.0 - SLEEP * 0.22)), BAD);
        }
    }
    else if (back > 0.0) o = float2(back, 0);
    else {
        o = ground(c, u, length(u * float2(0.92, 1)), BAD);
        if (BAD > 0.3 && abs(u.x) < 0.55 && u.y > top) {                   // the download, falling in
            float f = frac(u.y * 0.8 + T * (0.7 + h21(float2(c.x, 4)) * 0.8) + h21(float2(c.x, 1)));
            if (f < 0.22 && h21(float2(c.x, 2)) > 0.5) o = float2(0.95 - f * 3.6, 1);
        }
    }
    return o;
}
