import simd
import Foundation

typealias F2 = SIMD2<Float>
typealias F3 = SIMD3<Float>
typealias F4 = SIMD4<Float>
typealias M4 = simd_float4x4

let PI = Float.pi
// one letter cell, in points
let CELL_W = 11, CELL_H = 20
let TWO_PI = 2 * Float.pi

@inline(__always) func clampf(_ x: Float, _ a: Float, _ b: Float) -> Float { min(max(x, a), b) }
@inline(__always) func mixf(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
@inline(__always) func smooth(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
    let t = clampf((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)
}
@inline(__always) func hex(_ v: UInt32) -> F3 {
    F3(Float((v >> 16) & 0xFF), Float((v >> 8) & 0xFF), Float(v & 0xFF)) / 255
}
@inline(__always) func wrapPi(_ a: Float) -> Float {
    var x = (a + PI).truncatingRemainder(dividingBy: TWO_PI)
    if x < 0 { x += TWO_PI }
    return x - PI
}
@inline(__always) func normalizeSafe(_ v: F3) -> F3 {
    let l = simd_length(v)
    return l > 1e-6 ? v / l : F3(0, 1, 0)
}

// a small deterministic random generator (xorshift*), so every reef grows the same way
struct Rand {
    var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> UInt64 {
        state ^= state >> 12; state ^= state << 25; state ^= state >> 27
        return state &* 2685821657736338717
    }
    mutating func float() -> Float { Float(next() >> 40) / Float(1 << 24) }
    mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * float() }
    mutating func int(_ n: Int) -> Int { Int(next() % UInt64(n)) }
    mutating func chance(_ p: Float) -> Bool { float() < p }
}

// smooth value noise in 3D, for lumpy rocks and coral surfaces
@inline(__always) func hash3(_ x: Int32, _ y: Int32, _ z: Int32) -> Float {
    var h = UInt32(bitPattern: x &* 374761393 &+ y &* 668265263 &+ z &* 2147483647)
    h = (h ^ (h >> 13)) &* 1274126177
    h ^= h >> 16
    return Float(h & 0xFFFFFF) / Float(0xFFFFFF)
}
func noise3(_ p: F3) -> Float {
    let i = floor(p), f = p - i
    let u = f * f * (F3(3, 3, 3) - 2 * f)
    let x = Int32(i.x), y = Int32(i.y), z = Int32(i.z)
    func c(_ a: Int32, _ b: Int32, _ d: Int32) -> Float { hash3(x + a, y + b, z + d) }
    let x00 = mixf(c(0, 0, 0), c(1, 0, 0), u.x), x10 = mixf(c(0, 1, 0), c(1, 1, 0), u.x)
    let x01 = mixf(c(0, 0, 1), c(1, 0, 1), u.x), x11 = mixf(c(0, 1, 1), c(1, 1, 1), u.x)
    return mixf(mixf(x00, x10, u.y), mixf(x01, x11, u.y), u.z)
}
func fbm(_ p: F3, _ octaves: Int = 3) -> Float {
    var a: Float = 0.5, s: Float = 0, q = p
    for _ in 0..<octaves { s += a * noise3(q); q *= 2.03; a *= 0.5 }
    return s
}

// matrices
func perspective(fovY: Float, aspect: Float, near: Float, far: Float) -> M4 {
    let y = 1 / tan(fovY * 0.5), x = y / aspect, z = far / (near - far)
    return M4(columns: (F4(x, 0, 0, 0), F4(0, y, 0, 0), F4(0, 0, z, -1), F4(0, 0, z * near, 0)))
}
func lookAt(eye: F3, target: F3, up: F3) -> M4 {
    let z = simd_normalize(eye - target), x = simd_normalize(simd_cross(up, z)), y = simd_cross(z, x)
    return M4(columns: (F4(x.x, y.x, z.x, 0), F4(x.y, y.y, z.y, 0), F4(x.z, y.z, z.z, 0),
                        F4(-simd_dot(x, eye), -simd_dot(y, eye), -simd_dot(z, eye), 1)))
}
func translation(_ t: F3) -> M4 {
    var m = matrix_identity_float4x4
    m.columns.3 = F4(t.x, t.y, t.z, 1)
    return m
}
func rotationY(_ a: Float) -> M4 {
    let c = cos(a), s = sin(a)
    return M4(columns: (F4(c, 0, -s, 0), F4(0, 1, 0, 0), F4(s, 0, c, 0), F4(0, 0, 0, 1)))
}
func rotationZ(_ a: Float) -> M4 {
    let c = cos(a), s = sin(a)
    return M4(columns: (F4(c, s, 0, 0), F4(-s, c, 0, 0), F4(0, 0, 1, 0), F4(0, 0, 0, 1)))
}
func rotationX(_ a: Float) -> M4 {
    let c = cos(a), s = sin(a)
    return M4(columns: (F4(1, 0, 0, 0), F4(0, c, s, 0), F4(0, -s, c, 0), F4(0, 0, 0, 1)))
}
func scaling(_ s: Float) -> M4 { M4(diagonal: F4(s, s, s, 1)) }
