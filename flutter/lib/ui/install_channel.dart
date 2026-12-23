// Where this copy of the app came from: 'store' from an app store, 'test'
// installed by hand or from TestFlight. It goes with each finished level and
// each note as their `channel` (game/sharing.dart), so Tim can tell testers'
// from players'; it doesn't decide whether anything is sent. Native code
// answers on Android (MainActivity.kt, the installing package) and iOS
// (AppDelegate.swift, the provisioning profile and StoreKit's AppTransaction).
// When in doubt, 'store'.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('monkey_fist/install');

/// Asked once, at startup. [debug] and [platform] are for tests.
Future<String> installChannel({bool debug = kDebugMode, TargetPlatform? platform}) async {
  // A debug build is a developer's own.
  if (debug) return 'test';
  platform ??= defaultTargetPlatform;
  // The desktop apps have no store to ask yet.
  if (kIsWeb || (platform != TargetPlatform.android && platform != TargetPlatform.iOS)) return 'store';
  try {
    final answer = await _channel.invokeMethod<String>('channel').timeout(const Duration(seconds: 10));
    return answer == 'test' ? 'test' : 'store';
  } catch (_) {
    return 'store';
  }
}
