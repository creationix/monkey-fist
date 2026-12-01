// The Levels page (web #chooser): Journey or Custom, the set's stars, Play or
// Continue, Custom options, and the level buttons grouped in chapters of ten.
package com.creationix.monkeyfist.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RangeSlider
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.creationix.monkeyfist.app.AppModel
import com.creationix.monkeyfist.core.SetOpts
import com.creationix.monkeyfist.core.customSet
import com.creationix.monkeyfist.core.journeyOpts
import com.creationix.monkeyfist.core.levelSpec
import com.creationix.monkeyfist.core.parseCode
import com.creationix.monkeyfist.core.setCode
import kotlin.math.roundToInt

private sealed interface Row0
private data class Heading(val first: Int) : Row0
private data class LevelItem(val index: Int) : Row0

@Composable
fun LevelsScreen(model: AppModel) {
    val p = LocalPalette.current
    model.version
    val draft = model.draft
    val journey = draft.journey
    val code = setCode(draft)
    val scores = model.progress.scoresFor(code)
    val available = model.progress.availableFor(draft)
    val insets = WindowInsets.safeDrawing.asPaddingValues()
    val dir = LocalLayoutDirection.current
    val items = remember(draft.count) {
        buildList<Row0> {
            for (i in 0 until draft.count) {
                if (i % 10 == 0) add(Heading(i))
                add(LevelItem(i))
            }
        }
    }
    Box(Modifier.fillMaxSize().drawBehind { drawRect(p.background(size.width, size.height)) }, contentAlignment = Alignment.TopCenter) {
        LazyVerticalGrid(
            GridCells.Adaptive(64.dp),
            modifier = Modifier.fillMaxHeight().widthIn(max = 840.dp).fillMaxWidth(),
            contentPadding = PaddingValues(
                start = insets.calculateStartPadding(dir) + 18.dp, end = insets.calculateEndPadding(dir) + 18.dp,
                top = insets.calculateTopPadding() + 10.dp, bottom = insets.calculateBottomPadding() + 24.dp,
            ),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            item(span = { GridItemSpan(maxLineSpan) }) { Header(model, draft, scores.values.sumOf { it.stars }) }
            itemsIndexed(items, span = { _, it -> if (it is Heading) GridItemSpan(maxLineSpan) else GridItemSpan(1) }) { _, it ->
                when (it) {
                    is Heading -> ChapterHeading(journey, it.first, draft.count, available)
                    is LevelItem -> LevelButton(model, draft, it.index, scores[it.index]?.stars, it.index < available)
                }
            }
            item(span = { GridItemSpan(maxLineSpan) }) {
                Text("Tap to slide. Mirrors turn. Springs reverse.", color = p.muted, fontSize = 13.sp, modifier = Modifier.padding(vertical = 16.dp))
            }
        }
    }
}

@Composable
private fun Header(model: AppModel, draft: SetOpts, stars: Int) {
    val p = LocalPalette.current
    val journey = draft.journey
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text("Monkey Fist", fontSize = 26.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
                val grid = mapOf("M" to "square + hex", "S" to "square", "H" to "hex")[draft.grid]
                Text(
                    if (journey) "120 tangles · square + hex" else "${draft.count} tangles · ${draft.w} × ${draft.h} · $grid",
                    color = p.muted, fontSize = 13.sp,
                )
            }
            RoundButton(Icon.GEAR, "Settings", tonal = true) { model.openSettings() }
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Tab("Journey", "120 levels", journey, Modifier.weight(1f)) { model.chooseSet(journeyOpts) }
            Tab("Custom", "Make it yours", !journey, Modifier.weight(1f)) { model.chooseCustom() }
        }
        Card {
            run {
                Row {
                    Text("Your progress", fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                    Text("$stars / ${draft.count * 3} ★", color = p.accent)
                }
                Box(Modifier.fillMaxWidth().height(8.dp).background(p.field, RoundedCornerShape(4.dp))) {
                    Box(Modifier.fillMaxWidth(stars / (draft.count * 3f)).height(8.dp).background(p.accent, RoundedCornerShape(4.dp)))
                }
            }
            if (!journey) CustomOptions(model, draft)
            Text(
                if (journey) "Clear each group’s last level to open the next ten. Play any open level."
                else "Every level is open. Ropes fill the chosen grid; difficulty changes how much unlocking they need.",
                color = p.muted, fontSize = 13.sp,
            )
            val (label, action) = model.playAction()
            Row(verticalAlignment = Alignment.CenterVertically) {
                Button(
                    action, shape = RoundedCornerShape(14.dp),
                    colors = ButtonDefaults.buttonColors(containerColor = p.accent, contentColor = p.onAccent),
                ) {
                    LineIcon(Icon.PLAY, p.onAccent, 20.dp)
                    Spacer(Modifier.width(6.dp))
                    Text(label, fontWeight = FontWeight.Bold)
                }
                if (!journey) {
                    val clipboard = LocalClipboardManager.current
                    var copied by remember(draft) { mutableStateOf(false) }
                    TextButton({
                        clipboard.setText(AnnotatedString("https://monkey-fist.revision.site/web/?set=${setCode(draft)}"))
                        copied = true
                    }) { Text(if (copied) "Link copied" else "Copy set link", color = p.muted) }
                }
            }
        }
    }
}

@Composable
private fun Tab(title: String, sub: String, selected: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val p = LocalPalette.current
    Column(
        modifier.background(if (selected) p.tonal else p.surface, RoundedCornerShape(14.dp))
            .border(1.dp, if (selected) p.accent else p.line, RoundedCornerShape(14.dp))
            .clickable(role = Role.Tab, onClick = onClick)
            .semantics { stateDescription = if (selected) "Selected" else "Not selected" }
            .padding(horizontal = 14.dp, vertical = 10.dp),
    ) {
        Text(title, fontWeight = FontWeight.Bold)
        Text(sub, color = p.muted, fontSize = 12.sp)
    }
}

@Composable
private fun ChapterHeading(journey: Boolean, first: Int, count: Int, available: Int) {
    val p = LocalPalette.current
    val range = "Levels ${first + 1}–${minOf(count, first + 10)}"
    Row(verticalAlignment = Alignment.Bottom, modifier = Modifier.padding(top = 14.dp).semantics(mergeDescendants = true) { heading() }) {
        if (journey) {
            Text("Chapter ${first / 10 + 1}", fontWeight = FontWeight.Bold, fontSize = 17.sp)
            Spacer(Modifier.width(8.dp))
            if (first >= available) {
                LineIcon(Icon.LOCK, p.muted, 14.dp)
                Spacer(Modifier.width(4.dp))
                Text("$range · Clear level $first to unlock", color = p.muted, fontSize = 12.sp)
            } else {
                Text(range, color = p.muted, fontSize = 12.sp)
            }
        } else {
            Text(range, fontWeight = FontWeight.Bold, fontSize = 17.sp)
        }
    }
}

@Composable
private fun LevelButton(model: AppModel, draft: SetOpts, i: Int, stars: Int?, open: Boolean) {
    val p = LocalPalette.current
    val hex = remember(draft, i) { levelSpec(draft, i).hex }
    val current = model.isCurrent(draft, i)
    val kind = if (hex) "hex" else "square"
    val label = "Level ${i + 1}, $kind" + if (!open) ", locked" else if (stars != null) ", $stars stars" else ""
    Column(
        Modifier.aspectRatio(1f)
            .background(if (stars != null) p.solved else p.raised, RoundedCornerShape(14.dp))
            .border(if (current) 2.dp else 1.dp, if (current) p.accent else p.line, RoundedCornerShape(14.dp))
            .clickable(enabled = open, role = Role.Button) { model.play(draft, i) }
            .semantics(mergeDescendants = true) { contentDescription = label }
            .padding(4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        val alpha = if (open) 1f else 0.35f
        LineIcon(if (hex) Icon.HEX else Icon.SQUARE, p.muted.copy(alpha = alpha), 14.dp)
        Text("${i + 1}", fontWeight = FontWeight.Bold, color = p.text.copy(alpha = alpha))
        Text(if (stars != null) "★".repeat(stars) + "☆".repeat(3 - stars) else "", color = p.accent, fontSize = 10.sp)
    }
}

@Composable
private fun CustomOptions(model: AppModel, draft: SetOpts) {
    val p = LocalPalette.current
    var seedText by remember { mutableStateOf(draft.seed) }
    fun edit(o: SetOpts) = model.chooseSet(o)
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                seedText,
                { t ->
                    seedText = t
                    val parsed = parseCode(t)
                    edit(parsed ?: draft.edit(seed = t))
                },
                label = { Text("Seed or set code") }, singleLine = true,
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Characters, autoCorrectEnabled = false),
                modifier = Modifier.weight(1f),
            )
            TextButton({
                val r = java.security.SecureRandom()
                val s = (java.lang.Long.toString(r.nextInt().toLong() and 0xFFFFFFFFL, 36) +
                    java.lang.Long.toString(r.nextInt().toLong() and 0xFFFFFFFFL, 36)).take(10).uppercase()
                seedText = s
                edit(draft.edit(seed = s))
            }, modifier = Modifier.semantics { contentDescription = "Random seed" }) { Text("⚄", fontSize = 22.sp) }
            TextButton({
                seedText = "MONKEYFIST"
                edit(draft.edit(seed = "MONKEYFIST"))
            }, modifier = Modifier.semantics { contentDescription = "Restore default seed" }) { Text("↺", fontSize = 20.sp) }
        }
        Text("Grid", fontWeight = FontWeight.SemiBold)
        Segmented(listOf("M" to "Square + hex", "S" to "Square", "H" to "Hex"), draft.grid, { edit(draft.edit(grid = it)) })
        val sliderColors = SliderDefaults.colors(thumbColor = p.accent, activeTrackColor = p.accent, inactiveTrackColor = p.field)
        Labeled("Levels", "${draft.count}")
        Slider(draft.count.toFloat(), { edit(draft.edit(count = it.roundToInt())) }, valueRange = 1f..200f, colors = sliderColors,
            modifier = Modifier.semantics { contentDescription = "Number of levels" })
        Labeled("Difficulty · 1 to 100", "${draft.min} – ${draft.max}")
        RangeSlider(draft.min.toFloat()..draft.max.toFloat(), { r -> edit(draft.edit(min = r.start.roundToInt(), max = r.endInclusive.roundToInt())) },
            valueRange = 1f..100f, colors = sliderColors, modifier = Modifier.semantics { contentDescription = "Difficulty range" })
        val lo = if (draft.mirrors || draft.springs) 8f else 4f
        val hi = if (draft.colossal) 48f else 24f
        Labeled("Width", "${draft.w}")
        Slider(draft.w.toFloat(), { edit(draft.edit(w = it.roundToInt())) }, valueRange = lo..hi, colors = sliderColors,
            modifier = Modifier.semantics { contentDescription = "Grid width" })
        Labeled("Height", "${draft.h}")
        Slider(draft.h.toFloat(), { edit(draft.edit(h = it.roundToInt())) }, valueRange = lo..hi, colors = sliderColors,
            modifier = Modifier.semantics { contentDescription = "Grid height" })
        if (lo == 8f) Text("Mirrors and springs need at least an 8 × 8 grid.", color = p.muted, fontSize = 12.sp)
        val boxColors = CheckboxDefaults.colors(checkedColor = p.accent, checkmarkColor = p.onAccent)
        Row(verticalAlignment = Alignment.CenterVertically) {
            Check("Mirrors", draft.mirrors, boxColors) { edit(draft.edit(mirrors = it)) }
            Check("Springs", draft.springs, boxColors) { edit(draft.edit(springs = it)) }
            Check("Colossal", draft.colossal, boxColors) { edit(draft.edit(colossal = it)) }
        }
        if (draft.colossal) Text("Enables grids up to 48 × 48. Use zoom to explore.", color = p.muted, fontSize = 12.sp)
    }
}

@Composable
private fun Labeled(label: String, value: String) {
    Row {
        Text(label, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
        Text(value, color = LocalPalette.current.accent)
    }
}

@Composable
private fun Check(label: String, value: Boolean, colors: androidx.compose.material3.CheckboxColors, onChange: (Boolean) -> Unit) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier.clickable(role = Role.Checkbox) { onChange(!value) }.padding(end = 8.dp),
    ) {
        Checkbox(value, null, colors = colors)
        Text(label)
    }
}
