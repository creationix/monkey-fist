// Plays generated Journey levels through the game layer: following the par plan
// earns three stars, auto-solve earns zero, undo restores the board and costs a
// tap, a hint costs one, and chapter unlocks follow game-engine.js.
import 'package:monkey_fist/core/engine.dart';
import 'package:monkey_fist/game/game_state.dart';
import 'package:test/test.dart';

GameState _start(int index, List<Sfx> heard) {
  final l = generate(journeyOpts, index)!;
  final g = GameState(l, sfx: (k, _) => heard.add(k));
  g.resize(400, 800);
  return g;
}

void _settle(GameState g, {int frames = 4000}) {
  for (var k = 0; k < frames && (g.moves.isNotEmpty || (g.auto && !g.ended) || (!g.ended && g.ropesLeft == 0)); k++) {
    g.update(1 / 60);
  }
}

void main() {
  // Square, Hex, mirrors, spinners, both.
  const levels = [0, 1, 10, 11, 25, 40, 59, 88, 104, 119];

  for (final i in levels) {
    test('level ${i + 1}: the par plan earns three stars', () {
      final heard = <Sfx>[];
      final g = _start(i, heard);
      var stars = -1;
      g.onFinish = (s) => stars = s;
      final plan = List<int>.of(g.board.plan);
      for (var k = 0; k < g.par; k++) {
        g.tap(plan[k]);
        _settle(g);
        expect(g.lost, isFalse, reason: 'step $k');
      }
      _settle(g);
      expect(g.ended, isTrue);
      expect(g.taps, g.par);
      expect(stars, 3);
      expect(heard, contains(Sfx.win));
      expect(heard, contains(Sfx.pop));
      if (g.board.springs.isNotEmpty) expect(heard, contains(Sfx.spring));
    });
  }

  test('clearing under par earns three stars, a crown and its fanfare', () {
    final l = generate(journeyOpts, 25)!;
    // A par one above the plan's, as when the generator's search missed a shorter route.
    final heard = <(Sfx, int)>[];
    final g = GameState(Level(l.board, l.par + 1, l.exact, l.layoutKey), sfx: (k, arg) => heard.add((k, arg)));
    g.resize(400, 800);
    for (final i in List<int>.of(g.board.plan)) {
      g.tap(i);
      _settle(g);
    }
    _settle(g);
    expect(g.ended, isTrue);
    expect((g.stars, g.crown), (3, true));
    expect(heard.where((h) => h.$1 == Sfx.win), [(Sfx.win, 4)]);
    final atPar = _start(25, []);
    for (final i in List<int>.of(atPar.board.plan)) {
      atPar.tap(i);
      _settle(atPar);
    }
    _settle(atPar);
    expect((atPar.stars, atPar.crown), (3, false));
  });

  test('auto-solve clears the board for zero stars', () {
    final g = _start(60, []);
    var stars = -1;
    g.onFinish = (s) => stars = s;
    g.autoSolve();
    _settle(g, frames: 20000);
    expect(g.ended, isTrue);
    expect(stars, 0);
  });

  test('undo restores the board and costs a tap; so does a hint', () {
    final g = _start(20, []);
    final before = List.of(g.paths);
    g.tap(g.board.plan[0]);
    _settle(g);
    expect(g.taps, 1);
    g.undo();
    expect(g.taps, 2);
    expect(g.undos, 2);
    expect(g.paths, before);
    g.showHint();
    expect(g.taps, 3);
    // A random way out (#22): a rope whose tap is allowed.
    expect(g.rules.tap(g.paths, g.hint), isNotNull);
  });

  test('hit-testing finds the rope under a head', () {
    final g = _start(11, []);
    for (var i = 0; i < g.paths.length; i++) {
      final head = g.screen(g.paths[i]!.last);
      expect(g.pick(head.x, head.y), i);
    }
  });

  test('chapter unlocks', () {
    expect(journeyAvailable(1), 10);
    expect(journeyUnlock(1, 8), 1);
    expect(journeyUnlock(1, 9), 2);
    expect(journeyUnlock(3, 9), 3);
    expect(journeyUnlock(11, 119), 12);
  });

  // A tester saw Hint find no route where Solve then solved the board: Hint
  // searched less far than Solve. Both now ask the core's guide, which searches
  // as far for each (encantis/tests/assist.test.cjs checks the positions a short
  // search misses). Wherever it finds a route, so does Hint.
  test('Hint finds a route wherever Solve would', () {
    var checked = 0;
    final start = _start(59, <Sfx>[]);
    for (var first = 0; first < start.paths.length; first++) {
      final moved = start.rules.tap(start.paths, first);
      if (moved == null || start.rules.guide(moved.paths, const []).solved != true) continue;
      final g = _start(59, <Sfx>[])
        ..paths = moved.paths
        ..plan = <int>[];
      g.showHint();
      expect(g.hint, isNot(-1), reason: 'after rope $first moved first');
      checked++;
    }
    expect(checked, greaterThan(0), reason: 'level 60 should have routes one tap in');
  });

  test('a knot is only a knot while no rope can move', () {
    final g = _start(59, <Sfx>[]);
    g.lost = true; // as if set while ropes were in flight
    final first = g.board.plan.first;
    g.tap(first, automatic: true);
    _settle(g);
    expect(g.lost, isFalse);
  });

  test('a remote steers a cursor as a mouse, and Select taps the rope under it', () {
    final g = _start(10, []);
    expect(g.aimShown, isFalse);
    g.steer(1, 0); // the first press shows the cursor, at the board's center
    g.steer(0, 0);
    final start = g.aim!;
    // A quick press nudges a third of a cell.
    g.steer(1, 0);
    g.steer(0, 0);
    expect(g.aim!.x - start.x, closeTo(g.scale / 3, .01));
    // Held, it waits a moment, then glides faster and faster.
    final y0 = g.aim!.y;
    g.steer(0, 1);
    for (var k = 0; k < 6; k++) {
      g.update(1 / 60);
    }
    final early = g.aim!.y - y0;
    for (var k = 0; k < 30; k++) {
      g.update(1 / 60);
    }
    final y1 = g.aim!.y;
    for (var k = 0; k < 30; k++) {
      g.update(1 / 60);
    }
    final later = g.aim!.y - y1;
    expect(early, closeTo(g.scale / 3, .01), reason: 'only the nudge so far');
    expect(later, greaterThan(y1 - y0 - g.scale / 3), reason: 'speeding up');
    // It stops at the board's edge, and says so.
    for (var k = 0; k < 600; k++) {
      g.update(1 / 60);
    }
    g.steer(0, 0);
    final (_, py, _, ph) = g.panel();
    expect(g.aim!.y, closeTo(py + ph, .01));
    expect(g.aimAtEdge(0, 1), isTrue);
    expect(g.aimAtEdge(0, -1), isFalse);
    // Over a rope, Select taps it.
    final rope = g.plan.first;
    g.aim = g.screen(g.paths[rope]![g.paths[rope]!.length ~/ 2]);
    g.update(1 / 60);
    expect(g.selected, rope);
    g.tapSelected();
    expect(g.taps, 1);
    g.hideAim();
    expect(g.selected, -1);
  });
}
