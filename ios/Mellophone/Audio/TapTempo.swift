import Foundation

/// The tempo somebody is tapping (#114). `tapTempo` in `index.html` is its
/// twin: the same numbers, checked on the same taps on both sides.
///
/// The tempo is the average of the taps held, so one early tap moves it a
/// little and not a lot. A gap longer than the slowest beat offered (40 BPM is
/// 1.5 seconds) starts over, and so does a gap that is nothing like the ones
/// before it: that is a new tempo, not a bad tap.
struct TapTempo {
    static let longestGap: TimeInterval = 2.0
    static let kept = 6
    static let change = 0.3

    private(set) var taps: [TimeInterval] = []

    /// The tempo with this tap in it, or nil on a first tap, which says nothing.
    mutating func tap(at now: TimeInterval) -> Int? {
        guard let last = taps.last, now > last, now - last <= Self.longestGap else {
            taps = [now]
            return nil
        }
        if taps.count > 1 {
            let period = (last - taps[0]) / Double(taps.count - 1)
            if abs((now - last) - period) > period * Self.change { taps = [last] }
        }
        taps = Array((taps + [now]).suffix(Self.kept))
        let bpm = (60 * Double(taps.count - 1) / (now - taps[0])).rounded()
        return Int(min(220, max(40, bpm)))
    }
}
