import simd
import AppKit

// A fish in the world: steered by simple forces (seek, arrive, wander, flee), swimming by a wave along its body.
final class Fish {
    let sp: Species
    var pos: F3
    var vel: F3
    var yaw: Float = 0, pitch: Float = 0, yawRate: Float = 0, roll: Float = 0, bend: Float = 0, pect: Float = 1
    var phase: Float = 0, amp: Float = 0.5, flap: Float = 0
    var target: F3
    var timer: Float = 0
    var flee: Float = 0, pause: Float = 0
    var rng: Rand
    var scale: Float = 1
    var nibble: PlantSpot?, nibbleLeft: Float = 0, peckTimer: Float = 0
    var nestle: Float = 0
    var trail: [(F3, F3, Float)] = [], trailTimer: Float = 0
    var puffCooldown: Float = 0

    init(_ sp: Species, at p: F3, seed: UInt64) {
        self.sp = sp
        pos = p
        rng = Rand(seed)
        vel = F3(rng.range(-0.2, 0.2), 0, rng.range(-0.05, 0.05))
        target = p
    }

    var size: Float { sp.length * scale }
    var maxSpeed: Float { (0.55 + 0.6 * size) * (sp.style == 2 ? 0.55 : 1) }
    var dartClock: Float = 0, nextDart: Float = 1.5
    var mouth: F3 { pos + F3(cos(yaw), sin(pitch), -sin(yaw)) * size * 0.5 }

    // turn towards a velocity we would like to have, no faster than a fish can
    func steer(towards desired: F3, force: Float, dt: Float) {
        var f = desired - vel
        let l = simd_length(f)
        if l > force { f *= force / l }
        vel += f * dt
    }
    func arrive(_ p: F3, speed: Float, slowWithin: Float, dt: Float, force: Float = 1.6) {
        let to = p - pos
        let d = simd_length(to)
        let want = d < slowWithin ? speed * d / slowWithin : speed
        steer(towards: d > 1e-4 ? to / d * want : .zero, force: force, dt: dt)
    }

    func integrate(_ w: World, dt: Float) {
        // keep inside the water: above the sand, below the surface, inside the canvas
        let floorY = w.floorAt(pos.x) + 0.18 + size * 0.25
        if pos.y < floorY { vel.y += (floorY - pos.y) * 6 * dt }
        if pos.y > w.top - 0.15 { vel.y -= (pos.y - w.top + 0.15) * 6 * dt }
        if pos.x < w.xMin + 0.3 { vel.x += 2 * dt }
        if pos.x > w.xMax - 0.3 { vel.x -= 2 * dt }
        if pos.z < -0.8 { vel.z += 2 * dt }
        if pos.z > 3.2 { vel.z -= 2 * dt }
        let sp = simd_length(vel)
        if sp > maxSpeed * (flee > 0 ? 1.8 : 1.4) { vel *= maxSpeed * (flee > 0 ? 1.8 : 1.4) / sp }
        // every sweep of the tail is a small push; between them the fish coasts
        // darting fish go in little hops: a quick push, then they brake almost to a stop
        if self.sp.style == 3 {
            dartClock += dt
            if dartClock > nextDart, simd_length(vel) > 0.05 {
                dartClock = 0
                nextDart = rng.range(0.8, 2.2)
                vel += normalizeSafe(vel) * maxSpeed * 0.9
            }
            vel *= max(0, 1 - 1.6 * dt)
        }
        // hoverers bob gently in place
        if self.sp.style == 2 { vel.y += 0.05 * sin(phase * 0.5) * dt }
        let effortNow = clampf(simd_length(vel) / maxSpeed, 0, 1.8)
        let surge = 1 + (self.sp.style == 1 ? 0.08 : 0.22) * effortNow * sin(2 * phase - 0.6)
        pos += vel * dt * surge
        // heading follows the velocity, smoothly; pitch only a little
        let horiz = simd_length(F2(vel.x, vel.z))
        if horiz > 0.02 {
            let wantYaw = atan2(-vel.z, vel.x)
            let d = wrapPi(wantYaw - yaw)
            let turn = clampf(d * 5, -4, 4) * dt
            yaw = wrapPi(yaw + turn)
            yawRate += (turn / max(dt, 1e-4) - yawRate) * 0.2
        }
        pitch += (clampf(atan2(vel.y, max(horiz, 0.05)), -0.5, 0.5) * 0.7 - pitch) * min(1, 3 * dt)
        // a turn curls the whole body into a C and tips it into the turn
        bend += (clampf(-yawRate * 0.45, -0.75, 0.75) - bend) * min(1, 6 * dt)
        roll += (clampf(-yawRate * 0.18, -0.45, 0.45) - roll) * min(1, 4 * dt)
        // the tail beats faster and wider the harder it swims; slow, the fish rows with its pectorals
        let effort = clampf(simd_length(vel) / maxSpeed, 0, 1.8)
        // tail swimmers beat the tail; rowers and hoverers keep the tail quiet and work their pectorals
        let tailK: Float = self.sp.style == 1 ? 0.55 : (self.sp.style == 2 ? 0.35 : 1)
        let pectK: Float = self.sp.style == 0 ? 1 : 1.5
        phase += dt * TWO_PI * (0.9 + 2.6 * effort) * (self.sp.style == 2 ? 0.6 : 1)
        flap += dt * TWO_PI * (2.6 - 0.9 * min(effort, 1)) * (self.sp.style == 1 ? 1.25 : 1)
        amp += ((0.3 + 1.1 * effort) * tailK - amp) * min(1, 2.5 * dt)
        pect += ((1.4 - 0.9 * min(effort, 1)) * pectK - pect) * min(1, 2 * dt)
    }

    func instance() -> [Float] {
        // the head swings a little against every stroke of the tail
        let recoil = 0.07 * amp * sin(phase + 0.4)
        let m = translation(pos) * rotationY(yaw + recoil) * rotationZ(pitch) * rotationX(roll) * scaling(size)
        var b: [Float] = []
        for c in [m.columns.0, m.columns.1, m.columns.2, m.columns.3] { b += [c.x, c.y, c.z, c.w] }
        b += [phase, amp, bend, flap]
        b += [0, pect, 0, 0]
        return b
    }
}

struct Mote { var p: F3; var base: F3; var lit: Float; var bubble: Bool; var speed: Float }

final class World {
    // the water the camera sees
    var xMin: Float = -4, xMax: Float = 4, top: Float = 1.2
    var floorAt: (Float) -> Float = { _ in -1 }
    var home = F3(0, -0.75, 1.4)

    var t: Float = 0
    var clown: Fish
    var guests: [Fish] = []
    var motes: [Mote] = []
    var vents: [F3] = []
    var food: F3?
    var foodSpotted: Float = 0
    var biteAt: F3?, biteTime: Float = -9
    var mouse: F3?
    var mouseSpeed: Float = 0
    var fishScale: Float = 1.3
    var rng = Rand(99)
    var spots: [PlantSpot] = []
    var school: [Fish] = []
    var schoolGoal = F3(0, 0, 1.5), schoolTimer: Float = 0
    var crab: Critter?
    var visitor: Critter?
    var nextVisit: Float = 45
    var events: [(F3, F3, Float, Float)] = []      // a nibble or a rub: where, which way, how hard, when
    var puffs: [(F3, Float)] = []                  // bubbles shaken out of plants: where, how long left
    var lastMouse: F3?, mouseFlow = F3(0, 0, 0)

    func stir(_ p: F3, _ flow: F3, _ strength: Float) {
        events.append((p, flow, strength, t))
        if events.count > 10 { events.removeFirst() }
    }
    func nearestSpot(_ p: F3, kinds: Set<Int>, within: Float) -> PlantSpot? {
        var best: PlantSpot?, bd = within
        for s in spots where kinds.contains(s.kind) {
            let d = simd_length(s.pos - p)
            if d < bd { bd = d; best = s }
        }
        return best
    }

    init() {
        clown = Fish(CLOWN, at: F3(0, -0.2, 1.0), seed: 1)
        clown.scale = 1
        for _ in 0..<260 {
            let p = F3(rng.range(-6, 6), rng.range(-0.9, 1.2), rng.range(-0.6, 4.5))
            motes.append(Mote(p: p, base: p, lit: 0, bubble: false, speed: 0))
        }
    }

    // the reef needs to know where the water ends; vents puff bubbles
    func configure(xMin: Float, xMax: Float, top: Float, floorAt: @escaping (Float) -> Float, home: F3) {
        self.xMin = xMin; self.xMax = xMax; self.top = top; self.floorAt = floorAt; self.home = home
        for i in 0..<motes.count where !motes[i].bubble {
            motes[i].base = F3(rng.range(xMin, xMax), rng.range(floorAt(0) + 0.1, top), rng.range(-0.6, 4.5))
            motes[i].p = motes[i].base
        }
        vents = (0..<max(2, Int((xMax - xMin) / 2.5))).map { _ in
            let x = rng.range(xMin, xMax)
            return F3(x, floorAt(x), rng.range(1.5, 4))
        }
        motes.removeAll { $0.bubble }
        for v in vents { for _ in 0..<6 { motes.append(Mote(p: v + F3(0, rng.range(0, top - v.y), 0), base: v, lit: 0, bubble: true, speed: rng.range(0.25, 0.5))) } }
        clown.pos = home + F3(0.3, 0.7, -0.4)
        setExtras(extras)
    }

    // the other residents, by id: "school", "crab", and the visitors "ray", "turtle", "jelly"
    var extras: Set<String> = []
    // the crab keeps to the other screen: the stretch of sand on the far side from the home
    var crabRange: (Float, Float) {
        let left = home.x - xMin, right = xMax - home.x
        return left > right ? (xMin + 0.5, min(home.x - 3.0, xMax - 0.5)) : (max(home.x + 3.0, xMin + 0.5), xMax - 0.5)
    }
    func setExtras(_ ids: Set<String>) {
        let newly = ids.subtracting(extras)
        extras = ids
        if ids.contains("school") {
            if school.isEmpty, let neon = SPECIES.first(where: { $0.id == "neon" }) {
                let x0 = xMin + 1.2
                for i in 0..<12 {
                    let f = Fish(neon, at: F3(x0 + rng.range(-0.4, 0.4), floorAt(x0) + 1.0 + rng.range(-0.3, 0.3), 1.2 + rng.range(-0.3, 0.3)), seed: UInt64(100 + i))
                    f.scale = 0.42
                    school.append(f)
                }
                schoolGoal = F3(x0 + 1, floorAt(x0 + 1) + 1.0, 1.2)
            }
        } else { school.removeAll() }
        if ids.contains("crab") {
            if crab == nil {
                let x = (crabRange.0 + crabRange.1) / 2
                crab = Critter("crab", at: F3(x, floorAt(x), 1.4), seed: 3)
                crab!.scale = 0.6
            }
        } else { crab = nil }
        if let v = visitor, !ids.contains(v.id) { visitor = nil }
        // a visitor just switched on comes by soon, so you can see it
        if let v = newly.first(where: { ["ray", "turtle", "jelly"].contains($0) }), visitor == nil { spawnVisitor(v) }
    }

    // a visitor now: a ray, a turtle or a jellyfish crossing the far water
    func spawnVisitor(_ kind: String? = nil) {
        let kinds = ["ray", "turtle", "jelly"].filter { extras.contains($0) }
        guard let id = kind ?? (kinds.isEmpty ? nil : kinds[rng.int(kinds.count)]) else { return }
        let fromLeft = rng.chance(0.5)
        let z = rng.range(1.6, 2.6)
        let y = id == "jelly" ? top - rng.range(1.0, 1.3) : top - rng.range(0.35, 0.8)
        let v = Critter(id, at: F3(fromLeft ? xMin - 1.5 : xMax + 1.5, y, z), seed: UInt64(t * 100))
        let speed: Float = id == "jelly" ? 0.13 : (id == "ray" ? 0.4 : 0.3)
        v.vel = F3(fromLeft ? speed : -speed, id == "jelly" ? 0.02 : 0, 0)
        v.yaw = fromLeft ? 0 : PI
        v.scale = id == "jelly" ? 1.1 : (id == "ray" ? 1.8 : 1.5)
        visitor = v
    }

    func dropFood(_ p: F3) {
        food = F3(p.x, max(p.y, floorAt(p.x) + 0.4), clampf(p.z, -0.4, 2.5))
        foodSpotted = t
        clown.pause = 0.45
    }

    func step(dt: Float) {
        t += dt
        let all = [clown] + guests

        // food sinks and wobbles; the first mouth to reach it eats it
        if var f = food {
            f.y -= 0.06 * dt
            f.x += 0.04 * sin(t * 2.3) * dt
            food = f.y < floorAt(f.x) + 0.05 ? nil : f
            if let f = food {
                for fish in all where simd_length(fish.mouth - f) < 0.1 + 0.08 * fish.size {
                    biteAt = f; biteTime = t; food = nil; break
                }
            }
        }

        // the clownfish: food first, then the cursor, otherwise it pootles around its home
        let c = clown
        c.timer += dt
        if c.pause > 0 {
            c.pause -= dt
            c.steer(towards: .zero, force: 2.5, dt: dt)
        } else if let f = food {
            c.arrive(f, speed: c.maxSpeed * 1.7, slowWithin: 0.15, dt: dt, force: 3.5)
        } else if let m = mouse {
            let d = simd_length(m - c.pos)
            c.arrive(m, speed: c.maxSpeed * clampf(0.4 + d * 0.6, 0.4, 1.5), slowWithin: 0.5, dt: dt, force: 2.2)
        } else {
            if c.nestle > 0 {
                // in among its tentacles: drift about slowly and rub against them
                c.nestle -= dt
                c.peckTimer -= dt
                if c.peckTimer <= 0 {
                    c.peckTimer = c.rng.range(0.4, 0.9)
                    if let h = spots.first(where: { $0.kind == 3 }) {
                        c.target = h.pos + F3(c.rng.range(-0.35, 0.35), c.rng.range(-0.12, 0.08), c.rng.range(-0.25, 0.15))
                    }
                    stir(c.pos, normalizeSafe(c.vel) * 0.6, 0.9)
                }
                c.arrive(c.target, speed: c.maxSpeed * 0.35, slowWithin: 0.3, dt: dt, force: 1.2)
                c.integrate(self, dt: dt)
                stepRest(dt: dt, all: all)
                return
            }
            if simd_length(c.target - c.pos) < 0.25 || c.timer > 9 {
                c.timer = 0
                if c.rng.chance(0.3), spots.contains(where: { $0.kind == 3 }) {
                    c.nestle = c.rng.range(4, 8)
                    c.peckTimer = 0
                }
                // mostly near home, sometimes a longer trip
                if c.rng.chance(0.7) {
                    let a = c.rng.range(0, TWO_PI)
                    c.target = home + F3(cos(a) * c.rng.range(0.3, 1.1), c.rng.range(0.25, 0.8), sin(a) * c.rng.range(0.2, 0.6))
                } else {
                    let x = c.rng.range(xMin + 0.6, xMax - 0.6)
                    c.target = F3(x, floorAt(x) + c.rng.range(0.4, 1.4), c.rng.range(-0.3, 2.2))
                }
            }
            c.arrive(c.target, speed: c.maxSpeed * c.sp.cruise, slowWithin: 0.6, dt: dt, force: 1.0)
        }
        c.integrate(self, dt: dt)
        stepRest(dt: dt, all: all)
    }

    func stepRest(dt: Float, all: [Fish]) {
        stepSchool(dt: dt, big: all)
        stepCrab(dt: dt)
        stepVisitor(dt: dt)
        // guests: wander, keep clear of the home, bolt from a quick cursor, race for food
        for g in guests {
            g.timer += dt
            g.flee = max(g.flee - dt, 0)
            if let f = food, simd_length(f - g.pos) < 3 {
                g.nibble = nil
                g.arrive(f, speed: g.maxSpeed * 1.6, slowWithin: 0.15, dt: dt, force: 3)
            } else if let n = g.nibble, g.flee <= 0, !(mouse.map { mouseSpeed > 2.5 && simd_length($0 - g.pos) < 0.9 } ?? false) {
                // swim up to a coral tip or a tuft of grass and peck at it
                let front = n.pos + F3(0, 0.02, -0.12 * g.size)
                if simd_length(front - g.pos) > 0.2 && g.nibbleLeft > 3.5 {
                    g.arrive(front, speed: g.maxSpeed * g.sp.cruise, slowWithin: 0.4, dt: dt, force: 1.2)
                } else {
                    g.nibbleLeft -= dt
                    g.peckTimer -= dt
                    if g.peckTimer <= 0 {
                        g.peckTimer = g.rng.range(0.45, 0.9)
                        g.vel += normalizeSafe(n.pos - g.pos) * 0.5
                        stir(n.pos, normalizeSafe(n.pos - g.pos) * 0.7, 1.0)
                    }
                    g.arrive(front, speed: g.maxSpeed * 0.3, slowWithin: 0.3, dt: dt, force: 1.0)
                    if g.nibbleLeft <= 0 { g.nibble = nil; g.timer = 99 }
                }
                if g.nibbleLeft < -1 { g.nibble = nil }
            } else if g.flee > 0 {
                g.arrive(g.target, speed: g.maxSpeed * 1.8, slowWithin: 0.2, dt: dt, force: 4)
            } else {
                if let m = mouse, mouseSpeed > 2.5, simd_length(m - g.pos) < 0.9 {
                    // a fright: dive into the nearest grass if there is any, otherwise just away
                    g.nibble = nil
                    if let hide = nearestSpot(g.pos, kinds: [1, 2], within: 2.5), simd_length(hide.pos - m) > 0.5 {
                        g.target = hide.pos + F3(0, -0.05, 0.05)
                    } else {
                        g.target = g.pos + normalizeSafe(g.pos - m) * 1.6
                    }
                    g.flee = 1.4
                } else if simd_length(g.target - g.pos) < 0.3 || g.timer > 14 {
                    g.timer = 0
                    if g.rng.chance(0.4), let n = spots.filter({ $0.kind != 3 && $0.pos.x > xMin && $0.pos.x < xMax && $0.pos.z < 3 && simd_length($0.pos - home) > 1.3 }).randomElement() {
                        g.nibble = n
                        g.nibbleLeft = g.rng.range(6, 9)
                        g.peckTimer = 0
                    }
                    for _ in 0..<10 {
                        let x = g.rng.range(xMin + 0.5, xMax - 0.5)
                        let p = F3(x, floorAt(x) + g.rng.range(0.35, 1.6), g.rng.range(-0.4, 3))
                        if simd_length(p - home) > 1.4 { g.target = p; break }
                    }
                }
                g.arrive(g.target, speed: g.maxSpeed * g.sp.cruise, slowWithin: 0.5, dt: dt, force: 1.0)
            }
            let fromHome = g.pos - home
            if simd_length(fromHome) < 1.3 { g.vel += normalizeSafe(fromHome) * 0.9 * dt }
            // a little room between fish
            for o in all where o !== g {
                let d = g.pos - o.pos
                let l = simd_length(d)
                if l < 0.45 && l > 1e-3 { g.vel += d / l * (0.45 - l) * 2 * dt }
            }
            g.integrate(self, dt: dt)
        }

        // every fish leaves a trail in the water; dashing through plants shakes bubbles out of them
        for f in all {
            f.trailTimer -= dt
            if f.trailTimer <= 0 {
                f.trailTimer = 0.18
                f.trail.append((f.pos, f.vel, t))
                if f.trail.count > 3 { f.trail.removeFirst() }
            }
            f.puffCooldown -= dt
            if simd_length(f.vel) > 0.55, f.puffCooldown <= 0, nearestSpot(f.pos, kinds: [0, 1, 2, 3], within: 0.45) != nil {
                f.puffCooldown = 0.8
                for _ in 0..<3 { puffs.append((f.pos + F3(rng.range(-0.08, 0.08), rng.range(0, 0.1), rng.range(-0.05, 0.05)), rng.range(1.0, 1.8))) }
            }
        }
        puffs = puffs.compactMap { p in
            let left = p.1 - dt
            return left > 0 ? (p.0 + F3(0.03 * sin(t * 4 + p.0.x * 9), 0.35, 0) * dt, left) : nil
        }
        events.removeAll { t - $0.3 > 4 }
        if let m = mouse {
            if let lm = lastMouse { mouseFlow = mouseFlow * 0.8 + (m - lm) / max(dt, 1e-3) * 0.2 }
            lastMouse = m
        } else { lastMouse = nil; mouseFlow = .zero }

        // plankton drifts and flashes where a fish rushes past; bubbles rise and wobble
        for i in 0..<motes.count {
            if motes[i].bubble {
                motes[i].p.y += motes[i].speed * dt
                motes[i].p.x += 0.05 * sin(t * 3 + Float(i)) * dt
                if motes[i].p.y > top + 0.2 { motes[i].p = motes[i].base + F3(rng.range(-0.05, 0.05), 0, 0) }
                continue
            }
            // drifting specks, swept aside by passing fish and drifting home again; they twinkle on their own
            let drift = F3(sin(t * 0.21 + motes[i].base.z * 2) * 0.12, sin(t * 0.17 + motes[i].base.x) * 0.06, 0)
            var p = motes[i].p
            for f in all {
                let d = p - f.pos
                let d2 = simd_length_squared(d)
                if d2 < 0.3 { p += normalizeSafe(d) * (0.3 - d2) * simd_length(f.vel) * 1.2 * dt }
            }
            p += (motes[i].base + drift - p) * min(1, 0.6 * dt)
            motes[i].p = p
            motes[i].lit = 0.5 + 0.5 * sin(t * (0.7 + 0.3 * sin(Float(i))) + Float(i) * 1.7)
        }
    }

    // the school: stay together, swim the same way, keep a little apart; follow a slowly moving goal;
    // scatter from a quick cursor or a big fish and close up again
    func stepSchool(dt: Float, big: [Fish]) {
        guard !school.isEmpty else { return }
        schoolTimer -= dt
        if schoolTimer <= 0 {
            schoolTimer = rng.range(6, 11)
            let x = rng.range(xMin + 0.8, xMax - 0.8)
            let p = F3(x, floorAt(x) + rng.range(0.6, 1.6), rng.range(0.3, 2.2))
            if simd_length(p - home) > 1.3 { schoolGoal = p }
        }
        var centre = F3(0, 0, 0), heading = F3(0, 0, 0)
        for f in school { centre += f.pos; heading += f.vel }
        centre /= Float(school.count); heading /= Float(school.count)
        for f in school {
            let toGoal: F3 = (schoolGoal - centre) * Float(0.35)
            let toCentre: F3 = (centre - f.pos) * Float(0.9)
            let match: F3 = (heading - f.vel) * Float(1.2)
            var acc: F3 = toGoal + toCentre + match
            for o in school where o !== f {
                let d: F3 = f.pos - o.pos
                let l: Float = simd_length(d)
                if l < 0.14 && l > 1e-4 { let k: Float = (0.14 - l) * 18 / l; acc += d * k }
            }
            for b in big {
                let d: F3 = f.pos - b.pos
                let l: Float = simd_length(d)
                let r: Float = 0.55 + b.size * 0.3
                if l < r && l > 1e-4 { let k: Float = 14 * (r - l) / l; acc += d * k }
            }
            if let m = mouse, mouseSpeed > 1.8 {
                let d: F3 = f.pos - m
                let l: Float = simd_length(d)
                if l < 0.8 && l > 1e-4 { let k: Float = (0.8 - l) * 14 / l; acc += d * k }
            }
            let fromHome = f.pos - home
            if simd_length(fromHome) < 1.2 { acc += normalizeSafe(fromHome) * 2 }
            f.vel += acc * dt
            f.integrate(self, dt: dt)
        }
    }

    // the crab: wanders sideways along the sand with pauses; near the home, the clownfish shoos it off
    func stepCrab(dt: Float) {
        guard let c = crab else { return }
        c.timer -= dt
        let nearHome = abs(c.pos.x - home.x) < 1.4 && c.pos.z < home.z + 0.6
        var speed: Float = 0.14
        if nearHome && clown.pause <= 0 && food == nil {
            // the clownfish dives at it; the crab scuttles away
            c.target = F3(c.pos.x + (c.pos.x < home.x ? -1.6 : 1.6), 0, c.rng.range(0.3, 1.4))
            speed = 0.45
            c.rest = 0
            if mouse == nil { clown.target = c.pos + F3(0, 0.25, -0.1); clown.timer = 0 }
        }
        if c.rest > 0 {
            c.rest -= dt
            c.amp += (0 - c.amp) * min(1, 4 * dt)
        } else {
            let to = F3(c.target.x - c.pos.x, 0, c.target.z - c.pos.z)
            let d = simd_length(to)
            if d < 0.08 || c.timer <= 0 {
                c.timer = c.rng.range(5, 10)
                c.rest = c.rng.range(1.5, 4)
                let x = clampf(c.pos.x + c.rng.range(-1.5, 1.5), crabRange.0, max(crabRange.0, crabRange.1))
                c.target = F3(x, 0, c.rng.range(1.0, 2.2))
            } else {
                let dir = to / d
                c.pos += dir * speed * dt
                // a crab walks sideways: its body stays across the way it goes
                let want = atan2(-dir.z, dir.x) + PI / 2
                c.yaw += wrapPi(want - c.yaw) * min(1, 3 * dt)
                c.amp += (1 - c.amp) * min(1, 4 * dt)
                c.phase += dt * TWO_PI * (speed > 0.3 ? 4.5 : 2.2)
            }
        }
        c.pos.y = floorAt(c.pos.x) + 0.01
    }

    func stepVisitor(dt: Float) {
        nextVisit -= dt
        if visitor == nil && nextVisit <= 0 {
            spawnVisitor()
            nextVisit = rng.range(150, 260)
        }
        guard let v = visitor else { return }
        v.pos += v.vel * dt
        switch v.id {
        case "jelly":
            v.phase += dt * 2.4
            v.amp = 1
            v.pos.y += 0.06 * max(sin(v.phase), 0) * dt
        case "ray":
            v.phase += dt * 2.0
            v.amp = 1
            v.pos.y += 0.05 * sin(t * 0.4) * dt
        default:
            v.flap += dt * TWO_PI * 0.45
            v.reach = 1.6
        }
        if v.pos.x < xMin - 2.5 || v.pos.x > xMax + 2.5 { visitor = nil }
    }

    func frame() -> FrameData {
        var f = FrameData()
        f.time = t
        let all = [clown] + guests
        // stirrings of the water for the plants: each fish now and a moment ago, nibbles and rubs, the cursor
        for fish in all {
            let sp = simd_length(fish.vel)
            f.stir.append((F4(fish.pos.x, fish.pos.y, fish.pos.z, 0.5 + sp), F4(fish.vel.x, fish.vel.y, fish.vel.z, 0)))
        }
        for e in events.reversed() where f.stir.count < 18 {
            f.stir.append((F4(e.0.x, e.0.y, e.0.z, e.2), F4(e.1.x, e.1.y, e.1.z, t - e.3)))
        }
        if let m = mouse, simd_length(mouseFlow) > 0.3 {
            let fl = mouseFlow * 0.15
            f.stir.append((F4(m.x, m.y, m.z, min(simd_length(mouseFlow) * 0.3, 1.2)), F4(fl.x, fl.y, fl.z, 0)))
        }
        for fish in all {
            for (p, v, when) in fish.trail.reversed() where f.stir.count < 24 {
                f.stir.append((F4(p.x, p.y, p.z, 0.3 + simd_length(v) * 0.8), F4(v.x, v.y, v.z, t - when)))
            }
        }
        f.draws = all.map { ($0.sp.id, $0.instance()) }
        f.draws += school.map { ($0.sp.id, $0.instance()) }
        if let c = crab { f.draws.append(("crab", c.instance())) }
        if let v = visitor { f.draws.append((v.id, v.instance())) }
        f.motes = motes.map { F4($0.p.x, $0.p.y, $0.p.z, $0.bubble ? -0.5 : 0.1 + 0.35 * $0.lit) }
        for p in puffs { f.motes.append(F4(p.0.x, p.0.y, p.0.z, -0.8)) }
        if let food { f.motes.append(F4(food.x, food.y, food.z, 2.5)) }
        if let b = biteAt, t - biteTime < 0.6 {
            for k in 0..<5 {
                let a = Float(k) * 1.26
                f.motes.append(F4(b.x + cos(a) * (t - biteTime) * 0.4, b.y + sin(a) * (t - biteTime) * 0.4, b.z, 0.9))
            }
        }
        return f
    }
}
