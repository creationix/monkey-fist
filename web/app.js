/* global MFGame, MFAudio, MFRopeArt, MFInput, MFEncantis */
'use strict';
const H = MFGame, $ = id => document.getElementById(id), canvas = $('board'), mainContext = canvas.getContext('2d');
let ctx = mainContext;
const restingCanvas = document.createElement('canvas'), restingContext = restingCanvas.getContext('2d');
let restingKey = [];
const PALETTE = ['#37d5ac', '#f9bd4a', '#a987f5', '#f785ac', '#58b7ef', '#f7a251', '#e8dca1', '#f46f73', '#73d677'];
const STORAGE = 'monkey-fist-unified-v1';
let save; try { save = JSON.parse(localStorage.getItem(STORAGE)) || {}; } catch { save = {}; }
const persist = () => { try { localStorage.setItem(STORAGE, JSON.stringify(save)); } catch { /* Play still works without storage. */ } };
const params = new URLSearchParams(location.search);
let opts = H.parseCode(params.get('set')) || H.parseCode(save.code) || { ...H.DEFAULT };
let draft = { ...opts };
// Scores belong to generated boards; when generation changes they no longer apply.
if (save.gridGen !== H.GRID_VERSION) { save.sets = {}; save.gridGen = H.GRID_VERSION; }
save.sets ||= {};
save.chapterSets ||= {};
const chaptersFor = options => save.chapterSets[H.code(options)] || 1;
save.sound = MFAudio.setting('sound', save.sound).id; save.music = MFAudio.setting('music', save.music).id;
const MOVE_SPEEDS = { slow: .5, normal: 1, fast: 2 };
if (!Object.hasOwn(MOVE_SPEEDS, save.moveSpeed)) save.moveSpeed = 'normal';
if (save.graphics !== 'tiles') save.graphics = 'rope';
// Settings radios are named after their save keys; the High contrast switch is save.oled.
function syncDisplay() {
  for (const input of $('settings').querySelectorAll('input[type=radio]')) input.checked = save[input.name] === input.value;
  $('oled').checked = !!save.oled;
  document.documentElement.classList.toggle('oled', !!save.oled);
  document.querySelector('meta[name="theme-color"]').content = save.oled ? '#000000' : '#0b1f2a';
}
syncDisplay();
const G = { level: null, loading: false, solving: false, paths: [], plan: [], moves: new Map(), activations: new Map(), get moving() { return this.moves.size > 0; }, taps: 0, history: [], auto: false, ended: false, hint: -1, selected: -1, view: {}, camera: { zoom: 1, x: 0, y: 0 }, bump: null };
const springRotations = new WeakMap();
const springKey = p => p.q + ',' + p.r;
let rules; // The rules of play: the Encantis core's (encantis/web/generator.js), loaded with the first level.
const headDirection = path => H.direction(G.level, path);
let noticeTimer, lastTime = 0, width = 1, height = 1, drawNext = true, cameraTween = null, motionNo = 0;
const gameAudio = MFAudio.createAudio(() => ({
  // Music pauses in the background and in menus.
  sound: save.sound, music: document.hidden || menuOpen() ? 'off' : save.music, level: G.index + 1,
}));
const { init: audio, sfx } = gameAudio;
const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
const color = i => {
  const base = PALETTE[i % PALETTE.length];
  if (!G.frozen?.has(i) || G.moves.has(i)) return base;
  return '#' + base.slice(1).match(/../g).map(c => Math.round(parseInt(c, 16) * .45).toString(16).padStart(2, '0')).join('');
};
function refreshFrozen() {
  G.frozen = new Set(G.level && !G.auto && !G.plan.length ? rules.frozenRopes(G.level, G.paths) : []);
}
function notice(text) { $('notice').textContent = text; $('notice').classList.add('show'); clearTimeout(noticeTimer); noticeTimer = setTimeout(() => $('notice').classList.remove('show'), 2400); }
const menuOpen = () => $('chooser').open || $('settings').open || $('result').open;
const syncMusic = () => gameAudio.sync();
function updateURL() {
  const u = new URL(location.href); u.searchParams.set('set', H.code(opts)); u.searchParams.set('level', G.index + 1); history.replaceState(null, '', u);
  save.code = H.code(opts); save.level = G.index + 1; persist();
}
// Workers can exist and still fail to load or start (some older iPads). After the
// first such failure, every background job runs on the main thread instead.
let workersWork = typeof Worker !== 'undefined';
const WORKER = 'generator-worker.js';
function startWorker(message, receive, fallback) {
  if (workersWork) try {
    const worker = new Worker(WORKER);
    worker.onmessage = ({ data }) => receive(data);
    worker.onerror = event => { event.preventDefault?.(); worker.terminate(); workersWork = false; fallback(); };
    worker.postMessage(message); return worker;
  } catch { workersWork = false; }
  fallback(); return null;
}
let featureVersion = 0, featureWorker = null;
const featureKeys = level => [...(level?.mirrors || []).map(m => springKey(m.cell)), ...(level?.springs || []).map(springKey)];
function cancelFeatureCheck() { featureVersion++; featureWorker?.terminate(); featureWorker = null; }
function resetFeatures() {
  cancelFeatureCheck(); G.featureLevel = G.level;
  G.liveFeatures = new Set(featureKeys(G.level));
  G.featureStates = new Map([...G.liveFeatures].map(key => [key, { alpha: 1, target: 1 }])); G.featuresFading = false;
  requestFeatureCheck();
}
function requestFeatureCheck() {
  if (!G.level) return;
  if (G.featureLevel !== G.level) { resetFeatures(); return; }
  cancelFeatureCheck(); const request = featureVersion, level = G.level, paths = G.paths;
  const done = features => {
    if (request !== featureVersion || level !== G.level || paths !== G.paths) return;
    featureWorker?.terminate(); featureWorker = null; G.liveFeatures = new Set(features); drawNext = true;
  };
  if (!G.featureStates.size || !paths.some(Boolean)) { done([]); return; }
  // Coalesce rapid taps and auto-solve's entire queue into one background check.
  queueMicrotask(() => {
    if (request !== featureVersion) return;
    featureWorker = startWorker({ type: 'features', level, paths, budget: 10000 },
      data => { if (data.features) done(data.features); else if (request === featureVersion) { featureWorker?.terminate(); featureWorker = null; } }, // Keep uncertain features visible.
      () => { if (request === featureVersion) done(rules.reachableFeatures(level, paths, 500)); });
  });
}
function updateFeatureVisibility(dt) {
  if (G.featureLevel !== G.level) return;
  const live = new Set(G.liveFeatures);
  // A feature stays while a cord occupies it or any queued animation will pass
  // through it, even when the logical board has already advanced past that move.
  for (const path of G.paths) if (path) for (const p of path) live.add(springKey(p));
  for (const move of allMotions()) for (let k = Math.floor(move.progress); k < move.route.length; k++) live.add(springKey(move.route[k]));
  G.featuresFading = false;
  for (const [key, state] of G.featureStates) {
    state.target = live.has(key) ? 1 : 0;
    const next = state.alpha + Math.sign(state.target - state.alpha) * Math.min(Math.abs(state.target - state.alpha), dt);
    if (next !== state.alpha) { state.alpha = next; drawNext = true; }
    if (state.alpha !== state.target) G.featuresFading = true;
  }
}
// With reduced motion a feature that is no longer needed stays for the fade's
// length, then goes at once; one brought back by undo returns at once.
const featureOpacity = p => { const alpha = G.featureLevel === G.level ? G.featureStates.get(springKey(p))?.alpha ?? 1 : 1; return reduced ? Math.ceil(alpha) : alpha; };
let generation = 0, pendingGeneration = null;
const levelCache = new Map();
function weave(options) {
  const key = H.code(options) + '/' + options.index;
  if (levelCache.has(key)) return Promise.resolve(levelCache.get(key));
  return new Promise((resolve, reject) => {
    let worker = null, retryTimer = null, attempts = 0, settled = false;
    const cleanup = () => {
      clearTimeout(retryTimer); retryTimer = null;
      if (worker) { worker.onmessage = worker.onerror = null; worker.terminate(); worker = null; }
    };
    const finish = (level, error) => {
      if (settled) return;
      settled = true; cleanup(); if (pendingGeneration === cancel) pendingGeneration = null;
      if (error) { reject(error); return; }
      if (level) { levelCache.set(key, level); if (levelCache.size > 8) levelCache.delete(levelCache.keys().next().value); }
      resolve(level);
    };
    const cancel = () => finish(null);
    pendingGeneration = cancel;
    // Generate on the main thread (the Encantis generator, as in the worker): for every
    // later board too if workers do not load.
    const local = broken => {
      cleanup(); if (broken) workersWork = false;
      retryTimer = setTimeout(() => { if (!settled) MFEncantis.generate(options).then(level => finish(level), e => finish(null, e)); }, 0);
    };
    const failed = broken => {
      if (settled) return;
      cleanup();
      // A deploy or a brief asset load failure must not strand an otherwise
      // valid seed. A fresh worker also reloads its dependency graph. A worker
      // that keeps failing is replaced by the main thread, which reports any
      // error the generator itself raises.
      if (attempts < 2) retryTimer = setTimeout(run, 180);
      else local(broken);
    };
    // Runs only while unsettled: finish clears the one timer that could call it.
    const run = () => {
      retryTimer = null; attempts++;
      try {
        const url = WORKER + (attempts > 1 ? '?retry=' + Date.now().toString(36) : '');
        const current = worker = new Worker(url);
        current.onmessage = ({ data }) => {
          if (settled || worker !== current) return;
          // A worker's error comes with no level, so it fails here too.
          if (!Array.isArray(data?.level?.ropes) || !Array.isArray(data.level.plan)) { failed(); return; }
          finish(data.level);
        };
        current.onerror = event => {
          if (settled || worker !== current) return;
          event.preventDefault?.(); failed(true);
        };
        current.postMessage(options);
      } catch { failed(true); }
    };
    if (workersWork) run(); else local(true);
  });
}

let guideVersion = 0, guideWorker = null;
function cancelGuide() { G.autoSolveRequested = false; guideVersion++; guideWorker?.terminate(); guideWorker = null; G.solving = false; G.hintRequested = false; }
function seekPlan(prefer = [], wantHint = false) {
  cancelGuide(); const request = guideVersion, level = G.level, paths = G.paths;
  G.solving = true; G.hintRequested = wantHint;
  const done = answer => {
    if (request !== guideVersion || paths !== G.paths) return;
    guideWorker?.terminate(); guideWorker = null; G.solving = false;
    G.plan = answer.moves; G.lost = answer.solved === false;
    if (answer.solved === true) G.frozen = new Set();
    if (G.lost) { sfx.bump(); notice('Knotted. Undo or restart.'); }
    // The search ran out before it found a way out or proved there's none (#23). A hint or an auto-solve waiting on it says its own.
    else if (answer.solved !== true) notice('Possibly knotted. Undo if you’re stuck.');
    hud();
    if (G.autoSolveRequested) {
      G.autoSolveRequested = false; hud();
      if (G.plan.length) autoSolve(); else notice(G.lost ? 'Knotted. Undo or restart.' : 'Possibly knotted. Undo or restart.');
      return;
    }
    if (G.hintRequested) {
      G.hintRequested = false;
      if (G.plan.length) hint(); else notice(G.lost ? 'Knotted. Try undo.' : 'Possibly knotted. Try undo.');
    }
  };
  guideWorker = startWorker({ type: 'guide', level, paths, prefer }, data => done(data.solution || { solved: null, moves: [] }),
    () => setTimeout(() => { if (request === guideVersion) done(rules.guide(level, paths, prefer)); }, 0));
}
async function start(index) {
  document.body.classList.remove('auto-solving'); cancelFeatureCheck();
  const request = ++generation; pendingGeneration?.(); pendingGeneration = null;
  cancelGuide();
  resetInput(); cameraTween = null;
  G.index = Math.max(0, Math.min(H.available(opts, chaptersFor(opts)) - 1, Math.floor(Number(index) || 0)));
  G.level = null; G.loading = true; G.paths = []; G.plan = []; G.auto = false;
  G.moves.clear(); G.activations.clear();
  $('chooser').close(); $('result').close(); updateURL(); hud(); syncMusic(); gameAudio.music?.setLevel(G.index + 1); draw(0);
  // A new version loads between levels; the URL already names this one.
  if (window.appUpdate?.waiting) window.appUpdate.reload();
  try {
    rules ||= (await MFEncantis.core()).rules;
    const level = await weave({ ...opts, index: G.index }); if (request !== generation || !level) return;
    G.level = level; springRotations.delete(level); G.paths = level.ropes; G.plan = level.plan.slice(); G.loading = false;
    Object.assign(G, { frozen: new Set(), taps: 0, history: [], auto: false, usedAutoSolve: false, clearOutro: null, ended: false, hint: -1, hintTime: 0, selected: -1, bump: null, lost: false, clearNo: 0, combo: 0, assisted: new Set(), camera: { zoom: 1, x: 0, y: 0 },
      play: { id: crypto.randomUUID(), from: Date.now(), moves: [] } });
    if (resume(level)) { refreshFrozen(); if (!G.plan.length && !G.lost && !G.auto) seekPlan(); }
    resetFeatures(); hud(); resize(); draw(0);
  } catch (error) {
    if (request !== generation) return;
    console.error('Could not load Monkey Fist level', { set: H.code(opts), level: G.index + 1 }, error);
    G.loading = false; hud(); notice('Couldn’t weave this board (' + error.message + '). Restart or try another seed.');
  }
}
function hud() {
  drawNext = true;
  const l = G.level, left = G.paths.filter(Boolean).length;
  $('levelName').innerHTML = 'Level ' + (G.index + 1) + ' <span>/ ' + opts.count + '</span>';
  $('loading').hidden = !G.loading; $('boardWrap').setAttribute('aria-busy', G.loading);
  $('autoSolve').disabled = G.loading || !l || G.ended || G.usedAutoSolve || G.autoSolveRequested || G.paths.every(p => !p);
  const kind = H.spec(opts, G.index).grid; $('gridMark').setAttribute('href', '#i-' + kind);
  $('chapter').textContent = (kind === 'hex' ? 'Hex · ' : 'Square · ') + (opts.kind === 'journey' ? 'Chapter ' + (Math.floor(G.index / 10) + 1) : 'Custom set');
  $('par').parentNode.hidden = !l;
  if (!l) { $('hint').disabled = $('undo').disabled = true; return; }
  $('remaining').textContent = left + (left === 1 ? ' rope left' : ' ropes left');
  $('score').textContent = G.taps + (G.taps === 1 ? ' tap' : ' taps'); $('par').textContent = 'Par ' + l.par;
  $('undo').disabled = !G.history.length || G.auto || G.ended;
  $('hint').disabled = G.auto || G.ended || G.lost || G.moves.has(G.plan[0]);
}
const allMotions = () => {
  const motions = []; for (let move of G.moves.values()) for (; move; move = move.queued) motions.push(move);
  return motions;
};
function prepareTraffic(move) {
  move.visits = new Map(move.route.map((p, index) => [springKey(p), index]));
  move.traffic = [];
  for (const before of allMotions()) {
    if (before.i === move.i) continue;
    for (let index = move.path.length; index < move.route.length; index++) {
      const p = move.route[index], crossing = before.visits.get(springKey(p));
      if (crossing !== undefined) move.traffic.push({ before, clear: crossing + 1, stop: Math.max(0, index - move.path.length) });
    }
  }
}
function motionLimit(move, positions) {
  let limit = move.distance;
  move.traffic = move.traffic.filter(gate => {
    const tail = positions.get(gate.before);
    if (tail === undefined || tail >= gate.clear) return false;
    limit = Math.min(limit, gate.stop); return true;
  });
  return limit;
}
/** Adds what the player just did to this play's moves, with its time: [ms, rope, how], [ms, 'undo'] or [ms, 'hint', rope]. */
const record = (...move) => G.play.moves.push([Date.now() - G.play.from, ...move]);
function tap(i, automatic = false, solveFast = false) {
  let previous = G.moves.get(i);
  if (solveFast) while (previous?.queued) previous = previous.queued;
  if (G.loading || !G.paths[i] || !solveFast && previous && (previous.event !== 'bounce' || previous.queued) || G.ended || (G.auto && !automatic)) return;
  if (!automatic) { audio(); gameAudio.music?.activity(); G.hint = -1; }
  record(i, automatic ? 'auto' : how);
  const m = rules.tap(G.level, G.paths, i);
  // The bounce animation shows the rope is blocked; a light sound confirms it. It costs no tap.
  if (!m) { G.bump = { i, time: .25 }; G.combo = 0; if (!automatic) sfx.blocked(); hud(); return; }
  if (!automatic) { G.taps++; G.history.push({ paths: G.paths, plan: G.plan.slice(), lost: G.lost }); }
  if (G.bump?.i === i) G.bump = null;
  const reflections = mirrorCrossings(m.route, G.paths[i].length);
  if (m.event === 'exit') {
    const last = m.route.at(-1), previous = m.route.at(-2), d = [last.q - previous.q, last.r - previous.r];
    const extra = Math.ceil(Math.max(width, height) * 2 / G.view.scale) + 4;
    for (let n = 1; n <= extra; n++) m.route.push(H.add(last, d, n));
    m.distance += extra;
  }
  const bounceDuration = m.event === 'bounce' ? 1 : 0;
  const spring = m.event === 'bounce' ? m.route.at(-1) : null;
  const move = { ...m, serial: ++motionNo, path: G.paths[i], i, progress: 0, automatic, speed: 0, hold: bounceDuration, bounceDuration, spring, impacted: false,
    bounceLength: spring ? MFRopeArt.trace(m.route.slice(-G.paths[i].length).map(screen), G.view.scale * .4, save.graphics).length / G.view.scale : 0,
    popNote: m.event === 'exit' ? ++G.clearNo : 0, reflections, nextReflection: 0 };
  prepareTraffic(move);
  move.waiting = move.distance > 0 && motionLimit(move, new Map(allMotions().map(m => [m, m.progress]))) === 0;
  if (previous) previous.queued = move; else G.moves.set(i, move);
  commit(move);
  if (!automatic && !solveFast) { G.activations.set(i, .18); sfx.activate(); }
  if (!automatic) {
    if (G.assisted.has(i)) G.combo = 0;
    else if (m.event === 'exit') G.combo++;
  }
  hud();
}
function commit(m) {
  const wasLost = G.lost, previousPlan = G.plan; cancelGuide();
  G.paths = m.paths;
  if (!m.automatic) {
    G.plan = previousPlan[0] === m.i ? previousPlan.slice(1) : [];
    G.lost = false;
    G.auto = rules.allFree(G.level, G.paths);
  }
  G.lost ||= rules.knotted(G.level, G.paths);
  if (!m.automatic && !G.auto && !G.lost && !G.plan.length) seekPlan(previousPlan.filter(i => G.paths[i]));
  refreshFrozen(); requestFeatureCheck();
  if (G.lost && !wasLost) { sfx.bump(); notice('Knotted. Undo or restart.'); }
  hud();
}
/** Takes back the last move and its tap, as often as there are moves. Hints stay paid for. */
function undo() {
  if (G.loading || !G.history.length || G.auto || G.ended) return;
  cancelGuide(); record('undo'); const state = G.history.pop(); Object.assign(G, state); G.moves.clear(); G.activations.clear(); springRotations.delete(G.level); G.bump = null; G.taps--; G.hint = -1; G.combo = 0;
  refreshFrozen(); resetFeatures();
  if (!G.plan.length && !G.lost) seekPlan();
  sfx.undo(); notice('Undo'); hud(); draw(0);
}
function hint() {
  if (G.loading || !G.level || G.auto || G.ended || G.lost || G.moves.has(G.plan[0])) return;
  if (!G.plan.length) {
    if (G.solving) G.hintRequested = true;
    else seekPlan([], true);
    notice('Finding a route…'); return;
  }
  if (G.hint >= 0 && G.hintTime > 0) { G.hintTime = 3; focusRope(G.hint); return; }
  // The first move of a random way out, as auto-solve plays, not the level's best (#22).
  const route = rules.wander(G.level, G.paths, G.plan, Math.random() * 2 ** 31, 1);
  G.hint = route.solved && route.moves.length ? route.moves[0] : G.plan[0]; G.hintTime = 3; G.taps += 1; G.combo = 0; record('hint', G.hint); G.assisted.add(G.hint); focusRope(G.hint); sfx.hint(); notice('Hint · +1 tap'); hud();
}
function autoSolve() {
  if (G.loading || !G.level || G.ended || G.usedAutoSolve || G.autoSolveRequested || G.paths.every(p => !p)) return;
  // A random way out, not the level's best, so solving doesn't give away par (#22).
  const route = rules.wander(G.level, G.paths, G.plan, Math.random() * 2 ** 31), plan = route.solved ? route.moves : [];
  if (!plan.length || !rules.replay(G.level, plan, G.paths).solved) {
    seekPlan(); G.autoSolveRequested = true; notice('Finding a route…'); hud(); return;
  }
  cancelGuide(); audio(); document.body.classList.add('auto-solving'); clearTimeout(noticeTimer); $('notice').classList.remove('show'); G.usedAutoSolve = true; G.clearOutro = null; G.combo = 0; G.hint = -1;
  for (const i of plan) if (G.paths[i]) tap(i, true, true);
  G.plan = []; G.auto = true; G.lost = false; hud(); draw(0);
}
function finish() {
  document.body.classList.remove('auto-solving');
  cancelGuide(); G.ended = true; const stars = G.usedAutoSolve ? 0 : G.taps <= G.level.par ? 3 : G.taps <= G.level.par + 2 ? 2 : 1;
  const crown = stars === 3 && G.taps < G.level.par;  // under par: par is the best route the generator found, not the least
  const code = H.code(opts), scores = save.sets[code] ||= {}, old = scores[G.index];
  if (!old || stars > old.stars || stars === old.stars && G.taps < old.taps) scores[G.index] = crown ? { taps: G.taps, stars, crown } : { taps: G.taps, stars };
  const previous = chaptersFor(opts);
  if (opts.kind === 'journey') save.chapterSets[code] = H.unlock(previous, G.index);
  persist(); sharePlay(code, stars, !!crown);
  $('resultTitle').textContent = crown ? 'Under par!' : stars ? 'Untangled!' : 'Solved';
  $('stars').innerHTML = (crown ? '<svg class="crown"><use href="#i-crown"/></svg>' : '') + '★'.repeat(stars) + '<span>' + '★'.repeat(3 - stars) + '</span>';
  $('stars').setAttribute('aria-label', stars + ' out of 3 stars' + (crown ? ' and a crown' : ''));
  $('resultText').textContent = G.usedAutoSolve ? 'Auto-solved · 0 stars' : G.taps + (G.taps === 1 ? ' tap' : ' taps') + ' · par ' + G.level.par;
  $('unlocked').textContent = chaptersFor(opts) > previous ? 'Levels ' + (previous * 10 + 1) + '–' + (chaptersFor(opts) * 10) + ' unlocked!' : opts.kind === 'journey' && G.index === 119 ? 'Journey complete. Make a new tangle in Custom.' : '';
  $('rating').disabled = false; $('rateNote').textContent = 'Sends Tim your rating and this level’s number.';
  $('next').hidden = G.index + 1 >= H.available(opts, chaptersFor(opts)); gameAudio.music?.fadeOut(); $('result').showModal(); syncMusic(); sfx.win(crown ? 4 : stars);
}
/** Sends Tim the finished Journey level, unless the person has turned sharing off (the switch in
 *  Settings). Never a Custom one: its code has the seed, which a child may have typed their name
 *  into. The set and the level name the board. With them go each move with its time, and the result. With those it can be played again.
 *  If it can't be sent it's lost: nothing here holds up the game. */
function sharePlay(set, stars, crown) {
  if (!sharing?.on || opts.kind !== 'journey') return;
  const { id, from, moves } = G.play, build = document.querySelector('meta[name=version]')?.content;
  const log = JSON.stringify({ v: 2, set, level: G.index + 1, grid: H.GRID_VERSION, speed: save.moveSpeed, art: save.graphics, moves,
    taps: G.taps, par: G.level.par, stars, crown, auto: G.usedAutoSolve, ms: Date.now() - from });
  sql('submit-play', { id, build, channel: sharing.channel, log }).catch(() => {});
}
/** A rating where a chapter ends, one tap, sent to Tim's inbox on revision with the set and
 *  the level. */
async function rate(rating) {
  $('rating').disabled = true; $('rateNote').textContent = 'Sending…';
  const sent = await feedback.send('Rated ' + rating + ' of 5\nSet ' + H.code(opts) + ', level ' + (G.index + 1), { rating, play: G.play.id });
  $('rating').disabled = sent.ok; $('rateNote').textContent = sent.ok ? 'Thanks: Tim will see it.' : sent.error;
}
function update(dt) {
  if (!G.level || $('chooser').open || $('settings').open) return;
  if (cameraTween) {
    const t = cameraTween; t.time = Math.min(1, t.time + dt / .22); const ease = 1 - Math.pow(1 - t.time, 3);
    G.camera = Object.fromEntries(['zoom', 'x', 'y'].map(k => [k, t.from[k] + (t.to[k] - t.from[k]) * ease]));
    if (t.time === 1) cameraTween = null;
    applyCamera(); drawNext = true;
  }
  if (G.hintTime > 0) { G.hintTime -= dt; if (G.hintTime <= 0) { G.hint = -1; drawNext = true; } }
  if (G.bump) { G.bump.time -= dt; if (G.bump.time <= 0) { G.bump = null; drawNext = true; } }
  for (const [id, remaining] of G.activations) {
    if (remaining <= dt) G.activations.delete(id); else G.activations.set(id, remaining - dt);
    drawNext = true;
  }
  let settled = false;
  // Use the earlier frame's tail positions, so a follower cannot cut through a
  // crossing that its predecessor is still clearing during this frame.
  const motionDt = dt * MOVE_SPEEDS[save.moveSpeed];
  const positions = new Map(allMotions().map(m => [m, m.progress]));
  for (const [id, m] of G.moves) {
    // Half-speed departures keep the shared-path clearance readable.
    const travelDt = motionDt * (m.event === 'exit' ? .5 : 1);
    if (!m.impacted) m.speed = Math.min(38, m.speed + travelDt * 100);
    // Ropes move at full speed even with reduced motion (the motion shows what a
    // tap did); reduced motion only replaces the effects around them with pauses.
    const limit = motionLimit(m, positions), proposed = m.progress + m.speed * travelDt;
    m.progress = Math.min(limit, proposed); m.waiting = limit < m.distance && proposed >= limit;
    if (!m.swished && m.progress > 0) { m.swished = true; sfx.slide(); }
    if (m.waiting) m.speed = 0;
    if (m.spring && m.progress >= m.distance - 1) m.rotation ??= springRotations.get(G.level)?.get(springKey(m.spring)) || 0;
    while (m.nextReflection < m.reflections.length && m.progress >= m.reflections[m.nextReflection]) sfx.reflect(m.nextReflection++);
    if (m.progress >= m.distance - .001 || m.event === 'exit' && exitCleared(id)) {
      let remaining = motionDt;
      if (m.event === 'bounce' && !m.impacted) {
        m.progress = m.distance;
        const track = MFRopeArt.trace(ropeDrawing(id).points, G.view.scale * .4, save.graphics);
        // Carry the incoming velocity through the reflection. An already
        // adjacent rope starts its return at the normal cruising speed.
        const speed = m.distance ? m.speed : 38;
        m.speed = speed;
        m.hold = m.bounceDuration = track.length / G.view.scale / speed;
        remaining = m.distance ? Math.max(0, (proposed - m.distance) / speed) : motionDt;
        m.rotation ??= springRotations.get(G.level)?.get(springKey(m.spring)) || 0;
        m.impacted = true; sfx.spring();
      }
      m.hold -= remaining;
      if (m.hold <= 0) {
        if (m.spring) {
          if (!springRotations.has(G.level)) springRotations.set(G.level, new Map());
          springRotations.get(G.level).set(springKey(m.spring), m.rotation + Math.PI);
        }
        if (m.queued) G.moves.set(id, m.queued); else G.moves.delete(id);
        settled = true;
        if (m.event === 'exit') sfx.pop(m.popNote);
        else if (m.event !== 'bounce' && m.reflections.at(-1) !== m.distance) sfx.thud();
      }
    }
  }
  updateFeatureVisibility(motionDt);
  if (!G.ended && G.paths.every(p => !p) && !G.moving) {
    if (G.usedAutoSolve) { G.clearOutro = Math.min(1, (G.clearOutro ?? 0) + motionDt); drawNext = true; }
    if (!G.featuresFading && (!G.usedAutoSolve || G.clearOutro >= 1)) finish();
  } else if (G.auto && !G.ended) tap(G.paths.findIndex((p, i) => p && !G.moves.has(i)), true);
  if (settled) hud();
}
function raw(p, rotated) { const v = H.project(p, G.level); return rotated ? { x: -v.y, y: v.x } : v; }
function screen(p) { const v = raw(p, G.view.rotated); return { x: G.view.ox + v.x * G.view.scale, y: G.view.oy + v.y * G.view.scale }; }
function resize() {
  resetInput(); cameraTween = null;
  const rect = canvas.getBoundingClientRect(), dpr = Math.min(devicePixelRatio || 1, 2.5); width = rect.width; height = rect.height;
  canvas.width = Math.round(width * dpr); canvas.height = Math.round(height * dpr); ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  restingCanvas.width = canvas.width; restingCanvas.height = canvas.height; restingContext.setTransform(dpr, 0, 0, dpr, 0, 0); restingKey = [];
  if (!G.level) return;
  const points = H.cells(G.level).map(p => H.project(p, G.level)), minX = Math.min(...points.map(p => p.x)) - .6, maxX = Math.max(...points.map(p => p.x)) + .6;
  const minY = Math.min(...points.map(p => p.y)) - .6, maxY = Math.max(...points.map(p => p.y)) + .6, w = maxX - minX, h = maxY - minY;
  // Fit leaves the floating controls clear. Zooming/panning still uses the entire
  // screen. In portrait the controls sit above and below the board, so measure
  // them: a fixed allowance let tall control stacks cover the board's corners.
  const band = freeBand(rect, matchMedia('(min-aspect-ratio: 6/5)').matches);
  const usableW = Math.max(80, width - band.left - band.right), usableH = Math.max(80, height - band.top - band.bottom);
  const normal = Math.min(usableW / w, usableH / h), rotated = Math.min(usableW / h, usableH / w);
  const rot = rotated > normal, scale = Math.max(1, Math.min(110, rot ? rotated : normal));
  G.view = { rotated: rot, fit: scale, zoomable: scale < 56, usableW, usableH, centerX: band.left + usableW / 2, centerY: band.top + usableH / 2, cx: (rot ? -(maxY + minY) : maxX + minX) / 2, cy: (rot ? maxX + minX : maxY + minY) / 2, bw: (rot ? h : w) * scale, bh: (rot ? w : h) * scale };
  applyCamera();
  draw(0);
}
// The space the floating controls leave free. In portrait they sit along the top
// and bottom edges; on wide screens (style.css switches at the same 6:5), down the sides.
function freeBand(canvasRect, wide) {
  const boxes = selector => [...document.querySelectorAll(selector)].map(el => el.getBoundingClientRect()).filter(box => box.width && box.height);
  const edge = (selector, measure) => boxes(selector).reduce((most, box) => Math.max(most, measure(box)), 0) + 8;
  if (wide) return { top: 14, bottom: 14,
    left: Math.max(14, edge('.heading, .actions', box => box.right - canvasRect.left)),
    right: Math.max(14, edge('.corner, .scoreline', box => canvasRect.right - box.left)) };
  return { left: 12, right: 12,
    top: Math.max(14, edge('.heading, .corner, .scoreline', box => box.bottom - canvasRect.top)),
    bottom: Math.max(14, edge('.actions', box => canvasRect.bottom - box.top)) };
}
function applyCamera() {
  if (!G.level) return;
  const v = G.view; G.camera = MFInput.constrain(G.camera, v);
  const c = G.camera, bw = v.bw * c.zoom, bh = v.bh * c.zoom;
  v.panX = bw > v.usableW + 1; v.panY = bh > v.usableH + 1;
  v.scale = v.fit * c.zoom; v.ox = v.centerX + c.x - v.cx * v.scale; v.oy = v.centerY + c.y - v.cy * v.scale;
  v.panel = { x: v.centerX - bw / 2 + c.x - 8, y: v.centerY - bh / 2 + c.y - 8, w: bw + 16, h: bh + 16 };
  canvas.setAttribute('aria-label', (G.level.grid === 'hex' ? 'Hexagonal' : 'Square') + ' rope puzzle. Tap a rope to slide it. ' + (v.zoomable ? 'Pinch or scroll to zoom; drag when zoomed in. ' : '') + 'Arrow keys select ropes; Enter slides the selected rope.');
  $('game').classList.toggle('zoomed', c.zoom > 1); $('zoomFit').hidden = c.zoom <= 1;
  canvas.classList.toggle('pannable', v.panX || v.panY);
}
function setCamera(camera, smooth = false) {
  const target = MFInput.constrain(camera, G.view);
  if (smooth && !reduced) cameraTween = { from: { ...G.camera }, to: target, time: 0 };
  else { cameraTween = null; G.camera = target; applyCamera(); drawNext = true; }
}
function zoomTo(zoom, p = { x: G.view?.centerX ?? width / 2, y: G.view?.centerY ?? height / 2 }, smooth = false) {
  if (!G.level || !G.view.zoomable) return;
  const c = G.camera, next = Math.max(1, Math.min(8, zoom)), ratio = next / c.zoom;
  const ox = G.view.centerX, oy = G.view.centerY;
  setCamera({ zoom: next, x: p.x - ox - (p.x - ox - c.x) * ratio, y: p.y - oy - (p.y - oy - c.y) * ratio }, smooth);
}
function focusRope(i) {
  if (!G.paths[i]) return;
  const p = screen(G.paths[i].at(-1)), pad = Math.min(48, width / 4, height / 4);
  const r = canvas.getBoundingClientRect(), x = p.x + r.left, y = p.y + r.top;
  const covered = [...document.querySelectorAll('.heading, .corner, .scoreline, .actions')].some(el => {
    const box = el.getBoundingClientRect(); return x >= box.left - 8 && x <= box.right + 8 && y >= box.top - 8 && y <= box.bottom + 8;
  });
  if (covered || p.x < pad || p.x > width - pad || p.y < pad || p.y > height - pad) {
    G.camera.x += G.view.centerX - p.x; G.camera.y += G.view.centerY - p.y; applyCamera();
  }
}
function path(ctx, points, close = false) { ctx.beginPath(); points.forEach((p, i) => i ? ctx.lineTo(p.x, p.y) : ctx.moveTo(p.x, p.y)); if (close) ctx.closePath(); }
function pointAt(route, t) {
  const i = Math.min(route.length - 2, Math.floor(t)), f = t - i, a = route[i], b = route[i + 1];
  return { q: a.q + (b.q - a.q) * f, r: a.r + (b.r - a.r) * f };
}
function visiblePath(i) {
  if (!G.moves.has(i)) return G.paths[i];
  const m = G.moves.get(i), start = m.progress, end = start + m.path.length - 1, points = [pointAt(m.route, start)];
  for (let k = Math.floor(start) + 1; k < end; k++) points.push(m.route[k]);
  points.push(pointAt(m.route, end)); return points;
}
function mirrorTurn(route, index) {
  const p = route[index], before = route[index - 1];
  if (!p || !before || !G.level.mirrors.some(m => m.cell.q === p.q && m.cell.r === p.r)) return null;
  const incoming = [p.q - before.q, p.r - before.r], outgoing = headDirection([before, p]);
  return incoming[0] === outgoing[0] && incoming[1] === outgoing[1] ? null : { incoming, outgoing };
}
function mirrorCrossings(route, length) {
  const crossings = [];
  // A head already resting on a mirror has reflected on its previous move.
  for (let i = length; i < route.length; i++) if (mirrorTurn(route, i)) crossings.push(i - length + 1);
  return crossings;
}
function ropeDrawing(i, settled = false) {
  const rope = settled ? G.moves.get(i)?.paths[i] || G.paths[i] : visiblePath(i); if (!rope) return null;
  const points = rope.map(screen), tip = points.at(-1), moving = settled ? null : G.moves.get(i);
  const end = moving ? moving.progress + moving.path.length - 1 : rope.length - 1, route = moving?.route || rope;
  const previous = moving ? screen(pointAt(route, end - .001)) : screen(H.add(rope.at(-1), headDirection(rope), -1));
  const length = Math.hypot(tip.x - previous.x, tip.y - previous.y);
  let head = { x: (tip.x - previous.x) / length, y: (tip.y - previous.y) / length };
  const index = Math.round(end), turn = mirrorTurn(route, index), proximity = Math.abs(end - index);
  if (turn && proximity < .5) {
    const center = screen(route[index]), a = screen(H.add(route[index], turn.incoming)), b = screen(H.add(route[index], turn.outgoing));
    const ax = a.x - center.x, ay = a.y - center.y, bx = b.x - center.x, by = b.y - center.y;
    const t = Math.max(0, Math.min(1, (end - index + .35) / .35)), ease = t * t * (3 - 2 * t);
    const angle = Math.atan2(ay, ax) + Math.atan2(ax * by - ay * bx, ax * bx + ay * by) * ease;
    head = { x: Math.cos(angle), y: Math.sin(angle) };
    // Lead the arrow out of the bend so its neck follows the reflected cord.
    // The lead fades on either side, keeping stopped and moving poses continuous.
    const next = H.add(route[index], turn.outgoing), neighbor = G.paths.find((p, j) => j !== i && p && p.at(-1).q === next.q && p.at(-1).r === next.r);
    let clearance = .26;
    if (neighbor) {
      const at = screen(next), toward = screen(H.add(next, headDirection(neighbor))), nx = toward.x - at.x, ny = toward.y - at.y;
      // Leave room for the arrowhead of a facing neighbor, not just its cord.
      if ((nx * bx + ny * by) / (Math.hypot(nx, ny) * Math.hypot(bx, by)) < .51) clearance = .03;
    }
    const lead = G.view.scale * clearance * (1 - proximity / .5);
    points.push({ x: tip.x + head.x * lead, y: tip.y + head.y * lead });
  }
  return { points, head };
}
function springFlip(move) {
  if (!move?.impacted || !move.bounceDuration) return null;
  const t = Math.max(0, Math.min(1, 1 - move.hold / move.bounceDuration));
  const turn = t;
  return { t, turn, reversed: turn >= .5 };
}
function springDrawing(i, flip) {
  const from = ropeDrawing(i), to = ropeDrawing(i, true);
  if (flip.turn <= 0) return from;
  if (flip.turn >= 1) return to;
  const move = G.moves.get(i), s = G.view.scale, key = [G.view.ox, G.view.oy, s, G.view.rotated, save.graphics].join(',');
  if (move.springTrace?.key !== key) move.springTrace = { key, from: MFRopeArt.trace(from.points, s * .4, save.graphics) };
  const track = move.springTrace.from, length = track.length;
  const ease = t => { t = Math.max(0, Math.min(1, t)); return t * t * (3 - 2 * t); };
  const t = flip.turn, progress = length * t;
  // A 180-degree mirror folds the route directly back onto itself. Include
  // the reflection point exactly; the returning head is painted after the body.
  const at = distance => track.at(distance <= length ? distance : 2 * length - distance);
  const count = Math.max(2, Math.ceil(length / (s * .12))), samples = [progress, progress + length];
  for (let n = 1; n < count; n++) samples.push(progress + length * n / count);
  if (progress > 0 && progress < length) samples.push(length);
  for (const anchor of track.breaks || []) for (const at of [anchor, 2 * length - anchor]) if (at > progress && at < progress + length) samples.push(at);
  samples.sort((a, b) => a - b);
  const points = samples.map(at), tip = points.at(-1), before = track.at(length - progress + .01);
  let angle = Math.atan2(tip.y - before.y, tip.x - before.x);
  if (t < .08) angle = Math.atan2(from.head.y, from.head.x) + Math.PI * ease(t / .08);
  return { points, head: { x: Math.cos(angle), y: Math.sin(angle) }, foldIndex: samples.indexOf(length) };
}
function exitCleared(i) {
  const points = visiblePath(i).map(screen), margin = G.view.scale * .52;
  const minX = Math.min(...points.map(p => p.x)) - margin, maxX = Math.max(...points.map(p => p.x)) + margin;
  const minY = Math.min(...points.map(p => p.y)) - margin, maxY = Math.max(...points.map(p => p.y)) + margin;
  const outside = b => maxX < b.x || minX > b.x + b.w || maxY < b.y || minY > b.y + b.h;
  return outside({ x: 0, y: 0, w: width, h: height }) && outside(G.view.panel);
}
function drawRope(i, time) {
  const moving = G.moves.get(i), flip = springFlip(moving), drawing = flip ? springDrawing(i, flip) : ropeDrawing(i); if (!drawing) return;
  const { points, head } = drawing, s = G.view.scale, col = color(i);
  let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
  for (const p of points) { minX = Math.min(minX, p.x); maxX = Math.max(maxX, p.x); minY = Math.min(minY, p.y); maxY = Math.max(maxY, p.y); }
  if (maxX < -s || minX > width + s || maxY < -s || minY > height + s) return;
  ctx.save();
  if (moving?.waiting) {
    MFRopeArt.stroke(ctx, points, s * .4, s * .51, '#fff1b433', false, save.graphics, head);
  }
  if (G.bump?.i === i) { const d = headDirection(G.paths[i]), a = screen(G.paths[i].at(-1)), b = screen(H.add(G.paths[i].at(-1), d)), t = Math.sin(G.bump.time / .25 * Math.PI) * .1; ctx.translate((b.x - a.x) * t, (b.y - a.y) * t); }
  ctx.lineJoin = ctx.lineCap = 'round';
  const tip = points.at(-1);
  const { x: dx, y: dy } = head;
  const arrow = (grow, fill) => {
    const reach = s * .44 + grow, back = s * .12, half = s * .32 + grow;
    path(ctx, [{ x: tip.x + dx * reach, y: tip.y + dy * reach }, { x: tip.x - dx * back - dy * half, y: tip.y - dy * back + dx * half }, { x: tip.x - dx * back + dy * half, y: tip.y - dy * back - dx * half }], true);
    ctx.fillStyle = fill; ctx.fill();
  };
  if (G.hint === i || G.selected === i) {
    const pulse = reduced ? .5 : .5 + .5 * Math.sin(time * 7); ctx.shadowColor = '#fff0b0'; ctx.shadowBlur = s * (.22 + .13 * pulse);
    MFRopeArt.stroke(ctx, points, s * .4, s * .56, '#fff1b4', !!moving && !moving.waiting, save.graphics, head);
    if (save.graphics !== 'tiles') arrow(s * .09, '#fff1b4'); ctx.shadowBlur = 0;
  }
  // Texture coordinates start at the moving tail. Adding an animation phase
  // here would make the weave slip relative to the rope itself.
  const animated = !!moving && !moving.waiting && (moving.progress < moving.distance || !!flip);
  if (drawing.foldIndex > 0 && drawing.foldIndex < points.length - 1) {
    MFRopeArt.draw(ctx, points.slice(0, drawing.foldIndex + 1), s * .4, col, null, animated, save.graphics);
    // Paint the entire returning strand over the outgoing strand, including
    // its opaque cord and texture, then the arrowhead on top of both.
    MFRopeArt.draw(ctx, points.slice(drawing.foldIndex), s * .4, col, { x: dx, y: dy }, animated, save.graphics);
  } else MFRopeArt.draw(ctx, points, s * .4, col, { x: dx, y: dy }, animated, save.graphics);
  ctx.restore();
}
function drawActivations() {
  // Flash the sprite that is actually on screen, including a paused route or
  // the outgoing side of a queued spring. The logical rope may already be gone.
  for (const [id, remaining] of G.activations) {
    const move = G.moves.get(id); if (!move && !G.paths[id]) continue;
    const flip = springFlip(move), drawing = flip ? springDrawing(id, flip) : ropeDrawing(id);
    if (!drawing) continue;
    const { points, head } = drawing, s = G.view.scale, tip = points.at(-1);
    ctx.save(); ctx.globalAlpha *= .28 * Math.min(1, remaining / .18);
    MFRopeArt.stroke(ctx, points, s * .4, s * .43, '#fff8dc', !!move && !move.waiting, save.graphics, head);
    if (save.graphics !== 'tiles') {
      const dx = head.x, dy = head.y, reach = s * .44, back = s * .12, half = s * .308;
      path(ctx, [{ x: tip.x + dx * reach, y: tip.y + dy * reach }, { x: tip.x - dx * back - dy * half, y: tip.y - dy * back + dx * half }, { x: tip.x - dx * back + dy * half, y: tip.y - dy * back - dx * half }], true);
      ctx.fillStyle = '#fff8dc'; ctx.fill();
    }
    ctx.restore();
  }
}
// With reduced motion a spring does not spin: it turns at once when the bounce ends.
function springSpin(move) {
  if (!move || reduced) return 0;
  const approach = Math.min(1, Math.max(0, move.progress - (move.distance - 1)));
  const returned = (springFlip(move)?.turn || 0) * move.bounceLength;
  return Math.PI * (approach + returned) / (1 + move.bounceLength);
}
function gearPath(s, hole = false) {
  const gear = new Path2D();
  for (let i = 0; i < 32; i++) {
    const angle = i * Math.PI / 16, radius = s * (i % 4 < 2 ? .36 : .285), x = Math.cos(angle) * radius, y = Math.sin(angle) * radius;
    if (i) gear.lineTo(x, y); else gear.moveTo(x, y);
  }
  gear.closePath();
  if (hole) { gear.moveTo(s * .245, 0); gear.arc(0, 0, s * .245, 0, Math.PI * 2, true); }
  return gear;
}
function drawTileSpring(spring, move) {
  const s = G.view.scale, p = screen(spring), alpha = ctx.globalAlpha;
  ctx.save(); ctx.translate(p.x, p.y);
  ctx.rotate((move?.rotation ?? springRotations.get(G.level)?.get(springKey(spring)) ?? 0) + springSpin(move));
  const gear = gearPath(s); ctx.globalAlpha = alpha * .38; ctx.fillStyle = '#ffc169'; ctx.fill(gear);
  ctx.globalAlpha = alpha * .9; ctx.strokeStyle = '#f4bf78'; ctx.lineWidth = s * .035; ctx.lineJoin = 'bevel'; ctx.stroke(gear);
  ctx.globalAlpha = alpha * .3; ctx.strokeStyle = '#fff4cf'; ctx.lineWidth = s * .01; ctx.stroke(gear);
  ctx.globalAlpha = alpha * .85; path(ctx, [{ x: -s * .14, y: s * .11 }, { x: -s * .14, y: -s * .11 }, { x: s * .14, y: -s * .11 }, { x: s * .14, y: s * .07 }]);
  ctx.strokeStyle = '#ffd293'; ctx.lineWidth = s * .038; ctx.stroke();
  path(ctx, [{ x: s * .065, y: s * .015 }, { x: s * .14, y: s * .12 }, { x: s * .215, y: s * .015 }]); ctx.stroke(); ctx.restore();
}
function drawSpring(spring, move) {
  if (save.graphics === 'tiles') return drawTileSpring(spring, move);
  const s = G.view.scale, p = screen(spring);
  ctx.save(); ctx.translate(p.x, p.y);
  ctx.beginPath(); ctx.arc(0, s * .025, s * .34, 0, Math.PI * 2); ctx.fillStyle = '#00000055'; ctx.fill();
  const cushion = ctx.createRadialGradient(-s * .1, -s * .12, s * .02, 0, 0, s * .32);
  cushion.addColorStop(0, '#6c5138'); cushion.addColorStop(1, '#2d3029');
  ctx.beginPath(); ctx.arc(0, 0, s * .3, 0, Math.PI * 2); ctx.fillStyle = cushion; ctx.fill();
  // Rotate the braided rim with the coil so the spin stays visible even
  // while the rope covers the center of the spring.
  ctx.rotate((move?.rotation ?? springRotations.get(G.level)?.get(springKey(spring)) ?? 0) + springSpin(move));
  const gear = gearPath(s, true); ctx.fillStyle = '#887349'; ctx.fill(gear, 'evenodd'); ctx.strokeStyle = '#d6ba7a'; ctx.lineWidth = s * .025; ctx.lineJoin = 'bevel'; ctx.stroke(gear);
  const rim = Array.from({ length: 25 }, (_, i) => ({ x: Math.cos(i * Math.PI / 12) * s * .285, y: Math.sin(i * Math.PI / 12) * s * .285 }));
  MFRopeArt.draw(ctx, rim, s * .085, '#b69b6c', null);
  const coil = new Path2D();
  for (let t = 0; t <= Math.PI * 5; t += .14) {
    const r = s * (.035 + .0115 * t), x = Math.cos(t) * r, y = Math.sin(t) * r;
    if (!t) coil.moveTo(x, y); else coil.lineTo(x, y);
  }
  ctx.lineCap = 'round'; ctx.strokeStyle = '#211e1a'; ctx.lineWidth = s * .09; ctx.stroke(coil);
  const copper = ctx.createLinearGradient(-s * .2, -s * .2, s * .2, s * .2);
  copper.addColorStop(0, '#efc78b'); copper.addColorStop(.45, '#ce9454'); copper.addColorStop(1, '#94603c');
  ctx.strokeStyle = copper; ctx.lineWidth = s * .058; ctx.stroke(coil);
  ctx.translate(-s * .008, -s * .012); ctx.strokeStyle = '#ffe0aa66'; ctx.lineWidth = s * .016; ctx.stroke(coil);
  ctx.restore();
}
function drawMirrors(activeSprings, dynamic = false) {
  const s = G.view.scale;
  for (const mirror of G.level.mirrors || []) {
    const opacity = featureOpacity(mirror.cell);
    if (opacity <= 0 || (dynamic ? opacity === 1 : opacity < 1)) continue;
    const d = G.level.grid === 'hex' ? H.DIRS[mirror.axis] : mirror.slope === '/' ? [1, -1] : [1, 1];
    const a = screen(H.add(mirror.cell, d, -.37)), b = screen(H.add(mirror.cell, d, .37));
    const length = Math.hypot(b.x - a.x, b.y - a.y);
    if (save.graphics === 'tiles') {
      ctx.save(); ctx.globalAlpha *= opacity; ctx.translate((a.x + b.x) / 2, (a.y + b.y) / 2); ctx.rotate(Math.atan2(b.y - a.y, b.x - a.x));
      const alpha = ctx.globalAlpha, glass = new Path2D(); glass.rect(-length / 2, -s * .08, length, s * .16);
      ctx.globalAlpha = alpha * .4; ctx.fillStyle = '#8edce0'; ctx.fill(glass);
      ctx.globalAlpha = alpha * .9; ctx.strokeStyle = '#9ad7d4'; ctx.lineWidth = s * .03; ctx.lineJoin = 'bevel'; ctx.stroke(glass);
      ctx.restore(); continue;
    }
    ctx.save(); ctx.globalAlpha *= opacity; ctx.translate((a.x + b.x) / 2, (a.y + b.y) / 2); ctx.rotate(Math.atan2(b.y - a.y, b.x - a.x));
    ctx.lineCap = ctx.lineJoin = 'round';
    // Soft glass in a rounded, cord-bound frame. Both faces remain identical.
    path(ctx, [{ x: -length / 2, y: 0 }, { x: length / 2, y: 0 }]);
    ctx.strokeStyle = '#091e27'; ctx.lineWidth = s * .22; ctx.stroke();
    ctx.strokeStyle = '#766f58'; ctx.lineWidth = s * .17; ctx.stroke();
    const glass = ctx.createLinearGradient(0, -s * .06, 0, s * .06);
    glass.addColorStop(0, '#688c87'); glass.addColorStop(.45, '#a1b7a5'); glass.addColorStop(1, '#517d7d');
    ctx.strokeStyle = glass; ctx.lineWidth = s * .105; ctx.stroke();
    for (const sign of [-1, 1]) {
      const x = sign * (length / 2 - s * .035);
      path(ctx, [{ x: x - s * .04, y: -s * .06 }, { x: x + s * .04, y: s * .06 }]);
      ctx.strokeStyle = '#b4a17c'; ctx.lineWidth = s * .055; ctx.stroke();
      if (s > 24) {
        path(ctx, [{ x: x - s * .06, y: -s * .02 }, { x: x + s * .02, y: s * .07 }]);
        ctx.strokeStyle = '#dcc49a88'; ctx.lineWidth = s * .018; ctx.stroke();
      }
    }
    ctx.restore();
  }
  for (const spring of G.level.springs || []) {
    const opacity = featureOpacity(spring), move = activeSprings.get(springKey(spring));
    if (opacity <= 0 || (dynamic ? opacity === 1 && !move : opacity < 1 || move)) continue;
    ctx.save(); ctx.globalAlpha *= opacity; drawSpring(spring, move); ctx.restore();
  }
}
function drawGrid() {
  const v = G.view, s = v.scale;
  if (!v.grid || v.grid.ox !== v.ox || v.grid.oy !== v.oy || v.grid.scale !== s) {
    const cells = H.cells(G.level), points = new Map(cells.map(p => [springKey(p), screen(p)]));
    const directions = G.level.grid === 'hex' ? H.DIRS.slice(0, 3) : [[1, 0], [0, 1]];
    const lines = new Path2D(), dots = new Path2D(), radius = Math.max(1.2, s * .035);
    for (const p of cells) {
      const at = points.get(springKey(p));
      dots.moveTo(at.x + radius, at.y); dots.arc(at.x, at.y, radius, 0, Math.PI * 2);
      // One half of the directions draws each valid neighbor link exactly once.
      for (const [dq, dr] of directions) {
        const next = points.get((p.q + dq) + ',' + (p.r + dr));
        if (next) { lines.moveTo(at.x, at.y); lines.lineTo(next.x, next.y); }
      }
    }
    v.grid = { ox: v.ox, oy: v.oy, scale: s, lines, dots };
  }
  // The cleared board fades out after Solve; with reduced motion it stays, then goes.
  ctx.save(); ctx.globalAlpha *= G.clearOutro == null ? 1 : 1 - (reduced ? Math.floor(G.clearOutro) : G.clearOutro);
  ctx.strokeStyle = save.oled ? '#b3d7d940' : '#b3d7d913';
  ctx.lineWidth = Math.max(.6, Math.min(1, s * .025)); ctx.stroke(v.grid.lines);
  ctx.fillStyle = save.oled ? '#b3d7d95c' : '#b3d7d91c'; ctx.fill(v.grid.dots); ctx.restore();
}
// Path2D.roundRect needs Safari 16, so trace the corners for iOS 15 iPads.
function roundedRect(path, x, y, w, h, r) {
  path.moveTo(x + r, y); path.arcTo(x + w, y, x + w, y + h, r); path.arcTo(x + w, y + h, x, y + h, r);
  path.arcTo(x, y + h, x, y, r); path.arcTo(x, y, x + w, y, r); path.closePath();
}
function drawRestingBoard(activeSprings) {
  ctx.clearRect(0, 0, width, height);
  const board = new Path2D(), b = G.view.panel, s = G.view.scale;
  roundedRect(board, b.x, b.y, b.w, b.h, Math.min(22, s * .4));
  const surface = ctx.createLinearGradient(0, b.y, 0, b.y + b.h);
  surface.addColorStop(0, save.oled ? '#ffffff04' : '#ffffff0c'); surface.addColorStop(1, save.oled ? '#ffffff02' : '#ffffff06');
  ctx.fillStyle = surface; ctx.fill(board); ctx.strokeStyle = '#ffffff14'; ctx.lineWidth = 1.5; ctx.stroke(board);
  ctx.save(); ctx.clip(board);
  drawGrid();
  drawMirrors(activeSprings);
  for (let i = 0; i < G.paths.length; i++) if (G.paths[i] && !G.moves.has(i) && i !== G.hint && i !== G.selected && i !== G.bump?.i) drawRope(i, 0);
  ctx.restore();
  // Queued ropes are stationary too, including their visible portions outside
  // the board. Keep them in the raster cache until they can advance again.
  for (const move of G.moves.values()) if (move.waiting) drawRope(move.i, 0);
}
function draw(time) {
  drawNext = false;
  if (!G.level) { ctx.clearRect(0, 0, width, height); return; }
  const activeSprings = new Map();
  for (const move of G.moves.values()) if (move.spring && !activeSprings.has(springKey(move.spring))) activeSprings.set(springKey(move.spring), move);
  // Reuse the rasterized stationary scene, not hundreds of texture paths on
  // every frame. Logical moves use fresh arrays, so undo/settling invalidate it.
  const moving = [...G.moves.values()].map(m => m.waiting ? m.serial + '@' + m.progress : m.serial).join(',');
  const features = G.featureLevel === G.level ? [...G.featureStates].map(([key, s]) => key + ':' + (s.alpha === 1 ? 1 : s.alpha === 0 ? 0 : 'fade')).join(';') : '';
  const key = [G.level, G.paths, G.frozen, features, G.clearOutro, G.view.ox, G.view.oy, G.view.scale, G.hint, G.selected, G.bump?.i, moving, !!save.oled, save.graphics];
  if (key.some((v, i) => v !== restingKey[i])) {
    ctx = restingContext;
    try { drawRestingBoard(activeSprings); restingKey = key; } finally { ctx = mainContext; }
  }
  ctx.save(); ctx.setTransform(1, 0, 0, 1, 0, 0); ctx.clearRect(0, 0, canvas.width, canvas.height); ctx.drawImage(restingCanvas, 0, 0); ctx.restore();
  drawMirrors(activeSprings, true);
  for (const i of new Set([G.hint, G.selected, G.bump?.i])) if (i >= 0 && G.paths[i] && !G.moves.has(i)) drawRope(i, time);
  // Departing ropes stay visible all the way off-screen, including rotated boards.
  for (const [i, move] of G.moves) if (!move.waiting) drawRope(i, time);
  drawActivations();
}
function distanceTo(p, a, b) { const dx = b.x - a.x, dy = b.y - a.y, t = Math.max(0, Math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / (dx * dx + dy * dy))); return Math.hypot(p.x - a.x - dx * t, p.y - a.y - dy * t); }
function pickRope(p, padding = 0) {
  if (!G.level || G.auto) return -1;
  // Anywhere on the board picks the nearest rope that can move: a near miss is never a lost tap.
  const b = G.view.panel, onBoard = p.x >= b.x && p.x <= b.x + b.w && p.y >= b.y && p.y <= b.y + b.h;
  let best = -1, distance = onBoard ? Infinity : Math.max(G.view.scale * .43, padding);
  G.paths.forEach((rope, i) => {
    const move = G.moves.get(i);
    if (!rope || move && (move.event !== 'bounce' || move.queued)) return;
    const flip = springFlip(move), drawing = flip ? springDrawing(i, flip) : ropeDrawing(i), points = drawing.points.slice(), tip = points.at(-1);
    points.push({ x: tip.x + drawing.head.x * G.view.scale * .35, y: tip.y + drawing.head.y * G.view.scale * .35 });
    for (let j = 1; j < points.length; j++) { const v = distanceTo(p, points[j - 1], points[j]); if (v < distance) { distance = v; best = i; } }
  });
  return best;
}
const pointerPosition = e => { const r = canvas.getBoundingClientRect(); return { x: e.clientX - r.left, y: e.clientY - r.top }; };
const input = MFInput.create({ view: () => ({ ...G.view, width, height }), camera: () => G.camera, change: camera => setCamera(camera),
  pick: pickRope, tap: i => { G.selected = -1; tap(i); } });
const consume = e => { if (e.cancelable) e.preventDefault(); e.stopPropagation(); };
let how = 'touch'; // How the last tap was made: touch, mouse, pen or keyboard, for the play's record.
const contact = e => ({ ...pointerPosition(e), id: e.pointerId, type: how = e.pointerType, width: e.width, height: e.height });
function resetInput() {
  for (const id of input.pointers.keys()) { try { canvas.releasePointerCapture(id); } catch { /* A canceled pointer may already be released. */ } }
  input.reset();
}
canvas.addEventListener('pointerdown', e => {
  if (e.button !== 0 || !G.level || G.ended || G.loading) return;
  consume(e); cameraTween = null;
  if (e.pointerType === 'mouse') canvas.focus({ preventScroll: true });
  try { canvas.setPointerCapture(e.pointerId); } catch { /* Detached/synthetic pointers need no capture. */ }
  input.down(contact(e));
});
canvas.addEventListener('pointermove', e => {
  if (!input.pointers.has(e.pointerId)) return;
  consume(e); input.move(contact(e));
});
canvas.addEventListener('pointerup', e => { consume(e); input.up(contact(e)); });
for (const name of ['pointercancel', 'lostpointercapture']) canvas.addEventListener(name, e => input.cancel(e.pointerId));
for (const name of ['blur', 'pagehide']) window.addEventListener(name, resetInput);
// Phones make a click only from a lone finger, so a hand resting on the screen would block every
// button. Each touch tap on a control clicks it here, whatever other fingers are down, and the
// browser's own click for that tap, if it comes, is dropped.
const control = el => el?.closest?.('button, a[href], summary, label, input[type=checkbox], input[type=radio]');
const touches = new Map(); let ownClick = 0;
document.addEventListener('pointerdown', e => { if (e.pointerType === 'touch') touches.set(e.pointerId, { el: control(e.target), x: e.clientX, y: e.clientY }); }, true);
document.addEventListener('pointercancel', e => touches.delete(e.pointerId), true);
document.addEventListener('pointerup', e => {
  const t = touches.get(e.pointerId); touches.delete(e.pointerId);
  const el = control(document.elementFromPoint(e.clientX, e.clientY));
  if (t?.el && el === t.el && Math.hypot(e.clientX - t.x, e.clientY - t.y) < 24) { ownClick = performance.now() + 700; el.click(); }
}, true);
document.addEventListener('click', e => { if (e.isTrusted && e.pointerType !== 'mouse' && performance.now() < ownClick) { e.preventDefault(); e.stopPropagation(); } }, true);
document.addEventListener('visibilitychange', () => { if (document.hidden) resetInput(); });
// Cancel browser gestures on the game surface, not scrolling/form controls in
// the menu. These cannot cancel gestures reserved by iOS or Android itself.
for (const name of ['touchstart', 'touchmove', 'touchend']) canvas.addEventListener(name, consume, { passive: false });
for (const name of ['contextmenu', 'selectstart', 'dragstart']) $('game').addEventListener(name, consume);
document.addEventListener('contextmenu', e => { if (e.target.closest('button')) consume(e); });
for (const name of ['gesturestart', 'gesturechange', 'gestureend']) document.addEventListener(name, e => {
  if (!menuOpen()) consume(e);
}, { passive: false });
canvas.addEventListener('wheel', e => { consume(e); zoomTo(G.camera.zoom * Math.exp(-e.deltaY * .002), pointerPosition(e)); }, { passive: false });
// Pinch, drag and the scroll wheel zoom and pan; + − 0 do the same from a keyboard.
function fitBoard() { resetInput(); setCamera({ zoom: 1, x: 0, y: 0 }, true); }
$('zoomFit').onclick = fitBoard;
$('fullscreen').hidden = !document.fullscreenEnabled;
$('fullscreen').onclick = async () => {
  try { if (document.fullscreenElement) await document.exitFullscreen(); else await document.documentElement.requestFullscreen(); }
  catch { notice('Fullscreen is unavailable in this browser.'); }
};
document.addEventListener('fullscreenchange', () => {
  const active = !!document.fullscreenElement; $('fullscreen').setAttribute('aria-pressed', active);
  $('fullscreen').title = active ? 'Exit fullscreen' : 'Enter fullscreen'; resize();
});
canvas.addEventListener('keydown', e => {
  if (['+', '=', '-', '0'].includes(e.key)) { e.preventDefault(); if (e.key === '0') fitBoard(); else zoomTo(G.camera.zoom * (e.key === '-' ? 1 / 1.5 : 1.5)); }
  const ropes = G.paths.flatMap((p, i) => p ? [i] : []); if (!ropes.length) return;
  if (e.key.startsWith('Arrow')) { e.preventDefault(); const step = ['ArrowLeft', 'ArrowUp'].includes(e.key) ? -1 : 1; G.selected = ropes[(ropes.indexOf(G.selected) + step + ropes.length) % ropes.length]; focusRope(G.selected); }
  if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); how = 'keyboard'; if (G.selected >= 0) tap(G.selected); }
});
function renderChooser() {
  const journey = draft.kind === 'journey', code = H.code(draft), available = H.available(draft, chaptersFor(draft));
  $('journey').setAttribute('aria-pressed', journey); $('custom').setAttribute('aria-pressed', !journey); $('customSettings').hidden = journey;
  $('seed').value = draft.seed; $('count').value = draft.count; $('gridChoice').value = draft.grid;
  $('minDifficulty').value = draft.min; $('maxDifficulty').value = draft.max;
  const minimumSize = draft.mirrors || draft.springs ? 8 : 4;
  for (const id of ['gridWidth', 'gridHeight']) { $(id).min = minimumSize; $(id).max = draft.colossal ? 48 : 24; }
  $('colossal').checked = !!draft.colossal; $('colossalHint').hidden = !draft.colossal;
  $('gridWidth').value = draft.width || 10; $('gridHeight').value = draft.height || 14;
  $('gridSizeHint').hidden = minimumSize === 4;
  for (const id of ['count', 'minDifficulty', 'maxDifficulty', 'gridWidth', 'gridHeight']) {
    $(id + 'Value').value = $(id).value;
    $(id).setAttribute('aria-valuetext', $(id).value + (id === 'gridWidth' ? ' columns' : id === 'gridHeight' ? ' rows' : id === 'count' ? ' levels' : ' out of 100'));
  }
  $('mirrors').checked = draft.mirrors; $('springs').checked = draft.springs;
  $('share').textContent = 'Copy set link'; $('share').title = code;
  $('setSummary').textContent = journey ? '120 tangles · square + hex' : draft.count + ' tangles · ' + draft.width + ' × ' + draft.height + ' · ' + ({ mixed: 'square + hex', square: 'square', hex: 'hex' }[draft.grid]);
  $('unlockRule').textContent = journey ? 'Clear each group’s last level to open the next ten. Play any open level.' : 'Every level is open. Ropes fill the chosen grid; difficulty changes how much unlocking they need.';
  const scores = save.sets[code] || {}, stars = Object.values(scores).reduce((n, best) => n + best.stars, 0);
  $('starTotal').textContent = stars + ' / ' + draft.count * 3 + ' ★'; $('starBar').style.width = 100 * stars / (draft.count * 3) + '%';
  // Home offers the level in progress, or else the first open level without a score.
  [$('playLabel').textContent, $('play').onclick] = code === H.code(opts) && G.level && !G.ended ? ['Continue level ' + (G.index + 1), closeChooser]
    : ['Play level ' + (resumeIndex(draft) + 1), () => play(resumeIndex(draft))];
  $('grid').replaceChildren();
  for (let i = 0; i < draft.count; i++) {
    if (i % 10 === 0) {
      const heading = document.createElement('h3'), range = 'Levels ' + (i + 1) + '–' + Math.min(draft.count, i + 10);
      heading.innerHTML = journey ? 'Chapter ' + (i / 10 + 1) + (i < available ? '<small>' + range : '<svg><use href="#i-lock"/></svg><small>' + range + ' · Clear level ' + i + ' to unlock') + '</small>' : range;
      $('grid').append(heading);
    }
    const button = document.createElement('button'), kind = H.spec(draft, i).grid, best = scores[i];
    button.classList.toggle('current', i === G.index && code === H.code(opts)); button.classList.toggle('solved', !!best);
    button.innerHTML = '<svg aria-hidden="true"><use href="#i-' + kind + '"/></svg>' + (i + 1) + '<small>' + (best?.crown ? '<svg class="crown"><use href="#i-crown"/></svg>' : '') + (best ? '★'.repeat(best.stars) + '☆'.repeat(3 - best.stars) : '') + '</small>';
    button.dataset.level = i + 1; button.disabled = i >= available;
    button.setAttribute('aria-label', 'Level ' + (i + 1) + ', ' + kind + (button.disabled ? ', locked' : best ? ', ' + best.stars + ' stars' + (best.crown ? ' and a crown' : '') : ''));
    button.onclick = () => play(i); $('grid').append(button);
  }
}
function resumeIndex(options) {
  const scores = save.sets[H.code(options)] || {};
  let i = 0; while (scores[i]) i++; return Math.min(i, H.available(options, chaptersFor(options)) - 1);
}
function play(i) { opts = { ...draft }; if (opts.kind === 'custom') save.custom = opts; audio(); start(i); }
function closeChooser() { $('chooser').close(); syncMusic(); }
function openSettings() { resetInput(); $('settings').showModal(); syncMusic(); }
function chooser() { resetInput(); cameraTween = null; $('result').close(); draft = { ...opts }; renderChooser(); $('chooser').showModal(); syncMusic(); }
function settings(changed = '') {
  let min = Number($('minDifficulty').value), max = Number($('maxDifficulty').value);
  if (min > max) { if (changed === 'maxDifficulty') min = max; else max = min; }
  const parsed = H.parseCode($('seed').value);
  draft = parsed ||
    H.normalize({ width: $('gridWidth').value, height: $('gridHeight').value, seed: $('seed').value, count: $('count').value, grid: $('gridChoice').value,
      min, max, mirrors: $('mirrors').checked, springs: $('springs').checked, colossal: $('colossal').checked });
  if (draft.kind === 'custom') { save.custom = draft; persist(); } renderChooser();
}
$('levels').onclick = chooser; $('resultLevels').onclick = chooser;
$('openSettings').onclick = $('homeSettings').onclick = $('sharingSettings').onclick = openSettings;
$('journey').onclick = () => { draft = { ...H.DEFAULT }; renderChooser(); };
$('custom').onclick = () => { const previous = draft.kind === 'custom' ? draft : save.custom; draft = H.normalize({ ...previous, kind: 'custom', seed: previous?.seed || 'MONKEYFIST', count: previous?.count || 120, grid: previous?.grid || 'mixed' }); renderChooser(); };
$('chooser').addEventListener('cancel', e => { e.preventDefault(); closeChooser(); });
$('settings').addEventListener('close', syncMusic);
$('sharing').onchange = () => { sharing.set($('sharing').checked); syncSharing(); };
$('result').addEventListener('cancel', e => { e.preventDefault(); chooser(); });
$('restart').onclick = $('again').onclick = () => start(G.index); $('next').onclick = () => start(G.index + 1);
$('undo').onclick = undo; $('hint').onclick = hint; $('autoSolve').onclick = autoSolve;
$('rating').querySelectorAll('button').forEach((button, i) => button.onclick = () => rate(i + 1));
for (const id of ['seed', 'gridChoice', 'mirrors', 'springs', 'colossal']) $(id).onchange = () => settings(id);
for (const id of ['count', 'minDifficulty', 'maxDifficulty', 'gridWidth', 'gridHeight']) $(id).oninput = () => settings(id);
$('dice').onclick = () => { const n = new Uint32Array(2); crypto.getRandomValues(n); $('seed').value = (n[0].toString(36) + n[1].toString(36)).slice(0, 10).toUpperCase(); settings(); };
$('defaultSeed').onclick = () => { $('seed').value = 'MONKEYFIST'; settings(); };
$('share').onclick = async () => { const u = new URL(location.href); u.searchParams.set('set', H.code(draft)); u.searchParams.delete('level'); try { await navigator.clipboard.writeText(u.href); $('share').textContent = 'Link copied'; } catch { $('share').textContent = H.code(draft); } };
$('settings').addEventListener('change', e => {
  if (e.target.type === 'radio') save[e.target.name] = e.target.value;
  save.oled = $('oled').checked;
  audio(); persist(); syncDisplay(); syncMusic(); restingKey = []; drawNext = true;
});
new ResizeObserver(resize).observe($('boardWrap'));
start(Math.max(0, Number(params.get('level') || (save.code === H.code(opts) && save.level) || 1) - 1));
function frame(time) { const dt = Math.min(.05, (time - lastTime) / 1000); lastTime = time; update(dt); if (drawNext || G.moving || G.activations.size || G.hintTime > 0 || G.bump || G.selected >= 0) draw(time / 1000); requestAnimationFrame(frame); }
requestAnimationFrame(frame);
// New versions, from revision's appUpdate (absent elsewhere). The button loads one
// now and keeps this level's progress; otherwise it loads when the next level starts.
// The release revision tells each deploy (v1.0.0, or v1.0.0+3 past it); "dev" elsewhere.
$('version').textContent += document.querySelector('meta[name=release]').content;
// If nobody's playing when it's found (no moves yet, no dialog open), it loads at once: revision
// keeps serving the old version, even to a reload or a new tab, until the page asks for it.
if (window.appUpdate) window.appUpdate.onupdatefound = () => {
  $('update').hidden = false; if (!G.play?.moves.length && !G.ended && !document.querySelector('dialog[open]')) $('update').onclick();
};
$('update').onclick = () => {
  if (G.ended) { if (G.index + 1 < H.available(opts, chaptersFor(opts))) { G.index++; updateURL(); } }
  else if (G.level) {
    const { paths, plan, taps, history, lost, auto, usedAutoSolve, combo, clearNo, camera, play } = G;
    try {
      sessionStorage.setItem('monkey-fist-resume', JSON.stringify({ code: H.code(opts), index: G.index, board: boardKey(G.level),
        state: { paths, plan, taps, history, lost, auto, usedAutoSolve, combo, clearNo, camera, play, assisted: [...G.assisted] } }));
    } catch { /* Without storage the level starts over. */ }
  }
  $('update').disabled = true; window.appUpdate.reload();
};
/** The whole board, as the rules see it: grid, size, ropes, mirrors and springs. */
function boardKey(level) { return H.GRID_VERSION + H.layoutKey(level); }
/** Puts back the progress saved before an update, if it is for this very board. A save from
 *  before boardKey (the ropes alone) never matches, so that level starts over. */
function resume(level) {
  let saved; try { saved = JSON.parse(sessionStorage.getItem('monkey-fist-resume')); sessionStorage.removeItem('monkey-fist-resume'); } catch { return false; }
  if (saved?.code !== H.code(opts) || saved.index !== G.index) return false;
  if (saved.board !== boardKey(level)) { notice('Updated. This level changed, so it starts over.'); return false; }
  Object.assign(G, saved.state, { assisted: new Set(saved.state.assisted) });
  notice('Updated. Your progress is kept.'); return true;
}
// Feedback goes to Tim's one inbox through revision's feedback.js (the settings link to feedback/,
// and the rating in #result, which shows only once it loads). Tim's answers to notes sent from this
// device are shown once, when the game opens. Finished levels go to the plays table (sharePlay)
// until the person turns that off in Settings: revision's sharing.js keeps the choice, and Levels
// says so while it's on. The native apps ask first.
let feedback, sharing, sql;
const syncSharing = () => { $('sharing').checked = sharing.on; $('sharingNote').hidden = !sharing.on; };
Promise.all(['feedback', 'sharing', 'sql'].map(name => import('/_revision/' + name + '.js'))).then(async modules => {
  [{ feedback }, { sharing }, { sql }] = modules; document.documentElement.classList.add('feedback'); syncSharing();
  const answers = await feedback.replies();
  $('replyList').textContent = answers.map(a => '“' + a.asked + '”\n' + a.text).join('\n\n');
  if (answers.length) { $('replies').showModal(); feedback.heard(answers.map(a => a.id)); }
}, () => { /* Offline, or not on revision: no rating or sharing, and answers wait for the next time. */ });
// Offline support: revision's worker keeps each version's files, minus these folders.
const SKIP = 'tests/,scripts/,docs/,encantis/src/,encantis/scripts/,encantis/tests/';
navigator.serviceWorker?.register('/_revision/sw.js?skip=' + SKIP, { scope: location.pathname.replace(/[^/]*$/, '') }).catch(() => {});
window.__game = { G, start, tap, undo, hint, autoSolve, update, draw, screen, get options() { return opts; }, save, get sound() { return gameAudio.sound; }, get music() { return gameAudio.music; } };
