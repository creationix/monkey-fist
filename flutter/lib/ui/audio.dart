// Plays the synthesized effects. Clips are rendered once (lib/game/sounds.dart),
// written to the temporary directory and played from a small pool of players,
// rate-limited per effect as sounds.js does. Audio failures never reach the game.
// On Windows, where a media player starts each clip late, clips go to the
// runner's XAudio2 voices instead (windows/runner/flutter_window.cpp, Effects)
// and play at once.
//
// As sounds.js draws each effect fresh, clips vary: pops, reflections and the
// fanfare follow the music's chord (a new song every level, a new chord every bar
// while music plays), and effects with random parts have a few takes, one picked
// at random each time.
import 'dart:io';
import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../game/game_state.dart';
import '../game/sounds.dart';
import 'music.dart';

class SfxPlayer {
  bool enabled;
  double _volume = 1;
  late final MusicPlayer music = MusicPlayer();
  final List<AudioPlayer> _pool = [];
  int _next = 0;
  final Map<String, Future<String?>> _files = {};
  final Map<String, String> _rendered = {};
  final Map<Sfx, int> _lastAt = {};
  final Stopwatch _clock = Stopwatch()..start();
  bool _ready = false;
  bool _broken = false;

  final math.Random _random = math.Random();

  /// Takes of each effect with random parts.
  static const _takes = 3;

  /// Windows plays clips from memory through native voices: `load` once, `play`.
  static const _effects = MethodChannel('monkey_fist/sfx');
  static bool get _native => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  SfxPlayer({this.enabled = true}) {
    music.onChord = () => unawaited(_warmChord());
  }

  void setSetting(String value) {
    enabled = value != 'off';
    _volume = value == 'soft' ? .25 : 1;
    unawaited(_syncVolume());
  }

  Future<void> _syncVolume() async {
    try {
      await Future.wait(
        _pool.map((p) => enabled ? p.setVolume(_volume) : p.stop()),
      );
    } catch (_) {
      /* An unavailable audio device must not interrupt settings. */
    }
  }

  Future<void> _init() async {
    if (_ready || _broken) return;
    if (_native) {
      _ready = true;
      return;
    }
    try {
      await AudioPlayer.global.setAudioContext(
        AudioContextConfig(
          focus: AudioContextConfigFocus.mixWithOthers,
          // On Android, respectSilence selects the ringtone stream. Game
          // effects should follow media volume, including in vibrate mode.
          respectSilence: defaultTargetPlatform != TargetPlatform.android,
        ).build(),
      );
      for (var i = 0; i < 8; i++) {
        // Following each clip's position asks for a frame at every refresh, and
        // on Android a low-latency player never hears that its clip has ended.
        final p = AudioPlayer()..positionUpdater = null;
        await p.setReleaseMode(ReleaseMode.stop);
        if (defaultTargetPlatform == TargetPlatform.android) {
          await p.setPlayerMode(PlayerMode.lowLatency);
        }
        _pool.add(p);
      }
      _ready = true;
    } catch (_) {
      _broken = true;
    }
  }

  static String _key(Sfx kind, int arg, SfxChord chord, int take) {
    final base = switch (kind) {
      Sfx.pop => 'pop${(arg - 1) % 60}',
      Sfx.reflect => 'reflect${arg.abs() % 3}',
      Sfx.win => 'win$arg',
      _ => kind.name,
    };
    return [base, if (sfxUsesChord(kind)) chord.key, if (sfxVaries(kind)) 't$take'].join('-');
  }

  Future<String?> _file(Sfx kind, int arg, {int? take}) {
    final chord = music.chord, t = take ?? _random.nextInt(_takes);
    final key = _key(kind, arg, chord, t);
    // Chords change every level: keep the cache bounded.
    if (_files.length > 400) {
      final old = [for (final k in _files.keys) if (k.contains('.')) k];
      _files.removeWhere((k, _) => k.contains('.'));
      _rendered.removeWhere((k, _) => k.contains('.'));
      if (_native) unawaited(_effects.invokeMethod('forget', old).catchError((_) => null));
    }
    return _files.putIfAbsent(key, () async {
      try {
        final bytes = await compute(_render, (kind.index, arg, 7 + 101 * t, chord.bass, chord.melody));
        if (_native) {
          // The samples after the 44-byte WAV header, kept by the runner.
          await _effects.invokeMethod('load', {'key': key, 'pcm': Uint8List.sublistView(bytes, 44)});
          return _rendered[key] = key;
        }
        // On macOS this folder does not exist until something creates it.
        final dir = await (await getTemporaryDirectory()).create(recursive: true);
        final f = File('${dir.path}/mf-$key.wav');
        await f.writeAsBytes(bytes, flush: true);
        return _rendered[key] = f.path;
      } catch (_) {
        return null;
      }
    });
  }

  static Uint8List _render((int, int, int, double, List<double>) a) =>
      renderSfx(Sfx.values[a.$1], a.$2, gain: .6, seed: a.$3, chord: SfxChord(a.$4, a.$5));

  /// Render the new chord's common clips ahead of the next pop or fanfare.
  Future<void> _warmChord() async {
    if (!enabled) return;
    for (final (kind, arg) in [(Sfx.win, 3), (Sfx.pop, 1), (Sfx.pop, 2), (Sfx.pop, 3), (Sfx.reflect, 0), (Sfx.win, 2), (Sfx.win, 1)]) {
      await _file(kind, arg, take: 0);
    }
  }

  /// Render the common clips ahead of the first tap.
  Future<void> warmUp() async {
    if (!enabled) return;
    await _init();
    for (final k in [
      Sfx.activate,
      Sfx.slide,
      Sfx.thud,
      Sfx.blocked,
      Sfx.pop,
      Sfx.reflect,
      Sfx.spring,
    ]) {
      await _file(k, 1, take: 0);
    }
  }

  void play(Sfx kind, int arg) {
    if (!enabled) return;
    final now = _clock.elapsedMilliseconds;
    final last = _lastAt[kind];
    if (last != null && now - last < (sfxGaps[kind] ?? 0)) return;
    _lastAt[kind] = now;
    _play(kind, arg);
  }

  Future<void> _play(Sfx kind, int arg) async {
    try {
      await _init();
      if (_broken || (!_native && _pool.isEmpty)) return;
      // A take not rendered yet is started for next time; this play uses one that is.
      final take = _random.nextInt(_takes);
      final chord = music.chord;
      var path = _rendered[_key(kind, arg, chord, take)];
      if (path == null) {
        final pending = _file(kind, arg, take: take);
        for (var t = 0; t < _takes && path == null; t++) {
          path = _rendered[_key(kind, arg, chord, t)];
        }
        path ??= await pending;
      }
      if (path == null) return;
      if (_native) {
        if (enabled) await _effects.invokeMethod('play', {'key': path, 'volume': _volume});
        return;
      }
      final p = _pool[_next];
      _next = (_next + 1) % _pool.length;
      await p.stop();
      if (!enabled) return;
      await p.setVolume(_volume);
      await p.play(DeviceFileSource(path));
    } catch (_) {
      // Sound is optional.
    }
  }
}
