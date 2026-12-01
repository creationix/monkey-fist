// Bounded PCM streaming of the level's song (a port of flutter/lib/ui/music.dart and the
// AudioTrack bridge in the Flutter app's MainActivity.kt). One background thread per
// session renders a bar (MusicSynth.kt) and writes it to a streaming AudioTrack with a
// blocking write, so the track's buffer paces the synthesis: no files, no growing queue.
// Stopping bumps the session epoch and pauses and flushes the track, which unblocks the
// writer; it then releases the track and exits, so a stopped or paused player does no work.
package com.creationix.monkeyfist.app.audio

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.SystemClock

@Suppress("UNUSED_PARAMETER")
class MusicPlayer(context: Context) {
    private val lock = Object()
    private var level = AudioLevel.OFF // Music starts Off, as in the web game.
    private var song = 1
    private var playing = false
    private var foreground = true
    @Volatile private var forcedThinking = false
    @Volatile private var lastActivity = SystemClock.elapsedRealtime()
    @Volatile private var epoch = 0
    private var track: AudioTrack? = null // guarded by lock: the running session's track

    private val volume get() = if (level == AudioLevel.FULL) 1f else .55f // music.js Soft .55; Full is capped at 1.

    /** OFF stops the stream; Soft/Full change the volume of a running stream. */
    fun setLevel(level: AudioLevel): Unit = synchronized(lock) {
        this.level = level
        when {
            level == AudioLevel.OFF -> halt()
            track != null -> track?.setVolume(volume)
            else -> sync()
        }
    }

    /** Level 1 is the first song; the level number also seeds the melody variations. */
    fun startLevel(level: Int): Unit = synchronized(lock) {
        halt()
        song = level
        playing = true
        activity()
        sync()
    }

    /** A player action: the music returns from its thinking calm within two bars. */
    fun activity() { lastActivity = SystemClock.elapsedRealtime() }

    /**
     * The music eases into a quieter calm by itself after [THINKING_SECONDS] without
     * [activity]; `setThinking(true)` forces that calm and `setThinking(false)` is an activity.
     */
    fun setThinking(thinking: Boolean) {
        forcedThinking = thinking
        if (!thinking) activity()
    }

    /** Level list or results: stop playing until the next [startLevel]. */
    fun stop(): Unit = synchronized(lock) { playing = false; halt() }

    /** App backgrounded. */
    fun pause(): Unit = synchronized(lock) { foreground = false; halt() }

    /** App foregrounded: restarts the song only if a level was playing. */
    fun resume(): Unit = synchronized(lock) { foreground = true; sync() }

    fun release(): Unit = synchronized(lock) { playing = false; halt() }

    private fun sync() {
        if (!playing || !foreground || level == AudioLevel.OFF || track != null) return
        val id = ++epoch
        val t = try { openTrack().apply { setVolume(volume); play() } } catch (_: Throwable) { return }
        track = t
        Thread({ run(id, t, song) }, "music").apply { isDaemon = true; start() }
    }

    private fun halt() {
        epoch++
        val t = track ?: return
        track = null
        // Unblock a pending write; the writer thread releases the track.
        try { t.pause(); t.flush() } catch (_: Throwable) {}
    }

    private fun run(id: Int, t: AudioTrack, songLevel: Int) {
        try {
            val synth = MusicSynth(songLevel)
            while (id == epoch) {
                val thinking = forcedThinking ||
                    SystemClock.elapsedRealtime() - lastActivity >= THINKING_SECONDS * 1000L
                val pcm = synth.renderBar(thinking)
                var offset = 0
                while (id == epoch && offset < pcm.size) {
                    val written = t.write(pcm, offset, pcm.size - offset, AudioTrack.WRITE_BLOCKING)
                    if (written <= 0) break
                    offset += written
                }
                if (offset < pcm.size) break
            }
        } catch (_: Throwable) {
            // A missing or unavailable audio device must not interrupt a puzzle.
        } finally {
            synchronized(lock) {
                if (track === t) track = null
                try { t.pause(); t.flush() } catch (_: Throwable) {}
            }
            try { t.release() } catch (_: Throwable) {}
        }
    }

    private fun openTrack(): AudioTrack {
        val minimum = AudioTrack.getMinBufferSize(MUSIC_RATE, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
        return AudioTrack.Builder()
            .setAudioAttributes(AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
            .setAudioFormat(AudioFormat.Builder().setSampleRate(MUSIC_RATE)
                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT).build())
            .setTransferMode(AudioTrack.MODE_STREAM)
            .setBufferSizeInBytes(maxOf(minimum * 4, MUSIC_RATE))
            .build()
    }
}
