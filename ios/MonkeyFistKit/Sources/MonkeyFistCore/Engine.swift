// game-engine.js: set codes, level specifications, layout keys and generate().
// Ported from engine.dart.
import Foundation

/// Bump when generated boards change, so saved scores no longer apply.
public let gridVersion = 8

/// A level set: the Journey, or a Custom set made from a seed and options.
public struct SetOpts: Sendable, Hashable, Codable {
    public var journey: Bool
    public var grid: String // "S", "H" or "M"
    public var min, max, w, h, count: Int
    public var mirrors, springs, colossal: Bool
    public var seed: String

    /// A Custom set like this one, with every value brought into range.
    public func normalized() -> SetOpts {
        customSet(seed: seed, grid: grid, count: count, min: min, max: max, w: w, h: h,
                  mirrors: mirrors, springs: springs, colossal: colossal)
    }

    /// The set code that rebuilds this set (`J3-MONKEYFIST`, `U3-...`).
    public var code: String { setCode(self) }
}

public let journeyOpts = SetOpts(journey: true, grid: "M", min: 1, max: 100, w: 10, h: 14, count: 120,
                                 mirrors: true, springs: true, colossal: false, seed: "MONKEYFIST")

public let journeyCode = "J3-MONKEYFIST"

/// cleanSeed(): up to 12 letters and digits, or the default seed.
public func cleanSeed(_ seed: String) -> String {
    let s = String(seed.uppercased().unicodeScalars.filter { ("A"..."Z").contains($0) || ("0"..."9").contains($0) }
        .map(Character.init))
    return s.isEmpty ? "MONKEYFIST" : String(s.prefix(12))
}

/// normalize(): a Custom set with every value in range. Mechanics need room to
/// turn and bounce; colossal maps allow larger grids.
public func customSet(seed: String = "MONKEYFIST", grid: String = "M", count: Int = 120, min: Int = 1, max: Int = 100,
                      w: Int = 10, h: Int = 14, mirrors: Bool = false, springs: Bool = false,
                      colossal: Bool = false) -> SetOpts {
    let lo = mirrors || springs ? 8 : 4, hi = colossal ? 48 : 24
    func clamp(_ x: Int, _ a: Int, _ b: Int) -> Int { Swift.min(Swift.max(x, a), b) }
    let from = clamp(min, 1, 100)
    return SetOpts(journey: false, grid: ["S", "H", "M"].contains(grid) ? grid : "M",
                   min: from, max: clamp(max, from, 100), w: clamp(w, lo, hi), h: clamp(h, lo, hi),
                   count: clamp(count, 1, 200), mirrors: mirrors, springs: springs, colossal: colossal,
                   seed: cleanSeed(seed))
}

/// How many levels of a set are open: Journey opens ten per chapter, Custom all.
public func setAvailable(_ o: SetOpts, _ chapters: Int) -> Int { o.journey ? journeyAvailable(chapters) : o.count }

public func setCode(_ o: SetOpts) -> String {
    if o.journey { return journeyCode }
    let flags = (o.mirrors ? "M" : "") + (o.springs ? "S" : "") + (o.colossal ? "C" : "")
    return "U3-\(o.grid)-\(o.min)-\(o.max)-\(o.w)-\(o.h)-\(o.count)-\(flags.isEmpty ? "N" : flags)-\(o.seed)"
}

/// parseCode: a Journey or U3 Custom set code, or nil.
public func parseCode(_ text: String) -> SetOpts? {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    if t == journeyCode { return journeyOpts }
    let pattern = /^U3-([SHM])-(\d{1,3})-(\d{1,3})-(\d{1,2})-(\d{1,2})-(\d{1,3})-(N|M|S|MS|C|MC|SC|MSC)-([A-Z0-9]{1,12})$/
    guard let m = t.wholeMatch(of: pattern) else { return nil }
    let min = Int(m.2)!, max = Int(m.3)!
    let w = Int(m.4)!, h = Int(m.5)!, count = Int(m.6)!
    let f = m.7
    let mirrors = f.contains("M"), springs = f.contains("S"), colossal = f.contains("C")
    let lo = mirrors || springs ? 8 : 4
    let hi = colossal ? 48 : 24
    if min < 1 || max > 100 || min > max || w < lo || w > hi || h < lo || h > hi || count < 1 || count > 200 {
        return nil
    }
    return SetOpts(journey: false, grid: String(m.1), min: min, max: max, w: w, h: h, count: count,
                   mirrors: mirrors, springs: springs, colossal: colossal, seed: String(m.8))
}

public func levelSpec(_ o: SetOpts, _ index: Int) -> Spec {
    let i = max(0, min(o.count - 1, index))
    if o.journey { return journeySpecs[i] }
    let hex = o.grid == "H" ? true : (o.grid == "S" ? false : i % 2 == 1)
    return Spec(hex: hex, w: o.w, h: o.h,
                difficulty: Double(o.min) + Double((o.max - o.min) * i) / Double(max(1, o.count - 1)),
                mirrors: o.mirrors, springs: o.springs,
                seed: base36(hashString("grid/3/\(setCode(o))/\(i)")).uppercased(),
                colossal: o.colossal)
}

/// The layout hash: FNV-1a over the same JSON text game-engine.js hashes.
public func layoutKey(_ b: Board) -> String {
    var sb = b.hex ? "[\"hex\"," : "[\"square\","
    sb += "\(b.w),\(b.h),["
    sb += b.ropes.map { path in "[" + path.map { "[\($0.q),\($0.r)]" }.joined(separator: ",") + "]" }
        .joined(separator: ",")
    sb += "],["
    sb += b.mirrors.map { m in
        let kind = b.hex ? "\(m.kind)" : (m.kind == 0 ? "\"/\"" : "\"\\\\\"")
        return "[\(m.cell.q),\(m.cell.r),\(kind)]"
    }.joined(separator: ",")
    sb += "],["
    sb += b.springs.map { "[\($0.q),\($0.r)]" }.joined(separator: ",")
    sb += "]]"
    return "\(base36(hashString(sb)))-\(base36(hashString("layout:" + sb)))"
}

/// Generate level `index` of a set (0-based), or nil if no candidate passed.
public func generate(_ o: SetOpts, _ index: Int) -> Level? {
    guard var l = gridGenerate(levelSpec(o, index)) else { return nil }
    l.layoutKey = layoutKey(l.board)
    return l
}

/// game-engine.js available(): how many Journey levels are open.
public func journeyAvailable(_ chapters: Int) -> Int { min(max(chapters, 1), 12) * 10 }

/// game-engine.js unlock(): clearing the last level of an open group opens the next ten.
public func journeyUnlock(_ chapters: Int, _ index: Int) -> Int {
    if index % 10 != 9 { return chapters }
    let next = index / 10 + 2
    return min(max(chapters, next), 12)
}

/// generate() from a set code.
public func generateCode(_ code: String, _ index: Int) -> Level? {
    guard let o = parseCode(code) else { return nil }
    return generate(o, index)
}
