// A board's geometry, for drawing and touch: its cells, which points are inside,
// the mirrors and springs by cell, and the way a rope's head points. The rules of
// play are the Encantis core's (generator.dart's Rules).
import 'hex.dart';
import 'util.dart';

/// Per-board lookup tables, built once per board.
class Geo {
  final bool hex;
  final int w, h;
  final List<int> mirror;
  final List<bool> spring;

  Geo(Board b)
      : hex = b.hex,
        w = b.w,
        h = b.h,
        mirror = List<int>.filled(b.w * b.h, -1),
        spring = List<bool>.filled(b.w * b.h, false) {
    for (final m in b.mirrors) {
      mirror[cell(m.cell)] = m.kind;
    }
    for (final p in b.springs) {
      spring[cell(p)] = true;
    }
  }

  int cell(Pt p) => hex ? hexCell(p, w) : p.r * w + p.q;

  bool inside(Pt p) => hex ? hexInside(w, h, p) : p.q >= 0 && p.r >= 0 && p.q < w && p.r < h;

  /// The direction a rope leaves in: its head's direction, turned by a mirror under the head.
  (int, int) direction(Path path) {
    final h = lastPt(path), p = path[path.length - 2];
    final (dq, dr) = (h.q - p.q, h.r - p.r);
    final m = mirror[cell(h)];
    if (m < 0) return (dq, dr);
    if (hex) {
      final d = hexReflect(hexDirIndex(dq, dr), m);
      return (hexDq[d], hexDr[d]);
    }
    // Square: kind 0 is '/', 1 is '\'.
    return m == 0 ? (-dr, -dq) : (dr, dq);
  }
}

extension BoardGeo on Board {
  Geo geo() => Geo(this);
}
