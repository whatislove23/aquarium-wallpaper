import AppKit
import MetalKit
import ImageIO
import UniformTypeIdentifiers
import ServiceManagement
import IOKit.ps

// MARK: - settings

enum Settings {
    static let d = UserDefaults.standard
    static func double(_ k: String, _ def: Double) -> Double { d.object(forKey: k) as? Double ?? def }
    static var tank: [String] {
        get { d.stringArray(forKey: "tank") ?? [] }
        set { d.set(newValue, forKey: "tank") }
    }
    static var extras: [String] {
        get { d.stringArray(forKey: "extras") ?? [] }
        set { d.set(newValue, forKey: "extras") }
    }
}

// MARK: - one window per screen, just above the desktop picture and below the icons

final class WallpaperWindow: NSWindow, MTKViewDelegate {
    let mtk: MTKView
    var renderer: ScreenRenderer
    var place: ScreenPlace
    unowned let app: AppDelegate

    init(place: ScreenPlace, app: AppDelegate) {
        self.place = place
        self.app = app
        let s = place.screen!
        mtk = MTKView(frame: NSRect(origin: .zero, size: s.frame.size), device: GPU.shared.device)
        renderer = ScreenRenderer(cols: place.cols, rows: place.rows, px: max(Int(s.backingScaleFactor.rounded()), 1))
        super.init(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
        setFrame(s.frame, display: true)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
        backgroundColor = .black
        isOpaque = true
        hasShadow = false
        isReleasedWhenClosed = false
        mtk.colorPixelFormat = .bgra8Unorm
        mtk.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        mtk.preferredFramesPerSecond = app.fps
        mtk.framebufferOnly = true
        mtk.delegate = self
        contentView = mtk
        orderFront(nil)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        app.tick()
        renderer.viewProj = app.aq.camera.viewProj(for: place.gridRect)
        renderer.canvasOrigin = F2(Float(place.origin.x), Float(place.origin.y))
        renderer.canvasZoom = place.zoom
        renderer.gridOffset = F2(Float(place.frame.width) - Float(place.cols * CELL_W), Float(place.frame.height) - Float(place.rows * CELL_H)) / 2
        guard let rp = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let cb = GPU.shared.queue.makeCommandBuffer() else { return }
        renderer.encode(cb, app.frame, target: rp, width: Int(view.drawableSize.width), height: Int(view.drawableSize.height))
        cb.present(drawable)
        cb.commit()
    }
}

// MARK: - the app

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let aq = Aquarium()
    var world: World { aq.world }
    var windows: [WallpaperWindow] = []
    var frame = FrameData()
    var guides = false
    var status: NSStatusItem!
    var paused = false, asleep = false
    var fps = 24
    var lastTick: CFTimeInterval = 0, acc: Double = 0
    var lastMouse = CGPoint(x: -1, y: -1), lastMove: CFTimeInterval = -100, lastMouseWorld: F3?
    var snapTimer: Timer?, powerTimer: Timer?
    var clickMonitor: Any?
    lazy var alignPanel = AlignPanel(app: self)
    lazy var fishPanel = FishPanel(app: self)
    var loginItem: NSMenuItem!

    func applicationDidFinishLaunching(_ n: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.title = "🐠"
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "Рибки…", action: #selector(openFish), keyEquivalent: "f").target = self
        menu.addItem(withTitle: "Вирівняти екрани…", action: #selector(openAlign), keyEquivalent: "a").target = self
        menu.addItem(withTitle: "Пауза / Продовжити", action: #selector(togglePause), keyEquivalent: "p").target = self
        loginItem = menu.addItem(withTitle: "Запускати при вході", action: #selector(toggleLogin), keyEquivalent: "")
        loginItem.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Вийти", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        status.menu = menu

        cleanFrames()
        rememberWallpapers()
        build()
        syncGuests()
        NotificationCenter.default.addObserver(self, selector: #selector(build), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(screensSlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(screensWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applyPower), name: .NSProcessInfoPowerStateDidChange, object: nil)
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in self?.click() }
        powerTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in self?.applyPower() }
        applyPower()
    }

    func menuWillOpen(_ menu: NSMenu) {
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    // MARK: layout

    func places() -> [ScreenPlace] {
        let top = NSScreen.screens.map { $0.frame.maxY }.max() ?? 0
        return NSScreen.screens.map { s in
            let id = screenID(s)
            return ScreenPlace(screen: s, frame: s.frame, id: id,
                               origin: CGPoint(x: Double(s.frame.minX) + Settings.double("align.\(id).dx", 0),
                                               y: Double(top - s.frame.maxY) + Settings.double("align.\(id).dy", 0)),
                               zoom: Float(Settings.double("align.\(id).zoom", 1)),
                               floorLift: Float(Settings.double("align.\(id).floor", 0)))
        }
    }

    func applyLayout() {
        let p = places()
        world.fishScale = Float(Settings.double("fish.size", 1.3))
        aq.configure(p, pan: Float(Settings.double("scene.pan", 0)), size: Float(Settings.double("scene.size", 1)))
        for w in windows { if let np = p.first(where: { $0.id == w.place.id }) { w.place = np } }
        applyFishScale()
    }

    @objc func build() {
        windows.forEach { $0.mtk.isPaused = true; $0.close() }
        applyLayout()
        windows = places().map { WallpaperWindow(place: $0, app: self) }
        for w in windows {
            NotificationCenter.default.addObserver(self, selector: #selector(occlusion(_:)), name: NSWindow.didChangeOcclusionStateNotification, object: w)
        }
        applyLayout()
    }

    // MARK: the clock: the first screen to draw in a frame moves the world

    func tick() {
        let now = CACurrentMediaTime()
        if now - lastTick < 0.75 / Double(fps) { return }
        let dt = lastTick == 0 ? 0 : min(now - lastTick, 0.25)
        lastTick = now
        pollMouse(now)
        acc += dt
        while acc >= 1.0 / 60 { world.step(dt: 1.0 / 60); acc -= 1.0 / 60 }
        var f = world.frame()
        f.eye = aq.camera.eye
        f.guides = guides
        frame = f
    }

    func canvasPoint(_ m: CGPoint) -> CGPoint? {
        guard let p = aq.places.first(where: { $0.frame.contains(m) }) else { return nil }
        let f = p.frame
        return CGPoint(x: p.origin.x + (m.x - f.minX) / CGFloat(p.zoom), y: p.origin.y + (f.maxY - m.y) / CGFloat(p.zoom))
    }
    func worldPoint(_ m: CGPoint, z: Float) -> F3? {
        guard let c = canvasPoint(m) else { return nil }
        var w = aq.camera.world(at: c, z: z)
        w.x = clampf(w.x, world.xMin + 0.3, world.xMax - 0.3)
        w.y = clampf(w.y, world.floorAt(w.x) + 0.35, world.top - 0.15)
        return w
    }

    func pollMouse(_ now: CFTimeInterval) {
        let m = NSEvent.mouseLocation
        if hypot(m.x - lastMouse.x, m.y - lastMouse.y) > 2 { lastMouse = m; lastMove = now }
        guard now - lastMove < 6, let w = worldPoint(m, z: 0.5) else { world.mouse = nil; lastMouseWorld = nil; world.mouseSpeed = 0; return }
        if let lw = lastMouseWorld { world.mouseSpeed += (simd_length(w - lw) * Float(fps) - world.mouseSpeed) * 0.5 }
        lastMouseWorld = w
        world.mouse = w
    }

    // a click on the bare desktop drops food
    func click() {
        let m = NSEvent.mouseLocation
        let mainH = NSScreen.screens.first?.frame.height ?? 0
        let cg = CGPoint(x: m.x, y: mainH - m.y)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for info in list {
            let layer = info[kCGWindowLayer as String] as? Int ?? 0
            let alpha = info[kCGWindowAlpha as String] as? Double ?? 1
            guard layer >= 0, layer < 1000, alpha > 0.01, let b = info[kCGWindowBounds as String] as? [String: Double] else { continue }
            if CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0).contains(cg) { return }
        }
        if let w = worldPoint(m, z: 0.5) { world.dropFood(w + F3(0, 0.2, 0)) }
    }

    // MARK: fish

    func syncGuests() {
        let ids = Settings.tank
        world.guests.removeAll { g in !ids.contains(g.sp.id) }
        for (i, id) in ids.enumerated() where !world.guests.contains(where: { $0.sp.id == id }) {
            guard let sp = SPECIES.first(where: { $0.id == id }) else { continue }
            let fromLeft = i % 2 == 0
            let x = fromLeft ? world.xMin - 0.3 : world.xMax + 0.3
            world.guests.append(Fish(sp, at: F3(x, world.floorAt(x) + 0.9, 1.0), seed: UInt64(i + 11) &* 7919 &+ UInt64(Date().timeIntervalSince1970)))
        }
        world.setExtras(Set(Settings.extras))
        applyFishScale()
    }
    func applyFishScale() {
        let s = Float(Settings.double("fish.size", 1.3))
        world.clown.scale = s
        world.guests.forEach { $0.scale = s }
    }

    // MARK: pausing and power

    func setPaused() { windows.forEach { $0.mtk.isPaused = paused || asleep || !$0.occlusionState.contains(.visible) } }
    @objc func occlusion(_ n: Notification) { setPaused() }
    @objc func togglePause() { paused.toggle(); setPaused() }
    @objc func screensSlept() { asleep = true; setPaused() }
    @objc func screensWoke() { asleep = false; lastTick = 0; setPaused() }

    var saving: Bool?
    @objc func applyPower() {
        var battery = false
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? { battery = type == "Battery Power" }
        let save = battery || ProcessInfo.processInfo.isLowPowerModeEnabled
        fps = save ? 15 : 24
        windows.forEach { $0.mtk.preferredFramesPerSecond = fps }
        if save != saving {
            saving = save
            snapTimer?.invalidate()
            snapTimer = Timer.scheduledTimer(withTimeInterval: save ? 1.0 : 0.5, repeats: true) { [weak self] _ in self?.snapshot() }
        }
    }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch { NSLog("login item: \(error)") }
    }
    @objc func openFish() { fishPanel.show() }
    @objc func openAlign() { alignPanel.show() }

    // MARK: the system wallpaper follows the live one, so OS animations show the same picture

    let frameDir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("AquariumWallpaper")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    var lastFrame: [String: URL] = [:], lastSig: [String: [F3]] = [:], lastSnap: [String: CFTimeInterval] = [:]
    var shotNo = Int(Date().timeIntervalSince1970)
    let encodeQueue = DispatchQueue(label: "wallpaper-encode", qos: .utility)

    func cleanFrames() {
        for f in (try? FileManager.default.contentsOfDirectory(at: frameDir, includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "jpg" {
            try? FileManager.default.removeItem(at: f)
        }
    }
    func rememberWallpapers() {
        var saved = UserDefaults.standard.dictionary(forKey: "originalWallpapers") as? [String: String] ?? [:]
        for s in NSScreen.screens {
            if let u = NSWorkspace.shared.desktopImageURL(for: s), !u.path.hasPrefix(frameDir.path) { saved[screenID(s)] = u.path }
        }
        UserDefaults.standard.set(saved, forKey: "originalWallpapers")
    }

    func snapshot() {
        guard !paused, !alignPanel.window.isVisible else { return }
        let now = CACurrentMediaTime()
        shotNo += 1
        for w in windows where !w.mtk.isPaused {
            let id = w.place.id
            // only when a fish on this screen has moved, or now and then anyway
            let vp = w.renderer.viewProj
            let sig = ([world.clown] + world.guests).compactMap { f -> F3? in
                let c = vp * F4(f.pos.x, f.pos.y, f.pos.z, 1)
                return c.w > 0 && abs(c.x / c.w) < 1.2 && abs(c.y / c.w) < 1.2 ? f.pos : nil
            }
            if let old = lastSig[id], old.count == sig.count, zip(old, sig).allSatisfy({ simd_length($0 - $1) < 0.05 }),
               now - (lastSnap[id] ?? 0) < 8 { continue }
            lastSig[id] = sig; lastSnap[id] = now
            guard let img = w.renderer.snapshot(frame, widthPt: Int(w.place.frame.width), heightPt: Int(w.place.frame.height)) else { continue }
            let url = frameDir.appendingPathComponent("frame-\(id)-\(shotNo).jpg")
            guard let screen = w.place.screen else { continue }
            encodeQueue.async { [weak self] in
                guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return }
                CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.6] as CFDictionary)
                guard CGImageDestinationFinalize(dest) else { return }
                DispatchQueue.main.async {
                    guard let self else { return }
                    try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [.imageScaling: NSImageScaling.scaleAxesIndependently.rawValue])
                    if let old = self.lastFrame[id] { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { try? FileManager.default.removeItem(at: old) } }
                    self.lastFrame[id] = url
                }
            }
        }
    }

    func applicationWillTerminate(_ n: Notification) {
        let saved = UserDefaults.standard.dictionary(forKey: "originalWallpapers") as? [String: String] ?? [:]
        for s in NSScreen.screens {
            if let p = saved[screenID(s)], FileManager.default.fileExists(atPath: p) {
                try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: p), for: s, options: [:])
            }
        }
    }
}
