// The core's rules of play (encantis/web/generator.js's rules), checked by what must hold of
// every move rather than against another implementation: over random play and along each
// level's own solution, on Journey levels and custom boards with mirrors and springs.
const test = require('node:test'), assert = require('node:assert/strict');
const G = globalThis.MFGame = require('../../web/game-engine.js');
const C = require('../web/generator.js').local(), R = C.rules;

const key = p => p.q + ',' + p.r, same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const inside = (b, p) => { const q = b.grid === 'hex' ? p.q + Math.floor(p.r / 2) : p.q; return p.r >= 0 && p.r < b.H && q >= 0 && q < b.W; };
const journey = [0, 9, 29, 44, 59, 74, 89, 104, 119].map(index => C.generate({ ...G.DEFAULT, index }));
const custom = ['square', 'hex'].flatMap(grid => [0, 1, 2].map(index => C.generate({ grid, width: 9, height: 11, min: 60, max: 90, count: 3, mirrors: true, springs: true, seed: 'RULES', index })));
const boards = [...journey, ...custom];
// Random play from the start, seeded: every position it passes through, to the end or a knot.
function* positions(b, seed, steps = 60) {
  let paths = b.ropes;
  const random = n => (seed = (Math.imul(seed, 1103515245) + 12345) >>> 0) % n;
  for (let step = 0; step < steps; step++) {
    yield paths;
    const open = paths.flatMap((p, i) => p && R.tap(b, paths, i) ? [i] : []);
    if (!open.length) return;
    paths = R.tap(b, paths, open[random(open.length)]).paths;
  }
}

test('a tap moves only its rope, along its route, and the board stays untangled', () => {
  const events = new Set();
  for (const [n, b] of boards.entries()) for (const paths of positions(b, n + 1)) {
    const features = new Set(R.reachableFeatures(b, paths)), all = new Set([...b.mirrors.map(m => key(m.cell)), ...b.springs.map(key)]);
    for (let i = 0; i < paths.length; i++) {
      const path = paths[i], move = R.tap(b, paths, i), what = `${b.grid} ${b.layoutKey} rope ${i}`;
      if (!path) { assert.equal(move, null, what + ' has left'); continue; }
      if (!move) continue;
      events.add(move.event);
      assert.ok(same(move.route.slice(0, path.length), path), what + ': the route starts from the rope');
      assert.equal(move.distance, move.route.length - path.length, what);
      assert.ok(move.paths.every((p, j) => j === i || p === paths[j]), what + ': no other rope moves');
      const end = move.route.slice(-path.length);
      if (move.event === 'exit') { assert.equal(move.paths[i], null); assert.ok(end.every(c => !inside(b, c)), what + ': the tail leaves the board'); }
      else assert.ok(same(move.paths[i], move.event === 'bounce' ? end.reverse() : end), what + ': the rope rests where its route ends');
      const cells = move.paths.flatMap(p => p || []).map(key);
      assert.equal(new Set(cells).size, cells.length, what + ': ropes never overlap');
      for (const c of move.route.slice(path.length)) if (all.has(key(c))) assert.ok(features.has(key(c)), what + ': a feature it reaches was in reach');
    }
  }
  assert.deepEqual([...events].sort(), ['bounce', 'exit', 'slide']);
});

test('knots: knotted() exactly where no rope can move, and a frozen rope never moves again', () => {
  let knots = 0, frozen = 0;
  for (const [n, b] of boards.entries()) for (let game = 0; game < 4; game++) {
    let held = [];
    for (const paths of positions(b, 100 * n + game)) {
      const open = paths.some((p, i) => p && R.tap(b, paths, i)), left = paths.some(Boolean);
      assert.equal(R.knotted(b, paths), left && !open);
      if (left && !open) knots++;
      for (const i of held) assert.equal(R.tap(b, paths, i), null, 'a rope certified frozen moved');
      held = [...new Set([...held, ...R.frozenRopes(b, paths)])]; frozen = Math.max(frozen, held.length);
      if (!R.frozenRopes(b, paths).every(i => paths[i] && !R.tap(b, paths, i))) assert.fail('a frozen rope can move now');
    }
  }
  assert.ok(knots > 0 && frozen > 0, `random play should reach knots (${knots}) and frozen ropes (${frozen})`);
});

test('along every level\'s solution: the guide finds a route that solves, and once all ropes are free only exits remain', () => {
  for (const b of boards) {
    const replayed = R.replay(b, b.plan); assert.equal(replayed.solved, true); assert.equal(replayed.taps, b.par);
    assert.equal(R.allFree(b, b.ropes), false, 'a level starts with a blocked rope');
    let paths = b.ropes, free = false;
    for (const [step, i] of b.plan.entries()) {
      const guide = R.guide(b, paths), rest = b.plan.slice(step), what = `${b.layoutKey} step ${step}`;
      assert.equal(guide.solved, true, what); assert.equal(R.replay(b, guide.moves, paths).solved, true, what + ': its route solves');
      const kept = R.guide(b, paths, rest); assert.equal(kept.solved, true); assert.equal(kept.nodes, 0, what + ': the rest of the solution needs no search');
      free ||= R.allFree(b, paths);
      const move = R.tap(b, paths, i);
      if (free) assert.equal(move.event, 'exit', what + ': all free, so every rope exits');
      paths = move.paths;
    }
    assert.ok(free && paths.every(p => !p) && R.allFree(b, paths));
    assert.equal(R.guide(b, paths).solved, true);
  }
});

test('wander: a random route that clears the board near par, and not always the level\'s own plan', () => {
  for (const b of boards) {
    const routes = new Set();
    for (let seed = 1; seed <= 4; seed++) {
      const w = R.wander(b, b.ropes, b.plan, seed);
      assert.equal(w.solved, true, `level ${b.index}`);
      assert.ok(R.replay(b, w.moves).solved, `level ${b.index}, seed ${seed}`);
      // Ropes that leave go first, so the route stays near par.
      assert.ok(w.moves.length <= b.plan.length * 1.5 + 2, `level ${b.index}, seed ${seed}: ${w.moves.length} taps, par ${b.plan.length}`);
      routes.add(w.moves.join());
    }
    // Boards with more than a few ropes have other ways out, and the seeds find them.
    if (b.ropes.length >= 6) assert.ok([...routes].some(r => r !== b.plan.join()), `level ${b.index}`);
  }
});
