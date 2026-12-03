// dist/core.wasm, through web/generator.js: the Journey as the builder measured it,
// square levels as grid-generator.js makes them, and Hex levels that solve at par.
const test = require('node:test'), assert = require('node:assert/strict');
const G = globalThis.MFGame = require('../../web/game-engine.js');
const C = require('../web/generator.js').local();
const journey = require('../../web/scripts/grid-journey-measurements.json');

test('every Journey level is the one the builder measured, and solves at par by the game\'s rules', () => {
  const bad = [];
  for (let index = 0; index < 120; index++) {
    const b = C.generate({ ...G.DEFAULT, index }), m = journey[index], played = G.replay(b, b.plan);
    if (b.layoutKey !== m.layoutKey || b.par !== m.par || b.ropes.length !== m.ropeCount || b.grid !== m.grid || b.W !== m.W || b.H !== m.H ||
      !played.solved || played.taps !== b.par) bad.push(index + 1);
  }
  assert.deepEqual(bad, []);
});

const custom = [['square', 6, 6, 'A'], ['square', 8, 11, 'B'], ['hex', 6, 6, 'C'], ['hex', 9, 12, 'D']].flatMap(([grid, width, height, seed]) =>
  [false, true].map(mirrors => ({ grid, width, height, min: 30, max: 70, count: 4, mirrors, springs: mirrors && grid === 'hex', seed })));

test('square levels are grid-generator.js\'s own, and every level solves at its par', () => {
  for (const options of custom) for (let index = 0; index < options.count; index++) {
    const b = C.generate({ ...options, index }), played = G.replay(b, b.plan), what = G.code(options) + ' #' + index;
    assert.equal(played.solved, true, what); assert.equal(played.taps, b.par, what);
    if (options.grid === 'square') assert.equal(b.layoutKey, G.generate({ ...options, index }).layoutKey, what);
  }
});
