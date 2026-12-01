// rope-art.js curve(), polyline() and trace(): a rope's centerline with true
// circular fillets at bends (or straight corners for Tiles), parametrized by
// length. Shared by the game layer (to time and fold spring reflections) and the
// renderer (to draw exactly that line). Ported from flutter/lib/game/curve.dart.
import Foundation

/// A point in screen points (or grid units, where noted).
public struct Vec: Hashable, Sendable {
    public var x, y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

/// One piece of a centerline: a straight run, or an arc when `radius` > 0.
struct CurveSegment {
    // Straight: (ax, ay) + along * (dx, dy).
    var ax = 0.0, ay = 0.0, dx = 0.0, dy = 0.0
    // Arc: center (cx, cy), radius, start angle, and the turn's sign.
    var cx = 0.0, cy = 0.0, radius = 0.0, angle = 0.0, sign = 0.0
    var start: Double, end: Double
    var isArc: Bool { radius > 0 }
}

struct Curve {
    var segments: [CurveSegment]
    var length: Double
    var x0, y0: Double
    /// Lengths at the polyline's corners (Tiles only).
    var breaks: [Double]?

    /// The point `s` along the line, offset `normal` to its left.
    func at(_ s: Double, _ normal: Double = 0) -> Vec {
        if segments.isEmpty { return Vec(x0, y0) }
        var lo = 0, hi = segments.count - 1
        while lo < hi {
            let mid = (lo + hi) >> 1
            if segments[mid].end < s { lo = mid + 1 } else { hi = mid }
        }
        let p = segments[lo]
        let along = s - p.start
        if !p.isArc { return Vec(p.ax + along * p.dx - normal * p.dy, p.ay + along * p.dy + normal * p.dx) }
        let angle = p.angle + p.sign * along / p.radius
        let radius = p.radius - p.sign * normal
        return Vec(p.cx + radius * cos(angle), p.cy + radius * sin(angle))
    }

    private static func distinct(_ input: [Vec]) -> [Vec] {
        var out: [Vec] = []
        for p in input where out.isEmpty || dist(p, out[out.count - 1]) > 0.0001 { out.append(p) }
        return out
    }

    static func dist(_ a: Vec, _ b: Vec) -> Double { hypot(b.x - a.x, b.y - a.y) }

    /// curve(): bends become circular fillets of the same radius on both grids.
    /// Points are in rope widths.
    static func rounded(_ input: [Vec]) -> Curve {
        let points = distinct(input)
        var segments: [CurveSegment] = []
        var length = 0.0
        var end = points[0]
        func straight(_ b: Vec) {
            let n = dist(end, b)
            if n > 0.0001 {
                segments.append(CurveSegment(ax: end.x, ay: end.y, dx: (b.x - end.x) / n, dy: (b.y - end.y) / n,
                                             start: length, end: length + n))
                length += n
            }
            end = b
        }
        if points.count > 2 {
            for i in 1..<(points.count - 1) {
                let a = points[i - 1], b = points[i], c = points[i + 1]
                let before = dist(a, b), after = dist(b, c)
                let ux = (b.x - a.x) / before, uy = (b.y - a.y) / before
                let vx = (c.x - b.x) / after, vy = (c.y - b.y) / after
                let turn = atan2(ux * vy - uy * vx, ux * vx + uy * vy)
                if abs(turn) < 0.001 { continue }
                if abs(turn) > .pi - 0.001 {
                    straight(b)
                    continue
                }
                // Short endpoint segments constrain the radius without overshooting them.
                let tangent = tan(abs(turn) / 2)
                let cut = min(0.7 * tangent, min(before * 0.48, after * 0.48))
                let radius = cut / tangent, sign: Double = turn < 0 ? -1 : 1
                let entry = Vec(b.x - ux * cut, b.y - uy * cut), exit = Vec(b.x + vx * cut, b.y + vy * cut)
                straight(entry)
                let cx = entry.x - uy * sign * radius, cy = entry.y + ux * sign * radius
                let angle = atan2(entry.y - cy, entry.x - cx)
                let n = radius * abs(turn)
                segments.append(CurveSegment(cx: cx, cy: cy, radius: radius, angle: angle, sign: sign,
                                             start: length, end: length + n))
                length += n
                end = exit
            }
        }
        straight(points[points.count - 1])
        return Curve(segments: segments, length: length, x0: points[0].x, y0: points[0].y)
    }

    /// polyline(): straight runs between the points (the Tiles style).
    static func polyline(_ input: [Vec]) -> Curve {
        let points = distinct(input)
        var segments: [CurveSegment] = []
        var breaks = [0.0]
        var length = 0.0
        for i in 1..<max(1, points.count) {
            let a = points[i - 1], b = points[i], n = dist(a, b)
            segments.append(CurveSegment(ax: a.x, ay: a.y, dx: (b.x - a.x) / n, dy: (b.y - a.y) / n,
                                         start: length, end: length + n))
            length += n
            breaks.append(length)
        }
        return Curve(segments: segments, length: length, x0: points[0].x, y0: points[0].y, breaks: breaks)
    }
}

/// trace(): the drawn centerline of screen `points` for a rope `width` points
/// wide, sampled in screen points.
public struct Trace {
    let body: Curve
    let x, y, width: Double

    public init(_ points: [Vec], width: Double, tiles: Bool = false) {
        x = points[0].x
        y = points[0].y
        self.width = width
        let normalized = points.map { Vec(($0.x - points[0].x) / width, ($0.y - points[0].y) / width) }
        body = tiles ? Curve.polyline(normalized) : Curve.rounded(normalized)
    }

    public var length: Double { body.length * width }
    public var breaks: [Double]? { body.breaks?.map { $0 * width } }

    public func at(_ s: Double, _ normal: Double = 0) -> Vec {
        let p = body.at(s / width, normal / width)
        return Vec(x + p.x * width, y + p.y * width)
    }
}
