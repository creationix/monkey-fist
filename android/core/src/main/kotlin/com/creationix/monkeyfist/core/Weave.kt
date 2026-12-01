// The square woven builder of levels.js: a board is built backwards from the solved
// board together with its replayable intentions (lay, knot, trap). Every random draw
// happens in the same order as the JS, so the same seed weaves the same board.
package com.creationix.monkeyfist.core

import kotlin.math.abs
import kotlin.math.sqrt

class WeaveCfg(
    val w: Int,
    val h: Int,
    val lenLo: Int,
    val lenHi: Int,
    val minLen: Int,
    val straight: Double,
    val cover: Double,
    val tapDepth: Double,
    val tie: Int,
    val bait: Int,
    val pull: Int,
    val mirrors: SqMirrors,
    val initialRopes: List<Path>,
    val initialStops: List<List<Int>>,
    val initialPlan: List<Int>?,
)

class Woven(val ropes: List<Path>, val taps: List<Int>, val knots: Int, val traps: Int)

private const val WALKED = -2
private const val KEPT = -3
private const val MIRROR = -4
private const val MIN_ROPES = 3
private const val MIN_COVERAGE_SLIDE = 0.72
private const val MIN_COVERAGE_SMALL = 0.6
private const val MIN_BLOCKED_SHARE = 0.5
private const val SMALL_W = 5
private const val KNOT_TRIES = 12
private const val TRIES_PER_STEP = 6
private const val MAX_STUCK = 4

fun knotsWanted(d: Double): Int = if (d < 12.0) 0 else jsRound(0.6 * sqrt(d))

class Style(val name: String, val minLen: Int, val straight: Double, val lenLo: Int, val twisty: Boolean) {
    fun lenHi(w: Int): Int = if (name == "short") 5 else (if (name == "medium") 8 else imax(8, w))
}

val styles = listOf(
    Style("short", 2, 0.5, 3, false),
    Style("medium", 2, 0.35, 4, false),
    Style("twisty", 3, 0.2, 6, true),
)

/**
 * The board the replay runs on, taking one more rope at a time with its
 * intentions: the offsets it is meant to stop at, in order, before it leaves.
 */
private class Intentions(val w: Int, val h: Int, val mirrors: SqMirrors) {
    val b = SqBoard(0, 0, IntArray(w * h), IntArray(w * h), ArrayList(), IntArray(w * h), IntArray(w * h), IntArray(w * h), IntArray(w * h))
    val paths = ArrayList<Path>()
    val stops = ArrayList<List<Int>>()
    val cost = IntArray(w * h)
    val dep = IntArray(w * h)
    val cellAt = IntArray(w * h)
    val ropeAt = IntArray(w * h)
    val cellBy = IntArray(w * h)
    val done = IntArray(w * h)
    var taps = ArrayList<Int>()
    var costSum = 0

    fun add(path: Path, st: List<Int>): Int {
        val hd = lastPt(path)
        val (dx, dy) = headDir(path)
        val q = ArrayList<Int>(path.size + w + h)
        for (c in path) q.add(c.r * w + c.q)
        if (mirrors.size > 0) {
            if (!rayCells(hd.q, hd.r, dx, dy, w, h, mirrors, q)) throw GenError("Unchecked looping track")
        } else {
            var x = hd.q + dx
            var y = hd.r + dy
            while (x >= 0 && y >= 0 && x < w && y < h) {
                q.add(y * w + x)
                x += dx
                y += dy
            }
        }
        b.seq.add(q.toIntArray())
        b.len[b.n] = path.size
        paths.add(path)
        stops.add(st)
        b.n++
        return b.n - 1
    }

    fun drop() {
        b.n--
        b.seq.removeAt(b.seq.size - 1)
        paths.removeAt(paths.size - 1)
        stops.removeAt(stops.size - 1)
    }

    fun setUp() {
        b.occ.fill(-1)
        b.left = 0
        for (i in 0 until b.n) {
            b.off[i] = -1
            b.place(i, 0)
        }
    }

    /** Tap rope i if that does what is meant for it next. True if it moved. */
    fun tap(i: Int): Boolean {
        val q = b.seq[i]
        val l = b.len[i]
        val from = b.off[i]
        var p = from + l
        var lay = ropeAt[i]
        var by = -1
        while (p < q.size && b.occ[q[p]] == -1) {
            if (cellAt[q[p]] > lay) {
                lay = cellAt[q[p]]
                by = cellBy[q[p]]
            }
            p++
        }
        val to = if (p == q.size) -1 else p - l
        val st = stops[i]
        val want = if (done[i] < st.size) st[done[i]] else -1
        if (to != want) return false
        if (to >= 0) {
            val z = b.occ[q[p]]
            if (ropeAt[z] > lay) {
                lay = ropeAt[z]
                by = z
            }
        }
        lay++
        val end = if (to < 0) from + l else imin(from + l, to)
        for (c in from until end) {
            cellAt[q[c]] = lay
            cellBy[q[c]] = i
        }
        b.place(i, to)
        ropeAt[i] = lay
        taps.add(i)
        if (to < 0) {
            cost[i] = lay
            dep[i] = by
            costSum += lay
        } else {
            done[i]++
        }
        return true
    }

    fun replay(list: List<Int>, fresh: Int): Boolean {
        setUp()
        cellAt.fill(-1)
        for (i in 0 until b.n) {
            ropeAt[i] = -1
            done[i] = 0
        }
        taps = ArrayList()
        costSum = 0
        var moved = true
        while (moved && b.left > 0) {
            moved = false
            for (i in list) {
                if (b.off[i] >= 0 && tap(i)) {
                    moved = true
                    while (fresh >= 0 && b.off[fresh] >= 0 && tap(fresh)) {
                    }
                }
            }
        }
        return b.left == 0
    }

    fun trial(path: Path, st: List<Int>, order: List<Int>): Int {
        val id = add(path, st)
        val list = ArrayList<Int>(order.size + 1)
        list.add(id)
        list.addAll(order)
        val ok = replay(list, id)
        val sum = costSum
        drop()
        return if (ok) sum else -1
    }
}

private class Spot(val c: Int, val di: Int, val room: Int, val against: Int, val gap: Int)
private class Lane(val cells: List<Int>, val free: Int, val ids: List<Int>)
private class Shaped(val cells: List<Int>, val path: Path, val lane: Lane)

/** A candidate addition: a rope (lane set), a knot (pull > 0, rest) or a trap (gap). */
private class Cand(val path: Path, val lane: Lane?, val gain: Int, val bends: Int, val pull: Int, val rest: List<Int>, val gap: List<Int>)

private class Spots(val tight: List<Spot>, val chain: List<Spot>, val gapped: List<Spot>)

private fun knotSpots(occ: IntArray, rest: IntArray, w: Int, h: Int, mirrors: SqMirrors, pull: Int): Spots {
    val tight = ArrayList<Spot>()
    val chain = ArrayList<Spot>()
    val gapped = ArrayList<Spot>()
    for (c in 0 until w * h) {
        if (occ[c] != -1) continue
        val x = c % w
        val y = c / w
        for (di in 0 until 4) {
            val dx = sqDx[di]
            val dy = sqDy[di]
            val ax = x + dx
            val ay = y + dy
            if (ax < 0 || ay < 0 || ax >= w || ay >= h) continue
            val o = occ[ay * w + ax]
            val against = if (o == -1) rest[ay * w + ax] else -1
            if (o >= 0 || against >= 0) {
                var room = 0
                var bx = x - dx
                var by = y - dy
                while (room <= pull && bx >= 0 && by >= 0 && bx < w && by < h && occ[by * w + bx] == -1) {
                    room++
                    bx -= dx
                    by -= dy
                }
                if (room >= 2) {
                    val s = Spot(c, di, room, against, 0)
                    if (o >= 0) tight.add(s) else chain.add(s)
                }
                continue
            }
            if (mirrors.size > 0) {
                val ahead = ArrayList<Int>()
                if (!rayCells(x, y, dx, dy, w, h, mirrors, ahead)) continue
                var gap = 0
                while (gap < ahead.size && gap <= pull && (occ[ahead[gap]] == -1 || occ[ahead[gap]] == MIRROR)) gap++
                if (gap > 0 && gap <= pull && gap < ahead.size && occ[ahead[gap]] >= 0) {
                    gapped.add(Spot(c, di, 0, -1, gap))
                }
                continue
            }
            var gap = 0
            var nx = ax
            var ny = ay
            while (gap <= pull && nx >= 0 && ny >= 0 && nx < w && ny < h && occ[ny * w + nx] == -1) {
                gap++
                nx += dx
                ny += dy
            }
            if (gap > 0 && gap <= pull && nx >= 0 && ny >= 0 && nx < w && ny < h && occ[ny * w + nx] >= 0) {
                gapped.add(Spot(c, di, 0, -1, gap))
            }
        }
    }
    return Spots(tight, chain, gapped)
}

private val KINDS_ANY = intArrayOf(3)
private val KINDS_PLAIN = intArrayOf(4)
private val KINDS_DEEP = intArrayOf(0, 0, 1, 2, 0, 3, 1, 2)
private val KINDS_LEAF = intArrayOf(1, 2, 3, 1, 2, 4, 3, 1)
private val KINDS_INNER = intArrayOf(2, 3, 4, 2, 3, 4, 2, 3)

fun weave(rng: Rng, cfg: WeaveCfg): Woven? {
    val w = cfg.w
    val h = cfg.h
    val nn = w * h
    val occ = IntArray(nn) { -1 }
    val mirrors = cfg.mirrors
    fun xy(c: Int) = Pt(c % w, c / w)
    fun blocked(path: Path) = selfBlocked(path, w, h, mirrors)
    for (c in mirrors.keys) occ[c] = MIRROR
    val ib = Intentions(w, h, mirrors)
    val b = ib.b
    var order: List<Int> = ArrayList()
    var total0 = 0
    var bendSum = 0
    var covered = 0
    var knots = 0
    var traps = 0
    val mirrorUsed = BooleanArray(nn)
    var mirrorsUsed = 0
    val rest = IntArray(nn) { -1 }

    // ---- shaping ropes ----
    fun grow(start: Int, first: Int, straight: Double): MutableList<Int> {
        val want = cfg.lenLo + rng.below(cfg.lenHi - cfg.lenLo + 1)
        val cells = arrayListOf(start)
        var last = -1
        occ[start] = -2
        while (cells.size < want) {
            val c = cells[cells.size - 1]
            val x = c % w
            val y = c / w
            val opts = ArrayList<Int>()
            for (d in 0 until 4) {
                val nx = x + sqDx[d]
                val ny = y + sqDy[d]
                if (nx >= 0 && ny >= 0 && nx < w && ny < h && occ[ny * w + nx] == -1) opts.add(d)
            }
            if (opts.isEmpty() || (cells.size == 1 && first >= 0 && !containsInt(opts, first))) break
            val d = if (cells.size == 1 && first >= 0) {
                first
            } else if (last >= 0 && containsInt(opts, last) && rng.next() < straight) {
                last
            } else {
                opts[rng.below(opts.size)]
            }
            last = d
            val nc = (y + sqDy[d]) * w + x + sqDx[d]
            cells.add(nc)
            occ[nc] = -2
        }
        for (c in cells) occ[c] = -1
        return cells
    }

    fun wayOut(x: Int, y: Int, d: Int): Lane? {
        val cells = ArrayList<Int>()
        val dx = sqDx[d]
        val dy = sqDy[d]
        if (mirrors.size > 0) {
            if (!rayCells(x, y, dx, dy, w, h, mirrors, cells)) return null
        } else {
            var a = x + dx
            var bb = y + dy
            while (a >= 0 && bb >= 0 && a < w && bb < h) {
                cells.add(bb * w + a)
                a += dx
                bb += dy
            }
        }
        val ids = ArrayList<Int>()
        var free = 0
        for (c in cells) {
            val o = occ[c]
            if (o == -1) free++ else if (o >= 0 && !containsInt(ids, o)) ids.add(o)
        }
        return Lane(cells, free, ids)
    }

    fun dirIndex(dx: Int, dy: Int): Int {
        for (d in 0 until 4) if (sqDx[d] == dx && sqDy[d] == dy) return d
        throw GenError("bad direction")
    }

    fun shape(start: Int, straight: Double, dir: Int): Shaped? {
        val s = xy(start)
        if (dir >= 0 || rng.next() < 0.75) {
            val optD = ArrayList<Int>()
            val optLane = ArrayList<Lane>()
            val optW = ArrayList<Int>()
            var sum = 0
            for (d in 0 until 4) {
                if (dir >= 0 && d != dir) continue
                val bx = s.q - sqDx[d]
                val by = s.r - sqDy[d]
                if (bx < 0 || by < 0 || bx >= w || by >= h || occ[by * w + bx] != -1) continue
                val lane = wayOut(s.q, s.r, d) ?: continue
                optD.add(d)
                optLane.add(lane)
                optW.add(lane.cells.size + 1)
                sum += lane.cells.size + 1
            }
            if (optD.isNotEmpty()) {
                var r = rng.next() * sum
                var o = optD.size - 1
                for (k in optD.indices) {
                    r -= optW[k]
                    if (r < 0.0) {
                        o = k
                        break
                    }
                }
                val cells = grow(start, (optD[o] + 2) % 4, straight)
                val path = cells.map { xy(it) }.reversed()
                if (cells.size >= cfg.minLen && !blocked(path)) return Shaped(cells, path, optLane[o])
            }
            if (dir >= 0) return null
        }
        val cells = grow(start, -1, straight)
        if (cells.size < cfg.minLen) return null
        val a = cells.map { xy(it) }
        val bpath = a.reversed()
        val ok = ArrayList<Shaped>()
        for (p in listOf(a, bpath)) {
            if (!blocked(p)) {
                val hd = lastPt(p)
                val (dx, dy) = headDir(p)
                ok.add(Shaped(cells, p, wayOut(hd.q, hd.r, dirIndex(dx, dy))!!))
            }
        }
        if (ok.isEmpty()) return null
        if (ok.size == 2 &&
            (ok[1].lane.cells.size > ok[0].lane.cells.size ||
                (ok[1].lane.cells.size == ok[0].lane.cells.size && rng.next() < 0.5))
        ) {
            return ok[1]
        }
        return ok[0]
    }

    fun trial(path: Path, st: List<Int>): Int = ib.trial(path, st, order)

    fun commit(c: Cand) {
        val id = ib.add(c.path, if (c.pull > 0) listOf(c.pull) else emptyList())
        if (mirrors.size > 0) {
            for (cell in b.seq[id]) {
                if (mirrors.has(cell) && !mirrorUsed[cell]) {
                    mirrorUsed[cell] = true
                    mirrorsUsed++
                }
            }
        }
        val list = ArrayList<Int>(order.size + 1)
        list.add(id)
        list.addAll(order)
        ib.replay(list, id)
        total0 = ib.costSum
        order = unique(ib.taps)
        for (p in ib.paths[id]) occ[p.r * w + p.q] = id
        covered += ib.paths[id].size
        bendSum += c.bends
        if (c.pull > 0) {
            knots++
            for (cell in c.rest) rest[cell] = id
        }
        if (c.gap.isNotEmpty()) {
            traps++
            for (cell in c.gap) if (occ[cell] == -1) occ[cell] = KEPT
        }
    }

    // ---- how the board stands ----
    var ahead = ArrayList<List<Int>>()
    var blk = ArrayList<List<Int>>()
    val lanes = List(nn) { ArrayList<Int>() }
    val up = IntArray(nn)
    fun survey() {
        ahead = ArrayList()
        blk = ArrayList()
        for (c in 0 until nn) lanes[c].clear()
        for (i in 0 until b.n) {
            val q = b.seq[i]
            val free = ArrayList<Int>()
            val ids = ArrayList<Int>()
            for (p in b.len[i] until q.size) {
                val o = occ[q[p]]
                if (o == -1) {
                    free.add(q[p])
                    lanes[q[p]].add(i)
                } else if (o >= 0 && !containsInt(ids, o)) {
                    ids.add(o)
                }
            }
            ahead.add(free)
            blk.add(ids)
        }
        for (i in 0 until b.n) up[i] = 0
        val byCost = ArrayList(order)
        ssort(byCost) { x, y -> ib.cost[y].compareTo(ib.cost[x]) }
        for (i in byCost) {
            val d = ib.dep[i]
            if (d >= 0 && up[i] + 1 > up[d]) up[d] = up[i] + 1
        }
    }

    // kind: 0 deep, 1 leaf, 2 inner, 3 any, 4 plain, 5 mirror
    fun pickParent(kind: Int): Int {
        var sum = 0
        val wts = IntArray(ib.paths.size) { i ->
            val v = if (ahead[i].isEmpty()) {
                0
            } else if (kind == 2) {
                if (ib.cost[i] > 0) 1 else 0
            } else if (ib.cost[i] > 0) {
                0
            } else if (kind == 0) {
                (up[i] + 1) * (up[i] + 1)
            } else {
                1
            }
            sum += v
            v
        }
        if (sum == 0) return -1
        var r = rng.next() * sum
        for (i in wts.indices) {
            r -= wts[i]
            if (r < 0.0) return i
        }
        return wts.size - 1
    }

    fun aimed(): D2? {
        val idle = mirrors.keys.filter { !mirrorUsed[it] }
        if (idle.isEmpty()) return null
        val m = idle[rng.below(idle.size)]
        val di = rng.below(4)
        val j = 1 + rng.below(3)
        val x = m % w - sqDx[di] * j
        val y = m / w - sqDy[di] * j
        if (x < 0 || y < 0 || x >= w || y >= h) return null
        for (k in 0 until j) {
            val c = (y + sqDy[di] * k) * w + x + sqDx[di] * k
            if (occ[c] != -1) return null
        }
        return D2(y * w + x, di)
    }

    fun candidate(kind: Int, at: Int): Cand? {
        var start = if (at >= 0) at else -1
        var dir = -1
        if (kind == 5) {
            val a = aimed() ?: return null
            start = a.x
            dir = a.y
        }
        val parent = if (start >= 0 || kind == 3 || kind == 4) -1 else pickParent(kind)
        if (parent >= 0) start = ahead[parent][rng.below(ahead[parent].size)]
        var t = 0
        while (start < 0 && t < 6) {
            val c = rng.below(nn)
            if (occ[c] == -1) start = c
            t++
        }
        if (start < 0) return null
        val c = shape(start, if (kind == 4) 1.0 else cfg.straight, dir) ?: return null
        val sum = trial(c.path, emptyList())
        if (sum < 0) return null
        return Cand(c.path, c.lane, sum - total0, bendsOf(c.path), 0, emptyList(), emptyList())
    }

    // ---- knots and traps ----
    val mark = IntArray(nn + 1)
    var stamp = 0
    fun below(blockers: List<Int>) {
        stamp++
        val stack = ArrayList(blockers)
        for (z in stack) mark[z] = stamp
        while (stack.isNotEmpty()) {
            val x = stack.removeAt(stack.size - 1)
            for (y in blk[x]) {
                if (mark[y] != stamp) {
                    mark[y] = stamp
                    stack.add(y)
                }
            }
        }
    }

    fun tied(cell: Int): Boolean {
        for (id in lanes[cell]) if (mark[id] == stamp) return true
        return false
    }

    fun toPath(cells: List<Int>): Path = cells.map { xy(it) }.reversed()

    fun walk(spot: Spot, k: Int): Pair<List<Int>, List<Int>>? {
        val back = (spot.di + 2) % 4
        val want = imax(k + 2, cfg.lenLo + rng.below(cfg.lenHi - cfg.lenLo + 1))
        val cells = arrayListOf(spot.c)
        val tail = ArrayList<Int>()
        var last = back
        var got = false
        occ[spot.c] = WALKED
        while (cells.size + tail.size < want + k) {
            val body = cells.size < want
            val c = if (body || tail.isEmpty()) cells[cells.size - 1] else tail[tail.size - 1]
            val x = c % w
            val y = c / w
            val opts = ArrayList<Int>()
            for (di in 0 until 4) {
                val nx = x + sqDx[di]
                val ny = y + sqDy[di]
                val nc = ny * w + nx
                if (nx >= 0 && ny >= 0 && nx < w && ny < h && occ[nc] == -1 && (!body || !tied(nc))) opts.add(di)
            }
            if (opts.isEmpty()) break
            var di: Int
            if (body) {
                if (cells.size <= k + 1) {
                    if (!containsInt(opts, back)) break
                    di = back
                } else {
                    di = if (containsInt(opts, last) && rng.next() < cfg.straight) last else opts[rng.below(opts.size)]
                }
            } else {
                val ties = if (got) emptyList() else opts.filter { o -> tied((y + sqDy[o]) * w + x + sqDx[o]) }
                di = if (ties.isNotEmpty()) ties[rng.below(ties.size)] else opts[rng.below(opts.size)]
            }
            last = di
            val nc = (y + sqDy[di]) * w + x + sqDx[di]
            occ[nc] = WALKED
            if (body) {
                cells.add(nc)
            } else {
                tail.add(nc)
                if (tied(nc)) got = true
            }
        }
        for (c in cells) occ[c] = -1
        for (c in tail) occ[c] = -1
        if (cells.size < imax(cfg.minLen, k + 2) || blocked(toPath(cells))) return null
        if (k > 0) {
            if (tail.size < k || !got) return null
            val joined = cells.subList(k, cells.size) + tail
            if (blocked(toPath(joined))) return null
        }
        return Pair(cells, tail)
    }

    fun knot(spot: Spot): Cand? {
        val lane = wayOut(spot.c % w, spot.c / w, spot.di) ?: return null
        if (spot.against >= 0) below(lane.ids + spot.against) else below(lane.ids)
        if (tied(spot.c)) return null
        val k = 1 + rng.below(imin(cfg.pull, spot.room - 1))
        val (cells, tail) = walk(spot, k) ?: return null
        val joined = cells.subList(k, cells.size) + tail
        val first = toPath(joined)
        val sum = trial(first, listOf(k))
        if (sum < 0) return null
        return Cand(first, null, sum - total0, bendsOf(first), k, ArrayList(cells.subList(0, k)), emptyList())
    }

    fun trap(spot: Spot): Cand? {
        val lane = wayOut(spot.c % w, spot.c / w, spot.di) ?: return null
        val gap = ArrayList(lane.cells.subList(0, spot.gap))
        below(lane.ids)
        if (tied(spot.c) || !gap.any { tied(it) }) return null
        val wk = walk(spot, 0) ?: return null
        val path = toPath(wk.first)
        val sum = trial(path, emptyList())
        if (sum < 0) return null
        val id = ib.add(path, emptyList())
        ib.setUp()
        b.place(id, spot.gap)
        val dead = b.relax()
        ib.drop()
        if (dead > 0) return Cand(path, null, sum - total0, bendsOf(path), 0, emptyList(), gap)
        return null
    }

    val sMin = 0
    val sMax = 999999
    val meanLen = (cfg.lenLo + cfg.lenHi) / 2.0 * 0.85
    val coverGoal = cfg.cover * nn

    fun seedCore(): Boolean {
        val occupied = BooleanArray(nn)
        var size = 0
        for (i in cfg.initialRopes.indices) {
            val path = cfg.initialRopes[i]
            if (path.size < 2) return false
            for (p in path) {
                if (p.q < 0 || p.r < 0 || p.q >= w || p.r >= h || occupied[p.r * w + p.q]) return false
                occupied[p.r * w + p.q] = true
                size++
            }
            val st: List<Int> = if (i < cfg.initialStops.size) ArrayList(cfg.initialStops[i]) else emptyList()
            ib.add(ArrayList(path), st)
        }
        order = cfg.initialPlan?.let { ArrayList(it) } ?: List(ib.paths.size) { it }
        if (!ib.replay(order, -1)) return false
        total0 = ib.costSum
        bendSum = 0
        for (p in ib.paths) bendSum += bendsOf(p)
        covered = size
        knots = ib.stops.count { it.isNotEmpty() }
        for (i in ib.paths.indices) {
            for (p in ib.paths[i]) occ[p.r * w + p.q] = i
            for (offset in ib.stops[i]) {
                for (j in b.len[i] until b.len[i] + offset) {
                    if (occ[b.seq[i][j]] == -1) rest[b.seq[i][j]] = i
                }
            }
        }
        order = unique(ib.taps)
        return true
    }

    fun fits(c: Cand?, budget: Int): Cand? {
        if (c == null) return null
        return if (c.gain + c.bends <= budget && bendSum + c.bends <= sMax) c else null
    }

    fun knotOrTrap(n: Int, room: Double, budget: Int): Cand? {
        val wantKnots = cfg.tie - knots
        val wantTraps = cfg.bait - traps
        if (n < 2 || (wantKnots <= 0 && wantTraps <= 0) || !(rng.next() < (2 * (wantKnots + wantTraps)) / room)) {
            return null
        }
        val spots = knotSpots(occ, rest, w, h, mirrors, cfg.pull)
        val knotFirst = wantKnots > 0 && (wantTraps <= 0 || knots <= traps)
        var k = 0
        while (k < 2 * KNOT_TRIES) {
            val isKnot = if (k < KNOT_TRIES) knotFirst else !knotFirst
            if ((if (isKnot) wantKnots else wantTraps) <= 0) {
                k = if (k < KNOT_TRIES) KNOT_TRIES - 1 else 2 * KNOT_TRIES
                k++
                continue
            }
            val list = if (!isKnot) {
                spots.gapped
            } else if (spots.chain.isNotEmpty() && (rng.next() < 0.5 || spots.tight.isEmpty())) {
                spots.chain
            } else {
                spots.tight
            }
            if (list.isEmpty()) {
                k++
                continue
            }
            val spot = list[rng.below(list.size)]
            val c = fits(if (isKnot) knot(spot) else trap(spot), budget)
            if (c != null) return c
            k++
        }
        return null
    }

    fun bestRope(n: Int, budget: Int, desire: Double, need: Int): Cand? {
        val kinds = if (n == 0) {
            KINDS_ANY
        } else if (budget < 1) {
            KINDS_PLAIN
        } else if (desire >= 2.0) {
            KINDS_DEEP
        } else if (desire >= 1.0) {
            KINDS_LEAF
        } else {
            KINDS_INNER
        }
        val aim = mirrors.size > mirrorsUsed && b.n >= 1
        var best: Cand? = null
        var bestMiss = 1.0e300
        for (k in 0 until TRIES_PER_STEP) {
            val kind = if (aim && k == 0) 5 else kinds[k % kinds.size]
            val c = fits(candidate(kind, -1), budget) ?: continue
            val lane = c.lane!!
            val lands = need > 0 && c.gain + c.bends >= need && (covered + c.path.size) >= MIN_COVERAGE_SLIDE * nn
            val reaches = aim && lane.cells.any { cell -> mirrors.has(cell) && !mirrorUsed[cell] }
            val miss = abs(c.gain - desire) +
                rng.next() * 0.6 -
                (if (desire >= 2.0) imin(lane.free, 4) * 0.2 else 0.0) -
                (if (lands) 100.0 else 0.0) -
                (if (reaches) 1.5 else 0.0)
            if (miss < bestMiss) {
                best = c
                bestMiss = miss
            }
        }
        return best
    }

    fun nextAddition(score: Int): Cand? {
        val n = b.n
        val budget = sMax - score
        val room = dmax(1.0, (coverGoal - covered) / meanLen)
        val desire = cfg.tapDepth
        survey()
        return knotOrTrap(n, room, budget) ?: bestRope(n, budget, desire, sMin - score)
    }

    fun layRopes() {
        var stuck = 0
        for (it in 0 until 2 * nn) {
            val score = total0 + bendSum
            if (score >= sMin && b.n >= MIN_ROPES && covered >= coverGoal) break
            val best = nextAddition(score)
            if (best == null) {
                stuck++
                if (stuck > MAX_STUCK) break
                continue
            }
            stuck = 0
            commit(best)
        }
    }

    fun packGaps() {
        for (round in 0 until 2) {
            val empty = ArrayList<Int>()
            for (c in 0 until nn) if (occ[c] == -1) empty.add(c)
            for (i in empty.size - 1 downTo 1) {
                val j = rng.below(i + 1)
                val t = empty[i]
                empty[i] = empty[j]
                empty[j] = t
            }
            for (cell in empty) {
                if (occ[cell] != -1) continue
                val budget = sMax - total0 - bendSum
                for (tr in 0 until 3) {
                    val c = candidate(if (budget < 1) 4 else 3, cell) ?: continue
                    if (c.gain + c.bends > budget || bendSum + c.bends > sMax) continue
                    commit(c)
                    break
                }
            }
        }
    }

    if (cfg.initialRopes.isNotEmpty() && !seedCore()) return null
    layRopes()
    packGaps()
    val n = b.n
    if (n < MIN_ROPES || !ib.replay(order, -1)) return null
    return finished(cfg, ib)
}

/**
 * The finished level (bounds always kept): checked and measured, or null if it
 * is too sparse or too loose.
 */
private fun finished(cfg: WeaveCfg, ib: Intentions): Woven? {
    val w = cfg.w
    val h = cfg.h
    val n = ib.b.n
    val ropes = ib.paths.map { ArrayList(it) as Path }
    val solution = ArrayList(ib.taps)
    var cells = 0
    for (p in ropes) cells += p.size
    val filled = cells.toDouble() / (w * h)
    var blocked = 0
    for (i in 0 until n) if (ib.cost[i] > 0) blocked++
    val share = blocked.toDouble() / n
    if (w <= SMALL_W) {
        if (filled < MIN_COVERAGE_SMALL) return null
    } else if (filled < MIN_COVERAGE_SLIDE || share < MIN_BLOCKED_SHARE) {
        return null
    }
    val start = somePaths(ropes)
    if (!allGone(sqPlay(start, w, h, solution, cfg.mirrors))) return null
    val fin = sqBoardExn(start, w, h, cfg.mirrors)
    val looped = sqLooped(fin)
    var tiedUp = 0
    var fatal = 0
    for (i in 0 until n) {
        if (ib.stops[i].isNotEmpty() && looped[i]) tiedUp++
        val to = fin.slideTo(i)
        if (to > 0) {
            fin.place(i, to)
            if (fin.relax() > 0) fatal++
            fin.place(i, 0)
        }
    }
    return Woven(ropes, solution, tiedUp, fatal)
}
