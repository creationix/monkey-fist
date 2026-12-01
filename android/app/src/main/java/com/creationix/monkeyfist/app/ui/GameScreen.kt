// The puzzle (web #game): the board fills the screen and the controls float over
// its edges. Touches arrive as raw MotionEvents, so every finger is tracked on
// its own (web/input.js), and Android 13+ palm rejection (FLAG_CANCELED) cancels
// just that contact. The side edges are excluded from the Back gesture during play.
package com.creationix.monkeyfist.app.ui

import android.os.Build
import android.view.MotionEvent
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.mandatorySystemGestures
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.systemGestureExclusion
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.input.pointer.pointerInteropFilter
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.creationix.monkeyfist.app.AppModel
import com.creationix.monkeyfist.app.game.GameState
import com.creationix.monkeyfist.app.game.drawBoard
import com.creationix.monkeyfist.app.input.Camera
import com.creationix.monkeyfist.app.input.PointerKind
import com.creationix.monkeyfist.app.input.TouchInput
import com.creationix.monkeyfist.app.input.View
import com.creationix.monkeyfist.core.levelSpec
import kotlin.math.min

@Composable
fun GameScreen(model: AppModel) {
    val p = LocalPalette.current
    val g = model.game
    model.version
    var frame by remember { mutableIntStateOf(0) }
    BackHandler { model.showLevels() }

    // The frame clock: advance the puzzle every vsync, redraw only while something moves.
    LaunchedEffect(g) {
        if (g == null) return@LaunchedEffect
        var last = 0L
        var wasEnded = g.ended
        while (true) {
            withFrameNanos { t ->
                val dt = if (last == 0L) 0.0 else min(0.05, (t - last) / 1e9)
                last = t
                val busy = g.busy
                g.update(dt)
                if (busy) frame++
                if (g.ended != wasEnded) {
                    wasEnded = g.ended
                    model.touch()
                }
            }
        }
    }

    BoxWithConstraints(Modifier.fillMaxSize().drawBehind { drawRect(p.background(size.width, size.height)) }) {
        val density = LocalDensity.current.density
        val dir = LocalLayoutDirection.current
        // Hidden bars leave the cutout and the mandatory (Home) gesture area to keep clear of.
        val safe = WindowInsets.displayCutout.union(WindowInsets.mandatorySystemGestures).asPaddingValues()
        val padTop = safe.calculateTopPadding()
        val padBottom = safe.calculateBottomPadding()
        val padLeft = safe.calculateLeftPadding(dir)
        val padRight = safe.calculateRightPadding(dir)
        val wide = maxWidth > maxHeight * 1.2f
        val toolbarH = 64.dp
        val toolbarW = 76.dp
        // The bands of the screen the floating controls cover; the board fits between them.
        val bandTop = if (wide) padTop + 12.dp else padTop + 10.dp + 82.dp
        val bandBottom = if (wide) maxOf(padBottom, 12.dp) else maxOf(padBottom, 12.dp) + toolbarH + 10.dp
        val bandLeft = if (wide) padLeft + 16.dp + toolbarW else padLeft + 12.dp
        val bandRight = if (wide) padRight + 12.dp + 120.dp else padRight + 12.dp
        if (g != null) {
            SideEffect {
                g.resize(
                    maxWidth.value.toDouble(), maxHeight.value.toDouble(),
                    top = bandTop.value.toDouble(), bottom = bandBottom.value.toDouble(),
                    left = bandLeft.value.toDouble(), right = bandRight.value.toDouble(),
                )
            }
            Board(model, g, density, { frame++ }) { frame }
        }

        val hud = g == null || !(g.usedAuto && !g.ended)
        if (hud) {
            Heading(model, Modifier.padding(start = padLeft + 4.dp, top = padTop + 8.dp))
            Box(Modifier.align(Alignment.TopEnd).padding(end = padRight + 12.dp, top = padTop + 8.dp)) {
                RoundButton(Icon.GEAR, "Settings", tonal = true) { model.openSettings() }
            }
            if (g != null) {
                val score = Modifier.padding(start = padLeft + 24.dp, end = padRight + 24.dp, top = padTop + 66.dp)
                ScoreLine(g, if (wide) Modifier.align(Alignment.TopEnd).padding(end = padRight + 16.dp, top = padTop + 66.dp) else score)
                Toolbar(
                    model, g, { frame++ }, wide,
                    if (wide) Modifier.align(Alignment.CenterStart).padding(start = padLeft + 12.dp)
                    else Modifier.align(Alignment.BottomCenter).padding(bottom = maxOf(padBottom, 12.dp)),
                )
            }
        }
        if (model.loading) {
            Row(Modifier.align(Alignment.Center).semantics { liveRegion = LiveRegionMode.Polite }, verticalAlignment = Alignment.CenterVertically) {
                CircularProgressIndicator(Modifier.size(22.dp), color = p.accent, strokeWidth = 3.dp)
                Spacer(Modifier.width(10.dp))
                Text("Weaving your tangle…", color = p.muted)
            }
        }
        if (model.failed) {
            Column(Modifier.align(Alignment.Center), horizontalAlignment = Alignment.CenterHorizontally) {
                Text("This tangle could not be woven.", color = p.muted)
                TextButton({ model.showLevels() }) { Text("Levels", color = p.accent) }
            }
        }
        if (g != null && g.noticeTime > 0 && g.notice.isNotEmpty()) {
            Text(
                g.notice, color = p.text, fontSize = 14.sp,
                modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = bandBottom + 8.dp)
                    .background(p.raised, RoundedCornerShape(12.dp)).padding(horizontal = 14.dp, vertical = 8.dp)
                    .semantics { liveRegion = LiveRegionMode.Polite },
            )
        }
        val r = model.result
        AnimatedVisibility(r != null, enter = fadeIn(), exit = fadeOut()) {
            if (r != null) ResultCard(model, r)
        }
    }
}

@OptIn(ExperimentalComposeUiApi::class)
@Composable
private fun Board(model: AppModel, g: GameState, density: Float, redraw: () -> Unit, frame: () -> Int) {
    val hc = model.progress.highContrast
    val input = remember(g) {
        TouchInput(
            view = {
                View(g.width, g.height, g.zoomable, g.panX, g.panY, g.cameraCenterX, g.cameraCenterY)
            },
            camera = { Camera(g.zoom, g.camX, g.camY) },
            change = { c ->
                g.setCamera(c.zoom, c.x, c.y)
                redraw()
            },
            pick = { x, y, radius -> g.pick(x, y, radius) },
            tap = { i ->
                model.activity()
                g.tap(i)
                redraw()
                model.touch()
            },
        )
    }
    // A menu over the board drops every contact (as the web resets input).
    LaunchedEffect(model.settingsOpen, model.result) { input.reset() }
    val exclusionHeight = with(LocalDensity.current) { 200.dp.toPx() }
    val edge = with(LocalDensity.current) { 32.dp.toPx() }
    Canvas(
        Modifier.fillMaxSize()
            .semantics {
                contentDescription = "Rope puzzle. ${g.ropesLeft} ropes left. Tap a rope to slide it."
            }
            // Back is a side swipe on gesture navigation; keep it off the middle of each side
            // edge, where ropes are tapped and the board is dragged (Android caps this at 200 dp).
            .systemGestureExclusion { c ->
                val mid = c.size.height / 2f
                Rect(0f, mid - exclusionHeight / 2, edge, mid + exclusionHeight / 2)
            }
            .systemGestureExclusion { c ->
                val mid = c.size.height / 2f
                Rect(c.size.width - edge, mid - exclusionHeight / 2, c.size.width.toFloat(), mid + exclusionHeight / 2)
            }
            .pointerInteropFilter { e -> handle(input, e, density); true },
    ) {
        frame()
        withTransform({ scale(density, density, pivot = Offset.Zero) }) { drawBoard(g, hc) }
    }
}

private fun kindOf(e: MotionEvent, k: Int) = when (e.getToolType(k)) {
    MotionEvent.TOOL_TYPE_STYLUS, MotionEvent.TOOL_TYPE_ERASER -> PointerKind.PEN
    MotionEvent.TOOL_TYPE_MOUSE -> PointerKind.MOUSE
    else -> PointerKind.TOUCH
}

/** Feed one MotionEvent to the recognizer, pointer by pointer, in dp. */
private fun handle(input: TouchInput, e: MotionEvent, density: Float) {
    fun x(k: Int) = e.getX(k) / density.toDouble()
    fun y(k: Int) = e.getY(k) / density.toDouble()
    // Android 13+: a contact the system decided was a palm ends with FLAG_CANCELED.
    val canceled = Build.VERSION.SDK_INT >= 33 && (e.flags and MotionEvent.FLAG_CANCELED) != 0
    when (e.actionMasked) {
        MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> {
            val k = e.actionIndex
            input.down(e.getPointerId(k), x(k), y(k), kindOf(e, k))
        }
        MotionEvent.ACTION_MOVE -> for (k in 0 until e.pointerCount) input.move(e.getPointerId(k), x(k), y(k))
        MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> {
            val k = e.actionIndex
            if (canceled) input.cancel(e.getPointerId(k)) else input.up(e.getPointerId(k), x(k), y(k))
        }
        MotionEvent.ACTION_CANCEL -> for (k in 0 until e.pointerCount) input.cancel(e.getPointerId(k))
    }
}

@Composable
private fun Heading(model: AppModel, modifier: Modifier) {
    val p = LocalPalette.current
    val i = model.index
    val hex = remember(model.opts, i) { levelSpec(model.opts, i).hex }
    Row(modifier, verticalAlignment = Alignment.CenterVertically) {
        RoundButton(Icon.BACK, "Levels") { model.showLevels() }
        Column(Modifier.padding(start = 2.dp).semantics(mergeDescendants = true) { heading() }) {
            Row(verticalAlignment = Alignment.Bottom) {
                Text("Level ${i + 1}", fontSize = 20.sp, fontWeight = FontWeight.Bold)
                Text(" / ${model.opts.count}", fontSize = 13.sp, color = p.muted, modifier = Modifier.padding(bottom = 2.dp))
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                LineIcon(if (hex) Icon.HEX else Icon.SQUARE, p.muted, 13.dp, 2.4f)
                Spacer(Modifier.width(5.dp))
                Text(
                    (if (hex) "Hex · " else "Square · ") + if (model.opts.journey) "Chapter ${i / 10 + 1}" else "Custom set",
                    fontSize = 12.sp, color = p.muted,
                )
            }
        }
    }
}

@Composable
private fun ScoreLine(g: GameState, modifier: Modifier) {
    val p = LocalPalette.current
    Row(modifier.semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Text("${g.taps} ${if (g.taps == 1) "tap" else "taps"}", color = p.accent, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        Text("Par ${g.par}", color = p.muted, fontSize = 13.sp)
        Text("${g.ropesLeft} ${if (g.ropesLeft == 1) "rope left" else "ropes left"}", color = p.muted, fontSize = 13.sp)
    }
}

@Composable
private fun Toolbar(model: AppModel, g: GameState, redraw: () -> Unit, vertical: Boolean, modifier: Modifier) {
    val p = LocalPalette.current
    val after = { redraw(); model.activity(); model.touch() }
    val buttons: List<@Composable () -> Unit> = listOfNotNull(
        { Tool(Icon.UNDO, "Undo", "${g.undos}", "Undo, costs one tap, ${g.undos} left", g.canUndo) { g.undo(); after() } },
        { Tool(Icon.HINT, "Hint", "+2", "Hint, costs two taps", g.canHint) { g.showHint(); after() } },
        { Tool(Icon.SOLVE, "Solve", "0★", "Auto-solve this level for zero stars", g.canAutoSolve) { g.autoSolve(); after() } },
        { Tool(Icon.RESTART, "Restart", null, "Restart this level", true) { model.restart() } },
        if (g.zoomable && g.zoom > 1.01) ({ Tool(Icon.FIT, "Fit", null, "Fit the board to the screen", true) { g.fitView(); after() } }) else null,
    )
    val shape = RoundedCornerShape(20.dp)
    val panel = modifier.background(p.surface.copy(alpha = 0.92f), shape).border(1.dp, p.line, shape).padding(4.dp)
    if (vertical) Column(panel) { buttons.forEach { it() } } else Row(panel) { buttons.forEach { it() } }
}

@Composable
private fun Tool(icon: Icon, label: String, badge: String?, description: String, enabled: Boolean, onClick: () -> Unit) {
    val p = LocalPalette.current
    Column(
        Modifier.size(66.dp, 60.dp).clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .semantics(mergeDescendants = true) {
                contentDescription = description
                if (!enabled) stateDescription = "Unavailable"
            }
            .alpha(if (enabled) 1f else 0.35f),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        LineIcon(icon, p.text, 22.dp)
        Row {
            Text(label, fontSize = 11.sp, color = p.text)
            if (badge != null) Text(" $badge", fontSize = 11.sp, color = p.accent, fontWeight = FontWeight.Bold)
        }
    }
}

@Composable
private fun ResultCard(model: AppModel, r: com.creationix.monkeyfist.app.Result) {
    val p = LocalPalette.current
    Box(
        Modifier.fillMaxSize().background(if (model.progress.highContrast) Color(0xCC000000) else Color(0xBB04131D))
            .pointerInput(Unit) { detectTapGestures { } }, // the card is modal: nothing reaches the board
        contentAlignment = Alignment.Center,
    ) {
        Column(
            Modifier.widthIn(max = 340.dp).fillMaxWidth().padding(24.dp)
                .background(p.surface, RoundedCornerShape(24.dp)).border(1.dp, p.line, RoundedCornerShape(24.dp))
                .padding(24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text("KNOT CLEARED", color = p.accent, fontSize = 10.sp, fontWeight = FontWeight.Bold, letterSpacing = 2.sp)
            Text(if (r.stars > 0) "Untangled!" else "Solved", fontSize = 26.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
            Row(Modifier.semantics(mergeDescendants = true) { contentDescription = "${r.stars} out of 3 stars" }) {
                Text("★".repeat(r.stars), color = p.accent, fontSize = 38.sp)
                Text("★".repeat(3 - r.stars), color = p.line, fontSize = 38.sp)
            }
            Text(r.text, color = p.muted)
            if (r.unlocked.isNotEmpty()) Text(r.unlocked, color = p.accent, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(6.dp))
            if (r.hasNext) {
                Button(
                    { model.next() }, Modifier.fillMaxWidth(), shape = RoundedCornerShape(14.dp),
                    colors = ButtonDefaults.buttonColors(containerColor = p.accent, contentColor = p.onAccent),
                ) { Text("Next level →", fontWeight = FontWeight.Bold) }
            }
            OutlinedButton({ model.restart() }, Modifier.fillMaxWidth(), shape = RoundedCornerShape(14.dp)) { Text("Play again", color = p.text) }
            TextButton({ model.showLevels() }) { Text("Levels", color = p.muted) }
        }
    }
}
