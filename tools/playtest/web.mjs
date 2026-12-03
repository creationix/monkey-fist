// A play test of the web game in Safari on a real iPhone or iPad, driven over
// WebDriver: the same levels and steps as flutter/integration_test/play_test.dart,
// so the two reports and screenshot sets can be compared.
//
//   safaridriver -p 4723 &   (once; on the device, Settings > Apps > Safari >
//                             Advanced: turn on Web Inspector and Remote Automation)
//   node tools/playtest/web.mjs <device UDID> [url]
//
// Screenshots and report.json land in build/playtest/web/. The test unlocks every
// Journey chapter in the device's Safari storage for the site, and puts the
// previous saved progress back at the end.
import { mkdirSync, writeFileSync } from 'node:fs';

const [udid, base = 'https://monkey-fist.creationix.com/web/'] = process.argv.slice(2);
if (!udid) throw new Error('usage: node tools/playtest/web.mjs <device UDID> [url]');
const LEVELS = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 15, 20, 30, 40, 50, 60, 70, 80, 90, 100, 110, 120];
const JOURNEY = 'J3-MONKEYFIST', OUT = 'build/playtest/web';
mkdirSync(OUT, { recursive: true });

const driver = 'http://localhost:4723';
async function call(method, path, body) {
  const res = await fetch(driver + path, { method, headers: { 'content-type': 'application/json' }, body: body && JSON.stringify(body) });
  const json = await res.json();
  if (json.value?.error) throw new Error(`${path}: ${json.value.error}: ${json.value.message}`);
  return json.value;
}
const { sessionId } = await call('POST', '/session', {
  capabilities: { alwaysMatch: { platformName: 'iOS', browserName: 'Safari', 'safari:deviceUDID': udid } },
});
const S = `/session/${sessionId}`;
const js = (script, ...args) => call('POST', `${S}/execute/sync`, { script, args });
const sleep = ms => new Promise(r => setTimeout(r, ms));
async function until(script, ms = 20000) {
  for (const end = Date.now() + ms; Date.now() < end; await sleep(100)) if (await js(script)) return true;
  return false;
}
const pad = n => String(n).padStart(3, '0');
async function shot(name) {
  await sleep(300);
  writeFileSync(`${OUT}/${name}.png`, Buffer.from(await call('GET', `${S}/screenshot`), 'base64'));
}
// A tap as pointer events on the board, at viewport coordinates. Safari's WebDriver
// touch actions on iOS deliver only half of a touch (a down without its up), so
// the test dispatches the pointers itself: the game's own input handling
// (input.js) still decides what counts as a tap.
const touch = (x, y) => js(`const c = $('board'), o = { bubbles: true, cancelable: true, pointerId: 7,
  pointerType: 'touch', isPrimary: true, clientX: arguments[0], clientY: arguments[1] };
  c.dispatchEvent(new PointerEvent('pointerdown', o));
  setTimeout(() => c.dispatchEvent(new PointerEvent('pointerup', o)), 60); return true;`, x, y);
// A rope's head, in viewport coordinates.
const head = i => js(`const p = G.paths[arguments[0]], s = screen(p[p.length - 1]), r = $('board').getBoundingClientRect();
  return [r.left + s.x, r.top + s.y];`, i);
async function tapRope(i) {
  const [x, y] = await head(i);
  await touch(x, y);
  await sleep(160);
  await until('return !G.moving');
}
// Frame pacing while ropes move: intervals between animation frames.
const FRAMES = `window.__frames = []; let last = 0;
  (function tick(t) { if (G.moving && last) __frames.push(t - last); last = t; requestAnimationFrame(tick); })(0);`;
const timing = () => js(`const ms = (window.__frames || []).slice().sort((a, b) => a - b); window.__frames = [];
  return { frames: ms.length, p50: ms[ms.length >> 1], p90: ms[Math.floor(ms.length * .9)], max: ms[ms.length - 1],
    over16: ms.filter(t => t > 25).length };`);

const report = {};
await call('POST', `${S}/url`, { url: base });
await until('return typeof G === "object"');
const saved = await js('return localStorage.getItem(STORAGE)');
await js(`const s = JSON.parse(localStorage.getItem(STORAGE) || '{}'); s.chapterSets = { ...s.chapterSets, [arguments[0]]: 12 };
  localStorage.setItem(STORAGE, JSON.stringify(s));`, JOURNEY);
report.device = await js('return { width: innerWidth, height: innerHeight, dpr: devicePixelRatio, ua: navigator.userAgent }');
try {
  const levels = [];
  for (const number of LEVELS) {
    const started = Date.now();
    await call('POST', `${S}/url`, { url: `${base}?set=${JOURNEY}&level=${number}` });
    await until('return typeof G === "object" && G.level && !G.loading', 60000);
    const loadMs = Date.now() - started;
    await sleep(800);
    await js(FRAMES);
    const entry = { level: number, ...await js(`const b = G.level; return { grid: b.grid, w: b.W ?? b.w ?? b.width, h: b.H ?? b.h ?? b.height,
      ropes: G.paths.filter(Boolean).length, par: b.par };`), loadMs };
    await shot(`${pad(number)}-a-start`);
    for (const rope of await js('return G.level.plan')) {
      if (await js('return G.ended')) break;
      if (!(await js('return !!G.paths[arguments[0]]', rope))) continue;
      await tapRope(rope);
    }
    await until('return G.ended');
    await sleep(900);
    Object.assign(entry, await js(`return { taps: G.taps, ended: G.ended, lost: !!G.lost,
      stars: (save.sets[H.code(opts)] || {})[G.index]?.stars ?? -1 };`), { timing: await timing() });
    levels.push(entry);
    console.log(JSON.stringify(entry));
    await shot(`${pad(number)}-b-result`);
  }
  report.levels = levels;

  // The tools, on level 12: a blocked tap, undo, hint, restart, then solve.
  await call('POST', `${S}/url`, { url: `${base}?set=${JOURNEY}&level=12` });
  await until('return typeof G === "object" && G.level && !G.loading', 60000);
  await sleep(800);
  const click = async id => { await js('document.getElementById(arguments[0]).click()', id); await sleep(800); };
  const state = () => js('return { taps: G.taps, ropesLeft: G.paths.filter(Boolean).length, undos: G.undos, hint: G.hint }');
  const tools = { par: await js('return G.level.par') };
  const blocked = await js('return G.paths.findIndex((p, i) => p && !rules().tap(G.level, G.paths, i))');
  if (blocked >= 0) { await tapRope(blocked); tools.afterBlockedTap = await state(); await shot('900-blocked-tap'); }
  await tapRope(await js('return G.level.plan[0]'));
  tools.afterPlanTap = await state();
  await click('undo'); tools.afterUndo = await state();
  await click('hint'); tools.afterHint = await state(); await shot('901-hint');
  await click('restart'); tools.afterRestart = await state();
  await click('autoSolve');
  await until('return G.ended', 60000); await sleep(900);
  tools.afterSolve = { ...await state(), ended: await js('return G.ended'),
    stars: await js('return (save.sets[H.code(opts)] || {})[G.index]?.stars ?? -1') };
  await shot('902-solved');
  report.tools = tools;
  await js('document.getElementById("result").open && document.getElementById("result").close()');
  await click('openSettings'); await shot('950-settings');
  report.ok = true;
} finally {
  await js('arguments[0] === null ? localStorage.removeItem(STORAGE) : localStorage.setItem(STORAGE, arguments[0])', saved).catch(() => {});
  writeFileSync(`${OUT}/report.json`, JSON.stringify(report, null, 2));
  await call('DELETE', S).catch(() => {});
}
