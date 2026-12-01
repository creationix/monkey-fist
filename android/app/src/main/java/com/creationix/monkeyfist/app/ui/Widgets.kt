// Small shared pieces: the web game's line icons (drawn from the same SVG paths),
// segmented choices and round icon buttons.
package com.creationix.monkeyfist.app.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.IconButton
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** The SVG symbols of web/index.html (24 × 24, stroked). Circles and rects are written as paths. */
enum class Icon(val d: String) {
    BACK("M19 12H5m6-6-6 6 6 6"),
    GEAR("M19.1 10.5 21.5 10.8 21.5 13.2 19.1 13.5 18.1 16 19.6 17.9 17.9 19.6 16 18.1 13.5 19.1 13.2 21.5 10.8 21.5 10.5 19.1 8 18.1 6.1 19.6 4.4 17.9 5.9 16 4.9 13.5 2.5 13.2 2.5 10.8 4.9 10.5 5.9 8 4.4 6.1 6.1 4.4 8 5.9 10.5 4.9 10.8 2.5 13.2 2.5 13.5 4.9 16 5.9 17.9 4.4 19.6 6.1 18.1 8Z M15 12a3 3 0 1 1-6 0a3 3 0 1 1 6 0"),
    UNDO("m9 4-6 6 6 6M3 10h11a6 6 0 0 1 0 12"),
    HINT("M9 20h6M9 17c0-3-4-4-4-8a7 7 0 0 1 14 0c0 4-4 5-4 8Z"),
    SOLVE("m3 5 8 7-8 7ZM13 5l8 7-8 7Z"),
    RESTART("M19 8a8 8 0 1 0 1 7M19 3v5h-5"),
    FIT("M4 9V4h5m6 0h5v5m0 6v5h-5m-6 0H4v-5M9.5 8.5h5a1 1 0 0 1 1 1v5a1 1 0 0 1-1 1h-5a1 1 0 0 1-1-1v-5a1 1 0 0 1 1-1Z"),
    PLAY("M8 5v14l11-7Z"),
    LOCK("M7 11h10a2 2 0 0 1 2 2v6a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2v-6a2 2 0 0 1 2-2ZM8 11V7a4 4 0 0 1 8 0v4"),
    SQUARE("M6.5 5h11a1.5 1.5 0 0 1 1.5 1.5v11a1.5 1.5 0 0 1-1.5 1.5h-11A1.5 1.5 0 0 1 5 17.5v-11A1.5 1.5 0 0 1 6.5 5Z"),
    HEX("M12 3.5 19.4 7.75v8.5L12 20.5l-7.4-4.25v-8.5Z"),
    SOUND("M4 9v6h4l5 4V5L8 9ZM16.5 9a4 4 0 0 1 0 6M19 6.5a8 8 0 0 1 0 11"),
    MUSIC("M9 18V5l11-2v13M9 18a3 3 0 1 1-6 0a3 3 0 1 1 6 0M20 16a3 3 0 1 1-6 0a3 3 0 1 1 6 0"),
    SPEED("m12 14 4.5-4.5M3.5 18a9 9 0 1 1 17 0"),
    STYLE("m12 3 9 5-9 5-9-5ZM3 13l9 5 9-5"),
}

@Composable
fun LineIcon(icon: Icon, color: Color, size: Dp = 24.dp, stroke: Float = 2f, modifier: Modifier = Modifier) {
    val path = remember(icon) { PathParser().parsePathString(icon.d).toPath() }
    Canvas(modifier.size(size)) {
        val k = this.size.minDimension / 24f
        scale(k, pivot = androidx.compose.ui.geometry.Offset.Zero) {
            drawPath(path, color, style = Stroke(width = stroke, cap = StrokeCap.Round, join = StrokeJoin.Round))
        }
    }
}

/** A round icon button with a TalkBack label (web `.icon` / `.icon.tonal`). */
@Composable
fun RoundButton(icon: Icon, label: String, tonal: Boolean = false, onClick: () -> Unit) {
    val p = LocalPalette.current
    val m = Modifier.size(48.dp).semantics { contentDescription = label }
    if (tonal) {
        FilledTonalIconButton(onClick, m, colors = IconButtonDefaults.filledTonalIconButtonColors(containerColor = p.tonal)) {
            LineIcon(icon, p.text)
        }
    } else {
        IconButton(onClick, m) { LineIcon(icon, p.text) }
    }
}

/** A row of mutually exclusive choices (web `.segmented`). */
@Composable
fun <T> Segmented(options: List<Pair<T, String>>, selected: T, onSelect: (T) -> Unit, modifier: Modifier = Modifier) {
    val p = LocalPalette.current
    SingleChoiceSegmentedButtonRow(modifier.fillMaxWidth()) {
        options.forEachIndexed { k, (value, label) ->
            SegmentedButton(
                selected = value == selected,
                onClick = { onSelect(value) },
                shape = SegmentedButtonDefaults.itemShape(k, options.size),
                colors = SegmentedButtonDefaults.colors(
                    activeContainerColor = p.accent, activeContentColor = p.onAccent,
                    inactiveContainerColor = p.field, inactiveContentColor = p.text,
                ),
                icon = {},
            ) { Text(label) }
        }
    }
}
