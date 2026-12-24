// Plays generated Journey levels through the game layer: following the par plan
// earns three stars, auto-solve earns zero, undo restores the board and gives
// its tap back, a blocked tap is free, a hint costs one, and chapter unlocks follow game-engine.js.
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

  test('undo is unlimited and gives its tap back; a blocked tap is free and a hint costs one', () {
    final g = _start(20, []);
    final before = List.of(g.paths);
    g.tap(g.board.plan[0]);
    _settle(g);
    expect(g.taps, 1);
    g.undo();
    expect(g.taps, 0);
    expect(g.canUndo, isFalse);
    expect(g.paths, before);
    g.tap([
      for (var i = 0; i < g.paths.length; i++)
        if (g.rules.tap(g.paths, i) == null) i,
    ].first);
    expect(g.taps, 0);
    expect(g.canUndo, isFalse, reason: 'a blocked tap leaves nothing to undo');
    g.showHint();
    for (var k = 0; k < 5; k++) {
      g.tap(g.board.plan[0]);
      _settle(g);
      expect(g.taps, 2);
      g.undo();
      expect(g.taps, 1, reason: 'the hint stays paid for');
      expect(g.paths, before);
    }
    g.showHint();
    expect(g.taps, 2);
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

  for (final level in [10, 11]) {
    test('level ${level + 1}: a remote steers a cursor cell by cell, and Select taps the rope there', () {
      final g = _start(level, []);
      expect(g.aimShown, isFalse);
      g.steer(1, 0); // the first press shows the cursor, near the board's center
      g.steer(0, 0);
      double x() => g.screen(g.aimCell!).x;
      double y() => g.screen(g.aimCell!).y;
      // A quick press moves one whole cell; on hex, up and down keep to the column.
      final x0 = x();
      g.steer(1, 0);
      g.steer(0, 0);
      expect(x() - x0, closeTo(g.scale, g.scale * .05));
      final column = x(), y0 = y();
      for (final dy in [-1, -1, 1, 1, 1, 1]) {
        g.steer(0, dy);
        g.steer(0, 0);
        expect((x() - column).abs(), lessThanOrEqualTo(g.scale * .51), reason: 'kept to the column');
      }
      expect(y(), greaterThan(y0));
      // Held, it waits 0.3 s, then steps faster and faster, and stops at the edge.
      g.steer(1, 0);
      for (var k = 0; k < 600; k++) {
        g.update(1 / 60);
      }
      g.steer(0, 0);
      final right = x();
      g.steer(-1, 0);
      final times = <double>[0];
      var t = 0.0, last = x();
      for (var k = 0; k < 600; k++) {
        g.update(1 / 60);
        t += 1 / 60;
        if (x() != last) {
          times.add(t);
          last = x();
        }
      }
      g.steer(0, 0);
      final gaps = [for (var k = 1; k < times.length; k++) times[k] - times[k - 1]];
      expect(gaps.length, greaterThanOrEqualTo(3), reason: 'crossed the board');
      expect(gaps.first, closeTo(.3, .02), reason: 'a pause before the hold repeats');
      for (var k = 2; k < gaps.length; k++) {
        expect(gaps[k], lessThanOrEqualTo(gaps[k - 1] + 1 / 60), reason: 'faster and faster');
      }
      final edge = g.aimCell;
      g.steer(-1, 0);
      g.steer(0, 0);
      expect(g.aimCell, edge, reason: 'stopped at the edge');
      expect(x(), lessThan(right));
      // On a rope's cell, Select taps it.
      final rope = g.plan.first;
      g.aimCell = g.paths[rope]![g.paths[rope]!.length ~/ 2];
      g.update(1 / 60);
      expect(g.selected, rope);
      g.tapSelected();
      expect(g.taps, 1);
      g.hideAim();
      expect(g.selected, -1);
    });
  }
}
