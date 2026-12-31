import OSLog
import SwiftUI

/// One imported chart: hear it, follow it, slow it down, loop the hard bars.
///
/// The staff, the fingering and the transport are PINNED and the bars scroll
/// under them. The list follows the music, and with everything in one scroll
/// the note being played and the Stop button would both leave the screen eight
/// bars in.
struct PartView: View {
    let chart: Chart
    /// Called when the chart turned out to be unreadable, so the library can
    /// drop the copy. A file that cannot be read is not worth keeping a row
    /// for, since tapping it would only say the same thing again.
    var onUnreadable: (Chart) -> Void = { _ in }

    @EnvironmentObject private var prefs: Preferences
    @EnvironmentObject private var metronome: Metronome
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = PartModel()
    /// The note being checked against the microphone, while that screen is up.
    @State private var checking: NoteCheckTarget?
    /// The printable cards, while the share sheet is up.
    @State private var printed: PrintedCards?
    /// Owned by the charts card and handed in, never made here. See the note
    /// on `PartPlayer` for why a player per chart is not an option.
    @ObservedObject var player: PartPlayer

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                // The card view carries its own row, sideways (#43).
                if !showingCards { header }
                switch model.state {
                case .loading:
                    loading
                case .failed(let message):
                    failure(message)
                case .ready(let score):
                    ready(score)
                }
            }
        }
        .task { await load() }
        .onDisappear { player.stop() }
        .keepsScreenAwake("chart", renewedBy: player.currentMeasure)
        // A run played to its end is one of the good moments the rating box
        // waits for (#101). Counted here, asked for once the chart is closed.
        .onChange(of: player.finishedRuns) { _, _ in ReviewPrompt.shared.good("chart") }
        // What is playing was rendered at the old horn's pitch (#36). Stop,
        // and the next Play is for the new one. The same rule as changing
        // the line.
        .onChange(of: prefs.instrument) { _, instrument in
            player.stop()
            Log.score.info("[PART] the instrument is now \(instrument.rawValue, privacy: .public), stopped so the part is not left at the old pitch")
        }
        // The note check is drawn upright, and sideways its meter falls under
        // the fold where a student holding a horn cannot scroll to it (#43).
        .sheet(item: $checking, onDismiss: {
            if showingCards { OrientationLock.set(.landscape, reason: "note check closed") }
        }) { target in
            NoteCheckView(target: target, tone: player)
                .environmentObject(prefs)
        }
    }

    /// The director's page is up, and owns the whole screen (#43).
    private var showingCards: Bool {
        guard prefs.partView == .music, case .ready(let score) = model.state else { return false }
        return !score.systems.isEmpty
    }

    private func load() async {
        await model.load(chart)
        if case .failed = model.state { onUnreadable(chart) }
        #if DEBUG
        // -partView names|music picks the view, to screenshot either (#43).
        if let view = UserDefaults.standard.string(forKey: "partView") {
            prefs.partView = PartViewMode(stored: view)
        }
        // Presses Play without a finger, for the same reason -autoPlayScale
        // exists: the first render on a cold engine is where this kind of
        // screen has failed before, and a test never sees a cold engine.
        //   xcrun simctl launch booted com.massfeller.mellophone \
        //     -startTab scales -openChart /path/to/chart.pdf -autoPlayPart YES
        // -partFrom 16 starts at that bar, to screenshot notes and not the rests
        // most parts open with.
        let from = UserDefaults.standard.integer(forKey: "partFrom")
        if from > 0 { model.start(at: from) }
        // -tapNote 3 taps the third note in the list, to see and hear a tapped
        // note without a finger: the simulator has no way to be touched from a
        // script. A clap counts (#53): it can be tapped, and not held.
        let tap = UserDefaults.standard.integer(forKey: "tapNote")
        if tap > 0, let entry = model.rows.flatMap(\.entries).filter({ !$0.event.isRest }).dropFirst(tap - 1).first {
            FileLog.write("[PART] tapNote \(tap): \(entry.event.displayName) in bar \(entry.event.measure)")
            hear(entry)
        }
        // -checkNote 3 holds the third note, which opens the note check. With
        // -listenFake <Hz> that screen hears a made-up horn at that pitch.
        let hold = UserDefaults.standard.integer(forKey: "checkNote")
        // The card view turns the screen when it appears; a check opened
        // before that would be turned back sideways under it (#43).
        if hold > 0, showingCards { try? await Task.sleep(nanoseconds: 1_500_000_000) }
        if hold > 0, let entry = model.rows.flatMap(\.entries).filter({ $0.frequency != nil }).dropFirst(hold - 1).first {
            FileLog.write("[PART] checkNote \(hold): \(entry.event.writtenName) in bar \(entry.event.measure)")
            check(entry)
        }
        if UserDefaults.standard.bool(forKey: "autoPlayPart"), case .ready = model.state {
            FileLog.write("[PART] autoPlay requested for \(chart.title)")
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            play()
        }
        #endif
    }

    private func play() {
        guard let timeline = model.prepare(bpm: model.tempo(unprinted: prefs.partTempo),
                                           instrument: prefs.instrument) else { return }
        // Two lines at once are two tones summed, so each gets half the level.
        // Otherwise "Both" is louder than either line and clips at a volume
        // that was fine a moment ago.
        let voices = model.voice == .all ? max(1, model.voiceCount) : 1
        player.room = prefs.partRoom
        player.play(timeline, countIn: prefs.partCountIn, loop: model.loop,
                    volume: prefs.volume / Double(voices))
    }

    // MARK: - Chrome

    private var header: some View { headerRow.controlTextCap() }

    private var headerRow: some View {
        HStack(spacing: 12) {
            Text(chart.title)
                .scaledFont(17, .bold)
                .foregroundStyle(Theme.gold)
                // Wraps since the instrument moved in beside it (#36): a
                // title is the only way to tell two charts apart, and on one
                // line the sample chart's lost its middle. Three lines, for a
                // large text size (#66).
                .lineLimit(3)
                .minimumScaleFactor(0.85)
                .multilineTextAlignment(.leading)
                .truncationMode(.middle)
            Spacer(minLength: 8)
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
        .padding(.vertical, 10)
    }

    private var loading: some View {
        VStack(spacing: 12) {
            Spacer()
            ProgressView().tint(Theme.gold)
            Text("Reading the chart")
                .scaledFont(14)
                .foregroundStyle(Theme.textDim)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func failure(_ message: String) -> some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "doc.questionmark")
                .scaledFont(34)
                .foregroundStyle(Theme.textDim)
            Text(message)
                .scaledFont(15)
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(28)
        .frame(maxWidth: .infinity)
    }

    // MARK: - The part

    @ViewBuilder
    private func ready(_ score: Score) -> some View {
        if showingCards {
            CardView(score: score, chart: chart, model: model, player: player,
                     tempo: AnyView(tempo), settings: AnyView(controls(score)),
                     play: play, hear: hear, check: check, done: { dismiss() },
                     printCards: { printCards(score, on: $0) })
                .sheet(item: $printed) { cards in ShareSheet(items: [cards.url]) }
        } else {
            barList(score)
        }
    }

    private func printCards(_ score: Score, on sheet: LyreCardSheet) {
        player.stop()
        do {
            printed = PrintedCards(url: try LyreCardPDF.make(chart: chart.url, score: score, sheet: sheet, title: chart.title))
        } catch {
            Log.score.error("[CARD] could not make the cards for \(chart.title, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    private func barList(_ score: Score) -> some View {
        VStack(spacing: 0) {
            nowPlaying
                .padding(.horizontal, 16)
                .padding(.bottom, 10)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 14) {
                        summary(score)
                        controls(score)
                        bars
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
                .onChange(of: player.currentMeasure) { _, measure in
                    guard let measure, let row = model.row(holding: measure) else { return }
                    withAnimation(.easeOut(duration: 0.25)) {
                        proxy.scrollTo(row.id, anchor: .center)
                    }
                }
            }

            transport
        }
    }

    /// The note sounding now, or the one Play would start on.
    private var nowPlaying: some View {
        let entry = model.entry(inSlot: player.currentSlot)
        let event = entry?.event
        // Drawn the way the PAGE spells it, so a written G# is on the G line
        // with a sharp and not the Ab the table files it under (#90).
        let drawn = event.flatMap { Note.spelled($0.writtenName) ?? $0.note }
        let name = event.map { $0.shownName(prefs.noteNaming) } ?? " "
        let fingering = event.flatMap { $0.isRest || !model.readsClef(prefs.instrument) ? nil : Fingering.value(for: $0.writtenName, on: prefs.instrument) }
            .map(Fingering.shown)

        return HStack(spacing: 14) {
            // A rest still draws a staff, and the staff draws ledger lines for
            // whatever note it is handed even when the note itself is hidden.
            // The middle line needs none, so a rest is an empty staff.
            StaffView(note: drawn ?? Note.named(model.clef == .bass ? "D3" : "B4") ?? Note.all[0], clef: model.clef, revealNote: drawn != nil)
                .frame(maxWidth: .infinity)

            VStack(spacing: 6) {
                if let beat = player.countInBeat {
                    Text("\(beat)")
                        .scaledFont(40, .bold, design: .rounded)
                        .foregroundStyle(Theme.gold)
                        .monospacedDigit()
                    Text("count in")
                        .scaledFont(12)
                        .foregroundStyle(Theme.textDim)
                } else if let beat = player.currentBeat, let rest = restBeingCounted {
                    // Through a bar of rest nothing on the screen moves, and a
                    // screen that sits still for 30 seconds looks broken. So it
                    // counts, the way the count-in does and the way a player
                    // does in their head: the beat large, the bar under it.
                    Text("\(beat)")
                        .scaledFont(40, .bold, design: .rounded)
                        .foregroundStyle(beat == 1 ? Theme.gold : Theme.text)
                        .monospacedDigit()
                    Text(restLabel(rest, sounding: player.currentMeasure))
                        .scaledFont(12)
                        .foregroundStyle(Theme.textDim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else {
                    Text(name)
                        .scaledFont(30, .bold, design: .rounded)
                        .foregroundStyle(event?.outOfRangeName == nil ? Theme.gold : Theme.textDim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    // "?" says the horn has no fingering for the note. A part
                    // this horn does not read shows no valves on purpose (#73),
                    // so it is blank, as the web screen is.
                    ValveView(fingering: fingering ?? (event?.hasPitch == true && model.readsClef(prefs.instrument) ? "?" : " "), diameter: 28)
                }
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

    /// The row of whole-bar rest the player is inside, if it is inside one.
    /// A quarter rest in a bar of notes is not counted this way: the notes
    /// around it are already moving, and a digit flashing up between them
    /// would be read as a fingering.
    private var restBeingCounted: PartModel.Row? {
        guard let bar = player.currentMeasure, let row = model.row(holding: bar), row.isRest else { return nil }
        return row
    }

    private func summary(_ score: Score) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.describe(score))
                .scaledFont(13, .semibold)
                .foregroundStyle(Theme.text)
            // Said out loud: repeats and endings (#46) and the jumps (#48)
            // are followed, read off the PDF a notation program made. On a
            // picture page the jump words are not read, and a student who is
            // not told will think the app lost its place at the D.S.
            Text(score.fromPictures
                 ? "Plays repeats and 1st and 2nd endings. On a picture of the page, D.S., D.C. and codas are not read: take those from the page."
                 : "Plays repeats, 1st and 2nd endings, D.S. and D.C., the coda and Fine, the way the band does.")
                .scaledFont(12)
                .foregroundStyle(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)

            // A jump the page prints and the app does not play, said in gold
            // like the other things a student must take from the page (#64).
            ForEach(model.jumpsNotTaken, id: \.self) { note in
                Text(note)
                    .scaledFont(12, .semibold)
                    .foregroundStyle(Theme.gold)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !score.suspectMeasures.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.red)
                    // The whole point of the bar check: a rhythm the reader is
                    // not sure of is marked, not played as if it were right.
                    // One key with a plural rule in the catalog (#67), not
                    // "bar does" and "bars do" glued in by hand.
                    Text("\(score.suspectMeasures.count) bars do not add up and are outlined in red. The rhythm there may be wrong, so trust the page over the app.")
                        .scaledFont(12)
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    // MARK: - Controls

    /// Only what is set once per sitting lives up here. Tempo, count in and
    /// loop are changed between every run of a hard passage, so they are
    /// pinned with the transport where a thumb already is.
    private func controls(_ score: Score) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // Both views carry this, so either can lead back to the other
            // (#43). A chart the reader placed no lines for has only names.
            if !score.systems.isEmpty {
                section("Show") {
                    HStack(spacing: 8) {
                        chip("The page", selected: prefs.partView == .music) { show(.music) }
                        chip("Note names", selected: prefs.partView == .names) { show(.names) }
                    }
                }
            }

            if model.voiceCount > 1 {
                section("Which line") {
                    HStack(spacing: 8) {
                        ForEach(model.voiceChoices) { choice in
                            chip(choice.label, selected: model.voice == choice.voice) {
                                player.stop()
                                model.voice = choice.voice
                            }
                        }
                    }
                }
            }

            range

            section("Sound") {
                HStack(spacing: 8) {
                    ForEach(PartRoom.allCases) { room in
                        // No stop: the room is changed while it plays, which
                        // is the only way to hear what the choice does.
                        chip(room.label, selected: prefs.partRoom == room) {
                            prefs.partRoom = room
                            player.room = room
                        }
                    }
                }
                // Says whose pitch this is. A part played for the wrong horn
                // is a fourth or more out against the student, and nothing
                // else on this screen would tell them why (#24).
                // A part this horn does not read says which horns do (#73).
                if let note = model.clefNote(for: prefs.instrument) {
                    Text(note)
                        .scaledFont(12)
                        .foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Played at the pitch your \(prefs.instrument.inSentence) makes, so you can play along. Change the instrument at the top of this screen.")
                        .scaledFont(12)
                        .foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    private func show(_ mode: PartViewMode) {
        guard prefs.partView != mode else { return }
        player.stop()
        prefs.partView = mode
        Log.score.info("[CARD] showing \(mode == .music ? "the page" : "note names", privacy: .public)")
    }

    private var tempo: some View {
        let shown = model.tempo(unprinted: prefs.partTempo)
        return HStack(spacing: 6) {
            stepButton("minus", label: "Slower by 5", size: 40) { nudgeTempo(-5) }
            // A tap goes back to the page's tempo. Only a button once the
            // student has moved off it, so a tap on "as printed" does nothing
            // it could be mistaken for.
            Button { backToThePage() } label: {
                VStack(spacing: 0) {
                    Text("\(shown)")
                        .scaledFont(22, .bold, design: .rounded)
                        .foregroundStyle(Theme.gold)
                        .monospacedDigit()
                    // Says what the number counts, since 120 means something
                    // different in 6/8 than in 4/4.
                    Text(model.pulseLabel)
                        .scaledFont(9, .semibold)
                        .foregroundStyle(Theme.textDim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    // Whose number it is (#41). A chart that prints no tempo
                    // has nothing here, and the number is the student's own.
                    if let printed = model.printedTempo {
                        Text(model.isAtPageTempo ? "as printed" : "page \(printed)")
                            .scaledFont(9, .semibold)
                            .foregroundStyle(model.isAtPageTempo ? Theme.textDim : Theme.gold)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .frame(width: 74)
            }
            .buttonStyle(.plain)
            // Not `.disabled`: that greys the number out, and the number at
            // the page's tempo is the one most worth reading.
            .allowsHitTesting(model.printedTempo != nil && !model.isAtPageTempo)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tempoDescription(shown))
            .accessibilityHint(model.printedTempo == nil || model.isAtPageTempo ? "" : "Tap to go back to the tempo on the page")
            stepButton("plus", label: "Faster by 5", size: 40) { nudgeTempo(5) }
        }
    }

    private func tempoDescription(_ shown: Int) -> String {
        let base = String(localized: "Tempo \(shown) \(model.pulseLabel) per minute")
        guard let printed = model.printedTempo else { return base }
        return model.isAtPageTempo
            ? String(localized: "\(base), as printed")
            : String(localized: "\(base), the page says \(printed)")
    }

    private func nudgeTempo(_ delta: Int) {
        player.stop()
        if model.printedTempo != nil {
            model.nudgeTempo(by: delta)
        } else {
            prefs.partTempo = min(220, max(40, prefs.partTempo + delta))
        }
    }

    private func backToThePage() {
        player.stop()
        model.backToThePage()
    }

    private var range: some View {
        section("Bars") {
            HStack(spacing: 8) {
                barStepper("From", earlier: "Start one bar earlier", later: "Start one bar later", value: model.from) { model.moveFrom(by: $0); player.stop() }
                barStepper("To", earlier: "End one bar earlier", later: "End one bar later", value: model.to) { model.moveTo(by: $0); player.stop() }
            }
            // Said out loud, because a range that quietly starts at bar 16
            // looks like the reader lost the first page.
            if model.barsSkippedBeforeEntrance > 0 {
                // Two sentences, two keys: the second carries the plural.
                (Text("Starts at bar \(model.from), where you come in.") + Text(" ")
                 + Text("\(model.barsSkippedBeforeEntrance) bars of rest before it."))
                    .scaledFont(12, .semibold)
                    .foregroundStyle(Theme.gold)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let repeats = model.repeatNote {
                Text(repeats)
                    .scaledFont(12, .semibold)
                    .foregroundStyle(Theme.gold)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                Text("Tap a note to hear it, hold it to check yourself. Tap a bar number to start there, hold it to end there.")
                    .scaledFont(12)
                    .foregroundStyle(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if !model.isWholePart {
                    Button {
                        player.stop()
                        model.selectWholePart()
                    } label: {
                        Text("Whole part")
                            .scaledFont(12, .semibold)
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6).frame(minHeight: 30)
                            .background(Theme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // The spoken labels are whole sentences of their own, not "\(title) one
    // bar earlier", because a translation cannot be glued together (#67).
    private func barStepper(_ title: LocalizedStringResource, earlier: LocalizedStringResource,
                            later: LocalizedStringResource, value: Int, move: @escaping (Int) -> Void) -> some View {
        barStepperRow(title, earlier: earlier, later: later, value: value, move: move).controlTextCap()
    }

    private func barStepperRow(_ title: LocalizedStringResource, earlier: LocalizedStringResource,
                               later: LocalizedStringResource, value: Int, move: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 6) {
            stepButton("minus", label: earlier, size: 36) { move(-1) }
            VStack(spacing: 0) {
                Text(String(localized: title).localizedUppercase)
                    .scaledFont(10, .semibold)
                    .foregroundStyle(Theme.textDim)
                Text("\(value)")
                    .scaledFont(17, .bold, design: .rounded)
                    .foregroundStyle(Theme.text)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity)
            stepButton("plus", label: later, size: 36) { move(1) }
        }
        .padding(6)
        .background(Theme.surface.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    // MARK: - Bars

    private var bars: some View {
        let current = model.eventIDs(inSlot: player.currentSlot)
        return LazyVStack(spacing: 6) {
            ForEach(model.rows) { row in
                barRow(row, current: current)
                    .id(row.id)
            }
        }
    }

    private func barRow(_ row: PartModel.Row, current: Set<UUID>) -> some View {
        let inRange = row.last >= model.from && row.first <= model.to
        // The bar sounding now, when it is one of this row's.
        let sounding = player.currentMeasure.flatMap { row.first <= $0 && $0 <= row.last ? $0 : nil }
        return HStack(alignment: .top, spacing: 8) {
            VStack(spacing: 2) {
                Text(row.shownLabel)
                    .scaledFont(12, .bold, design: .rounded)
                    .monospacedDigit()
                    .foregroundStyle(row.isSuspect ? Theme.red : Theme.textDim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if row.isSuspect {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .scaledFont(10)
                        .foregroundStyle(Theme.red)
                }
            }
            // Drawn as a key, because it is one now: the notes beside it
            // answer a tap themselves, so this is what moves the range.
            .frame(width: 44, height: 42)
            .background(Theme.surface.opacity(0.6))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

            if row.isRest {
                Text(restLabel(row, sounding: sounding))
                    .scaledFont(12, sounding == nil ? .regular : .semibold)
                    .monospacedDigit()
                    .foregroundStyle(sounding == nil ? Theme.textDim : Theme.gold)
                    .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
            } else {
                FlowLayout(spacing: 6) {
                    ForEach(row.entries) { entry in
                        noteChip(entry, playing: current.contains(entry.id))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // The notes belong to the notes. A tap that lands in the gap
                // between two of them was aimed at one of them, and letting it
                // through to the row would move the start of the range under
                // a student who only wanted to hear a pitch.
                .contentShape(Rectangle())
                .onTapGesture {}
                .onLongPressGesture {}
            }
        }
        .padding(8)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(row.isSuspect ? Theme.red.opacity(0.8) : (sounding != nil && row.isRest ? Theme.goldDim : Theme.cardBorder),
                        lineWidth: row.isSuspect ? 1.5 : 1)
        )
        .opacity(inRange ? 1 : 0.4)
        .contentShape(Rectangle())
        .onTapGesture {
            player.stop()
            model.start(at: row.first)
        }
        .onLongPressGesture {
            player.stop()
            model.end(at: row.last)
        }
        // Contained and not combined: each note is its own thing to press now,
        // and one element for the whole bar would hide them from VoiceOver.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(row.first == row.last ? Text("Bar \(row.first)") : Text("Bars \(row.first) to \(row.last)"))
        .accessibilityHint("Tap the bar number to start here, hold it to end here")
    }

    /// Open the note check on one note.
    ///
    /// Everything that makes a sound is stopped first, the metronome included.
    /// That screen turns the microphone on, and a click in the room is a pitch
    /// as far as a microphone is concerned.
    private func check(_ entry: PartTimeline.Entry) {
        // A part this horn does not read has no valves to show and no pitch
        // of this horn's to listen for (#73), so a hold sounds the note the
        // way a tap does.
        guard model.readsClef(prefs.instrument) else {
            Log.score.info("[PART] no note check: the part is in \(model.clef.rawValue, privacy: .public) clef and the \(prefs.instrument.rawValue, privacy: .public) does not read it")
            hear(entry)
            return
        }
        guard let frequency = model.pick(entry) else { return }
        player.stop()
        if metronome.isRunning {
            Log.score.info("[PART] stopping the metronome for the note check")
            metronome.stop(reason: "noteCheck")
        }
        if showingCards { OrientationLock.set(.portrait, reason: "note check opened") }
        let name = entry.event.writtenName
        Log.score.info("[PART] checking \(name, privacy: .public) in bar \(entry.event.measure, privacy: .public)")
        checking = NoteCheckTarget(
            id: entry.id,
            check: NoteCheck(writtenName: name, writtenFrequency: frequency, instrument: prefs.instrument),
            drawn: Note.spelled(name) ?? entry.event.note,
            fingering: Fingering.value(for: name, on: prefs.instrument))
    }

    /// Sound one note and leave it on the staff.
    ///
    /// At the pitch the horn makes for it, the same as the part and the same
    /// as "Hear it" on the note check (#24). Three sounds for one written
    /// note used to come out at two different pitches.
    private func hear(_ entry: PartTimeline.Entry) {
        // A clap is heard as a clap (#53), and there is nothing to check it
        // against, so holding one does nothing.
        if entry.event.isClap {
            model.pickClap(entry)
            player.room = prefs.partRoom
            player.clap(volume: prefs.volume)
            return
        }
        guard model.pick(entry) != nil, let frequency = model.soundingFrequency(of: entry, on: prefs.instrument) else { return }
        player.room = prefs.partRoom
        player.sound(frequency: frequency, volume: prefs.volume,
                     brightnessFloor: NoteCheck.referenceBrightnessFloor)
    }

    /// Counting rests is half of playing a part, and it is the half a student
    /// loses their place in. A long rest counts its bars as they go by, the
    /// way a player counts them: "5 of 15".
    private func restLabel(_ row: PartModel.Row, sounding: Int?) -> String {
        let bars = row.last - row.first + 1
        guard bars > 1 else { return String(localized: "rest") }
        guard let sounding else { return String(localized: "rest for \(bars) bars") }
        return String(localized: "rest, bar \(sounding - row.first + 1) of \(bars)")
    }

    private func noteChip(_ entry: PartTimeline.Entry, playing: Bool) -> some View {
        let event = entry.event
        let outOfRange = event.outOfRangeName != nil
        let fingering = event.isRest || !model.readsClef(prefs.instrument) ? nil : Fingering.value(for: event.writtenName, on: prefs.instrument).map(Fingering.shown)
        let picked = !playing && model.picked?.id == entry.id
        return VStack(spacing: 1) {
            Text(event.isClap ? String(localized: "clap") : event.isRest ? String(localized: "rest") : prefs.noteNaming.show(event.writtenName))
                .scaledFont(13, .semibold)
                .foregroundStyle(playing ? Color.black : (event.isRest || outOfRange ? Theme.textDim : Theme.text))
            // A pitch outside the chart still sounds, and still shows its
            // name. It has no fingering to give, and says so plainly: an
            // empty space would read as "open".
            Text(event.hasPitch ? (fingering ?? String(localized: "n/a", comment: "No fingering for this note")) : " ")
                .scaledFont(10, .semibold)
                .foregroundStyle(playing ? Color.black.opacity(0.65) : (outOfRange ? Theme.textDim : Theme.goldDim))
        }
        // Wider for longer notes, so the row has the rhythm's shape without
        // drawing notation the reader would then have to get right.
        .frame(width: model.chipWidth(for: entry), height: 42)
        .background(playing ? Theme.gold : Theme.surface.opacity(event.isRest ? 0.5 : 1))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        // Outlined and not filled: filled gold means "sounding now in the
        // run", and a note that was tapped is on the staff but not moving.
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Theme.gold, lineWidth: 2)
                .opacity(picked ? 1 : 0)
        )
        .contentShape(Rectangle())
        .onTapGesture { hear(entry) }
        .onLongPressGesture { check(entry) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(event.isClap ? String(localized: "Hand clap") : event.isRest ? String(localized: "Rest")
                            : String(localized: "\(prefs.noteNaming.show(event.writtenName)), \(fingering ?? String(localized: "no fingering"))"))
        .accessibilityHint(event.isClap ? Text("Tap to hear it") : event.isRest ? Text(verbatim: "") : Text("Tap to hear it, hold to check yourself against it"))
        .accessibilityAddTraits(event.isRest ? [] : .isButton)
    }

    // MARK: - Transport

    private var transport: some View { transportRow.controlTextCap() }

    private var transportRow: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                tempo
                chip("Count in", selected: prefs.partCountIn) {
                    player.stop()
                    prefs.partCountIn.toggle()
                }
                chip("Loop", selected: model.loop) {
                    player.stop()
                    model.loop.toggle()
                }
            }
            playAndStop
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(Theme.bg)
    }

    private var playAndStop: some View {
        HStack(spacing: 10) {
            Button(action: play) {
                transportLabel(model.loop ? "Play loop" : "Play", systemImage: "play.fill", prominent: true)
            }
            .buttonStyle(.plain)
            .disabled(player.isPlaying)
            .opacity(player.isPlaying ? 0.5 : 1)

            Button { player.stop() } label: {
                transportLabel("Stop", systemImage: "stop.fill", prominent: false)
            }
            .buttonStyle(.plain)
        }
    }

    private func transportLabel(_ title: LocalizedStringResource, systemImage: String, prominent: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
            Text(title)
        }
        .scaledFont(15, .bold)
        .foregroundStyle(prominent ? Color.black : Theme.text)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6).frame(minHeight: 50)
        .background(prominent ? Theme.gold : Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Small pieces, in the Metronome tab's shapes

    private func section<Content: View>(_ title: LocalizedStringResource, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: title).localizedUppercase)
                .scaledFont(12, .semibold)
                .tracking(0.5)
                .foregroundStyle(Theme.textDim)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chip(_ label: LocalizedStringResource, selected: Bool, action: @escaping () -> Void) -> some View {
        chipRow(label, selected: selected, action: action).controlTextCap()
    }

    private func chipRow(_ label: LocalizedStringResource, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .scaledFont(13, .semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(selected ? Color.black : Theme.textDim)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6).frame(minHeight: 40)
                .background(selected ? Theme.gold : Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func stepButton(_ symbol: String, label: LocalizedStringResource, size: CGFloat = 44,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: .bold))
                .foregroundStyle(Theme.text)
                .frame(width: size, height: size)
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                // Drawn at `size` but hit at 44, Apple's minimum, because this
                // gets pressed with the side of a thumb by someone holding a
                // horn in the other hand.
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Held down, it keeps going. 40 to 220 in fives is a lot of taps.
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }
}

/// What the part screen is showing and what it would play.
///
/// The player knows nothing about bars, voices or ranges. It is handed a
/// timeline and plays it. Everything the student can change lives here, and
/// changing any of it is just a different timeline on the next Play.
@MainActor
final class PartModel: ObservableObject {
    enum State {
        case loading
        case failed(String)
        case ready(Score)
    }

    /// One line of the bar list. Usually one bar; a run of empty bars is one
    /// row, because sixteen rows that each say "rest" are sixteen rows to
    /// scroll past to reach the next note.
    struct Row: Identifiable {
        let first: Int
        let last: Int
        let entries: [PartTimeline.Entry]
        let isRest: Bool
        let isSuspect: Bool

        var id: Int { first }
        var label: String { first == last ? "\(first)" : "\(first) to \(last)" }
        /// `label` in the reader's language (#67); `label` stays the test's.
        var shownLabel: String { first == last ? "\(first)" : String(localized: "\(first) to \(last)") }
    }

    @Published private(set) var state: State = .loading
    @Published private(set) var rows: [Row] = []
    @Published private(set) var from = 1
    @Published private(set) var to = 1
    @Published var loop = false
    @Published var voice: PartVoice = .line(0) {
        didSet { if voice != oldValue { rebuildRows() } }
    }

    private(set) var voiceCount = 1
    /// What the tempo number counts, as it reads under the number.
    private(set) var pulseLabel = "quarter notes"
    /// The student's tempo as a share of the page's (#41). One for the whole
    /// chart rather than a number per section, because PEAK changes tempo
    /// twelve times: a student who slows bar 1 down wants bar 27's "Faster"
    /// slowed by the same amount, not played at the page's 160. Starts at the
    /// page every time a chart opens, which is what Sam asked for.
    @Published private(set) var tempoShare = 1.0
    /// Every bar number the part has, in order. The steppers walk THIS and not
    /// the integers, since a chart is free to skip a number.
    private var barNumbers: [Int] = []
    private var score: Score = .empty
    /// The timeline last handed to the player, kept so a slot number coming
    /// back from it can be turned into the events to light.
    private var playing: PartTimeline?
    private var idsBySlot: [Int: Set<UUID>] = [:]
    private var leadBySlot: [Int: PartTimeline.Entry] = [:]

    /// The note the student tapped to hear. It stays on the staff, with its
    /// valves, until they play the passage or move where it starts: the point
    /// of tapping it was to look at it with the horn up.
    @Published private(set) var picked: PartTimeline.Entry?

    var isWholePart: Bool { from == barNumbers.first && to == barNumbers.last }

    /// The first bar with a note in it, or nil for a part that is all rests.
    private(set) var entrance: Int?

    /// How many bars of rest the range is skipping at the front, when it starts
    /// exactly where the player comes in. Zero otherwise, which is what hides
    /// the line that explains it.
    var barsSkippedBeforeEntrance: Int {
        guard let entrance, from == entrance, let index = barNumbers.firstIndex(of: entrance) else { return 0 }
        return index
    }

    struct VoiceChoice: Identifiable {
        let voice: PartVoice
        let label: LocalizedStringResource
        var id: PartVoice { voice }
    }

    /// "Top" and "Bottom" for the usual two way split, which is how a section
    /// talks about it. Numbers only when there are more lines than that.
    var voiceChoices: [VoiceChoice] {
        let lines = voiceCount == 2
            ? [VoiceChoice(voice: .line(0), label: "Top"), VoiceChoice(voice: .line(1), label: "Bottom")]
            : (0..<voiceCount).map { VoiceChoice(voice: .line($0), label: "Line \($0 + 1)") }
        return lines + [VoiceChoice(voice: .all, label: voiceCount == 2 ? "Both" : "All")]
    }

    // MARK: - Loading

    func load(_ chart: Chart) async {
        let url = chart.url
        // Off the main thread: a four page chart is a few thousand glyphs and
        // paths to walk, and a frozen screen right after picking a file reads
        // as the app having crashed.
        let result = await Task.detached(priority: .userInitiated) {
            Result { try ScoreImporter.readOrThrow(url: url) }
        }.value

        switch result {
        case .success(let score):
            adopt(score)
        case .failure(let error):
            state = .failed(Self.message(for: error))
        }
    }

    /// Take a score that has already been read. Split from `load` so the bar
    /// list and the range can be tested on a score built by hand, with rests
    /// and flagged bars in it that no committed fixture has.
    func adopt(_ score: Score) {
        self.score = score
        voiceCount = max(1, score.voiceCount)
        pulseLabel = Self.pulsePlural(Pulse.of(score.timeSignature))
        tempoShare = 1
        barNumbers = score.pageBars
        // Open where the player comes in, not at bar 1. A horn part routinely
        // sits out the first phrase, and a student alone with a phone has no
        // band to count against: Sam's opener starts with fifteen bars of rest,
        // which was 36 seconds of nothing after the count-in and read as the
        // app having broken. "Whole part" still goes back to bar 1.
        entrance = score.events
            .first { PartTimeline.frequency(of: $0) != nil }
            .map(\.measure)
            .flatMap { barNumbers.contains($0) ? $0 : nil }
        from = entrance ?? barNumbers.first ?? 1
        to = barNumbers.last ?? 1
        rebuildRows()
        state = .ready(score)

        if let entrance {
            Log.score.info("[PART] \(self.barNumbers.count, privacy: .public) bars, opening at bar \(entrance, privacy: .public), the first with a note in it")
        } else {
            // Nothing to skip to. Shown whole, so the student sees a page of
            // rests and not an empty range.
            Log.score.error("[PART] \(self.barNumbers.count, privacy: .public) bars and not one note in them, opening at bar \(self.from, privacy: .public)")
        }
    }

    /// One sentence per failure, each sending the student somewhere different.
    static func message(for error: Error) -> String {
        switch error as? ImportError {
        // A picture of a page is read now (#49), so the advice is what IS
        // read, not to go and find the notation program's file: a student
        // handed an ePrint has no other way to get it.
        case .noReadableNotation:
            return String(localized: "This file has no music in it the app can find. It reads the PDF a notation program made, an ePrint, a scan, or a photo of a printed page.")
        // A photo is read now (#98), so this is the sentence a bad photo
        // gets, and it says how to take a better one.
        case .noStaffFound:
            return String(localized: "Could not find a staff on this page. If it is a photo, lay the page flat in good light, fill the picture with the music, hold still and take it again.")
        case .cannotOpenFile, .none:
            return String(localized: "Could not open that file. If it lives in OneDrive, mark it Available Offline there and try again.")
        }
    }

    func describe(_ score: Score) -> String {
        // Each part is its own key with its own plural rule (#67); the commas
        // between them are the same in all three languages.
        let key: String
        switch score.keySignature {
        case 0: key = String(localized: "no sharps or flats")
        case let sharps where sharps > 0: key = String(localized: "\(sharps) sharps")
        default: key = String(localized: "\(-score.keySignature) flats")
        }
        let count = barNumbers.count
        // The opening tempo goes with the meter and the key, so a student can
        // see the page was read. Only the opening one: the number by the play
        // button follows where the range starts.
        let tempo = score.tempos.first.map { ", \(Self.metronomeMark($0))" } ?? ""
        return "\(String(localized: "\(count) bars")), \(score.timeSignature.beats)/\(score.timeSignature.unit), \(key)\(tempo)"
    }

    /// "♩ = 120" for the notes the system font draws, and words for the
    /// rest, so a dotted half is never shown as a quarter.
    static func metronomeMark(_ mark: TempoChange) -> String {
        switch mark.noteQuarters {
        case 1: return "\u{2669} = \(mark.printed)"
        case 1.5: return "\u{2669}. = \(mark.printed)"
        case 0.5: return "\u{266A} = \(mark.printed)"
        default: return String(localized: "\(mark.printed) a minute")
        }
    }

    // MARK: - The bar list

    private func rebuildRows() {
        // The rows are about to be made again, out of new entries. A pick from
        // the old ones would name a note that may not be in this line at all.
        picked = nil
        guard let first = barNumbers.first, let last = barNumbers.last else { rows = []; return }
        // Laid out at a fixed tempo. Only the order and the grouping are used
        // here, and neither depends on how fast it goes.
        let whole = PartTimeline(score: score, voice: voice, measures: first...last, bpm: 60)
        let byBar = Dictionary(grouping: whole.entries, by: \.event.measure)

        var rows: [Row] = []
        for number in barNumbers {
            let entries = byBar[number] ?? []
            let isRest = entries.allSatisfy(\.event.isRest)
            let isSuspect = score.suspectMeasures.contains(number)
            // A flagged bar is never folded into a run, even an empty one. It
            // is flagged because the reader is unsure what is in it.
            if isRest, !isSuspect, let previous = rows.last, previous.isRest, !previous.isSuspect {
                rows[rows.count - 1] = Row(first: previous.first, last: number,
                                           entries: previous.entries + entries,
                                           isRest: true, isSuspect: false)
            } else {
                rows.append(Row(first: number, last: number, entries: entries,
                                isRest: isRest, isSuspect: isSuspect))
            }
        }
        self.rows = rows
    }

    func row(holding measure: Int) -> Row? {
        rows.first { $0.first <= measure && measure <= $0.last }
    }

    /// A quarter note is the narrowest a name and a fingering fit in, and a
    /// whole note is not allowed to take the row by itself.
    func chipWidth(for entry: PartTimeline.Entry) -> CGFloat {
        let quarters = entry.event.durationBeats * 4 / Double(score.beatUnit(of: entry.event.measure))
        return min(112, max(40, 26 + 18 * quarters))
    }

    // MARK: - Tempo

    /// The tempo the page prints for the bar the range starts on, counted in
    /// the chart's pulse, or nil when the page prints none the reader could
    /// read. Before a chart's first mark, the first mark is the tempo.
    var printedTempo: Int? {
        guard let mark = score.tempo(at: from) ?? score.tempos.first else { return nil }
        return Int((mark.quartersPerMinute / Pulse.of(score.timeSignature).quarters).rounded())
    }

    var isAtPageTempo: Bool { abs(tempoShare - 1) < 1e-9 }

    /// The number to show and to play the range from. `unprinted` is the
    /// student's own number, which is all there is on a chart with no mark.
    func tempo(unprinted: Int) -> Int {
        guard let printed = printedTempo else { return unprinted }
        return min(300, max(20, Int((Double(printed) * tempoShare).rounded())))
    }

    /// Five a minute either way from what is shown, kept as a share of the
    /// page so the rest of the chart's tempos move with it.
    func nudgeTempo(by delta: Int) {
        guard let printed = printedTempo else { return }
        let next = min(300, max(20, tempo(unprinted: printed) + delta))
        tempoShare = Double(next) / Double(printed)
        Log.score.info("[PART] tempo \(next, privacy: .public) at bar \(self.from, privacy: .public), \(Int((self.tempoShare * 100).rounded()), privacy: .public)% of the page's \(printed, privacy: .public)")
    }

    func backToThePage() {
        tempoShare = 1
        Log.score.info("[PART] back to the page's tempo, \(self.printedTempo ?? 0, privacy: .public) at bar \(self.from, privacy: .public)")
    }

    // MARK: - The range

    func start(at bar: Int) {
        from = bar
        if to < from { to = barNumbers.last ?? bar }
        picked = nil
    }

    func end(at bar: Int) {
        to = bar
        if from > to { from = barNumbers.first ?? bar }
    }

    func moveFrom(by step: Int) {
        guard let moved = neighbour(of: from, by: step), moved <= to else { return }
        from = moved
        picked = nil
    }

    func moveTo(by step: Int) {
        guard let moved = neighbour(of: to, by: step), moved >= from else { return }
        to = moved
    }

    func selectWholePart() {
        from = barNumbers.first ?? 1
        to = barNumbers.last ?? 1
        picked = nil
    }

    // MARK: - One note

    /// Put a tapped note on the staff and hand back the pitch to sound.
    ///
    /// Nil for a rest, which leaves whatever was showing alone: there is
    /// nothing to hear and nothing to finger.
    @discardableResult
    func pick(_ entry: PartTimeline.Entry) -> Double? {
        guard let frequency = entry.frequency else { return nil }
        picked = entry
        Log.score.info("[PART] picked \(entry.event.writtenName, privacy: .public) in bar \(entry.event.measure, privacy: .public)")
        return frequency
    }

    /// A tapped clap is outlined like a tapped note (#53), and has no pitch
    /// for `pick` to hand back.
    func pickClap(_ entry: PartTimeline.Entry) {
        picked = entry
        Log.score.info("[CLAP] picked a clap in bar \(entry.event.measure, privacy: .public)")
    }

    /// What a tapped note sounds at on `instrument`. Nil for a rest.
    func soundingFrequency(of entry: PartTimeline.Entry, on instrument: Instrument) -> Double? {
        entry.frequency.map(soundingHorn(for: instrument).sounding)
    }

    private func neighbour(of bar: Int, by step: Int) -> Int? {
        guard let index = barNumbers.firstIndex(of: bar) else { return nil }
        let moved = index + step
        return barNumbers.indices.contains(moved) ? barNumbers[moved] : nil
    }

    // MARK: - Playing

    /// The bars Play plays, in the order it plays them (#46): the range cut
    /// out of the performance, so a range over a repeat goes round it.
    var playedBars: [Int] { PlayOrder.slice(score.playOrder, from: from, to: to, toEnd: to == barNumbers.last) }

    /// "Takes the repeat: 7 to 38, 7 to 36, 39 to 42", or nil when the range
    /// plays as printed. Said, because the card turning back to bar 7 in the
    /// middle of a run looks like the app losing its place.
    var repeatNote: String? {
        let bars = playedBars
        guard zip(bars, bars.dropFirst()).contains(where: { $1 < $0 }) else { return nil }
        // Named for the jump when the range takes one (#48), since "the
        // repeat" for a D.S. al Coda is not what the page calls it.
        let runs = Self.shownRuns(bars)
        if let jump = jumpTaken { return String(localized: "Takes the \(jump): \(runs).") }
        return String(localized: "Takes the repeat: \(runs).")
    }

    /// "D.S. al Coda" when the range takes a jump, nil otherwise. The jump's
    /// own words are Italian on every page, so they are never translated.
    var jumpTaken: String? {
        let bars = playedBars
        guard let bar = bars.first(where: { score.repeats.jumps[$0] != nil }), let sign = score.repeats.jumps[bar],
              bars.lastIndex(of: bar) != bars.count - 1 else { return nil }
        let back = sign.back == .daCapo ? "D.C." : "D.S."
        let until = sign.until == .coda ? " al Coda" : sign.until == .fine ? " al Fine" : ""
        return back + until
    }

    /// A jump the page prints that is NOT played, said on the screen (#64).
    /// `PlayOrder` will not guess where a D.S. goes when no sign was read, and
    /// plays on past a To Coda with no coda after it; both were only in the
    /// log, while the screen said the jumps are followed.
    var jumpsNotTaken: [String] {
        let repeats = score.repeats
        var notes: [String] = []
        for bar in repeats.jumps.keys.sorted() where repeats.jumps[bar]?.back == .dalSegno && repeats.segno == nil {
            notes.append(String(localized: "The D.S. in bar \(bar) is not played: no sign was found on the page to go back to. Take it from the page."))
        }
        if let toCoda = repeats.toCoda, repeats.coda.map({ $0 <= toCoda }) ?? true {
            notes.append(String(localized: "The To Coda in bar \(toCoda) is not played: no coda was found after it. Take it from the page."))
        }
        return notes
    }

    /// "1 to 8, 3 to 6" in the reader's language. `PlayOrder.runs` stays in
    /// English: it is the log's, and the web check compares it.
    static func shownRuns(_ bars: [Int]) -> String {
        PlayOrder.runPairs(bars).map { $0.0 == $0.1 ? "\($0.0)" : String(localized: "\($0.0) to \($0.1)") }
            .joined(separator: ", ")
    }

    /// The beat the tempo counts, plural, for "100 quarter notes".
    static func pulsePlural(_ pulse: Pulse) -> String {
        switch pulse.quarters {
        case 2: return String(localized: "half notes")
        case 1.5: return String(localized: "dotted quarters")
        case 0.5: return String(localized: "eighth notes")
        case 0.25: return String(localized: "sixteenth notes")
        default: return String(localized: "quarter notes")
        }
    }

    /// The clef the part is printed in (#73). The staff draws in it, whatever
    /// horn is selected: a tuba's Bb1 on a treble staff is off the drawing.
    var clef: Clef { score.clef }

    /// Whether `instrument` reads this part's clef (#73). When it does not,
    /// the part plays as printed and shows no valves: a mellophone's valves
    /// for a tuba's concert pitch, or a tuba's for a mellophone's written
    /// one, name the wrong note to a student who believes them.
    func readsClef(_ instrument: Instrument) -> Bool { score.clef == instrument.clef }

    /// The horn the part is HEARD for. The selected one when it reads the
    /// part's clef. When it does not, a horn at concert pitch, so the part
    /// plays as printed: a bass clef part is written at concert pitch, and
    /// played for a mellophone it came out a fifth under the page (Bb1 as
    /// Eb1, measured 2026-11-06). The tuba is that horn because its sounding
    /// pitch IS the page, and a timeline with a horn keeps the filter open
    /// (`PartTimeline.brightnessFloor`), which a low part needs on a phone.
    func soundingHorn(for instrument: Instrument) -> Instrument {
        readsClef(instrument) || instrument.transpositionSemitones == 0 ? instrument : .tuba
    }

    /// The line that says which horns read this part, nil when the selected
    /// one does.
    func clefNote(for instrument: Instrument) -> String? {
        guard !readsClef(instrument) else { return nil }
        switch score.clef {
        case .bass:
            return String(localized: "This part is in bass clef, for the tuba or Euphonium B.C. It plays as printed, with no valves shown. Change the instrument at the top of this screen to see them.")
        case .treble:
            return String(localized: "This part is in treble clef, for the mellophone, horn, trumpet or Euphonium T.C. It plays as printed, with no valves shown. Change the instrument at the top of this screen to see them.")
        }
    }

    /// The timeline for what is selected right now, remembered so the
    /// player's slot numbers can be read back.
    ///
    /// `instrument` has no default on purpose. This is the timeline that is
    /// HEARD, and one built without an instrument plays the page a fifth
    /// above a mellophone (#24).
    func prepare(bpm: Int, instrument: Instrument) -> PartTimeline? {
        guard from <= to, !barNumbers.isEmpty else { return nil }
        let bars = playedBars
        let horn = soundingHorn(for: instrument)
        if horn != instrument {
            Log.score.info("[PART] a \(self.score.clef.rawValue, privacy: .public) clef part on the \(instrument.rawValue, privacy: .public), played as printed")
        }
        let timeline = PartTimeline(score: score, voice: voice, bars: bars, bpm: Double(bpm),
                                    sounding: horn)
        Log.score.info("[PART] prepared bars \(self.from, privacy: .public) to \(self.to, privacy: .public) for \(instrument.rawValue, privacy: .public), \(horn.transpositionSemitones, privacy: .public) semitones under the page")
        if repeatNote != nil {
            Log.score.info("[REPEAT] playing \(bars.count, privacy: .public) bars with the repeats: \(PlayOrder.runs(bars), privacy: .public)")
        }
        picked = nil
        playing = timeline
        idsBySlot = Dictionary(grouping: timeline.entries, by: \.slot).mapValues { Set($0.map(\.id)) }
        leadBySlot = Dictionary(timeline.entries.map { ($0.slot, $0) }) { first, _ in first }
        return timeline
    }

    /// What a tap on the card may land on (#43): the notes of the line that
    /// is selected, the same ones the bar list shows. Every voice's heads are
    /// on the page, but only these have a row to sound and check.
    var tappableEvents: [ScoreEvent] { rows.flatMap(\.entries).map(\.event) }

    func eventIDs(inSlot slot: Int?) -> Set<UUID> {
        slot.flatMap { idsBySlot[$0] } ?? []
    }

    /// The entry to show on the staff: the one sounding, or with nothing
    /// playing, the note the student tapped, or failing that the first note
    /// Play would start on.
    func entry(inSlot slot: Int?) -> PartTimeline.Entry? {
        if let slot, let entry = leadBySlot[slot] { return entry }
        if let picked { return picked }
        return rows.first { $0.last >= from }?.entries.first { $0.event.measure >= from }
    }
}

/// A printable file of lyre cards, while the share sheet is up (#43).
struct PrintedCards: Identifiable {
    let url: URL
    var id: String { url.path }
}

/// The system share sheet: AirPrint, Save to Files, AirDrop. The app sends
/// nothing anywhere itself; where the file goes is the student's choice.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

extension ScoreEvent {
    /// The event as the screen names it (#67): "Clap", "Rest" or the note in
    /// the student's naming. `displayName` stays English for the logs.
    func shownName(_ naming: NoteNaming) -> String {
        isClap ? String(localized: "Clap") : isRest ? String(localized: "Rest") : naming.show(writtenName)
    }
}
