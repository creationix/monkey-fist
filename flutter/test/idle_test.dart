// Nothing moving means no frames: a phone left on a level, or on the menu after
// one, must not keep its screen redrawing.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:monkey_fist/game/game_state.dart';
import 'package:monkey_fist/game/levels.dart';
import 'package:monkey_fist/game/progress.dart';
import 'package:monkey_fist/main.dart';
import 'package:monkey_fist/ui/audio.dart';
import 'package:monkey_fist/ui/game_screen.dart';

void main() {
  testWidgets('a level draws only while something moves', (tester) async {
    await tester.pumpWidget(MonkeyFistApp(
      progress: Progress.memory(),
      store: LevelStore(),
      audio: SfxPlayer(enabled: false),
    ));
    Future<void> run(int frames) async {
      for (var k = 0; k < frames; k++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    await run(30);
    await tester.tap(find.text('2'));
    await run(30);
    final state = tester.state(find.byType(GameScreen)) as dynamic;
    for (var k = 0; k < 400 && state.game == null; k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await run(1);
    }
    await run(60);
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'waiting for a tap');

    // A tap moves its rope all the way, then the board rests again.
    final game = state.game as GameState;
    final ropes = game.ropesLeft, rope = game.plan.first;
    final at = game.screen(game.paths[rope]!.last);
    await tester.tapAt(Offset(at.x, at.y));
    await run(2);
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'the rope is moving');
    await run(240);
    expect(game.moves, isEmpty);
    expect(game.ropesLeft, ropes - 1);
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'the rope is gone');

    // Settings opened mid-move hold the game; closing them lets it finish.
    final next = game.plan.first, end = game.screen(game.paths[next]!.last);
    await tester.tapAt(Offset(end.x, end.y));
    await run(2);
    await tester.tap(find.byTooltip('Settings'));
    await run(90);
    expect(game.moves, isNotEmpty);
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'held under Settings');
    await tester.binding.handlePopRoute();
    await run(240);
    expect(game.moves, isEmpty);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a finished sound asks for no more frames', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final messenger = tester.binding.defaultBinaryMessenger;
    final folder = Directory.systemTemp.createTempSync('mf-idle');
    addTearDown(() => folder.deleteSync(recursive: true));
    const events = 'xyz.luan/audioplayers/events/';
    var played = 0;
    messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => folder.path);
    messenger.setMockMethodCallHandler(const MethodChannel('xyz.luan/audioplayers.global'), (_) async => null);
    messenger.setMockMethodCallHandler(const MethodChannel('xyz.luan/audioplayers.global/events'), (_) async => null);
    messenger.setMockMethodCallHandler(const MethodChannel('xyz.luan/audioplayers'), (call) async {
      final id = (call.arguments as Map)['playerId'] as String;
      if (call.method == 'create') {
        messenger.setMockMethodCallHandler(MethodChannel('$events$id'), (_) async => null);
      } else if (call.method == 'setSourceUrl') {
        // Ready, as the plugin says on a device; the clip's end is never told.
        messenger.handlePlatformMessage(
          '$events$id',
          const StandardMethodCodec().encodeSuccessEnvelope({'event': 'audio.onPrepared', 'value': true}),
          (_) {},
        );
      } else if (call.method == 'resume') {
        played++;
      }
      return null;
    });
    final audio = SfxPlayer();
    await tester.runAsync(() async {
      audio.play(Sfx.thud, 0);
      for (var k = 0; k < 200 && played == 0; k++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    expect(played, 1);
    expect(tester.binding.transientCallbackCount, 0);
    debugDefaultTargetPlatformOverride = null;
  });
}
