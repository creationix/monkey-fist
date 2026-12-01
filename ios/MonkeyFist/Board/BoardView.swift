// The puzzle surface: a UIKit view that draws the board with Core Graphics on
// each display-link frame while anything moves, and reads raw UITouches.
//
// Why UIKit here and SwiftUI elsewhere: SwiftUI gestures report one combined
// gesture, not individual fingers, and give no per-touch cancellation. The
// touch notes (web/docs/touch-and-platforms.md) need every contact tracked on
// its own so a resting palm never swallows the next finger's tap, so the board
// overrides touchesBegan/Moved/Ended/Cancelled and feeds MonkeyFistGame's
// TouchInput (a port of web/input.js). Drawing in draw(_:) keeps one code path
// for every frame; it only runs while the game reports motion.
import MonkeyFistCore
import MonkeyFistGame
import UIKit

@MainActor final class BoardView: UIView {
    let renderer = BoardRenderer()
    var game: GameState? {
        didSet {
            input.reset()
            ropeElements = [:]
            layoutGame()
            wake()
        }
    }
    /// Space taken by the controls around the board (as app.js measures them).
    var insets = UIEdgeInsets(top: 80, left: 12, bottom: 90, right: 12) { didSet { layoutGame() } }
    var reduceMotion = false
    /// Called after each frame (score, buttons) and when a rope is tapped.
    var onFrame: (() -> Void)?
    var onTap: (() -> Void)?

    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private lazy var input = TouchInput(
        view: { [unowned self] in
            let g = self.game
            return InputView(width: bounds.width, height: bounds.height, zoomable: g?.zoomable ?? false,
                             panX: g?.canPan.x ?? false, panY: g?.canPan.y ?? false,
                             center: g?.viewCenter ?? Vec(bounds.midX, bounds.midY))
        },
        camera: { [unowned self] in self.game?.camera ?? Camera(zoom: 1, x: 0, y: 0) },
        change: { [unowned self] in
            self.game?.setCamera($0)
            self.wake()
        },
        pick: { [unowned self] p, radius in self.game?.nearest(p.x, p.y, radius: radius)?.rope ?? -1 },
        tap: { [unowned self] i in
            TouchTrace.log("board tap rope \(i)")
            self.game?.tap(i)
            self.onTap?()
            self.wake()
        })

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        layer.drawsAsynchronously = true
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutGame()
    }

    private func layoutGame() {
        guard let game, bounds.width > 0 else { return }
        input.reset()
        game.resize(bounds.width, bounds.height, top: insets.top, bottom: insets.bottom, left: insets.left,
                    right: insets.right)
        setNeedsDisplay()
    }

    /// Start drawing frames until the game settles.
    func wake() {
        setNeedsDisplay()
        guard link == nil, window != nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(step))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
        last = 0
    }

    func sleep() {
        link?.invalidate()
        link = nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { sleep() } else { wake() }
    }

    @objc private func step(_ l: CADisplayLink) {
        guard let game else { return sleep() }
        let now = l.targetTimestamp
        let dt = last == 0 ? 1.0 / 60 : min(0.05, now - last)
        last = now
        let t0 = CACurrentMediaTime()
        game.update(dt)
        let t1 = CACurrentMediaTime()
        setNeedsDisplay()
        onFrame?()
        if TouchTrace.on {
            let t2 = CACurrentMediaTime()
            TouchTrace.log(String(format: "step ts=%.3f late=%.1f update=%.1f hud=%.1f ms", l.timestamp,
                                  (t0 - l.timestamp) * 1000, (t1 - t0) * 1000, (t2 - t1) * 1000))
        }
        if !game.animating { sleep() }
    }

    override func draw(_ rect: CGRect) {
        guard let game, let ctx = UIGraphicsGetCurrentContext() else { return }
        let t0 = CACurrentMediaTime()
        renderer.draw(game, in: ctx)
        if TouchTrace.on { TouchTrace.log(String(format: "draw %.1f ms", (CACurrentMediaTime() - t0) * 1000)) }
    }

    /// Forget every contact (menus, backgrounding, a new level).
    func resetInput() { input.reset() }

    func fit() {
        game?.fit(instant: reduceMotion)
        input.reset()
        wake()
    }

    // MARK: - VoiceOver: one element per rope, at its arrowhead.

    private static let colorNames = ["teal", "yellow", "violet", "pink", "blue", "orange", "sand", "red", "green"]

    private var ropeElements: [Int: RopeElement] = [:]

    override var accessibilityElements: [Any]? {
        get {
            guard let game else { return [] }
            return game.paths.indices.compactMap { i -> RopeElement? in
                guard let path = game.paths[i], game.moves[i] == nil else { return nil }
                let head = game.screen(path[path.count - 1])
                let e = ropeElements[i] ?? RopeElement(accessibilityContainer: self)
                ropeElements[i] = e
                e.board = self
                e.rope = i
                e.accessibilityIdentifier = "rope-\(i)"
                let frozen = game.frozen.contains(i) ? ", stuck" : ""
                let hint = game.hint == i ? ", hinted" : ""
                e.accessibilityLabel = "\(Self.colorNames[i % Self.colorNames.count]) rope \(i + 1), "
                    + "\(path.count) cells\(frozen)\(hint)"
                e.accessibilityTraits = .button
                e.accessibilityFrameInContainerSpace = CGRect(x: head.x - 22, y: head.y - 22, width: 44, height: 44)
                return e
            }
        }
        set {}
    }

    fileprivate func activate(_ rope: Int) {
        guard let game, game.tappable(rope) else { return }
        game.tap(rope)
        onTap?()
        wake()
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }

    // MARK: - Touches: each finger is tracked on its own.

    private func id(_ t: UITouch) -> Int { ObjectIdentifier(t).hashValue }
    private func at(_ t: UITouch) -> Vec { let p = t.location(in: self); return Vec(p.x, p.y) }
    private func kind(_ t: UITouch) -> TouchInput.Kind {
        t.type == .pencil ? .pen : (t.type == .indirectPointer ? .mouse : .touch)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches { TouchTrace.log("board \(TouchTrace.name(t)) began (\(Int(at(t).x)),\(Int(at(t).y))) active=\(input.active)") }
        guard let game, !game.ended else { return }
        for t in touches { input.down(id(t), at(t), kind: kind(t)) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches { input.move(id(t), at(t)) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            TouchTrace.log("board \(TouchTrace.name(t)) ended (\(Int(at(t).x)),\(Int(at(t).y))) active=\(input.active)")
            input.up(id(t), at(t))
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            TouchTrace.log("board \(TouchTrace.name(t)) cancelled")
            input.cancel(id(t))
        }
    }
}

private final class RopeElement: UIAccessibilityElement {
    weak var board: BoardView?
    var rope = -1
    override func accessibilityActivate() -> Bool {
        board?.activate(rope)
        return true
    }
}
