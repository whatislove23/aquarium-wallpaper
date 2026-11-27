import simd

// The seabed and everything that grows on it, built once as one mesh.
// The floor height can vary along x (so a screen can have its own raised stretch).
struct ReefLayout {
    var xMin: Float = -4, xMax: Float = 4
    var floorAt: (Float) -> Float = { _ in -1 }
    var home = F3(0, -1, 1.4)          // where the clownfish lives: a soft-coral bush
    var seed: UInt64 = 7
}

// places fish can visit: coral tips to nibble, grass to hide in, the home to nestle into
struct PlantSpot { let pos: F3; let kind: Int }      // 0 coral tip, 1 grass, 2 sea fan, 3 home
var REEF_SPOTS: [PlantSpot] = []

let CORAL_COLORS: [UInt32] = [0xFF5C8A, 0xFF8C42, 0x9B6BFF, 0x3FD0C9, 0xFFC94A, 0xE05BD0, 0x6FE36A]

func buildReef(_ L: ReefLayout) -> Mesh {
    let m = Mesh()
    var r = Rand(L.seed)
    REEF_SPOTS = []

    // sand: a gently rippled plane that runs back into the distance
    let zs: [Float] = stride(from: -4.5, through: 7, by: 0.16).map { $0 }
    let xs: [Float] = stride(from: L.xMin - 2, through: L.xMax + 2, by: 0.18).map { $0 }
    var rows: [[UInt32]] = []
    for z in zs {
        var row: [UInt32] = []
        for x in xs {
            let y = L.floorAt(x) + 0.025 * sin(x * 3.1 + 1.7 * sin(z * 1.9)) + 0.04 * (fbm(F3(x * 0.4, 0, z * 0.4)) - 0.5)
            let c = hex(0xB89A70) * (0.35 + 0.2 * noise3(F3(x * 2, z * 2, 0.5)))
            row.append(m.vertex(F3(x, y, z), F3(0, 1, 0), c, kind: .sand))
        }
        rows.append(row)
    }
    for i in 0..<(rows.count - 1) { for j in 0..<(xs.count - 1) { m.quad(rows[i][j], rows[i][j + 1], rows[i + 1][j + 1], rows[i + 1][j]) } }

    func floorPoint(_ x: Float, _ z: Float) -> F3 { F3(x, L.floorAt(x), z) }

    // rocks: lumpy, half sunk in the sand
    func rock(_ c: F3, _ rad: F3, seed: Float) {
        let lat = 10, lon = 18
        var grid: [[UInt32]] = []
        for i in 0...lat {
            let th = PI * 0.5 * Float(i) / Float(lat)
            var row: [UInt32] = []
            for j in 0..<lon {
                let ph = TWO_PI * Float(j) / Float(lon)
                let n = F3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
                let bump = 0.75 + 0.5 * fbm(n * 2.2 + F3(seed, seed * 0.7, 0))
                let p = c + n * rad * bump
                let tone = hex(0x5E6478) * (0.7 + 0.5 * noise3(p * 3))
                row.append(m.vertex(p, n, tone, kind: .rock))
            }
            grid.append(row)
        }
        for i in 0..<lat { for j in 0..<lon { let j2 = (j + 1) % lon; m.quad(grid[i][j], grid[i][j2], grid[i + 1][j2], grid[i + 1][j]) } }
    }

    // staghorn coral: branches that fork, with glowing tips
    func staghorn(_ base: F3, size: Float, color: F3, seed: Float) {
        func branch(_ p: F3, _ dir: F3, _ len: Float, _ rad: Float, _ depth: Int) {
            let n = 5
            var pts: [F3] = [], radii: [Float] = []
            var d = dir, q = p
            for i in 0..<n {
                pts.append(q); radii.append(rad * (1 - 0.45 * Float(i) / Float(n - 1)))
                d = normalizeSafe(d + F3(r.range(-0.15, 0.15), 0.05, r.range(-0.15, 0.15)))
                q += d * len / Float(n - 1)
            }
            let tipGlow: Float = depth == 0 ? 1 : 0.25
            if depth == 0 && r.chance(0.5) { REEF_SPOTS.append(PlantSpot(pos: q, kind: 0)) }
            m.tube(pts, radii, color: { i in mix(color * 0.55, color, t: Float(i) / Float(n - 1)) },
                   glow: { i in i == n - 1 ? tipGlow : (Float(i) / Float(n - 1)) * 0.1 },
                   flexBase: 0.1 * Float(3 - depth), flexTop: 0.1 * Float(4 - depth), seed: seed, sides: 5)
            if depth > 0 {
                let forks = 2 + (r.chance(0.35) ? 1 : 0)
                for _ in 0..<forks {
                    let nd = normalizeSafe(d + F3(r.range(-0.7, 0.7), r.range(0.1, 0.4), r.range(-0.7, 0.7)))
                    branch(q, nd, len * r.range(0.6, 0.8), radii.last! * 0.9, depth - 1)
                }
            }
        }
        for _ in 0..<(2 + r.int(2)) {
            branch(base, normalizeSafe(F3(r.range(-0.4, 0.4), 1, r.range(-0.4, 0.4))), size * 0.45, size * 0.09, 3)
        }
    }

    // brain coral: a dome with winding ridges
    func brain(_ c: F3, rad: Float, color: F3, seed: Float) {
        let lat = 12, lon = 24
        var grid: [[UInt32]] = []
        for i in 0...lat {
            let th = PI * 0.5 * Float(i) / Float(lat)
            var row: [UInt32] = []
            for j in 0..<lon {
                let ph = TWO_PI * Float(j) / Float(lon)
                let n = F3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
                let ridge = sin(18 * fbm(n * 1.6 + F3(seed, 0, 0)))
                let p = c + n * rad * F3(1, 0.75, 1) * (1 + 0.06 * ridge)
                let tone = color * (ridge > 0 ? 1.0 : 0.6)
                row.append(m.vertex(p, n, tone, glow: ridge > 0.85 ? 0.35 : 0, kind: .rock))
            }
            grid.append(row)
        }
        for i in 0..<lat { for j in 0..<lon { let j2 = (j + 1) % lon; m.quad(grid[i][j], grid[i][j2], grid[i + 1][j2], grid[i + 1][j]) } }
    }

    // sea fan: a flat lacework of thin branches that sways as one
    func seaFan(_ base: F3, size: Float, color: F3, seed: Float) {
        let facing = r.range(-0.5, 0.5)
        let across = F3(cos(facing), 0, sin(facing))
        func twig(_ p: F3, _ dir: F3, _ len: Float, _ depth: Int) {
            let q = p + dir * len
            let h0 = (p.y - base.y) / size, h1 = (q.y - base.y) / size
            m.tube([p, (p + q) / 2, q], [0.02, 0.017, 0.014], color: { _ in color }, glow: { i in depth == 0 && i == 2 ? 0.5 : 0 },
                   flexBase: 0.3 * h0, flexTop: 0.3 * h1, seed: seed, sides: 3)
            if depth > 0 {
                for sgn: Float in [-1, 1] {
                    let a = sgn * r.range(0.25, 0.55)
                    let nd = normalizeSafe(F3(0, cos(a), 0) + across * sin(a) + dir * 0.6)
                    twig(q, nd, len * r.range(0.68, 0.82), depth - 1)
                }
            }
        }
        twig(base, F3(0, 1, 0), size * 0.3, 5)
        REEF_SPOTS.append(PlantSpot(pos: base + F3(0, size * 0.6, 0), kind: 2))
    }

    // tube sponges: a cluster of open pipes
    func sponges(_ base: F3, size: Float, color: F3, seed: Float) {
        for _ in 0..<(2 + r.int(3)) {
            let off = F3(r.range(-0.12, 0.12), 0, r.range(-0.12, 0.12)) * size * 3
            let h = size * r.range(0.6, 1.2)
            let lean = F3(r.range(-0.15, 0.15), 1, r.range(-0.15, 0.15))
            let pts = (0..<5).map { base + off + lean * h * Float($0) / 4 }
            m.tube(pts, [0.07, 0.065, 0.065, 0.07, 0.075].map { $0 * size * 2 }, color: { i in color * (0.6 + 0.1 * Float(i)) },
                   glow: { i in i == 4 ? 0.3 : 0 }, flexBase: 0, flexTop: 0.15, seed: seed, sides: 8)
        }
    }

    // sea grass: long thin blades that lean with the current
    func grass(_ base: F3, size: Float, seed: Float) {
        REEF_SPOTS.append(PlantSpot(pos: base + F3(0, size * 0.55, 0), kind: 1))
        for _ in 0..<(4 + r.int(5)) {
            let off = F3(r.range(-0.2, 0.2), 0, r.range(-0.15, 0.15))
            let h = size * r.range(0.6, 1.3)
            let curve = r.range(-0.3, 0.3)
            let pts = (0..<6).map { i -> F3 in
                let t = Float(i) / 5
                return base + off + F3(curve * t * t * h, t * h, 0.1 * curve * t * h)
            }
            m.tube(pts, [0.03, 0.028, 0.025, 0.02, 0.015, 0.008], color: { i in mix(hex(0x2E7A3A), hex(0x7CCB5A), t: Float(i) / 5) },
                   glow: { _ in 0 }, flexBase: 0, flexTop: 1, seed: seed + r.float(), sides: 3)
        }
    }

    // the clownfish's home: a bush of soft, glowing tentacles on a mound
    func softCoral(_ c: F3, size: Float) {
        REEF_SPOTS.append(PlantSpot(pos: c + F3(0, size * 0.55, 0), kind: 3))
        brain(c + F3(0, -0.05, 0), rad: size * 0.55, color: hex(0x7A4E8C), seed: 3)
        for _ in 0..<70 {
            let ph = r.range(0, TWO_PI), th = r.range(0.05, 1.25)
            let n = F3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
            let root = c + n * F3(0.55, 0.4, 0.55) * size
            let dir = normalizeSafe(n + F3(0, 0.8, 0))
            let len = size * r.range(0.45, 0.8)
            let bend = F3(r.range(-0.3, 0.3), 0, r.range(-0.3, 0.3))
            let pts = (0..<6).map { i -> F3 in let t = Float(i) / 5; return root + (dir + bend * t) * len * t }
            let tip = hex(0xB8F4F0), stem = hex(0x8A6CC8)
            m.tube(pts, [0.035, 0.033, 0.03, 0.028, 0.027, 0.03].map { $0 * size * 1.6 },
                   color: { i in mix(stem, tip, t: Float(i) / 5) }, glow: { i in i >= 4 ? 0.35 : 0.0 },
                   flexBase: 0.05, flexTop: 1, seed: r.float(), sides: 5)
        }
    }

    softCoral(L.home, size: 0.75)
    rock(floorPoint(L.home.x, L.home.z + 0.2) + F3(0, -0.12, 0), F3(1.2, 0.35, 0.8), seed: 1)

    // the rest of the reef, spread along the whole width, in a front and a back row;
    // nothing grows right where the home is
    func plant(_ px: Float, _ z: Float, big: Bool) {
        if abs(px - L.home.x) < 1.2 && z < 2.4 { return }
        let base = floorPoint(px, z)
        let col = hex(CORAL_COLORS[r.int(CORAL_COLORS.count)])
        let k: Float = big ? 1.6 : 1.1
        switch r.int(8) {
        case 0, 1: staghorn(base, size: r.range(0.8, 1.2) * k, color: col, seed: r.float())
        case 2: brain(base + F3(0, -0.06, 0), rad: r.range(0.25, 0.4) * k, color: col, seed: r.float() * 10)
        case 3: seaFan(base, size: r.range(0.9, 1.3) * k, color: col, seed: r.float())
        case 4: sponges(base, size: r.range(0.35, 0.5) * k, color: col, seed: r.float())
        case 5, 6: grass(base, size: r.range(0.6, 1.0) * k, seed: r.float())
        default: rock(base + F3(0, -0.1, 0), F3(r.range(0.3, 0.7), r.range(0.25, 0.45), r.range(0.3, 0.6)) * k, seed: r.float() * 10)
        }
    }
    var x = L.xMin - 0.6
    while x < L.xMax + 0.6 { plant(x + r.range(-0.3, 0.3), r.range(1.6, 2.8), big: true); x += r.range(1.1, 1.8) }
    x = L.xMin
    while x < L.xMax { plant(x + r.range(-0.3, 0.3), r.range(0.4, 1.2), big: false); x += r.range(1.6, 2.6) }
    return m
}
