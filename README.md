# Monkey Fist

A tap-to-untangle puzzle with colorful braided ropes on square and hexagonal grids.

**Play:** https://monkey-fist.creationix.com/web/, or **[open the web game](web/)**
from wherever this page is served.

## Get the app

The apps are $0.99, once, with no ads or in-app purchases; buying one is the way
to support the game.

- **iPhone and iPad:** [App Store](https://apps.apple.com/app/id6842141603)
  (coming soon; in TestFlight now).
- **Android:** [Google Play](https://play.google.com/store/apps/details?id=com.creationix.monkeyfist)
  (coming soon; in closed testing now).
- **Mac and Windows:** the [latest release](https://github.com/creationix/monkey-fist/releases/latest)
  on GitHub (not signed yet: macOS asks you to allow it in Privacy & Security,
  and Windows SmartScreen asks you to choose Run anyway).

## Install the web game

The web game installs as an app that opens straight into the game and works
offline. Open the game (the link above, not this page), then:

- **iPhone and iPad (Safari):** tap Share, then **Add to Home Screen**.
- **Android (Chrome):** open the ⋮ menu and tap **Add to Home screen** or
  **Install app**.
- **Desktop (Chrome or Edge):** click the install icon at the right end of the
  address bar, or choose **Install Monkey Fist** from the menu.

The native apps (Android, iOS, macOS and Windows) are built from
[`flutter/`](flutter/README.md).

## Layout

The game has two front ends that share one design:

- [`web/`](web/README.md): the browser game in plain JavaScript, with no build
  step. It is the reference for how the game looks, sounds and feels.
- [`flutter/`](flutter/README.md): the native app for Android, iOS, iPadOS,
  macOS and Windows. It runs the same generator and rules of play as the web game, built as C.
- [`encantis/`](encantis/README.md): the generator and the rules of play in Encantis, compiled to
  WebAssembly for the web game and to C for the native apps. The game loads it through `web/encantis`, a link to
  this folder.

Native ports in Swift and Kotlin were tried and paused, since Flutter felt
snappier on a real iPad. They are kept on the `ios-swift` and `android-kotlin`
branches. The generator was in MoonBit before Encantis; it is in the history, and the
Encantis port's working branch, with its checks against the JS, is
`claude/moonbit-port`.

The web game is published on [revision](https://revision.studio), which deploys each push
to GitHub: main is served at https://monkey-fist.creationix.com/web/, its own domain (also
https://monkey-fist.revision.site/web/; see AGENTS.md). Releases are
tagged with `tools/release.sh`, one version for the web game and the native apps
(see [flutter/README.md](flutter/README.md#versions)). Workflows in
`.github/workflows` build the Android, macOS and Windows apps and check that the
iOS app compiles.
