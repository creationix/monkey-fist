const test = require('node:test'), assert = require('node:assert/strict');
const { base, launch, ready } = require('./browser-helpers.cjs');
const G = require('../game-engine.js'), { C, R } = require('./core.cjs');

test('guidance removes redundant certificate taps before trying a new search', () => {
  for (const grid of ['square', 'hex']) {
    const level = C.generate({ grid, seed: 'BRAID', count: 1, min: 70, max: 70, mirrors: true, springs: true });
    const doubled = level.plan.flatMap(i => [i, ...(R.tap(level, level.ropes, i)?.event === 'exit' ? [i] : [])]);
    const guide = R.guide(level, level.ropes, doubled);
    assert.equal(guide.solved, true); assert.equal(guide.nodes, 0); assert.equal(R.replay(level, guide.moves).solved, true);
  }
});

test('off-certificate moves search in a worker; undo and restart reject stale answers', { timeout: 60000 }, async () => {
  const browser = await launch();
  try {
    const page = await browser.newPage(); await page.addInitScript(() => { requestAnimationFrame = () => 0; });
    for (const grid of ['S', 'H']) {
      await page.goto(base + `?set=U3-${grid}-100-100-8-8-1-MS-BRAID`); await ready(page);
      const original = await page.evaluate(() => JSON.stringify(__game.G.paths));
      const state = await page.evaluate(() => {
        const g = __game.G, i = g.paths.findLastIndex((p, i) => p && i !== g.plan[0] && MFRules.tap(g.level, g.paths, i));
        __game.tap(i); return { solving: g.solving, moving: g.moves.size };
      });
      assert.equal(state.solving, true); assert.equal(state.moving, 1);
      await page.evaluate(() => __game.undo());
      await page.waitForFunction(() => !__game.G.solving, null, { polling: 25 });
      assert.equal(await page.evaluate(() => JSON.stringify(__game.G.paths)), original);
      assert.equal(await page.evaluate(() => MFRules.replay(__game.G.level, __game.G.plan, __game.G.paths).solved), true);
      // An off-certificate move that keeps the board solvable, so the hint finds a route.
      await page.evaluate(() => { const g = __game.G, i = g.paths.findLastIndex((p, i) => { const m = p && i !== g.plan[0] && MFRules.tap(g.level, g.paths, i); return m && MFRules.guide(g.level, m.paths).solved === true; }); __game.tap(i); __game.hint(); });
      await page.waitForFunction(() => !__game.G.solving, null, { polling: 25 });
      assert.equal(await page.evaluate(() => __game.G.taps), 2, 'the undone tap is refunded, and the hint charges only after the worker finds a route');
      assert.equal(await page.evaluate(() => MFRules.replay(__game.G.level, __game.G.plan, __game.G.paths).solved), true);
      await page.evaluate(() => { __game.G.plan = []; __game.hint(); return __game.start(0); });
      assert.equal(await page.evaluate(() => __game.G.taps), 0);
      assert.equal(await page.evaluate(() => JSON.stringify(__game.G.paths)), original);
      assert.equal(await page.evaluate(() => __game.G.solving), false);
    }
  } finally { await browser.close(); }
});

test('a search that runs out before an answer says the board is possibly knotted (#23)', { timeout: 60000 }, async () => {
  const browser = await launch();
  try {
    const page = await browser.newPage(), errors = []; page.on('pageerror', e => errors.push(e.message));
    await page.addInitScript(() => { requestAnimationFrame = () => 0; });
    await page.goto(base + '?set=U3-S-100-100-8-8-1-MS-BRAID'); await ready(page);
    // The worker answers as a search that used up its budget: no route, and none proven missing.
    await page.evaluate(() => { startWorker = (message, receive) => { setTimeout(() => receive({ solution: { solved: null, moves: [], nodes: 5000 } })); return { terminate() {} }; }; });
    await page.evaluate(() => { const g = __game.G, i = g.paths.findLastIndex((p, i) => p && i !== g.plan[0] && MFRules.tap(g.level, g.paths, i)); __game.tap(i); });
    await page.waitForFunction(() => !__game.G.solving, null, { polling: 25 });
    assert.equal(await page.locator('#notice').textContent(), 'Possibly knotted. Undo if you’re stuck.');
    assert.equal(await page.evaluate(() => __game.G.lost), false, 'not proven, so hints and undo stay as they are');
    await page.evaluate(() => __game.hint()); await page.waitForFunction(() => !__game.G.solving, null, { polling: 25 });
    assert.equal(await page.locator('#notice').textContent(), 'Possibly knotted. Try undo.');
    assert.deepEqual(errors, []);
  } finally { await browser.close(); }
});
