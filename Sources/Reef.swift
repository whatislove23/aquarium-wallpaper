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

    // the clownfish's home: one big leather coral on a rock. Thick fleshy stalks, each topped by a wide cap
    // crowded with long polyps whose pale tips glow; spaced so every polyp reads on its own
    func leather(_ c: F3, size: Float) {
        let flesh = hex(0xE8B89C), polyp = hex(0xE3A994), tipCol = hex(0x9FE6DA)
        // (offset x, offset z, height, cap radius, lean)
        let heads: [(Float, Float, Float, Float, Float)] = [(-0.75, 0.15, 0.62, 0.55, -0.35), (0.1, -0.05, 0.95, 0.7, 0.05), (0.95, 0.2, 0.7, 0.55, 0.4)]
        var best = F3(0, -9, 0)
        for (hi, (ox, oz, hgt, capR, lean)) in heads.enumerated() {
            let root = c + F3(ox * 0.35, 0, oz) * size
            let head = c + F3(ox + lean * 0.3, hgt, oz) * size
            if head.y > best.y { best = head }
            // a thick, gently curved stalk that flares into the cap
            let mid = (root + head) / 2 + F3(lean * 0.12 * size, 0, 0)
            var pts: [F3] = [], radii: [Float] = []
            for j in 0..<8 {
                let t = Float(j) / 7
                let w0: Float = (1 - t) * (1 - t), w1: Float = 2 * t * (1 - t), w2: Float = t * t
                let p: F3 = root * w0 + mid * w1 + head * w2
                pts.append(p)
                let rad: Float = 0.16 - 0.04 * sin(PI * t) + 0.12 * pow(t, 4)
                radii.append(size * rad)
            }
            m.tube(pts, radii, color: { j in flesh * (0.55 + 0.45 * Float(j) / 7) }, glow: { _ in 0 },
                   flexBase: 0, flexTop: 0.03, seed: Float(hi), sides: 16, bump: 0.03, bumpScale: 8)
            let R0 = capR * size
            // the cap: a shallow dome on top, a slight bowl underneath
            m.lathe(head, steps: 8, around: 36, profile: { t in (R0 * t, 0.1 * R0 * (1 - t * t)) },
                    color: { t, _ in flesh * (0.85 + 0.15 * (1 - t)) }, flex: 0.04, seed: Float(hi))
            m.lathe(head, steps: 6, around: 36, profile: { t in (R0 * t, -0.08 * R0 * (1 - t) - 0.02 * R0) },
                    color: { _, _ in flesh * 0.5 }, flex: 0.04, seed: Float(hi) + 0.5)
            // polyps on the cap, spread evenly (a sunflower spiral), leaning out more towards the rim
            let count = Int(95 * capR * capR / 0.49)
            for i in 0..<count {
                let u = (Float(i) + 0.5) / Float(count)
                let rr = R0 * sqrt(u) * 0.97
                let a = Float(i) * 2.39996
                let out = F3(cos(a), 0, sin(a))
                let base = head + out * rr + F3(0, 0.1 * R0 * (1 - u) + 0.005, 0)
                let rim = sqrt(u)
                let upK: Float = 1.0 - 0.55 * rim, outK: Float = 0.15 + 0.95 * rim
                let jitter = F3(r.range(-0.12, 0.12), 0, r.range(-0.12, 0.12))
                let dir = normalizeSafe(F3(0, upK, 0) + out * outK + jitter)
                let len = size * r.range(0.4, 0.55) * (0.8 + 0.3 * rim)
                let curl = F3(r.range(-0.2, 0.2), -0.25 * rim, r.range(-0.2, 0.2))
                var tp: [F3] = [], tr: [Float] = []
                for j in 0..<6 {
                    let t = Float(j) / 5
                    tp.append(base + (dir + curl * t * t) * len * t)
                    tr.append(size * (j == 5 ? 0.017 : 0.012 - 0.002 * t))      // thin, with a little bulb at the tip
                }
                m.tube(tp, tr, color: { j in j == 5 ? tipCol : polyp * (0.85 + 0.06 * Float(j)) },
                       glow: { j in j == 5 ? 0.3 : 0 }, flexBase: 0.15, flexTop: 1, seed: r.float(), sides: 5)
            }
        }
        REEF_SPOTS.append(PlantSpot(pos: best + F3(0, 0.15, 0), kind: 3))
    }

    // the rock it grows on, and a few others half sunk in the sand; nothing else grows here
    rock(floorPoint(L.home.x, L.home.z) + F3(0, -0.15, 0), F3(1.0, 0.45, 0.7), seed: 2)
    leather(F3(L.home.x, L.floorAt(L.home.x) + 0.2, L.home.z), size: 1.0)
    var x = L.xMin
    while x < L.xMax {
        if abs(x - L.home.x) > 2.2 {
            rock(floorPoint(x, r.range(0.8, 3.5)) + F3(0, -0.12, 0),
                 F3(r.range(0.3, 0.7), r.range(0.2, 0.4), r.range(0.3, 0.6)), seed: r.float() * 10)
        }
        x += r.range(1.8, 3.2)
    }
    return m
}
