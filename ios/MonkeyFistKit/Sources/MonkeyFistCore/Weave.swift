// The square woven builder of levels.js: a board is built backwards from the solved
// board together with its replayable intentions (lay, knot, trap). Every random draw
// happens in the same order as the JS, so the same seed weaves the same board.
// Ported from weave.dart.
import Foundation

struct WeaveCfg {
    var w, h, lenLo, lenHi, minLen: Int
    var straight, cover, tapDepth: Double
    var tie, bait, pull: Int
    var mirrors: SqMirrors
    var initialRopes: [Path]
    var initialStops: [[Int]]
    var initialPlan: [Int]?
}

struct Woven {
    let ropes: [Path]
    let taps: [Int]
    let knots, traps: Int
}

private let walked = -2
private let kept = -3
private let mirrorMark = -4
private let minRopes = 3
private let minCoverageSlide = 0.72
private let minCoverageSmall = 0.6
private let minBlockedShare = 0.5
private let smallW = 5
private let knotTries = 12
private let triesPerStep = 6
private let maxStuck = 4

func knotsWanted(_ d: Double) -> Int { d < 12.0 ? 0 : jsRound(0.6 * d.squareRoot()) }

struct Style: Sendable {
    let name: String
    let minLen: Int
    let straight: Double
    let lenLo: Int
    let twisty: Bool
    func lenHi(_ w: Int) -> Int { name == "short" ? 5 : (name == "medium" ? 8 : max(8, w)) }
}

let styles: [Style] = [
    Style(name: "short", minLen: 2, straight: 0.5, lenLo: 3, twisty: false),
    Style(name: "medium", minLen: 2, straight: 0.35, lenLo: 4, twisty: false),
    Style(name: "twisty", minLen: 3, straight: 0.2, lenLo: 6, twisty: true),
]

/// The board the replay runs on, taking one more rope at a time with its
/// intentions: the offsets it is meant to stop at, in order, before it leaves.
private final class Intentions {
    let w, h: Int
    let mirrors: SqMirrors
    let b: SqBoard
    var paths: [Path] = []
    var stops: [[Int]] = []
    var cost, dep, cellAt, ropeAt, cellBy, done: [Int]
    var taps: [Int] = []
    var costSum = 0

    init(_ w: Int, _ h: Int, _ mirrors: SqMirrors) {
        self.w = w; self.h = h; self.mirrors = mirrors
        let z = [Int](repeating: 0, count: w * h)
        b = SqBoard(0, 0, z, z, [], z, z, z, z)
        cost = z; dep = z; cellAt = z; ropeAt = z; cellBy = z; done = z
    }

    func add(_ path: Path, _ st: [Int]) -> Int {
        let hd = lastPt(path)
        let (dx, dy) = headDir(path)
        var q = path.map { $0.r * w + $0.q }
        if mirrors.size > 0 {
            if !rayCells(hd.q, hd.r, dx, dy, w, h, mirrors, &q) { genFail("Unchecked looping track") }
        } else {
            var x = hd.q + dx, y = hd.r + dy
            while x >= 0 && y >= 0 && x < w && y < h {
                q.append(y * w + x)
                x += dx
                y += dy
            }
        }
        b.seq.append(q)
        b.len[b.n] = path.count
        paths.append(path)
        stops.append(st)
        b.n += 1
        return b.n - 1
    }

    func drop() {
        b.n -= 1
        b.seq.removeLast()
        paths.removeLast()
        stops.removeLast()
    }

    func setUp() {
        for c in 0..<b.occ.count { b.occ[c] = -1 }
        b.left = 0
        for i in 0..<b.n {
            b.off[i] = -1
            b.place(i, 0)
        }
    }

    /// Tap rope i if that does what is meant for it next. True if it moved.
    func tap(_ i: Int) -> Bool {
        let q = b.seq[i]
        let l = b.len[i]
        let from = b.off[i]
        var p = from + l
        var lay = ropeAt[i]
        var by = -1
        while p < q.count && b.occ[q[p]] == -1 {
            if cellAt[q[p]] > lay {
                lay = cellAt[q[p]]
                by = cellBy[q[p]]
            }
            p += 1
        }
        let to = p == q.count ? -1 : p - l
        let st = stops[i]
        let want = done[i] < st.count ? st[done[i]] : -1
        if to != want { return false }
        if to >= 0 {
            let z = b.occ[q[p]]
            if ropeAt[z] > lay {
                lay = ropeAt[z]
                by = z
            }
        }
        lay += 1
        let end = to < 0 ? from + l : min(from + l, to)
        var c = from
        while c < end {
            cellAt[q[c]] = lay
            cellBy[q[c]] = i
            c += 1
        }
        b.place(i, to)
        ropeAt[i] = lay
        taps.append(i)
        if to < 0 {
            cost[i] = lay
            dep[i] = by
            costSum += lay
        } else {
            done[i] += 1
        }
        return true
    }

    @discardableResult
    func replay(_ list: [Int], _ fresh: Int) -> Bool {
        setUp()
        for c in 0..<cellAt.count { cellAt[c] = -1 }
        for i in 0..<b.n {
            ropeAt[i] = -1
            done[i] = 0
        }
        taps = []
        costSum = 0
        var moved = true
        while moved && b.left > 0 {
            moved = false
            for i in list where b.off[i] >= 0 && tap(i) {
                moved = true
                while fresh >= 0 && b.off[fresh] >= 0 && tap(fresh) {}
            }
        }
        return b.left == 0
    }

    func trial(_ path: Path, _ st: [Int], _ order: [Int]) -> Int {
        let id = add(path, st)
        let ok = replay([id] + order, id)
        let sum = costSum
        drop()
        return ok ? sum : -1
    }
}

private struct Spot {
    let c, di, room, against, gap: Int
}

private struct Lane {
    let cells: [Int]
    let free: Int
    let ids: [Int]
}

private struct Shaped {
    let cells: [Int]
    let path: Path
    let lane: Lane
}

/// A candidate addition: a rope (lane set), a knot (pull > 0, rest) or a trap (gap).
private struct Cand {
    let path: Path
    let lane: Lane?
    let gain, bends, pull: Int
    let rest, gap: [Int]
}

private func knotSpots(_ occ: [Int], _ rest: [Int], _ w: Int, _ h: Int, _ mirrors: SqMirrors, _ pull: Int)
    -> (tight: [Spot], chain: [Spot], gapped: [Spot])
{
    var tight: [Spot] = [], chain: [Spot] = [], gapped: [Spot] = []
    for c in 0..<(w * h) {
        if occ[c] != -1 { continue }
        let x = c % w, y = c / w
        for di in 0..<4 {
            let dx = sqDx[di], dy = sqDy[di]
            let ax = x + dx, ay = y + dy
            if ax < 0 || ay < 0 || ax >= w || ay >= h { continue }
            let o = occ[ay * w + ax]
            let against = o == -1 ? rest[ay * w + ax] : -1
            if o >= 0 || against >= 0 {
                var room = 0
                var bx = x - dx, by = y - dy
                while room <= pull && bx >= 0 && by >= 0 && bx < w && by < h && occ[by * w + bx] == -1 {
                    room += 1
                    bx -= dx
                    by -= dy
                }
                if room >= 2 {
                    let s = Spot(c: c, di: di, room: room, against: against, gap: 0)
                    if o >= 0 { tight.append(s) } else { chain.append(s) }
                }
                continue
            }
            if mirrors.size > 0 {
                var ahead: [Int] = []
                if !rayCells(x, y, dx, dy, w, h, mirrors, &ahead) { continue }
                var gap = 0
                while gap < ahead.count && gap <= pull && (occ[ahead[gap]] == -1 || occ[ahead[gap]] == mirrorMark) {
                    gap += 1
                }
                if gap > 0 && gap <= pull && gap < ahead.count && occ[ahead[gap]] >= 0 {
                    gapped.append(Spot(c: c, di: di, room: 0, against: -1, gap: gap))
                }
                continue
            }
            var gap = 0
            var nx = ax, ny = ay
            while gap <= pull && nx >= 0 && ny >= 0 && nx < w && ny < h && occ[ny * w + nx] == -1 {
                gap += 1
                nx += dx
                ny += dy
            }
            if gap > 0 && gap <= pull && nx >= 0 && ny >= 0 && nx < w && ny < h && occ[ny * w + nx] >= 0 {
                gapped.append(Spot(c: c, di: di, room: 0, against: -1, gap: gap))
            }
        }
    }
    return (tight, chain, gapped)
}

func weave(_ rng: Rng, _ cfg: WeaveCfg) -> Woven? {
    let w = cfg.w, h = cfg.h, nn = w * h
    var occ = [Int](repeating: -1, count: nn)
    let mirrors = cfg.mirrors
    func xy(_ c: Int) -> Pt { Pt(c % w, c / w) }
    func blocked(_ path: Path) -> Bool { selfBlocked(path, w, h, mirrors) }
    for c in mirrors.keys { occ[c] = mirrorMark }
    let ib = Intentions(w, h, mirrors)
    let b = ib.b
    var order: [Int] = []
    var total0 = 0, bendSum = 0, covered = 0, knots = 0, traps = 0
    var mirrorUsed = [Bool](repeating: false, count: nn)
    var mirrorsUsed = 0
    var rest = [Int](repeating: -1, count: nn)

    // ---- shaping ropes ----
    func grow(_ start: Int, _ first: Int, _ straight: Double) -> [Int] {
        let want = cfg.lenLo + rng.below(cfg.lenHi - cfg.lenLo + 1)
        var cells = [start]
        var last = -1
        occ[start] = -2
        while cells.count < want {
            let c = cells[cells.count - 1]
            let x = c % w, y = c / w
            var opts: [Int] = []
            for d in 0..<4 {
                let nx = x + sqDx[d], ny = y + sqDy[d]
                if nx >= 0 && ny >= 0 && nx < w && ny < h && occ[ny * w + nx] == -1 { opts.append(d) }
            }
            if opts.isEmpty || (cells.count == 1 && first >= 0 && !opts.contains(first)) { break }
            let d: Int
            if cells.count == 1 && first >= 0 {
                d = first
            } else if last >= 0 && opts.contains(last) && rng.next() < straight {
                d = last
            } else {
                d = opts[rng.below(opts.count)]
            }
            last = d
            let nc = (y + sqDy[d]) * w + x + sqDx[d]
            cells.append(nc)
            occ[nc] = -2
        }
        for c in cells { occ[c] = -1 }
        return cells
    }

    func wayOut(_ x: Int, _ y: Int, _ d: Int) -> Lane? {
        var cells: [Int] = []
        let dx = sqDx[d], dy = sqDy[d]
        if mirrors.size > 0 {
            if !rayCells(x, y, dx, dy, w, h, mirrors, &cells) { return nil }
        } else {
            var a = x + dx, bb = y + dy
            while a >= 0 && bb >= 0 && a < w && bb < h {
                cells.append(bb * w + a)
                a += dx
                bb += dy
            }
        }
        var ids: [Int] = []
        var free = 0
        for c in cells {
            let o = occ[c]
            if o == -1 {
                free += 1
            } else if o >= 0 && !ids.contains(o) {
                ids.append(o)
            }
        }
        return Lane(cells: cells, free: free, ids: ids)
    }

    func dirIndex(_ dx: Int, _ dy: Int) -> Int {
        for d in 0..<4 where sqDx[d] == dx && sqDy[d] == dy { return d }
        genFail("bad direction")
    }

    func shape(_ start: Int, _ straight: Double, _ dir: Int) -> Shaped? {
        let s = xy(start)
        if dir >= 0 || rng.next() < 0.75 {
            var opts: [(Int, Lane, Int)] = []
            var sum = 0
            for d in 0..<4 {
                if dir >= 0 && d != dir { continue }
                let bx = s.q - sqDx[d], by = s.r - sqDy[d]
                if bx < 0 || by < 0 || bx >= w || by >= h || occ[by * w + bx] != -1 { continue }
                guard let lane = wayOut(s.q, s.r, d) else { continue }
                opts.append((d, lane, lane.cells.count + 1))
                sum += lane.cells.count + 1
            }
            if !opts.isEmpty {
                var r = rng.next() * Double(sum)
                var o = opts[opts.count - 1]
                for cand in opts {
                    r -= Double(cand.2)
                    if r < 0.0 {
                        o = cand
                        break
                    }
                }
                let cells = grow(start, (o.0 + 2) % 4, straight)
                let path = Array(cells.map(xy).reversed())
                if cells.count >= cfg.minLen && !blocked(path) { return Shaped(cells: cells, path: path, lane: o.1) }
            }
            if dir >= 0 { return nil }
        }
        let cells = grow(start, -1, straight)
        if cells.count < cfg.minLen { return nil }
        let a = cells.map(xy)
        let bpath = Array(a.reversed())
        var ok: [Shaped] = []
        for p in [a, bpath] where !blocked(p) {
            let hd = lastPt(p)
            let (dx, dy) = headDir(p)
            ok.append(Shaped(cells: cells, path: p, lane: wayOut(hd.q, hd.r, dirIndex(dx, dy))!))
        }
        if ok.isEmpty { return nil }
        if ok.count == 2
            && (ok[1].lane.cells.count > ok[0].lane.cells.count
                || (ok[1].lane.cells.count == ok[0].lane.cells.count && rng.next() < 0.5)) {
            return ok[1]
        }
        return ok[0]
    }

    func trial(_ path: Path, _ st: [Int]) -> Int { ib.trial(path, st, order) }

    func commit(_ c: Cand) {
        let id = ib.add(c.path, c.pull > 0 ? [c.pull] : [])
        if mirrors.size > 0 {
            for cell in b.seq[id] where mirrors.has(cell) && !mirrorUsed[cell] {
                mirrorUsed[cell] = true
                mirrorsUsed += 1
            }
        }
        ib.replay([id] + order, id)
        total0 = ib.costSum
        order = unique(ib.taps)
        for p in ib.paths[id] { occ[p.r * w + p.q] = id }
        covered += ib.paths[id].count
        bendSum += c.bends
        if c.pull > 0 {
            knots += 1
            for cell in c.rest { rest[cell] = id }
        }
        if !c.gap.isEmpty {
            traps += 1
            for cell in c.gap where occ[cell] == -1 { occ[cell] = kept }
        }
    }

    // ---- how the board stands ----
    var ahead: [[Int]] = []
    var blk: [[Int]] = []
    var lanes = [[Int]](repeating: [], count: nn)
    var up = [Int](repeating: 0, count: nn)
    func survey() {
        ahead = []
        blk = []
        for c in 0..<nn { lanes[c].removeAll(keepingCapacity: true) }
        for i in 0..<b.n {
            let q = b.seq[i]
            var free: [Int] = []
            var ids: [Int] = []
            var p = b.len[i]
            while p < q.count {
                let o = occ[q[p]]
                if o == -1 {
                    free.append(q[p])
                    lanes[q[p]].append(i)
                } else if o >= 0 && !ids.contains(o) {
                    ids.append(o)
                }
                p += 1
            }
            ahead.append(free)
            blk.append(ids)
        }
        for i in 0..<b.n { up[i] = 0 }
        var byCost = order
        ssort(&byCost) { x, y in ib.cost[y] - ib.cost[x] }
        for i in byCost {
            let d = ib.dep[i]
            if d >= 0 && up[i] + 1 > up[d] { up[d] = up[i] + 1 }
        }
    }

    // kind: 0 deep, 1 leaf, 2 inner, 3 any, 4 plain, 5 mirror
    func pickParent(_ kind: Int) -> Int {
        var sum = 0
        let wts: [Int] = (0..<ib.paths.count).map { i in
            let v: Int
            if ahead[i].isEmpty {
                v = 0
            } else if kind == 2 {
                v = ib.cost[i] > 0 ? 1 : 0
            } else if ib.cost[i] > 0 {
                v = 0
            } else if kind == 0 {
                v = (up[i] + 1) * (up[i] + 1)
            } else {
                v = 1
            }
            sum += v
            return v
        }
        if sum == 0 { return -1 }
        var r = rng.next() * Double(sum)
        for i in 0..<wts.count {
            r -= Double(wts[i])
            if r < 0.0 { return i }
        }
        return wts.count - 1
    }

    func aimed() -> (Int, Int)? {
        let idle = mirrors.keys.filter { !mirrorUsed[$0] }
        if idle.isEmpty { return nil }
        let m = idle[rng.below(idle.count)]
        let di = rng.below(4)
        let j = 1 + rng.below(3)
        let x = m % w - sqDx[di] * j
        let y = m / w - sqDy[di] * j
        if x < 0 || y < 0 || x >= w || y >= h { return nil }
        for k in 0..<j {
            let c = (y + sqDy[di] * k) * w + x + sqDx[di] * k
            if occ[c] != -1 { return nil }
        }
        return (y * w + x, di)
    }

    func candidate(_ kind: Int, _ at: Int) -> Cand? {
        var start = at >= 0 ? at : -1
        var dir = -1
        if kind == 5 {
            guard let a = aimed() else { return nil }
            start = a.0
            dir = a.1
        }
        let parent = (start >= 0 || kind == 3 || kind == 4) ? -1 : pickParent(kind)
        if parent >= 0 { start = ahead[parent][rng.below(ahead[parent].count)] }
        var t = 0
        while start < 0 && t < 6 {
            let c = rng.below(nn)
            if occ[c] == -1 { start = c }
            t += 1
        }
        if start < 0 { return nil }
        guard let c = shape(start, kind == 4 ? 1.0 : cfg.straight, dir) else { return nil }
        let sum = trial(c.path, [])
        if sum < 0 { return nil }
        return Cand(path: c.path, lane: c.lane, gain: sum - total0, bends: bendsOf(c.path), pull: 0, rest: [], gap: [])
    }

    // ---- knots and traps ----
    var mark = [Int](repeating: 0, count: nn + 1)
    var stamp = 0
    func below(_ blockers: [Int]) {
        stamp += 1
        var stack = blockers
        for z in stack { mark[z] = stamp }
        while let x = stack.popLast() {
            for y in blk[x] where mark[y] != stamp {
                mark[y] = stamp
                stack.append(y)
            }
        }
    }

    func tied(_ cell: Int) -> Bool {
        for id in lanes[cell] where mark[id] == stamp { return true }
        return false
    }

    func toPath(_ cells: [Int]) -> Path { Array(cells.map(xy).reversed()) }

    func walk(_ spot: Spot, _ k: Int) -> ([Int], [Int])? {
        let back = (spot.di + 2) % 4
        let want = max(k + 2, cfg.lenLo + rng.below(cfg.lenHi - cfg.lenLo + 1))
        var cells = [spot.c]
        var tail: [Int] = []
        var last = back
        var got = false
        occ[spot.c] = walked
        while cells.count + tail.count < want + k {
            let body = cells.count < want
            let c = (body || tail.isEmpty) ? cells[cells.count - 1] : tail[tail.count - 1]
            let x = c % w, y = c / w
            var opts: [Int] = []
            for di in 0..<4 {
                let nx = x + sqDx[di], ny = y + sqDy[di]
                let nc = ny * w + nx
                if nx >= 0 && ny >= 0 && nx < w && ny < h && occ[nc] == -1 && (!body || !tied(nc)) { opts.append(di) }
            }
            if opts.isEmpty { break }
            var di = 0
            if body {
                if cells.count <= k + 1 {
                    if !opts.contains(back) { break }
                    di = back
                } else {
                    di = (opts.contains(last) && rng.next() < cfg.straight) ? last : opts[rng.below(opts.count)]
                }
            } else {
                let ties = got ? [] : opts.filter { tied((y + sqDy[$0]) * w + x + sqDx[$0]) }
                di = !ties.isEmpty ? ties[rng.below(ties.count)] : opts[rng.below(opts.count)]
            }
            last = di
            let nc = (y + sqDy[di]) * w + x + sqDx[di]
            occ[nc] = walked
            if body {
                cells.append(nc)
            } else {
                tail.append(nc)
                if tied(nc) { got = true }
            }
        }
        for c in cells { occ[c] = -1 }
        for c in tail { occ[c] = -1 }
        if cells.count < max(cfg.minLen, k + 2) || blocked(toPath(cells)) { return nil }
        if k > 0 {
            if tail.count < k || !got { return nil }
            let joined = Array(cells[k...]) + tail
            if blocked(toPath(joined)) { return nil }
        }
        return (cells, tail)
    }

    func knot(_ spot: Spot) -> Cand? {
        guard let lane = wayOut(spot.c % w, spot.c / w, spot.di) else { return nil }
        if spot.against >= 0 {
            below(lane.ids + [spot.against])
        } else {
            below(lane.ids)
        }
        if tied(spot.c) { return nil }
        let k = 1 + rng.below(min(cfg.pull, spot.room - 1))
        guard let (cells, tail) = walk(spot, k) else { return nil }
        let joined = Array(cells[k...]) + tail
        let first = toPath(joined)
        let sum = trial(first, [k])
        if sum < 0 { return nil }
        return Cand(path: first, lane: nil, gain: sum - total0, bends: bendsOf(first), pull: k, rest: Array(cells[0..<k]), gap: [])
    }

    func trap(_ spot: Spot) -> Cand? {
        guard let lane = wayOut(spot.c % w, spot.c / w, spot.di) else { return nil }
        let gap = Array(lane.cells[0..<spot.gap])
        below(lane.ids)
        if tied(spot.c) || !gap.contains(where: tied) { return nil }
        guard let wk = walk(spot, 0) else { return nil }
        let path = toPath(wk.0)
        let sum = trial(path, [])
        if sum < 0 { return nil }
        let id = ib.add(path, [])
        ib.setUp()
        b.place(id, spot.gap)
        let dead = b.relax()
        ib.drop()
        if dead > 0 { return Cand(path: path, lane: nil, gain: sum - total0, bends: bendsOf(path), pull: 0, rest: [], gap: gap) }
        return nil
    }

    let sMin = 0
    let sMax = 999_999
    let meanLen = Double(cfg.lenLo + cfg.lenHi) / 2.0 * 0.85
    let coverGoal = cfg.cover * Double(nn)

    func seedCore() -> Bool {
        var occupied = [Bool](repeating: false, count: nn)
        var size = 0
        for i in 0..<cfg.initialRopes.count {
            let path = cfg.initialRopes[i]
            if path.count < 2 { return false }
            for p in path {
                if p.q < 0 || p.r < 0 || p.q >= w || p.r >= h || occupied[p.r * w + p.q] { return false }
                occupied[p.r * w + p.q] = true
                size += 1
            }
            let st = i < cfg.initialStops.count ? cfg.initialStops[i] : []
            _ = ib.add(path, st)
        }
        order = cfg.initialPlan ?? Array(0..<ib.paths.count)
        if !ib.replay(order, -1) { return false }
        total0 = ib.costSum
        bendSum = 0
        for p in ib.paths { bendSum += bendsOf(p) }
        covered = size
        knots = ib.stops.filter { !$0.isEmpty }.count
        for i in 0..<ib.paths.count {
            for p in ib.paths[i] { occ[p.r * w + p.q] = i }
            for offset in ib.stops[i] {
                var j = b.len[i]
                while j < b.len[i] + offset {
                    if occ[b.seq[i][j]] == -1 { rest[b.seq[i][j]] = i }
                    j += 1
                }
            }
        }
        order = unique(ib.taps)
        return true
    }

    func fits(_ c: Cand?, _ budget: Int) -> Cand? {
        guard let c else { return nil }
        return (c.gain + c.bends <= budget && bendSum + c.bends <= sMax) ? c : nil
    }

    func knotOrTrap(_ n: Int, _ room: Double, _ budget: Int) -> Cand? {
        let wantKnots = cfg.tie - knots
        let wantTraps = cfg.bait - traps
        if n < 2 || (wantKnots <= 0 && wantTraps <= 0)
            || !(rng.next() < Double(2 * (wantKnots + wantTraps)) / room) {
            return nil
        }
        let spots = knotSpots(occ, rest, w, h, mirrors, cfg.pull)
        let knotFirst = wantKnots > 0 && (wantTraps <= 0 || knots <= traps)
        var k = 0
        while k < 2 * knotTries {
            let isKnot = k < knotTries ? knotFirst : !knotFirst
            if (isKnot ? wantKnots : wantTraps) <= 0 {
                k = k < knotTries ? knotTries - 1 : 2 * knotTries
                k += 1
                continue
            }
            let list: [Spot]
            if !isKnot {
                list = spots.gapped
            } else if !spots.chain.isEmpty && (rng.next() < 0.5 || spots.tight.isEmpty) {
                list = spots.chain
            } else {
                list = spots.tight
            }
            if list.isEmpty {
                k += 1
                continue
            }
            let spot = list[rng.below(list.count)]
            if let c = fits(isKnot ? knot(spot) : trap(spot), budget) { return c }
            k += 1
        }
        return nil
    }

    let kindsAny = [3]
    let kindsPlain = [4]
    let kindsDeep = [0, 0, 1, 2, 0, 3, 1, 2]
    let kindsLeaf = [1, 2, 3, 1, 2, 4, 3, 1]
    let kindsInner = [2, 3, 4, 2, 3, 4, 2, 3]
    func bestRope(_ n: Int, _ budget: Int, _ desire: Double, _ need: Int) -> Cand? {
        let kinds: [Int]
        if n == 0 {
            kinds = kindsAny
        } else if budget < 1 {
            kinds = kindsPlain
        } else if desire >= 2.0 {
            kinds = kindsDeep
        } else if desire >= 1.0 {
            kinds = kindsLeaf
        } else {
            kinds = kindsInner
        }
        let aim = mirrors.size > mirrorsUsed && b.n >= 1
        var best: Cand?
        var bestMiss = 1.0e300
        for k in 0..<triesPerStep {
            let kind = (aim && k == 0) ? 5 : kinds[k % kinds.count]
            guard let c = fits(candidate(kind, -1), budget) else { continue }
            let lane = c.lane!
            let lands = need > 0 && c.gain + c.bends >= need
                && Double(covered + c.path.count) >= minCoverageSlide * Double(nn)
            let reaches = aim && lane.cells.contains { mirrors.has($0) && !mirrorUsed[$0] }
            var miss = abs(Double(c.gain) - desire) + rng.next() * 0.6
            miss -= desire >= 2.0 ? Double(min(lane.free, 4)) * 0.2 : 0.0
            miss -= lands ? 100.0 : 0.0
            miss -= reaches ? 1.5 : 0.0
            if miss < bestMiss {
                best = c
                bestMiss = miss
            }
        }
        return best
    }

    func nextAddition(_ score: Int) -> Cand? {
        let n = b.n
        let budget = sMax - score
        let room = max(1.0, (coverGoal - Double(covered)) / meanLen)
        let desire = cfg.tapDepth
        survey()
        return knotOrTrap(n, room, budget) ?? bestRope(n, budget, desire, sMin - score)
    }

    func layRopes() {
        var stuck = 0
        for _ in 0..<(2 * nn) {
            let score = total0 + bendSum
            if score >= sMin && b.n >= minRopes && Double(covered) >= coverGoal { break }
            guard let best = nextAddition(score) else {
                stuck += 1
                if stuck > maxStuck { break }
                continue
            }
            stuck = 0
            commit(best)
        }
    }

    func packGaps() {
        for _ in 0..<2 {
            var empty: [Int] = []
            for c in 0..<nn where occ[c] == -1 { empty.append(c) }
            var i = empty.count - 1
            while i > 0 {
                let j = rng.below(i + 1)
                empty.swapAt(i, j)
                i -= 1
            }
            for cell in empty {
                if occ[cell] != -1 { continue }
                let budget = sMax - total0 - bendSum
                for _ in 0..<3 {
                    guard let c = candidate(budget < 1 ? 4 : 3, cell) else { continue }
                    if c.gain + c.bends > budget || bendSum + c.bends > sMax { continue }
                    commit(c)
                    break
                }
            }
        }
    }

    if !cfg.initialRopes.isEmpty && !seedCore() { return nil }
    layRopes()
    packGaps()
    let n = b.n
    if n < minRopes || !ib.replay(order, -1) { return nil }
    return finished(cfg, ib)
}

/// The finished level (bounds always kept): checked and measured, or nil if it
/// is too sparse or too loose.
private func finished(_ cfg: WeaveCfg, _ ib: Intentions) -> Woven? {
    let w = cfg.w, h = cfg.h, n = ib.b.n
    let ropes = ib.paths
    let solution = ib.taps
    var cells = 0
    for p in ropes { cells += p.count }
    let filled = Double(cells) / Double(w * h)
    var blocked = 0
    for i in 0..<n where ib.cost[i] > 0 { blocked += 1 }
    let share = Double(blocked) / Double(n)
    if w <= smallW {
        if filled < minCoverageSmall { return nil }
    } else if filled < minCoverageSlide || share < minBlockedShare {
        return nil
    }
    let start = somePaths(ropes)
    if !allGone(sqPlay(start, w, h, solution, cfg.mirrors)) { return nil }
    let fin = sqBoardExn(start, w, h, cfg.mirrors)
    let looped = sqLooped(fin)
    var tiedUp = 0, fatal = 0
    for i in 0..<n {
        if !ib.stops[i].isEmpty && looped[i] { tiedUp += 1 }
        let to = fin.slideTo(i)
        if to > 0 {
            fin.place(i, to)
            if fin.relax() > 0 { fatal += 1 }
            fin.place(i, 0)
        }
    }
    return Woven(ropes: ropes, taps: solution, knots: tiedUp, traps: fatal)
}
