import XCTest
@testable import Mellophone

/// Tap tempo (#114). The taps are the ones scripts/check-practice.js gives the
/// website's `tapTempo`, with the same answers.
final class TapTempoTests: XCTestCase {
    private func tempos(_ taps: [TimeInterval]) -> [Int?] {
        var tap = TapTempo()
        return taps.map { tap.tap(at: $0) }
    }

    func testTheSameTapsAsTheWebsite() {
        XCTAssertEqual(tempos([10, 10.5, 11, 11.5]), [nil, 120, 120, 120])
        XCTAssertEqual(tempos([0, 0.52, 0.98, 1.51, 2.0]), [nil, 115, 122, 119, 120], "an uneven hand averages out")
        XCTAssertEqual(tempos([0, 0.5, 1, 1.4, 1.7, 2.0]), [nil, 120, 120, 129, 200, 200], "a new tempo is followed")
        XCTAssertEqual(tempos([0, 0.5, 3, 4]), [nil, 120, nil, 60], "a long gap starts over")
        XCTAssertEqual(tempos([0, 0.1, 5, 6.9]), [nil, 220, nil, 40], "held to the slider's ends")
        XCTAssertEqual(tempos([5, 5, 5.5]), [nil, nil, 120], "two taps at one moment are one")
    }
}

final class MetronomeMemoryTests: XCTestCase {
    func testTempoAndMeterComeBack() {
        let suite = "test-\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let first = Metronome(defaults: defaults)
        XCTAssertEqual(first.tempo, 120)
        first.tempo = 132
        first.beatsPerMeasure = 3
        let second = Metronome(defaults: defaults)
        XCTAssertEqual(second.tempo, 132)
        XCTAssertEqual(second.beatsPerMeasure, 3)
    }

    func testValuesItDoesNotOfferAreIgnored() {
        let suite = "test-\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        defaults.set(900, forKey: Metronome.tempoKey)
        defaults.set(0, forKey: Metronome.beatsKey)
        let metronome = Metronome(defaults: defaults)
        XCTAssertEqual(metronome.tempo, 120)
        XCTAssertEqual(metronome.beatsPerMeasure, 4)
    }
}

/// The timer outlives the app (#113).
final class PracticeTimerTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        suite = "test-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
    }
    override func tearDown() { UserDefaults().removePersistentDomain(forName: suite) }

    func testARunningTimerIsPickedUpWithTheTimeItWasGone() {
        defaults.set(60.0, forKey: PracticeTimer.bankedKey)
        defaults.set(now.addingTimeInterval(-2400), forKey: PracticeTimer.startedKey)
        let timer = PracticeTimer(defaults: defaults, now: now)
        XCTAssertTrue(timer.isRunning)
        XCTAssertEqual(timer.elapsed, 2460)
        timer.reset()
    }

    func testAForgottenRunIsDroppedAndWhatWasBankedIsKept() {
        defaults.set(60.0, forKey: PracticeTimer.bankedKey)
        defaults.set(now.addingTimeInterval(-9 * 3600), forKey: PracticeTimer.startedKey)
        let timer = PracticeTimer(defaults: defaults, now: now)
        XCTAssertFalse(timer.isRunning)
        XCTAssertEqual(timer.elapsed, 60)
    }

    func testResetLeavesNothingToPickUp() {
        let timer = PracticeTimer(defaults: defaults, now: now)
        timer.start()
        XCTAssertNotNil(defaults.object(forKey: PracticeTimer.startedKey))
        timer.reset()
        let next = PracticeTimer(defaults: defaults, now: now)
        XCTAssertFalse(next.isRunning)
        XCTAssertEqual(next.elapsed, 0)
    }

    func testTheLastSevenDays() {
        let log = PracticeLog(defaults: defaults)
        log.save(seconds: 100, on: now.addingTimeInterval(-8 * 86_400))
        log.save(seconds: 200, on: now.addingTimeInterval(-6 * 86_400))
        log.save(seconds: 300, on: now)
        XCTAssertEqual(log.recentSeconds(now: now), 500)
        XCTAssertEqual(log.totalSeconds, 600)
    }
}

/// One answer a question, and the right one shown (#115).
final class DrillMarkTests: XCTestCase {
    private func model() -> DrillModel {
        let model = DrillModel()
        model.playAudio = false
        model.bind(Preferences.shared)
        return model
    }

    func testAWrongTapShowsBothAndASecondTapDoesNotCount() throws {
        let drill = model()
        let asked = drill.question
        let wrong = try XCTUnwrap(drill.answerChoices.first { $0.frequency != asked.frequency })
        XCTAssertNil(drill.mark(on: asked), "nothing is given away before an answer")
        drill.answer(wrong)
        XCTAssertEqual(drill.mark(on: asked), true)
        XCTAssertEqual(drill.mark(on: wrong), false)
        drill.answer(asked)
        XCTAssertEqual(drill.total, 1)
        XCTAssertEqual(drill.correct, 0)
        drill.reset()
        XCTAssertFalse(drill.isShowingResult)
        XCTAssertNil(drill.mark(on: drill.question))
    }

    /// Flipping a switch while a result shows asks a new note, and the one that
    /// was on its way must not replace it.
    func testASwitchFlippedDuringAResultAsksOneNoteNotTwo() {
        let drill = model()
        drill.answer(drill.question)
        drill.includeSharps = false
        let asked = drill.question
        XCTAssertFalse(drill.isShowingResult)
        let waited = expectation(description: "past the 0.8 s the next note was due in")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { waited.fulfill() }
        wait(for: [waited], timeout: 5)
        XCTAssertEqual(drill.question, asked)
    }

    func testARightTapIsMarkedRight() {
        let drill = model()
        drill.answer(drill.question)
        XCTAssertEqual(drill.correct, 1)
        XCTAssertEqual(drill.mark(on: drill.question), true)
        drill.reset()
    }
}
