import AVFoundation
import SwiftUI
import XCTest
@testable import Mellophone

/// The twelve keys on the app (#93), and a note drawn the way it is spelled (#90).
final class ScaleSpellingTests: XCTestCase {

    private func scale(_ written: String) throws -> Scale {
        try XCTUnwrap(Scale.all.first { $0.name.hasSuffix("(Written \(written))") }, written)
    }

    /// Key signatures from any band book, not from this code: the letters of
    /// each written major scale going up.
    private let book: [String: String] = [
        "F": "F G A Bb C D E F", "C": "C D E F G A B C", "G": "G A B C D E F# G",
        "D": "D E F# G A B C# D", "A": "A B C# D E F# G# A", "E": "E F# G# A B C# D# E",
        "B": "B C# D# E F# G# A# B", "F#": "F# G# A# B C# D# E# F#", "Db": "Db Eb F Gb Ab Bb C Db",
        "Ab": "Ab Bb C Db Eb F G Ab", "Eb": "Eb F G Ab Bb C D Eb", "Bb": "Bb C D Eb F G A Bb",
    ]

    func testEveryKeyIsSpelledTheWayTheBookPrintsIt() throws {
        for (key, letters) in book {
            let shown = try scale(key).shownNames(on: .mellophone).prefix(8).map { String($0.dropLast()) }
            XCTAssertEqual(shown.joined(separator: " "), letters, key)
        }
    }

    /// Each printed line is up, down, then 1 3 5 8 5 3 1, on every horn.
    func testEveryKeyIsTheWholePrintedLine() throws {
        let steps = [0, 2, 4, 5, 7, 9, 11, 12, 11, 9, 7, 5, 4, 2, 0, 0, 4, 7, 12, 7, 4, 0]
        for key in book.keys {
            for horn in Instrument.allCases {
                let values = try scale(key).notes(on: horn).compactMap { Fingering.semitoneValue(of: $0.name) }
                XCTAssertEqual(values.map { $0 - values[0] }, steps, "\(key) on \(horn)")
            }
        }
    }

    /// A shown name is the same pitch and the same valves as the note behind
    /// it, on every horn, and every note of every line has a fingering.
    func testAShownNameIsTheNoteBehindIt() {
        for scale in Scale.all {
            for horn in Instrument.allCases {
                let notes = scale.notes(on: horn), names = scale.shownNames(on: horn)
                XCTAssertEqual(notes.count, scale.noteNames.count, "\(scale.name) on \(horn)")
                XCTAssertEqual(names.count, notes.count)
                for (note, name) in zip(notes, names) {
                    XCTAssertEqual(Fingering.semitoneValue(of: name), Fingering.semitoneValue(of: note.name), "\(name) in \(scale.name) on \(horn)")
                    XCTAssertNotNil(Fingering.value(for: name, on: horn), "\(name) in \(scale.name) on \(horn)")
                    XCTAssertEqual(Fingering.value(for: name, on: horn), Fingering.value(for: note, on: horn))
                }
            }
        }
    }

    /// A tuba reads written F# major as concert E, and in E.
    func testATubaReadsItsOwnKey() throws {
        let names = try scale("F#").shownNames(on: .tuba).prefix(8).map { String($0.dropLast()) }
        XCTAssertEqual(names, ["E", "F#", "G#", "A", "B", "C#", "D#", "E"])
    }

    func testEveryScaleIsInOnePartOfTheList() {
        XCTAssertEqual(ScaleGroup.allCases.map(\.scales.count), [12, 6, 5])
        XCTAssertEqual(ScaleGroup.allCases.flatMap(\.scales).map(\.id), Scale.all.map(\.id), "the parts keep the book's order")
    }

    // MARK: - Spelling on the staff (#90)

    func testASharpWithNoRowIsDrawnOnItsOwnLine() throws {
        for (sharp, natural, flat) in [("G#4", "G4", "Ab4"), ("D#5", "D5", "Eb5"), ("A#3", "A3", "Bb3"), ("G#2", "G2", "Ab2"),
                                       ("E#4", "E4", "F4"), ("B#3", "B3", "C4")] {
            let note = try XCTUnwrap(Note.spelled(sharp), sharp)
            XCTAssertNil(Note.named(sharp), "\(sharp) has a row now, and this is not needed")
            XCTAssertEqual(note.staffPosition, Note.named(natural)?.staffPosition, "\(sharp) sits where \(natural) does")
            XCTAssertEqual(note.accidental, .sharp)
            XCTAssertEqual(note.frequency, Note.named(flat)?.frequency, "\(sharp) sounds as \(flat)")
            XCTAssertEqual(Fingering.value(for: sharp, on: .tuba), Fingering.value(for: flat, on: .tuba))
            XCTAssertEqual(Fingering.value(for: sharp, on: .mellophone), Fingering.value(for: flat, on: .mellophone))
        }
        let cFlat = try XCTUnwrap(Note.spelled("Cb5"))
        XCTAssertEqual(cFlat.staffPosition, Note.named("C5")?.staffPosition)
        XCTAssertEqual(cFlat.frequency, Note.named("B4")?.frequency)
        XCTAssertEqual(Fingering.value(for: "Cb5", on: .mellophone), "2")
    }

    /// The arithmetic agrees with every row the table does have, and says no
    /// to a pitch no horn plays.
    func testTheArithmeticAgreesWithTheTable() {
        for row in Note.all {
            XCTAssertEqual(Note.spelled(row.name), row)
            let letter = "CDEFGAB".firstIndex(of: row.name.first!)!.utf16Offset(in: "CDEFGAB")
            XCTAssertEqual((42 - (Int(String(row.name.last!))! * 7 + letter)) * 10, row.staffPosition, row.name)
        }
        for name in ["D1", "C#7", "H4", "", "Open"] { XCTAssertNil(Note.spelled(name), name) }
    }

    // MARK: - Checking a scale note (#110)

    func testAHeldScaleNoteIsCheckedOnTheHornsOwnPage() throws {
        let a = try scale("A")
        let mello = try XCTUnwrap(ScalesView.target(a, at: 6, on: .mellophone))
        XCTAssertEqual(mello.check.writtenName, "G#4")
        XCTAssertEqual(mello.drawn?.accidental, .sharp)
        XCTAssertEqual(mello.fingering, "2+3")
        XCTAssertEqual(mello.check.soundingFrequency, 277.18, accuracy: 0.1, "G#4 on a horn in F is concert C#4")
        let tuba = try XCTUnwrap(ScalesView.target(a, at: 6, on: .tuba))
        XCTAssertEqual(tuba.check.writtenName, "F#2")
        XCTAssertNil(ScalesView.target(a, at: 99, on: .tuba))
    }

    // MARK: - Looping (#110)

    /// Round again on the beat: the looped buffer is a whole interval per
    /// note, and the same samples as the run played once.
    func testALoopedRunIsExactlyOneIntervalANote() throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        let notes = try XCTUnwrap(Scale.all.first { $0.name == "Chromatic Exercise 1" }).notes
        for ms in [800, 500, 300, 180] {
            let interval = Double(ms) / 1000
            let once = try XCTUnwrap(ScalePlayer.render(notes: notes, interval: interval, volume: 0.5, format: format))
            let loop = try XCTUnwrap(ScalePlayer.render(notes: notes, interval: interval, volume: 0.5, format: format, loop: true))
            XCTAssertEqual(Int(loop.frameLength), Int((interval * Double(notes.count) * 48_000).rounded()))
            let a = once.floatChannelData![0], b = loop.floatChannelData![0]
            XCTAssertTrue((0..<Int(once.frameLength)).allSatisfy { a[$0] == b[$0] })
            XCTAssertTrue((Int(once.frameLength)..<Int(loop.frameLength)).allSatisfy { b[$0] == 0 })
        }
    }

    /// A stopped run's buffer calls back after the next one has started, and
    /// must not mark that one finished.
    func testAStoppedRunDoesNotFinishTheNextOne() throws {
        let player = ScalePlayer(), scale = try XCTUnwrap(Scale.all.first)
        player.play(scale, on: .mellophone, millisecondsPerNote: 300, volume: 0.1)
        player.play(scale, on: .mellophone, millisecondsPerNote: 300, volume: 0.1, loop: true)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertTrue(player.isPlaying)
        player.stop()
    }
}

/// The screen stays on while a student reads off it (#111).
@MainActor
final class ScreenAwakeTests: XCTestCase {
    func testHeldUntilTheLastOneLetsGo() {
        ScreenAwake.hold("a"); ScreenAwake.hold("b"); ScreenAwake.hold("a")
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        ScreenAwake.release("a")
        XCTAssertTrue(ScreenAwake.isHeld)
        ScreenAwake.release("b"); ScreenAwake.release("b")
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
    }

    func testAHoldRunsOutUnlessItIsRenewed() async throws {
        ScreenAwake.hold("left", for: 0.4)
        try await Task.sleep(nanoseconds: 200_000_000)
        ScreenAwake.hold("left", for: 1.0)
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertTrue(ScreenAwake.isHeld, "the renewal did not count")
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertFalse(ScreenAwake.isHeld)
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
    }
}

/// When the rating box is asked for (#101).
final class ReviewPromptTests: XCTestCase {
    private let day = 86_400.0
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "ReviewPromptTests")
        defaults.removePersistentDomain(forName: "ReviewPromptTests")
    }

    func testANewStudentIsNeverAsked() {
        XCTAssertFalse(ReviewPrompt(defaults: defaults, version: "2.6").take(now: start))
    }

    func testOneGoodDayIsNotEnough() {
        let prompt = ReviewPrompt(defaults: defaults, version: "2.6")
        for minute in 0..<20 { prompt.good("note", now: start + Double(minute) * 60) }
        XCTAssertFalse(prompt.isDue(now: start + 3600))
        prompt.good("chart", now: start + day)
        XCTAssertTrue(prompt.isDue(now: start + day))
    }

    /// Four to seven in the evening in Denver, either side of midnight UTC.
    func testOneEveningIsOneDayWhereTheStudentIs() throws {
        var denver = Calendar(identifier: .gregorian)
        denver.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Denver"))
        let four = try XCTUnwrap(denver.date(from: DateComponents(year: 2027, month: 1, day: 12, hour: 16)))
        let prompt = ReviewPrompt(defaults: defaults, version: "2.6", calendar: denver)
        for hour in 0..<4 { prompt.good("note", now: four + Double(hour) * 3600) }
        XCTAssertFalse(prompt.isDue(now: four + 4 * 3600), "one evening counted as two days")
        prompt.good("note", now: four + day)
        XCTAssertTrue(prompt.isDue(now: four + day))
    }

    func testAskedOnceAVersionAndNotTwiceInFourMonths() {
        let prompt = ReviewPrompt(defaults: defaults, version: "2.6")
        func practise(_ prompt: ReviewPrompt, from: Date) { for d in 0..<3 { prompt.good("note", now: from + Double(d) * day) } }
        practise(prompt, from: start)
        XCTAssertTrue(prompt.take(now: start + 3 * day))
        XCTAssertFalse(prompt.take(now: start + 3 * day), "asked twice in a row")
        practise(prompt, from: start + 200 * day)
        XCTAssertFalse(prompt.isDue(now: start + 210 * day), "the same version asked again")
        let next = ReviewPrompt(defaults: defaults, version: "2.7")
        XCTAssertTrue(next.isDue(now: start + 210 * day))
        XCTAssertFalse(next.isDue(now: start + 60 * day), "a new version inside four months")
    }
}
