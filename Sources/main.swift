import AppKit
import ImageIO
import UniformTypeIdentifiers

func savePNG(_ img: CGImage, _ path: String) {
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, img, nil)
    CGImageDestinationFinalize(d)
}

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--snapshot") {
    // render every screen after a few seconds of swimming, to PNG files: <prefix>-<screen>.png
    let prefix = args.count > i + 1 ? args[i + 1] : "shot"
    let seconds = args.count > i + 2 ? Float(args[i + 2]) ?? 6 : 6
    let aq = Aquarium()
    let places = NSScreen.screens.map { ScreenPlace(screen: $0, id: screenID($0), origin: CGPoint(x: $0.frame.minX, y: (NSScreen.screens.map { $0.frame.maxY }.max() ?? 0) - $0.frame.maxY), zoom: 1, floorLift: 0) }
    aq.configure(places, pan: 0, size: 1)
    for (k, sp) in SPECIES.prefix(3).enumerated() {
        aq.world.guests.append(Fish(sp, at: aq.world.home + F3(Float(k) - 1, 0.6, -0.5), seed: UInt64(k + 5)))
    }
    aq.world.clown.scale = 1.1
    aq.world.guests.forEach { $0.scale = 1.1 }
    for _ in 0..<Int(seconds * 60) { aq.world.step(dt: 1.0 / 60) }
    var f = aq.world.frame()
    f.eye = aq.camera.eye
    for p in places {
        let r = ScreenRenderer(cols: p.cols, rows: p.rows, px: Int(p.screen.backingScaleFactor))
        r.viewProj = aq.camera.viewProj(for: p.gridRect)
        if let img = r.snapshot(f, widthPt: Int(p.screen.frame.width), heightPt: Int(p.screen.frame.height)) {
            savePNG(img, "\(prefix)-\(p.id).png")
            print("\(prefix)-\(p.id).png")
        }
    }
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
