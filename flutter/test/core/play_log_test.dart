// The play's log (lib/game/play_log.dart): its exact JSON, and what the game
// layer writes in it as a level is played: every tap with how it was made, a
// blocked one too, each undo and hint, and the game's own taps as 'auto'.
import 'dart:convert';

import 'package:monkey_fist/core/engine.dart';
import 'package:monkey_fist/game/game_state.dart';
import 'package:monkey_fist/game/play_log.dart';
import 'package:test/test.dart';

void _settle(GameState g, {int frames = 4000}) {
  for (var k = 0; k < frames && (g.moves.isNotEmpty || (g.auto && !g.ended) || (!g.ended && g.ropesLeft == 0)); k++) {
    g.update(1 / 60);
  }
}

void main() {
  test('a play id is a random UUID, version 4', () {
    final shape = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
    final ids = {for (var k = 0; k < 50; k++) uuid4()};
    expect(ids, hasLength(50));
    expect(ids.every(shape.hasMatch), isTrue);
    expect(PlayLog().id, matches(shape));
  });

  test('the log\'s JSON: a tap, a blocked tap, an undo, a hint and auto-solve\'s taps', () {
    var clock = 1000; // the level becomes playable
    final log = PlayLog(id: 'a-play', now: () => clock);
    void at(int ms) => clock = 1000 + ms;
    at(1520);
    log.tap(3, 'touch');
    at(2100);
    log.tap(7, 'remote'); // blocked: a tap all the same
    at(2800);
    log.undo();
    at(4100);
    log.hint(5);
    at(5000);
    log.tap(5, 'auto');
    log.tap(3, 'auto');
    at(61234);
    log.finish();
    expect(
      log.json(
        set: 'J3-MONKEYFIST',
        level: 12,
        grid: 9,
        speed: 'normal',
        art: 'rope',
        taps: 4,
        par: 11,
        stars: 0,
        crown: false,
        auto: true,
      ),
      '{"v":1,"set":"J3-MONKEYFIST","level":12,"grid":9,"speed":"normal","art":"rope",'
      '"moves":[[1520,3,"touch"],[2100,7,"remote"],[2800,"undo"],[4100,"hint",5],[5000,5,"auto"],[5000,3,"auto"]],'
      '"taps":4,"par":11,"stars":0,"crown":false,"auto":true,"ms":61234}',
    );
  });

  test('a level played with a blocked tap, a tap, an undo, a hint and auto-solve', () {
    var clock = 0;
    final g = GameState(generate(journeyOpts, 25)!, now: () => clock)..resize(400, 800);
    final first = g.log.id;
    final free = g.board.plan.first;
    final blocked = [
      for (var i = 0; i < g.paths.length; i++)
        if (g.rules.tap(g.paths, i) == null) i,
    ].first;

    clock = 900;
    g.tap(blocked, how: 'mouse');
    clock = 1500;
    g.tap(free);
    _settle(g);
    clock = 2500;
    g.undo();
    clock = 3000;
    g.showHint();
    final hinted = g.hint;
    clock = 3200;
    g.showHint(); // still showing: no new hint, and no tap
    expect(g.taps, 4);
    clock = 4000;
    g.autoSolve();
    clock = 9000;
    _settle(g);
    expect(g.ended, isTrue);

    final moves = g.log.moves;
    expect(moves.take(4), [
      [900, blocked, 'mouse'],
      [1500, free, 'touch'],
      [2500, 'undo'],
      [3000, 'hint', hinted],
    ]);
    final autos = moves.skip(4).toList();
    expect(autos.every((m) => m[0] == 4000 && m[2] == 'auto'), isTrue);
    expect({for (final m in autos) m[1]}, {for (var i = 0; i < g.paths.length; i++) i}, reason: 'auto-solve taps every rope');
    expect(moves.where((m) => m.last != 'auto'), hasLength(g.taps), reason: 'what the player did is what the score counts');
    expect(g.log.ms, 9000);

    final log = jsonDecode(g.log.json(
      set: journeyCode,
      level: 26,
      grid: gridVersion,
      speed: 'fast',
      art: 'tiles',
      taps: g.taps,
      par: g.par,
      stars: g.stars,
      crown: g.crown,
      auto: g.usedAuto,
    )) as Map<String, dynamic>;
    expect(log.keys, ['v', 'set', 'level', 'grid', 'speed', 'art', 'moves', 'taps', 'par', 'stars', 'crown', 'auto', 'ms']);
    expect(log['moves'], moves);
    expect((log['taps'], log['stars'], log['auto'], log['ms']), (4, 0, true, 9000));

    // Restarting begins a new play: a new id, no moves, and its own clock.
    g.restart();
    expect(g.log.id, isNot(first));
    expect(g.log.moves, isEmpty);
    clock = 9400;
    g.tap(free, how: 'gamepad');
    expect(g.log.moves, [
      [400, free, 'gamepad'],
    ]);
  });

  test('once every rope left is free, the game\'s own taps are logged as auto', () {
    final g = GameState(generate(journeyOpts, 0)!)..resize(400, 800);
    for (final i in List<int>.of(g.board.plan)) {
      g.tap(i, how: 'keyboard');
      _settle(g);
    }
    expect(g.ended, isTrue);
    final moves = g.log.moves;
    expect(moves.where((m) => m.last == 'keyboard'), hasLength(g.taps));
    expect({for (final m in moves) m[1]}, hasLength(g.paths.length), reason: 'every rope was tapped, by the player or the game');
    expect(g.usedAuto, isFalse);
  });
}
