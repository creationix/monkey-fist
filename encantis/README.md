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
  play with `MFGame`'s call shapes, which `web/app.js` and its worker use, and Node uses
  through `local()` (the Journey builder, the tests). The game has no other generator or rules.
- `build.sh`: writes the Journey table, runs each module's inline tests and builds
  `dist/core.wasm` and `c/` (`ENCANTIS` names the compiler; `c/` needs wabt's `wasm2c`,
  from `brew install wabt`).
- `versions`: the Encantis and wabt versions the output is built with. `build.sh`
  refuses any other, and CI installs these. To update, change it, run `build.sh`, and
  commit the output with it. CI (`generator-reproducible.yml`) rebuilds everything with
  these on Linux and fails if it differs from what's committed.
- `tests/generator.test.cjs`: the Journey as measured, and every level solved at par
  (`node --test encantis/tests/*.test.cjs`).
- `tests/rules.test.cjs`: what must hold of every move, over random play and along each
  level's solution, on Journey levels and custom boards with mirrors and springs: a tap moves
  only its rope, along its route, and never tangles the board; a feature a tap reaches was
  in reach; `knotted()` is true exactly where no rope can move, and a frozen rope never moves
  again; the guide's route solves, the rest of a solution needs no search, and once every
  rope is free only exits remain. The web game's tests (`web/tests/`) check hand-made
  boards: reflections, springs, shared spinners, knots, and the guide against an exhaustive
  search.

**Where it came from.** The core is a port of the game's JavaScript generator and rules,
which were the reference it was tested against, call by call, until they were removed. Comments
that say "the JS", or name a JS file (`levels.js`, `mechanics.js`, `hex/engine.js`,
`hex/mechanics.js`, `grid-generator.js`, `dependency-metrics.js`, and `game-engine.js`'s rules),
mean that code: `git show 55ec0be:web/levels.js` shows it, and likewise for the rest.

After changing the Journey plan, run `node web/scripts/build-grid-journey.cjs` (it
searches seeds with this generator), then `encantis/build.sh`, and `node flutter/tool/gen_journey.cjs` for the apps' tests.
