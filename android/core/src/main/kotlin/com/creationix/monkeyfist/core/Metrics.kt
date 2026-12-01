// dependency-metrics.js: causal relationships observed during the manual part of a
// verified solution. Only `interaction`, the term the generator's selection reads,
// is computed; the JS also reports descriptive counts that nothing selects on.
package com.creationix.monkeyfist.core

/** event: 0 exit, 1 blocked, 2 loop, 3 bounce. */
private class Snap(val event: Int, val distance: Int, val blocker: Int)

private val LOOP = Snap(2, 0, -1)

private fun snapshot(g: Geo, paths: List<Path?>): List<Snap?> {
    val s = g.mark(paths)
    val owner = IntArray(g.w * g.h) { -1 }
    for (i in paths.indices) {
        val path = paths[i] ?: continue
        for (c in path) owner[g.cell(c)] = i
    }
    val seen = ArrayList<Int>()
    fun one(path: Path?): Snap? {
        if (path == null) return null
        var pt = lastPt(path)
        var (dq, dr) = g.direction(path)
        var distance = 0
        seen.clear()
        for (k in 0..g.w * g.h * 6) {
            val next = Pt(pt.q + dq, pt.r + dr)
            if (!g.inside(next)) return Snap(0, distance, -1)
            val c = g.cell(next)
            if (g.occ[c] == s) return Snap(1, distance, owner[c])
            val state = if (g.hex) c else (c * 3 + dq + 1) * 3 + dr + 1
            if (containsInt(seen, state)) return LOOP
            seen.add(state)
            distance++
            pt = next
            if (g.spring[c]) return Snap(3, distance, -1)
            val m = g.mirror[c]
            if (m >= 0) {
                if (g.hex) {
                    val d = hexReflect(hexDirIndex(dq, dr), m)
                    dq = hexDq[d]
                    dr = hexDr[d]
                } else {
                    val t = turn(m, dq, dr)
                    dq = t.x
                    dr = t.y
                }
            }
        }
        return LOOP
    }
    return paths.map { one(it) }
}

fun interaction(b: Board, g: Geo, plan: List<Int>, manual: Int): Double {
    val n = b.ropes.size
    val dependents = List(n) { ArrayList<Int>() }
    var paths: List<Path?> = somePaths(b.ropes)
    var before = snapshot(g, paths)
    val actions = IntArray(n)
    val lastAction = IntArray(n) { -1 }
    val lastFreed = IntArray(n) { -1 }
    val revisited = BooleanArray(n)
    var revisitedCount = 0
    val steps = imin(plan.size, imax(0, manual))
    for (step in 0 until steps) {
        val id = plan[step]
        val mv = g.tap(paths, id) ?: break
        val after = snapshot(g, mv.paths)
        for (j in 0 until n) {
            if (j == id) continue
            val a = before[j] ?: continue
            val bb = after[j] ?: continue
            if (a.blocker != id || bb.event == 2) continue
            if (bb.distance > a.distance || (bb.event == 0 && a.event != 0)) {
                if (!containsInt(dependents[id], j)) dependents[id].add(j)
                lastFreed[j] = step
            }
        }
        if (actions[id] > 0 && lastFreed[id] > lastAction[id] && !revisited[id]) {
            revisited[id] = true
            revisitedCount++
        }
        actions[id]++
        lastAction[id] = step
        paths = mv.paths
        before = after
    }
    return graphInteraction(dependents, n, revisitedCount)
}

private fun graphInteraction(dependents: List<List<Int>>, n: Int, revisited: Int): Double {
    val prerequisites = List(n) { ArrayList<Int>() }
    for (from in 0 until n) for (to in dependents[from]) prerequisites[to].add(from)
    // Tarjan's strongly connected components.
    var nextIndex = 0
    val indices = IntArray(n) { -1 }
    val low = IntArray(n)
    val onStack = BooleanArray(n)
    val stack = ArrayList<Int>()
    val components = ArrayList<List<Int>>()
    val component = IntArray(n)
    fun visit(v: Int) {
        indices[v] = nextIndex
        low[v] = nextIndex
        nextIndex++
        stack.add(v)
        onStack[v] = true
        for (x in dependents[v]) {
            if (indices[x] < 0) {
                visit(x)
                low[v] = imin(low[v], low[x])
            } else if (onStack[x]) {
                low[v] = imin(low[v], indices[x])
            }
        }
        if (low[v] != indices[v]) return
        val group = ArrayList<Int>()
        while (true) {
            val x = stack.removeAt(stack.size - 1)
            onStack[x] = false
            component[x] = components.size
            group.add(x)
            if (x == v) break
        }
        components.add(group)
    }

    for (i in 0 until n) if (indices[i] < 0) visit(i)
    val k = components.size
    val arcs = List(k) { ArrayList<Int>() }
    val indegree = IntArray(k)
    for (i in 0 until n) {
        for (j in dependents[i]) {
            val a = component[i]
            val c = component[j]
            if (a != c && !containsInt(arcs[a], c)) {
                arcs[a].add(c)
                indegree[c]++
            }
        }
    }
    val queue = ArrayList<Int>()
    for (i in 0 until k) if (indegree[i] == 0) queue.add(i)
    var q = 0
    while (q < queue.size) {
        for (c in arcs[queue[q]]) {
            indegree[c]--
            if (indegree[c] == 0) queue.add(c)
        }
        q++
    }
    // reach[a]: components reachable from a, for transitive reduction.
    val reach = List(k) { BooleanArray(k) }
    for (qi in queue.size - 1 downTo 0) {
        val a = queue[qi]
        for (c in arcs[a]) {
            reach[a][c] = true
            for (x in 0 until k) if (reach[c][x]) reach[a][x] = true
        }
    }
    val essential = List(k) { a -> arcs[a].filter { c -> !arcs[a].any { x -> x != c && reach[x][c] } } }
    val incoming = IntArray(k)
    for (next in essential) for (c in next) incoming[c]++
    val internalJoins = components.map { group ->
        group.count { i -> prerequisites[i].count { j -> component[j] == component[i] } >= 2 }
    }
    var joins = 0
    for (x in incoming) if (x >= 2) joins++
    for (x in internalJoins) joins += x
    val junctions = IntArray(k) { i -> (if (incoming[i] >= 2) 1 else 0) + (if (internalJoins[i] > 0) 1 else 0) }
    val branch = junctions.copyOf()
    for (a in queue) for (c in essential[a]) branch[c] = imax(branch[c], branch[a] + junctions[c])
    var mutual = 0
    for (group in components) if (group.size > 1) mutual += group.size
    var branching = 0
    for (x in branch) branching = imax(branching, x)
    // The largest group of ropes coupled by any relationship.
    val seen = BooleanArray(n)
    var largest = 0
    for (i in 0 until n) {
        if (seen[i]) continue
        val group = arrayListOf(i)
        seen[i] = true
        var gq = 0
        while (gq < group.size) {
            val v = group[gq]
            for (x in prerequisites[v]) {
                if (!seen[x]) {
                    seen[x] = true
                    group.add(x)
                }
            }
            for (x in dependents[v]) {
                if (!seen[x]) {
                    seen[x] = true
                    group.add(x)
                }
            }
            gq++
        }
        if (group.size > 1) largest = imax(largest, group.size)
    }
    val nd = n.toDouble()
    val connected = largest / dmax(1.0, nd)
    val evidence = 3.0 * dmin(joins / dmax(1.0, nd * 0.25), 1.0) +
        2.5 * mutual / dmax(1.0, nd) +
        2.0 * revisited / dmax(1.0, nd) +
        1.5 * dmin(branching / 4.0, 1.0)
    return toFixed(evidence * (0.4 + 0.6 * connected), 4)
}
