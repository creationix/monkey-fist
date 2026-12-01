// Plays generated Journey levels through the game layer (game_state_test.dart and
// motion_polish_test.dart): following the par plan earns three stars, auto-solve
// earns zero, undo restores the board and costs a tap, a hint costs two, picks
// find each head, springs fold and spin, unreachable features fade, Fit eases.
package com.creationix.monkeyfist.app.game

import com.creationix.monkeyfist.app.audio.Sfx
import com.creationix.monkeyfist.core.Board
import com.creationix.monkeyfist.core.Level
import com.creationix.monkeyfist.core.Mirror
import com.creationix.monkeyfist.core.Pt
import com.creationix.monkeyfist.core.generate
import com.creationix.monkeyfist.core.journeyOpts
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2

class GameStateTest {
    private fun start(index: Int, heard: MutableList<Sfx> = ArrayList()): GameState {
        val l = generate(journeyOpts, index)!!
        val g = GameState(l) { k, _ -> heard.add(k) }
        g.resize(400.0, 800.0)
        return g
    }

    private fun settle(g: GameState, frames: Int = 4000) {
        var k = 0
        while (k < frames && (g.moves.isNotEmpty() || (g.auto && !g.ended) || (!g.ended && g.ropesLeft == 0))) {
            g.update(1.0 / 60)
            k++
        }
    }

    private fun near(expected: Double, actual: Double, tolerance: Double, message: String = "") =
        assertTrue("$message expected $expected got $actual", abs(expected - actual) <= tolerance)

    // Square, Hex, mirrors, spinners, both.
    @Test
    fun parPlanEarnsThreeStars() {
        val levels = intArrayOf(0, 1, 10, 11, 25, 40, 59, 88, 104, 119)
        var withSprings = 0
        var withMirrors = 0
        for (i in levels) {
            val heard = ArrayList<Sfx>()
            val g = start(i, heard)
            var stars = -1
            g.onFinish = { stars = it }
            val plan = g.board.plan.toList()
            for (k in 0 until g.par) {
                g.tap(plan[k])
                settle(g)
                assertFalse("level ${i + 1} step $k", g.lost)
            }
            settle(g)
            assertTrue("level ${i + 1} ended", g.ended)
            assertEquals("level ${i + 1} taps", g.par, g.taps)
            assertEquals("level ${i + 1} stars", 3, stars)
            assertEquals(3, g.stars)
            assertTrue(Sfx.WIN in heard)
            assertTrue(Sfx.POP in heard)
            assertTrue(Sfx.ACTIVATE in heard)
            assertTrue(Sfx.SLIDE in heard)
            if (g.board.springs.isNotEmpty()) {
                withSprings++
                assertTrue("level ${i + 1} spring sound", Sfx.SPRING in heard)
            }
            if (g.board.mirrors.isNotEmpty()) withMirrors++
            assertFalse(g.busy)
        }
        assertTrue(withSprings > 0)
        assertTrue(withMirrors > 0)
    }

    @Test
    fun autoSolveGivesZeroStars() {
        val g = start(60)
        var stars = -1
        g.onFinish = { stars = it }
        g.autoSolve()
        assertTrue(g.usedAuto)
        assertFalse(g.canAutoSolve)
        var sawOutro = false
        var k = 0
        while (k < 20000 && !g.ended) {
            g.update(1.0 / 60)
            if (g.gridOpacity in 0.01..0.99) sawOutro = true
            k++
        }
        assertTrue(g.ended)
        assertEquals(0, stars)
        assertTrue("the grid fades before the result", sawOutro)
    }

    @Test
    fun undoAndHintAreCharged() {
        val heard = ArrayList<Sfx>()
        val g = start(20, heard)
        val before = g.paths
        g.tap(g.board.plan[0])
        settle(g)
        assertEquals(1, g.taps)
        assertTrue(g.canUndo)
        g.undo()
        assertEquals(2, g.taps)
        assertEquals(2, g.undos)
        assertEquals(before, g.paths)
        assertTrue(Sfx.UNDO in heard)
        g.showHint()
        assertEquals(4, g.taps)
        assertEquals(g.plan[0], g.hint)
        assertTrue(Sfx.HINT in heard)
        // Repeating the hint while it shows is free.
        g.showHint()
        assertEquals(4, g.taps)
        // Undo runs out after three.
        repeat(3) {
            g.tap(g.plan[0])
            settle(g)
            g.undo()
        }
        assertEquals(0, g.undos)
        g.tap(g.plan[0])
        assertFalse(g.canUndo)
    }

    @Test
    fun pickFindsEachHead() {
        for (index in intArrayOf(11, 0, 104)) {
            val g = start(index)
            for (i in g.paths.indices) {
                val head = g.screen(g.paths[i]!!.last())
                assertEquals("level ${index + 1} rope $i", i, g.pick(head.x, head.y))
            }
        }
    }

    @Test
    fun pickHonoursTheTouchRadius() {
        // A large board at phone size has small cells; touch still reaches 22 dp.
        val g = start(119)
        assertTrue("cells are smaller than the touch radius", g.scale * .43 < 22)
        val head = g.screen(g.paths[0]!!.last())
        val d = g.drawing(0)!!
        // Step off the head sideways (perpendicular to the arrow) by 20 dp.
        val x = head.x - d.head.y * 20
        val y = head.y + d.head.x * 20
        assertNotEquals(-1, g.pick(x, y))
        assertEquals(-1, g.pick(-500.0, -500.0))
    }

    @Test
    fun blockedTapBumps() {
        val heard = ArrayList<Sfx>()
        val g = start(40, heard)
        val blocked = g.frozenCandidates()
        if (blocked >= 0) {
            g.tap(blocked)
            assertEquals(blocked, g.bump)
            assertTrue(Sfx.BLOCKED in heard)
            assertEquals(1, g.taps)
        }
    }

    private fun GameState.frozenCandidates(): Int {
        for (i in paths.indices) if (paths[i] != null && geo.tap(paths, i) == null) return i
        return -1
    }

    // ---- motion polish

    private fun board(ropes: List<List<Pt>>, mirrors: List<Mirror> = emptyList(), springs: List<Pt> = emptyList()): GameState {
        val b = Board(false, 8, 8, ropes, mirrors, springs, emptyList())
        return GameState(Level(b, 4, true, 0.0, 0.0, 0.0, "")).also { it.resize(600.0, 600.0, top = 92.0, bottom = 94.0) }
    }

    private fun angle(v: Vec) = atan2(v.y, v.x)

    @Test
    fun springBounceFoldsWhileArrowTurnsAndSpinnerSpins() {
        val spring = Pt(5, 3)
        val heard = ArrayList<Sfx>()
        val g = board(
            listOf(
                listOf(Pt(2, 5), Pt(1, 5), Pt(1, 4), Pt(2, 4), Pt(2, 3), Pt(3, 3)),
                listOf(Pt(0, 4), Pt(0, 5)),
                listOf(Pt(6, 2), Pt(6, 1)),
            ),
            springs = listOf(spring),
        )
        val g2 = GameState(g.level) { k, _ -> heard.add(k) }.also { it.resize(600.0, 600.0, top = 92.0, bottom = 94.0) }
        val expected = g2.geo.tap(g2.paths, 0)!!.paths[0]
        g2.tap(0)
        val m = g2.moves[0]!!
        while (!m.impacted) {
            assertEquals(-1, g2.drawing(0)!!.foldIndex)
            g2.update(.001)
        }
        near(PI / (1 + m.bounceLength), g2.springRotation(spring), .05, "spin at impact")
        near(0.0, angle(g2.drawing(0)!!.head), .2, "arrow into the spring")
        g2.update(.002)
        val turning = angle(g2.drawing(0)!!.head)
        assertTrue("the arrow turns rather than flipping: $turning", turning > .05 && turning < PI - .05)
        var folded = false
        var spin = g2.springRotation(spring)
        while (g2.moves.containsKey(0)) {
            val d = g2.drawing(0)!!
            if (d.foldIndex > 0 && d.foldIndex < d.points.size - 1) folded = true
            val next = g2.springRotation(spring)
            assertTrue(next >= spin - 1e-9)
            spin = next
            g2.update(.004)
        }
        assertTrue(folded)
        assertEquals(expected, g2.paths[0])
        near(PI, g2.springRotation(spring), 1e-9)
        assertTrue(Sfx.SPRING in heard)
    }

    @Test
    fun headOnMirrorPointsAlongReflection() {
        val g = board(listOf(listOf(Pt(3, 2), Pt(4, 2), Pt(5, 2))), mirrors = listOf(Mirror(Pt(5, 2), 0)))
        val d = g.drawing(0)!!
        assertEquals(4, d.points.size)
        near(0.0, d.head.x, 1e-9)
        near(-1.0, d.head.y, 1e-9)
    }

    @Test
    fun unreachableMirrorsFadeAndResultWaits() {
        val mirror = Pt(5, 1)
        val g = board(listOf(listOf(Pt(1, 1), Pt(2, 1))), mirrors = listOf(Mirror(mirror, 0)))
        var atFinish: Double? = null
        var partly = false
        g.onFinish = { atFinish = g.featureOpacity(mirror) }
        g.tap(0)
        var k = 0
        while (k < 600 && !g.ended) {
            g.update(1.0 / 60)
            val a = g.featureOpacity(mirror)
            if (a > 0 && a < 1) partly = true
            k++
        }
        assertTrue(g.ended)
        assertTrue(partly)
        assertEquals(0.0, atFinish!!, 0.0)
    }

    @Test
    fun featuresStayWhileReachableAndUndoRestores() {
        val used = Pt(5, 1)
        val kept = Pt(5, 6)
        val g = board(
            listOf(listOf(Pt(1, 1), Pt(2, 1)), listOf(Pt(1, 6), Pt(2, 6)), listOf(Pt(3, 5), Pt(3, 6))),
            mirrors = listOf(Mirror(used, 0), Mirror(kept, 1)),
        )
        assertFalse(g.auto)
        g.tap(0)
        var k = 0
        while (k < 600 && (g.moving || g.fading)) {
            g.update(1.0 / 60)
            k++
        }
        assertEquals(0.0, g.featureOpacity(used), 0.0)
        assertEquals(1.0, g.featureOpacity(kept), 0.0)
        g.undo()
        assertEquals(1.0, g.featureOpacity(used), 0.0)
    }

    @Test
    fun fitEasesAndHintBringsRopeIntoView() {
        val g = board(listOf(listOf(Pt(0, 0), Pt(1, 0)), listOf(Pt(5, 7), Pt(6, 7))))
        g.plan = listOf(1, 0)
        // A small board is not zoomable at this size; shrink the view so it is.
        g.resize(300.0, 400.0, top = 92.0, bottom = 94.0)
        assertTrue(g.zoomable)
        g.zoomAt(3.0, 0.0, 0.0)
        assertEquals(3.0, g.zoom, 1e-9)
        g.fitView()
        g.update(.11)
        assertTrue(g.zoom > 1 && g.zoom < 3)
        assertTrue(g.cameraMoving)
        g.update(.12)
        assertEquals(1.0, g.zoom, 1e-9)
        assertFalse(g.cameraMoving)
        g.zoomAt(3.0, 0.0, 0.0)
        val before = g.screen(Pt(6, 7))
        assertTrue(before.y > g.height || before.x > g.width)
        g.showHint()
        assertEquals(1, g.hint)
        val after = g.screen(Pt(6, 7))
        assertTrue(after.y < g.height - g.padBottom && after.x < g.width)
    }

    @Test
    fun cameraConstrains() {
        val g = start(119)
        assertTrue(g.zoomable)
        g.setCamera(20.0, 1e6, -1e6)
        assertEquals(8.0, g.zoom, 1e-9)
        assertTrue(g.panX || g.panY)
        assertTrue(abs(g.camX) < 1e6 && abs(g.camY) < 1e6)
        g.setCamera(1.0, 50.0, 50.0)
        // At zoom 1 the board fits, so there is nothing to pan on at least one axis.
        assertTrue(!g.panX || !g.panY)
        val small = start(0)
        small.resize(1000.0, 1600.0)
        assertFalse(small.zoomable)
        small.setCamera(4.0, 10.0, 10.0)
        assertEquals(1.0, small.zoom, 1e-9)
        assertEquals(0.0, small.camX, 0.0)
    }
}
