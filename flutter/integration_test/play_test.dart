// ignore_for_file: avoid_print -- progress lines for the person running the test.
// A play test on a real device: opens Journey levels across all twelve chapters,
// plays each by tapping rope heads in the solver's order, and records taps, par,
// stars and frame timings, with a screenshot at the start and end of each level.
// Then it exercises the tools (a blocked tap, undo, hint, restart, solve) and the
// settings. tools/playtest/web.mjs does the same with the web game, so the two
// reports and screenshot sets can be compared.
//
//   flutter drive --profile -d <device> --driver=test_driver/integration_test.dart \
//     --target=integration_test/play_test.dart
//
// Screenshots and report.json land in build/playtest/native/; each level's result
// is also printed as it finishes, so a stalled run still shows how far it got.
//
// The test also saves everything in the app's Documents/playtest/ (progress.jsonl as
// it goes, then report.json and the screenshots), so it can run without the driver
// connection: build with `flutter build ios --profile -t integration_test/play_test.dart`,
// install and launch it with `xcrun devicectl`, and copy the folder off with
// `xcrun devicectl device copy from --domain-type appDataContainer`.
// Keep the device awake and unlocked for the whole run: a locked screen stops the
// app's frames and the test stalls (iOS: Auto-Lock Never; Android: plugged in and
// `adb shell svc power stayon true`, which `svc power stayon false` undoes).
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:monkey_fist/game/game_state.dart';
import 'package:monkey_fist/game/levels.dart';
import 'package:monkey_fist/game/progress.dart';
import 'package:monkey_fist/main.dart';
import 'package:monkey_fist/ui/audio.dart';
import 'package:monkey_fist/ui/game_screen.dart';
import 'package:path_provider/path_provider.dart';

/// The levels both play tests open (1-based Journey numbers).
const levels = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 15, 20, 30, 40, 50, 60, 70, 80, 90, 100, 110, 120];

String pad(int n) => n.toString().padLeft(3, '0');

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('play test', (tester) async {
    // Android draws to a surface that takeScreenshot can't read until it's converted.
    if (Platform.isAndroid) await binding.convertFlutterSurfaceToImage();
    final out = Directory('${(await getApplicationDocumentsDirectory()).path}/playtest');
    if (out.existsSync()) out.deleteSync(recursive: true);
    out.createSync(recursive: true);
    void save(String name, List<int> bytes) => File('${out.path}/$name').writeAsBytesSync(bytes);
    void logLine(Object entry) {
      final line = jsonEncode(entry);
      print('PLAYTEST $line');
      File('${out.path}/progress.jsonl').writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
    }
    final report = <String, Object?>{};
    final frames = <FrameTiming>[];
    SchedulerBinding.instance.addTimingsCallback(frames.addAll);

    Map<String, Object?> timing() {
      final ms = frames.map((f) => f.totalSpan.inMicroseconds / 1000).toList()..sort();
      final out = <String, Object?>{
        'frames': ms.length,
        if (ms.isNotEmpty) 'p50': ms[ms.length ~/ 2],
        if (ms.isNotEmpty) 'p90': ms[(ms.length * .9).floor()],
        if (ms.isNotEmpty) 'max': ms.last,
        'over16': ms.where((t) => t > 16.7).length,
      };
      frames.clear();
      return out;
    }

    Future<void> wait(bool Function() done, {int ms = 20000}) async {
      final until = DateTime.now().add(Duration(milliseconds: ms));
      while (!done() && DateTime.now().isBefore(until)) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    Future<void> settle([int ms = 500]) async {
      final until = DateTime.now().add(Duration(milliseconds: ms));
      while (DateTime.now().isBefore(until)) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    Future<void> shot(String name) async {
      await settle(300);
      save('$name.png', await binding.takeScreenshot(name));
    }

    final progress = Progress.memory()..chapters = 12;
    final store = LevelStore();
    final audio = SfxPlayer(enabled: true);
    await tester.pumpWidget(MonkeyFistApp(progress: progress, store: store, audio: audio));
    await settle(1500);
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    report['device'] = {'width': size.width, 'height': size.height, 'dpr': tester.view.devicePixelRatio};
    await shot('000-home');

    Future<GameState> open(int number) async {
      final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
      navigator.push(MaterialPageRoute<void>(
        builder: (_) => GameScreen(index: number - 1, progress: progress, store: store, audio: audio, session: PlaySession()),
      ));
      await wait(() => find.byType(GameScreen).evaluate().isNotEmpty && (tester.state(find.byType(GameScreen)) as dynamic).game != null, ms: 60000);
      await settle(800);
      return (tester.state(find.byType(GameScreen)) as dynamic).game as GameState;
    }

    Future<void> close() async {
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await settle(600);
    }

    Future<void> tapRope(GameState game, int rope) async {
      final head = game.screen(game.paths[rope]!.last);
      await tester.tapAt(Offset(head.x, head.y));
      await settle(60);
      await wait(() => !game.moving);
    }

    final played = <Map<String, Object?>>[];
    for (final number in levels) {
      final started = DateTime.now();
      final game = await open(number);
      final load = DateTime.now().difference(started).inMilliseconds;
      frames.clear();
      final board = game.board;
      final entry = <String, Object?>{
        'level': number, 'grid': board.hex ? 'hex' : 'square', 'w': board.w, 'h': board.h,
        'ropes': game.ropesLeft, 'par': game.par, 'loadMs': load,
      };
      await shot('${pad(number)}-a-start');
      final plan = List<int>.of(board.plan);
      for (final rope in plan) {
        if (game.ended) break;
        if (game.paths[rope] == null) continue;
        await tapRope(game, rope);
      }
      await wait(() => game.ended);
      await settle(900);
      entry.addAll({'taps': game.taps, 'stars': game.stars, 'ended': game.ended, 'lost': game.lost, 'timing': timing()});
      played.add(entry);
      logLine(entry);
      await shot('${pad(number)}-b-result');
      await close();
    }
    report['levels'] = played;

    // The tools, on level 12: a blocked tap, undo, hint, restart, then solve.
    final game = await open(12);
    final tools = <String, Object?>{'par': game.par};
    // A rope the rules won't move: tapping it costs a tap and bounces it back.
    final blocked = List.generate(game.paths.length, (i) => i).where((i) => game.paths[i] != null && game.rules.tap(game.paths, i) == null);
    if (blocked.isNotEmpty) {
      await tapRope(game, blocked.first);
      tools['afterBlockedTap'] = {'taps': game.taps, 'ropesLeft': game.ropesLeft};
      await shot('900-blocked-tap');
    }
    await tapRope(game, game.board.plan.first);
    tools['afterPlanTap'] = {'taps': game.taps, 'ropesLeft': game.ropesLeft, 'undos': game.undos};
    await tester.tap(find.textContaining('Undo', findRichText: true).first);
    await settle(800);
    tools['afterUndo'] = {'taps': game.taps, 'ropesLeft': game.ropesLeft, 'undos': game.undos};
    await tester.tap(find.textContaining('Hint', findRichText: true).first);
    await settle(800);
    tools['afterHint'] = {'taps': game.taps, 'hint': game.hint};
    await shot('901-hint');
    await tester.tap(find.textContaining('Restart', findRichText: true).first);
    await settle(800);
    tools['afterRestart'] = {'taps': game.taps, 'ropesLeft': game.ropesLeft, 'undos': game.undos};
    await tester.tap(find.textContaining('Solve', findRichText: true).first);
    await settle(300);
    await wait(() => game.ended, ms: 60000);
    await settle(900);
    tools['afterSolve'] = {'taps': game.taps, 'stars': game.stars, 'ended': game.ended};
    await shot('902-solved');
    report['tools'] = tools;
    logLine({'tools': tools});
    await close();

    // Settings, from the home screen.
    await tester.tap(find.byTooltip('Settings').first);
    await settle(800);
    await shot('950-settings');
    report['ok'] = true;
    save('report.json', utf8.encode(const JsonEncoder.withIndent('  ').convert(report)));
    binding.reportData = report;
  });
}
