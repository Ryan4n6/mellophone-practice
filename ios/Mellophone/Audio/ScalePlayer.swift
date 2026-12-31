import AVFoundation
import Combine
import OSLog

/// Plays a scale, evenly.
///
/// The web version fires a `setTimeout` per note, so every note inherits the
/// timer's jitter and the run wobbles. Here the WHOLE SCALE is rendered into one
/// buffer with each note placed at an exact sample offset, and that buffer is
/// handed to the player in a single call. The spacing is then a property of the
/// buffer rather than of anything that has to be woken up on time, so it cannot
/// wobble at all.
///
/// A thirteen-note chromatic at the slowest speed is about ten seconds of audio,
/// which is a few hundred thousand samples. Rendering it costs less than the
/// gap between two notes.
final class ScalePlayer: ObservableObject {
    /// Index of the note currently sounding, or nil when stopped.
    @Published private(set) var currentIndex: Int?
    @Published private(set) var isPlaying = false

    private let player = AVAudioPlayerNode()
    private var formatGeneration = -1

    /// Seconds between note onsets, so the UI can map the audio clock back to an
    /// index without knowing how the buffer was built.
    private var interval: Double = 0.5
    private var noteCount = 0
    private var looping = false
    /// Where playback began on the player's timeline, resolved LAZILY on the
    /// first UI tick that can read the clock. Nil until then, which is a normal
    /// state for the first few milliseconds and not a failure.
    private var startSample: AVAudioFramePosition?
    private var sampleRate: Double = 48_000
    private var uiTimer: Timer?
    /// Which run is playing. A stopped run's buffer still calls back, a moment
    /// later and on the main queue, and by then the next one can have started:
    /// without this it would mark the new run finished (#110).
    private var run = 0

    func play(_ scale: Scale, on instrument: Instrument, millisecondsPerNote: Int, volume: Double, loop: Bool = false) {
        stop()

        guard AudioSessionController.shared.activate() else {
            Log.tone.error("[SCALE] play ABORTED: audio session would not activate")
            #if DEBUG
            FileLog.write("[SCALE] ABORTED: audio session would not activate")
            #endif
            return
        }

        do {
            let format = try AudioEngineHost.shared.start()
            if formatGeneration != AudioEngineHost.shared.formatGeneration {
                formatGeneration = AudioEngineHost.shared.formatGeneration
                AudioEngineHost.shared.connect(player, format: format)
            }

            let notes = scale.notes(on: instrument)
            guard !notes.isEmpty else {
                Log.tone.error("[SCALE] play ABORTED: \(scale.name, privacy: .public) resolved to no notes")
                #if DEBUG
                FileLog.write("[SCALE] ABORTED: \(scale.name) resolved to no notes")
                #endif
                return
            }

            interval = Double(millisecondsPerNote) / 1000
            noteCount = notes.count
            looping = loop
            sampleRate = format.sampleRate

            guard let buffer = Self.render(
                notes: notes,
                interval: interval,
                volume: volume,
                format: format,
                brightnessFloor: instrument.brightnessFloor,
                loop: loop
            ) else {
                Log.tone.error("[SCALE] play ABORTED: could not render buffer")
            #if DEBUG
            FileLog.write("[SCALE] ABORTED: could not render buffer")
            #endif
                return
            }

            // SCHEDULE FIRST, and never make the sound depend on the clock.
            //
            // No test enforces this ordering. It was tried: the bug only shows
            // on a cold engine, and by the time a test runs, the shared engine
            // has rendered and the clock reads fine, so the broken version
            // passes even after explicitly stopping the engine first. This
            // comment is the guard.
            //
            // This used to read `player.lastRenderTime` here and bail out if it
            // was nil, on the reasoning that a run with no moving highlight
            // looks broken. But that time is nil until the engine has rendered a
            // cycle, which has not happened yet at this instant, so the guard
            // fired EVERY time and the buffer was never scheduled. The Scales
            // tab was silent from the day it shipped.
            //
            // The audio needs no clock: the buffer is scheduled at nil, meaning
            // "as soon as possible". Only the highlight needs a reference point,
            // and it can wait for one (see startUITimer).
            //
            // This handler also fires when stop() flushes the buffer, so
            // finish() has to be safe to run after an explicit stop. It is:
            // both just clear the same state.
            run += 1
            let mine = run
            player.scheduleBuffer(buffer, at: nil, options: loop ? .loops : []) { [weak self] in
                DispatchQueue.main.async { self?.finish(mine) }
            }
            startSample = nil
            player.play()

            isPlaying = true
            currentIndex = 0
            startUITimer()
            Log.tone.info("[SCALE] playing \(scale.name, privacy: .public), \(notes.count, privacy: .public) notes at \(millisecondsPerNote, privacy: .public) ms\(loop ? ", looped" : "", privacy: .public)")
            #if DEBUG
            FileLog.write("[SCALE] scheduled \(scale.name), \(notes.count) notes, \(millisecondsPerNote) ms, \(buffer.frameLength) frames, engineRunning=\(AudioEngineHost.shared.engine.isRunning)")
            #endif
        } catch {
            // FileLog too, not just os_log. This was the only failure path in
            // play() that wrote nothing to the file, which means a throw here is
            // indistinguishable from the button never having been pressed when
            // you are reading the log off a device afterwards.
            Log.tone.error("[SCALE] play FAILED: \(error.localizedDescription, privacy: .public)")
            #if DEBUG
            FileLog.write("[SCALE] FAILED: \(error.localizedDescription)")
            #endif
        }
    }

    func stop() {
        run += 1
        uiTimer?.invalidate()
        uiTimer = nil
        player.stop()
        isPlaying = false
        currentIndex = nil
    }

    private func finish(_ finished: Int) {
        guard finished == run else { return }
        uiTimer?.invalidate()
        uiTimer = nil
        isPlaying = false
        currentIndex = nil
        Log.tone.debug("[SCALE] finished")
    }

    /// Drives the highlight off the audio clock, for the same reason the
    /// metronome's dots are: a separate UI timer would drift against the sound
    /// it is supposed to be pointing at.
    private func startUITimer() {
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard
                let self,
                let nodeTime = self.player.lastRenderTime,
                let playerTime = self.player.playerTime(forNodeTime: nodeTime)
            else { return }

            // The first tick that can read the clock defines the origin. Waiting
            // for it costs a few milliseconds of highlight accuracy and cannot
            // stop the scale from sounding, which is the trade the old code got
            // backwards.
            guard let start = self.startSample else {
                self.startSample = playerTime.sampleTime
                return
            }

            let elapsed = Double(playerTime.sampleTime - start) / self.sampleRate
            let index = Int(elapsed / self.interval)
            guard index >= 0, self.looping || index < self.noteCount else { return }
            // A looped buffer is exactly one interval per note, so the clock
            // running on past the end is the next time round.
            let shown = index % self.noteCount
            if self.currentIndex != shown { self.currentIndex = shown }
        }
        RunLoop.main.add(timer, forMode: .common)
        uiTimer = timer
    }

    /// Lay every note into one buffer at its exact sample offset.
    ///
    /// The renderer itself now lives in `ToneSequence`, so an imported part with
    /// uneven durations and rests in it can use the same one. This is the scale
    /// shape of the same thing: evenly spaced onsets, one duration.
    ///
    /// Each note sounds for 90% of the gap to the next one, matching the web
    /// version, so the notes are separated rather than slurred together.
    static func render(notes: [Note], interval: Double, volume: Double, format: AVAudioFormat,
                       brightnessFloor: Double = 0, loop: Bool = false) -> AVAudioPCMBuffer? {
        let events = notes.enumerated().map { index, note in
            var event = ToneSequence.Event(frequency: note.frequency,
                                           onset: Double(index) * interval,
                                           duration: interval * 0.9)
            event.brightnessFloor = brightnessFloor
            return event
        }
        guard let once = ToneSequence.render(events: events, volume: volume, format: format) else { return nil }
        return loop ? padded(once, seconds: Double(notes.count) * interval) : once
    }

    /// The same sound with silence after it, up to `seconds`.
    ///
    /// A run ends when its last note does, a tenth of a note before the next
    /// one would start. Looped as it is, every time round would come in early
    /// by that much, and the exercise is about being even (#110).
    static func padded(_ buffer: AVAudioPCMBuffer, seconds: Double) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount((seconds * buffer.format.sampleRate).rounded())
        guard frames > buffer.frameLength,
              let longer = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: frames),
              let from = buffer.floatChannelData, let to = longer.floatChannelData else { return buffer }
        longer.frameLength = frames
        for channel in 0..<Int(buffer.format.channelCount) {
            to[channel].update(from: from[channel], count: Int(buffer.frameLength))
            (to[channel] + Int(buffer.frameLength)).update(repeating: 0, count: Int(frames - buffer.frameLength))
        }
        return longer
    }
}
