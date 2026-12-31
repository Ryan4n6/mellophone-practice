import OSLog
import StoreKit
import SwiftUI

struct ScalesView: View {
    @EnvironmentObject private var prefs: Preferences
    @EnvironmentObject private var metronome: Metronome
    @Environment(\.requestReview) private var requestReview
    @StateObject private var player = ScalePlayer()
    @StateObject private var voice = ScaleVoice()
    @State private var selected: Scale?
    /// The note being checked against the microphone, while that screen is up.
    @State private var checking: Checking?

    private struct Checking: Identifiable {
        let id = UUID()
        let scale: Scale
        let index: Int
        let target: NoteCheckTarget
    }

    /// The four speeds from the web version, in milliseconds per note.
    private let speeds: [(label: LocalizedStringResource, ms: Int)] = [
        ("Slow", 800), ("Medium", 500), ("Fast", 300), ("Presto", 180)
    ]

    var body: some View {
        ScrollViewReader { proxy in page(proxy) }
    }

    private func page(_ proxy: ScrollViewProxy) -> some View {
        PageScaffold(title: "Scales", subtitle: "Scales, exercises and your charts") {
            ChartsCard()

            VStack(alignment: .leading, spacing: 10) {
                Text("Scales & Exercises")
                    .scaledFont(15, .bold)
                    .foregroundStyle(Theme.text)

                // The detail expands UNDER THE ROW THAT WAS TAPPED rather than
                // in a card below the list. With ten scales, a card at the
                // bottom put the Play button off-screen for anything tapped near
                // the top, so selecting a scale looked like it did nothing.
                //
                // Twenty-three since #93, so the list is in the three parts a
                // band book has, and a tap brings its row to the top: the
                // detail closing above it is taller than a phone is.
                ForEach(ScaleGroup.allCases, id: \.self) { group in
                    Text(group.title)
                        .scaledFont(13, .semibold)
                        .foregroundStyle(Theme.gold)
                        .padding(.top, 6)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(group.scales) { scale in
                        VStack(spacing: 0) {
                            scaleRow(scale, proxy)
                            if selected?.id == scale.id {
                                detail(for: scale)
                            }
                        }
                        .id(scale.id)
                    }
                }
            }
            .card()
        }
        .onAppear {
            #if DEBUG
            // Preselect a scale for screenshotting, matching -startNote and
            // -startTab:
            //   xcrun simctl launch booted com.massfeller.mellophone \
            //     -startTab scales -startScale "Chromatic (1 octave)"
            if selected == nil, let name = UserDefaults.standard.string(forKey: "startScale") {
                selected = Scale.all.first { $0.name == name }
            }
            // Presses Play without a finger, on the coldest possible engine:
            //   devicectl device process launch --device <id> --terminate-existing \
            //     com.massfeller.mellophone -- \
            //     -startTab scales -startScale "Lip Slurs (Open)" -autoPlayScale YES
            // The Scales tab's failures have twice been invisible to the test
            // suite because they only happen before the engine has rendered.
            if UserDefaults.standard.bool(forKey: "autoPlayScale"), let scale = selected {
                FileLog.write("[SCALE] autoPlay requested for \(scale.name)")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    play(scale)
                }
            }
            // -scaleNote 3 opens the note check on the scale's third note.
            let hold = UserDefaults.standard.integer(forKey: "scaleNote")
            if hold > 0, let scale = selected {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { check(scale, at: hold - 1) }
            }
            if let scale = selected {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { proxy.scrollTo(scale.id, anchor: .top) }
            }
            #endif
        }
        .onDisappear { player.stop(); voice.stop() }
        .keepsScreenAwake("scale", while: player.isPlaying, renewedBy: player.currentIndex)
        // The notes on screen have just become another horn's.
        .onChange(of: prefs.instrument) { _, _ in player.stop() }
        .sheet(item: $checking, onDismiss: { ReviewPrompt.shared.ask(requestReview, after: "scale note") }) { checking in
            // Made again for a new horn from the scale and not from the name:
            // a tuba's page has other notes on it than a mellophone's (#110).
            NoteCheckView(targets: [checking.target], tone: voice.tone,
                          retarget: { [Self.target(checking.scale, at: checking.index, on: $0)].compactMap { $0 } })
                .environmentObject(prefs)
                .preferredColorScheme(.dark)
        }
    }

    private func play(_ scale: Scale) {
        voice.stop()
        player.play(scale, on: prefs.instrument, millisecondsPerNote: prefs.scaleSpeed,
                    volume: prefs.volume, loop: prefs.scaleLoop)
    }

    /// Sound one note of a scale, at the pitch the scale plays it.
    private func hear(_ scale: Scale, at index: Int) {
        let notes = scale.notes(on: prefs.instrument)
        guard notes.indices.contains(index) else { return }
        player.stop()
        Log.ui.info("[SCALE] tapped note \(index + 1, privacy: .public) of \(scale.name, privacy: .public)")
        voice.play(notes[index], on: prefs.instrument, volume: prefs.volume)
    }

    /// Open the note check on one note of a scale (#110): the same screen a
    /// chart note opens, and the only thing that listens.
    private func check(_ scale: Scale, at index: Int) {
        // A lip slur is played on valves the chart would not give for the
        // note, and that screen shows the chart's. So a hold there is a tap.
        guard scale.heldFingering == nil, let target = Self.target(scale, at: index, on: prefs.instrument) else {
            hear(scale, at: index)
            return
        }
        player.stop()
        voice.stop()
        if metronome.isRunning {
            Log.audio.info("[SCALE] stopping the metronome for the note check")
            metronome.stop(reason: "noteCheck")
        }
        Log.audio.info("[SCALE] checking \(target.check.writtenName, privacy: .public), note \(index + 1, privacy: .public) of \(scale.name, privacy: .public)")
        checking = Checking(scale: scale, index: index, target: target)
    }

    static func target(_ scale: Scale, at index: Int, on instrument: Instrument) -> NoteCheckTarget? {
        let notes = scale.notes(on: instrument), names = scale.shownNames(on: instrument)
        guard notes.indices.contains(index), names.count == notes.count else { return nil }
        // Named and drawn in the scale's key, a G# in A major (#92).
        return NoteCheckTarget(
            id: UUID(),
            check: NoteCheck(writtenName: names[index], writtenFrequency: notes[index].frequency, instrument: instrument),
            drawn: Note.spelled(names[index]) ?? notes[index],
            fingering: Fingering.value(for: names[index], on: instrument))
    }

    private func scaleRow(_ scale: Scale, _ proxy: ScrollViewProxy) -> some View {
        let isSelected = selected?.id == scale.id
        return Button {
            player.stop()
            voice.stop()
            selected = scale
            // After the layout the tap causes, not before it.
            DispatchQueue.main.async {
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(scale.id, anchor: .top) }
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(scale.displayName(for: prefs.instrument, naming: prefs.noteNaming))
                    .scaledFont(14, .semibold)
                    .foregroundStyle(isSelected ? Theme.gold : Theme.text)
                // The plain-English line. "Lip Slurs (Open)" is the phrase a
                // director uses and is meaningless to a kid who has not heard
                // it yet, so the name alone gets skipped past (#15).
                Text(scale.detail)
                    .scaledFont(12)
                    .foregroundStyle(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                Text(scale.shownNames(on: prefs.instrument).map(prefs.noteNaming.show).joined(separator: " "))
                    .scaledFont(12)
                    .foregroundStyle(Theme.textDim.opacity(0.7))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(isSelected ? Theme.surface : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isSelected ? Theme.goldDim : Theme.cardBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func detail(for scale: Scale) -> some View {
        let names = scale.shownNames(on: prefs.instrument)
        return VStack(alignment: .leading, spacing: 14) {
            FlowLayout(spacing: 8) {
                ForEach(Array(scale.notes(on: prefs.instrument).enumerated()), id: \.offset) { index, note in
                    let playing = player.currentIndex == index
                    let name = prefs.noteNaming.show(names[index])
                    let fingering = (scale.heldFingering ?? Fingering.value(for: note, on: prefs.instrument)).map(Fingering.shown)
                    VStack(spacing: 1) {
                        // Spelled in its key (#92), G# in A major where the
                        // table has an Ab.
                        Text(name)
                            .scaledFont(13, .semibold)
                            .foregroundStyle(playing ? Color.black : Theme.text)
                        // A held exercise shows the fingering you HOLD, not the
                        // chart's answer for that note on its own. See the note
                        // on Scale.heldFingering (#16).
                        Text(fingering ?? "?")
                            .scaledFont(10, .semibold)
                            .foregroundStyle(playing ? Color.black.opacity(0.65) : Theme.goldDim)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6).frame(minHeight: 42)
                    .background(playing ? Theme.gold : Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .contentShape(Rectangle())
                    .onTapGesture { hear(scale, at: index) }
                    .onLongPressGesture { check(scale, at: index) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(String(localized: "\(name), \(fingering ?? String(localized: "no fingering"))"))
                    .accessibilityHint(scale.heldFingering == nil ? Text("Tap to hear it, hold to check yourself against it") : Text("Tap to hear it"))
                    .accessibilityAddTraits(.isButton)
                }
            }

            Text(scale.heldFingering == nil ? "Tap a note to hear it, hold it to check yourself." : "Tap a note to hear it.")
                .scaledFont(12)
                .foregroundStyle(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button {
                    play(scale)
                } label: {
                    label("Play Scale", systemImage: "play.fill", prominent: true)
                }
                .buttonStyle(.plain)
                .disabled(player.isPlaying)
                .opacity(player.isPlaying ? 0.5 : 1)

                Button {
                    player.stop()
                } label: {
                    label("Stop", systemImage: "stop.fill", prominent: false)
                }
                .buttonStyle(.plain)

                // A run already playing starts again looped, or it would look
                // like the button did nothing until the next Play.
                Button {
                    prefs.scaleLoop.toggle()
                    Log.ui.info("[SCALE] loop \(prefs.scaleLoop ? "on" : "off", privacy: .public)")
                    if player.isPlaying { play(scale) }
                } label: {
                    label("Loop", systemImage: "repeat", prominent: prefs.scaleLoop)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(prefs.scaleLoop ? .isSelected : [])
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("SPEED")
                    .scaledFont(12, .semibold)
                    .tracking(0.5)
                    .foregroundStyle(Theme.textDim)
                HStack(spacing: 8) {
                    ForEach(speeds, id: \.ms) { speed in
                        Button {
                            // Persisted, and read back on launch; the web
                            // version does the same since #56.
                            prefs.scaleSpeed = speed.ms
                        } label: {
                            Text(speed.label)
                                .scaledFont(13, .semibold)
                                .foregroundStyle(prefs.scaleSpeed == speed.ms ? Color.black : Theme.textDim)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6).frame(minHeight: 38)
                                .background(prefs.scaleSpeed == speed.ms ? Theme.gold : Theme.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .controlTextCap()
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.top, 12)
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.top, 6)
    }

    private func label(_ title: LocalizedStringResource, systemImage: String, prominent: Bool) -> some View {
        labelRow(title, systemImage: systemImage, prominent: prominent).controlTextCap()
    }

    private func labelRow(_ title: LocalizedStringResource, systemImage: String, prominent: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
            Text(title)
        }
        .scaledFont(14, .bold)
        .lineLimit(2)
        .minimumScaleFactor(0.75)
        .multilineTextAlignment(.center)
        .foregroundStyle(prominent ? Color.black : Theme.text)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6).frame(minHeight: 46)
        .background(prominent ? Theme.gold : Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

/// The three parts of a band book's scale pages, which is how twenty-three
/// rows stay findable (#93). Sorted by what a scale IS, so one added to
/// `index.html` lands in a part without being listed here.
enum ScaleGroup: CaseIterable {
    case major, chromatic, tone

    var title: LocalizedStringResource {
        switch self {
        case .major: return "Major scales"
        case .chromatic: return "Chromatic"
        case .tone: return "Lip slurs and long tones"
        }
    }

    var scales: [Scale] { Scale.all.filter { Self.of($0) == self } }

    static func of(_ scale: Scale) -> ScaleGroup {
        if scale.name.hasPrefix("Concert ") { return .major }
        if scale.name.hasPrefix("Chromatic") { return .chromatic }
        return .tone
    }
}

/// One player for the notes tapped in a scale, lent to the note check for
/// "Hear it". An object and not a property of the view: a player is a node on
/// the shared engine for good, and SwiftUI remakes a view whenever it likes.
final class ScaleVoice: ObservableObject {
    let tone = TonePlayer()

    func play(_ note: Note, on instrument: Instrument, volume: Double) {
        tone.volume = volume
        tone.play(note, on: instrument, duration: 0.8)
    }

    func stop() { tone.stop() }
}
