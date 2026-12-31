import XCTest
@testable import Mellophone

/// Valve Blitz and Name It (#117).
final class NoteGameTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!
    private var calendar = Calendar(identifier: .gregorian)

    override func setUp() {
        suite = "test-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
    }
    override func tearDown() { UserDefaults().removePersistentDomain(forName: suite) }

    private func day(_ month: Int, _ day: Int, _ hour: Int = 20) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    func testStarsAreTheWebsites() {
        XCTAssertEqual([0, 7, 8, 17, 18, 29, 30, 99].map(NoteGame.stars(for:)), [0, 0, 1, 1, 2, 2, 3, 3])
        XCTAssertEqual([0, 8, 29, 30].map(NoteGame.nextStar(after:)), [8, 18, 30, nil])
    }

    /// The chart's own answer is right for every note of every horn, and any
    /// other set of valves is wrong.
    func testOnlyTheChartsFingeringIsRight() throws {
        let every: [Set<Int>] = [[], [1], [2], [3], [1, 2], [1, 3], [2, 3], [1, 2, 3]]
        for horn in Instrument.allCases {
            for note in GameRound.pool(range: horn.selectable, on: horn) {
                let round = try XCTUnwrap(GameRound(.blitz, pool: [note]))
                let right = every.filter { var r = round; return r.answer(valves: $0, on: horn) }
                XCTAssertEqual(right.map(GameRound.fingering), [Fingering.value(for: note, on: horn)], "\(note.name) on \(horn)")
            }
        }
    }

    /// Four different pitches, one of them the note asked, on every horn. The
    /// same pitch under two names would make a right answer look wrong.
    func testNameItOffersFourDifferentPitches() throws {
        for horn in Instrument.allCases {
            let range = horn.range(from: horn.defaultRange.low, to: horn.defaultRange.high)
            var round = try XCTUnwrap(GameRound(.name, pool: GameRound.pool(range: range, on: horn)))
            for _ in 0..<200 {
                XCTAssertEqual(Set(round.choices.map(\.frequency)).count, 4)
                XCTAssertTrue(round.choices.contains(round.note))
                let before = round.note
                round.next()
                XCTAssertNotEqual(round.note, before, "never the same note twice running")
            }
        }
    }

    func testARangeTooShortForFourAnswersOpensUp() {
        let horn = Instrument.mellophone
        XCTAssertEqual(GameRound.pool(range: Array(horn.selectable.prefix(3)), on: horn).count, horn.selectable.count)
        XCTAssertEqual(GameRound.pool(range: Array(horn.selectable.prefix(4)), on: horn).count, 4)
    }

    func testTheClockStartsOnTheFirstTouchAndRunsAMinute() throws {
        var round = try XCTUnwrap(GameRound(.blitz, pool: Instrument.trumpet.selectable))
        XCTAssertFalse(round.isOver(at: 9_999), "a round nobody has touched does not run out")
        round.touched(at: 100)
        round.touched(at: 130)
        XCTAssertEqual(round.remaining(at: 130), 30, "a second tap does not wind it back")
        XCTAssertFalse(round.isOver(at: 159.9))
        XCTAssertTrue(round.isOver(at: 160))
    }

    func testAMissEndsTheRunAndKeepsTheScore() throws {
        let c5 = try XCTUnwrap(Note.named("C5"))
        var round = try XCTUnwrap(GameRound(.blitz, pool: [c5]))
        XCTAssertTrue(round.answer(valves: [], on: .mellophone))
        XCTAssertTrue(round.answer(valves: [], on: .mellophone))
        XCTAssertFalse(round.answer(valves: [2], on: .mellophone))
        XCTAssertEqual([round.score, round.inARow], [2, 0])
    }

    func testBestAndStreakComeBack() {
        let first = GameRecord(defaults: defaults, calendar: calendar)
        XCTAssertTrue(first.finish(.blitz, score: 12, now: day(12, 30)))
        XCTAssertFalse(first.finish(.blitz, score: 12, now: day(12, 31)), "equal is not better")
        let second = GameRecord(defaults: defaults, calendar: calendar)
        XCTAssertEqual([second.best(.blitz), second.best(.name)], [12, 0])
        XCTAssertEqual(second.streak(now: day(12, 31, 23)), 2)
    }

    func testStreaks() {
        let record = GameRecord(defaults: defaults, calendar: calendar)
        XCTAssertEqual(record.streak(now: day(10, 30)), 0)
        // Across the night the clocks change, 1 November 2026.
        for d in [day(10, 30), day(10, 31, 23), day(11, 1, 0), day(11, 1, 23), day(11, 2)] { record.finish(.name, score: 1, now: d) }
        XCTAssertEqual(record.streak(now: day(11, 2)), 4)
        XCTAssertEqual(record.streak(now: day(11, 3)), 4, "alive until the day is over")
        XCTAssertEqual(record.streak(now: day(11, 4)), 0, "a missed day ends it")
        record.finish(.name, score: 0, now: day(11, 4))
        XCTAssertEqual(record.streak(now: day(11, 4)), 0, "a round nobody answered is not a day")
    }

    func testAnUnreadableSaveStartsClean() {
        defaults.set(Data("nonsense".utf8), forKey: GameRecord.key)
        XCTAssertEqual(GameRecord(defaults: defaults, calendar: calendar).best(.blitz), 0)
    }

    /// Leaving is not finishing, and a result on screen takes no second answer.
    @MainActor
    func testLeavingKeepsNothingAndOneAnswerPerNote() {
        let record = GameRecord(defaults: defaults, calendar: calendar)
        let model = GameModel(kind: .name, tone: TonePlayer(), record: record)
        model.start(range: Instrument.trumpet.selectable, on: .trumpet, volume: 0.01)
        guard let round = model.round, let wrong = round.choices.first(where: { $0 != round.note }) else { return XCTFail("no round") }
        model.name(wrong)
        model.name(round.note)
        XCTAssertEqual(model.answers, 1)
        XCTAssertEqual(model.round?.score, 0)
        model.leave("test")
        XCTAssertNil(defaults.data(forKey: GameRecord.key))
    }
}
