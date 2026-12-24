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

  late final sharing = Sharing(post: post, version: '1.3.0+412', os: 'android', osVersion: 'BP4A.251205.006');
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
  testWidgets('the switch shows whether sharing is on now, and sets the choice', (tester) async {
    bool shown() => tester.widget<SwitchListTile>(find.byKey(_share)).value;
    for (final channel in ['test', 'store']) {
      final progress = Progress.memory()..setChannel(channel);
      await _openSettings(tester, progress);
      await _show(tester, _share);
      expect(find.text('FEEDBACK'), findsOneWidget);
      expect(find.text('Share finished levels with Tim, who makes this game.'), findsOneWidget);
      expect(
        find.text('Sends the level, your moves and their timing, the score and the app’s version, with no name or account.'),
        findsOneWidget,
      );
      final test = channel == 'test';
      expect((shown(), progress.sharing.choice, progress.sharing.on), (test, null, test), reason: '$channel, before any choice');
      if (test) {
        await tester.tap(find.byKey(_share));
        await tester.pump();
        expect((shown(), progress.sharing.choice, progress.sharing.on), (false, false, false), reason: 'a tester says no');
      }
      await tester.tap(find.byKey(_share));
      await tester.pump();
      expect((shown(), progress.sharing.choice, progress.sharing.on), (true, true, true), reason: '$channel, after a yes');
      await _shot(tester, 'feedback-settings');
      await tester.tap(find.byKey(_share));
      await tester.pump();
      expect((shown(), progress.sharing.choice, progress.sharing.on), (false, false, false), reason: '$channel, after a no');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('Send feedback sends the note with the versions, and says so', (tester) async {
    final server = _Server();
    await _openSettings(tester, Progress.memory(sharing: server.sharing));
    await _show(tester, const ValueKey('settings-feedback'));
    expect(
      find.text('A bug, a level that felt wrong, an idea: Tim, who makes Monkey Fist, reads every note.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('settings-feedback')));
    await tester.pumpAndSettle();
    expect(
      find.text('Your note goes to Tim with the app’s version and your device’s system version.'),
      findsOneWidget,
    );
    FilledButton send() => tester.widget<FilledButton>(find.byKey(const ValueKey('feedback-send')));
    expect(send().onPressed, isNull, reason: 'nothing to send yet');
    expect(tester.widget<TextField>(find.byKey(const ValueKey('feedback-text'))).maxLength, 3200);

    await tester.enterText(find.byKey(const ValueKey('feedback-text')), '  Level 12 felt wrong.\n');
    await tester.pump();
    await _shot(tester, 'feedback-dialog');
    await tester.tap(find.byKey(const ValueKey('feedback-send')));
    await tester.pump();
    expect(find.text('Sending…'), findsOneWidget);
    expect(send().onPressed, isNull);
    expect(server.sent.single.$1, '/_revision/feedback');
    expect(server.sent.single.$2, {
      'text': 'Level 12 felt wrong.\n\nVersion: Android app 1.3.0+412\nDevice: BP4A.251205.006',
      'channel': 'store',
    }, reason: 'sent though sharing is off: a note is their own act');

    // Refused: the server's reason, and the note is kept to send again.
    server.answer(429, '{"error":"That’s enough notes for now."}');
    await tester.pump();
    expect(find.text('That’s enough notes for now.'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(const ValueKey('feedback-text'))).controller!.text,
      '  Level 12 felt wrong.\n',
    );
    expect(send().onPressed, isNotNull);
    await tester.tap(find.byKey(const ValueKey('feedback-send')));
    await tester.pump();
    server.answer(200, '{"id":"n1"}');
    await tester.pump();
    expect(find.text('Thanks: Tim will see it.'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('feedback-text'))).controller!.text, isEmpty);
    await _shot(tester, 'feedback-sent');
    expect(find.text('Done'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(FeedbackDialog), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('no answer from the server says so', (tester) async {
    final sharing = Sharing(post: (_, _) => throw Exception('offline'), version: '1', os: 'android', osVersion: '');
    await _openSettings(tester, Progress.memory(sharing: sharing));
    await _show(tester, const ValueKey('settings-feedback'));
    await tester.tap(find.byKey(const ValueKey('settings-feedback')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('feedback-text')), 'Hi');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('feedback-send')));
    await tester.pump();
    await tester.pump();
    expect(find.text('Couldn’t reach the server. Try again later.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a keyboard or a TV remote gets in and out of Send feedback', (tester) async {
    final server = _Server();
    await _openSettings(tester, Progress.memory(sharing: server.sharing));
    await _show(tester, const ValueKey('settings-feedback'));
    Focus.of(tester.element(find.text('Send feedback'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('feedback-text'));
    final close = find.byKey(const ValueKey('feedback-close')), send = find.byKey(const ValueKey('feedback-send'));
    expect(_focused().overlaps(tester.getRect(field)), isTrue, reason: 'ready to type');

    // Down leaves the empty field for the buttons: Cancel, as Send has nothing to send.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(_focused().overlaps(tester.getRect(close)), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(_focused().overlaps(tester.getRect(field)), isTrue);

    // With a note, Down inside the text moves the caret, and at its end moves on.
    await tester.enterText(field, 'One\nTwo');
    final text = tester.widget<TextField>(field).controller!;
    text.selection = const TextSelection.collapsed(offset: 1);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(_focused().overlaps(tester.getRect(field)), isTrue, reason: 'still in the text');
    text.selection = TextSelection.collapsed(offset: text.text.length);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(_focused().overlaps(tester.getRect(field)), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(_focused().overlaps(tester.getRect(send)), isTrue);

    // Select sends. Send is disabled meanwhile, so the focus waits on the other button.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(server.sent, hasLength(1));
    expect(_focused().overlaps(tester.getRect(close)), isTrue);
    server.answer(200, '{"id":"n1"}');
    await tester.pump();
    expect(find.text('Thanks: Tim will see it.'), findsOneWidget);
    expect(_focused().overlaps(tester.getRect(close)), isTrue);

    // Back (Escape here) closes it.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(FeedbackDialog), findsNothing);
    await tester.pumpWidget(const SizedBox());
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

    // The answer arrives after the first frame: this is a tester's copy.
    progress.setChannel('test');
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
      (1, 'J3-MONKEYFIST', 10, 9, 'normal', 'rope'),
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

  testWidgets('before a choice a test copy shares the finished level', (tester) async {
    final server = _Server();
    await finishLevel10(tester, Progress.memory(sharing: server.sharing)..setChannel('test'));
    expect((server.sent.single.$1, server.sent.single.$2['channel']), ('/_revision/sql/submit-play', 'test'));
    server.answer(200, '{}');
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
