// Drives the real app in the simulator: opens level 1, taps ropes through the
// system's touch path (XCUITest synthesizes UITouches on each rope's
// accessibility element), and checks that a rope moves and the level ends with
// stars. Screenshots go into the test result, and also to the folder named by
// TEST_RUNNER_SCREENSHOTS (if set). Also measures launch time.
import XCTest

final class MonkeyFistUITests: XCTestCase {
    private var shots: URL? {
        ProcessInfo.processInfo.environment["SCREENSHOTS"].map { URL(fileURLWithPath: $0) }
    }

    @MainActor private func snap(_ app: XCUIApplication, _ name: String) {
        let shot = app.screenshot()
        let a = XCTAttachment(screenshot: shot)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = shots {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: dir.appendingPathComponent("\(name).png"))
        }
    }

    @MainActor
    func testTapMovesARopeAndClearsLevel1() throws {
        let app = XCUIApplication()
        app.launch()
        snap(app, "1-levels")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Level 1,'")).firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["rope-0"].waitForExistence(timeout: 20), "level 1 drew its ropes")
        snap(app, "2-level1")
        let ropes = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'rope-'"))
        let before = ropes.count
        XCTAssertGreaterThan(before, 1)
        // Tap ropes until one leaves the board (blocked ropes just bump).
        var moved = false
        for i in 0..<before where !moved {
            let rope = app.descendants(matching: .any)["rope-\(i)"]
            guard rope.exists else { continue }
            let frame = rope.frame
            rope.tap()
            usleep(150_000)
            snap(app, "3-after-tap-rope-\(i)")
            let gone = !app.descendants(matching: .any)["rope-\(i)"].waitForExistence(timeout: 2)
            moved = gone || app.descendants(matching: .any)["rope-\(i)"].frame != frame
        }
        XCTAssertTrue(moved, "a tapped rope moved")
        // Keep tapping until the result appears.
        let done = app.staticTexts["KNOT CLEARED"]
        var rounds = 0
        while !done.waitForExistence(timeout: 2) && rounds < 30 {
            let all = ropes.allElementsBoundByIndex
            if !all.isEmpty, case let e = all[rounds % all.count], e.exists { e.tap() }
            rounds += 1
        }
        XCTAssertTrue(done.waitForExistence(timeout: 10), "the level ended")
        snap(app, "4-result")
    }

    /// Landscape puts the title and toolbar on the left and the score on the right.
    @MainActor
    func testWideLayout() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-level", "104"]
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.descendants(matching: .any)["rope-0"].waitForExistence(timeout: 30))
        sleep(1)
        snap(app, "5-landscape-104")
        XCUIDevice.shared.orientation = .portrait
    }

    @MainActor
    func testLaunchPerformance() throws {
        measure(metrics: [XCTApplicationLaunchMetric()], options: {
            let o = XCTMeasureOptions()
            o.iterationCount = 5
            return o
        }()) {
            XCUIApplication().launch()
        }
    }
}
