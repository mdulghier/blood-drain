#!/usr/bin/env swift
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "assets/AppIcon-1024.png"
let size = 1024
let fsize = Double(size)

@inline(__always) func clamp01(_ x: Double) -> Double { max(0.0, min(1.0, x)) }
@inline(__always) func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
    let t = clamp01((x - e0) / (e1 - e0))
    return t * t * (3.0 - 2.0 * t)
}
@inline(__always) func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

struct Vec3 {
    var r: Double, g: Double, b: Double
    static func + (a: Vec3, b: Vec3) -> Vec3 { Vec3(r: a.r + b.r, g: a.g + b.g, b: a.b + b.b) }
    static func * (a: Vec3, s: Double) -> Vec3 { Vec3(r: a.r * s, g: a.g * s, b: a.b * s) }
}
@inline(__always) func mix3(_ a: Vec3, _ b: Vec3, _ t: Double) -> Vec3 {
    let k = clamp01(t)
    return Vec3(r: mix(a.r, b.r, k), g: mix(a.g, b.g, k), b: mix(a.b, b.b, k))
}

// Continuous Apple macOS squircle SDF in normalized coords centered at (0,0), half-width = half
@inline(__always) func squircleSDF(_ x: Double, _ y: Double, half: Double) -> Double {
    let p = 4.6
    let ax = abs(x) / half
    let ay = abs(y) / half
    let d = pow(pow(ax, p) + pow(ay, p), 1.0 / p)
    return (d - 1.0) * half
}

// Exact C1-smooth analytical teardrop SDF (Inigo Quilez sdUnevenCapsule with r1 -> 0.008 at apex):
// tangent lines meet the lower sphere smoothly with zero horizontal seam!
@inline(__always) func dropletSDF(_ x: Double, _ y: Double) -> Double {
    // Tip at (0, -0.34), center of lower sphere at (0, +0.09) -> height h = 0.43
    let r1 = 0.245 // bottom sphere radius
    let r2 = 0.012 // tiny soft apex rounding
    let h = 0.43
    let px = abs(x)
    // Transform so bottom sphere center is at (0, 0) and tip is at (0, +h)
    let py = 0.09 - y
    let b = (r1 - r2) / h
    let a = sqrt(max(1.0 - b * b, 1e-6))
    let k = px * (-b) + py * a
    if k < 0.0 {
        return hypot(px, py) - r1
    }
    if k > a * h {
        return hypot(px, py - h) - r2
    }
    return px * a + py * b - r1
}

// Rounded line segment SDF
@inline(__always) func segSDF(_ px: Double, _ py: Double, _ ax: Double, _ ay: Double, _ bx: Double, _ by: Double, _ r: Double) -> Double {
    let pax = px - ax, pay = py - ay
    let bax = bx - ax, bay = by - ay
    let h = clamp01((pax * bax + pay * bay) / (bax * bax + bay * bay))
    return hypot(pax - bax * h, pay - bay * h) - r
}

var pixels = [UInt8](repeating: 0, count: size * size * 4)
let halfTile = 0.402 // 824 / 1024 / 2

for yi in 0..<size {
    let ny = (Double(yi) + 0.5) / fsize - 0.5
    for xi in 0..<size {
        let nx = (Double(xi) + 0.5) / fsize - 0.5

        let dTile = squircleSDF(nx, ny, half: halfTile)
        let dShadow = squircleSDF(nx, ny - 0.018, half: halfTile)

        var outR = 0.0, outG = 0.0, outB = 0.0, outA = 0.0

        // Soft macOS Dock ambient drop shadow outside tile
        if dShadow > -0.02 && dShadow < 0.085 {
            let sAlpha = exp(-pow(max(dShadow, 0.0) / 0.028, 1.55)) * 0.44
            outA = sAlpha
        }

        // Inside the macOS Tahoe Liquid Glass squircle tile
        let tileCov = 1.0 - smoothstep(-0.0020, 0.0020, dTile)
        if tileCov > 0.0005 {
            let u = (nx / halfTile) * 0.5 + 0.5
            let v = (ny / halfTile) * 0.5 + 0.5

            // Deep obsidian-sapphire glass body with subtle diagonal depth
            var col = mix3(Vec3(r: 0.062, g: 0.072, b: 0.112), Vec3(r: 0.028, g: 0.032, b: 0.052), smoothstep(0.0, 1.0, v * 0.8 + u * 0.2))

            // Subtle upper cool specular glass reflection + warm central blood-orange subsurface bloom
            let coolBloom = 1.0 / (1.0 + (pow((u - 0.78) * 1.8, 2.0) + pow((v - 0.16) * 1.8, 2.0)) * 2.5)
            let warmBloom = 1.0 / (1.0 + (pow((u - 0.50) * 2.0, 2.0) + pow((v - 0.58) * 2.0, 2.0)) * 3.0)
            col = col + Vec3(r: 0.22, g: 0.34, b: 0.62) * (coolBloom * 0.24)
            col = col + Vec3(r: 0.98, g: 0.24, b: 0.10) * (warmBloom * 0.34)

            // Top-down Liquid Glass wash
            let topWash = exp(-max(v, 0.0) / 0.14) * 0.095
            col = col + Vec3(r: 0.88, g: 0.93, b: 1.0) * topWash

            // Outer tile Fresnel inner glow & diagonal catch-light specular rim
            let inset = max(-dTile, 0.0)
            let fresnel = exp(-inset / 0.022)
            let lenN = max(hypot(nx, ny), 1e-4)
            let dirX = nx / lenN, dirY = ny / lenN
            let diagTL = pow(clamp01(-dirX * 0.65 - dirY * 0.76), 2.2)
            let diagBR = pow(clamp01(dirX * 0.65 + dirY * 0.76), 2.4)
            let topLight = clamp01(-dirY)
            col = col + Vec3(r: 0.82, g: 0.88, b: 1.0) * (fresnel * (0.08 + 0.14 * topLight + 0.20 * diagTL + 0.12 * diagBR))

            // Crisp 1.6px specular rim ring
            let ring = (1.0 - smoothstep(0.0, 0.0055, inset)) * tileCov
            let rimBoost = 0.24 + 0.45 * topLight + 0.55 * diagTL + 0.32 * diagBR
            col = col + Vec3(r: 0.94, g: 0.96, b: 1.0) * (ring * rimBoost * 0.55)

            // Sculpted Liquid Glass Crimson-Orange Droplet
            let dx = nx / (halfTile * 2.0) * 1.9
            let dy = ny / (halfTile * 2.0) * 1.9
            let dDrop = dropletSDF(dx, dy)

            // Soft colored glass drop shadow beneath droplet
            let dDropSh = dropletSDF(dx, dy - 0.045)
            let dropShadow = exp(-pow(max(dDropSh, 0.0) / 0.085, 1.5)) * 0.52
            col = col * (1.0 - dropShadow * 0.55) + Vec3(r: 0.95, g: 0.18, b: 0.06) * (exp(-pow(max(dDrop, 0.0) / 0.12, 1.4)) * 0.22)

            let dropCov = 1.0 - smoothstep(-0.004, 0.004, dDrop)
            if dropCov > 0.0005 {
                // Analytical surface normal via finite differences for 3D blown-glass shading
                let eps = 0.004
                let gx = (dropletSDF(dx + eps, dy) - dropletSDF(dx - eps, dy)) / (2.0 * eps)
                let gy = (dropletSDF(dx, dy + eps) - dropletSDF(dx, dy - eps)) / (2.0 * eps)
                let gl = max(hypot(gx, gy), 1e-4)
                let gnx = gx / gl, gny = gy / gl
                let dropInset = max(-dDrop, 0.0)
                let dome = clamp01(dropInset / 0.19)
                let nz = sqrt(max(0.0, 1.0 - pow(1.0 - dome, 2.0)))

                // Rich translucent vermilion -> deep ruby liquid glass core
                let gradY = clamp01((dy + 0.34) / 0.68)
                var dCol = mix3(Vec3(r: 1.00, g: 0.42, b: 0.20), Vec3(r: 0.84, g: 0.12, b: 0.08), gradY)

                // Internal backlit caustic glow at lower belly
                let caustic = 1.0 / (1.0 + (pow((dx - 0.01) * 4.5, 2.0) + pow((dy - 0.13) * 4.5, 2.0)) * 1.4)
                dCol = dCol + Vec3(r: 1.0, g: 0.62, b: 0.28) * (caustic * 0.46)

                // Fresnel glass rim on droplet
                let dFres = exp(-dropInset / 0.042)
                let specTL = pow(clamp01(-gnx * 0.62 - gny * 0.78), 3.0)
                let specBR = pow(clamp01(gnx * 0.55 + gny * 0.82), 3.2)
                dCol = dCol + Vec3(r: 1.0, g: 0.90, b: 0.82) * (dFres * (0.20 + 0.58 * specTL + 0.24 * specBR))

                // Glossy upper-left blown-glass highlight crescent
                let hi = 1.0 / (1.0 + (pow((dx + 0.08) * 9.0, 2.0) + pow((dy + 0.02) * 5.2, 2.0)) * 1.8)
                dCol = dCol + Vec3(r: 1.0, g: 0.95, b: 0.92) * (hi * 0.38 * nz)

                // Crisp rim hairline around droplet
                let dRim = (1.0 - smoothstep(0.0, 0.011, dropInset)) * (0.35 + 0.65 * clamp01(-gny))
                dCol = dCol + Vec3(r: 1.0, g: 0.88, b: 0.80) * (dRim * 0.48)

                // Crisp Apple-SF minimal downward transfer arrow nestled cleanly inside droplet belly
                let stem = segSDF(dx, dy, 0.0, -0.025, 0.0, 0.155, 0.022)
                let leftArm = segSDF(dx, dy, -0.082, 0.085, 0.0, 0.165, 0.022)
                let rightArm = segSDF(dx, dy, 0.082, 0.085, 0.0, 0.165, 0.022)
                let dArrow = min(stem, min(leftArm, rightArm))
                let arrowCov = 1.0 - smoothstep(-0.004, 0.004, dArrow)
                if arrowCov > 0.0005 {
                    let arrowCol = Vec3(r: 1.0, g: 0.98, b: 0.97)
                    dCol = mix3(dCol, arrowCol, arrowCov * 0.96)
                }

                col = mix3(col, dCol, dropCov)
            }

            // Composite tile over ambient shadow
            let aFinal = tileCov + outA * (1.0 - tileCov)
            if aFinal > 0.0005 {
                outR = (col.r * tileCov) / aFinal
                outG = (col.g * tileCov) / aFinal
                outB = (col.b * tileCov) / aFinal
                outA = aFinal
            }
        }

        // Filmic tone compression & sRGB byte pack
        @inline(__always) func toByte(_ v: Double) -> UInt8 {
            let c = clamp01(v)
            let mapped = c / (0.90 + 0.10 * c)
            return UInt8(max(0, min(255, Int(clamp01(mapped) * 255.0 + 0.5))))
        }

        let idx = (yi * size + xi) * 4
        pixels[idx + 0] = toByte(outR)
        pixels[idx + 1] = toByte(outG)
        pixels[idx + 2] = toByte(outB)
        pixels[idx + 3] = UInt8(max(0, min(255, Int(clamp01(outA) * 255.0 + 0.5))))
    }
}

let url = URL(fileURLWithPath: outPath)
try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue)
guard let provider = CGDataProvider(data: Data(pixels) as CFData),
      let cgImg = CGImage(
          width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
          bytesPerRow: size * 4, space: colorSpace, bitmapInfo: bitmapInfo,
          provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
      ),
      let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
else {
    fputs("error: failed to encode PNG\n", stderr)
    exit(1)
}
CGImageDestinationAddImage(dest, cgImg, nil)
if !CGImageDestinationFinalize(dest) {
    fputs("error: failed to write \(outPath)\n", stderr)
    exit(1)
}
print("Rendered macOS Liquid Glass AppIcon -> \(outPath)")
