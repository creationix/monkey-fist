# Monkey Fist

A tap-to-untangle puzzle with colorful braided ropes on square and hexagonal grids.

**Play:** https://monkey-fist.revision.site/web/, or **[open the web game](web/)**
from wherever this page is served.

## Install the web game

The web game installs as an app that opens straight into the game and works
offline. Open the game (the link above, not this page), then:

- **iPhone and iPad (Safari):** tap Share, then **Add to Home Screen**.
- **Android (Chrome):** open the ⋮ menu and tap **Add to Home screen** or
  **Install app**.
- **Desktop (Chrome or Edge):** click the install icon at the right end of the
  address bar, or choose **Install Monkey Fist** from the menu.

The native apps (Android, iOS, macOS and Windows) are built from
[`flutter/`](flutter/README.md); each release on GitHub has the Android, macOS
and Windows downloads.

## Layout

The game has two front ends, and a generator port, that share one design and
generate the same levels:

- [`web/`](web/README.md): the browser game in plain JavaScript, with no build
  step. It is the reference for rules and generation.
- [`flutter/`](flutter/README.md): the native app for Android, iOS, iPadOS,
  macOS and Windows, with the generator ported to Dart.
- [`moonbit/`](moonbit/README.md): the generator in MoonBit, compiled to
  WebAssembly. The web game loads it through `web/moonbit`, a link to this folder.

Native ports in Swift and Kotlin were tried and paused, since Flutter felt
snappier on a real iPad. They are kept on the `ios-swift` and `android-kotlin`
branches.

The web game is published on [revision](https://revision.studio): `git push revision main`
serves it at https://monkey-fist.revision.site/web/ (see AGENTS.md). Releases are
tagged with `tools/release.sh`, one version for the web game and the native apps
(see [flutter/README.md](flutter/README.md#versions)). Workflows in
`.github/workflows` build the Android, macOS and Windows apps and check that the
iOS app compiles.
