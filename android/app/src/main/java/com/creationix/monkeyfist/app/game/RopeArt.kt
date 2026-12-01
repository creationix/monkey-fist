// rope-art.js in Compose: a continuous braid that follows rounded bends (true
// circular fillets), matching arrowheads, and reduced detail at small sizes;
// plus the Tiles style, one translucent silhouette with clipped bevels and a
// joined arrow neck. Geometry is computed in rope units (one rope width = 1)
// and cached for ropes at rest: on the RopeDrawing itself when the caller
// passes one, otherwise in a small keyed LRU (which also survives pans/zooms).
package com.creationix.monkeyfist.app.game

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.withTransform
import kotlin.math.atan2
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/** Lighten (amount > 0) or darken (amount < 0) a color, opaque, as rope-art.js shade(). */
fun shade(c: Color, amount: Float): Color {
    fun ch(x: Float): Int {
        val v = x * 255f
        return (if (amount < 0) v * (1 + amount) else v + (255 - v) * amount).roundToInt().coerceIn(0, 255)
    }
    return Color(ch(c.red), ch(c.green), ch(c.blue))
}

private const val RAD_TO_DEG = (180.0 / Math.PI).toFloat()

private fun lru(limit: Int) = object : LinkedHashMap<String, Any>(limit, .75f, true) {
    override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Any>?) = size > limit
}

private val ropeCache = lru(400)
private val tileCache = lru(240)

private fun normalized(points: List<Vec>, width: Double): List<Vec> {
    val o = points[0]
    return points.map { Vec((it.x - o.x) / width, (it.y - o.y) / width) }
}

private fun keyOf(prefix: String, pts: List<Vec>): String {
    val sb = StringBuilder(prefix.length + pts.size * 14).append(prefix)
    for (p in pts) {
        // toFixed(3) without String.format: round to thousandths.
        sb.append(Math.round(p.x * 1000)).append(',').append(Math.round(p.y * 1000)).append(';')
    }
    return sb.toString()
}

// ---------------------------------------------------------------- braid

private class RopeGeometry(val detail: Int, val line: Path, val braid: Array<Path>, val head: Array<Path>)

private fun polygon(path: Path, a: Vec, b: Vec, c: Vec, d: Vec) {
    path.moveTo(a.x.toFloat(), a.y.toFloat())
    path.lineTo(b.x.toFloat(), b.y.toFloat())
    path.lineTo(c.x.toFloat(), c.y.toFloat())
    path.lineTo(d.x.toFloat(), d.y.toFloat())
    path.close()
}

/** The braid stitches: three paths (base, highlight tracer, shadow tracer). */
private fun weave(at: (Double, Double) -> Vec, length: Double, detail: Int, offset: Double = 0.0, head: Boolean = false): Array<Path> {
    val paths = arrayOf(Path(), Path(), Path())
    if (detail == 0) return paths
    val rows = if (detail == 2) 4 else 2
    val pitch = if (detail == 2) .5 else .85
    val lane = 1.0 / rows
    val from = if (head) -.4 else 0.0
    val to = if (head) 1.15 else length
    val c0 = floor((from + offset) / pitch).toInt() - 1
    val c1 = ceil((to + offset) / pitch).toInt() + 1
    val r0 = if (head) -rows / 2 else 0
    val r1 = if (head) (rows * 1.5).toInt() else rows
    for (col in c0..c1) {
        for (row in r0 until r1) {
            val n = (row - (rows - 1) / 2.0) * lane
            val odd = row % 2 != 0
            val sign = if (odd) -1 else 1
            val s = col * pitch - offset + (if (odd) pitch / 2 else 0.0)
            val half = pitch * .38
            val skew = pitch * .18 * sign
            val tracer = ((col + row * 2) % 10 + 10) % 10
            val group = if (detail == 2 && tracer < 2) tracer + 1 else 0
            val lo = max(from, s - half)
            val hi = min(to, s + half)
            if (lo >= hi) continue
            polygon(
                paths[group],
                at(lo - skew, n - lane * .43), at(hi - skew, n - lane * .43),
                at(hi + skew, n + lane * .43), at(lo + skew, n + lane * .43),
            )
        }
    }
    return paths
}

private fun curvePath(curve: Curve): Path {
    val line = Path()
    line.moveTo(curve.x0.toFloat(), curve.y0.toFloat())
    for (s in curve.segments) {
        val n = s.end - s.start
        if (s.isArc) {
            val r = s.radius.toFloat()
            line.arcTo(
                Rect(s.cx.toFloat() - r, s.cy.toFloat() - r, s.cx.toFloat() + r, s.cy.toFloat() + r),
                (s.angle * RAD_TO_DEG).toFloat(), (s.sign * n / s.radius * RAD_TO_DEG).toFloat(), false,
            )
        } else {
            line.lineTo((s.ax + s.dx * n).toFloat(), (s.ay + s.dy * n).toFloat())
        }
    }
    return line
}

private fun buildRope(norm: List<Vec>, detail: Int): RopeGeometry {
    val curve = Curve.rounded(norm)
    return RopeGeometry(
        detail, curvePath(curve),
        weave({ s, n -> curve.at(s, n) }, curve.length, detail),
        weave({ x, y -> Vec(x, y) }, 0.0, detail, offset = curve.length, head = true),
    )
}

/** Painter scratch kept on a RopeDrawing: one slot per style. */
private class ArtSlot {
    var rope: RopeGeometry? = null
    var tiles: Path? = null
    var tilesHead: Vec? = null
}

private fun slot(owner: RopeDrawing?): ArtSlot? {
    if (owner == null) return null
    (owner.paintCache as? ArtSlot)?.let { return it }
    return ArtSlot().also { owner.paintCache = it }
}

private fun ropeGeometry(points: List<Vec>, width: Double, detail: Int, moving: Boolean, owner: RopeDrawing?): RopeGeometry {
    val slot = if (moving) null else slot(owner)
    // A finer braid serves a plain stroke too (strokes only use the line).
    slot?.rope?.let { if (it.detail == detail || detail == 0) return it }
    val norm = normalized(points, width)
    var g: RopeGeometry? = null
    if (!moving) {
        val key = keyOf("$detail/", norm)
        g = ropeCache[key] as RopeGeometry?
        if (g == null) {
            g = buildRope(norm, detail)
            ropeCache[key] = g
        }
    }
    if (g == null) g = buildRope(norm, detail)
    if (slot != null && (slot.rope == null || detail != 0)) slot.rope = g
    return g
}

private val triangle = Path().apply {
    moveTo(-.3f, -.77f); lineTo(1.1f, 0f); lineTo(-.3f, .77f); close()
}
private val wing = Path().apply {
    moveTo(-.3f, -.49f); lineTo(-.3f, -.77f); lineTo(1.1f, 0f); lineTo(-.3f, .77f); lineTo(-.3f, .49f)
}
private val volume = Brush.verticalGradient(
    0f to Color(0x25000000), .45f to Color(0x22ffffff), 1f to Color(0x30000000),
    startY = -.8f, endY = .8f,
)
private val strokeOuter = Stroke(1.15f, cap = StrokeCap.Round, join = StrokeJoin.Round)
private val strokeCord = Stroke(1f, cap = StrokeCap.Round, join = StrokeJoin.Round)
private val strokeSheen = Stroke(.28f, cap = StrokeCap.Round, join = StrokeJoin.Round)
private val strokeWing = Stroke(.13f, join = StrokeJoin.Round)
private val sheen = Color(0x20ffffff)

private fun DrawScope.ink(paths: Array<Path>, color: Color, alpha: Float) {
    drawPath(paths[0], shade(color, .12f), alpha)
    drawPath(paths[1], shade(color, .38f), alpha)
    drawPath(paths[2], shade(color, -.35f), alpha)
}

/**
 * A braided rope through [points] (screen dp), [width] dp wide, with an
 * arrowhead along [head] (a unit vector) at the last point. [owner] lets a
 * resting rope keep its geometry on its drawing.
 */
fun DrawScope.drawRope(
    points: List<Vec>, width: Double, color: Color, head: Vec?,
    moving: Boolean = false, alpha: Float = 1f, owner: RopeDrawing? = null,
) {
    if (points.size < 2) return
    // At Fit on mega maps, color and silhouette matter more than tiny stitches.
    val detail = if (width < 7) 0 else if (width < 14) 1 else 2
    val g = ropeGeometry(points, width, detail, moving, owner)
    val o = points[0]
    val w = width.toFloat()
    withTransform({
        translate(o.x.toFloat(), o.y.toFloat())
        scale(w, w, Offset.Zero)
    }) {
        drawPath(g.line, shade(color, -.55f), alpha, strokeOuter)
        drawPath(g.line, shade(color, -.12f), alpha, strokeCord)
        ink(g.braid, color, alpha)
        drawPath(g.line, sheen, alpha, strokeSheen)
    }
    if (head == null) return
    val tip = points[points.size - 1]
    withTransform({
        translate(tip.x.toFloat(), tip.y.toFloat())
        rotate(atan2(head.y, head.x).toFloat() * RAD_TO_DEG, Offset.Zero)
        scale(w, w, Offset.Zero)
    }) {
        drawPath(triangle, shade(color, -.12f), alpha)
        clipPath(triangle) { ink(g.head, color, alpha) }
        drawPath(triangle, volume, alpha)
        // Outline the wings, leaving the neck joined to the cord.
        drawPath(wing, shade(color, -.55f), alpha, strokeWing)
    }
}

/** A plain stroke along the rope's centerline (glows, flashes, waiting halos). */
fun DrawScope.strokeRope(
    points: List<Vec>, width: Double, strokeWidth: Double, color: Color,
    moving: Boolean = false, owner: RopeDrawing? = null,
) {
    if (points.size < 2) return
    val g = ropeGeometry(points, width, 0, moving, owner)
    val o = points[0]
    val w = width.toFloat()
    withTransform({
        translate(o.x.toFloat(), o.y.toFloat())
        scale(w, w, Offset.Zero)
    }) {
        drawPath(g.line, color, style = Stroke((strokeWidth / width).toFloat(), cap = StrokeCap.Round, join = StrokeJoin.Round))
    }
}

// ---------------------------------------------------------------- tiles

private class Line(input: List<Vec>) {
    val points = ArrayList<Vec>()
    val dx = ArrayList<Double>()
    val dy = ArrayList<Double>()
    val breaks = arrayListOf(0.0)

    init {
        for (p in input) {
            if (points.isEmpty() || hypot(p.x - points.last().x, p.y - points.last().y) > .0001) points.add(p)
        }
        for (i in 1 until points.size) {
            val ex = points[i].x - points[i - 1].x
            val ey = points[i].y - points[i - 1].y
            val n = hypot(ex, ey)
            dx.add(ex / n)
            dy.add(ey / n)
            breaks.add(breaks.last() + n)
        }
    }

    val length: Double get() = breaks.last()

    fun at(distance: Double): Vec {
        if (dx.isEmpty()) return points[0]
        var i = 0
        while (i < dx.size - 1 && breaks[i + 1] < distance) i++
        val d = distance - breaks[i]
        return Vec(points[i].x + dx[i] * d, points[i].y + dy[i] * d)
    }
}

private fun buildOutline(norm: List<Vec>, head: Vec?): Path {
    val line = Line(norm)
    var body = line
    val arrow = ArrayList<Vec>()
    if (head != null) {
        // Stop the shaft at the arrow's neck, even when the last segment is shorter
        // than the neck. One silhouette gives the join a single fill and no end-cap seam.
        val back = min(.3, line.length)
        val end = line.length - back
        val shaft = ArrayList<Vec>()
        for (i in line.points.indices) if (line.breaks[i] < end) shaft.add(line.points[i])
        shaft.add(line.at(end))
        body = Line(shaft)
        val tip = line.points.last()
        fun at(x: Double, y: Double) = Vec(tip.x + head.x * x - head.y * y, tip.y + head.y * x + head.x * y)
        arrow.add(at(-back, .5)); arrow.add(at(-back, .77)); arrow.add(at(1.1, 0.0))
        arrow.add(at(-back, -.77)); arrow.add(at(-back, -.5))
    }
    val left = ArrayList<Vec>()
    val right = ArrayList<Vec>()
    val limit = .5 / cos(Math.PI / 6)
    val n = body.dx.size
    if (n > 0) for (i in body.points.indices) {
        val p = body.points[i]
        val a = max(0, i - 1)
        val b = min(i, n - 1)
        val ix = body.dx[a]; val iy = body.dy[a]
        val ox = body.dx[b]; val oy = body.dy[b]
        val cross = ix * oy - iy * ox
        val dot = ix * ox + iy * oy
        for (sign in doubleArrayOf(1.0, -1.0)) {
            val side = if (sign == 1.0) left else right
            if (i > 0 && i < body.points.size - 1 && dot > -.999) {
                val scale = sign * .5 / (1 + dot)
                val miter = Vec(p.x - (iy + oy) * scale, p.y + (ix + ox) * scale)
                val reach = hypot(miter.x - p.x, miter.y - p.y)
                if (cross * sign > .001 || reach <= limit + .000001) {
                    side.add(miter)
                } else {
                    // Full corners at 60 degrees; sharper turns share the same reach from the grid dot.
                    val projection = .5 * sqrt((1 + dot) / 2)
                    val cut = (limit - projection) / (reach - projection)
                    for (k in 0..1) {
                        val ddx = if (k == 0) ix else ox
                        val ddy = if (k == 0) iy else oy
                        val ex = p.x - ddy * sign * .5
                        val ey = p.y + ddx * sign * .5
                        side.add(Vec(ex + (miter.x - ex) * cut, ey + (miter.y - ey) * cut))
                    }
                }
            } else {
                side.add(Vec(p.x - iy * sign * .5, p.y + ix * sign * .5))
                if (kotlin.math.abs(cross) > .001) side.add(Vec(p.x - oy * sign * .5, p.y + ox * sign * .5))
            }
        }
    }
    val border = ArrayList<Vec>(left.size + arrow.size + right.size)
    border.addAll(left); border.addAll(arrow); border.addAll(right.asReversed())
    val path = Path()
    if (border.isNotEmpty()) {
        path.moveTo(border[0].x.toFloat(), border[0].y.toFloat())
        for (k in 1 until border.size) path.lineTo(border[k].x.toFloat(), border[k].y.toFloat())
        path.close()
    }
    return path
}

private fun outline(points: List<Vec>, width: Double, head: Vec?, moving: Boolean, owner: RopeDrawing?): Path {
    val slot = if (moving) null else slot(owner)
    if (slot?.tiles != null && slot.tilesHead == head) return slot.tiles!!
    val norm = normalized(points, width)
    val path: Path
    if (!moving) {
        val hk = if (head == null) "no-head/" else "${Math.round(head.x * 1000)},${Math.round(head.y * 1000)}/"
        val key = keyOf(hk, norm)
        path = tileCache[key] as Path? ?: buildOutline(norm, head).also { tileCache[key] = it }
    } else {
        path = buildOutline(norm, head)
    }
    if (slot != null) {
        slot.tiles = path
        slot.tilesHead = head
    }
    return path
}

private val tileRim = Stroke(.11f, miter = 1.25f, join = StrokeJoin.Miter)
private val tileGlint = Stroke(.025f, miter = 1.25f, join = StrokeJoin.Miter)

fun DrawScope.drawTiles(
    points: List<Vec>, width: Double, color: Color, head: Vec?,
    moving: Boolean = false, alpha: Float = 1f, owner: RopeDrawing? = null,
) {
    if (points.size < 2 || width <= 0) return
    val path = outline(points, width, head, moving, owner)
    val o = points[0]
    val w = width.toFloat()
    val a = color.alpha * alpha
    val solid = color.copy(alpha = 1f)
    withTransform({
        translate(o.x.toFloat(), o.y.toFloat())
        scale(w, w, Offset.Zero)
    }) {
        drawPath(path, solid, a * .52f)
        drawPath(path, shade(solid, -.05f), a * .9f, tileRim)
        drawPath(path, Color.White, a * .42f, tileGlint)
    }
}

fun DrawScope.strokeTiles(
    points: List<Vec>, width: Double, strokeWidth: Double, color: Color,
    head: Vec?, moving: Boolean = false, owner: RopeDrawing? = null,
) {
    if (points.size < 2 || width <= 0) return
    val path = outline(points, width, head, moving, owner)
    val o = points[0]
    val w = width.toFloat()
    withTransform({
        translate(o.x.toFloat(), o.y.toFloat())
        scale(w, w, Offset.Zero)
    }) {
        drawPath(path, color, style = Stroke(max(.08, (strokeWidth - width) / width).toFloat(), miter = 1.25f, join = StrokeJoin.Miter))
    }
}
