import Foundation
import Testing
@testable import MonkeyFistAudio

private let rate = 22_050.0

private func rms(_ samples: [Float]) -> Double {
    (samples.reduce(0) { $0 + Double($1 * $1) } / Double(max(1, samples.count))).squareRoot()
}

private let allEffects: [SoundEffect] = [.click, .activate, .slide, .spring, .bump, .thud, .blocked, .undo, .hint, .lose]
    + (0..<3).map { .reflect(turn: $0) } + (1...30).map { .pop(streak: $0) } + (0...3).map { .win(stars: $0) }

@Suite("Sound effects")
struct EffectTests {
    let chord = Song.songs[0].chords[0]

    @Test(arguments: allEffects)
    func rendersAudibleFiniteClip(_ effect: SoundEffect) {
        let clip = EffectSynth.render(effect, chord: chord, sampleRate: rate)
        #expect(!clip.isEmpty)
        #expect(clip.allSatisfy { $0.isFinite && abs($0) < 1 })
        #expect(rms(clip) > 0.001)
    }

    /// The clip lasts until its latest voice ends (tones ring .03 s past their envelope).
    static let durations: [(SoundEffect, Double)] = [
        (.activate, 0.085), (.slide, 0.3), (.spring, 0.41), (.bump, 0.31), (.undo, 0.19), (.hint, 0.52),
        (.pop(streak: 1), 0.48), (.pop(streak: 10), 0.76), (.win(stars: 0), 1.44), (.win(stars: 3), 1.63), (.lose, 1.14),
    ]

    @Test(arguments: durations)
    func lastsAsLongAsItsVoices(_ effect: SoundEffect, seconds: Double) {
        let clip = EffectSynth.render(effect, chord: chord, sampleRate: rate)
        #expect(abs(Double(clip.count) / rate - seconds) < 0.001)
    }

    @Test func effectsFollowTheMusicChord() {
        let low = Song.songs[3].chords[2], high = Song.songs[0].chords[0]
        #expect(EffectSynth.render(.pop(streak: 1), chord: low, sampleRate: rate)
            != EffectSynth.render(.pop(streak: 1), chord: high, sampleRate: rate))
        #expect(EffectSynth.render(.undo, chord: low, sampleRate: rate) == EffectSynth.render(.undo, chord: high, sampleRate: rate))
    }

    @Test func variantsShareClipsAndRateLimits() {
        #expect(SoundEffect.pop(streak: 61).canonical == .pop(streak: 1))
        #expect(SoundEffect.pop(streak: 0).canonical == .pop(streak: 1))
        #expect(SoundEffect.reflect(turn: -4).canonical == .reflect(turn: 1))
        #expect(SoundEffect.win(stars: 9).canonical == .win(stars: 3))
        #expect(SoundEffect.pop(streak: 3).name == SoundEffect.pop(streak: 4).name)
        #expect(SoundEffect.win(stars: 1).minimumGap == .milliseconds(150))
    }
}

@Suite("Music")
struct MusicTests {
    @Test func sixSongsTakeTurnsByLevel() {
        #expect(Set(Song.songs.map(\.title)).count == 6)
        for song in Song.songs {
            #expect(song.bars.count == 16 && song.bars.allSatisfy { $0.count == 8 })
            #expect(song.chords.count == 4 && song.chords.allSatisfy { $0.notes.count == 4 })
            for accents in [song.groove.low, song.groove.hand, song.groove.wood, song.groove.shaker, song.groove.bass] {
                #expect(accents.count == 16)
            }
        }
        #expect(Song.forLevel(7).title == Song.forLevel(1).title)
        #expect(Song.forLevel(0).title == "Canopy Hop")
    }

    @Test(arguments: 1...6)
    func barsRenderAudibleDeterministicPCMAtTheSongsTempo(level: Int) {
        var synth = MusicSynth(level: level, sampleRate: rate), again = synth
        let bar = synth.renderBar(thinking: false)
        #expect(bar == again.renderBar(thinking: false))
        #expect(bar.count == Int((240 / Double(synth.song.bpm) * rate).rounded()))
        #expect(bar.allSatisfy { $0.isFinite && abs($0) < 1 })
        #expect((0.005..<0.5).contains(rms(bar)))
    }

    @Test func firstThemeFollowsTheScoreDriftRestsAndVariationsAreSeeded() {
        for song in Song.songs {
            for bar in 0..<16 {
                for slot in 0..<8 {
                    #expect(song.melodyNote(level: 1, bar: bar, slot: slot, pass: 0) == song.bars[bar][slot])
                    if bar % 2 == 1 { #expect(song.melodyNote(level: 1, bar: bar, slot: slot, pass: 2) == nil) }
                    #expect(song.melodyNote(level: 7, bar: bar, slot: slot, pass: 5)
                        == song.melodyNote(level: 7, bar: bar, slot: slot, pass: 5))
                }
            }
        }
        let song = Song.songs[0]
        func melody(level: Int, pass: Int) -> [Int?] {
            (0..<16).flatMap { bar in (0..<8).map { song.melodyNote(level: level, bar: bar, slot: $0, pass: pass) } }
        }
        #expect(melody(level: 1, pass: 1) != melody(level: 1, pass: 0))
        #expect(melody(level: 1, pass: 1) != melody(level: 2, pass: 1))
    }

    /// The same values as music.js's `hash`, computed with JavaScript's Math.imul.
    @Test func hashMatchesTheWebGame() {
        #expect(abs(seededHash(1, 0, 0, 0, 0) - 0.85117572871968150) < 1e-12)
        #expect(abs(seededHash(7, 5, 3, 2, 4) - 0.35471013211645186) < 1e-12)
    }

    @Test func thinkingEasesBackOverFourBarsAndActivityRestoresItInTwo() {
        var calm = MusicSynth(level: 1, sampleRate: rate), active = calm
        var calmEnergy = 0.0, activeEnergy = 0.0
        for _ in 0..<4 {
            calmEnergy += rms(calm.renderBar(thinking: true))
            activeEnergy += rms(active.renderBar(thinking: false))
        }
        #expect(calm.calm == 1)
        #expect(calmEnergy < activeEnergy)
        _ = calm.renderBar(thinking: false)
        #expect(calm.calm == 0.5)
        _ = calm.renderBar(thinking: false)
        #expect(calm.calm == 0)
    }

    @Test func barBoundariesKeepTempoWithoutDrift() {
        var synth = MusicSynth(level: 6, sampleRate: rate)
        let frames = (0..<8).reduce(0) { total, _ in total + synth.renderBar(thinking: false).count }
        #expect(frames == Int((8 * synth.barSeconds * rate).rounded()))
    }

    @Test func passesFollowTheFourArrangements() {
        #expect((0..<8).map { Arrangement(pass: $0) } == [.theme, .variation, .drift, .return, .theme, .variation, .drift, .return])
    }
}

@Suite("Playback")
@MainActor
struct PlaybackTests {
    /// Builds the engine graph and drives the API with both levels off, so nothing plays.
    @Test func controlsWorkWhileSilent() {
        let audio = GameAudio()
        audio.soundLevel = .off
        audio.play(.pop(streak: 3))
        audio.startMusic(level: 4)
        audio.noteActivity()
        audio.pauseMusic()
        audio.resumeMusic()
        audio.suspend()
        audio.resume()
        #expect(audio.musicLevel == .off)
    }
}
