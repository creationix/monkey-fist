import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../game/music.dart';
import '../game/sounds.dart';

/// Bounded PCM streaming: synthesize one bar off the UI thread, then let the
/// native audio buffer pace the next one. No files, downloads or growing queue.
class MusicPlayer with WidgetsBindingObserver {
  static const _channel = MethodChannel('monkey_fist/music');
  String setting = 'off';
  int _level = 1, _epoch = 0;
  bool _playing = false, _foreground = true, _running = false;
  final Stopwatch _activity = Stopwatch()..start();

  /// The chord effects are tuned to: the bar playing now, or with music off the
  /// first chord of the level's song (music.js getChord).
  SfxChord chord = SfxChord.notes(_songChord(1, 0));

  /// Called when [chord] changes, so effects can be rendered ahead.
  void Function()? onChord;

  static List<int> _songChord(int level, int bar) =>
      ((musicSongs[(level - 1) % musicSongs.length]
                  as Map<String, dynamic>)['chords'][bar % 4]
              as List)
          .cast<int>();

  void _setChord(int level, int bar) {
    final next = SfxChord.notes(_songChord(level, bar));
    if (next.key == chord.key) return;
    chord = next;
    onChord?.call();
  }

  MusicPlayer() {
    WidgetsBinding.instance.addObserver(this);
  }

  /// Android streams to AudioTrack (MainActivity.kt), iOS and macOS to
  /// AVAudioEngine (AppDelegate.swift, MainFlutterWindow.swift), Windows to
  /// XAudio2 (flutter_window.cpp).
  bool get supported =>
      !kIsWeb &&
      const {
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.macOS,
        TargetPlatform.windows,
      }.contains(defaultTargetPlatform);

  double get _volume => setting == 'full' ? 1.0 : .55;

  void setSetting(String value) {
    setting = value;
    if (value == 'off') {
      _stop();
    } else if (_running) {
      unawaited(_volumeChanged(_epoch));
    } else {
      _sync();
    }
  }

  Future<void> _volumeChanged(int id) async {
    try {
      await _channel.invokeMethod<void>('volume', {
        'id': id,
        'volume': _volume,
      });
    } catch (_) {
      /* Audio remains optional. */
    }
  }

  void startLevel(int level) {
    _stop();
    _level = level;
    _setChord(level, 0);
    _playing = true;
    activity();
    _sync();
  }

  void pause() {
    _playing = false;
    _stop();
  }

  /// A level won: the song plays on as its volume falls to silence over
  /// [over], then stops, instead of cutting off (issue #21). Starting a level,
  /// pausing or leaving the app during the fade ends it at once.
  void fadeOut({Duration over = const Duration(milliseconds: 1600)}) {
    _playing = false;
    if (!_running) return;
    unawaited(_fade(_epoch, over));
  }

  Future<void> _fade(int id, Duration over) async {
    const steps = 32;
    final start = _volume;
    for (var i = 1; i <= steps; i++) {
      await Future<void>.delayed(over ~/ steps);
      if (!_running || id != _epoch) return;
      // Eased at both ends (cos², half volume halfway through), so it never
      // seems to drop all at once.
      final left = math.cos(math.pi / 2 * i / steps);
      try {
        await _channel.invokeMethod<void>('volume', {
          'id': id,
          'volume': start * left * left,
        });
      } catch (_) {
        /* Audio remains optional. */
      }
    }
    if (id == _epoch) _stop();
  }

  void activity() => _activity.reset();

  void _sync() {
    if (_playing && _foreground && setting != 'off' && !_running && supported) {
      _running = true;
      unawaited(_run(++_epoch, _level));
    }
  }

  Future<void> _run(int id, int level) async {
    var synth = MusicSynth(level);
    var started = false;
    try {
      while (_running && id == _epoch) {
        final rendered = await compute(renderMusicBar, (
          synth,
          _activity.elapsed.inSeconds >= 20,
        ));
        synth = rendered.$1;
        if (!_running || id != _epoch) break;
        if (!started) {
          await _channel.invokeMethod<void>('start', {
            'id': id,
            'volume': _volume,
          });
          started = true;
        }
        if (!_running || id != _epoch) break;
        final accepted = await _channel.invokeMethod<bool>('write', {
          'id': id,
          'pcm': rendered.$2,
        });
        if (accepted != true) break;
        // One bar plays while the next waits: the audible bar is the one before.
        _setChord(level, math.max(0, synth.bar - 2));
      }
    } catch (_) {
      // A missing/unavailable audio device must not interrupt a puzzle.
    } finally {
      try {
        await _channel.invokeMethod<void>('stop', {'id': id});
      } catch (_) {
        /* The activity may already have been destroyed. */
      }
      if (id == _epoch) _running = false;
    }
  }

  void _stop() {
    final previous = _epoch++;
    _running = false;
    unawaited(_stopNative(previous));
  }

  Future<void> _stopNative(int id) async {
    try {
      await _channel.invokeMethod<void>('stop', {'id': id});
    } catch (_) {
      /* No native session may exist yet. */
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _sync();
    } else {
      _stop();
    }
  }

  void dispose() {
    _playing = false;
    _stop();
    WidgetsBinding.instance.removeObserver(this);
  }
}
