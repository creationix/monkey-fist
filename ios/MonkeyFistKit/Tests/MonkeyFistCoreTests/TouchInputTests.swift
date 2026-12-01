// The touch recognizer (input.js): jitter, independent taps under a resting
// hand, held edge contacts, long presses, pinch with a stationary third finger,
// and cancellation.
import Testing
import MonkeyFistGame

private final class Rig {
    var t = 0.0
    var taps: [Int] = []
    var cam = Camera(zoom: 1, x: 0, y: 0)
    var zoomable = true
    lazy var input = TouchInput(
        view: { [unowned self] in
            InputView(width: 400, height: 800, zoomable: zoomable, panX: cam.zoom > 1, panY: cam.zoom > 1,
                      center: Vec(200, 400))
        },
        camera: { [unowned self] in cam },
        change: { [unowned self] in cam = $0 },
        // Rope 0 lies near x = 100, rope 1 near x = 300.
        pick: { p, r in abs(p.x - 100) <= max(20, r) ? 0 : (abs(p.x - 300) <= max(20, r) ? 1 : -1) },
        tap: { [unowned self] in taps.append($0) },
        now: { [unowned self] in t })
}

@Suite("Touch input")
struct TouchInputTests {
    @Test func jitteryTapStillTaps() {
        let r = Rig()
        r.input.down(1, Vec(100, 400))
        r.input.move(1, Vec(130, 420))
        r.t = 0.2
        r.input.up(1, Vec(130, 420))
        #expect(r.taps == [0])
    }

    @Test func restingHandDoesNotOwnTheNextTap() {
        let r = Rig()
        r.input.down(9, Vec(380, 700)) // a resting palm
        r.t = 3
        r.input.down(1, Vec(300, 400))
        r.t = 3.1
        r.input.up(1, Vec(300, 400))
        #expect(r.taps == [1])
        r.t = 10
        r.input.up(9, Vec(380, 700)) // long-held: never a tap
        #expect(r.taps == [1])
    }

    @Test func heldEdgeContactIsIgnored() {
        let r = Rig()
        r.input.down(1, Vec(5, 400))
        r.t = 0.8
        r.input.up(1, Vec(5, 400))
        #expect(r.taps.isEmpty)
    }

    @Test func pinchWithAThirdStationaryFinger() {
        let r = Rig()
        r.input.down(3, Vec(200, 790 - 50)) // stationary
        r.t = 0.05
        r.input.down(1, Vec(150, 400))
        r.input.down(2, Vec(250, 400))
        r.t = 0.1
        r.input.move(1, Vec(130, 400))
        r.input.move(2, Vec(270, 400))
        r.input.move(1, Vec(100, 400))
        r.input.move(2, Vec(300, 400))
        #expect(r.cam.zoom > 1.2)
        r.t = 0.3
        r.input.up(1, Vec(100, 400))
        r.input.up(2, Vec(300, 400))
        r.input.up(3, Vec(200, 740))
        #expect(r.taps.isEmpty, "a pinch never releases a rope")
    }

    @Test func noPinchWhenNotZoomable() {
        let r = Rig()
        r.zoomable = false
        r.input.down(1, Vec(150, 400))
        r.input.down(2, Vec(250, 400))
        r.input.move(1, Vec(100, 400))
        r.input.move(2, Vec(300, 400))
        #expect(r.cam.zoom == 1)
    }

    @Test func cancelForgetsTheContact() {
        let r = Rig()
        r.input.down(1, Vec(100, 400))
        r.input.cancel(1)
        r.input.up(1, Vec(100, 400))
        #expect(r.taps.isEmpty)
        #expect(r.input.active == 0)
    }
}
