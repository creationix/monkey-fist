// A Google TV remote (or a gamepad's D-pad) plays a level: the arrows choose a
// rope, Select taps it, an arrow with no rope that way moves on to the controls,
// and the focus ring follows what's focused there.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:monkey_fist/game/levels.dart';
import 'package:monkey_fist/game/progress.dart';
import 'package:monkey_fist/ui/audio.dart';
import 'package:monkey_fist/ui/focus_ring.dart';
import 'package:monkey_fist/ui/game_screen.dart';
import 'package:monkey_fist/ui/theme.dart';

void main() {
  test('a held arrow steps faster and faster, to a floor', () {
    final steps = [for (var k = 0; k < 30; k++) holdStep(k).inMilliseconds];
    expect(steps.first, 350);
    for (var k = 1; k < steps.length; k++) {
      expect(steps[k], lessThanOrEqualTo(steps[k - 1]));
    }
    expect(steps.last, 70);
  });

  testWidgets('a remote plays the board and reaches the controls', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(1920, 1080); // a 1080p TV, at xhdpi
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => FocusRing(child: child!),
      home: GameScreen(
        index: 10,
        progress: Progress.memory()..chapters = 12,
        store: LevelStore(),
        audio: SfxPlayer(enabled: false),
        session: PlaySession(),
      ),
    ));
    final state = tester.state(find.byType(GameScreen)) as dynamic;
    for (var k = 0; k < 400 && state.game == null; k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 500));
    final game = state.game;
    final board = FocusManager.instance.primaryFocus!;
    expect(game.selected, -1, reason: 'nothing glows before a key is pressed');

    // The first arrow chooses a rope; Select taps it.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(game.selected, greaterThanOrEqualTo(0));
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 16));
    expect(game.taps, 1);
    expect(ring(), findsNothing, reason: 'the board shows its focus as the chosen rope');

    // Held, an arrow never carries off the board.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
    for (var k = 0; k < 60; k++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
    expect(FocusManager.instance.primaryFocus, board);

    // Left past the last rope that way, focus moves to the controls left of the board.
    final (px, _, _, _) = game.panel() as (double, double, double, double);
    for (var k = 0; k < 40 && FocusManager.instance.primaryFocus == board; k++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump(const Duration(milliseconds: 16));
    }
    final control = FocusManager.instance.primaryFocus!;
    expect(control, isNot(board));
    expect(control.rect.right, lessThanOrEqualTo(px), reason: 'a control left of the board');
    expect(game.selected, -1, reason: 'no rope glows while a control has focus');
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(ring(), findsOneWidget);

    // And right again, back to the board.
    for (var k = 0; k < 4 && FocusManager.instance.primaryFocus != board; k++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(FocusManager.instance.primaryFocus, board);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(game.selected, greaterThanOrEqualTo(0));
  });
}

Finder ring() => find.byWidgetPredicate((w) =>
    w is DecoratedBox && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).border == Border.all(color: kAccent, width: 3));
