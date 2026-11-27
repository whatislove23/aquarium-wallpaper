import simd

// What a vertex carries (16 floats, read by index in the shader so there is no padding to worry about):
//  0..2 position   3..5 normal   6..8 colour
//  9  flex   – reef: how much it sways (0 at the base, 1 at the tip); fish: s, nose 0 .. tail 1
//  10 glow   – how much light it gives off by itself
//  11 kind   – see Kind
//  12 b      – fins: 0 at the root, 1 at the edge; reef: height above its base
//  13 seed   – a per-object random phase
let VERTEX_FLOATS = 16

enum Kind: Float {
    case rock = 0, reef = 1, body = 2, fin = 3, pectoralL = 4, pectoralR = 5, sand = 6, tail = 7, particle = 8
    case leg = 9, wing = 10, bell = 11, trail = 12
}

final class Mesh {
    var v: [Float] = []
    var idx: [UInt32] = []
    var count: UInt32 { UInt32(v.count / VERTEX_FLOATS) }

    @discardableResult
    func vertex(_ p: F3, _ n: F3, _ c: F3, flex: Float = 0, glow: Float = 0, kind: Kind, b: Float = 0, seed: Float = 0) -> UInt32 {
        let i = count
        v += [p.x, p.y, p.z, n.x, n.y, n.z, c.x, c.y, c.z, flex, glow, kind.rawValue, b, seed, 0, 0]
        return i
    }
    func tri(_ a: UInt32, _ b: UInt32, _ c: UInt32) { idx += [a, b, c] }
    func quad(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) { tri(a, b, c); tri(a, c, d) }

    // a tube along a polyline with a radius per point (coral branches, grass, tentacles)
    // bump > 0 roughens the surface with polyp-like lumps and mottles the colour
    func tube(_ pts: [F3], _ radius: [Float], color: (Int) -> F3, glow: (Int) -> Float, flexBase: Float,
              flexTop: Float, seed: Float, sides: Int = 6, bump: Float = 0, bumpScale: Float = 18) {
        guard pts.count >= 2 else { return }
        var rings: [[UInt32]] = []
        for i in 0..<pts.count {
            let dir = normalizeSafe(i == pts.count - 1 ? pts[i] - pts[i - 1] : pts[i + 1] - pts[i])
            let side = normalizeSafe(simd_cross(dir, abs(dir.y) > 0.9 ? F3(1, 0, 0) : F3(0, 1, 0)))
            let up = simd_cross(side, dir)
            let t = Float(i) / Float(pts.count - 1)
            var ring: [UInt32] = []
            for k in 0..<sides {
                let a = TWO_PI * Float(k) / Float(sides)
                let n = side * cos(a) + up * sin(a)
                var rad = radius[i], col = color(i)
                if bump > 0 {
                    let q = (pts[i] + n * radius[i]) * bumpScale + F3(seed * 13, 0, 0)
                    let lump = noise3(q)
                    rad *= 1 + bump * (lump - 0.45) * 2
                    col *= 0.78 + 0.4 * lump
                }
                ring.append(vertex(pts[i] + n * rad, n, col, flex: mixf(flexBase, flexTop, t), glow: glow(i),
                                   kind: .reef, b: t, seed: seed))
            }
            rings.append(ring)
        }
        for i in 0..<(rings.count - 1) {
            for k in 0..<sides {
                let k2 = (k + 1) % sides
                quad(rings[i][k], rings[i][k2], rings[i + 1][k2], rings[i + 1][k])
            }
        }
        // a rounded cap on the end: a half sphere, not a point
        let last = pts.count - 1
        let dir = normalizeSafe(pts[last] - pts[last - 1])
        let side = normalizeSafe(simd_cross(dir, abs(dir.y) > 0.9 ? F3(1, 0, 0) : F3(0, 1, 0)))
        let up = simd_cross(side, dir)
        var prev = rings.last!
        for j in 1...3 {
            let ang = Float(j) / 4 * PI / 2
            var ring: [UInt32] = []
            for k in 0..<sides {
                let a = TWO_PI * Float(k) / Float(sides)
                let n0 = side * cos(a) + up * sin(a)
                let n = normalizeSafe(n0 * cos(ang) + dir * sin(ang))
                ring.append(vertex(pts[last] + n * radius[last], n, color(last), flex: flexTop, glow: glow(last), kind: .reef, b: 1, seed: seed))
            }
            for k in 0..<sides { let k2 = (k + 1) % sides; quad(prev[k], prev[k2], ring[k2], ring[k]) }
            prev = ring
        }
        let tip = vertex(pts[last] + dir * radius[last], dir, color(last), flex: flexTop, glow: glow(last), kind: .reef, b: 1, seed: seed)
        for k in 0..<sides { tri(prev[k], prev[(k + 1) % sides], tip) }
    }

    // a solid of revolution around a vertical axis: profile gives (radius, height) for t in 0...1
    func lathe(_ c: F3, steps: Int, around: Int, profile: (Float) -> (Float, Float), color: (Float, Float) -> F3,
               glow: (Float, Float) -> Float = { _, _ in 0 }, flex: Float = 0.05, seed: Float = 0,
               wobble: (Float, Float) -> Float = { _, _ in 0 }) {
        var rings: [[UInt32]] = []
        for i in 0...steps {
            let t = Float(i) / Float(steps)
            let (r0, h0) = profile(t), (r1, h1) = profile(min(t + 0.01, 1))
            let dr = r1 - r0, dh = h1 - h0
            var ring: [UInt32] = []
            for k in 0..<around {
                let a = TWO_PI * Float(k) / Float(around)
                let u = Float(k) / Float(around)
                let rr = r0 * (1 + wobble(t, u))
                let n = normalizeSafe(F3(cos(a) * dh, -dr, sin(a) * dh) + F3(0, 0.0001, 0))
                ring.append(vertex(c + F3(cos(a) * rr, h0, sin(a) * rr), dh == 0 && dr == 0 ? F3(0, 1, 0) : n, color(t, u),
                                   flex: flex * t, glow: glow(t, u), kind: .reef, b: t, seed: seed))
            }
            rings.append(ring)
        }
        for i in 0..<steps { for k in 0..<around { let k2 = (k + 1) % around; quad(rings[i][k], rings[i][k2], rings[i + 1][k2], rings[i + 1][k]) } }
    }

    func append(_ m: Mesh) {
        let base = count
        v += m.v
        idx += m.idx.map { $0 + base }
    }
}
