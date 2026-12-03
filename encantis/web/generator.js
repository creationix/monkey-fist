/* global MFGame */
'use strict';
// The game's board generator: the Encantis core, dist/core.wasm (plain WebAssembly,
// no imports), behind MFGame.generate's interface. Where WebAssembly can't run, the
// game falls back to grid-generator.js, which makes the same square levels but other
// Hex ones. Node (tests, the Journey builder) loads the wasm synchronously.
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
    };
  };
  // base: the URL of the encantis/ directory. Resolves to the generator, or rejects
  // if the wasm can't load.
  async function load(base) {
    const bytes = await (await fetch(base + 'dist/core.wasm')).arrayBuffer();
    return wrap((await WebAssembly.instantiate(bytes, {})).instance.exports);
  }
  // generate(options, fallback): a Promise of the board, loading the generator on
  // first use; fallback (MFGame.generate) makes it if the wasm can't load or run.
  // A failed load is tried again next time, so a moment offline doesn't leave the
  // session on the fallback's Hex boards.
  let loading = null;
  async function generate(options, fallback, base = 'encantis/') {
    const generator = await (loading ||= load(base).catch(() => (loading = null)));
    try { if (generator) return generator.generate(options); } catch { /* Use the fallback. */ }
    return fallback(options);
  }
  // Node: the generator, synchronously.
  let sync = null;
  const local = () => sync ||= wrap(new WebAssembly.Instance(new WebAssembly.Module(
    require('fs').readFileSync(require('path').join(__dirname, '../dist/core.wasm'))), {}).exports);
  const api = { load, wrap, decode, generate, local };
  if (node) module.exports = api; else root.MFEncantis = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
