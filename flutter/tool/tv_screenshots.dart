// The Android TV screenshots for Google Play: the real screens at a 1080p TV's
// size and density, with Android's fonts, driven by a remote's keys.
//
//   python3 tool/tv_fonts.py <flutter sdk>/bin/cache/artifacts/material_fonts DejaVuSans.ttf /tmp/fonts
//   MF_FONTS=/tmp/fonts MF_OUT=store/google-play \
//     flutter test tool/tv_screenshots.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:monkey_fist/game/game_state.dart';
import 'package:monkey_fist/game/levels.dart';
import 'package:monkey_fist/game/progress.dart';
import 'package:monkey_fist/main.dart';
import 'package:monkey_fist/ui/audio.dart';
import 'package:monkey_fist/ui/game_screen.dart';

const size = Size(1920, 1080);

/// Text that names no font is Roboto on Android, and boxes in a test.
void _robotoWhereUnnamed(RenderObject at) {
  InlineSpan named(InlineSpan span) => span is! TextSpan
      ? span
      : TextSpan(
          text: span.text,
          style: span.style?.fontFamily == null ? (span.style ?? const TextStyle()).copyWith(fontFamily: 'Roboto') : span.style,
          children: span.children?.map(named).toList(),
        );
  if (at is RenderParagraph && (at.text as TextSpan).style?.fontFamily == null) at.text = named(at.text);
  at.visitChildren(_robotoWhereUnnamed);
}

void main() {
  setUpAll(() async {
    final fonts = Platform.environment['MF_FONTS']!;
    Future<ByteData> read(String name) async => ByteData.sublistView(File('$fonts/$name').readAsBytesSync());
    final roboto = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold', 'Black', 'Light', 'Italic']) {
      roboto.addFont(read('Roboto-$weight.ttf'));
    }
    await roboto.load();
    await (FontLoader('MaterialIcons')..addFont(read('MaterialIcons-Regular.otf'))).load();
  });

  testWidgets('screenshots', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    debugDisableShadows = false;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 2;
    final progress = Progress.memory()..chapters = 12;
    final store = LevelStore(), audio = SfxPlayer(enabled: false);

    Future<void> settle([int ms = 600]) async {
      for (var t = 0; t < ms; t += 16) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    Future<void> shot(String name) async {
      await settle();
      _robotoWhereUnnamed(tester.binding.renderViews.first);
      await tester.pump();
      await tester.runAsync(() async {
        final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
        final image = await layer.toImage(Offset.zero & size);
        // Play takes no transparency, so the picture goes on black first.
        final recorder = ui.PictureRecorder();
        Canvas(recorder)
          ..drawColor(const Color(0xFF000000), BlendMode.src)
          ..drawImage(image, Offset.zero, Paint());
        final flat = await recorder.endRecording().toImage(1920, 1080);
        final png = await flat.toByteData(format: ui.ImageByteFormat.png);
        File('${Platform.environment['MF_OUT']}/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    await tester.pumpWidget(MonkeyFistApp(progress: progress, store: store, audio: audio));
    await settle();
    NavigatorState navigator() => tester.state<NavigatorState>(find.byType(Navigator).first);
    Future<GameState> open(int number) async {
      navigator().push(MaterialPageRoute<void>(builder: (_) => GameScreen(index: number - 1, progress: progress, store: store, audio: audio, session: PlaySession())));
      await settle(400);
      GameState? game() => (tester.state(find.byType(GameScreen)) as dynamic).game as GameState?;
      for (var k = 0; k < 1200 && game() == null; k++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await settle(800);
      return game()!;
    }

    Future<void> close() async {
      navigator().pop();
      await settle();
    }

    Future<void> tapRope(GameState game, int rope) async {
      final head = game.screen(game.paths[rope]!.last);
      await tester.tapAt(Offset(head.x, head.y));
      for (var k = 0; k < 400; k++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (k > 4 && !game.moving) break;
      }
    }

    /// Puts the remote's cursor on a rope that can go next.
    Future<void> aim(GameState game) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      (game as dynamic).aimCell = game.paths[game.plan.first]![0];
      await settle(200);
    }

    // The first levels, really played, so the levels screen shows some progress.
    for (var number = 1; number <= 14; number++) {
      final game = await open(number);
      for (final rope in List<int>.of(game.board.plan)) {
        if (!game.ended && game.paths[rope] != null) await tapRope(game, rope);
      }
      if (number == 14) {
        await settle(2500);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await shot('tv-5');
      } else {
        await settle(1500);
      }
      await close();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    Focus.of(tester.element(find.text('15').first)).requestFocus();
    await shot('tv-1');
    for (final (number, name) in [(15, 'tv-2'), (50, 'tv-3'), (120, 'tv-4')]) {
      final game = await open(number);
      await aim(game);
      await shot(name);
      await close();
    }
    debugDefaultTargetPlatformOverride = null;
    debugDisableShadows = true;
  }, timeout: const Timeout(Duration(minutes: 5)));
}
