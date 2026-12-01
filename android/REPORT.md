# Monkey Fist in Kotlin: port report

**Short answer.** The whole generator is ported to a pure Kotlin/JVM module and reproduces the JavaScript game exactly. All 120 Journey levels match on grid, size, layoutKey, par and rope count. All 15 Custom samples match on those and also on the full plan and the `exact` flag. Parity held on the first complete run. On top of the generator is a Jetpack Compose app with:
- the web game's Levels, puzzle and Settings screens, Custom sets and saved progress;
- braided rope and tile art on a Compose Canvas;
- undo, hints, restart, auto-solve, and pinch and pan on large boards;
- synthesized sound effects and music;
- edge-to-edge layout, immersive play, Back-gesture exclusion and Android 13 palm rejection.

Not done: running it. There is no emulator or device on this machine, so the app was built, unit-tested and linted but never launched, touched or listened to. There is no screenshot.

## Toolchain
- Gradle 9.6.0 through the wrapper (AGP 9.5.3 refuses older Gradle).
- AGP 9.5.3 with built-in Kotlin, Kotlin 2.4.21, the Compose compiler plugin, and a Gradle Kotlin DSL version catalog (`gradle/libs.versions.toml`).
- Android SDK at `~/Library/Android/sdk`: platforms 35 and 36, build tools 36.0.0. compileSdk and targetSdk are 36, minSdk 26.
- Compose BOM 2026.06.01, activity-compose 1.12.4, core-ktx 1.17.0, lifecycle 2.9.4. The newest releases (BOM 2026.11.01, core 1.19) require compileSdk 37, which is not installed.
- Temurin JDK 21.
- No third-party libraries: only AndroidX, Compose and JUnit.

## 1. What was ported

### Generator core (`core/`, pure Kotlin, no Android imports)
| JS | Kotlin | Lines |
| --- | --- | ---: |
| `random.js`, JS number semantics | `Util.kt` | 128 |
| `levels.js` offset kernels | `Square.kt` | 632 |
| `levels.js` woven builder | `Weave.kt` | 847 |
| `hex/engine.js` | `Hex.kt` | 807 |
| `mechanics.js`, `hex/mechanics.js`, kernel routing, `reachableFeatures` | `Mech.kt` | 429 |
| `dependency-metrics.js` (interaction) | `Metrics.kt` | 210 |
| `grid-generator.js` | `GridGen.kt` | 613 |
| `game-engine.js` | `Engine.kt` | 146 |
| `grid-journey.js` (via `tool/gen_journey.cjs`) | `JourneyData.kt` | 125 |

The port follows the Dart port line by line: integer cell indices, stamp arrays, and closures over mutable locals, which become Kotlin local functions. It leaves out the same pieces as the Dart port.

### App (`app/`)
- **`game/GameState.kt`, `Curve.kt`.** The puzzle model, in pure Kotlin and unit-tested:
  - queued motions with shared-path traffic, spring folds, mirror turns and feature fades;
  - undo (3 per level, costs a tap), hints (cost 2 taps), and auto-solve (0 stars, the empty grid fades);
  - stars: par gives 3, par+2 gives 2, otherwise 1;
  - the camera: fit, 90° rotation, zoom 1–8, pan limits, and a 220 ms Fit ease;
  - hit-testing; a rope counts as gone only once it has cleared the panel, as in `app.js`.
- **`game/BoardPainter.kt`, `RopeArt.kt`.** The panel, square and hex grids, braided ropes and arrowheads, the Tiles style, mirrors, springs, hint glow, bump feedback, frozen ropes and fades. Everything is drawn in Compose `DrawScope` in dp, scaled by the density, and ropes at rest are cached.
- **`input/TouchInput.kt`.** `web/input.js` ported as is: per-finger contacts, 42 dp drift, a 22 dp minimum pick radius, edge grips that never pan or pinch, pinch only from two fresh moving contacts, and pan only on axes that overflow.
- **`ui/`.**
  - Levels: Journey/Custom tabs, progress bar, locked chapters, level buttons with grid kind and stars, Play/Continue, and Copy set link.
  - Custom options: seed or set code, random or default seed, grid, count, difficulty range, size, mirrors, springs, colossal.
  - Puzzle: HUD and score line. The toolbar sits below the board in portrait and down the left on wide screens.
  - Result card and Settings.
- **`Progress.kt`.** SharedPreferences, in the web save's JSON shape. Scores are cleared when `GRID_VERSION` changes.
- **`LevelStore.kt`.** Generation on one background thread, with a cache and next-level prefetch.
- **`audio/`.** Every `sounds.js` effect and all six `music.js` songs, synthesized to PCM in Kotlin.
  - Effects are mixed into one low-latency `AudioTrack` (USAGE_GAME, `PERFORMANCE_MODE_LOW_LATENCY`, native rate) and rate-limited per effect.
  - Music streams bar by bar into a second track. It plays only during a puzzle and stops on menus, results and in the background; effects are muted in the background.
- **Platform.**
  - Edge-to-edge, and immersive during play via `WindowInsetsControllerCompat` (transient bars on swipe).
  - `systemGestureExclusion` on a centred 200 dp of each side edge. Android caps exclusions at 200 dp per edge and never excludes Home.
  - The HUD stays outside the cutout and the mandatory gesture insets.
  - Raw `MotionEvent`s arrive via `pointerInteropFilter`, tracked per pointer id and tool type. An Android 13+ `FLAG_CANCELED` on `ACTION_POINTER_UP` cancels just that contact.
  - The system "Remove animations" setting turns on reduced motion.
  - TalkBack labels and live regions throughout.
  - A `?set=CODE` launch link selects that set.

## 2. Parity
`ParityTest.kt` reads the reference data straight from the repository.

| Set | Cases | Result |
| --- | ---: | --- |
| Journey 1–120 vs `web/scripts/grid-journey-measurements.json` | 120 | **120/120 identical** |
| Custom sample vs `moonbit/tests/custom-expected.json` (with plan, exact) | 15 | **15/15 identical** |
| Invalid codes; code round trip | 7 | pass |
| mulberry32/FNV-1a vs Node values; `toFixed`, `Math.round` | 10 | pass |

App tests: 12/12 game-logic tests and 5/5 audio tests.
- The par plan earns 3 stars with the expected sounds on Journey 1, 2, 11, 12, 26, 41, 60, 89, 105 and 120.
- Auto-solve gives 0 stars; undo and hints cost what they should.
- `pick` finds every rope's head, and a touch 20 dp off a head still picks.
- Also covered: blocked taps, the spring fold, mirror turns, fades, Fit easing, hint focus and camera limits.

`lintDebug`: 0 errors, 7 minor warnings.

## 3. Timings
All 120 Journey levels on an Apple A18 Pro (6 cores). The machine was heavily loaded during these runs (load average 29–91: an iOS simulator and an Xcode build were running), so absolute numbers vary by about 3×.

| Engine | Mean | Median | Max | Total |
| --- | ---: | ---: | ---: | ---: |
| Kotlin, JVM (HotSpot 21), first run | 66 ms | 43 ms | 331 ms | 8.0 s |
| Kotlin, JVM, later run under heavier load | 231 ms | 175 ms | 1160 ms | 27.7 s |
| JS, Node 26, run just before the row above | 865 ms | 664 ms | 5147 ms | 103.8 s |
| Dart JIT (flutter/REPORT.md, other machine) | 91 ms | 67 ms | 291 ms | 10.9 s |

Under the same load the Kotlin core was about 3.7× faster than the JS. Phones run ART, and nothing was measured on a device.

## 4. JS behaviour that needed care in Kotlin
- **32-bit hashing:** Kotlin `Int` multiply wraps like `Math.imul` and `ushr` is `>>>`, so no split multiply is needed. Unsigned values go through `toLong() and 0xFFFFFFFF`.
- **`%` and `/`:** Kotlin `%` truncates like JS. Every Dart `int / int` became an explicit `toDouble()` division: coverage, blocked share, regional quarters, win rate and Custom difficulty.
- **`Number(x.toFixed(4))`:** `String.format` rounds the shortest decimal, which is wrong at values like 1.005. `BigDecimal(x).setScale(4, HALF_UP)` rounds the exact binary value, as V8 does.
- **`Math.pow`:** `StrictMath.pow` (fdlibm). All 135 cases agree.
- **Sorting:** `sortWith` is a stable TimSort, like V8's sort. Comparators use `compareTo`.
- **Ordering:** `LinkedHashMap`/`LinkedHashSet` keep JS Map and Set order.
- **Scratch state:** global mark arrays, as in the JS, so generation runs on one thread.

## 5. Differences from the web game
- No keyboard play, and no combo/assisted bookkeeping for the pop melody (as in Flutter).
- Hint glow uses translucent strokes instead of a blur.
- The reflect sound has a fixed pitch, and noise bursts use a different random source.
- Music's Full gain is capped at 1.0 instead of 1.15.
- A song restarts from its first bar when you return to the puzzle.
- The update button, fullscreen button and service worker are web-only.
- There is no intent filter for web set links.

## 6. Size, lines and builds
| | Flutter release (universal) | Kotlin release (universal) |
| --- | ---: | ---: |
| APK | 52.6 MB | 1.43 MB |
| Native code | about 51 MB (`libflutter` + `libapp` for 3 ABIs; arm64 about 17.3 MB) | none |

- The Flutter APK is from the main checkout's `flutter/build`, built 20 Nov; it matches the `android-latest` asset.
- The Kotlin APK is R8-minified and debug-signed.
- The Kotlin debug APK is 11.9 MB.

| Lines | Dart | Kotlin |
| --- | ---: | ---: |
| Core | 4,473 | 3,937 |
| App | 5,112 (+91 Kotlin) | 4,366 |
| Total | 9,676 | 8,303 |
| Tests | 1,049 | 581 |

## 7. Did native Kotlin give anything real?

**Measured:**
- **APK size:** a large win, 1.43 MB against 52.6 MB (about 17 MB for an arm64 split).
- **Code size:** about 14% fewer lines.
- **Generator speed:** comparable to the Dart JIT and several times faster than Node; not measured on a phone.

**Available but untested on a device:**
- **Gestures:** raw per-pointer `MotionEvent`s with tool types, `FLAG_CANCELED` palm rejection, Back-gesture exclusion and immersive mode. Flutter could reach these through `SystemChrome` and platform channels, but the Flutter app uses only `GestureDetector`.
- **Audio:** a low-latency `AudioTrack` at the native rate, with no plugin hop or WAV files.
- **Platform features:** the reduced-motion system setting, Compose semantics, and first-class insets.

**Not measured:** frame time, start-up, memory, battery and touch feel. The frame callback runs every vsync during a puzzle, and the board redraws only while something moves.

## 8. Where I stopped
- **Done:** the generator with exact parity and its tests; the full app; audio; platform polish; debug and release APKs; the README.
- **Not done:**
  - device or emulator runs, so no screenshot and no on-device measurements;
  - an upload signing key;
  - keyboard play and a deep-link intent filter;
  - CI for `android/`.
