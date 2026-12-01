// Shared board types and the JS semantics the generator depends on: 32-bit
// wrapping hashes (mulberry32, FNV-1a), Math.round, floor division,
// Number(x.toFixed(n)) and small list helpers. Pure Kotlin/JVM: no Android imports.
package com.creationix.monkeyfist.core

import java.math.BigDecimal
import java.math.RoundingMode

/** A cell. Square boards read q as x and r as y; Hex boards use axial q/r. */
data class Pt(val q: Int, val r: Int) {
    override fun hashCode(): Int = (q + 4096) * 8192 + r + 4096
    override fun toString(): String = "($q,$r)"
}

typealias Path = List<Pt>

/** A fixed two-sided mirror. Square: kind 0 is '/', 1 is '\'. Hex: kind is the axis (0-2). */
data class Mirror(val cell: Pt, val kind: Int)

class Board(
    val hex: Boolean,
    val w: Int,
    val h: Int,
    val ropes: List<Path>,
    val mirrors: List<Mirror>,
    val springs: List<Pt>,
    var plan: List<Int>,
) {
    fun withSprings(springs: List<Pt>, plan: List<Int>) = Board(hex, w, h, ropes, mirrors, springs, plan)
    fun withPlan(plan: List<Int>) = Board(hex, w, h, ropes, mirrors, springs, plan)
}

fun somePaths(ropes: List<Path>): MutableList<Path?> = ArrayList<Path?>(ropes)

fun allGone(paths: List<Path?>): Boolean {
    for (p in paths) if (p != null) return false
    return true
}

fun lastPt(p: Path): Pt = p[p.size - 1]

// ---------------------------------------------------------------- random

/** mulberry32 from random.js, bit for bit. Kotlin Int arithmetic wraps like Math.imul. */
class Rng(seed: Int) {
    var a: Int = seed
    fun next(): Double {
        a += 0x6D2B79F5
        val x = a
        var t = (x xor (x ushr 15)) * (1 or x)
        t = (t + (t xor (t ushr 7)) * (61 or t)) xor t
        return ((t xor (t ushr 14)).toLong() and 0xFFFFFFFFL).toDouble() / 4294967296.0
    }

    /** Math.floor(rng() * n). */
    fun below(n: Int): Int = Math.floor(next() * n).toInt()
}

/** FNV-1a over UTF-16 code units, as hashString in random.js (a 32-bit pattern). */
fun hashString(s: String): Int {
    var h = 0x811c9dc5.toInt()
    for (c in s) h = (h xor c.code) * 0x01000193
    return h
}

fun rngOf(s: String): Rng = Rng(hashString(s))

/** Number.prototype.toString(36) for an unsigned 32-bit value. */
fun base36(u: Int): String = (u.toLong() and 0xFFFFFFFFL).toString(36)

/** Math.round: halves round up, toward +Infinity. */
fun jsRound(x: Double): Int {
    val f = Math.floor(x)
    return if (x - f >= 0.5) f.toInt() + 1 else f.toInt()
}

/** Math.floor(a / b) for b > 0. */
fun floorDiv(a: Int, b: Int): Int = Math.floorDiv(a, b)

/**
 * Number(x.toFixed(digits)). JS rounds the exact binary value, ties away from
 * zero; BigDecimal(double) is that exact value, so HALF_UP matches. (String.format
 * would round the shortest decimal form instead, which differs at e.g. 1.005.)
 */
fun toFixed(x: Double, digits: Int): Double =
    BigDecimal(x).setScale(digits, RoundingMode.HALF_UP).toDouble()

/**
 * Array.prototype.sort is stable in V8 (TimSort); so is Kotlin's sortWith on a
 * MutableList, so every comparator that the output depends on gives V8's order.
 */
inline fun <T> ssort(a: MutableList<T>, crossinline cmp: (T, T) -> Int) {
    if (a.size < 2) return
    a.sortWith { x, y -> cmp(x, y) }
}

/** The sign of a JS comparator's numeric result. */
fun sgn(d: Double): Int = if (d < 0) -1 else if (d > 0) 1 else 0

fun imin(a: Int, b: Int) = if (a < b) a else b
fun imax(a: Int, b: Int) = if (a > b) a else b
fun dmin(a: Double, b: Double) = if (a < b) a else b
fun dmax(a: Double, b: Double) = if (a > b) a else b

/** Index of the first occurrence of x in a at or after `from`, or -1. */
fun indexFrom(a: List<Int>, x: Int, from: Int): Int {
    for (k in from until a.size) if (a[k] == x) return k
    return -1
}

fun containsInt(a: List<Int>, x: Int): Boolean = indexFrom(a, x, 0) >= 0

/** [...new Set(a)]: first occurrences, in order. */
fun unique(a: List<Int>): MutableList<Int> {
    val out = ArrayList<Int>()
    for (x in a) if (!containsInt(out, x)) out.add(x)
    return out
}

/** A key for a list of small ints (>= -1), for visited sets. */
fun keyOf(a: List<Int>): String {
    val c = CharArray(a.size)
    for (i in a.indices) c[i] = (a[i] + 1).toChar()
    return String(c)
}

/** Thrown where the JS throws on an impossible board. */
class GenError(message: String) : RuntimeException(message)
