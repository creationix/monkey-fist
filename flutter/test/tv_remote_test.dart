// A Google TV remote (or a gamepad's D-pad) plays a level: the arrows move a
// cursor cell by cell, Select taps the rope under it, a held arrow stops at the
// board's edge and a fresh press there moves on to the controls. Custom's
// sliders change only after Select, so arrows pass between them.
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

  testWidgets('a remote passes Custom sliders, and Select changes one', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final progress = Progress.memory();
    await tester.pumpWidget(MonkeyFistApp(progress: progress, store: LevelStore(), audio: SfxPlayer(enabled: false)));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('set-custom')));
    await tester.pumpAndSettle();
    // On a TV the options take the levels' place, from Edit set.
    await tester.tap(find.byKey(const ValueKey('custom-edit')));
    await tester.pumpAndSettle();
    final from = find.byKey(const ValueKey('custom-from')), to = find.byKey(const ValueKey('custom-to'));
    Scrollable.ensureVisible(tester.element(from), alignment: .5);
    await tester.pumpAndSettle();
    double value(Finder f) => tester.widget<Slider>(f).value;
    Rect focused() => FocusManager.instance.primaryFocus!.rect;
    // Focus From, as a remote would reach it.
    Focus.of(tester.element(from)).requestFocus();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); // makes the focus highlight show
    await tester.pump();
    Focus.of(tester.element(from)).requestFocus();
    await tester.pump();
    expect(focused().overlaps(tester.getRect(from)), isTrue);
    final fromBefore = value(from), toBefore = value(to);
    // Right moves to To beside it, changing nothing.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(focused().overlaps(tester.getRect(to)), isTrue, reason: 'moved across to To');
    expect((value(from), value(to)), (fromBefore, toBefore));
    // Select, then left and right change it; Select again finishes.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(value(to), toBefore - 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(value(to), toBefore - 2, reason: 'finished: left moves on');
    expect(focused().overlaps(tester.getRect(from)), isTrue);
    // Back finishes too, without leaving the options; and up and down go on.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape); // as Back on a remote, goBack
    await tester.pump();
    expect(find.byKey(const ValueKey('custom-from')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(focused().overlaps(tester.getRect(to)), isTrue, reason: 'Back finished changing From');
    expect(value(from), fromBefore);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(focused().overlaps(tester.getRect(to)), isFalse);
    // Back out of a slider closes the options, back to the levels and Edit set.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('custom-from')), findsNothing);
    expect(find.text('Levels 1–10'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus!.rect.overlaps(tester.getRect(find.byKey(const ValueKey('custom-edit')))), isTrue);
  });
}

Finder ring() => find.byWidgetPredicate((w) =>
    w is DecoratedBox && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).border == Border.all(color: kAccent, width: 3));
