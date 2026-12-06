// A Google TV remote (or a gamepad's D-pad) plays a level: the arrows move a
// cursor cell by cell, Select taps the rope under it, a held arrow stops at the
// board's edge and a fresh press there moves on to the controls. Custom's
// sliders let the remote go on up and down.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:monkey_fist/game/levels.dart';
import 'package:monkey_fist/main.dart';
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

    // An arrow shows the cursor; on a rope, Select taps it.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(game.aimShown, isTrue);
    final rope = game.plan.first;
    game.aimCell = game.paths[rope]![0];
    await tester.pump(const Duration(milliseconds: 16));
    expect(game.selected, rope);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 16));
    expect(game.taps, 1);
    expect(ring(), findsNothing, reason: 'the board shows its focus as the cursor');

    // Held, an arrow stops at the board's edge, and stays on the board.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
    for (var k = 0; k < 120; k++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
    expect(FocusManager.instance.primaryFocus, board);
    expect(game.canStep(-1, 0), isFalse, reason: 'at the edge');

    // A fresh press there moves on to the controls left of the board.
    final (px, _, _, _) = game.panel() as (double, double, double, double);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump(const Duration(milliseconds: 16));
    final control = FocusManager.instance.primaryFocus!;
    expect(control, isNot(board));
    expect(control.rect.right, lessThanOrEqualTo(px), reason: 'a control left of the board');
    expect(game.aimShown, isFalse, reason: 'no cursor while a control has focus');
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(ring(), findsOneWidget);

    // And right again, back to the board, with the cursor.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 16));
    expect(FocusManager.instance.primaryFocus, board);
    expect(game.aimShown, isTrue);
  });

  testWidgets('up and down leave a Custom slider; left and right change it', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final progress = Progress.memory();
    await tester.pumpWidget(MonkeyFistApp(progress: progress, store: LevelStore(), audio: SfxPlayer(enabled: false)));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('set-custom')));
    await tester.pumpAndSettle();
    final slider = find.byKey(const ValueKey('custom-levels'));
    Scrollable.ensureVisible(tester.element(slider), alignment: .5);
    await tester.pumpAndSettle();
    Focus.of(tester.element(find.descendant(of: slider, matching: find.byWidgetPredicate((_) => true)).last)).requestFocus();
    await tester.pump();
    final inSlider = FocusManager.instance.primaryFocus;
    double value() => tester.widget<Slider>(slider).value;
    final before = value();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(value(), before + 1);
    expect(FocusManager.instance.primaryFocus, inSlider);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, isNot(inSlider));
    expect(value(), before + 1);
  });
}

Finder ring() => find.byWidgetPredicate((w) =>
    w is DecoratedBox && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).border == Border.all(color: kAccent, width: 3));
