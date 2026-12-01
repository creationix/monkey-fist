// Draws a GameState with Core Graphics, following app.js: the board panel and
// grid, glass mirrors in cord-bound frames, copper spring spinners, braided
// ropes with arrowheads, hint glows, frozen ropes darkened.
// Ported from flutter/lib/ui/board_painter.dart (Rope style only).
import CoreGraphics
import MonkeyFistCore
import MonkeyFistGame
import UIKit

let ropePalette: [RGBA] = [
    RGBA(0x37D5AC), RGBA(0xF9BD4A), RGBA(0xA987F5), RGBA(0xF785AC), RGBA(0x58B7EF),
    RGBA(0xF7A251), RGBA(0xE8DCA1), RGBA(0xF46F73), RGBA(0x73D677),
]

private let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

private func gradient(_ colors: [RGBA], _ stops: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: srgb, colors: colors.map(\.cg) as CFArray, locations: stops)!
}

@MainActor final class BoardRenderer {
    let art = RopeArt()
    var highContrast = false

    private static let glass = gradient([RGBA(0x688C87), RGBA(0xA1B7A5), RGBA(0x517D7D)], [0, 0.45, 1])
    private static let hub = gradient([RGBA(0x6C5138), RGBA(0x2D3029)], [0, 1])
    private static let copper = gradient([RGBA(0xEFC78B), RGBA(0xCE9454), RGBA(0x94603C)], [0, 0.45, 1])

    private func color(_ g: GameState, _ i: Int) -> RGBA {
        let base = ropePalette[i % ropePalette.count]
        if !g.frozen.contains(i) || g.moves[i] != nil { return base }
        return RGBA(r: base.r * 0.45, g: base.g * 0.45, b: base.b * 0.45)
    }

    func draw(_ g: GameState, in ctx: CGContext) {
        let s = g.scale
        let p = g.panel()
        let rect = CGRect(x: p.x, y: p.y, width: p.w, height: p.h)
        let board = CGPath(roundedRect: rect, cornerWidth: min(22, s * 0.4), cornerHeight: min(22, s * 0.4),
                           transform: nil)
        ctx.saveGState()
        ctx.addPath(board)
        ctx.clip()
        let panel = highContrast ? [RGBA(argb: 0x04FF_FFFF), RGBA(argb: 0x02FF_FFFF)]
            : [RGBA(argb: 0x0CFF_FFFF), RGBA(argb: 0x06FF_FFFF)]
        ctx.drawLinearGradient(gradient(panel, [0, 1]), start: CGPoint(x: 0, y: rect.minY),
                               end: CGPoint(x: 0, y: rect.maxY), options: [])
        ctx.restoreGState()
        ctx.addPath(board)
        ctx.setStrokeColor(RGBA(argb: highContrast ? 0x40FF_FFFF : 0x14FF_FFFF).cg)
        ctx.setLineWidth(1.5)
        ctx.strokePath()
        ctx.saveGState()
        ctx.addPath(board)
        ctx.clip()
        grid(g, ctx)
        mirrors(g, ctx)
        for p in g.board.springs { spring(g, ctx, p) }
        for i in g.paths.indices where g.moves[i] == nil && g.paths[i] != nil { rope(g, ctx, i) }
        ctx.restoreGState()
        // Moving ropes are drawn unclipped so departures stay visible off the board.
        for i in g.moves.keys.sorted() { rope(g, ctx, i) }
        // Accepted taps flash the rope as it appears, over everything else.
        for (i, remaining) in g.activations { flash(g, ctx, i, 0.28 * min(1.0, remaining / 0.18)) }
    }

    /// Fade a mirror or spring that no rope can reach any more.
    private func fade(_ g: GameState, _ ctx: CGContext, _ opacity: Double) -> Bool {
        if opacity <= 0 { return false }
        ctx.saveGState()
        ctx.setAlpha(opacity)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        return true
    }

    private func endFade(_ ctx: CGContext) {
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    private func grid(_ g: GameState, _ ctx: CGContext) {
        let s = g.scale, b = g.board
        let lines = CGMutablePath(), dots = CGMutablePath()
        let radius = max(1.2, s * 0.035)
        let dirs = b.hex ? [(1, 0), (0, 1), (-1, 1)] : [(1, 0), (0, 1)]
        for p in g.cells() {
            let at = CGPoint(g.screen(p))
            dots.addEllipse(in: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2))
            for (dq, dr) in dirs {
                let n = Pt(p.q + dq, p.r + dr)
                let inside = b.hex ? hexInside(b.w, b.h, n) : n.q >= 0 && n.r >= 0 && n.q < b.w && n.r < b.h
                if inside {
                    lines.move(to: at)
                    lines.addLine(to: CGPoint(g.screen(n)))
                }
            }
        }
        let fadeOut = 1 - g.outro
        let tone = RGBA(0xB3D7D9)
        ctx.addPath(lines)
        ctx.setStrokeColor(tone.alpha((highContrast ? 0.25 : 0.075) * fadeOut).cg)
        ctx.setLineWidth(max(0.6, min(1, s * 0.025)))
        ctx.strokePath()
        ctx.addPath(dots)
        ctx.setFillColor(tone.alpha((highContrast ? 0.36 : 0.11) * fadeOut).cg)
        ctx.fillPath()
    }

    private func line(_ ctx: CGContext, _ a: CGPoint, _ b: CGPoint, _ color: RGBA, _ width: Double) {
        ctx.move(to: a)
        ctx.addLine(to: b)
        ctx.setStrokeColor(color.cg)
        ctx.setLineWidth(width)
        ctx.strokePath()
    }

    private func mirrors(_ g: GameState, _ ctx: CGContext) {
        let s = g.scale
        for m in g.board.mirrors {
            guard fade(g, ctx, g.featureOpacity(m.cell)) else { continue }
            let (dq, dr) = g.board.hex ? (Double(hexDq[m.kind]), Double(hexDr[m.kind])) : (m.kind == 0 ? (1.0, -1.0) : (1, 1))
            let a = g.screenAt(Double(m.cell.q) - dq * 0.37, Double(m.cell.r) - dr * 0.37)
            let b = g.screenAt(Double(m.cell.q) + dq * 0.37, Double(m.cell.r) + dr * 0.37)
            let length = hypot(b.x - a.x, b.y - a.y)
            ctx.saveGState()
            ctx.translateBy(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            ctx.rotate(by: atan2(b.y - a.y, b.x - a.x))
            ctx.setLineCap(.round)
            let l = CGPoint(x: -length / 2, y: 0), r = CGPoint(x: length / 2, y: 0)
            line(ctx, l, r, RGBA(0x091E27), s * 0.22)
            line(ctx, l, r, RGBA(0x766F58), s * 0.17)
            ctx.saveGState()
            ctx.move(to: l)
            ctx.addLine(to: r)
            ctx.setLineWidth(s * 0.105)
            ctx.replacePathWithStrokedPath()
            ctx.clip()
            ctx.drawLinearGradient(Self.glass, start: CGPoint(x: 0, y: -s * 0.06), end: CGPoint(x: 0, y: s * 0.06),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            ctx.restoreGState()
            for sign in [-1.0, 1.0] {
                let x = sign * (length / 2 - s * 0.035)
                line(ctx, CGPoint(x: x - s * 0.04, y: -s * 0.06), CGPoint(x: x + s * 0.04, y: s * 0.06),
                     RGBA(0xB4A17C), s * 0.055)
                if s > 24 {
                    line(ctx, CGPoint(x: x - s * 0.06, y: -s * 0.02), CGPoint(x: x + s * 0.02, y: s * 0.07),
                         RGBA(argb: 0x88DC_C49A), s * 0.018)
                }
            }
            ctx.restoreGState()
            endFade(ctx)
        }
    }

    private func gear(_ s: Double) -> CGPath {
        let gear = CGMutablePath()
        for i in 0..<32 {
            let angle = Double(i) * .pi / 16, radius = s * (i % 4 < 2 ? 0.36 : 0.285)
            let p = CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
            if i == 0 { gear.move(to: p) } else { gear.addLine(to: p) }
        }
        gear.closeSubpath()
        gear.addEllipse(in: CGRect(x: -s * 0.245, y: -s * 0.245, width: s * 0.49, height: s * 0.49))
        return gear
    }

    private func spring(_ g: GameState, _ ctx: CGContext, _ spring: Pt) {
        guard fade(g, ctx, g.featureOpacity(spring)) else { return }
        let s = g.scale, p = g.screen(spring)
        ctx.saveGState()
        ctx.translateBy(x: p.x, y: p.y)
        ctx.setFillColor(RGBA(argb: 0x5500_0000).cg)
        ctx.fillEllipse(in: CGRect(x: -s * 0.34, y: s * 0.025 - s * 0.34, width: s * 0.68, height: s * 0.68))
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: -s * 0.3, y: -s * 0.3, width: s * 0.6, height: s * 0.6))
        ctx.clip()
        let c = CGPoint(x: -0.33 * s * 0.32, y: -0.4 * s * 0.32)
        ctx.drawRadialGradient(Self.hub, startCenter: c, startRadius: 0, endCenter: c, endRadius: s * 0.32 * 0.9,
                               options: [.drawsAfterEndLocation])
        ctx.restoreGState()
        ctx.rotate(by: g.springRotation(spring))
        let gear = gear(s)
        ctx.addPath(gear)
        ctx.setFillColor(RGBA(0x887349).cg)
        ctx.fillPath(using: .evenOdd)
        ctx.addPath(gear)
        ctx.setStrokeColor(RGBA(0xD6BA7A).cg)
        ctx.setLineWidth(s * 0.025)
        ctx.setLineJoin(.bevel)
        ctx.strokePath()
        let rim = (0..<25).map { Vec(cos(Double($0) * .pi / 12) * s * 0.285, sin(Double($0) * .pi / 12) * s * 0.285) }
        art.drawRope(ctx, rim, s * 0.085, RGBA(0xB69B6C), nil)
        let coil = CGMutablePath()
        var t = 0.0
        while t <= .pi * 5 {
            let r = s * (0.035 + 0.0115 * t)
            let pt = CGPoint(x: cos(t) * r, y: sin(t) * r)
            if t == 0 { coil.move(to: pt) } else { coil.addLine(to: pt) }
            t += 0.14
        }
        ctx.setLineCap(.round)
        ctx.addPath(coil)
        ctx.setStrokeColor(RGBA(0x211E1A).cg)
        ctx.setLineWidth(s * 0.09)
        ctx.strokePath()
        ctx.saveGState()
        ctx.addPath(coil)
        ctx.setLineWidth(s * 0.058)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        ctx.drawLinearGradient(Self.copper, start: CGPoint(x: -s * 0.2, y: 0), end: CGPoint(x: s * 0.2, y: 0),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
        ctx.translateBy(x: -s * 0.008, y: -s * 0.012)
        ctx.addPath(coil)
        ctx.setStrokeColor(RGBA(argb: 0x66FF_E0AA).cg)
        ctx.setLineWidth(s * 0.016)
        ctx.strokePath()
        ctx.restoreGState()
        endFade(ctx)
    }

    private func rope(_ g: GameState, _ ctx: CGContext, _ i: Int) {
        let s = g.scale
        guard let d = g.drawing(i), d.points.count >= 2 else { return }
        let points = d.points
        let xs = points.map(\.x), ys = points.map(\.y)
        if xs.max()! < -s || xs.min()! > g.width + s || ys.max()! < -s || ys.min()! > g.height + s { return }
        let move = g.moves[i]
        let h = d.head
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if let move, move.waiting {
            art.strokeRope(ctx, points, s * 0.4, s * 0.51, RGBA(argb: 0x33FF_F1B4))
        }
        if g.bump == i {
            let t = sin(g.bumpTime / 0.25 * .pi) * 0.1 * s
            ctx.translateBy(x: h.x * t, y: h.y * t)
        }
        // Texture coordinates start at the moving tail; the weave moves with the rope.
        let moving = move != nil && !move!.waiting
        if g.hint == i {
            let pulse = 0.5 + 0.5 * sin(g.clock * 7)
            art.strokeRope(ctx, points, s * 0.4, s * 0.56 + s * 0.2 * pulse, RGBA(argb: 0x88FF_F0B0), moving: moving,
                           blur: s * (0.12 + 0.07 * pulse))
            art.strokeRope(ctx, points, s * 0.4, s * 0.56, RGBA(0xFFF1B4), moving: moving)
            arrow(ctx, points[points.count - 1], h, s, s * 0.09, RGBA(0xFFF1B4))
        }
        let c = color(g, i)
        if d.foldIndex > 0 && d.foldIndex < points.count - 1 {
            // Paint the whole returning strand over the outgoing one, arrowhead on top.
            art.drawRope(ctx, Array(points[0...d.foldIndex]), s * 0.4, c, nil, moving: moving)
            art.drawRope(ctx, Array(points[d.foldIndex...]), s * 0.4, c, h, moving: moving)
        } else {
            art.drawRope(ctx, points, s * 0.4, c, h, moving: moving)
        }
    }

    private func flash(_ g: GameState, _ ctx: CGContext, _ i: Int, _ alpha: Double) {
        guard let d = g.drawing(i), d.points.count >= 2 else { return }
        let s = g.scale, move = g.moves[i]
        let c = RGBA(0xFFF8DC).alpha(alpha)
        art.strokeRope(ctx, d.points, s * 0.4, s * 0.43, c, moving: move != nil && !move!.waiting)
        arrow(ctx, d.points[d.points.count - 1], d.head, s, 0, c, half: s * 0.308)
    }

    private func arrow(_ ctx: CGContext, _ tip: Vec, _ d: Vec, _ s: Double, _ grow: Double, _ fill: RGBA,
                       half: Double? = nil) {
        let reach = s * 0.44 + grow, back = s * 0.12
        let half = half ?? s * 0.32 + grow
        ctx.move(to: CGPoint(x: tip.x + d.x * reach, y: tip.y + d.y * reach))
        ctx.addLine(to: CGPoint(x: tip.x - d.x * back - d.y * half, y: tip.y - d.y * back + d.x * half))
        ctx.addLine(to: CGPoint(x: tip.x - d.x * back + d.y * half, y: tip.y - d.y * back - d.x * half))
        ctx.closePath()
        ctx.setFillColor(fill.cg)
        ctx.fillPath()
    }
}
