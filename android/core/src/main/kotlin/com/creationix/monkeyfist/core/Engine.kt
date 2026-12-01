// game-engine.js: set codes, level specifications, layout keys and generate().
package com.creationix.monkeyfist.core

/** Bump when generated boards change, so saved scores no longer apply. */
const val GRID_VERSION = 8

data class SetOpts(
    val journey: Boolean,
    val grid: String, // "S", "H" or "M"
    val min: Int,
    val max: Int,
    val w: Int,
    val h: Int,
    val count: Int,
    val mirrors: Boolean,
    val springs: Boolean,
    val colossal: Boolean,
    val seed: String,
) {
    /** A Custom set like this one, with some values changed and all in range. */
    fun edit(
        seed: String = this.seed, grid: String = this.grid, count: Int = this.count, min: Int = this.min,
        max: Int = this.max, w: Int = this.w, h: Int = this.h, mirrors: Boolean = this.mirrors,
        springs: Boolean = this.springs, colossal: Boolean = this.colossal,
    ) = customSet(seed, grid, count, min, max, w, h, mirrors, springs, colossal)
}

val journeyOpts = SetOpts(true, "M", 1, 100, 10, 14, 120, true, true, false, "MONKEYFIST")

const val JOURNEY_CODE = "J3-MONKEYFIST"

/** cleanSeed(): up to 12 letters and digits, or the default seed. */
fun cleanSeed(seed: String): String {
    val s = seed.uppercase().replace(Regex("[^A-Z0-9]"), "")
    return if (s.isEmpty()) "MONKEYFIST" else s.take(12)
}

/** normalize(): a Custom set with every value in range. Mechanics need room to turn and bounce. */
fun customSet(
    seed: String = "MONKEYFIST", grid: String = "M", count: Int = 120, min: Int = 1, max: Int = 100,
    w: Int = 10, h: Int = 14, mirrors: Boolean = false, springs: Boolean = false, colossal: Boolean = false,
): SetOpts {
    val lo = if (mirrors || springs) 8 else 4
    val hi = if (colossal) 48 else 24
    val from = min.coerceIn(1, 100)
    return SetOpts(
        false, if (grid in listOf("S", "H", "M")) grid else "M", from, max.coerceIn(from, 100),
        w.coerceIn(lo, hi), h.coerceIn(lo, hi), count.coerceIn(1, 200), mirrors, springs, colossal, cleanSeed(seed),
    )
}

/** How many levels of a set are open: Journey opens ten per chapter, Custom all. */
fun setAvailable(o: SetOpts, chapters: Int): Int = if (o.journey) journeyAvailable(chapters) else o.count

fun setCode(o: SetOpts): String {
    if (o.journey) return JOURNEY_CODE
    val flags = (if (o.mirrors) "M" else "") + (if (o.springs) "S" else "") + (if (o.colossal) "C" else "")
    return "U3-${o.grid}-${o.min}-${o.max}-${o.w}-${o.h}-${o.count}-${flags.ifEmpty { "N" }}-${o.seed}"
}

private val codePattern =
    Regex("""^U3-([SHM])-(\d{1,3})-(\d{1,3})-(\d{1,2})-(\d{1,2})-(\d{1,3})-(N|M|S|MS|C|MC|SC|MSC)-([A-Z0-9]{1,12})$""")

/** parseCode: a Journey or U3 Custom set code, or null. */
fun parseCode(text: String): SetOpts? {
    val t = text.trim().uppercase()
    if (t == JOURNEY_CODE) return journeyOpts
    val m = codePattern.find(t) ?: return null
    val g = m.groupValues
    val min = g[2].toInt()
    val max = g[3].toInt()
    val w = g[4].toInt()
    val h = g[5].toInt()
    val count = g[6].toInt()
    val f = g[7]
    val mirrors = 'M' in f
    val springs = 'S' in f
    val colossal = 'C' in f
    val lo = if (mirrors || springs) 8 else 4
    val hi = if (colossal) 48 else 24
    if (min < 1 || max > 100 || min > max || w < lo || w > hi || h < lo || h > hi || count < 1 || count > 200) return null
    return SetOpts(false, g[1], min, max, w, h, count, mirrors, springs, colossal, g[8])
}

fun levelSpec(o: SetOpts, index: Int): Spec {
    val i = imax(0, imin(o.count - 1, index))
    if (o.journey) return journeySpecs[i]
    val hex = if (o.grid == "H") true else (if (o.grid == "S") false else i % 2 == 1)
    return Spec(
        hex = hex, w = o.w, h = o.h,
        difficulty = o.min + (o.max - o.min) * i.toDouble() / imax(1, o.count - 1),
        mirrors = o.mirrors, springs = o.springs,
        seed = base36(hashString("grid/3/${setCode(o)}/$i")).uppercase(),
        colossal = o.colossal,
    )
}

/** The layout hash: FNV-1a over the same JSON text game-engine.js hashes. */
fun layoutKey(b: Board): String {
    val sb = StringBuilder()
    sb.append(if (b.hex) "[\"hex\"," else "[\"square\",")
    sb.append("${b.w},${b.h},[")
    b.ropes.forEachIndexed { i, path ->
        if (i > 0) sb.append(',')
        sb.append('[')
        path.forEachIndexed { j, p ->
            if (j > 0) sb.append(',')
            sb.append("[${p.q},${p.r}]")
        }
        sb.append(']')
    }
    sb.append("],[")
    b.mirrors.forEachIndexed { i, m ->
        if (i > 0) sb.append(',')
        val kind = if (b.hex) "${m.kind}" else (if (m.kind == 0) "\"/\"" else "\"\\\\\"")
        sb.append("[${m.cell.q},${m.cell.r},$kind]")
    }
    sb.append("],[")
    b.springs.forEachIndexed { i, p ->
        if (i > 0) sb.append(',')
        sb.append("[${p.q},${p.r}]")
    }
    sb.append("]]")
    val data = sb.toString()
    return "${base36(hashString(data))}-${base36(hashString("layout:$data"))}"
}

/** Generate level `index` of a set. Not thread-safe: run on one thread at a time. */
fun generate(o: SetOpts, index: Int): Level? {
    val l = gridGenerate(levelSpec(o, index)) ?: return null
    l.layoutKey = layoutKey(l.board)
    return l
}

/** game-engine.js available(): how many Journey levels are open. */
fun journeyAvailable(chapters: Int): Int = chapters.coerceIn(1, 12) * 10

/** game-engine.js unlock(): clearing the last level of an open group opens the next ten. */
fun journeyUnlock(chapters: Int, index: Int): Int {
    if (index % 10 != 9) return chapters
    val next = index / 10 + 2
    return minOf(12, maxOf(chapters, next))
}

/** generate() from a set code. */
fun generateCode(code: String, index: Int): Level? = parseCode(code)?.let { generate(it, index) }
