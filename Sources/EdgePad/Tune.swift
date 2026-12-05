import Foundation

/// The easter egg: an original spy-thriller groove in 5/4, played on the trackpad's motor.
/// The motor only has click strengths, not pitches, so the tune is rhythm and accents.
extension Haptics {
    /// Eighth-note length in seconds: 10 eighths make a 1.5 s bar of 5/4.
    private static let eighth = 0.15

    /// Each bar: (eighth within the bar, strength 1...10). A half-eighth plays as a fast pickup.
    private static let groove: [(Double, Int)] = [(0, 6), (2, 3), (4, 3), (5, 5), (7, 3), (9, 3)]
    private static let pickup: [(Double, Int)] = groove + [(8, 3), (8.5, 4)]
    private static let stabs: [(Double, Int)] = [(0, 9), (1, 5), (5, 9), (6, 5), (8, 7), (9, 4)]
    private static let build: [(Double, Int)] = (0..<10).map { i -> (Double, Int) in (Double(i), 3 + i * 6 / 9) }
    private static let roll: [(Double, Int)] = (0..<12).map { i -> (Double, Int) in (Double(i) * 0.5, 4 + i / 2) } + [(6.0, 10), (8.0, 10)]
    private static let tune: [[(Double, Int)]] = [groove, groove, pickup, groove, stabs, stabs, pickup, stabs, build, roll]

    /// Plays the tune (about 15 s) on every pad; `done` runs on the main queue at the end.
    static func playTune(done: @escaping () -> Void) {
        let start = DispatchTime.now()
        var end = 0.0
        for (bar, notes) in tune.enumerated() {
            for (at, level) in notes {
                let t = (Double(bar) * 10 + at) * eighth
                end = max(end, t)
                DispatchQueue.main.asyncAfter(deadline: start + t) { tick(nil, strength: level) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: start + end + 0.5, execute: done)
    }
}
