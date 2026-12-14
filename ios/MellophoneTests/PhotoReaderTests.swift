import CoreGraphics
import UniformTypeIdentifiers
import XCTest
@testable import Mellophone

/// A picture of the page, added as a chart (#98): an image file or a photo
/// from the phone's library, flattened if it needs it, kept as a one page PDF
/// and read by the picture reader (#49).
///
/// What is real here, said once:
/// - Every photo is SIMULATED (`PhotoSimulator`): one of our own charts drawn
///   at 300 ppi and then seen through a pinhole camera held at an angle, with
///   the paper sagging, the light falling off, a shadow, blur, sensor noise
///   and a JPEG. No photo from a real phone has been through this yet. The
///   simulator's camera is a real lens (a page squeezed the way no lens
///   squeezes one read worse than this and proved nothing), but its paper is
///   flatter and its light kinder than a band room's.
/// - The vector read of the same chart is the answer, so a test compares two
///   real reads and no expected note is typed in by hand.
/// - Each test goes the way the app goes: the picture's bytes to
///   `PicturePages.chart`, the PDF to a file, the file to `ScoreImporter`.
/// - A negative control shows the comparison can fail: the same photo, not
///   flattened, does not read as the chart.
///
/// What the wider measurement found, six charts by thirteen kinds of photo,
/// is in `ios/README.md`. These are the cases that hold, pinned.
final class PhotoReaderTests: XCTestCase {

    // MARK: - Photos

    /// A good photo: square on, sharp, a little noise, a JPEG.
    func testASharpPhotoOfTheSampleChartReadsAsItsVectorsDo() throws {
        var shot = PhotoSimulator.Shot()
        shot.noise = 1.5
        shot.jpeg = 0.9
        let vector = try ScoreImporter.readOrThrow(url: sampleChart())
        let photo = try chart(photographing: sampleChart(), shot)
        XCTAssertEqual(notes(photo), notes(vector))
        XCTAssertEqual(photo.keySignature, vector.keySignature)
        XCTAssertEqual(photo.timeSignature.beats, vector.timeSignature.beats)
        XCTAssertEqual(photo.suspectMeasures, [])
    }

    /// The phone at the foot of a page on a desk, looking up it at twenty
    /// degrees: the far staves are drawn smaller and closer together, and
    /// the page comes out 12% too wide unless the lens is allowed for.
    func testAPhotoTakenUpThePageReadsAsItsVectorsDo() throws {
        var shot = PhotoSimulator.Shot()
        shot.pitch = 20
        let vector = try ScoreImporter.readOrThrow(url: sampleChart())
        let photo = try chart(photographing: sampleChart(), shot)
        XCTAssertEqual(notes(photo), notes(vector))
        XCTAssertEqual(photo.suspectMeasures, [])
    }

    /// Everything at once, mildly: held at an angle both ways and turned,
    /// the paper sagging, a shadow, a pixel of blur, noise, a JPEG.
    func testAHandHeldPhotoReadsAsItsVectorsDo() throws {
        let vector = try ScoreImporter.readOrThrow(url: sampleChart())
        let photo = try chart(photographing: sampleChart(), handHeld())
        XCTAssertEqual(notes(photo), notes(vector))
        XCTAssertEqual(photo.suspectMeasures, [])
    }

    /// Repeats and endings survive it: a repeat barline is two lines a
    /// third of a space apart, and an ending's bracket is a thin rule.
    func testRepeatsAndEndingsAreReadFromAPhoto() throws {
        let vector = try ScoreImporter.readOrThrow(url: fixture("repeats", "pdf"))
        let photo = try chart(photographing: fixture("repeats", "pdf"), handHeld())
        XCTAssertEqual(notes(photo), notes(vector))
        XCTAssertEqual(photo.repeats, vector.repeats)
        XCTAssertEqual(photo.playOrder, vector.playOrder)
    }

    /// A part of two lines, the first indented for the instrument's name:
    /// only ONE staff runs the full width, so which way the margins lean has
    /// to be worked out from a staff that does not reach one of them.
    func testATiltedPhotoWithOneFullStaffReadsAsItsVectorsDo() throws {
        var shot = PhotoSimulator.Shot()
        shot.pitch = 20
        let vector = try ScoreImporter.readOrThrow(url: fixture("jumps-ds", "pdf"))
        let photo = try chart(photographing: fixture("jumps-ds", "pdf"), shot)
        XCTAssertEqual(notes(photo), notes(vector))
    }

    /// Hand claps (#53) in a photo: an x notehead is four thin arms, and
    /// sharpening a photo that was sharp already notched the staff line
    /// under each one until every clap read as a half note.
    func testHandClapsAreReadFromAPhoto() throws {
        var shot = PhotoSimulator.Shot()
        shot.falloff = 0.3
        shot.shadow = 0.25
        shot.noise = 2.5
        shot.jpeg = 0.8
        let vector = try ScoreImporter.readOrThrow(url: fixture("hand-claps", "pdf"))
        let photo = try chart(photographing: fixture("hand-claps", "pdf"), shot)
        XCTAssertEqual(HandClapTests.bars(photo), HandClapTests.bars(vector))
        XCTAssertEqual(photo.events.filter(\.isClap).count, 17)
    }

    /// The negative control. The same photo, put on a page without being
    /// flattened, is not read as the chart: a staff line turned two and a
    /// half degrees is not one run of ink along a row, which is all the
    /// reader knows a staff line to be.
    func testTheSamePhotoNotFlattenedDoesNotRead() throws {
        var shot = PhotoSimulator.Shot()
        shot.roll = 2.5
        let page = try XCTUnwrap(PhotoSimulator.page(of: sampleChart()))
        let photo = PhotoSimulator.photograph(page, shot)
        let asItCame = PhotoFlattener.Flattened(image: photo, space: nil, staves: 0, changed: false)
        let url = try kept(try XCTUnwrap(PicturePages.pdf([asItCame])))
        let vector = try ScoreImporter.readOrThrow(url: sampleChart())
        let unflattened = try? ScoreImporter.readOrThrow(url: url)
        XCTAssertNotEqual(unflattened.map(notes) ?? [:], notes(vector), "a turned photo read as it came")

        let flattened = try chart(from: [try XCTUnwrap(PhotoSimulator.encoded(photo, type: .png))])
        XCTAssertEqual(notes(flattened), notes(vector), "and the same photo, flattened, does")
    }

    // MARK: - Pictures that are not photos

    /// A screenshot or an exported page is white paper and level lines
    /// already. It is kept pixel for pixel, and reads as the chart.
    func testACleanPictureIsKeptAsItCame() throws {
        let page = try XCTUnwrap(PhotoSimulator.page(of: sampleChart()))
        let flat = PhotoFlattener.flatten(page)
        XCTAssertFalse(flat.changed)
        XCTAssertEqual(flat.image.pixels, page.pixels)
        XCTAssertEqual(flat.staves, 3)

        let vector = try ScoreImporter.readOrThrow(url: sampleChart())
        let picture = try chart(from: [try XCTUnwrap(PhotoSimulator.encoded(page, type: .png))])
        XCTAssertEqual(notes(picture), notes(vector))
        XCTAssertEqual(picture.suspectMeasures, [])
    }

    /// A small picture, the size a screenshot or a picture out of a message
    /// is: half the pixels each way of a scan. It is drawn bigger before it
    /// is read, through sixteen neighbours, and reads as the chart. This is
    /// one of the two pictures the website's port is held to.
    func testASmallCleanPictureIsDrawnBiggerAndReads() throws {
        let data = try Data(contentsOf: fixture("photo-small-band-room-march", "png"))
        let small = try XCTUnwrap(PicturePages.gray(from: data))
        XCTAssertEqual(small.width, 1275, "150 pixels an inch")
        let flat = PhotoFlattener.flatten(small)
        XCTAssertTrue(flat.changed)
        XCTAssertEqual(flat.space, PhotoFlattener.pageSpace)
        XCTAssertEqual(flat.image.width % Int(PhotoFlattener.pageSpace), 0, "a whole number of points wide")
        XCTAssertEqual(flat.image.height % Int(PhotoFlattener.pageSpace), 0)

        let vector = try ScoreImporter.readOrThrow(url: sampleChart())
        let picture = try chart(from: [data])
        XCTAssertEqual(notes(picture), notes(vector))
        XCTAssertEqual(picture.suspectMeasures, [])
    }

    /// The photo kept in the repo, which `scripts/check-score.js` puts
    /// through the website's flattener and expects this one's pixels from.
    func testThePhotoTheWebsiteIsHeldToReadsAsItsVectorsDo() throws {
        let vector = try ScoreImporter.readOrThrow(url: sampleChart())
        let photo = try chart(from: [try Data(contentsOf: fixture("photo-band-room-march", "png"))])
        XCTAssertEqual(notes(photo), notes(vector))
        XCTAssertEqual(photo.suspectMeasures, [])
    }

    /// A picture with nothing in it at all, every pixel one gray: nothing to
    /// measure a level from. It must come back as it came, not stop the app.
    func testAPictureOfOneGrayIsKeptAndDoesNotStopTheApp() {
        for value in [UInt8(0), 128, 255] {
            let blank = GrayImage(width: 400, height: 300, pixels: [UInt8](repeating: value, count: 400 * 300))
            let flat = PhotoFlattener.flatten(blank)
            XCTAssertEqual(flat.staves, 0)
            XCTAssertNil(flat.space)
        }
        // And the level table itself, handed a range of nothing.
        XCTAssertEqual(PhotoFlattener.levels(black: 100, white: 100, ink: 100).count, 256)
        XCTAssertEqual(PhotoFlattener.levels(black: 100, white: 99, ink: 100.6).count, 256)
    }

    /// Two pictures are two pages of one chart, in the order given.
    func testSeveralPicturesAreThePagesOfOneChart() throws {
        let first = try XCTUnwrap(PhotoSimulator.page(of: fixture("repeats", "pdf")))
        let second = try XCTUnwrap(PhotoSimulator.page(of: fixture("jumps-ds", "pdf")))
        let pdf = try PicturePages.chart(from: [first, second].map { try XCTUnwrap(PhotoSimulator.encoded($0, type: .png)) })
        let document = try XCTUnwrap(CGPDFDocument(CGDataProvider(data: pdf as CFData)!))
        XCTAssertEqual(document.numberOfPages, 2)
        let score = try ScoreImporter.readOrThrow(url: try kept(pdf))
        XCTAssertEqual(Set(score.systems.map(\.page)), [0, 1])
        // Every note of both, counted from their vectors and not typed in.
        let notes = try ["repeats", "jumps-ds"].map { try ScoreImporter.readOrThrow(url: fixture($0, "pdf")).events.filter { !$0.isRest }.count }
        XCTAssertEqual(score.events.filter { !$0.isRest }.count, notes[0] + notes[1])
    }

    /// A picture with no music in it still becomes a page, and the reader
    /// says there is no staff, which is the sentence that tells a student to
    /// take the photo again.
    func testAPictureWithNoMusicIsRefusedByTheReader() throws {
        var pixels = [UInt8](repeating: 0, count: 1200 * 900)
        for y in 0..<900 { for x in 0..<1200 { pixels[y * 1200 + x] = UInt8(120 + (x + y) % 60) } }
        let data = try XCTUnwrap(PhotoSimulator.encoded(GrayImage(width: 1200, height: 900, pixels: pixels), type: .jpeg))
        let url = try kept(try PicturePages.chart(from: [data]))
        XCTAssertThrowsError(try ScoreImporter.readOrThrow(url: url)) { error in
            XCTAssertTrue([ImportError.noStaffFound, .noReadableNotation].contains(error as? ImportError), "\(error)")
        }
    }

    func testBytesThatAreNotAPictureAreRefused() {
        XCTAssertThrowsError(try PicturePages.chart(from: [Data("not a picture".utf8)])) { error in
            XCTAssertEqual(error as? ImportError, .cannotOpenFile)
        }
        XCTAssertThrowsError(try PicturePages.chart(from: []))
    }

    // MARK: - The ink level

    /// Bar by bar, a reading scores for every bar it reads the way most do.
    func testTheReadingThatAgreesMostIsKept() {
        let right = [1: "C5:1000 ", 2: "D5:1000 ", 3: "E5:2000 "]
        var oneOff = right
        oneOff[2] = "D5:4000 "
        var otherOff = right
        otherOff[3] = ""
        let agreed = PhotoLevels.agreement([oneOff, right, right, otherOff, [:]])
        XCTAssertEqual(agreed, [2, 3, 3, 2, 0])
        XCTAssertEqual(PhotoLevels.pick(agreed), 2, "of two that agree as often, the middle one")
        XCTAssertEqual(PhotoLevels.pick([5, 5, 4, 5, 5]), 1, "then the nearest the middle, the darker first")
        XCTAssertEqual(PhotoLevels.pick([0, 0, 0, 0, 0]), 2, "and with nothing to go on, the flattener's own level")
        // Five readings that all differ agree on nothing.
        XCTAssertEqual(PhotoLevels.agreement([[1: "a"], [1: "b"], [1: "c"]]), [0, 0, 0])
    }

    /// Moving the level moves what is ink and nothing else: a pixel is
    /// under the reader's level afterwards exactly when it was under the cut.
    func testRecuttingMovesTheInkLevelExactly() {
        let page = GrayImage(width: 256, height: 1, pixels: (0..<256).map { UInt8($0) })
        for cut in PhotoLevels.cuts {
            let recut = PhotoFlattener.recut(page, at: cut)
            for v in 0..<256 {
                XCTAssertEqual(Int(recut.pixels[v]) < PhotoFlattener.inkLevel, v < cut, "value \(v) at cut \(cut)")
            }
        }
        XCTAssertEqual(PhotoFlattener.recut(page, at: PhotoFlattener.inkLevel).pixels, page.pixels)
    }

    // MARK: - The library

    func testAChartMadeFromPicturesIsKeptUnderItsName() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("photo-library-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let library = ChartLibrary(directory: folder)
        let page = try XCTUnwrap(PhotoSimulator.page(of: fixture("repeats", "pdf")))
        let pdf = try PicturePages.chart(from: [try XCTUnwrap(PhotoSimulator.encoded(page, type: .png))])

        XCTAssertEqual(library.unusedName("My part"), "My part")
        let chart = try library.add(pdf: pdf, named: "My part")
        XCTAssertEqual(chart.title, "My part")
        XCTAssertEqual(library.charts.map(\.title), ["My part"])
        // A second photographed part does not replace the first.
        XCTAssertEqual(library.unusedName("My part"), "My part 2")
        XCTAssertEqual(library.unusedName("my PART"), "my PART 2")
        try library.add(pdf: pdf, named: library.unusedName("My part"))
        XCTAssertEqual(library.unusedName("My part"), "My part 3")
        // Asked for a name that is taken, it does not write over the chart
        // that has it: a photo called "Fight Song" must not replace the
        // director's PDF of that name.
        let third = try library.add(pdf: pdf, named: "My part")
        XCTAssertEqual(third.title, "My part 3")
        XCTAssertEqual(library.charts.map(\.title), ["My part", "My part 2", "My part 3"])
        XCTAssertEqual(try ScoreImporter.readOrThrow(url: chart.url).events.count, 16)
    }

    /// Hostile names, the kind a student types.
    func testAChartNameIsMadeSafeForAFile() {
        XCTAssertEqual(ChartLibrary.fileName("Show 1/2: Opener"), "Show 1 2  Opener")
        XCTAssertEqual(ChartLibrary.fileName("  \n "), "Chart")
        XCTAssertEqual(ChartLibrary.fileName("..."), "Chart")
        XCTAssertEqual(ChartLibrary.fileName("🎺 Fanfare"), "🎺 Fanfare")
        XCTAssertEqual(ChartLibrary.fileName(String(repeating: "a", count: 200)).count, 80)
        XCTAssertFalse(ChartLibrary.fileName("..\\..\\secret").contains("\\"))
    }

    func testWhichPickedFilesArePictures() {
        for name in ["page.jpg", "page.JPEG", "IMG_0042.HEIC", "scan.png", "scan.tiff"] {
            XCTAssertTrue(ChartLibrary.isPicture(URL(fileURLWithPath: "/tmp/\(name)")), name)
        }
        for name in ["part.pdf", "part.PDF", "part.musicxml", "part"] {
            XCTAssertFalse(ChartLibrary.isPicture(URL(fileURLWithPath: "/tmp/\(name)")), name)
        }
    }

    // MARK: - Helpers

    private func handHeld() -> PhotoSimulator.Shot {
        var shot = PhotoSimulator.Shot()
        shot.pitch = 12
        shot.yaw = -6
        shot.roll = 1.5
        shot.fill = 0.88
        shot.sag = 0.004
        shot.falloff = 0.3
        shot.shadow = 0.25
        shot.blur = 1
        shot.noise = 2.5
        shot.jpeg = 0.8
        return shot
    }

    /// A chart photographed, and read the way the app reads it.
    private func chart(photographing url: URL, _ shot: PhotoSimulator.Shot) throws -> Score {
        let page = try XCTUnwrap(PhotoSimulator.page(of: url))
        let photo = PhotoSimulator.photograph(page, shot)
        return try chart(from: [try XCTUnwrap(PhotoSimulator.encoded(photo, type: .png))])
    }

    private func chart(from pictures: [Data]) throws -> Score {
        try ScoreImporter.readOrThrow(url: try kept(try PicturePages.chart(from: pictures)))
    }

    private func kept(_ pdf: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("photo-\(UUID().uuidString).pdf")
        try pdf.write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func fixture(_ name: String, _ ext: String) throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: ext), "\(name).\(ext) is not in the test bundle")
    }

    private func sampleChart() throws -> URL {
        try XCTUnwrap(SampleChart.url, "the sample chart is not in the app bundle")
    }

    private func notes(_ score: Score) -> [Int: [String]] {
        var bars: [Int: [String]] = [:]
        for event in score.events {
            let beats = (event.durationBeats * 1000).rounded() / 1000
            bars[event.measure, default: []].append(event.isRest ? "rest \(beats)" : "\(event.isClap ? "clap" : event.writtenName) \(beats)")
        }
        return bars
    }
}
