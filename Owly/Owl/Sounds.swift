import Foundation

/// Every sound is synthesised here, so there are no audio files to ship. Tweak the numbers and rebuild.
public enum Sound: Hashable, Sendable {
    case hoot, ouch, squeak, coo, flap, thud, tada, snore, note(Int), clang, rattle, creak, pop

    static let rate = 22_050.0

    /// 16-bit mono WAV.
    public var wav: Data {
        let s = samples
        var d = Data()
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + s.count * 2); d.append(contentsOf: Array("WAVEfmt ".utf8))
        u32(16); u16(1); u16(1); u32(Int(Self.rate)); u32(Int(Self.rate) * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(s.count * 2)
        for v in s { withUnsafeBytes(of: Int16(max(-1, min(1, v)) * 32_000).littleEndian) { d.append(contentsOf: $0) } }
        return d
    }

    var samples: [Double] {
        switch self {
        case .hoot: mix([(0, hoo(400, 360, 0.16)), (0.24, hoo(385, 320, 0.34))])
        case .coo: mix([(0, hoo(470, 540, 0.14, 0.7)), (0.17, hoo(540, 470, 0.22, 0.7))])
        case .ouch: mix([(0, tone(900, 380, 0.17, vol: 0.45, harmonics: [1, 0.5, 0.35])), (0, noise(0.06, cutoff: 0.35, vol: 0.6))])
        case .squeak: tone(620, 1150, 0.13, vol: 0.35, harmonics: [1, 0.3])
        case .flap: mix([(0, noise(0.09, cutoff: 0.12, vol: 1.1)), (0.12, noise(0.09, cutoff: 0.1, vol: 0.9)), (0.24, noise(0.1, cutoff: 0.08, vol: 0.7))])
        case .thud: mix([(0, tone(150, 55, 0.2, vol: 0.9)), (0, noise(0.04, cutoff: 0.2, vol: 0.5))])
        case .tada: mix([(0, bell(659, 0.18)), (0.1, bell(784, 0.18)), (0.2, bell(1047, 0.4))])
        case .snore: noise(0.7, cutoff: 0.05, vol: 0.55, purr: 24)
        case .note(let i): bell([523, 587, 659, 784, 880, 1047][abs(i) % 6], 0.32)
        case .clang: mix([(0, metal(0.6, 0.5)), (0, tone(220, 120, 0.07, vol: 0.5))])
        case .rattle: mix([(0, metal(0.14, 0.3)), (0.07, metal(0.14, 0.24)), (0.15, metal(0.18, 0.2))])
        case .creak: tone(310, 430, 0.28, vol: 0.22, harmonics: [1, 0.6, 0.5, 0.3], wobble: 26)
        case .pop: tone(300, 900, 0.07, vol: 0.5)
        }
    }

    // MARK: Building blocks

    /// Quick attack, smooth fade, no clicks at either end.
    private func envelope(_ t: Double, _ len: Double, attack: Double = 0.006) -> Double {
        min(1, t / attack) * min(1, (len - t) / 0.012) * pow(1 - t / len, 0.7)
    }

    private func tone(_ f0: Double, _ f1: Double, _ len: Double, vol: Double, harmonics: [Double] = [1], wobble: Double = 0, attack: Double = 0.006) -> [Double] {
        var phase = 0.0
        let total = harmonics.reduce(0, +)
        return (0..<Int(len * Self.rate)).map { i in
            let t = Double(i) / Self.rate, u = t / len
            phase += 2 * .pi * (f0 + (f1 - f0) * u) / Self.rate
            var v = 0.0
            for (h, a) in harmonics.enumerated() { v += sin(phase * Double(h + 1)) * a }
            let w = wobble > 0 ? 0.6 + 0.4 * sin(2 * .pi * wobble * t) : 1
            return v / total * vol * w * envelope(t, len, attack: attack)
        }
    }

    /// An owl's "hoo": nearly a pure tone, slow to start, with a little breath in it.
    private func hoo(_ f0: Double, _ f1: Double, _ len: Double, _ vol: Double = 0.8) -> [Double] {
        mix([(0, tone(f0, f1, len, vol: vol, harmonics: [1, 0.16, 0.05], attack: 0.04)), (0, noise(len, cutoff: 0.1, vol: 0.12))])
    }

    private func bell(_ f: Double, _ len: Double) -> [Double] {
        (0..<Int(len * Self.rate)).map { i in
            let t = Double(i) / Self.rate
            return (sin(2 * .pi * f * t) + 0.3 * sin(4 * .pi * f * t) * exp(-t * 14)) * 0.32 * exp(-t * 7) * min(1, t / 0.004) * min(1, (len - t) / 0.02)
        }
    }

    /// Clashing, unrelated overtones are what make it sound like metal.
    private func metal(_ len: Double, _ vol: Double) -> [Double] {
        let f: [(Double, Double)] = [(1310, 7), (1977, 9), (2833, 12), (3719, 16), (5011, 22)]
        return (0..<Int(len * Self.rate)).map { i in
            let t = Double(i) / Self.rate
            return f.reduce(0) { $0 + sin(2 * .pi * $1.0 * t) * exp(-t * $1.1) } / 3 * vol * min(1, t / 0.002) * min(1, (len - t) / 0.01)
        }
    }

    private func noise(_ len: Double, cutoff: Double, vol: Double, purr: Double = 0) -> [Double] {
        var seed: UInt32 = 12_345, a = 0.0, b = 0.0
        return (0..<Int(len * Self.rate)).map { i in
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let white = Double(seed >> 8) / Double(1 << 23) - 1, t = Double(i) / Self.rate
            a += (white - a) * cutoff; b += (a - b) * cutoff
            let p = purr > 0 ? 0.5 + 0.5 * sin(2 * .pi * purr * t) : 1
            return b * vol / cutoff.squareRoot() * p * sin(.pi * t / len)
        }
    }

    private func mix(_ parts: [(Double, [Double])]) -> [Double] {
        var out = [Double](repeating: 0, count: parts.map { Int($0.0 * Self.rate) + $0.1.count }.max() ?? 0)
        for (at, s) in parts { let o = Int(at * Self.rate); for (i, v) in s.enumerated() { out[o + i] += v } }
        return out
    }
}
