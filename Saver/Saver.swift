import ScreenSaver
import MetalKit

// The same aquarium as a screen saver: one sea per display, the clownfish swims about on its own.
@objc(AquariumSaverView)
final class AquariumSaverView: ScreenSaverView, MTKViewDelegate {
    private var mtk: MTKView!
    private var aq: Aquarium?
    private var renderer: ScreenRenderer?
    private var place: ScreenPlace?
    private var last: CFTimeInterval = 0
    private var acc: Double = 0

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        animationTimeInterval = 1.0 / 24
        wantsLayer = true
        mtk = MTKView(frame: bounds, device: GPU.shared.device)
        mtk.autoresizingMask = [.width, .height]
        mtk.colorPixelFormat = .bgra8Unorm
        mtk.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        mtk.framebufferOnly = true
        mtk.preferredFramesPerSecond = 24
        mtk.delegate = self
        addSubview(mtk)
    }
    required init?(coder: NSCoder) { super.init(coder: coder) }

    private func setUp() {
        guard aq == nil, bounds.width > 10 else { return }
        let a = Aquarium()
        let p = ScreenPlace(screen: nil, frame: CGRect(origin: .zero, size: bounds.size), id: "saver",
                            origin: .zero, zoom: 1, floorLift: 0)
        a.configure([p], pan: 0, size: 1)
        a.world.clown.scale = 1.3
        // the fish chosen in the wallpaper app, if the saver can read its settings
        let prefs = UserDefaults(suiteName: "io.github.aquarium-wallpaper")
        let tank = prefs?.stringArray(forKey: "tank") ?? []
        a.world.setExtras(Set(prefs?.stringArray(forKey: "extras") ?? []))
        for (i, id) in tank.enumerated() {
            guard let sp = SPECIES.first(where: { $0.id == id }) else { continue }
            let f = Fish(sp, at: a.world.home + F3(Float(i % 3) - 1, 0.8, -0.3), seed: UInt64(i + 7))
            f.scale = 1.3
            a.world.guests.append(f)
        }
        let px = max(Int((window?.backingScaleFactor ?? 2).rounded()), 1)
        renderer = ScreenRenderer(cols: p.cols, rows: p.rows, px: px)
        aq = a
        place = p
    }

    override func animateOneFrame() { mtk.needsDisplay = true }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        setUp()
        guard let aq, let renderer, let place else { return }
        let now = CACurrentMediaTime()
        acc += last == 0 ? 0 : min(now - last, 0.25)
        last = now
        while acc >= 1.0 / 60 { aq.world.step(dt: 1.0 / 60); acc -= 1.0 / 60 }
        var f = aq.world.frame()
        f.eye = aq.camera.eye
        renderer.viewProj = aq.camera.viewProj(for: place.gridRect)
        renderer.gridOffset = F2(Float(place.frame.width) - Float(place.cols * CELL_W), Float(place.frame.height) - Float(place.rows * CELL_H)) / 2
        guard let rp = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let cb = GPU.shared.queue.makeCommandBuffer() else { return }
        renderer.encode(cb, f, target: rp, width: Int(view.drawableSize.width), height: Int(view.drawableSize.height))
        cb.present(drawable)
        cb.commit()
    }
}
