import SwiftUI

struct DrillView: View {
    @EnvironmentObject private var prefs: Preferences
    @StateObject private var model = DrillModel()
    @ObservedObject private var record = GameRecord.shared
    @State private var game: NoteGame?
    /// Room for "Sol♯4" at the default size, growing with the text.
    @ScaledMetric(relativeTo: .footnote) private var answerWidth: CGFloat = 50

    var body: some View {
        PageScaffold(title: "Note Recognition Drill", subtitle: "See a note, name it") {
            GamesCard(record: record) { game = $0 }

            VStack(spacing: 16) {
                // The question first (#115). It was under the switches and the
                // score, half way down the screen.
                StaffView(note: model.question, clef: prefs.instrument.clef)
                feedback
                answerGrid
                Button {
                    model.skip()
                } label: {
                    Text("Skip")
                        .scaledFont(14, .bold)
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6).frame(minHeight: 44)
                        .background(Theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                stats
                options
            }
            .card()

            Button {
                model.reset()
            } label: {
                Text("Reset Score")
                    .scaledFont(14, .semibold)
                    .foregroundStyle(Theme.red)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6).frame(minHeight: 44)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(Theme.cardBorder, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
        }
        .onAppear {
            model.bind(prefs)
            #if DEBUG
            // -startTab drill -openGame blitz, once per launch.
            if !Self.didAutoOpen, let name = UserDefaults.standard.string(forKey: "openGame") {
                Self.didAutoOpen = true
                game = NoteGame(rawValue: name)
            }
            #endif
        }
        .fullScreenCover(item: $game) { game in
            GameView(kind: game, tone: model.tone, record: record)
                .environmentObject(prefs)
                .preferredColorScheme(.dark)
        }
        .onChange(of: prefs.instrument) { _, _ in model.answersChanged() }
        // The answers are the practice range, so a range moved on the Trainer
        // could leave a question here with no right answer to tap (#115).
        .onChange(of: prefs.range.map(\.name)) { _, _ in model.answersChanged() }
    }

    #if DEBUG
    private static var didAutoOpen = false
    #endif

    private var options: some View {
        VStack(spacing: 8) {
            toggle("Include sharps", $model.includeSharps)
            toggle("Include flats", $model.includeFlats)
            toggle("Play audio", $model.playAudio)
        }
    }

    private func toggle(_ title: LocalizedStringResource, _ binding: Binding<Bool>) -> some View {
        Toggle(isOn: binding) {
            Text(title)
                .scaledFont(14)
                .foregroundStyle(Theme.text)
        }
        .tint(Theme.gold)
    }

    private var stats: some View {
        // Four across, or two by two once the words no longer fit: at a large
        // text size "Accuracy" broke as "Accura / cy" (#66).
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { statCells }
            Grid(horizontalSpacing: 0, verticalSpacing: 10) {
                GridRow { stat("\(model.correct)", "Correct"); stat("\(model.total)", "Total") }
                GridRow { stat(model.accuracy, "Accuracy"); stat("\(model.streak)", "Streak") }
            }
        }
    }

    @ViewBuilder private var statCells: some View {
        stat("\(model.correct)", "Correct")
        stat("\(model.total)", "Total")
        stat(model.accuracy, "Accuracy")
        stat("\(model.streak)", "Streak")
    }

    private func stat(_ value: String, _ label: LocalizedStringResource) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .scaledFont(20, .bold, design: .rounded)
                .monospacedDigit()
                .foregroundStyle(Theme.gold)
            Text(label)
                .scaledFont(11)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(Theme.textDim)
        }
        .frame(maxWidth: .infinity)
    }

    private var feedback: some View {
        Text(model.feedback ?? " ")
            .scaledFont(14, .semibold)
            .foregroundStyle(model.lastAnswerWasCorrect == true ? Theme.green : Theme.red)
            .frame(minHeight: 20)
            .animation(.easeOut(duration: 0.12), value: model.feedback)
    }

    /// The right answer goes green and a wrong tap red while the result shows.
    private func background(of note: Note) -> Color {
        switch model.mark(on: note) {
        case true: return Theme.green
        case false: return Theme.red
        case nil: return Theme.surface
        }
    }

    /// A tap, not a keyboard: typing "Bb4" with a horn in the other hand costs
    /// two hands and a shifted layout. The website has the same grid since #115
    /// and keeps typing for a computer.
    private var answerGrid: some View {
        // Even columns, so an answer is where the eye left it (#115).
        LazyVGrid(columns: [GridItem(.adaptive(minimum: answerWidth), spacing: 6)], spacing: 6) {
            ForEach(model.answerChoices) { note in
                Button {
                    model.answer(note)
                } label: {
                    Text(prefs.noteNaming.show(note.name))
                        .scaledFont(13, .semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(model.mark(on: note) == nil ? Theme.text : Color.black)
                        .padding(.horizontal, 2)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6).frame(minHeight: 44)
                        .background(background(of: note))
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(model.isShowingResult)
                .opacity(model.isShowingResult && model.mark(on: note) == nil ? 0.4 : 1)
            }
        }
    }
}

final class DrillModel: ObservableObject {
    @Published private(set) var question: Note = Note.named("C5") ?? Note.all[0]
    @Published private(set) var correct = 0
    @Published private(set) var total = 0
    @Published private(set) var streak = 0
    @Published private(set) var feedback: String?
    @Published private(set) var lastAnswerWasCorrect: Bool?
    /// True while a result is on screen and the next question is pending, so a
    /// fast tapper cannot answer the next note before seeing it.
    @Published private(set) var isShowingResult = false
    /// What was tapped, while its result shows. Nil after a skip.
    @Published private(set) var tapped: Note?

    @Published var includeSharps = true { didSet { nextQuestion() } }
    @Published var includeFlats = true { didSet { nextQuestion() } }
    @Published var playAudio = true

    /// Lent to the games on this tab (#117).
    let tone = TonePlayer()
    private weak var prefs: Preferences?
    private var pendingAdvance: DispatchWorkItem?

    /// The fingering for the CURRENT instrument, not the stored mellophone one.
    private var fingeringText: String {
        Fingering.value(for: question, on: prefs?.instrument ?? .mellophone).map(Fingering.shown)
            ?? String(localized: "no fingering")
    }

    /// The answer as the student reads names (#67).
    private var shownQuestion: String { (prefs?.noteNaming ?? .current).show(question.name) }

    var accuracy: String {
        // The reader's own percent sign and spacing: "75 %" in French (#67).
        let share = total > 0 ? (Double(correct) / Double(total) * 100).rounded() / 100 : 0
        return share.formatted(.percent.precision(.fractionLength(0)))
    }

    /// What the person can tap. Drawn from the practice range so the drill and
    /// the trainer agree about what is being worked on.
    var answerChoices: [Note] { pool }

    private var pool: [Note] {
        let range = prefs?.range ?? Instrument.mellophone.selectable
        var filtered = range
        if !includeSharps { filtered = filtered.filter { $0.accidental != .sharp } }
        if !includeFlats { filtered = filtered.filter { $0.accidental != .flat } }
        // Never leave the pool empty: filtering out both accidental kinds from a
        // range that happens to be all accidentals would otherwise deadlock the
        // drill with nothing to ask and nothing to tap.
        return filtered.isEmpty ? range : filtered
    }

    func bind(_ prefs: Preferences) {
        guard self.prefs == nil else { return }
        self.prefs = prefs
        nextQuestion(playSound: false)
    }

    /// While a result shows: true on the right answer, false on a wrong tap,
    /// nil on everything else.
    func mark(on note: Note) -> Bool? {
        guard isShowingResult else { return nil }
        if note.frequency == question.frequency { return true }
        return note == tapped ? false : nil
    }

    /// A question that can no longer be tapped is replaced, quietly (#72): a
    /// mellophone's C5 asked on a tuba's bass staff is a note off its chart.
    func answersChanged() {
        guard !pool.contains(where: { $0.name == question.name }) else { return }
        Log.ui.info("[DRILL] \(self.question.name, privacy: .public) is not among the answers on \(self.prefs?.instrument.rawValue ?? "nil", privacy: .public) now, asking another")
        nextQuestion(playSound: false)
    }

    func answer(_ note: Note) {
        guard !isShowingResult else { return }
        total += 1
        tapped = note

        // Enharmonic answers count, same rule as the web version: anything that
        // sounds at the same pitch is the same note, however it is spelled.
        let isCorrect = note.frequency == question.frequency

        if isCorrect {
            correct += 1
            streak += 1
            lastAnswerWasCorrect = true
            feedback = streak > 1 ? String(localized: "Correct, \(streak) in a row") : String(localized: "Correct!")
            advance(after: 0.8)
        } else {
            streak = 0
            lastAnswerWasCorrect = false
            feedback = String(localized: "Wrong, it was \(shownQuestion) (\(fingeringText))")
            advance(after: 2.0)
        }
    }

    func skip() {
        guard !isShowingResult else { return }
        streak = 0
        lastAnswerWasCorrect = false
        feedback = String(localized: "Skipped, it was \(shownQuestion) (\(fingeringText))")
        advance(after: 1.5)
    }

    func reset() {
        correct = 0
        total = 0
        streak = 0
        nextQuestion()
    }

    private func advance(after delay: Double) {
        isShowingResult = true
        pendingAdvance?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.nextQuestion()
        }
        pendingAdvance = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func nextQuestion(playSound: Bool = true) {
        // Asked early (a switch flipped, Reset) while a result is still up: the
        // question on its way must not come and take this one's place (#115).
        pendingAdvance?.cancel()
        isShowingResult = false
        feedback = nil
        lastAnswerWasCorrect = nil
        tapped = nil
        let choices = pool
        guard !choices.isEmpty else { return }
        var next = question
        if choices.count > 1 {
            // Never ask the same note twice running: a repeat reads as the drill
            // being stuck rather than as chance.
            while next.name == question.name {
                next = choices.randomElement() ?? question
            }
        } else {
            next = choices[0]
        }
        question = next

        if playSound && playAudio {
            tone.volume = prefs?.volume ?? 0.25
            tone.play(next, on: prefs?.instrument ?? .mellophone, duration: 1.0)
        }
    }
}
