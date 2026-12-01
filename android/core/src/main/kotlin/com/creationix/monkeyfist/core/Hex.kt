// Hex boards without spinners: the woven builder and the compact offset kernels of
// hex/engine.js. Axial q/r coordinates; cell indices are offset columns.
package com.creationix.monkeyfist.core

val hexDq = intArrayOf(1, 0, -1, -1, 0, 1)
val hexDr = intArrayOf(0, 1, 1, 0, -1, -1)

fun hexInside(w: Int, h: Int, p: Pt): Boolean =
    p.r >= 0 && p.r < h && p.q + floorDiv(p.r, 2) >= 0 && p.q + floorDiv(p.r, 2) < w

fun hexCell(p: Pt, w: Int): Int = p.r * w + p.q + floorDiv(p.r, 2)

fun hexPoint(c: Int, w: Int): Pt {
    val r = c / w
    return Pt(c % w - r / 2, r)
}

fun hexReflect(d: Int, axis: Int): Int = ((2 * axis - d) % 6 + 6) % 6

fun hexDirIndex(dq: Int, dr: Int): Int {
    for (d in 0 until 6) if (hexDq[d] == dq && hexDr[d] == dr) return d
    return -1
}

fun hexMirrors(w: Int, h: Int, mirrors: List<Mirror>): SqMirrors {
    val m = SqMirrors.sized(w * h)
    for (x in mirrors) m.set(hexCell(x.cell, w), x.kind)
    return m
}

/**
 * Append the cells ahead of `head` moving in direction d, to the edge; false if
 * the way out would enter a cell twice. Turning mirror cells go to `turns`.
 */
private fun rayTrack(w: Int, h: Int, head: Int, d0: Int, m: SqMirrors, out: MutableList<Int>, turns: MutableList<Int>?): Boolean {
    val start = out.size
    var p = hexPoint(head, w)
    var d = d0
    var turned = false
    while (true) {
        p = Pt(p.q + hexDq[d], p.r + hexDr[d])
        if (!hexInside(w, h, p)) break
        val c = hexCell(p, w)
        val axis = m.get(c)
        out.add(c)
        if (axis >= 0) {
            val e = hexReflect(d, axis)
            if (e != d) {
                turned = true
                if (turns != null && !containsInt(turns, c)) turns.add(c)
            }
            d = e
            if (out.size - start > 2 * w * h) return false
        }
    }
    return !(turned && hasDup(out, start))
}

private fun exitIndex(w: Int, path: Path, m: SqMirrors): Int {
    val (dq, dr) = headDir(path)
    val d = hexDirIndex(dq, dr)
    val axis = m.get(hexCell(lastPt(path), w))
    return if (axis < 0) d else hexReflect(d, axis)
}

/** Mirror cells on which some rope's way out actually turns. */
fun hexTurning(w: Int, h: Int, mirrors: List<Mirror>, paths: List<Path>): MutableList<Int> {
    val bent = hexMirrors(w, h, mirrors)
    val turns = ArrayList<Int>()
    for (path in paths) rayTrack(w, h, hexCell(lastPt(path), w), exitIndex(w, path, bent), bent, ArrayList(), turns)
    return turns
}

class HexBoard(
    val w: Int,
    val n: Int,
    val tracks: List<IntArray>,
    val lengths: IntArray,
    val offsets: IntArray,
    val occupied: IntArray,
    val at: IntArray,
    val reach: IntArray,
    var left: Int,
) {
    /** Where rope i would stop: its new offset, -1 if it would leave, -2 if gone. */
    fun to(i: Int): Int {
        if (i < 0 || i >= n || offsets[i] < 0) return -2
        val track = tracks[i]
        val length = lengths[i]
        var p = offsets[i] + length
        while (p < track.size && occupied[track[p]] < 0) p++
        return if (p == track.size) -1 else p - length
    }

    fun place(i: Int, target: Int) {
        val from = offsets[i]
        val track = tracks[i]
        val length = lengths[i]
        if (from >= 0) {
            for (j in from until from + length) occupied[track[j]] = -1
            left--
        }
        if (target >= 0) {
            for (j in target until target + length) {
                occupied[track[j]] = i
                at[track[j]] = j
            }
            left++
        }
        offsets[i] = target
    }

    fun free(): Boolean {
        for (i in 0 until n) if (offsets[i] >= 0 && to(i) != -1) return false
        return true
    }

    fun paths(): MutableList<Path?> = MutableList(n) { i ->
        if (offsets[i] < 0) null else {
            val t = tracks[i]
            List(lengths[i]) { j -> hexPoint(t[offsets[i] + j], w) }
        }
    }

    /** Optimistically let every rope use cells another could eventually vacate. */
    private fun relaxed(): IntArray {
        for (i in 0 until n) reach[i] = offsets[i]
        var changed = true
        while (changed) {
            changed = false
            for (i in 0 until n) {
                if (reach[i] < 0) continue
                val track = tracks[i]
                val length = lengths[i]
                var next = reach[i]
                while (true) {
                    val j = next + length
                    if (j >= track.size) {
                        next = -1
                        break
                    }
                    val c = track[j]
                    val owner = occupied[c]
                    if (owner >= 0 && reach[owner] >= 0 && (if (owner == i) next else reach[owner]) <= at[c]) break
                    next++
                }
                if (next != reach[i]) {
                    reach[i] = next
                    changed = true
                }
            }
        }
        return reach
    }

    fun dead(): Boolean {
        val r = relaxed()
        for (i in 0 until n) if (r[i] >= 0) return true
        return false
    }

    fun frozen(): MutableList<Int> {
        val r = relaxed()
        val out = ArrayList<Int>()
        for (i in 0 until n) if (offsets[i] >= 0 && r[i] == offsets[i]) out.add(i)
        return out
    }
}

fun hexCompile(w: Int, h: Int, mirrors: List<Mirror>, paths: List<Path?>): HexBoard? {
    val n = paths.size
    val area = w * h
    val tracks = ArrayList<IntArray>()
    val lengths = IntArray(n)
    val offsets = IntArray(n) { -1 }
    val occupied = IntArray(area) { -1 }
    val at = IntArray(area)
    val bent = hexMirrors(w, h, mirrors)
    var left = 0
    for (i in 0 until n) {
        val path = paths[i]
        if (path == null) {
            tracks.add(IntArray(0))
            continue
        }
        val track = ArrayList<Int>(path.size + w + h)
        for (p in path) track.add(hexCell(p, w))
        for (j in track.indices) {
            occupied[track[j]] = i
            at[track[j]] = j
        }
        if (bent.size > 0) {
            if (!rayTrack(w, h, track[track.size - 1], exitIndex(w, path, bent), bent, track, null)) return null
        } else {
            val (dq, dr) = headDir(path)
            var p = Pt(lastPt(path).q + dq, lastPt(path).r + dr)
            while (hexInside(w, h, p)) {
                track.add(hexCell(p, w))
                p = Pt(p.q + dq, p.r + dr)
            }
        }
        tracks.add(track.toIntArray())
        lengths[i] = path.size
        offsets[i] = 0
        left++
    }
    return HexBoard(w, n, tracks, lengths, offsets, occupied, at, IntArray(n), left)
}

fun hexCompileExn(w: Int, h: Int, mirrors: List<Mirror>, paths: List<Path?>): HexBoard =
    hexCompile(w, h, mirrors, paths) ?: throw GenError("A rope's way out passes a cell twice")

fun hexReplay(w: Int, h: Int, mirrors: List<Mirror>, moves: List<Int>, paths: List<Path?>): Replayed {
    val board = hexCompileExn(w, h, mirrors, paths)
    val events = ArrayList<Int>()
    var taps = 0
    var automatic = false
    for (i in moves) {
        val target = board.to(i)
        if (target == -2 || target == board.offsets[i]) return Replayed(false, taps, events, board.paths())
        if (!automatic) taps++
        board.place(i, target)
        events.add(if (target < 0) EV_EXIT else EV_SLIDE)
        if (board.free()) automatic = true
    }
    return Replayed(board.left == 0, taps, events, board.paths())
}

fun hexSolve(w: Int, h: Int, mirrors: List<Mirror>, paths: List<Path?>, budget: Int, prefer: List<Int>): Solved {
    val board = hexCompileExn(w, h, mirrors, paths)
    val seen = HashSet<String>()
    val moves = ArrayList<Int>()
    var nodes = 0
    var exhausted = false
    fun search(pi: Int): Boolean {
        if (board.left == 0) return true
        val state = keyOf(board.offsets.asList())
        if (state in seen) return false
        nodes++
        if (nodes > budget) {
            exhausted = true
            return false
        }
        seen.add(state)
        if (board.dead()) return false
        val p0 = if (pi < prefer.size) prefer[pi] else -1
        val tries = ArrayList<D2>()
        for (i in paths.indices) {
            val target = board.to(i)
            if (target != -2 && target != board.offsets[i]) tries.add(D2(i, target))
        }
        ssort(tries) { a, b ->
            if (a.x == p0) -1
            else if (b.x == p0) 1
            else (if (a.y < 0) 0 else 1) - (if (b.y < 0) 0 else 1)
        }
        for (t in tries) {
            val i = t.x
            val from = board.offsets[i]
            board.place(i, t.y)
            moves.add(i)
            if (search(if (i == p0) pi + 1 else pi)) return true
            board.place(i, from)
            moves.removeAt(moves.size - 1)
            if (exhausted) break
        }
        return false
    }

    val solved = search(0)
    return Solved(if (solved) true else (if (exhausted) null else false), if (solved) moves else ArrayList(), nodes)
}

fun hexPostponeExits(w: Int, h: Int, mirrors: List<Mirror>, ropes: List<Path>, plan: List<Int>): MutableList<Int>? {
    val start = somePaths(ropes)
    var best: MutableList<Int> = ArrayList(plan)
    var result = hexReplay(w, h, mirrors, best, start)
    if (!result.solved) return null
    for (round in 0 until 2) {
        var improved = false
        for (k in best.size - 1 downTo 0) {
            val i = best[k]
            if (indexFrom(best, i, k + 1) >= 0) continue
            val trial = ArrayList(best.subList(0, k))
            for (j in k + 1 until best.size) trial.add(best[j])
            trial.add(i)
            val r = hexReplay(w, h, mirrors, trial, start)
            if (r.solved && r.taps < result.taps) {
                best = trial
                result = r
                improved = true
            }
        }
        if (!improved) break
    }
    return best
}

fun hexCasualWins(w: Int, h: Int, mirrors: List<Mirror>, ropes: List<Path>, rng: Rng, games: Int): Double {
    var wins = 0
    val exits = ArrayList<Int>()
    val moves = ArrayList<Int>()
    val start = somePaths(ropes)
    for (g in 0 until games) {
        val b = hexCompileExn(w, h, mirrors, start)
        while (true) {
            exits.clear()
            moves.clear()
            for (i in ropes.indices) {
                if (b.offsets[i] >= 0) {
                    val t = b.to(i)
                    if (t == -1) {
                        exits.add(i)
                    } else if (t != b.offsets[i]) {
                        moves.add(i)
                        moves.add(t)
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

private class Choice(val i: Int, val to: Int, val r: Int)

fun hexFewestPlayerTaps(w: Int, h: Int, mirrors: List<Mirror>, ropes: List<Path>, fallback: List<Int>, budget: Int): Par {
    val start = somePaths(ropes)
    val verified = hexReplay(w, h, mirrors, fallback, start)
    if (!verified.solved) throw GenError("Par requires a replayable Hex solution")
    val b = hexCompileExn(w, h, mirrors, start)
    val n = b.n
    val moves = ArrayList<Int>()
    val tried = HashMap<String, Int>()
    val rank = IntArray(n) { 1000000 }
    val later = IntArray(n) { 1000000 }
    for (step in fallback.indices) {
        val id = fallback[step]
        if (rank[id] == 1000000) rank[id] = step
        later[id] = step
    }
    var nodes = 0
    var exhausted = false
    val blockers = BooleanArray(n)
    fun bound(): Int {
        blockers.fill(false)
        var count = 0
        for (i in 0 until n) {
            if (b.offsets[i] >= 0) {
                val t = b.tracks[i]
                for (k in b.offsets[i] + b.lengths[i] until t.size) {
                    val owner = b.occupied[t[k]]
                    if (owner >= 0 && !blockers[owner]) {
                        blockers[owner] = true
                        count++
                    }
                }
            }
        }
        return count
    }

    fun search(remaining: Int): Boolean {
        if (b.free()) return true
        if (remaining == 0 || bound() > remaining) return false
        nodes++
        if (nodes > budget) {
            exhausted = true
            return false
        }
        val state = keyOf(b.offsets.asList())
        val t0 = tried[state]
        if (t0 != null && t0 >= remaining) return false
        if (b.dead()) {
            tried[state] = 1000000
            return false
        }
        val choices = ArrayList<Choice>()
        for (i in 0 until n) {
            val to = b.to(i)
            if (to != -2 && to != b.offsets[i]) choices.add(Choice(i, to, if (b.offsets[i] != 0) later[i] else rank[i]))
        }
        ssort(choices) { a, c -> if (a.r != c.r) a.r.compareTo(c.r) else a.i.compareTo(c.i) }
        for (t in choices) {
            val from = b.offsets[t.i]
            b.place(t.i, t.to)
            moves.add(t.i)
            if (search(remaining - 1)) return true
            moves.removeAt(moves.size - 1)
            b.place(t.i, from)
            if (exhausted) return false
        }
        tried[state] = remaining
        return false
    }

    var taps = imax(1, bound())
    while (taps < verified.taps && !exhausted) {
        if (search(taps)) {
            val manual = moves.size
            for (i in 0 until n) if (b.offsets[i] >= 0) moves.add(i)
            return Par(moves, manual, true)
        }
        taps++
    }
    return Par(ArrayList(fallback), verified.taps, !exhausted)
}

private class HexIntent(val moves: MutableList<Int>, val cost: Int)

/** Replay exact slide destinations (stops are head cells, in order per rope). */
private fun hexIntentions(
    w: Int, h: Int, mirrors: List<Mirror>, ropes: List<Path>, stops: List<List<Int>>, certificate: List<Int>?,
): HexIntent? {
    val b = hexCompileExn(w, h, mirrors, somePaths(ropes))
    val n = ropes.size
    val done = IntArray(n)
    val released = IntArray(w * h)
    val movedAt = IntArray(n)
    val moves = ArrayList<Int>()
    var cost = 0
    fun step(i: Int): Boolean {
        val from = b.offsets[i]
        val target = b.to(i)
        if (target == -2 || target == from) return false
        val expected = stops[i]
        val stop = if (done[i] < expected.size) expected[done[i]] else -1
        val length = b.lengths[i]
        val track = b.tracks[i]
        if (stop >= 0) {
            if (target < 0 || track[target + length - 1] != stop) return false
        } else if (target != -1) {
            return false
        }
        var layer = movedAt[i]
        val end = if (target < 0) track.size else target + length
        for (j in from + length until end) layer = imax(layer, released[track[j]])
        if (target >= 0) {
            val owner = b.occupied[track[end]]
            if (owner >= 0) layer = imax(layer, movedAt[owner])
        }
        layer++
        movedAt[i] = layer
        val stopAt = if (target < 0) from + length else imin(from + length, target)
        for (j in from until stopAt) released[track[j]] = layer
        b.place(i, target)
        done[i]++
        moves.add(i)
        if (target < 0) cost += layer
        return true
    }

    if (certificate != null) {
        for (i in certificate) if (!step(i)) return null
    } else {
        var changed = true
        while (changed && b.left > 0) {
            changed = false
            for (i in n - 1 downTo 0) if (step(i)) changed = true
        }
    }
    return if (b.left > 0) null else HexIntent(moves, cost)
}

class HexCfg(
    val w: Int,
    val h: Int,
    val stage: Int,
    val coverage: Double,
    val length: Int,
    val tapDepth: Double,
    val mirrors: List<Mirror>,
    val knots: Int,
    val traps: Int,
    val initialRopes: List<Path>,
    val initialStops: List<List<Int>>,
    val initialPlan: List<Int>?,
)

class HexBuilt(val ropes: List<Path>, val plan: List<Int>)

private class HexShape(val path: Path, val ids: List<Int>, val ray: List<Int>, val turns: List<Int>)

private class TrapSpot(val c: Int, val d: Int, val gap: Int, val cells: List<Int>)

fun hexBuild(rng: Rng, cfg: HexCfg): HexBuilt? {
    val w = cfg.w
    val h = cfg.h
    val area = w * h
    val points = List(area) { hexPoint(it, w) }
    val neighbours = List(area) { c ->
        IntArray(6) { d ->
            val q = Pt(points[c].q + hexDq[d], points[c].r + hexDr[d])
            if (hexInside(w, h, q)) hexCell(q, w) else -1
        }
    }
    val occupied = IntArray(area) { -1 }
    val seen = IntArray(area)
    val forward = IntArray(area)
    val mirrors = cfg.mirrors
    val ropes = ArrayList<Path>()
    val stops = ArrayList<List<Int>>()
    var stamp = 0
    var covered = 0
    var knots = 0
    var result = HexIntent(ArrayList(), 0)
    val bent = hexMirrors(w, h, mirrors)
    val tile = BooleanArray(area)
    for (c in bent.keys) tile[c] = true
    val kept = BooleanArray(area)
    fun free(c: Int): Boolean = c >= 0 && occupied[c] < 0 && !tile[c] && !kept[c]

    fun ray(head: Int, d: Int): MutableList<Int>? {
        val out = ArrayList<Int>()
        if (bent.size > 0) return if (rayTrack(w, h, head, d, bent, out, null)) out else null
        var c = neighbours[head][d]
        while (c >= 0) {
            out.add(c)
            c = neighbours[c][d]
        }
        return out
    }

    fun intent(cert: List<Int>?): HexIntent? = hexIntentions(w, h, mirrors, ropes, stops, cert)

    fun shape(want: Int, aim: D2?): HexShape? {
        val minimum = 2
        var head = aim?.x ?: -1
        if (aim == null) {
            for (k in 0 until 24) {
                val c = rng.below(area)
                if (free(c)) {
                    head = c
                    break
                }
            }
        }
        if (head < 0) return null
        val dir = aim?.y ?: rng.below(6)
        val back = (dir + 3) % 6
        val second = neighbours[head][back]
        if (!free(second)) return null
        val turns = ArrayList<Int>()
        val ahead = ArrayList<Int>()
        if (bent.size > 0) {
            if (!rayTrack(w, h, head, dir, bent, ahead, turns)) return null
        } else {
            var c = neighbours[head][dir]
            while (c >= 0) {
                ahead.add(c)
                c = neighbours[c][dir]
            }
        }
        stamp++
        val body = arrayListOf(head, second)
        seen[head] = stamp
        seen[second] = stamp
        for (c in ahead) forward[c] = stamp
        if (forward[second] == stamp) return null
        var previous = back
        while (body.size < want) {
            val choices = ArrayList<Int>()
            val tip = body[body.size - 1]
            for (d in 0 until 6) {
                val c = neighbours[tip][d]
                if (free(c) && seen[c] != stamp && forward[c] != stamp) choices.add(d)
            }
            if (choices.isEmpty()) break
            previous = if (containsInt(choices, previous) && rng.next() < 0.38) previous else choices[rng.below(choices.size)]
            val c = neighbours[tip][previous]
            seen[c] = stamp
            body.add(c)
        }
        if (body.size < minimum) return null
        val ids = body.reversed()
        return HexShape(ids.map { points[it] }, ids, ahead, turns)
    }

    // Optional repeated-slide core, replayed before any gap-filling additions.
    if (cfg.initialRopes.isNotEmpty()) {
        val used = BooleanArray(area)
        var size = 0
        for (path in cfg.initialRopes) {
            if (path.size < 2) return null
            for (p in path) if (!hexInside(w, h, p) || used[hexCell(p, w)]) return null
            for (p in path) {
                used[hexCell(p, w)] = true
                size++
            }
            ropes.add(ArrayList(path))
        }
        val core = hexCompileExn(w, h, mirrors, somePaths(ropes))
        for (i in ropes.indices) {
            val offs = if (i < cfg.initialStops.size) cfg.initialStops[i] else emptyList()
            stops.add(offs.map { o -> core.tracks[i][o + core.lengths[i] - 1] })
        }
        result = intent(cfg.initialPlan) ?: return null
        for (i in ropes.indices) for (p in ropes[i]) occupied[hexCell(p, w)] = i
        covered = size
        knots = stops.count { it.isNotEmpty() }
    }
    // Mutual-wait pairs: at least one rope of each must slide.
    val stage = cfg.stage
    var attempt = 0
    while (attempt < imax(5000, area * 24) && knots < cfg.knots) {
        attempt++
        val length = imin(38, 7 + stage / 2)
        val base = 4 + stage / 14
        val a = shape(base + rng.below(length), null) ?: continue
        for (c in a.ids) occupied[c] = 9999
        val bs = shape(base + rng.below(length), null)
        for (c in a.ids) occupied[c] = -1
        if (bs == null) continue
        val bb: HexShape = bs
        if (!a.ray.any { containsInt(bb.ids, it) } || !bb.ray.any { containsInt(a.ids, it) }) continue
        val i = ropes.size
        ropes.add(a.path)
        ropes.add(bb.path)
        stops.add(emptyList())
        stops.add(emptyList())
        val board = hexCompileExn(w, h, mirrors, somePaths(ropes))
        var trial: HexIntent? = null
        for (id in intArrayOf(i, i + 1)) {
            val target = board.to(id)
            if (target <= 0) continue
            stops[id] = listOf(board.tracks[id][target + board.lengths[id] - 1])
            trial = intent(null)
            if (trial != null) break
            stops[id] = emptyList()
        }
        if (trial == null) {
            ropes.removeAt(ropes.size - 1)
            ropes.removeAt(ropes.size - 1)
            stops.removeAt(stops.size - 1)
            stops.removeAt(stops.size - 1)
            continue
        }
        result = trial
        knots++
        for (c in a.ids) occupied[c] = i
        for (c in bb.ids) occupied[c] = i + 1
        covered += a.ids.size + bb.ids.size
    }
    // Long, winding additions that make many existing ropes wait.
    var attempts = 0
    val turnedBy = BooleanArray(area)
    var turnedCount = 0
    fun aimAt(): D2? {
        val idle = mirrors.filter { !turnedBy[hexCell(it.cell, w)] }
        if (idle.isEmpty()) return null
        val m = idle[rng.below(idle.size)]
        val c = hexCell(m.cell, w)
        val dirs = (0 until 6).filter { e -> e % 3 != m.kind % 3 }
        val d = dirs[rng.below(dirs.size)]
        val j = 1 + rng.below(3)
        var head = c
        var k = 0
        while (k < j && head >= 0) {
            head = neighbours[head][(d + 3) % 6]
            k++
        }
        var x = head
        k = 0
        while (k < j && x >= 0) {
            if (!free(x)) return null
            k++
            x = neighbours[x][d]
        }
        return if (head >= 0) D2(head, d) else null
    }

    fun noteTurns(path: Path) {
        if (bent.size > 0) {
            val t = ArrayList<Int>()
            rayTrack(w, h, hexCell(lastPt(path), w), exitIndex(w, path, bent), bent, ArrayList(), t)
            for (c in t) {
                if (!turnedBy[c]) {
                    turnedBy[c] = true
                    turnedCount++
                }
            }
        }
    }

    for (path in ropes) noteTurns(path)
    var traps = 0
    fun tryTrap(): Boolean {
        val board = hexCompileExn(w, h, mirrors, somePaths(ropes))
        val wayOut = List(ropes.size) { i ->
            val s = BooleanArray(area)
            val t = board.tracks[i]
            for (k in board.lengths[i] until t.size) s[t[k]] = true
            s
        }
        val spots = ArrayList<TrapSpot>()
        val deadly = ArrayList<TrapSpot>()
        for (c in 0 until area) {
            if (!free(c)) continue
            for (d in 0 until 6) {
                if (!free(neighbours[c][(d + 3) % 6])) continue
                val ahead = ray(c, d) ?: continue
                var gap = 0
                while (gap < ahead.size && gap < 4 && occupied[ahead[gap]] < 0) gap++
                if (gap >= 1 && gap <= 3 && gap < ahead.size && occupied[ahead[gap]] >= 0) {
                    var ok = true
                    for (k in 0 until gap) if (kept[ahead[k]]) ok = false
                    if (!ok) continue
                    val cells = ArrayList(ahead.subList(0, gap))
                    val spot = TrapSpot(c, d, gap, cells)
                    val blocker = occupied[ahead[gap]]
                    spots.add(spot)
                    if (blocker < wayOut.size) {
                        val wo = wayOut[blocker]
                        if (wo[c] || cells.any { wo[it] }) deadly.add(spot)
                    }
                }
            }
        }
        val pool = if (deadly.isNotEmpty()) deadly else spots
        for (tr in 0 until 16) {
            if (pool.isEmpty()) break
            val sp = pool[rng.below(pool.size)]
            val want = 3 + Math.floor(rng.next() * dmax(2.0, cfg.length / 2.0)).toInt()
            val shaped = shape(want, D2(sp.c, sp.d)) ?: continue
            val id = ropes.size
            ropes.add(shaped.path)
            stops.add(emptyList())
            val trial = intent(null)
            var fatal = false
            if (trial != null) {
                val board2 = hexCompileExn(w, h, mirrors, somePaths(ropes))
                if (board2.to(id) == sp.gap) {
                    board2.place(id, sp.gap)
                    fatal = board2.dead()
                }
            }
            if (!fatal) {
                ropes.removeAt(ropes.size - 1)
                stops.removeAt(stops.size - 1)
                continue
            }
            result = trial!!
            noteTurns(shaped.path)
            for (c in shaped.ids) occupied[c] = id
            covered += shaped.ids.size
            for (x in sp.cells) kept[x] = true
            traps++
            return true
        }
        return false
    }

    val limit = area * 22
    while (covered < area * cfg.coverage && attempts < limit) {
        if (traps < cfg.traps && ropes.size >= 2 && rng.next() < 0.5 && tryTrap()) continue
        var bestS: HexShape? = null
        var bestT: HexIntent? = null
        var bestGain = 0.0
        val aim = bent.size > turnedCount
        var n = 0
        while (n < 12) {
            val old = attempts
            attempts++
            if (!(old < limit)) break
            val want = 4 + Math.floor((0.45 + 0.55 * rng.next()) * cfg.length).toInt()
            val aimSpot = if (aim && n < 4) aimAt() else null
            n++
            val s = shape(want, aimSpot) ?: continue
            ropes.add(s.path)
            stops.add(emptyList())
            val trial = intent(null)
            ropes.removeAt(ropes.size - 1)
            stops.removeAt(stops.size - 1)
            if (trial == null) continue
            var fresh = 0
            for (c in s.turns) if (!turnedBy[c]) fresh++
            val gain = (trial.cost - result.cost) * (cfg.tapDepth - 1.0) + (s.ids.size * 4) + (30 * fresh)
            if (bestS == null || gain > bestGain) {
                bestS = s
                bestT = trial
                bestGain = gain
            }
        }
        if (bestS == null) continue
        val id = ropes.size
        ropes.add(bestS.path)
        stops.add(emptyList())
        result = bestT!!
        noteTurns(bestS.path)
        for (c in bestS.ids) occupied[c] = id
        covered += bestS.ids.size
    }
    if (intent(result.moves) == null) throw GenError("Hex weaving certificate failed")
    return HexBuilt(ropes, result.moves)
}
