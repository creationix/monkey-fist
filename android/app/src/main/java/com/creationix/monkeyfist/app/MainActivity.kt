package com.creationix.monkeyfist.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.LaunchedEffect
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.creationix.monkeyfist.app.ui.GameScreen
import com.creationix.monkeyfist.app.ui.LevelsScreen
import com.creationix.monkeyfist.app.ui.MonkeyFistTheme
import com.creationix.monkeyfist.app.ui.SettingsScreen

class MainActivity : ComponentActivity() {
    private lateinit var model: AppModel

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
        )
        super.onCreate(savedInstanceState)
        model = (lastCustomNonConfigurationInstance as? AppModel) ?: AppModel(this)
        intent?.data?.getQueryParameter("set")?.let { code ->
            com.creationix.monkeyfist.core.parseCode(code)?.let { model.chooseSet(it) }
        }
        setContent {
            model.version
            val playing = model.screen == Screen.GAME && !model.settingsOpen
            // Immersive during play: system bars hide, and an edge swipe shows them for a moment.
            LaunchedEffect(playing) { immersive(playing) }
            MonkeyFistTheme(model.progress.highContrast) {
                when {
                    model.settingsOpen -> SettingsScreen(model)
                    model.screen == Screen.GAME -> GameScreen(model)
                    else -> LevelsScreen(model)
                }
            }
        }
    }

    private fun immersive(on: Boolean) {
        val c = WindowCompat.getInsetsController(window, window.decorView)
        if (on) {
            c.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            c.hide(WindowInsetsCompat.Type.systemBars())
        } else {
            c.show(WindowInsetsCompat.Type.systemBars())
        }
    }

    @Deprecated("Keeps the puzzle across rotation without a ViewModel dependency.")
    override fun onRetainCustomNonConfigurationInstance(): Any = model

    override fun onStart() {
        super.onStart()
        model.onForeground(true)
    }

    override fun onStop() {
        model.onForeground(false)
        super.onStop()
    }

    override fun onDestroy() {
        if (!isChangingConfigurations) model.release()
        super.onDestroy()
    }
}
