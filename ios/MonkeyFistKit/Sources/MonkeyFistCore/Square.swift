// Square boards without spinners: the compact offset kernels of levels.js. A rope
// can only occupy cells of its own track (its body, then its way out as fixed
// mirrors bend it), so a board is one offset per rope. Ported from square.dart.

let sqDx = [1, 0, -1, 0]
let sqDy = [0, 1, 0, -1]

/// Fixed two-sided mirrors by cell (y * W + x): -1 none, 0 '/', 1 '\'. `keys`
/// keeps insertion order, as a JS Map does.
final class SqMirrors {
    var slope: [Int]
    var keys: [Int]
    init(_ slope: [Int], _ keys: [Int]) { self.slope = slope; self.keys = keys }
    static func empty() -> SqMirrors { SqMirrors([], []) }
    static func sized(_ n: Int) -> SqMirrors { SqMirrors([Int](repeating: -1, count: n), []) }
    static func ofBoard(_ b: Board) -> SqMirrors {
        let m = sized(b.w * b.h)
        for x in b.mirrors { m.set(x.cell.r * b.w + x.cell.q, x.kind) }
        return m
    }
    func set(_ c: Int, _ s: Int) {
        if slope[c] < 0 { keys.append(c) }
        slope[c] = s
    }
    @inline(__always) func get(_ c: Int) -> Int { c >= 0 && c < slope.count ? slope[c] : -1 }
    @inline(__always) func has(_ c: Int) -> Bool { get(c) >= 0 }
    var size: Int { keys.count }
}

@inline(__always) func turn(_ s: Int, _ dx: Int, _ dy: Int) -> (Int, Int) { s == 0 ? (-dy, -dx) : (dy, dx) }

@inline(__always) func headDir(_ path: Path) -> (Int, Int) {
    let h = path[path.count - 1]
    let p = path[path.count - 2]
    return (h.q - p.q, h.r - p.r)
}

private func exitDir(_ path: Path, _ w: Int, _ m: SqMirrors) -> (Int, Int) {
    let h = lastPt(path)
    let (dx, dy) = headDir(path)
    let s = m.get(h.r * w + h.q)
    return s < 0 ? (dx, dy) : turn(s, dx, dy)
}

/// True if some cell appears twice in out[start...].
func hasDup(_ out: [Int], _ start: Int) -> Bool {
    var top = 0
    for k in start..<out.count { top = max(top, out[k] + 1) }
    var seen = [Bool](repeating: false, count: top)
    for k in start..<out.count {
        let c = out[k]
        if seen[c] { return true }
        seen[c] = true
    }
    return false
}

/// Append to `out` the cells a head at (x, y) passes moving (dx, dy), up to the
/// edge. False if that way out would enter a cell twice.
func rayCells(_ x0: Int, _ y0: Int, _ dx0: Int, _ dy0: Int, _ w: Int, _ h: Int, _ m: SqMirrors, _ out: inout [Int]) -> Bool {
    let start = out.count
    var turned = false
    var x = x0, y = y0, dx = dx0, dy = dy0
    while true {
        x += dx
        y += dy
        if x < 0 || y < 0 || x >= w || y >= h { break }
        let c = y * w + x
        let s = m.get(c)
        out.append(c)
        if s >= 0 {
            (dx, dy) = turn(s, dx, dy)
            turned = true
            if out.count - start > 2 * w * h { return false }
        }
    }
    return !(turned && hasDup(out, start))
}

func selfBlocked(_ path: Path, _ w: Int, _ h: Int, _ m: SqMirrors) -> Bool {
    let hd = lastPt(path)
    if m.size > 0 {
        let (dx, dy) = exitDir(path, w, m)
        var ahead: [Int] = []
        if !rayCells(hd.q, hd.r, dx, dy, w, h, m, &ahead) { return true }
        var mark = [Bool](repeating: false, count: w * h)
        for p in path { mark[p.r * w + p.q] = true }
        for c in ahead where mark[c] { return true }
        return false
    }
    let (dx, dy) = headDir(path)
    for p in path {
        if dx != 0 {
            if p.r == hd.r && (p.q - hd.q) * dx > 0 { return true }
        } else if p.q == hd.q && (p.r - hd.r) * dy > 0 {
            return true
        }
    }
    return false
}

let gone = 32767

/// The compact board: seq[i] is rope i's track, len[i] its length and off[i] how
/// far along it has slid (-1 once it has left).
final class SqBoard {
    var n: Int
    var left: Int
    var occ: [Int]
    var at: [Int]
    var seq: [[Int]]
    var len: [Int]
    var off: [Int]
    var was: [Int]
    var now: [Int]
    init(_ n: Int, _ left: Int, _ occ: [Int], _ at: [Int], _ seq: [[Int]], _ len: [Int], _ off: [Int], _ was: [Int], _ now: [Int]) {
        self.n = n; self.left = left; self.occ = occ; self.at = at; self.seq = seq
        self.len = len; self.off = off; self.was = was; self.now = now
    }

    /// Where rope i would stop if tapped: its new offset, or -1 if it would leave.
    func slideTo(_ i: Int) -> Int {
        return seq[i].withUnsafeBufferPointer { s in
            var p = off[i] + len[i]
            while p < s.count && occ[s[p]] == -1 { p += 1 }
            return p == s.count ? -1 : p - len[i]
        }
    }

    func place(_ i: Int, _ to: Int) {
        let s = seq[i]
        let l = len[i]
        let from = off[i]
        if from >= 0 {
            for p in from..<(from + l) { occ[s[p]] = -1 }
            left -= 1
        }
        if to >= 0 {
            for p in to..<(to + l) {
                occ[s[p]] = i
                at[s[p]] = p
            }
            left += 1
        }
        off[i] = to
    }

    /// The relaxation: how many ropes certainly can never leave.
    func relax() -> Int {
        var waiting = 0
        for i in 0..<n {
            let v = off[i] < 0 ? gone : off[i]
            was[i] = v
            now[i] = v
            if off[i] >= 0 { waiting += 1 }
        }
        var moved = true
        while moved && waiting > 0 {
            moved = false
            for i in 0..<n {
                if was[i] == gone { continue }
                let s = seq[i]
                let l = len[i]
                var r = was[i]
                while true {
                    let p = r + l
                    if p >= s.count {
                        r = gone
                        break
                    }
                    let c = s[p]
                    let z = occ[c]
                    if z != -1 && (z == i || was[z] <= at[c]) { break }
                    r += 1
                }
                if r != was[i] {
                    now[i] = r
                    moved = true
                    if r == gone { waiting -= 1 }
                }
            }
            for i in 0..<n { was[i] = now[i] }
        }
        return waiting
    }

    func allFree() -> Bool {
        for i in 0..<n where off[i] >= 0 && slideTo(i) >= 0 { return false }
        return true
    }

    func paths(_ w: Int) -> [Path?] {
        (0..<n).map { i in
            if off[i] < 0 { return nil }
            let s = seq[i]
            return (0..<len[i]).map { j in
                let c = s[off[i] + j]
                return Pt(c % w, c / w)
            }
        }
    }
}

/// Nil if some rope's way out passes a cell twice.
func sqBoard(_ paths: [Path?], _ w: Int, _ h: Int, _ m: SqMirrors) -> SqBoard? {
    let n = paths.count
    var occ = [Int](repeating: -1, count: w * h)
    var at = [Int](repeating: 0, count: w * h)
    var seq: [[Int]] = []
    var len = [Int](repeating: 0, count: n)
    var off = [Int](repeating: -1, count: n)
    let bent = m.size > 0
    var left = 0
    for i in 0..<n {
        guard let path = paths[i] else {
            seq.append([])
            continue
        }
        let hd = lastPt(path)
        let (dx, dy) = bent ? exitDir(path, w, m) : headDir(path)
        var s = path.map { $0.r * w + $0.q }
        if bent {
            if !rayCells(hd.q, hd.r, dx, dy, w, h, m, &s) { return nil }
        } else {
            var x = hd.q + dx, y = hd.r + dy
            while x >= 0 && y >= 0 && x < w && y < h {
                s.append(y * w + x)
                x += dx
                y += dy
            }
        }
        seq.append(s)
        len[i] = path.count
        for j in 0..<path.count {
            occ[s[j]] = i
            at[s[j]] = j
        }
        off[i] = 0
        left += 1
    }
    return SqBoard(n, left, occ, at, seq, len, off, [Int](repeating: 0, count: n), [Int](repeating: 0, count: n))
}

func sqBoardExn(_ paths: [Path?], _ w: Int, _ h: Int, _ m: SqMirrors) -> SqBoard {
    guard let b = sqBoard(paths, w, h, m) else { genFail("A rope's way out passes a cell twice") }
    return b
}

func sqFrozen(_ paths: [Path?], _ w: Int, _ h: Int, _ m: SqMirrors) -> [Int] {
    let b = sqBoardExn(paths, w, h, m)
    _ = b.relax()
    return (0..<b.n).filter { b.now[$0] == b.off[$0] }
}

/// solved: true, false when certainly unsolvable, nil when the budget ran out.
public struct Solved: Sendable {
    public let solved: Bool?
    public let moves: [Int]
    public let nodes: Int
}

func sqSolve(_ paths: [Path?], _ w: Int, _ h: Int, _ budget: Int, _ prefer: [Int], _ m: SqMirrors) -> Solved {
    let b = sqBoardExn(paths, w, h, m)
    let n = b.n
    var hopeless = Set<[Int]>()
    var moves: [Int] = []
    let limit = budget == 0 ? 20000 : budget
    var rank = [Int](repeating: 1_000_000, count: n)
    var later = [Int](repeating: 1_000_000, count: n)
    for (k, i) in prefer.enumerated() where i >= 0 && i < n {
        if rank[i] == 1_000_000 { rank[i] = k }
        later[i] = k
    }
    var nodes = 0
    var gaveUp = false
    func search() -> Bool {
        if b.left == 0 { return true }
        nodes += 1
        if nodes > limit {
            gaveUp = true
            return false
        }
        let key = b.off
        if hopeless.contains(key) { return false }
        if b.relax() > 0 {
            hopeless.insert(key)
            return false
        }
        var tries: [(Int, Int, Int)] = []
        for i in 0..<n {
            if b.off[i] < 0 { continue }
            let to = b.slideTo(i)
            if to != b.off[i] {
                let r = b.off[i] != 0 ? later[i] : rank[i]
                tries.append((i, to, r * 2 + (to < 0 ? 0 : 1)))
            }
        }
        ssort(&tries) { x, y in x.2 != y.2 ? x.2 - y.2 : x.0 - y.0 }
        for t in tries {
            let from = b.off[t.0]
            b.place(t.0, t.1)
            moves.append(t.0)
            if search() { return true }
            moves.removeLast()
            b.place(t.0, from)
            if gaveUp { return false }
        }
        hopeless.insert(key)
        return false
    }
    let solved = search()
    return Solved(solved: solved ? true : (gaveUp ? nil : false), moves: moves, nodes: nodes)
}

/// Only player taps count: once no rope blocks another, the rest is automatic.
func sqPlayerTaps(_ paths: [Path?], _ w: Int, _ h: Int, _ taps: [Int], _ m: SqMirrors) -> Int? {
    let b = sqBoardExn(paths, w, h, m)
    var count = 0
    var auto = false
    for i in taps {
        if b.off[i] < 0 { continue }
        let to = b.slideTo(i)
        if to == b.off[i] { return nil }
        if !auto { count += 1 }
        b.place(i, to)
        if !auto && b.allFree() { auto = true }
    }
    return b.left > 0 ? nil : count
}

public struct Par: Sendable {
    public let plan: [Int]
    public let par: Int
    public let exact: Bool
}

func sqFewestPlayerTaps(_ paths: [Path?], _ w: Int, _ h: Int, _ known: [Int], _ budget: Int, _ m: SqMirrors) -> Par? {
    guard let count = sqPlayerTaps(paths, w, h, known, m) else { return nil }
    let b = sqBoardExn(paths, w, h, m)
    let limit = budget == 0 ? 6000 : budget
    var moves: [Int] = []
    var tried: [[Int]: Int] = [:]
    var rank = [Int](repeating: 1_000_000, count: b.n)
    var later = [Int](repeating: 1_000_000, count: b.n)
    for (k, i) in known.enumerated() {
        if rank[i] == 1_000_000 { rank[i] = k }
        later[i] = k
    }
    var nodes = 0
    var gaveUp = false
    var blockers = [Bool](repeating: false, count: b.n)
    func bound() -> Int {
        for i in 0..<blockers.count { blockers[i] = false }
        var total = 0
        for i in 0..<b.n where b.off[i] >= 0 {
            let seq = b.seq[i]
            var p = b.off[i] + b.len[i]
            while p < seq.count {
                let z = b.occ[seq[p]]
                if z >= 0 && !blockers[z] {
                    blockers[z] = true
                    total += 1
                }
                p += 1
            }
        }
        return total
    }
    let lower = max(b.left > 0 ? 1 : 0, bound())
    func search(_ remaining: Int) -> Bool {
        if b.allFree() { return true }
        if remaining == 0 || bound() > remaining { return false }
        nodes += 1
        if nodes > limit {
            gaveUp = true
            return false
        }
        let key = b.off
        if let t0 = tried[key], t0 >= remaining { return false }
        if b.relax() > 0 {
            tried[key] = 1_000_000
            return false
        }
        var choices: [(Int, Int, Int)] = []
        for i in 0..<b.n where b.off[i] >= 0 {
            let to = b.slideTo(i)
            if to != b.off[i] { choices.append((i, to, b.off[i] != 0 ? later[i] : rank[i])) }
        }
        ssort(&choices) { x, y in x.2 != y.2 ? x.2 - y.2 : x.0 - y.0 }
        for t in choices {
            let from = b.off[t.0]
            b.place(t.0, t.1)
            moves.append(t.0)
            if search(remaining - 1) { return true }
            moves.removeLast()
            b.place(t.0, from)
            if gaveUp { return false }
        }
        tried[key] = remaining
        return false
    }
    var k = lower
    while k < count && !gaveUp {
        if search(k) {
            let manual = moves.count
            for i in 0..<b.n where b.off[i] >= 0 { moves.append(i) }
            return Par(plan: moves, par: manual, exact: true)
        }
        k += 1
    }
    return Par(plan: known, par: count, exact: !gaveUp)
}

func sqPlay(_ paths: [Path?], _ w: Int, _ h: Int, _ taps: [Int], _ m: SqMirrors) -> [Path?] {
    let b = sqBoardExn(paths, w, h, m)
    for i in taps where b.off[i] >= 0 { b.place(i, b.slideTo(i)) }
    return b.paths(w)
}

let evExit = 0
let evBounce = 1
let evSlide = 2

public struct Replayed: Sendable {
    public let solved: Bool
    public let taps: Int
    public let events: [Int]
    public let paths: [Path?]
}

func sqReplay(_ paths: [Path?], _ w: Int, _ h: Int, _ taps: [Int], _ m: SqMirrors) -> Replayed {
    let b = sqBoardExn(paths, w, h, m)
    var events: [Int] = []
    var count = 0
    var auto = false
    for i in taps {
        let to = b.off[i] < 0 ? b.off[i] : b.slideTo(i)
        if to == b.off[i] { return Replayed(solved: false, taps: count, events: events, paths: b.paths(w)) }
        if !auto { count += 1 }
        b.place(i, to)
        events.append(to < 0 ? evExit : evSlide)
        if b.allFree() { auto = true }
    }
    return Replayed(solved: b.left == 0, taps: count, events: events, paths: b.paths(w))
}

func sqFree(_ paths: [Path?], _ w: Int, _ h: Int, _ m: SqMirrors) -> Bool { sqBoardExn(paths, w, h, m).allFree() }

/// Each rope's whole track as cell indices; nil if a way out passes a cell twice.
func sqTracks(_ paths: [Path?], _ w: Int, _ h: Int, _ m: SqMirrors) -> [[Int]]? { sqBoard(paths, w, h, m)?.seq }

/// Move exits the rest of the solution does not need to the automatic release.
func sqPostponeExits(_ paths: [Path?], _ w: Int, _ h: Int, _ taps: [Int], _ m: SqMirrors) -> [Int]? {
    var best = taps
    guard var count = sqPlayerTaps(paths, w, h, best, m) else { return nil }
    for _ in 0..<2 {
        var improved = false
        var k = best.count - 1
        while k >= 0 {
            defer { k -= 1 }
            let i = best[k]
            if indexFrom(best, i, k + 1) >= 0 { continue }
            var trial = Array(best[0..<k])
            trial.append(contentsOf: best[(k + 1)...])
            trial.append(i)
            if let c = sqPlayerTaps(paths, w, h, trial, m), c < count {
                best = trial
                count = c
                improved = true
            }
        }
        if !improved { break }
    }
    return best
}

/// The casual player: tap a rope that can leave if there is one, otherwise any
/// rope that can move, at random. Returns the share of games it wins.
func sqCasualWins(_ paths: [Path?], _ w: Int, _ h: Int, _ rng: Rng, _ games: Int, _ m: SqMirrors) -> Double {
    let b = sqBoardExn(paths, w, h, m)
    var exits: [Int] = []
    var moves: [Int] = []
    var wins = 0
    for _ in 0..<max(games, 0) {
        for c in 0..<b.occ.count { b.occ[c] = -1 }
        b.left = 0
        for i in 0..<b.n {
            b.off[i] = -1
            b.place(i, 0)
        }
        while true {
            exits.removeAll(keepingCapacity: true)
            moves.removeAll(keepingCapacity: true)
            for i in 0..<b.n where b.off[i] >= 0 {
                let to = b.slideTo(i)
                if to < 0 {
                    exits.append(i)
                } else if to != b.off[i] {
                    moves.append(i)
                    moves.append(to)
                }
            }
            if !exits.isEmpty {
                b.place(exits[rng.below(exits.count)], -1)
            } else if !moves.isEmpty {
                let k = 2 * Int((rng.next() * Double(moves.count) / 2.0).rounded(.down))
                b.place(moves[k], moves[k + 1])
            } else {
                break
            }
            if b.left == 0 {
                wins += 1
                break
            }
        }
    }
    return Double(wins) / Double(max(1, games))
}

func bendsOf(_ path: Path) -> Int {
    var n = 0
    var i = 2
    while i < path.count {
        if path[i].q - path[i - 1].q != path[i - 1].q - path[i - 2].q
            || path[i].r - path[i - 1].r != path[i - 1].r - path[i - 2].r {
            n += 1
        }
        i += 1
    }
    return n
}

/// Every rope standing in each rope's way out, in track order.
private func sqBlockers(_ b: SqBoard) -> [[Int]] {
    (0..<b.n).map { i in
        let s = b.seq[i]
        var seen: [Int] = []
        var p = b.len[i]
        while p < s.count {
            let o = b.occ[s[p]]
            if o != -1 && !seen.contains(o) { seen.append(o) }
            p += 1
        }
        return seen
    }
}

/// Strongly connected groups of the "waits for" links (Tarjan, iterative).
func groupsOf(_ blk: [[Int]]) -> [[Int]] {
    let n = blk.count
    var index = [Int](repeating: -1, count: n)
    var low = [Int](repeating: 0, count: n)
    var on = [Bool](repeating: false, count: n)
    var stack: [Int] = []
    var groups: [[Int]] = []
    var next = 0
    for root in 0..<n {
        if index[root] >= 0 { continue }
        var workV = [root]
        var workPos = [0]
        index[root] = next
        low[root] = next
        next += 1
        stack.append(root)
        on[root] = true
        while !workV.isEmpty {
            let top = workV.count - 1
            let v = workV[top]
            if workPos[top] < blk[v].count {
                let x = blk[v][workPos[top]]
                workPos[top] += 1
                if index[x] < 0 {
                    index[x] = next
                    low[x] = next
                    next += 1
                    stack.append(x)
                    on[x] = true
                    workV.append(x)
                    workPos.append(0)
                } else if on[x] && index[x] < low[v] {
                    low[v] = index[x]
                }
            } else {
                workV.removeLast()
                workPos.removeLast()
                if let u = workV.last, low[v] < low[u] { low[u] = low[v] }
                if low[v] == index[v] {
                    var group: [Int] = []
                    while true {
                        let x = stack.removeLast()
                        on[x] = false
                        group.append(x)
                        if x == v { break }
                    }
                    groups.append(group)
                }
            }
        }
    }
    return groups
}

/// Ropes that wait on one another in a circle (membership only).
func sqLooped(_ b: SqBoard) -> [Bool] {
    var out = [Bool](repeating: false, count: b.n)
    for g in groupsOf(sqBlockers(b)) where g.count > 1 {
        for i in g { out[i] = true }
    }
    return out
}
