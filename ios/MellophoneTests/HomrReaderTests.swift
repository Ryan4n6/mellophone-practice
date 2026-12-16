import XCTest
@testable import Mellophone

/// A photo read by homr on the phone (#100): the engine's symbols written as
/// MusicXML (`HomrMusicXML`), and the engine itself on a real picture
/// (`PhotoReader`).
///
/// The answer is known for one page, our sample chart, because the app reads
/// its PDF exactly. So a photo of that page has to come out as the same bars.
final class HomrReaderTests: XCTestCase {

    // MARK: - Symbols to a chart, no engine

    /// What the engine said about the test photo, recorded on a Mac
    /// (2026-12-14, models 617), written out and read back: every bar of the
    /// sample chart, note for note.
    func testTheRecordedSymbolsOfThePhotoAreTheSampleChart() throws {
        let url = try fixture("tokens-photo-band-room-march", "txt")
        let tokens = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map { line -> HomrToken in
            let fields = line.split(separator: " ").map(String.init)
            return HomrToken(rhythm: fields[0], pitch: fields[1], lift: fields[2], position: fields[5], x: nil)
        }
        let score = self.score(of: tokens)
        let sample = try XCTUnwrap(ScoreImporter.read(url: try sampleChart()))
        XCTAssertEqual(bars(of: score), bars(of: sample))
        XCTAssertEqual(score.keySignature, -1)
        XCTAssertEqual(score.timeSignature.beats, 4)
        XCTAssertEqual(score.timeSignature.unit, 4)
        XCTAssertTrue(score.suspectMeasures.isEmpty)
    }

    func testAChordIsOneBeatAndARestUnderItIsDropped() {
        let score = score(of: [
            .init(rhythm: "clef_G2"), .init(rhythm: "timeSignature/4"),
            note("4", "C5"), .init(rhythm: "chord"), note("4", "E5"), .init(rhythm: "chord"), .init(rhythm: "rest_4", position: "upper"),
            note("4", "D5"), note("2", "C5"), .init(rhythm: "barline"),
        ])
        // The top note of the chord is the first voice, as ScoreBuilder has a divisi.
        XCTAssertEqual(bars(of: score), [["E5 1.0", "D5 1.0", "C5 2.0"]])
        XCTAssertEqual(score.events.filter { $0.onsetBeats == 0 }.map(\.writtenName).sorted(), ["C5", "E5"])
        XCTAssertEqual(score.events.filter { !$0.isRest }.count, 4)
        XCTAssertEqual(score.timeSignature.beats, 4)
    }

    /// homr reads the bottom number of a time signature and not the top. The
    /// top is what most bars add up to, so a pickup does not set it.
    func testTheTopNumberComesFromTheBarsAndNotFromAPickup() {
        var tokens: [HomrToken] = [.init(rhythm: "clef_G2"), .init(rhythm: "keySignature_2"), .init(rhythm: "timeSignature/4"),
                                   note("4", "A4"), .init(rhythm: "barline")]
        for _ in 0..<3 { tokens += [note("2.", "D5"), .init(rhythm: "barline")] }
        let score = score(of: tokens)
        XCTAssertEqual(score.timeSignature.beats, 3)
        XCTAssertEqual(score.keySignature, 2)
        XCTAssertEqual(score.pageBars.count, 4)
    }

    func testSixEightIsCountedInEighths() {
        var tokens: [HomrToken] = [.init(rhythm: "clef_G2"), .init(rhythm: "timeSignature/8")]
        for _ in 0..<2 { tokens += [note("4.", "G4"), note("8", "A4"), note("8", "B4"), note("8", "C5"), .init(rhythm: "barline")] }
        let score = score(of: tokens)
        XCTAssertEqual(score.timeSignature.beats, 6)
        XCTAssertEqual(score.timeSignature.unit, 8)
    }

    func testRepeatsEndingsAndAMultiBarRest() {
        let score = score(of: [
            .init(rhythm: "clef_G2"), .init(rhythm: "timeSignature/4"),
            .init(rhythm: "repeatStart"), note("1", "C5"), .init(rhythm: "barline"),
            .init(rhythm: "voltaStart"), note("1", "D5"), .init(rhythm: "voltaStop"), .init(rhythm: "repeatEnd"),
            .init(rhythm: "voltaStart"), note("1", "E5"), .init(rhythm: "voltaStop"), .init(rhythm: "barline"),
            .init(rhythm: "rest_4m"), .init(rhythm: "barline"),
            note("1", "C5"), .init(rhythm: "bolddoublebarline"),
        ])
        XCTAssertEqual(score.repeats.starts, [1])
        XCTAssertEqual(score.repeats.ends, [2])
        XCTAssertEqual(score.repeats.endings[2], [1])
        XCTAssertEqual(score.repeats.endings[3], [2])
        XCTAssertEqual(score.pageBars.count, 8, "three bars, four of rest, one more")
    }

    func testGraceNotesDynamicsAndTheLeftHandAreLeftOut() {
        let score = score(of: [
            .init(rhythm: "clef_G2"), .init(rhythm: "clef_F4", position: "lower"), .init(rhythm: "timeSignature/4"),
            .init(rhythm: "dynamic_p", position: "upper"),
            .init(rhythm: "note_8G", pitch: "D5", lift: "_", position: "upper"),
            note("1", "C5"), .init(rhythm: "chord"), .init(rhythm: "note_1", pitch: "C3", lift: "_", position: "lower"),
            .init(rhythm: "barline"),
        ])
        XCTAssertEqual(score.events.filter { !$0.isRest }.map(\.writtenName), ["C5"])
        XCTAssertEqual(score.clef, .treble)
    }

    func testAnAccidentalAndATripletKeepTheirPitchAndLength() {
        let score = score(of: [
            .init(rhythm: "clef_F4"), .init(rhythm: "timeSignature/4"),
            .init(rhythm: "note_12", pitch: "B2", lift: "b", position: "upper"),
            .init(rhythm: "note_12", pitch: "F3", lift: "#", position: "upper"),
            .init(rhythm: "note_12", pitch: "D3", lift: "N", position: "upper"),
            note("2.", "B2"), .init(rhythm: "barline"),
        ])
        XCTAssertEqual(score.clef, .bass)
        XCTAssertEqual(score.events.prefix(3).map(\.writtenName), ["Bb2", "F#3", "D3"])
        XCTAssertEqual(score.events[0].durationBeats, 1.0 / 3, accuracy: 0.0001)
        XCTAssertEqual(score.events[3].onsetBeats, 1, accuracy: 0.0001)
    }

    // MARK: - The engine on a picture

    /// The whole path a student's photo takes: the picture file, homr's
    /// three models, the reading, the chart. Skipped, loudly, in a build made
    /// without the models.
    func testThePhotoOfTheSampleChartIsReadByTheEngineBarForBar() throws {
        try XCTSkipUnless(PhotoReader.isAvailable, "the photo reader's models are not in this build: bash ios/scripts/fetch-photo-models.sh")
        let photo = try Data(contentsOf: try fixture("photo-band-room-march", "png"))
        let started = Date()
        let read = try PhotoReader.chart(from: [photo]) { _ in }
        print(String(format: "[OMR] test photo read in %.1f s", Date().timeIntervalSince(started)))

        let page = try XCTUnwrap(read.reading.pages.first)
        XCTAssertEqual(read.reading.pages.count, 1)
        XCTAssertEqual(page.staves.count, 3, "three lines of music on the page")
        XCTAssertEqual(page.width, 612)
        // Every note has a place across the page, and they run left to right
        // along each line.
        XCTAssertEqual(page.columns.count, 56)
        XCTAssertGreaterThan(page.columns.compactMap { $0 }.count, 50)
        for box in page.staves {
            XCTAssertTrue((0.3...0.95).contains(box.w), "a staff is most of the page wide, not \(box.w)")
            // Its own five lines, about 45 of the picture's 2400 rows, and not
            // the box around a staff that slopes.
            XCTAssertTrue((0.012...0.03).contains(box.h), "a staff is a small part of the page tall, not \(box.h)")
            // This photo was taken at an angle, every staff ending 60 to 80
            // rows lower on the right than it starts on the left, and the
            // page that is kept is the photo made level (#106).
            XCTAssertNil(box.tilt, "a staff of the kept page is level")
        }
        // Each staff is where the engine found its middle before the picture
        // moved: build 11 kept that reading, tilts and all, and it is the
        // fixture both converters are held to.
        let before = try JSONDecoder().decode(ChartReading.self, from: Data(contentsOf: try fixture("reading-phone-band-room-march", "json")))
        for (box, was) in zip(page.staves, try XCTUnwrap(before.pages.first).staves) {
            XCTAssertEqual(box.cy, was.cy, accuracy: 0.002)
            XCTAssertEqual(box.h, was.h, accuracy: 0.002)
            XCTAssertEqual(box.w, was.w, accuracy: 0.01)
        }
        // And the picture itself is level: the staff's five lines are on the
        // same rows a third of the way in from each end. Measured in the page
        // that was kept, by nothing the app uses.
        let keptPage = try XCTUnwrap(CGPDFDocument(CGDataProvider(data: read.pdf as CFData)!)?.page(at: 1))
        let picture = try gray(of: keptPage, width: 1800)
        for box in page.staves {
            let left = try XCTUnwrap(staffMiddle(in: picture, box: box, at: box.cx - box.w * 0.3), "five lines on the left")
            let right = try XCTUnwrap(staffMiddle(in: picture, box: box, at: box.cx + box.w * 0.3), "five lines on the right")
            print(String(format: "[OMR] kept staff at %.4f: its middle is on row %.1f on the left and %.1f on the right", box.cy, left, right))
            XCTAssertEqual(left, right, accuracy: 3, "the staff is level in the kept page")
            XCTAssertEqual((left + right) / 2, box.cy * Double(picture.height), accuracy: 4, "and where its box says")
        }
        let keptPDF = FileManager.default.temporaryDirectory.appendingPathComponent("photo-level-band-room-march.pdf")
        try read.pdf.write(to: keptPDF)
        print("[OMR] kept page written to \(keptPDF.path)")

        let score = MusicXMLScore.build(read.reading)
        let sample = try XCTUnwrap(ScoreImporter.read(url: try sampleChart()))
        XCTAssertEqual(bars(of: score), bars(of: sample))
        XCTAssertEqual(score.systems.count, 3)

        // The kept chart opens again from its reading, with no engine.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("homr-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = ChartLibrary(directory: folder)
        let chart = try library.add(pdf: read.pdf, named: "Photo", reading: read.reading)
        XCTAssertNotNil(CGPDFDocument(chart.url as CFURL)?.page(at: 1))
        let again = try ScoreImporter.readOrThrow(url: chart.url)
        XCTAssertEqual(bars(of: again), bars(of: sample))
        library.remove(chart)
        XCTAssertFalse(FileManager.default.fileExists(atPath: ScoreImporter.readingURL(for: chart.url).path), "the reading goes with its chart")
    }

    /// A page of a PDF as greys, top row first.
    private func gray(of page: CGPDFPage, width: Int) throws -> (pixels: [UInt8], width: Int, height: Int) {
        let box = page.getBoxRect(.mediaBox)
        let height = Int((Double(width) * box.height / box.width).rounded())
        var pixels = [UInt8](repeating: 255, count: width * height)
        let drawn: Bool = pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.scaleBy(x: CGFloat(width) / box.width, y: CGFloat(height) / box.height)
            context.drawPDFPage(page)
            return true
        }
        XCTAssertTrue(drawn)
        return (pixels, width, height)
    }

    /// The row a staff's middle is on at one x: the middle of the rows that
    /// are ink right across a band 60 columns wide, which only a staff line
    /// is. Nil unless that is five runs of rows.
    private func staffMiddle(in picture: (pixels: [UInt8], width: Int, height: Int), box: PageReading.StaffBox, at x: Double) -> Double? {
        let centre = Int(x * Double(picture.width)), half = 30
        let middle = box.cy * Double(picture.height), reach = box.h * Double(picture.height) * 0.75
        let top = max(0, Int(middle - reach)), bottom = min(picture.height - 1, Int(middle + reach))
        guard centre - half >= 0, centre + half < picture.width, bottom > top else { return nil }
        var sum = 0
        for y in top...bottom { for column in (centre - half)...(centre + half) { sum += Int(picture.pixels[y * picture.width + column]) } }
        let paper = Double(sum) / Double((bottom - top + 1) * (2 * half + 1))
        var lines: [Double] = [], run: [Int] = []
        for y in top...(bottom + 1) {
            var ink = 0
            if y <= bottom {
                for column in (centre - half)...(centre + half) where Double(picture.pixels[y * picture.width + column]) < paper * 0.85 { ink += 1 }
            }
            if ink >= (2 * half + 1) * 7 / 10 {
                run.append(y)
            } else if !run.isEmpty {
                lines.append(Double(run.reduce(0, +)) / Double(run.count))
                run = []
            }
        }
        guard lines.count == 5 else { return nil }
        return (lines[0] + lines[4]) / 2
    }

    /// A photo is seldom level. The note's box has to follow the staff down
    /// the page, and the line's strip has to hold both ends of it.
    func testATiltedStaffCarriesItsNotesWithIt() {
        var left = note("4", "G4"), right = note("4", "G4")
        left.x = 0.1
        right.x = 0.9
        let written = HomrMusicXML.write([HomrToken(rhythm: "clef_G2"), HomrToken(rhythm: "timeSignature/4"), left, right])
        func score(tilt: Double?) -> Score {
            let box = PageReading.StaffBox(cx: 0.5, cy: 0.5, w: 0.8, h: 0.02, tilt: tilt)
            return MusicXMLScore.build(ChartReading(engine: "test", pages: [
                PageReading(musicXml: written.xml, staves: [box], columns: written.columns, width: 612, height: 792)]))
        }
        let level = score(tilt: nil), tilted = score(tilt: 0.04)
        let flat = level.events.compactMap(\.place), sloped = tilted.events.compactMap(\.place)
        XCTAssertEqual(flat.count, 2)
        XCTAssertEqual(sloped.count, 2)
        guard flat.count == 2, sloped.count == 2 else { return }
        XCTAssertEqual(flat[0].y, flat[1].y, accuracy: 1e-9, "one pitch on a level staff is one height")
        // 0.04 of 792 points over the staff's width: half of it each way from
        // the middle, and PDF y runs up, so the left note is the higher one.
        XCTAssertEqual(sloped[0].y - flat[0].y, 15.84, accuracy: 1e-6)
        XCTAssertEqual(sloped[1].y - flat[1].y, -15.84, accuracy: 1e-6)
        XCTAssertEqual(sloped[0].x, flat[0].x, accuracy: 1e-9)
        XCTAssertEqual(tilted.systems[0].inkTop - level.systems[0].inkTop, 15.84, accuracy: 1e-6, "the strip reaches the high end")
        XCTAssertEqual(tilted.systems[0].inkBottom - level.systems[0].inkBottom, -15.84, accuracy: 1e-6, "and the low end")
        XCTAssertEqual(MusicXMLScore.build(ChartReading(engine: "test", pages: [])).events.count, 0)
    }

    func testAPictureWithNoMusicIsNotAChart() throws {
        try XCTSkipUnless(PhotoReader.isAvailable, "the photo reader's models are not in this build")
        let gray = try Data(contentsOf: try fixture("photo-band-room-march", "png")).prefix(0)
        XCTAssertThrowsError(try PhotoReader.chart(from: [Data(gray)]) { _ in }) { error in
            XCTAssertEqual(error as? ImportError, .cannotOpenFile)
        }
        XCTAssertThrowsError(try PhotoReader.chart(from: [blankPage()]) { _ in }) { error in
            XCTAssertEqual(error as? ImportError, .noStaffFound)
        }
    }

    // MARK: - Helpers

    private func note(_ kern: String, _ pitch: String) -> HomrToken {
        HomrToken(rhythm: "note_\(kern)", pitch: pitch, lift: "_", position: "upper", x: nil)
    }

    private func score(of tokens: [HomrToken]) -> Score {
        let written = HomrMusicXML.write(tokens)
        let page = PageReading(musicXml: written.xml, staves: [], columns: written.columns, width: 612, height: 792)
        return MusicXMLScore.build(ChartReading(engine: "test", pages: [page]))
    }

    /// Each bar as what is in it: every note and rest of the first voice,
    /// its name and how long it lasts.
    private func bars(of score: Score) -> [[String]] {
        var bars: [Int: [String]] = [:]
        for event in score.events.sorted(by: { $0.onsetBeats < $1.onsetBeats }) where event.voice == 0 {
            let name = event.isRest ? "rest" : event.writtenName
            bars[event.measure, default: []].append("\(name) \((event.durationBeats * 1000).rounded() / 1000)")
        }
        return bars.keys.sorted().map { bars[$0] ?? [] }
    }

    /// A white page with nothing on it, as a PNG. Short and wide: the
    /// engine looks at a page in tiles, and a strip is one row of them.
    private func blankPage() -> Data {
        let context = CGContext(data: nil, width: 800, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 800, height: 200))
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    private func fixture(_ name: String, _ ext: String) throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: ext), "\(name).\(ext) is not in the test bundle")
    }

    private func sampleChart() throws -> URL {
        try XCTUnwrap(SampleChart.url, "the sample chart is not in the app bundle")
    }
}
