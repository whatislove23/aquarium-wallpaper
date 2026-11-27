// All GPU code, compiled at launch.
let SHADERS = """
#include <metal_stdlib>
using namespace metal;

struct Frame {
    float4x4 viewProj;
    float4 light;      // xyz: towards the sun
    float4 cam;        // xyz: eye
    float4 params;     // time, water depth fog, glyph aspect, 0
    float4 grid;       // cols, rows, particle count, 0
    float4 dpos[24];   // stirrings of the water: xyz, strength
    float4 dvel[24];   // their direction of flow, and how long ago (s)
    float4 counts;     // how many
    float4 place;      // this screen on the canvas: origin x, y, zoom, guides on
    float4 place2;     // grid offset inside the screen
};
struct Inst {
    float4x4 model;
    float4 swim;       // phase, amplitude, bend, flap phase
    float4 extra;      // glow boost
};

// ---------------------------------------------------------------- scene pass
struct SOut {
    float4 pos [[position]];
    float3 color;
    float3 n;
    float3 wpos;
    float glow;
    float kind;
    float seed;
    float flex;
    float b;
};

vertex SOut vScene(uint vid [[vertex_id]], const device float* V [[buffer(0)]],
                   constant Frame& F [[buffer(1)]], constant Inst& I [[buffer(2)]]) {
    const device float* a = V + vid * 16;
    float3 p = float3(a[0], a[1], a[2]);
    float3 n = float3(a[3], a[4], a[5]);
    float flex = a[9], glow = a[10], b = a[12], seed = a[13];
    int k = int(a[11] + 0.5);
    float t = F.params.x;

    // fish: a wave runs from head to tail, bigger towards the tail; turning bends the whole body
    if (k == 2 || k == 3 || k == 7) {
        float s = flex;
        // the swimming wave: about one wavelength along the body, small at the head, wide at the tail
        float A = I.swim.y * (0.012 + 0.17 * s * s);
        // a turn: both ends towards the inside of the turn
        float bend = I.swim.z * (s - 0.42) * (s - 0.42) * 1.6;
        p.z += A * sin(6.0 * s - I.swim.x) + bend;
        if (k == 3) p.z += 0.025 * b * sin(I.swim.x * 0.8 + s * 9.0);
        if (k == 7) p.z += 0.02 * b * b * sin(I.swim.x * 1.2 + p.y * 12.0);
    }
    // pectoral fins row like oars
    if (k == 4 || k == 5) {
        float side = (k == 4) ? -1.0 : 1.0;
        float beat = sin(I.swim.w + (side > 0 ? 0.0 : 1.9));
        float reach = I.extra.y;                  // wide strokes when slow, tucked in when fast
        p.z += side * b * 0.1 * (0.4 + 0.6 * reach * (0.6 + 0.6 * beat));
        p.x += b * 0.05 * reach * beat;
        p.z += I.swim.y * (0.012 + 0.17 * 0.09) * sin(6.0 * 0.3 - I.swim.x) + I.swim.z * 0.0225 * 1.6;
    }
    // crab legs step in a ripple; a ray's wings wave; a jellyfish bell pulses and its tentacles trail
    if (k == 9) {
        float ph = I.swim.x + seed * 6.2832;
        p.y += I.swim.y * 0.05 * max(sin(ph), 0.0) * b;
        p.z += I.swim.y * 0.03 * cos(ph) * b;
    }
    if (k == 10) p.y += I.swim.y * 0.22 * flex * flex * sin(I.swim.x - flex * 2.5);
    if (k == 11) { float pulse = 1.0 + 0.13 * sin(I.swim.x) * b; p.x *= pulse; p.z *= pulse; p.y *= 1.0 - 0.08 * sin(I.swim.x); }
    if (k == 12) {
        float sw = b * b;
        p.x += sw * 0.12 * sin(I.swim.x * 0.6 + seed * 6.28 + b * 3.0);
        p.z += sw * 0.1 * cos(I.swim.x * 0.5 + seed * 4.0 + b * 2.0);
    }
    float4 w = I.model * float4(p, 1);
    float3 wn = normalize((I.model * float4(n, 0)).xyz);

    // reef: sways with the surge, and leans away from fish and the cursor that swim through it
    if (k == 1) {
        float f = flex * flex;
        float3 off = float3(sin(t * 0.6 + w.x * 0.8 + seed * 6.28) * 0.06,
                            0.0,
                            sin(t * 0.45 + w.z * 1.1 + seed * 3.1) * 0.035) * f;
        // every stirring of the water (a fish going by, a nibble, the cursor) drags the plant along its flow
        // and pushes it aside; afterwards the plant springs back and wobbles until it settles
        int nd = int(F.counts.x);
        float touch = 0.0;
        for (int i = 0; i < nd; i++) {
            float3 d = w.xyz - F.dpos[i].xyz;
            float r2 = dot(d, d);
            float reach = exp(-r2 / 0.18);
            if (reach < 0.01) continue;
            float age = F.dvel[i].w;
            float spring = exp(-age * 1.6) * cos(age * 7.0 + seed * 2.0);
            float3 flow = F.dvel[i].xyz;
            float3 aside = normalize(float3(d.x, 0.15, d.z) + float3(0.0001, 0, 0));
            off += (flow * 0.35 + aside * 0.12) * reach * F.dpos[i].w * spring * f;
            touch += reach * F.dpos[i].w * exp(-age * 1.2);
        }
        w.xyz += off;
        glow += f * 0.8 * min(touch, 1.5);
    }

    SOut o;
    o.pos = F.viewProj * w;
    o.color = float3(a[6], a[7], a[8]);
    o.n = wn;
    o.wpos = w.xyz;
    o.glow = glow + I.extra.x;
    o.kind = float(k);
    o.seed = seed;
    o.flex = flex;
    o.b = b;
    return o;
}

struct GOut { float4 color [[color(0)]]; float4 aux [[color(1)]]; };

fragment GOut fScene(SOut in [[stage_in]], constant Frame& F [[buffer(1)]], bool front [[front_facing]]) {
    float t = F.params.x;
    float3 view = normalize(F.cam.xyz - in.wpos);
    float3 n = normalize(in.n);
    if (dot(n, view) < 0) n = -n;
    float3 L = normalize(F.light.xyz);
    float diff = max(dot(n, L), 0.0);
    float rim = pow(1.0 - max(dot(n, view), 0.0), 3.0);
    int k = int(in.kind + 0.5);
    float3 c = in.color * (0.22 + 0.95 * diff) + in.color * rim * 0.3;
    if (k == 1) c *= 0.55 + 0.6 * smoothstep(0.0, 0.6, in.flex + 0.15);
    float3 hv = normalize(L + view);
    float spec = pow(max(dot(n, hv), 0.0), 24.0);
    bool isFish = (in.kind > 1.5 && in.kind < 7.5 && in.kind != 6.0) || (in.kind > 8.5 && in.kind < 11.5);
    if (isFish) c += float3(0.9, 0.95, 1.0) * spec * 0.12;
    // how lit this surface is, apart from its colour: this picks the density of the letter
    float shade = clamp(0.1 + 0.8 * diff + 0.12 * rim + (isFish ? 0.25 * spec : 0.0), 0.0, 0.999);
    if (k == 1) shade *= 0.6 + 0.4 * smoothstep(0.0, 0.6, in.flex + 0.15);

    // caustics: bright wobbling nets of light on the sand and on the tops of things
    float up = max(n.y, 0.0);
    float2 q = in.wpos.xz * 2.2;
    float ca = sin(q.x * 2.1 + sin(q.y * 1.7 + t * 0.9) * 1.6) * sin(q.y * 2.4 - t * 0.7 + sin(q.x * 1.3 + t * 0.5));
    ca = pow(max(ca, 0.0), 2.0);
    if (k == 6) c *= 0.85 + 0.35 * ca;
    else if (k == 0 || k == 1) c *= 1.0 + 0.5 * ca * up;

    // self-glow pulses slowly, each thing in its own time
    float pulse = 0.75 + 0.25 * sin(t * 1.3 + in.seed * 6.28 + in.wpos.x);
    float g = in.glow * pulse;

    // water swallows colour with distance
    float dist = length(in.wpos - F.cam.xyz);
    float fog = 1.0 - exp(-max(dist - 3.5, 0.0) * F.params.y);
    float3 water = float3(0.0, 0.02, 0.04);
    c = mix(c, water, fog * 0.85);
    g *= 1.0 - fog * 0.6;

    GOut o;
    o.color = float4(c + in.color * g * 0.35, g);
    o.aux = float4(dist, in.kind + shade * 0.98, n.x, n.y);
    if (k == 3 || k == 4 || k == 5 || k == 7 || k == 12) {
        float2 gb = float2(dfdx(in.b), dfdy(in.b));
        float l = length(gb);
        o.aux.zw = l > 1e-6 ? gb / l : float2(0, 1);
    }
    return o;
}

// ---------------------------------------------------------------- from pixels to letters
constant char RAMP_DENSE[] = ".:-=+*oxXO0#%&8@";
constant int RAMP_N = 16;
constant uchar RAMP_REEF[] = { '.', ':', ';', '+', 'o', '*', 'O', '0', '8', '@' };
constant uchar RAMP_ROCK[]  = { '.', ':', ';', '+', '=', '*', '#' };
constant uchar RAMP_SAND[]  = { ' ', ' ', '.', '.', ',', '~', '~' };

inline float cellDepth(texture2d<float, access::read> aux, int2 c, int2 size) {
    if (c.x < 0 || c.y < 0 || c.x >= size.x || c.y >= size.y) return 1e4;
    float d = 1e4;
    for (int j = 0; j < 2; j++) for (int i = 0; i < 2; i++) d = min(d, aux.read(uint2(c * 2 + int2(i, j))).x);
    return d;
}

kernel void kAscii(texture2d<float, access::read> col [[texture(0)]], texture2d<float, access::read> aux [[texture(1)]],
                   texture2d<float, access::write> cells [[texture(2)]], texture2d<float, access::write> energy [[texture(3)]],
                   constant Frame& F [[buffer(0)]], constant float* cov [[buffer(1)]],
                   constant float4* motes [[buffer(2)]], uint2 gid [[thread_position_in_grid]]) {
    int2 size = int2(F.grid.xy);
    if (int(gid.x) >= size.x || int(gid.y) >= size.y) return;
    int2 c = int2(gid);
    float t = F.params.x;

    float3 sum = 0; float gsum = 0; int covered = 0; float dmin = 1e4; float kind = -1; float shsum = 0;
    for (int j = 0; j < 2; j++) for (int i = 0; i < 2; i++) {
        uint2 px = uint2(c * 2 + int2(i, j));
        float4 a = aux.read(px);
        if (a.x < 9000) {
            float4 s = col.read(px);
            sum += s.rgb; gsum += s.a; covered++;
            shsum += a.y - floor(a.y);
            if (a.x < dmin) { dmin = a.x; kind = floor(a.y); }
        }
    }
    uchar g = ' ';
    float3 ink = 0;
    float glow = 0;
    if (covered > 0) {
        float3 cc = sum / covered;
        glow = gsum / covered;
        // brightness by the strongest channel, so saturated colours read as bright
        float lum = clamp(max(cc.r, max(cc.g, cc.b)) * 1.15 + glow * 0.3, 0.0, 1.0);
        int k = int(kind + 0.5);
        float shade = shsum / covered;
        bool fishy = (k == 2 || k == 3 || k == 4 || k == 5 || k == 7 || k == 9 || k == 10 || k == 11);
        // a silhouette: only around fish bodies, where the water shows through next to them
        float dl = cellDepth(aux, c + int2(-1, 0), size), dr = cellDepth(aux, c + int2(1, 0), size);
        float du = cellDepth(aux, c + int2(0, -1), size), dd = cellDepth(aux, c + int2(0, 1), size);
        float far = dmin + 0.6;
        bool edge = (k == 2) && (covered < 3 || ((dl > dmin + 5.0 || dr > dmin + 5.0 || du > dmin + 5.0 || dd > dmin + 5.0) && covered < 4));
        if (edge) {
            float gx = min(dr, 30.0) - min(dl, 30.0), gy = min(dd, 30.0) - min(du, 30.0);
            float ax = abs(gx), ay = abs(gy) * F.params.z;
            if (ax > 2.2 * ay) g = (gx > 0) ? ')' : '(';
            else if (ay > 2.2 * ax) g = (gy < 0) ? '_' : '-';
            else g = (gx * gy > 0) ? '/' : '\\\\';
            ink = cc * 0.9;
        } else if (k == 3 || k == 4 || k == 5 || k == 7 || k == 12) {
            // fins and tails: strokes along their rays; the edge of the fin a little brighter
            float2 r = aux.read(uint2(c * 2)).zw;
            float ax = abs(r.x), ay = abs(r.y) * F.params.z;
            if (ax > 2.0 * ay) g = '-';
            else if (ay > 2.0 * ax) g = '|';
            else g = (r.x * r.y > 0) ? '\\\\' : '/';
            ink = cc * 1.05;
        } else if (fishy) {
            // dense letters for fish, the denser the brighter
            float l = (k == 2) ? shade : shade * 0.75;
            int i = clamp(int(pow(l, 0.85) * float(RAMP_N - 1)), 0, RAMP_N - 1);
            g = uchar(RAMP_DENSE[i]);
            ink = cc;
        } else if (k == 6) {
            // a quiet floor: a light scatter of grey grains
            float h = fract(sin(dot(float2(c), float2(12.9898, 78.233))) * 43758.5453);
            g = (h < 0.28 * lum + 0.06) ? ((h < 0.04) ? ',' : '.') : ' ';
            ink = cc;
        } else if (k == 0) {
            int i = clamp(int(shade * 7.5), 0, 6);
            g = RAMP_ROCK[i];
            ink = cc * 0.55;
        } else if (covered < 4 || dl > far || dr > far || du > far || dd > far) {
            // thin branches and the rims of corals: a stroke along the branch, from its normal
            float2 n = float2(aux.read(uint2(c * 2)).z, aux.read(uint2(c * 2)).w);
            float ax = abs(n.x), ay = abs(n.y);
            if (ax > 2.0 * ay) g = '|';
            else if (ay > 2.0 * ax) g = '-';
            else g = (n.x * n.y > 0) ? '\\\\' : '/';
            ink = cc * 1.1;
        } else {
            int i = clamp(int(shade * 10.0), 0, 9);
            g = RAMP_REEF[i];
            ink = cc;
        }
        if (glow > 0.35 && k == 1) { g = (glow > 0.7) ? '@' : 'o'; ink = cc * 1.3; }
    } else {
        // open water: slanted shafts of sunlight, drawn sparsely
        float u = float(c.x) + float(c.y) * 0.45;
        float shaft = 0;
        for (int b = 0; b < 5; b++) {
            float centre = fract(0.13 + 0.21 * b + 0.015 * sin(t * 0.2 + b)) * (float(size.x) + float(size.y) * 0.45);
            float wd = 6.0 + 3.0 * sin(t * 0.3 + b * 1.7);
            shaft += exp(-pow((u - centre) / wd, 2.0)) * (0.6 + 0.4 * sin(t * 0.5 + b * 2.3));
        }
        shaft *= clamp(1.2 - float(c.y) / float(size.y), 0.15, 1.0);
        if (shaft > 0.35 && ((c.x * 3 + c.y * 2) % 7 == 0)) { g = '/'; ink = float3(0.16, 0.30, 0.40) * shaft; }
        else if (((c.x * 13 + c.y * 7 + int(t * 0.5)) % 211) == 0) { g = '.'; ink = float3(0.2, 0.3, 0.42); }
    }

    // plankton and bubbles, already projected onto this screen's grid: (col, row, depth, brightness [< 0 for bubbles])
    int nm = int(F.grid.z);
    for (int m = 0; m < nm; m++) {
        float4 p = motes[m];
        if (int(p.x) == c.x && int(p.y) == c.y && p.z < dmin) {
            float b = abs(p.w);
            if (p.w >= 2.0) { g = '@'; ink = float3(1.0, 0.78, 0.38); glow = 1.0; }
            else if (p.w < 0) { g = (b > 0.6) ? 'O' : 'o'; ink = float3(0.55, 0.75, 0.9) * (0.5 + 0.5 * b); glow = 0.1; }
            else { g = (b > 0.7) ? '*' : (b > 0.3 ? '+' : '.'); ink = float3(0.4, 0.95, 1.0) * (0.25 + 0.75 * b); glow = b * 0.8; }
        }
    }
    // alignment guides: lines fixed on the canvas, so they only meet across a bezel when the screens line up
    if (F.place.w > 0.5) {
        float z = F.place.z;
        float2 o = F.place.xy;
        float left = o.x + (float(c.x) * F.place2.z + F.place2.x) / z, right = o.x + (float(c.x + 1) * F.place2.z + F.place2.x) / z;
        float top = o.y + (float(c.y) * F.place2.w + F.place2.y) / z, bottom = o.y + (float(c.y + 1) * F.place2.w + F.place2.y) / z;
        float3 pink = float3(1.0, 0.35, 0.85);
        if (floor(bottom / 120.0) > floor(top / 120.0)) { g = '-'; ink = pink; }
        else if (floor(right / 240.0) > floor(left / 240.0)) { g = '|'; ink = pink; }
        else if (floor((right - top) / 240.0) > floor((left - bottom) / 240.0)) { g = '\\\\'; ink = pink * 0.8; }
    }
    ink = clamp(ink, 0.0, 1.0);
    cells.write(float4(ink, float(g - 32) / 255.0), gid);
    float covg = cov[min(uint(g - 32), 95u)];
    energy.write(float4(ink * covg + ink * glow * 1.3, 1), gid);
}

// ---------------------------------------------------------------- glow
struct BP { int dx; int dy; int r; int pad; };
kernel void kBlur(texture2d<float, access::read> src [[texture(0)]], texture2d<float, access::write> dst [[texture(1)]],
                  constant float* w [[buffer(0)]], constant BP& bp [[buffer(1)]], uint2 gid [[thread_position_in_grid]]) {
    int W = src.get_width(), H = src.get_height();
    if (int(gid.x) >= W || int(gid.y) >= H) return;
    float3 acc = 0;
    for (int q = -bp.r; q <= bp.r; q++) {
        int x = int(gid.x) + q * bp.dx, y = int(gid.y) + q * bp.dy;
        if (x < 0 || y < 0 || x >= W || y >= H) continue;
        acc += src.read(uint2(x, y)).rgb * w[q + bp.r];
    }
    dst.write(float4(acc, 1), gid);
}
kernel void kCombine(texture2d<float, access::read> nearT [[texture(0)]], texture2d<float, access::read> farT [[texture(1)]],
                     texture2d<float, access::write> outG [[texture(2)]], uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= outG.get_width() || gid.y >= outG.get_height()) return;
    float3 g = 0.9 * nearT.read(gid).rgb + 0.45 * farT.read(gid).rgb;
    outG.write(float4(clamp(g, 0.0, 1.0), 1), gid);
}

// ---------------------------------------------------------------- letters on screen
struct VOut { float4 pos [[position]]; };
vertex VOut vFull(uint vid [[vertex_id]]) {
    float2 p[3] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
    VOut o; o.pos = float4(p[vid], 0, 1); return o;
}
struct U { float2 cell; float2 offset; float2 grid; float2 sample; };
fragment float4 fLetters(VOut in [[stage_in]], constant U& u [[buffer(0)]],
                         texture2d<float> atlas [[texture(0)]], texture2d<float> cells [[texture(1)]],
                         texture2d<float> glow [[texture(2)]]) {
    constexpr sampler lin(filter::linear, address::clamp_to_edge);
    float2 p = in.pos.xy * u.sample.x - u.offset;
    float2 size = u.grid * u.cell;
    float3 col = float3(0);
    if (p.x >= 0 && p.y >= 0 && p.x < size.x && p.y < size.y) {
        uint2 c = uint2(p / u.cell);
        float4 cell = cells.read(c);
        uint g = uint(cell.a * 255.0 + 0.5);
        uint2 lp = uint2(p - float2(c) * u.cell);
        float a = atlas.read(uint2(g * uint(u.cell.x) + lp.x, lp.y)).r;
        col = cell.rgb * a;
    }
    col += glow.sample(lin, p / size).rgb;
    return float4(min(col, float3(1.0)), 1.0);
}
"""
