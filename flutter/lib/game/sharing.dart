// Everything the app sends over the network, and when it may: each finished
// level while sharing is on, and the notes and ratings a person sends
// themselves. The rule for sharing is Tim's: a tester's copy sends finished
// levels until they turn it off, and says so beside Play; every other copy
// sends them only after the person says yes, with the switch in Settings.
// Pure Dart, with dart:io for the requests.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// The game's server.
const origin = 'https://monkey-fist.revision.site';

/// The version and build from pubspec.yaml (tools/release.sh sets them), which
/// flutter passes to every build.
const appVersion = String.fromEnvironment('FLUTTER_BUILD_NAME');
const appBuild = String.fromEnvironment('FLUTTER_BUILD_NUMBER');

const _unreachable = 'Couldn’t reach the server. Try again later.';

typedef Reply = ({int status, String body});

/// POSTs a JSON body and gives the answer. Tests put their own in its place.
typedef Post = Future<Reply> Function(Uri url, String json);

/// POSTs with dart:io, giving up after 10 seconds.
Future<Reply> httpPost(Uri url, String json) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  Future<Reply> exchange() async {
    final bytes = utf8.encode(json);
    final request = await client.postUrl(url);
    request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
    request.contentLength = bytes.length;
    request.add(bytes);
    final response = await request.close();
    return (status: response.statusCode, body: await utf8.decodeStream(response));
  }

  try {
    return await exchange().timeout(const Duration(seconds: 10));
  } finally {
    client.close(force: true);
  }
}

/// GETs a small file, giving up after 10 seconds.
Future<Reply> httpGet(Uri url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  Future<Reply> exchange() async {
    final response = await (await client.getUrl(url)).close();
    return (status: response.statusCode, body: await utf8.decodeStream(response));
  }

  try {
    return await exchange().timeout(const Duration(seconds: 10));
  } finally {
    client.close(force: true);
  }
}

/// Whether testing.json on the game's server lists this build as one that only
/// testers have. An Android copy can't tell by itself: Google Play installs a
/// tester's and a player's alike, and can put the very build that was tested in
/// the store. No answer, or one that makes no sense, is a no.
Future<bool> inTesting({String build = appBuild, Future<Reply> Function(Uri url) get = httpGet}) async {
  try {
    final reply = await get(Uri.parse('$origin/testing.json'));
    final number = int.parse(build);
    return reply.status == 200 && ((jsonDecode(reply.body) as Map)['builds'] as List).contains(number);
  } catch (_) {
    return false;
  }
}

class Sharing {
  /// 'test' once a check proves this is a test build (install_channel.dart asks
  /// at startup). 'store' for any other, and until that's known, so nothing is
  /// sent on a guess.
  String channel = 'store';

  /// The person's choice, from the switch in Settings: null until they make
  /// one. Progress keeps it on the device.
  bool? choice;

  /// The app's version and build, as '1.3.0+412'.
  final String version;

  /// 'android', 'ios', 'macos', 'windows' or 'linux'.
  final String os;

  /// The system's own description of its version.
  final String osVersion;
  final Post post;

  Sharing({Post? post, String? version, String? os, String? osVersion})
      : post = post ?? httpPost,
        version = version ?? '$appVersion+$appBuild',
        os = os ?? Platform.operatingSystem,
        osVersion = osVersion ?? Platform.operatingSystemVersion;

  /// Whether to send finished levels now: their choice if they've made one,
  /// and otherwise only in a tester's copy. Asked just before each send.
  bool get on => choice ?? channel == 'test';

  /// Which build a play came from, such as '1.3.0+412 android'.
  String get build => _cut('$version $os', 64);

  /// The line that tells Tim which app a note came from.
  String get versionLine =>
      'Version: ${const {'android': 'Android', 'ios': 'iPhone or iPad', 'macos': 'Mac', 'windows': 'Windows', 'linux': 'Linux'}[os] ?? os} app $version';

  /// What's sent for a note written in Settings: their words, then the app's
  /// version and the device's system version, as the dialog says.
  String noteText(String note) => '$note\n\n$versionLine\nDevice: ${_cut(osVersion, 300)}';

  /// What's sent with a rating where a chapter ends: the set and the level
  /// name the board.
  String ratingText(int rating, String set, int level) => 'Rated $rating of 5\nSet $set, level $level\n$versionLine';

  /// Sends a finished level (PlayLog.json) if sharing is on now, and says
  /// whether it did. Nothing waits for the answer: a play that doesn't arrive
  /// is lost, and the player never hears of it.
  bool sendPlay(String id, String log) {
    if (!on || log.length > 30000) return false;
    unawaited(_send('/_revision/sql/submit-play', {'id': id, 'build': build, 'channel': channel, 'log': log}));
    return true;
  }

  /// Sends a note to Tim's inbox, with a rating from 1 to 5 and the play it's
  /// about if there are any. Sending one is the person's own act, so it doesn't
  /// ask [on]. Null once it's sent; otherwise what to tell them.
  Future<String?> sendFeedback(String text, {int? rating, String? play}) async {
    final reply = await _send('/_revision/feedback', {'text': text, 'rating': ?rating, 'play': ?play, 'channel': channel});
    if (reply == null) return _unreachable;
    if (reply.status >= 200 && reply.status < 300) return null;
    try {
      final error = (jsonDecode(reply.body) as Map)['error'];
      if (error is String && error.isNotEmpty) return error;
    } catch (_) {
      // Not the server's own answer: a proxy's page, or nothing.
    }
    return _unreachable;
  }

  /// The answer, or null if there was none within 10 seconds. Never throws.
  Future<Reply?> _send(String path, Map<String, Object> body) async {
    try {
      return await post(Uri.parse('$origin$path'), jsonEncode(body)).timeout(const Duration(seconds: 10));
    } catch (_) {
      return null;
    }
  }
}

String _cut(String text, int length) => text.length > length ? text.substring(0, length) : text;
