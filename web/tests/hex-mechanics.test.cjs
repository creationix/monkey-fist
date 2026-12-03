// Hex mirrors, by the core's rules: reflections are geometric, and a head stopped on a mirror
// resumes in the reflected direction.
const test = require('node:test'), assert = require('node:assert/strict');
const G = require('../game-engine'), { R, inside } = require('./core.cjs');
const p = (q, r) => ({ q, r }), hex = { grid: 'hex' };
const reflect = (d, axis) => (2 * axis - d + 6) % 6;

test('all six approaches reflect geometrically on both sides of all three mirror axes', () => {
  for (let axis = 0; axis < 3; axis++) for (let d = 0; d < 6; d++) {
    const at = d => G.project(G.add(p(0, 0), G.DIRS[d]), hex), u = at(axis), v = at(d), reflected = at(reflect(d, axis)), dot = u.x * v.x + u.y * v.y;
    assert.ok(Math.hypot(reflected.x - (2 * dot * u.x - v.x), reflected.y - (2 * dot * u.y - v.y)) < 1e-10);
    assert.equal(reflect(reflect(d, axis), axis), d, 'two-sided and reversible');
    const center = p(2, 5), path = [-2, -1].map(n => G.add(center, G.DIRS[d], n));
    const b = { grid: 'hex', W: 12, H: 12, mirrors: [{ cell: center, axis }], springs: [], ropes: [path] }, move = R.tap(b, b.ropes, 0);
    assert.equal(move.event, 'exit'); assert.deepEqual(move.route[3], G.add(center, G.DIRS[reflect(d, axis)]));
    assert.ok(move.route.slice(-path.length).every(cell => !inside(b, cell)), 'tail leaves completely');
  }
});

test('a head stopped on a mirror resumes in the reflected direction; loops are knots and never overlap the body', () => {
  const b = { grid: 'hex', W: 8, H: 8, mirrors: [{ cell: p(2, 3), axis: 1 }], springs: [], ropes: [[p(0, 3), p(1, 3)], [p(1, 4), p(2, 4)]] };
  const moved = R.tap(b, b.ropes, 0);
  assert.equal(moved.event, 'slide'); assert.deepEqual(moved.paths[0].at(-1), p(2, 3));
  assert.deepEqual(G.direction(b, moved.paths[0]), G.DIRS[2]);
  assert.equal(R.tap(b, moved.paths, 0), null);
  const freed = [moved.paths[0], null], next = R.tap(b, freed, 0);
  assert.deepEqual(next.route[2], p(1, 4)); assert.equal(next.event, 'exit');
  const loop = { grid: 'hex', W: 6, H: 6, mirrors: [{ cell: p(2, 1), axis: 1 }, { cell: p(0, 3), axis: 0 }, { cell: p(0, 1), axis: 2 }], springs: [], ropes: [[p(1, 1), p(2, 1)]] };
  assert.equal(R.guide(loop, loop.ropes).solved, false);
  let paths = loop.ropes;
  for (let i = 0; i < 20; i++) {
    const move = R.tap(loop, paths, 0); if (!move) break; paths = move.paths;
    assert.equal(new Set(paths[0].map(c => c.q + ',' + c.r)).size, paths[0].length);
  }
});
