// The Kotlin core must regenerate every Journey level and the Custom sample exactly
// as the JavaScript reference: same grid, size, layoutKey, par and rope count (and
// plan/exact for the Custom sample). The expected values are read straight from the
// reference data the Flutter port used: web/scripts/grid-journey-measurements.json
// and moonbit/tests/custom-expected.json.
package com.creationix.monkeyfist.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class ParityTest {
    private val repo = File(System.getProperty("monkeyfist.repo") ?: "../..")

    @Suppress("UNCHECKED_CAST")
    private fun fixture(path: String): List<Map<String, Any?>> =
        Json(File(repo, path).readText()).parse() as List<Map<String, Any?>>

    @Test
    fun allJourneyLevelsMatchTheJsReference() {
        val expected = fixture("web/scripts/grid-journey-measurements.json")
        assertEquals(120, expected.size)
        val bad = ArrayList<String>()
        val times = LongArray(120)
        var same = 0
        for (i in 0 until 120) {
            val t0 = System.nanoTime()
            val l = generate(journeyOpts, i)
            times[i] = (System.nanoTime() - t0) / 1_000_000
            val m = expected[i]
            if (l == null) {
                bad.add("${i + 1}: null")
                continue
            }
            val got = mapOf(
                "grid" to (if (l.board.hex) "hex" else "square"),
                "W" to l.board.w.toLong(), "H" to l.board.h.toLong(),
                "layoutKey" to l.layoutKey, "par" to l.par.toLong(), "ropeCount" to l.board.ropes.size.toLong(),
            )
            val diff = got.keys.firstOrNull { got[it] != m[it] }
            if (diff != null) bad.add("${i + 1}: $diff ${got[diff]} != ${m[diff]}") else same++
        }
        val sorted = times.sorted()
        println(
            "Journey: $same/120 identical; generation mean %.1f ms, median %d ms, max %d ms, total %.1f s"
                .format(times.average(), sorted[60], sorted.last(), times.sum() / 1000.0),
        )
        assertTrue(bad.joinToString("\n"), bad.isEmpty())
    }

    @Test
    fun customSampleMatches() {
        val cases = fixture("moonbit/tests/custom-expected.json")
        var same = 0
        for (m in cases) {
            val code = m["code"] as String
            val index = (m["index"] as Long).toInt()
            val t0 = System.nanoTime()
            val l = generateCode(code, index)
            println("$code #$index: ${(System.nanoTime() - t0) / 1_000_000} ms")
            assertNotNull(code, l)
            l!!
            val got = mapOf(
                "layoutKey" to l.layoutKey, "par" to l.par.toLong(), "exact" to l.exact,
                "ropes" to l.board.ropes.size.toLong(), "plan" to l.board.plan.map { it.toLong() },
            )
            val want = mapOf(
                "layoutKey" to m["layoutKey"], "par" to m["par"], "exact" to m["exact"],
                "ropes" to m["ropes"], "plan" to m["plan"],
            )
            assertEquals("$code #$index", want, got)
            same++
        }
        println("Custom sample: $same/${cases.size} identical")
    }

    @Test
    fun invalidSetCodesAreRefused() {
        for (code in listOf(
            "", "J2-MONKEYFIST", "U3-X-1-100-10-14-120-N-SEED",
            "U3-S-1-100-6-6-10-M-SEED", "U3-S-50-10-10-14-10-N-SEED",
        )) assertNull(code, parseCode(code))
        assertNotNull(parseCode("u3-m-1-100-10-14-120-ms-monkeyfist"))
        val o = customSet(seed = "monkey fist!", grid = "H", count = 5, mirrors = true)
        assertEquals(o, parseCode(setCode(o)))
        assertEquals("U3-H-1-100-10-14-5-M-MONKEYFIST", setCode(o))
    }

    @Test
    fun randomMatchesJs() {
        // Values from web/random.js under Node: hashString and the first draws of mulberry32.
        assertEquals("2z53b2", base36(hashString("MONKEYFIST")))
        assertEquals(2737516719L, hashString("grid/3/1E36ZS5").toLong() and 0xFFFFFFFFL)
        val r = rngOf("grid/3/1E36ZS5")
        assertEquals(0.254515414359048, r.next(), 0.0)
        assertEquals(0.8429008759558201, r.next(), 0.0)
        assertEquals(0.3264201944693923, r.next(), 0.0)
        // Number(x.toFixed(n)) rounds the exact binary value, as V8 does.
        assertEquals(1.0001, toFixed(1.00005, 4), 0.0)
        assertEquals(0.5, toFixed(0.49995, 4), 0.0)
        assertEquals(1.0, toFixed(1.005, 2), 0.0)
        assertEquals(3, jsRound(2.5))
        assertEquals(-2, jsRound(-2.5))
    }

    @Test
    fun journeyUnlocks() {
        assertEquals(10, journeyAvailable(1))
        assertEquals(1, journeyUnlock(1, 8))
        assertEquals(2, journeyUnlock(1, 9))
        assertEquals(12, journeyUnlock(12, 119))
        assertEquals(5, journeyUnlock(5, 9))
    }
}
