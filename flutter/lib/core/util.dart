// Shared board types, floor division for Hex cells, and what a tap does. Pure
// Dart: no Flutter imports.

/// A cell. Square boards read q as x and r as y; Hex boards use axial q/r.
class Pt {
  final int q;
  final int r;
  const Pt(this.q, this.r);
  @override
  bool operator ==(Object other) => other is Pt && other.q == q && other.r == r;
  @override
  int get hashCode => (q + 4096) * 8192 + r + 4096;
  @override
  String toString() => '($q,$r)';
}

typedef Path = List<Pt>;

/// A fixed two-sided mirror. Square: kind 0 is '/', 1 is '\'. Hex: kind is the axis (0-2).
class Mirror {
  final Pt cell;
  final int kind;
  const Mirror(this.cell, this.kind);
}

class Board {
  final bool hex;
  final int w;
  final int h;
  final List<Path> ropes;
  final List<Mirror> mirrors;
  final List<Pt> springs;
  List<int> plan;
  Board({
    required this.hex,
    required this.w,
    required this.h,
    required this.ropes,
    required this.mirrors,
    required this.springs,
    required this.plan,
  });
  Board withSprings(List<Pt> springs, List<int> plan) =>
      Board(hex: hex, w: w, h: h, ropes: ropes, mirrors: mirrors, springs: springs, plan: plan);
  Board withPlan(List<int> plan) =>
      Board(hex: hex, w: w, h: h, ropes: ropes, mirrors: mirrors, springs: springs, plan: plan);
}

List<Path?> somePaths(List<Path> ropes) => List<Path?>.of(ropes);

bool allGone(List<Path?> paths) {
  for (final p in paths) {
    if (p != null) return false;
  }
  return true;
}

Pt lastPt(Path p) => p[p.length - 1];

/// Math.floor(a / b) for b > 0.
int floorDiv(int a, int b) => a >= 0 ? a ~/ b : -((-a + b - 1) ~/ b);

/// What a tap does: the rope leaves, bounces off a spring, or slides.
const int evExit = 0;
const int evBounce = 1;
const int evSlide = 2;
