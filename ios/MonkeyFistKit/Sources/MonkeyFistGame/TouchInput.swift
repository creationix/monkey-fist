// input.js: independent contacts, so a resting hand never owns the next
// finger's tap. Each touch is tracked on its own and latches the nearest rope
// at touch-down (with a 22 pt minimum radius); a tap survives 42 pt of drift,
// or more while the release stays on that rope. Two fresh, moving contacts
// pinch; a held edge contact never pans or pinches; long-held contacts never
// release ropes. Timing and movement decide, never the reported contact size.
// The app feeds it UITouch events; this file has no UIKit so it is unit-tested.
import Foundation

public struct Camera: Equatable, Sendable {
    public var zoom, x, y: Double
    public init(zoom: Double, x: Double, y: Double) { self.zoom = zoom; self.x = x; self.y = y }
}

/// The view the recognizer works in, read at each event.
public struct InputView {
    public var width, height: Double
    public var zoomable: Bool
    public var panX, panY: Bool
    public var center: Vec
    public init(width: Double, height: Double, zoomable: Bool, panX: Bool, panY: Bool, center: Vec) {
        self.width = width; self.height = height; self.zoomable = zoomable
        self.panX = panX; self.panY = panY; self.center = center
    }
}

public final class TouchInput {
    public enum Kind: Sendable { case touch, pen, mouse }
    enum Mode { case tap, pan, pinch, spent }

    struct Contact {
        let kind: Kind
        let start: Vec
        var at: Vec
        let time: Double
        var moved = 0.0
        let edge: Bool
        var mode = Mode.tap
        let target: Int
    }

    public var view: () -> InputView
    public var camera: () -> Camera
    public var change: (Camera) -> Void
    /// The rope near a point within a minimum radius, or -1.
    public var pick: (Vec, Double) -> Int
    public var tap: (Int) -> Void
    public var now: () -> Double

    private(set) var contacts: [Int: Contact] = [:]
    private var pinch: (ids: [Int], distance: Double, mid: Vec, camera: Camera)?
    private var pan: (id: Int, start: Vec, camera: Camera)?

    public init(view: @escaping () -> InputView, camera: @escaping () -> Camera, change: @escaping (Camera) -> Void,
                pick: @escaping (Vec, Double) -> Int, tap: @escaping (Int) -> Void,
                now: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }) {
        self.view = view; self.camera = camera; self.change = change; self.pick = pick; self.tap = tap; self.now = now
    }

    public var active: Int { contacts.count }

    private static func distance(_ a: Vec, _ b: Vec) -> Double { hypot(a.x - b.x, a.y - b.y) }
    private static func midpoint(_ a: Vec, _ b: Vec) -> Vec { Vec((a.x + b.x) / 2, (a.y + b.y) / 2) }

    public func down(_ id: Int, _ p: Vec, kind: Kind = .touch) {
        let v = view(), touch = kind == .touch
        let edge = touch && (p.x < 18 || p.x > v.width - 18 || p.y < 18 || p.y > v.height - 18)
        contacts[id] = Contact(kind: kind, start: p, at: p, time: now(), edge: edge, target: pick(p, touch ? 22 : 0))
    }

    private func eligible(_ c: Contact) -> Bool {
        c.kind == .touch && !c.edge && (c.mode == .tap || c.mode == .pan) && now() - c.time < 1
    }

    public func move(_ id: Int, _ p: Vec) {
        guard var c = contacts[id] else { return }
        c.at = p
        c.moved = max(c.moved, Self.distance(c.at, c.start))
        contacts[id] = c
        if c.mode == .spent { return }
        let v = view()
        if let pinch {
            guard pinch.ids.contains(id), let a = contacts[pinch.ids[0]]?.at, let b = contacts[pinch.ids[1]]?.at else { return }
            let mid = Self.midpoint(a, b)
            let zoom = max(1, min(8, pinch.camera.zoom * Self.distance(a, b) / pinch.distance))
            let ratio = zoom / pinch.camera.zoom
            let o = v.center
            change(Camera(zoom: zoom, x: mid.x - o.x - (pinch.mid.x - o.x - pinch.camera.x) * ratio,
                          y: mid.y - o.y - (pinch.mid.y - o.y - pinch.camera.y) * ratio))
            return
        }
        if v.zoomable && eligible(c) && c.moved >= 12 {
            let other = contacts.first { key, q in
                key != id && eligible(q) && q.moved >= 12 && abs(c.time - q.time) <= 0.35
                    && Self.distance(c.start, q.start) >= 48
            }
            if let (oid, o) = other {
                let d = Self.distance(c.at, o.at), old = Self.distance(c.start, o.start)
                let mid = Self.midpoint(c.at, o.at), initial = Self.midpoint(c.start, o.start)
                if abs(d - old) >= 16 || Self.distance(mid, initial) >= 24 {
                    pinch = ([id, oid], max(1, d), mid, camera())
                    pan = nil
                    contacts[id]?.mode = .pinch
                    contacts[oid]?.mode = .pinch
                    return
                }
            }
        }
        // At Fit there is no pan gesture to steal a shaky tap. An edge grip is
        // never promoted into camera movement, even on a zoomed board.
        if (!v.panX && !v.panY) || c.edge || (now() - c.time > 1 && c.mode != .pan) { return }
        let threshold: Double = c.kind == .touch ? (c.target >= 0 ? 54 : 30) : 8
        if pan == nil && c.moved > threshold {
            pan = (id, c.at, camera())
            contacts[id]?.mode = .pan
            return
        }
        if let pan, pan.id == id {
            change(Camera(zoom: pan.camera.zoom, x: pan.camera.x + c.at.x - pan.start.x,
                          y: pan.camera.y + c.at.y - pan.start.y))
        }
    }

    /// The system canceled this contact (or it was lost): forget it.
    public func cancel(_ id: Int) {
        if let p = pinch, p.ids.contains(id) {
            for peer in p.ids where contacts[peer] != nil { contacts[peer]?.mode = .spent }
            pinch = nil
        }
        if pan?.id == id { pan = nil }
        contacts[id] = nil
    }

    public func up(_ id: Int, _ p: Vec) {
        guard var c = contacts[id] else { return }
        c.moved = max(c.moved, Self.distance(p, c.start))
        let duration = now() - c.time
        let slop: Double = c.kind == .touch ? 42 : (c.kind == .pen ? 18 : 7)
        let sameRope = c.target >= 0 && c.moved <= slop * 2 && pick(p, 0) == c.target
        // Contact dimensions vary and can be large for a normal finger. Reject
        // resting contacts by timing and gesture state, never width or height.
        let accept = c.mode == .tap && duration < 2 && !(c.edge && duration > 0.5) && (c.moved <= slop || sameRope)
        cancel(id)
        if accept {
            let target = c.target >= 0 ? c.target : pick(p, c.kind == .touch ? 22 : 0)
            if target >= 0 { tap(target) }
        }
    }

    /// Forget every contact: backgrounding, resizing, menus, a new level.
    public func reset() {
        contacts = [:]
        pinch = nil
        pan = nil
    }
}
