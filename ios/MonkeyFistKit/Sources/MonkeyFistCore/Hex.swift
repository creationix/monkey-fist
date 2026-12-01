// Hex boards without spinners: the woven builder and the compact offset kernels of
// hex/engine.js. Axial q/r coordinates; cell indices are offset columns.
// Ported from flutter/lib/core/hex.dart.

public let hexDq = [1, 0, -1, -1, 0, 1]
public let hexDr = [0, 1, 1, 0, -1, -1]

@inline(__always) public func hexInside(_ w: Int, _ h: Int, _ p: Pt) -> Bool {
    p.r >= 0 && p.r < h && p.q + floorDiv(p.r, 2) >= 0 && p.q + floorDiv(p.r, 2) < w
}

@inline(__always) public func hexCell(_ p: Pt, _ w: Int) -> Int { p.r * w + p.q + floorDiv(p.r, 2) }

/// c >= 0 always, so truncating / and % match Math.floor and the JS %.
@inline(__always) public func hexPoint(_ c: Int, _ w: Int) -> Pt {
    let r = c / w
    return Pt(c % w - r / 2, r)
}

/// ((x % 6) + 6) % 6 is non-negative whether % truncates (JS, Swift) or not (Dart).
@inline(__always) func hexReflect(_ d: Int, _ axis: Int) -> Int { ((2 * axis - d) % 6 + 6) % 6 }

func hexDirIndex(_ dq: Int, _ dr: Int) -> Int {
    for d in 0..<6 where hexDq[d] == dq && hexDr[d] == dr { return d }
    return -1
}

func hexMirrors(_ w: Int, _ h: Int, _ mirrors: [Mirror]) -> SqMirrors {
    let m = SqMirrors.sized(w * h)
    for x in mirrors { m.set(hexCell(x.cell, w), x.kind) }
    return m
}

/// Append the cells ahead of `head` moving in direction d, to the edge; false if
/// the way out would enter a cell twice. Turning mirror cells go to `turns` when
/// `wantTurns` (Dart's nullable `turns`).
private func rayTrackCore(_ w: Int, _ h: Int, _ head: Int, _ d0: Int, _ m: SqMirrors, _ out: inout [Int],
                          _ turns: inout [Int], _ wantTurns: Bool) -> Bool {
    let start = out.count
    var p = hexPoint(head, w)
    var d = d0
    var turned = false
    while true {
        p = Pt(p.q + hexDq[d], p.r + hexDr[d])
        if !hexInside(w, h, p) { break }
        let c = hexCell(p, w)
        let axis = m.get(c)
        out.append(c)
        if axis >= 0 {
            let e = hexReflect(d, axis)
            if e != d {
                turned = true
                if wantTurns && !containsInt(turns, c) { turns.append(c) }
            }
            d = e
            if out.count - start > 2 * w * h { return false }
        }
    }
    return !(turned && hasDup(out, start))
}

/// _rayTrack(..., out, null)
private func rayTrack(_ w: Int, _ h: Int, _ head: Int, _ d0: Int, _ m: SqMirrors, _ out: inout [Int]) -> Bool {
    var none: [Int] = []
    return rayTrackCore(w, h, head, d0, m, &out, &none, false)
}

/// _rayTrack(..., out, turns)
private func rayTrack(_ w: Int, _ h: Int, _ head: Int, _ d0: Int, _ m: SqMirrors, _ out: inout [Int],
                      _ turns: inout [Int]) -> Bool {
    rayTrackCore(w, h, head, d0, m, &out, &turns, true)
}

private func exitIndex(_ w: Int, _ path: Path, _ m: SqMirrors) -> Int {
    let (dq, dr) = headDir(path)
    let d = hexDirIndex(dq, dr)
    let axis = m.get(hexCell(lastPt(path), w))
    return axis < 0 ? d : hexReflect(d, axis)
}

/// Mirror cells on which some rope's way out actually turns.
func hexTurning(_ w: Int, _ h: Int, _ mirrors: [Mirror], _ paths: [Path]) -> [Int] {
    let bent = hexMirrors(w, h, mirrors)
    var turns: [Int] = []
    for path in paths {
        var scratch: [Int] = []
        _ = rayTrack(w, h, hexCell(lastPt(path), w), exitIndex(w, path, bent), bent, &scratch, &turns)
    }
    return turns
}

final class HexBoard {
    let w: Int
    let n: Int
    var tracks: [[Int]]
    var lengths: [Int]
    var offsets: [Int]
    var occupied: [Int]
    var at: [Int]
    var reach: [Int]
    var left: Int
    init(_ w: Int, _ n: Int, _ tracks: [[Int]], _ lengths: [Int], _ offsets: [Int], _ occupied: [Int],
         _ at: [Int], _ reach: [Int], _ left: Int) {
        self.w = w; self.n = n; self.tracks = tracks; self.lengths = lengths; self.offsets = offsets
        self.occupied = occupied; self.at = at; self.reach = reach; self.left = left
    }

    /// Where rope i would stop: its new offset, -1 if it would leave, -2 if gone.
    func to(_ i: Int) -> Int {
        if i < 0 || i >= n || offsets[i] < 0 { return -2 }
        let track = tracks[i]
        let length = lengths[i]
        var p = offsets[i] + length
        while p < track.count && occupied[track[p]] < 0 { p += 1 }
        return p == track.count ? -1 : p - length
    }

    func place(_ i: Int, _ target: Int) {
        let from = offsets[i]
        let track = tracks[i]
        let length = lengths[i]
        if from >= 0 {
            var j = from
            while j < from + length {
                occupied[track[j]] = -1
                j += 1
            }
            left -= 1
        }
        if target >= 0 {
            var j = target
            while j < target + length {
                occupied[track[j]] = i
                at[track[j]] = j
                j += 1
            }
            left += 1
        }
        offsets[i] = target
    }

    func free() -> Bool {
        for i in 0..<n where offsets[i] >= 0 && to(i) != -1 { return false }
        return true
    }

    func paths() -> [Path?] {
        (0..<n).map { i -> Path? in
            if offsets[i] < 0 { return nil }
            let t = tracks[i]
            let o = offsets[i]
            return (0..<lengths[i]).map { j in hexPoint(t[o + j], w) }
        }
    }

    /// Optimistically let every rope use cells another could eventually vacate.
    /// Updates `reach` in place (later ropes in a pass see earlier updates).
    private func relaxed() {
        for i in 0..<n { reach[i] = offsets[i] }
        var changed = true
        while changed {
            changed = false
            for i in 0..<n {
                if reach[i] < 0 { continue }
                let track = tracks[i]
                let length = lengths[i]
                var next = reach[i]
                while true {
                    let j = next + length
                    if j >= track.count {
                        next = -1
                        break
                    }
                    let c = track[j]
                    let owner = occupied[c]
                    if owner >= 0 && reach[owner] >= 0 && (owner == i ? next : reach[owner]) <= at[c] { break }
                    next += 1
                }
                if next != reach[i] {
                    reach[i] = next
                    changed = true
                }
            }
        }
    }

    func dead() -> Bool {
        relaxed()
        for i in 0..<n where reach[i] >= 0 { return true }
        return false
    }

    func frozen() -> [Int] {
        relaxed()
        var out: [Int] = []
        for i in 0..<n where offsets[i] >= 0 && reach[i] == offsets[i] { out.append(i) }
        return out
    }
}

func hexCompile(_ w: Int, _ h: Int, _ mirrors: [Mirror], _ paths: [Path?]) -> HexBoard? {
    let n = paths.count
    let area = w * h
    var tracks: [[Int]] = []
    tracks.reserveCapacity(n)
    var lengths = [Int](repeating: 0, count: n)
    var offsets = [Int](repeating: -1, count: n)
    var occupied = [Int](repeating: -1, count: area)
    var at = [Int](repeating: 0, count: area)
    let bent = hexMirrors(w, h, mirrors)
    var left = 0
    for i in 0..<n {
        guard let path = paths[i] else {
            tracks.append([])
            continue
        }
        var track = path.map { hexCell($0, w) }
        for j in 0..<track.count {
            occupied[track[j]] = i
            at[track[j]] = j
        }
        if bent.size > 0 {
            if !rayTrack(w, h, track[track.count - 1], exitIndex(w, path, bent), bent, &track) { return nil }
        } else {
            let (dq, dr) = headDir(path)
            var p = Pt(lastPt(path).q + dq, lastPt(path).r + dr)
            while hexInside(w, h, p) {
                track.append(hexCell(p, w))
                p = Pt(p.q + dq, p.r + dr)
            }
        }
        tracks.append(track)
        lengths[i] = path.count
        offsets[i] = 0
        left += 1
    }
    return HexBoard(w, n, tracks, lengths, offsets, occupied, at, [Int](repeating: 0, count: n), left)
}

func hexCompileExn(_ w: Int, _ h: Int, _ mirrors: [Mirror], _ paths: [Path?]) -> HexBoard {
    guard let b = hexCompile(w, h, mirrors, paths) else { genFail("A rope's way out passes a cell twice") }
    return b
}

func hexReplay(_ w: Int, _ h: Int, _ mirrors: [Mirror], _ moves: [Int], _ paths: [Path?]) -> Replayed {
    let board = hexCompileExn(w, h, mirrors, paths)
    var events: [Int] = []
    var taps = 0
    var automatic = false
    for i in moves {
        let target = board.to(i)
        if target == -2 || target == board.offsets[i] {
            return Replayed(solved: false, taps: taps, events: events, paths: board.paths())
        }
        if !automatic { taps += 1 }
        board.place(i, target)
        events.append(target < 0 ? evExit : evSlide)
        if board.free() { automatic = true }
    }
    return Replayed(solved: board.left == 0, taps: taps, events: events, paths: board.paths())
}

func hexSolve(_ w: Int, _ h: Int, _ mirrors: [Mirror], _ paths: [Path?], _ budget: Int, _ prefer: [Int]) -> Solved {
    let board = hexCompileExn(w, h, mirrors, paths)
    var seen = Set<[Int]>()
    var moves: [Int] = []
    var nodes = 0
    var exhausted = false
    func search(_ pi: Int) -> Bool {
        if board.left == 0 { return true }
        let state = board.offsets
        if seen.contains(state) { return false }
        nodes += 1
        if nodes > budget {
            exhausted = true
            return false
        }
        seen.insert(state)
        if board.dead() { return false }
        let p0 = pi < prefer.count ? prefer[pi] : -1
        var tries: [(Int, Int)] = []
        for i in 0..<paths.count {
            let target = board.to(i)
            if target != -2 && target != board.offsets[i] { tries.append((i, target)) }
        }
        ssort(&tries) { a, b in
            if a.0 == p0 { return -1 }
            if b.0 == p0 { return 1 }
            return (a.1 < 0 ? 0 : 1) - (b.1 < 0 ? 0 : 1)
        }
        for t in tries {
            let (i, target) = t
            let from = board.offsets[i]
            board.place(i, target)
            moves.append(i)
            if search(i == p0 ? pi + 1 : pi) { return true }
            board.place(i, from)
            moves.removeLast()
            if exhausted { break }
        }
        return false
    }
    let solved = search(0)
    return Solved(solved: solved ? true : (exhausted ? nil : false), moves: solved ? moves : [], nodes: nodes)
}

func hexPostponeExits(_ w: Int, _ h: Int, _ mirrors: [Mirror], _ ropes: [Path], _ plan: [Int]) -> [Int]? {
    let start = somePaths(ropes)
    var best = plan
    var result = hexReplay(w, h, mirrors, best, start)
    if !result.solved { return nil }
    for _ in 0..<2 {
        var improved = false
        var k = best.count - 1
        while k >= 0 {
            defer { k -= 1 }
            let i = best[k]
            if indexFrom(best, i, k + 1) >= 0 { continue }
            var trial = Array(best[0..<k])
            var j = k + 1
            while j < best.count {
                trial.append(best[j])
                j += 1
            }
            trial.append(i)
            let r = hexReplay(w, h, mirrors, trial, start)
            if r.solved && r.taps < result.taps {
                best = trial
                result = r
                improved = true
            }
        }
        if !improved { break }
    }
    return best
}

func hexCasualWins(_ w: Int, _ h: Int, _ mirrors: [Mirror], _ ropes: [Path], _ rng: Rng, _ games: Int) -> Double {
    var wins = 0
    var exits: [Int] = []
    var moves: [Int] = []
    let start = somePaths(ropes)
    var g = 0
    while g < games {
        g += 1
        let b = hexCompileExn(w, h, mirrors, start)
        while true {
            exits.removeAll(keepingCapacity: true)
            moves.removeAll(keepingCapacity: true)
            for i in 0..<ropes.count where b.offsets[i] >= 0 {
                let t = b.to(i)
                if t == -1 {
                    exits.append(i)
                } else if t != b.offsets[i] {
                    moves.append(i)
                    moves.append(t)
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

func hexFewestPlayerTaps(_ w: Int, _ h: Int, _ mirrors: [Mirror], _ ropes: [Path], _ fallback: [Int],
                         _ budget: Int) -> Par {
    let start = somePaths(ropes)
    let verified = hexReplay(w, h, mirrors, fallback, start)
    if !verified.solved { genFail("Par requires a replayable Hex solution") }
    let b = hexCompileExn(w, h, mirrors, start)
    let n = b.n
    var moves: [Int] = []
    var tried: [[Int]: Int] = [:]
    var rank = [Int](repeating: 1_000_000, count: n)
    var later = [Int](repeating: 1_000_000, count: n)
    for step in 0..<fallback.count {
        let id = fallback[step]
        if rank[id] == 1_000_000 { rank[id] = step }
        later[id] = step
    }
    var nodes = 0
    var exhausted = false
    var blockers = [Bool](repeating: false, count: n)
    func bound() -> Int {
        for i in 0..<n { blockers[i] = false }
        var count = 0
        for i in 0..<n where b.offsets[i] >= 0 {
            let t = b.tracks[i]
            var k = b.offsets[i] + b.lengths[i]
            while k < t.count {
                let owner = b.occupied[t[k]]
                if owner >= 0 && !blockers[owner] {
                    blockers[owner] = true
                    count += 1
                }
                k += 1
            }
        }
        return count
    }

    func search(_ remaining: Int) -> Bool {
        if b.free() { return true }
        if remaining == 0 || bound() > remaining { return false }
        nodes += 1
        if nodes > budget {
            exhausted = true
            return false
        }
        let state = b.offsets
        if let t0 = tried[state], t0 >= remaining { return false }
        if b.dead() {
            tried[state] = 1_000_000
            return false
        }
        var choices: [(Int, Int, Int)] = []
        for i in 0..<n {
            let to = b.to(i)
            if to != -2 && to != b.offsets[i] { choices.append((i, to, b.offsets[i] != 0 ? later[i] : rank[i])) }
        }
        ssort(&choices) { a, c in a.2 != c.2 ? a.2 - c.2 : a.0 - c.0 }
        for t in choices {
            let (i, to, _) = t
            let from = b.offsets[i]
            b.place(i, to)
            moves.append(i)
            if search(remaining - 1) { return true }
            moves.removeLast()
            b.place(i, from)
            if exhausted { return false }
        }
        tried[state] = remaining
        return false
    }

    var taps = max(1, bound())
    while taps < verified.taps && !exhausted {
        if search(taps) {
            let manual = moves.count
            for i in 0..<n where b.offsets[i] >= 0 { moves.append(i) }
            return Par(plan: moves, par: manual, exact: true)
        }
        taps += 1
    }
    return Par(plan: fallback, par: verified.taps, exact: !exhausted)
}

private struct HexIntent {
    let moves: [Int]
    let cost: Int
}

/// Replay exact slide destinations (stops are head cells, in order per rope).
private func hexIntentions(_ w: Int, _ h: Int, _ mirrors: [Mirror], _ ropes: [Path], _ stops: [[Int]],
                           _ certificate: [Int]?) -> HexIntent? {
    let b = hexCompileExn(w, h, mirrors, somePaths(ropes))
    let n = ropes.count
    var done = [Int](repeating: 0, count: n)
    var released = [Int](repeating: 0, count: w * h)
    var movedAt = [Int](repeating: 0, count: n)
    var moves: [Int] = []
    var cost = 0
    func step(_ i: Int) -> Bool {
        let from = b.offsets[i]
        let target = b.to(i)
        if target == -2 || target == from { return false }
        let expected = stops[i]
        let stop = done[i] < expected.count ? expected[done[i]] : -1
        let length = b.lengths[i]
        let track = b.tracks[i]
        if stop >= 0 {
            if target < 0 || track[target + length - 1] != stop { return false }
        } else if target != -1 {
            return false
        }
        var layer = movedAt[i]
        let end = target < 0 ? track.count : target + length
        var j = from + length
        while j < end {
            layer = max(layer, released[track[j]])
            j += 1
        }
        if target >= 0 {
            let owner = b.occupied[track[end]]
            if owner >= 0 { layer = max(layer, movedAt[owner]) }
        }
        layer += 1
        movedAt[i] = layer
        let stopAt = target < 0 ? from + length : min(from + length, target)
        j = from
        while j < stopAt {
            released[track[j]] = layer
            j += 1
        }
        b.place(i, target)
        done[i] += 1
        moves.append(i)
        if target < 0 { cost += layer }
        return true
    }

    if let certificate {
        for i in certificate where !step(i) { return nil }
    } else {
        var changed = true
        while changed && b.left > 0 {
            changed = false
            var i = n - 1
            while i >= 0 {
                if step(i) { changed = true }
                i -= 1
            }
        }
    }
    return b.left > 0 ? nil : HexIntent(moves: moves, cost: cost)
}

struct HexCfg {
    let w: Int
    let h: Int
    let stage: Int
    let coverage: Double
    let length: Int
    let tapDepth: Double
    let mirrors: [Mirror]
    let knots: Int
    let traps: Int
    let initialRopes: [Path]
    let initialStops: [[Int]]
    let initialPlan: [Int]?
    init(w: Int, h: Int, stage: Int, coverage: Double, length: Int, tapDepth: Double, mirrors: [Mirror],
         knots: Int, traps: Int, initialRopes: [Path], initialStops: [[Int]], initialPlan: [Int]?) {
        self.w = w; self.h = h; self.stage = stage; self.coverage = coverage; self.length = length
        self.tapDepth = tapDepth; self.mirrors = mirrors; self.knots = knots; self.traps = traps
        self.initialRopes = initialRopes; self.initialStops = initialStops; self.initialPlan = initialPlan
    }
}

struct HexBuilt {
    let ropes: [Path]
    let plan: [Int]
    init(_ ropes: [Path], _ plan: [Int]) { self.ropes = ropes; self.plan = plan }
}

private struct HexShape {
    let path: Path
    let ids: [Int]
    let ray: [Int]
    let turns: [Int]
}

func hexBuild(_ rng: Rng, _ cfg: HexCfg) -> HexBuilt? {
    let w = cfg.w, h = cfg.h, area = w * h
    let points = (0..<area).map { hexPoint($0, w) }
    let neighbours: [[Int]] = (0..<area).map { c in
        (0..<6).map { d in
            let q = Pt(points[c].q + hexDq[d], points[c].r + hexDr[d])
            return hexInside(w, h, q) ? hexCell(q, w) : -1
        }
    }
    var occupied = [Int](repeating: -1, count: area)
    var seen = [Int](repeating: 0, count: area)
    var forward = [Int](repeating: 0, count: area)
    let mirrors = cfg.mirrors
    var ropes: [Path] = []
    var stops: [[Int]] = []
    var stamp = 0, covered = 0, knots = 0
    var result = HexIntent(moves: [], cost: 0)
    let bent = hexMirrors(w, h, mirrors)
    var tile = [Bool](repeating: false, count: area)
    for c in bent.keys { tile[c] = true }
    var kept = [Bool](repeating: false, count: area)
    func free(_ c: Int) -> Bool { c >= 0 && occupied[c] < 0 && !tile[c] && !kept[c] }

    func ray(_ head: Int, _ d: Int) -> [Int]? {
        var out: [Int] = []
        if bent.size > 0 {
            return rayTrack(w, h, head, d, bent, &out) ? out : nil
        }
        var c = neighbours[head][d]
        while c >= 0 {
            out.append(c)
            c = neighbours[c][d]
        }
        return out
    }

    func intent(_ cert: [Int]?) -> HexIntent? { hexIntentions(w, h, mirrors, ropes, stops, cert) }

    func shape(_ want: Int, _ aim: (Int, Int)?) -> HexShape? {
        let minimum = 2
        var head = aim != nil ? aim!.0 : -1
        if aim == nil {
            for _ in 0..<24 {
                let c = rng.below(area)
                if free(c) {
                    head = c
                    break
                }
            }
        }
        if head < 0 { return nil }
        let dir = aim != nil ? aim!.1 : rng.below(6)
        let back = (dir + 3) % 6
        let second = neighbours[head][back]
        if !free(second) { return nil }
        var turns: [Int] = []
        var ahead: [Int] = []
        if bent.size > 0 {
            if !rayTrack(w, h, head, dir, bent, &ahead, &turns) { return nil }
        } else {
            var c = neighbours[head][dir]
            while c >= 0 {
                ahead.append(c)
                c = neighbours[c][dir]
            }
        }
        stamp += 1
        var body = [head, second]
        seen[head] = stamp
        seen[second] = stamp
        for c in ahead { forward[c] = stamp }
        if forward[second] == stamp { return nil }
        var previous = back
        var choices: [Int] = []
        while body.count < want {
            choices.removeAll(keepingCapacity: true)
            let tip = body[body.count - 1]
            for d in 0..<6 {
                let c = neighbours[tip][d]
                if free(c) && seen[c] != stamp && forward[c] != stamp { choices.append(d) }
            }
            if choices.isEmpty { break }
            previous = (containsInt(choices, previous) && rng.next() < 0.38) ? previous : choices[rng.below(choices.count)]
            let c = neighbours[tip][previous]
            seen[c] = stamp
            body.append(c)
        }
        if body.count < minimum { return nil }
        let ids = Array(body.reversed())
        return HexShape(path: ids.map { points[$0] }, ids: ids, ray: ahead, turns: turns)
    }

    // Optional repeated-slide core, replayed before any gap-filling additions.
    if !cfg.initialRopes.isEmpty {
        var used = [Bool](repeating: false, count: area)
        var size = 0
        for path in cfg.initialRopes {
            if path.count < 2 { return nil }
            for p in path where !hexInside(w, h, p) || used[hexCell(p, w)] { return nil }
            for p in path {
                used[hexCell(p, w)] = true
                size += 1
            }
            ropes.append(path)
        }
        let core = hexCompileExn(w, h, mirrors, somePaths(ropes))
        for i in 0..<ropes.count {
            let offs = i < cfg.initialStops.count ? cfg.initialStops[i] : []
            stops.append(offs.map { o in core.tracks[i][o + core.lengths[i] - 1] })
        }
        guard let r = intent(cfg.initialPlan) else { return nil }
        result = r
        for i in 0..<ropes.count {
            for p in ropes[i] { occupied[hexCell(p, w)] = i }
        }
        covered = size
        knots = stops.filter { !$0.isEmpty }.count
    }
    // Mutual-wait pairs: at least one rope of each must slide.
    let stage = cfg.stage
    var attempt = 0
    while attempt < max(5000, area * 24) && knots < cfg.knots {
        attempt += 1
        let length = min(38, 7 + stage / 2)
        let base = 4 + stage / 14
        guard let a = shape(base + rng.below(length), nil) else { continue }
        for c in a.ids { occupied[c] = 9999 }
        let bs = shape(base + rng.below(length), nil)
        for c in a.ids { occupied[c] = -1 }
        guard let bb = bs else { continue }
        if !a.ray.contains(where: { containsInt(bb.ids, $0) }) || !bb.ray.contains(where: { containsInt(a.ids, $0) }) {
            continue
        }
        let i = ropes.count
        ropes.append(a.path)
        ropes.append(bb.path)
        stops.append([])
        stops.append([])
        let board = hexCompileExn(w, h, mirrors, somePaths(ropes))
        var trial: HexIntent? = nil
        for id in [i, i + 1] {
            let target = board.to(id)
            if target <= 0 { continue }
            stops[id] = [board.tracks[id][target + board.lengths[id] - 1]]
            trial = intent(nil)
            if trial != nil { break }
            stops[id] = []
        }
        guard let accepted = trial else {
            ropes.removeLast()
            ropes.removeLast()
            stops.removeLast()
            stops.removeLast()
            continue
        }
        result = accepted
        knots += 1
        for c in a.ids { occupied[c] = i }
        for c in bb.ids { occupied[c] = i + 1 }
        covered += a.ids.count + bb.ids.count
    }
    // Long, winding additions that make many existing ropes wait.
    var attempts = 0
    var turnedBy = [Bool](repeating: false, count: area)
    var turnedCount = 0
    func aimAt() -> (Int, Int)? {
        let idle = mirrors.filter { !turnedBy[hexCell($0.cell, w)] }
        if idle.isEmpty { return nil }
        let m = idle[rng.below(idle.count)]
        let c = hexCell(m.cell, w)
        let dirs = [0, 1, 2, 3, 4, 5].filter { $0 % 3 != m.kind % 3 }
        let d = dirs[rng.below(dirs.count)]
        let j = 1 + rng.below(3)
        var head = c
        var k = 0
        while k < j && head >= 0 {
            head = neighbours[head][(d + 3) % 6]
            k += 1
        }
        var x = head
        k = 0
        while k < j && x >= 0 {
            if !free(x) { return nil }
            k += 1
            x = neighbours[x][d]
        }
        return head >= 0 ? (head, d) : nil
    }

    func noteTurns(_ path: Path) {
        if bent.size > 0 {
            var t: [Int] = []
            var scratch: [Int] = []
            _ = rayTrack(w, h, hexCell(lastPt(path), w), exitIndex(w, path, bent), bent, &scratch, &t)
            for c in t where !turnedBy[c] {
                turnedBy[c] = true
                turnedCount += 1
            }
        }
    }

    for path in ropes { noteTurns(path) }
    var traps = 0
    func tryTrap() -> Bool {
        let board = hexCompileExn(w, h, mirrors, somePaths(ropes))
        let wayOut: [[Bool]] = (0..<ropes.count).map { i in
            var s = [Bool](repeating: false, count: area)
            let t = board.tracks[i]
            var k = board.lengths[i]
            while k < t.count {
                s[t[k]] = true
                k += 1
            }
            return s
        }
        var spots: [(Int, Int, Int, [Int])] = []
        var deadly: [(Int, Int, Int, [Int])] = []
        for c in 0..<area {
            if !free(c) { continue }
            for d in 0..<6 {
                if !free(neighbours[c][(d + 3) % 6]) { continue }
                guard let ahead = ray(c, d) else { continue }
                var gap = 0
                while gap < ahead.count && gap < 4 && occupied[ahead[gap]] < 0 { gap += 1 }
                if gap >= 1 && gap <= 3 && gap < ahead.count && occupied[ahead[gap]] >= 0 {
                    var ok = true
                    for k in 0..<gap where kept[ahead[k]] { ok = false }
                    if !ok { continue }
                    let cells = Array(ahead[0..<gap])
                    let spot = (c, d, gap, cells)
                    let blocker = occupied[ahead[gap]]
                    spots.append(spot)
                    if blocker < wayOut.count {
                        let wo = wayOut[blocker]
                        if wo[c] || cells.contains(where: { wo[$0] }) { deadly.append(spot) }
                    }
                }
            }
        }
        let pool = !deadly.isEmpty ? deadly : spots
        for _ in 0..<16 {
            if pool.isEmpty { break }
            let (sc, sd, sgap, scells) = pool[rng.below(pool.count)]
            let want = 3 + Int((rng.next() * max(2.0, Double(cfg.length) / 2.0)).rounded(.down))
            guard let shaped = shape(want, (sc, sd)) else { continue }
            let id = ropes.count
            ropes.append(shaped.path)
            stops.append([])
            let trial = intent(nil)
            var fatal = false
            if trial != nil {
                let board = hexCompileExn(w, h, mirrors, somePaths(ropes))
                if board.to(id) == sgap {
                    board.place(id, sgap)
                    fatal = board.dead()
                }
            }
            if !fatal {
                ropes.removeLast()
                stops.removeLast()
                continue
            }
            result = trial!
            noteTurns(shaped.path)
            for c in shaped.ids { occupied[c] = id }
            covered += shaped.ids.count
            for x in scells { kept[x] = true }
            traps += 1
            return true
        }
        return false
    }

    let limit = area * 22
    while Double(covered) < Double(area) * cfg.coverage && attempts < limit {
        if traps < cfg.traps && ropes.count >= 2 && rng.next() < 0.5 && tryTrap() { continue }
        var best: (HexShape, HexIntent, Double)? = nil
        let aim = bent.size > turnedCount
        var n = 0
        while n < 12 {
            let old = attempts
            attempts += 1
            if !(old < limit) { break }
            let want = 4 + Int(((0.45 + 0.55 * rng.next()) * Double(cfg.length)).rounded(.down))
            let aimSpot = (aim && n < 4) ? aimAt() : nil
            n += 1
            guard let s = shape(want, aimSpot) else { continue }
            ropes.append(s.path)
            stops.append([])
            let trial = intent(nil)
            ropes.removeLast()
            stops.removeLast()
            guard let tr = trial else { continue }
            var fresh = 0
            for c in s.turns where !turnedBy[c] { fresh += 1 }
            let gain = Double(tr.cost - result.cost) * (cfg.tapDepth - 1.0) + Double(s.ids.count * 4) + Double(30 * fresh)
            if best == nil || gain > best!.2 { best = (s, tr, gain) }
        }
        guard let chosen = best else { continue }
        let (s, t, _) = chosen
        let id = ropes.count
        ropes.append(s.path)
        stops.append([])
        result = t
        noteTurns(s.path)
        for c in s.ids { occupied[c] = id }
        covered += s.ids.count
    }
    if intent(result.moves) == nil { genFail("Hex weaving certificate failed") }
    return HexBuilt(ropes, result.moves)
}
