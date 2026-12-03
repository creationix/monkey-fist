import 'package:monkey_fist/core/util.dart';
import 'package:test/test.dart';

void main() {
  test('stable sort keeps equal keys in order', () {
    final a = List<(int, int)>.generate(200, (i) => (i % 7, i));
    ssort<(int, int)>(a, (x, y) => x.$1 - y.$1);
    for (var i = 1; i < a.length; i++) {
      expect(a[i - 1].$1 < a[i].$1 || (a[i - 1].$1 == a[i].$1 && a[i - 1].$2 < a[i].$2), isTrue);
    }
  });

  test('floor division', () {
    expect(floorDiv(-3, 2), -2);
    expect(floorDiv(3, 2), 1);
  });
}
