// The Encantis core the web game runs as core.wasm, here as C (../encantis/c, built
// into the app by hook/build.dart) through dart:ffi: the board generator
// (generateCode) and the rules of play (Rules). encantis/web/generator.js is the
// same glue for the web.
import 'dart:ffi';

import 'util.dart';

final class _Core extends Opaque {}

@Native<Pointer<_Core> Function()>(symbol: 'core_ffi_new', isLeaf: true)
external Pointer<_Core> _new();
@Native<Void Function(Pointer<_Core>)>(symbol: 'core_ffi_delete', isLeaf: true)
external void _delete(Pointer<_Core> p);
@Native<Int32 Function(Pointer<_Core>)>(symbol: 'core_ffi_trap', isLeaf: true)
external int _trap(Pointer<_Core> p);
@Native<Pointer<Uint8> Function(Int32)>(symbol: 'core_ffi_trap_text', isLeaf: true)
external Pointer<Uint8> _trapText(int trap);
@Native<Void Function()>(symbol: 'core_ffi_thread_end', isLeaf: true)
external void _threadEnd();
@Native<Void Function(Pointer<_Core>)>(symbol: 'core_in_reset', isLeaf: true)
external void _inReset(Pointer<_Core> p);
@Native<Void Function(Pointer<_Core>, Uint32)>(symbol: 'core_in_push', isLeaf: true)
external void _inPush(Pointer<_Core> p, int c);
@Native<Uint32 Function(Pointer<_Core>)>(symbol: 'core_out_len', isLeaf: true)
external int _outLen(Pointer<_Core> p);
@Native<Uint32 Function(Pointer<_Core>, Uint32)>(symbol: 'core_out_get', isLeaf: true)
external int _outGet(Pointer<_Core> p, int i);
// Not a leaf: a big board takes long enough that the isolate must stay able to stop for GC.
@Native<Uint32 Function(Pointer<_Core>, Uint32)>(symbol: 'core_generate')
external int _generate(Pointer<_Core> p, int index);
@Native<Uint32 Function(Pointer<_Core>, Uint32)>(symbol: 'core_tap', isLeaf: true)
external int _tap(Pointer<_Core> p, int i);
@Native<Uint32 Function(Pointer<_Core>)>(symbol: 'core_all_free', isLeaf: true)
external int _allFree(Pointer<_Core> p);
@Native<Uint32 Function(Pointer<_Core>)>(symbol: 'core_replay', isLeaf: true)
external int _replay(Pointer<_Core> p);
@Native<Void Function(Pointer<_Core>)>(symbol: 'core_frozen', isLeaf: true)
external void _frozen(Pointer<_Core> p);
@Native<Uint32 Function(Pointer<_Core>)>(symbol: 'core_knotted', isLeaf: true)
external int _knotted(Pointer<_Core> p);
@Native<Void Function(Pointer<_Core>, Uint32)>(symbol: 'core_features', isLeaf: true)
external void _features(Pointer<_Core> p, int budget);
// Not a leaf: a search can take tens of milliseconds.
@Native<Void Function(Pointer<_Core>)>(symbol: 'core_guide')
external void _guide(Pointer<_Core> p);
@Native<Void Function(Pointer<_Core>, Uint32, Uint32)>(symbol: 'core_wander')
external void _wander(Pointer<_Core> p, int seed, int steps);

class Level {
  final Board board;
  final int par;
  final bool exact;
  final String layoutKey;
  Level(this.board, this.par, this.exact, this.layoutKey);
}

/// Level index (clamped) of the set whose code is given, or null if no board fits
/// or the code is not one; for isolates, plain arguments in and a Level out.
/// Synchronous, so it stays on one thread: the core is made, used and freed,
/// and the thread let go of, all in this call.
Level? generateCode(String code, int index) {
  final p = _new();
  try {
    if (p == nullptr) throw StateError('The board generator could not start');
    // A trap is only the last call's, so each is checked before the next call.
    void check() {
      final trap = _trap(p);
      if (trap != 0) throw StateError('The board generator stopped: ${_text(_trapText(trap))}');
    }

    _inReset(p);
    for (final c in code.codeUnits) {
      _inPush(p, c); // traps if the code is longer than the core's input
      check();
    }
    final made = _generate(p, index);
    check();
    return made == 0 ? null : _decode(p);
  } finally {
    _delete(p); // (does nothing for nullptr)
    _threadEnd();
  }
}

String _text(Pointer<Uint8> s) {
  final units = <int>[];
  for (var i = 0; s[i] != 0; i++) {
    units.add(s[i]);
  }
  return String.fromCharCodes(units);
}

// The output words: the board, its par certificate and layout key (put_level in
// encantis/src/abi.ents), then the measured play, which the app doesn't use.
Level _decode(Pointer<_Core> p) {
  final n = _outLen(p);
  final out = List<int>.generate(n, (i) => _outGet(p, i).toSigned(32));
  var k = 0;
  int next() => out[k++];
  List<T> list<T>(T Function() item) => List<T>.generate(next(), (_) => item());
  final hex = next() == 1, w = next(), h = next(), par = next(), exact = next() == 1;
  final ropes = list(() => list(() => Pt(next(), next())));
  final mirrors = list(() => Mirror(Pt(next(), next()), next()));
  final springs = list(() => Pt(next(), next()));
  final plan = list(next);
  final layoutKey = String.fromCharCodes(list(next));
  final board = Board(hex: hex, w: w, h: h, ropes: ropes, mirrors: mirrors, springs: springs, plan: plan);
  return Level(board, par, exact, layoutKey);
}

/// A tap: the paths after it (null for a rope that has left), what happened
/// (evExit, evBounce or evSlide), how far the head went, and the route it took
/// (the old path, then each cell the head entered).
class Move {
  final List<Path?> paths;
  final int event;
  final int distance;
  final List<Pt> route;
  Move(this.paths, this.event, this.distance, this.route);
}

/// A route from a position: solved is true, false for a knot (no route at all),
/// or null when the search ran out first.
typedef Guide = ({bool? solved, List<int> moves});

/// The rules of play on one board, the core's (encantis/src/core.ents), as the
/// web game plays by them. Each call writes a position to the core's input, as
/// read_position in encantis/src/abi.ents reads it: the board, the ropes' paths
/// now, and a list of moves. One core serves every board of an isolate; after a
/// trap it is let go, and the next call makes a new one.
class Rules {
  final Board board;
  final List<int> _words;
  Rules(this.board) : _words = _boardWords(board);

  static Pointer<_Core> _core = nullptr;

  static List<int> _boardWords(Board b) {
    final w = <int>[b.hex ? 1 : 0, b.w, b.h, b.ropes.length];
    for (final p in b.ropes) {
      _cells(w, p);
    }
    w.add(b.mirrors.length);
    for (final m in b.mirrors) {
      w.addAll([m.cell.q, m.cell.r, m.kind]);
    }
    _cells(w, b.springs);
    return w;
  }

  static void _cells(List<int> w, List<Pt> p) {
    w.add(p.length);
    for (final c in p) {
      w.addAll([c.q, c.r]);
    }
  }

  Pointer<_Core> _position(List<Path?> paths, [List<int> moves = const []]) {
    if (_core == nullptr) {
      _core = _new();
      if (_core == nullptr) throw StateError('The rules could not start');
    }
    final w = List<int>.of(_words)..add(paths.length);
    for (final p in paths) {
      if (p == null) {
        w.add(0);
      } else {
        _cells(w, p);
      }
    }
    w
      ..add(moves.length)
      ..addAll(moves);
    _inReset(_core);
    for (final v in w) {
      _inPush(_core, v & 0xffffffff);
    }
    return _core;
  }

  // A call's result once it is known not to have trapped (after a trap, every call
  // returns 0, which would read as an answer).
  static int _checked(int result) {
    final trap = _trap(_core);
    if (trap == 0) return result.toSigned(32);
    _delete(_core);
    _core = nullptr;
    throw StateError('The rules stopped: ${_text(_trapText(trap))}');
  }

  static List<int> _out() {
    _checked(0);
    return List<int>.generate(_outLen(_core), (i) => _outGet(_core, i).toSigned(32));
  }

  /// Rope i's tap: null where it isn't allowed.
  Move? tap(List<Path?> paths, int i) {
    final event = _checked(_tap(_position(paths), i));
    if (event < 0) return null;
    final out = _out();
    var k = 0;
    List<Pt> take() => List<Pt>.generate(out[k++], (_) => Pt(out[k++], out[k++]));
    final distance = out[k++], route = take(), path = take();
    final next = List<Path?>.of(paths);
    next[i] = path.isEmpty ? null : path;
    return Move(next, event, distance, route);
  }

  /// Whether every rope left can leave with one tap: the rest plays itself.
  bool allFree(List<Path?> paths) => _checked(_allFree(_position(paths))) == 1;

  /// Whether moves, replayed from paths as the game plays them, clear the board.
  bool replay(List<int> moves, List<Path?> paths) => _checked(_replay(_position(paths, moves))) == 1;

  /// The ropes that can never move again, whatever else moves.
  List<int> frozen(List<Path?> paths) {
    _frozen(_position(paths));
    return _out();
  }

  /// Whether ropes are left and none can move.
  bool knotted(List<Path?> paths) => _checked(_knotted(_position(paths))) == 1;

  /// A route from paths, the preferred order first, searched as far for a hint
  /// as for an auto-solve (the core's budget).
  Guide guide(List<Path?> paths, List<int> prefer) {
    _guide(_position(paths, prefer));
    final out = _out();
    return (solved: out[0] == 1 ? true : out[0] == 0 ? false : null, moves: out.sublist(2));
  }

  /// A random route from paths, for hints and an auto-solve that don't give
  /// away the best one: as [guide]'s answer. The seed picks the route; [prefer]
  /// (the route the game knows) makes it quick; [steps] caps the random moves
  /// (a hint needs one), and the guide's route finishes.
  Guide wander(List<Path?> paths, List<int> prefer, int seed, {int steps = -1}) {
    _wander(_position(paths, prefer), seed, steps);
    final out = _out();
    return (solved: out[0] == 1 ? true : out[0] == 0 ? false : null, moves: out.sublist(2));
  }

  /// The cells of the mirrors and springs some rope could still reach.
  List<Pt> features(List<Path?> paths, int budget) {
    _features(_position(paths), budget);
    final m = board.mirrors;
    return [for (final i in _out()) i < m.length ? m[i].cell : board.springs[i - m.length]];
  }
}

