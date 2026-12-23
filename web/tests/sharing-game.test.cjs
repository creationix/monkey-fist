const test = require('node:test'), assert = require('node:assert/strict');
const { base, launch, ready, settle, solve } = require('./browser-helpers.cjs');

// The plays the page sends, answered here so none reaches the table.
async function plays(page) {
  const sent = [];
  await page.route('**/_revision/sql/submit-play', route => {
    sent.push(route.request().postDataJSON());
    return route.fulfill({ contentType: 'application/json', body: '{"rows":[],"changes":1,"lastInsertRowid":1}' });
  });
  return sent;
}
const sharingLoaded = page => page.waitForFunction(() => document.documentElement.classList.contains('feedback'));

test('a finished level is shared with its moves, and the switch in Settings stops it', { timeout: 90000 }, async () => {
  const browser = await launch();
  try {
    const page = await browser.newPage({ viewport: { width: 390, height: 844 } }), errors = [];
    page.on('pageerror', error => errors.push(error.message));
    await page.addInitScript(() => { requestAnimationFrame = () => 0; localStorage.removeItem('revision:sharing'); });
    const sent = await plays(page);
    await page.goto(base + '?set=U3-S-1-1-8-8-2-N-TRIUMPH'); await ready(page); await sharingLoaded(page);

    // On the web it's on until they say otherwise, and Levels says so.
    await page.click('#levels');
    assert.equal(await page.locator('#sharingNote').isVisible(), true);
    await page.click('#play');

    // A hint, a tap, an undo, then the rest by hand.
    await page.click('#hint');
    const first = await page.evaluate(() => { const hinted = __game.G.hint; __game.update(4); return hinted; });
    await page.evaluate(i => { __game.tap(i); }, first); await settle(page);
    await page.click('#undo');
    const result = await solve(page); assert.equal(result.ended, true);
    await page.waitForFunction(() => true); // the send starts in finish(); let its request go
    assert.equal(sent.length, 1);
    const [{ id, build, channel, log }] = sent, play = JSON.parse(log);
    assert.match(id, /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);
    assert.equal(channel, 'web'); assert.ok(build.length > 0 && build.length <= 64, 'the version revision gives the page');
    assert.ok(log.length <= 30000);
    assert.deepEqual({ ...play, moves: null, ms: null }, { v: 1, set: 'U3-S-1-1-8-8-2-N-TRIUMPH', level: 1, grid: await page.evaluate(() => MFGame.GRID_VERSION),
      speed: 'normal', art: 'rope', moves: null, taps: result.taps, par: result.par, stars: 1, crown: false, auto: false, ms: null });
    const [hinted, tapped, undone, ...rest] = play.moves;
    assert.deepEqual(hinted.slice(1), ['hint', first]);
    assert.deepEqual(tapped.slice(1), [first, 'touch'], 'a tap no pointer made is recorded as the last kind seen');
    assert.deepEqual(undone.slice(1), ['undo']);
    assert.ok(rest.length > 0 && rest.every(move => Number.isInteger(move[1]) && ['mouse', 'keyboard', 'auto'].includes(move[2])), JSON.stringify(rest));
    assert.equal(play.moves.filter(move => move[2] !== 'auto').length, result.taps, 'every tap, the hint and the undo count');
    const times = play.moves.map(move => move[0]);
    assert.deepEqual(times, times.slice().sort((a, b) => a - b)); assert.ok(times.at(-1) <= play.ms);

    // Auto-solve's taps are the game's own.
    await page.click('#again'); await ready(page);
    await page.click('#autoSolve'); await settle(page);
    assert.equal(sent.length, 2);
    const solved = JSON.parse(sent[1].log);
    assert.notEqual(sent[1].id, id, 'each play has its own id');
    assert.equal(solved.auto, true); assert.equal(solved.stars, 0);
    assert.ok(solved.moves.length > 0 && solved.moves.every(move => move[2] === 'auto'));

    // The switch: off stops the next send, hides the note, and is kept on the device.
    await page.click('#resultLevels'); await page.click('#homeSettings');
    assert.equal(await page.locator('#sharing').isChecked(), true);
    assert.equal(await page.locator('#oled').isChecked(), false, 'the two switches are separate');
    await page.click('label.sharing');
    assert.equal(await page.evaluate(() => localStorage.getItem('revision:sharing')), 'off');
    assert.equal(await page.locator('#oled').isChecked(), false);
    await page.click('#closeSettings');
    assert.equal(await page.locator('#sharingNote').isVisible(), false);
    await page.click('#play'); await ready(page);
    assert.equal((await solve(page)).ended, true);
    assert.equal(sent.length, 2);

    // And back on, from the note's own link once it shows again.
    await page.click('#resultLevels'); await page.click('#homeSettings'); await page.click('label.sharing');
    assert.equal(await page.evaluate(() => localStorage.getItem('revision:sharing')), 'on');
    await page.click('#closeSettings');
    await page.click('#sharingSettings');
    assert.equal(await page.locator('#settings').isVisible(), true);
    assert.deepEqual(errors, []);
  } finally { await browser.close(); }
});

test('the other tests share nothing: sharing is off in a page made the usual way', { timeout: 60000 }, async () => {
  const browser = await launch();
  try {
    const page = await browser.newPage({ viewport: { width: 390, height: 844 } });
    await page.addInitScript(() => { requestAnimationFrame = () => 0; });
    const sent = await plays(page);
    await page.goto(base + '?set=U3-S-1-1-8-8-1-N-TRIUMPH'); await ready(page); await sharingLoaded(page);
    assert.equal(await page.locator('#sharing').isChecked(), false);
    assert.equal((await solve(page)).ended, true);
    assert.deepEqual(sent, []);
  } finally { await browser.close(); }
});
