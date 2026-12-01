// Plays the synthesized effects and music through AVAudioEngine, as web/audio.js
// does with Web Audio. Effects are rendered once into buffers and played from a
// small pool of player nodes; music is rendered bar by bar off the main actor
// and streamed into its own node, one bar playing while the next waits.
import AVFoundation

/// The game's sound effects and music, each with its own level.
@MainActor
public final class GameAudio {
    /// The sound effects level; new players start with Soft effects.
    public var soundLevel: AudioLevel = .soft
    /// The music level; new players start with music Off.
    public var musicLevel: AudioLevel = .off {
        didSet { musicNode.volume = musicVolume; syncMusic() }
    }

    /// Seconds without a tap after which the music eases back while the player thinks.
    public static let thinkingDelay: Duration = .seconds(20)

    private nonisolated static let sampleRate = 44_100.0
    private let engine = AVAudioEngine()
    private let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
    private let effectNodes = (0..<8).map { _ in AVAudioPlayerNode() }
    private let musicNode = AVAudioPlayerNode()
    private var nextEffectNode = 0
    private var clips: [ClipKey: AVAudioPCMBuffer] = [:]
    private var lastPlayed: [String: ContinuousClock.Instant] = [:]

    private var level = 1, musicPaused = false, suspended = false
    private var lastActivity = ContinuousClock.now
    private var stream: Task<Void, Never>?
    /// Increases whenever a music stream stops, so stale callbacks are ignored.
    private var generation = 0
    /// The chords of the bars scheduled on the music node; the first is playing.
    private var queuedChords: [Chord] = []
    private var barPlayed: CheckedContinuation<Void, Never>?
    private var observers: [any NSObjectProtocol] = []
    /// Diagnostics: told why each effect did or did not play.
    public var trace: ((String) -> Void)?

    public init() {
        #if os(iOS)
        // Ambient: respect the silent switch and mix with other apps' audio.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        #endif
        for node in effectNodes + [musicNode] {
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
        }
        // A peak limiter stands in for the web game's compressor on the mixed output.
        let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
            componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
        engine.attach(limiter)
        engine.connect(engine.mainMixerNode, to: limiter, format: nil)
        engine.connect(limiter, to: engine.outputNode, format: nil)
        observe()
        prerender()
    }

    isolated deinit {
        stream?.cancel()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    /// Plays an effect unless effects are off, or the same effect played moments ago.
    public func play(_ effect: SoundEffect) {
        trace?("effect \(effect.name) level=\(soundLevel) suspended=\(suspended) running=\(engine.isRunning)")
        guard soundLevel != .off, !suspended else { return }
        let now = ContinuousClock.now
        if let last = lastPlayed[effect.name], now - last < effect.minimumGap { return }
        lastPlayed[effect.name] = now
        guard startEngine() else { trace?("effect: engine did not start"); return }
        guard let clip = clip(for: effect) else { trace?("effect: no clip"); return }
        let node = effectNodes[nextEffectNode]
        nextEffectNode = (nextEffectNode + 1) % effectNodes.count
        node.volume = soundLevel == .full ? 1 : 0.25 // sounds.js: Soft .15, Full .6
        // The effect players keep running between sounds: starting a stopped player
        // blocks the main thread for 10-20 ms on a device, which drops frames.
        node.scheduleBuffer(clip, at: nil, options: .interrupts)
        if !node.isPlaying { node.play() }
        trace?("effect \(effect.name) played in \(String(format: "%.1f", (ContinuousClock.now - now) / .milliseconds(1))) ms")
    }

    /// Starts the song of a level (the six songs take turns) from its first bar. Call it
    /// on every level start, even with music off: effects are tuned to the level's song.
    public func startMusic(level: Int) {
        self.level = max(1, level)
        lastActivity = .now
        stopStream()
        musicPaused = false
        syncMusic()
    }

    /// Fades the music out, as while a menu or dialog is open.
    public func pauseMusic() {
        musicPaused = true
        syncMusic()
    }

    /// Restarts the paused song from its first bar, as the web game does.
    public func resumeMusic() {
        musicPaused = false
        syncMusic()
    }

    /// Call on every player tap: the music returns from its quieter thinking passage.
    public func noteActivity() { lastActivity = .now }

    /// Call when the app leaves the foreground: stops the music and the engine.
    public func suspend() {
        suspended = true
        stopStream(fade: false)
        engine.stop()
    }

    /// Call when the app returns to the foreground.
    public func resume() {
        suspended = false
        syncMusic()
    }

    // MARK: Effects

    private struct ClipKey: Hashable {
        let effect: SoundEffect, chord: Chord?
    }

    /// The chord effects tune to: the bar playing now, else the level's first chord.
    private var currentChord: Chord { queuedChords.first ?? Song.forLevel(level).chords[0] }

    private func clip(for effect: SoundEffect) -> AVAudioPCMBuffer? {
        let key = ClipKey(effect: effect.canonical, chord: effect.usesChord ? currentChord : nil)
        if let clip = clips[key] { return clip }
        // Pops and reflections vary with the music's chord: bound the cache.
        if clips.count > 120 { clips = clips.filter { $0.key.chord == nil } }
        let clip = buffer(EffectSynth.render(key.effect, chord: currentChord, sampleRate: Self.sampleRate))
        clips[key] = clip
        return clip
    }

    /// Renders the effects that do not follow the music off the main actor.
    private func prerender() {
        let effects: [SoundEffect] = [.click, .activate, .slide, .spring, .bump, .thud, .blocked, .undo, .hint, .lose]
        let chord = currentChord
        Task {
            let rendered = await Self.render(effects, chord: chord)
            for (effect, samples) in rendered where clips[ClipKey(effect: effect, chord: nil)] == nil {
                clips[ClipKey(effect: effect, chord: nil)] = buffer(samples)
            }
        }
    }

    @concurrent
    private static func render(_ effects: [SoundEffect], chord: Chord) async -> [(SoundEffect, [Float])] {
        effects.map { ($0, EffectSynth.render($0, chord: chord, sampleRate: sampleRate)) }
    }

    private func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) }
        return buffer
    }

    // MARK: Music

    /// music.js: Soft is .55 and Full 1.15 before the limiter; bars are rendered at Full.
    private var musicVolume: Float { musicLevel == .full ? 1 : 0.55 / 1.15 }

    private func syncMusic() {
        let audible = musicLevel != .off && !musicPaused && !suspended
        if audible && stream == nil { startStream() } else if !audible && stream != nil { stopStream() }
    }

    private func startStream() {
        guard startEngine() else { return }
        musicNode.stop()
        musicNode.volume = musicVolume
        let generation = generation, level = level
        stream = Task { [weak self] in
            var synth = MusicSynth(level: level, sampleRate: Self.sampleRate)
            while let self, !Task.isCancelled {
                let chord = synth.chord, thinking = ContinuousClock.now - lastActivity > Self.thinkingDelay
                let samples: [Float]
                (synth, samples) = await Self.renderBar(synth, thinking: thinking)
                guard !Task.isCancelled, generation == self.generation else { return }
                await enqueue(samples, chord: chord, generation: generation)
            }
        }
    }

    @concurrent
    private static func renderBar(_ synth: MusicSynth, thinking: Bool) async -> (MusicSynth, [Float]) {
        var synth = synth
        let samples = synth.renderBar(thinking: thinking)
        return (synth, samples)
    }

    /// Schedules a bar, then waits while two bars are queued.
    private func enqueue(_ samples: [Float], chord: Chord, generation: Int) async {
        guard let bar = buffer(samples) else { return }
        queuedChords.append(chord)
        // The handler runs on an audio thread; hop to the main actor.
        musicNode.scheduleBuffer(bar, completionCallbackType: .dataPlayedBack) { @Sendable [weak self] _ in
            Task { @MainActor in self?.played(generation) }
        }
        musicNode.play()
        while queuedChords.count >= 2 && generation == self.generation {
            await withCheckedContinuation { barPlayed = $0 }
        }
    }

    private func played(_ generation: Int) {
        guard generation == self.generation, !queuedChords.isEmpty else { return }
        queuedChords.removeFirst()
        barPlayed?.resume()
        barPlayed = nil
    }

    private func stopStream(fade: Bool = true) {
        generation += 1
        stream?.cancel()
        stream = nil
        queuedChords = []
        barPlayed?.resume()
        barPlayed = nil
        guard fade else { return musicNode.stop() }
        // A short fade instead of a click; a new stream stops the node itself.
        let generation = generation, node = musicNode, volume = node.volume
        Task {
            for step in 1...4 {
                try? await Task.sleep(for: .milliseconds(20))
                guard generation == self.generation else { return }
                node.volume = volume * Float(4 - step) / 4
            }
            node.stop()
            node.volume = musicVolume
        }
    }

    // MARK: Engine

    private func startEngine() -> Bool {
        if engine.isRunning { return true }
        do {
            #if os(iOS)
            try AVAudioSession.sharedInstance().setActive(true)
            #endif
            try engine.start()
            for node in effectNodes { node.play() }
            return true
        } catch {
            trace?("engine start failed: \(error)")
            return false // Audio is optional; the game plays on silently.
        }
    }

    /// After an interruption or a route or format change the engine has stopped: restart
    /// the music (from its first bar) and let the next effect restart the engine.
    private func observe() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.trace?("engine configuration change")
                self?.restartMusic(resume: true)
            }
        })
        #if os(iOS)
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil,
                                            queue: .main) { [weak self] note in
            let ended = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.ended.rawValue
            MainActor.assumeIsolated {
                self?.trace?("audio interruption ended=\(ended)")
                self?.restartMusic(resume: ended)
            }
        })
        #endif
    }

    private func restartMusic(resume: Bool) {
        stopStream(fade: false)
        if resume { syncMusic() }
    }
}
