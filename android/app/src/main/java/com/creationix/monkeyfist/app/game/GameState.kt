// The game layer of app.js (ported from flutter/lib/game/game_state.dart): state,
// taps and queued motions with shared-path traffic, automatic release, undo,
// hints, auto-solve, scoring and stars, the camera (fit, rotation, zoom and pan)
// and hit-testing. Pure Kotlin: the Compose layer only draws what this exposes,
// forwards taps and plays the effects it emits. All screen units are dp.
package com.creationix.monkeyfist.app.game

import com.creationix.monkeyfist.app.audio.Sfx
import com.creationix.monkeyfist.core.Board
import com.creationix.monkeyfist.core.D2
import com.creationix.monkeyfist.core.EV_BOUNCE
import com.creationix.monkeyfist.core.EV_EXIT
import com.creationix.monkeyfist.core.Geo
import com.creationix.monkeyfist.core.Level
import com.creationix.monkeyfist.core.Path
import com.creationix.monkeyfist.core.Pt
import com.creationix.monkeyfist.core.allFree
import com.creationix.monkeyfist.core.allGone
import com.creationix.monkeyfist.core.frozen
import com.creationix.monkeyfist.core.geo
import com.creationix.monkeyfist.core.hexPoint
import com.creationix.monkeyfist.core.reachableFeatures
import com.creationix.monkeyfist.core.replay
import com.creationix.monkeyfist.core.solve
import com.creationix.monkeyfist.core.somePaths
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.round
import kotlin.math.sign
import kotlin.math.sin
import kotlin.math.sqrt

/** Receives sound effects; `arg` carries a pitch index, the pop streak or the star count. */
typealias SfxSink = (Sfx, Int) -> Unit

/** A shared-path gate: wait at [stop] until [before]'s tail passes [clear]. */
class Gate(val before: Motion, val clear: Double, val stop: Double)

class Motion(
    val i: Int,
    val path: Path,
    val route: List<Pt>,
    val event: Int,
    val finalPath: Path?,
    val distance: Double,
    /** The spring a bounce reflects from. */
    val spring: Pt?,
    val automatic: Boolean,
    val visits: Map<Int, Int>,
    val popNote: Int,
    val reflections: List<Int>,
    val serial: Int,
) {
    // A bounce's head enters the spring cell, then the rope folds back over its
    // own drawn line for bounceDuration seconds (hold counts down). rotation is
    // the spinner's resting angle when the approach began.
    var hold = 0.0
    var bounceDuration = 0.0
    var bounceLength = 0.0
    var rotation: Double? = null
    internal var springTrace: Trace? = null
    internal var springTraceKey = ""
    var progress = 0.0
    var speed = 0.0
    var impacted = false
    var swished = false
    var waiting = false
    var queued: Motion? = null
    var traffic: List<Gate> = emptyList()
    var nextReflection = 0
}

class Snapshot(val paths: List<Path?>, val plan: List<Int>, val lost: Boolean)

/**
 * What the painter draws for a rope: screen points, the arrowhead's unit
 * direction, and where a reflecting rope folds back over itself (or -1).
 */
class RopeDrawing(val points: List<Vec>, val head: Vec, val foldIndex: Int = -1) {
    /**
     * Scratch for the painter's geometry. Drawings of ropes at rest are reused
     * across frames until the board or the view changes, so a painter can keep
     * its paths here instead of looking them up by key every frame.
     */
    @JvmField var paintCache: Any? = null
}

private fun cellKey(p: Pt): Int = (p.q + 4096) * 8192 + p.r + 4096

class GameState(val level: Level, sfx: SfxSink? = null) {
    val geo: Geo = level.board.geo()
    val sfx: SfxSink = sfx ?: { _, _ -> }
    var paths: List<Path?> = emptyList(); private set
    var plan: List<Int> = emptyList()
    val moves = LinkedHashMap<Int, Motion>()
    var taps = 0; private set
    var undos = 3; private set
    val history = ArrayList<Snapshot>()
    var auto = false; private set
    var ended = false; private set
    var lost = false; private set
    var usedAuto = false; private set
    /** 0..1 fade of the empty grid after auto-solve. */
    var outro = 0.0; private set
    var hint = -1; private set
    var hintTime = 0.0; private set
    var bump = -1; private set
    var bumpTime = 0.0; private set
    var clearNo = 0; private set
    /** The result, or -1 while playing. */
    var stars = -1; private set
    var frozen: Set<Int> = emptySet(); private set
    var serial = 0; private set
    /** Rope speed multiplier (the Move speed setting: .5, 1 or 2). */
    var speedFactor = 1.0
    /** Seconds since start; drives the hint pulse. */
    var clock = 0.0; private set
    /** Accepted taps flash the rope for .18 s (remaining seconds by rope). */
    val activations = LinkedHashMap<Int, Double>()
    // Spinner angles by cell: each bounce turns its spinner half a turn.
    private val springRotations = HashMap<Int, Double>()
    // Mirrors and springs no rope can reach any more fade out (by cell).
    private val featureAlpha = LinkedHashMap<Int, Double>()
    private var liveFeatures: Set<Int> = emptySet()
    private var featuresDirty = true
    var fading = false; private set
    /** "rope" (braids) or "tiles". */
    var graphics = "rope"
    val tiles: Boolean get() = graphics == "tiles"
    /**
     * Reduced motion, as app.js: springs do not spin (they turn when the bounce
     * ends), faded features and the outro switch at the end instead of easing,
     * the hint does not pulse and Fit applies at once. Ropes still move at full speed.
     */
    var reducedMotion = false
    var notice = ""; private set
    var noticeTime = 0.0; private set
    var onFinish: ((Int) -> Unit)? = null

    // ---- view (dp) ----
    var width = 360.0; private set
    var height = 640.0; private set
    var padTop = 80.0; private set
    var padBottom = 90.0; private set
    var padLeft = 12.0; private set
    var padRight = 12.0; private set
    var rotated = false; private set
    var fitScale = 30.0; private set
    var zoom = 1.0; private set
    var camX = 0.0; private set
    var camY = 0.0; private set
    /** Pixels (dp) per cell at the current zoom. */
    var scale = 30.0; private set
    var ox = 0.0; private set
    var oy = 0.0; private set
    /** True when the board overflows that axis at the current zoom, so panning is possible (input.js view.panX/panY). */
    var panX = false; private set
    var panY = false; private set
    private var cx = 0.0
    private var cy = 0.0
    private var bw = 0.0
    private var bh = 0.0

    /** Every cell of the board, in index order. */
    val cells: List<Pt> = List(level.board.w * level.board.h) { c ->
        if (level.board.hex) hexPoint(c, level.board.w) else Pt(c % level.board.w, c / level.board.w)
    }

    init {
        restart()
    }

    val board: Board get() = level.board
    val par: Int get() = level.par
    val ropesLeft: Int get() = paths.count { it != null }
    val moving: Boolean get() = moves.isNotEmpty()

    /** Something animates, so the board needs another frame (game_screen.dart _tick). */
    val busy: Boolean
        get() = moves.isNotEmpty() || hintTime > 0 || bump >= 0 || activations.isNotEmpty() || noticeTime > 0 ||
            fading || cameraMoving || (auto && !ended) || (!ended && ropesLeft == 0)
    /** Pinch and pan are allowed only when the fit scale is under 56 dp per cell. */
    val zoomable: Boolean get() = fitScale < 56

    fun restart() {
        paths = somePaths(board.ropes)
        plan = ArrayList(board.plan)
        moves.clear()
        taps = 0
        undos = 3
        history.clear()
        auto = false
        ended = false
        lost = false
        usedAuto = false
        outro = 0.0
        hint = -1
        hintTime = 0.0
        bump = -1
        clearNo = 0
        stars = -1
        frozen = emptySet()
        activations.clear()
        springRotations.clear()
        resetFeatures()
        say("")
    }

    private fun resetFeatures() {
        featureAlpha.clear()
        for (m in board.mirrors) featureAlpha[geo.cell(m.cell)] = 1.0
        for (p in board.springs) featureAlpha[geo.cell(p)] = 1.0
        liveFeatures = featureAlpha.keys.toSet()
        featuresDirty = true
        fading = false
    }

    /** A mirror's or spring's opacity: 0 once no rope can reach it. */
    fun featureOpacity(p: Pt): Double {
        val a = if (geo.inside(p)) featureAlpha[geo.cell(p)] ?: 1.0 else 1.0
        return if (reducedMotion) ceil(a) else a
    }

    /** The grid's opacity: fades after auto-solve clears the board. */
    val gridOpacity: Double get() = 1 - (if (reducedMotion) floor(outro) else outro)

    /**
     * A feature stays while a cord occupies it or any queued animation will pass
     * through it, even when the logical board has already moved past that move.
     */
    private fun updateFeatures(dt: Double) {
        fading = false
        if (featureAlpha.isEmpty()) return
        if (featuresDirty) {
            featuresDirty = false
            liveFeatures = if (allGone(paths)) emptySet() else reachableFeatures(geo, paths, 10000)
        }
        val live = HashSet(liveFeatures)
        fun keep(p: Pt) {
            if (geo.inside(p)) live.add(geo.cell(p))
        }
        for (path in paths) path?.forEach(::keep)
        for (m in allMotions()) {
            for (k in floor(m.progress).toInt() until m.route.size) keep(m.route[k])
        }
        for (e in featureAlpha.entries) {
            val alpha = e.value
            val target = if (e.key in live) 1.0 else 0.0
            val next = alpha + sign(target - alpha) * min(abs(target - alpha), dt)
            e.setValue(next)
            if (next != target) fading = true
        }
    }

    private fun say(text: String) {
        notice = text
        noticeTime = if (text.isEmpty()) 0.0 else 1.6
    }

    // ---------------------------------------------------------------- camera

    private fun projectX(q: Double, r: Double) = if (board.hex) q + r / 2.0 else q
    private fun projectY(r: Double) = if (board.hex) r * sqrt(3.0) / 2.0 else r

    fun screenAt(q: Double, r: Double): Vec {
        var x = projectX(q, r)
        var y = projectY(r)
        if (rotated) {
            val t = x
            x = -y
            y = t
        }
        return Vec(ox + x * scale, oy + y * scale)
    }

    fun screen(p: Pt): Vec = screenAt(p.q.toDouble(), p.r.toDouble())

    /**
     * Fit the board between the control bands, rotating it by 90 degrees when that
     * makes it larger (as app.js does). Zoom and pan carry over, constrained to
     * the new view; a board that no longer zooms returns to fit.
     */
    fun resize(w: Double, h: Double, top: Double = 80.0, bottom: Double = 90.0, left: Double = 12.0, right: Double = 12.0) {
        width = w
        height = h
        padTop = top
        padBottom = bottom
        padLeft = left
        padRight = right
        var x0 = 1e9
        var x1 = -1e9
        var y0 = 1e9
        var y1 = -1e9
        for (p in cells) {
            val x = projectX(p.q.toDouble(), p.r.toDouble())
            val y = projectY(p.r.toDouble())
            x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
        }
        x0 -= 0.6; x1 += 0.6; y0 -= 0.6; y1 += 0.6
        val bw0 = x1 - x0
        val bh0 = y1 - y0
        val uw = usableW
        val uh = usableH
        val normal = min(uw / bw0, uh / bh0)
        val turned = min(uw / bh0, uh / bw0)
        rotated = turned > normal
        fitScale = max(1.0, min(110.0, if (rotated) turned else normal))
        cx = if (rotated) -(y1 + y0) / 2 else (x1 + x0) / 2
        cy = if (rotated) (x1 + x0) / 2 else (y1 + y0) / 2
        bw = if (rotated) bh0 else bw0
        bh = if (rotated) bw0 else bh0
        if (!zoomable) {
            zoom = 1.0
            camX = 0.0
            camY = 0.0
        }
        applyCamera()
    }

    private val usableW: Double get() = max(80.0, width - padLeft - padRight)
    private val usableH: Double get() = max(80.0, height - padTop - padBottom)

    /** The camera's origin on screen: the center of the free band. */
    val cameraCenterX: Double get() = padLeft + usableW / 2
    val cameraCenterY: Double get() = padTop + usableH / 2

    /** input.js constrain(), then the view as app.js applyCamera(). */
    private fun applyCamera() {
        zoom = if (zoomable) zoom.coerceIn(1.0, 8.0) else 1.0
        val w = bw * fitScale * zoom
        val h = bh * fitScale * zoom
        val mx = max(0.0, (w - usableW) / 2)
        val my = max(0.0, (h - usableH) / 2)
        camX = if (mx < .01) 0.0 else camX.coerceIn(-mx, mx)
        camY = if (my < .01) 0.0 else camY.coerceIn(-my, my)
        panX = w > usableW + 1
        panY = h > usableH + 1
        scale = fitScale * zoom
        ox = cameraCenterX + camX - cx * scale
        oy = cameraCenterY + camY - cy * scale
    }

    /** The board's panel rectangle in screen dp: x, y, width, height. */
    fun panelX(): Double = cameraCenterX + camX - bw * scale / 2 - 8
    fun panelY(): Double = cameraCenterY + camY - bh * scale / 2 - 8
    fun panelW(): Double = bw * scale + 16
    fun panelH(): Double = bh * scale + 16

    /** Set the camera absolutely (input.js change()): constrained, cancels any tween. */
    fun setCamera(zoom: Double, x: Double, y: Double) {
        tween = null
        this.zoom = zoom
        camX = x
        camY = y
        applyCamera()
    }

    /** Zoom by [factor] about the screen point (px, py). */
    fun zoomAt(factor: Double, px: Double, py: Double) {
        if (!zoomable) return
        val next = (zoom * factor).coerceIn(1.0, 8.0)
        val ratio = next / zoom
        setCamera(
            next,
            px - cameraCenterX - (px - cameraCenterX - camX) * ratio,
            py - cameraCenterY - (py - cameraCenterY - camY) * ratio,
        )
    }

    fun panBy(dx: Double, dy: Double) {
        if (zoom <= 1) return
        setCamera(zoom, camX + dx, camY + dy)
    }

    // Fit eases the camera back over .22 s (ease-out cubic), as on the web:
    // from zoom, x, y; elapsed 0..1.
    private var tween: DoubleArray? = null
    val cameraMoving: Boolean get() = tween != null

    /** The toolbar's Fit: ease back to zoom 1, centered (instant with reduced motion). */
    fun fit() {
        if (reducedMotion) setCamera(1.0, 0.0, 0.0) else tween = doubleArrayOf(zoom, camX, camY, 0.0)
    }

    fun fitView() = fit()

    private fun stepCamera(dt: Double) {
        val t = tween ?: return
        val now = min(1.0, t[3] + dt / .22)
        val ease = 1 - (1 - now).pow(3)
        zoom = t[0] + (1 - t[0]) * ease
        camX = t[1] * (1 - ease)
        camY = t[2] * (1 - ease)
        t[3] = now
        if (now >= 1) tween = null
        applyCamera()
    }

    /** Bring a rope's head into view when zoomed in: near an edge or under the controls, the camera centers it. */
    private fun focus(i: Int) {
        val path = paths[i] ?: return
        val p = screen(path.last())
        val pad = min(48.0, min(width / 4, height / 4))
        if (p.x < max(pad, padLeft) || p.x > width - max(pad, padRight) ||
            p.y < max(pad, padTop) || p.y > height - max(pad, padBottom)
        ) {
            tween = null
            camX += cameraCenterX - p.x
            camY += cameraCenterY - p.y
            applyCamera()
        }
    }

    // ---------------------------------------------------------------- play

    fun allMotions(): Sequence<Motion> = sequence {
        for (m in moves.values) {
            var x: Motion? = m
            while (x != null) {
                yield(x)
                x = x.queued
            }
        }
    }

    private fun prepareTraffic(m: Motion) {
        val traffic = ArrayList<Gate>()
        for (before in allMotions()) {
            if (before.i == m.i) continue
            for (index in m.path.size until m.route.size) {
                val crossing = before.visits[cellKey(m.route[index])]
                if (crossing != null) {
                    traffic.add(Gate(before, (crossing + 1).toDouble(), max(0, index - m.path.size).toDouble()))
                }
            }
        }
        m.traffic = traffic
    }

    private fun motionLimit(m: Motion, positions: Map<Int, Double>): Double {
        var limit = m.distance
        if (m.traffic.isEmpty()) return limit
        m.traffic = m.traffic.filter { gate ->
            val tail = positions[gate.before.serial]
            if (tail == null || tail >= gate.clear) false
            else {
                limit = min(limit, gate.stop)
                true
            }
        }
        return limit
    }

    private fun positions(): Map<Int, Double> {
        val out = HashMap<Int, Double>()
        for (m in allMotions()) out[m.serial] = m.progress
        return out
    }

    /** The turn a mirror at route[index] gives the rope: (incoming, outgoing), or null. */
    private fun mirrorTurn(route: List<Pt>, index: Int): Pair<D2, D2>? {
        if (index < 1 || index >= route.size) return null
        val p = route[index]
        val before = route[index - 1]
        if (!geo.inside(p) || geo.mirror[geo.cell(p)] < 0) return null
        val incoming = D2(p.q - before.q, p.r - before.r)
        val outgoing = geo.direction(listOf(before, p))
        return if (incoming == outgoing) null else Pair(incoming, outgoing)
    }

    // A head already resting on a mirror has reflected on its previous move.
    private fun mirrorCrossings(route: List<Pt>, length: Int): List<Int> =
        (length until route.size).filter { mirrorTurn(route, it) != null }.map { it - length + 1 }

    /** Whether rope i accepts a tap now (not mid-flight, except a bouncing rope with nothing queued, which can queue its next move). */
    fun tappable(i: Int): Boolean {
        val m = moves[i]
        return m == null || (m.event == EV_BOUNCE && m.queued == null)
    }

    /** Tap rope i (a player tap unless [automatic]). */
    fun tap(i: Int, automatic: Boolean = false, solveFast: Boolean = false) {
        if (i < 0 || i >= paths.size || paths[i] == null || ended) return
        var previous = moves[i]
        if (solveFast) while (previous?.queued != null) previous = previous.queued
        if (!solveFast && previous != null && (previous.event != EV_BOUNCE || previous.queued != null)) return
        if (auto && !automatic) return
        if (!automatic) {
            taps++
            hint = -1
        }
        val path = paths[i]!!
        val mv = geo.tap(paths, i)
        if (mv == null) {
            bump = i
            bumpTime = 0.25
            if (!automatic) sfx(Sfx.BLOCKED, 0)
            return
        }
        if (!automatic) history.add(Snapshot(paths, ArrayList(plan), lost))
        if (bump == i) bump = -1
        val route = ArrayList(mv.route)
        var distance = mv.distance.toDouble()
        val reflections = mirrorCrossings(route, path.size)
        var spring: Pt? = null
        if (mv.event == EV_EXIT) {
            val a = route[route.size - 1]
            val b = route[route.size - 2]
            val dq = a.q - b.q
            val dr = a.r - b.r
            val extra = ceil(max(width, height) * 2.0 / scale).toInt() + 4
            for (n in 1..extra) route.add(Pt(a.q + dq * n, a.r + dr * n))
            distance += extra
        } else if (mv.event == EV_BOUNCE) {
            spring = route.last()
        }
        val visits = HashMap<Int, Int>()
        for (k in route.indices) visits[cellKey(route[k])] = k
        serial++
        if (mv.event == EV_EXIT) clearNo++
        val m = Motion(
            i = i, path = path, route = route, event = mv.event, finalPath = mv.paths[i],
            distance = distance, spring = spring, automatic = automatic, visits = visits,
            popNote = if (mv.event == EV_EXIT) clearNo else 0, reflections = reflections, serial = serial,
        )
        if (spring != null) {
            val settled = route.subList(route.size - path.size, route.size).map(::screen)
            m.hold = 1.0
            m.bounceDuration = 1.0
            m.bounceLength = Trace(settled, scale * .4, tiles).length / scale
        }
        prepareTraffic(m)
        m.waiting = m.distance > 0 && motionLimit(m, positions()) == 0.0
        if (previous != null) previous.queued = m else moves[i] = m
        commit(m, mv.paths)
        if (!automatic && !solveFast) {
            activations[i] = 0.18
            sfx(Sfx.ACTIVATE, 0)
        }
    }

    private fun commit(m: Motion, next: List<Path?>) {
        val wasLost = lost
        val previousPlan = plan
        paths = next
        if (!m.automatic) {
            plan = if (previousPlan.isNotEmpty() && previousPlan[0] == m.i) previousPlan.subList(1, previousPlan.size).toList() else emptyList()
            lost = false
            auto = board.allFree(geo, paths)
        }
        if (ropesLeft > 0) {
            var any = false
            for (k in paths.indices) {
                if (paths[k] != null && geo.tap(paths, k) != null) {
                    any = true
                    break
                }
            }
            if (!any) lost = true
        }
        if (!m.automatic && !auto && !lost && plan.isEmpty()) {
            seekPlan(previousPlan.filter { paths[it] != null }, 900)
        }
        refreshFrozen()
        featuresDirty = true
        if (lost && !wasLost) {
            sfx(Sfx.BUMP, 0)
            say("Knotted. Undo or restart.")
        }
    }

    /** game-engine.js guide(): try the preferred order first, then a bounded search. Runs synchronously. */
    private fun seekPlan(prefer: List<Int>, budget: Int) {
        var current: List<Path?> = paths
        val out = ArrayList<Int>()
        for (i in prefer) {
            if (current[i] == null) continue
            val mv = geo.tap(current, i) ?: break
            out.add(i)
            current = mv.paths
        }
        if (allGone(current)) {
            plan = out
            return
        }
        val s = board.solve(geo, paths, budget, prefer)
        if (s.solved == true) plan = s.moves.toList()
    }

    private fun refreshFrozen() {
        frozen = if (!auto && plan.isEmpty()) board.frozen(geo, paths).toSet() else emptySet()
    }

    val canUndo: Boolean get() = undos > 0 && history.isNotEmpty() && !auto && !ended

    /** Undo the last player tap: restores the board, costs a tap, three per level. */
    fun undo() {
        if (!canUndo) return
        val s = history.removeAt(history.size - 1)
        paths = s.paths
        plan = s.plan
        lost = s.lost
        moves.clear()
        activations.clear()
        springRotations.clear()
        resetFeatures()
        bump = -1
        undos--
        taps++
        hint = -1
        refreshFrozen()
        if (plan.isEmpty() && !lost) seekPlan(emptyList(), 900)
        sfx(Sfx.UNDO, 0)
        say("Undo · +1 tap")
    }

    val canHint: Boolean get() = !auto && !ended && !lost

    /** Highlight the next rope of the plan for three seconds; costs two taps (repeating it while shown is free). */
    fun showHint() {
        if (!canHint) return
        if (plan.isEmpty()) {
            seekPlan(emptyList(), 900)
            if (plan.isEmpty()) {
                say("No route found.")
                return
            }
        }
        if (moves.containsKey(plan[0])) return
        if (hint == plan[0] && hintTime > 0) {
            hintTime = 3.0
            focus(hint)
            return
        }
        hint = plan[0]
        hintTime = 3.0
        focus(hint)
        taps += 2
        sfx(Sfx.HINT, 0)
        say("Hint · +2 taps")
    }

    val canAutoSolve: Boolean get() = !ended && !usedAuto && ropesLeft > 0

    /** Release every rope in a solving order; the result is zero stars. */
    fun autoSolve() {
        if (!canAutoSolve) return
        var p: List<Int> = if (board.allFree(geo, paths)) paths.indices.filter { paths[it] != null } else ArrayList(plan)
        if (p.isEmpty() || !board.replay(geo, p, paths).solved) {
            seekPlan(emptyList(), 5000)
            p = ArrayList(plan)
            if (p.isEmpty()) {
                say("No route found.")
                return
            }
        }
        usedAuto = true
        hint = -1
        say("")
        for (i in p) if (paths[i] != null) tap(i, automatic = true, solveFast = true)
        plan = emptyList()
        auto = true
        lost = false
    }

    private fun finish() {
        ended = true
        stars = if (usedAuto) 0 else if (taps <= par) 3 else if (taps <= par + 2) 2 else 1
        sfx(Sfx.WIN, stars)
        onFinish?.invoke(stars)
    }

    // ---------------------------------------------------------------- animation

    private fun pointAtQ(route: List<Pt>, t: Double): Double {
        val i = min(route.size - 2, floor(t).toInt())
        val f = t - i
        return route[i].q + (route[i + 1].q - route[i].q) * f
    }

    private fun pointAtR(route: List<Pt>, t: Double): Double {
        val i = min(route.size - 2, floor(t).toInt())
        val f = t - i
        return route[i].r + (route[i + 1].r - route[i].r) * f
    }

    private fun screenOnRoute(route: List<Pt>, t: Double) = screenAt(pointAtQ(route, t), pointAtR(route, t))

    /** The rope's visible points on screen (fractional while moving). */
    private fun visibleScreen(i: Int): List<Vec> {
        val m = moves[i]
        if (m != null) {
            val start = m.progress
            val end = start + m.path.size - 1
            val pts = ArrayList<Vec>(m.path.size + 1)
            pts.add(screenOnRoute(m.route, start))
            var k = floor(start).toInt() + 1
            while (k < end) {
                pts.add(screen(m.route[k]))
                k++
            }
            pts.add(screenOnRoute(m.route, end))
            return pts
        }
        val p = paths[i] ?: return emptyList()
        return p.map(::screen)
    }

    private fun exitCleared(i: Int): Boolean {
        val pts = visibleScreen(i)
        if (pts.isEmpty()) return true
        val margin = scale * 0.52
        var minX = Double.POSITIVE_INFINITY
        var maxX = Double.NEGATIVE_INFINITY
        var minY = Double.POSITIVE_INFINITY
        var maxY = Double.NEGATIVE_INFINITY
        for (p in pts) {
            minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        minX -= margin; maxX += margin; minY -= margin; maxY += margin
        fun outside(x: Double, y: Double, w: Double, h: Double) = maxX < x || minX > x + w || maxY < y || minY > y + h
        // Clear of both the screen and the board's panel (app.js).
        return outside(0.0, 0.0, width, height) && outside(panelX(), panelY(), panelW(), panelH())
    }

    /** Advance the animation by [dt] seconds. */
    fun update(dt: Double) {
        clock += dt
        stepCamera(dt)
        if (noticeTime > 0) {
            noticeTime -= dt
            if (noticeTime <= 0) notice = ""
        }
        if (hintTime > 0) {
            hintTime -= dt
            if (hintTime <= 0) hint = -1
        }
        if (bump >= 0) {
            bumpTime -= dt
            if (bumpTime <= 0) bump = -1
        }
        if (activations.isNotEmpty()) {
            val it = activations.entries.iterator()
            while (it.hasNext()) {
                val e = it.next()
                if (e.value <= dt) it.remove() else e.setValue(e.value - dt)
            }
        }
        val motionDt = dt * speedFactor
        // Use the earlier frame's tail positions, so a follower cannot cut through
        // a crossing that its predecessor is still clearing during this frame.
        val pos = if (moves.isEmpty()) emptyMap() else positions()
        for (id in moves.keys.toList()) {
            val m = moves[id] ?: continue
            // Half-speed departures keep the shared-path clearance readable.
            val travel = motionDt * (if (m.event == EV_EXIT) 0.5 else 1.0)
            if (!m.impacted) m.speed = min(38.0, m.speed + travel * 100.0)
            val limit = motionLimit(m, pos)
            val proposed = m.progress + m.speed * travel
            m.progress = min(limit, proposed)
            m.waiting = limit < m.distance && proposed >= limit
            if (!m.swished && m.progress > 0) {
                m.swished = true
                sfx(Sfx.SLIDE, 0)
            }
            if (m.waiting) m.speed = 0.0
            if (m.spring != null && m.progress >= m.distance - 1) {
                if (m.rotation == null) m.rotation = springRotations[geo.cell(m.spring)] ?: 0.0
            }
            while (m.nextReflection < m.reflections.size && m.progress >= m.reflections[m.nextReflection]) {
                sfx(Sfx.REFLECT, m.nextReflection)
                m.nextReflection++
            }
            if (m.progress < m.distance - 0.001 && !(m.event == EV_EXIT && exitCleared(id))) continue
            var remaining = motionDt
            if (m.event == EV_BOUNCE && !m.impacted) {
                m.progress = m.distance
                val from = ropeDrawing(id)!!
                val track = Trace(from.points, scale * .4, tiles)
                // Carry the incoming velocity through the reflection. An already
                // adjacent rope starts its return at the normal cruising speed.
                val speed = if (m.distance > 0) m.speed else 38.0
                m.speed = speed
                m.hold = track.length / scale / speed
                m.bounceDuration = m.hold
                remaining = if (m.distance > 0) max(0.0, (proposed - m.distance) / speed) else motionDt
                if (m.rotation == null) m.rotation = springRotations[geo.cell(m.spring!!)] ?: 0.0
                m.impacted = true
                sfx(Sfx.SPRING, 0)
            }
            m.hold -= remaining
            if (m.hold > 0) continue
            if (m.spring != null) springRotations[geo.cell(m.spring)] = (m.rotation ?: 0.0) + Math.PI
            val q = m.queued
            if (q != null) moves[id] = q else moves.remove(id)
            if (m.event == EV_EXIT) {
                sfx(Sfx.POP, m.popNote)
            } else if (m.event != EV_BOUNCE && (m.reflections.isEmpty() || m.reflections.last().toDouble() != m.distance)) {
                sfx(Sfx.THUD, 0)
            }
        }
        updateFeatures(motionDt)
        if (!ended && ropesLeft == 0 && moves.isEmpty()) {
            // After auto-solve the empty grid fades for a second (at normal speed);
            // either way, the result waits for cleared features to fade.
            if (usedAuto) outro = min(1.0, outro + motionDt)
            if (!fading && (!usedAuto || outro >= 1.0)) finish()
        } else if (auto && !ended) {
            for (i in paths.indices) {
                if (paths[i] != null && !moves.containsKey(i)) {
                    tap(i, automatic = true)
                    break
                }
            }
        }
    }

    // ---------------------------------------------------------------- drawing

    // Drawings of ropes at rest, valid while the board and the view are unchanged.
    private var restingFor: List<Path?>? = null
    private var restingKey = DoubleArray(4)
    private var resting: Array<RopeDrawing?> = emptyArray()
    private var restingDone: BooleanArray = BooleanArray(0)

    private fun restingDrawing(i: Int): RopeDrawing? {
        val r = if (rotated) 1.0 else 0.0
        if (restingFor !== paths || restingKey[0] != ox || restingKey[1] != oy || restingKey[2] != scale || restingKey[3] != r) {
            restingFor = paths
            restingKey = doubleArrayOf(ox, oy, scale, r)
            resting = arrayOfNulls(paths.size)
            restingDone = BooleanArray(paths.size)
        }
        if (!restingDone[i]) {
            resting[i] = computeDrawing(i, false)
            restingDone[i] = true
        }
        return resting[i]
    }

    /**
     * The rope as drawn: screen points and its arrowhead direction. A head on a
     * mirror turns with the bend and leads out of it, so the arrow's neck
     * follows the reflected cord; [settled] gives a moving rope's final pose.
     */
    fun ropeDrawing(i: Int, settled: Boolean = false): RopeDrawing? {
        if (i < 0 || i >= paths.size) return null
        if (!settled && moves[i] == null) return restingDrawing(i)
        return computeDrawing(i, settled)
    }

    private fun computeDrawing(i: Int, settled: Boolean): RopeDrawing? {
        val m = moves[i]
        val moving = if (settled) null else m
        val cells: Path? = if (settled) (m?.finalPath ?: paths[i]) else (if (m == null) paths[i] else null)
        if (moving == null && (cells == null || cells.size < 2)) return null
        val points: MutableList<Vec> = if (moving != null) visibleScreen(i).toMutableList() else cells!!.mapTo(ArrayList(cells.size + 1), ::screen)
        val tip = points.last()
        val route: List<Pt> = moving?.route ?: cells!!
        val end = if (moving != null) moving.progress + moving.path.size - 1 else (cells!!.size - 1).toDouble()
        val previous: Vec = if (moving != null) {
            screenOnRoute(route, end - .001)
        } else {
            val d = geo.direction(cells!!)
            screenAt((cells.last().q - d.x).toDouble(), (cells.last().r - d.y).toDouble())
        }
        var length = hypot(tip.x - previous.x, tip.y - previous.y)
        if (length == 0.0) length = 1.0
        var head = Vec((tip.x - previous.x) / length, (tip.y - previous.y) / length)
        val index = round(end).toInt()
        val turn = mirrorTurn(route, index)
        val proximity = abs(end - index)
        if (turn != null && proximity < .5) {
            val (inc, out) = turn
            val at = route[index]
            val center = screen(at)
            val a = screenAt((at.q + inc.x).toDouble(), (at.r + inc.y).toDouble())
            val b = screenAt((at.q + out.x).toDouble(), (at.r + out.y).toDouble())
            val ax = a.x - center.x
            val ay = a.y - center.y
            val bx = b.x - center.x
            val by = b.y - center.y
            val t = ((end - index + .35) / .35).coerceIn(0.0, 1.0)
            val ease = t * t * (3 - 2 * t)
            val angle = atan2(ay, ax) + atan2(ax * by - ay * bx, ax * bx + ay * by) * ease
            head = Vec(cos(angle), sin(angle))
            // Lead the arrow out of the bend so its neck follows the reflected cord.
            // The lead fades on either side, keeping stopped and moving poses continuous.
            val next = Pt(at.q + out.x, at.r + out.y)
            var clearance = .26
            for (j in paths.indices) {
                val p = paths[j]
                if (j == i || p == null || p.last() != next) continue
                val nd = geo.direction(p)
                val from = screen(next)
                val toward = screenAt((next.q + nd.x).toDouble(), (next.r + nd.y).toDouble())
                val nx = toward.x - from.x
                val ny = toward.y - from.y
                // Leave room for the arrowhead of a facing neighbor, not just its cord.
                if ((nx * bx + ny * by) / (hypot(nx, ny) * hypot(bx, by)) < .51) clearance = .03
                break
            }
            val lead = scale * clearance * (1 - proximity / .5)
            points.add(Vec(tip.x + head.x * lead, tip.y + head.y * lead))
        }
        return RopeDrawing(points, head)
    }

    /** How far a bounce has folded back over itself (0..1), or null. */
    fun springTurn(m: Motion?): Double? {
        if (m == null || !m.impacted || m.bounceDuration == 0.0) return null
        return (1 - m.hold / m.bounceDuration).coerceIn(0.0, 1.0)
    }

    /** The spin a bounce gives its spinner: half a turn from the dot before the spring until the rope has folded back. */
    fun springSpin(m: Motion?): Double {
        if (m == null || reducedMotion) return 0.0
        val approach = (m.progress - (m.distance - 1)).coerceIn(0.0, 1.0)
        val returned = (springTurn(m) ?: 0.0) * m.bounceLength
        return Math.PI * (approach + returned) / (1 + m.bounceLength)
    }

    /** A reflecting rope: its drawn line folds back on itself at the spring, the returning strand on top, while the arrowhead turns around. */
    private fun springDrawing(i: Int, turn: Double): RopeDrawing? {
        val from = ropeDrawing(i)
        val to = ropeDrawing(i, settled = true)
        if (from == null || to == null) return from ?: to
        if (turn <= 0) return from
        if (turn >= 1) return to
        val m = moves[i]!!
        val s = scale
        val key = "$ox,$oy,$s,$rotated,$graphics"
        if (m.springTraceKey != key) {
            m.springTraceKey = key
            m.springTrace = Trace(from.points, s * .4, tiles)
        }
        val track = m.springTrace!!
        val length = track.length
        val progress = length * turn
        // A 180-degree turn folds the route directly back onto itself. Include the
        // reflection point exactly; the returning head is painted after the body.
        val count = max(2, ceil(length / (s * .12)).toInt())
        val samples = ArrayList<Double>(count + 8)
        samples.add(progress)
        samples.add(progress + length)
        for (n in 1 until count) samples.add(progress + length * n / count)
        if (progress > 0 && progress < length) samples.add(length)
        track.breaks?.let { breaks ->
            for (anchor in breaks) for (d in doubleArrayOf(anchor, 2 * length - anchor)) {
                if (d > progress && d < progress + length) samples.add(d)
            }
        }
        samples.sort()
        val points = samples.map { d -> track.at(if (d <= length) d else 2 * length - d) }
        val tip = points.last()
        val b = track.at(length - progress + .01)
        var angle = atan2(tip.y - b.y, tip.x - b.x)
        if (turn < .08) {
            val e = turn / .08
            angle = atan2(from.head.y, from.head.x) + Math.PI * e * e * (3 - 2 * e)
        }
        return RopeDrawing(points, Vec(cos(angle), sin(angle)), samples.indexOf(length))
    }

    /** The rope as it appears this frame, including a fold at a spring. */
    fun drawing(i: Int): RopeDrawing? {
        val turn = springTurn(moves[i])
        return if (turn != null) springDrawing(i, turn) else ropeDrawing(i)
    }

    // ---------------------------------------------------------------- input

    /**
     * The tappable rope nearest the screen point (dp) within max(.43 cells,
     * [radius]) of its drawn centerline or arrowhead, or -1. Touch uses the
     * 22 dp minimum (touch-and-platforms.md); pass a smaller radius for mouse.
     */
    fun pick(px: Double, py: Double, radius: Double = 22.0): Int {
        if (auto) return -1
        var best = -1
        var distance = max(scale * 0.43, radius)
        for (i in paths.indices) {
            if (paths[i] == null || !tappable(i)) continue
            val d = drawing(i) ?: continue
            val pts = d.points
            for (j in 1..pts.size) {
                val a = pts[j - 1]
                val b = if (j < pts.size) pts[j] else Vec(a.x + d.head.x * scale * 0.35, a.y + d.head.y * scale * 0.35)
                val v = segDistance(px, py, a.x, a.y, b.x, b.y)
                if (v < distance) {
                    distance = v
                    best = i
                }
            }
        }
        return best
    }

    /** A player tap at a screen point. Returns the rope tapped, or -1. */
    fun pointer(px: Double, py: Double): Int {
        val i = pick(px, py)
        if (i >= 0) tap(i)
        return i
    }

    /** A spinner's angle: its resting turn plus the spin of a rope bouncing on it. */
    fun springRotation(p: Pt): Double {
        var active: Motion? = null
        for (m in moves.values) {
            if (m.spring == p) {
                active = m
                break
            }
        }
        return (active?.rotation ?: springRotations[geo.cell(p)] ?: 0.0) + springSpin(active)
    }

    private companion object {
        fun segDistance(px: Double, py: Double, ax: Double, ay: Double, bx: Double, by: Double): Double {
            val dx = bx - ax
            val dy = by - ay
            val len = dx * dx + dy * dy
            val t = if (len == 0.0) 0.0 else (((px - ax) * dx + (py - ay) * dy) / len).coerceIn(0.0, 1.0)
            return hypot(px - ax - dx * t, py - ay - dy * t)
        }
    }
}
