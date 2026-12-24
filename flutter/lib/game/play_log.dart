// One play of a level, as it's shared when sharing is on (sharing.dart): what
// the player did, in order, each with its time. With the set, the level and
// these moves, the play can be played again. The web game records the same
// (app.js, record and sharePlay). Pure Dart.
import 'dart:convert';
import 'dart:math';

/// A random UUID, version 4.
String uuid4([Random? random]) {
  final r = random ?? Random.secure();
  final bytes = List<int>.generate(16, (_) => r.nextInt(256));
  bytes[6] = bytes[6] & 0x0f | 0x40;
  bytes[8] = bytes[8] & 0x3f | 0x80;
  final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();
  return [
    hex.substring(0, 8),
    hex.substring(8, 12),
    hex.substring(12, 16),
    hex.substring(16, 20),
    hex.substring(20),
  ].join('-');
}

class PlayLog {
  static final _watch = Stopwatch()..start();

  /// Names this play on the server, and in a rating sent after it.
  final String id;
  final int Function() _now;
  final int _from;

  /// `[ms, rope, how]` for a tap, `[ms, 'undo']` and `[ms, 'hint', rope]`.
  final List<List<Object>> moves = [];

  /// How long the play took, once it's finished.
  int ms = 0;

  /// Starts the clock: make one when the level becomes playable. [now] is a
  /// clock in milliseconds, for tests.
  PlayLog({String? id, int Function()? now})
      : id = id ?? uuid4(),
        _now = now ?? _wall,
        _from = (now ?? _wall)();

  static int _wall() => _watch.elapsedMilliseconds;

  void _add(List<Object> what) => moves.add([_now() - _from, ...what]);

  /// A tap on a rope, blocked or not. [how] is how it was made: 'touch',
  /// 'mouse', 'pen', 'keyboard', 'gamepad' or 'remote'; or 'auto' for a tap the
  /// game made itself, in auto-solve or once every rope left is free.
  void tap(int rope, String how) => _add([rope, how]);

  void undo() => _add(['undo']);

  /// A hint was shown on a rope.
  void hint(int rope) => _add(['hint', rope]);

  /// The level is solved.
  void finish() => ms = _now() - _from;

  /// The finished play as the server keeps it: which board (the set's code,
  /// the level from 1, and the generator's version), the settings that change
  /// how it plays and looks, the moves, and the result as the game scored it.
  String json({
    required String set,
    required int level,
    required int grid,
    required String speed,
    required String art,
    required int taps,
    required int par,
    required int stars,
    required bool crown,
    required bool auto,
  }) => jsonEncode({
    'v': 2, // from 2 on, blocked taps are free and an undo takes its tap back
    'set': set,
    'level': level,
    'grid': grid,
    'speed': speed,
    'art': art,
    'moves': moves,
    'taps': taps,
    'par': par,
    'stars': stars,
    'crown': crown,
    'auto': auto,
    'ms': ms,
  });
}
