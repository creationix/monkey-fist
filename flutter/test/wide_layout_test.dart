// On wide screens the title sits left of the board and the score right of it; the
// board's panel must not run into either (seen on an iPad mini in landscape).
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:monkey_fist/game/levels.dart';
import 'package:monkey_fist/game/progress.dart';
import 'package:monkey_fist/ui/audio.dart';
import 'package:monkey_fist/ui/game_screen.dart';

void main() {
  for (final (index, size, platform) in [
    (119, const Size(1133, 744), TargetPlatform.iOS),
    (11, const Size(1133, 744), TargetPlatform.iOS),
    (99, const Size(1366, 1024), TargetPlatform.iOS),
    (5, const Size(1100, 700), TargetPlatform.macOS), // with the fullscreen button
    (119, const Size(1280, 720), TargetPlatform.windows),
  ]) {
    testWidgets('level ${index + 1} at ${size.width.toInt()}x${size.height.toInt()} on ${platform.name} keeps the board clear', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: GameScreen(
          index: index,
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
      final (px, _, pw, _) = state.game.panel() as (double, double, double, double);
      final title = tester.getRect(find.textContaining('Level ${index + 1}', findRichText: true).first);
      final score = tester.getRect(find.textContaining('ropes left').first);
      expect(title.right, lessThanOrEqualTo(px - 8), reason: 'title $title, panel left $px');
      expect(score.left, greaterThanOrEqualTo(px + pw + 8), reason: 'score $score, panel right ${px + pw}');
      final corner = find.byTooltip('Settings');
      expect(tester.getRect(corner).left, greaterThanOrEqualTo(px + pw + 8), reason: 'Settings, panel right ${px + pw}');
      final fullscreen = find.byTooltip('Fullscreen (F11)');
      expect(fullscreen.evaluate().isNotEmpty, platform != TargetPlatform.iOS);
      if (fullscreen.evaluate().isNotEmpty) {
        expect(tester.getRect(fullscreen).left, greaterThanOrEqualTo(px + pw + 8), reason: 'fullscreen, panel right ${px + pw}');
      }
    });
  }
}
