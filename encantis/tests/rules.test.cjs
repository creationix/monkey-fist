// The core's rules of play (the rules object of web/generator.js) give exactly what the
// game's JavaScript rules (web/game-engine.js) give: every tap, with its event, distance,
// route and paths after; allFree, frozenRopes, knots, replays, guides and the features in
// reach. Over random play on square and Hex boards, with and without mirrors and springs.
const test = require('node:test'), assert = require('node:assert/strict');
const G = globalThis.MFGame = require('../../web/game-engine.js');
const C = require('../web/generator.js').local(), R = C.rules;

const sets = [
  ...[0, 9, 19, 39, 59, 79, 99, 119].map(index => ({ ...G.DEFAULT, index })),
  ...[0, 3, 7].map(index => ({ kind: 'custom', grid: 'square', seed: 'RULES', min: 40, max: 90, count: 8, width: 9, height: 11, mirrors: true, springs: true, index })),
  ...[0, 3, 7].map(index => ({ kind: 'custom', grid: 'hex', seed: 'RULES', min: 40, max: 90, count: 8, width: 9, height: 11, mirrors: true, springs: true, index })),
  ...[1, 5].map(index => ({ kind: 'custom', grid: 'mixed', seed: 'PLAIN', min: 20, max: 80, count: 8, width: 8, height: 10, mirrors: false, springs: false, index })),
];
const levels = sets.map(o => C.generate(o));
let seed = 11;
const random = n => (seed = (seed * 1103515245 + 12345) >>> 0) % n;
const sorted = a => [...a].sort();

// Random play from the start of each level, calling check at every position on the way.
function play(each, games = 4, steps = 40) {
  for (const b of levels) for (let game = 0; game < games; game++) {
    let paths = b.ropes;
    for (let step = 0; step < steps && paths.some(Boolean); step++) {
      each(b, paths, `${b.grid} ${b.W}x${b.H} game ${game} step ${step}`);
      const open = paths.map((p, i) => p && G.tap(b, paths, i) ? i : -1).filter(i => i >= 0);
      if (!open.length) break;
      paths = G.tap(b, paths, open[random(open.length)]).paths;
    }
  }
}

test('the levels cover both grids, mirrors and springs', () => {
  assert.ok(levels.some(b => b.grid === 'hex') && levels.some(b => b.grid === 'square'));
  for (const grid of ['square', 'hex']) {
    assert.ok(levels.some(b => b.grid === grid && b.mirrors.length), grid + ' mirrors');
    assert.ok(levels.some(b => b.grid === grid && b.springs.length), grid + ' springs');
  }
});

test('every tap: allowed or not, its event, distance, route and the paths after', () => {
  let taps = 0, events = new Set();
  play((b, paths, where) => {
    for (let i = 0; i < paths.length; i++) {
      const js = G.tap(b, paths, i), core = R.tap(b, paths, i);
      if (!js) { assert.equal(core, null, `${where}, rope ${i}`); continue; }
      assert.deepEqual(core, { paths: js.paths, event: js.event, distance: js.distance, route: js.route }, `${where}, rope ${i}`);
      taps++; events.add(js.event);
    }
  });
  assert.deepEqual(sorted(events), ['bounce', 'exit', 'slide']);
  assert.ok(taps > 1000, taps + ' taps');
});

test('allFree, frozenRopes and knots', () => {
  let knots = 0, frozen = 0;
  play((b, paths, where) => {
    assert.equal(R.allFree(b, paths), G.allFree(b, paths), where);
    const f = G.frozenRopes(b, paths); frozen += f.length > 0;
    assert.deepEqual(R.frozenRopes(b, paths), f, where);
    const knot = paths.some(Boolean) && !paths.some((p, i) => p && G.tap(b, paths, i)); knots += knot;
    assert.equal(R.knotted(b, paths), knot, where);
  });
  assert.ok(knots > 0 && frozen > 0, `knots ${knots}, frozen ${frozen}`);
});

test("replays of each level's plan, whole and cut short", () => {
  for (const b of levels) for (const n of [b.plan.length, Math.floor(b.plan.length / 2), 1]) {
    const moves = b.plan.slice(0, n), js = G.replay(b, moves);
    assert.deepEqual(R.replay(b, moves), { solved: js.solved, taps: js.taps }, `${b.layoutKey} ${n} moves`);
  }
});

test('guide, with the preferred order or none, as the JS searches with the same budget', () => {
  let solved = 0, knots = 0;
  play((b, paths, where) => {
    for (const prefer of [[], b.plan.filter(i => paths[i])]) {
      const js = G.guide(b, paths, 5000, prefer), core = R.guide(b, paths, prefer);
      const want = { solved: js.solved ?? null, nodes: js.nodes, moves: js.moves };
      if (want.solved === null) want.moves = [];
      assert.deepEqual(core, want, `${where}, prefer ${prefer.length}`);
      solved += js.solved === true; knots += js.solved === false;
    }
  }, 2, 25);
  assert.ok(solved > 0 && knots > 0, `solved ${solved}, knots ${knots}`);
});

test('the features some rope could still reach', () => {
  play((b, paths, where) => {
    for (const budget of [500, 10000]) assert.deepEqual(sorted(R.reachableFeatures(b, paths, budget)), sorted(G.reachableFeatures(b, paths, budget)), `${where}, budget ${budget}`);
  }, 2, 25);
});
