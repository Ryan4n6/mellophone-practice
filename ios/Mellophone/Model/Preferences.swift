import Foundation
import OSLog

/// Everything the app remembers, on the device and nowhere else.
///
/// Keys keep the web version's `mello-` prefix. They are not shared with
/// anything, they never leave the phone, and there is no backend to send them
/// to; see PrivacyInfo.xcprivacy and issue #2.
final class Preferences: ObservableObject {
    static let shared = Preferences()

    private enum Key {
        static let rangeLow = "mello-range-low"
        static let rangeHigh = "mello-range-high"
        static let scaleSpeed = "mello-scale-speed"
        static let scaleLoop = "mello-scale-loop"
        static let volume = "mello-volume"
        static let practiceLog = "mello-practice-log"
        static let instrument = "mello-instrument"
        static let partTempo = "mello-part-tempo"
        static let partCountIn = "mello-part-count-in"
        static let partRoom = "mello-part-room"
        static let partView = "mello-part-view"
        static let cardLines = "mello-card-lines"
        static let noteNaming = "mello-note-names"
    }

    private let defaults = UserDefaults.standard

    /// Which horn the fingerings and concert keys are shown for.
    @Published var instrument: Instrument {
        didSet {
            defaults.set(instrument.rawValue, forKey: Key.instrument)
            // Here and not at the controls, of which there are now several
            // (#36). A log that says "flat by a fourth" is unreadable without
            // knowing which horn the app thought it was hearing.
            guard instrument != oldValue else { return }
            Log.store.info("[INSTRUMENT] now \(self.instrument.rawValue, privacy: .public), was \(oldValue.rawValue, privacy: .public)")
            #if DEBUG
            FileLog.write("[INSTRUMENT] now \(instrument.rawValue), was \(oldValue.rawValue)")
            #endif
            fitRange()
        }
    }

    /// Moves the practice range onto the selected horn when the saved one is
    /// not a range it plays (#72). A mellophone's C4 to G5 drilled on a tuba
    /// would be notes off the top of its chart; a range the horn does play,
    /// trumpet to mellophone, is the student's and is kept.
    private func fitRange() {
        guard !instrument.keeps(low: rangeLow, high: rangeHigh) else { return }
        let fitted = instrument.defaultRange
        Log.store.info("[RANGE] \(self.rangeLow, privacy: .public) to \(self.rangeHigh, privacy: .public) is not on \(self.instrument.rawValue, privacy: .public), now \(fitted.low, privacy: .public) to \(fitted.high, privacy: .public)")
        rangeLow = fitted.low
        rangeHigh = fitted.high
    }

    /// How note names are shown (#67): letters, or solfège numbered the way
    /// the student's language numbers it. Stored once chosen; until then it
    /// follows the phone's language, so a French phone shows Do3 for middle C
    /// from the first launch.
    @Published var noteNaming: NoteNaming {
        didSet {
            defaults.set(noteNaming.rawValue, forKey: Key.noteNaming)
            guard noteNaming != oldValue else { return }
            Log.ui.info("[LOCALE] note names now \(self.noteNaming.rawValue, privacy: .public), was \(oldValue.rawValue, privacy: .public)")
        }
    }

    @Published var rangeLow: String {
        didSet { defaults.set(rangeLow, forKey: Key.rangeLow) }
    }
    @Published var rangeHigh: String {
        didSet { defaults.set(rangeHigh, forKey: Key.rangeHigh) }
    }
    @Published var volume: Double {
        didSet { defaults.set(volume, forKey: Key.volume) }
    }
    /// Milliseconds per note during scale playback. The web version wrote
    /// this and never read it back until #56; both read it back now.
    @Published var scaleSpeed: Int {
        didSet { defaults.set(scaleSpeed, forKey: Key.scaleSpeed) }
    }

    /// Whether a scale starts again when it ends (#110). Off until asked for:
    /// four of the exercises say to loop them and the rest are played once.
    @Published var scaleLoop: Bool {
        didSet { defaults.set(scaleLoop, forKey: Key.scaleLoop) }
    }

    /// Beats per minute for an imported part that prints no tempo the reader
    /// can read.
    ///
    /// A chart that does print one opens at the page's tempo instead (#41),
    /// and the student's change to it is a share of the page kept on the
    /// chart's screen, not this. This is for the charts with nothing printed,
    /// one value for all of them: there is nothing per chart to remember but
    /// what the student last chose.
    @Published var partTempo: Int {
        didSet { defaults.set(partTempo, forKey: Key.partTempo) }
    }
    /// Whether a part starts with a bar of clicks.
    @Published var partCountIn: Bool {
        didSet { defaults.set(partCountIn, forKey: Key.partCountIn) }
    }
    /// The reverb a part plays through.
    @Published var partRoom: PartRoom {
        didSet { defaults.set(partRoom.rawValue, forKey: Key.partRoom) }
    }

    /// How a chart is shown while it plays (#43): the director's own page,
    /// or the bar list of note names.
    @Published var partView: PartViewMode {
        didSet { defaults.set(partView.rawValue, forKey: Key.partView) }
    }
    /// Lines of the page on one card in the card view (#43).
    @Published var cardLines: Int {
        didSet {
            let clamped = Self.cardLines(stored: cardLines)
            if clamped != cardLines { cardLines = clamped; return }
            defaults.set(cardLines, forKey: Key.cardLines)
        }
    }

    /// Four is a lyre card, and the most that fit a phone on its side; two is
    /// the fewest worth a card.
    static func cardLines(stored: Int?) -> Int {
        min(LyreCards.lineChoices.upperBound, max(LyreCards.lineChoices.lowerBound, stored ?? 4))
    }

    private init() {
        // Defaults are the WORKING range, not the instrument's full span. F#3 to
        // C6 is what is expected of a drum corps lead player; a high school
        // player lives around C4 to G5, and above the staff (G5 up) is
        // unreliable for anyone short of a strong college player. Widening it is
        // one tap away, and the fingering chart still shows everything.
        instrument = defaults.string(forKey: Key.instrument)
            .flatMap(Instrument.init(rawValue:)) ?? .mellophone
        // The language the app is SHOWING, which is the phone's only when the
        // app has a translation for it: a German phone sees English, and
        // English note names with it.
        let language = Bundle.main.preferredLocalizations.first
        let storedNaming = defaults.string(forKey: Key.noteNaming).flatMap(NoteNaming.init(rawValue:))
        let naming = storedNaming ?? NoteNaming.default(forLanguage: language)
        noteNaming = naming
        Log.ui.info("[LOCALE] showing \(language ?? "nil", privacy: .public), phone \(Locale.preferredLanguages.first ?? "nil", privacy: .public), note names \(naming.rawValue, privacy: .public)\(storedNaming == nil ? " (from the language)" : " (chosen)", privacy: .public)")
        rangeLow = defaults.string(forKey: Key.rangeLow) ?? "C4"
        rangeHigh = defaults.string(forKey: Key.rangeHigh) ?? "G5"
        // `double(forKey:)` returns 0 for a missing key, which would be silence.
        let storedVolume = defaults.object(forKey: Key.volume) as? Double
        volume = storedVolume ?? 0.25
        let storedSpeed = defaults.object(forKey: Key.scaleSpeed) as? Int
        scaleSpeed = storedSpeed ?? 500
        scaleLoop = defaults.bool(forKey: Key.scaleLoop)
        // 100 and not a march tempo: this is for learning a part, and a part
        // is learned under tempo first.
        let storedTempo = defaults.object(forKey: Key.partTempo) as? Int
        partTempo = min(220, max(40, storedTempo ?? 100))
        partCountIn = (defaults.object(forKey: Key.partCountIn) as? Bool) ?? true
        // A room by default. Dry is the honest signal and the worst first
        // impression, and nobody goes looking for a setting to fix a sound
        // they have already decided is bad.
        let storedRoom = defaults.string(forKey: Key.partRoom).flatMap(PartRoom.init(rawValue:))
        if storedRoom == nil, defaults.object(forKey: Key.partRoom) != nil {
            Log.store.error("[PREFS] stored part room is not one this build knows, using room")
        }
        partRoom = storedRoom ?? .room
        partView = PartViewMode(stored: defaults.string(forKey: Key.partView))
        cardLines = Self.cardLines(stored: defaults.object(forKey: Key.cardLines) as? Int)

        // A range saved by an older build can name a note this horn is not
        // shown. F3 is exactly that case: it shipped in the table before #9
        // removed it for having no three-valve fingering, so anyone who used
        // the old default has "F3" on disk, and since #72 F3 is a row again,
        // for the tuba, so being a row is no longer the test. Being a note the
        // selected horn plays is.
        fitRange()
    }

    /// The notes currently in the practice range, on the selected horn.
    var range: [Note] { instrument.range(from: rangeLow, to: rangeHigh) }
}

/// How a chart is shown while it plays (#43).
enum PartViewMode: String {
    /// The director's own page, a few lines to a card, the playing note boxed.
    case music
    /// The bar list of note names, the screen from before #43.
    case names

    /// Music unless the student chose names: the page is the point (#43).
    init(stored: String?) {
        self = stored.flatMap(PartViewMode.init(rawValue:)) ?? .music
    }
}
