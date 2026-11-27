import simd
import AppKit
import ImageIO
import UniformTypeIdentifiers

func savePNG(_ img: CGImage, _ path: String) {
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, img, nil)
    CGImageDestinationFinalize(d)
}

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--record") {
    // frames of the main screen with only the bush and the clownfish: <dir>/f0000.png …, <count> frames at 15 fps
    let dir = args[i + 1], count = Int(args[i + 2]) ?? 90
    let aq = Aquarium()
    let s = NSScreen.screens[0]
    let p = ScreenPlace(screen: s, frame: s.frame, id: "main", origin: .zero, zoom: 1, floorLift: 0)
    aq.configure([p], pan: 0, size: 1)
    aq.world.clown.scale = 1.3
    aq.world.nextVisit = 1e9
    for _ in 0..<(8 * 60) { aq.world.step(dt: 1.0 / 60) }
    let r = ScreenRenderer(cols: p.cols, rows: p.rows, px: 1)
    r.viewProj = aq.camera.viewProj(for: p.gridRect)
    for n in 0..<count {
        for _ in 0..<4 {
            // lead the clownfish on a slow loop in front of the bush, as if it followed the cursor
            let t = aq.world.t
            aq.world.mouse = aq.world.home + F3(1.1 * sin(t * 0.42), 0.7 + 0.25 * sin(t * 0.84), -0.7 + 0.3 * cos(t * 0.42))
            aq.world.step(dt: 1.0 / 60)
        }
        var f = aq.world.frame(); f.eye = aq.camera.eye
        if let img = r.snapshot(f, widthPt: Int(p.frame.width), heightPt: Int(p.frame.height)) {
            savePNG(img, String(format: "%@/f%04d.png", dir, n))
        }
    }
    exit(0)
}
if let i = args.firstIndex(of: "--crab") {
    // the crab alone, large, a little from above: <path>.png
    GPU.shared.fish["crab"] = GPU.shared.upload(buildCrab())
    let cols = 70, rows = 26
    let r = ScreenRenderer(cols: cols, rows: rows, px: 2)
    let eye = F3(0, 0.9, -2.0)
    let mirror = M4(diagonal: F4(-1, 1, 1, 1))
    let proj: M4 = perspective(fovY: 0.55, aspect: Float(cols * CELL_W) / Float(rows * CELL_H), near: 0.1, far: 10)
    let view: M4 = lookAt(eye: eye, target: F3(0, 0.1, 0), up: F3(0, 1, 0))
    r.viewProj = mirror * proj * view
    let c = Critter("crab", at: F3(0, -0.1, 0), seed: 1); c.yaw = PI; c.amp = 1; c.phase = 1
    var f = FrameData(); f.reef = false; f.eye = eye; f.draws = [("crab", c.instance())]
    if let img = r.snapshot(f, widthPt: cols * CELL_W, heightPt: rows * CELL_H) { savePNG(img, args[i + 1]) }
    exit(0)
}
if let i = args.firstIndex(of: "--portraits") {
    // every species alone, side on, large: <prefix>-<id>.png
    let prefix = args.count > i + 1 ? args[i + 1] : "fish"
    for sp in [CLOWN] + SPECIES {
        if GPU.shared.fish[sp.id] == nil { GPU.shared.fish[sp.id] = GPU.shared.upload(buildFish(sp)) }
        let cols = 60, rows = 22
        let r = ScreenRenderer(cols: cols, rows: rows, px: 2)
        let eye = F3(-0.05, 0.08, -1.7)
        let mirror = M4(diagonal: F4(-1, 1, 1, 1))
        let proj: M4 = perspective(fovY: 0.62, aspect: Float(cols * CELL_W) / Float(rows * CELL_H), near: 0.1, far: 10)
        let view: M4 = lookAt(eye: eye, target: F3(-0.05, 0, 0), up: F3(0, 1, 0))
        r.viewProj = mirror * proj * view
        let fish = Fish(sp, at: .zero, seed: 1)
        fish.scale = 1 / sp.length
        fish.phase = 1.2; fish.amp = 0.6; fish.yaw = 0.25
        var f = FrameData(); f.reef = false; f.eye = eye
        f.draws = [(sp.id, fish.instance())]
        if let img = r.snapshot(f, widthPt: cols * CELL_W, heightPt: rows * CELL_H) { savePNG(img, "\(prefix)-\(sp.id).png") }
    }
    _ = Aquarium()
    let panel = FishPanel(app: AppDelegate())
    for (id, _) in FishPanel.residents {
        let img = panel.residentPortrait(id)
        if let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: "\(prefix)-\(id).png"))
        }
    }
    exit(0)
}
if let i = args.firstIndex(of: "--snapshot") {
    // render every screen after a few seconds of swimming, to PNG files: <prefix>-<screen>.png
    let prefix = args.count > i + 1 ? args[i + 1] : "shot"
    let seconds = args.count > i + 2 ? Float(args[i + 2]) ?? 6 : 6
    let aq = Aquarium()
    let places = NSScreen.screens.map { ScreenPlace(screen: $0, frame: $0.frame, id: screenID($0), origin: CGPoint(x: $0.frame.minX, y: (NSScreen.screens.map { $0.frame.maxY }.max() ?? 0) - $0.frame.maxY), zoom: 1, floorLift: 0) }
    aq.configure(places, pan: 0, size: 1)
    for (k, sp) in SPECIES.prefix(3).enumerated() {
        aq.world.guests.append(Fish(sp, at: aq.world.home + F3(Float(k) - 1, 0.6, -0.5), seed: UInt64(k + 5)))
    }
    aq.world.clown.scale = 1.3
    aq.world.setExtras(["school", "crab"])
    if let v = ProcessInfo.processInfo.environment["VISITOR"] { aq.world.spawnVisitor(v); aq.world.visitor!.pos.x = aq.world.home.x - 1.8 }
    aq.world.guests.forEach { $0.scale = 1.3 }
    for _ in 0..<Int(seconds * 60) { aq.world.step(dt: 1.0 / 60) }
    var f = aq.world.frame()
    f.eye = aq.camera.eye
    for p in places {
        let r = ScreenRenderer(cols: p.cols, rows: p.rows, px: Int(p.screen?.backingScaleFactor ?? 2))
        r.viewProj = aq.camera.viewProj(for: p.gridRect)
        if let img = r.snapshot(f, widthPt: Int(p.frame.width), heightPt: Int(p.frame.height)) {
            savePNG(img, "\(prefix)-\(p.id).png")
            print("\(prefix)-\(p.id).png")
        }
    }
    exit(0)
}

// only one wallpaper at a time: a second copy steps aside
if let id = Bundle.main.bundleIdentifier,
   NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0.processIdentifier != getpid() }) {
    exit(0)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
