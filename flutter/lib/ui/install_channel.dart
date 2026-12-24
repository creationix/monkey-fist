// Where this copy of the app came from, which decides whether sharing starts on
// (game/sharing.dart) and labels what's sent: 'test' only once a check proves
// this is a test build, and 'store' for any other, or in any doubt. On iOS
// native code answers (AppDelegate.swift, the provisioning profile and
// StoreKit's AppTransaction). Android can't say: Google Play installs testers'
// and players' copies alike, and anyone can install the APKs from GitHub. So
// there the app asks the game's server whether its build is still in testing.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../game/sharing.dart';

const _channel = MethodChannel('monkey_fist/install');

/// Asked once, at startup. [debug], [platform] and [testing] are for tests.
Future<String> installChannel({
  bool debug = kDebugMode,
  TargetPlatform? platform,
  Future<bool> Function() testing = inTesting,
}) async {
  // A debug build is a developer's own.
  if (debug) return 'test';
  platform ??= defaultTargetPlatform;
  // The desktop apps have no store to ask yet.
  if (kIsWeb || (platform != TargetPlatform.android && platform != TargetPlatform.iOS)) return 'store';
  if (platform == TargetPlatform.android) return await testing() ? 'test' : 'store';
  try {
    final answer = await _channel.invokeMethod<String>('channel').timeout(const Duration(seconds: 10));
    return answer == 'test' ? 'test' : 'store';
  } catch (_) {
    return 'store';
  }
}
