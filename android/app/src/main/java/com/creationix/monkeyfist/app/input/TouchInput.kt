// web/input.js: independent contacts, so a resting hand never owns the next
// finger's tap. Pure Kotlin (no android.*), fed from MotionEvents by GameScreen.
// All coordinates are dp relative to the board view.
package com.creationix.monkeyfist.app.input

import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

enum class PointerKind { TOUCH, PEN, MOUSE }

data class Camera(val zoom: Double, val x: Double, val y: Double)

/** What the recognizer needs to know about the view right now. */
data class View(
    val width: Double,
    val height: Double,
    val zoomable: Boolean,
    val panX: Boolean,
    val panY: Boolean,
    val centerX: Double,
    val centerY: Double,
)

class TouchInput(
    private val view: () -> View,
    private val camera: () -> Camera,
    private val change: (Camera) -> Unit,
    /** The rope under (x, y) within `radius` dp, or -1. */
    private val pick: (x: Double, y: Double, radius: Double) -> Int,
    private val tap: (Int) -> Unit,
    private val now: () -> Long = { System.nanoTime() / 1_000_000 },
) {
    private class P(
        val id: Int, val kind: PointerKind, val sx: Double, val sy: Double, val time: Long,
        val edge: Boolean, var mode: String, val target: Int,
    ) {
        var x = sx
        var y = sy
        var moved = 0.0
    }

    private class Pinch(val a: Int, val b: Int, val distance: Double, val mx: Double, val my: Double, val camera: Camera)
    private class Pan(val id: Int, val sx: Double, val sy: Double, val camera: Camera)

    private val pointers = LinkedHashMap<Int, P>()
    private var pinch: Pinch? = null
    private var pan: Pan? = null

    val active: Int get() = pointers.size

    fun down(id: Int, x: Double, y: Double, kind: PointerKind = PointerKind.TOUCH) {
        val v = view()
        val touch = kind == PointerKind.TOUCH
        pointers[id] = P(
            id, kind, x, y, now(),
            touch && (x < 18 || x > v.width - 18 || y < 18 || y > v.height - 18),
            "tap", pick(x, y, if (touch) 22.0 else 0.0),
        )
    }

    private fun eligible(p: P) = p.kind == PointerKind.TOUCH && !p.edge && (p.mode == "tap" || p.mode == "pan") && now() - p.time < 1000

    fun move(id: Int, x: Double, y: Double) {
        val p = pointers[id] ?: return
        p.x = x
        p.y = y
        p.moved = max(p.moved, hypot(x - p.sx, y - p.sy))
        if (p.mode == "spent") return
        val v = view()
        pinch?.let { pc ->
            if (id != pc.a && id != pc.b) return
            val a = pointers[pc.a] ?: return
            val b = pointers[pc.b] ?: return
            val mx = (a.x + b.x) / 2
            val my = (a.y + b.y) / 2
            val zoom = max(1.0, min(8.0, pc.camera.zoom * hypot(a.x - b.x, a.y - b.y) / pc.distance))
            val ratio = zoom / pc.camera.zoom
            val ox = v.centerX
            val oy = v.centerY
            change(Camera(zoom, mx - ox - (pc.mx - ox - pc.camera.x) * ratio, my - oy - (pc.my - oy - pc.camera.y) * ratio))
            return
        }
        if (v.zoomable && eligible(p) && p.moved >= 12) {
            val other = pointers.values.firstOrNull { q ->
                q.id != p.id && eligible(q) && q.moved >= 12 && abs(p.time - q.time) <= 350 && hypot(p.sx - q.sx, p.sy - q.sy) >= 48
            }
            if (other != null) {
                val d = hypot(p.x - other.x, p.y - other.y)
                val old = hypot(p.sx - other.sx, p.sy - other.sy)
                val mx = (p.x + other.x) / 2
                val my = (p.y + other.y) / 2
                val ix = (p.sx + other.sx) / 2
                val iy = (p.sy + other.sy) / 2
                if (abs(d - old) >= 16 || hypot(mx - ix, my - iy) >= 24) {
                    pinch = Pinch(p.id, other.id, max(1.0, d), mx, my, camera())
                    pan = null
                    p.mode = "pinch"
                    other.mode = "pinch"
                    return
                }
            }
        }
        // At Fit there is no pan gesture to steal a shaky tap. An edge grip is
        // never promoted into camera movement, even on a zoomed board.
        if ((!v.panX && !v.panY) || p.edge || (now() - p.time > 1000 && p.mode != "pan")) return
        val threshold = if (p.kind == PointerKind.TOUCH) (if (p.target >= 0) 54 else 30) else 8
        val pn = pan
        if (pn == null && p.moved > threshold) {
            pan = Pan(p.id, p.x, p.y, camera())
            p.mode = "pan"
            return
        }
        if (pn != null && pn.id == p.id) change(Camera(pn.camera.zoom, pn.camera.x + p.x - pn.sx, pn.camera.y + p.y - pn.sy))
    }

    /** The OS cancelled this contact (ACTION_CANCEL, or a palm flagged with FLAG_CANCELED). */
    fun cancel(id: Int) {
        val pc = pinch
        if (pc != null && (pc.a == id || pc.b == id)) {
            pointers[pc.a]?.mode = "spent"
            pointers[pc.b]?.mode = "spent"
            pinch = null
        }
        if (pan?.id == id) pan = null
        pointers.remove(id)
    }

    fun up(id: Int, x: Double, y: Double) {
        val p = pointers[id] ?: return
        p.moved = max(p.moved, hypot(x - p.sx, y - p.sy))
        val duration = now() - p.time
        val slop = when (p.kind) {
            PointerKind.TOUCH -> 42.0
            PointerKind.PEN -> 18.0
            PointerKind.MOUSE -> 7.0
        }
        val sameRope = p.target >= 0 && p.moved <= slop * 2 && pick(x, y, 0.0) == p.target
        // Contact dimensions vary by driver and can be large for a normal finger.
        // Reject resting contacts by timing/gesture state, never width or height.
        val accept = p.mode == "tap" && duration < 2000 && !(p.edge && duration > 500) && (p.moved <= slop || sameRope)
        cancel(id)
        if (accept) {
            val target = if (p.target >= 0) p.target else pick(x, y, if (p.kind == PointerKind.TOUCH) 22.0 else 0.0)
            if (target >= 0) tap(target)
        }
    }

    fun reset() {
        pointers.clear()
        pinch = null
        pan = null
    }
}
