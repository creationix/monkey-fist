/* global MFGame */
'use strict';
// The Encantis core, dist/core.wasm (plain WebAssembly, no imports): the game's board
// generator, behind MFGame.generate's interface, and its rules of play (rules, below).
// Node (tests, the Journey builder) loads the wasm synchronously.
(function (root) {
  const node = typeof module === 'object' && module.exports;
  const engine = () => root.MFGame || require('../../web/game-engine.js');
  // The output buffer: the board, its par certificate and layout key, then the
  // measured play (put_level in src/abi.ents).
  const decode = (out, f) => {
    let k = 0; const next = () => out[k++];
    const hex = next() === 1, W = next(), H = next(), par = next(), exact = next() === 1;
    const ropes = Array.from({ length: next() }, () => Array.from({ length: next() }, () => ({ q: next(), r: next() })));
    const mirrors = Array.from({ length: next() }, () => {
      const q = next(), r = next(), kind = next();
      return hex ? { cell: { q, r }, axis: kind } : { cell: { q, r }, slope: kind ? '\\' : '/' };
    });
    const springs = Array.from({ length: next() }, () => ({ q: next(), r: next() }));
    const plan = Array.from({ length: next() }, () => next());
    const layoutKey = String.fromCharCode(...Array.from({ length: next() }, () => next()));
    const [manualSlides, manualBounces, repeatedRopes, automaticRopes, usedMirrors, usedSprings, manualMirrors, manualSprings] = out.slice(k);
    return { grid: hex ? 'hex' : 'square', W, H, par, exact, ropes, mirrors, springs, plan, layoutKey, coverage: f(2),
      play: { casualWins: f(0), work: manualSlides + manualBounces, challenge: Number(f(1).toFixed(3)) },
      slideStats: { manualSlides, manualBounces, repeatedRopes, automaticRopes },
      ...(usedMirrors >= 0 ? { mechanicStats: { usedMirrors, usedSprings, manualMirrors, manualSprings } } : {}) };
  };
  const EVENTS = ['exit', 'bounce', 'slide'];
  // The rules of play, as MFGame gives them (tap, allFree, replay, frozenRopes, guide, wander,
  // reachableFeatures), plus knotted. Each call writes a position to the input, as
  // read_position in src/abi.ents reads it: the board (its size, ropes, mirrors and springs), the
  // ropes' paths now (null for one that has left), and a list of moves (a preferred order, or
  // the moves to replay). The board's own ropes are part of it: they decide which kernels it
  // runs on (tracked in src/mech.ents).
  const rules = x => {
    const read = () => { const n = x.out_len(), out = new Array(n); for (let i = 0; i < n; i++) out[i] = x.out_get(i); return out; };
    const cells = (w, p) => { w.push(p.length); for (const c of p) w.push(c.q, c.r); };
    const position = (b, paths, moves = []) => {
      const hex = b.grid === 'hex', w = [hex ? 1 : 0, b.W, b.H, b.ropes.length];
      for (const p of b.ropes) cells(w, p);
      w.push((b.mirrors || []).length);
      for (const m of b.mirrors || []) w.push(m.cell.q, m.cell.r, hex ? m.axis : m.slope === '\\' ? 1 : 0);
      cells(w, b.springs || []); w.push(paths.length);
      for (const p of paths) if (p) cells(w, p); else w.push(0);
      w.push(moves.length, ...moves);
      x.in_reset(); for (const v of w) x.in_push(v);
    };
    return {
      // The tap of rope i: null where it isn't allowed, else the paths after, the event
      // ('exit', 'bounce' or 'slide'), the distance its head went and the route it took.
      tap(b, paths, i) {
        position(b, paths); const event = x.tap(i); if (event < 0) return null;
        const out = read(); let k = 0;
        const take = () => Array.from({ length: out[k++] }, () => ({ q: out[k++], r: out[k++] }));
        const distance = out[k++], route = take(), path = take(), next = paths.slice();
        next[i] = path.length ? path : null;
        return { paths: next, event: EVENTS[event], distance, route };
      },
      allFree(b, paths) { position(b, paths); return x.all_free() === 1; },
      replay(b, moves, paths = b.ropes) { position(b, paths, moves); const solved = x.replay() === 1; return { solved, taps: x.out_get(0) }; },
      frozenRopes(b, paths = b.ropes) { position(b, paths); x.frozen(); return read(); },
      // A route from paths, the preferred order first: solved is true, false for a knot (no
      // route at all), or null when the search ran out first. The core's budget, the same for
      // a hint and an auto-solve.
      guide(b, paths, prefer = []) {
        position(b, paths, prefer); x.guide(); const out = read();
        return { solved: out[0] === 1 ? true : out[0] === 0 ? false : null, nodes: out[1], moves: out.slice(2) };
      },
      // A random route from paths, for an auto-solve that doesn't give away the best one: as
      // guide's answer. The seed picks the route; prefer (the route the game knows) makes it quick.
      wander(b, paths, prefer = [], seed = 1, steps = -1) {
        position(b, paths, prefer); x.wander(seed | 0, steps); const out = read();
        return { solved: out[0] === 1 ? true : out[0] === 0 ? false : null, nodes: out[1], moves: out.slice(2) };
      },
      knotted(b, paths) { position(b, paths); return x.knotted() === 1; },
      // The mirrors' and springs' cells some rope could still reach, as 'q,r' keys.
      reachableFeatures(b, paths = b.ropes, budget = 10000) {
        position(b, paths); x.features(budget);
        const mirrors = b.mirrors || [], springs = b.springs || [];
        return read().map(i => { const c = i < mirrors.length ? mirrors[i].cell : springs[i - mirrors.length]; return c.q + ',' + c.r; });
      },
    };
  };
  // x: the wasm's exports.
  const wrap = x => {
    const input = s => { x.in_reset(); for (let i = 0; i < s.length; i++) x.in_push(s.charCodeAt(i)); };
    const read = () => { const n = x.out_len(), out = new Array(n); for (let i = 0; i < n; i++) out[i] = x.out_get(i); return out; };
    const board = (made, what) => {
      if (!made) throw Error('No board fits ' + what);
      return decode(read(), x.outf_get);
    };
    return {
      // A level of a set (options as MFGame.normalize takes them, plus index).
      generate(options = {}) {
        const E = engine(), spec = E.spec(options, options.index), code = E.code(options);
        input(code);
        return { ...spec, ...board(x.generate(spec.index), code + ' level ' + (spec.index + 1)) };
      },
      // A board for any specification: grid, W, H, difficulty, seed and optional mechanics.
      generateSpec(s) {
        input(s.seed);
        return { ...s, ...board(x.generate_spec(s.grid === 'hex' ? 1 : 0, s.W, s.H, s.difficulty, +!!s.mirrors, +!!s.springs, +!!s.requireSlide,
          s.minMirrors || 0, s.minSprings || 0, +!!s.colossal), JSON.stringify(s)) };
      },
      // The casual win rate of the board made last, over games seeded by seed.
      measure(seed, games) { input(seed); return x.measure(games); },
      // The challenge a difficulty aims for, and the casual win rate above which a candidate
      // is penalised (the Journey builder's scoring, as the generator's own).
      targetChallenge: d => x.target_challenge(d), winCeiling: d => x.win_ceiling(d),
      rules: rules(x),
    };
  };
  // base: the URL of the encantis/ directory. Resolves to the generator, or rejects
  // if the wasm can't load.
  async function load(base) {
    const bytes = await (await fetch(base + 'dist/core.wasm')).arrayBuffer();
    return wrap((await WebAssembly.instantiate(bytes, {})).instance.exports);
  }
  // generate(options): a Promise of the board, loading the generator on first use,
  // and again after a load that failed.
  let loading = null;
  const core = (base = 'encantis/') => loading ||= load(base).catch(e => { loading = null; throw e; });
  async function generate(options, base) { return (await core(base)).generate(options); }
  // Node: the generator, synchronously.
  let sync = null;
  const local = () => sync ||= wrap(new WebAssembly.Instance(new WebAssembly.Module(
    require('fs').readFileSync(require('path').join(__dirname, '../dist/core.wasm'))), {}).exports);
  const api = { load, wrap, decode, generate, local, core };
  if (node) module.exports = api; else root.MFEncantis = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
