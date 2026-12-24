# Monkey Fist native apps (Flutter)

A native version of the Monkey Fist rope puzzle: one Dart/Flutter codebase for
Android phones and tablets, iPhone and iPad, Macs and Windows PCs. It plays the same 120 Journey levels
and the same Custom sets as the web game. Every level is generated on the
device from its seed by the web game's own generator: the Encantis core in
`../encantis`, built into the app as C, so the boards are the web game's exactly.

All six web songs are synthesized offline, with the same score, grooves, seeded
melody variations, four arrangements, and quieter thinking passages.
**Music: Off → Soft → Full** is independent of sound effects and is saved between
sessions. Music starts Off, plays during puzzles, and pauses on the level list,
results, or when the app is backgrounded. Bars stream over the
`monkey_fist/music` channel to an AudioTrack on Android (media volume) and to
AVAudioEngine on iOS (mixing with other audio, like the effects); one bar plays
while the next waits. No music files are downloaded or bundled.

See [REPORT.md](REPORT.md) for the original port, when the generator was in Dart.

The app has the same three screens as the web game, laid out the same way:
**Levels** (Journey or Custom, your stars, Play or Continue, and the levels), the
**puzzle**, and **Settings**. Custom builds a set from a seed (or a pasted set
code), grid, number of levels, difficulty range, size, mirrors, springs and
colossal maps; every Custom level is open and each set keeps its own scores.
**Copy set link** shares the set as a web link. The Settings gear is in the top-right corner of Levels and of the
puzzle. Continue returns to the puzzle in progress with its taps and the moves you can undo. The
settings screen contains:

- Sound effects and background music: Off / Soft / Full, independently.
- Movement speed: Slow / Normal / Fast.
- Art style: Rope / Tiles, including matching mirrors and springs.
- High contrast: black backgrounds, clearer grid lines and stronger UI outlines.
- Feedback: **Send feedback**, a note to Tim, and the switch **Share finished
  levels with Tim, who makes this game.**

## Sharing and feedback

The game plays without the network. The app uses it for two things only, both
to the game's server, `https://monkey-fist.revision.site`
(`lib/game/sharing.dart`):

- **Finished Journey levels**, once the player says yes: the set and the level,
  each move with its time and how it was made (touch, mouse, pen, keyboard,
  gamepad or remote), the score, and the app's version and platform, under a
  random id, with no name or account. A Custom set is never sent: its code has
  the seed, which a child may have typed their name into. The switch is in
  Settings, and while it's on Levels says so beside Play. A copy that a check at
  startup proves is a test build (`test`) also asks once, on Levels; any other
  (`store`), or any doubt, doesn't. The checks (`lib/ui/install_channel.dart`):
  a debug build is a test build; iOS's provisioning profile and StoreKit
  `AppTransaction` answer for TestFlight; the desktop apps count as store
  copies. Android can't tell a tester's copy from a player's, so it looks for its
  build number in the site's [`testing.json`](../testing.json), however it was
  installed. `tools/release.sh` adds each build to that list. **Take a build off
  it, and push, before promoting the build to production.** A play that can't be
  sent is lost, and a level restarted or left unfinished is never sent.
- **Feedback**, when the player sends it: answers picked in Settings, with the
  app's version, and a rating from 1 to 5 where a chapter ends, with the set and
  the level's number, and the same label. These go to Tim's inbox on revision
  whatever the switch says. There's no text box, because children play this game
  and could type who they are; testers write theirs in the tester app.

The privacy policy is in the app (`lib/ui/privacy_screen.dart`), from
`assets/privacy.md`: copy the site's `privacy.md` there when it changes.

If the app
starts to send anything more, the words beside the switch must say so.

The board is drawn as on the web: springs fold a rope back over its own drawn
line while its arrowhead turns around and the spinner spins half a turn; a head
on a mirror turns with the bend; mirrors and springs no rope can reach any more
fade away, and after auto-solve the empty grid fades before the result.

Changes are saved automatically. Opening Settings pauses the puzzle and music;
returning applies the preferences without resetting the board, taps or progress.
The puzzle toolbar has Undo, Hint, Solve and Restart, plus Fit while zoomed in.
In portrait the title and score sit above the board and the toolbar below it; on
wide screens (wider than 6:5) the title and toolbar move to the left and the
score to the right, so the board keeps the full height. Controls adapt to small
screens, landscape and larger text.

## Layout

```
flutter/
  hook/build.dart  compiles the Encantis core, ../encantis/c, into the app (native assets)
  lib/core/      boards and their rules, pure Dart (no Flutter imports; runs under `dart test`)
    generator.dart   the Encantis core through dart:ffi: the generator (boards as Levels)
                     and the rules of play (Rules: taps and routes, knots, frozen ropes,
                     hints and auto-solve routes, features in reach), the web game's own
    util.dart        Pt/Board types, floor division, stable sort
    hex.dart         Hex geometry: cells, directions, mirror turns
    mech.dart        a board's geometry for drawing and touch (Geo)
    engine.dart      set codes, which levels are Hex, generate, unlocks (game-engine.js)
    journey_data.dart  which Journey levels are Hex, generated from ../web/grid-journey.js
  lib/game/      game logic, pure Dart except progress.dart
    game_state.dart  taps, queued motions, traffic, undo, hints, auto-solve, stars, camera,
                     hit-testing, spring folds, mirror turns and feature fades (as drawn)
    play_log.dart    one play's moves and times, and its JSON, for sharing
    sharing.dart     what the app sends and when: finished levels, notes and ratings (dart:io)
    curve.dart       the rope's filleted centerline, shared by the game layer and the painter
    sounds.dart      the sounds.js effects as offline synthesis to WAV
    levels.dart      level generation in an isolate, with a cache and prefetch
    progress.dart    scores per set, chapter unlocks, Custom options, settings and the
                     sharing choice (shared_preferences)
  lib/ui/        Flutter widgets: level list, game screen, CustomPainter, rope art, audio
  test/core/     parity and game-logic tests (`dart test`)
  test/          widget, rendering and storage tests (`flutter test`)
  tool/          gen_journey.cjs (regenerate the Journey table and fixtures), bench.dart
```

## Run

You need the Flutter SDK (stable; developed with Flutter 3.50 / Dart 3.14), and a
C compiler for the platform, which each platform's tools below include: Flutter
compiles the generator into the app as it builds.

```sh
cd flutter
flutter pub get
flutter run            # a connected device or a running emulator/simulator
```

## Test

```sh
cd flutter
dart test test/core    # the web game's boards (120 Journey levels + 15 custom sets) and game logic
flutter test           # everything, including widget, rendering and storage tests
```

`test/core/parity_test.dart` prints Journey generation time per level. To keep
the rendered boards and app screenshots from the tests as PNGs:

```sh
MF_RENDER_DIR=/tmp/mf flutter test test/render_test.dart test/app_test.dart
```

Benchmark the generator on its own:

```sh
dart run tool/bench.dart
```

If `grid-journey.js` or the generator changes, run `encantis/build.sh` (which
writes `encantis/c`), regenerate the Journey table and the expected values with
`node tool/gen_journey.cjs`, then run the parity tests.

## Build for Android

After editing the web song definitions, run `python3 tool/gen_music.py` from
`flutter/` to update the shared score. The native synthesizer is in
`lib/game/music.dart`; `test/core/music_test.dart` checks its output and timing.

Requirements: the Android SDK (command-line tools, a platform and build tools,
with their licences accepted: `sdkmanager --licenses`) and a JDK (17 or newer).
Run `flutter doctor` to check.

```sh
flutter build apk --debug            # quick, debuggable APK for local testing
flutter build apk --release --split-per-abi   # one APK per processor, in build/app/outputs/flutter-apk/
flutter build appbundle --release    # an .aab for Google Play
```

`--split-per-abi` builds one APK per processor, about 16–20 MB each, instead of
a 53 MB universal APK that carries all three: `arm64-v8a` for every current
phone, `armeabi-v7a` for older 32-bit phones, and `x86_64` for emulators and
Chromebooks. Flutter adds 2000, 1000 or 4000 to each one's version code, so
each updates its own earlier builds. Google Play's App Bundle gives each device
only its own code by itself.

### Local development on Linux

Install [Flutter stable](https://docs.flutter.dev/install/manual) and
[Android Studio](https://developer.android.com/studio). This project needs
Flutter 3.50 / Dart 3.14 or later. Android Studio includes a Java runtime, the
SDK Manager, and the Device Manager for creating Android emulators.

For installations in `~/develop/flutter`, `~/develop/android-studio`, and
`~/Android/Sdk`, add these exports to your shell configuration:

```sh
export FLUTTER_ROOT="$HOME/develop/flutter"
export ANDROID_HOME="$HOME/Android/Sdk"
export JAVA_HOME="$HOME/develop/android-studio/jbr"
export PATH="$FLUTTER_ROOT/bin:$JAVA_HOME/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
```

Open a new terminal, then configure Flutter and install the SDK packages used by
Flutter 3.50. Review and accept the SDK licenses when prompted:

```sh
flutter config --android-sdk "$ANDROID_HOME" --jdk-dir "$JAVA_HOME"
sdkmanager --licenses
sdkmanager 'platform-tools' 'platforms;android-36' 'build-tools;36.1.0' \
  'ndk;28.2.13676358' 'cmake;3.22.1' 'emulator' \
  'system-images;android-36;google_apis;x86_64'
flutter doctor -v
```

The `x86_64` image is for Intel/AMD Linux machines. For a local virtual phone,
use Android Studio **More Actions → Virtual Device Manager** (or **Tools →
Device Manager** in an open project), or create one from the terminal:

```sh
echo no | avdmanager create avd --name Monkey_Fist_API_36 \
  --package 'system-images;android-36;google_apis;x86_64' --device pixel_5
emulator -accel-check                # Linux requires accessible /dev/kvm
emulator -avd Monkey_Fist_API_36 -memory 2048 -cores 2
```

Gradle is limited to a 2 GB heap and two workers, and its daemon exits after
one minute idle, to leave room for the emulator. The first build downloads and
compiles dependencies; if memory is tight, close the emulator during that build
and reopen it to install the APK.

Keep the emulator running and use another terminal for the app:

```sh
cd /path/to/monkey-fist/flutter
flutter pub get
flutter devices
flutter run -d emulator-5554         # use the device ID printed above
```

In `flutter run`, press `r` for hot reload, `R` for a full restart, and `q` to
stop. For a standalone APK, build and install it directly:

```sh
flutter build apk --debug
adb -s emulator-5554 install -r build/app/outputs/flutter-apk/app-debug.apk
```

The release APK is `build/app/outputs/flutter-apk/app-release.apk`. You can
copy it to a physical Android device and install it, or enable USB debugging,
authorize the computer on the phone, and use its ID with `flutter run -d` or
`adb -s`. Use `flutter test` for the automated suite; it does not need an emulator.

The application id is `com.creationix.monkeyfist`, the same as the iOS bundle
identifier. Release builds are signed with the shared upload key named in
`android/key.properties` (git-ignored; see
https://docs.flutter.dev/deployment/android for its format), or with the debug
key when that file is missing. Android installs an update only over a copy
signed with the same key, so sign every build you hand out with the upload key.

The [native builds workflow](../.github/workflows/native-builds.yml) builds and
tests the app for Android, macOS and Windows on each version tag, and when run
by hand from the Actions tab (pushes to `main` don't start it). It signs the
APKs with the same key, from the `ANDROID_UPLOAD_KEYSTORE` (base64 of the
`.jks`) and `ANDROID_UPLOAD_PASSWORD` secrets. Run by hand on `main`, it
publishes them on the rolling `android-latest` prerelease. To sideload, open
https://github.com/creationix/monkey-fist/releases/download/android-latest/monkey-fist.apk
(the 64-bit ARM APK) on the device and allow the browser to install apps. A
version tag publishes that version's own release too (see [Versions](#versions)).

## Build for macOS and Windows

```sh
flutter build macos --release     # build/macos/Build/Products/Release/Monkey Fist.app
flutter build windows --release   # build/windows/x64/runner/Release/MonkeyFist.exe (on Windows)
```

Each needs its own OS: Xcode on a Mac, Visual Studio with the C++ desktop
workload on Windows. The workflow builds both and publishes them on the rolling
`desktop-latest` prerelease (when run by hand on `main`) and on each version's release: a zip of each app,
and for Windows also an installer, `monkey-fist-windows.msi`. It's built with
WiX v5 from `windows/installer/MonkeyFist.wxs`, installs for the current user
without an administrator prompt, adds a Start menu shortcut, and replaces any
earlier install.

Neither is signed yet. macOS refuses a downloaded app until it's allowed in
Settings → Privacy & Security → Open Anyway; Windows SmartScreen warns until
More info → Run anyway. Signing them for good takes an Apple Developer ID
certificate with notarization, and a Windows code-signing certificate, added to
the workflow as secrets.

On macOS the game's background runs under a transparent title bar
(`macos/Runner/MainFlutterWindow.swift`, with the inset in `lib/main.dart`). On
Windows 11 the title bar takes the game's colors, dark on Windows 10
(`windows/runner/win32_window.cpp`, `UpdateTheme`).
Each platform's native code streams the music the Dart code renders: AudioTrack
on Android, AVAudioEngine on iOS and macOS, XAudio2 on Windows. The desktop apps
have a fullscreen button beside Settings, and F11 (`lib/ui/desktop_window.dart`).

## Versions

One version covers the web game and the native apps. `tools/release.sh 1.1.0`
(from the repository root, on `main`) sets it in `pubspec.yaml`, commits, tags
`v1.1.0`, and pushes to revision and GitHub:

- revision tells each deploy's pages their release from the tags, in
  `<meta name="release">`: `v1.1.0`, or `v1.1.0+3` three commits past it (`dev`
  in a live session or a local copy). It serves the tag at
  `https://monkey-fist--v1-1-0.revision.site/web/` for good;
- the native builds workflow publishes a GitHub release with that version's
  Android APKs and macOS and Windows apps.

Settings shows the version on every platform: the web game from that meta tag,
the native apps from `pubspec.yaml` with the build number. The build number is the commit count on `main`, which the workflow also
uses, so every later commit builds higher, as Android and the App Store
require. Give local builds the same, so they order with CI's:

```sh
flutter build apk --release --split-per-abi --build-number "$(git rev-list --count HEAD)"
```

## Build for iOS and iPadOS

Requirements: a Mac with Xcode and CocoaPods, and an Apple Developer account
for signing.

```sh
flutter build ios --release          # then archive in Xcode, or:
flutter build ipa --release          # an .ipa for App Store Connect / TestFlight
```

The project signs automatically with team `WH3H4749G6` and the bundle
identifier `com.creationix.monkeyfist`; change both under Signing &
Capabilities in `ios/Runner.xcworkspace` to build under another account. The
app supports portrait and landscape on iPhone and iPad.

### TestFlight

TestFlight installs builds on testers' devices without publishing the app.

1. In App Store Connect, add the app once (My Apps → + → New App) with the
   bundle identifier above. The App Store name must be unique; the name under
   the icon stays "Monkey Fist".
2. Release with `tools/release.sh`. `.github/workflows/stores.yml` builds, signs and
   uploads the version to TestFlight, with its notes from
   https://testers.revision.site/admin/#releases, and to Google Play's closed test.
   To try one store again, run the Stores workflow by hand with the version.
3. To upload by hand instead: `flutter build ipa --release --build-number "$(git rev-list --count HEAD)"`,
   then Apple's Transporter app with `build/ios/ipa/*.ipa`.
4. In the app's TestFlight tab, add testers. Internal testers (members of the
   App Store Connect team) get a build as soon as it is processed. External
   testers join by email or a public link after the first build of each
   version passes Beta App Review. Testers install with the TestFlight app;
   builds expire after 90 days.

`Info.plist` declares `ITSAppUsesNonExemptEncryption` as false (the app uses
no encryption beyond the system's), so uploads skip the export compliance
question.
