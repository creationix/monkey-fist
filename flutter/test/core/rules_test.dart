// The rules of play through dart:ffi (lib/core/generator.dart's Rules): the
// core's own, which encantis/tests/rules.test.cjs checks against the web game's
// JavaScript rules call by call. Here, that the Dart glue carries positions and
// answers both ways: every Journey level plays out by its plan, tap by tap.
import 'package:monkey_fist/core/engine.dart';
import 'package:monkey_fist/core/generator.dart';
import 'package:monkey_fist/core/util.dart';
import 'package:test/test.dart';

void main() {
  test('every Journey level clears by its plan, tap by tap and replayed', () {
    for (var index = 0; index < 120; index += 7) {
      final level = generate(journeyOpts, index)!, board = level.board, rules = Rules(board);
      final start = somePaths(board.ropes);
      expect(rules.replay(board.plan, start), isTrue, reason: 'level ${index + 1}');
      expect(rules.knotted(start), isFalse);
      final g = rules.guide(start, board.plan);
      expect(g.solved, isTrue);
      expect(g.moves, board.plan, reason: 'a plan that clears the board is kept');
      var paths = start;
      final events = <int>{};
      for (final i in board.plan) {
        if (paths[i] == null) continue;
        final m = rules.tap(paths, i);
        expect(m, isNotNull, reason: 'level ${index + 1}, rope $i');
        expect(m!.route.take(paths[i]!.length), paths[i], reason: 'a route starts with the old path');
        events.add(m.event);
        paths = m.paths;
      }
      expect(allGone(paths), isTrue, reason: 'level ${index + 1}');
      expect(events, contains(evExit));
    }
  });

  test('a tap that is not allowed, a knot and frozen ropes', () {
    // Two ropes on one row, heads facing: neither can move.
    final board = Board(hex: false, w: 4, h: 1, ropes: [
      [Pt(0, 0), Pt(1, 0)],
      [Pt(3, 0), Pt(2, 0)],
    ], mirrors: const [], springs: const [], plan: const []);
    final rules = Rules(board), paths = somePaths(board.ropes);
    expect(rules.tap(paths, 0), isNull);
    expect(rules.knotted(paths), isTrue);
    expect(rules.frozen(paths), [0, 1]);
    expect(rules.allFree(paths), isFalse);
    expect(rules.guide(paths, const []).solved, isFalse);
  });

  test('features in reach are cells of the board', () {
    final level = generate(journeyOpts, 59)!, rules = Rules(level.board);
    final cells = {for (final m in level.board.mirrors) m.cell, ...level.board.springs};
    final reach = rules.features(somePaths(level.board.ropes), 10000);
    expect(reach, isNotEmpty);
    expect(cells.containsAll(reach), isTrue);
  });
}
