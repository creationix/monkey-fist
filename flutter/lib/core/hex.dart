// Hex boards without spinners: the compact offset kernels of hex/engine.js. Axial q/r coordinates; cell indices are offset columns.
import 'square.dart';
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

SqMirrors hexMirrors(int w, int h, List<Mirror> mirrors) {
  final m = SqMirrors.sized(w * h);
  for (final x in mirrors) {
    m.set(hexCell(x.cell, w), x.kind);
  }
  return m;
}

/// Append the cells ahead of `head` moving in direction d, to the edge; false if
/// the way out would enter a cell twice. Turning mirror cells go to `turns`.
bool _rayTrack(int w, int h, int head, int d0, SqMirrors m, List<int> out, List<int>? turns) {
  final start = out.length;
  var p = hexPoint(head, w);
  var d = d0;
  var turned = false;
  while (true) {
    p = Pt(p.q + hexDq[d], p.r + hexDr[d]);
    if (!hexInside(w, h, p)) break;
    final c = hexCell(p, w);
    final axis = m.get(c);
    out.add(c);
    if (axis >= 0) {
      final e = hexReflect(d, axis);
      if (e != d) {
        turned = true;
        if (turns != null && !containsInt(turns, c)) turns.add(c);
      }
      d = e;
      if (out.length - start > 2 * w * h) return false;
    }
  }
  return !(turned && hasDup(out, start));
}

int _exitIndex(int w, Path path, SqMirrors m) {
  final (dq, dr) = headDir(path);
  final d = hexDirIndex(dq, dr);
  final axis = m.get(hexCell(lastPt(path), w));
  return axis < 0 ? d : hexReflect(d, axis);
}

class HexBoard {
  final int w, n;
  final List<List<int>> tracks;
  final List<int> lengths, offsets, occupied, at, reach;
  int left;
  HexBoard(this.w, this.n, this.tracks, this.lengths, this.offsets, this.occupied, this.at, this.reach, this.left);

  /// Where rope i would stop: its new offset, -1 if it would leave, -2 if gone.
  int to(int i) {
    if (i < 0 || i >= n || offsets[i] < 0) return -2;
    final track = tracks[i];
    final length = lengths[i];
    var p = offsets[i] + length;
    while (p < track.length && occupied[track[p]] < 0) {
      p++;
    }
    return p == track.length ? -1 : p - length;
  }

  void place(int i, int target) {
    final from = offsets[i];
    final track = tracks[i];
    final length = lengths[i];
    if (from >= 0) {
      for (var j = from; j < from + length; j++) {
        occupied[track[j]] = -1;
      }
      left--;
    }
    if (target >= 0) {
      for (var j = target; j < target + length; j++) {
        occupied[track[j]] = i;
        at[track[j]] = j;
      }
      left++;
    }
    offsets[i] = target;
  }

  bool free() {
    for (var i = 0; i < n; i++) {
      if (offsets[i] >= 0 && to(i) != -1) return false;
    }
    return true;
  }

  List<Path?> paths() => List<Path?>.generate(n, (i) {
        if (offsets[i] < 0) return null;
        final t = tracks[i];
        return List<Pt>.generate(lengths[i], (j) => hexPoint(t[offsets[i] + j], w));
      });

  /// Optimistically let every rope use cells another could eventually vacate.
  List<int> _relaxed() {
    for (var i = 0; i < n; i++) {
      reach[i] = offsets[i];
    }
    var changed = true;
    while (changed) {
      changed = false;
      for (var i = 0; i < n; i++) {
        if (reach[i] < 0) continue;
        final track = tracks[i];
        final length = lengths[i];
        var next = reach[i];
        while (true) {
          final j = next + length;
          if (j >= track.length) {
            next = -1;
            break;
          }
          final c = track[j];
          final owner = occupied[c];
          if (owner >= 0 && reach[owner] >= 0 && (owner == i ? next : reach[owner]) <= at[c]) break;
          next++;
        }
        if (next != reach[i]) {
          reach[i] = next;
          changed = true;
        }
      }
    }
    return reach;
  }

  bool dead() {
    final r = _relaxed();
    for (var i = 0; i < n; i++) {
      if (r[i] >= 0) return true;
    }
    return false;
  }

  List<int> frozen() {
    final r = _relaxed();
    final out = <int>[];
    for (var i = 0; i < n; i++) {
      if (offsets[i] >= 0 && r[i] == offsets[i]) out.add(i);
    }
    return out;
  }
}

HexBoard? hexCompile(int w, int h, List<Mirror> mirrors, List<Path?> paths) {
  final n = paths.length;
  final area = w * h;
  final tracks = <List<int>>[];
  final lengths = List<int>.filled(n, 0);
  final offsets = List<int>.filled(n, -1);
  final occupied = List<int>.filled(area, -1);
  final at = List<int>.filled(area, 0);
  final bent = hexMirrors(w, h, mirrors);
  var left = 0;
  for (var i = 0; i < n; i++) {
    final path = paths[i];
    if (path == null) {
      tracks.add(const <int>[]);
      continue;
    }
    final track = [for (final p in path) hexCell(p, w)];
    for (var j = 0; j < track.length; j++) {
      occupied[track[j]] = i;
      at[track[j]] = j;
    }
    if (bent.size > 0) {
      if (!_rayTrack(w, h, track[track.length - 1], _exitIndex(w, path, bent), bent, track, null)) return null;
    } else {
      final (dq, dr) = headDir(path);
      var p = Pt(lastPt(path).q + dq, lastPt(path).r + dr);
      while (hexInside(w, h, p)) {
        track.add(hexCell(p, w));
        p = Pt(p.q + dq, p.r + dr);
      }
    }
    tracks.add(track);
    lengths[i] = path.length;
    offsets[i] = 0;
    left++;
  }
  return HexBoard(w, n, tracks, lengths, offsets, occupied, at, List<int>.filled(n, 0), left);
}

HexBoard hexCompileExn(int w, int h, List<Mirror> mirrors, List<Path?> paths) {
  final b = hexCompile(w, h, mirrors, paths);
  if (b == null) throw GenError("A rope's way out passes a cell twice");
  return b;
}

Replayed hexReplay(int w, int h, List<Mirror> mirrors, List<int> moves, List<Path?> paths) {
  final board = hexCompileExn(w, h, mirrors, paths);
  final events = <int>[];
  var taps = 0;
  var automatic = false;
  for (final i in moves) {
    final target = board.to(i);
    if (target == -2 || target == board.offsets[i]) return Replayed(false, taps, events, board.paths());
    if (!automatic) taps++;
    board.place(i, target);
    events.add(target < 0 ? evExit : evSlide);
    if (board.free()) automatic = true;
  }
  return Replayed(board.left == 0, taps, events, board.paths());
}

Solved hexSolve(int w, int h, List<Mirror> mirrors, List<Path?> paths, int budget, List<int> prefer) {
  final board = hexCompileExn(w, h, mirrors, paths);
  final seen = <String>{};
  final moves = <int>[];
  var nodes = 0;
  var exhausted = false;
  bool search(int pi) {
    if (board.left == 0) return true;
    final state = keyOf(board.offsets);
    if (seen.contains(state)) return false;
    nodes++;
    if (nodes > budget) {
      exhausted = true;
      return false;
    }
    seen.add(state);
    if (board.dead()) return false;
    final p0 = pi < prefer.length ? prefer[pi] : -1;
    final tries = <(int, int)>[];
    for (var i = 0; i < paths.length; i++) {
      final target = board.to(i);
      if (target != -2 && target != board.offsets[i]) tries.add((i, target));
    }
    ssort<(int, int)>(tries, (a, b) {
      if (a.$1 == p0) return -1;
      if (b.$1 == p0) return 1;
      return (a.$2 < 0 ? 0 : 1) - (b.$2 < 0 ? 0 : 1);
    });
    for (final t in tries) {
      final (i, target) = t;
      final from = board.offsets[i];
      board.place(i, target);
      moves.add(i);
      if (search(i == p0 ? pi + 1 : pi)) return true;
      board.place(i, from);
      moves.removeLast();
      if (exhausted) break;
    }
    return false;
  }

  final solved = search(0);
  return Solved(solved ? true : (exhausted ? null : false), solved ? moves : <int>[], nodes);
}
