package com.creationix.monkeyfist.app.audio

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.roundToInt

class AudioSynthTest {
    private fun peak(pcm: ShortArray) = pcm.maxOf { abs(it.toInt()) }

    @Test fun everyEffectRendersAnAudibleClip() {
        for (kind in Sfx.entries) for (arg in listOf(0, 1, 2, 3, 10, 30)) {
            val pcm = renderSfx(kind, arg, 22050)
            val seconds = pcm.size / 22050.0
            assertTrue("$kind $arg length $seconds", seconds in .05..2.0)
            assertTrue("$kind $arg is silent", peak(pcm) > 300)
        }
        // Clip lengths follow the longest voice (Win with 3 stars ends with .61 + .99 s tones).
        assertEquals(1.63, renderSfx(Sfx.WIN, 3, 22050).size / 22050.0, .01)
        assertEquals(.19, renderSfx(Sfx.UNDO, 0, 48000).size / 48000.0, .01)
    }

    @Test fun clipKeysCoverTheVariants() {
        assertEquals(1, sfxArg(Sfx.POP, 0))
        assertEquals(1, sfxArg(Sfx.POP, 61))
        assertEquals(2, sfxArg(Sfx.REFLECT, -5))
        assertEquals(0, sfxArg(Sfx.SLIDE, 9))
    }

    @Test fun everySongRendersBarsOfTheRightLength() {
        assertEquals(6, SONGS.size)
        for (level in 1..6) {
            val synth = MusicSynth(level)
            assertEquals(SONGS[level - 1], synth.song)
            var total = 0
            for (bar in 0 until 4) {
                val pcm = synth.renderBar(thinking = bar >= 2)
                total += pcm.size
                assertTrue("${synth.song.title} bar $bar is silent", peak(pcm) > 500)
            }
            assertEquals((4 * 240.0 / synth.song.bpm * MUSIC_RATE).roundToInt(), total)
            assertEquals(.5, synth.calm, 1e-9)
        }
        assertEquals(SONGS[0], MusicSynth(7).song)
    }

    @Test fun melodyVariesOnlyAfterTheFirstTheme() {
        val song = SONGS[0]
        for (bar in 0 until 16) for (slot in 0 until 8) {
            assertEquals(song.bars[bar][slot], musicMelody(song, 1, bar, slot, 0))
        }
        val varied = (0 until 16).sumOf { bar -> (0 until 8).count { musicMelody(song, 1, bar, it, 1) != song.bars[bar][it] } }
        assertTrue(varied in 5..100)
    }

    @Test fun melodyVariationsMatchMusicJs() {
        // The same checksum computed with node over web/music.js melodyNote (levels 7-12, passes 0-7).
        val notes = (0 until 6).flatMap { s ->
            (0 until 8).flatMap { p -> (0 until 16).flatMap { b -> (0 until 8).map { k -> musicMelody(SONGS[s], s + 7, b, k, p)?.toString() ?: "x" } } }
        }
        val checksum: Int = notes.joinToString(",").fold(0) { h, c -> h * 31 + c.code }
        assertEquals(6144, notes.size)
        assertEquals(-691613592, checksum)
    }
}
