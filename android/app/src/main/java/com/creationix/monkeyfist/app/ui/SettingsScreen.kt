// The Settings page (web #settings): sound, music, speed, art style, high contrast.
package com.creationix.monkeyfist.app.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.creationix.monkeyfist.app.AppModel

@Composable
fun SettingsScreen(model: AppModel) {
    val p = LocalPalette.current
    val prog = model.progress
    model.version // recompose on changes
    BackHandler { model.closeSettings() }
    Column(
        Modifier.fillMaxSize().background(p.page).windowInsetsPadding(WindowInsets.safeDrawing)
            .verticalScroll(rememberScrollState()),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Column(Modifier.widthIn(max = 560.dp).fillMaxWidth().padding(horizontal = 18.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(vertical = 10.dp)) {
                RoundButton(Icon.BACK, "Back") { model.closeSettings() }
                Text("Settings", fontSize = 22.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(start = 6.dp).semantics { heading() })
            }
            Section("Audio")
            Card {
                Choice(Icon.SOUND, "Sound effects", LEVELS, prog.sound) { model.update { prog.sound = it } }
                Choice(Icon.MUSIC, "Music", LEVELS, prog.music) { model.update { prog.music = it } }
                Text("Music plays during puzzles and pauses in menus.", color = p.muted, fontSize = 13.sp)
            }
            Section("Gameplay")
            Card {
                Choice(Icon.SPEED, "Movement speed", listOf("slow" to "Slow", "normal" to "Normal", "fast" to "Fast"), prog.speed) {
                    model.update { prog.speed = it }
                }
            }
            Section("Appearance")
            Card {
                Choice(Icon.STYLE, "Art style", listOf("rope" to "Rope", "tiles" to "Tiles"), prog.graphics) { model.update { prog.graphics = it } }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text("High contrast", fontWeight = FontWeight.Bold)
                        Text("Black backgrounds and clearer grid lines.", color = p.muted, fontSize = 13.sp)
                    }
                    Switch(
                        prog.highContrast, { v -> model.update { prog.highContrast = v } },
                        colors = SwitchDefaults.colors(checkedTrackColor = p.accent, checkedThumbColor = p.onAccent),
                    )
                }
            }
            Text("Changes are saved automatically.", color = p.muted, fontSize = 13.sp, modifier = Modifier.padding(vertical = 18.dp).align(Alignment.CenterHorizontally))
        }
    }
}

private val LEVELS = listOf("off" to "Off", "soft" to "Soft", "full" to "Full")

@Composable
private fun Section(title: String) {
    Text(
        title, color = LocalPalette.current.accent, fontSize = 13.sp, fontWeight = FontWeight.Bold,
        modifier = Modifier.padding(top = 18.dp, bottom = 8.dp, start = 4.dp).semantics { heading() },
    )
}

@Composable
fun Card(content: @Composable () -> Unit) {
    val p = LocalPalette.current
    Column(
        Modifier.fillMaxWidth().background(p.surface, RoundedCornerShape(20.dp)).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) { content() }
}

@Composable
private fun Choice(icon: Icon, label: String, options: List<Pair<String, String>>, value: String, onSelect: (String) -> Unit) {
    val p = LocalPalette.current
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            LineIcon(icon, p.muted, 18.dp)
            Spacer(Modifier.padding(4.dp))
            Text(label, fontWeight = FontWeight.SemiBold)
        }
        Segmented(options, value, onSelect)
    }
}
