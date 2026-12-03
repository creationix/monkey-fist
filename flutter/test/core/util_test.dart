import 'package:monkey_fist/core/util.dart';
import 'package:test/test.dart';

void main() {
  test('floor division', () {
    expect(floorDiv(-3, 2), -2);
    expect(floorDiv(3, 2), 1);
  });
}
