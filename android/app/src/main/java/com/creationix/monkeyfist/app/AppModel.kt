// The app's state across screens: saved progress, the level store, audio, the set
// shown on Levels (draft) and the set and puzzle in play. The puzzle stays here
// while Levels or Settings is open, so Continue returns to the same board.
package com.creationix.monkeyfist.app

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.creationix.monkeyfist.app.audio.AudioLevel
import com.creationix.monkeyfist.app.audio.MusicPlayer
import com.creationix.monkeyfist.app.audio.SoundEffects
import com.creationix.monkeyfist.app.game.GameState
import com.creationix.monkeyfist.core.SetOpts
import com.creationix.monkeyfist.core.customSet
import com.creationix.monkeyfist.core.journeyOpts
import com.creationix.monkeyfist.core.parseCode
import com.creationix.monkeyfist.core.setCode

enum class Screen { LEVELS, GAME }

class Result(val stars: Int, val text: String, val unlocked: String, val hasNext: Boolean)

val MOVE_SPEEDS = mapOf("slow" to 0.5, "normal" to 1.0, "fast" to 2.0)

class AppModel(context: Context) {
    private val resolver = context.applicationContext.contentResolver
    val progress = Progress.load(context)
    val store = LevelStore()
    val sfx = SoundEffects(context.applicationContext)
    val music = MusicPlayer(context.applicationContext)

    var screen by mutableStateOf(Screen.LEVELS)
    var settingsOpen by mutableStateOf(false)
    var draft by mutableStateOf(parseCode(progress.code) ?: journeyOpts)
        private set
    var opts by mutableStateOf(draft)
    var index by mutableIntStateOf(0)
    var game by mutableStateOf<GameState?>(null)
    var loading by mutableStateOf(false)
    var failed by mutableStateOf(false)
    var result by mutableStateOf<Result?>(null)

    /** Bumped whenever plain (non-snapshot) state changes, so screens redraw. */
    var version by mutableIntStateOf(0)

    private var foreground = true

    init {
        applyAudio()
        sfx.warmUp()
    }

    fun touch() {
        version++
    }

    /** Change a setting, save it, and apply it everywhere without resetting the board. */
    fun update(change: () -> Unit) {
        change()
        progress.save()
        applyAudio()
        game?.let { configure(it) }
        touch()
    }

    private fun level(s: String) = when (s) {
        "off" -> AudioLevel.OFF
        "full" -> AudioLevel.FULL
        else -> AudioLevel.SOFT
    }

    private fun applyAudio() {
        sfx.setLevel(level(progress.sound))
        music.setLevel(level(progress.music))
        syncMusic()
    }

    private fun configure(g: GameState) {
        g.speedFactor = MOVE_SPEEDS[progress.speed] ?: 1.0
        g.graphics = progress.graphics
        // The system's "Remove animations" switch, as the web game reads prefers-reduced-motion.
        g.reducedMotion = android.provider.Settings.Global.getFloat(
            resolver, android.provider.Settings.Global.ANIMATOR_DURATION_SCALE, 1f,
        ) == 0f
    }

    // ------------------------------------------------------------ Levels

    fun chooseSet(o: SetOpts) {
        draft = o
        if (!o.journey) {
            progress.custom = o
            progress.save()
        }
        touch()
    }

    fun chooseCustom() {
        if (!draft.journey) return
        chooseSet(progress.custom ?: customSet())
    }

    fun isCurrent(o: SetOpts, i: Int) = game != null && i == index && setCode(o) == setCode(opts)

    /** Home offers the level in progress, or else the first open level without a score. */
    fun playAction(): Pair<String, () -> Unit> {
        val g = game
        if (g != null && !g.ended && setCode(draft) == setCode(opts)) return "Continue level ${index + 1}" to { showGame() }
        val scores = progress.scoresFor(setCode(draft))
        var i = 0
        while (scores.containsKey(i)) i++
        val resume = minOf(i, progress.availableFor(draft) - 1)
        return "Play level ${resume + 1}" to { play(draft, resume) }
    }

    fun play(o: SetOpts, i: Int) {
        opts = o
        progress.code = setCode(o)
        if (!o.journey) progress.custom = o
        progress.save()
        start(i)
    }

    fun showLevels() {
        draft = opts
        result = null
        screen = Screen.LEVELS
        syncMusic()
        touch()
    }

    private fun showGame() {
        screen = Screen.GAME
        syncMusic()
    }

    // ------------------------------------------------------------ Settings

    fun openSettings() {
        settingsOpen = true
        syncMusic()
    }

    fun closeSettings() {
        settingsOpen = false
        syncMusic()
    }

    // ------------------------------------------------------------ the puzzle

    private var loadSerial = 0

    fun start(i: Int) {
        index = i
        result = null
        game = null
        failed = false
        loading = true
        screen = Screen.GAME
        syncMusic()
        val serial = ++loadSerial
        val code = setCode(opts)
        store.get(code, i) { level ->
            if (serial != loadSerial) return@get
            loading = false
            if (level == null) {
                failed = true
                return@get
            }
            val g = GameState(level) { kind, arg -> sfx.play(kind, arg) }
            configure(g)
            g.onFinish = { stars -> finished(g, stars) }
            game = g
            syncMusic()
            if (i + 1 < progress.availableFor(opts)) store.prefetch(code, i + 1)
            touch()
        }
    }

    fun restart() {
        val g = game ?: return
        g.restart()
        result = null
        syncMusic()
        touch()
    }

    fun next() = start(index + 1)

    /** Every player action keeps the music lively (it thins out when idle). */
    fun activity() = music.activity()

    private fun finished(g: GameState, stars: Int) {
        val code = setCode(opts)
        val previous = progress.chaptersFor(code)
        val opened = progress.record(code, index, g.taps, stars)
        val now = progress.chaptersFor(code)
        val unlocked = if (opened > 0) "Levels ${previous * 10 + 1}–${now * 10} unlocked!"
        else if (opts.journey && index == 119) "Journey complete. Make a new tangle in Custom." else ""
        result = Result(
            stars,
            if (g.usedAuto) "Auto-solved · 0 stars" else "${g.taps} ${if (g.taps == 1) "tap" else "taps"} · par ${g.par}",
            unlocked,
            index + 1 < progress.availableFor(opts),
        )
        syncMusic()
        touch()
    }

    // ------------------------------------------------------------ lifecycle

    /** Music plays only during a puzzle in progress, in the foreground, with no menu open. */
    fun syncMusic() {
        val g = game
        val playing = foreground && screen == Screen.GAME && !settingsOpen && result == null && g != null && !g.ended
        if (playing == musicOn) return
        musicOn = playing
        if (playing) music.startLevel(index + 1) else music.stop()
    }

    private var musicOn = false

    fun onForeground(visible: Boolean) {
        foreground = visible
        // No effects while hidden, as the web game; music stops and restarts the song.
        if (visible) applyAudio() else sfx.setLevel(AudioLevel.OFF)
        syncMusic()
    }

    fun release() {
        sfx.release()
        music.release()
    }
}
