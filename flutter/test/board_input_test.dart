// The board's touch input (lib/ui/board_input.dart): each finger on its own, so a
// hand resting on the screen never swallows a tap (issue #20).
import 'dart:ui';

import 'package:monkey_fist/ui/board_input.dart';
import 'package:test/test.dart';

void main() {
  const touch = PointerDeviceKind.touch;
  late Duration clock;
  late List<Offset> taps;
  late List<PointerDeviceKind> kinds;
  late List<double> zooms;
  late BoardInput input;
  late double zoom;

  setUp(() {
    clock = Duration.zero;
    taps = [];
    kinds = [];
    zooms = [];
    zoom = 1;
    input = BoardInput(
      size: () => const Size(400, 800),
      zoom: () => (zoom: zoom, zoomable: true),
      tap: (at, kind) {
        taps.add(at);
        kinds.add(kind);
      },
      zoomAt: (factor, at) => zooms.add(factor),
      panBy: (d) {},
      now: () => clock,
    );
  });
  void wait(int ms) => clock += Duration(milliseconds: ms);

  test('a tap lands', () {
    input.down(1, const Offset(200, 400), touch);
    wait(100);
    input.up(1, const Offset(203, 401));
    expect(taps, [const Offset(200, 400)]);
  });

  test('a finger resting at the edge does not block taps, and is no tap itself', () {
    input.down(1, const Offset(5, 500), touch); // a thumb gripping the side
    for (var i = 0; i < 3; i++) {
      wait(800);
      input.move(1, Offset(6 + i * 4, 505)); // it shifts a little
      input.down(2, Offset(200, 300 + i * 50.0), touch);
      wait(120);
      input.up(2, Offset(201, 301 + i * 50.0));
    }
    wait(3000);
    input.up(1, const Offset(14, 505));
    expect(taps, [const Offset(200, 300), const Offset(200, 350), const Offset(200, 400)]);
    expect(zooms, isEmpty);
  });

  test('a palm resting inside the board does not block taps either', () {
    input.down(1, const Offset(300, 700), touch);
    wait(1500);
    input.move(1, const Offset(320, 690)); // too long ago to start a pinch
    input.down(2, const Offset(100, 200), touch);
    wait(100);
    input.up(2, const Offset(100, 200));
    wait(2000);
    input.up(1, const Offset(320, 690));
    expect(taps, [const Offset(100, 200)]);
  });

  test('two fingers spreading together zoom, and tap nothing', () {
    input.down(1, const Offset(150, 400), touch);
    input.down(2, const Offset(250, 400), touch);
    for (var i = 1; i <= 5; i++) {
      wait(16);
      input.move(1, Offset(150 - i * 10.0, 400));
      input.move(2, Offset(250 + i * 10.0, 400));
    }
    input.up(1, const Offset(100, 400));
    input.up(2, const Offset(300, 400));
    expect(taps, isEmpty);
    expect(zooms, isNotEmpty);
    // From when it is seen to be a pinch (140 px apart) to the end (200 px).
    expect(zooms.fold(1.0, (a, b) => a * b), closeTo(200 / 140, 1e-9));
  });

  test('a drag on a zoomed board pans, and taps nothing', () {
    zoom = 2;
    input.down(1, const Offset(200, 400), touch);
    for (var i = 1; i <= 6; i++) {
      wait(16);
      input.move(1, Offset(200, 400 + i * 15.0));
    }
    input.up(1, const Offset(200, 490));
    expect(taps, isEmpty);
  });

  test('a tap says what made it, for the play\'s log', () {
    input.down(1, const Offset(200, 400), touch);
    input.up(1, const Offset(200, 400));
    input.down(2, const Offset(100, 300), PointerDeviceKind.mouse);
    input.up(2, const Offset(100, 300));
    input.down(3, const Offset(120, 300), PointerDeviceKind.stylus);
    input.up(3, const Offset(120, 300));
    expect(kinds, [touch, PointerDeviceKind.mouse, PointerDeviceKind.stylus]);
  });

  test('a long press is not a tap', () {
    input.down(1, const Offset(200, 400), touch);
    wait(2500);
    input.up(1, const Offset(200, 400));
    expect(taps, isEmpty);
  });
}
