import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'game/levels.dart';
import 'game/progress.dart';
import 'ui/audio.dart';
import 'ui/desktop_window.dart';
import 'ui/focus_ring.dart';
import 'ui/home_screen.dart';
import 'ui/install_channel.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  DesktopWindow.init();
  final progress = await Progress.load();
  // Where this copy came from decides whether sharing starts on. The app
  // doesn't wait for the answer: until it comes, this counts as a store copy.
  installChannel().then(progress.setChannel);
  final audio = SfxPlayer(enabled: progress.sound);
  audio.setSetting(progress.soundLevel);
  audio.music.setSetting(progress.music);
  runApp(MonkeyFistApp(progress: progress, store: LevelStore(), audio: audio));
}

class MonkeyFistApp extends StatelessWidget {
  final Progress progress;
  final LevelStore store;
  final SfxPlayer audio;
  const MonkeyFistApp({
    super.key,
    required this.progress,
    required this.store,
    required this.audio,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: progress,
      builder: (context, _) => MaterialApp(
        title: 'Monkey Fist',
        debugShowCheckedModeBanner: false,
        theme: monkeyTheme(highContrast: progress.highContrast),
        home: HomeScreen(progress: progress, store: store, audio: audio),
        builder: (context, child) => FocusRing(child: _belowTitleBar(context, child!)),
      ),
    );
  }
}

/// On macOS the window's title bar is transparent and the app draws under it, so
/// the game's background reaches the top edge; this inset keeps the controls
/// below the window buttons.
Widget _belowTitleBar(BuildContext context, Widget child) {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return child;
  // In fullscreen there is no title bar to keep clear of.
  return ValueListenableBuilder(
    valueListenable: DesktopWindow.fullscreen,
    builder: (context, full, child) {
      final mq = MediaQuery.of(context), inset = full ? 0.0 : 28.0;
      return MediaQuery(
        data: mq.copyWith(
          padding: mq.padding.copyWith(top: mq.padding.top + inset),
          viewPadding: mq.viewPadding.copyWith(top: mq.viewPadding.top + inset),
        ),
        child: child!,
      );
    },
    child: child,
  );
}
