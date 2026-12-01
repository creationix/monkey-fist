// Full-geometry movement for both grids (mechanics.js, hex/mechanics.js): every
// tap and its animated route, mirrors turning, spinners reversing, and the
// bounded full-path solvers. Plus the kernel routing of game-engine.js.
package com.creationix.monkeyfist.core

class Move(val paths: MutableList<Path?>, val event: Int, val distance: Int, val route: List<Pt>)

/** Per-board lookup tables, built once per board. Not thread-safe. */
class Geo(b: Board) {
    val hex = b.hex
    val w = b.w
    val h = b.h
    val mirror = IntArray(b.w * b.h) { -1 }
    val spring = BooleanArray(b.w * b.h)
    val nmirrors = b.mirrors.size
    val nsprings = b.springs.size
    val occ = IntArray(b.w * b.h)
    var stamp = 0
    var tracked = -1

    // Visited cells (Hex) or cell-and-direction states (square) of the current tap.
    private val seen = IntArray(b.w * b.h * 9)
    private var seenStamp = 0
    val sqm: SqMirrors = if (b.hex) SqMirrors.empty() else SqMirrors.ofBoard(b)

    init {
        for (m in b.mirrors) mirror[cell(m.cell)] = m.kind
        for (p in b.springs) spring[cell(p)] = true
    }

    private fun nextSeen() = ++seenStamp

    fun cell(p: Pt): Int = if (hex) hexCell(p, w) else p.r * w + p.q

    fun inside(p: Pt): Boolean = if (hex) hexInside(w, h, p) else p.q >= 0 && p.r >= 0 && p.q < w && p.r < h

    /** The direction a rope leaves in: its head's direction, turned by a mirror under the head. */
    fun direction(path: Path): D2 {
        val d0 = headDir(path)
        val m = mirror[cell(lastPt(path))]
        if (m < 0) return d0
        if (hex) {
            val d = hexReflect(hexDirIndex(d0.x, d0.y), m)
            return D2(hexDq[d], hexDr[d])
        }
        return turn(m, d0.x, d0.y)
    }

    fun mark(paths: List<Path?>): Int {
        stamp++
        val s = stamp
        for (path in paths) if (path != null) for (c in path) occ[cell(c)] = s
        return s
    }

    private fun replace(paths: List<Path?>, i: Int, p: Path?): MutableList<Path?> {
        val next = ArrayList(paths)
        next[i] = p
        return next
    }

    private fun tail(route: List<Pt>, n: Int): Path = ArrayList(route.subList(route.size - n, route.size))

    fun tap(paths: List<Path?>, i: Int): Move? {
        val path = paths[i] ?: return null
        val s = mark(paths)
        val route = ArrayList(path)
        var (dq, dr) = direction(path)
        var p = lastPt(path)
        var distance = 0
        if (hex) {
            val sn = nextSeen()
            var d = hexDirIndex(dq, dr)
            while (true) {
                val next = Pt(p.q + hexDq[d], p.r + hexDr[d])
                if (!inside(next)) {
                    for (k in 0 until path.size + 2) {
                        p = Pt(p.q + hexDq[d], p.r + hexDr[d])
                        route.add(p)
                        distance++
                    }
                    return Move(replace(paths, i, null), EV_EXIT, distance, route)
                }
                val c = cell(next)
                if (occ[c] == s) break
                if (spring[c]) {
                    route.add(next)
                    distance++
                    val back = tail(route, path.size).reversed()
                    return Move(replace(paths, i, back), EV_BOUNCE, distance, route)
                }
                if (seen[c] == sn) return null
                seen[c] = sn
                p = next
                route.add(p)
                distance++
                val axis = mirror[c]
                if (axis >= 0) d = hexReflect(d, axis)
            }
            if (distance == 0) return null
            return Move(replace(paths, i, tail(route, path.size)), EV_SLIDE, distance, route)
        }
        val sn = nextSeen()
        var event = EV_SLIDE
        while (true) {
            val state = ((p.r * w + p.q) * 3 + dq + 1) * 3 + dr + 1
            if (seen[state] == sn) return null
            seen[state] = sn
            val nq = p.q + dq
            val nr = p.r + dr
            if (nq < 0 || nr < 0 || nq >= w || nr >= h) {
                event = EV_EXIT
                for (k in 0 until path.size + 2) {
                    p = Pt(p.q + dq, p.r + dr)
                    route.add(p)
                    distance++
                }
                break
            }
            val c = nr * w + nq
            if (occ[c] == s) break
            p = Pt(nq, nr)
            route.add(p)
            distance++
            if (spring[c]) {
                event = EV_BOUNCE
                break
            }
            val m = mirror[c]
            if (m >= 0) {
                val t = turn(m, dq, dr)
                dq = t.x
                dr = t.y
            }
        }
        if (event == EV_SLIDE && distance == 0) return null
        var rest: Path? = null
        if (event != EV_EXIT) {
            val t = tail(route, path.size)
            rest = if (event == EV_BOUNCE) t.reversed() else t
        }
        return Move(replace(paths, i, rest), event, distance, route)
    }

    fun allFreeFull(paths: List<Path?>): Boolean {
        for (i in paths.indices) {
            if (paths[i] != null) {
                val m = tap(paths, i)
                if (m == null || m.event != EV_EXIT) return false
            }
        }
        return true
    }

    /** An injective key for a board position (JSON.stringify of the paths in the JS). */
    fun key(paths: List<Path?>): String {
        val sb = StringBuilder()
        for (path in paths) {
            if (path == null) {
                sb.append(1.toChar())
            } else {
                sb.append((path.size + 2).toChar())
                for (c in path) sb.append((cell(c) + 1).toChar())
            }
        }
        return sb.toString()
    }

    private class Tried(val i: Int, val m: Move, val r: Int)

    /** mechanics.js / hex/mechanics.js solve: depth-first over full geometry. */
    fun solveFull(paths: List<Path?>, budget: Int, prefer: List<Int>): Solved {
        val visited = HashSet<String>()
        val moves = ArrayList<Int>()
        var nodes = 0
        var unknown = false
        if (hex) {
            fun search(current: List<Path?>, pi: Int): Boolean {
                if (allGone(current)) return true
                val state = key(current)
                if (state in visited) return false
                nodes++
                if (nodes > budget) {
                    unknown = true
                    return false
                }
                visited.add(state)
                val p0 = if (pi < prefer.size) prefer[pi] else -1
                val tries = ArrayList<Tried>()
                for (i in current.indices) {
                    if (current[i] != null) {
                        val m = tap(current, i)
                        if (m != null) tries.add(Tried(i, m, 0))
                    }
                }
                ssort(tries) { a, b ->
                    if (a.i == p0) -1
                    else if (b.i == p0) 1
                    else (if (a.m.event == EV_EXIT) 0 else 1) - (if (b.m.event == EV_EXIT) 0 else 1)
                }
                for (t in tries) {
                    moves.add(t.i)
                    if (search(t.m.paths, if (t.i == p0) pi + 1 else pi)) return true
                    moves.removeAt(moves.size - 1)
                    if (unknown) return false
                }
                return false
            }

            val solved = search(paths, 0)
            return Solved(if (solved) true else (if (unknown) null else false), if (solved) moves else ArrayList(), nodes)
        }
        val n = paths.size
        val first = HashMap<Int, Int>()
        val lastk = HashMap<Int, Int>()
        val moved = IntArray(n)
        for (k in prefer.indices) {
            val i = prefer[k]
            if (!first.containsKey(i)) first[i] = k
            lastk[i] = k
        }
        fun search(current: List<Path?>): Boolean {
            if (allGone(current)) return true
            val k = key(current)
            if (k in visited) return false
            nodes++
            if (nodes > budget) {
                unknown = true
                return false
            }
            visited.add(k)
            val tries = ArrayList<Tried>()
            for (i in current.indices) {
                val next = tap(current, i) ?: continue
                val rank = (if (moved[i] > 0) lastk else first)[i] ?: (n * 4)
                val ev = if (next.event == EV_EXIT) 0 else (if (next.event == EV_BOUNCE) 1 else 2)
                tries.add(Tried(i, next, rank * 3 + ev))
            }
            ssort(tries) { a, b -> if (a.r != b.r) a.r.compareTo(b.r) else a.i.compareTo(b.i) }
            for (t in tries) {
                moves.add(t.i)
                moved[t.i]++
                if (search(t.m.paths)) return true
                moved[t.i]--
                moves.removeAt(moves.size - 1)
                if (unknown) return false
            }
            return false
        }

        val solved = search(paths)
        return Solved(if (solved) true else (if (unknown) null else false), if (solved) moves else ArrayList(), nodes)
    }
}

// ---------- game-engine.js kernel routing ----------

fun Board.geo(): Geo = Geo(this)

/**
 * Without spinners every rope keeps one fixed track (mirrors included), so
 * replays and searches run on the compact offset kernels.
 */
fun Board.tracked(g: Geo): Boolean {
    if (springs.isNotEmpty()) return false
    if (g.tracked < 0) {
        val ok = if (hex) hexCompile(w, h, mirrors, somePaths(ropes)) != null
        else sqBoard(somePaths(ropes), w, h, g.sqm) != null
        g.tracked = if (ok) 1 else 0
    }
    return g.tracked == 1
}

fun Board.allFree(g: Geo, paths: List<Path?>): Boolean {
    if (tracked(g)) return if (hex) hexCompileExn(w, h, mirrors, paths).free() else sqFree(paths, w, h, g.sqm)
    return g.allFreeFull(paths)
}

fun Board.replay(g: Geo, moves: List<Int>, paths: List<Path?>): Replayed {
    if (tracked(g)) {
        return if (hex) hexReplay(w, h, mirrors, moves, paths) else sqReplay(paths, w, h, moves, g.sqm)
    }
    var taps = 0
    var automatic = false
    val events = ArrayList<Int>()
    var cur: MutableList<Path?> = ArrayList(paths)
    for (i in moves) {
        val m = g.tap(cur, i) ?: return Replayed(false, taps, events, cur)
        if (!automatic) taps++
        cur = m.paths
        events.add(m.event)
        if (allFree(g, cur)) automatic = true
    }
    return Replayed(allGone(cur), taps, events, cur)
}

fun Board.replayPlan(g: Geo, plan: List<Int>): Replayed = replay(g, plan, somePaths(ropes))

fun Board.solve(g: Geo, paths: List<Path?>, budget: Int, prefer: List<Int>): Solved {
    if (!tracked(g)) return g.solveFull(paths, budget, prefer)
    return if (hex) hexSolve(w, h, mirrors, paths, budget, prefer) else sqSolve(paths, w, h, budget, prefer, g.sqm)
}

fun Board.frozen(g: Geo, paths: List<Path?>): List<Int> {
    if (tracked(g)) {
        return if (hex) hexCompileExn(w, h, mirrors, paths).frozen() else sqFrozen(paths, w, h, g.sqm)
    }
    val remaining = ArrayList(paths)
    var changed = true
    while (changed) {
        changed = false
        for (i in remaining.indices) {
            if (remaining[i] != null && g.tap(remaining, i) != null) {
                remaining[i] = null
                changed = true
            }
        }
    }
    val out = ArrayList<Int>()
    for (i in remaining.indices) if (remaining[i] != null) out.add(i)
    return out
}

/**
 * Breadth-first search over player taps; once every remaining rope has a clear
 * exit, the rest of the certificate is an automatic suffix.
 */
fun Board.minimumTaps(g: Geo, fallback: List<Int>, budget: Int): Par {
    val verified = replayPlan(g, fallback)
    if (!verified.solved) throw GenError("Par requires a complete solution")
    val start = somePaths(ropes)
    val qpaths = arrayListOf<List<Path?>>(start)
    val qparent = arrayListOf(-1)
    val qmove = arrayListOf(-1)
    val qdepth = arrayListOf(0)
    val seen = hashSetOf(g.key(start))
    var q = 0
    while (q < qpaths.size) {
        if (q >= budget) return Par(ArrayList(fallback), verified.taps, false)
        val paths = qpaths[q]
        val depth = qdepth[q]
        if (depth >= verified.taps) {
            q++
            continue
        }
        if (allFree(g, paths)) {
            val plan = ArrayList<Int>()
            var node = q
            while (qparent[node] >= 0) {
                plan.add(qmove[node])
                node = qparent[node]
            }
            val out = ArrayList(plan.reversed())
            var any = false
            for (i in paths.indices) {
                if (paths[i] != null) {
                    out.add(i)
                    any = true
                }
            }
            return Par(out, imax(if (any) 1 else 0, depth), true)
        }
        for (i in paths.indices) {
            if (paths[i] == null) continue
            val next = g.tap(paths, i) ?: continue
            val k = g.key(next.paths)
            if (k in seen) continue
            seen.add(k)
            qpaths.add(next.paths)
            qparent.add(q)
            qmove.add(i)
            qdepth.add(depth + 1)
        }
        q++
    }
    return Par(ArrayList(fallback), verified.taps, true)
}

/**
 * game-engine.js reachableFeatures(): the mirror and spring cells some
 * optimistic future can still touch. Other ropes are removed and every unit
 * step may stop, a superset of real play including pauses on mirrors and
 * later reversals; only a feature absent from all of them can safely fade.
 * Running out of budget keeps them all rather than treating an unfinished
 * search as proof.
 */
fun reachableFeatures(g: Geo, paths: List<Path?>, budget: Int = 10000): Set<Int> {
    val all = LinkedHashSet<Int>()
    for (c in g.mirror.indices) if (g.mirror[c] >= 0 || g.spring[c]) all.add(c)
    val live = LinkedHashSet<Int>()
    if (all.isEmpty()) return live
    var visited = 0
    for (original in paths) {
        if (original == null || original.size < 2) continue
        var path: List<Pt> = original
        val seen = HashSet<String>()
        while (true) {
            if (visited++ >= budget) return all
            val cells = path.map { g.cell(it) }
            if (!seen.add(cells.joinToString(","))) break
            val head = path[path.size - 1]
            val previous = path[path.size - 2]
            var dq = head.q - previous.q
            var dr = head.r - previous.r
            val axis = g.mirror[cells.last()]
            if (axis >= 0) {
                live.add(cells.last())
                if (g.hex) {
                    val d = hexReflect(hexDirIndex(dq, dr), axis)
                    dq = hexDq[d]
                    dr = hexDr[d]
                } else {
                    val t = turn(axis, dq, dr)
                    dq = t.x
                    dr = t.y
                }
            }
            val next = Pt(head.q + dq, head.r + dr)
            if (!g.inside(next)) break
            val at = g.cell(next)
            if (cells.contains(at)) break
            if (at in all) live.add(at)
            if (live.size == all.size) return all
            path = path.drop(1) + next
            if (g.spring[at]) path = path.reversed()
        }
    }
    return live
}
