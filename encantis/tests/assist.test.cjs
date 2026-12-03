// dist/core.wasm's play exports, guide() and knotted(), against the game's rules
// (web/game-engine.js): a hint searches as far as an auto-solve, and a knot is a
// position where no rope can move.
const test = require('node:test'), assert = require('node:assert/strict');
const fs = require('fs'), path = require('path');
const G = globalThis.MFGame = require('../../web/game-engine.js');
const C = require('../web/generator.js').local();
const x = new WebAssembly.Instance(new WebAssembly.Module(fs.readFileSync(path.join(__dirname, '../dist/core.wasm'))), {}).exports;

// The input read_position reads (src/abi.ents): the board, then the paths and the preferred order.
const cells = p => [p.length, ...p.flatMap(c => [c.q, c.r])];
function position(b, paths, prefer = []) {
  const words = [b.grid === 'hex' ? 1 : 0, b.W, b.H, b.ropes.length, ...b.ropes.flatMap(cells),
    b.mirrors.length, ...b.mirrors.flatMap(m => [m.cell.q, m.cell.r, b.grid === 'hex' ? m.axis : m.slope === '\\' ? 1 : 0]),
    ...cells(b.springs), paths.length, ...paths.flatMap(p => p ? cells(p) : [0]), prefer.length, ...prefer];
  x.in_reset(); for (const w of words) x.in_push(w);
}
const solved = () => x.out_get(0);  // guide's first word: 1, 0 for a knot, -1 out of budget

test('guide() finds a route wherever an auto-solve would (level 60, one tap in)', () => {
  const b = C.generate({ ...G.DEFAULT, index: 59 });
  let checked = 0;
  for (let i = 0; i < b.ropes.length; i++) {
    const move = G.tap(b, b.ropes, i);
    if (!move) continue;
    if (G.solve(b, move.paths, 900).solved === true || G.solve(b, move.paths, 5000).solved !== true) continue;
    position(b, move.paths); x.guide();
    assert.equal(solved(), 1, 'rope ' + i + ' moved first');
    checked++;
  }
  assert.ok(checked > 0, 'level 60 should have positions a 900-node search misses');
});

test('knotted() is true exactly where no rope can move', () => {
  let knots = 0, free = 0, seed = 7;
  const random = n => (seed = (seed * 1103515245 + 12345) >>> 0) % n;
  for (const index of [9, 29, 59, 89, 119]) {
    const b = C.generate({ ...G.DEFAULT, index });
    for (let game = 0; game < 6; game++) {
      let paths = b.ropes;
      for (let step = 0; step < 50 && paths.some(Boolean); step++) {
        const open = paths.map((p, i) => p && G.tap(b, paths, i) ? i : -1).filter(i => i >= 0);
        position(b, paths);
        assert.equal(x.knotted(), open.length ? 0 : 1, `level ${index + 1}, step ${step}`);
        if (!open.length) { knots++; break; }
        free++; paths = G.tap(b, paths, open[random(open.length)]).paths;
      }
    }
  }
  assert.ok(knots > 0 && free > 0, `random play should reach knots (${knots}) and free positions (${free})`);
});
