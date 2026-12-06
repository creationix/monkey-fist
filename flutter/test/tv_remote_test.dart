// A Google TV remote (or a gamepad's D-pad) plays a level. In mouse mode the
// arrows steer a cursor, Select taps the rope under it, and only Back leaves;
// then the board is one control among the others, and Select on it goes back.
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
    expect(game.aimShown, isFalse, reason: 'no cursor before a remote is used');

    // Select on the board starts mouse mode; steered onto a rope, Select taps it.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(game.aimShown, isTrue);
    final rope = game.plan.first;
    game.aimCell = game.paths[rope]![0];
    await tester.pump(const Duration(milliseconds: 16));
    expect(game.selected, rope);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 16));
    expect(game.taps, 1);
    expect(ring(), findsNothing, reason: 'in mouse mode the board shows the cursor');

    // Held, an arrow glides the cursor to the edge; there, more presses stay on the board.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
    for (var k = 0; k < 120; k++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
    final (px, _, _, _) = game.panel() as (double, double, double, double);
    final edge = game.aimCell;
    for (var k = 0; k < 3; k++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(FocusManager.instance.primaryFocus, board);
    expect(game.aimShown, isTrue, reason: 'locked in: only Back leaves');
    expect(game.aimCell, edge, reason: 'stopped at the edge');

    // Back leaves mouse mode, not the level: the board is ringed, one control of many.
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byType(GameScreen), findsOneWidget);
    expect(game.aimShown, isFalse);
    expect(FocusManager.instance.primaryFocus, board);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(ring(), findsOneWidget);

    // Arrows now move between the board and the controls.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump(const Duration(milliseconds: 16));
    final control = FocusManager.instance.primaryFocus!;
    expect(control, isNot(board));
    expect(control.rect.right, lessThanOrEqualTo(px), reason: 'a control left of the board');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 16));
    expect(FocusManager.instance.primaryFocus, board);
    expect(game.aimShown, isFalse);

    // And Select on the board goes back to mouse mode.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(game.aimShown, isTrue);
  });
}

Finder ring() => find.byWidgetPredicate((w) =>
    w is DecoratedBox && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).border == Border.all(color: kAccent, width: 3));
