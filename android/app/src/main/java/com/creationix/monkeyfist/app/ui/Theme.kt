// The web game's style.css :root tokens as a Material 3 dark scheme. High
// contrast swaps the surfaces for near-black, as `:root.oled` does.
package com.creationix.monkeyfist.app.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

@Immutable
data class Palette(
    val text: Color,
    val muted: Color,
    val accent: Color,
    val onAccent: Color,
    val page: Color,
    val glow: Color,
    val surface: Color,
    val raised: Color,
    val tonal: Color,
    val outline: Color,
    val line: Color,
    val field: Color,
    val solved: Color,
) {
    /** body: radial-gradient(ellipse at 70% 15%, glow, page 80%). */
    fun background(w: Float, h: Float): Brush = Brush.radialGradient(
        0f to glow, 0.8f to page,
        center = androidx.compose.ui.geometry.Offset(w * 0.7f, h * 0.15f),
        radius = maxOf(w, h) * 1.0f,
    )
}

val StandardPalette = Palette(
    text = Color(0xFFEFF8F6), muted = Color(0xFF94B5BB), accent = Color(0xFFF5BD69), onAccent = Color(0xFF14242A),
    page = Color(0xFF091D27), glow = Color(0xFF163E4C), surface = Color(0xFF102C38), raised = Color(0xFF173A49),
    tonal = Color(0xFF224653), outline = Color(0xFF36515C), line = Color(0xFF29444F), field = Color(0xFF0B222D),
    solved = Color(0xFF2B4A50),
)

val HighContrastPalette = StandardPalette.copy(
    muted = Color(0xFFC7DADD), page = Color.Black, glow = Color.Black, surface = Color(0xFF050A0C),
    raised = Color(0xFF101A1E), tonal = Color(0xFF14262C), outline = Color(0xFF82999E), line = Color(0xFF4C6368),
    field = Color(0xFF010304), solved = Color(0xFF101A1E),
)

val LocalPalette = staticCompositionLocalOf { StandardPalette }

@Composable
fun MonkeyFistTheme(highContrast: Boolean, content: @Composable () -> Unit) {
    val p = if (highContrast) HighContrastPalette else StandardPalette
    val scheme = darkColorScheme(
        primary = p.accent, onPrimary = p.onAccent,
        secondary = p.muted, onSecondary = p.page,
        secondaryContainer = p.tonal, onSecondaryContainer = p.text,
        background = p.page, onBackground = p.text,
        surface = p.surface, onSurface = p.text,
        surfaceVariant = p.raised, onSurfaceVariant = p.muted,
        surfaceContainer = p.surface, surfaceContainerHigh = p.raised, surfaceContainerHighest = p.tonal,
        outline = p.outline, outlineVariant = p.line,
    )
    val base = Typography()
    val type = base.copy(
        headlineSmall = base.headlineSmall.copy(fontWeight = FontWeight.Bold),
        titleLarge = TextStyle(fontSize = 20.sp, fontWeight = FontWeight.Bold, lineHeight = 24.sp),
    )
    androidx.compose.runtime.CompositionLocalProvider(LocalPalette provides p) {
        MaterialTheme(colorScheme = scheme, typography = type, content = content)
    }
}
