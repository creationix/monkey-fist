// Full-geometry movement for both grids (mechanics.js, hex/mechanics.js): every
// tap and its animated route, mirrors turning, spinners reversing, and the
// bounded full-path solvers. Plus the kernel routing of game-engine.js.
// Ported from mech.dart.

public struct Move: Sendable {
    public let paths: [Path?]
    public let event: Int
    public let distance: Int
    public let route: [Pt]
}

/// Per-board lookup tables, built once per board. Not thread-safe: each thread
/// that plays or searches a board makes its own.
public final class Geo {
    public let hex: Bool
    public let w, h: Int
    public private(set) var mirror: [Int]
    public private(set) var spring: [Bool]
    let nmirrors, nsprings: Int
    private(set) var occ: [Int]
    private var stamp = 0
    var tracked = -1
    // Visited cells (Hex) or cell-and-direction states (square) of the current tap.
    private var seen: [Int]
    private var seenStamp = 0
    let sqm: SqMirrors

    public init(_ b: Board) {
        hex = b.hex
        w = b.w
        h = b.h
        mirror = [Int](repeating: -1, count: b.w * b.h)
        spring = [Bool](repeating: false, count: b.w * b.h)
        nmirrors = b.mirrors.count
        nsprings = b.springs.count
        occ = [Int](repeating: 0, count: b.w * b.h)
        seen = [Int](repeating: 0, count: b.w * b.h * 9)
        sqm = b.hex ? SqMirrors.empty() : SqMirrors.ofBoard(b)
        for m in b.mirrors { mirror[cell(m.cell)] = m.kind }
        for p in b.springs { spring[cell(p)] = true }
    }

    @inline(__always) public func cell(_ p: Pt) -> Int { hex ? hexCell(p, w) : p.r * w + p.q }

    public func inside(_ p: Pt) -> Bool { hex ? hexInside(w, h, p) : p.q >= 0 && p.r >= 0 && p.q < w && p.r < h }

    /// The direction a rope leaves in: its head's direction, turned by a mirror under the head.
    public func direction(_ path: Path) -> (Int, Int) {
        let (dq, dr) = headDir(path)
        let m = mirror[cell(lastPt(path))]
        if m < 0 { return (dq, dr) }
        if hex {
            let d = hexReflect(hexDirIndex(dq, dr), m)
            return (hexDq[d], hexDr[d])
        }
        return turn(m, dq, dr)
    }

    func mark(_ paths: [Path?]) -> Int {
        stamp += 1
        let s = stamp
        for path in paths {
            guard let path else { continue }
            for c in path { occ[cell(c)] = s }
        }
        return s
    }

    private static func replace(_ paths: [Path?], _ i: Int, _ p: Path?) -> [Path?] {
        var next = paths
        next[i] = p
        return next
    }

    private static func tail(_ route: [Pt], _ n: Int) -> Path { Array(route[(route.count - n)...]) }

    /// Tap rope i: where it goes and what happens, or nil if it cannot move.
    public func tap(_ paths: [Path?], _ i: Int) -> Move? {
        guard let path = paths[i] else { return nil }
        let s = mark(paths)
        var route = path
        var (dq, dr) = direction(path)
        var p = lastPt(path)
        var distance = 0
        seenStamp += 1
        let seenNow = seenStamp
        if hex {
            var d = hexDirIndex(dq, dr)
            while true {
                let next = Pt(p.q + hexDq[d], p.r + hexDr[d])
                if !inside(next) {
                    for _ in 0..<(path.count + 2) {
                        p = Pt(p.q + hexDq[d], p.r + hexDr[d])
                        route.append(p)
                        distance += 1
                    }
                    return Move(paths: Geo.replace(paths, i, nil), event: evExit, distance: distance, route: route)
                }
                let c = cell(next)
                if occ[c] == s { break }
                if spring[c] {
                    route.append(next)
                    distance += 1
                    let back = Array(Geo.tail(route, path.count).reversed())
                    return Move(paths: Geo.replace(paths, i, back), event: evBounce, distance: distance, route: route)
                }
                if seen[c] == seenNow { return nil }
                seen[c] = seenNow
                p = next
                route.append(p)
                distance += 1
                let axis = mirror[c]
                if axis >= 0 { d = hexReflect(d, axis) }
            }
            if distance == 0 { return nil }
            return Move(paths: Geo.replace(paths, i, Geo.tail(route, path.count)), event: evSlide, distance: distance, route: route)
        }
        var event = evSlide
        while true {
            let state = ((p.r * w + p.q) * 3 + dq + 1) * 3 + dr + 1
            if seen[state] == seenNow { return nil }
            seen[state] = seenNow
            let nq = p.q + dq, nr = p.r + dr
            if nq < 0 || nr < 0 || nq >= w || nr >= h {
                event = evExit
                for _ in 0..<(path.count + 2) {
                    p = Pt(p.q + dq, p.r + dr)
                    route.append(p)
                    distance += 1
                }
                break
            }
            let c = nr * w + nq
            if occ[c] == s { break }
            p = Pt(nq, nr)
            route.append(p)
            distance += 1
            if spring[c] {
                event = evBounce
                break
            }
            let m = mirror[c]
            if m >= 0 { (dq, dr) = turn(m, dq, dr) }
        }
        if event == evSlide && distance == 0 { return nil }
        var rest: Path?
        if event != evExit {
            let t = Geo.tail(route, path.count)
            rest = event == evBounce ? Array(t.reversed()) : t
        }
        return Move(paths: Geo.replace(paths, i, rest), event: event, distance: distance, route: route)
    }

    func allFreeFull(_ paths: [Path?]) -> Bool {
        for i in 0..<paths.count where paths[i] != nil {
            guard let m = tap(paths, i), m.event == evExit else { return false }
        }
        return true
    }

    /// An injective key for a board position (JSON.stringify of the paths in the JS).
    func key(_ paths: [Path?]) -> [Int] {
        var codes: [Int] = []
        for path in paths {
            if let path {
                codes.append(path.count + 2)
                for c in path { codes.append(cell(c) + 1) }
            } else {
                codes.append(1)
            }
        }
        return codes
    }

    /// mechanics.js / hex/mechanics.js solve: depth-first over full geometry.
    func solveFull(_ paths: [Path?], _ budget: Int, _ prefer: [Int]) -> Solved {
        var visited = Set<[Int]>()
        var moves: [Int] = []
        var nodes = 0
        var unknown = false
        if hex {
            func search(_ current: [Path?], _ pi: Int) -> Bool {
                if allGone(current) { return true }
                let state = key(current)
                if visited.contains(state) { return false }
                nodes += 1
                if nodes > budget {
                    unknown = true
                    return false
                }
                visited.insert(state)
                let p0 = pi < prefer.count ? prefer[pi] : -1
                var tries: [(Int, Move)] = []
                for i in 0..<current.count where current[i] != nil {
                    if let m = tap(current, i) { tries.append((i, m)) }
                }
                ssort(&tries) { a, b in
                    if a.0 == p0 { return -1 }
                    if b.0 == p0 { return 1 }
                    return (a.1.event == evExit ? 0 : 1) - (b.1.event == evExit ? 0 : 1)
                }
                for t in tries {
                    moves.append(t.0)
                    if search(t.1.paths, t.0 == p0 ? pi + 1 : pi) { return true }
                    moves.removeLast()
                    if unknown { return false }
                }
                return false
            }
            let solved = search(paths, 0)
            return Solved(solved: solved ? true : (unknown ? nil : false), moves: solved ? moves : [], nodes: nodes)
        }
        let n = paths.count
        var first: [Int: Int] = [:]
        var lastk: [Int: Int] = [:]
        var moved = [Int](repeating: 0, count: n)
        for (k, i) in prefer.enumerated() {
            if first[i] == nil { first[i] = k }
            lastk[i] = k
        }
        func search(_ current: [Path?]) -> Bool {
            if allGone(current) { return true }
            let k = key(current)
            if visited.contains(k) { return false }
            nodes += 1
            if nodes > budget {
                unknown = true
                return false
            }
            visited.insert(k)
            var tries: [(Int, Move, Int)] = []
            for i in 0..<current.count {
                guard let next = tap(current, i) else { continue }
                let rank = (moved[i] > 0 ? lastk : first)[i] ?? n * 4
                let ev = next.event == evExit ? 0 : (next.event == evBounce ? 1 : 2)
                tries.append((i, next, rank * 3 + ev))
            }
            ssort(&tries) { a, b in a.2 != b.2 ? a.2 - b.2 : a.0 - b.0 }
            for t in tries {
                moves.append(t.0)
                moved[t.0] += 1
                if search(t.1.paths) { return true }
                moved[t.0] -= 1
                moves.removeLast()
                if unknown { return false }
            }
            return false
        }
        let solved = search(paths)
        return Solved(solved: solved ? true : (unknown ? nil : false), moves: solved ? moves : [], nodes: nodes)
    }
}

// MARK: - game-engine.js kernel routing

extension Board {
    public func geo() -> Geo { Geo(self) }

    /// Without spinners every rope keeps one fixed track (mirrors included), so
    /// replays and searches run on the compact offset kernels.
    func tracked(_ g: Geo) -> Bool {
        if !springs.isEmpty { return false }
        if g.tracked < 0 {
            let ok = hex
                ? hexCompile(w, h, mirrors, somePaths(ropes)) != nil
                : sqBoard(somePaths(ropes), w, h, g.sqm) != nil
            g.tracked = ok ? 1 : 0
        }
        return g.tracked == 1
    }

    public func allFree(_ g: Geo, _ paths: [Path?]) -> Bool {
        if tracked(g) {
            return hex ? hexCompileExn(w, h, mirrors, paths).free() : sqFree(paths, w, h, g.sqm)
        }
        return g.allFreeFull(paths)
    }

    public func replay(_ g: Geo, _ moves: [Int], _ paths: [Path?]) -> Replayed {
        if tracked(g) {
            return hex ? hexReplay(w, h, mirrors, moves, paths) : sqReplay(paths, w, h, moves, g.sqm)
        }
        var taps = 0
        var automatic = false
        var events: [Int] = []
        var cur = paths
        for i in moves {
            guard let m = g.tap(cur, i) else { return Replayed(solved: false, taps: taps, events: events, paths: cur) }
            if !automatic { taps += 1 }
            cur = m.paths
            events.append(m.event)
            if allFree(g, cur) { automatic = true }
        }
        return Replayed(solved: allGone(cur), taps: taps, events: events, paths: cur)
    }

    func replayPlan(_ g: Geo, _ plan: [Int]) -> Replayed { replay(g, plan, somePaths(ropes)) }

    public func solve(_ g: Geo, _ paths: [Path?], _ budget: Int, _ prefer: [Int]) -> Solved {
        if !tracked(g) { return g.solveFull(paths, budget, prefer) }
        return hex ? hexSolve(w, h, mirrors, paths, budget, prefer) : sqSolve(paths, w, h, budget, prefer, g.sqm)
    }

    /// Ropes that can never leave from this position.
    public func frozen(_ g: Geo, _ paths: [Path?]) -> [Int] {
        if tracked(g) {
            return hex ? hexCompileExn(w, h, mirrors, paths).frozen() : sqFrozen(paths, w, h, g.sqm)
        }
        var remaining = paths
        var changed = true
        while changed {
            changed = false
            for i in 0..<remaining.count where remaining[i] != nil && g.tap(remaining, i) != nil {
                remaining[i] = nil
                changed = true
            }
        }
        return (0..<remaining.count).filter { remaining[$0] != nil }
    }

    /// Breadth-first search over player taps; once every remaining rope has a clear
    /// exit, the rest of the certificate is an automatic suffix.
    func minimumTaps(_ g: Geo, _ fallback: [Int], _ budget: Int) -> Par {
        let verified = replayPlan(g, fallback)
        if !verified.solved { genFail("Par requires a complete solution") }
        let start = somePaths(ropes)
        var qpaths: [[Path?]] = [start]
        var qparent = [-1]
        var qmove = [-1]
        var qdepth = [0]
        var seen: Set<[Int]> = [g.key(start)]
        var q = 0
        while q < qpaths.count {
            if q >= budget { return Par(plan: fallback, par: verified.taps, exact: false) }
            let paths = qpaths[q]
            let depth = qdepth[q]
            if depth >= verified.taps {
                q += 1
                continue
            }
            if allFree(g, paths) {
                var plan: [Int] = []
                var node = q
                while qparent[node] >= 0 {
                    plan.append(qmove[node])
                    node = qparent[node]
                }
                var out = Array(plan.reversed())
                var any = false
                for i in 0..<paths.count where paths[i] != nil {
                    out.append(i)
                    any = true
                }
                return Par(plan: out, par: max(any ? 1 : 0, depth), exact: true)
            }
            for i in 0..<paths.count where paths[i] != nil {
                guard let next = g.tap(paths, i) else { continue }
                let k = g.key(next.paths)
                if seen.contains(k) { continue }
                seen.insert(k)
                qpaths.append(next.paths)
                qparent.append(q)
                qmove.append(i)
                qdepth.append(depth + 1)
            }
            q += 1
        }
        return Par(plan: fallback, par: verified.taps, exact: true)
    }
}

/// game-engine.js reachableFeatures(): the mirror and spring cells some
/// optimistic future can still touch. Other ropes are removed and every unit
/// step may stop, a superset of real play including pauses on mirrors and
/// later reversals; only a feature absent from all of them can safely fade.
/// Running out of budget keeps them all rather than treating an unfinished
/// search as proof.
public func reachableFeatures(_ g: Geo, _ paths: [Path?], _ budget: Int = 10000) -> Set<Int> {
    var all = Set<Int>()
    for c in 0..<g.mirror.count where g.mirror[c] >= 0 || g.spring[c] { all.insert(c) }
    var live = Set<Int>()
    if all.isEmpty { return live }
    var visited = 0
    for original in paths {
        guard let original, original.count >= 2 else { continue }
        var path = original
        var seen = Set<[Int]>()
        while true {
            if visited >= budget { return all }
            visited += 1
            let cells = path.map { g.cell($0) }
            if !seen.insert(cells).inserted { break }
            let head = path[path.count - 1], previous = path[path.count - 2]
            var dq = head.q - previous.q, dr = head.r - previous.r
            let axis = g.mirror[cells.last!]
            if axis >= 0 {
                live.insert(cells.last!)
                if g.hex {
                    let d = hexReflect(hexDirIndex(dq, dr), axis)
                    (dq, dr) = (hexDq[d], hexDr[d])
                } else {
                    (dq, dr) = turn(axis, dq, dr)
                }
            }
            let next = Pt(head.q + dq, head.r + dr)
            if !g.inside(next) { break }
            let at = g.cell(next)
            if cells.contains(at) { break }
            if all.contains(at) { live.insert(at) }
            if live.count == all.count { return all }
            path = Array(path.dropFirst()) + [next]
            if g.spring[at] { path.reverse() }
        }
    }
    return live
}
