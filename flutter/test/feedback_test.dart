// Sharing and feedback on the screens: the switch and Send feedback in
// Settings, the notice beside Play on Levels, and the rating where a chapter
// ends. Every request goes to a stand-in for the server. Set MF_RENDER_DIR to
// keep screenshots (test fonts draw text as boxes).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:monkey_fist/game/levels.dart';
import 'package:monkey_fist/game/progress.dart';
import 'package:monkey_fist/game/sharing.dart';
import 'package:monkey_fist/main.dart';
import 'package:monkey_fist/ui/audio.dart';
import 'package:monkey_fist/ui/focus_ring.dart';
import 'package:monkey_fist/ui/game_screen.dart';
import 'package:monkey_fist/ui/install_channel.dart' as install;
import 'package:monkey_fist/ui/settings_screen.dart';
import 'package:monkey_fist/ui/theme.dart';

/// The server's stand-in: keeps each request, and answers when the test says.
class _Server {
  final sent = <(String, Map<String, dynamic>)>[];
  final _waiting = <Completer<Reply>>[];

  Future<Reply> post(Uri url, String json) {
    sent.add((url.path, jsonDecode(json) as Map<String, dynamic>));
    _waiting.add(Completer<Reply>());
    return _waiting.last.future;
  }

  void answer(int status, String body) => _waiting.removeAt(0).complete((status: status, body: body));

  late final sharing = Sharing(post: post, version: '1.3.0+412', os: 'android');
}

const _share = ValueKey('settings-share');

/// Around the whole app, so a screenshot shows dialogs too.
const _screen = ValueKey('screen');

Future<void> _shot(WidgetTester tester, String name) async {
  final dir = Platform.environment['MF_RENDER_DIR'];
  if (dir == null) return;
  await tester.pump(const Duration(milliseconds: 400));
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_screen));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<void> _openSettings(WidgetTester tester, Progress progress) async {
  final audio = SfxPlayer(enabled: false);
  addTearDown(audio.music.dispose);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _screen,
      child: MaterialApp(
        theme: monkeyTheme(),
        builder: (context, child) => FocusRing(child: child!),
        home: SettingsScreen(progress: progress, audio: audio),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _show(WidgetTester tester, Key key) async {
  await tester.scrollUntilVisible(find.byKey(key), 160, scrollable: find.byType(Scrollable).first);
  await Scrollable.ensureVisible(tester.element(find.byKey(key)), alignment: .5);
  await tester.pump();
}

Rect _focused() => FocusManager.instance.primaryFocus!.rect;

void main() {
  testWidgets('the switch is off until they turn it on', (tester) async {
    final progress = Progress.memory();
    bool shown() => tester.widget<SwitchListTile>(find.byKey(_share)).value;
    await _openSettings(tester, progress);
    await _show(tester, _share);
    expect(find.text('Share finished levels with Tim, who makes this game.'), findsOneWidget);
    expect(
      find.text('Sends the Journey level, your moves and their timing, the score and the app’s version, with no name or account.'),
      findsOneWidget,
    );
    expect((shown(), progress.sharing.choice), (false, null));
    for (final on in [true, false]) {
      await tester.tap(find.byKey(_share));
      await tester.pump();
      expect((shown(), progress.sharing.choice, progress.sharing.on), (on, on, on));
      if (on) await _shot(tester, 'feedback-settings');
    }
    await tester.pumpWidget(const SizedBox());
  });

  Future<void> open(WidgetTester tester, Sharing sharing) async {
    await _openSettings(tester, Progress.memory(sharing: sharing));
    await _show(tester, const ValueKey('settings-feedback'));
    await tester.tap(find.byKey(const ValueKey('settings-feedback')));
    await tester.pumpAndSettle();
  }

  FilledButton send(WidgetTester tester) => tester.widget<FilledButton>(find.byKey(const ValueKey('feedback-send')));

  testWidgets('Send feedback sends the answers picked, with nothing to type', (tester) async {
    final server = _Server();
    await open(tester, server.sharing);
    expect(find.byType(TextField), findsNothing);
    expect(send(tester).onPressed, isNull, reason: 'nothing picked yet');
    for (final answer in ['I like it', 'Too easy', 'Too hard', 'Too easy']) {
      await tester.tap(find.text(answer));
      await tester.pump();
    }
    await _shot(tester, 'feedback-dialog');
    await tester.tap(find.byKey(const ValueKey('feedback-send')));
    await tester.pump();
    expect(find.text('Sending…'), findsOneWidget);
    expect(send(tester).onPressed, isNull);
    expect(server.sent.single.$1, '/_revision/feedback');
    expect(server.sent.single.$2, {
      'text': 'Too hard, I like it\n\nVersion: Android app 1.3.0+412',
      'channel': 'store',
    }, reason: 'sent though sharing is off: it is their own act');

    // Refused: the server's reason, and the answers are kept to send again.
    server.answer(429, '{"error":"That’s enough notes for now."}');
    await tester.pump();
    expect(find.text('That’s enough notes for now.'), findsOneWidget);
    expect(send(tester).onPressed, isNotNull);
    await tester.tap(find.byKey(const ValueKey('feedback-send')));
    await tester.pump();
    server.answer(200, '{"id":"n1"}');
    await tester.pump();
    expect(find.text('Thanks: Tim will see it.'), findsOneWidget);
    expect(send(tester).onPressed, isNull);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(FeedbackDialog), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('no answer from the server says so', (tester) async {
    await open(tester, Sharing(post: (_, _) => throw Exception('offline'), version: '1', os: 'android'));
    await tester.tap(find.text('Too hard'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('feedback-send')));
    await tester.pump();
    await tester.pump();
    expect(find.text('Couldn’t reach the server. Try again later.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a keyboard or a TV remote picks an answer and sends it', (tester) async {
    final server = _Server();
    await open(tester, server.sharing);
    final close = find.byKey(const ValueKey('feedback-close')), button = find.byKey(const ValueKey('feedback-send'));
    expect(_focused().overlaps(tester.getRect(find.text('Too hard'))), isTrue, reason: 'ready to pick');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    for (var i = 0; i < 6 && !_focused().overlaps(tester.getRect(button)); i++) {
      await tester.sendKeyEvent(_focused().overlaps(tester.getRect(close)) ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    expect(_focused().overlaps(tester.getRect(button)), isTrue);
    // Send is disabled while it sends, so the focus waits on the other button.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(server.sent, hasLength(1));
    expect(_focused().overlaps(tester.getRect(close)), isTrue);
    server.answer(200, '{"id":"n1"}');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(FeedbackDialog), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  /// The app on its Levels screen.
  Future<void> levels(WidgetTester tester, Progress progress) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final audio = SfxPlayer(enabled: false);
    addTearDown(audio.music.dispose);
    await tester.pumpWidget(
      RepaintBoundary(
        key: _screen,
        child: MonkeyFistApp(progress: progress, store: LevelStore(), audio: audio),
      ),
    );
    await tester.pump();
  }

  testWidgets('a test build asks once whether to share, and keeps either answer', (tester) async {
    final question = find.text('Share finished levels?');
    for (final yes in [false, true]) {
      final progress = Progress.memory();
      await levels(tester, progress);
      expect(question, findsNothing, reason: 'a store copy never asks');
      // The answer about the build arrives after the first frame.
      progress.setChannel('test');
      await tester.pumpAndSettle();
      expect(question, findsOneWidget);
      expect(progress.sharing.on, isFalse, reason: 'nothing before an answer');
      await _shot(tester, 'share-question');
      expect(_focused().overlaps(tester.getRect(find.text('No thanks'))), isTrue, reason: 'for a remote');
      await tester.tap(find.byKey(ValueKey('share-$yes')));
      await tester.pumpAndSettle();
      expect((progress.sharing.choice, progress.sharing.on), (yes, yes));
      progress.save();
      await tester.pumpAndSettle();
      expect(question, findsNothing, reason: 'asked once');
      expect(find.byKey(const ValueKey('home-sharing')), yes ? findsOneWidget : findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('leaving the question without an answer is a no', (tester) async {
    final progress = Progress.memory()..setChannel('test');
    await levels(tester, progress);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Share finished levels?'), findsNothing);
    expect(progress.sharing.choice, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the privacy policy opens from Levels, inside the app', (tester) async {
    await levels(tester, Progress.memory());
    await tester.scrollUntilVisible(find.text('Privacy'), 100, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Privacy'));
    await tester.pumpAndSettle();
    // The file is read in real time, outside the test's clock.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(find.text('Privacy policy'), findsOneWidget);
    expect(find.textContaining('never asks who you are'), findsOneWidget);
    await _shot(tester, 'privacy');
    await tester.pumpWidget(const SizedBox());
  });

  test('the app has the same privacy policy as the site', () {
    expect(File('assets/privacy.md').readAsStringSync(), File('../privacy.md').readAsStringSync());
  });

  testWidgets('Levels says when finished levels are shared, and leads to the switch', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final progress = Progress.memory();
    final audio = SfxPlayer(enabled: false);
    addTearDown(audio.music.dispose);
    await tester.pumpWidget(
      RepaintBoundary(
        key: _screen,
        child: MonkeyFistApp(progress: progress, store: LevelStore(), audio: audio),
      ),
    );
    await tester.pump();
    final note = find.byKey(const ValueKey('home-sharing'));
    expect(note, findsNothing, reason: 'a store copy shares nothing until it is turned on');

    progress.sharing.choice = true;
    progress.save();
    await tester.pump();
    expect(note, findsOneWidget);
    expect(
      tester.widget<RichText>(find.descendant(of: note, matching: find.byType(RichText))).text.toPlainText(),
      'Finished levels are shared with Tim, who makes this game. Change this in Settings.',
    );

    await _shot(tester, 'feedback-home');

    // From Play, a keyboard or a remote reaches it, and Select opens Settings.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(_focused().overlaps(tester.getRect(note)), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    await _show(tester, _share);
    await tester.tap(find.byKey(_share));
    await tester.pump();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect((progress.sharing.choice, progress.sharing.on), (false, false));
    expect(note, findsNothing, reason: 'turned off');
    await tester.pumpWidget(const SizedBox());
  });

  /// Plays Journey level 10, the end of chapter 1, to its result card.
  Future<dynamic> finishLevel10(WidgetTester tester, Progress progress, {Size size = const Size(390, 844)}) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final audio = SfxPlayer(enabled: false);
    addTearDown(audio.music.dispose);
    await tester.pumpWidget(
      RepaintBoundary(
        key: _screen,
        child: MaterialApp(
          theme: monkeyTheme(),
          builder: (context, child) => FocusRing(child: child!),
          home: GameScreen(index: 9, progress: progress, store: LevelStore(), audio: audio, session: PlaySession()),
        ),
      ),
    );
    final state = tester.state(find.byType(GameScreen)) as dynamic;
    for (var k = 0; k < 400 && state.game == null; k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final game = state.game;
    for (final rope in List<int>.of(game.board.plan as List<int>)) {
      game.tap(rope, how: 'remote');
      for (var f = 0; f < 400 && (game.moves as Map).isNotEmpty; f++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }
    for (var f = 0; f < 900 && !(game.ended as bool); f++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(game.ended, isTrue);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Levels 11–20 unlocked!'), findsOneWidget);
    return game;
  }

  OutlinedButton rate(WidgetTester tester, int n) => tester.widget<OutlinedButton>(find.byKey(ValueKey('rate-$n')));
  String rateNote(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('rate-note'))).data!;

  testWidgets('where a chapter ends, the finished level is shared and a rating names it', (tester) async {
    final server = _Server();
    final game = await finishLevel10(
      tester,
      Progress.memory(sharing: server.sharing)
        ..setChannel('test')
        ..sharing.choice = true,
    );

    // The finished level went first, as sharing is on.
    final (path, play) = server.sent.single;
    expect(path, '/_revision/sql/submit-play');
    expect((play['id'], play['build'], play['channel']), (game.log.id, '1.3.0+412 android', 'test'));
    final log = jsonDecode(play['log'] as String) as Map<String, dynamic>;
    expect(
      (log['v'], log['set'], log['level'], log['grid'], log['speed'], log['art']),
      (2, 'J3-MONKEYFIST', 10, 9, 'normal', 'rope'),
    );
    expect((log['taps'], log['par'], log['stars'], log['auto']), (game.taps, game.par, game.stars, false));
    expect(log['moves'], game.log.moves);
    expect((log['moves'] as List).first, [isA<int>(), game.board.plan.first, 'remote']);
    server.answer(200, '{}');

    expect(find.text('How was this chapter?'), findsOneWidget);
    expect(rateNote(tester), 'Sends Tim your rating and this level’s number.');
    await _shot(tester, 'feedback-rating');
    await tester.ensureVisible(find.byKey(const ValueKey('rate-2')));
    await tester.tap(find.byKey(const ValueKey('rate-2')));
    await tester.pump();
    expect(rateNote(tester), 'Sending…');
    expect([for (var n = 1; n <= 5; n++) rate(tester, n).onPressed], everyElement(isNull));
    expect(server.sent.last.$1, '/_revision/feedback');
    expect(server.sent.last.$2, {
      'text': 'Rated 2 of 5\nSet J3-MONKEYFIST, level 10\nVersion: Android app 1.3.0+412',
      'rating': 2,
      'play': game.log.id,
      'channel': 'test',
    });

    // Refused: the reason, and the buttons work again.
    server.answer(429, '{"error":"That’s enough notes for now."}');
    await tester.pump();
    expect(rateNote(tester), 'That’s enough notes for now.');
    expect(rate(tester, 4).onPressed, isNotNull);

    // By remote: Select on 4 sends it, and the focus moves on to Next level
    // instead of being lost with the disabled buttons.
    Focus.of(tester.element(find.text('4'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(server.sent.last.$2['rating'], 4);
    expect(_focused().overlaps(tester.getRect(find.text('Next level →'))), isTrue);
    server.answer(200, '{"id":"n2"}');
    await tester.pump();
    expect(rateNote(tester), 'Thanks: Tim will see it.');
    expect([for (var n = 1; n <= 5; n++) rate(tester, n).onPressed], everyElement(isNull));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('before a choice a store copy shares nothing, and a rating names no play', (tester) async {
    final server = _Server();
    await finishLevel10(tester, Progress.memory(sharing: server.sharing));
    expect(server.sent, isEmpty);
    await tester.ensureVisible(find.byKey(const ValueKey('rate-5')));
    await tester.tap(find.byKey(const ValueKey('rate-5')));
    await tester.pump();
    expect(server.sent.single.$1, '/_revision/feedback');
    expect(server.sent.single.$2, {
      'text': 'Rated 5 of 5\nSet J3-MONKEYFIST, level 10\nVersion: Android app 1.3.0+412',
      'rating': 5,
      'channel': 'store',
    });
    server.answer(200, '{"id":"n3"}');
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the result card with a rating fits a phone held sideways, by scrolling', (tester) async {
    final server = _Server();
    await finishLevel10(tester, Progress.memory(sharing: server.sharing), size: const Size(740, 360));
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(const ValueKey('rate-3')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('rate-3')));
    await tester.pump();
    expect(server.sent.single.$2['rating'], 3);
    server.answer(200, '{"id":"n4"}');
    await tester.pump();
    await _shot(tester, 'feedback-rating-wide');
    await tester.pumpWidget(const SizedBox());
  });

  // A plain test: the platform's answer comes in real time.
  test('where the app came from: a debug build is a test copy, and doubt is a store copy', () async {
    const channel = MethodChannel('monkey_fist/install');
    final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    String? answer = 'test';
    var asked = 0, listed = false, askedServer = 0;
    Future<String> installChannel({required bool debug, required TargetPlatform platform}) => install.installChannel(
      debug: debug,
      platform: platform,
      testing: () async {
        askedServer++;
        return listed;
      },
    );
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked++;
      if (answer == null) throw PlatformException(code: 'install');
      return answer;
    });
    expect(await installChannel(debug: true, platform: TargetPlatform.android), 'test');
    expect(await installChannel(debug: false, platform: TargetPlatform.macOS), 'store');
    expect(await installChannel(debug: false, platform: TargetPlatform.windows), 'store');
    expect(asked, 0, reason: 'the desktop apps don\'t ask');
    expect(await installChannel(debug: false, platform: TargetPlatform.iOS), 'test');
    expect(askedServer, 0, reason: 'only Android has to ask');
    answer = 'store';
    listed = true;
    expect(await installChannel(debug: false, platform: TargetPlatform.iOS), 'store', reason: 'iOS knows by itself');
    expect(await installChannel(debug: false, platform: TargetPlatform.android), 'test', reason: 'a build in testing');
    expect((asked, askedServer), (2, 1), reason: 'Android asks only the server');
    listed = false;
    expect(await installChannel(debug: false, platform: TargetPlatform.android), 'store');
    answer = 'something else';
    expect(await installChannel(debug: false, platform: TargetPlatform.iOS), 'store');
    answer = null;
    expect(await installChannel(debug: false, platform: TargetPlatform.iOS), 'store');
    messenger.setMockMethodCallHandler(channel, null);
    expect(await installChannel(debug: false, platform: TargetPlatform.iOS), 'store', reason: 'no native side');
  });
}
