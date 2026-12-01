// grid-generator.js: fixed board dimensions, candidates chosen by measured play.
// Ported from gridgen.dart.
import Foundation

/// A level's specification: grid, size, difficulty, features and seed.
public struct Spec: Sendable, Hashable {
    public var hex: Bool
    public var w, h: Int
    public var difficulty: Double
    public var mirrors, springs: Bool
    public var seed: String
    public var requireSlide = false
    public var minMirrors = 0, minSprings = 0
    public var colossal = false
    public init(hex: Bool, w: Int, h: Int, difficulty: Double, mirrors: Bool, springs: Bool, seed: String,
                requireSlide: Bool = false, minMirrors: Int = 0, minSprings: Int = 0, colossal: Bool = false) {
        self.hex = hex; self.w = w; self.h = h; self.difficulty = difficulty; self.mirrors = mirrors
        self.springs = springs; self.seed = seed; self.requireSlide = requireSlide
        self.minMirrors = minMirrors; self.minSprings = minSprings; self.colossal = colossal
    }
}

/// A generated level: the board with its certificate plan, par and measurements.
public struct Level: Sendable {
    public var board: Board
    public var par: Int
    public var exact: Bool
    public var coverage, wins, challenge: Double
    public var layoutKey: String
}

private func coverage(_ b: Board) -> Double {
    var sum = 0
    for p in b.ropes { sum += p.count }
    return Double(sum) / Double(b.w * b.h - b.mirrors.count - b.springs.count)
}

private func adjacent(_ a: Pt, _ b: Pt, _ hex: Bool) -> Bool {
    let dq = b.q - a.q, dr = b.r - a.r
    if hex { return hexDirIndex(dq, dr) >= 0 }
    return (dq == 0 && (dr == 1 || dr == -1)) || (dr == 0 && (dq == 1 || dq == -1))
}

private func valid(_ b: Board, _ g: Geo) -> Bool {
    var used = [Bool](repeating: false, count: b.w * b.h)
    for p in b.springs { used[g.cell(p)] = true }
    for m in b.mirrors { used[g.cell(m.cell)] = true }
    for path in b.ropes {
        if path.count < 2 { return false }
        for i in 0..<path.count {
            let p = path[i]
            if !g.inside(p) || used[g.cell(p)] { return false }
            if i > 0 && !adjacent(path[i - 1], p, b.hex) { return false }
            used[g.cell(p)] = true
        }
    }
    return true
}

private struct Core {
    let ropes: [Path]
    let stops: [[Int]]
    let plan: [Int]
}

private func repeatedCore(_ hex: Bool, _ w: Int, _ height: Int, _ d: Double, _ rng: Rng) -> Core? {
    var options: [[Path]] = []
    let maximum = min(min(10, min(w, height) / 2), max(w, height) - 4)
    let wanted = jsRound(3.0 + max(0.0, min(1.0, (d - 60.0) / 40.0)) * Double(maximum - 3))
    var depth = min(maximum, wanted)
    while depth >= 3 {
        let roomy = min(w, height) >= 10
        let extra = roomy ? rng.below(3) : 0
        let bottom = roomy ? 2 + rng.below(3) : 2
        let side = roomy ? 1 + rng.below(2) : 1
        var a: [Pt] = [], b: [Pt] = []
        let left = -depth - 3 - extra
        for r in stride(from: 1, through: depth, by: 1) { a.append(Pt(0, r)) }
        for q in stride(from: -1, through: left, by: -1) { a.append(Pt(q, depth)) }
        var column = left
        for r in stride(from: depth - 1, through: 0, by: -1) {
            let next = (extra > 0 && r > 0 && r % 3 == 1) ? left - 1 : left
            if next != column { a.append(Pt(next, r + 1)) }
            a.append(Pt(next, r))
            column = next
        }
        for q in stride(from: left + 1, through: -depth - 2, by: 1) { a.append(Pt(q, 0)) }
        for q in stride(from: -depth, through: -1, by: 1) { b.append(Pt(q, 0)) }
        for q in stride(from: -1, through: -side, by: -1) { b.append(Pt(q, -1)) }
        for r in stride(from: -2, through: -bottom, by: -1) { b.append(Pt(-side, r)) }
        for q in stride(from: 1 - side, through: 0, by: 1) { b.append(Pt(q, -bottom)) }
        for r in stride(from: 1 - bottom, through: -1, by: 1) { b.append(Pt(0, r)) }
        for turnN in 0..<(hex ? 6 : 4) {
            for flip in [false, true] {
                let ropes: [Path] = [a, b].map { path in
                    path.map { p in
                        var q = p.q, r = p.r
                        if flip { swap(&q, &r) }
                        for _ in 0..<turnN {
                            let t = q
                            if hex {
                                q = -r
                                r = t + r
                            } else {
                                q = -r
                                r = t
                            }
                        }
                        return Pt(q, r)
                    }
                }
                var r0 = 1_000_000, r1 = -1_000_000
                for path in ropes {
                    for p in path {
                        r0 = min(r0, p.r)
                        r1 = max(r1, p.r)
                    }
                }
                let rows = r1 - r0 + 1
                if rows > height { continue }
                let row = rng.below(height - rows + 1)
                var x0 = 1_000_000, x1 = -1_000_000
                for path in ropes {
                    for p in path {
                        let c = p.q + (hex ? floorDiv(p.r - r0 + row, 2) : 0)
                        x0 = min(x0, c)
                        x1 = max(x1, c)
                    }
                }
                let width = x1 - x0 + 1
                if width > w { continue }
                let col = rng.below(w - width + 1)
                options.append(ropes.map { path in path.map { Pt($0.q - x0 + col, $0.r - r0 + row) } })
            }
        }
        if !options.isEmpty { break }
        depth -= 1
    }
    if options.isEmpty { return nil }
    let chosen = options[rng.below(options.count)]
    let board = Board(hex: hex, w: w, h: height, ropes: chosen, mirrors: [], springs: [], plan: [])
    let g = board.geo()
    let solution = board.solve(g, somePaths(chosen), 2000, [])
    if solution.solved != true { return nil }
    let proven = board.minimumTaps(g, solution.moves, 20000)
    var stops = [[Int]](repeating: [], count: chosen.count)
    var offsets = [Int](repeating: 0, count: chosen.count)
    var paths = somePaths(chosen)
    for i in proven.plan {
        guard let mv = g.tap(paths, i) else { return nil }
        if mv.event == evSlide {
            offsets[i] += mv.distance
            stops[i].append(offsets[i])
        }
        paths = mv.paths
    }
    return Core(ropes: chosen, stops: stops, plan: proven.plan)
}

private func placeMirrors(_ hex: Bool, _ w: Int, _ height: Int, _ count: Int, _ rng: Rng, _ avoid: [Bool]) -> [Mirror] {
    var cells: [Pt] = []
    for i in 0..<(w * height) {
        let p = hex ? hexPoint(i, w) : Pt(i % w, i / w)
        let column = p.q + (hex ? floorDiv(p.r, 2) : 0)
        if column > 0 && column < w - 1 && p.r > 0 && p.r < height - 1 && !avoid[i] { cells.append(p) }
    }
    var out: [Mirror] = []
    var near = [Bool](repeating: false, count: w * height)
    func index(_ p: Pt) -> Int { hex ? hexCell(p, w) : p.r * w + p.q }
    var tries = 0
    while out.count < count && !cells.isEmpty && tries < count * 40 {
        tries += 1
        let p = cells[rng.below(cells.count)]
        if near[index(p)] { continue }
        if hex {
            out.append(Mirror(p, rng.below(3)))
        } else {
            out.append(Mirror(p, rng.next() < 0.5 ? 0 : 1))
        }
        near[index(p)] = true
        for d in 0..<(hex ? 6 : 4) {
            let q = hex ? Pt(p.q + hexDq[d], p.r + hexDr[d]) : Pt(p.q + sqDx[d], p.r + sqDy[d])
            near[index(q)] = true
        }
    }
    return out
}

func knotsFor(_ d: Double) -> Int { knotsWanted(300.0 * pow(max(0.0, d) / 100.0, 1.3)) }

private func woven(_ hex: Bool, _ w: Int, _ height: Int, _ d: Double, _ rng: Rng, _ style: Style, _ longRopes: Bool,
                   _ mirrorCount: Int, _ coreWanted: Bool) -> Board? {
    let area = w * height
    let strength = d / 100.0
    let length = longRopes ? min(w, height) * 2 : max(7, jsRound(Double(min(w, height) * 2)))
    let core = (coreWanted && !longRopes) ? repeatedCore(hex, w, height, d, rng) : nil
    var mirrors: [Mirror] = []
    if mirrorCount > 0 {
        var avoid = [Bool](repeating: false, count: area)
        if let core {
            let tracks = hex
                ? hexCompileExn(w, height, [], somePaths(core.ropes)).tracks
                : sqTracks(somePaths(core.ropes), w, height, SqMirrors.empty())!
            for t in tracks {
                for x in t { avoid[x] = true }
            }
        }
        mirrors = placeMirrors(hex, w, height, mirrorCount, rng, avoid)
        if mirrors.isEmpty { return nil }
    }
    let iropes = core?.ropes ?? []
    let istops = core?.stops ?? []
    let iplan = core?.plan
    let kf = Double(knotsFor(d))
    if hex {
        let knots = max(
            max(area >= 30 && d >= 20.0 ? 1 : 0, jsRound(Double(area) / (longRopes ? 50.0 : 32.0) * strength * strength)),
            longRopes ? 0 : jsRound(kf * min(1.0, Double(area) / 150.0) * 0.7))
        let traps = longRopes ? 0 : jsRound(kf * min(1.0, Double(area) / 150.0))
        guard let raw = hexBuild(rng, HexCfg(
            w: w, h: height, stage: jsRound(d * 0.59), coverage: 0.99, length: length, tapDepth: strength * 8.0,
            mirrors: mirrors, knots: knots, traps: traps,
            initialRopes: iropes, initialStops: istops, initialPlan: iplan)) else { return nil }
        let turning = !mirrors.isEmpty ? hexTurning(w, height, mirrors, raw.ropes) : []
        return Board(hex: true, w: w, h: height, ropes: raw.ropes,
                     mirrors: mirrors.filter { turning.contains(hexCell($0.cell, w)) }, springs: [], plan: raw.plan)
    }
    let knots = longRopes ? jsRound(Double(area) / 40.0 * strength) : knotsFor(d)
    let traps = longRopes ? jsRound(Double(area) / 70.0 * strength) : knotsFor(d)
    let mmap = SqMirrors.sized(area)
    for m in mirrors { mmap.set(m.cell.r * w + m.cell.q, m.kind) }
    guard let raw = weave(rng, WeaveCfg(
        w: w, h: height,
        lenLo: longRopes ? 6 : style.lenLo,
        lenHi: longRopes ? length : max(style.lenLo, style.lenHi(min(w, height))),
        minLen: longRopes ? 2 : style.minLen,
        straight: style.straight, cover: 0.99, tapDepth: strength * 8.0,
        tie: knots, bait: traps, pull: longRopes ? 5 : 3, mirrors: mmap,
        initialRopes: iropes, initialStops: istops, initialPlan: iplan)) else { return nil }
    var used = [Bool](repeating: false, count: area)
    if !mirrors.isEmpty {
        for t in sqTracks(somePaths(raw.ropes), w, height, mmap)! {
            for c in t { used[c] = true }
        }
    }
    return Board(hex: false, w: w, h: height, ropes: raw.ropes,
                 mirrors: mirrors.filter { used[$0.cell.r * w + $0.cell.q] }, springs: [], plan: raw.taps)
}

private func addSpinners(_ start: Board, _ rng: Rng, _ count: Int) -> Board? {
    var board = start
    for _ in 0..<count {
        let g = board.geo()
        var blocked = [Bool](repeating: false, count: board.w * board.h)
        for path in board.ropes {
            for p in path { blocked[g.cell(p)] = true }
        }
        for m in board.mirrors { blocked[g.cell(m.cell)] = true }
        for p in board.springs { blocked[g.cell(p)] = true }
        for path in board.ropes {
            let (dq, dr) = g.direction(path)
            let p = Pt(lastPt(path).q + dq, lastPt(path).r + dr)
            if g.inside(p) { blocked[g.cell(p)] = true }
        }
        let manual = board.replayPlan(g, board.plan).taps
        var routes: [Pt] = []
        var paths = somePaths(board.ropes)
        for step in 0..<manual {
            let i = board.plan[step]
            let mv = g.tap(paths, i)!
            let len = paths[i]!.count
            routes.append(contentsOf: mv.route[len...])
            paths = mv.paths
        }
        var seen = Set<Pt>()
        func fresh(_ group: [Pt]) -> [Pt] {
            var cells = group.filter { p in
                if !g.inside(p) || blocked[g.cell(p)] || seen.contains(p) { return false }
                seen.insert(p)
                return true
            }
            var i = cells.count - 1
            while i > 0 {
                let j = rng.below(i + 1)
                cells.swapAt(i, j)
                i -= 1
            }
            return cells
        }
        let b0 = board
        func tryCells(_ cells: [Pt]) -> Board? {
            // Eager, like the JS (map then find): every candidate is evaluated.
            let first = cells.prefix(16).map { withSpinner(b0, $0) }
            for x in first { if let x { return x } }
            let second = cells.prefix(8).map { searchSpinner(b0, $0) }
            for x in second { if let x { return x } }
            return nil
        }
        guard let placed = tryCells(fresh(routes)) ?? tryCells(fresh(waysOut(board))) else { return nil }
        board = placed
    }
    return board
}

private func waysOut(_ board: Board) -> [Pt] {
    var out: [Pt] = []
    let w = board.w
    if board.hex {
        let tracks = hexCompileExn(board.w, board.h, board.mirrors, somePaths(board.ropes)).tracks
        for (i, t) in tracks.enumerated() {
            for k in board.ropes[i].count..<max(board.ropes[i].count, t.count) { out.append(hexPoint(t[k], w)) }
        }
    } else {
        let tracks = sqTracks(somePaths(board.ropes), board.w, board.h, SqMirrors.ofBoard(board))!
        for (i, t) in tracks.enumerated() {
            for k in board.ropes[i].count..<max(board.ropes[i].count, t.count) { out.append(Pt(t[k] % w, t[k] / w)) }
        }
    }
    return out
}

private func withSpinner(_ board: Board, _ cell: Pt) -> Board? {
    let b = board.withSprings(board.springs + [cell], board.plan)
    let g = b.geo()
    var paths = somePaths(b.ropes)
    for step in 0..<b.plan.count {
        let i = b.plan[step]
        guard let mv = g.tap(paths, i) else { return nil }
        if mv.event == evBounce && lastPt(mv.route) == cell {
            let a = Array(b.plan[0...step]) + [i] + Array(b.plan[(step + 1)...])
            let z = b.plan + [i]
            for plan in [a, z] where bounceStep(b, g, plan, cell) == step { return b.withPlan(plan) }
            return nil
        }
        paths = mv.paths
    }
    return nil
}

private func searchSpinner(_ board: Board, _ cell: Pt) -> Board? {
    let b = board.withSprings(board.springs + [cell], board.plan)
    let g = b.geo()
    let solution = b.solve(g, somePaths(b.ropes), jsRound(12000.0 / Double(b.ropes.count)), board.plan)
    if solution.solved == true && bounceStep(b, g, solution.moves, cell) >= 0 { return b.withPlan(solution.moves) }
    return nil
}

private func bounceStep(_ b: Board, _ g: Geo, _ plan: [Int], _ at: Pt) -> Int {
    let played = b.replayPlan(g, plan)
    if !played.solved { return -1 }
    let start = somePaths(b.ropes)
    var paths = start
    for step in 0..<played.taps {
        let mv = g.tap(paths, plan[step])!
        if mv.event == evBounce && lastPt(mv.route) == at {
            let m = g.tap(start, plan[step])
            return (m != nil && m!.event == evBounce) ? -1 : step
        }
        paths = mv.paths
    }
    return -1
}

private func featuresUsed(_ b: Board, _ g: Geo) -> Bool {
    var wanted = [Bool](repeating: false, count: b.w * b.h)
    var left = 0
    for p in b.springs where !wanted[g.cell(p)] {
        wanted[g.cell(p)] = true
        left += 1
    }
    for m in b.mirrors where !wanted[g.cell(m.cell)] {
        wanted[g.cell(m.cell)] = true
        left += 1
    }
    var paths = somePaths(b.ropes)
    for i in b.plan {
        guard let mv = g.tap(paths, i) else { return false }
        let len = paths[i]!.count
        for k in len..<max(len, mv.route.count) {
            let p = mv.route[k]
            if g.inside(p) && wanted[g.cell(p)] {
                wanted[g.cell(p)] = false
                left -= 1
            }
        }
        paths = mv.paths
    }
    return left == 0
}

private struct FeatureStats {
    let usedMirrors, usedSprings, manualMirrors, manualSprings: Int
}

private func featureStats(_ b: Board, _ g: Geo, _ plan: [Int], _ manual: Int) -> FeatureStats? {
    let area = b.w * b.h
    var turned = [Bool](repeating: false, count: area)
    var bounced = [Bool](repeating: false, count: area)
    var mturned = [Bool](repeating: false, count: area)
    var mbounced = [Bool](repeating: false, count: area)
    var paths = somePaths(b.ropes)
    for step in 0..<plan.count {
        let i = plan[step]
        let path = paths[i]
        guard let mv = g.tap(paths, i) else { return nil }
        let len = path!.count
        for at in len..<max(len, mv.route.count) {
            let p = mv.route[at]
            if !g.inside(p) { continue }
            let m = g.mirror[g.cell(p)]
            if m < 0 { continue }
            let before = mv.route[at - 1]
            let dq = p.q - before.q, dr = p.r - before.r
            let o: (Int, Int)
            if b.hex {
                let d = hexReflect(hexDirIndex(dq, dr), m)
                o = (hexDq[d], hexDr[d])
            } else {
                o = turn(m, dq, dr)
            }
            if o.0 != dq || o.1 != dr {
                turned[g.cell(p)] = true
                if step < manual { mturned[g.cell(p)] = true }
            }
        }
        if mv.event == evBounce {
            let c = g.cell(lastPt(mv.route))
            bounced[c] = true
            if step < manual { mbounced[c] = true }
        }
        paths = mv.paths
    }
    func count(_ a: [Bool]) -> Int { a.filter { $0 }.count }
    return FeatureStats(usedMirrors: count(turned), usedSprings: count(bounced),
                        manualMirrors: count(mturned), manualSprings: count(mbounced))
}

private func regional(_ b: Board) -> Bool {
    if b.w < 8 || b.h < 8 { return true }
    var area = [0, 0, 0, 0]
    var used = [0, 0, 0, 0]
    func zone(_ p: Pt) -> Int {
        let col = p.q + (b.hex ? floorDiv(p.r, 2) : 0)
        return (Double(col) >= Double(b.w) / 2.0 ? 1 : 0) + 2 * (Double(p.r) >= Double(b.h) / 2.0 ? 1 : 0)
    }
    for i in 0..<(b.w * b.h) {
        let p = b.hex ? hexPoint(i, b.w) : Pt(i % b.w, i / b.w)
        area[zone(p)] += 1
    }
    for path in b.ropes {
        for p in path { used[zone(p)] += 1 }
    }
    for i in 0..<4 where !(Double(used[i]) / Double(area[i]) >= 0.55) { return false }
    return true
}

private func trivial(_ b: Board, _ g: Geo) -> Bool {
    if b.ropes.count <= 3 { return false }
    let start = somePaths(b.ropes)
    for i in 0..<b.ropes.count {
        if let mv = g.tap(start, i), b.allFree(g, mv.paths) { return true }
    }
    return false
}

private func postpone(_ b: Board, _ g: Geo, _ plan: [Int]) -> [Int] {
    var best = plan
    var taps = b.replayPlan(g, plan).taps
    var k = min(taps, best.count) - 1
    while k >= 0 {
        defer { k -= 1 }
        let i = best[k]
        if indexFrom(best, i, k + 1) >= 0 { continue }
        var trial = Array(best[0..<k])
        trial.append(contentsOf: best[(k + 1)...])
        trial.append(i)
        let r = b.replayPlan(g, trial)
        if r.solved && r.taps < taps {
            best = trial
            taps = r.taps
        }
    }
    return best
}

/// Par: unneeded exits postponed to the automatic release, then a bounded search.
private func score(_ b: Board, _ g: Geo, _ skip: Bool) -> Par {
    if skip { return Par(plan: b.plan, par: b.replayPlan(g, b.plan).taps, exact: false) }
    let budget = 2500
    if b.springs.isEmpty && !b.hex {
        let paths = somePaths(b.ropes)
        let start = sqPostponeExits(paths, b.w, b.h, b.plan, g.sqm) ?? b.plan
        return sqFewestPlayerTaps(paths, b.w, b.h, start, budget, g.sqm)!
    }
    if b.springs.isEmpty {
        let start = hexPostponeExits(b.w, b.h, b.mirrors, b.ropes, b.plan) ?? b.plan
        return hexFewestPlayerTaps(b.w, b.h, b.mirrors, b.ropes, start, budget)
    }
    let start = postpone(b, g, b.plan)
    if b.ropes.count <= 12 { return b.minimumTaps(g, start, 1200) }
    return Par(plan: start, par: b.replayPlan(g, start).taps, exact: false)
}

private func casualRate(_ b: Board, _ g: Geo, _ rng: Rng, _ games: Int) -> Double {
    if b.springs.isEmpty && !b.hex { return sqCasualWins(somePaths(b.ropes), b.w, b.h, rng, games, g.sqm) }
    if b.springs.isEmpty { return hexCasualWins(b.w, b.h, b.mirrors, b.ropes, rng, games) }
    var wins = 0
    for _ in 0..<games {
        var paths = somePaths(b.ropes)
        for _ in 0..<(b.ropes.count * 6 + 20) {
            var moves: [Move] = []
            for i in 0..<paths.count where paths[i] != nil {
                if let m = g.tap(paths, i) { moves.append(m) }
            }
            if moves.isEmpty { break }
            let exits = moves.filter { $0.event == evExit }
            let pool = !exits.isEmpty ? exits : moves
            paths = pool[rng.below(pool.count)].paths
            if allGone(paths) {
                wins += 1
                break
            }
        }
    }
    return Double(wins) / Double(max(1, games))
}

func targetChallenge(_ d: Double) -> Double { 0.5 + 9.5 * pow(max(0.0, min(100.0, d)) / 100.0, 1.3) }

func winCeiling(_ d: Double) -> Double { 1.0 - 0.5 * max(0.0, min(1.0, (d - 30.0) / 70.0)) }

/// grid-generator.js generate(): the best of a few seeded candidates, or nil.
public func gridGenerate(_ s: Spec) -> Level? {
    let w = s.w, height = s.h, d = s.difficulty
    let rng = rngOf("grid/3/\(s.seed)")
    let roll = rng.next()
    let twisty = min(w, height) >= 7 && d >= 35.0
    let style = styles[roll < 0.4 ? 0 : ((roll < 0.73 || !twisty) ? 1 : 2)]
    let colossal = s.colossal
    let strength = d / 100.0
    let spinnerCount = s.springs ? max(1, max(1, s.minSprings)) : 0
    let minM = s.minMirrors > 0 ? s.minMirrors : 2
    let mirrorCount = !s.mirrors
        ? 0
        : min(jsRound(Double(w * height) / 14.0), s.hex ? 2 * minM + 2 : minM + 2 + jsRound(2.0 * strength))
    let hardness = max(0.0, (d - 40.0) / 60.0)
    let sampleLimit = colossal ? 3 : 10
    let minCoverage = w * height <= 48 ? 0.8 : 0.85
    let target = targetChallenge(d)
    let ceiling = winCeiling(d)
    var best: Level?
    var bestValue = -1.0e300
    for attempt in 0..<sampleLimit {
        let wantsCore = d >= 60.0 && attempt % 2 == 0
        var cand = woven(s.hex, w, height, d, rng, style, colossal, mirrorCount, wantsCore)
        if spinnerCount > 0, let c = cand, valid(c, c.geo()) { cand = addSpinners(c, rng, spinnerCount) }
        guard let b = cand else { continue }
        let g = b.geo()
        let start = somePaths(b.ropes)
        if b.w != w || b.h != height || b.ropes.count < 2 || !valid(b, g) || b.allFree(g, start) { continue }
        if (s.mirrors && b.mirrors.isEmpty) || (s.springs && b.springs.isEmpty) { continue }
        let density = coverage(b)
        if density < minCoverage || !regional(b) { continue }
        let replayed = b.replayPlan(g, b.plan)
        if !replayed.solved || !featuresUsed(b, g) { continue }
        let result = score(b, g, colossal)
        if !b.mirrors.isEmpty || !b.springs.isEmpty {
            if let m = featureStats(b, g, result.plan, result.par),
               b.mirrors.count < s.minMirrors || b.springs.count < s.minSprings
                || m.usedMirrors != b.mirrors.count || m.usedSprings != b.springs.count
                || m.manualMirrors < s.minMirrors || m.manualSprings < s.minSprings {
                continue
            }
        }
        let played = b.replayPlan(g, result.plan)
        var slides = 0, bounces = 0
        var anySlide = false
        for (k, e) in played.events.enumerated() {
            if e == evSlide {
                anySlide = true
                if k < result.par { slides += 1 }
            } else if e == evBounce && k < result.par {
                bounces += 1
            }
        }
        if (s.requireSlide || density < 0.85) && !anySlide { continue }
        if result.par * 3 < b.ropes.count || trivial(b, g) { continue }
        let inter = colossal ? 0.0 : interaction(b, g, result.plan, result.par)
        let wins = colossal
            ? 1.0
            : casualRate(b, g, rngOf("casual/\(s.seed)/\(attempt)"), !b.springs.isEmpty ? 10 : 32)
        let work = Double(slides + bounces)
        let challenge = work + 6.0 * (1.0 - wins)
        var value = density * 3.0 - abs(challenge - target) * 0.5
        value -= max(0.0, wins - ceiling) * 4.0
        value += colossal ? 0.0 : hardness * inter * 0.25
        if value > bestValue {
            bestValue = value
            best = Level(board: b.withPlan(result.plan), par: result.par, exact: result.exact,
                         coverage: density, wins: wins, challenge: challenge, layoutKey: "")
        }
        if colossal || (density >= 0.9 && abs(challenge - target) <= 0.5 && wins <= ceiling) { break }
    }
    return best
}
