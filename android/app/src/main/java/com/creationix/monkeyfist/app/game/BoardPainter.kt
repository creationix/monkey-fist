// Draws a GameState in Compose, following app.js (via flutter board_painter.dart):
// the board panel and grid, glass mirrors in cord-bound frames, copper spring
// spinners, braided (or Tiles) ropes with arrowheads, hint glows, bump and
// waiting feedback, frozen ropes darkened, feature fades and the outro fade.
// Everything is in dp: call inside a density scale transform.
package com.creationix.monkeyfist.app.game

import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.withTransform
import com.creationix.monkeyfist.core.Pt
import com.creationix.monkeyfist.core.hexDq
import com.creationix.monkeyfist.core.hexDr
import com.creationix.monkeyfist.core.hexInside
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

val ropePalette = listOf(
    Color(0xff37d5ac), Color(0xfff9bd4a), Color(0xffa987f5), Color(0xfff785ac), Color(0xff58b7ef),
    Color(0xfff7a251), Color(0xffe8dca1), Color(0xfff46f73), Color(0xff73d677),
)

private const val DEG = (180.0 / PI).toFloat()

private fun ropeColor(g: GameState, i: Int): Color {
    val base = ropePalette[i % ropePalette.size]
    if (i !in g.frozen || g.moves.containsKey(i)) return base
    return Color(base.red * .45f, base.green * .45f, base.blue * .45f)
}

private fun Vec.offset() = Offset(x.toFloat(), y.toFloat())

// Per-view caches (the painter runs on the UI thread only).
private object PaintCache {
    var gridFor: GameState? = null
    var gridKey = DoubleArray(4)
    var lines = Path()
    var dots = Path()
    var gearScale = -1.0
    var gear = Path()
    var gearHoled = Path()
    var coil = Path()
}

/** Draw the whole board of [state] in dp. [highContrast] is the web "oled" option. */
fun DrawScope.drawBoard(state: GameState, highContrast: Boolean) {
    val g = state
    val s = g.scale
    val px = g.panelX().toFloat()
    val py = g.panelY().toFloat()
    val pw = g.panelW().toFloat()
    val ph = g.panelH().toFloat()
    val radius = min(22.0, s * .4).toFloat()
    val board = RoundRect(px, py, px + pw, py + ph, CornerRadius(radius, radius))
    val panel = Path().apply { addRoundRect(board) }
    drawPath(
        panel,
        Brush.verticalGradient(
            if (highContrast) listOf(Color(0x04ffffff), Color(0x02ffffff)) else listOf(Color(0x0cffffff), Color(0x06ffffff)),
            startY = py, endY = py + ph,
        ),
    )
    drawPath(panel, Color(0x14ffffff), style = Stroke(1.5f))
    clipPath(panel) {
        grid(g, highContrast)
        mirrors(g)
        for (p in g.board.springs) spring(g, p)
        for (i in g.paths.indices) if (!g.moves.containsKey(i) && g.paths[i] != null) rope(g, i)
    }
    // Moving ropes are drawn unclipped so departures stay visible off the board.
    for (i in g.moves.keys) rope(g, i)
    // Accepted taps flash the rope as it appears, over everything else.
    for ((i, remaining) in g.activations) flash(g, i, (.28 * min(1.0, remaining / .18)).toFloat())
}

/** Fade a mirror or spring that no rope can reach any more. */
private inline fun DrawScope.faded(g: GameState, cell: Pt, opacity: Double, block: DrawScope.() -> Unit) {
    if (opacity <= 0) return
    if (opacity >= 1) {
        block()
        return
    }
    val c = g.screen(cell)
    val r = g.scale * .75
    val canvas = drawContext.canvas
    canvas.saveLayer(
        Rect((c.x - r).toFloat(), (c.y - r).toFloat(), (c.x + r).toFloat(), (c.y + r).toFloat()),
        Paint().apply { alpha = opacity.toFloat() },
    )
    block()
    canvas.restore()
}

private fun DrawScope.grid(g: GameState, hc: Boolean) {
    val s = g.scale
    val c = PaintCache
    if (c.gridFor !== g || c.gridKey[0] != g.ox || c.gridKey[1] != g.oy || c.gridKey[2] != s || c.gridKey[3] != (if (g.rotated) 1.0 else 0.0)) {
        c.gridFor = g
        c.gridKey = doubleArrayOf(g.ox, g.oy, s, if (g.rotated) 1.0 else 0.0)
        val b = g.board
        val lines = Path()
        val dots = Path()
        val r = max(1.2, s * .035).toFloat()
        val dirs = if (b.hex) arrayOf(intArrayOf(1, 0), intArrayOf(0, 1), intArrayOf(-1, 1)) else arrayOf(intArrayOf(1, 0), intArrayOf(0, 1))
        for (p in g.cells) {
            val at = g.screen(p).offset()
            dots.addOval(Rect(at, r))
            // One half of the directions draws each valid neighbor link exactly once.
            for (d in dirs) {
                val n = Pt(p.q + d[0], p.r + d[1])
                val inside = if (b.hex) hexInside(b.w, b.h, n) else n.q >= 0 && n.r >= 0 && n.q < b.w && n.r < b.h
                if (inside) {
                    val to = g.screen(n)
                    lines.moveTo(at.x, at.y)
                    lines.lineTo(to.x.toFloat(), to.y.toFloat())
                }
            }
        }
        c.lines = lines
        c.dots = dots
    }
    // The cleared board fades out after Solve.
    val fade = g.gridOpacity.toFloat()
    if (fade <= 0) return
    drawPath(c.lines, Color(0xffb3d7d9), (if (hc) .25f else .075f) * fade, Stroke(max(.6, min(1.0, s * .025)).toFloat()))
    drawPath(c.dots, Color(0xffb3d7d9), (if (hc) .36f else .11f) * fade)
}

private val mirrorBack = Color(0xff091e27)
private val mirrorFrame = Color(0xff766f58)
private val mirrorCord = Color(0xffb4a17c)
private val mirrorCordLight = Color(0x88dcc49a)

private fun DrawScope.mirrors(g: GameState) {
    val s = g.scale
    val sf = s.toFloat()
    for (m in g.board.mirrors) {
        faded(g, m.cell, g.featureOpacity(m.cell)) {
            val dq: Double
            val dr: Double
            if (g.board.hex) {
                dq = hexDq[m.kind].toDouble(); dr = hexDr[m.kind].toDouble()
            } else {
                dq = 1.0; dr = if (m.kind == 0) -1.0 else 1.0
            }
            val a = g.screenAt(m.cell.q - dq * .37, m.cell.r - dr * .37)
            val b = g.screenAt(m.cell.q + dq * .37, m.cell.r + dr * .37)
            val length = hypot(b.x - a.x, b.y - a.y).toFloat()
            withTransform({
                translate(((a.x + b.x) / 2).toFloat(), ((a.y + b.y) / 2).toFloat())
                rotate(atan2(b.y - a.y, b.x - a.x).toFloat() * DEG, Offset.Zero)
            }) {
                if (g.tiles) {
                    val tl = Offset(-length / 2, -sf * .08f)
                    val size = androidx.compose.ui.geometry.Size(length, sf * .16f)
                    drawRect(Color(0x668edce0), tl, size)
                    drawRect(Color(0xe69ad7d4), tl, size, style = Stroke(sf * .03f, join = StrokeJoin.Bevel))
                } else {
                    val l = Offset(-length / 2, 0f)
                    val r = Offset(length / 2, 0f)
                    drawLine(mirrorBack, l, r, sf * .22f, StrokeCap.Round)
                    drawLine(mirrorFrame, l, r, sf * .17f, StrokeCap.Round)
                    drawLine(
                        Brush.verticalGradient(
                            0f to Color(0xff688c87), .45f to Color(0xffa1b7a5), 1f to Color(0xff517d7d),
                            startY = -sf * .06f, endY = sf * .06f,
                        ),
                        l, r, sf * .105f, StrokeCap.Round,
                    )
                    for (sign in intArrayOf(-1, 1)) {
                        val x = sign * (length / 2 - sf * .035f)
                        drawLine(mirrorCord, Offset(x - sf * .04f, -sf * .06f), Offset(x + sf * .04f, sf * .06f), sf * .055f, StrokeCap.Round)
                        if (s > 24) {
                            drawLine(mirrorCordLight, Offset(x - sf * .06f, -sf * .02f), Offset(x + sf * .02f, sf * .07f), sf * .018f, StrokeCap.Round)
                        }
                    }
                }
            }
        }
    }
}

private fun gearPath(s: Double, hole: Boolean): Path {
    val gear = Path()
    for (i in 0 until 32) {
        val angle = i * PI / 16
        val radius = s * (if (i % 4 < 2) .36 else .285)
        val x = (cos(angle) * radius).toFloat()
        val y = (sin(angle) * radius).toFloat()
        if (i == 0) gear.moveTo(x, y) else gear.lineTo(x, y)
    }
    gear.close()
    if (hole) {
        gear.addOval(Rect(Offset.Zero, (s * .245).toFloat()))
        gear.fillType = PathFillType.EvenOdd
    }
    return gear
}

private fun springPaths(s: Double) {
    val c = PaintCache
    if (c.gearScale == s) return
    c.gearScale = s
    c.gear = gearPath(s, false)
    c.gearHoled = gearPath(s, true)
    val coil = Path()
    var t = 0.0
    while (t <= PI * 5) {
        val r = s * (.035 + .0115 * t)
        val x = (cos(t) * r).toFloat()
        val y = (sin(t) * r).toFloat()
        if (t == 0.0) coil.moveTo(x, y) else coil.lineTo(x, y)
        t += .14
    }
    c.coil = coil
}

private val rimPoints = List(25) { i -> Vec(cos(i * PI / 12), sin(i * PI / 12)) }

private fun DrawScope.spring(g: GameState, spring: Pt) {
    faded(g, spring, g.featureOpacity(spring)) {
        springPaths(g.scale)
        if (g.tiles) tileSpring(g, spring) else ropeSpring(g, spring)
    }
}

private fun DrawScope.ropeSpring(g: GameState, spring: Pt) {
    val s = g.scale
    val sf = s.toFloat()
    val p = g.screen(spring)
    val c = PaintCache
    withTransform({ translate(p.x.toFloat(), p.y.toFloat()) }) {
        drawCircle(Color(0x55000000), sf * .34f, Offset(0f, sf * .025f))
        drawCircle(
            Brush.radialGradient(listOf(Color(0xff6c5138), Color(0xff2d3029)), Offset(-sf * .1f, -sf * .12f), sf * .3f),
            sf * .3f, Offset.Zero,
        )
        // Rotate the braided rim with the coil so the spin stays visible even
        // while the rope covers the center of the spring.
        withTransform({ rotate(g.springRotation(spring).toFloat() * DEG, Offset.Zero) }) {
            drawPath(c.gearHoled, Color(0xff887349))
            drawPath(c.gearHoled, Color(0xffd6ba7a), style = Stroke(sf * .025f, join = StrokeJoin.Bevel))
            val k = s * .285
            drawRope(rimPoints.map { Vec(it.x * k, it.y * k) }, s * .085, Color(0xffb69b6c), null)
            drawPath(c.coil, Color(0xff211e1a), style = Stroke(sf * .09f, cap = StrokeCap.Round))
            drawPath(
                c.coil,
                Brush.linearGradient(
                    0f to Color(0xffefc78b), .45f to Color(0xffce9454), 1f to Color(0xff94603c),
                    start = Offset(-sf * .2f, -sf * .2f), end = Offset(sf * .2f, sf * .2f),
                ),
                style = Stroke(sf * .058f, cap = StrokeCap.Round),
            )
            withTransform({ translate(-sf * .008f, -sf * .012f) }) {
                drawPath(c.coil, Color(0x66ffe0aa), style = Stroke(sf * .016f, cap = StrokeCap.Round))
            }
        }
    }
}

private fun DrawScope.tileSpring(g: GameState, spring: Pt) {
    val sf = g.scale.toFloat()
    val p = g.screen(spring)
    val c = PaintCache
    withTransform({
        translate(p.x.toFloat(), p.y.toFloat())
        rotate(g.springRotation(spring).toFloat() * DEG, Offset.Zero)
    }) {
        drawPath(c.gear, Color(0x61ffc169))
        drawPath(c.gear, Color(0xe6f4bf78), style = Stroke(sf * .035f, join = StrokeJoin.Bevel))
        drawPath(c.gear, Color(0x4dfff4cf), style = Stroke(sf * .01f, join = StrokeJoin.Bevel))
        val symbol = Path().apply {
            moveTo(-sf * .14f, sf * .11f); lineTo(-sf * .14f, -sf * .11f); lineTo(sf * .14f, -sf * .11f); lineTo(sf * .14f, sf * .07f)
            moveTo(sf * .065f, sf * .015f); lineTo(sf * .14f, sf * .12f); lineTo(sf * .215f, sf * .015f)
        }
        drawPath(symbol, Color(0xd9ffd293), style = Stroke(sf * .038f, join = StrokeJoin.Bevel))
    }
}

private val waitingHalo = Color(0x33fff1b4)
private val hintColor = Color(0xfffff1b4)
private val hintGlow = Color(0xfffff0b0)
private val flashColor = Color(0xfffff8dc)

private fun DrawScope.rope(g: GameState, i: Int) {
    val s = g.scale
    val d = g.drawing(i) ?: return
    val points = d.points
    if (points.size < 2) return
    var minX = Double.POSITIVE_INFINITY
    var maxX = Double.NEGATIVE_INFINITY
    var minY = Double.POSITIVE_INFINITY
    var maxY = Double.NEGATIVE_INFINITY
    for (p in points) {
        minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y)
    }
    if (maxX < -s || minX > g.width + s || maxY < -s || minY > g.height + s) return
    val move = g.moves[i]
    val h = d.head
    val owner = if (move == null || move.waiting) d else null
    if (move != null && move.waiting) stroke(g, points, s * .4, s * .51, waitingHalo, h, false, owner)
    var tx = 0f
    var ty = 0f
    if (g.bump == i) {
        val t = sin(g.bumpTime / .25 * PI) * .1 * s
        tx = (h.x * t).toFloat()
        ty = (h.y * t).toFloat()
    }
    withTransform({ translate(tx, ty) }) {
        // Texture coordinates start at the moving tail; the weave moves with the rope.
        val moving = move != null && !move.waiting
        if (g.hint == i) {
            val pulse = if (g.reducedMotion) .5 else .5 + .5 * sin(g.clock * 7)
            // A soft glow (canvas shadowBlur on the web): widening translucent strokes.
            val blur = s * (.12 + .07 * pulse)
            val core = s * .56 + s * .2 * pulse
            for (k in 3 downTo 1) {
                stroke(g, points, s * .4, core + blur * k * .7, hintGlow.copy(alpha = .13f), h, moving, null)
            }
            stroke(g, points, s * .4, s * .56, hintColor, h, moving, null)
            if (!g.tiles) arrow(points[points.size - 1], h, s, s * .09, hintColor)
        }
        val color = ropeColor(g, i)
        val fold = d.foldIndex
        if (fold > 0 && fold < points.size - 1) {
            // Paint the whole returning strand over the outgoing one, arrowhead on top.
            art(g, points.subList(0, fold + 1), s * .4, color, null, moving, null)
            art(g, points.subList(fold, points.size), s * .4, color, h, moving, null)
        } else {
            art(g, points, s * .4, color, h, moving, owner)
        }
    }
}

private fun DrawScope.flash(g: GameState, i: Int, alpha: Float) {
    val d = g.drawing(i) ?: return
    if (d.points.size < 2) return
    val s = g.scale
    val move = g.moves[i]
    val color = flashColor.copy(alpha = alpha)
    stroke(g, d.points, s * .4, s * .43, color, d.head, move != null && !move.waiting, null)
    if (!g.tiles) arrow(d.points[d.points.size - 1], d.head, s, 0.0, color, half = s * .308)
}

private fun DrawScope.art(g: GameState, points: List<Vec>, width: Double, color: Color, head: Vec?, moving: Boolean, owner: RopeDrawing?) {
    if (g.tiles) drawTiles(points, width, color, head, moving, owner = owner)
    else drawRope(points, width, color, head, moving, owner = owner)
}

private fun DrawScope.stroke(
    g: GameState, points: List<Vec>, width: Double, strokeWidth: Double, color: Color, head: Vec,
    moving: Boolean, owner: RopeDrawing?,
) {
    if (g.tiles) strokeTiles(points, width, strokeWidth, color, head, moving, owner)
    else strokeRope(points, width, strokeWidth, color, moving, owner)
}

private fun DrawScope.arrow(tip: Vec, d: Vec, s: Double, grow: Double, fill: Color, half: Double = s * .32 + grow) {
    val reach = s * .44 + grow
    val back = s * .12
    val path = Path().apply {
        moveTo((tip.x + d.x * reach).toFloat(), (tip.y + d.y * reach).toFloat())
        lineTo((tip.x - d.x * back - d.y * half).toFloat(), (tip.y - d.y * back + d.x * half).toFloat())
        lineTo((tip.x - d.x * back + d.y * half).toFloat(), (tip.y - d.y * back - d.x * half).toFloat())
        close()
    }
    drawPath(path, fill)
}
