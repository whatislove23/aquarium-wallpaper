import simd

// A species is a shape and a paint job. Every fish is built in its own frame:
// nose at x = +0.5, tail root at x = -0.5, back towards +y, sides along z; s runs 0 (nose) .. 1 (tail root).
struct Species {
    let id: String
    let name: String
    let length: Float            // body length in world units
    let depth: Float             // half height at the deepest point, as a share of the length
    let width: Float             // half width, as a share of the half height
    let deepestAt: Float         // where along the body it is deepest
    let snout: Float             // >1 a pointed nose, <1 a blunt one
    let peduncle: Float          // the narrow tail stalk, as a share of the depth
    let dorsal: [(Float, Float, Float, Float)]   // s0, s1, height (share of length), sweep back
    let anal: (Float, Float, Float)
    let tailLength: Float, tailFork: Float, tailSpread: Float
    let pectoral: Float
    let finColor: F3, finEdge: F3, tailColor: F3
    let cruise: Float            // how hard it swims when nothing is going on
    let paint: (_ s: Float, _ v: Float) -> (F3, Float)    // v: -1 belly .. 1 back → colour, self-glow

    func halfHeight(_ s: Float) -> Float {
        let d = depth
        if s < deepestAt { return d * pow(sin(0.5 * PI * s / deepestAt), 1 / snout) }
        let tail = mixf(1, peduncle, smooth(deepestAt, 0.93, s))
        return d * tail
    }
    func halfWidth(_ s: Float) -> Float { halfHeight(s) * width * (1 - 0.35 * s) }
    var swatch: F3 { paint(0.45, 0.2).0 }
    // 0: tail swimmer, 1: rows with its pectorals (tangs, angels), 2: hovers (mandarin), 3: darts and stops (goby, gramma)
    var style: Int {
        switch id {
        case "bluetang", "yellowtang", "emperor", "idol": return 1
        case "mandarin": return 2
        case "neon", "gramma": return 3
        default: return 0
        }
    }
}

let CLOWN = Species(
    id: "clown", name: "Риба-клоун", length: 1.0, depth: 0.21, width: 0.62, deepestAt: 0.42, snout: 1.3, peduncle: 0.42,
    dorsal: [(0.22, 0.55, 0.12, 0.35), (0.55, 0.86, 0.11, 0.6)], anal: (0.6, 0.86, 0.11),
    tailLength: 0.3, tailFork: 0.0, tailSpread: 0.75, pectoral: 0.17,
    finColor: hex(0xF07A1E), finEdge: hex(0x1A1420), tailColor: hex(0xF27C20), cruise: 0.55,
    paint: { s, v in
        // three white bands with thin black borders, the middle one bulging forward
        let bands: [(Float, Float)] = [(0.2, 0.29), (0.47 - 0.05 * (1 - v * v), 0.6), (0.88, 0.95)]
        for (a, b) in bands {
            if s > a && s < b { return (hex(0xF8F6F0), 0.05) }
            if s > a - 0.025 && s < b + 0.025 { return (hex(0x18141C), 0) }
        }
        let deep = smooth(-0.2, 1, v)
        return (mix(hex(0xFF8A22), hex(0xE8561A), t: deep), 0)
    })

let SPECIES: [Species] = [
    // a designer clownfish: white with chocolate blotches, a dark head with golden lips, dark fins edged in white
    Species(id: "spotclown", name: "Плямистий клоун", length: 0.95, depth: 0.23, width: 0.62, deepestAt: 0.42, snout: 1.3, peduncle: 0.42,
            dorsal: [(0.22, 0.52, 0.12, 0.35), (0.52, 0.86, 0.12, 0.6)], anal: (0.6, 0.86, 0.13),
            tailLength: 0.3, tailFork: 0.0, tailSpread: 0.75, pectoral: 0.19,
            finColor: hex(0x7A3C24), finEdge: hex(0xDCEAF2), tailColor: hex(0x7E3E26), cruise: 0.55,
            paint: { s, v in
                let dark = hex(0x8A4428), white = hex(0xD6D4D0)      // a lighter chocolate, so the blotches still read in letters on black
                if s < 0.06 { return (hex(0xF6B624), 0.05) }                       // golden lips
                // the white crescent behind the jaw
                if s > 0.13 && s < 0.21 && v < 0.05 && v > -0.75 { return (white, 0) }
                if s < 0.21 { return (dark, 0) }                                   // the dark head
                func blob(_ cs: Float, _ cv: Float, _ rs: Float, _ rv: Float) -> Bool {
                    let a = (s - cs) / rs, b = (v - cv) / rv
                    return a * a + b * b < 1
                }
                if blob(0.3, 0.6, 0.07, 0.35) || blob(0.47, 0.2, 0.05, 0.3) || blob(0.62, 0.15, 0.035, 0.22)
                    || (s > 0.24 && s < 0.46 && v < -0.5) || (s > 0.6 && s < 0.78 && v < -0.62) { return (dark, 0) }
                return (white, 0)
            }),
    Species(id: "bluetang", name: "Блакитний хірург", length: 0.95, depth: 0.3, width: 0.45, deepestAt: 0.4, snout: 1.6, peduncle: 0.3,
            dorsal: [(0.15, 0.88, 0.09, 0.5)], anal: (0.42, 0.88, 0.08), tailLength: 0.28, tailFork: 0.6, tailSpread: 0.7,
            pectoral: 0.17, finColor: hex(0x1E3FA8), finEdge: hex(0x0C0C18), tailColor: hex(0xFFD028), cruise: 0.62,
            paint: { s, v in
                let palette = v > 0.2 + 1.4 * (s - 0.52) * (s - 0.52) && s > 0.14 && s < 0.88
                return palette ? (hex(0x10142A), 0) : (hex(0x2E66F0), 0)
            }),
    Species(id: "yellowtang", name: "Жовтий хірург", length: 0.8, depth: 0.38, width: 0.4, deepestAt: 0.42, snout: 1.8, peduncle: 0.25,
            dorsal: [(0.18, 0.88, 0.13, 0.6)], anal: (0.42, 0.88, 0.12), tailLength: 0.25, tailFork: 0.3, tailSpread: 0.75,
            pectoral: 0.16, finColor: hex(0xF5CF1E), finEdge: hex(0xFFF0A0), tailColor: hex(0xF5CF1E), cruise: 0.55,
            paint: { s, v in (s > 0.86 && abs(v) < 0.3) ? (hex(0xFAFAF0), 0.05) : (hex(0xFFDD2A), 0) }),
    Species(id: "gramma", name: "Королівська грамма", length: 0.5, depth: 0.2, width: 0.6, deepestAt: 0.4, snout: 1.3, peduncle: 0.45,
            dorsal: [(0.25, 0.88, 0.1, 0.6)], anal: (0.55, 0.88, 0.1), tailLength: 0.25, tailFork: 0.2, tailSpread: 0.8,
            pectoral: 0.15, finColor: hex(0xE6A82A), finEdge: hex(0xFFE080), tailColor: hex(0xFFC828), cruise: 0.6,
            paint: { s, v in
                let k = smooth(0.4, 0.56, s)
                return (mix(hex(0xB22CE0), hex(0xFFCC22), t: k), 0)
            }),
    Species(id: "neon", name: "Неоновий бичок", length: 0.45, depth: 0.14, width: 0.9, deepestAt: 0.3, snout: 0.9, peduncle: 0.55,
            dorsal: [(0.3, 0.48, 0.08, 0.4), (0.55, 0.86, 0.07, 0.5)], anal: (0.58, 0.86, 0.06), tailLength: 0.22, tailFork: 0,
            tailSpread: 0.6, pectoral: 0.12, finColor: hex(0x30364A), finEdge: hex(0x70D8FF), tailColor: hex(0x2C3244), cruise: 0.6,
            paint: { s, v in
                if abs(v - 0.12) < 0.3 && s > 0.04 { return (hex(0x46E6FF), 0.8) }
                return v < -0.3 ? (hex(0x6A7088), 0) : (hex(0x2A2E3C), 0)
            }),
    Species(id: "mandarin", name: "Мандаринка", length: 0.5, depth: 0.2, width: 0.85, deepestAt: 0.35, snout: 0.9, peduncle: 0.5,
            dorsal: [(0.22, 0.36, 0.12, 0.4), (0.46, 0.86, 0.12, 0.5)], anal: (0.5, 0.86, 0.12), tailLength: 0.24, tailFork: 0,
            tailSpread: 0.8, pectoral: 0.2, finColor: hex(0xFF7028), finEdge: hex(0x50A8FF), tailColor: hex(0xF06428), cruise: 0.45,
            paint: { s, v in
                // wide wavy bands of orange and electric blue, with a thin dark seam between them
                let w = sin(s * 15 + 2.2 * sin(v * 2.6 + s * 3))
                if abs(w) < 0.12 { return (hex(0x1A1830), 0) }
                return w > 0 ? (hex(0x2E9AFF), 0.25) : (hex(0xFF8A2A), 0)
            }),
    Species(id: "idol", name: "Мавританський ідол", length: 0.8, depth: 0.38, width: 0.32, deepestAt: 0.34, snout: 3.0, peduncle: 0.18,
            dorsal: [(0.24, 0.42, 0.28, 0.6), (0.27, 0.34, 0.95, 1.7), (0.45, 0.8, 0.14, 0.5)], anal: (0.36, 0.78, 0.26), tailLength: 0.24, tailFork: 0.4,
            tailSpread: 0.7, pectoral: 0.16, finColor: hex(0x1C1C22), finEdge: hex(0xF4F2E8), tailColor: hex(0x18181E), cruise: 0.55,
            paint: { s, v in
                if s < 0.07 { return (hex(0xFF9A3C), 0) }
                if (s > 0.17 && s < 0.31) || (s > 0.56 && s < 0.73) { return (hex(0x16161C), 0) }
                if s > 0.73 { return (hex(0xFFD832), 0) }
                return (hex(0xF6F4EA), 0)
            }),
    Species(id: "emperor", name: "Імператорський ангел", length: 0.9, depth: 0.36, width: 0.4, deepestAt: 0.42, snout: 1.6, peduncle: 0.3,
            dorsal: [(0.2, 0.88, 0.13, 0.8)], anal: (0.42, 0.88, 0.13), tailLength: 0.26, tailFork: 0, tailSpread: 0.85,
            pectoral: 0.17, finColor: hex(0x2846C8), finEdge: hex(0x8CD2FF), tailColor: hex(0xFFC828), cruise: 0.5,
            paint: { s, v in
                if s < 0.13 { return (hex(0xF0F0E6), 0) }
                if s < 0.2 && v > -0.5 { return (hex(0x101228), 0) }
                return sin(v * 16 + s * 6) > 0.35 ? (hex(0xFFD232), 0) : (hex(0x1E3CC8), 0)
            }),
]

func mix(_ a: F3, _ b: F3, t: Float) -> F3 { a + (b - a) * t }

// Build a species' mesh once; the swimming happens in the vertex shader.
func buildFish(_ sp: Species) -> Mesh {
    let m = Mesh()
    let rings = 64, around = 32
    @inline(__always) func x(_ s: Float) -> Float { 0.5 - s }

    // body: elliptic sections along the spine
    var grid: [[UInt32]] = []
    for i in 0...rings {
        let s = Float(i) / Float(rings)
        let h = max(sp.halfHeight(s), 0.004), w = max(sp.halfWidth(s), 0.003)
        let ds: Float = 0.01
        let slope = (sp.halfHeight(min(s + ds, 1)) - sp.halfHeight(max(s - ds, 0))) / (2 * ds)
        var row: [UInt32] = []
        for k in 0..<around {
            let t = TWO_PI * Float(k) / Float(around)
            let v = sin(t)
            let p = F3(x(s), h * v, w * cos(t))
            let n = normalizeSafe(F3(slope * 0.6, v / h, cos(t) / w))
            let (c, g) = sp.paint(s, v)
            row.append(m.vertex(p, n, c, flex: s, glow: g, kind: .body))
        }
        grid.append(row)
    }
    for i in 0..<rings {
        for k in 0..<around { let k2 = (k + 1) % around; m.quad(grid[i][k], grid[i + 1][k], grid[i + 1][k2], grid[i][k2]) }
    }
    // closing the nose and the tail stalk
    let nose = m.vertex(F3(0.5, 0, 0), F3(1, 0, 0), sp.paint(0, 0).0, flex: 0, kind: .body)
    for k in 0..<around { m.tri(nose, grid[0][(k + 1) % around], grid[0][k]) }

    // eyes: a dark disc with a pale ring on each side
    for side: Float in [-1, 1] {
        let s: Float = 0.12, cy = sp.halfHeight(s) * 0.3
        let cz = side * (sp.halfWidth(s) * 0.92 + 0.004)
        let r = max(sp.depth * 0.16, 0.022)
        let centre = m.vertex(F3(x(s), cy, cz), F3(0, 0, side), hex(0x101014), flex: s, kind: .body)
        var ring: [UInt32] = []
        for k in 0..<12 {
            let a = TWO_PI * Float(k) / 12
            let col = sp.id == "spotclown" ? hex(0xE8781C) : hex(0xE8E4D8)     // an orange eye on the spotted clown
            ring.append(m.vertex(F3(x(s) + r * cos(a), cy + r * sin(a), cz), F3(0, 0, side), col, flex: s, kind: .body))
        }
        for k in 0..<12 { m.tri(centre, ring[k], ring[(k + 1) % 12]) }
    }

    // a flat fin: rows from the root line outwards, both faces
    func sheet(_ root: (Float) -> F3, _ out: (Float) -> F3, along: Int, across: Int, kind: Kind,
               color: (Float, Float) -> F3, sAt: (Float, Float) -> Float) {
        var rows: [[UInt32]] = []
        for i in 0...along {
            let a = Float(i) / Float(along)
            var row: [UInt32] = []
            for j in 0...across {
                let b = Float(j) / Float(across)
                let p = root(a) + out(a) * b
                row.append(m.vertex(p, F3(0, 0, 1), color(a, b), flex: sAt(a, b), kind: kind, b: b))
            }
            rows.append(row)
        }
        for i in 0..<along { for j in 0..<across { m.quad(rows[i][j], rows[i + 1][j], rows[i + 1][j + 1], rows[i][j + 1]) } }
    }
    func finTone(_ base: F3, _ b: Float) -> F3 { b > 0.88 ? sp.finEdge : base * (0.75 + 0.25 * b) }

    for (s0, s1, tall, sweep) in sp.dorsal {
        sheet({ a in let s = mixf(s0, s1, a); return F3(x(s), sp.halfHeight(s) * 0.92, 0) },
              { a in let r = tall * pow(sin(PI * pow(a, 0.85)), 0.7); return F3(-sweep * r, r, 0) },
              along: 16, across: 5, kind: .fin, color: { _, b in finTone(sp.finColor, b) },
              sAt: { a, b in mixf(s0, s1, a) + 0.1 * b })
    }
    let (a0, a1, deep) = sp.anal
    sheet({ a in let s = mixf(a0, a1, a); return F3(x(s), -sp.halfHeight(s) * 0.92, 0) },
          { a in let r = deep * pow(sin(PI * clampf(a * 0.9 + 0.1, 0, 1)), 0.6); return F3(-0.6 * r, -r, 0) },
          along: 12, across: 4, kind: .fin, color: { _, b in finTone(sp.finColor, b) },
          sAt: { a, b in mixf(a0, a1, a) + 0.1 * b })

    // tail: a fan from the stalk, forked or round
    let tailRoot = F3(x(0.98), 0, 0)
    sheet({ _ in tailRoot },
          { a in
              let ang = (a - 0.5) * 2 * sp.tailSpread
              let len = sp.tailLength * (1 + sp.tailFork * (abs(2 * a - 1) - 0.4))
              return F3(-cos(ang) * len, sin(ang) * len, 0) },
          along: 14, across: 7, kind: .tail, color: { _, b in finTone(sp.tailColor, b) },
          sAt: { _, b in 0.98 + 0.32 * b })

    // pectorals: small paddles just behind the gills
    for (side, kind) in [(Float(-1), Kind.pectoralL), (Float(1), Kind.pectoralR)] {
        let s: Float = 0.3
        let hinge = F3(x(s), -sp.halfHeight(s) * 0.2, side * sp.halfWidth(s) * 0.95)
        sheet({ _ in hinge },
              { a in let ang = (a - 0.5) * 1.3; return F3(-cos(ang) * sp.pectoral, sin(ang) * sp.pectoral * 0.8, 0) },
              along: 6, across: 4, kind: kind, color: { _, b in finTone(sp.finColor, b) * 0.95 },
              sAt: { _, _ in s })
    }
    return m
}
