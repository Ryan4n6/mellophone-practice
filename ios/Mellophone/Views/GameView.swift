import SwiftUI

extension NoteGame {
    var title: LocalizedStringResource {
        switch self {
        case .blitz: return "Valve Blitz"
        case .name: return "Name It"
        }
    }
    var how: LocalizedStringResource {
        switch self {
        case .blitz: return "Press the right valves"
        case .name: return "Read the note, tap its name"
        }
    }
    var symbol: String {
        switch self {
        case .blitz: return "bolt.fill"
        case .name: return "eye.fill"
        }
    }
}

/// Stars won out of three, drawn.
struct StarRow: View {
    let count: Int
    var size: CGFloat = 13

    var body: some View {
        HStack(spacing: size * 0.2) {
            ForEach(1...3, id: \.self) { star in
                Image(systemName: star <= count ? "star.fill" : "star")
                    .scaledFont(size, .bold)
                    .foregroundStyle(star <= count ? Theme.gold : Theme.textDim.opacity(0.5))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Stars: \(count) of 3")
    }
}

/// The way into the games, at the top of the Drill tab (#117). The tabs are
/// all taken and a sixth becomes a "More" list, as with charts (#19).
struct GamesCard: View {
    @ObservedObject var record: GameRecord
    let open: (NoteGame) -> Void

    var body: some View {
        let streak = record.streak()
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack { heading; Spacer(minLength: 12); if streak > 0 { flame(streak) } }
                VStack(alignment: .leading, spacing: 4) { heading; if streak > 0 { flame(streak) } }
            }
            ForEach(NoteGame.allCases) { game in
                Button { open(game) } label: { row(game) }.buttonStyle(.plain)
            }
        }
        .card()
    }

    private var heading: some View {
        Text("Beat the clock").scaledFont(16, .bold).foregroundStyle(Theme.text)
    }

    private func flame(_ streak: Int) -> some View {
        Label { Text("\(streak) day streak") } icon: { Image(systemName: "flame.fill") }
            .scaledFont(13, .semibold)
            .foregroundStyle(Theme.gold)
    }

    private func row(_ game: NoteGame) -> some View {
        let best = record.best(game)
        return HStack(spacing: 12) {
            Image(systemName: game.symbol)
                .scaledFont(20, .bold)
                .foregroundStyle(Theme.gold)
                .frame(minWidth: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(game.title).scaledFont(16, .bold).foregroundStyle(Theme.text)
                Text(game.how).scaledFont(13).foregroundStyle(Theme.textDim)
                // Nothing to boast of yet, so nothing is said about it.
                if best > 0 {
                    HStack(spacing: 8) {
                        StarRow(count: NoteGame.stars(for: best))
                        Text("Best \(best)").scaledFont(13, .semibold).foregroundStyle(Theme.gold)
                    }
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").scaledFont(13, .bold).foregroundStyle(Theme.textDim)
        }
        .multilineTextAlignment(.leading)
        .padding(12)
        .frame(minHeight: 60)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .contentShape(Rectangle())
    }
}

/// Runs a round: the clock, the pause after an answer, the sound.
@MainActor
final class GameModel: ObservableObject {
    enum Outcome { case right, wrong }

    @Published private(set) var round: GameRound?
    @Published private(set) var remaining = NoteGame.seconds
    @Published private(set) var pressed: Set<Int> = []
    @Published private(set) var tapped: Note?
    /// Set while a result is on screen. Nothing else can be answered then.
    @Published private(set) var outcome: Outcome?
    @Published private(set) var finished: (score: Int, isBest: Bool)?
    /// Goes up on every answer, for the haptics: two right answers running
    /// are the same outcome and would be felt once.
    @Published private(set) var answers = 0

    let kind: NoteGame
    private let record: GameRecord
    /// The drill's own player, lent. A player node stays attached to the
    /// shared engine for good, so a new one per round would pile up.
    private let tone: TonePlayer
    private var horn = Instrument.mellophone
    private var clock: Task<Void, Never>?
    private var advance: Task<Void, Never>?

    init(kind: NoteGame, tone: TonePlayer, record: GameRecord) {
        self.kind = kind
        self.tone = tone
        self.record = record
    }

    /// Seconds that do not jump when the phone's clock is set.
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var rightFingering: String { round.flatMap { Fingering.value(for: $0.note, on: horn) } ?? "" }

    func start(range: [Note], on horn: Instrument, volume: Double) {
        stop()
        self.horn = horn
        tone.volume = volume
        finished = nil
        remaining = NoteGame.seconds
        let pool = GameRound.pool(range: range, on: horn)
        round = GameRound(kind, pool: pool)
        clearAnswer()
        if round == nil { Log.ui.error("[PLAY] \(self.kind.rawValue, privacy: .public) has no notes on \(horn.rawValue, privacy: .public)") }
        else { Log.ui.info("[PLAY] \(self.kind.rawValue, privacy: .public) ready on \(horn.rawValue, privacy: .public), \(pool.count, privacy: .public) notes") }
    }

    /// Every way out. A round that did not reach its end is not kept.
    func stop() {
        clock?.cancel(); clock = nil
        advance?.cancel(); advance = nil
    }

    func leave(_ why: String) {
        if clock != nil { Log.ui.info("[PLAY] \(self.kind.rawValue, privacy: .public) left early (\(why, privacy: .public)), not kept") }
        stop()
    }

    func press(_ valve: Int) {
        guard canAnswer() else { return }
        if pressed.contains(valve) { pressed.remove(valve) } else { pressed.insert(valve) }
    }

    func blow() {
        guard canAnswer(), let right = round?.answer(valves: pressed, on: horn) else { return }
        show(right)
    }

    func name(_ note: Note) {
        guard canAnswer() else { return }
        tapped = note
        guard let right = round?.answer(note) else { return }
        show(right)
    }

    /// The first touch of a round starts its clock.
    private func canAnswer() -> Bool {
        guard outcome == nil, finished == nil, round != nil else { return false }
        round?.touched(at: now)
        if clock == nil {
            clock = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    guard !Task.isCancelled else { return }
                    self?.tick()
                }
            }
        }
        // The clock is read ten times a second, so a tap can land after the
        // end and before the tick that says so.
        return round?.isOver(at: now) == false
    }

    private func tick() {
        guard let round, finished == nil else { return }
        remaining = round.remaining(at: now)
        guard round.isOver(at: now) else { return }
        stop()
        finished = (round.score, record.finish(kind, score: round.score))
    }

    private func show(_ right: Bool) {
        outcome = right ? .right : .wrong
        answers += 1
        if right, let round { tone.play(round.note, on: horn, duration: 0.14) }
        // A miss stays up long enough to read the right answer.
        advance = Task { [weak self] in
            try? await Task.sleep(nanoseconds: right ? 220_000_000 : 900_000_000)
            guard !Task.isCancelled, let self else { return }
            self.round?.next()
            self.clearAnswer()
        }
    }

    private func clearAnswer() {
        outcome = nil
        pressed = []
        tapped = nil
    }
}

/// A game, full screen.
struct GameView: View {
    @EnvironmentObject private var prefs: Preferences
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var record: GameRecord
    @StateObject private var model: GameModel

    init(kind: NoteGame, tone: TonePlayer, record: GameRecord) {
        self.record = record
        _model = StateObject(wrappedValue: GameModel(kind: kind, tone: tone, record: record))
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 10) {
                header
                // Whole on the screen, or scrolling when the text is large.
                ViewThatFits(in: .vertical) {
                    content
                    ScrollView { content }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .padding(.horizontal, 16)
        }
        .onAppear {
            restart()
            #if DEBUG
            // -gameScore 21 opens on the result, for a screenshot.
            if let score = UserDefaults.standard.object(forKey: "gameScore") as? String, let score = Int(score) { model.debugFinish(score) }
            #endif
        }
        .onDisappear { model.leave("closed") }
        // Fingerings and the notes in play are the new horn's.
        .onChange(of: prefs.instrument) { _, _ in model.leave("horn changed"); restart() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, model.finished == nil { model.leave("app left"); restart() }
        }
        .sensoryFeedback(trigger: model.answers) { _, _ in
            model.outcome == .right ? .impact(weight: .medium) : .error
        }
    }

    private func restart() { model.start(range: prefs.range, on: prefs.instrument, volume: prefs.volume) }

    private var header: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .scaledFont(16, .bold)
                    .foregroundStyle(Theme.text)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(Theme.surface)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close the game")
            Spacer(minLength: 0)
            InstrumentChip()
        }
        .controlTextCap()
        .padding(.top, 4)
    }

    @ViewBuilder private var content: some View {
        if let finished = model.finished { result(finished.score, finished.isBest) }
        else if let round = model.round { play(round) }
    }

    // MARK: - Playing

    private func play(_ round: GameRound) -> some View {
        VStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                number("\(round.score)", "Score")
                Spacer()
                let left = Int(model.remaining.rounded(.up))
                Text("\(left)")
                    .scaledFont(40, .heavy, design: .rounded)
                    .monospacedDigit()
                    .foregroundStyle(left <= 10 ? Theme.red : Theme.gold)
                    .accessibilityLabel("Seconds left: \(left)")
                Spacer()
                number("\(round.inARow)", "In a row")
            }
            .controlTextCap()
            clockBar
            StaffView(note: round.note, clef: prefs.instrument.clef)
            // Always there, so the buttons do not move when it has something
            // to say.
            Text(line(round))
                .scaledFont(model.outcome == nil && round.endsAt == nil ? 15 : 24, .bold, design: .rounded)
                .foregroundStyle(color(model.outcome) ?? Theme.gold)
                .multilineTextAlignment(.center)
                .frame(minHeight: 34)
            if round.kind == .blitz { valves } else { choices(round) }
        }
        .padding(.bottom, 12)
    }

    private func line(_ round: GameRound) -> String {
        if model.outcome == .wrong {
            return round.kind == .blitz ? Fingering.shown(model.rightFingering) : prefs.noteNaming.show(round.note.name)
        }
        if round.endsAt == nil { return String(localized: "The clock starts on your first tap") }
        // Name It asks for the name, so it is not printed until it is won.
        return round.kind == .blitz || model.outcome == .right ? prefs.noteNaming.show(round.note.name) : " "
    }

    private func color(_ outcome: GameModel.Outcome?) -> Color? {
        outcome.map { $0 == .right ? Theme.green : Theme.red }
    }

    private func number(_ value: String, _ label: LocalizedStringResource) -> some View {
        VStack(spacing: 0) {
            Text(value).scaledFont(26, .bold, design: .rounded).monospacedDigit().foregroundStyle(Theme.text)
            Text(label).scaledFont(12).foregroundStyle(Theme.textDim).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(minWidth: 84)
        .accessibilityElement(children: .combine)
    }

    private var clockBar: some View {
        Capsule().fill(Theme.surface)
            .overlay(alignment: .leading) {
                GeometryReader { box in
                    Capsule().fill(Theme.gold).frame(width: box.size.width * model.remaining / NoteGame.seconds)
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
    }

    private var valves: some View {
        VStack(spacing: 18) {
            HStack(spacing: 20) {
                ForEach(1...3, id: \.self) { valve in
                    let down = model.pressed.contains(valve)
                    let wanted = model.outcome == .wrong && model.rightFingering.contains(String(valve))
                    Text("\(valve)")
                        .scaledFont(28, .bold, design: .rounded)
                        .foregroundStyle(down ? Color.black : wanted ? Theme.green : Theme.text)
                        .frame(width: 88, height: 88)
                        .background(Circle().fill(down ? Theme.gold : Theme.surface))
                        .overlay(Circle().stroke(wanted ? Theme.green : down ? Theme.gold : Theme.cardBorder, lineWidth: wanted ? 5 : 2))
                        .offset(y: down ? 4 : 0)
                        .contentShape(Circle())
                        .onTouchDown { model.press(valve) }
                        .accessibilityLabel("Valve \(valve)")
                        .accessibilityAddTraits(down ? [.isButton, .isSelected] : .isButton)
                }
            }
            .controlTextCap()
            Text("Blow")
                .scaledFont(20, .heavy)
                .foregroundStyle(Color.black)
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(Theme.gold)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
                .onTouchDown { model.blow() }
                .accessibilityAddTraits(.isButton)
        }
    }

    private func choices(_ round: GameRound) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
            ForEach(round.choices) { note in
                let isRight = model.outcome != nil && note.name == round.note.name
                let isWrong = model.outcome == .wrong && note == model.tapped
                Text(prefs.noteNaming.show(note.name))
                    .scaledFont(26, .bold, design: .rounded)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(isRight || isWrong ? Color.black : Theme.text)
                    .frame(maxWidth: .infinity, minHeight: 80)
                    .background(isRight ? Theme.green : isWrong ? Theme.red : Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .contentShape(Rectangle())
                    .onTouchDown { model.name(note) }
                    .accessibilityAddTraits(.isButton)
            }
        }
    }

    // MARK: - The end of a round

    private func result(_ score: Int, _ isBest: Bool) -> some View {
        let streak = record.streak()
        return VStack(spacing: 16) {
            StarRow(count: NoteGame.stars(for: score), size: 44).padding(.top, 36)
            Text(model.kind.title).scaledFont(18, .semibold).foregroundStyle(Theme.textDim)
            Text("\(score) right").scaledFont(40, .heavy, design: .rounded).foregroundStyle(Theme.text)
            if isBest {
                Text("New best!").scaledFont(20, .bold).foregroundStyle(Theme.green)
            } else {
                Text("Best \(record.best(model.kind))").scaledFont(17, .semibold).foregroundStyle(Theme.gold)
            }
            if let next = NoteGame.nextStar(after: score) {
                Text("Next star at \(next)").scaledFont(15).foregroundStyle(Theme.textDim)
            }
            if streak > 0 {
                Label { Text("\(streak) day streak") } icon: { Image(systemName: "flame.fill") }
                    .scaledFont(15, .semibold)
                    .foregroundStyle(Theme.gold)
            }
            VStack(spacing: 10) {
                wide("Play again", filled: true) { restart() }
                wide("Done", filled: false) { dismiss() }
            }
            .padding(.top, 16)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 12)
    }

    private func wide(_ title: LocalizedStringResource, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .scaledFont(18, .bold)
                .foregroundStyle(filled ? Color.black : Theme.text)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(filled ? Theme.gold : Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

#if DEBUG
extension GameModel {
    func debugFinish(_ score: Int) { stop(); finished = (score, true) }
}
#endif

/// Acts when the finger lands, not when it lifts. A Button waits for the lift,
/// which is a tenth of a second on every valve of a sixty second game.
private struct TouchDown: ViewModifier {
    let action: () -> Void
    /// Put back by the system when a touch is cancelled too, which `onEnded`
    /// is not told about; a plain flag would leave a valve dead after one.
    @GestureState private var isDown = false

    func body(content: Content) -> some View {
        content
            .gesture(DragGesture(minimumDistance: 0).updating($isDown) { _, down, _ in down = true })
            .onChange(of: isDown) { _, down in if down { action() } }
            .accessibilityAction { action() }
    }
}

private extension View {
    func onTouchDown(_ action: @escaping () -> Void) -> some View { modifier(TouchDown(action: action)) }
}
