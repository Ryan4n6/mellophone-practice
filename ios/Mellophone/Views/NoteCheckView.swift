import SwiftUI
import UIKit

/// The note a student held their finger on, and everything the check screen
/// needs to show it.
struct NoteCheckTarget: Identifiable {
    let id: UUID
    let check: NoteCheck
    /// The table row to draw on the staff. Nil for a pitch outside the chart,
    /// which has a name and a sound and no place this staff can put it.
    let drawn: Note?
    let fingering: String?
    /// What to call this one where there are several to pick from: the
    /// tuner's "Concert F". Nil for a note out of a chart, which is alone.
    var choice: String?
}

extension NoteCheckTarget {
    /// The same written note for another horn: its valves and the pitch it
    /// sounds change, the name on the page does not (#36).
    func retargeted(for instrument: Instrument) -> NoteCheckTarget {
        NoteCheckTarget(
            id: id,
            check: NoteCheck(writtenName: check.writtenName, writtenFrequency: check.writtenFrequency,
                             instrument: instrument, purpose: check.purpose),
            drawn: drawn,
            fingering: Fingering.value(for: check.writtenName, on: instrument),
            choice: choice)
    }

    /// Where the note being checked is in `fresh`, the list made for the new
    /// horn (#37).
    ///
    /// By name and not by position: every horn lists its OPEN tuning note
    /// first, and that is concert F on a mellophone and concert Bb on a
    /// trumpet. Keeping the position moved a student tuning concert F to
    /// concert Bb when they changed horns, which is a different note than the
    /// band is tuning to. A chart note has no name to find and is alone, so
    /// it keeps its place.
    static func position(of current: NoteCheckTarget, in fresh: [NoteCheckTarget], was index: Int) -> Int {
        if let choice = current.choice {
            if let found = fresh.firstIndex(where: { $0.choice == choice }) { return found }
            Log.audio.error("[INSTRUMENT] \(choice, privacy: .public) is not on the new horn's list, staying at position \(index, privacy: .public)")
        }
        return min(max(index, 0), max(fresh.count - 1, 0))
    }

    /// The notes `instrument` tunes to, ready for the check screen (#32).
    ///
    /// A row whose written note is not in the table is left out and logged.
    /// That cannot happen with the table as it stands, and a test says so,
    /// but a tuner with one note is better than a screen that will not open.
    static func tuning(for instrument: Instrument) -> [NoteCheckTarget] {
        instrument.tuningNotes.compactMap { tuning in
            guard let note = Note.named(tuning.writtenName) else {
                Log.audio.error("[TUNE] \(tuning.writtenName, privacy: .public) is not a note this app knows, left out for \(instrument.rawValue, privacy: .public)")
                return nil
            }
            return NoteCheckTarget(
                id: UUID(),
                check: NoteCheck(writtenName: note.name, writtenFrequency: note.frequency,
                                 instrument: instrument, purpose: .tuning),
                drawn: note,
                fingering: Fingering.value(for: note, on: instrument),
                choice: String(localized: "Concert \(NoteNaming.current.showKey(tuning.concert))",
                               comment: "A tuning note, as a director calls it: concert F"))
        }
    }
}

/// One note: see it, finger it, hear it, play it, and be told whether what
/// came out of the horn was it.
///
/// Reached by holding a note in a chart. It is a screen of its own and not a
/// mode of the chart, because of the microphone: listening is on while this is
/// open and off when it closes, and that has to be as plain to the person
/// holding the phone as a door.
///
/// The tuner (#32) is this screen too, opened from the Trainer on the notes a
/// horn tunes to. One screen and two doors, on purpose: the app's promise is
/// that the microphone is on in exactly one place, and a second screen with
/// its own listener would have made that two.
struct NoteCheckView: View {
    /// Borrowed from whoever opened this. See `ReferenceTone`.
    let tone: ReferenceTone
    /// The same thing for another horn, asked when the instrument is changed
    /// from this screen (#36). Whoever opened it knows what "the same thing"
    /// is: the same written note out of a chart, but a DIFFERENT written note
    /// for the same concert pitch in the tuner.
    let retarget: (Instrument) -> [NoteCheckTarget]

    @EnvironmentObject private var prefs: Preferences
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var listener = PitchListener()
    @State private var confirmation = NoteConfirmation()
    /// One note out of a chart, or the notes a horn tunes to. Never empty.
    @State private var targets: [NoteCheckTarget]
    @State private var chosen: Int

    /// One note out of a chart.
    init(target: NoteCheckTarget, tone: ReferenceTone) {
        self.init(targets: [target], tone: tone) { [target.retargeted(for: $0)] }
    }

    init(targets: [NoteCheckTarget], tone: ReferenceTone, startingAt first: Int = 0,
         retarget: @escaping (Instrument) -> [NoteCheckTarget]) {
        self.tone = tone
        self.retarget = retarget
        _targets = State(initialValue: targets)
        _chosen = State(initialValue: min(max(first, 0), max(targets.count - 1, 0)))
    }

    private var target: NoteCheckTarget { targets[min(chosen, targets.count - 1)] }
    private var check: NoteCheck { target.check }
    private var isTuning: Bool { check.purpose == .tuning }

    var body: some View {
        ZStack(alignment: .top) {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                header
                // The screen measures itself (#35). It is used with a horn
                // in both hands, so everything on it has to be in view
                // without a finger: the whole layout where that fits, a
                // tighter one where it does not, and scrolling only on a
                // phone too short for either. Sizes added up by hand were
                // how it came to fit one tuning note and not the other.
                ViewThatFits(in: .vertical) {
                    content(tight: false)
                    content(tight: true)
                    ScrollView { content(tight: true) }
                }
                // Without this the column is offered half the height and
                // picks the tight layout on a phone with room to spare.
                .frame(maxHeight: .infinity, alignment: .top)
            }
            #if DEBUG
            // -checkHeight 620 shows the screen as a shorter phone would,
            // without booting a second simulator.
            .frame(maxHeight: Self.debugHeight, alignment: .top)
            #endif
        }
        .onAppear { listener.start(target: check.soundingFrequency) }
        .keepsScreenAwake("note check", renewedBy: confirmation.isConfirmed)
        .onDisappear {
            listener.stop()
            tone.stop()
        }
        // A different tuning note is a different target for everything: the
        // needle, the picture, and whether the last note counted.
        .onChange(of: chosen) { _, _ in
            tone.stop()
            listener.targetFrequency = check.soundingFrequency
            confirmation = NoteConfirmation()
            Log.audio.info("[TUNE] now on \(target.choice ?? "?", privacy: .public): written \(check.writtenName, privacy: .public), \(check.soundingFrequency, privacy: .public) Hz")
            #if DEBUG
            FileLog.write("[TUNE] now on \(target.choice ?? "?"): written \(check.writtenName), \(check.soundingFrequency) Hz")
            #endif
        }
        // Only the BACKGROUND stops it. The permission question and Control
        // Center both make the app inactive without leaving it, and stopping
        // for those would turn the microphone off in answer to the student
        // saying yes to it.
        // The instrument changed from the chip in the header (#36). Same
        // note, new horn: everything that was aimed at the old pitch is
        // aimed again.
        .onChange(of: prefs.instrument) { _, instrument in
            let fresh = retarget(instrument)
            guard !fresh.isEmpty else {
                Log.audio.error("[INSTRUMENT] nothing to check for \(instrument.rawValue, privacy: .public) on this screen, staying on the notes it had")
                return
            }
            tone.stop()
            let at = NoteCheckTarget.position(of: target, in: fresh, was: chosen)
            targets = fresh
            chosen = at
            let now = fresh[at].check
            listener.targetFrequency = now.soundingFrequency
            confirmation = NoteConfirmation()
            Log.audio.info("[INSTRUMENT] the check is now \(fresh[at].choice ?? "the note", privacy: .public), written \(now.writtenName, privacy: .public) on \(instrument.rawValue, privacy: .public), \(now.soundingFrequency, privacy: .public) Hz")
            #if DEBUG
            FileLog.write("[INSTRUMENT] the check is now \(fresh[at].choice ?? "the note"), written \(now.writtenName) on \(instrument.rawValue), \(now.soundingFrequency) Hz")
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                listener.stop()
            } else if phase == .active, listener.state == .idle {
                listener.start(target: check.soundingFrequency)
            }
        }
        .onChange(of: listener.reading) { _, reading in
            if confirmation.take(check.verdict(heard: reading.frequency)) {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                ReviewPrompt.shared.good("note")
                let cents = check.cents(heard: reading.frequency) ?? 0
                Log.audio.info("[LISTEN] confirmed \(check.writtenName, privacy: .public) at \(cents, privacy: .public) cents, inside \(check.tolerance, privacy: .public)")
                #if DEBUG
                FileLog.write(String(format: "[LISTEN] CONFIRMED %@ at %+.1f cents, inside %.0f", check.writtenName, cents, check.tolerance))
                #endif
            }
        }
    }

    #if DEBUG
    private static var debugHeight: CGFloat? {
        let height = UserDefaults.standard.double(forKey: "checkHeight")
        return height > 0 ? height : nil
    }
    #endif

    // MARK: - Pieces

    /// Everything under the header. `tight` is the same screen with the
    /// explaining taken out and the picture shorter, for a phone the whole
    /// of it does not fit on. Nothing that is USED is dropped: the note, the
    /// valves, the words, the needle, the wave and Hear it are all there.
    private func content(tight: Bool) -> some View {
        VStack(spacing: tight ? 10 : 14) {
            if targets.count > 1 { choices }
            note
            hearing(tight: tight)
            reference(tight: tight)
            if isTuning, !tight {
                // Said here because it is the commonest reason a horn that
                // was in tune yesterday is not today, and no needle can tell
                // the two apart.
                Text("Warm the horn up before you tune. A cold horn plays flat, and you will push the slide in for nothing.")
                    .scaledFont(12)
                    .foregroundStyle(Theme.textDim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
            }
            // Never dropped. It is the promise the orange dot is kept to.
            Text("The microphone is on only while this screen is open. Nothing is recorded, saved or sent anywhere.")
                .scaledFont(12)
                .foregroundStyle(Theme.textDim)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, tight ? 8 : 16)
    }

    private var header: some View { headerRow.controlTextCap() }

    private var headerRow: some View {
        HStack(spacing: 10) {
            Text(isTuning ? "Tune your horn" : "Check a note")
                .scaledFont(17, .bold)
                .foregroundStyle(Theme.gold)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            // The horn and Done keep their width and the title wraps
            // instead: squeezed, the chip read "M..." (#66).
            InstrumentChip()
                .fixedSize()
            Button("Done") { dismiss() }
                .fixedSize()
                .scaledFont(15, .semibold)
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 6).frame(minHeight: 36)
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    /// Which note to tune to. The director calls the concert pitch, so that
    /// is what the buttons say, and the line under them says the thing a new
    /// player does not know: what that is on the horn in their hands.
    private var choices: some View {
        VStack(spacing: 8) {
            Picker("Tuning note", selection: $chosen) {
                ForEach(Array(targets.enumerated()), id: \.offset) { index, target in
                    Text(target.choice ?? prefs.noteNaming.show(target.check.writtenName)).tag(index)
                }
            }
            .pickerStyle(.segmented)
            Text("\(target.choice ?? String(localized: "This note")) on your \(check.instrument.inSentence) is written \(prefs.noteNaming.show(check.writtenName)).")
                .scaledFont(13)
                .foregroundStyle(Theme.textDim)
                .multilineTextAlignment(.center)
                // Two lines, not one: at a large text size one line cut the
                // answer off at "is..." (#66).
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
    }

    /// The same staff and valves the chart pins at its top, so the note looks
    /// like the one that was just held.
    private var note: some View {
        HStack(spacing: 14) {
            StaffView(note: target.drawn ?? Note.named(prefs.instrument.clef == .bass ? "D3" : "B4") ?? Note.all[0], clef: prefs.instrument.clef, revealNote: target.drawn != nil)
                .frame(maxWidth: .infinity)
            VStack(spacing: 6) {
                Text(prefs.noteNaming.show(check.writtenName))
                    .scaledFont(30, .bold, design: .rounded)
                    .foregroundStyle(target.drawn == nil ? Theme.textDim : Theme.gold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                ValveView(fingering: target.fingering ?? "?", diameter: 28)
            }
            .frame(width: 124, height: 100)
        }
        .padding(12)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .stroke(Theme.cardBorder, lineWidth: 1)
        )
    }

    private func hearing(tight: Bool) -> some View {
        VStack(spacing: 12) {
            switch listener.state {
            case .listening:
                listening(tight: tight)
            case .asking:
                notice("Allow the microphone", "It listens to your horn and says whether you are on the note.")
            case .denied:
                notice("The microphone is off for this app",
                       "Turn it on in Settings to have your note checked. You can still see the note and hear it here.")
                button("Open Settings", systemImage: "gear") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            case .unavailable:
                notice("No microphone to listen with", "You can still see the note and hear it here.")
                button("Try again", systemImage: "mic") { listener.start(target: check.soundingFrequency) }
            case .idle:
                notice("Not listening")
                button("Listen", systemImage: "mic") { listener.start(target: check.soundingFrequency) }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(tight ? 10 : 14)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    private func listening(tight: Bool) -> some View {
        let heard = listener.reading.frequency
        let verdict = check.verdict(heard: heard)
        let words = check.words(for: verdict, confirmed: confirmation.isConfirmed, naming: prefs.noteNaming)
        let isRight: Bool = { if case .inTune = verdict { return true } else { return false } }()
        let tint = isRight || (confirmation.isConfirmed && verdict == .nothing) ? Theme.green : Theme.text

        return VStack(spacing: 12) {
            VStack(spacing: 4) {
                HStack(spacing: 8) {
                    if confirmation.isConfirmed {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Theme.green)
                    }
                    Text(words.headline)
                        .foregroundStyle(tint)
                }
                .scaledFont(26, .bold, design: .rounded)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // Always TWO lines tall, whatever it says, so the scope under
                // it does not jump as the words come and go. One line was not
                // enough: the tuner's "14 cents high. Pull your tuning slide
                // out a little." wraps and "In tune" does not, and a block
                // whose height follows the words makes `ViewThatFits` swap
                // between the full and tight layouts on every needle crossing
                // when the full one only just fits (#37).
                Text(words.detail.isEmpty ? " " : words.detail)
                    .scaledFont(14)
                    .foregroundStyle(Theme.textDim)
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: tight ? 56 : 66)
            .accessibilityElement(children: .combine)

            CentsMeter(cents: check.cents(heard: heard), inTune: check.tolerance)
                .frame(height: 34)

            Scope(trace: listener.reading.trace, isRight: isRight)
                .frame(height: tight ? 72 : 110)
            if !tight {
                Text("Gold is the note, the other line is you. Lined up is in tune. Stretched wider is flat, squeezed is sharp.")
                    .scaledFont(12)
                    .foregroundStyle(Theme.textDim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func reference(tight: Bool) -> some View {
        VStack(spacing: 8) {
            button("Hear it", systemImage: "speaker.wave.2.fill") { hearIt() }
            // Said out loud, because the name on the page and the name of the
            // sound are different notes and a student with a tuner will ask.
            // Not in the tuner, where the line under the picker has just said
            // it and saying it twice is what pushed this screen off the
            // bottom of the phone (#35).
            if !isTuning, !tight {
                Text("Played at the pitch your \(check.instrument.inSentence) makes for \(prefs.noteNaming.show(check.writtenName)), which is concert \(prefs.noteNaming.show(check.soundingName)). That is the sound to match.")
                    .scaledFont(12)
                    .foregroundStyle(Theme.textDim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(tight ? 10 : 14)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    private func hearIt() {
        let seconds = 1.2
        listener.cover(for: seconds + 0.5)
        confirmation = NoteConfirmation()
        tone.reference(frequency: check.soundingFrequency, duration: seconds, volume: prefs.volume)
    }

    private func notice(_ headline: LocalizedStringResource, _ detail: LocalizedStringResource? = nil) -> some View {
        VStack(spacing: 4) {
            Text(headline)
                .scaledFont(20, .bold, design: .rounded)
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
            if let detail {
                Text(detail)
                    .scaledFont(14)
                    .foregroundStyle(Theme.textDim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 66)
    }

    private func button(_ title: LocalizedStringResource, systemImage: String, action: @escaping () -> Void) -> some View {
        buttonRow(title, systemImage: systemImage, action: action).controlTextCap()
    }

    private func buttonRow(_ title: LocalizedStringResource, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                Text(title)
            }
            .scaledFont(15, .bold)
            .foregroundStyle(Color.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6).frame(minHeight: 50)
            .background(Theme.gold)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Flat on the left, sharp on the right, and a band in the middle that counts
/// as in tune.
///
/// Half a semitone each way and no further. Past that the sound is a
/// different note and the words above say which, so the needle parks at the
/// end it went off and dims.
private struct CentsMeter: View {
    let cents: Double?
    let inTune: Double

    private let span = 50.0

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let middle = width / 2
            let clamped = cents.map { min(span, max(-span, $0)) }
            let off = cents.map { abs($0) > span } ?? false
            let isRight = cents.map { abs($0) <= inTune } ?? false

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Theme.surface)
                    .frame(height: 14)
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Theme.green.opacity(isRight ? 0.55 : 0.25))
                    .frame(width: width * inTune / span, height: 14)
                    .offset(x: middle - width * inTune / span / 2)
                Rectangle()
                    .fill(Theme.textDim.opacity(0.6))
                    .frame(width: 1, height: 22)
                    .offset(x: middle)
                if let clamped {
                    Circle()
                        .fill(isRight ? Theme.green : Theme.gold)
                        .frame(width: 22, height: 22)
                        .opacity(off ? 0.4 : 1)
                        .offset(x: middle + width / 2 * clamped / span - 11)
                        .animation(.easeOut(duration: 0.12), value: clamped)
                }
            }
            .frame(height: geometry.size.height)
            .overlay(alignment: .bottomLeading) { label("flat") }
            .overlay(alignment: .bottomTrailing) { label("sharp") }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cents.map { cents in
            let off = Int(abs(cents).rounded())
            return abs(cents) <= inTune ? String(localized: "In tune")
                : cents < 0 ? String(localized: "\(off) cents flat") : String(localized: "\(off) cents sharp")
        } ?? String(localized: "Nothing heard"))
    }

    private func label(_ text: LocalizedStringResource) -> some View {
        Text(text)
            .scaledFont(10, .semibold)
            .foregroundStyle(Theme.textDim)
            .offset(y: 12)
    }
}

/// The student's wave drawn over the note's.
///
/// A few cycles of the target as a plain sine, and whatever the microphone
/// heard across the same stretch of time, starting from the same point in its
/// cycle. See `PitchAnalysis.trace` for why that makes flat look stretched.
private struct Scope: View {
    let trace: [Float]
    let isRight: Bool

    private let cycles = Double(PitchAnalysis.traceCycles)

    var body: some View {
        Canvas { context, size in
            let middle = size.height / 2
            let reach = size.height / 2 - 8

            var target = Path()
            let steps = 240
            for step in 0...steps {
                let x = size.width * CGFloat(step) / CGFloat(steps)
                let y = middle - reach * 0.8 * CGFloat(sin(2 * Double.pi * cycles * Double(step) / Double(steps)))
                if step == 0 { target.move(to: CGPoint(x: x, y: y)) } else { target.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(target, with: .color(Theme.goldDim.opacity(0.8)), lineWidth: 2)

            guard trace.count > 1 else { return }
            var wave = Path()
            for (index, value) in trace.enumerated() {
                let x = size.width * CGFloat(index) / CGFloat(trace.count - 1)
                let y = middle - reach * CGFloat(value)
                if index == 0 { wave.move(to: CGPoint(x: x, y: y)) } else { wave.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(wave, with: .color(isRight ? Theme.green : Theme.text), lineWidth: 2)
        }
        .background(Theme.surface.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .accessibilityHidden(true)
    }
}
