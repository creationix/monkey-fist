// grid-generator.js: fixed board dimensions, candidates chosen by measured play.
package com.creationix.monkeyfist.core

import kotlin.math.abs

data class Spec(
    val hex: Boolean,
    val w: Int,
    val h: Int,
    val difficulty: Double,
    val mirrors: Boolean,
    val springs: Boolean,
    val seed: String,
    val requireSlide: Boolean = false,
    val minMirrors: Int = 0,
    val minSprings: Int = 0,
    val colossal: Boolean = false,
)

class Level(
    val board: Board,
    val par: Int,
    val exact: Boolean,
    val coverage: Double,
    val wins: Double,
    val challenge: Double,
    var layoutKey: String,
)

/** Math.pow as V8 computes it: V8 uses an fdlibm port, as StrictMath does. */
fun jsPow(x: Double, y: Double): Double = StrictMath.pow(x, y)

private fun coverage(b: Board): Double {
    var sum = 0
    for (p in b.ropes) sum += p.size
    return sum.toDouble() / (b.w * b.h - b.mirrors.size - b.springs.size)
}

private fun adjacent(a: Pt, b: Pt, hex: Boolean): Boolean {
    val dq = b.q - a.q
    val dr = b.r - a.r
    if (hex) return hexDirIndex(dq, dr) >= 0
    return (dq == 0 && (dr == 1 || dr == -1)) || (dr == 0 && (dq == 1 || dq == -1))
}

private fun valid(b: Board, g: Geo): Boolean {
    val used = BooleanArray(b.w * b.h)
    for (p in b.springs) used[g.cell(p)] = true
    for (m in b.mirrors) used[g.cell(m.cell)] = true
    for (path in b.ropes) {
        if (path.size < 2) return false
        for (i in path.indices) {
            val p = path[i]
            if (!g.inside(p) || used[g.cell(p)]) return false
            if (i > 0 && !adjacent(path[i - 1], p, b.hex)) return false
            used[g.cell(p)] = true
        }
    }
    return true
}

private class Core(val ropes: List<Path>, val stops: List<List<Int>>, val plan: List<Int>)

private fun repeatedCore(hex: Boolean, w: Int, height: Int, d: Double, rng: Rng): Core? {
    val options = ArrayList<List<Path>>()
    val maximum = imin(imin(10, imin(w, height) / 2), imax(w, height) - 4)
    val wanted = jsRound(3.0 + dmax(0.0, dmin(1.0, (d - 60.0) / 40.0)) * (maximum - 3))
    var depth = imin(maximum, wanted)
    while (depth >= 3) {
        val roomy = imin(w, height) >= 10
        val extra = if (roomy) rng.below(3) else 0
        val bottom = if (roomy) 2 + rng.below(3) else 2
        val side = if (roomy) 1 + rng.below(2) else 1
        val a = ArrayList<Pt>()
        val b = ArrayList<Pt>()
        val left = -depth - 3 - extra
        for (r in 1..depth) a.add(Pt(0, r))
        for (q in -1 downTo left) a.add(Pt(q, depth))
        var column = left
        for (r in depth - 1 downTo 0) {
            val next = if (extra > 0 && r > 0 && r % 3 == 1) left - 1 else left
            if (next != column) a.add(Pt(next, r + 1))
            a.add(Pt(next, r))
            column = next
        }
        for (q in left + 1..-depth - 2) a.add(Pt(q, 0))
        for (q in -depth..-1) b.add(Pt(q, 0))
        for (q in -1 downTo -side) b.add(Pt(q, -1))
        for (r in -2 downTo -bottom) b.add(Pt(-side, r))
        for (q in 1 - side..0) b.add(Pt(q, -bottom))
        for (r in 1 - bottom..-1) b.add(Pt(0, r))
        for (turnN in 0 until (if (hex) 6 else 4)) {
            for (flip in booleanArrayOf(false, true)) {
                val ropes = listOf(a, b).map { path ->
                    path.map { p ->
                        var q = p.q
                        var r = p.r
                        if (flip) {
                            val t = q
                            q = r
                            r = t
                        }
                        for (k in 0 until turnN) {
                            val t = q
                            if (hex) {
                                q = -r
                                r = t + r
                            } else {
                                q = -r
                                r = t
                            }
                        }
                        Pt(q, r)
                    }
                }
                var r0 = 1000000
                var r1 = -1000000
                for (path in ropes) for (p in path) {
                    r0 = imin(r0, p.r)
                    r1 = imax(r1, p.r)
                }
                val rows = r1 - r0 + 1
                if (rows > height) continue
                val row = rng.below(height - rows + 1)
                var x0 = 1000000
                var x1 = -1000000
                for (path in ropes) for (p in path) {
                    val c = p.q + (if (hex) floorDiv(p.r - r0 + row, 2) else 0)
                    x0 = imin(x0, c)
                    x1 = imax(x1, c)
                }
                val width = x1 - x0 + 1
                if (width > w) continue
                val col = rng.below(w - width + 1)
                options.add(ropes.map { path -> path.map { p -> Pt(p.q - x0 + col, p.r - r0 + row) } })
            }
        }
        if (options.isNotEmpty()) break
        depth--
    }
    if (options.isEmpty()) return null
    val chosen = options[rng.below(options.size)]
    val board = Board(hex, w, height, chosen, emptyList(), emptyList(), emptyList())
    val g = board.geo()
    val solution = board.solve(g, somePaths(chosen), 2000, emptyList())
    if (solution.solved != true) return null
    val proven = board.minimumTaps(g, solution.moves, 20000)
    val stops = chosen.map { ArrayList<Int>() }
    val offsets = IntArray(chosen.size)
    var paths: List<Path?> = somePaths(chosen)
    for (i in proven.plan) {
        val mv = g.tap(paths, i) ?: return null
        if (mv.event == EV_SLIDE) {
            offsets[i] += mv.distance
            stops[i].add(offsets[i])
        }
        paths = mv.paths
    }
    return Core(chosen, stops, proven.plan)
}

private fun placeMirrors(hex: Boolean, w: Int, height: Int, count: Int, rng: Rng, avoid: BooleanArray): List<Mirror> {
    val cells = ArrayList<Pt>()
    for (i in 0 until w * height) {
        val p = if (hex) hexPoint(i, w) else Pt(i % w, i / w)
        val column = p.q + (if (hex) floorDiv(p.r, 2) else 0)
        if (column > 0 && column < w - 1 && p.r > 0 && p.r < height - 1 && !avoid[i]) cells.add(p)
    }
    val out = ArrayList<Mirror>()
    val near = BooleanArray(w * height)
    fun index(p: Pt) = if (hex) hexCell(p, w) else p.r * w + p.q
    var tries = 0
    while (out.size < count && cells.isNotEmpty() && tries < count * 40) {
        tries++
        val p = cells[rng.below(cells.size)]
        if (near[index(p)]) continue
        if (hex) out.add(Mirror(p, rng.below(3))) else out.add(Mirror(p, if (rng.next() < 0.5) 0 else 1))
        near[index(p)] = true
        for (d in 0 until (if (hex) 6 else 4)) {
            val q = if (hex) Pt(p.q + hexDq[d], p.r + hexDr[d]) else Pt(p.q + sqDx[d], p.r + sqDy[d])
            near[index(q)] = true
        }
    }
    return out
}

fun knotsFor(d: Double): Int = knotsWanted(300.0 * jsPow(dmax(0.0, d) / 100.0, 1.3))

private fun woven(
    hex: Boolean, w: Int, height: Int, d: Double, rng: Rng, style: Style, longRopes: Boolean, mirrorCount: Int, coreWanted: Boolean,
): Board? {
    val area = w * height
    val strength = d / 100.0
    val length = if (longRopes) imin(w, height) * 2 else imax(7, jsRound((imin(w, height) * 2).toDouble()))
    val core = if (coreWanted && !longRopes) repeatedCore(hex, w, height, d, rng) else null
    var mirrors: List<Mirror> = emptyList()
    if (mirrorCount > 0) {
        val avoid = BooleanArray(area)
        if (core != null) {
            val tracks = if (hex) hexCompileExn(w, height, emptyList(), somePaths(core.ropes)).tracks
            else sqTracks(somePaths(core.ropes), w, height, SqMirrors.empty())!!
            for (t in tracks) for (x in t) avoid[x] = true
        }
        mirrors = placeMirrors(hex, w, height, mirrorCount, rng, avoid)
        if (mirrors.isEmpty()) return null
    }
    val iropes = core?.ropes ?: emptyList()
    val istops = core?.stops ?: emptyList()
    val iplan = core?.plan
    val kf = knotsFor(d).toDouble()
    if (hex) {
        val knots = imax(
            imax(if (area >= 30 && d >= 20.0) 1 else 0, jsRound(area / (if (longRopes) 50.0 else 32.0) * strength * strength)),
            if (longRopes) 0 else jsRound(kf * dmin(1.0, area / 150.0) * 0.7),
        )
        val traps = if (longRopes) 0 else jsRound(kf * dmin(1.0, area / 150.0))
        val raw = hexBuild(
            rng,
            HexCfg(
                w = w, h = height, stage = jsRound(d * 0.59), coverage = 0.99, length = length,
                tapDepth = strength * 8.0, mirrors = mirrors, knots = knots, traps = traps,
                initialRopes = iropes, initialStops = istops, initialPlan = iplan,
            ),
        ) ?: return null
        val turning = if (mirrors.isNotEmpty()) hexTurning(w, height, mirrors, raw.ropes) else emptyList()
        return Board(true, w, height, raw.ropes, mirrors.filter { containsInt(turning, hexCell(it.cell, w)) }, emptyList(), raw.plan)
    }
    val knots = if (longRopes) jsRound(area / 40.0 * strength) else knotsFor(d)
    val traps = if (longRopes) jsRound(area / 70.0 * strength) else knotsFor(d)
    val mmap = SqMirrors.sized(area)
    for (m in mirrors) mmap.set(m.cell.r * w + m.cell.q, m.kind)
    val raw = weave(
        rng,
        WeaveCfg(
            w = w, h = height,
            lenLo = if (longRopes) 6 else style.lenLo,
            lenHi = if (longRopes) length else imax(style.lenLo, style.lenHi(imin(w, height))),
            minLen = if (longRopes) 2 else style.minLen,
            straight = style.straight, cover = 0.99, tapDepth = strength * 8.0,
            tie = knots, bait = traps, pull = if (longRopes) 5 else 3, mirrors = mmap,
            initialRopes = iropes, initialStops = istops, initialPlan = iplan,
        ),
    ) ?: return null
    val used = BooleanArray(area)
    if (mirrors.isNotEmpty()) {
        for (t in sqTracks(somePaths(raw.ropes), w, height, mmap)!!) for (c in t) used[c] = true
    }
    return Board(false, w, height, raw.ropes, mirrors.filter { used[it.cell.r * w + it.cell.q] }, emptyList(), raw.taps)
}

private fun addSpinners(start: Board, rng: Rng, count: Int): Board? {
    var board = start
    for (round in 0 until count) {
        val g = board.geo()
        val blocked = BooleanArray(board.w * board.h)
        for (path in board.ropes) for (p in path) blocked[g.cell(p)] = true
        for (m in board.mirrors) blocked[g.cell(m.cell)] = true
        for (p in board.springs) blocked[g.cell(p)] = true
        for (path in board.ropes) {
            val (dq, dr) = g.direction(path)
            val p = Pt(lastPt(path).q + dq, lastPt(path).r + dr)
            if (g.inside(p)) blocked[g.cell(p)] = true
        }
        val manual = board.replayPlan(g, board.plan).taps
        val routes = ArrayList<Pt>()
        var paths: List<Path?> = somePaths(board.ropes)
        for (step in 0 until manual) {
            val i = board.plan[step]
            val mv = g.tap(paths, i)!!
            val len = paths[i]!!.size
            for (k in len until mv.route.size) routes.add(mv.route[k])
            paths = mv.paths
        }
        val seen = HashSet<Pt>()
        fun fresh(group: List<Pt>): List<Pt> {
            val cells = ArrayList<Pt>()
            for (p in group) {
                if (!g.inside(p) || blocked[g.cell(p)] || p in seen) continue
                seen.add(p)
                cells.add(p)
            }
            for (i in cells.size - 1 downTo 1) {
                val j = rng.below(i + 1)
                val t = cells[i]
                cells[i] = cells[j]
                cells[j] = t
            }
            return cells
        }

        val b0 = board
        fun tryCells(cells: List<Pt>): Board? {
            // Eager, like the JS (map then find): every candidate is evaluated.
            val first = cells.take(16).map { withSpinner(b0, it) }
            for (x in first) if (x != null) return x
            val second = cells.take(8).map { searchSpinner(b0, it) }
            for (x in second) if (x != null) return x
            return null
        }

        board = tryCells(fresh(routes)) ?: tryCells(fresh(waysOut(board))) ?: return null
    }
    return board
}

private fun waysOut(board: Board): List<Pt> {
    val out = ArrayList<Pt>()
    val w = board.w
    if (board.hex) {
        val tracks = hexCompileExn(board.w, board.h, board.mirrors, somePaths(board.ropes)).tracks
        for (i in tracks.indices) {
            val t = tracks[i]
            for (k in board.ropes[i].size until t.size) out.add(hexPoint(t[k], w))
        }
    } else {
        val tracks = sqTracks(somePaths(board.ropes), board.w, board.h, SqMirrors.ofBoard(board))!!
        for (i in tracks.indices) {
            val t = tracks[i]
            for (k in board.ropes[i].size until t.size) out.add(Pt(t[k] % w, t[k] / w))
        }
    }
    return out
}

private fun withSpinner(board: Board, cell: Pt): Board? {
    val b = board.withSprings(board.springs + cell, board.plan)
    val g = b.geo()
    var paths: List<Path?> = somePaths(b.ropes)
    for (step in b.plan.indices) {
        val i = b.plan[step]
        val mv = g.tap(paths, i) ?: return null
        if (mv.event == EV_BOUNCE && lastPt(mv.route) == cell) {
            val a = b.plan.subList(0, step + 1) + i + b.plan.subList(step + 1, b.plan.size)
            val z = b.plan + i
            for (plan in listOf(a, z)) if (bounceStep(b, g, plan, cell) == step) return b.withPlan(plan)
            return null
        }
        paths = mv.paths
    }
    return null
}

private fun searchSpinner(board: Board, cell: Pt): Board? {
    val b = board.withSprings(board.springs + cell, board.plan)
    val g = b.geo()
    val solution = b.solve(g, somePaths(b.ropes), jsRound(12000.0 / b.ropes.size), board.plan)
    if (solution.solved == true && bounceStep(b, g, solution.moves, cell) >= 0) return b.withPlan(solution.moves)
    return null
}

private fun bounceStep(b: Board, g: Geo, plan: List<Int>, at: Pt): Int {
    val played = b.replayPlan(g, plan)
    if (!played.solved) return -1
    val start = somePaths(b.ropes)
    var paths: List<Path?> = start
    for (step in 0 until played.taps) {
        val mv = g.tap(paths, plan[step])!!
        if (mv.event == EV_BOUNCE && lastPt(mv.route) == at) {
            val m = g.tap(start, plan[step])
            return if (m != null && m.event == EV_BOUNCE) -1 else step
        }
        paths = mv.paths
    }
    return -1
}

private fun featuresUsed(b: Board, g: Geo): Boolean {
    val wanted = BooleanArray(b.w * b.h)
    var left = 0
    for (p in b.springs) {
        if (!wanted[g.cell(p)]) {
            wanted[g.cell(p)] = true
            left++
        }
    }
    for (m in b.mirrors) {
        if (!wanted[g.cell(m.cell)]) {
            wanted[g.cell(m.cell)] = true
            left++
        }
    }
    var paths: List<Path?> = somePaths(b.ropes)
    for (i in b.plan) {
        val mv = g.tap(paths, i) ?: return false
        val len = paths[i]!!.size
        for (k in len until mv.route.size) {
            val p = mv.route[k]
            if (g.inside(p) && wanted[g.cell(p)]) {
                wanted[g.cell(p)] = false
                left--
            }
        }
        paths = mv.paths
    }
    return left == 0
}

private class FeatureStats(val usedMirrors: Int, val usedSprings: Int, val manualMirrors: Int, val manualSprings: Int)

private fun featureStats(b: Board, g: Geo, plan: List<Int>, manual: Int): FeatureStats? {
    val area = b.w * b.h
    val turned = BooleanArray(area)
    val bounced = BooleanArray(area)
    val mturned = BooleanArray(area)
    val mbounced = BooleanArray(area)
    var paths: List<Path?> = somePaths(b.ropes)
    for (step in plan.indices) {
        val i = plan[step]
        val path = paths[i]
        val mv = g.tap(paths, i) ?: return null
        val len = path!!.size
        for (at in len until mv.route.size) {
            val p = mv.route[at]
            if (!g.inside(p)) continue
            val m = g.mirror[g.cell(p)]
            if (m < 0) continue
            val before = mv.route[at - 1]
            val dq = p.q - before.q
            val dr = p.r - before.r
            val o = if (b.hex) {
                val d = hexReflect(hexDirIndex(dq, dr), m)
                D2(hexDq[d], hexDr[d])
            } else {
                turn(m, dq, dr)
            }
            if (o.x != dq || o.y != dr) {
                turned[g.cell(p)] = true
                if (step < manual) mturned[g.cell(p)] = true
            }
        }
        if (mv.event == EV_BOUNCE) {
            val c = g.cell(lastPt(mv.route))
            bounced[c] = true
            if (step < manual) mbounced[c] = true
        }
        paths = mv.paths
    }
    return FeatureStats(turned.count { it }, bounced.count { it }, mturned.count { it }, mbounced.count { it })
}

private fun regional(b: Board): Boolean {
    if (b.w < 8 || b.h < 8) return true
    val area = IntArray(4)
    val used = IntArray(4)
    fun zone(p: Pt): Int {
        val col = p.q + (if (b.hex) floorDiv(p.r, 2) else 0)
        return (if (col >= b.w / 2.0) 1 else 0) + 2 * (if (p.r >= b.h / 2.0) 1 else 0)
    }
    for (i in 0 until b.w * b.h) {
        val p = if (b.hex) hexPoint(i, b.w) else Pt(i % b.w, i / b.w)
        area[zone(p)]++
    }
    for (path in b.ropes) for (p in path) used[zone(p)]++
    for (i in 0 until 4) if (!(used[i].toDouble() / area[i] >= 0.55)) return false
    return true
}

private fun trivial(b: Board, g: Geo): Boolean {
    if (b.ropes.size <= 3) return false
    val start = somePaths(b.ropes)
    for (i in b.ropes.indices) {
        val mv = g.tap(start, i)
        if (mv != null && b.allFree(g, mv.paths)) return true
    }
    return false
}

private fun postpone(b: Board, g: Geo, plan: List<Int>): List<Int> {
    var best = plan
    var taps = b.replayPlan(g, plan).taps
    for (k in imin(taps, best.size) - 1 downTo 0) {
        val i = best[k]
        if (indexFrom(best, i, k + 1) >= 0) continue
        val trial = ArrayList(best.subList(0, k))
        for (j in k + 1 until best.size) trial.add(best[j])
        trial.add(i)
        val r = b.replayPlan(g, trial)
        if (r.solved && r.taps < taps) {
            best = trial
            taps = r.taps
        }
    }
    return best
}

/** Par: unneeded exits postponed to the automatic release, then a bounded search. */
private fun score(b: Board, g: Geo, skip: Boolean): Par {
    if (skip) return Par(ArrayList(b.plan), b.replayPlan(g, b.plan).taps, false)
    val budget = 2500
    if (b.springs.isEmpty() && !b.hex) {
        val paths = somePaths(b.ropes)
        val start = sqPostponeExits(paths, b.w, b.h, b.plan, g.sqm) ?: b.plan
        return sqFewestPlayerTaps(paths, b.w, b.h, start, budget, g.sqm)!!
    }
    if (b.springs.isEmpty()) {
        val start = hexPostponeExits(b.w, b.h, b.mirrors, b.ropes, b.plan) ?: b.plan
        return hexFewestPlayerTaps(b.w, b.h, b.mirrors, b.ropes, start, budget)
    }
    val start = postpone(b, g, b.plan)
    if (b.ropes.size <= 12) return b.minimumTaps(g, start, 1200)
    return Par(ArrayList(start), b.replayPlan(g, start).taps, false)
}

private fun casualRate(b: Board, g: Geo, rng: Rng, games: Int): Double {
    if (b.springs.isEmpty() && !b.hex) return sqCasualWins(somePaths(b.ropes), b.w, b.h, rng, games, g.sqm)
    if (b.springs.isEmpty()) return hexCasualWins(b.w, b.h, b.mirrors, b.ropes, rng, games)
    var wins = 0
    for (game in 0 until games) {
        var paths: List<Path?> = somePaths(b.ropes)
        for (t in 0 until b.ropes.size * 6 + 20) {
            val moves = ArrayList<Move>()
            for (i in paths.indices) {
                if (paths[i] != null) {
                    val m = g.tap(paths, i)
                    if (m != null) moves.add(m)
                }
            }
            if (moves.isEmpty()) break
            val exits = moves.filter { it.event == EV_EXIT }
            val pool = if (exits.isNotEmpty()) exits else moves
            paths = pool[rng.below(pool.size)].paths
            if (allGone(paths)) {
                wins++
                break
            }
        }
    }
    return wins.toDouble() / imax(1, games)
}

fun targetChallenge(d: Double): Double = 0.5 + 9.5 * jsPow(dmax(0.0, dmin(100.0, d)) / 100.0, 1.3)

fun winCeiling(d: Double): Double = 1.0 - 0.5 * dmax(0.0, dmin(1.0, (d - 30.0) / 70.0))

fun gridGenerate(s: Spec): Level? {
    val w = s.w
    val height = s.h
    val d = s.difficulty
    val rng = rngOf("grid/3/${s.seed}")
    val roll = rng.next()
    val twisty = imin(w, height) >= 7 && d >= 35.0
    val style = styles[if (roll < 0.4) 0 else (if (roll < 0.73 || !twisty) 1 else 2)]
    val colossal = s.colossal
    val strength = d / 100.0
    val spinnerCount = if (s.springs) imax(1, imax(1, s.minSprings)) else 0
    val minM = if (s.minMirrors > 0) s.minMirrors else 2
    val mirrorCount = if (!s.mirrors) 0
    else imin(jsRound((w * height) / 14.0), if (s.hex) 2 * minM + 2 else minM + 2 + jsRound(2.0 * strength))
    val hardness = dmax(0.0, (d - 40.0) / 60.0)
    val sampleLimit = if (colossal) 3 else 10
    val minCoverage = if (w * height <= 48) 0.8 else 0.85
    val target = targetChallenge(d)
    val ceiling = winCeiling(d)
    var best: Level? = null
    var bestValue = -1.0e300
    for (attempt in 0 until sampleLimit) {
        val wantsCore = d >= 60.0 && attempt % 2 == 0
        var cand = woven(s.hex, w, height, d, rng, style, colossal, mirrorCount, wantsCore)
        if (spinnerCount > 0 && cand != null && valid(cand, cand.geo())) cand = addSpinners(cand, rng, spinnerCount)
        if (cand == null) continue
        val b = cand
        val g = b.geo()
        val start = somePaths(b.ropes)
        if (b.w != w || b.h != height || b.ropes.size < 2 || !valid(b, g) || b.allFree(g, start)) continue
        if ((s.mirrors && b.mirrors.isEmpty()) || (s.springs && b.springs.isEmpty())) continue
        val density = coverage(b)
        if (density < minCoverage || !regional(b)) continue
        val replayed = b.replayPlan(g, b.plan)
        if (!replayed.solved || !featuresUsed(b, g)) continue
        val result = score(b, g, colossal)
        if (b.mirrors.isNotEmpty() || b.springs.isNotEmpty()) {
            val m = featureStats(b, g, result.plan, result.par)
            if (m != null &&
                (b.mirrors.size < s.minMirrors ||
                    b.springs.size < s.minSprings ||
                    m.usedMirrors != b.mirrors.size ||
                    m.usedSprings != b.springs.size ||
                    m.manualMirrors < s.minMirrors ||
                    m.manualSprings < s.minSprings)
            ) continue
        }
        val played = b.replayPlan(g, result.plan)
        var slides = 0
        var bounces = 0
        var anySlide = false
        for (k in played.events.indices) {
            val e = played.events[k]
            if (e == EV_SLIDE) {
                anySlide = true
                if (k < result.par) slides++
            } else if (e == EV_BOUNCE && k < result.par) {
                bounces++
            }
        }
        if ((s.requireSlide || density < 0.85) && !anySlide) continue
        if (result.par * 3 < b.ropes.size || trivial(b, g)) continue
        val inter = if (colossal) 0.0 else interaction(b, g, result.plan, result.par)
        val wins = if (colossal) 1.0
        else casualRate(b, g, rngOf("casual/${s.seed}/$attempt"), if (b.springs.isNotEmpty()) 10 else 32)
        val work = (slides + bounces).toDouble()
        val challenge = work + 6.0 * (1.0 - wins)
        val value = density * 3.0 -
            abs(challenge - target) * 0.5 -
            dmax(0.0, wins - ceiling) * 4.0 +
            (if (colossal) 0.0 else hardness * inter * 0.25)
        if (value > bestValue) {
            bestValue = value
            best = Level(b.withPlan(result.plan), result.par, result.exact, density, wins, challenge, "")
        }
        if (colossal || (density >= 0.9 && abs(challenge - target) <= 0.5 && wins <= ceiling)) break
    }
    return best
}
