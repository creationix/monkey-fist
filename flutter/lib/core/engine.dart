// game-engine.js: set codes, which levels are Hex, and generate(), which the
// Encantis core does (generator.dart).
import 'generator.dart';
import 'journey_data.dart';

export 'generator.dart' show Level, generateCode;

/// Bump when generated boards change, so saved scores no longer apply. The web
/// game's GRID_VERSION: the boards are the same.
const int gridVersion = 9;

class SetOpts {
  final bool journey;
  final String grid; // 'S', 'H' or 'M'
  final int min, max, w, h, count;
  final bool mirrors, springs, colossal;
  final String seed;
  const SetOpts({
    required this.journey,
    required this.grid,
    required this.min,
    required this.max,
    required this.w,
    required this.h,
    required this.count,
    required this.mirrors,
    required this.springs,
    required this.colossal,
    required this.seed,
  });

  /// A Custom set like this one, with some values changed and all in range.
  SetOpts edit({
    String? seed,
    String? grid,
    int? count,
    int? min,
    int? max,
    int? w,
    int? h,
    bool? mirrors,
    bool? springs,
    bool? colossal,
  }) =>
      customSet(
          seed: seed ?? this.seed,
          grid: grid ?? this.grid,
          count: count ?? this.count,
          min: min ?? this.min,
          max: max ?? this.max,
          w: w ?? this.w,
          h: h ?? this.h,
          mirrors: mirrors ?? this.mirrors,
          springs: springs ?? this.springs,
          colossal: colossal ?? this.colossal);
}

const SetOpts journeyOpts = SetOpts(
    journey: true,
    grid: 'M',
    min: 1,
    max: 100,
    w: 10,
    h: 14,
    count: 120,
    mirrors: true,
    springs: true,
    colossal: false,
    seed: 'MONKEYFIST');

const String journeyCode = 'J3-MONKEYFIST';

/// cleanSeed(): up to 12 letters and digits, or the default seed.
String cleanSeed(String seed) {
  final s = seed.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
  return s.isEmpty ? 'MONKEYFIST' : (s.length > 12 ? s.substring(0, 12) : s);
}

/// normalize(): a Custom set with every value in range. Mechanics need room to
/// turn and bounce; colossal maps allow larger grids.
SetOpts customSet({
  String seed = 'MONKEYFIST',
  String grid = 'M',
  int count = 120,
  int min = 1,
  int max = 100,
  int w = 10,
  int h = 14,
  bool mirrors = false,
  bool springs = false,
  bool colossal = false,
}) {
  final lo = mirrors || springs ? 8 : 4, hi = colossal ? 48 : 24;
  final from = min.clamp(1, 100);
  return SetOpts(
      journey: false,
      grid: const ['S', 'H', 'M'].contains(grid) ? grid : 'M',
      min: from,
      max: max.clamp(from, 100),
      w: w.clamp(lo, hi),
      h: h.clamp(lo, hi),
      count: count.clamp(1, 200),
      mirrors: mirrors,
      springs: springs,
      colossal: colossal,
      seed: cleanSeed(seed));
}

/// How many levels of a set are open: Journey opens ten per chapter, Custom all.
int setAvailable(SetOpts o, int chapters) => o.journey ? journeyAvailable(chapters) : o.count;

String setCode(SetOpts o) {
  if (o.journey) return journeyCode;
  final flags = '${o.mirrors ? 'M' : ''}${o.springs ? 'S' : ''}${o.colossal ? 'C' : ''}';
  return 'U3-${o.grid}-${o.min}-${o.max}-${o.w}-${o.h}-${o.count}-${flags.isEmpty ? 'N' : flags}-${o.seed}';
}

final RegExp _codePattern =
    RegExp(r'^U3-([SHM])-(\d{1,3})-(\d{1,3})-(\d{1,2})-(\d{1,2})-(\d{1,3})-(N|M|S|MS|C|MC|SC|MSC)-([A-Z0-9]{1,12})$');

/// parseCode: a Journey or U3 Custom set code, or null.
SetOpts? parseCode(String text) {
  final t = text.trim().toUpperCase();
  if (t == journeyCode) return journeyOpts;
  final m = _codePattern.firstMatch(t);
  if (m == null) return null;
  final min = int.parse(m[2]!), max = int.parse(m[3]!);
  final w = int.parse(m[4]!), h = int.parse(m[5]!), count = int.parse(m[6]!);
  final f = m[7]!;
  final mirrors = f.contains('M'), springs = f.contains('S'), colossal = f.contains('C');
  final lo = mirrors || springs ? 8 : 4;
  final hi = colossal ? 48 : 24;
  if (min < 1 || max > 100 || min > max || w < lo || w > hi || h < lo || h > hi || count < 1 || count > 200) {
    return null;
  }
  return SetOpts(
      journey: false,
      grid: m[1]!,
      min: min,
      max: max,
      w: w,
      h: h,
      count: count,
      mirrors: mirrors,
      springs: springs,
      colossal: colossal,
      seed: m[8]!);
}

/// Whether level index of a set is on a Hex grid (spec() in game-engine.js).
bool levelHex(SetOpts o, int index) {
  final i = index.clamp(0, o.count - 1);
  if (o.journey) return journeyHex[i];
  return o.grid == 'H' || (o.grid == 'M' && i % 2 == 1);
}

/// Level index of the set, or null if no board fits.
Level? generate(SetOpts o, int index) => generateCode(setCode(o), index);

/// game-engine.js available(): how many Journey levels are open.
int journeyAvailable(int chapters) => (chapters.clamp(1, 12)) * 10;

/// game-engine.js unlock(): clearing the last level of an open group opens the next ten.
int journeyUnlock(int chapters, int index) {
  if (index % 10 != 9) return chapters;
  final next = index ~/ 10 + 2;
  final best = chapters > next ? chapters : next;
  return best > 12 ? 12 : best;
}
