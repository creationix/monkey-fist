// Hex geometry: axial q/r coordinates, with cell indices by offset columns.
import 'util.dart';

const List<int> hexDq = [1, 0, -1, -1, 0, 1];
const List<int> hexDr = [0, 1, 1, 0, -1, -1];

bool hexInside(int w, int h, Pt p) =>
    p.r >= 0 && p.r < h && p.q + floorDiv(p.r, 2) >= 0 && p.q + floorDiv(p.r, 2) < w;

int hexCell(Pt p, int w) => p.r * w + p.q + floorDiv(p.r, 2);

Pt hexPoint(int c, int w) {
  final r = c ~/ w;
  return Pt(c % w - r ~/ 2, r);
}

int hexReflect(int d, int axis) => ((2 * axis - d) % 6 + 6) % 6;

int hexDirIndex(int dq, int dr) {
  for (var d = 0; d < 6; d++) {
    if (hexDq[d] == dq && hexDr[d] == dr) return d;
  }
  return -1;
}
