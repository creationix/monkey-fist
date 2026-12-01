// Saved progress, in the same JSON shape app.js keeps under its save key: best
// scores per set (Journey and each Custom set, by set code), Journey chapter
// unlocks, the last Custom options and set played, and the settings. Scores
// belong to generated boards, so they are cleared when GRID_VERSION changes;
// chapter unlocks are kept. Stored in SharedPreferences.
package com.creationix.monkeyfist.app

import android.content.Context
import android.content.SharedPreferences
import com.creationix.monkeyfist.core.GRID_VERSION
import com.creationix.monkeyfist.core.JOURNEY_CODE
import com.creationix.monkeyfist.core.SetOpts
import com.creationix.monkeyfist.core.journeyUnlock
import com.creationix.monkeyfist.core.parseCode
import com.creationix.monkeyfist.core.setAvailable
import com.creationix.monkeyfist.core.setCode
import org.json.JSONObject

data class Best(val taps: Int, val stars: Int)

class Progress private constructor(private val prefs: SharedPreferences?) {
    val sets = HashMap<String, HashMap<Int, Best>>()
    val chapterSets = HashMap<String, Int>()
    var custom: SetOpts? = null
    var code: String = JOURNEY_CODE
    var sound = "soft"
    var music = "off"
    var graphics = "rope"
    var speed = "normal"
    var highContrast = false

    fun scoresFor(code: String): HashMap<Int, Best> = sets.getOrPut(code) { HashMap() }
    fun chaptersFor(code: String): Int = chapterSets[code] ?: 1
    fun availableFor(o: SetOpts): Int = setAvailable(o, chaptersFor(setCode(o)))

    private fun read(j: JSONObject) {
        sound = j.optString("sound").takeIf { it in LEVELS } ?: if (j.opt("sound") == true) "full" else if (j.opt("sound") == false) "off" else "soft"
        highContrast = j.optBoolean("highContrast") || j.optBoolean("oled")
        music = j.optString("music").takeIf { it in LEVELS } ?: "off"
        graphics = if (j.optString("graphics") == "tiles") "tiles" else "rope"
        speed = j.optString("speed").takeIf { it in listOf("slow", "normal", "fast") } ?: "normal"
        j.optJSONObject("chapterSets")?.let { o -> for (k in o.keys()) chapterSets[k] = o.getInt(k) }
        if (j.has("chapters")) chapterSets[JOURNEY_CODE] = j.getInt("chapters")
        custom = parseCode(j.optString("custom"))
        if (parseCode(j.optString("code")) != null) code = j.getString("code")
        if (j.optInt("version") != GRID_VERSION) return
        j.optJSONObject("sets")?.let { all ->
            for (c in all.keys()) {
                val s = all.getJSONObject(c)
                val m = scoresFor(c)
                for (k in s.keys()) {
                    val b = s.getJSONObject(k)
                    m[k.toInt()] = Best(b.getInt("taps"), b.getInt("stars"))
                }
            }
        }
    }

    /** Record a finished level. Returns the number of chapters newly opened. */
    fun record(code: String, index: Int, taps: Int, stars: Int): Int {
        val scores = scoresFor(code)
        val old = scores[index]
        if (old == null || stars > old.stars || (stars == old.stars && taps < old.taps)) scores[index] = Best(taps, stars)
        val previous = chaptersFor(code)
        if (code == JOURNEY_CODE) chapterSets[code] = journeyUnlock(previous, index)
        save()
        return chaptersFor(code) - previous
    }

    fun save() {
        val p = prefs ?: return
        val j = JSONObject()
        j.put("version", GRID_VERSION)
        j.put("chapters", chaptersFor(JOURNEY_CODE))
        j.put("chapterSets", JSONObject(chapterSets as Map<*, *>))
        j.put("sound", sound)
        j.put("highContrast", highContrast)
        j.put("music", music)
        j.put("graphics", graphics)
        j.put("speed", speed)
        j.put("code", code)
        custom?.let { j.put("custom", setCode(it)) }
        val all = JSONObject()
        for ((c, s) in sets) {
            if (s.isEmpty()) continue
            val o = JSONObject()
            for ((k, b) in s) o.put("$k", JSONObject().put("taps", b.taps).put("stars", b.stars))
            all.put(c, o)
        }
        j.put("sets", all)
        p.edit().putString(KEY, j.toString()).apply()
    }

    companion object {
        private const val KEY = "monkey-fist-unified-v1"
        private val LEVELS = listOf("off", "soft", "full")

        fun load(context: Context): Progress {
            val prefs = context.getSharedPreferences("monkey-fist", Context.MODE_PRIVATE)
            val p = Progress(prefs)
            prefs.getString(KEY, null)?.let {
                try {
                    p.read(JSONObject(it))
                } catch (_: Exception) {
                    // A damaged save starts over.
                }
            }
            return p
        }
    }
}
