import CoreGraphics
import Foundation
import ImageIO
import OMRHomrIOS
import UniformTypeIdentifiers

/// A photo of the page, read by homr on the phone (#100).
///
/// This app's own reader was built on our own engraving and read none of ten
/// real pictures of sheet music. homr (https://github.com/liebharc/homr) was
/// trained on camera pictures and read our test photo bar for bar. The engine
/// here is `OMRHomrIOS`, a Swift port of homr vendored in
/// `ios/Vendor/omr-homr-ios` (AGPL-3.0-or-later), run through ONNX Runtime
/// with homr's own models, which ride in the app bundle as `models/`.
/// Nothing is downloaded and nothing leaves the phone.
///
/// What comes out is the shape the website keeps for a photo
/// (`ChartReading`): the picture itself as the page, and beside it what the
/// engine said, as MusicXML with a box per staff and an x per note.
/// `MusicXMLScore` turns that into the chart on both products.
///
/// This file is the only one that touches the engine. `HomrMusicXML` and
/// `MusicXMLScore` know nothing of it, so they are tested with no models.
/// It is in `Engine/` and not `Import/` for that reason: everything in
/// `Import/` builds on a Mac with nothing but Foundation and CoreGraphics
/// (`scripts/score-golden/make-golden.sh` compiles the whole folder), and
/// this file needs the engine's package.
enum PhotoReader {

    /// What is written beside the chart, so a reading can be told from one
    /// made by a later engine.
    static let engine = "omr-homr-ios 0586a35 (homr 7d97c3c), models 617"
    /// The longest side a picture is read and kept at, the website's number.
    /// The engine makes every page 1920 wide before it looks, so more pixels
    /// than this are only a bigger file.
    static let longestSide = 2400
    /// The width of the page a picture becomes, in points.
    static let pagePoints = 612.0
    /// How much of the progress bar is the engine waking up. On the CPU that
    /// is a second; under CoreML a first read compiles the encoder, which is
    /// most of the wait, and keeps it (`cache`).
    private static var loadShare: Double { processor == .coreML ? 0.35 : 0.05 }

    /// Whether the models are in this build. A build made without them
    /// (`scripts/fetch-photo-models.sh` not run) reads a photo with the app's
    /// own reader instead, and says so in the log.
    static var isAvailable: Bool {
        guard let directory = try? PageModels.resolveDirectory(nil, bundle: .main) else { return false }
        return (try? PageModels.files(in: directory)) != nil
    }

    /// Where CoreML keeps the encoder once it is compiled, so only the first
    /// photo after an install waits for that. Caches and not Application
    /// Support: iOS may clear it, and the cost of that is one slow read.
    private static var cache: URL? {
        guard let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let directory = base.appendingPathComponent("photo-reader", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Which processor runs the models.
    enum Processor: String {
        /// CoreML for the two big models, the phone's neural hardware.
        case coreML
        /// ONNX Runtime's own arithmetic on the CPU. Slower, and exact.
        case cpu
    }

    /// The CPU, everywhere, because it is the faster one on a real phone.
    ///
    /// Measured on an iPhone 16 Pro (2026-12-14, the test photo, an optimized
    /// build): the CPU started in 0.2 s and read the page in 6.9; CoreML took
    /// 10.1 s to start and 12.8 to read. Both read all sixteen bars right.
    /// In the simulator on an Intel Mac CoreML reads the same photo WRONG, 69
    /// notes where there are 56, with Espresso logging "compiled without
    /// MPSGraph engine", so the tests could not run it anyway. A debug build
    /// can be told, `-photoEngine coreML`, which is how the two were
    /// compared; change the default only with a phone's numbers in
    /// ios/README.md.
    static var processor: Processor {
        #if DEBUG
        if let asked = UserDefaults.standard.string(forKey: "photoEngine"), let processor = Processor(rawValue: asked) {
            return processor
        }
        #endif
        return .cpu
    }

    /// The engine with its three models open. CoreML is the package's own
    /// loader, which falls back to the CPU model by model; the CPU session is
    /// put together here from the same parts, because that loader has no way
    /// to be told not to try CoreML.
    private static func makeSession(progress: @escaping @Sendable (Double) -> Void) throws -> PageInferenceSession {
        let processor = processor
        Log.score.info("[OMR] starting the reader on \(processor.rawValue, privacy: .public)")
        note("[OMR] starting the reader on \(processor.rawValue)")
        switch processor {
        case .coreML:
            return try PageInferenceSession.load(bundle: .main, encoderCacheDirectory: cache, progress: progress)
        case .cpu:
            let files = try PageModels.files(in: try PageModels.resolveDirectory(nil, bundle: .main))
            let vocabulary = try TokenizerLoader.loadVocabulary(bundle: nil)
            // Every core for the staff finder, which is most of the time.
            let segnet = try SegNetSession.openBackend(modelURL: files.segnet, provider: .cpu,
                                                       intraOpThreads: ProcessInfo.processInfo.activeProcessorCount)
            progress(0.3)
            let encoder = try ORTCSession(modelURL: files.encoder, provider: .cpu)
            progress(0.7)
            let decoder = try ORTCSession(modelURL: files.decoder, provider: .cpu)
            progress(1)
            let staff = try StaffInferenceSession(encoder: encoder, decoder: decoder, vocabulary: vocabulary)
            return PageInferenceSession(segnet: SegNetSession(backend: segnet), staffPool: [staff], maxStaffConcurrency: 1)
        }
    }

    /// Pictures in; the PDF that is kept as the chart and the reading kept
    /// beside it out. `progress` runs from 0 to 1 and is called off the main
    /// thread.
    ///
    /// Throws `cannotOpenFile` when no picture opens and `noStaffFound` when
    /// the engine finds no music in any of them, so a photo of the cat does
    /// not become a chart with nothing in it.
    static func chart(from pictures: [Data], progress: @escaping @Sendable (Double) -> Void) throws -> (pdf: Data, reading: ChartReading) {
        let opened = pictures.compactMap(picture(from:))
        guard !opened.isEmpty else {
            Log.score.error("[OMR] none of \(pictures.count, privacy: .public) picture(s) would open")
            throw ImportError.cannotOpenFile
        }

        let started = Date()
        let session: PageInferenceSession
        do {
            session = try makeSession { fraction in progress(fraction * loadShare) }
        } catch {
            Log.score.error("[OMR] the reader would not start: \(String(describing: error), privacy: .public)")
            note("[OMR] the reader would not start: \(error)")
            throw ImportError.noReadableNotation
        }
        let loaded = Date()
        Log.score.info("[OMR] reader ready in \(loaded.timeIntervalSince(started), format: .fixed(precision: 1), privacy: .public) s")
        note(String(format: "[OMR] reader ready in %.1f s", loaded.timeIntervalSince(started)))

        var pages: [PageReading] = []
        var kept: [Picture] = []
        var staves = 0
        for (index, picture) in opened.enumerated() {
            let pageStarted = Date()
            let share = (1 - loadShare) / Double(opened.count)
            let base = loadShare + share * Double(index)
            do {
                let result = try session.parsePage(rgbx: picture.rgbx, width: picture.width, height: picture.height,
                                                   bytesPerRow: picture.width * 4) { step in
                    progress(base + share * step.fraction)
                }
                var page = reading(of: result, picture: picture)
                let line = "[OMR] picture \(index + 1) of \(opened.count): \(picture.width) x \(picture.height), "
                    + "\(page.staves.count) staves, \(page.columns.count) notes and rests, "
                    + String(format: "%.1f s", Date().timeIntervalSince(pageStarted))
                Log.score.info("\(line, privacy: .public)")
                note(line)
                // The page that is kept is the photo made level (#106): the
                // engine's grid says how each staff lies, and the picture is
                // moved until each is straight. If that cannot be done the
                // photo is kept as it was taken, with its staves' tilts.
                let levelling = Date()
                if let level = levelled(picture, staves: page.staves) {
                    let done = "[OMR] picture \(index + 1) of \(opened.count): \(page.staves.count) staves made level in "
                        + String(format: "%.1f s", Date().timeIntervalSince(levelling))
                        + ", the steepest dropped \(PageLevel.steepest(page.staves, height: picture.height)) rows"
                    Log.score.info("\(done, privacy: .public)")
                    note(done)
                    page.staves = PageLevel.boxes(page.staves, width: picture.width, height: picture.height)
                    kept.append(level)
                } else {
                    let failed = "[OMR] picture \(index + 1) of \(opened.count) could not be made level, so it is kept as it was taken"
                    Log.score.error("\(failed, privacy: .public)")
                    note(failed)
                    kept.append(picture)
                }
                staves += page.staves.count
                pages.append(page)
            } catch {
                // One picture with no music in it does not lose the others:
                // page two of a part may be the back of page one.
                let line = "[OMR] picture \(index + 1) of \(opened.count) not read: \(error)"
                Log.score.error("\(line, privacy: .public)")
                note(line)
            }
        }
        progress(1)

        guard staves > 0 else { throw ImportError.noStaffFound }
        guard let pdf = pdf(of: kept) else {
            Log.score.error("[OMR] no page made from \(kept.count, privacy: .public) picture(s)")
            throw ImportError.cannotOpenFile
        }
        return (pdf, ChartReading(engine: engine, pages: pages))
    }

    /// A line in the file a debug build keeps (`FileLog`), which is how a read
    /// on a real phone is timed with no debugger attached. A release build
    /// keeps nothing.
    private static func note(_ line: String) {
        #if DEBUG
        FileLog.write(line)
        #endif
    }

    // MARK: - The engine's answer as a reading

    /// What the engine found on one picture, in the website's shape.
    ///
    /// A band part is one line of music, so it is the first voice that is
    /// written out, and the staves that carry it. The engine measures on its
    /// own copy of the page, cropped and made 1920 wide; `crop` is how its
    /// numbers get back to the picture.
    private static func reading(of result: PageParseResult, picture: Picture) -> PageReading {
        let width = Double(picture.width), height = Double(picture.height)
        let tokens = (result.voices.first ?? []).map { symbol in
            HomrToken(rhythm: symbol.rhythm, pitch: symbol.pitch, lift: symbol.lift, position: symbol.position,
                      x: symbol.imageCoordinates.map { min(1, max(0, $0.x / width)) })
        }
        let written = HomrMusicXML.write(tokens)

        let scaleX = Double(result.crop.width) / Double(max(1, result.pageWidth))
        let scaleY = Double(result.crop.height) / Double(max(1, result.pageHeight))
        let boxes: [PageReading.StaffBox] = result.layout.staffs.filter { $0.voice == 0 }.compactMap { staff in
            // The engine follows each staff across the page as a run of
            // points, five line heights at every x, in its own shrunken
            // copy of the page: `crop` says where that copy sits in ours.
            let points: [(x: Double, middle: Double, tall: Double)] = staff.geometry.grid.compactMap { point in
                guard let top = point.y.min(), let bottom = point.y.max(), bottom > top else { return nil }
                return (Double(result.crop.x) + point.x * scaleX, Double(result.crop.y) + (top + bottom) / 2 * scaleY, (bottom - top) * scaleY)
            }
            guard points.count >= 2, let left = points.map(\.x).min(), let right = points.map(\.x).max(), right > left else { return nil }
            // A straight line through the staff's middle, by least squares. A
            // photo is seldom level: the test photo's staves drop 80 pixels
            // across the page, twice their own height, and a level box put
            // the note's box most of a staff off the note at both ends.
            let count = Double(points.count)
            let meanX = points.map(\.x).reduce(0, +) / count, meanY = points.map(\.middle).reduce(0, +) / count
            let spread = points.map { ($0.x - meanX) * ($0.x - meanX) }.reduce(0, +)
            let slope = spread > 0 ? points.map { ($0.x - meanX) * ($0.middle - meanY) }.reduce(0, +) / spread : 0
            let centreX = (left + right) / 2, centreY = meanY + slope * (centreX - meanX)
            let tall = points.map(\.tall).reduce(0, +) / count
            guard tall > 0 else { return nil }
            return PageReading.StaffBox(cx: centreX / width, cy: centreY / height, w: (right - left) / width, h: tall / height,
                                        tilt: slope * (right - left) / height)
        }.sorted { $0.cy < $1.cy }

        return PageReading(musicXml: written.xml, staves: boxes, columns: written.columns,
                           width: pagePoints, height: (pagePoints * height / width).rounded())
    }

    // MARK: - The picture

    private struct Picture {
        var image: CGImage
        var width: Int
        var height: Int
        /// R, G, B and a spare byte for every pixel, top row first, which is
        /// what the engine takes.
        var rgbx: Data
    }

    /// A picture file turned the way the camera held it, no bigger than
    /// `longestSide`, on white: a screenshot with a clear background is ink
    /// on paper and not ink on black.
    private static func picture(from data: Data) -> Picture? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: longestSide]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let width = thumbnail.width, height = thumbnail.height
        guard width > 0, height > 0 else { return nil }
        var pixels = Data(count: width * height * 4)
        let image: CGImage? = pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(thumbnail, in: CGRect(x: 0, y: 0, width: width, height: height))
            return context.makeImage()
        }
        guard let image else { return nil }
        return Picture(image: image, width: width, height: height, rgbx: pixels)
    }

    /// The picture with every staff made level, or nil where no staff says
    /// how it lies or no image can be made of the result.
    private static func levelled(_ picture: Picture, staves: [PageReading.StaffBox]) -> Picture? {
        guard let pixels = PageLevel.pixels(picture.rgbx, width: picture.width, height: picture.height, staves: staves),
              let provider = CGDataProvider(data: pixels as CFData),
              let image = CGImage(width: picture.width, height: picture.height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: picture.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return Picture(image: image, width: picture.width, height: picture.height, rgbx: pixels)
    }

    /// One page per picture, the picture itself made level, `pagePoints`
    /// wide. It is the photo and not a cleaned drawing of it: the student
    /// sees the page they photographed, and the boxes are drawn where the
    /// engine found the notes on it. A JPEG, which CoreGraphics puts in the PDF as it is, or a page
    /// would be several megabytes.
    private static func pdf(of pictures: [Picture]) -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { return nil }
        for picture in pictures {
            let image = jpeg(picture.image) ?? picture.image
            var box = CGRect(x: 0, y: 0, width: pagePoints,
                             height: (pagePoints * Double(picture.height) / Double(picture.width)).rounded())
            context.beginPage(mediaBox: &box)
            context.draw(image, in: box)
            context.endPage()
        }
        context.closePDF()
        return data.length > 0 ? data as Data : nil
    }

    private static func jpeg(_ image: CGImage) -> CGImage? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination), let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
