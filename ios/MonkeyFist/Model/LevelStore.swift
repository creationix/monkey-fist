// Generates levels of any set off the main thread and keeps the ones already
// woven, so replays and "next level" are instant. Each level is generated in
// its own task; the next level is prefetched while one is played.
import Foundation
import MonkeyFistCore

@MainActor final class LevelStore {
    private var cache: [String: Task<Level?, Never>] = [:]

    func level(_ code: String, _ index: Int) async -> Level? {
        await task(code, index).value
    }

    /// Start weaving a level in the background without waiting for it.
    func prefetch(_ code: String, _ index: Int) {
        guard let o = parseCode(code), index >= 0, index < o.count else { return }
        _ = task(code, index)
    }

    private func task(_ code: String, _ index: Int) -> Task<Level?, Never> {
        let key = "\(code)/\(index)"
        if let t = cache[key] { return t }
        let t = Task.detached(priority: .userInitiated) { generateCode(code, index) }
        cache[key] = t
        if cache.count > 40, let old = cache.keys.first(where: { $0 != key }) { cache[old] = nil }
        return t
    }
}
