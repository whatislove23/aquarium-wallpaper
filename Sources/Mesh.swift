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
    func tube(_ pts: [F3], _ radius: [Float], color: (Int) -> F3, glow: (Int) -> Float, flexBase: Float,
              flexTop: Float, seed: Float, sides: Int = 6) {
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
                ring.append(vertex(pts[i] + n * radius[i], n, color(i), flex: mixf(flexBase, flexTop, t), glow: glow(i),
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
        // a cap on the end
        let tip = vertex(pts.last!, normalizeSafe(pts.last! - pts[pts.count - 2]), color(pts.count - 1),
                         flex: flexTop, glow: glow(pts.count - 1), kind: .reef, b: 1, seed: seed)
        for k in 0..<sides { tri(rings.last![k], rings.last![(k + 1) % sides], tip) }
    }

    func append(_ m: Mesh) {
        let base = count
        v += m.v
        idx += m.idx.map { $0 + base }
    }
}
