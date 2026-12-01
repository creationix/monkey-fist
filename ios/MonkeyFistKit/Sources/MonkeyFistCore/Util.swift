// Shared board types and the JavaScript semantics the generator depends on:
// 32-bit wrapping hashes (mulberry32, FNV-1a), Math.round, floor division, a
// stable sort and Number(x.toFixed(n)). Ported from flutter/lib/core/util.dart.
import Foundation

/// A cell. Square boards read q as x and r as y; Hex boards use axial q/r.
public struct Pt: Hashable, Sendable, CustomStringConvertible {
    public var q: Int
    public var r: Int
    public init(_ q: Int, _ r: Int) { self.q = q; self.r = r }
    public var description: String { "(\(q),\(r))" }
}

public typealias Path = [Pt]

/// A fixed two-sided mirror. Square: kind 0 is '/', 1 is '\'. Hex: kind is the axis (0-2).
public struct Mirror: Hashable, Sendable {
    public var cell: Pt
    public var kind: Int
    public init(_ cell: Pt, _ kind: Int) { self.cell = cell; self.kind = kind }
}

public struct Board: Sendable {
    public var hex: Bool
    public var w: Int
    public var h: Int
    public var ropes: [Path]
    public var mirrors: [Mirror]
    public var springs: [Pt]
    public var plan: [Int]
    public init(hex: Bool, w: Int, h: Int, ropes: [Path], mirrors: [Mirror], springs: [Pt], plan: [Int]) {
        self.hex = hex; self.w = w; self.h = h; self.ropes = ropes
        self.mirrors = mirrors; self.springs = springs; self.plan = plan
    }
    func withSprings(_ springs: [Pt], _ plan: [Int]) -> Board {
        var b = self; b.springs = springs; b.plan = plan; return b
    }
    func withPlan(_ plan: [Int]) -> Board { var b = self; b.plan = plan; return b }
}

func somePaths(_ ropes: [Path]) -> [Path?] { ropes.map { Optional($0) } }

func allGone(_ paths: [Path?]) -> Bool { paths.allSatisfy { $0 == nil } }

@inline(__always) func lastPt(_ p: Path) -> Pt { p[p.count - 1] }

// MARK: - Random

/// mulberry32 from random.js, bit for bit.
public final class Rng {
    var a: UInt32
    public init(_ seed: UInt32) { a = seed }
    public func next() -> Double {
        a = a &+ 0x6D2B_79F5
        let x = a
        var t = (x ^ (x >> 15)) &* (1 | x)
        t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t
        return Double(t ^ (t >> 14)) / 4_294_967_296.0
    }
    /// Math.floor(rng() * n).
    @inline(__always) public func below(_ n: Int) -> Int { Int((next() * Double(n)).rounded(.down)) }
}

/// FNV-1a over UTF-16 code units, as hashString in random.js (unsigned 32-bit).
public func hashString(_ s: String) -> UInt32 {
    var h: UInt32 = 0x811C_9DC5
    for u in s.utf16 { h = (h ^ UInt32(u)) &* 0x0100_0193 }
    return h
}

func rngOf(_ s: String) -> Rng { Rng(hashString(s)) }

/// Number.prototype.toString(36) for an unsigned 32-bit value.
public func base36(_ u: UInt32) -> String { String(u, radix: 36) }

/// Math.round: halves round up, toward +Infinity.
@inline(__always) func jsRound(_ x: Double) -> Int {
    let f = x.rounded(.down)
    return x - f >= 0.5 ? Int(f) + 1 : Int(f)
}

/// Math.floor(a / b) for b > 0.
@inline(__always) func floorDiv(_ a: Int, _ b: Int) -> Int { a >= 0 ? a / b : -((-a + b - 1) / b) }

/// Number(x.toFixed(digits)). printf rounds the exact binary value correctly
/// but breaks exact ties to even; JavaScript breaks them away from zero, so
/// exact ties are detected from the full decimal expansion and rounded up.
func toFixed(_ x: Double, _ digits: Int) -> Double {
    let exact = String(format: "%.80f", abs(x))
    guard let dot = exact.firstIndex(of: ".") else { return x }
    let frac = exact[exact.index(after: dot)...]
    let tail = frac.dropFirst(digits)
    if tail.first == "5" && tail.dropFirst().allSatisfy({ $0 == "0" }) {
        // Exact tie: increment the truncated decimal string by one unit.
        var chars = Array(exact[..<dot]) + Array(frac.prefix(digits))
        var i = chars.count - 1
        while i >= 0 {
            if chars[i] == "9" { chars[i] = "0"; i -= 1 } else {
                chars[i] = Character(String(chars[i].wholeNumberValue! + 1)); break
            }
        }
        if i < 0 { chars.insert("1", at: 0) }
        let intLen = chars.count - digits
        let s = String(chars[..<intLen]) + "." + String(chars[intLen...])
        let v = Double(s)!
        return x < 0 ? -v : v
    }
    return Double(String(format: "%.\(digits)f", x))!
}

/// Array.prototype.sort is stable in V8 (TimSort). Every sort that the
/// generator's output depends on goes through this stable merge sort.
func ssort<T>(_ a: inout [T], _ cmp: (T, T) -> Int) {
    let n = a.count
    if n < 2 { return }
    if n <= 24 {
        insertion(&a, 0, n, cmp)
        return
    }
    var buf = a
    mergeSort(&a, &buf, 0, n, cmp)
}

private func insertion<T>(_ a: inout [T], _ lo: Int, _ hi: Int, _ cmp: (T, T) -> Int) {
    var i = lo + 1
    while i < hi {
        let x = a[i]
        var j = i - 1
        while j >= lo && cmp(a[j], x) > 0 {
            a[j + 1] = a[j]
            j -= 1
        }
        a[j + 1] = x
        i += 1
    }
}

private func mergeSort<T>(_ a: inout [T], _ buf: inout [T], _ lo: Int, _ hi: Int, _ cmp: (T, T) -> Int) {
    if hi - lo <= 16 {
        insertion(&a, lo, hi, cmp)
        return
    }
    let mid = (lo + hi) >> 1
    mergeSort(&a, &buf, lo, mid, cmp)
    mergeSort(&a, &buf, mid, hi, cmp)
    for k in lo..<hi { buf[k] = a[k] }
    var i = lo, j = mid, k = lo
    while i < mid && j < hi {
        if cmp(buf[j], buf[i]) < 0 { a[k] = buf[j]; j += 1 } else { a[k] = buf[i]; i += 1 }
        k += 1
    }
    while i < mid { a[k] = buf[i]; i += 1; k += 1 }
    while j < hi { a[k] = buf[j]; j += 1; k += 1 }
}

/// Index of the first occurrence of x in a at or after `from`, or -1.
@inline(__always) func indexFrom(_ a: [Int], _ x: Int, _ from: Int) -> Int {
    var k = from
    while k < a.count {
        if a[k] == x { return k }
        k += 1
    }
    return -1
}

@inline(__always) func containsInt(_ a: [Int], _ x: Int) -> Bool { a.contains(x) }

/// [...new Set(a)]: first occurrences, in order.
func unique(_ a: [Int]) -> [Int] {
    var out: [Int] = []
    for x in a where !out.contains(x) { out.append(x) }
    return out
}

/// Where the JS throws on an impossible board. Nothing catches these: they are
/// broken invariants, never expected on the generation path.
func genFail(_ message: String) -> Never { preconditionFailure(message) }
