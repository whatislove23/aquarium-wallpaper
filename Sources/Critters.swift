import simd

// Meshes for the creatures that are not fish: a crab on the sand, and the rare visitors —
// a ray, a sea turtle and a jellyfish. Their movement is animated in the vertex shader by kind:
//   leg (9): steps, by the walking phase;  wing (10): a wave across the wings;
//   bell (11): pulses;  trail (12): tentacles that trail and swing.

// a closed blob: a sphere squashed to radii, coloured by a function of the normal
func blob(_ m: Mesh, _ c: F3, _ r: F3, kind: Kind, color: (F3) -> F3, lat: Int = 10, lon: Int = 18, seed: Float = 0) {
    var grid: [[UInt32]] = []
    for i in 0...lat {
        let th = PI * Float(i) / Float(lat)
        var row: [UInt32] = []
        for j in 0..<lon {
            let ph = TWO_PI * Float(j) / Float(lon)
            let n = F3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
            row.append(m.vertex(c + n * r, normalizeSafe(n / r), color(n), flex: 0, kind: kind, seed: seed))
        }
        grid.append(row)
    }
    for i in 0..<lat { for j in 0..<lon { let j2 = (j + 1) % lon; m.quad(grid[i][j], grid[i][j2], grid[i + 1][j2], grid[i + 1][j]) } }
}

// a tube whose vertices carry a chosen kind (tube() always makes reef)
func limb(_ m: Mesh, _ pts: [F3], _ rad: [Float], kind: Kind, color: F3, seed: Float, sides: Int = 5) {
    let start = Int(m.count)
    m.tube(pts, rad, color: { _ in color }, glow: { _ in 0 }, flexBase: 0, flexTop: 1, seed: seed, sides: sides)
    var i = start * VERTEX_FLOATS
    while i < m.v.count { m.v[i + 11] = kind.rawValue; i += VERTEX_FLOATS }
}

func buildCrab() -> Mesh {
    let m = Mesh()
    let shell = hex(0xFF5A2A), dark = hex(0x8A1E10), legCol = hex(0xFF8A50), belly = hex(0xFFD2B0)
    // a wide oval shell, the front facing +z (crabs walk sideways, along x)
    blob(m, F3(0, 0.14, 0), F3(0.3, 0.1, 0.21), kind: .body, color: { n in
        n.y > -0.25 ? shell * (0.75 + 0.35 * max(n.y, 0)) : belly }, lat: 12, lon: 24)
    // eyes on stalks, black beads
    for s: Float in [-1, 1] {
        limb(m, [F3(s * 0.07, 0.2, 0.16), F3(s * 0.09, 0.32, 0.18)], [0.016, 0.013], kind: .body, color: shell, seed: 0)
        blob(m, F3(s * 0.09, 0.34, 0.18), F3(0.03, 0.03, 0.03), kind: .body, color: { _ in hex(0x0C0C10) })
    }
    // four long legs a side, bent at the knee; the phase (seed) alternates so it walks in a ripple
    for side: Float in [-1, 1] {
        for k in 0..<4 {
            let z = 0.1 - Float(k) * 0.08
            let hip = F3(side * 0.26, 0.12, z)
            let knee = F3(side * 0.48, 0.26, z - 0.03)
            let foot = F3(side * 0.62, 0.0, z - 0.07)
            let phase = Float((k + (side > 0 ? 1 : 0)) % 2) * 0.5
            limb(m, [hip, knee, foot], [0.03, 0.024, 0.012], kind: .leg, color: legCol, seed: phase)
        }
        // a big claw held up in front: an arm, a fat palm and two fingers that open like pliers
        let shoulder = F3(side * 0.18, 0.16, 0.18)
        let elbow = F3(side * 0.34, 0.3, 0.3)
        let wrist = F3(side * 0.3, 0.42, 0.42)
        limb(m, [shoulder, elbow, wrist], [0.035, 0.032, 0.03], kind: .body, color: shell, seed: 0)
        blob(m, wrist + F3(0, 0.04, 0.05), F3(0.07, 0.06, 0.09), kind: .body, color: { n in shell * (0.85 + 0.3 * max(n.y, 0)) })
        let base = wrist + F3(0, 0.04, 0.12)
        limb(m, [base + F3(0, 0.03, 0), base + F3(side * 0.02, 0.09, 0.1), base + F3(side * 0.01, 0.06, 0.18)], [0.025, 0.02, 0.01],
             kind: .body, color: dark, seed: 0)
        limb(m, [base + F3(0, -0.02, 0), base + F3(side * 0.02, -0.05, 0.1), base + F3(side * 0.01, -0.01, 0.17)], [0.022, 0.018, 0.009],
             kind: .body, color: dark, seed: 0)
    }
    return m
}

func buildRay() -> Mesh {
    let m = Mesh()
    let top = hex(0x7E98B0), edge = hex(0xC2DCEE)
    // a flat diamond, nose at +x; z spans the wings. b = how far out on the wing (for the wave)
    let nu = 20, nv = 24
    var grid: [[UInt32]] = []
    for i in 0...nu {
        let u = Float(i) / Float(nu)                 // 0 nose .. 1 tail
        let x = 0.45 - u * 0.9
        let span = 0.75 * pow(sin(PI * min(u / 0.45, 1) * 0.5), 0.8) * (u > 0.45 ? 1 - (u - 0.45) / 0.55 : 1)
        var row: [UInt32] = []
        for j in 0...nv {
            let v = Float(j) / Float(nv) * 2 - 1
            let z = v * span
            let y = 0.05 * (1 - v * v) * (1 - u)
            let spots = sin(x * 30) * sin(z * 30) > 0.6
            let c = mix(top, edge, t: abs(v)) * (spots ? 1.3 : 1)
            row.append(m.vertex(F3(x, y, z), F3(0, 1, 0), c, flex: abs(v), kind: .wing, b: abs(v)))
        }
        grid.append(row)
    }
    for i in 0..<nu { for j in 0..<nv { m.quad(grid[i][j], grid[i][j + 1], grid[i + 1][j + 1], grid[i + 1][j]) } }
    // a long thin tail
    limb(m, (0..<6).map { F3(-0.45 - Float($0) * 0.12, 0.0, 0) }, [0.02, 0.016, 0.012, 0.009, 0.006, 0.003], kind: .trail, color: top, seed: 0.3, sides: 4)
    return m
}

func buildTurtle() -> Mesh {
    let m = Mesh()
    let shell = hex(0x6B7A3A), plate = hex(0x3E4A22), skin = hex(0x9CA67A)
    // the shell: a dome with a pattern of plates
    blob(m, F3(0, 0.05, 0), F3(0.42, 0.16, 0.32), kind: .body, color: { n in
        let p = sin(n.x * 9) * sin(n.z * 9)
        return n.y > -0.2 ? (abs(p) < 0.15 ? plate : shell * (0.85 + 0.25 * n.y)) : hex(0xC8C08A) })
    blob(m, F3(0.5, 0.06, 0), F3(0.11, 0.08, 0.08), kind: .body, color: { _ in skin })
    blob(m, F3(0.56, 0.08, 0.045), F3(0.012, 0.012, 0.012), kind: .body, color: { _ in hex(0x101010) })
    blob(m, F3(0.56, 0.08, -0.045), F3(0.012, 0.012, 0.012), kind: .body, color: { _ in hex(0x101010) })
    // front flippers row like pectoral fins; small back ones
    for (side, kind) in [(Float(-1), Kind.pectoralL), (Float(1), Kind.pectoralR)] {
        var rows: [[UInt32]] = []
        for i in 0...6 {
            let a = Float(i) / 6
            var row: [UInt32] = []
            for j in 0...4 {
                let b = Float(j) / 4
                let p = F3(0.22 - 0.35 * b * b - 0.05 * a, 0.02, side * (0.28 + 0.45 * b)) + F3(0.08 * (a - 0.5), 0, 0) * (1 - b)
                row.append(m.vertex(p, F3(0, 1, 0), skin, flex: 0.3, kind: kind, b: b))
            }
            rows.append(row)
        }
        for i in 0..<6 { for j in 0..<4 { m.quad(rows[i][j], rows[i + 1][j], rows[i + 1][j + 1], rows[i][j + 1]) } }
        blob(m, F3(-0.38, 0.0, side * 0.2), F3(0.08, 0.025, 0.06), kind: .body, color: { _ in skin })
    }
    return m
}

func buildJelly() -> Mesh {
    let m = Mesh()
    let bell = hex(0xF2A6D8), rim = hex(0xFFE2F4)
    // the bell: a dome, b runs from the top (0) to the rim (1)
    let lat = 10, lon = 24
    var grid: [[UInt32]] = []
    for i in 0...lat {
        let t = Float(i) / Float(lat)
        let th = t * PI * 0.55
        var row: [UInt32] = []
        for j in 0..<lon {
            let ph = TWO_PI * Float(j) / Float(lon)
            let n = F3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
            row.append(m.vertex(n * F3(0.3, 0.24, 0.3), n, mix(bell, rim, t: t), flex: t, glow: 0.25 + 0.3 * t,
                                kind: .bell, b: t))
        }
        grid.append(row)
    }
    for i in 0..<lat { for j in 0..<lon { let j2 = (j + 1) % lon; m.quad(grid[i][j], grid[i][j2], grid[i + 1][j2], grid[i + 1][j]) } }
    // tentacles from the rim, long and thin, trailing below
    var r = Rand(5)
    for k in 0..<14 {
        let a = TWO_PI * Float(k) / 14
        let root = F3(cos(a) * 0.26, 0.04, sin(a) * 0.26)
        let len = r.range(0.6, 1.0)
        let pts = (0..<8).map { j -> F3 in root + F3(0, -len * Float(j) / 7, 0) }
        let start = Int(m.count)
        m.tube(pts, (0..<8).map { j in 0.012 * (1 - 0.6 * Float(j) / 7) }, color: { _ in rim * 0.9 }, glow: { _ in 0.3 },
               flexBase: 0, flexTop: 1, seed: Float(k) / 14, sides: 4)
        var i = start * VERTEX_FLOATS
        while i < m.v.count { m.v[i + 11] = 12; i += VERTEX_FLOATS }
    }
    return m
}

// a creature that is not a Fish: walks or glides, with its own instance block
final class Critter {
    let id: String
    var pos: F3, vel = F3(0, 0, 0), yaw: Float = 0
    var phase: Float = 0, amp: Float = 0, flap: Float = 0, reach: Float = 1
    var scale: Float = 1
    var target: F3
    var timer: Float = 0, rest: Float = 0
    var rng: Rand

    init(_ id: String, at p: F3, seed: UInt64) { self.id = id; pos = p; target = p; rng = Rand(seed) }

    func instance() -> [Float] {
        let m = translation(pos) * rotationY(yaw) * scaling(scale)
        var b: [Float] = []
        for c in [m.columns.0, m.columns.1, m.columns.2, m.columns.3] { b += [c.x, c.y, c.z, c.w] }
        b += [phase, amp, 0, flap]
        b += [0, reach, 0, 0]
        return b
    }
}
