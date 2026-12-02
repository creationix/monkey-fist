// Fullscreen for the desktop apps, as the web game's fullscreen button: native
// code in each runner switches it (macos/Runner/MainFlutterWindow.swift and
// windows/runner/flutter_window.cpp) and reports every change, including the
// system's own controls on macOS (the green button, Ctrl+Cmd+F).
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class DesktopWindow {
  static const _channel = MethodChannel('monkey_fist/window');

  /// Whether the window fills the screen now.
  static final fullscreen = ValueNotifier(false);

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows);

  /// Listens for the native side's changes, and for F11.
  static void init() {
    if (!supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'fullscreen') fullscreen.value = call.arguments == true;
    });
    HardwareKeyboard.instance.addHandler((event) {
      if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.f11) return false;
      toggle();
      return true;
    });
  }

  static Future<void> toggle() async {
    try {
      await _channel.invokeMethod<void>('toggleFullscreen');
    } catch (_) {
      // A missing native side leaves the window as it is.
    }
  }
}

/// The web game's fullscreen button, beside Settings on the desktop apps.
class FullscreenButton extends StatelessWidget {
  const FullscreenButton({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: DesktopWindow.fullscreen,
    builder: (context, full, _) => IconButton(
      tooltip: full ? 'Exit fullscreen (F11)' : 'Fullscreen (F11)',
      onPressed: DesktopWindow.toggle,
      icon: Icon(full ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded),
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    ),
  );
}
