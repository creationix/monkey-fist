// sounds.js effects as offline synthesis (a port of flutter/lib/game/sounds.dart): each
// effect is a list of voices (sine or triangle tones with exponential pitch and gain
// ramps, and band-passed noise bursts) mixed into a 16-bit mono clip. Pure Kotlin, so
// it renders at any sample rate (the player uses the device's native rate) and is
// unit-testable on the JVM.
package com.creationix.monkeyfist.app.audio

import java.util.Random
import kotlin.math.*

/** `arg` is the pitch index for REFLECT, the streak for POP and the star count (0-3) for WIN. */
enum class Sfx(val gapMs: Long) {
    // Minimum milliseconds between two plays of the same effect (sounds.js GAPS).
    ACTIVATE(25), SLIDE(45), REFLECT(40), SPRING(80), POP(45), BUMP(110),
    THUD(60), BLOCKED(90), UNDO(80), HINT(250), WIN(150),
}

enum class AudioLevel { OFF, SOFT, FULL }

private const val BASS = 65.41
private val MELODY = doubleArrayOf(523.25, 587.33, 659.25, 783.99)

/** Effects whose `arg` changes the sound map to one of a few clips; everything else ignores it. */
fun sfxArg(kind: Sfx, arg: Int): Int = when (kind) {
    Sfx.POP -> Math.floorMod(max(1, arg) - 1, 60) + 1 // The pop pattern repeats every 60.
    Sfx.REFLECT -> abs(arg) % 3
    Sfx.WIN -> arg.coerceIn(0, 3)
    else -> 0
}

/** Render one effect; `gain` is the bus level (sounds.js Full is .6, Soft .15). */
fun renderSfx(kind: Sfx, arg: Int, rate: Int, gain: Double = .6, seed: Long = 7): ShortArray {
    val voices = SfxVoices(rate, Random(seed + arg)).apply { build(kind, arg) }.voices
    val out = DoubleArray(ceil(voices.maxOf { it.end } * rate).toInt() + 1)
    for (v in voices) v.mix(out)
    return ShortArray(out.size) { pcm(out[it] * gain) }
}

/** A soft limiter in place of the Web Audio compressor, then 16-bit. */
internal fun pcm(x: Double): Short {
    val y = if (abs(x) < .7) x else sign(x) * (.7 + .3 * (1 - exp(-(abs(x) - .7) / .3)))
    return (y * 32767).roundToInt().coerceIn(-32768, 32767).toShort()
}

internal fun triangle(phase: Double) = if (phase < .5) 4 * phase - 1 else 3 - 4 * phase

private class SfxVoices(val rate: Int, val rng: Random) {
    interface Voice { val end: Double; fun mix(out: DoubleArray) }
    val voices = mutableListOf<Voice>()

    fun tone(f: Double, dur: Double, tri: Boolean, vol: Double, delay: Double = .0, to: Double? = null, attack: Double = .008) {
        voices += object : Voice {
            override val end = delay + dur + .03
            override fun mix(out: DoubleArray) {
                val start = (delay * rate).roundToInt()
                val n = ((dur + .03) * rate).roundToInt()
                var phase = .0
                var k = 0
                while (k < n && start + k < out.size) {
                    val t = k.toDouble() / rate
                    val freq = if (to == null) f else f * (to / f).pow(min(1.0, t / dur))
                    phase += freq / rate
                    phase -= floor(phase)
                    // exponentialRamp .0001 -> vol over `attack`, then -> .0001 at `dur`.
                    val g = when {
                        t < attack -> .0001 * (vol / .0001).pow(t / attack)
                        t < dur -> vol * (.0001 / vol).pow((t - attack) / (dur - attack))
                        else -> .0001
                    }
                    out[start + k] += (if (tri) triangle(phase) else sin(2 * PI * phase)) * g
                    k++
                }
            }
        }
    }

    fun noise(dur: Double, vol: Double, from: Double, to: Double, delay: Double = .0) {
        voices += object : Voice {
            override val end = delay + dur
            override fun mix(out: DoubleArray) {
                val start = (delay * rate).roundToInt()
                val n = floor(dur * rate).toInt()
                // A band-pass biquad (Q 1.2) whose centre sweeps exponentially from -> to.
                var x1 = .0; var x2 = .0; var y1 = .0; var y2 = .0
                var k = 0
                while (k < n && start + k < out.size) {
                    val x = (rng.nextDouble() * 2 - 1) * sin(PI * k / n)
                    val w0 = 2 * PI * from * (to / from).pow(k.toDouble() / n) / rate
                    val alpha = sin(w0) / (2 * 1.2)
                    val a0 = 1 + alpha
                    val y = alpha / a0 * x - alpha / a0 * x2 + 2 * cos(w0) / a0 * y1 - (1 - alpha) / a0 * y2
                    x2 = x1; x1 = x; y2 = y1; y1 = y
                    out[start + k] += y * vol
                    k++
                }
            }
        }
    }

    fun pluck(f: Double, vol: Double, delay: Double, dur: Double) {
        tone(f, dur, false, vol, delay)
        tone(f * 4, .09, false, vol * .35, delay)
        tone(f * 2, dur * .5, true, vol * .25, delay)
    }

    fun build(kind: Sfx, arg: Int) {
        when (kind) {
            Sfx.ACTIVATE -> {
                tone(240.0, .055, false, .04, to = 180.0, attack = .003)
                tone(360.0, .03, false, .012, delay = .004, to = 270.0, attack = .003)
            }
            Sfx.SLIDE -> { noise(.3, .12, 450.0, 1700.0); tone(260.0, .2, false, .04, to = 520.0) }
            Sfx.REFLECT -> {
                val f = BASS * doubleArrayOf(4.0, 5.0, 6.0)[abs(arg) % 3]
                tone(f, .22, false, .23, to = f * .96)
                tone(f * 2, .07, false, .035)
                tone(f * 1.5, .14, true, .07, delay = .035)
                noise(.045, .06, 750.0, 260.0)
            }
            Sfx.SPRING -> {
                tone(170.0, .38, false, .28, to = 108.0)
                tone(340.0, .13, true, .055, to = 150.0)
                noise(.045, .06, 500.0, 120.0)
            }
            Sfx.POP -> {
                val streak = max(1, arg)
                val step = (streak - 1) % 10
                val index = if (step < 6) step else 10 - step
                val lift = if ((streak - 1) / 10 % 2 == 1) .5 else 1.0
                pluck(MELODY[index % 4] * lift, .3 + rng.nextDouble() * .06, .0, .45)
                if (streak % 3 == 0) pluck(MELODY[(index + 2) % 4] * lift, .16, .09, .4)
                if (streak % 10 == 0) for (i in 0 until 4) pluck(MELODY[i] * 2, .12, .05 + i * .06, .5)
            }
            Sfx.BUMP -> {
                tone(140.0, .28, false, .6, to = 55.0)
                noise(.16, .35, 300.0, 90.0)
                tone(110.0, .2, true, .2, delay = .01, to = 70.0)
            }
            Sfx.THUD -> { tone(170.0, .14, false, .3, to = 90.0); noise(.07, .14, 420.0, 160.0) }
            Sfx.BLOCKED -> {
                tone(392.0, .07, false, .1, to = 370.0)
                tone(311.0, .11, false, .09, delay = .08, to = 294.0)
            }
            Sfx.UNDO -> tone(620.0, .16, false, .2, to = 330.0)
            Sfx.HINT -> { pluck(880.0, .35, .0, .25); pluck(1318.5, .35, .09, .4) }
            Sfx.WIN -> win(arg)
        }
    }

    fun win(stars: Int) {
        if (stars <= 0) {
            tone(BASS * 1.08, 1.1, false, .18, to = BASS, attack = .045)
            tone(BASS * 1.5, 1.35, false, .055, delay = .06, attack = .07)
            tone(BASS * 2, .8, false, .025, delay = .02, attack = .035)
            tone(BASS * 4, 1.15, false, .055, delay = .035, attack = .05)
            tone(BASS * 6, .95, false, .025, delay = .07, attack = .08)
            return
        }
        val s = min(stars, 3)
        val phrase = listOf(
            listOf(.0 to 1.5, .2 to 2.0),
            listOf(.0 to 1.0, .12 to 1.125, .24 to 1.25, .42 to 1.5, .74 to 2.0),
            listOf(.0 to 1.0, .09 to 1.25, .18 to 1.5, .32 to 2.0, .46 to 1.5, .61 to 2.0),
        )[s - 1]
        val root = BASS * 4
        val end = phrase.last().first
        tone(BASS, if (s == 1) .45 else 1.05, false, .16, attack = .025)
        tone(BASS * 2, if (s == 1) .38 else .8, false, .055, delay = .015, attack = .02)
        phrase.forEachIndexed { index, (delay, ratio) ->
            val last = index == phrase.size - 1
            val pitch = root * ratio
            val length = when (s) { 1 -> if (last) .28 else .18; 2 -> if (last) .65 else .22; else -> if (last) .99 else .32 }
            tone(pitch, length, true, .16, delay = delay, attack = .012)
            val upper = if (s == 1) (if (last) .22 else .07) else if (last) (if (s == 2) .48 else .6) else .16
            tone(pitch * 2, upper, false, .025, delay = delay, attack = .018)
        }
        when (s) {
            1 -> tone(root, .26, false, .045, delay = end, attack = .03)
            2 -> {
                tone(root * 1.25, .7, false, .055, delay = end, attack = .025)
                tone(root * 1.5, .7, false, .045, delay = end, attack = .025)
            }
            else -> {
                tone(BASS * 3, .95, false, .045, delay = end, attack = .03)
                tone(root, .95, false, .045, delay = end, attack = .025)
                tone(root * 2.5, .95, true, .065, delay = end, attack = .025)
                tone(root * 3, .95, false, .05, delay = end, attack = .03)
            }
        }
    }
}
