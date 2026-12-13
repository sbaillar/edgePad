import AVFoundation
import Foundation

/// The easter egg: tunes on the trackpad's motor. The motor only has click strengths, not
/// pitches, so on the pad a tune is rhythm and accents; the carols can also play their melody
/// out loud, as a music box in time with the clicks. Tunes always play strong (strength 7 to
/// 10), whatever Strength is set to, so they can be felt; your setting isn't changed.
enum Tune: String, CaseIterable, Identifiable {
    case spy, jingleBells, silentNight
    var id: String { rawValue }

    var title: String {
        switch self {
        case .spy: "Spy Theme"
        case .jingleBells: "Jingle Bells"
        case .silentNight: "Silent Night"
        }
    }

    var hasMelody: Bool { self != .spy }

    /// The carols are offered from December 1 to January 6.
    static func christmas(_ date: Date = Date()) -> Bool {
        let d = Calendar.current.dateComponents([.month, .day], from: date)
        return d.month == 12 || (d.month == 1 && (d.day ?? 0) <= 6)
    }

    static var available: [Tune] { christmas() ? [.jingleBells, .silentNight, .spy] : [.spy] }

    /// A note: when (s), how long (s), MIDI pitch (nil: a click only), click strength 1...10.
    struct Note { let at: Double; let length: Double; let pitch: Int?; let level: Int }

    var notes: [Note] {
        switch self {
        case .spy: Self.spyNotes
        case .jingleBells: Self.melody(Self.jingle, beat: 0.3, beatsPerBar: 4)
        case .silentNight: Self.melody(Self.silent, beat: 0.42, beatsPerBar: 3)
        }
    }

    var duration: Double { notes.map { $0.at + $0.length }.max() ?? 0 }

    // MARK: the tunes

    /// An original spy-thriller groove in 5/4: (eighth within the bar, strength), boosted.
    private static let spyNotes: [Note] = {
        let eighth = 0.15
        let groove: [(Double, Int)] = [(0, 6), (2, 3), (4, 3), (5, 5), (7, 3), (9, 3)]
        let pickup = groove + [(8, 3), (8.5, 4)]
        let stabs: [(Double, Int)] = [(0, 9), (1, 5), (5, 9), (6, 5), (8, 7), (9, 4)]
        let build = (0..<10).map { i -> (Double, Int) in (Double(i), 3 + i * 6 / 9) }
        let roll = (0..<12).map { i -> (Double, Int) in (Double(i) * 0.5, 4 + i / 2) } + [(6.0, 10), (8.0, 10)]
        let bars = [groove, groove, pickup, groove, stabs, stabs, pickup, stabs, build, roll]
        return bars.enumerated().flatMap { bar, notes in
            notes.map { Note(at: (Double(bar) * 10 + $0.0) * eighth, length: eighth, pitch: nil, level: min(10, $0.1 + 4)) }
        }
    }()

    // Melodies as (pitch, beats). Both are traditional and in the public domain.
    /// Jingle Bells, the chorus (James Lord Pierpont, 1857), in G.
    private static let jingle: [(String, Double)] = {
        let open: [(String, Double)] = [("B4", 1), ("B4", 1), ("B4", 2), ("B4", 1), ("B4", 1), ("B4", 2),
                                        ("B4", 1), ("D5", 1), ("G4", 1.5), ("A4", 0.5), ("B4", 4),
                                        ("C5", 1), ("C5", 1), ("C5", 1.5), ("C5", 0.5),
                                        ("C5", 1), ("B4", 1), ("B4", 1), ("B4", 0.5), ("B4", 0.5)]
        let first: [(String, Double)] = [("B4", 1), ("A4", 1), ("A4", 1), ("B4", 1), ("A4", 2), ("D5", 2)]
        let last: [(String, Double)] = [("D5", 1), ("D5", 1), ("C5", 1), ("A4", 1), ("G4", 4)]
        return [open, first, open, last].flatMap { $0 }
    }()

    /// Silent Night (Franz Gruber, 1818), in C.
    private static let silent: [(String, Double)] = {
        let line: [(String, Double)] = [("G4", 1.5), ("A4", 0.5), ("G4", 1), ("E4", 3)]
        let virgin: [(String, Double)] = [("A4", 2), ("A4", 1), ("C5", 1.5), ("B4", 0.5), ("A4", 1)]
        let calm: [(String, Double)] = [("D5", 2), ("D5", 1), ("B4", 3), ("C5", 2), ("C5", 1), ("G4", 3)]
        let sleep: [(String, Double)] = [("D5", 2), ("D5", 1), ("F5", 1.5), ("D5", 0.5), ("B4", 1), ("C5", 3), ("E5", 3)]
        let peace: [(String, Double)] = [("C5", 1), ("G4", 1), ("E4", 1), ("G4", 1.5), ("F4", 0.5), ("D4", 1), ("C4", 6)]
        return [line, line, calm, virgin, line, virgin, line, sleep, peace].flatMap { $0 }
    }()

    /// Lays notes out in time; the first beat of each bar is the strongest click.
    private static func melody(_ m: [(String, Double)], beat: Double, beatsPerBar: Double) -> [Note] {
        var t = 0.0, out: [Note] = []
        for (name, beats) in m {
            let downbeat = t.truncatingRemainder(dividingBy: beatsPerBar) < 0.01
            out.append(Note(at: t * beat, length: beats * beat, pitch: midi(name), level: downbeat ? 10 : 8))
            t += beats
        }
        return out
    }

    /// "C4" → 60, "F#4" → 66, "Bb3" → 58.
    static func midi(_ name: String) -> Int {
        let steps: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        var rest = Substring(name)
        var n = steps[rest.removeFirst()] ?? 0
        if rest.first == "#" { n += 1; rest.removeFirst() } else if rest.first == "b" { n -= 1; rest.removeFirst() }
        return ((Int(rest) ?? 4) + 1) * 12 + n
    }
}

extension Haptics {
    private static var player: TunePlayer?
    private static var generation = 0
    private static var finish: (() -> Void)?

    static var tunePlaying: Bool { finish != nil }

    /// Plays a tune on every pad (and its melody out loud if `aloud`), stopping any tune already
    /// playing first; `done` runs on the main queue when it ends or is stopped. Every click is
    /// strength 7 or more, for this tune only.
    static func playTune(_ tune: Tune = .spy, aloud: Bool = false, done: @escaping () -> Void) {
        stopTune()
        let gen = generation
        finish = done
        let start = DispatchTime.now() + 0.15
        for n in tune.notes {
            let level = min(10, max(7, n.level))
            DispatchQueue.main.asyncAfter(deadline: start + n.at) {
                if generation == gen { tick(nil, strength: level) }
            }
        }
        if aloud, tune.hasMelody, let p = TunePlayer(tune.notes) {
            player = p
            p.play(at: start)
        }
        DispatchQueue.main.asyncAfter(deadline: start + tune.duration + 0.6) {
            if generation == gen { stopTune() }
        }
    }

    /// Stops the tune playing, if any: its remaining clicks are dropped and the melody cut off.
    static func stopTune() {
        generation += 1
        player?.stop()
        player = nil
        let f = finish
        finish = nil
        f?()
    }
}

/// The melody as a music box: each note a decaying sine with a little of its octave and
/// twelfth, rendered once and played through the speakers.
private final class TunePlayer {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let buffer: AVAudioPCMBuffer

    init?(_ notes: [Tune.Note]) {
        let rate = 44_100.0
        let length = (notes.map { $0.at + $0.length }.max() ?? 0) + 1.5
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(length * rate)),
              let out = buf.floatChannelData?[0] else { return nil }
        buf.frameLength = buf.frameCapacity
        let total = Int(buf.frameLength)
        for n in notes {
            guard let p = n.pitch else { continue }
            let f = 440 * pow(2, Double(p - 69) / 12)
            let first = Int(n.at * rate), count = min(Int((n.length + 1.0) * rate), total - first)
            guard count > 0 else { continue }
            for i in 0..<count {
                let t = Double(i) / rate
                let env = min(1, t / 0.005) * exp(-t * 3.2)
                let v = sin(2 * .pi * f * t) + 0.35 * sin(4 * .pi * f * t) + 0.12 * sin(6 * .pi * f * t)
                out[first + i] += Float(0.18 * env * v)
            }
        }
        buffer = buf
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        do { try engine.start() } catch { return nil }
    }

    private var stopped = false

    func play(at start: DispatchTime) {
        DispatchQueue.main.asyncAfter(deadline: start) { [self] in
            guard !stopped else { return }
            node.scheduleBuffer(buffer)
            node.play()
        }
    }

    func stop() {
        stopped = true
        node.stop()
        engine.stop()
    }
}
