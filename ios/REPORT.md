# Monkey Fist in Swift: port report

**Short answer.** The whole generator core is ported to Swift and reproduces the
JavaScript game exactly: all 120 Journey levels (grid, size, layoutKey, par and
rope count) and the 15-case Custom sample (also the full plan and the `exact`
flag) match. Parity held on the first complete run; no generator bug had to be
fixed. On top of it is a native SwiftUI + UIKit app for iPhone and iPad (iOS 17+):
the level list with chapters and stars, Custom sets, the puzzle with braided
ropes, mirrors and springs, undo, hints, auto-solve, restart, zoom and pan,
results with stars, saved progress, synthesized sound effects and music, and
settings. It builds with no warnings under Swift 6 strict concurrency, and a UI
test plays level 1 to the result card in the simulator (iPhone 17 and iPad Air 13).

The native app is much smaller than the Flutter app (2.7 MB against 17 MB for
the release app bundle) and the generator is about 4× faster than the JavaScript
on the same Mac. Gesture control is where native was meant to help; the APIs
are in place and unit-tested, but no one has tried them on a physical device yet.

## Toolchain

- Xcode 27.2 (27B52), Apple Swift 6.4.2, macOS 27 on an Apple A18 Pro Mac
  (6 cores). iOS 27.2 simulators (iPhone 17, iPad Air 13-inch (M4)).
- The package is `swift-tools-version: 6.2` (the audio code uses `@concurrent`)
  in Swift 6 language mode. The app target uses Swift 6, complete strict
  concurrency and main-actor default isolation. No third-party code.

## 1. What was built

### Project shape: a Swift package plus an Xcode app target

`ios/MonkeyFistKit` is a Swift package with three libraries, and
`ios/MonkeyFist.xcodeproj` is a small app target (+ a UI-test target) that links
them as a local package. Why: everything that can be tested without a simulator
lives in the package, so `swift test` runs the parity, game-logic, touch and
audio tests on the Mac in seconds. The app target holds only what needs UIKit
or SwiftUI. The project uses folder-synchronized groups, so adding a Swift file
needs no project edit.

| Swift | Ported from | Notes |
| --- | --- | --- |
| `MonkeyFistCore/Util.swift` | `util.dart` / `random.js` | mulberry32 and FNV-1a on `UInt32` with wrapping `&*`/`&+`; `jsRound`, `floorDiv`, stable merge sort, `toFixed` |
| `Square.swift`, `Weave.swift` | `square.dart`, `weave.dart` (`levels.js`) | offset kernels, solver, fewest player taps, woven builder |
| `Hex.swift` | `hex.dart` (`hex/engine.js`) | Hex kernels and builder |
| `Mech.swift` | `mech.dart` (`mechanics.js`, `hex/mechanics.js`) | full-geometry taps, routes, mirrors, springs, solvers, kernel routing, `reachableFeatures` |
| `Metrics.swift` | `metrics.dart` (`dependency-metrics.js`) | the `interaction` score |
| `Gridgen.swift` | `gridgen.dart` (`grid-generator.js`) | candidates, repeated-slide core, mirrors, spinners, par, selection |
| `Engine.swift` | `engine.dart` (`game-engine.js`) | set codes, level specs, layoutKey, generate, unlocks |
| `JourneyData.swift` | `tools/gen_journey.cjs` from `web/grid-journey.js` | generated |
| `MonkeyFistGame/GameState.swift` | `game_state.dart` (`app.js`) | taps, queued motions with shared-path traffic, automatic release, knotted state, undo, hints, auto-solve, stars, camera, spring folds, mirror arrow turns, feature fades, hit-testing |
| `MonkeyFistGame/Curve.swift` | `curve.dart` (`rope-art.js`) | filleted centerline |
| `MonkeyFistGame/TouchInput.swift` | `web/input.js` | per-contact recognizer (section 5) |
| `MonkeyFistAudio/*` | `sounds.js`, `music.js`, `audio.js` | synthesis to PCM, AVAudioEngine playback |
| `MonkeyFist/Board/*` | `board_painter.dart`, `rope_art.dart` | Core Graphics renderer, UIKit board view |
| `MonkeyFist/Views/*`, `Model/*`, `App/*` | Flutter screens, `progress.dart` | SwiftUI screens, saved progress, root view controller |

The core was ported from the Dart and checked against the JavaScript where it
mattered. Swift-specific choices:

- Hashes and mulberry32 are `UInt32` with wrapping arithmetic, matching
  `Math.imul` and `>>>` by construction.
- Swift's `%` truncates like JavaScript's (Dart's does not), so JS expressions
  carry over unchanged.
- Order-sensitive sorts use a hand-written stable merge sort; the standard
  `sort` does not promise stability.
- `Number(x.toFixed(4))`: `printf` rounds the exact binary value but breaks
  exact ties to even; exact ties are detected from the full decimal expansion
  and rounded away from zero as V8 does (`toFixed(0.03125, 4) == 0.0313` is tested).
- `Math.pow` is Apple libm's `pow`; it agreed with V8 on every value the
  generator uses (all 135 cases match). Bit-identity isn't guaranteed in general.
- Visited-state keys are the `[Int]` arrays themselves; the one
  insertion-ordered map that matters (moving ropes) keeps an explicit order array.
- The Dart global scratch array became local (Swift 6 forbids unprotected
  global state), so levels can be generated on several threads at once.
- `throw GenError` became `preconditionFailure`: nothing catches these in any port.

### App

- **Levels:** Journey or Custom, total stars, Play / Play level N / Continue
  (the puzzle in progress keeps its taps and undos), twelve chapters with
  locks, level buttons with grid mark and stars. Custom: seed (with Shuffle),
  grid, count, easiest/hardest, width/height, mirrors, springs, colossal, a
  set-code field, and Share (the web `?set=` link).
- **Puzzle:** title, grid mark, score (taps, par, ropes left), Undo (3, +1 tap),
  Hint (+2, pulsing glow), Solve (0 stars, then the grid fades), Restart, Fit
  when zoomed, notices, and the result card (Untangled!/Solved, stars, taps and
  par, newly opened levels, Next level, Play again, Levels). Wider than 6:5
  moves title and toolbar left and the score right, as on the web.
- **Drawing:** Core Graphics: panel and grid, glass mirrors in cord-bound
  frames, copper spinners turning half a turn per bounce, braided ropes with
  tracers and woven arrowheads, frozen ropes darkened, tap flash, hint glow,
  waiting halos, bump wobble, spring folds, features fading once unreachable.
- **Generation** runs in detached tasks; the next level is prefetched.
- **Progress:** JSON in `UserDefaults` under the web game's key and shape;
  scores are dropped when `gridVersion` changes.
- **Audio:** every `sounds.js` effect and all six songs with grooves, seeded
  variations, four arrangements and quieter "thinking" passages, rendered off
  the main thread and played through AVAudioEngine (effect-node pool, streaming
  music node, peak limiter). `.ambient` session: respects the silent switch and
  mixes with other audio. Effects are tuned to the current chord. Music pauses
  on the level list, in Settings and on results; everything stops in the background.
- **Accessibility:** labels and hints on all controls; one VoiceOver element per
  rope at its arrowhead ("teal rope 1, 10 cells, stuck") that taps the rope when
  activated; Dynamic Type text styles (toolbar labels shrink, toolbar scrolls if
  needed); Reduce Motion makes Fit instant (ropes keep full speed, as on the web).
- **Safe areas:** the board fills the screen behind the controls and is fitted
  between them and the safe-area insets.
- `-level N` launch argument opens Journey level N.

### Not done, or different from the web game

- Tiles art style (Rope only); keyboard play.
- Hints and replanning run synchronously with the worker's budgets (900 / 5000
  nodes), as in Flutter; no cancellable background planner.
- Pop melody follows the exit count (as in Flutter), not the combo count.
- Audio: pop/reflect/win clips are cached per chord and variant (a cached pop
  always has the same volume); 8 effect voices instead of 40; the thinking
  check happens up to a bar early; 44.1 kHz mono.
- App icon is the 512 px web icon upscaled; needs real art.
- No device testing.

## 2. Parity

`swift test -c release` in `ios/MonkeyFistKit`. Reference data is read straight
from the repository.

| Set | Cases | Result |
| --- | ---: | --- |
| Journey levels 1–120: grid, W, H, layoutKey, par, rope count vs `web/scripts/grid-journey-measurements.json` | 120 | **120/120 identical** |
| Custom sample vs `moonbit/tests/custom-expected.json`: layoutKey, par, exact, ropes, full plan | 15 | **15/15 identical** |
| Invalid set codes refused; lower-case code parses and round-trips | 6 | pass |
| mulberry32/FNV-1a vs V8 values; stable sort; Math.round, floor division, toFixed ties | 3 | pass |

Also: ten Journey levels (square, Hex, mirrors, springs, both) played through
`GameState` by the par plan each earn three stars with the expected sounds;
auto-solve gives zero; undo and hint costs; hit-testing; chapter unlocks; six
touch-recognizer tests; twelve audio tests (90 cases).

## 3. Measurements

### Generation (same Mac, one level at a time)

| Engine | Mean | Median | Max | Total |
| --- | ---: | ---: | ---: | ---: |
| JS reference, Node 26.13 | 667 ms | 510 ms | 3080 ms | 80.0 s |
| Swift, release | 159 ms | 126 ms | 751 ms | 19.0 s |

Swift is 4.2× the JS on the same machine. Flutter's report had Dart AOT at 3.4×
the JS on a different (Linux x86) machine; not run side by side. All 120 levels
in parallel: 4.9 s wall clock on 6 cores. Phones will be slower.

### App size

| Build | Swift | Flutter |
| --- | ---: | ---: |
| Release arm64 `.app` | **2.7 MB** (executable 2.2 MB) | 17 MB (Flutter.framework 10 MB, App.framework 6.2 MB) |
| Zipped Payload / IPA | **1.2 MB** (unsigned) | 21.3 MB (exported) |

Flutter numbers are from the existing build in the main checkout's
`flutter/build/ios` (20 November), not rebuilt.

### Launch time

Simulator only (iPhone 17, release): process start to first drawn screen,
logged by the app, 0.76–2.26 s over 9 launches (median about 1.1 s). The
simulator shares the Mac's CPU and is noisy. `XCTApplicationLaunchMetric`
reported 11.3 s on average, which appears to include the UI-test harness
waiting for idle. No device number. Flutter was not compared (only a debug
simulator build exists here).

## 4. Did native Swift give anything real over Flutter?

- **Binary size: yes.** 2.7 MB vs 17 MB app bundle; 1.2 MB vs 21 MB zipped.
- **Generator speed: somewhat.** 4.2× the JS here, against Dart AOT's 3.4× elsewhere.
- **Gesture control: capability, not yet proven feel.** Per-`UITouch` tracking
  and cancellation; system edge gestures deferred and the Home indicator hidden
  during a puzzle, which the Flutter app does not set. Needs a device test.
- **Audio: simpler, not proven better.** No platform channel; chord-tuned
  effects as on the web; silent switch respected. Latency not measured.
- **Platform features:** VoiceOver play, Dynamic Type, ShareLink, gesture preferences.
- **Cost:** about 7,800 lines of Swift vs 9,600 of Dart, for iOS only.

## 5. Gesture handling

`TouchInput` ports `web/input.js`, fed one contact per `UITouch`: nearest rope
latched at touch-down (22 pt minimum radius), 42 pt drift (twice that while still
on the rope); held (≥2 s) and edge contacts never release ropes; edge contacts
never pan or pinch; no contact-size rejection; pinch needs two fresh moving
contacts ≥48 pt apart and ignores a stationary third finger; zoom only when
fitted cells are under 56 pt; pan only along overflowing axes; Fit eases 220 ms
or is instant with Reduce Motion; cancellation forgets a contact; all contacts
reset on backgrounding, layout, Settings and new levels.
`preferredScreenEdgesDeferringSystemGestures` = `.all` and
`prefersHomeIndicatorAutoHidden` = true during a puzzle, refreshed on screen
changes; status bar hidden. Deferral, not a lock.

## 6. Size

| Part | Swift | Dart |
| --- | ---: | ---: |
| Generator core | 3,980 | 4,473 |
| Game layer | 1,200 | 1,896 (incl. sounds, music, progress) |
| Audio | 907 | (in lib/game, lib/ui) |
| App UI | 1,736 | 3,216 |
| **Total** | **≈7,820** | **9,585** |
| Tests | 482 + 84 (UI) | 1,049 |

## 7. Where I stopped

Done: core with exact parity and tests; game layer, touch recognizer, audio
with tests; the app with Journey and Custom, progress, all puzzle controls,
results, zoom/pan, audio, settings, VoiceOver, gesture preferences; README and
this report. Not done: Tiles art, keyboard play, a background planner, icon
art, signing/TestFlight, device testing.

## On a real iPad (iPad mini 6), December 2026

Played side by side with the Flutter build, the Swift app felt laggy, and the
Flutter one snappier, so the port was paused here and `main` kept Flutter.
A touch trace (launch with `-traceTouches YES`; see `MonkeyFist/App/TouchTrace.swift`)
found:

- **Resting finger:** works. Taps with a second finger went through while one
  finger rested on the board's edge for seconds.
- **Sound blocked frames:** starting a stopped `AVAudioPlayerNode` took 8-21 ms on
  the main thread at each tap. The effect players now keep running between
  sounds (not yet measured on the device).
- **About 20 frames a second:** display-link steps came about 50 ms apart while
  the frame's own work (update and Core Graphics drawing) took under 1 ms. The
  likely cost is handing a full-screen CPU-drawn bitmap to the display every
  frame. `drawsAsynchronously` is now set (not yet measured); the real fix is
  drawing on the GPU (Metal, or a layer per rope that Core Animation moves).
- **Sound once went silent** after switching between apps; music kept playing.
  Not reproduced or explained.
