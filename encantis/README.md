# The core in Encantis

The game's board generator and its rules of play, written in
[Encantis](https://github.com/creationix/encantis), for the web game and the native apps
alike. Every board, every tap and its route, every knot, frozen rope, hint and auto-solve
route comes from here, on every platform:

- **Web:** compiled to plain WebAssembly with no imports. `dist/core.wasm` is tracked,
  since the game has no build step; the web game loads it through `web/encantis`, a
  link to this folder.
- **Native apps:** the same program as C, from `encantis lib --release`: the wasm2c translation of
  the same release build as `dist/core.wasm`. `c/` is tracked, so
  building the apps doesn't need Encantis or wabt; `flutter/hook/build.dart` compiles
  it into each app, and `flutter/lib/core/generator.dart` calls it through dart:ffi
  (`generateCode`, and `Rules` for play).

- `src/`: the generator. `core.ents` lists the exports; `journey.ents` is written
  from `web/grid-journey.js` by `scripts/journey.cjs`.
- `web/generator.js`: the glue, behind `MFGame.generate`'s interface, and `rules`, the rules of
  play with `MFGame`'s call shapes, which `web/app.js` and its worker use. The game has
  no other generator: `web/grid-generator.js`, the JS it was ported from, is used
  only in Node, by the Journey builder and the tests.
- `build.sh`: writes the Journey table, runs each module's inline tests and builds
  `dist/core.wasm` and `c/` (`ENCANTIS` names the compiler; `c/` needs wabt's `wasm2c`,
  from `brew install wabt`).
- `versions`: the Encantis and wabt versions the output is built with. `build.sh`
  refuses any other, and CI installs these. To update, change it, run `build.sh`, and
  commit the output with it. CI (`generator-reproducible.yml`) rebuilds everything with
  these on Linux and fails if it differs from what's committed.
- `tests/generator.test.cjs`: the Journey as measured, square levels as the JS makes
  them, every level solved at par (`node --test encantis/tests/`).
- `tests/rules.test.cjs`: the rules of play against the game's JavaScript rules
  (`web/game-engine.js`), call by call over random play on both grids: every tap's event,
  distance, route and paths after, allFree, frozen ropes, knots, replays, guides and the
  features in reach.
- `tests/assist.test.cjs`: the play exports against the game's rules. `guide()` searches
  as far for a hint as for an auto-solve (`route_budget`, in `gen.ents`), and `knotted()`
  is true exactly where no rope can move.

After changing the Journey plan, run `node web/scripts/build-grid-journey.cjs` (it
searches seeds with this generator), then `encantis/build.sh`, and `node flutter/tool/gen_journey.cjs` for the apps' tests.
