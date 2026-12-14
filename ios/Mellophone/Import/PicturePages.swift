import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Pictures brought in as a chart (#98): a photo of the page, a screenshot, a
/// scan saved as an image.
///
/// A picture becomes a PDF page, and several become pages in the order they
/// were picked. That is the whole trick: the library keeps PDFs, the reader
/// reads a PDF that is a picture of the page (#49), the card view cuts its
/// lines out of a PDF page and the lyre cards print one, so none of them
/// learns that this chart started as a photo.
///
/// The page stored is the FLATTENED one (`PhotoFlattener`), not the photo. A
/// line cut from a tilted photo is a slanted strip with half of the next line
/// in it, and a box drawn where the reader found a note would sit beside the
/// note; the flattened page is level, so both are right with no arithmetic to
/// carry a place back into the photo.
enum PicturePages {

    /// The longest side a picture is read at. A 48 megapixel photo holds no
    /// more of the music than the same photo at 12, and the flattening takes
    /// four times as long on it.
    static let longestSide = 4032
    /// How big a staff space is drawn, in points, on the page a picture
    /// becomes. An engraved part's is about 5; the reader works in staff
    /// spaces, so this only sets the size the page says it is.
    static let spacePoints = 5.0

    /// A picture file's pixels as gray, turned the way the camera held it.
    ///
    /// ImageIO's thumbnail call is the one that applies the photo's
    /// orientation tag and makes it smaller in one pass. Plain decoding
    /// leaves a portrait photo lying on its side, every staff line upright.
    static func gray(from data: Data) -> GrayImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: longestSide]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let width = image.width, height = image.height
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 255, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            // White first: a screenshot with a clear background is ink on
            // paper, not ink on black.
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? GrayImage(width: width, height: height, pixels: pixels) : nil
    }

    /// The lens a photo says it was taken through: its focal length over the
    /// long side of the frame, from the 35 mm equivalent a phone writes into
    /// every photo. A screenshot or a scan says nothing, and the flattener
    /// then assumes a phone's main camera. It matters only for how wide a
    /// tilted page is drawn: the 0.5x lens squeezes a page twice as hard as
    /// the main one at the same angle.
    static func focal(of data: Data) -> Double? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let millimetres = (exif[kCGImagePropertyExifFocalLenIn35mmFilm] as? NSNumber)?.doubleValue,
              millimetres >= 10, millimetres <= 300 else { return nil }
        return millimetres / 36
    }

    /// Pictures in, one PDF out, each picture flattened on the way.
    ///
    /// Throws `cannotOpenFile` when none of them is a picture ImageIO can
    /// open. A picture with no music in it still becomes a page: the reader
    /// is the one that says "no staff", in the sentence for that.
    static func chart(from pictures: [Data]) throws -> Data {
        var pages: [PhotoFlattener.Flattened] = []
        for (index, data) in pictures.enumerated() {
            guard let gray = gray(from: data) else {
                Log.score.error("[PHOTO] picture \(index + 1, privacy: .public) of \(pictures.count, privacy: .public) would not open, \(data.count, privacy: .public) bytes")
                continue
            }
            let started = Date()
            let flat = PhotoFlattener.flatten(gray, focal: focal(of: data))
            let flattened = Date()
            let settled = PhotoLevels.settle(flat)
            Log.score.info("[PHOTO] picture \(index + 1, privacy: .public) of \(pictures.count, privacy: .public): \(gray.width, privacy: .public) x \(gray.height, privacy: .public), \(flat.staves, privacy: .public) staves, \(flat.changed ? "flattened" : "kept", privacy: .public) in \(flattened.timeIntervalSince(started), format: .fixed(precision: 2), privacy: .public) s, ink level \(settled.cut, privacy: .public) settled in \(Date().timeIntervalSince(flattened), format: .fixed(precision: 2), privacy: .public) s")
            pages.append(settled.page)
        }
        guard !pages.isEmpty, let pdf = pdf(pages) else {
            Log.score.error("[PHOTO] no page made from \(pictures.count, privacy: .public) picture(s)")
            throw ImportError.cannotOpenFile
        }
        return pdf
    }

    /// One image-only page per picture, sized so a staff space is
    /// `spacePoints`. The reader draws a picture page back at the image's own
    /// pixels (`RasterPageReader.largestImageWidth`), so nothing is resampled
    /// on the way in or out.
    static func pdf(_ pages: [PhotoFlattener.Flattened]) -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { return nil }
        for page in pages {
            guard let image = image(page) else { continue }
            // A whole number of points wide: the reader takes its pixels to
            // a point from the width alone, and a whole number is the same
            // number on the website, which writes this page itself. With no
            // staff followed, a letter page's width, whatever is on it.
            let width = page.space.map { max(1, (Double(page.image.width) * spacePoints / $0).rounded()) } ?? 612
            var box = CGRect(x: 0, y: 0, width: width, height: Double(page.image.height) * width / Double(page.image.width))
            context.beginPage(mediaBox: &box)
            context.interpolationQuality = .none
            context.draw(image, in: box)
            context.endPage()
        }
        context.closePDF()
        return data.length > 0 ? data as Data : nil
    }

    /// The page's pixels exactly, which CoreGraphics writes into the PDF
    /// without loss. Not a JPEG: the ink level was settled on these pixels,
    /// a JPEG's ringing moves the ones at the edge of every stroke, and the
    /// website has to read the same page from the same pixels. The paper
    /// was made plain white by the flattener, so a page is a few hundred KB.
    private static func image(_ page: PhotoFlattener.Flattened) -> CGImage? {
        let gray = page.image
        guard let provider = CGDataProvider(data: Data(gray.pixels) as CFData) else { return nil }
        return CGImage(width: gray.width, height: gray.height, bitsPerComponent: 8, bitsPerPixel: 8,
                       bytesPerRow: gray.width, space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
