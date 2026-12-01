// Saved progress, as app.js keeps it under its save key: best scores for every
// set (Journey and each Custom set, by set code), Journey chapter unlocks, the
// last Custom options and set played, and the settings. Scores belong to
// generated boards, so they are cleared when gridVersion changes; chapter
// unlocks are kept. Stored as JSON in UserDefaults.
import Foundation
import MonkeyFistAudio
import MonkeyFistCore
import Observation

struct Best: Codable, Equatable {
    var taps: Int
    var stars: Int
}

enum MoveSpeed: String, Codable, CaseIterable {
    case slow, normal, fast
    var factor: Double { self == .slow ? 0.5 : (self == .fast ? 2 : 1) }
    var label: String { rawValue.capitalized }
}

@MainActor @Observable final class Progress {
    static let key = "monkey-fist-unified-v1"

    private struct Saved: Codable {
        var version: Int
        var chapterSets: [String: Int]
        var sound: String
        var music: String
        var speed: String
        var highContrast: Bool
        var code: String
        var custom: String?
        var sets: [String: [String: Best]]
    }

    var sets: [String: [Int: Best]] = [:]
    var chapterSets: [String: Int] = [:]
    /// The last Custom options, offered again when Custom is chosen.
    var custom = customSet(seed: "MONKEYFIST", count: 30)
    /// The set played last, shown first on Levels.
    var code = journeyCode
    var sound: AudioLevel = .soft { didSet { save() } }
    var music: AudioLevel = .off { didSet { save() } }
    var speed: MoveSpeed = .normal { didSet { save() } }
    var highContrast = false { didSet { save() } }

    private let defaults: UserDefaults?
    private var loading = false

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        load()
    }

    func scores(_ code: String) -> [Int: Best] { sets[code] ?? [:] }
    func chapters(_ code: String) -> Int { chapterSets[code] ?? 1 }
    func available(_ o: SetOpts) -> Int { setAvailable(o, chapters(setCode(o))) }

    private func load() {
        guard let data = defaults?.data(forKey: Self.key),
              let s = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        loading = true
        defer { loading = false }
        sound = AudioLevel(rawValue: s.sound) ?? .soft
        music = AudioLevel(rawValue: s.music) ?? .off
        speed = MoveSpeed(rawValue: s.speed) ?? .normal
        highContrast = s.highContrast
        chapterSets = s.chapterSets
        if let c = s.custom.flatMap(parseCode) { custom = c }
        if parseCode(s.code) != nil { code = s.code }
        guard s.version == gridVersion else { return }
        for (set, scores) in s.sets {
            var out: [Int: Best] = [:]
            for (k, v) in scores { if let i = Int(k) { out[i] = v } }
            sets[set] = out
        }
    }

    func save() {
        guard !loading, let defaults else { return }
        let s = Saved(version: gridVersion, chapterSets: chapterSets, sound: sound.rawValue, music: music.rawValue,
                      speed: speed.rawValue, highContrast: highContrast, code: code, custom: setCode(custom),
                      sets: sets.filter { !$0.value.isEmpty }.mapValues { s in
                          Dictionary(uniqueKeysWithValues: s.map { ("\($0.key)", $0.value) })
                      })
        if let data = try? JSONEncoder().encode(s) { defaults.set(data, forKey: Self.key) }
    }

    /// Record a finished level. Returns the number of chapters newly opened.
    @discardableResult
    func record(_ index: Int, taps: Int, stars: Int, code: String) -> Int {
        var scores = sets[code] ?? [:]
        if let old = scores[index], !(stars > old.stars || (stars == old.stars && taps < old.taps)) {
        } else {
            scores[index] = Best(taps: taps, stars: stars)
        }
        sets[code] = scores
        let previous = chapters(code)
        if code == journeyCode { chapterSets[code] = journeyUnlock(previous, index) }
        save()
        return chapters(code) - previous
    }
}
