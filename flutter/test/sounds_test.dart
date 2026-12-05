// Effects vary as sounds.js draws them: pops, reflections and the fanfare follow
// the music's chord, and effects with random parts differ from take to take.
import 'package:flutter_test/flutter_test.dart';
import 'package:monkey_fist/game/game_state.dart';
import 'package:monkey_fist/game/music.dart';
import 'package:monkey_fist/game/sounds.dart';

void main() {
  final songs = [
    for (final song in musicSongs)
      SfxChord.notes(((song as Map<String, dynamic>)['chords'][0] as List).cast<int>()),
  ];

  test('the fanfare and pops follow the chord', () {
    // The fanfare depends on the bass note; two songs share D, as on the web.
    final wins = {for (final c in songs) renderSfx(Sfx.win, 3, chord: c).join(',')};
    final basses = {for (final c in songs) c.bass.round()};
    expect(basses.length, greaterThanOrEqualTo(5));
    expect(wins.length, basses.length, reason: 'each bass note gives its own 3-star fanfare');
    expect(renderSfx(Sfx.pop, 1, chord: songs[0]), isNot(renderSfx(Sfx.pop, 1, chord: songs[1])));
    expect(renderSfx(Sfx.reflect, 0, chord: songs[0]), isNot(renderSfx(Sfx.reflect, 0, chord: songs[2])));
  });

  test('the crown plays the three-star fanfare, then a sparkle', () {
    final three = renderSfx(Sfx.win, 3, chord: songs[0]), crown = renderSfx(Sfx.win, 4, chord: songs[0]);
    expect(crown.length, greaterThan(three.length + 22050 * 2 ~/ 3), reason: 'it rings on after the fanfare');
    expect(crown.sublist(44, 22050), three.sublist(44, 22050), reason: 'it begins as the three-star fanfare');
  });

  test('effects with random parts differ by take; plain tones do not', () {
    for (final kind in [Sfx.slide, Sfx.thud, Sfx.bump, Sfx.pop]) {
      expect(renderSfx(kind, 1, seed: 7), isNot(renderSfx(kind, 1, seed: 108)), reason: kind.name);
      expect(sfxVaries(kind), isTrue, reason: kind.name);
    }
    for (final kind in [Sfx.activate, Sfx.blocked, Sfx.undo, Sfx.hint, Sfx.win]) {
      expect(renderSfx(kind, 1, seed: 7), renderSfx(kind, 1, seed: 108), reason: kind.name);
      expect(sfxVaries(kind), isFalse, reason: kind.name);
    }
  });

  test('a chord from MIDI notes matches music.js getChord', () {
    final c = SfxChord.notes([48, 52, 55, 59]); // C major 7, Canopy Hop's first chord
    expect(c.bass, closeTo(65.41, .01));
    expect(c.melody.first, closeTo(261.63, .01)); // an octave above the chord's C3
    expect(c.melody.length, 4);
    expect(SfxChord.fallback.key, SfxChord(65.41, const [523.25, 587.33, 659.25, 783.99]).key);
  });
}
