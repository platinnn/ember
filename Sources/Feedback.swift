import AudioToolbox
import Foundation

/// The sound of a key, from the speakers either side of the keyboard. Heard in step with the touch,
/// it makes glass feel more like one. Drawn here, not recorded: the dial of a camera.
///
/// - Two tiny things happen, four milliseconds apart: metal clicks, then the part behind it seats.
///   Letting go is only the second, much quieter. It is all over in about 16 ms, so it never drags.
/// - A slider's tens are the dial's own notches, one click each.
/// - Every sound comes in a few takes, a shade apart, as no real dial sounds the same twice.
///
/// It has no setting of its own. It follows the alert volume and "Play user interface sound effects"
/// in macOS's Sound settings.
final class Feedback {
    static let shared = Feedback()
    private enum Sound: String, CaseIterable { case press, release, tick, step, bump }
    /// What a click is made of, starting at a moment and dying away, both in ms: a scrape between two
    /// pitches, or a ring at one.
    private enum Part {
        case scrape(Double, Double, lasts: Double, loud: Double, at: Double = 0)
        case ring(Double, lasts: Double, loud: Double, at: Double = 0)
    }

    private static let takes = 4
    private var ids: [Sound: [SystemSoundID]] = [:], turn = 0, last = 0.0

    private init() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Ember")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for s in Sound.allCases {
            ids[s] = (0..<Self.takes).compactMap { n in
                var id: SystemSoundID = 0; let url = dir.appendingPathComponent("\(s.rawValue)-\(n).wav")
                guard (try? Self.wav(Self.parts(s), peak: Self.peak(s), take: n).write(to: url, options: .atomic)) != nil,
                      AudioServicesCreateSystemSoundID(url as CFURL, &id) == noErr else { return nil }
                return id
            }
        }
    }

    func press() { play(.press) }
    func release() { play(.release) }
    /// Notches while sliding, and the firmer stop at an end or an hour.
    func tick() { play(.tick, gap: 0.03) }
    func bump() { play(.bump, gap: 0.03) }
    /// A slider reaching a ten: a notch you can count.
    func step() { play(.step, gap: 0.03) }

    private func play(_ s: Sound, gap: Double = 0) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - last >= gap, let all = ids[s], !all.isEmpty,
              UserDefaults.standard.object(forKey: "com.apple.sound.uiaudio.enabled") as? Int != 0 else { return }
        last = now; turn += 1; AudioServicesPlaySystemSound(all[turn % all.count])
    }

    private static func parts(_ s: Sound) -> [Part] {
        switch s {
        case .press: return [.scrape(1500, 5200, lasts: 1.1, loud: 1.6), .ring(1850, lasts: 3.2, loud: 0.34), .ring(2790, lasts: 2.2, loud: 0.18)] + seats(at: 4.2)
        case .release: return seats(at: 0) + [.ring(1850, lasts: 3.2, loud: 0.08)]
        case .step: return [.scrape(1700, 5200, lasts: 0.9, loud: 1.4), .ring(2140, lasts: 2.4, loud: 0.3)]
        case .tick: return [.scrape(1700, 4200, lasts: 0.7, loud: 1.2), .ring(1850, lasts: 1.6, loud: 0.2)]
        case .bump: return [.scrape(900, 3200, lasts: 1.6, loud: 1.6), .ring(1240, lasts: 3, loud: 0.3), .ring(300, lasts: 9, loud: 0.6, at: 1)]       // the end of its travel
        }
    }
    private static func seats(at t: Double) -> [Part] { [.scrape(700, 2600, lasts: 1.8, loud: 0.9, at: t), .ring(420, lasts: 5, loud: 0.35, at: t)] }
    private static func peak(_ s: Sound) -> Double { [.press: 0.42, .release: 0.14, .step: 0.2, .tick: 0.08, .bump: 0.46][s]! }

    private static func wav(_ parts: [Part], peak: Double, take: Int) -> Data {
        let rate = 48000.0, n = Int(rate * 0.05), off = 1 + [0, 0.012, -0.014, 0.02][take]
        var seed = UInt32(11 + take * 7919), v = [Double](repeating: 0, count: n)
        for p in parts {
            var a = 0.0, b = 0.0, c = 0.0
            for i in 0..<n {
                let ms = Double(i) / rate * 1000
                switch p {
                case let .scrape(low, high, lasts, loud, at) where ms >= at:
                    seed = seed &* 1664525 &+ 1013904223
                    a += (1 - exp(-2 * .pi * high / rate)) * (Double(seed >> 16) / 32768 - 1 - a); b += (1 - exp(-2 * .pi * high / rate)) * (a - b)
                    c += (1 - exp(-2 * .pi * low / rate)) * (b - c)
                    v[i] += (b - c) * loud * exp(-(ms - at) / lasts) * min(1, (ms - at) / 0.2)
                case let .ring(pitch, lasts, loud, at) where ms >= at:
                    v[i] += sin(2 * .pi * pitch * off * (ms - at) / 1000) * loud * exp(-(ms - at) / lasts) * min(1, (ms - at) / 0.4)
                default: break
                }
            }
        }
        for i in 0..<n { v[i] *= min(1, Double(n - i) / rate * 250) }              // no pop at the end
        let top = v.map(abs).max() ?? 1, gain = peak * (1 - Double(take) * 0.03) / top
        var pcm = Data(capacity: n * 2)
        for x in v { withUnsafeBytes(of: Int16(x * gain * 32000).littleEndian) { pcm.append(contentsOf: $0) } }
        var d = Data("RIFF".utf8)
        func u32(_ x: Int) { withUnsafeBytes(of: UInt32(x).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ x: Int) { withUnsafeBytes(of: UInt16(x).littleEndian) { d.append(contentsOf: $0) } }
        u32(36 + pcm.count); d += Data("WAVEfmt ".utf8); u32(16); u16(1); u16(1); u32(48000); u32(96000); u16(2); u16(16)
        d += Data("data".utf8); u32(pcm.count)
        return d + pcm
    }
}
