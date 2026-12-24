// What the app sends, and when it may (lib/game/sharing.dart): finished levels
// after a yes, or from a tester's copy until a no, which builds are testers', a
// finished level's request, and a note's text and request.
import 'dart:convert';
import 'dart:io';

import 'package:monkey_fist/game/sharing.dart';
import 'package:test/test.dart';

void main() {
  late List<(Uri, Map<String, dynamic>)> sent;
  late Reply reply;
  Sharing sharing({Post? post}) => Sharing(
    post: post ??
        (url, json) async {
          sent.add((url, jsonDecode(json) as Map<String, dynamic>));
          return reply;
        },
    version: '1.3.0+412',
    os: 'android',
    osVersion: 'BP4A.251205.006',
  );

  setUp(() {
    sent = [];
    reply = (status: 200, body: '{"id":"n1"}');
  });

  test('before a choice a test copy shares and a store copy doesn\'t, and a choice decides in both', () async {
    for (final channel in ['store', 'test']) {
      final s = sharing()..channel = channel;
      final test = channel == 'test';
      expect((s.choice, s.on), (null, test), reason: '$channel, before they choose');
      expect(s.sendPlay('id-of-a-play', '{}'), test, reason: '$channel, before they choose');
      await pumpEventQueue();
      expect(sent, hasLength(test ? 1 : 0));
      sent.clear();
      s.choice = false;
      expect(s.on, isFalse, reason: '$channel, after a no');
      expect(s.sendPlay('id-of-a-play', '{}'), isFalse, reason: '$channel, after a no');
      await pumpEventQueue();
      expect(sent, isEmpty);
      s.choice = true;
      expect(s.on, isTrue, reason: '$channel, after a yes');
      expect(s.sendPlay('id-of-a-play', '{}'), isTrue, reason: '$channel, after a yes');
      await pumpEventQueue();
      expect(sent.single.$2['channel'], channel, reason: 'where it came from only labels it');
      sent.clear();
    }
    expect(sharing().channel, 'store', reason: 'a copy that hasn\'t been told is a store copy');
  });

  test('a build is in testing only when the server\'s list has it', () async {
    Uri? asked;
    Future<bool> ask(int status, String body, {String build = '421'}) => inTesting(
      build: build,
      get: (url) async {
        asked = url;
        return (status: status, body: body);
      },
    );
    expect(await ask(200, '{"builds":[412,421]}'), isTrue);
    expect(asked, Uri.parse('https://monkey-fist.revision.site/testing.json'));
    expect(await ask(200, '{"builds":[412]}'), isFalse, reason: 'taken off the list, or never on it');
    expect(await ask(200, '{"builds":[]}'), isFalse);
    expect(await ask(200, '{"builds":[421]}', build: ''), isFalse, reason: 'a build with no number');
    expect(await ask(404, '{"builds":[421]}'), isFalse);
    expect(await ask(200, '<html>Sign in to the Wi-Fi</html>'), isFalse);
    expect(await ask(200, '{"builds":"421"}'), isFalse);
    expect(await inTesting(build: '421', get: (_) => throw const SocketException('offline')), isFalse);
  });

  test('the list the site serves is one the app can read', () async {
    final list = File('../testing.json').readAsStringSync();
    expect((jsonDecode(list) as Map)['builds'], everyElement(isA<int>()));
  });

  test('a finished level goes to submit-play with its id, build, channel and log', () async {
    final s = sharing()
      ..channel = 'test'
      ..choice = true;
    expect(s.sendPlay('0b0e8a52-3a5e-4c58-9d5f-2f6f3c1d7a10', '{"v":1}'), isTrue);
    await pumpEventQueue();
    expect(sent, hasLength(1));
    expect(sent.single.$1, Uri.parse('https://monkey-fist.revision.site/_revision/sql/submit-play'));
    expect(sent.single.$2, {
      'id': '0b0e8a52-3a5e-4c58-9d5f-2f6f3c1d7a10',
      'build': '1.3.0+412 android',
      'channel': 'test',
      'log': '{"v":1}',
    });
  });

  test('nothing is sent while sharing is off, or for a log that is too long', () async {
    final s = sharing();
    expect(s.sendPlay('id-of-a-play', '{}'), isFalse, reason: 'not chosen');
    s.choice = false;
    expect(s.sendPlay('id-of-a-play', '{}'), isFalse, reason: 'turned off');
    s.choice = true;
    expect(s.sendPlay('id-of-a-play', 'x' * 30001), isFalse, reason: 'too long');
    await pumpEventQueue();
    expect(sent, isEmpty);
    // The choice is asked just before each send.
    expect(s.sendPlay('id-of-a-play', 'x' * 30000), isTrue);
    await pumpEventQueue();
    expect(sent, hasLength(1));
  });

  test('a send that fails is lost without a word', () async {
    final s = sharing(post: (_, _) => throw const SocketException('offline'))..choice = true;
    expect(s.sendPlay('id-of-a-play', '{}'), isTrue);
    await pumpEventQueue();
    final late = sharing(post: (_, _) => Future.error(const SocketException('offline')))..choice = true;
    expect(late.sendPlay('id-of-a-play', '{}'), isTrue);
    await pumpEventQueue();
  });

  test('the build is cut to 64 characters', () {
    final s = Sharing(post: (_, _) async => reply, version: '1.3.0+${'9' * 80}', os: 'android', osVersion: '');
    expect(s.build, hasLength(64));
  });

  test('a note carries the app\'s version and the system\'s, and needs no sharing', () async {
    final s = sharing();
    expect(s.on, isFalse);
    final text = s.noteText('Level 12 felt wrong.');
    expect(text, 'Level 12 felt wrong.\n\nVersion: Android app 1.3.0+412\nDevice: BP4A.251205.006');
    expect(await s.sendFeedback(text), isNull);
    expect(sent.single.$1, Uri.parse('https://monkey-fist.revision.site/_revision/feedback'));
    expect(sent.single.$2, {'text': text, 'channel': 'store'}, reason: 'no rating and no play to name');
  });

  test('each platform is named as its players know it, and a long system version is cut', () {
    String line(String os) => Sharing(post: (_, _) async => reply, version: '1.3.0+412', os: os, osVersion: '').versionLine;
    expect(line('ios'), 'Version: iPhone or iPad app 1.3.0+412');
    expect(line('macos'), 'Version: Mac app 1.3.0+412');
    expect(line('windows'), 'Version: Windows app 1.3.0+412');
    expect(line('linux'), 'Version: Linux app 1.3.0+412');
    final long = Sharing(post: (_, _) async => reply, version: '1', os: 'linux', osVersion: 'v' * 400);
    expect(long.noteText('Hi').split('Device: ').last, 'v' * 300);
  });

  test('a rating names the set and the level, with the rating and the play', () async {
    final s = sharing()..channel = 'test';
    final text = s.ratingText(4, 'J3-MONKEYFIST', 10);
    expect(text, 'Rated 4 of 5\nSet J3-MONKEYFIST, level 10\nVersion: Android app 1.3.0+412');
    expect(await s.sendFeedback(text, rating: 4, play: 'id-of-a-play'), isNull);
    expect(sent.single.$2, {'text': text, 'rating': 4, 'play': 'id-of-a-play', 'channel': 'test'});
  });

  test('a refused note gives the server\'s reason, and no answer gives ours', () async {
    final s = sharing();
    reply = (status: 429, body: '{"error":"That\'s enough notes for now."}');
    expect(await s.sendFeedback('Hi'), 'That\'s enough notes for now.');
    reply = (status: 502, body: '<html>Bad gateway</html>');
    expect(await s.sendFeedback('Hi'), 'Couldn’t reach the server. Try again later.');
    final offline = sharing(post: (_, _) => throw const SocketException('offline'));
    expect(await offline.sendFeedback('Hi'), 'Couldn’t reach the server. Try again later.');
  });

  test('httpPost sends JSON and reads the answer', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final body = await utf8.decodeStream(request);
      request.response
        ..statusCode = 400
        ..write(jsonEncode({
          'method': request.method,
          'path': request.uri.path,
          'type': request.headers.value('content-type'),
          'body': body,
        }));
      await request.response.close();
    });
    final answer = await httpPost(Uri.parse('http://127.0.0.1:${server.port}/_revision/feedback'), '{"text":"Knot ✓"}');
    expect(answer.status, 400);
    expect(jsonDecode(answer.body), {
      'method': 'POST',
      'path': '/_revision/feedback',
      'type': 'application/json',
      'body': '{"text":"Knot ✓"}',
    });
  });
}
