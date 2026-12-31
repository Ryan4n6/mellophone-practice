import Foundation

/// The two games that need no microphone (#117), and what they keep.
///
/// The website's `?play` preview (#95) is the specification: sixty seconds,
/// stars at 8, 18 and 30. Two things differ on purpose. The clock starts on
/// the first tap, because here a round opens over another screen and a kid
/// should not lose five seconds finding the buttons. And there are no levels,
/// goals or horn colors yet: they are built around Scale Run (#97).
enum NoteGame: String, CaseIterable, Identifiable {
    /// See a note, press its valves, blow.
    case blitz
    /// See a note, tap its name.
    case name

    var id: String { rawValue }
    static let seconds: TimeInterval = 60
    /// The scores worth one, two and three stars, the website's.
    static let starScores = [8, 18, 30]

    static func stars(for score: Int) -> Int { starScores.filter { score >= $0 }.count }
    /// What the next star costs, or nil when all three are won.
    static func nextStar(after score: Int) -> Int? { starScores.first { $0 > score } }
}

/// One round, as arithmetic. Time comes in from outside, so a test can play a
/// whole minute in no time at all.
struct GameRound {
    let kind: NoteGame
    let pool: [Note]
    private(set) var note: Note
    private(set) var choices: [Note] = []
    private(set) var score = 0
    private(set) var inARow = 0
    /// When the round ends. Nil until the first tap.
    private(set) var endsAt: TimeInterval?

    /// The notes in play: the student's practice range, on their horn, where a
    /// fingering exists. A range too short to make four answers from gives way
    /// to everything the horn plays.
    static func pool(range: [Note], on horn: Instrument) -> [Note] {
        let playable = { (notes: [Note]) in notes.filter { Fingering.value(for: $0, on: horn) != nil } }
        let mine = playable(range)
        return mine.count >= 4 ? mine : playable(horn.selectable)
    }

    init?(_ kind: NoteGame, pool: [Note]) {
        guard let first = pool.randomElement() else { return nil }
        self.kind = kind
        self.pool = pool
        note = first
        deal()
    }

    mutating func touched(at now: TimeInterval) {
        if endsAt == nil { endsAt = now + NoteGame.seconds }
    }

    func remaining(at now: TimeInterval) -> TimeInterval {
        guard let endsAt else { return NoteGame.seconds }
        return min(NoteGame.seconds, max(0, endsAt - now))
    }

    func isOver(at now: TimeInterval) -> Bool { remaining(at: now) <= 0 }

    /// "Open", "2", "1+3": the chart's own spelling, so an answer is compared
    /// with the chart and not with a second idea of what a fingering is.
    static func fingering(_ valves: Set<Int>) -> String {
        valves.isEmpty ? "Open" : valves.sorted().map(String.init).joined(separator: "+")
    }

    mutating func answer(valves: Set<Int>, on horn: Instrument) -> Bool {
        mark(Self.fingering(valves) == Fingering.value(for: note, on: horn))
    }

    mutating func answer(_ tapped: Note) -> Bool { mark(tapped.frequency == note.frequency) }

    private mutating func mark(_ right: Bool) -> Bool {
        score += right ? 1 : 0
        inARow = right ? inARow + 1 : 0
        return right
    }

    /// Another note, never the same one twice running.
    mutating func next() {
        note = pool.filter { $0.name != note.name }.randomElement() ?? note
        deal()
    }

    /// Three wrong names from close by. Far ones can be ruled out without
    /// reading the staff. The pool runs low to high, so neighbors in it are
    /// neighbors on the page.
    private mutating func deal() {
        guard kind == .name, let at = pool.firstIndex(where: { $0.name == note.name }) else { return }
        let near = pool.indices.filter { abs($0 - at) <= 4 && pool[$0].frequency != note.frequency }
        choices = (near.shuffled().prefix(3).map { pool[$0] } + [note]).shuffled()
    }
}

/// Best scores and the days played. On the phone and nowhere else.
final class GameRecord: ObservableObject {
    static let shared = GameRecord()
    static let key = "mello-games"
    /// Two months of streak, the website's number.
    static let daysKept = 60

    private struct Saved: Codable {
        var best: [String: Int] = [:]
        /// The student's own calendar days, as 20261231, oldest first.
        var days: [Int] = []
    }

    @Published private var saved = Saved()
    private let defaults: UserDefaults
    private let calendar: Calendar

    init(defaults: UserDefaults = .standard, calendar: Calendar = Calendar(identifier: .gregorian)) {
        self.defaults = defaults
        self.calendar = calendar
        guard let data = defaults.data(forKey: Self.key) else { return }
        do { saved = try JSONDecoder().decode(Saved.self, from: data) } catch {
            Log.store.error("[PLAY] the saved scores could not be read, starting clean: \(error.localizedDescription, privacy: .public)")
        }
    }

    func best(_ game: NoteGame) -> Int { saved.best[game.rawValue] ?? 0 }

    /// Keeps a finished round. True when it beat the best there was.
    @discardableResult
    func finish(_ game: NoteGame, score: Int, now: Date = Date()) -> Bool {
        let isBest = score > best(game)
        if isBest { saved.best[game.rawValue] = score }
        // A round nobody answered anything in is a phone left on a chair, not
        // a day of practice.
        let today = number(of: now)
        if score > 0, !saved.days.contains(today) { saved.days = Array((saved.days + [today]).suffix(Self.daysKept)) }
        do { defaults.set(try JSONEncoder().encode(saved), forKey: Self.key) } catch {
            Log.store.error("[PLAY] the scores were not saved: \(error.localizedDescription, privacy: .public)")
        }
        Log.store.info("[PLAY] \(game.rawValue, privacy: .public) finished: \(score, privacy: .public), best \(self.best(game), privacy: .public), streak \(self.streak(now: now), privacy: .public)")
        return isBest
    }

    /// Days in a row ending today, or yesterday when today has not been played
    /// yet: the streak is alive until the day is over.
    func streak(now: Date = Date()) -> Int {
        let played = Set(saved.days)
        // From noon, so a day that is 23 hours long is still one step.
        guard var day = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now) else { return 0 }
        func back() { day = calendar.date(byAdding: .day, value: -1, to: day) ?? .distantPast }
        if !played.contains(number(of: day)) { back() }
        var count = 0
        while played.contains(number(of: day)) { count += 1; back() }
        return count
    }

    private func number(of date: Date) -> Int {
        let d = calendar.dateComponents([.year, .month, .day], from: date)
        return (d.year ?? 0) * 10_000 + (d.month ?? 0) * 100 + (d.day ?? 0)
    }
}
