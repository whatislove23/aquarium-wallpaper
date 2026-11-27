import AppKit
import simd

// MARK: - aligning the screens

final class AlignPanel: NSObject, NSWindowDelegate {
    let window: NSWindow
    unowned let app: AppDelegate
    var labels: [String: (NSTextField, String)] = [:]

    init(app: AppDelegate) {
        self.app = app
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 300), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "Вирівнювання екранів"
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.delegate = self
    }

    func show() {
        rebuild()
        app.guides = true
        NSApp.activate(ignoringOtherApps: true)
        window.center()
        window.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ n: Notification) { app.guides = false }

    func header(_ s: String) -> NSTextField {
        let t = NSTextField(labelWithString: s)
        t.font = .boldSystemFont(ofSize: 13)
        return t
    }

    func rebuild() {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        labels = [:]
        let hint = NSTextField(wrappingLabelWithString: "Поки це вікно відкрите, поверх акваріума видно рожеву сітку. Рухайте повзунки, доки лінії не стануть неперервними на межі екранів.")
        hint.preferredMaxLayoutWidth = 440
        stack.addArrangedSubview(hint)
        for s in NSScreen.screens {
            let id = screenID(s)
            stack.addArrangedSubview(header(s.localizedName))
            stack.addArrangedSubview(row("Горизонталь", "align.\(id).dx", -800, 800, 0, "%.0f pt"))
            stack.addArrangedSubview(row("Вертикаль", "align.\(id).dy", -800, 800, 0, "%.0f pt"))
            stack.addArrangedSubview(row("Масштаб", "align.\(id).zoom", 0.5, 2, 1, "%.2f×"))
            stack.addArrangedSubview(row("Дно", "align.\(id).floor", -0.9, 0.9, 0, "%.2f"))
        }
        stack.addArrangedSubview(header("Сцена"))
        stack.addArrangedSubview(row("Положення", "scene.pan", -3, 3, 0, "%.2f"))
        stack.addArrangedSubview(row("Розмір", "scene.size", 0.6, 1.6, 1, "%.2f×"))
        stack.addArrangedSubview(row("Розмір риб", "fish.size", 0.4, 1.8, 1.3, "%.2f×"))
        let buttons = NSStackView(views: [NSButton(title: "Фізичний розмір", target: self, action: #selector(physical)),
                                          NSButton(title: "Скинути", target: self, action: #selector(reset)),
                                          NSButton(title: "Готово", target: self, action: #selector(done))])
        buttons.spacing = 8
        stack.addArrangedSubview(buttons)
        window.contentView = stack
        window.setContentSize(stack.fittingSize)
    }

    func row(_ title: String, _ key: String, _ lo: Double, _ hi: Double, _ def: Double, _ fmt: String) -> NSView {
        let l = NSTextField(labelWithString: title)
        l.widthAnchor.constraint(equalToConstant: 90).isActive = true
        let v = Settings.double(key, def)
        let s = NSSlider(value: v, minValue: lo, maxValue: hi, target: self, action: #selector(changed(_:)))
        s.isContinuous = true
        s.identifier = NSUserInterfaceItemIdentifier(key)
        s.widthAnchor.constraint(equalToConstant: 250).isActive = true
        let f = NSTextField(labelWithString: String(format: fmt, v))
        f.widthAnchor.constraint(equalToConstant: 70).isActive = true
        labels[key] = (f, fmt)
        let r = NSStackView(views: [l, s, f])
        r.spacing = 8
        return r
    }

    @objc func changed(_ s: NSSlider) {
        guard let key = s.identifier?.rawValue else { return }
        var v = s.doubleValue
        if key.hasSuffix(".dx") || key.hasSuffix(".dy") { v = v.rounded() }
        Settings.d.set(v, forKey: key)
        if let (f, fmt) = labels[key] { f.stringValue = String(format: fmt, v) }
        app.applyLayout()
    }

    // the same size in centimetres on every screen, from the displays' physical sizes
    @objc func physical() {
        func ptPerMM(_ s: NSScreen) -> Double? {
            guard let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            let mm = CGDisplayScreenSize(CGDirectDisplayID(n.uint32Value))
            return mm.width > 0 ? Double(s.frame.width) / Double(mm.width) : nil
        }
        guard let main = NSScreen.screens.first, let ref = ptPerMM(main) else { return }
        for s in NSScreen.screens { if let p = ptPerMM(s) { Settings.d.set(p / ref, forKey: "align.\(screenID(s)).zoom") } }
        app.applyLayout(); rebuild()
    }
    @objc func reset() {
        for k in labels.keys { Settings.d.removeObject(forKey: k) }
        app.applyLayout(); rebuild()
    }
    @objc func done() { window.close() }
}

// MARK: - choosing the fish

final class FishPanel: NSObject {
    let window: NSWindow
    unowned let app: AppDelegate
    static let maxGuests = 6
    var portraits: [String: NSImage] = [:]

    init(app: AppDelegate) {
        self.app = app
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "Рибки"
        window.isReleasedWhenClosed = false
        window.level = .floating
    }

    func show() {
        rebuild()
        NSApp.activate(ignoringOtherApps: true)
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    // the other residents, switched on and off like the fish (they do not count towards the six)
    static let residents: [(String, String)] = [("school", "Зграйка неонів"), ("crab", "Краб"),
                                                ("ray", "Скат (гість)"), ("turtle", "Черепаха (гість)"), ("jelly", "Медуза (гість)")]

    // render some creatures alone through the same letter renderer
    func render(_ key: String, _ draws: [(String, [Float])], eye: F3, target: F3, fov: Float = 0.42) -> NSImage {
        if let p = portraits[key] { return p }
        let cols = 24, rows = 8
        let r = ScreenRenderer(cols: cols, rows: rows, px: 2)
        let aspect = Float(cols * CELL_W) / Float(rows * CELL_H)
        let view = lookAt(eye: eye, target: target, up: F3(0, 1, 0))
        r.viewProj = M4(diagonal: F4(-1, 1, 1, 1)) * perspective(fovY: fov, aspect: aspect, near: 0.1, far: 10) * view
        var f = FrameData()
        f.reef = false
        f.eye = eye
        f.draws = draws
        let img = r.snapshot(f, widthPt: cols * CELL_W, heightPt: rows * CELL_H).map { NSImage(cgImage: $0, size: NSSize(width: cols * CELL_W * 3 / 4, height: rows * CELL_H * 3 / 4)) } ?? NSImage()
        portraits[key] = img
        return img
    }

    func residentPortrait(_ id: String) -> NSImage {
        switch id {
        case "school":
            guard let neon = SPECIES.first(where: { $0.id == "neon" }) else { return NSImage() }
            let spots: [F3] = [F3(-0.5, 0.12, 0), F3(-0.2, -0.1, 0.1), F3(0.1, 0.15, -0.05), F3(0.35, -0.05, 0.05), F3(0.6, 0.12, 0), F3(-0.05, 0.0, 0.2)]
            let draws = spots.enumerated().map { (i, p) -> (String, [Float]) in
                let f = Fish(neon, at: p * 1.6, seed: UInt64(i)); f.scale = 1.1; f.phase = Float(i); f.amp = 0.5
                return ("neon", f.instance())
            }
            return render(id, draws, eye: F3(0, 0.05, -3.4), target: F3(0, 0.02, 0))
        case "crab":
            let c = Critter("crab", at: F3(0, -0.2, 0), seed: 1); c.scale = 1.0; c.yaw = PI; c.amp = 1; c.phase = 1
            return render(id, [("crab", c.instance())], eye: F3(0, 0.9, -2.2), target: F3(0, 0.0, 0), fov: 0.5)
        case "jelly":
            let c = Critter("jelly", at: F3(0, 0.3, 0), seed: 1); c.scale = 0.7; c.phase = 1; c.amp = 1
            return render(id, [("jelly", c.instance())], eye: F3(0, 0.0, -3.0), target: F3(0, 0.0, 0))
        default:
            let c = Critter(id, at: .zero, seed: 1); c.scale = 0.85; c.phase = 1; c.amp = 1; c.flap = 1; c.reach = 1.6
            return render(id, [(id, c.instance())], eye: F3(-0.1, 1.1, -2.6), target: F3(-0.05, 0, 0))
        }
    }

    // a live-rendered portrait: the species alone, side on, through the same letter renderer
    func portrait(_ sp: Species) -> NSImage {
        if let p = portraits[sp.id] { return p }
        let cols = 24, rows = 8
        let r = ScreenRenderer(cols: cols, rows: rows, px: 2)
        let aspect = Float(cols * CELL_W) / Float(rows * CELL_H)
        let view = lookAt(eye: F3(-0.05, 0.05, -1.9), target: F3(-0.05, 0, 0), up: F3(0, 1, 0))
        r.viewProj = M4(diagonal: F4(-1, 1, 1, 1)) * perspective(fovY: 0.42, aspect: aspect, near: 0.1, far: 10) * view
        let fish = Fish(sp, at: .zero, seed: 1)
        fish.scale = 1 / sp.length
        fish.yaw = 0
        fish.phase = 1
        fish.amp = 0.4
        var f = FrameData()
        f.reef = false
        f.eye = F3(-0.05, 0.05, -1.9)
        f.draws = [(sp.id, fish.instance())]
        let img = r.snapshot(f, widthPt: cols * CELL_W, heightPt: rows * CELL_H).map { NSImage(cgImage: $0, size: NSSize(width: cols * CELL_W * 3 / 4, height: rows * CELL_H * 3 / 4)) } ?? NSImage()
        portraits[sp.id] = img
        return img
    }

    func card(_ i: Int) -> NSView {
        let sp = SPECIES[i]
        let inTank = Settings.tank.contains(sp.id)
        return cardView(image: portrait(sp), name: sp.name, on: inTank, enabled: inTank || Settings.tank.count < FishPanel.maxGuests,
                        tag: i, action: #selector(toggle(_:)))
    }

    func residentCard(_ i: Int) -> NSView {
        let (id, name) = FishPanel.residents[i]
        return cardView(image: residentPortrait(id), name: name, on: Settings.extras.contains(id), enabled: true,
                        tag: i, action: #selector(toggleResident(_:)))
    }

    func cardView(image: NSImage, name title: String, on inTank: Bool, enabled: Bool, tag i: Int, action: Selector) -> NSView {
        let img = NSImageView(image: image)
        let name = NSTextField(labelWithString: title)
        name.font = .boldSystemFont(ofSize: 12)
        name.textColor = .white
        let b = NSButton(title: inTank ? "Прибрати" : "Додати", target: self, action: action)
        b.tag = i
        b.bezelStyle = .rounded
        b.isEnabled = enabled
        let v = NSStackView(views: [img, name, b])
        v.orientation = .vertical
        v.alignment = .centerX
        v.spacing = 6
        v.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        v.wantsLayer = true
        v.layer?.cornerRadius = 10
        v.layer?.backgroundColor = NSColor.black.cgColor
        v.layer?.borderWidth = inTank ? 2 : 1
        v.layer?.borderColor = (inTank ? NSColor.systemTeal : NSColor.darkGray).cgColor
        v.widthAnchor.constraint(equalToConstant: 236).isActive = true
        return v
    }

    func rebuild() {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        let hint = NSTextField(labelWithString: "Хто плаватиме разом з рибою-клоуном (до \(FishPanel.maxGuests)). Клік по порожньому робочому столу — корм.")
        hint.textColor = .secondaryLabelColor
        stack.addArrangedSubview(hint)
        for start in stride(from: 0, to: SPECIES.count, by: 3) {
            let row = NSStackView(views: (start..<min(start + 3, SPECIES.count)).map(card))
            row.spacing = 12
            row.alignment = .top
            stack.addArrangedSubview(row)
        }
        let more = NSTextField(labelWithString: "Інші мешканці")
        more.font = .boldSystemFont(ofSize: 13)
        stack.addArrangedSubview(more)
        let note = NSTextField(labelWithString: "Гості не живуть тут постійно: раз на кілька хвилин хтось із увімкнених пропливає вгорі.")
        note.textColor = .secondaryLabelColor
        stack.addArrangedSubview(note)
        for start in stride(from: 0, to: FishPanel.residents.count, by: 3) {
            let row = NSStackView(views: (start..<min(start + 3, FishPanel.residents.count)).map(residentCard))
            row.spacing = 12
            row.alignment = .top
            stack.addArrangedSubview(row)
        }
        window.contentView = stack
        window.setContentSize(stack.fittingSize)
    }

    @objc func toggle(_ b: NSButton) {
        let id = SPECIES[b.tag].id
        var t = Settings.tank
        if let k = t.firstIndex(of: id) { t.remove(at: k) } else if t.count < FishPanel.maxGuests { t.append(id) }
        Settings.tank = t
        app.syncGuests()
        rebuild()
    }

    @objc func toggleResident(_ b: NSButton) {
        let id = FishPanel.residents[b.tag].0
        var e = Settings.extras
        if let k = e.firstIndex(of: id) { e.remove(at: k) } else { e.append(id) }
        Settings.extras = e
        app.syncGuests()
        rebuild()
    }
}
