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

    init(_ sp: Species, at p: F3, seed: UInt64) {
        self.sp = sp
        pos = p
        rng = Rand(seed)
        vel = F3(rng.range(-0.2, 0.2), 0, rng.range(-0.05, 0.05))
        target = p
    }

    var size: Float { sp.length * scale }
    var maxSpeed: Float { 0.55 + 0.6 * size }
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
        let effortNow = clampf(simd_length(vel) / maxSpeed, 0, 1.8)
        let surge = 1 + 0.22 * effortNow * sin(2 * phase - 0.6)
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
        phase += dt * TWO_PI * (0.9 + 2.6 * effort)
        flap += dt * TWO_PI * (2.6 - 0.9 * min(effort, 1))
        amp += ((0.3 + 1.1 * effort) - amp) * min(1, 2.5 * dt)
        pect += ((1.4 - 0.9 * min(effort, 1)) - pect) * min(1, 2 * dt)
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
    var fishScale: Float = 1.1
    var rng = Rand(99)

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
            if simd_length(c.target - c.pos) < 0.25 || c.timer > 9 {
                c.timer = 0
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

        // guests: wander, keep clear of the home, bolt from a quick cursor, race for food
        for g in guests {
            g.timer += dt
            g.flee = max(g.flee - dt, 0)
            if let f = food, simd_length(f - g.pos) < 3 {
                g.arrive(f, speed: g.maxSpeed * 1.6, slowWithin: 0.15, dt: dt, force: 3)
            } else if g.flee > 0 {
                g.arrive(g.target, speed: g.maxSpeed * 1.8, slowWithin: 0.2, dt: dt, force: 4)
            } else {
                if let m = mouse, mouseSpeed > 2.5, simd_length(m - g.pos) < 0.9 {
                    let away = normalizeSafe(g.pos - m)
                    g.target = g.pos + away * 1.6
                    g.flee = 1.1
                } else if simd_length(g.target - g.pos) < 0.3 || g.timer > 14 {
                    g.timer = 0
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

        // plankton drifts and flashes where a fish rushes past; bubbles rise and wobble
        for i in 0..<motes.count {
            if motes[i].bubble {
                motes[i].p.y += motes[i].speed * dt
                motes[i].p.x += 0.05 * sin(t * 3 + Float(i)) * dt
                if motes[i].p.y > top + 0.2 { motes[i].p = motes[i].base + F3(rng.range(-0.05, 0.05), 0, 0) }
                continue
            }
            let drift = F3(sin(t * 0.21 + motes[i].base.z * 2) * 0.12, sin(t * 0.17 + motes[i].base.x) * 0.06, 0)
            var lit = motes[i].lit * exp(-dt / 1.4)
            for f in all {
                let d2 = simd_length_squared(motes[i].p - f.pos)
                let fast = clampf((simd_length(f.vel) - 0.4) * 1.5, 0, 1)
                lit = max(lit, fast * exp(-d2 / 0.15))
            }
            motes[i].lit = lit
            motes[i].p = motes[i].base + drift
        }
    }

    func frame() -> FrameData {
        var f = FrameData()
        f.time = t
        let all = [clown] + guests
        f.fish = all.map { F4($0.pos.x, $0.pos.y, $0.pos.z, simd_length($0.vel)) }
        f.draws = all.map { ($0.sp.id, $0.instance()) }
        f.motes = motes.map { F4($0.p.x, $0.p.y, $0.p.z, $0.bubble ? -0.5 : 0.08 + 0.92 * $0.lit) }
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
