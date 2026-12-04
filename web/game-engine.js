// One set format for square and Hex: set codes, each level's specification, layout keys,
// unlocks, and the geometry the game draws with. Board coordinates are q/r: square boards
// read q as x and r as y; Hex boards use axial coordinates. The rules of play and the
// generator are the Encantis core's (encantis/web/generator.js).
(function (root) {
  'use strict';
  const node = typeof module !== 'undefined' && module.exports;
  const { hashString } = node ? require('./random.js') : root.MFRandom;
  const K = node ? require('./grid-journey.js') : root.MFGridJourney;
  // Bump when generated boards change, so saved scores no longer apply.
  const GRID_VERSION = 9;
  const DEFAULT = { kind: 'journey', seed: 'MONKEYFIST', grid: 'mixed', count: 120, min: 1, max: 100, width: 10, height: 14, mirrors: true, springs: true };
  const GRIDS = { square: 'S', hex: 'H', mixed: 'M' }, GRID_NAMES = { S: 'square', H: 'hex', M: 'mixed' };
  const cleanSeed = s => String(s || '').toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 12) || 'MONKEYFIST';
  const clamp = (v, lo, hi, fallback) => Number.isFinite(Number(v)) ? Math.max(lo, Math.min(hi, Math.round(Number(v)))) : fallback;
  // Mechanics need room to turn and bounce; colossal maps allow larger grids.
  const sizeLimits = o => [o.mirrors || o.springs ? 8 : 4, o.colossal ? 48 : 24];
  function normalize(opts = {}) {
    if (opts.kind === 'journey') return { ...DEFAULT };
    const min = clamp(opts.min, 1, 100, 1), max = clamp(opts.max, min, 100, 100), [lo, hi] = sizeLimits(opts);
    return { kind: 'custom', seed: cleanSeed(opts.seed), grid: GRIDS[opts.grid] ? opts.grid : 'mixed', count: clamp(opts.count, 1, 200, 120), min, max,
      width: clamp(opts.width, lo, hi, 10), height: clamp(opts.height, lo, hi, 14), mirrors: !!opts.mirrors, springs: !!opts.springs, ...(opts.colossal ? { colossal: true } : {}) };
  }
  function code(input) {
    const o = normalize(input);
    return o.kind === 'journey' ? 'J3-' + DEFAULT.seed : ['U3', GRIDS[o.grid], o.min, o.max, o.width, o.height, o.count,
      (o.mirrors ? 'M' : '') + (o.springs ? 'S' : '') + (o.colossal ? 'C' : '') || 'N', o.seed].join('-');
  }
  function parseCode(text) {
    text = String(text || '').trim().toUpperCase();
    if (text === code(DEFAULT)) return { ...DEFAULT };
    const m = /^U3-([SHM])-(\d{1,3})-(\d{1,3})-(\d{1,2})-(\d{1,2})-(\d{1,3})-(N|M|S|MS|C|MC|SC|MSC)-([A-Z0-9]{1,12})$/.exec(text);
    if (!m) return null;
    const o = { grid: GRID_NAMES[m[1]], min: +m[2], max: +m[3], width: +m[4], height: +m[5], count: +m[6], mirrors: m[7].includes('M'), springs: m[7].includes('S'), colossal: m[7].includes('C'), seed: m[8] };
    const [lo, hi] = sizeLimits(o);
    if (o.min < 1 || o.max > 100 || o.min > o.max || o.width < lo || o.width > hi || o.height < lo || o.height > hi || o.count < 1 || o.count > 200) return null;
    return normalize(o);
  }
  function spec(input, index) {
    const o = normalize(input), i = clamp(index, 0, o.count - 1, 0);
    if (o.kind === 'journey') return { ...K[i], index: i };
    return { grid: o.grid === 'mixed' ? i % 2 ? 'hex' : 'square' : o.grid, difficulty: o.min + (o.max - o.min) * i / Math.max(1, o.count - 1), ...(o.colossal ? { colossal: true } : {}),
      W: o.width, H: o.height, seed: hashString('grid/3/' + code(o) + '/' + i).toString(36).toUpperCase(), index: i, mirrors: o.mirrors, springs: o.springs };
  }
  // The six Hex directions, in the order mirror axes count them.
  const DIRS = [[1, 0], [0, 1], [-1, 1], [-1, 0], [0, -1], [1, -1]];
  const add = (p, d, n = 1) => ({ q: p.q + d[0] * n, r: p.r + d[1] * n });
  // The way a rope's head points: from the cell before it, turned by a mirror under the head
  // (on Hex, direction d becomes 2 * axis - d).
  function direction(b, path) {
    const h = path.at(-1), p = path.at(-2), d = [h.q - p.q, h.r - p.r], m = (b.mirrors || []).find(m => m.cell.q === h.q && m.cell.r === h.r);
    if (!m) return d;
    if (b.grid === 'hex') return DIRS[(2 * m.axis - DIRS.findIndex(e => e + '' === d + '') + 6) % 6];
    return m.slope === '/' ? [0 - d[1], 0 - d[0]] : d.reverse();
  }
  function layoutKey(board) {
    const data = JSON.stringify([board.grid, board.W, board.H,
      board.ropes.map(path => path.map(p => [p.q, p.r])),
      (board.mirrors || []).map(m => [m.cell.q, m.cell.r, m.axis ?? m.slope]),
      (board.springs || []).map(p => [p.q, p.r])]);
    return hashString(data).toString(36) + '-' + hashString('layout:' + data).toString(36);
  }
  const project = (p, b) => b.grid === 'hex' ? { x: p.q + p.r / 2, y: p.r * Math.sqrt(3) / 2 } : { x: p.q, y: p.r };
  // Every cell of the board, row by row (Hex rows are offset, so q starts lower each other row).
  const cells = b => Array.from({ length: b.W * b.H }, (_, i) => {
    const r = Math.floor(i / b.W); return { q: i % b.W - (b.grid === 'hex' ? Math.floor(r / 2) : 0), r };
  });
  const available = (o, chapters = 1) => normalize(o).kind === 'journey' ? Math.min(120, Math.max(1, chapters) * 10) : normalize(o).count;
  const unlock = (chapters, index) => index % 10 === 9 ? Math.min(12, Math.max(chapters, Math.floor(index / 10) + 2)) : chapters;
  const api = { GRID_VERSION, DEFAULT, normalize, code, parseCode, spec, layoutKey, direction, project, cells, available, unlock, add, DIRS, cleanSeed };
  if (node) module.exports = api; else root.MFGame = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
