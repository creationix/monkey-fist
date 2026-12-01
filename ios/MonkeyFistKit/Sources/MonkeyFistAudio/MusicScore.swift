// The score of web/music.js: six original songs, their grooves, and the seeded
// melody variations of the four arrangements. The text below is copied from
// music.js in its notation, so the two can be compared line by line.

/// Four MIDI notes; effects tune to the chord that is playing.
struct Chord: Hashable, Sendable {
    let notes: [Int]
    /// The bass note sounding under the chord (an octave below its root).
    var bass: Double { hz(notes[0] - 12) }
    /// The chord an octave up, for melodic effects.
    var melody: [Double] { notes.map { hz($0 + 12) } }
}

struct Groove: Sendable {
    /// Accents 0–9 of each sixteenth (`nil` rests); bass digits select chord tones.
    let low, hand, wood, shaker, bass: [Int?]
    let swing: Double
    /// Semitones added to the written melody.
    let register: Int
}

struct Song: Sendable {
    let title: String
    let bpm: Int
    let voice: String
    let chords: [Chord]
    /// Sixteen bars of eight eighth-note melody slots (`nil` rests).
    let bars: [[Int?]]
    let groove: Groove

    /// The song a level plays: the six songs take turns.
    static func forLevel(_ level: Int) -> Song { songs[(max(1, level) - 1) % songs.count] }

    static let songs: [Song] = [
        song("Canopy Hop", 108, "pluck",
             "48 52 55 59|45 48 52 57|53 57 60 64|55 59 62 65",
             "72 - 76 79 - 76 83 -|69 72 76 - 81 - 76 72|77 - 81 84 81 79 76 -|79 83 86 - 83 79 74 -",
             "84 - 83 79 76 - 79 83|81 79 76 - 72 76 81 -|77 81 84 86 84 - 81 77|79 - 74 79 83 81 79 -",
             "72 76 79 76 83 79 76 -|69 - 72 76 81 76 72 -|77 76 77 81 84 81 77 -|79 74 79 83 86 83 79 -",
             ["9--- --6- 7--- --5-", "--5- 8--4 --6- 9--4", "8--5 --7- --6- 5---", "6-3- 5-3- 6-3- 5-4-", "0--- --2- 0--2 --3-"], 0.06, 0),
        song("Vine Swing", 116, "marimba",
             "50 54 57 61|55 59 62 66|47 50 54 59|52 56 59 64",
             "74 78 81 - 78 74 69 -|79 83 86 83 81 79 74 -|71 74 78 - 83 78 74 -|76 80 83 80 76 - 71 -",
             "81 83 86 - 83 81 78 74|86 - 83 79 81 83 79 -|78 74 71 74 78 81 83 -|80 83 88 - 83 80 76 -",
             "74 - 78 81 85 81 78 -|79 83 86 - 90 86 83 -|71 74 78 83 81 78 74 -|76 80 83 88 83 80 76 -",
             ["8--- ---6 7--5 ----", "-4-- 8-5- --4- 9--5", "7--5 --7- --5- --6-", "5-35 6-35 5-35 6-36", "0--2 --3- 0--- -2-3"], 0.12, 0),
        song("Temple Steps", 96, "bell",
             "45 48 52 57|53 57 60 64|48 52 55 59|52 56 59 64",
             "76 - 81 - 84 81 76 -|77 - 81 84 - 81 77 -|72 76 79 - 83 - 79 76|80 - 83 88 83 - 80 -",
             "84 - 88 84 81 - 76 -|86 84 81 - 77 81 84 -|83 79 76 - 72 76 79 -|80 83 88 - 92 88 83 -",
             "76 81 84 - 88 - 84 81|77 - 81 84 89 84 81 -|79 76 72 76 83 79 76 -|80 - 83 88 83 80 76 -",
             ["9--- ---- 6--- --5-", "---4 8--- --5- 9---", "7--- --5- ---- 6---", "5--- 4-3- 5--- 4-3-", "0--- ---- 2--- --3-"], 0.04, -12),
        song("River Riddle", 92, "warm",
             "50 53 57 60|46 50 53 58|43 47 50 55|48 52 55 59",
             "69 - 74 77 - 74 72 -|70 74 77 - 81 - 77 74|67 - 71 74 79 74 71 -|72 76 79 - 83 79 76 -",
             "77 81 84 - 81 77 74 -|82 - 81 77 74 - 70 74|79 74 71 - 67 71 74 -|76 79 84 83 79 - 76 -",
             "69 74 77 - 81 77 74 -|70 - 74 77 82 77 74 -|67 71 74 - 79 74 71 -|72 - 76 79 83 79 76 -",
             ["8--- --5- 7--- --6-", "--4- 7--5 --4- 8-5-", "--6- ---4 --7- ---5", "4-3- 5-3- 4-3- 5-3-", "0--- -2-- 3--- --2-"], 0.08, 0),
        song("Bamboo Dash", 124, "pulse",
             "52 55 59 64|48 52 55 60|57 60 64 69|50 54 57 62",
             "76 79 83 88 83 79 76 71|72 76 79 84 79 76 72 67|81 84 88 93 88 84 81 76|74 78 81 86 81 78 74 69",
             "88 86 83 79 83 86 88 91|84 83 79 76 79 83 84 88|93 88 84 81 84 88 91 88|86 81 78 74 78 81 86 90",
             "76 83 79 88 83 91 88 83|72 79 76 84 79 88 84 79|81 88 84 93 88 96 93 88|74 81 78 86 81 90 86 81",
             ["9--5 --7- 8--5 --6-", "-5-4 9-6- --5- 8-69", "8--6 --7- -5-6 --7-", "6353 6354 6353 6356", "0--2 --3- 0--2 -3-2"], 0.04, -12),
        song("Moonlit Knot", 84, "glass",
             "47 50 54 59|43 47 50 55|52 55 59 64|45 49 52 57",
             "74 - - 78 81 - 78 -|71 - 74 - 79 - 74 -|76 - - 79 83 - 79 -|69 - 73 - 76 - - -",
             "81 - 86 - 83 81 78 -|79 - 83 86 - 83 79 -|83 79 76 - 79 - 83 -|76 - 81 85 81 - 76 -",
             "74 - 78 - 81 - 86 -|71 74 - 79 - 74 71 -|76 - 79 83 - 88 83 -|73 - 76 81 76 - - -",
             ["7--- ---- 5--- ----", "---- 6--- --3- 7---", "5--- ---- --4- ----", "4--- 3--- 4-2- 3---", "0--- ---- 2--- ----"], 0.1, 0),
    ]

    /// Parses music.js notation: bars separated by `|`, notes by spaces, `-` rests; a
    /// verse played twice, a bridge and a beat section make the sixteen bars.
    private static func song(_ title: String, _ bpm: Int, _ voice: String, _ chords: String,
                             _ verse: String, _ bridge: String, _ beat: String,
                             _ rhythm: [String], _ swing: Double, _ register: Int) -> Song {
        func phrase(_ text: String) -> [[Int?]] {
            text.split(separator: "|").map { $0.split(separator: " ").map { Int($0) } }
        }
        let accents = rhythm.map { $0.filter { $0 != " " }.map { $0.wholeNumberValue } }
        return Song(title: title, bpm: bpm, voice: voice,
                    chords: phrase(chords).map { Chord(notes: $0.compactMap { $0 }) },
                    bars: phrase(verse) + phrase(verse) + phrase(bridge) + phrase(beat),
                    groove: Groove(low: accents[0], hand: accents[1], wood: accents[2], shaker: accents[3],
                                   bass: accents[4], swing: swing, register: register - 12))
    }
}

/// Each 16-bar pass of a song takes the next arrangement; the drift pass rests the ear.
enum Arrangement: Int, CaseIterable, Sendable {
    case theme, variation, drift, `return`

    init(pass: Int) { self = Arrangement.allCases[pass % 4] }

    /// How far the melody strays from the score (the very first theme is exact).
    var stray: Double {
        switch self {
        case .theme: 0.12
        case .variation: 0.35
        case .drift: 0.2
        case .return: 0.25
        }
    }
}

extension Song {
    /// The melody note of a bar's eighth-note slot on a pass: the written note, or a small
    /// variation seeded by level, pass, bar and slot (a dropped note, a step to a nearby
    /// chord tone, an octave, or a passing note). A drift pass rests on odd bars.
    func melodyNote(level: Int, bar: Int, slot: Int, pass: Int) -> Int? {
        let arrangement = Arrangement(pass: pass), written = bars[bar][slot]
        if arrangement == .drift && bar % 2 == 1 { return nil }
        let stray = arrangement == .theme && pass < 4 ? 0 : arrangement.stray
        guard stray > 0 else { return written }
        func roll(_ k: Int) -> Double { seededHash(level, pass, bar, slot, k) }
        let tones = Set(chords[bar % chords.count].notes.map { $0 % 12 })
        func nearest(_ note: Int, _ direction: Int) -> Int {
            (1..<12).lazy.map { note + $0 * direction }.first { tones.contains(($0 + 120) % 12) } ?? note
        }
        guard let written else {
            let previous = slot > 0 ? bars[bar][slot - 1] : nil
            guard let previous, roll(0) < 0.4 * stray else { return nil }
            return nearest(previous, roll(1) < 0.5 ? 1 : -1)
        }
        if slot > 0 && roll(2) < 0.5 * stray { return nil } // never the downbeat
        if roll(3) < 0.5 * stray { return nearest(written, roll(4) < 0.5 ? 1 : -1) }
        let octave = written + (written > 84 ? -12 : 12)
        return roll(5) < 0.2 * stray && (64...96).contains(octave) ? octave : written
    }
}

/// music.js's small seeded hash in [0, 1): 32-bit FNV-style mixing.
func seededHash(_ values: Int...) -> Double {
    var h: UInt32 = 2_166_136_261
    for value in values {
        h = (h ^ UInt32(truncatingIfNeeded: value)) &* 16_777_619
        h ^= h >> 13
    }
    return Double(h) / 4_294_967_296
}
