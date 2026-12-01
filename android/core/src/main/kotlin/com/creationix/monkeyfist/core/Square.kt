// Square boards without spinners: the compact offset kernels of levels.js. A rope
// can only occupy cells of its own track (its body, then its way out as fixed
// mirrors bend it), so a board is one offset per rope.
//
// The generator keeps scratch state in top-level variables (as the JS does), so
// run it on one thread at a time.
package com.creationix.monkeyfist.core

val sqDx = intArrayOf(1, 0, -1, 0)
val sqDy = intArrayOf(0, 1, 0, -1)

/** Fixed two-sided mirrors by cell (y * W + x): -1 none, 0 '/', 1 '\'. `keys` keeps insertion order. */
class SqMirrors(val slope: IntArray, val keys: MutableList<Int>) {
    fun set(c: Int, s: Int) {
        if (slope[c] < 0) keys.add(c)
        slope[c] = s
    }

    fun get(c: Int): Int = if (c >= 0 && c < slope.size) slope[c] else -1
    fun has(c: Int): Boolean = get(c) >= 0
    val size: Int get() = keys.size

    companion object {
        fun empty() = SqMirrors(IntArray(0), ArrayList())
        fun sized(n: Int) = SqMirrors(IntArray(n) { -1 }, ArrayList())
        fun ofBoard(b: Board): SqMirrors {
            val m = sized(b.w * b.h)
            for (x in b.mirrors) m.set(x.cell.r * b.w + x.cell.q, x.kind)
            return m
        }
    }
}

/** A direction (dx, dy), or any pair of small ints. */
data class D2(val x: Int, val y: Int)

fun turn(s: Int, dx: Int, dy: Int): D2 = if (s == 0) D2(-dy, -dx) else D2(dy, dx)

fun headDir(path: Path): D2 {
    val h = path[path.size - 1]
    val p = path[path.size - 2]
    return D2(h.q - p.q, h.r - p.r)
}

private fun exitDir(path: Path, w: Int, m: SqMirrors): D2 {
    val h = lastPt(path)
    val d = headDir(path)
    val s = m.get(h.r * w + h.q)
    return if (s < 0) d else turn(s, d.x, d.y)
}

// Scratch marks for duplicate checks, grown on demand.
var marks = IntArray(0)
private var markStamp = 0

fun nextStamp(size: Int): Int {
    if (marks.size < size) marks = marks.copyOf(maxOf(size, marks.size * 2))
    markStamp += 1
    return markStamp
}

fun hasDup(out: List<Int>, start: Int): Boolean {
    var top = 0
    for (k in start until out.size) top = imax(top, out[k] + 1)
    val s = nextStamp(top)
    for (k in start until out.size) {
        val c = out[k]
        if (marks[c] == s) return true
        marks[c] = s
    }
    return false
}

/**
 * Append to `out` the cells a head at (x, y) passes moving (dx, dy), up to the
 * edge. False if that way out would enter a cell twice.
 */
fun rayCells(x0: Int, y0: Int, dx0: Int, dy0: Int, w: Int, h: Int, m: SqMirrors, out: MutableList<Int>): Boolean {
    val start = out.size
    var turned = false
    var x = x0
    var y = y0
    var dx = dx0
    var dy = dy0
    while (true) {
        x += dx
        y += dy
        if (x < 0 || y < 0 || x >= w || y >= h) break
        val c = y * w + x
        val s = m.get(c)
        out.add(c)
        if (s >= 0) {
            val t = turn(s, dx, dy)
            dx = t.x
            dy = t.y
            turned = true
            if (out.size - start > 2 * w * h) return false
        }
    }
    return !(turned && hasDup(out, start))
}

fun selfBlocked(path: Path, w: Int, h: Int, m: SqMirrors): Boolean {
    val hd = lastPt(path)
    if (m.size > 0) {
        val d = exitDir(path, w, m)
        val ahead = ArrayList<Int>()
        if (!rayCells(hd.q, hd.r, d.x, d.y, w, h, m, ahead)) return true
        val s = nextStamp(w * h)
        for (p in path) marks[p.r * w + p.q] = s
        for (c in ahead) if (marks[c] == s) return true
        return false
    }
    val (dx, dy) = headDir(path)
    for (p in path) {
        if (dx != 0) {
            if (p.r == hd.r && (p.q - hd.q) * dx > 0) return true
        } else if (p.q == hd.q && (p.r - hd.r) * dy > 0) {
            return true
        }
    }
    return false
}

const val GONE = 32767

/**
 * The compact board: seq[i] is rope i's track, len[i] its length and off[i] how
 * far along it has slid (-1 once it has left).
 */
class SqBoard(
    var n: Int,
    var left: Int,
    val occ: IntArray,
    val at: IntArray,
    val seq: MutableList<IntArray>,
    val len: IntArray,
    val off: IntArray,
    val was: IntArray,
    val now: IntArray,
) {
    /** Where rope i would stop if tapped: its new offset, or -1 if it would leave. */
    fun slideTo(i: Int): Int {
        val s = seq[i]
        var p = off[i] + len[i]
        while (p < s.size && occ[s[p]] == -1) p++
        return if (p == s.size) -1 else p - len[i]
    }

    fun place(i: Int, to: Int) {
        val s = seq[i]
        val l = len[i]
        val from = off[i]
        if (from >= 0) {
            for (p in from until from + l) occ[s[p]] = -1
            left--
        }
        if (to >= 0) {
            for (p in to until to + l) {
                occ[s[p]] = i
                at[s[p]] = p
            }
            left++
        }
        off[i] = to
    }

    /** The relaxation: how many ropes certainly can never leave. */
    fun relax(): Int {
        var waiting = 0
        for (i in 0 until n) {
            val v = if (off[i] < 0) GONE else off[i]
            was[i] = v
            now[i] = v
            if (off[i] >= 0) waiting++
        }
        var moved = true
        while (moved && waiting > 0) {
            moved = false
            for (i in 0 until n) {
                if (was[i] == GONE) continue
                val s = seq[i]
                val l = len[i]
                var r = was[i]
                while (true) {
                    val p = r + l
                    if (p >= s.size) {
                        r = GONE
                        break
                    }
                    val c = s[p]
                    val z = occ[c]
                    if (z != -1 && (z == i || was[z] <= at[c])) break
                    r++
                }
                if (r != was[i]) {
                    now[i] = r
                    moved = true
                    if (r == GONE) waiting--
                }
            }
            for (i in 0 until n) was[i] = now[i]
        }
        return waiting
    }

    fun allFree(): Boolean {
        for (i in 0 until n) if (off[i] >= 0 && slideTo(i) >= 0) return false
        return true
    }

    fun paths(w: Int): MutableList<Path?> = MutableList(n) { i ->
        if (off[i] < 0) null else {
            val s = seq[i]
            List(len[i]) { j ->
                val c = s[off[i] + j]
                Pt(c % w, c / w)
            }
        }
    }
}

/** Null if some rope's way out passes a cell twice. */
fun sqBoard(paths: List<Path?>, w: Int, h: Int, m: SqMirrors): SqBoard? {
    val n = paths.size
    val occ = IntArray(w * h) { -1 }
    val at = IntArray(w * h)
    val seq = ArrayList<IntArray>()
    val len = IntArray(n)
    val off = IntArray(n) { -1 }
    val bent = m.size > 0
    var left = 0
    for (i in 0 until n) {
        val path = paths[i]
        if (path == null) {
            seq.add(IntArray(0))
            continue
        }
        val hd = lastPt(path)
        val (dx, dy) = if (bent) exitDir(path, w, m) else headDir(path)
        val s = ArrayList<Int>(path.size + w + h)
        for (p in path) s.add(p.r * w + p.q)
        if (bent) {
            if (!rayCells(hd.q, hd.r, dx, dy, w, h, m, s)) return null
        } else {
            var x = hd.q + dx
            var y = hd.r + dy
            while (x >= 0 && y >= 0 && x < w && y < h) {
                s.add(y * w + x)
                x += dx
                y += dy
            }
        }
        val sa = s.toIntArray()
        seq.add(sa)
        len[i] = path.size
        for (j in path.indices) {
            occ[sa[j]] = i
            at[sa[j]] = j
        }
        off[i] = 0
        left++
    }
    return SqBoard(n, left, occ, at, seq, len, off, IntArray(n), IntArray(n))
}

fun sqBoardExn(paths: List<Path?>, w: Int, h: Int, m: SqMirrors): SqBoard =
    sqBoard(paths, w, h, m) ?: throw GenError("A rope's way out passes a cell twice")

fun sqFrozen(paths: List<Path?>, w: Int, h: Int, m: SqMirrors): MutableList<Int> {
    val b = sqBoardExn(paths, w, h, m)
    b.relax()
    val out = ArrayList<Int>()
    for (i in 0 until b.n) if (b.now[i] == b.off[i]) out.add(i)
    return out
}

/** solved: true, false when certainly unsolvable, null when the budget ran out. */
class Solved(val solved: Boolean?, val moves: MutableList<Int>, val nodes: Int)

private data class Try(val i: Int, val to: Int, val r: Int)

/** Stable sort of tries by (rank, index), as the JS comparator. */
private fun sortTries(t: MutableList<Try>) = ssort(t) { x, y -> if (x.r != y.r) x.r.compareTo(y.r) else x.i.compareTo(y.i) }

fun sqSolve(paths: List<Path?>, w: Int, h: Int, budget: Int, prefer: List<Int>, m: SqMirrors): Solved {
    val b = sqBoardExn(paths, w, h, m)
    val n = b.n
    val hopeless = HashSet<String>()
    val moves = ArrayList<Int>()
    val limit = if (budget == 0) 20000 else budget
    val rank = IntArray(n) { 1000000 }
    val later = IntArray(n) { 1000000 }
    for (k in prefer.indices) {
        val i = prefer[k]
        if (i in 0 until n) {
            if (rank[i] == 1000000) rank[i] = k
            later[i] = k
        }
    }
    var nodes = 0
    var gaveUp = false
    fun search(): Boolean {
        if (b.left == 0) return true
        nodes++
        if (nodes > limit) {
            gaveUp = true
            return false
        }
        val key = keyOf(b.off.asList())
        if (key in hopeless) return false
        if (b.relax() > 0) {
            hopeless.add(key)
            return false
        }
        val tries = ArrayList<Try>()
        for (i in 0 until n) {
            if (b.off[i] < 0) continue
            val to = b.slideTo(i)
            if (to != b.off[i]) {
                val r = if (b.off[i] != 0) later[i] else rank[i]
                tries.add(Try(i, to, r * 2 + (if (to < 0) 0 else 1)))
            }
        }
        sortTries(tries)
        for (t in tries) {
            val from = b.off[t.i]
            b.place(t.i, t.to)
            moves.add(t.i)
            if (search()) return true
            moves.removeAt(moves.size - 1)
            b.place(t.i, from)
            if (gaveUp) return false
        }
        hopeless.add(key)
        return false
    }

    val solved = search()
    return Solved(if (solved) true else (if (gaveUp) null else false), moves, nodes)
}

/** Only player taps count: once no rope blocks another, the rest is automatic. */
fun sqPlayerTaps(paths: List<Path?>, w: Int, h: Int, taps: List<Int>, m: SqMirrors): Int? {
    val b = sqBoardExn(paths, w, h, m)
    var count = 0
    var auto = false
    for (i in taps) {
        if (b.off[i] < 0) continue
        val to = b.slideTo(i)
        if (to == b.off[i]) return null
        if (!auto) count++
        b.place(i, to)
        if (!auto && b.allFree()) auto = true
    }
    return if (b.left > 0) null else count
}

class Par(val plan: MutableList<Int>, val par: Int, val exact: Boolean)

fun sqFewestPlayerTaps(paths: List<Path?>, w: Int, h: Int, known: List<Int>, budget: Int, m: SqMirrors): Par? {
    val count = sqPlayerTaps(paths, w, h, known, m) ?: return null
    val b = sqBoardExn(paths, w, h, m)
    val limit = if (budget == 0) 6000 else budget
    val moves = ArrayList<Int>()
    val tried = HashMap<String, Int>()
    val rank = IntArray(b.n) { 1000000 }
    val later = IntArray(b.n) { 1000000 }
    for (k in known.indices) {
        val i = known[k]
        if (rank[i] == 1000000) rank[i] = k
        later[i] = k
    }
    var nodes = 0
    var gaveUp = false
    val blockers = BooleanArray(b.n)
    fun bound(): Int {
        blockers.fill(false)
        var total = 0
        for (i in 0 until b.n) {
            if (b.off[i] >= 0) {
                val seq = b.seq[i]
                for (p in b.off[i] + b.len[i] until seq.size) {
                    val z = b.occ[seq[p]]
                    if (z >= 0 && !blockers[z]) {
                        blockers[z] = true
                        total++
                    }
                }
            }
        }
        return total
    }

    val lower = imax(if (b.left > 0) 1 else 0, bound())
    fun search(remaining: Int): Boolean {
        if (b.allFree()) return true
        if (remaining == 0 || bound() > remaining) return false
        nodes++
        if (nodes > limit) {
            gaveUp = true
            return false
        }
        val key = keyOf(b.off.asList())
        val t0 = tried[key]
        if (t0 != null && t0 >= remaining) return false
        if (b.relax() > 0) {
            tried[key] = 1000000
            return false
        }
        val choices = ArrayList<Try>()
        for (i in 0 until b.n) {
            if (b.off[i] >= 0) {
                val to = b.slideTo(i)
                if (to != b.off[i]) choices.add(Try(i, to, if (b.off[i] != 0) later[i] else rank[i]))
            }
        }
        sortTries(choices)
        for (t in choices) {
            val from = b.off[t.i]
            b.place(t.i, t.to)
            moves.add(t.i)
            if (search(remaining - 1)) return true
            moves.removeAt(moves.size - 1)
            b.place(t.i, from)
            if (gaveUp) return false
        }
        tried[key] = remaining
        return false
    }

    var k = lower
    while (k < count && !gaveUp) {
        if (search(k)) {
            val manual = moves.size
            for (i in 0 until b.n) if (b.off[i] >= 0) moves.add(i)
            return Par(moves, manual, true)
        }
        k++
    }
    return Par(ArrayList(known), count, !gaveUp)
}

fun sqPlay(paths: List<Path?>, w: Int, h: Int, taps: List<Int>, m: SqMirrors): MutableList<Path?> {
    val b = sqBoardExn(paths, w, h, m)
    for (i in taps) if (b.off[i] >= 0) b.place(i, b.slideTo(i))
    return b.paths(w)
}

const val EV_EXIT = 0
const val EV_BOUNCE = 1
const val EV_SLIDE = 2

class Replayed(val solved: Boolean, val taps: Int, val events: MutableList<Int>, val paths: MutableList<Path?>)

fun sqReplay(paths: List<Path?>, w: Int, h: Int, taps: List<Int>, m: SqMirrors): Replayed {
    val b = sqBoardExn(paths, w, h, m)
    val events = ArrayList<Int>()
    var count = 0
    var auto = false
    for (i in taps) {
        val to = if (b.off[i] < 0) b.off[i] else b.slideTo(i)
        if (to == b.off[i]) return Replayed(false, count, events, b.paths(w))
        if (!auto) count++
        b.place(i, to)
        events.add(if (to < 0) EV_EXIT else EV_SLIDE)
        if (b.allFree()) auto = true
    }
    return Replayed(b.left == 0, count, events, b.paths(w))
}

fun sqFree(paths: List<Path?>, w: Int, h: Int, m: SqMirrors): Boolean = sqBoardExn(paths, w, h, m).allFree()

/** Each rope's whole track as cell indices; null if a way out passes a cell twice. */
fun sqTracks(paths: List<Path?>, w: Int, h: Int, m: SqMirrors): List<IntArray>? = sqBoard(paths, w, h, m)?.seq

/** Move exits the rest of the solution does not need to the automatic release. */
fun sqPostponeExits(paths: List<Path?>, w: Int, h: Int, taps: List<Int>, m: SqMirrors): MutableList<Int>? {
    var best: MutableList<Int> = ArrayList(taps)
    var count = sqPlayerTaps(paths, w, h, best, m) ?: return null
    for (round in 0 until 2) {
        var improved = false
        for (k in best.size - 1 downTo 0) {
            val i = best[k]
            if (indexFrom(best, i, k + 1) >= 0) continue
            val trial = ArrayList(best.subList(0, k))
            for (j in k + 1 until best.size) trial.add(best[j])
            trial.add(i)
            val c = sqPlayerTaps(paths, w, h, trial, m)
            if (c != null && c < count) {
                best = trial
                count = c
                improved = true
            }
        }
        if (!improved) break
    }
    return best
}

/**
 * The casual player: tap a rope that can leave if there is one, otherwise any
 * rope that can move, at random. Returns the share of games it wins.
 */
fun sqCasualWins(paths: List<Path?>, w: Int, h: Int, rng: Rng, games: Int, m: SqMirrors): Double {
    val b = sqBoardExn(paths, w, h, m)
    val exits = ArrayList<Int>()
    val moves = ArrayList<Int>()
    var wins = 0
    for (g in 0 until games) {
        b.occ.fill(-1)
        b.left = 0
        for (i in 0 until b.n) {
            b.off[i] = -1
            b.place(i, 0)
        }
        while (true) {
            exits.clear()
            moves.clear()
            for (i in 0 until b.n) {
                if (b.off[i] >= 0) {
                    val to = b.slideTo(i)
                    if (to < 0) {
                        exits.add(i)
                    } else if (to != b.off[i]) {
                        moves.add(i)
                        moves.add(to)
                    }
                }
            }
            if (exits.isNotEmpty()) {
                b.place(exits[rng.below(exits.size)], -1)
            } else if (moves.isNotEmpty()) {
                val k = 2 * Math.floor(rng.next() * moves.size / 2.0).toInt()
                b.place(moves[k], moves[k + 1])
            } else {
                break
            }
            if (b.left == 0) {
                wins++
                break
            }
        }
    }
    return wins.toDouble() / imax(1, games)
}

fun bendsOf(path: Path): Int {
    var n = 0
    for (i in 2 until path.size) {
        if (path[i].q - path[i - 1].q != path[i - 1].q - path[i - 2].q ||
            path[i].r - path[i - 1].r != path[i - 1].r - path[i - 2].r
        ) n++
    }
    return n
}

/** Every rope standing in each rope's way out, in track order. */
private fun sqBlockers(b: SqBoard): List<List<Int>> = List(b.n) { i ->
    val s = b.seq[i]
    val seen = ArrayList<Int>()
    for (p in b.len[i] until s.size) {
        val o = b.occ[s[p]]
        if (o != -1 && !containsInt(seen, o)) seen.add(o)
    }
    seen
}

/** Strongly connected groups of the "waits for" links (Tarjan, iterative). */
fun groupsOf(blk: List<List<Int>>): List<List<Int>> {
    val n = blk.size
    val index = IntArray(n) { -1 }
    val low = IntArray(n)
    val on = BooleanArray(n)
    val stack = ArrayList<Int>()
    val groups = ArrayList<List<Int>>()
    var next = 0
    for (root in 0 until n) {
        if (index[root] >= 0) continue
        val workV = arrayListOf(root)
        val workPos = arrayListOf(0)
        index[root] = next
        low[root] = next
        next++
        stack.add(root)
        on[root] = true
        while (workV.isNotEmpty()) {
            val top = workV.size - 1
            val v = workV[top]
            if (workPos[top] < blk[v].size) {
                val x = blk[v][workPos[top]]
                workPos[top] = workPos[top] + 1
                if (index[x] < 0) {
                    index[x] = next
                    low[x] = next
                    next++
                    stack.add(x)
                    on[x] = true
                    workV.add(x)
                    workPos.add(0)
                } else if (on[x] && index[x] < low[v]) {
                    low[v] = index[x]
                }
            } else {
                workV.removeAt(workV.size - 1)
                workPos.removeAt(workPos.size - 1)
                if (workV.isNotEmpty()) {
                    val u = workV[workV.size - 1]
                    if (low[v] < low[u]) low[u] = low[v]
                }
                if (low[v] == index[v]) {
                    val group = ArrayList<Int>()
                    while (true) {
                        val x = stack.removeAt(stack.size - 1)
                        on[x] = false
                        group.add(x)
                        if (x == v) break
                    }
                    groups.add(group)
                }
            }
        }
    }
    return groups
}

/** Ropes that wait on one another in a circle (membership only). */
fun sqLooped(b: SqBoard): BooleanArray {
    val out = BooleanArray(b.n)
    for (g in groupsOf(sqBlockers(b))) if (g.size > 1) for (i in g) out[i] = true
    return out
}
