// Hex boards by the core's rules: movement in all six directions, and the guide's answers
// against an independent exhaustive search.
const test = require('node:test');
const assert = require('node:assert/strict');
const G = require('../game-engine'), { C, R, inside } = require('./core.cjs'), { mulberry32, hashString } = require('../random');
// Small woven Hex boards from the game's generator.
const small = (seed, difficulty = 30) => C.generate({ grid: 'hex', width: 4, height: 5, min: difficulty, max: difficulty, count: 1, seed, index: 0 });
const p = (q, r) => ({ q, r });

test('hex neighbours have equal spacing; all six directions slide, collide, and animate full exits', () => {
  const center = p(2, 5);
  for (const d of G.DIRS) {
    const a = G.project(center, { grid: 'hex' }), b = G.project(G.add(center, d), { grid: 'hex' });
    assert.ok(Math.abs(Math.hypot(a.x - b.x, a.y - b.y) - 1) < 1e-10);
    const rope = [G.add(center, d, -2), G.add(center, d, -1), center];
    const blocker = [G.add(center, d, 3), G.add(center, d, 4)];
    const level = { grid: 'hex', W: 11, H: 11, mirrors: [], springs: [], ropes: [rope, blocker] }, move = R.tap(level, level.ropes, 0);
    assert.equal(move.event, 'slide'); assert.equal(move.distance, 2);
    assert.deepEqual(move.paths[0].at(-1), G.add(center, d, 2));
    assert.equal(R.tap(level, move.paths, 0), null);
    const out = R.tap(level, [rope, null], 0); assert.equal(out.event, 'exit');
    assert.ok(out.route.slice(-rope.length).every(p => !inside(level, p)), 'tail exits fully');
    assert.deepEqual(level.ropes[0], rope, 'transition is pure');
  }
});

test('the guide finds routes and knots; auto releases are free', () => {
  const b = small('SOLVER', 60);
  const result = R.guide(b, b.ropes, b.plan); assert.equal(result.solved, true); assert.equal(R.replay(b, result.moves).solved, true);
  const stuck = { grid: 'hex', W: 8, H: 5, mirrors: [], springs: [], ropes: [[p(0, 2), p(1, 2)], [p(3, 2), p(2, 2)]] };
  assert.equal(R.guide(stuck, stuck.ropes).solved, false);
  const free = { grid: 'hex', W: 5, H: 5, mirrors: [], springs: [], ropes: [[p(0, 0), p(1, 0)], [p(0, 2), p(1, 2)]] };
  assert.equal(R.replay(free, [0, 1]).taps, 1);
});

test('the guide agrees with an exhaustive search over random play on small boards', () => {
  const rng = mulberry32(hashString('COMPACT-CROSSCHECK'));
  let knots = 0, routes = 0;
  for (let seed = 0; seed < 20; seed++) {
    const b = small('SMALL' + seed, 100);
    let paths = b.ropes;
    for (let step = 0; step < 20; step++) {
      // Exhaust this small state space independently, tap by tap.
      const seen = new Set();
      function reference(state) {
        if (state.every(p => !p)) return true;
        const key = JSON.stringify(state); if (seen.has(key)) return false; seen.add(key);
        return state.some((p, i) => { const m = p && R.tap(b, state, i); return m && reference(m.paths); });
      }
      const possible = reference(paths), answer = R.guide(b, paths);
      assert.equal(answer.solved, possible);
      if (possible) { routes++; assert.equal(R.replay(b, answer.moves, paths).solved, true, 'the route it gives solves'); } else knots++;
      const available = paths.flatMap((p, i) => { const m = p && R.tap(b, paths, i); return m ? [m] : []; });
      if (!available.length) break;
      paths = available[Math.floor(rng() * available.length)].paths;
    }
  }
  assert.ok(knots > 0 && routes > 0, `random play should reach knots (${knots}) and solvable positions (${routes})`);
});
