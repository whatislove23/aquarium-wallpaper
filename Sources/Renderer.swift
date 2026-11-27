import MetalKit
import CoreText
import simd

// Everything shared by every screen: the device, the compiled shaders, the meshes and the glyph atlases.
final class GPU {
    static let shared = GPU()
    let device: MTLDevice
    let queue: MTLCommandQueue
    let library: MTLLibrary
    let scenePipe: MTLRenderPipelineState
    let lettersPipe: MTLRenderPipelineState
    let kAscii: MTLComputePipelineState, kBlur: MTLComputePipelineState, kCombine: MTLComputePipelineState
    let depthState: MTLDepthStencilState

    struct MeshBuf { let v: MTLBuffer; let i: MTLBuffer; let count: Int }
    var reef: MeshBuf?
    var fish: [String: MeshBuf] = [:]

    private init() {
        device = MTLCreateSystemDefaultDevice()!
        queue = device.makeCommandQueue()!
        do { library = try device.makeLibrary(source: SHADERS, options: nil) }
        catch { fatalError("shaders: \(error)") }
        let sd = MTLRenderPipelineDescriptor()
        sd.vertexFunction = library.makeFunction(name: "vScene")
        sd.fragmentFunction = library.makeFunction(name: "fScene")
        sd.colorAttachments[0].pixelFormat = .rgba16Float
        sd.colorAttachments[1].pixelFormat = .rgba16Float
        sd.depthAttachmentPixelFormat = .depth32Float
        scenePipe = try! device.makeRenderPipelineState(descriptor: sd)
        let ld = MTLRenderPipelineDescriptor()
        ld.vertexFunction = library.makeFunction(name: "vFull")
        ld.fragmentFunction = library.makeFunction(name: "fLetters")
        ld.colorAttachments[0].pixelFormat = .bgra8Unorm
        lettersPipe = try! device.makeRenderPipelineState(descriptor: ld)
        kAscii = try! device.makeComputePipelineState(function: library.makeFunction(name: "kAscii")!)
        kBlur = try! device.makeComputePipelineState(function: library.makeFunction(name: "kBlur")!)
        kCombine = try! device.makeComputePipelineState(function: library.makeFunction(name: "kCombine")!)
        let dd = MTLDepthStencilDescriptor()
        dd.depthCompareFunction = .less
        dd.isDepthWriteEnabled = true
        depthState = device.makeDepthStencilState(descriptor: dd)!
    }

    func upload(_ m: Mesh) -> MeshBuf {
        MeshBuf(v: device.makeBuffer(bytes: m.v, length: m.v.count * 4)!,
                i: device.makeBuffer(bytes: m.idx, length: m.idx.count * 4)!, count: m.idx.count)
    }

    // SF Mono, sized to fill an 11 × 20 cell (scaled for Retina), each glyph centred on its cell's line:
    // one strip of 95 glyphs, plus how much ink each glyph has
    var atlases: [Int: (MTLTexture, [Float])] = [:]
    func atlas(px: Int) -> (MTLTexture, [Float]) {
        if let a = atlases[px] { return a }
        let cw = CELL_W * px, ch = CELL_H * px
        let ctx = CGContext(data: nil, width: 95 * cw, height: ch, bitsPerComponent: 8, bytesPerRow: 95 * cw,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setShouldSmoothFonts(false)
        let font = NSFont.monospacedSystemFont(ofSize: CGFloat(CELL_W * px) / 0.6, weight: .regular) as CTFont
        let ascent = CTFontGetAscent(font), descent = CTFontGetDescent(font)
        let baseline = (CGFloat(ch) - (ascent + descent)) / 2 + descent
        let attrs: [NSAttributedString.Key: Any] = [.init(kCTFontAttributeName as String): font,
                                                    .init(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)]
        for i in 1..<95 {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(UnicodeScalar(UInt8(32 + i))), attributes: attrs))
            let w = CTLineGetTypographicBounds(line, nil, nil, nil)
            ctx.textPosition = CGPoint(x: CGFloat(i * cw) + (CGFloat(cw) - CGFloat(w)) / 2, y: baseline)
            CTLineDraw(line, ctx)
        }
        let data = ctx.data!.assumingMemoryBound(to: UInt8.self)
        var cov = [Float](repeating: 0, count: 96)
        for i in 0..<95 {
            var s = 0
            for y in 0..<ch { for x in 0..<cw { s += Int(data[y * 95 * cw + i * cw + x]) } }
            cov[i] = Float(s) / Float(cw * ch * 255)
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: 95 * cw, height: ch, mipmapped: false)
        d.usage = .shaderRead
        let tex = device.makeTexture(descriptor: d)!
        tex.replace(region: MTLRegionMake2D(0, 0, 95 * cw, ch), mipmapLevel: 0, withBytes: data, bytesPerRow: 95 * cw)
        atlases[px] = (tex, cov)
        return (tex, cov)
    }
}

func gaussian(_ s: Float) -> [Float] {
    let r = max(Int(ceil(3 * s)), 1)
    let k = (-r...r).map { exp(-Float($0 * $0) / (2 * s * s)) }
    let sum = k.reduce(0, +)
    return k.map { $0 / sum }
}

// What the world hands to every screen for one frame.
struct FrameData {
    var time: Float = 0
    var light = F3(-0.35, 1, -0.45)
    var eye = F3(0, 0.2, -6)
    var stir: [(F4, F4)] = []                 // stirrings of the water: (position, strength), (flow, age)
    var draws: [(String, [Float])] = []       // species id, instance block (24 floats)
    var motes: [F4] = []                      // world position, brightness (< 0: a bubble)
    var reef = true
    var guides = false
}

// One screen: its grid of letters and all the textures on the way there.
final class ScreenRenderer {
    let cols: Int, rows: Int, px: Int
    let gpu = GPU.shared
    let colorTex: MTLTexture, auxTex: MTLTexture, depthTex: MTLTexture
    let cellsTex: MTLTexture, energyTex: MTLTexture, tmpTex: MTLTexture, nearTex: MTLTexture, farTex: MTLTexture, glowTex: MTLTexture
    let atlas: MTLTexture, cov: [Float]
    var viewProj = matrix_identity_float4x4
    var canvasOrigin = F2(0, 0), canvasZoom: Float = 1, gridOffset = F2(0, 0)
    let wNx = gaussian(1.1), wNy = gaussian(0.6), wFx = gaussian(4.5), wFy = gaussian(2.5)

    init(cols: Int, rows: Int, px: Int) {
        self.cols = cols; self.rows = rows; self.px = px
        let d = gpu.device
        func tex(_ f: MTLPixelFormat, _ w: Int, _ h: Int, _ u: MTLTextureUsage) -> MTLTexture {
            let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false)
            t.usage = u; t.storageMode = .private
            return d.makeTexture(descriptor: t)!
        }
        colorTex = tex(.rgba16Float, cols * 2, rows * 2, [.renderTarget, .shaderRead])
        auxTex = tex(.rgba16Float, cols * 2, rows * 2, [.renderTarget, .shaderRead])
        depthTex = tex(.depth32Float, cols * 2, rows * 2, [.renderTarget])
        cellsTex = tex(.rgba8Unorm, cols, rows, [.shaderRead, .shaderWrite])
        energyTex = tex(.rgba16Float, cols, rows, [.shaderRead, .shaderWrite])
        tmpTex = tex(.rgba16Float, cols, rows, [.shaderRead, .shaderWrite])
        nearTex = tex(.rgba16Float, cols, rows, [.shaderRead, .shaderWrite])
        farTex = tex(.rgba16Float, cols, rows, [.shaderRead, .shaderWrite])
        glowTex = tex(.rgba16Float, cols, rows, [.shaderRead, .shaderWrite])
        (atlas, cov) = gpu.atlas(px: px)
    }

    func frameBlock(_ f: FrameData, moteCount: Int) -> [Float] {
        var b: [Float] = []
        let m = viewProj
        for c in [m.columns.0, m.columns.1, m.columns.2, m.columns.3] { b += [c.x, c.y, c.z, c.w] }
        b += [f.light.x, f.light.y, f.light.z, 0]
        b += [f.eye.x, f.eye.y, f.eye.z, 0]
        b += [f.time, Float(0.3), Float(CELL_H) / Float(CELL_W), Float(0)]
        b += [Float(cols), Float(rows), Float(moteCount), 0]
        for i in 0..<24 { let p = i < f.stir.count ? f.stir[i].0 : F4(0, -99, 0, 0); b += [p.x, p.y, p.z, p.w] }
        for i in 0..<24 { let v = i < f.stir.count ? f.stir[i].1 : F4(0, 0, 0, 9); b += [v.x, v.y, v.z, v.w] }
        b += [Float(min(f.stir.count, 24)), 0, 0, 0]
        b += [canvasOrigin.x, canvasOrigin.y, canvasZoom, f.guides ? 1 : 0]
        b += [gridOffset.x, gridOffset.y, Float(CELL_W), Float(CELL_H)]
        return b
    }

    // the motes as cells of this grid: (col, row, distance, brightness)
    func projectMotes(_ f: FrameData) -> [F4] {
        var out: [F4] = []
        for m in f.motes {
            let c = viewProj * F4(m.x, m.y, m.z, 1)
            if c.w <= 0.01 { continue }
            let nx = c.x / c.w, ny = c.y / c.w
            if abs(nx) > 1 || abs(ny) > 1 { continue }
            let col = (nx * 0.5 + 0.5) * Float(cols), row = (0.5 - ny * 0.5) * Float(rows)
            out.append(F4(floor(col), floor(row), simd_length(F3(m.x, m.y, m.z) - f.eye), m.w))
            if out.count >= 512 { break }
        }
        return out
    }

    func encode(_ cb: MTLCommandBuffer, _ f: FrameData, target: MTLRenderPassDescriptor, width: Int, height: Int, sample: Float = 1) {
        let motes = projectMotes(f)
        var block = frameBlock(f, moteCount: motes.count)

        // 1. the 3D scene, at two samples per cell each way
        let sp = MTLRenderPassDescriptor()
        sp.colorAttachments[0].texture = colorTex; sp.colorAttachments[0].loadAction = .clear
        sp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0); sp.colorAttachments[0].storeAction = .store
        sp.colorAttachments[1].texture = auxTex; sp.colorAttachments[1].loadAction = .clear
        sp.colorAttachments[1].clearColor = MTLClearColor(red: 1e4, green: -1, blue: 0, alpha: 0); sp.colorAttachments[1].storeAction = .store
        sp.depthAttachment.texture = depthTex; sp.depthAttachment.loadAction = .clear; sp.depthAttachment.clearDepth = 1
        sp.depthAttachment.storeAction = .dontCare
        if let e = cb.makeRenderCommandEncoder(descriptor: sp) {
            e.setRenderPipelineState(gpu.scenePipe)
            e.setDepthStencilState(gpu.depthState)
            e.setCullMode(.none)
            e.setVertexBytes(&block, length: block.count * 4, index: 1)
            e.setFragmentBytes(&block, length: block.count * 4, index: 1)
            var ident: [Float] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0]
            if f.reef, let reef = gpu.reef {
                e.setVertexBuffer(reef.v, offset: 0, index: 0)
                e.setVertexBytes(&ident, length: ident.count * 4, index: 2)
                e.drawIndexedPrimitives(type: .triangle, indexCount: reef.count, indexType: .uint32, indexBuffer: reef.i, indexBufferOffset: 0)
            }
            for (id, inst) in f.draws {
                guard let fb = gpu.fish[id] else { continue }
                var i = inst
                e.setVertexBuffer(fb.v, offset: 0, index: 0)
                e.setVertexBytes(&i, length: i.count * 4, index: 2)
                e.drawIndexedPrimitives(type: .triangle, indexCount: fb.count, indexType: .uint32, indexBuffer: fb.i, indexBufferOffset: 0)
            }
            e.endEncoding()
        }

        // 2. letters, then the glow around them
        if let e = cb.makeComputeCommandEncoder() {
            let tg = MTLSize(width: 16, height: 16, depth: 1)
            let grid = MTLSize(width: (cols + 15) / 16, height: (rows + 15) / 16, depth: 1)
            e.setComputePipelineState(gpu.kAscii)
            e.setTexture(colorTex, index: 0); e.setTexture(auxTex, index: 1); e.setTexture(cellsTex, index: 2); e.setTexture(energyTex, index: 3)
            e.setBytes(&block, length: block.count * 4, index: 0)
            e.setBytes(cov, length: cov.count * 4, index: 1)
            var mm = motes.isEmpty ? [F4(-9, -9, 0, 0)] : motes
            e.setBytes(&mm, length: mm.count * 16, index: 2)
            e.dispatchThreadgroups(grid, threadsPerThreadgroup: tg)
            func blur(_ s: MTLTexture, _ d: MTLTexture, _ w: [Float], _ dx: Int32, _ dy: Int32) {
                var bp: [Int32] = [dx, dy, Int32(w.count / 2), 0]
                e.setComputePipelineState(gpu.kBlur)
                e.setTexture(s, index: 0); e.setTexture(d, index: 1)
                e.setBytes(w, length: w.count * 4, index: 0); e.setBytes(&bp, length: 16, index: 1)
                e.dispatchThreadgroups(grid, threadsPerThreadgroup: tg)
            }
            blur(energyTex, tmpTex, wNx, 1, 0); blur(tmpTex, nearTex, wNy, 0, 1)
            blur(energyTex, tmpTex, wFx, 1, 0); blur(tmpTex, farTex, wFy, 0, 1)
            e.setComputePipelineState(gpu.kCombine)
            e.setTexture(nearTex, index: 0); e.setTexture(farTex, index: 1); e.setTexture(glowTex, index: 2)
            e.dispatchThreadgroups(grid, threadsPerThreadgroup: tg)
            e.endEncoding()
        }

        // 3. the letters on screen
        if let e = cb.makeRenderCommandEncoder(descriptor: target) {
            let cw = Float(CELL_W * px), ch = Float(CELL_H * px)
            var u: [Float] = [cw, ch, Float((width - cols * CELL_W * px) / 2), Float((height - rows * CELL_H * px) / 2),
                              Float(cols), Float(rows), sample, 0]
            e.setRenderPipelineState(gpu.lettersPipe)
            e.setFragmentBytes(&u, length: u.count * 4, index: 0)
            e.setFragmentTexture(atlas, index: 0); e.setFragmentTexture(cellsTex, index: 1); e.setFragmentTexture(glowTex, index: 2)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
    }

    // a still of the current frame at point resolution
    func snapshot(_ f: FrameData, widthPt: Int, heightPt: Int) -> CGImage? {
        let d = gpu.device
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: widthPt, height: heightPt, mipmapped: false)
        td.usage = .renderTarget
        td.storageMode = d.hasUnifiedMemory ? .shared : .managed
        guard let tex = d.makeTexture(descriptor: td), let cb = gpu.queue.makeCommandBuffer() else { return nil }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = tex; rp.colorAttachments[0].loadAction = .clear
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1); rp.colorAttachments[0].storeAction = .store
        encode(cb, f, target: rp, width: widthPt * px, height: heightPt * px, sample: Float(px))
        if tex.storageMode == .managed, let b = cb.makeBlitCommandEncoder() { b.synchronize(resource: tex); b.endEncoding() }
        cb.commit(); cb.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: widthPt * heightPt * 4)
        tex.getBytes(&bytes, bytesPerRow: widthPt * 4, from: MTLRegionMake2D(0, 0, widthPt, heightPt), mipmapLevel: 0)
        guard let prov = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: widthPt, height: heightPt, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: widthPt * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue),
                       provider: prov, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
