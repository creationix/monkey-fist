// The Swift core must regenerate every Journey level and the Custom sample exactly
// as the JavaScript reference: same grid, size, layoutKey, par and rope count (and
// the plan and `exact` flag for the Custom sample). The expected values are read
// straight from the repository: web/scripts/grid-journey-measurements.json (the
// web game's own measurements) and moonbit/tests/custom-expected.json (the sample
// the MoonBit and Flutter ports were checked against).
//
// Run: cd ios/MonkeyFistKit && swift test -c release
import Foundation
import Testing
@testable import MonkeyFistCore

private let repo = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

private func fixture(_ path: String) throws -> [[String: Any]] {
    let data = try Data(contentsOf: repo.appendingPathComponent(path))
    return try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
}

private func ms(_ d: Duration) -> Double {
    Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15
}

@Suite("Parity with the web game", .serialized)
struct ParityTests {
    @Test("all 120 Journey levels match web/scripts/grid-journey-measurements.json")
    func journey() async throws {
        let expected = try fixture("web/scripts/grid-journey-measurements.json")
        #expect(expected.count == 120)
        // Generate in parallel, as the app may; each level is independent.
        let clock = ContinuousClock()
        let started = clock.now
        let results = await withTaskGroup(of: (Int, Level?, Double).self) { group in
            for i in 0..<120 {
                group.addTask {
                    let t0 = clock.now
                    let l = generate(journeyOpts, i)
                    return (i, l, ms(clock.now - t0))
                }
            }
            var out = [(Level?, Double)](repeating: (nil, 0), count: 120)
            for await (i, l, t) in group { out[i] = (l, t) }
            return out
        }
        let wall = ms(clock.now - started)
        var same = 0
        var bad: [String] = []
        for i in 0..<120 {
            let m = expected[i]
            guard let l = results[i].0 else {
                bad.append("\(i + 1): nil")
                continue
            }
            let got: [String: AnyHashable] = [
                "grid": l.board.hex ? "hex" : "square", "W": l.board.w, "H": l.board.h,
                "layoutKey": l.layoutKey, "par": l.par, "ropeCount": l.board.ropes.count,
            ]
            let diff = got.keys.sorted().filter { "\(got[$0]!)" != "\(m[$0]!)" }
            if diff.isEmpty { same += 1 } else {
                bad.append("\(i + 1): " + diff.map { "\($0) \(got[$0]!) != \(m[$0]!)" }.joined(separator: ", "))
            }
        }
        let times = results.map(\.1).sorted()
        let total = times.reduce(0, +)
        print(String(format: "Journey: %d/120 identical. Per level: mean %.1f ms, median %.1f ms, max %.1f ms; " +
                     "sum %.1f s, wall clock %.1f s on %d cores", same, total / 120, times[60], times[119],
                     total / 1000, wall / 1000, ProcessInfo.processInfo.activeProcessorCount))
        #expect(bad.isEmpty, "\(bad.joined(separator: "\n"))")
    }

    @Test("Custom sample matches moonbit/tests/custom-expected.json")
    func custom() throws {
        let cases = try fixture("moonbit/tests/custom-expected.json")
        var same = 0
        for m in cases {
            let code = m["code"] as! String, index = m["index"] as! Int
            let clock = ContinuousClock()
            let t0 = clock.now
            let l = try #require(generateCode(code, index), "\(code) #\(index)")
            print(String(format: "%@ #%d: %.0f ms", code, index, ms(clock.now - t0)))
            let ok = l.layoutKey == m["layoutKey"] as? String && l.par == m["par"] as? Int
                && l.exact == m["exact"] as? Bool && l.board.ropes.count == m["ropes"] as? Int
                && l.board.plan == m["plan"] as? [Int]
            #expect(ok, "\(code) #\(index): \(l.layoutKey) par \(l.par) exact \(l.exact) ropes \(l.board.ropes.count)")
            if ok { same += 1 }
        }
        print("Custom: \(same)/\(cases.count) identical")
    }

    @Test("invalid set codes are refused, valid ones round-trip")
    func codes() {
        for code in ["", "J2-MONKEYFIST", "U3-X-1-100-10-14-120-N-SEED", "U3-S-1-100-6-6-10-M-SEED",
                     "U3-S-50-10-10-14-10-N-SEED"] {
            #expect(parseCode(code) == nil, "\(code)")
        }
        let o = parseCode("u3-m-1-100-10-14-120-ms-monkeyfist")
        #expect(o != nil)
        #expect(o.map(setCode) == "U3-M-1-100-10-14-120-MS-MONKEYFIST")
        #expect(parseCode(" J3-MONKEYFIST ") == journeyOpts)
    }
}

@Suite("Benchmark")
struct Benchmark {
    /// One level at a time, for comparison with flutter/REPORT.md's timings.
    /// Run: MF_BENCH=1 swift test -c release --filter Benchmark
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MF_BENCH"] != nil))
    func journeySerial() {
        let clock = ContinuousClock()
        var times: [Double] = []
        for i in 0..<120 {
            let t0 = clock.now
            _ = generate(journeyOpts, i)
            times.append(ms(clock.now - t0))
        }
        let sorted = times.sorted(), total = times.reduce(0, +)
        print(String(format: "Journey serial: mean %.1f ms, median %.1f ms, max %.1f ms, total %.1f s",
                     total / 120, sorted[60], sorted[119], total / 1000))
    }
}

@Suite("JavaScript semantics")
struct RandomTests {
    @Test func mulberryAndFNV() {
        #expect(hashString("MONKEYFIST") == 179_956_478)
        #expect(base36(hashString("MONKEYFIST")) == "2z53b2")
        #expect(hashString("grid/3/1E36ZS5") == 2_737_516_719)
        let r = Rng(hashString("MONKEYFIST"))
        #expect([r.next(), r.next(), r.next()] == [0.8810720844194293, 0.6960403446573764, 0.9353132729884237])
    }

    @Test func stableSort() {
        var a = (0..<200).map { ($0 % 7, $0) }
        ssort(&a) { $0.0 - $1.0 }
        for i in 1..<a.count { #expect(a[i - 1].0 < a[i].0 || (a[i - 1].0 == a[i].0 && a[i - 1].1 < a[i].1)) }
    }

    @Test func roundingLikeJS() {
        #expect(jsRound(2.5) == 3)
        #expect(jsRound(-2.5) == -2)
        #expect(jsRound(0.49999999999999994) == 0)
        #expect(floorDiv(-3, 2) == -2)
        #expect(floorDiv(3, 2) == 1)
        #expect(toFixed(1.00005, 4) == 1.0001) // (1.00005).toFixed(4) in V8
        #expect(toFixed(0.03125, 4) == 0.0313) // an exact tie rounds away from zero
        #expect(toFixed(1.25, 1) == 1.3)
        #expect(toFixed(0.123449, 4) == 0.1234)
    }
}
