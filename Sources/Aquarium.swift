import AppKit
import simd

// The world, the camera and the reef mesh, set up for a given arrangement of screens.
final class Aquarium {
    let world = World()
    let camera = Camera()
    var places: [ScreenPlace] = []
    var floorKnots: [(Float, Float)] = []
    var reefKey = ""

    init() {
        let gpu = GPU.shared
        gpu.fish[CLOWN.id] = gpu.upload(buildFish(CLOWN))
        for sp in SPECIES { gpu.fish[sp.id] = gpu.upload(buildFish(sp)) }
        gpu.fish["crab"] = gpu.upload(buildCrab())
        gpu.fish["ray"] = gpu.upload(buildRay())
        gpu.fish["turtle"] = gpu.upload(buildTurtle())
        gpu.fish["jelly"] = gpu.upload(buildJelly())
    }

    func floorAt(_ x: Float) -> Float {
        guard let first = floorKnots.first, let last = floorKnots.last else { return -1 }
        if x <= first.0 { return -1 + first.1 }
        if x >= last.0 { return -1 + last.1 }
        for k in 1..<floorKnots.count where x <= floorKnots[k].0 {
            let (x0, l0) = floorKnots[k - 1], (x1, l1) = floorKnots[k]
            return -1 + mixf(l0, l1, smooth(0, 1, (x - x0) / max(x1 - x0, 1e-4)))
        }
        return -1 + last.1
    }

    func configure(_ places: [ScreenPlace], pan: Float, size: Float) {
        self.places = places
        guard let first = places.first else { return }
        let canvas = places.dropFirst().reduce(first.gridRect) { $0.union($1.gridRect) }
        camera.configure(canvas: canvas, main: first.gridRect, pan: pan, size: size)

        // how far the water reaches sideways, and each screen's seabed height
        let left = camera.world(at: CGPoint(x: canvas.minX, y: canvas.midY), z: 1.5).x
        let right = camera.world(at: CGPoint(x: canvas.maxX, y: canvas.midY), z: 1.5).x
        let topY = camera.world(at: CGPoint(x: canvas.midX, y: canvas.minY), z: 1.0).y
        let unitPerPt = Float(2 * tan(camera.fovY / 2) * 4.8) / Float(canvas.height)
        floorKnots = places.map { p in
            let r = p.gridRect
            return (camera.world(at: CGPoint(x: r.midX, y: r.midY), z: 1.5).x, p.floorLift * Float(first.gridRect.height) * unitPerPt)
        }.sorted { $0.0 < $1.0 }
        let hx = camera.world(at: CGPoint(x: first.gridRect.midX, y: first.gridRect.midY), z: 1.4).x
        let home = F3(hx, floorAt(hx) + 0.25, 1.4)
        world.configure(xMin: left, xMax: right, top: topY, floorAt: { [unowned self] in self.floorAt($0) }, home: home)

        // the reef is rebuilt only when the arrangement really changes
        let key = "\(left.rounded()) \(right.rounded()) \(floorKnots.map { "\(($0.0 * 10).rounded()) \(($0.1 * 100).rounded())" })"
        if key != reefKey {
            reefKey = key
            var L = ReefLayout()
            L.xMin = left - 3; L.xMax = right + 3
            L.floorAt = { [unowned self] in self.floorAt($0) }
            L.home = F3(home.x, floorAt(home.x), home.z)
            GPU.shared.reef = GPU.shared.upload(buildReef(L))
            world.spots = REEF_SPOTS
        }
    }
}
