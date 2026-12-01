// Streaming, offline PCM synthesis of music.js's six songs and arrangements (a port of
// flutter/lib/game/music.dart). Pure Kotlin: one call renders one bar; voice tails, the
// echo delay and the filters carry across bar boundaries.
package com.creationix.monkeyfist.app.audio

import kotlin.math.*

const val MUSIC_RATE = 22050
/** Seconds without player activity before the music eases into its quieter "thinking" calm. */
const val THINKING_SECONDS = 20
val ARRANGEMENTS = listOf("theme", "variation", "drift", "return")

private fun hz(note: Int) = 440.0 * 2.0.pow((note - 69) / 12.0)

private fun hash(vararg values: Int): Double {
    var h = 2166136261L
    for (v in values) {
        h = ((h xor v.toLong()) * 16777619L) and 0xffffffffL
        h = h xor (h ushr 13)
    }
    return h / 4294967296.0
}

private fun nearest(note: Int, tones: Set<Int>, direction: Int): Int {
    for (k in 1 until 12) if ((note + k * direction + 120) % 12 in tones) return note + k * direction
    return note
}

/** The seeded melody variation: the written note, a neighbouring chord tone, an octave, or a rest. */
fun musicMelody(song: Song, level: Int, bar: Int, slot: Int, pass: Int): Int? {
    val arrangement = ARRANGEMENTS[pass % 4]
    val written = song.bars[bar][slot]
    if (arrangement == "drift" && bar % 2 == 1) return null
    val stray = if (arrangement == "theme" && pass < 4) .0
    else mapOf("theme" to .12, "variation" to .35, "drift" to .2, "return" to .25)[arrangement]!!
    if (stray == .0) return written
    fun roll(k: Int) = hash(level, pass, bar, slot, k)
    val tones = song.chords[bar % 4].map { it % 12 }.toSet()
    if (written == null) {
        val previous = if (slot > 0) song.bars[bar][slot - 1] else null
        return if (previous != null && roll(0) < .4 * stray) nearest(previous, tones, if (roll(1) < .5) 1 else -1) else null
    }
    if (slot > 0 && roll(2) < .5 * stray) return null
    if (roll(3) < .5 * stray) return nearest(written, tones, if (roll(4) < .5) 1 else -1)
    val octave = written + if (written > 84) -12 else 12
    return if (roll(5) < .2 * stray && octave in 64..96) octave else written
}

private class Biquad(frequency: Double, q: Double, band: Boolean = false) {
    private val b0: Double; private val b1: Double; private val b2: Double
    private val a1: Double; private val a2: Double
    private var x1 = .0; private var x2 = .0; private var y1 = .0; private var y2 = .0
    init {
        val w = 2 * PI * frequency / MUSIC_RATE
        val c = cos(w); val alpha = sin(w) / (2 * q); val a = 1 + alpha
        if (band) { b0 = alpha / a; b1 = .0; b2 = -alpha / a } // band-pass
        else { b0 = (1 - c) / (2 * a); b1 = (1 - c) / a; b2 = b0 } // low-pass
        a1 = -2 * c / a; a2 = (1 - alpha) / a
    }
    fun tick(x: Double): Double {
        val y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1; x1 = x; y2 = y1; y1 = y
        return y
    }
}

/** Level 1 is the first song; the level number also seeds the melody variations. */
class MusicSynth(val level: Int) {
    val song = SONGS[Math.floorMod(level - 1, SONGS.size)]
    var bar = 0; private set
    var calm = .0; private set
    val barSeconds get() = 240.0 / song.bpm
    private var tail = DoubleArray(0)
    private var sendTail = DoubleArray(0)
    private val delay = DoubleArray((45.0 / song.bpm * MUSIC_RATE).roundToInt())
    private var delayAt = 0
    private val warmth = Biquad(2000.0, .5)
    private val echoFilter = Biquad(1100.0, .707)
    private var mix = DoubleArray(0)
    private var send = DoubleArray(0)
    private val noise = run {
        var seed = 7391L
        DoubleArray(MUSIC_RATE) {
            seed = (seed xor (seed shl 13)) and 0xffffffffL
            seed = seed xor (seed ushr 17)
            seed = (seed xor (seed shl 5)) and 0xffffffffL
            seed / 2147483648.0 - 1
        }
    }

    private fun envelope(time: Double, duration: Double, attack: Double, volume: Double): Double {
        val a = min(attack, duration / 4)
        val v = max(.0002, volume)
        return if (time < a) .0001 * (v / .0001).pow(time / a) else v * (.0001 / v).pow((time - a) / (duration - a))
    }

    private fun tone(
        f: Double, duration: Double, volume: Double, time: Double, triangle: Boolean = false,
        to: Double? = null, glide: Double = .12, attack: Double = .004, echo: Boolean = false,
    ) {
        val start = (time * MUSIC_RATE).roundToInt()
        val count = ceil(duration * MUSIC_RATE).toInt()
        var phase = .0
        var k = 0
        while (k < count && start + k < mix.size) {
            val t = k.toDouble() / MUSIC_RATE
            val frequency = if (to == null) f else f * (to / f).pow(min(1.0, t / min(duration, glide)))
            val wave = if (triangle) triangle(phase) else sin(phase * 2 * PI)
            val value = wave * envelope(t, duration, attack, volume)
            mix[start + k] += value
            if (echo) send[start + k] += value
            phase = (phase + frequency / MUSIC_RATE) % 1
            k++
        }
    }

    private fun noiseVoice(duration: Double, volume: Double, f: Double, time: Double, step: Int, echo: Boolean = false) {
        val filter = Biquad(f, .7, band = true)
        val start = (time * MUSIC_RATE).roundToInt()
        val offset = ((step * .071) % .9 * MUSIC_RATE).roundToInt()
        var k = 0
        while (k < duration * MUSIC_RATE && start + k < mix.size) {
            val value = filter.tick(noise[(offset + k) % noise.size]) * envelope(k.toDouble() / MUSIC_RATE, duration, .003, volume)
            mix[start + k] += value
            if (echo) send[start + k] += value
            k++
        }
    }

    private fun drum(kind: String, velocity: Double, time: Double, step: Int) {
        when (kind) {
            "low" -> {
                tone(105.0, .36, .135 * velocity, time, to = 52.0, glide = .09)
                tone(178.0, .06, .014 * velocity, time)
                noiseVoice(.025, .008 * velocity, 1000.0, time, step)
            }
            "hand" -> {
                val pitch = if (step % 3 != 0) 174.0 else 142.0
                tone(pitch * 1.35, .2, .06 * velocity, time, to = pitch, glide = .025)
                tone(pitch * 2, .055, .008 * velocity, time)
                noiseVoice(.035, .012 * velocity, 1800.0, time, step)
            }
            "wood" -> {
                tone(520.0, .055, .018 * velocity, time, attack = .008)
                tone(760.0, .03, .006 * velocity, time + .002)
            }
            else -> noiseVoice(.06, .02 * velocity, 2800.0, time, step)
        }
    }

    private fun lead(note: Int, time: Double, duration: Double, velocity: Double, step: Int, answering: Boolean = false) {
        val f = hz(note); val volume = .028 * velocity
        val voice = if (answering) "marimba" else song.voice
        if (voice == "bell" || voice == "glass") {
            // Breathy flute voices.
            val length = duration * (if (voice == "glass") 1.6 else 1.3)
            tone(f, length, volume * .8, time, attack = .035, echo = true)
            tone(f * 2, length * .75, volume * .06, time, attack = .025, echo = true)
            noiseVoice(length * .7, volume * .05, min(1800.0, f * 2), time, step, echo = true)
        } else {
            val length = duration * (if (voice == "warm") 1.5 else .8)
            tone(f, length, volume, time, attack = .012, echo = true)
            tone(f * 2, length * .3, volume * .07, time, attack = .008, echo = true)
            if (voice == "pulse") tone(f * 2, length * .6, volume * .06, time, echo = true)
            if (voice == "warm") tone(f * 3, length * .5, volume * .035, time, echo = true)
        }
    }

    /** Render the next bar as 16-bit mono PCM at [MUSIC_RATE]; `thinking` eases into the calm. */
    fun renderBar(thinking: Boolean = false): ShortArray {
        val count = ((bar + 1) * barSeconds * MUSIC_RATE).roundToInt() - (bar * barSeconds * MUSIC_RATE).roundToInt()
        mix = DoubleArray(count + MUSIC_RATE * 4).also { tail.copyInto(it) }
        send = DoubleArray(mix.size).also { sendTail.copyInto(it) }
        val sixteenth = 15.0 / song.bpm
        val barNo = bar % 16; val pass = bar / 16; val section = barNo / 4
        val drift = pass % 4 == 2
        val chord = song.chords[barNo % 4]
        // Ease back over four bars while the player thinks; return within two after a tap.
        calm = if (thinking) min(1.0, calm + .25) else max(.0, calm - .5)
        val energy = doubleArrayOf(.8, 1.0, .62, 1.05)[section] * (if (drift) .8 else 1.0)
        val beat = energy * (1 - .6 * calm)
        val sparse = section == 2 || drift
        var time = .0
        for (i in 0 until 16) {
            val step = bar * 16 + i
            val human = .94 + ((step * 37 + song.bpm) % 13) / 100.0
            for (kind in listOf("low", "hand", "wood", "shaker")) {
                val accent = song.groove[kind]!![i] ?: continue
                if (kind == "shaker" && accent <= 3) continue
                if (sparse && ((kind == "low" && i != 0 && i != 8) || (kind == "shaker" && i % 4 != 0) || kind == "wood")) continue
                if ((drift || calm >= .75) && (kind == "hand" || kind == "wood")) continue
                if (section == 0 && kind == "wood" && barNo % 2 == 0) continue
                val a = if (pass % 2 == 1 && kind == "hand" && i == 7) accent * .6 else accent.toDouble()
                val nudge = when (kind) { "hand" -> .007; "wood" -> .003; else -> .0 }
                drum(kind, a / 9 * beat * human, time + nudge, step)
            }
            // A short hand-drum answer at the end of each four-bar phrase.
            if (barNo % 4 == 3 && i >= 12 && (i + pass) % 3 != 0 && calm < .5 && (!drift || barNo == 15)) {
                drum("hand", (.42 + (i - 12) * .12) * energy, time + .012, step)
                if (section == 3 && i == 15) drum("wood", .65, time + sixteenth * .5, step)
            }
            val bass = song.groove["bass"]!![i]
            if (bass != null && (!sparse || i == 0 || i == 8)) {
                val note = if (i >= 14 && barNo % 2 == 1) song.chords[(barNo + 1) % 4][0] - 12 else chord[bass] - 12
                tone(hz(note), sixteenth * (if (i == 0) 3.5 else 2.2), .1 * energy, time, triangle = true, attack = .016)
                tone(hz(note), sixteenth * 3, .065 * energy, time + .002, attack = .016)
            }
            if (i % 2 == 0) {
                val note = musicMelody(song, level, barNo, i / 2, pass)
                val melodicTime = time + if (barNo % 2 == 1) .006 else .0
                if (note != null) {
                    val velocity = human * (if (section == 2 || drift) .8 else 1.0) * (1 - .25 * calm)
                    lead(note + song.register, melodicTime, sixteenth * 2, velocity, step)
                } else if (section != 0 && barNo % 2 == 1 && i in intArrayOf(6, 10, 14)) {
                    lead(chord[(i / 2 + pass) % 3], melodicTime + sixteenth * .2, sixteenth * 1.5, .4, step, answering = true)
                }
            }
            // Soft chord pads in the fuller sections and under every bar of a drift pass.
            if (i == 0 && (section == 1 || section == 3 || drift)) {
                for (n in chord.take(3)) {
                    tone(hz(n), sixteenth * (if (drift) 15 else 12), if (drift) .007 else .005, time, attack = if (drift) .3 else .12)
                }
            }
            // Swing moves only the intervening sixteenth; every beat and bar stays aligned.
            time += sixteenth * (if (i % 2 == 1) 1 - song.swing else 1 + song.swing)
        }
        val out = ShortArray(count)
        for (k in 0 until count) {
            val echo = echoFilter.tick(delay[delayAt])
            delay[delayAt] = send[k] + echo * .12
            delayAt = (delayAt + 1) % delay.size
            val fade = min(1.0, (bar * barSeconds + k.toDouble() / MUSIC_RATE) / .18)
            out[k] = pcm(warmth.tick((mix[k] + echo * .08) * fade))
        }
        tail = mix.copyOfRange(count, mix.size)
        sendTail = send.copyOfRange(count, send.size)
        mix = DoubleArray(0); send = DoubleArray(0)
        bar++
        return out
    }
}
