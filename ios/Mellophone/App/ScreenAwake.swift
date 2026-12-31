import OSLog
import SwiftUI
import UIKit

/// Keeps the phone from locking itself while a student is reading off it (#111).
///
/// A phone locks after 30 seconds without a touch, and a student playing from a
/// chart has both hands on a horn. The page went dark in the middle of the
/// line. The same for the tuner and for a scale going round.
///
/// Not for the metronome: that one is made to run in a pocket with the screen
/// off, and holding the screen on would only cost battery.
///
/// Every hold runs out by itself after `limit` without a renewal, so a chart
/// left open on a stand does not flatten the phone overnight. Playing renews
/// it, bar by bar.
@MainActor
enum ScreenAwake {
    nonisolated static let limit: TimeInterval = 20 * 60

    private static var holds: [String: Task<Void, Never>] = [:]
    static var isHeld: Bool { !holds.isEmpty }

    static func hold(_ reason: String, for seconds: TimeInterval = limit) {
        let isNew = holds[reason] == nil
        holds[reason]?.cancel()
        holds[reason] = Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            Log.ui.info("[AWAKE] \(reason, privacy: .public) was left alone, letting the screen sleep")
            release(reason)
        }
        apply()
        if isNew { Log.ui.info("[AWAKE] screen held on for \(reason, privacy: .public)") }
    }

    static func release(_ reason: String) {
        guard let task = holds.removeValue(forKey: reason) else { return }
        task.cancel()
        apply()
        Log.ui.info("[AWAKE] \(reason, privacy: .public) let go, \(holds.count, privacy: .public) still holding")
    }

    private static func apply() { UIApplication.shared.isIdleTimerDisabled = isHeld }
}

private struct KeepsScreenAwake<Renewal: Equatable>: ViewModifier {
    let reason: String
    let active: Bool
    let renewal: Renewal

    func body(content: Content) -> some View {
        content
            .onAppear { if active { ScreenAwake.hold(reason) } }
            .onChange(of: active) { _, active in active ? ScreenAwake.hold(reason) : ScreenAwake.release(reason) }
            .onChange(of: renewal) { _, _ in if active { ScreenAwake.hold(reason) } }
            .onDisappear { ScreenAwake.release(reason) }
    }
}

extension View {
    /// Hold the screen on while this is up and `active`. A change in
    /// `renewedBy` is a sign of life and starts the time limit again.
    func keepsScreenAwake(_ reason: String, while active: Bool = true, renewedBy renewal: some Equatable) -> some View {
        modifier(KeepsScreenAwake(reason: reason, active: active, renewal: renewal))
    }
}
