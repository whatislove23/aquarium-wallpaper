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

let CORAL_COLORS: [UInt32] = [0xFF5C8A, 0xFF8C42, 0x9B6BFF, 0x3FD0C9, 0xFFC94A, 0xE05BD0]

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
            let c = hex(0xA9ADB3) * (0.42 + 0.12 * noise3(F3(x * 2, z * 2, 0.5)))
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

    // branching coral: a few thick, smooth, rounded arms that fork wide apart, so there is water between them
    func staghorn(_ base: F3, size: Float, color: F3, seed: Float) {
        func branch(_ p: F3, _ dir: F3, _ len: Float, _ rad: Float, _ depth: Int) {
            let n = 7
            var pts: [F3] = [], radii: [Float] = []
            var d = dir, q = p
            let lift = F3(0, 0.07, 0)
            for i in 0..<n {
                pts.append(q)
                radii.append(rad * (1 - 0.18 * Float(i) / Float(n - 1)))
                d = normalizeSafe(d + lift)
                q += d * len / Float(n - 1)
            }
            let end = pts[n - 1]
            if depth == 0 && r.chance(0.6) { REEF_SPOTS.append(PlantSpot(pos: end, kind: 0)) }
            m.tube(pts, radii, color: { i in mix(color * 0.5, color, t: Float(i) / Float(n - 1)) },
                   glow: { i in depth == 0 && i == n - 1 ? 0.7 : 0 },
                   flexBase: 0.05 * Float(3 - depth), flexTop: 0.05 * Float(4 - depth), seed: seed, sides: 12, bump: 0.04, bumpScale: 10)
            if depth > 0 {
                // two arms, splayed to either side of a random plane
                let ax = normalizeSafe(simd_cross(d, F3(r.range(-1, 1), 0, r.range(-1, 1))))
                let spread = r.range(0.55, 0.8)
                for sgn: Float in [-1, 1] {
                    let nd = normalizeSafe(d * cos(spread) + ax * sgn * sin(spread) + F3(0, 0.25, 0))
                    branch(end, nd, len * r.range(0.72, 0.85), rad * 0.8, depth - 1)
                }
            }
        }
        let trunks = 2 + r.int(2)
        let turn = r.range(0, TWO_PI)
        for i in 0..<trunks {
            let a = turn + TWO_PI * Float(i) / Float(trunks)
            let d = normalizeSafe(F3(cos(a) * 0.55, 1, sin(a) * 0.35))
            branch(base, d, size * 0.42, size * 0.085, 2)
        }
    }

    // brain coral: a fat dome covered in deep, winding grooves
    func brain(_ c: F3, rad: Float, color: F3, seed: Float) {
        let lat = 22, lon = 44
        var grid: [[UInt32]] = []
        for i in 0...lat {
            let th = PI * 0.5 * Float(i) / Float(lat)
            var row: [UInt32] = []
            for j in 0..<lon {
                let ph = TWO_PI * Float(j) / Float(lon)
                let n = F3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
                let maze = sin(26 * fbm(n * 1.7 + F3(seed, 0, 0)))
                let ridge = maze > 0 ? pow(maze, 0.6) : -pow(-maze, 0.6)
                let p = c + n * rad * F3(1, 0.8, 1) * (1 + 0.1 * ridge)
                let tone = color * (ridge > 0 ? 0.95 + 0.15 * ridge : 0.45)
                row.append(m.vertex(p, normalizeSafe(n + F3(0, 0.2 * ridge, 0)), tone, flex: 0.02, glow: ridge > 0.9 ? 0.4 : 0, kind: .reef))
            }
            grid.append(row)
        }
        for i in 0..<lat { for j in 0..<lon { let j2 = (j + 1) % lon; m.quad(grid[i][j], grid[i][j2], grid[i + 1][j2], grid[i + 1][j]) } }
    }

    // table coral: flat plates in tiers on a short stalk, the rims glowing
    func table(_ base: F3, size: Float, color: F3, seed: Float) {
        m.tube([base, base + F3(0, size * 0.35, 0)], [size * 0.09, size * 0.07], color: { _ in color * 0.5 }, glow: { _ in 0 },
               flexBase: 0, flexTop: 0.02, seed: seed, sides: 8, bump: 0.2)
        for tier in 0..<(2 + r.int(2)) {
            let h = size * (0.3 + 0.16 * Float(tier))
            let rad = size * (0.62 - 0.14 * Float(tier)) * r.range(0.85, 1.1)
            let off = F3(r.range(-0.05, 0.05), 0, r.range(-0.05, 0.05)) * size
            m.lathe(base + off + F3(0, h, 0), steps: 6, around: 30,
                    profile: { t in (rad * t, 0.04 * size * sin(PI * t) - 0.03 * size * t * t) },
                    color: { t, u in color * (0.55 + 0.5 * t) * (0.85 + 0.3 * noise3(F3(u * 20, t * 6, seed))) },
                    glow: { t, _ in t > 0.85 ? 0.5 : 0 }, flex: 0.06, seed: seed,
                    wobble: { t, u in 0.12 * t * (noise3(F3(u * 9, seed, Float(tier))) - 0.5) })
        }
    }

    // pillar coral: thick upright columns furred with polyps
    func pillars(_ base: F3, size: Float, color: F3, seed: Float) {
        for _ in 0..<(3 + r.int(3)) {
            let off = F3(r.range(-0.25, 0.25), 0, r.range(-0.2, 0.2)) * size
            let h = size * r.range(0.7, 1.4)
            let pts = (0..<8).map { i -> F3 in
                let t = Float(i) / 7
                return base + off + F3(0.05 * sin(t * 3 + seed * 9) * size, t * h, 0)
            }
            var radii: [Float] = []
            for i in 0..<8 {
                let taper: Float = 1 - 0.15 * Float(i) / 7
                radii.append(size * 0.11 * taper * (i == 7 ? 0.6 : 1))
            }
            let dim = color * 0.5, lit = color * 1.1
            m.tube(pts, radii,
                   color: { i in mix(dim, lit, t: Float(i) / 7) }, glow: { i in i == 7 ? 0.6 : 0.05 },
                   flexBase: 0, flexTop: 0.04, seed: seed, sides: 12, bump: 0.35, bumpScale: 40)
        }
    }

    // mushroom coral: a fat cap on a squat stem, fringed and glowing at the edge
    func mushroom(_ base: F3, size: Float, color: F3, seed: Float) {
        m.lathe(base, steps: 10, around: 28,
                profile: { t in
                    let r0 = t < 0.4 ? size * 0.14 : size * (0.14 + 0.48 * sin(PI * 0.5 * (t - 0.4) / 0.6))
                    let h = t < 0.4 ? size * 0.5 * t / 0.4 : size * (0.5 + 0.18 * sin(PI * (t - 0.4) / 0.6))
                    return (r0, h) },
                color: { t, u in color * (0.5 + 0.6 * t) * (0.85 + 0.3 * (sin(u * 120) * 0.5 + 0.5)) },
                glow: { t, _ in t > 0.92 ? 0.7 : 0 }, flex: 0.04, seed: seed,
                wobble: { t, u in t > 0.6 ? 0.08 * sin(u * 70 + seed) : 0 })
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

    // the clownfish's home: a sea anemone. A short red column, a disc on top, and long tapering tentacles
    // that curl out and up from the rim with water between them; their pale tips glow a little
    func anemone(_ c: F3, size: Float) {
        REEF_SPOTS.append(PlantSpot(pos: c + F3(0, size * 0.45, 0), kind: 3))
        let column = hex(0xB8324A), disc = hex(0xE07A8C), stem = hex(0xE0607E), tip = hex(0xFFC2D2)
        m.lathe(c + F3(0, -0.04, 0), steps: 8, around: 26,
                profile: { t in (size * (0.3 - 0.06 * sin(PI * t)), size * 0.28 * t) },
                color: { t, _ in column * (0.6 + 0.4 * t) }, flex: 0.02, seed: 1)
        let top = c + F3(0, size * 0.24, 0)
        m.lathe(top, steps: 4, around: 26, profile: { t in (size * 0.32 * t, size * 0.02 * (1 - t * t)) },
                color: { _, _ in disc }, flex: 0.02, seed: 2)
        let rings: [(Float, Int, Float)] = [(0.3, 22, 1.0), (0.2, 15, 0.85), (0.1, 8, 0.7)]   // radius on the disc, count, length
        for (ri, (rr, count, lk)) in rings.enumerated() {
            for i in 0..<count {
                let a = TWO_PI * (Float(i) + 0.5 * Float(ri)) / Float(count) + r.range(-0.08, 0.08)
                let out = F3(cos(a), 0, sin(a))
                let root = top + out * rr * size
                let len = size * lk * r.range(0.75, 0.95)
                let flare = r.range(0.55, 0.85)
                var pts: [F3] = [], radii: [Float] = []
                for j in 0..<9 {
                    let t = Float(j) / 8
                    // out first, then curling up
                    let d = out * flare * sin(t * 1.4) + F3(0, 0.55 + 0.35 * t, 0)
                    pts.append(root + d * len * t)
                    radii.append(size * 0.035 * (1 - 0.55 * t))
                }
                m.tube(pts, radii, color: { j in mix(stem, tip, t: pow(Float(j) / 8, 1.5)) },
                       glow: { j in j == 8 ? 0.45 : 0 }, flexBase: 0.1, flexTop: 1, seed: r.float(), sides: 7)
            }
        }
    }

    anemone(L.home, size: 0.9)

    // the rest of the reef, spread along the whole width, in a front and a back row;
    // nothing grows right where the home is
    func plant(_ px: Float, _ z: Float, big: Bool) {
        if abs(px - L.home.x) < 1.2 && z < 2.4 { return }
        let base = floorPoint(px, z)
        let col = hex(CORAL_COLORS[r.int(CORAL_COLORS.count)])
        let k: Float = big ? 1.6 : 1.1
        switch r.int(13) {
        case 0, 1, 10, 11, 12: staghorn(base, size: r.range(0.9, 1.3) * k, color: col, seed: r.float())
        case 2: brain(base + F3(0, -0.06, 0), rad: r.range(0.28, 0.42) * k, color: col, seed: r.float() * 10)
        case 3: seaFan(base, size: r.range(0.9, 1.3) * k, color: col, seed: r.float())
        case 4: sponges(base, size: r.range(0.35, 0.5) * k, color: col, seed: r.float())
        case 5: seaFan(base, size: r.range(0.9, 1.3) * k, color: col, seed: r.float())
        case 6: brain(base + F3(0, -0.06, 0), rad: r.range(0.28, 0.42) * k, color: col, seed: r.float() * 10)
        case 7: table(base, size: r.range(0.6, 0.9) * k, color: col, seed: r.float())
        case 8: pillars(base, size: r.range(0.5, 0.8) * k, color: col, seed: r.float())
        case 9: mushroom(base, size: r.range(0.35, 0.55) * k, color: col, seed: r.float())
        default: rock(base + F3(0, -0.1, 0), F3(r.range(0.3, 0.7), r.range(0.25, 0.45), r.range(0.3, 0.6)) * k, seed: r.float() * 10)
        }
    }
    var x = L.xMin - 0.6
    while x < L.xMax + 0.6 { plant(x + r.range(-0.3, 0.3), r.range(1.6, 2.8), big: true); x += r.range(1.5, 2.2) }
    x = L.xMin
    while x < L.xMax { plant(x + r.range(-0.3, 0.3), r.range(0.4, 1.2), big: false); x += r.range(1.6, 2.6) }
    return m
}
