// The board generator: the Encantis core the web game runs as core.wasm, here as
// C (../encantis/c, built into the app by hook/build.dart) through dart:ffi.
// encantis/web/generator.js is the same glue for the web.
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
