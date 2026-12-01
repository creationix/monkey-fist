// The game layer of app.js: state, taps and queued motions with shared-path
// traffic, automatic release, undo, hints, auto-solve, scoring and stars, the
// camera (fit, rotation, zoom and pan) and hit-testing. No UI framework: the app
// only draws what this exposes, forwards taps and plays the effects it emits.
// Ported from flutter/lib/game/game_state.dart.
import Foundation
import MonkeyFistCore

/// Sound effects, as in sounds.js. The argument is a pitch index or the star count.
public enum Sfx: Sendable, Equatable {
    case activate, slide, reflect, spring, pop, bump, thud, blocked, undo, hint, win
}

public final class Motion {
    public let i: Int
    public let path: Path
    public let route: [Pt]
    public let event: Int
    public let finalPath: Path?
    public let distance: Double
    /// The spring a bounce reflects from.
    public let spring: Pt?
    // A bounce's head enters the spring cell, then the rope folds back over its
    // own drawn line for bounceDuration seconds (hold counts down). rotation is
    // the spinner's resting angle when the approach began.
    var hold = 0.0, bounceDuration = 0.0, bounceLength = 0.0
    var rotation: Double?
    var springTrace: Trace?
    var springTraceKey = ""
    public internal(set) var progress = 0.0
    var speed = 0.0
    var impacted = false
    var swished = false
    public internal(set) var waiting = false
    let automatic: Bool
    var queued: Motion?
    let visits: [Int: Int]
    var traffic: [(Motion, Double, Double)] = []
    let popNote: Int
    let reflections: [Int]
    var nextReflection = 0
    let serial: Int

    init(i: Int, path: Path, route: [Pt], event: Int, finalPath: Path?, distance: Double, spring: Pt?,
         automatic: Bool, visits: [Int: Int], popNote: Int, reflections: [Int], serial: Int) {
        self.i = i; self.path = path; self.route = route; self.event = event; self.finalPath = finalPath
        self.distance = distance; self.spring = spring; self.automatic = automatic; self.visits = visits
        self.popNote = popNote; self.reflections = reflections; self.serial = serial
    }
}

struct Snapshot {
    let paths: [Path?]
    let plan: [Int]
    let lost: Bool
}

/// What the renderer draws for a rope: screen points, the arrowhead's unit
/// direction, and where a reflecting rope folds back over itself (or -1).
public struct RopeDrawing {
    public var points: [Vec]
    public var head: Vec
    public var foldIndex = -1
}

/// Board events (rope tap outcomes) as integer codes from the core.
public let eventExit = 0, eventBounce = 1, eventSlide = 2

@inline(__always) private func cellKey(_ p: Pt) -> Int { (p.q + 4096) * 8192 + p.r + 4096 }

private func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double { min(max(x, lo), hi) }

public final class GameState {
    public let level: Level
    public let geo: Geo
    public var sfx: (Sfx, Int) -> Void
    public private(set) var paths: [Path?] = []
    public private(set) var plan: [Int] = []
    /// Moving ropes by index, in the order they started (as a JS Map iterates).
    public private(set) var moves: [Int: Motion] = [:]
    private var moveOrder: [Int] = []
    public private(set) var taps = 0
    public private(set) var undos = 3
    private var history: [Snapshot] = []
    public private(set) var auto = false
    public private(set) var ended = false
    public private(set) var lost = false
    public private(set) var usedAuto = false
    /// 0...1 fade of the empty grid after auto-solve.
    public private(set) var outro = 0.0
    public private(set) var hint = -1
    public private(set) var hintTime = 0.0
    public private(set) var bump = -1
    public private(set) var bumpTime = 0.0
    private var clearNo = 0
    public private(set) var stars = -1
    public private(set) var frozen: [Int] = []
    private var serial = 0
    public var speedFactor = 1.0
    public private(set) var clock = 0.0
    public private(set) var activations: [Int: Double] = [:]
    // Spinner angles by cell: each bounce turns its spinner half a turn.
    private var springRotations: [Int: Double] = [:]
    // Mirrors and springs no rope can reach any more fade out (by cell).
    private var featureAlpha: [Int: Double] = [:]
    private var liveFeatures = Set<Int>()
    private var featuresDirty = true
    public private(set) var fading = false
    public var tiles = false
    public private(set) var notice = ""
    public private(set) var noticeTime = 0.0
    public var onFinish: ((Int) -> Void)?

    // ---- view ----
    public private(set) var width = 360.0, height = 640.0
    var padTop = 80.0, padBottom = 90.0, padLeft = 12.0, padRight = 12.0
    public private(set) var rotated = false
    public private(set) var fitScale = 30.0, zoom = 1.0
    var camX = 0.0, camY = 0.0
    public private(set) var scale = 30.0, ox = 0.0, oy = 0.0
    private var cx = 0.0, cy = 0.0, bw = 0.0, bh = 0.0

    public init(_ level: Level, sfx: @escaping (Sfx, Int) -> Void = { _, _ in }) {
        self.level = level
        geo = level.board.geo()
        self.sfx = sfx
        restart()
    }

    public var board: Board { level.board }
    public var par: Int { level.par }
    public var ropesLeft: Int { paths.reduce(0) { $0 + ($1 == nil ? 0 : 1) } }
    public var moving: Bool { !moves.isEmpty }
    /// Boards whose fitted cells are under 56 points may zoom and pan (input.js).
    public var zoomable: Bool { fitScale < 56 }

    public func restart() {
        paths = board.ropes.map { Optional($0) }
        plan = board.plan
        moves = [:]
        moveOrder = []
        taps = 0
        undos = 3
        history = []
        auto = false
        ended = false
        lost = false
        usedAuto = false
        outro = 0
        hint = -1
        hintTime = 0
        bump = -1
        clearNo = 0
        stars = -1
        frozen = []
        activations = [:]
        springRotations = [:]
        resetFeatures()
        say("")
    }

    private func setMove(_ i: Int, _ m: Motion?) {
        if let m {
            if moves[i] == nil { moveOrder.append(i) }
            moves[i] = m
        } else if moves.removeValue(forKey: i) != nil {
            moveOrder.removeAll { $0 == i }
        }
    }

    private func resetFeatures() {
        featureAlpha = [:]
        for m in board.mirrors { featureAlpha[geo.cell(m.cell)] = 1 }
        for p in board.springs { featureAlpha[geo.cell(p)] = 1 }
        liveFeatures = Set(featureAlpha.keys)
        featuresDirty = true
        fading = false
    }

    /// A mirror's or spring's opacity: 0 once no rope can reach it.
    public func featureOpacity(_ p: Pt) -> Double { geo.inside(p) ? featureAlpha[geo.cell(p)] ?? 1 : 1 }

    /// A feature stays while a cord occupies it or any queued animation will pass
    /// through it, even when the logical board has already moved past that move.
    private func updateFeatures(_ dt: Double) {
        fading = false
        if featureAlpha.isEmpty { return }
        if featuresDirty {
            featuresDirty = false
            liveFeatures = paths.allSatisfy { $0 == nil } ? [] : reachableFeatures(geo, paths, 10000)
        }
        var live = liveFeatures
        func keep(_ p: Pt) { if geo.inside(p) { live.insert(geo.cell(p)) } }
        for path in paths { path?.forEach(keep) }
        for m in allMotions() {
            var k = Int(m.progress.rounded(.down))
            while k < m.route.count {
                keep(m.route[k])
                k += 1
            }
        }
        for (key, alpha) in featureAlpha {
            let target = live.contains(key) ? 1.0 : 0.0
            let delta = target - alpha
            let next = alpha + (delta == 0 ? 0 : (delta > 0 ? 1 : -1)) * min(abs(delta), dt)
            featureAlpha[key] = next
            if next != target { fading = true }
        }
    }

    private func say(_ text: String) {
        notice = text
        noticeTime = text.isEmpty ? 0 : 1.6
    }

    // MARK: - Camera

    func project(_ q: Double, _ r: Double) -> (Double, Double) {
        board.hex ? (q + r / 2.0, r * 3.0.squareRoot() / 2.0) : (q, r)
    }

    public func screenAt(_ q: Double, _ r: Double) -> Vec {
        var (x, y) = project(q, r)
        if rotated { (x, y) = (-y, x) }
        return Vec(ox + x * scale, oy + y * scale)
    }

    public func screen(_ p: Pt) -> Vec { screenAt(Double(p.q), Double(p.r)) }

    /// Every cell of the board, in index order.
    public func cells() -> [Pt] {
        (0..<(board.w * board.h)).map { c in board.hex ? hexPoint(c, board.w) : Pt(c % board.w, c / board.w) }
    }

    /// Fit the board between the control bands, rotating it by 90° when that
    /// makes it larger (as app.js does). Zoom and pan carry over, constrained to
    /// the new view; a board that no longer zooms returns to fit.
    public func resize(_ w: Double, _ h: Double, top: Double = 80, bottom: Double = 90, left: Double = 12,
                       right: Double = 12) {
        width = w
        height = h
        padTop = top
        padBottom = bottom
        padLeft = left
        padRight = right
        var x0 = 1e9, x1 = -1e9, y0 = 1e9, y1 = -1e9
        for p in cells() {
            let (x, y) = project(Double(p.q), Double(p.r))
            x0 = min(x0, x); x1 = max(x1, x)
            y0 = min(y0, y); y1 = max(y1, y)
        }
        x0 -= 0.6; x1 += 0.6; y0 -= 0.6; y1 += 0.6
        let bw = x1 - x0, bh = y1 - y0
        let uw = max(80.0, w - left - right), uh = max(80.0, h - top - bottom)
        let normal = min(uw / bw, uh / bh), turned = min(uw / bh, uh / bw)
        rotated = turned > normal
        fitScale = max(1.0, min(110.0, rotated ? turned : normal))
        cx = rotated ? -(y1 + y0) / 2 : (x1 + x0) / 2
        cy = rotated ? (x1 + x0) / 2 : (y1 + y0) / 2
        self.bw = rotated ? bh : bw
        self.bh = rotated ? bw : bh
        if !zoomable {
            zoom = 1
            camX = 0
            camY = 0
        }
        applyCamera()
    }

    private var centerX: Double { padLeft + max(80.0, width - padLeft - padRight) / 2 }
    private var centerY: Double { padTop + max(80.0, height - padTop - padBottom) / 2 }

    private func applyCamera() {
        // Keep the board covering the free band when zoomed (input.js constrain).
        let uw = max(80.0, width - padLeft - padRight), uh = max(80.0, height - padTop - padBottom)
        let w = bw * fitScale * zoom, h = bh * fitScale * zoom
        let mx = max(0.0, (w - uw) / 2), my = max(0.0, (h - uh) / 2)
        camX = clamp(camX, -mx, mx)
        camY = clamp(camY, -my, my)
        scale = fitScale * zoom
        ox = centerX + camX - cx * scale
        oy = centerY + camY - cy * scale
    }

    /// The board's panel rectangle in screen points: (x, y, w, h).
    public func panel() -> (x: Double, y: Double, w: Double, h: Double) {
        let w = bw * scale, h = bh * scale
        return (centerX + camX - w / 2 - 8, centerY + camY - h / 2 - 8, w + 16, h + 16)
    }

    public func zoomAt(_ factor: Double, _ px: Double, _ py: Double) {
        if !zoomable { return }
        tween = nil
        let next = clamp(zoom * factor, 1.0, 8.0)
        let ratio = next / zoom
        camX = px - centerX - (px - centerX - camX) * ratio
        camY = py - centerY - (py - centerY - camY) * ratio
        zoom = next
        applyCamera()
    }

    /// The camera: zoom (1 at fit) and the pan offset in screen points.
    public var camera: Camera { Camera(zoom: zoom, x: camX, y: camY) }

    /// Set the camera, constrained so the board keeps covering the free band.
    public func setCamera(_ c: Camera) {
        tween = nil
        zoom = zoomable ? clamp(c.zoom, 1, 8) : 1
        camX = c.x
        camY = c.y
        applyCamera()
    }

    /// The screen point the camera zooms around (the free band's center).
    public var viewCenter: Vec { Vec(centerX, centerY) }

    /// Whether the zoomed board overflows the free band, horizontally and vertically.
    public var canPan: (x: Bool, y: Bool) {
        let uw = max(80.0, width - padLeft - padRight), uh = max(80.0, height - padTop - padBottom)
        return (bw * fitScale * zoom - uw > 0.02, bh * fitScale * zoom - uh > 0.02)
    }

    public func panBy(_ dx: Double, _ dy: Double) {
        if zoom <= 1 { return }
        tween = nil
        camX += dx
        camY += dy
        applyCamera()
    }

    // Fit eases the camera back over .22 s (ease-out cubic), as on the web.
    private var tween: (z: Double, x: Double, y: Double, t: Double)?
    public var cameraMoving: Bool { tween != nil }

    /// Ease back to the fitted view; `instant` for reduced motion.
    public func fit(instant: Bool = false) {
        if instant {
            zoom = 1; camX = 0; camY = 0
            tween = nil
            applyCamera()
        } else {
            tween = (zoom, camX, camY, 0)
        }
    }

    private func stepCamera(_ dt: Double) {
        guard let t = tween else { return }
        let now = min(1.0, t.t + dt / 0.22), ease = 1 - pow(1 - now, 3)
        zoom = t.z + (1 - t.z) * ease
        camX = t.x * (1 - ease)
        camY = t.y * (1 - ease)
        tween = now < 1 ? (t.z, t.x, t.y, now) : nil
        applyCamera()
    }

    /// Bring a rope's head into view when zoomed in: near an edge or under the
    /// controls, the camera centers it.
    private func focus(_ i: Int) {
        guard let path = paths[i] else { return }
        let p = screen(path[path.count - 1]), pad = min(48.0, min(width / 4, height / 4))
        if p.x < max(pad, padLeft) || p.x > width - max(pad, padRight) || p.y < max(pad, padTop)
            || p.y > height - max(pad, padBottom) {
            tween = nil
            camX += centerX - p.x
            camY += centerY - p.y
            applyCamera()
        }
    }

    // MARK: - Play

    public func allMotions() -> [Motion] {
        var out: [Motion] = []
        for id in moveOrder {
            var x = moves[id]
            while let m = x {
                out.append(m)
                x = m.queued
            }
        }
        return out
    }

    private func prepareTraffic(_ m: Motion) {
        m.traffic = []
        for before in allMotions() where before.i != m.i {
            for index in m.path.count..<max(m.path.count, m.route.count) {
                if let crossing = before.visits[cellKey(m.route[index])] {
                    m.traffic.append((before, Double(crossing + 1), Double(max(0, index - m.path.count))))
                }
            }
        }
    }

    private func motionLimit(_ m: Motion, _ positions: [Int: Double]) -> Double {
        var limit = m.distance
        m.traffic = m.traffic.filter { gate in
            let (before, clear, stop) = gate
            guard let tail = positions[before.serial], tail < clear else { return false }
            limit = min(limit, stop)
            return true
        }
        return limit
    }

    private func positions() -> [Int: Double] {
        var out: [Int: Double] = [:]
        for m in allMotions() { out[m.serial] = m.progress }
        return out
    }

    /// The turn a mirror at route[index] gives the rope: (incoming, outgoing).
    private func mirrorTurn(_ route: [Pt], _ index: Int) -> ((Int, Int), (Int, Int))? {
        if index < 1 || index >= route.count { return nil }
        let p = route[index], before = route[index - 1]
        if !geo.inside(p) || geo.mirror[geo.cell(p)] < 0 { return nil }
        let incoming = (p.q - before.q, p.r - before.r), outgoing = geo.direction([before, p])
        return incoming == outgoing ? nil : (incoming, outgoing)
    }

    private func mirrorCrossings(_ route: [Pt], _ length: Int) -> [Int] {
        // A head already resting on a mirror has reflected on its previous move.
        (length..<max(length, route.count)).compactMap { mirrorTurn(route, $0) != nil ? $0 - length + 1 : nil }
    }

    /// Whether rope i accepts a tap now (not mid-flight, except a bouncing rope
    /// with nothing queued, which can queue its next move).
    public func tappable(_ i: Int) -> Bool {
        guard let m = moves[i] else { return true }
        return m.event == eventBounce && m.queued == nil
    }

    /// Tap rope i (a player tap unless `automatic`).
    public func tap(_ i: Int, automatic: Bool = false, solveFast: Bool = false) {
        if i < 0 || i >= paths.count || ended { return }
        guard let path = paths[i] else { return }
        var previous = moves[i]
        if solveFast {
            while let p = previous, let q = p.queued { previous = q }
        }
        if !solveFast, let p = previous, p.event != eventBounce || p.queued != nil { return }
        if auto && !automatic { return }
        if !automatic {
            taps += 1
            hint = -1
        }
        guard let mv = geo.tap(paths, i) else {
            bump = i
            bumpTime = 0.25
            if !automatic { sfx(.blocked, 0) }
            return
        }
        if !automatic { history.append(Snapshot(paths: paths, plan: plan, lost: lost)) }
        if bump == i { bump = -1 }
        var route = mv.route
        var distance = Double(mv.distance)
        let reflections = mirrorCrossings(route, path.count)
        var spring: Pt?
        if mv.event == eventExit {
            let a = route[route.count - 1], b = route[route.count - 2]
            let dq = a.q - b.q, dr = a.r - b.r
            let extra = Int((max(width, height) * 2.0 / scale).rounded(.up)) + 4
            for n in 1...extra { route.append(Pt(a.q + dq * n, a.r + dr * n)) }
            distance += Double(extra)
        } else if mv.event == eventBounce {
            spring = route[route.count - 1]
        }
        var visits: [Int: Int] = [:]
        for (k, p) in route.enumerated() { visits[cellKey(p)] = k }
        serial += 1
        if mv.event == eventExit { clearNo += 1 }
        let m = Motion(i: i, path: path, route: route, event: mv.event, finalPath: mv.paths[i], distance: distance,
                       spring: spring, automatic: automatic, visits: visits,
                       popNote: mv.event == eventExit ? clearNo : 0, reflections: reflections, serial: serial)
        if spring != nil {
            let settled = route[(route.count - path.count)...].map(screen)
            m.hold = 1
            m.bounceDuration = 1
            m.bounceLength = Trace(Array(settled), width: scale * 0.4, tiles: tiles).length / scale
        }
        prepareTraffic(m)
        m.waiting = m.distance > 0 && motionLimit(m, positions()) == 0
        if let previous {
            previous.queued = m
        } else {
            setMove(i, m)
        }
        commit(m, mv.paths)
        if !automatic && !solveFast {
            activations[i] = 0.18
            sfx(.activate, 0)
        }
    }

    private func commit(_ m: Motion, _ next: [Path?]) {
        let wasLost = lost
        let previousPlan = plan
        paths = next
        if !m.automatic {
            plan = !previousPlan.isEmpty && previousPlan[0] == m.i ? Array(previousPlan.dropFirst()) : []
            lost = false
            auto = board.allFree(geo, paths)
        }
        if ropesLeft > 0 {
            let any = paths.indices.contains { paths[$0] != nil && geo.tap(paths, $0) != nil }
            if !any { lost = true }
        }
        if !m.automatic && !auto && !lost && plan.isEmpty {
            seekPlan(previousPlan.filter { paths[$0] != nil }, 900)
        }
        refreshFrozen()
        featuresDirty = true
        if lost && !wasLost {
            sfx(.bump, 0)
            say("Knotted. Undo or restart.")
        }
    }

    /// game-engine.js guide(): try the preferred order first, then a bounded
    /// search. Fast enough natively to run synchronously on a tap.
    private func seekPlan(_ prefer: [Int], _ budget: Int) {
        var current = paths
        var out: [Int] = []
        for i in prefer where current[i] != nil {
            guard let mv = geo.tap(current, i) else { break }
            out.append(i)
            current = mv.paths
        }
        if current.allSatisfy({ $0 == nil }) {
            plan = out
            return
        }
        let s = board.solve(geo, paths, budget, prefer)
        if s.solved == true { plan = s.moves }
    }

    private func refreshFrozen() {
        frozen = (!auto && plan.isEmpty) ? board.frozen(geo, paths) : []
    }

    public var canUndo: Bool { undos > 0 && !history.isEmpty && !auto && !ended }

    public func undo() {
        guard canUndo else { return }
        let s = history.removeLast()
        paths = s.paths
        plan = s.plan
        lost = s.lost
        moves = [:]
        moveOrder = []
        activations = [:]
        springRotations = [:]
        resetFeatures()
        bump = -1
        undos -= 1
        taps += 1
        hint = -1
        refreshFrozen()
        if plan.isEmpty && !lost { seekPlan([], 900) }
        sfx(.undo, 0)
        say("Undo · +1 tap")
    }

    public var canHint: Bool { !auto && !ended && !lost }

    public func showHint() {
        guard canHint else { return }
        if plan.isEmpty {
            seekPlan([], 900)
            if plan.isEmpty {
                say("No route found.")
                return
            }
        }
        if moves[plan[0]] != nil { return }
        if hint == plan[0] && hintTime > 0 {
            hintTime = 3
            focus(hint)
            return
        }
        hint = plan[0]
        hintTime = 3
        focus(hint)
        taps += 2
        sfx(.hint, 0)
        say("Hint · +2 taps")
    }

    public var canAutoSolve: Bool { !ended && !usedAuto && ropesLeft > 0 }

    public func autoSolve() {
        guard canAutoSolve else { return }
        var p = board.allFree(geo, paths) ? paths.indices.filter { paths[$0] != nil } : plan
        if p.isEmpty || !board.replay(geo, p, paths).solved {
            seekPlan([], 5000)
            p = plan
            if p.isEmpty {
                say("No route found.")
                return
            }
        }
        usedAuto = true
        hint = -1
        say("")
        for i in p where paths[i] != nil { tap(i, automatic: true, solveFast: true) }
        plan = []
        auto = true
        lost = false
    }

    private func finish() {
        ended = true
        stars = usedAuto ? 0 : (taps <= par ? 3 : (taps <= par + 2 ? 2 : 1))
        sfx(.win, stars)
        onFinish?(stars)
    }

    // MARK: - Animation

    private func pointAt(_ route: [Pt], _ t: Double) -> (Double, Double) {
        let i = min(route.count - 2, Int(t.rounded(.down)))
        let f = t - Double(i)
        let a = route[i], b = route[i + 1]
        return (Double(a.q) + Double(b.q - a.q) * f, Double(a.r) + Double(b.r - a.r) * f)
    }

    /// The rope's visible points in grid units (fractional while moving).
    public func visible(_ i: Int) -> [(Double, Double)] {
        if let m = moves[i] {
            let start = m.progress
            let end = start + Double(m.path.count - 1)
            var pts = [pointAt(m.route, start)]
            var k = Int(start.rounded(.down)) + 1
            while Double(k) < end {
                pts.append((Double(m.route[k].q), Double(m.route[k].r)))
                k += 1
            }
            pts.append(pointAt(m.route, end))
            return pts
        }
        guard let p = paths[i] else { return [] }
        return p.map { (Double($0.q), Double($0.r)) }
    }

    private func exitCleared(_ i: Int) -> Bool {
        let margin = scale * 0.52
        for (q, r) in visible(i) {
            let s = screenAt(q, r)
            if s.x > -margin && s.x < width + margin && s.y > -margin && s.y < height + margin { return false }
        }
        return true
    }

    /// True while anything is animating, so the view knows to keep drawing.
    public var animating: Bool {
        !moves.isEmpty || cameraMoving || fading || noticeTime > 0 || hintTime > 0 || bump >= 0
            || !activations.isEmpty || (ropesLeft == 0 && !ended) || auto && !ended
    }

    /// Advance the animation by dt seconds.
    public func update(_ dt: Double) {
        clock += dt
        stepCamera(dt)
        if noticeTime > 0 {
            noticeTime -= dt
            if noticeTime <= 0 { notice = "" }
        }
        if hintTime > 0 {
            hintTime -= dt
            if hintTime <= 0 { hint = -1 }
        }
        if bump >= 0 {
            bumpTime -= dt
            if bumpTime <= 0 { bump = -1 }
        }
        for (id, r) in activations {
            if r <= dt { activations[id] = nil } else { activations[id] = r - dt }
        }
        let motionDt = dt * speedFactor
        // Use the earlier frame's tail positions, so a follower cannot cut through
        // a crossing that its predecessor is still clearing during this frame.
        let pos = positions()
        for id in moveOrder {
            guard let m = moves[id] else { continue }
            // Half-speed departures keep the shared-path clearance readable.
            let travel = motionDt * (m.event == eventExit ? 0.5 : 1.0)
            if !m.impacted { m.speed = min(38.0, m.speed + travel * 100.0) }
            let limit = motionLimit(m, pos)
            let proposed = m.progress + m.speed * travel
            m.progress = min(limit, proposed)
            m.waiting = limit < m.distance && proposed >= limit
            if !m.swished && m.progress > 0 {
                m.swished = true
                sfx(.slide, 0)
            }
            if m.waiting { m.speed = 0 }
            if let s = m.spring, m.progress >= m.distance - 1, m.rotation == nil {
                m.rotation = springRotations[geo.cell(s)] ?? 0
            }
            while m.nextReflection < m.reflections.count && m.progress >= Double(m.reflections[m.nextReflection]) {
                sfx(.reflect, m.nextReflection)
                m.nextReflection += 1
            }
            if m.progress < m.distance - 0.001 && !(m.event == eventExit && exitCleared(id)) { continue }
            var remaining = motionDt
            if m.event == eventBounce && !m.impacted {
                m.progress = m.distance
                let from = ropeDrawing(id)!
                let track = Trace(from.points, width: scale * 0.4, tiles: tiles)
                // Carry the incoming velocity through the reflection. An already
                // adjacent rope starts its return at the normal cruising speed.
                let speed = m.distance > 0 ? m.speed : 38.0
                m.speed = speed
                m.hold = track.length / scale / speed
                m.bounceDuration = m.hold
                remaining = m.distance > 0 ? max(0, (proposed - m.distance) / speed) : motionDt
                if m.rotation == nil { m.rotation = springRotations[geo.cell(m.spring!)] ?? 0 }
                m.impacted = true
                sfx(.spring, 0)
            }
            m.hold -= remaining
            if m.hold > 0 { continue }
            if let s = m.spring { springRotations[geo.cell(s)] = (m.rotation ?? 0) + .pi }
            if let q = m.queued { moves[id] = q } else { setMove(id, nil) }
            if m.event == eventExit {
                sfx(.pop, m.popNote)
            } else if m.event != eventBounce && (m.reflections.isEmpty || Double(m.reflections.last!) != m.distance) {
                sfx(.thud, 0)
            }
        }
        updateFeatures(motionDt)
        if !ended && ropesLeft == 0 && moves.isEmpty {
            // After auto-solve the empty grid fades for a second (at normal speed);
            // either way, the result waits for cleared features to fade.
            if usedAuto { outro = min(1.0, outro + motionDt) }
            if !fading && (!usedAuto || outro >= 1.0) { finish() }
        } else if auto && !ended {
            for i in paths.indices where paths[i] != nil && moves[i] == nil {
                tap(i, automatic: true)
                break
            }
        }
    }

    // MARK: - Drawing

    /// The rope as drawn: screen points and its arrowhead direction. A head on a
    /// mirror turns with the bend and leads out of it, so the arrow's neck
    /// follows the reflected cord; `settled` gives a moving rope's final pose.
    public func ropeDrawing(_ i: Int, settled: Bool = false) -> RopeDrawing? {
        let m = moves[i]
        let moving = settled ? nil : m
        let cells: Path? = settled ? (m?.finalPath ?? paths[i]) : (m == nil ? paths[i] : nil)
        if moving == nil && (cells == nil || cells!.count < 2) { return nil }
        var points = moving != nil ? visible(i).map { screenAt($0.0, $0.1) } : cells!.map(screen)
        let tip = points[points.count - 1]
        let route = moving?.route ?? cells!
        let end = moving.map { $0.progress + Double($0.path.count - 1) } ?? Double(cells!.count - 1)
        let previous: Vec
        if moving != nil {
            let (q, r) = pointAt(route, end - 0.001)
            previous = screenAt(q, r)
        } else {
            let (dq, dr) = geo.direction(cells!)
            let last = cells![cells!.count - 1]
            previous = screenAt(Double(last.q - dq), Double(last.r - dr))
        }
        var length = hypot(tip.x - previous.x, tip.y - previous.y)
        if length == 0 { length = 1 }
        var head = Vec((tip.x - previous.x) / length, (tip.y - previous.y) / length)
        let index = Int(end.rounded(.toNearestOrAwayFromZero))
        let proximity = abs(end - Double(index))
        if let turn = mirrorTurn(route, index), proximity < 0.5 {
            let ((iq, ir), (oq, or)) = turn
            let at = route[index], center = screen(at)
            let a = screenAt(Double(at.q + iq), Double(at.r + ir))
            let b = screenAt(Double(at.q + oq), Double(at.r + or))
            let ax = a.x - center.x, ay = a.y - center.y, bx = b.x - center.x, by = b.y - center.y
            let t = clamp((end - Double(index) + 0.35) / 0.35, 0, 1), ease = t * t * (3 - 2 * t)
            let angle = atan2(ay, ax) + atan2(ax * by - ay * bx, ax * bx + ay * by) * ease
            head = Vec(cos(angle), sin(angle))
            // Lead the arrow out of the bend so its neck follows the reflected cord.
            // The lead fades on either side, keeping stopped and moving poses continuous.
            let next = Pt(at.q + oq, at.r + or)
            var clearance = 0.26
            for j in paths.indices {
                guard j != i, let p = paths[j], p[p.count - 1] == next else { continue }
                let (nq, nr) = geo.direction(p)
                let from = screen(next), toward = screenAt(Double(next.q + nq), Double(next.r + nr))
                let nx = toward.x - from.x, ny = toward.y - from.y
                // Leave room for the arrowhead of a facing neighbor, not just its cord.
                if (nx * bx + ny * by) / (hypot(nx, ny) * hypot(bx, by)) < 0.51 { clearance = 0.03 }
                break
            }
            let lead = scale * clearance * (1 - proximity / 0.5)
            points.append(Vec(tip.x + head.x * lead, tip.y + head.y * lead))
        }
        return RopeDrawing(points: points, head: head)
    }

    /// How far a bounce has folded back over itself (0...1), or nil.
    public func springTurn(_ m: Motion?) -> Double? {
        guard let m, m.impacted, m.bounceDuration != 0 else { return nil }
        return clamp(1 - m.hold / m.bounceDuration, 0, 1)
    }

    /// The spin a bounce gives its spinner: half a turn from the dot before the
    /// spring until the rope has folded back.
    func springSpin(_ m: Motion?) -> Double {
        guard let m else { return 0 }
        let approach = clamp(m.progress - (m.distance - 1), 0, 1)
        let returned = (springTurn(m) ?? 0) * m.bounceLength
        return .pi * (approach + returned) / (1 + m.bounceLength)
    }

    /// A reflecting rope: its drawn line folds back on itself at the spring, the
    /// returning strand on top, while the arrowhead turns around.
    private func springDrawing(_ i: Int, _ turn: Double) -> RopeDrawing? {
        let from = ropeDrawing(i), to = ropeDrawing(i, settled: true)
        guard let from, let to else { return from ?? to }
        if turn <= 0 { return from }
        if turn >= 1 { return to }
        let m = moves[i]!, s = scale
        let key = "\(ox),\(oy),\(s),\(rotated),\(tiles)"
        if m.springTraceKey != key {
            m.springTraceKey = key
            m.springTrace = Trace(from.points, width: s * 0.4, tiles: tiles)
        }
        let track = m.springTrace!, length = track.length, progress = length * turn
        // A 180-degree turn folds the route directly back onto itself. Include the
        // reflection point exactly; the returning head is painted after the body.
        func at(_ d: Double) -> Vec { track.at(d <= length ? d : 2 * length - d) }
        let count = max(2, Int((length / (s * 0.12)).rounded(.up)))
        var samples = [progress, progress + length]
        for n in 1..<count { samples.append(progress + length * Double(n) / Double(count)) }
        if progress > 0 && progress < length { samples.append(length) }
        for anchor in track.breaks ?? [] {
            for d in [anchor, 2 * length - anchor] where d > progress && d < progress + length { samples.append(d) }
        }
        samples.sort()
        let points = samples.map(at)
        let tip = points[points.count - 1]
        let back = track.at(length - progress + 0.01)
        var angle = atan2(tip.y - back.y, tip.x - back.x)
        if turn < 0.08 {
            let e = turn / 0.08
            angle = atan2(from.head.y, from.head.x) + .pi * e * e * (3 - 2 * e)
        }
        return RopeDrawing(points: points, head: Vec(cos(angle), sin(angle)), foldIndex: samples.firstIndex(of: length) ?? -1)
    }

    /// The rope as it appears this frame, including a fold at a spring.
    public func drawing(_ i: Int) -> RopeDrawing? {
        if let turn = springTurn(moves[i]) { return springDrawing(i, turn) }
        return ropeDrawing(i)
    }

    /// A spinner's angle: its resting turn plus the spin of a rope bouncing on it.
    public func springRotation(_ p: Pt) -> Double {
        let active = moveOrder.lazy.compactMap { self.moves[$0] }.first { $0.spring == p }
        return (active?.rotation ?? springRotations[geo.cell(p)] ?? 0) + springSpin(active)
    }

    // MARK: - Input

    private static func segDistance(_ px: Double, _ py: Double, _ ax: Double, _ ay: Double, _ bx: Double,
                                    _ by: Double) -> Double {
        let dx = bx - ax, dy = by - ay
        let len = dx * dx + dy * dy
        let t = len == 0 ? 0.0 : clamp(((px - ax) * dx + (py - ay) * dy) / len, 0, 1)
        return hypot(px - ax - dx * t, py - ay - dy * t)
    }

    /// The tappable rope nearest a screen point within `radius` (at least the
    /// web game's 0.43 cells), with its distance; nil if none.
    public func nearest(_ px: Double, _ py: Double, radius: Double = 14) -> (rope: Int, distance: Double)? {
        if auto { return nil }
        var best = -1
        var distance = max(scale * 0.43, radius)
        for i in paths.indices where paths[i] != nil && tappable(i) {
            guard let d = drawing(i) else { continue }
            let tip = d.points[d.points.count - 1]
            let pts = d.points + [Vec(tip.x + d.head.x * scale * 0.35, tip.y + d.head.y * scale * 0.35)]
            for j in 1..<pts.count {
                let v = Self.segDistance(px, py, pts[j - 1].x, pts[j - 1].y, pts[j].x, pts[j].y)
                if v < distance {
                    distance = v
                    best = i
                }
            }
        }
        return best >= 0 ? (best, distance) : nil
    }

    /// The rope under a screen point, or -1.
    public func pick(_ px: Double, _ py: Double) -> Int { nearest(px, py)?.rope ?? -1 }

    /// A player tap at a screen point. Returns the rope tapped, or -1.
    @discardableResult
    public func pointer(_ px: Double, _ py: Double) -> Int {
        let i = pick(px, py)
        if i >= 0 { tap(i) }
        return i
    }
}
