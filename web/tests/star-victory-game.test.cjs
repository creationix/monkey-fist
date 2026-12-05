const test = require('node:test'), assert = require('node:assert/strict');
const { base, launch, ready, settle, solve } = require('./browser-helpers.cjs');

test('manual results select the earned celebration and auto-solve selects calm zero stars once, on both grids', { timeout: 90000 }, async () => {
  const browser = await launch();
  try {
    for (const grid of ['S', 'H']) {
      const page = await browser.newPage({ viewport: { width: 390, height: 844 } }), errors = [];
      page.on('pageerror', error => errors.push(error.message));
      await page.addInitScript(() => { requestAnimationFrame = () => 0; });
      await page.goto(base + `?set=U3-${grid}-1-1-8-8-1-N-TRIUMPH`); await ready(page);
      for (const stars of [3, 2, 1, 0]) {
        await page.evaluate(() => { window.__wins = []; sfx.win = stars => __wins.push(stars); });
        if (stars === 2 || stars === 1) {
          await page.click('#hint');
          // A hint costs one tap: one for two stars, three for one.
          if (stars === 1) for (let k = 0; k < 2; k++) { await page.evaluate(() => __game.update(4)); await page.click('#hint'); }
        }
        if (stars) {
          assert.deepEqual(await page.evaluate(() => __wins), []);
          const result = await solve(page);
          assert.equal(result.ended, true);
          assert.equal(result.taps - result.par, stars === 3 ? 0 : stars === 2 ? 1 : 3);
        } else {
          await page.click('#autoSolve');
          assert.deepEqual(await page.evaluate(() => __wins), [], 'auto-solve stays quiet while its animation runs');
          assert.equal(await page.locator('#result').isVisible(), false);
          await settle(page);
        }
        assert.equal(await page.locator('#stars').getAttribute('aria-label'), stars + ' out of 3 stars');
        assert.deepEqual(await page.evaluate(() => __wins), [stars], 'the result plays only its matching ending');
        await page.evaluate(() => { for (let n = 0; n < 20; n++) __game.update(.05); });
        assert.deepEqual(await page.evaluate(() => __wins), [stars], 'settled results never repeat the victory sound');
        if (stars) { await page.click('#again'); await ready(page); }
      }
      assert.deepEqual(errors, []); await page.close();
    }
  } finally { await browser.close(); }
});

test('a clear under par earns a crown, its fanfare and a crown on Levels', { timeout: 60000 }, async () => {
  const browser = await launch();
  try {
    const page = await browser.newPage({ viewport: { width: 390, height: 844 } }), errors = [];
    page.on('pageerror', error => errors.push(error.message)); await page.addInitScript(() => { requestAnimationFrame = () => 0; });
    await page.goto(base + '?set=U3-S-1-1-8-8-1-N-TRIUMPH'); await ready(page);
    // A par one above the plan's, as when the generator's search missed a shorter route.
    await page.evaluate(() => { window.__wins = []; sfx.win = stars => __wins.push(stars); __game.G.level.par++; });
    const result = await solve(page); assert.equal(result.taps, result.par - 1);
    assert.equal(await page.locator('#resultTitle').textContent(), 'Under par!');
    assert.equal(await page.locator('#stars').getAttribute('aria-label'), '3 out of 3 stars and a crown');
    assert.equal(await page.locator('#stars .crown').count(), 1);
    assert.deepEqual(await page.evaluate(() => __wins), [4]);
    assert.equal(await page.evaluate(() => save.sets[MFGame.code(opts)][0].crown), true);
    // At par, no crown, and the earlier crowned score stays.
    await page.click('#again'); await ready(page); await page.evaluate(par => { __wins = []; __game.G.level.par = par; }, result.par - 1);
    await solve(page);
    assert.equal(await page.locator('#resultTitle').textContent(), 'Untangled!');
    assert.equal(await page.locator('#stars .crown').count(), 0); assert.deepEqual(await page.evaluate(() => __wins), [3]);
    assert.equal(await page.evaluate(() => save.sets[MFGame.code(opts)][0].crown), true);
    await page.evaluate(() => { $('result').close(); renderChooser(); });
    assert.ok((await page.locator('#grid button[data-level="1"]').getAttribute('aria-label')).endsWith('3 stars and a crown'));
    assert.equal(await page.locator('#grid button[data-level="1"] small .crown').count(), 1);
    assert.deepEqual(errors, []); await page.close();
  } finally { await browser.close(); }
});
