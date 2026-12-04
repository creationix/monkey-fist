// The Encantis core for Node tests: the game's generator (C) and its rules of play (R),
// as the game runs them, and play(), a replay that also reports each tap's event.
const C = require('../../encantis/web/generator.js').local(), R = C.rules;
// Taps moves in order from paths, counting player taps as the core's replay does: once every
// rope left can exit, the rest are automatic.
function play(b, moves, paths = b.ropes) {
  let taps = 0, automatic = false; const events = [];
  for (const i of moves) {
    const move = paths[i] && R.tap(b, paths, i); if (!move) return { solved: false, paths, taps, events };
    if (!automatic) taps++;
    paths = move.paths; events.push(move.event); automatic ||= R.allFree(b, paths);
  }
  return { solved: paths.every(p => !p), paths, taps, events };
}
// Whether cell p is on board b (Hex rows are offset: q starts lower each other row).
const inside = (b, p) => p.r >= 0 && p.r < b.H && (b.grid === 'hex' ? p.q + Math.floor(p.r / 2) : p.q) >= 0 && (b.grid === 'hex' ? p.q + Math.floor(p.r / 2) : p.q) < b.W;
module.exports = { C, R, play, inside };
