import AppKit
import simd

// Every screen is a window onto one shared canvas (in points, y down), laid out like the displays in
// System Settings, then nudged by the alignment tool.
struct ScreenPlace {
    let screen: NSScreen?
    let frame: CGRect                // the screen (or view) in global points
    let id: String
    var origin: CGPoint          // the screen's top-left on the canvas
    var zoom: Float              // screen points per canvas point
    var floorLift: Float         // the seabed under this screen rises by this share of the main screen's height
    var cols: Int { max(Int(frame.width) / CELL_W, 8) }
    var rows: Int { max(Int(frame.height) / CELL_H, 4) }
    // the part of the screen covered by letters, on the canvas
    var gridRect: CGRect {
        let gw = CGFloat(cols * CELL_W), gh = CGFloat(rows * CELL_H)
        let gx = (frame.width - gw) / 2, gy = (frame.height - gh) / 2
        return CGRect(x: origin.x + gx / CGFloat(zoom), y: origin.y + gy / CGFloat(zoom),
                      width: gw / CGFloat(zoom), height: gh / CGFloat(zoom))
    }
}

func screenID(_ s: NSScreen) -> String {
    "\((s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0)"
}

final class Camera {
    var canvas = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    var main = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    var eye = F3(0, 0.35, -4.6)
    var look = F3(0, -0.5, 1.5)
    var fovY: Float = 0.62
    var proj = matrix_identity_float4x4, view = matrix_identity_float4x4
    var pan: Float = 0, size: Float = 1

    // the main screen frames the reef; the others see more of the same water to the sides
    func configure(canvas: CGRect, main: CGRect, pan: Float, size: Float) {
        self.canvas = canvas; self.main = main; self.pan = pan; self.size = size
        // the vertical field of view is set by the main screen's height, then widened to the whole canvas
        let mainFov: Float = 0.58 / size
        let scale = Float(canvas.height / main.height)
        fovY = 2 * atan(tan(mainFov / 2) * scale)
        // the home sits in the middle of the main screen
        let off = Float((main.midX - canvas.midX) / canvas.height) * 2 * tan(fovY / 2) * 4.8
        let shiftY = Float((main.midY - canvas.midY) / canvas.height) * 2 * tan(fovY / 2) * 4.8
        eye = F3(off + pan, 0.2 + shiftY, -3.3)
        look = F3(off + pan, -0.3 + shiftY, 1.5)
        view = lookAt(eye: eye, target: look, up: F3(0, 1, 0))
        // looking along +z, so mirror x to keep +x on the right of the screen
        proj = M4(diagonal: F4(-1, 1, 1, 1)) * perspective(fovY: fovY, aspect: Float(canvas.width / canvas.height), near: 0.1, far: 40)
    }

    // the projection for one part of the canvas
    func viewProj(for r: CGRect) -> M4 {
        let x0 = Float((r.minX - canvas.minX) / canvas.width) * 2 - 1, x1 = Float((r.maxX - canvas.minX) / canvas.width) * 2 - 1
        let y0 = 1 - Float((r.maxY - canvas.minY) / canvas.height) * 2, y1 = 1 - Float((r.minY - canvas.minY) / canvas.height) * 2
        let sx = 2 / (x1 - x0), sy = 2 / (y1 - y0)
        let crop = M4(columns: (F4(sx, 0, 0, 0), F4(0, sy, 0, 0), F4(0, 0, 1, 0), F4(-(x0 + x1) / 2 * sx, -(y0 + y1) / 2 * sy, 0, 1)))
        return crop * proj * view
    }

    // a canvas point → the world, at a given depth
    func world(at c: CGPoint, z: Float) -> F3 {
        let nx = Float((c.x - canvas.minX) / canvas.width) * 2 - 1
        let ny = 1 - Float((c.y - canvas.minY) / canvas.height) * 2
        let inv = (proj * view).inverse
        let a = inv * F4(nx, ny, 0, 1), b = inv * F4(nx, ny, 1, 1)
        let p0 = F3(a.x, a.y, a.z) / a.w, p1 = F3(b.x, b.y, b.z) / b.w
        let t = (z - p0.z) / (p1.z - p0.z)
        return p0 + (p1 - p0) * t
    }
}
