// App-wide state: which screen is showing, saved progress and settings, the
// level cache and the audio engine.
import MonkeyFistAudio
import MonkeyFistCore
import MonkeyFistGame
import Observation
import SwiftUI

enum Screen: Equatable {
    case levels
    case game(code: String, index: Int)
}

@MainActor @Observable final class AppModel {
    let progress: Progress
    let store = LevelStore()
    /// Built on first use, after the first frame: setting up the audio graph
    /// takes a noticeable part of launch otherwise.
    @ObservationIgnored lazy var audio: GameAudio = {
        let a = GameAudio()
        a.soundLevel = progress.sound
        a.musicLevel = progress.music
        if TouchTrace.on { a.trace = { TouchTrace.log("audio " + $0) } }
        return a
    }()
    var screen = Screen.levels { didSet { chromeChanged?() } }
    var settingsOpen = false
    /// Tells the root view controller to update its system-gesture preferences.
    @ObservationIgnored var chromeChanged: (() -> Void)?

    var playing: Bool { if case .game = screen { true } else { false } }

    init(progress: Progress = Progress()) {
        self.progress = progress
    }

    func applyAudioSettings() {
        audio.soundLevel = progress.sound
        audio.musicLevel = progress.music
    }

    func play(_ code: String, _ index: Int) {
        progress.code = code
        progress.save()
        screen = .game(code: code, index: index)
    }

    func click() { audio.play(.click) }

    /// The puzzle in progress, kept while the level list shows so Continue
    /// returns to it with its taps and undos.
    @ObservationIgnored private(set) var current: GameController?

    func controller(_ code: String, _ index: Int) -> GameController {
        if let c = current, c.code == code, c.index == index, c.finished == nil { return c }
        let c = GameController(app: self, code: code, index: index)
        current = c
        return c
    }

    /// The unfinished puzzle of a set, if any.
    func continuing(_ code: String) -> Int? {
        guard let c = current, c.code == code, c.finished == nil, c.game != nil else { return nil }
        return c.index
    }
}

/// One puzzle being played: the game state plus the values SwiftUI shows,
/// refreshed after every frame and tap.
@MainActor @Observable final class GameController {
    let code: String
    let index: Int
    let set: SetOpts
    private(set) var game: GameState?
    private(set) var failed = false
    // Mirrors of the game state for the HUD.
    private(set) var taps = 0
    private(set) var undos = 3
    private(set) var ropesLeft = 0
    private(set) var notice = ""
    private(set) var canUndo = false
    private(set) var canHint = false
    private(set) var canSolve = false
    private(set) var zoomed = false
    private(set) var finished: Int?
    private(set) var unlocked = 0

    @ObservationIgnored private let app: AppModel

    init(app: AppModel, code: String, index: Int) {
        self.app = app
        self.code = code
        self.index = index
        set = parseCode(code) ?? journeyOpts
    }

    var title: String { "Level \(index + 1)" }
    var par: Int { game?.par ?? 0 }
    var hex: Bool { game?.board.hex ?? levelSpec(set, index).hex }
    var hasNext: Bool { index + 1 < app.progress.available(set) }

    func load() async {
        if game != nil {
            app.audio.startMusic(level: index + 1)
            return
        }
        guard let level = await app.store.level(code, index) else {
            failed = true
            return
        }
        let g = GameState(level) { [weak self] kind, arg in self?.sound(kind, arg) }
        g.speedFactor = app.progress.speed.factor
        g.onFinish = { [weak self] stars in self?.finish(stars) }
        game = g
        app.store.prefetch(code, index + 1)
        app.audio.startMusic(level: index + 1)
        refresh()
    }

    private func sound(_ kind: Sfx, _ arg: Int) {
        let effect: SoundEffect = switch kind {
        case .activate: .activate
        case .slide: .slide
        case .reflect: .reflect(turn: arg)
        case .spring: .spring
        case .pop: .pop(streak: arg)
        case .bump: .bump
        case .thud: .thud
        case .blocked: .blocked
        case .undo: .undo
        case .hint: .hint
        case .win: .win(stars: arg)
        }
        app.audio.play(effect)
    }

    private func finish(_ stars: Int) {
        unlocked = app.progress.record(index, taps: game?.taps ?? 0, stars: stars, code: code)
        finished = stars
        app.audio.pauseMusic()
    }

    func refresh() {
        guard let g = game else { return }
        if taps != g.taps { taps = g.taps }
        if undos != g.undos { undos = g.undos }
        if ropesLeft != g.ropesLeft { ropesLeft = g.ropesLeft }
        if notice != g.notice { notice = g.notice }
        if canUndo != g.canUndo { canUndo = g.canUndo }
        if canHint != g.canHint { canHint = g.canHint }
        if canSolve != g.canAutoSolve { canSolve = g.canAutoSolve }
        let z = g.zoom > 1.001
        if zoomed != z { zoomed = z }
    }

    func tapped() {
        app.audio.noteActivity()
        refresh()
    }

    func undo() { game?.undo(); refresh() }
    func hint() { game?.showHint(); app.audio.noteActivity(); refresh() }
    func solve() { game?.autoSolve(); refresh() }

    func restart() {
        game?.restart()
        finished = nil
        unlocked = 0
        app.audio.startMusic(level: index + 1)
        refresh()
    }

    func applySettings() {
        game?.speedFactor = app.progress.speed.factor
    }
}
