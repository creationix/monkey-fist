// rope-art.js in Core Graphics: a continuous braid that follows rounded bends
// (true circular fillets), matching arrowheads, and reduced detail at small
// sizes. Geometry is computed in rope units (one rope width = 1) and cached for
// ropes at rest. Ported from flutter/lib/ui/rope_art.dart.
import CoreGraphics
import MonkeyFistGame
import UIKit

/// An sRGB color with components 0...1.
struct RGBA: Hashable {
    var r, g, b, a: Double
    init(_ hex: UInt32, alpha: Double = 1) {
        r = Double((hex >> 16) & 255) / 255
        g = Double((hex >> 8) & 255) / 255
        b = Double(hex & 255) / 255
        a = alpha
    }
    init(r: Double, g: Double, b: Double, a: Double = 1) { self.r = r; self.g = g; self.b = b; self.a = a }
    /// ARGB like Flutter's Color(0xAARRGGBB).
    init(argb: UInt32) { self.init(argb & 0xFFFFFF, alpha: Double(argb >> 24) / 255) }
    var cg: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
    var ui: UIColor { UIColor(red: r, green: g, blue: b, alpha: a) }
    func alpha(_ a: Double) -> RGBA { RGBA(r: r, g: g, b: b, a: a) }

    /// shade(): darken (amount < 0) or lighten toward white (amount > 0), as rope-art.js.
    func shade(_ amount: Double) -> RGBA {
        func ch(_ x: Double) -> Double {
            let v = amount < 0 ? x * 255 * (1 + amount) : x * 255 + (255 - x * 255) * amount
            return min(255, max(0, v.rounded())) / 255
        }
        return RGBA(r: ch(r), g: ch(g), b: ch(b))
    }
}

extension CGPoint {
    init(_ v: Vec) { self.init(x: v.x, y: v.y) }
}

private func polygon(_ path: CGMutablePath, _ pts: [Vec]) {
    path.move(to: CGPoint(pts[0]))
    for p in pts.dropFirst() { path.addLine(to: CGPoint(p)) }
    path.closeSubpath()
}

/// The braid stitches: three paths (base, highlight tracer, shadow tracer).
private func weave(_ at: (Double, Double) -> Vec, _ length: Double, _ detail: Int, offset: Double = 0,
                   head: Bool = false) -> [CGPath] {
    let paths = [CGMutablePath(), CGMutablePath(), CGMutablePath()]
    if detail == 0 { return paths }
    let rows = detail == 2 ? 4 : 2
    let pitch = detail == 2 ? 0.5 : 0.85
    let lane = 1 / Double(rows)
    let from = head ? -0.4 : 0.0, to = head ? 1.15 : length
    let c0 = Int(((from + offset) / pitch).rounded(.down)) - 1
    let c1 = Int(((to + offset) / pitch).rounded(.up)) + 1
    for col in c0...c1 {
        for row in (head ? -rows / 2 : 0)..<(head ? Int(Double(rows) * 1.5) : rows) {
            let n = (Double(row) - Double(rows - 1) / 2) * lane
            let odd = row % 2 != 0
            let sign = odd ? -1.0 : 1.0
            let s = Double(col) * pitch - offset + (odd ? pitch / 2 : 0), half = pitch * 0.38
            let skew = pitch * 0.18 * sign
            let tracer = ((col + row * 2) % 10 + 10) % 10
            let group = detail == 2 && tracer < 2 ? tracer + 1 : 0
            let lo = max(from, s - half), hi = min(to, s + half)
            if lo >= hi { continue }
            polygon(paths[group], [at(lo - skew, n - lane * 0.43), at(hi - skew, n - lane * 0.43),
                                   at(hi + skew, n + lane * 0.43), at(lo + skew, n + lane * 0.43)])
        }
    }
    return paths
}

private final class Geometry {
    let line: CGPath
    let braid: [CGPath]
    let head: [CGPath]
    init(line: CGPath, braid: [CGPath], head: [CGPath]) { self.line = line; self.braid = braid; self.head = head }
}

/// Builds and caches rope geometry. One per board view (main thread only).
@MainActor final class RopeArt {
    private var cache: [String: Geometry] = [:]
    private var order: [String] = []

    private func geometry(_ points: [Vec], _ width: Double, _ detail: Int, _ moving: Bool) -> Geometry {
        let o = points[0]
        let normalized = points.map { Vec(($0.x - o.x) / width, ($0.y - o.y) / width) }
        var key: String?
        if !moving {
            var k = "\(detail)/"
            for p in normalized { k += String(format: "%.3f,%.3f;", p.x, p.y) }
            if let hit = cache[k] { return hit }
            key = k
        }
        let trace = Trace(normalized, width: 1)
        let line = CGMutablePath()
        line.move(to: CGPoint(x: 0, y: 0))
        // Sample the filleted curve finely enough for smooth arcs.
        let steps = max(2, Int((trace.length * 6).rounded(.up)))
        for k in 1...steps { line.addLine(to: CGPoint(trace.at(trace.length * Double(k) / Double(steps)))) }
        let g = Geometry(line: line, braid: weave({ trace.at($0, $1) }, trace.length, detail),
                         head: weave({ Vec($0, $1) }, 0, detail, offset: trace.length, head: true))
        if let key {
            cache[key] = g
            order.append(key)
            if order.count > 400 { cache[order.removeFirst()] = nil }
        }
        return g
    }

    private func ink(_ ctx: CGContext, _ paths: [CGPath], _ color: RGBA) {
        let fills = [color.shade(0.12), color.shade(0.38), color.shade(-0.35)]
        for i in 0..<3 {
            ctx.addPath(paths[i])
            ctx.setFillColor(fills[i].cg)
            ctx.fillPath()
        }
    }

    private static let triangle: CGPath = {
        let p = CGMutablePath()
        polygon(p, [Vec(-0.3, -0.77), Vec(1.1, 0), Vec(-0.3, 0.77)])
        return p
    }()

    private static let volume = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: [RGBA(argb: 0x2500_0000).cg, RGBA(argb: 0x22FF_FFFF).cg, RGBA(argb: 0x3000_0000).cg] as CFArray,
        locations: [0, 0.45, 1])!

    /// A braided rope through `points` (screen points), `width` wide, with an
    /// arrowhead along `head` (a unit vector) at the last point.
    func drawRope(_ ctx: CGContext, _ points: [Vec], _ width: Double, _ color: RGBA, _ head: Vec?,
                  moving: Bool = false) {
        if points.count < 2 { return }
        let detail = width < 7 ? 0 : (width < 14 ? 1 : 2)
        let g = geometry(points, width, detail, moving)
        let origin = points[0]
        ctx.saveGState()
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.scaleBy(x: width, y: width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for (c, w) in [(color.shade(-0.55), 1.15), (color.shade(-0.12), 1.0)] {
            ctx.addPath(g.line)
            ctx.setStrokeColor(c.cg)
            ctx.setLineWidth(w)
            ctx.strokePath()
        }
        ink(ctx, g.braid, color)
        ctx.addPath(g.line)
        ctx.setStrokeColor(RGBA(argb: 0x20FF_FFFF).cg)
        ctx.setLineWidth(0.28)
        ctx.strokePath()
        ctx.restoreGState()
        guard let head else { return }
        let tip = points[points.count - 1]
        ctx.saveGState()
        ctx.translateBy(x: tip.x, y: tip.y)
        ctx.rotate(by: atan2(head.y, head.x))
        ctx.scaleBy(x: width, y: width)
        ctx.addPath(Self.triangle)
        ctx.setFillColor(color.shade(-0.12).cg)
        ctx.fillPath()
        ctx.saveGState()
        ctx.addPath(Self.triangle)
        ctx.clip()
        ink(ctx, g.head, color)
        ctx.drawLinearGradient(Self.volume, start: CGPoint(x: 0, y: -0.8), end: CGPoint(x: 0, y: 0.8), options: [])
        ctx.restoreGState()
        let wing = CGMutablePath()
        wing.move(to: CGPoint(x: -0.3, y: -0.49))
        wing.addLine(to: CGPoint(x: -0.3, y: -0.77))
        wing.addLine(to: CGPoint(x: 1.1, y: 0))
        wing.addLine(to: CGPoint(x: -0.3, y: 0.77))
        wing.addLine(to: CGPoint(x: -0.3, y: 0.49))
        ctx.addPath(wing)
        ctx.setStrokeColor(color.shade(-0.55).cg)
        ctx.setLineWidth(0.13)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// A plain stroke along the rope's centerline (glows, flashes, waiting halos).
    func strokeRope(_ ctx: CGContext, _ points: [Vec], _ width: Double, _ strokeWidth: Double, _ color: RGBA,
                    moving: Bool = false, blur: Double = 0) {
        if points.count < 2 { return }
        let g = geometry(points, width, 0, moving)
        ctx.saveGState()
        if blur > 0 { ctx.setShadow(offset: .zero, blur: blur, color: color.cg) }
        ctx.translateBy(x: points[0].x, y: points[0].y)
        ctx.scaleBy(x: width, y: width)
        ctx.addPath(g.line)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(color.cg)
        ctx.setLineWidth(strokeWidth / width)
        ctx.strokePath()
        ctx.restoreGState()
    }
}
