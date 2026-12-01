// rope-art.js curve(), polyline() and trace(): a rope's centerline with true
// circular fillets at bends (or straight corners for Tiles), parametrized by
// length. Pure Kotlin, so the game layer can time and fold spring reflections
// along exactly the line the painter draws.
package com.creationix.monkeyfist.app.game

import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.min
import kotlin.math.sign
import kotlin.math.sin
import kotlin.math.tan

/** A point or vector in screen units (dp) or rope widths. */
data class Vec(val x: Double, val y: Double)

/** One piece of a centerline: a straight run, or an arc when [radius] > 0. */
class CurveSegment private constructor(
    // Straight: (ax, ay) + along * (dx, dy).
    val ax: Double, val ay: Double, val dx: Double, val dy: Double,
    // Arc: center (cx, cy), radius, start angle, and the turn's sign.
    val cx: Double, val cy: Double, val radius: Double, val angle: Double, val sign: Double,
    val start: Double, val end: Double,
) {
    val isArc: Boolean get() = radius > 0

    companion object {
        fun line(ax: Double, ay: Double, dx: Double, dy: Double, start: Double, end: Double) =
            CurveSegment(ax, ay, dx, dy, 0.0, 0.0, 0.0, 0.0, 0.0, start, end)

        fun arc(cx: Double, cy: Double, radius: Double, angle: Double, sign: Double, start: Double, end: Double) =
            CurveSegment(0.0, 0.0, 0.0, 0.0, cx, cy, radius, angle, sign, start, end)
    }
}

class Curve private constructor(
    val segments: List<CurveSegment>,
    val length: Double,
    val x0: Double,
    val y0: Double,
    /** Lengths at the polyline's corners (Tiles only). */
    val breaks: List<Double>? = null,
) {
    /** The point [s] along the line, offset [normal] to its left. */
    fun at(s: Double, normal: Double = 0.0): Vec {
        if (segments.isEmpty()) return Vec(x0, y0)
        var lo = 0
        var hi = segments.size - 1
        while (lo < hi) {
            val mid = (lo + hi) ushr 1
            if (segments[mid].end < s) lo = mid + 1 else hi = mid
        }
        val p = segments[lo]
        val along = s - p.start
        if (!p.isArc) return Vec(p.ax + along * p.dx - normal * p.dy, p.ay + along * p.dy + normal * p.dx)
        val angle = p.angle + p.sign * along / p.radius
        val radius = p.radius - p.sign * normal
        return Vec(p.cx + radius * cos(angle), p.cy + radius * sin(angle))
    }

    companion object {
        private fun distinct(input: List<Vec>): List<Vec> {
            val out = ArrayList<Vec>(input.size)
            for (p in input) if (out.isEmpty() || dist(p, out[out.size - 1]) > .0001) out.add(p)
            return out
        }

        private fun dist(a: Vec, b: Vec) = hypot(b.x - a.x, b.y - a.y)

        /** curve(): bends become circular fillets of the same radius on both grids. Points are in rope widths. */
        fun rounded(input: List<Vec>): Curve {
            val points = distinct(input)
            val segments = ArrayList<CurveSegment>()
            var length = 0.0
            var end = points[0]
            fun straight(b: Vec) {
                val n = dist(end, b)
                if (n > .0001) {
                    segments.add(CurveSegment.line(end.x, end.y, (b.x - end.x) / n, (b.y - end.y) / n, length, length + n))
                    length += n
                }
                end = b
            }
            for (i in 1 until points.size - 1) {
                val a = points[i - 1]
                val b = points[i]
                val c = points[i + 1]
                val before = dist(a, b)
                val after = dist(b, c)
                val ux = (b.x - a.x) / before
                val uy = (b.y - a.y) / before
                val vx = (c.x - b.x) / after
                val vy = (c.y - b.y) / after
                val turn = atan2(ux * vy - uy * vx, ux * vx + uy * vy)
                if (abs(turn) < .001) continue
                if (abs(turn) > Math.PI - .001) {
                    straight(b)
                    continue
                }
                // Short endpoint segments constrain the radius without overshooting them.
                val tangent = tan(abs(turn) / 2)
                val cut = min(.7 * tangent, min(before * .48, after * .48))
                val radius = cut / tangent
                val sign = sign(turn)
                val entry = Vec(b.x - ux * cut, b.y - uy * cut)
                val exit = Vec(b.x + vx * cut, b.y + vy * cut)
                straight(entry)
                val cx = entry.x - uy * sign * radius
                val cy = entry.y + ux * sign * radius
                val angle = atan2(entry.y - cy, entry.x - cx)
                val n = radius * abs(turn)
                segments.add(CurveSegment.arc(cx, cy, radius, angle, sign, length, length + n))
                length += n
                end = exit
            }
            straight(points[points.size - 1])
            return Curve(segments, length, points[0].x, points[0].y)
        }

        /** polyline(): straight runs between the points (the Tiles style). */
        fun polyline(input: List<Vec>): Curve {
            val points = distinct(input)
            val segments = ArrayList<CurveSegment>()
            val breaks = arrayListOf(0.0)
            var length = 0.0
            for (i in 1 until points.size) {
                val a = points[i - 1]
                val b = points[i]
                val n = dist(a, b)
                segments.add(CurveSegment.line(a.x, a.y, (b.x - a.x) / n, (b.y - a.y) / n, length, length + n))
                length += n
                breaks.add(length)
            }
            return Curve(segments, length, points[0].x, points[0].y, breaks)
        }
    }
}

/** trace(): the drawn centerline of screen [points] for a rope [width] units wide, sampled in screen units. */
class Trace(points: List<Vec>, private val width: Double, tiles: Boolean = false) {
    private val x = points[0].x
    private val y = points[0].y
    private val body: Curve = run {
        val normalized = points.map { Vec((it.x - x) / width, (it.y - y) / width) }
        if (tiles) Curve.polyline(normalized) else Curve.rounded(normalized)
    }

    val length: Double get() = body.length * width
    val breaks: List<Double>? get() = body.breaks?.map { it * width }

    fun at(s: Double, normal: Double = 0.0): Vec {
        val p = body.at(s / width, normal / width)
        return Vec(x + p.x * width, y + p.y * width)
    }
}
