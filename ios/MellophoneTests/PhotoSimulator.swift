import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
@testable import Mellophone

/// A phone photo of one of our own charts, made rather than taken (#98).
///
/// A test cannot hold a phone over a music stand, and a photo of somebody's
/// part cannot go in the repository. So the page is drawn from its vectors
/// and then everything a phone does to it is done to it, each by an amount a
/// test names: the page held at an angle to a real lens, paper that sags, light falling off to one side, a shadow, a
/// lens out of focus, sensor noise, JPEG. The vector read of the same chart
/// is the answer, so nothing expected is typed in by hand.
///
/// What this is not: a real photo. Real paper curls two ways at once, a real
/// lens bends straight lines and a real shadow has an edge. See the README
/// for what has and has not been read off a phone.
///
/// Nothing here imports XCTest, so `scripts/score-golden/make-golden.sh` can
/// build it too.
enum PhotoSimulator {

    struct Shot {
        var width = 3024
        var height = 4032
        /// How the page is held to the camera, in degrees. `pitch` leans its
        /// top away (the phone at the foot of a page on a desk), `yaw` its
        /// right side, `roll` turns it clockwise in the frame.
        var pitch = 0.0, yaw = 0.0, roll = 0.0
        /// How much of the frame's width the page takes up.
        var fill = 0.92
        /// The lens: its focal length over the frame's long side. A phone's
        /// main camera is 26 mm on a 36 mm frame.
        var focal = 0.72
        /// How far the paper sags at the middle of its width, as a share of
        /// the page's height.
        var sag = 0.0
        /// How much darker the right edge is than the left, 0 to 1.
        var falloff = 0.0
        /// How dark a soft shadow in the lower left is, 0 to 1.
        var shadow = 0.0
        /// Passes of a three pixel blur: each is about 0.8 of a pixel.
        var blur = 0
        /// Sensor noise, in gray levels.
        var noise = 0.0
        /// What the photo's white paper, black ink and the desk come out as.
        var paper = 215.0, ink = 45.0, desk = 80.0
        /// Saved as a JPEG at this quality and opened again, as a phone does.
        var jpeg: Double?
        var seed: UInt64 = 98
    }

    /// One page of a PDF drawn to gray at `ppi`.
    static func page(of pdf: URL, number: Int = 1, ppi: Double = 300) -> GrayImage? {
        guard let document = CGPDFDocument(pdf as CFURL), let page = document.page(at: number) else { return nil }
        let box = page.getBoxRect(.mediaBox)
        let width = Int((Double(box.width) * ppi / 72).rounded()), height = Int((Double(box.height) * ppi / 72).rounded())
        var gray = [UInt8](repeating: 255, count: width * height)
        let drawn = gray.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.scaleBy(x: CGFloat(ppi / 72), y: CGFloat(ppi / 72))
            context.translateBy(x: -box.minX, y: -box.minY)
            context.drawPDFPage(page)
            return true
        }
        return drawn ? GrayImage(width: width, height: height, pixels: gray) : nil
    }

    /// The page as a phone would have caught it.
    @_optimize(speed) static func photograph(_ page: GrayImage, _ shot: Shot) -> GrayImage {
        let w = shot.width, h = shot.height
        let pw = Double(page.width), ph = Double(page.height)
        // A real camera, so the page is squeezed the way a lens squeezes
        // one and no other way: the page is a rectangle in space, turned,
        // and every pixel is the ray through it. `m` takes a ray to where
        // it meets the paper.
        let f = shot.focal * Double(max(w, h))
        let distance = f * pw / (shot.fill * Double(w))
        let rad = Double.pi / 180
        let (sp, cp) = (sin(shot.pitch * rad), cos(shot.pitch * rad))
        let (sy, cy) = (sin(shot.yaw * rad), cos(shot.yaw * rad))
        let (sr, cr) = (sin(shot.roll * rad), cos(shot.roll * rad))
        // The page's own right and down, turned by yaw, then pitch, then roll.
        func turned(_ v: (Double, Double, Double)) -> (Double, Double, Double) {
            let a = (v.0 * cy + v.2 * sy, v.1, -v.0 * sy + v.2 * cy)
            let b = (a.0, a.1 * cp + a.2 * sp, -a.1 * sp + a.2 * cp)
            return (b.0 * cr - b.1 * sr, b.0 * sr + b.1 * cr, b.2)
        }
        let right = turned((1, 0, 0)), down = turned((0, -1, 0))
        // Pitch leans the TOP away, and the page's down is the frame's down.
        let ex = right, ey = (-down.0, -down.1, -down.2)
        let m = inverse([ex.0, ey.0, 0, ex.1, ey.1, 0, ex.2, ey.2, distance])
        var random = shot.seed
        func next() -> Double {
            random = random &* 6364136223846793005 &+ 1442695040888963407
            return Double(random >> 11) / Double(1 << 53)
        }
        var out = [Float](repeating: 0, count: w * h)
        page.pixels.withUnsafeBufferPointer { source in
            for y in 0..<h {
                for x in 0..<w {
                    let fx = Double(x), fy = Double(y)
                    let rx = (fx - Double(w) / 2) / f, ry = (fy - Double(h) / 2) / f
                    let d = m[6] * rx + m[7] * ry + m[8]
                    let u = (m[0] * rx + m[1] * ry + m[2]) / d + pw / 2
                    var v = (m[3] * rx + m[4] * ry + m[5]) / d + ph / 2
                    // A sagging page: the middle of each line hangs lower.
                    if shot.sag != 0, u > 0, u < pw {
                        let t = u / pw
                        v -= shot.sag * ph * 4 * t * (1 - t)
                    }
                    var value = shot.desk
                    if u >= 0, v >= 0, u < pw - 1, v < ph - 1 {
                        let ix = Int(u), iy = Int(v)
                        let ax = u - Double(ix), ay = v - Double(iy)
                        let at = iy * page.width + ix
                        let top = Double(source[at]) + (Double(source[at + 1]) - Double(source[at])) * ax
                        let bottom = Double(source[at + page.width]) + (Double(source[at + page.width + 1]) - Double(source[at + page.width])) * ax
                        value = shot.ink + (shot.paper - shot.ink) * (top + (bottom - top) * ay) / 255
                    }
                    var light = 1 - shot.falloff * fx / Double(w)
                    if shot.shadow > 0 {
                        let dx = (fx - 0.25 * Double(w)) / (0.3 * Double(w)), dy = (fy - 0.75 * Double(h)) / (0.3 * Double(h))
                        let r = dx * dx + dy * dy
                        if r < 4 { light *= 1 - shot.shadow / (1 + r * r) }
                    }
                    out[y * w + x] = Float(value * light)
                }
            }
        }
        for _ in 0..<shot.blur { out = blurred(out, w, h) }
        var pixels = [UInt8](repeating: 0, count: w * h)
        for i in 0..<(w * h) {
            var value = Double(out[i])
            if shot.noise > 0 {
                // Four uniforms summed: near enough a bell, 0.577 wide.
                value += (next() + next() + next() + next() - 2) / 0.577 * shot.noise
            }
            pixels[i] = UInt8(max(0, min(255, value.rounded())))
        }
        let photo = GrayImage(width: w, height: h, pixels: pixels)
        guard let quality = shot.jpeg, let data = encoded(photo, type: .jpeg, quality: quality) else { return photo }
        return gray(from: data) ?? photo
    }

    /// One pass of a 3 by 3 box.
    @_optimize(speed) private static func blurred(_ source: [Float], _ w: Int, _ h: Int) -> [Float] {
        var across = source
        for y in 0..<h {
            for x in 1..<(w - 1) {
                let i = y * w + x
                across[i] = (source[i - 1] + source[i] + source[i + 1]) / 3
            }
        }
        var out = across
        for y in 1..<(h - 1) {
            for x in 0..<w {
                let i = y * w + x
                out[i] = (across[i - w] + across[i] + across[i + w]) / 3
            }
        }
        return out
    }

    /// A 3 by 3 matrix turned inside out, row by row.
    static func inverse(_ m: [Double]) -> [Double] {
        let a = m[4] * m[8] - m[5] * m[7], b = m[5] * m[6] - m[3] * m[8], c = m[3] * m[7] - m[4] * m[6]
        let det = m[0] * a + m[1] * b + m[2] * c
        return [a / det, (m[2] * m[7] - m[1] * m[8]) / det, (m[1] * m[5] - m[2] * m[4]) / det,
                b / det, (m[0] * m[8] - m[2] * m[6]) / det, (m[2] * m[3] - m[0] * m[5]) / det,
                c / det, (m[1] * m[6] - m[0] * m[7]) / det, (m[0] * m[4] - m[1] * m[3]) / det]
    }

    // MARK: - Files

    static func encoded(_ image: GrayImage, type: UTType, quality: Double = 0.9) -> Data? {
        guard let provider = CGDataProvider(data: Data(image.pixels) as CFData),
              let cg = CGImage(width: image.width, height: image.height, bitsPerComponent: 8, bitsPerPixel: 8,
                               bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(),
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider,
                               decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, cg, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    static func gray(from data: Data) -> GrayImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        var pixels = [UInt8](repeating: 255, count: cg.width * cg.height)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: cg.width, height: cg.height, bitsPerComponent: 8,
                                          bytesPerRow: cg.width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .none
            context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            return true
        }
        return drawn ? GrayImage(width: cg.width, height: cg.height, pixels: pixels) : nil
    }
}
