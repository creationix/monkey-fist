// web/sounds.js as offline synthesis: each effect is a set of voices (sine or
// triangle tones with exponential pitch and gain ramps, and band-passed noise
// bursts) mixed into a mono Float32 clip. Pure Swift, no AVFoundation.
import Foundation

func hz(_ note: Int) -> Double { 440 * pow(2, Double(note - 69) / 12) }

/// Web Audio's oscillator shapes; both start at zero, rising.
enum Wave: Sendable {
    case sine, triangle

    func callAsFunction(_ phase: Double) -> Double {
        switch self {
        case .sine: sin(2 * .pi * phase)
        case .triangle: 1 - 4 * abs((phase + 0.25).truncatingRemainder(dividingBy: 1) - 0.5)
        }
    }
}

/// Web Audio's `setValueAtTime(.0001)`, exponential ramp to `volume` over `attack`,
/// then exponential ramp back to .0001 at `duration`.
func envelope(_ t: Double, attack: Double, duration: Double, volume: Double) -> Double {
    if t < attack { return 0.0001 * pow(volume / 0.0001, t / attack) }
    if t < duration { return volume * pow(0.0001 / volume, (t - attack) / (duration - attack)) }
    return 0.0001
}

/// A Web Audio biquad (Audio EQ Cookbook) in direct form I.
struct Biquad: Sendable {
    private var b0 = 0.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0
    private var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0

    /// Band-pass with constant 0 dB peak; Web Audio's Q is a plain ratio here.
    static func bandPass(_ frequency: Double, q: Double, rate: Double) -> Biquad {
        var filter = Biquad()
        filter.tune(bandPass: frequency, q: q, rate: rate)
        return filter
    }

    /// Low-pass; Web Audio gives its Q in decibels.
    static func lowPass(_ frequency: Double, qDecibels: Double, rate: Double) -> Biquad {
        let w = 2 * .pi * frequency / rate, c = cos(w), alpha = sin(w) / (2 * pow(10, qDecibels / 20)), a0 = 1 + alpha
        var filter = Biquad()
        (filter.b0, filter.b1, filter.b2) = ((1 - c) / (2 * a0), (1 - c) / a0, (1 - c) / (2 * a0))
        (filter.a1, filter.a2) = (-2 * c / a0, (1 - alpha) / a0)
        return filter
    }

    /// Moves a band-pass to a new centre, keeping its state (for swept noise).
    mutating func tune(bandPass frequency: Double, q: Double, rate: Double) {
        let w = 2 * .pi * frequency / rate, alpha = sin(w) / (2 * q), a0 = 1 + alpha
        (b0, b1, b2, a1, a2) = (alpha / a0, 0, -alpha / a0, -2 * cos(w) / a0, (1 - alpha) / a0)
    }

    mutating func callAsFunction(_ x: Double) -> Double {
        let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        (x2, x1, y2, y1) = (x1, x, y1, y)
        return y
    }
}

/// A gentle limiter standing in for the Web Audio compressor: linear below .7, then
/// approaching 1 smoothly, so a clip never exceeds full scale.
func softLimit(_ x: Double) -> Float {
    let size = abs(x)
    return Float(size < 0.7 ? x : (x < 0 ? -1 : 1) * (0.7 + 0.3 * (1 - exp(-(size - 0.7) / 0.3))))
}

/// A 32-bit xorshift generator, so noise and the pop's random volume are repeatable.
struct XorShift: Sendable {
    var state: UInt32

    /// The next value in [-1, 1).
    mutating func next() -> Double {
        state ^= state << 13
        state ^= state >> 17
        state ^= state << 5
        return Double(state) / 2_147_483_648 - 1
    }
}

enum EffectSynth {
    /// sounds.js's level for Full effects; the player turns Soft down to .15.
    static let fullGain = 0.6

    /// Renders an effect as mono PCM, tuned to `chord` like sounds.js's `getChord()`.
    static func render(_ effect: SoundEffect, chord: Chord, sampleRate: Double,
                       gain: Double = fullGain, seed: UInt32 = 7) -> [Float] {
        var voices = Voices(random: XorShift(state: seed | 1))
        voices.add(effect.canonical, chord: chord)
        let end = (voices.tones.map { $0.delay + $0.duration + 0.03 } + voices.noises.map { $0.delay + $0.duration }).max() ?? 0
        var out = [Double](repeating: 0, count: Int((end * sampleRate).rounded(.up)) + 1)
        for tone in voices.tones { tone.mix(into: &out, rate: sampleRate) }
        for noise in voices.noises { noise.mix(into: &out, rate: sampleRate, random: &voices.random) }
        return out.map { softLimit($0 * gain) }
    }
}

private struct Tone {
    var frequency, duration: Double, wave: Wave, volume, delay: Double
    /// Exponential pitch ramps: reach `hz` at `time` seconds after the start.
    var ramps: [(time: Double, hz: Double)], attack: Double

    func mix(into out: inout [Double], rate: Double) {
        let start = Int((delay * rate).rounded()), count = Int(((duration + 0.03) * rate).rounded())
        var phase = 0.0, from = (time: 0.0, hz: frequency), next = 0
        for k in 0..<max(0, min(count, out.count - start)) {
            let t = Double(k) / rate
            while next < ramps.count && t >= ramps[next].time { from = ramps[next]; next += 1 }
            let pitch = next < ramps.count
                ? from.hz * pow(ramps[next].hz / from.hz, (t - from.time) / (ramps[next].time - from.time))
                : from.hz
            out[start + k] += wave(phase) * envelope(t, attack: attack, duration: duration, volume: volume)
            phase = (phase + pitch / rate).truncatingRemainder(dividingBy: 1)
        }
    }
}

private struct Noise {
    var duration, volume, from, to, delay: Double

    /// Sine-windowed white noise through a band-pass (Q 1.2) swept exponentially.
    func mix(into out: inout [Double], rate: Double, random: inout XorShift) {
        let start = Int((delay * rate).rounded()), count = Int(duration * rate)
        var filter = Biquad.bandPass(from, q: 1.2, rate: rate)
        for k in 0..<max(0, min(count, out.count - start)) {
            let progress = Double(k) / Double(count)
            filter.tune(bandPass: from * pow(to / from, progress), q: 1.2, rate: rate)
            out[start + k] += filter(random.next() * sin(.pi * progress)) * volume
        }
    }
}

/// The voices of one effect, written as in sounds.js.
private struct Voices {
    var tones: [Tone] = [], noises: [Noise] = []
    var random: XorShift

    mutating func tone(_ frequency: Double, _ duration: Double, _ wave: Wave, _ volume: Double,
                       _ delay: Double = 0, to: Double? = nil, ramps: [(Double, Double)] = [], attack: Double = 0.008) {
        let ramps = to.map { [(duration, $0)] } ?? ramps
        tones.append(Tone(frequency: frequency, duration: duration, wave: wave, volume: volume, delay: delay,
                          ramps: ramps.map { (time: $0.0, hz: $0.1) }, attack: attack))
    }

    mutating func noise(_ duration: Double, _ volume: Double, _ from: Double, _ to: Double, _ delay: Double = 0) {
        noises.append(Noise(duration: duration, volume: volume, from: from, to: to, delay: delay))
    }

    mutating func pluck(_ frequency: Double, _ volume: Double, _ delay: Double = 0, _ duration: Double = 0.5) {
        tone(frequency, duration, .sine, volume, delay)
        tone(frequency * 4, 0.09, .sine, volume * 0.35, delay)
        tone(frequency * 2, duration * 0.5, .triangle, volume * 0.25, delay)
    }

    mutating func add(_ effect: SoundEffect, chord: Chord) {
        switch effect {
        case .click: tone(520, 0.06, .sine, 0.22, to: 700)
        case .activate:
            tone(240, 0.055, .sine, 0.04, to: 180, attack: 0.003)
            tone(360, 0.03, .sine, 0.012, 0.004, to: 270, attack: 0.003)
        case .slide: // A soft swish under the music.
            noise(0.3, 0.12, 450, 1700)
            tone(260, 0.2, .sine, 0.04, to: 520)
        case .reflect(let turn): // A hollow, low pluck with a soft answering note.
            let frequency = chord.bass * [4, 5, 6][turn]
            tone(frequency, 0.22, .sine, 0.23, to: frequency * 0.96)
            tone(frequency * 2, 0.07, .sine, 0.035)
            tone(frequency * 1.5, 0.14, .triangle, 0.07, 0.035)
            noise(0.045, 0.06, 750, 260)
        case .spring:
            tone(170, 0.38, .sine, 0.28, ramps: [(0.04, 82), (0.09, 150), (0.16, 100), (0.25, 126), (0.38, 108)])
            tone(340, 0.13, .triangle, 0.055, to: 150)
            noise(0.045, 0.06, 500, 120)
        case .pop(let streak):
            let melody = chord.melody, step = (streak - 1) % 10, index = step < 6 ? step : 10 - step
            let lift = (streak - 1) / 10 % 2 == 1 ? 0.5 : 1
            pluck(melody[index % melody.count] * lift, 0.3 + (random.next() + 1) * 0.03, 0, 0.45)
            if streak % 3 == 0 { pluck(melody[(index + 2) % melody.count] * lift, 0.16, 0.09, 0.4) }
            if streak % 10 == 0 {
                for (i, f) in melody.enumerated() { pluck(f * 2, 0.12, 0.05 + Double(i) * 0.06, 0.5) }
            }
        case .bump:
            tone(140, 0.28, .sine, 0.6, to: 55)
            noise(0.16, 0.35, 300, 90)
            tone(110, 0.2, .triangle, 0.2, 0.01, to: 70)
        case .thud:
            tone(170, 0.14, .sine, 0.3, to: 90)
            noise(0.07, 0.14, 420, 160)
        case .blocked: // A light, two-note "uh-uh", softer than a thud.
            tone(392, 0.07, .sine, 0.1, to: 370)
            tone(311, 0.11, .sine, 0.09, 0.08, to: 294)
        case .undo: tone(620, 0.16, .sine, 0.2, to: 330)
        case .hint:
            pluck(880, 0.35, 0, 0.25)
            pluck(1318.5, 0.35, 0.09, 0.4)
        case .win(let stars): win(stars, bass: min(85, max(50, chord.bass)))
        case .lose:
            for (i, f) in [392, 349.23, 311.13, 261.63].enumerated() {
                tone(f, 0.45, .triangle, 0.4, Double(i) * 0.22)
                tone(f / 2, 0.45, .sine, 0.3, Double(i) * 0.22)
            }
        }
    }

    /// Distinct silhouettes make the reward audible without counting: two warm notes, a
    /// measured rising riff, then a full bright fanfare. Zero stars is a calm resolution.
    private mutating func win(_ stars: Int, bass: Double) {
        guard stars > 0 else {
            tone(bass * 1.08, 1.1, .sine, 0.18, to: bass, attack: 0.045)
            tone(bass * 1.5, 1.35, .sine, 0.055, 0.06, attack: 0.07)
            tone(bass * 2, 0.8, .sine, 0.025, 0.02, attack: 0.035)
            tone(bass * 4, 1.15, .sine, 0.055, 0.035, attack: 0.05)
            tone(bass * 6, 0.95, .sine, 0.025, 0.07, attack: 0.08)
            return
        }
        let phrase: [(delay: Double, ratio: Double)] = [
            [(0, 1.5), (0.2, 2)],
            [(0, 1), (0.12, 1.125), (0.24, 1.25), (0.42, 1.5), (0.74, 2)],
            [(0, 1), (0.09, 1.25), (0.18, 1.5), (0.32, 2), (0.46, 1.5), (0.61, 2)],
        ][stars - 1]
        let root = bass * 4, end = phrase.last!.delay
        tone(bass, stars == 1 ? 0.45 : 1.05, .sine, 0.16, attack: 0.025)
        tone(bass * 2, stars == 1 ? 0.38 : 0.8, .sine, 0.055, 0.015, attack: 0.02)
        for (index, note) in phrase.enumerated() {
            let last = index == phrase.count - 1, pitch = root * note.ratio
            let length = [last ? 0.28 : 0.18, last ? 0.65 : 0.22, last ? 0.99 : 0.32][stars - 1]
            tone(pitch, length, .triangle, 0.16, note.delay, attack: 0.012)
            let upper = stars == 1 ? (last ? 0.22 : 0.07) : last ? (stars == 2 ? 0.48 : 0.6) : 0.16
            tone(pitch * 2, upper, .sine, 0.025, note.delay, attack: 0.018)
        }
        switch stars {
        case 1: tone(root, 0.26, .sine, 0.045, end, attack: 0.03)
        case 2:
            tone(root * 1.25, 0.7, .sine, 0.055, end, attack: 0.025)
            tone(root * 1.5, 0.7, .sine, 0.045, end, attack: 0.025)
        default:
            tone(bass * 3, 0.95, .sine, 0.045, end, attack: 0.03)
            tone(root, 0.95, .sine, 0.045, end, attack: 0.025)
            tone(root * 2.5, 0.95, .triangle, 0.065, end, attack: 0.025)
            tone(root * 3, 0.95, .sine, 0.05, end, attack: 0.03)
        }
    }
}
