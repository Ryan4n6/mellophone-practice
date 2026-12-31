import Foundation
import OSLog
import StoreKit
import SwiftUI

/// When to put up Apple's own rating box (#101).
///
/// The app had no ratings in any store after two months, and a student who is
/// choosing between two apps sees that. The box is Apple's: it is drawn by the
/// system, the app never learns what was tapped, and nothing is sent by us.
/// Apple shows it at most three times a year whatever is asked for, so asking
/// at a bad time spends one of the three.
///
/// So it is asked for only after something went RIGHT (a note confirmed by the
/// microphone, a chart played to its end), on more than one day, and only when
/// the screen that happened on has been closed. Never on opening the app, and
/// never over a chart or the microphone, where the student has a horn up.
final class ReviewPrompt {
    static let shared = ReviewPrompt()

    /// Good moments, and the days they were on, before the first ask.
    static let momentsNeeded = 3, daysNeeded = 2
    /// Days between asks, a third of Apple's year.
    static let daysBetween = 120.0

    private enum Key {
        static let moments = "mello-review-moments"
        static let days = "mello-review-days"
        static let asked = "mello-review-asked"
        static let version = "mello-review-version"
    }

    private let defaults: UserDefaults
    private let version: String
    private let calendar: Calendar

    init(defaults: UserDefaults = .standard,
         version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?",
         calendar: Calendar = .current) {
        self.defaults = defaults
        self.calendar = calendar
        self.version = version
    }

    /// Something went right. Counted, and nothing is shown.
    func good(_ what: String, now: Date = Date()) {
        let moments = defaults.integer(forKey: Key.moments) + 1
        defaults.set(moments, forKey: Key.moments)
        // The student's own day, as 20261230, and only as many as are needed.
        // Days counted from 1970 turn over at midnight in London, which is the
        // middle of an evening's practice in Denver: one night counted as two.
        let day = calendar.dateComponents([.year, .month, .day], from: now)
        let today = (day.year ?? 0) * 10_000 + (day.month ?? 0) * 100 + (day.day ?? 0)
        var days = defaults.array(forKey: Key.days) as? [Int] ?? []
        if !days.contains(today) { days.append(today) }
        defaults.set(Array(days.suffix(Self.daysNeeded)), forKey: Key.days)
        Log.store.info("[REVIEW] good moment \(moments, privacy: .public) (\(what, privacy: .public)), on \(days.count, privacy: .public) day(s)")
    }

    func isDue(now: Date = Date()) -> Bool {
        guard defaults.integer(forKey: Key.moments) >= Self.momentsNeeded,
              (defaults.array(forKey: Key.days) as? [Int] ?? []).count >= Self.daysNeeded,
              defaults.string(forKey: Key.version) != version else { return false }
        guard let asked = defaults.object(forKey: Key.asked) as? Date else { return true }
        return now.timeIntervalSince(asked) >= Self.daysBetween * 86_400
    }

    /// Records the ask and starts the count again. True when it was due.
    func take(now: Date = Date()) -> Bool {
        guard isDue(now: now) else { return false }
        defaults.set(now, forKey: Key.asked)
        defaults.set(version, forKey: Key.version)
        defaults.removeObject(forKey: Key.moments)
        defaults.removeObject(forKey: Key.days)
        return true
    }

    /// Ask, if it is time to, once the screen `place` has finished closing.
    @MainActor
    func ask(_ request: RequestReviewAction, after place: String) {
        guard take() else { return }
        Log.store.info("[REVIEW] asking, after the \(place, privacy: .public) closed")
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            request()
        }
    }
}
