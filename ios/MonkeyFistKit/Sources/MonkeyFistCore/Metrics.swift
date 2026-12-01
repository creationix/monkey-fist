// dependency-metrics.js: causal relationships observed during the manual part of a
// verified solution. Only `interaction`, the term the generator's selection reads,
// is computed; the JS also reports descriptive counts that nothing selects on.
// Ported from metrics.dart.

private struct Snap {
    let event: Int // 0 exit, 1 blocked, 2 loop, 3 bounce
    let distance: Int
    let blocker: Int
}

private let loopSnap = Snap(event: 2, distance: 0, blocker: -1)

private func snapshot(_ g: Geo, _ paths: [Path?]) -> [Snap?] {
    let s = g.mark(paths)
    var owner = [Int](repeating: -1, count: g.w * g.h)
    for (i, path) in paths.enumerated() {
        guard let path else { continue }
        for c in path { owner[g.cell(c)] = i }
    }
    var seen: [Int] = []
    func one(_ path: Path?) -> Snap? {
        guard let path else { return nil }
        var pt = lastPt(path)
        var (dq, dr) = g.direction(path)
        var distance = 0
        seen.removeAll(keepingCapacity: true)
        for _ in 0...(g.w * g.h * 6) {
            let next = Pt(pt.q + dq, pt.r + dr)
            if !g.inside(next) { return Snap(event: 0, distance: distance, blocker: -1) }
            let c = g.cell(next)
            if g.occ[c] == s { return Snap(event: 1, distance: distance, blocker: owner[c]) }
            let state = g.hex ? c : (c * 3 + dq + 1) * 3 + dr + 1
            if seen.contains(state) { return loopSnap }
            seen.append(state)
            distance += 1
            pt = next
            if g.spring[c] { return Snap(event: 3, distance: distance, blocker: -1) }
            let m = g.mirror[c]
            if m >= 0 {
                if g.hex {
                    let d = hexReflect(hexDirIndex(dq, dr), m)
                    dq = hexDq[d]
                    dr = hexDr[d]
                } else {
                    (dq, dr) = turn(m, dq, dr)
                }
            }
        }
        return loopSnap
    }
    return paths.map(one)
}

func interaction(_ b: Board, _ g: Geo, _ plan: [Int], _ manual: Int) -> Double {
    let n = b.ropes.count
    var dependents = [[Int]](repeating: [], count: n)
    var paths = somePaths(b.ropes)
    var before = snapshot(g, paths)
    var actions = [Int](repeating: 0, count: n)
    var lastAction = [Int](repeating: -1, count: n)
    var lastFreed = [Int](repeating: -1, count: n)
    var revisited = [Bool](repeating: false, count: n)
    var revisitedCount = 0
    let steps = min(plan.count, max(0, manual))
    for step in 0..<steps {
        let id = plan[step]
        guard let mv = g.tap(paths, id) else { break }
        let after = snapshot(g, mv.paths)
        for j in 0..<n where j != id {
            guard let a = before[j], let bb = after[j] else { continue }
            if a.blocker != id || bb.event == 2 { continue }
            if bb.distance > a.distance || (bb.event == 0 && a.event != 0) {
                if !dependents[id].contains(j) { dependents[id].append(j) }
                lastFreed[j] = step
            }
        }
        if actions[id] > 0 && lastFreed[id] > lastAction[id] && !revisited[id] {
            revisited[id] = true
            revisitedCount += 1
        }
        actions[id] += 1
        lastAction[id] = step
        paths = mv.paths
        before = after
    }
    return graphInteraction(dependents, n, revisitedCount)
}

private func graphInteraction(_ dependents: [[Int]], _ n: Int, _ revisited: Int) -> Double {
    var prerequisites = [[Int]](repeating: [], count: n)
    for from in 0..<n {
        for to in dependents[from] { prerequisites[to].append(from) }
    }
    // Tarjan's strongly connected components.
    var nextIndex = 0
    var indices = [Int](repeating: -1, count: n)
    var low = [Int](repeating: 0, count: n)
    var onStack = [Bool](repeating: false, count: n)
    var stack: [Int] = []
    var components: [[Int]] = []
    var component = [Int](repeating: 0, count: n)
    func visit(_ v: Int) {
        indices[v] = nextIndex
        low[v] = nextIndex
        nextIndex += 1
        stack.append(v)
        onStack[v] = true
        for x in dependents[v] {
            if indices[x] < 0 {
                visit(x)
                low[v] = min(low[v], low[x])
            } else if onStack[x] {
                low[v] = min(low[v], indices[x])
            }
        }
        if low[v] != indices[v] { return }
        var group: [Int] = []
        while true {
            let x = stack.removeLast()
            onStack[x] = false
            component[x] = components.count
            group.append(x)
            if x == v { break }
        }
        components.append(group)
    }
    for i in 0..<n where indices[i] < 0 { visit(i) }
    let k = components.count
    var arcs = [[Int]](repeating: [], count: k)
    var indegree = [Int](repeating: 0, count: k)
    for i in 0..<n {
        for j in dependents[i] {
            let a = component[i], c = component[j]
            if a != c && !arcs[a].contains(c) {
                arcs[a].append(c)
                indegree[c] += 1
            }
        }
    }
    var queue: [Int] = []
    for i in 0..<k where indegree[i] == 0 { queue.append(i) }
    var q = 0
    while q < queue.count {
        for c in arcs[queue[q]] {
            indegree[c] -= 1
            if indegree[c] == 0 { queue.append(c) }
        }
        q += 1
    }
    // reach[a]: components reachable from a, for transitive reduction.
    var reach = [[Bool]](repeating: [Bool](repeating: false, count: k), count: k)
    for a in queue.reversed() {
        for c in arcs[a] {
            reach[a][c] = true
            for x in 0..<k where reach[c][x] { reach[a][x] = true }
        }
    }
    let essential: [[Int]] = (0..<k).map { a in
        arcs[a].filter { c in !arcs[a].contains { x in x != c && reach[x][c] } }
    }
    var incoming = [Int](repeating: 0, count: k)
    for next in essential {
        for c in next { incoming[c] += 1 }
    }
    let internalJoins: [Int] = components.map { group in
        group.filter { i in prerequisites[i].filter { component[$0] == component[i] }.count >= 2 }.count
    }
    var joins = 0
    for x in incoming where x >= 2 { joins += 1 }
    for x in internalJoins { joins += x }
    let junctions: [Int] = (0..<k).map { (incoming[$0] >= 2 ? 1 : 0) + (internalJoins[$0] > 0 ? 1 : 0) }
    var branch = junctions
    for a in queue {
        for c in essential[a] { branch[c] = max(branch[c], branch[a] + junctions[c]) }
    }
    var mutual = 0
    for group in components where group.count > 1 { mutual += group.count }
    let branching = branch.max() ?? 0
    // The largest group of ropes coupled by any relationship.
    var seen = [Bool](repeating: false, count: n)
    var largest = 0
    for i in 0..<n {
        if seen[i] { continue }
        var group = [i]
        seen[i] = true
        var gq = 0
        while gq < group.count {
            let v = group[gq]
            for x in prerequisites[v] where !seen[x] {
                seen[x] = true
                group.append(x)
            }
            for x in dependents[v] where !seen[x] {
                seen[x] = true
                group.append(x)
            }
            gq += 1
        }
        if group.count > 1 { largest = max(largest, group.count) }
    }
    let nd = Double(n)
    let connected = Double(largest) / max(1.0, nd)
    var evidence = 3.0 * min(Double(joins) / max(1.0, nd * 0.25), 1.0)
    evidence += 2.5 * Double(mutual) / max(1.0, nd)
    evidence += 2.0 * Double(revisited) / max(1.0, nd)
    evidence += 1.5 * min(Double(branching) / 4.0, 1.0)
    return toFixed(evidence * (0.4 + 0.6 * connected), 4)
}
