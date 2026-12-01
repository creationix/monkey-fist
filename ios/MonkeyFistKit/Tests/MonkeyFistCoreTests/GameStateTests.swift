// Plays generated Journey levels through the game layer: following the par plan
// earns three stars, auto-solve earns zero, undo restores the board and costs a
// tap, a hint costs two, and chapter unlocks follow game-engine.js.
import Testing
import MonkeyFistCore
import MonkeyFistGame

private final class Heard { var sfx: [Sfx] = [] }

private func start(_ index: Int, _ heard: Heard = Heard()) -> GameState {
    let l = generate(journeyOpts, index)!
    let g = GameState(l) { k, _ in heard.sfx.append(k) }
    g.resize(400, 800)
    return g
}

private func settle(_ g: GameState, frames: Int = 4000) {
    var k = 0
    while k < frames && (g.moving || (g.auto && !g.ended) || (!g.ended && g.ropesLeft == 0)) {
        g.update(1.0 / 60)
        k += 1
    }
}

@Suite("Game layer")
struct GameStateTests {
    // Square, Hex, mirrors, spinners, both.
    @Test("the par plan earns three stars", arguments: [0, 1, 10, 11, 25, 40, 59, 88, 104, 119])
    func parPlan(_ i: Int) {
        let heard = Heard()
        let g = start(i, heard)
        var stars = -1
        g.onFinish = { stars = $0 }
        let plan = g.board.plan
        for k in 0..<g.par {
            g.tap(plan[k])
            settle(g)
            #expect(!g.lost, "step \(k)")
        }
        settle(g)
        #expect(g.ended)
        #expect(g.taps == g.par)
        #expect(stars == 3)
        #expect(heard.sfx.contains(.win))
        #expect(heard.sfx.contains(.pop))
        if !g.board.springs.isEmpty { #expect(heard.sfx.contains(.spring)) }
    }

    @Test func autoSolveGivesZeroStars() {
        let g = start(60)
        var stars = -1
        g.onFinish = { stars = $0 }
        g.autoSolve()
        settle(g, frames: 20000)
        #expect(g.ended)
        #expect(stars == 0)
    }

    @Test func undoAndHintCost() {
        let g = start(20)
        let before = g.paths
        g.tap(g.board.plan[0])
        settle(g)
        #expect(g.taps == 1)
        g.undo()
        #expect(g.taps == 2)
        #expect(g.undos == 2)
        #expect(g.paths == before)
        g.showHint()
        #expect(g.taps == 4)
        #expect(g.hint == g.plan[0])
    }

    @Test func hitTestingFindsHeads() {
        let g = start(11)
        for i in g.paths.indices {
            let path = g.paths[i]!
            let head = g.screen(path[path.count - 1])
            #expect(g.pick(head.x, head.y) == i)
        }
    }

    @Test func chapterUnlocks() {
        #expect(journeyAvailable(1) == 10)
        #expect(journeyUnlock(1, 8) == 1)
        #expect(journeyUnlock(1, 9) == 2)
        #expect(journeyUnlock(3, 9) == 3)
        #expect(journeyUnlock(11, 119) == 12)
    }
}
