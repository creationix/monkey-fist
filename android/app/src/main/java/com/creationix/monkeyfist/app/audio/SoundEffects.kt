// Plays the synthesized effects (SfxSynth.kt), rate-limited per effect as sounds.js does.
//
// Playback is one long-lived streaming AudioTrack fed by a small mixer thread, rather
// than a MODE_STATIC AudioTrack per clip: one track opened at the device's native sample
// rate with PERFORMANCE_MODE_LOW_LATENCY can take the fast mixer path, overlapping effects
// are summed in our own mixer (up to 8 voices, like the Flutter app's player pool), and
// starting a sound costs a list insert instead of creating, filling and starting a track.
// The mixer writes short blocks so a new sound is heard within about one block plus the
// track's minimum buffer. Clips are rendered once per (kind, arg) on a background thread
// directly at the native rate. When nothing is playing the mixer thread sleeps on a lock,
// so an idle game does no audio work. Audio failures never reach the game.
package com.creationix.monkeyfist.app.audio

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.SystemClock
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

class SoundEffects(context: Context) {
    private val rate = AudioTrack.getNativeOutputSampleRate(AudioManager.STREAM_MUSIC).takeIf { it in 8000..192000 } ?: 48000
    private val framesPerBlock = (context.getSystemService(AudioManager::class.java)
        ?.getProperty(AudioManager.PROPERTY_OUTPUT_FRAMES_PER_BUFFER)?.toIntOrNull() ?: 256).coerceIn(64, 1024)
    private val renderer = Executors.newSingleThreadExecutor { Thread(it, "sfx-render").apply { isDaemon = true } }
    private val clips = ConcurrentHashMap<Pair<Sfx, Int>, ShortArray>()
    private val lastAt = HashMap<Sfx, Long>()
    private val lock = Object()
    private class Voice(val clip: ShortArray, var at: Int = 0)
    private val voices = ArrayList<Voice>() // guarded by lock
    @Volatile private var level = AudioLevel.SOFT // Effects start Soft, as in the web game.
    @Volatile private var released = false
    private var mixer: Thread? = null // guarded by lock

    fun setLevel(level: AudioLevel) {
        this.level = level
        if (level == AudioLevel.OFF) synchronized(lock) { voices.clear() }
    }

    /** Render the common clips ahead of the first tap. */
    fun warmUp() {
        if (level == AudioLevel.OFF) return
        renderer.execute {
            for (k in listOf(Sfx.ACTIVATE, Sfx.SLIDE, Sfx.THUD, Sfx.BLOCKED, Sfx.POP, Sfx.REFLECT, Sfx.SPRING)) clip(k, 1)
        }
    }

    /** Main-thread safe and non-blocking: a clip that is not rendered yet plays once it is. */
    fun play(kind: Sfx, arg: Int = 0) {
        if (level == AudioLevel.OFF || released) return
        val now = SystemClock.elapsedRealtime()
        val last = lastAt[kind]
        if (last != null && now - last < kind.gapMs) return
        lastAt[kind] = now
        val ready = clips[kind to sfxArg(kind, arg)]
        if (ready != null) enqueue(ready) else renderer.execute { clip(kind, arg)?.let(::enqueue) }
    }

    fun release() {
        released = true
        synchronized(lock) { voices.clear(); lock.notifyAll() }
        renderer.shutdownNow()
    }

    private fun clip(kind: Sfx, arg: Int): ShortArray? = try {
        val a = sfxArg(kind, arg)
        clips.getOrPut(kind to a) { renderSfx(kind, a, rate, gain = .6) }
    } catch (_: Throwable) { null }

    private fun enqueue(clip: ShortArray) {
        if (level == AudioLevel.OFF || released) return
        synchronized(lock) {
            if (voices.size >= 8) voices.removeAt(0)
            voices += Voice(clip)
            if (mixer == null) mixer = Thread(::mix, "sfx-mixer").apply { isDaemon = true; start() }
            lock.notifyAll()
        }
    }

    private fun openTrack(): AudioTrack {
        val minimum = AudioTrack.getMinBufferSize(rate, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
        return AudioTrack.Builder()
            .setAudioAttributes(AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
            .setAudioFormat(AudioFormat.Builder().setSampleRate(rate)
                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT).build())
            .setTransferMode(AudioTrack.MODE_STREAM)
            .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
            .setBufferSizeInBytes(maxOf(minimum, framesPerBlock * 4))
            .build()
    }

    private fun mix() {
        val track = try { openTrack().also { it.play() } } catch (_: Throwable) {
            synchronized(lock) { voices.clear(); mixer = null }
            return
        }
        val block = ShortArray(framesPerBlock)
        val sum = IntArray(framesPerBlock)
        try {
            while (!released) {
                val gain = if (level == AudioLevel.FULL) 1.0 else .25 // Soft is a quarter of Full (.15 / .6).
                synchronized(lock) {
                    // Idle: sleep until a sound arrives (the starved track plays silence), and
                    // close the track after a few quiet seconds; the next sound reopens it.
                    if (voices.isEmpty() && !released) lock.wait(IDLE_MS)
                    if (voices.isEmpty()) { mixer = null; return }
                    sum.fill(0)
                    val it = voices.iterator()
                    while (it.hasNext()) {
                        val v = it.next()
                        val n = minOf(framesPerBlock, v.clip.size - v.at)
                        for (k in 0 until n) sum[k] += v.clip[v.at + k].toInt()
                        v.at += n
                        if (v.at >= v.clip.size) it.remove()
                    }
                }
                if (released) break
                for (k in 0 until framesPerBlock) block[k] = (sum[k] * gain).toInt().coerceIn(-32768, 32767).toShort()
                if (track.write(block, 0, framesPerBlock) < 0) break
            }
        } catch (_: Throwable) {
            /* Sound is optional. */
        } finally {
            synchronized(lock) { if (mixer === Thread.currentThread()) { voices.clear(); mixer = null } }
            try { track.stop(); track.release() } catch (_: Throwable) {}
        }
    }

    private companion object { const val IDLE_MS = 4000L }
}
