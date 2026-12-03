# The generator in Encantis

The web game's board generator, written in [Encantis](https://github.com/creationix/encantis)
and compiled to plain WebAssembly with no imports. `dist/core.wasm` is tracked, since
the game has no build step; the web game loads it through `web/encantis`, a link to
this folder.

- `src/`: the generator. `core.ents` lists the exports; `journey.ents` is written
  from `web/grid-journey.js` by `scripts/journey.cjs`.
- `web/generator.js`: the glue, behind `MFGame.generate`'s interface. The game has
  no other generator: `web/grid-generator.js`, the JS it was ported from, is used
  only in Node, by the Journey builder and the tests.
- `build.sh`: writes the Journey table, runs each module's inline tests and builds
  `dist/core.wasm` (`ENCANTIS` names the compiler, 0.5.0 or later).
- `tests/generator.test.cjs`: the Journey as measured, square levels as the JS makes
  them, every level solved at par (`node --test encantis/tests/`).

After changing the Journey plan, run `node web/scripts/build-grid-journey.cjs` (it
searches seeds with this generator), then `encantis/build.sh`.
