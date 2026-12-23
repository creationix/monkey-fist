import 'dart:math' as math;
import 'dart:ui' show Offset, PointerDeviceKind, Size;

/// Each contact on the board on its own, as the web's input.js does: a hand
/// resting on the screen must never own the next finger's tap. Flutter's own
/// tap and scale recognizers treat all fingers as one gesture, so with a finger
/// down at the edge a tap elsewhere became part of a pinch and was lost.
class BoardInput {
  BoardInput({
    required this.size,
    required this.zoom,
    required this.tap,
    required this.zoomAt,
    required this.panBy,
    this.now,
  });

  /// The board area's size, for the edges where a gripping hand rests.
  final Size Function() size;

  /// The camera's zoom (1 is Fit), and whether pinching can change it.
  final ({double zoom, bool zoomable}) Function() zoom;

  /// A tap, and what made it (a finger, a mouse, a pen).
  final void Function(Offset at, PointerDeviceKind kind) tap;
  final void Function(double factor, Offset focus) zoomAt;
  final void Function(Offset delta) panBy;
  final Duration Function()? now;

  final _contacts = <int, _Contact>{};
  List<int>? _pinch; // the two contacts pinching
  int? _pan; // the contact panning
  final _clock = Stopwatch()..start();

  Duration get _now => now?.call() ?? _clock.elapsed;

  int get contacts => _contacts.length;

  void down(int id, Offset at, PointerDeviceKind kind) {
    final s = size(), touch = kind == PointerDeviceKind.touch;
    const e = 18.0;
    _contacts[id] = _Contact(
      at,
      _now,
      kind,
      edge:
          touch &&
          (at.dx < e ||
              at.dy < e ||
              at.dx > s.width - e ||
              at.dy > s.height - e),
    );
  }

  bool _eligible(_Contact c) =>
      c.touch &&
      !c.edge &&
      (c.mode == _Mode.tap || c.mode == _Mode.pan) &&
      _now - c.time < const Duration(milliseconds: 1000);

  void move(int id, Offset at) {
    final c = _contacts[id];
    if (c == null) return;
    final last = c.at;
    c.at = at;
    c.moved = math.max(c.moved, (at - c.start).distance);
    if (c.mode == _Mode.spent) return;
    final pinch = _pinch;
    if (pinch != null) {
      if (!pinch.contains(id)) return;
      final other = _contacts[pinch.first == id ? pinch.last : pinch.first]!;
      final before = (last - other.at).distance,
          after = (at - other.at).distance;
      // Zoom about the midpoint, and move with it.
      final midBefore = (last + other.at) / 2, midAfter = (at + other.at) / 2;
      if (before > 1) zoomAt(after / before, midAfter);
      panBy(midAfter - midBefore);
      return;
    }
    final cam = zoom();
    if (cam.zoomable && _eligible(c) && c.moved >= 12) {
      for (final MapEntry(key: otherId, value: o) in _contacts.entries) {
        if (otherId == id || !_eligible(o) || o.moved < 12) continue;
        if ((c.time - o.time).abs() > const Duration(milliseconds: 350) ||
            (c.start - o.start).distance < 48) {
          continue;
        }
        final changed =
            ((c.at - o.at).distance - (c.start - o.start).distance).abs() >=
                16 ||
            ((c.at + o.at) / 2 - (c.start + o.start) / 2).distance >= 24;
        if (changed) {
          _pinch = [id, otherId];
          _pan = null;
          c.mode = o.mode = _Mode.pinch;
          return;
        }
      }
    }
    // At Fit there's nothing to pan, so a shaky tap is never taken for a pan, and
    // a gripping hand at the edge never moves the camera.
    if (cam.zoom <= 1 ||
        c.edge ||
        (_now - c.time > const Duration(milliseconds: 1000) &&
            c.mode != _Mode.pan)) {
      return;
    }
    if (_pan == null && c.moved > (c.touch ? 30 : 8)) {
      _pan = id;
      c.mode = _Mode.pan;
      return;
    }
    if (_pan == id) panBy(at - last);
  }

  void cancel(int id) {
    if (_pinch?.contains(id) ?? false) {
      for (final peer in _pinch!) {
        _contacts[peer]?.mode = _Mode.spent;
      }
      _pinch = null;
    }
    if (_pan == id) _pan = null;
    _contacts.remove(id);
  }

  void up(int id, Offset at) {
    final c = _contacts[id];
    if (c == null) return;
    c.moved = math.max(c.moved, (at - c.start).distance);
    final held = _now - c.time;
    // Judged by how long and how far, never by contact size, which varies by device.
    final accept =
        c.mode == _Mode.tap &&
        held < const Duration(milliseconds: 2000) &&
        !(c.edge && held > const Duration(milliseconds: 500)) &&
        c.moved <= (c.touch ? 42 : 7);
    cancel(id);
    if (accept) tap(c.start, c.kind);
  }

  void reset() {
    _contacts.clear();
    _pinch = null;
    _pan = null;
  }
}

enum _Mode { tap, pan, pinch, spent }

class _Contact {
  _Contact(this.start, this.time, this.kind, {required this.edge})
    : at = start;
  final Offset start;
  final Duration time;
  final PointerDeviceKind kind;
  final bool edge;
  bool get touch => kind == PointerDeviceKind.touch;
  Offset at;
  double moved = 0;
  _Mode mode = _Mode.tap;
}
