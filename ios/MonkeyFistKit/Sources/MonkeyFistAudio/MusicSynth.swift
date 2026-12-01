// web/music.js's scheduler as streaming, offline synthesis: one bar of mono PCM
// at a time. Voice tails, the echo and the filters carry across bar boundaries.
import Foundation

struct MusicSynth: Sendable {
    let level: Int, song: Song, sampleRate: Double
    /// The music bus level before the limiter (music.js Full is 1.15).
    var gain = 1.15
    /// The next bar to render; each 16 bars is one pass of the song.
    private(set) var bar = 0
    /// How far the music has eased back while the player thinks (0–1).
    private(set) var calm = 0.0
    private var tail: [Double] = [], sendTail: [Double] = []
    private var delay: [Double], delayAt = 0
    private var warmth: Biquad, echoFilter: Biquad
    private let noise: [Double]

    init(level: Int, sampleRate: Double) {
        self.level = max(1, level)
        self.song = Song.forLevel(level)
        self.sampleRate = sampleRate
        delay = Array(repeating: 0, count: Int((45 / Double(song.bpm) * sampleRate).rounded()))
        warmth = .lowPass(2000, qDecibels: 0.5, rate: sampleRate)
        echoFilter = .lowPass(1100, qDecibels: 1, rate: sampleRate) // Web Audio's default Q
        var random = XorShift(state: 7391)
        noise = (0..<Int(sampleRate)).map { _ in random.next() }
    }

    var barSeconds: Double { 240 / Double(song.bpm) }
    /// The chord of the next bar.
    var chord: Chord { song.chords[bar % 16 % song.chords.count] }

    /// Renders the next bar; `thinking` eases the music back over four bars, and
    /// leaving it returns the full groove within two.
    mutating func renderBar(thinking: Bool) -> [Float] {
        let rate = sampleRate
        let count = Int((Double(bar + 1) * barSeconds * rate).rounded()) - Int((Double(bar) * barSeconds * rate).rounded())
        var mix = BarMix(song: song, rate: rate, noise: noise, length: count + Int(rate) * 4, tail: tail, sendTail: sendTail)
        let barNo = bar % 16, pass = bar / 16, section = barNo / 4, sixteenth = 15 / Double(song.bpm)
        let drift = Arrangement(pass: pass) == .drift, groove = song.groove, chord = song.chords[barNo % 4].notes
        calm = thinking ? min(1, calm + 0.25) : max(0, calm - 0.5)
        // Light opening, full groove, a spacious river break, then a fuller return.
        let energy = [0.8, 1, 0.62, 1.05][section] * (drift ? 0.8 : 1), beat = energy * (1 - 0.6 * calm)
        let sparse = section == 2 || drift
        var time = 0.0
        for i in 0..<16 {
            let step = bar * 16 + i, human = 0.94 + Double((step * 37 + song.bpm) % 13) / 100
            for (kind, accents) in [(Drum.low, groove.low), (.hand, groove.hand), (.wood, groove.wood), (.shaker, groove.shaker)] {
                guard var accent = accents[i].map(Double.init), !(kind == .shaker && accent <= 3) else { continue }
                if sparse && ((kind == .low && i != 0 && i != 8) || (kind == .shaker && i % 4 != 0) || kind == .wood) { continue }
                if (drift || calm >= 0.75) && (kind == .hand || kind == .wood) { continue }
                if section == 0 && kind == .wood && barNo % 2 == 0 { continue }
                if pass % 2 == 1 && kind == .hand && i == 7 { accent *= 0.6 }
                mix.drum(kind, accent / 9 * beat * human, time + (kind == .hand ? 0.007 : kind == .wood ? 0.003 : 0), step: step)
            }
            // A short hand-drum answer ends each four-bar phrase; a drift pass keeps only the last.
            if barNo % 4 == 3 && i >= 12 && (i + pass) % 3 != 0 && calm < 0.5 && (!drift || barNo == 15) {
                mix.drum(.hand, (0.42 + Double(i - 12) * 0.12) * energy, time + 0.012, step: step)
                if section == 3 && i == 15 { mix.drum(.wood, 0.65, time + sixteenth * 0.5, step: step) }
            }
            if let bass = groove.bass[i], !sparse || i == 0 || i == 8 {
                let note = i >= 14 && barNo % 2 == 1 ? song.chords[(barNo + 1) % 4].notes[0] - 12 : chord[bass] - 12
                mix.tone(hz(note), sixteenth * (i == 0 ? 3.5 : 2.2), 0.1 * energy, time, wave: .triangle, attack: 0.016)
                mix.tone(hz(note), sixteenth * 3, 0.065 * energy, time + 0.002, attack: 0.016)
            }
            if i % 2 == 0 {
                // In a drift pass the melody calls on even bars and an answering voice replies.
                let melodicTime = time + (barNo % 2 == 1 ? 0.006 : 0)
                if let note = song.melodyNote(level: level, bar: barNo, slot: i / 2, pass: pass) {
                    let velocity = human * (section == 2 || drift ? 0.8 : 1) * (1 - 0.25 * calm)
                    mix.lead(note + groove.register, melodicTime, sixteenth * 2, velocity, step: step)
                } else if section != 0 && barNo % 2 == 1 && [6, 10, 14].contains(i) {
                    mix.lead(chord[(i / 2 + pass) % 3], melodicTime + sixteenth * 0.2, sixteenth * 1.5, 0.4, step: step, answering: true)
                }
            }
            // Soft chord pads in the fuller sections, and under every bar of a drift pass.
            if i == 0 && (section == 1 || section == 3 || drift) {
                for note in chord.prefix(3) {
                    mix.tone(hz(note), sixteenth * (drift ? 15 : 12), drift ? 0.007 : 0.005, time, attack: drift ? 0.3 : 0.12)
                }
            }
            // Swing moves only the off-beat sixteenth; beats and bars stay aligned.
            time += sixteenth * (i % 2 == 1 ? 1 - groove.swing : 1 + groove.swing)
        }
        var out = [Float](repeating: 0, count: count)
        let start = Double(bar) * barSeconds
        for k in 0..<count {
            let echo = echoFilter(delay[delayAt])
            delay[delayAt] = mix.send[k] + echo * 0.12
            delayAt = (delayAt + 1) % delay.count
            let fadeIn = min(1, (start + Double(k) / rate) / 0.18)
            out[k] = softLimit(warmth((mix.mix[k] + echo * 0.08) * fadeIn) * gain)
        }
        tail = Array(mix.mix[count...])
        sendTail = Array(mix.send[count...])
        bar += 1
        return out
    }
}

private enum Drum { case low, hand, wood, shaker }

/// One bar's dry mix and echo send, with music.js's instruments.
private struct BarMix {
    let song: Song, rate: Double, noise: [Double]
    var mix: [Double], send: [Double]

    init(song: Song, rate: Double, noise: [Double], length: Int, tail: [Double], sendTail: [Double]) {
        (self.song, self.rate, self.noise) = (song, rate, noise)
        mix = tail + Array(repeating: 0, count: max(0, length - tail.count))
        send = sendTail + Array(repeating: 0, count: max(0, length - sendTail.count))
    }

    private mutating func add(_ index: Int, _ value: Double, echo: Bool) {
        mix[index] += value
        if echo { send[index] += value }
    }

    mutating func tone(_ frequency: Double, _ duration: Double, _ volume: Double, _ time: Double, wave: Wave = .sine,
                       to: Double? = nil, glide: Double = 0.12, attack: Double = 0.004, echo: Bool = false) {
        let start = Int((time * rate).rounded()), count = Int((duration * rate).rounded(.up))
        let attack = min(attack, duration / 4), volume = max(0.0002, volume)
        var phase = 0.0
        for k in 0..<max(0, min(count, mix.count - start)) {
            let t = Double(k) / rate
            let pitch = to.map { frequency * pow($0 / frequency, min(1, t / min(duration, glide))) } ?? frequency
            add(start + k, wave(phase) * envelope(t, attack: attack, duration: duration, volume: volume), echo: echo)
            phase = (phase + pitch / rate).truncatingRemainder(dividingBy: 1)
        }
    }

    mutating func noise(_ duration: Double, _ volume: Double, _ frequency: Double, _ time: Double, step: Int, echo: Bool = false) {
        var filter = Biquad.bandPass(frequency, q: 0.7, rate: rate)
        let start = Int((time * rate).rounded()), offset = Int(((Double(step) * 0.071).truncatingRemainder(dividingBy: 0.9) * rate).rounded())
        let attack = min(0.003, duration / 4), volume = max(0.0002, volume)
        for k in 0..<max(0, min(Int(duration * rate), mix.count - start)) {
            let envelope = envelope(Double(k) / rate, attack: attack, duration: duration, volume: volume)
            add(start + k, filter(noise[(offset + k) % noise.count]) * envelope, echo: echo)
        }
    }

    mutating func drum(_ kind: Drum, _ velocity: Double, _ time: Double, step: Int) {
        switch kind {
        case .low:
            tone(105, 0.36, 0.135 * velocity, time, to: 52, glide: 0.09)
            tone(178, 0.06, 0.014 * velocity, time)
            noise(0.025, 0.008 * velocity, 1000, time, step: step)
        case .hand:
            let pitch: Double = step % 3 != 0 ? 174 : 142
            tone(pitch * 1.35, 0.2, 0.06 * velocity, time, to: pitch, glide: 0.025)
            tone(pitch * 2, 0.055, 0.008 * velocity, time)
            noise(0.035, 0.012 * velocity, 1800, time, step: step)
        case .wood:
            tone(520, 0.055, 0.018 * velocity, time, attack: 0.008)
            tone(760, 0.03, 0.006 * velocity, time + 0.002)
        case .shaker:
            noise(0.06, 0.02 * velocity, 2800, time, step: step)
        }
    }

    mutating func lead(_ note: Int, _ time: Double, _ duration: Double, _ velocity: Double, step: Int, answering: Bool = false) {
        let frequency = hz(note), volume = 0.028 * velocity, voice = answering ? "marimba" : song.voice
        if voice == "bell" || voice == "glass" {
            // Breathy flute voices.
            let length = duration * (voice == "glass" ? 1.6 : 1.3)
            tone(frequency, length, volume * 0.8, time, attack: 0.035, echo: true)
            tone(frequency * 2, length * 0.75, volume * 0.06, time, attack: 0.025, echo: true)
            noise(length * 0.7, volume * 0.05, min(1800, frequency * 2), time, step: step, echo: true)
        } else {
            let length = duration * (voice == "warm" ? 1.5 : 0.8)
            tone(frequency, length, volume, time, attack: 0.012, echo: true)
            tone(frequency * 2, length * 0.3, volume * 0.07, time, attack: 0.008, echo: true)
            if voice == "pulse" { tone(frequency * 2, length * 0.6, volume * 0.06, time, echo: true) }
            if voice == "warm" { tone(frequency * 3, length * 0.5, volume * 0.035, time, echo: true) }
        }
    }
}
