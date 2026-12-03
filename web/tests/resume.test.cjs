// Progress saved before an update comes back only onto the very same board (issue #13):
// app.js's own resume(), run with a stubbed session store.
const test = require('node:test'), assert = require('node:assert/strict');
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const H = globalThis.MFGame = require('../game-engine.js');
const C = require('../../encantis/web/generator.js').local();

const source = fs.readFileSync(path.join(__dirname, '../app.js'), 'utf8');
const part = source.slice(source.indexOf('/** The whole board, as the rules see it'), source.indexOf('// Offline support: revision'));
const index = 11, level = C.generate({ ...H.DEFAULT, index });

// Saves the level's progress the way the update button does (with board as its key), then resumes onto other.
function resumeOnto(other, board) {
  let saved = null;
  const context = { H, opts: H.DEFAULT, G: { index }, notices: [],
    sessionStorage: { getItem: () => saved, removeItem: () => { saved = null; } } };
  context.notice = text => context.notices.push(text);
  vm.createContext(context);
  vm.runInContext(part, context);
  saved = JSON.stringify({ code: H.code(H.DEFAULT), index, board: board ?? context.boardKey(level),
    state: { paths: level.ropes, plan: level.plan, taps: 1, assisted: [] } });
  return { resumed: context.resume(other), taps: context.G.taps, notices: context.notices };
}

test('an unchanged board resumes', () => {
  const r = resumeOnto(structuredClone(level));
  assert.equal(r.resumed, true); assert.equal(r.taps, 1);
  assert.deepEqual(r.notices, ['Updated. Your progress is kept.']);
});

test('a board that changed only in its mirrors, springs, grid or size starts over', () => {
  const changes = {
    'a mirror turned': b => { const m = b.mirrors[0]; m.slope = m.slope === '/' ? '\\' : '/'; },
    'a mirror moved': b => { b.mirrors[0].cell = { q: b.mirrors[0].cell.q + 1, r: b.mirrors[0].cell.r }; },
    'a spring added': b => { b.springs = [...(b.springs || []), { q: 0, r: 0 }]; },
    'wider': b => { b.W++; },
    'hex': b => { b.grid = 'hex'; },
  };
  assert.ok(level.mirrors.length, 'level 12 should have a mirror');
  for (const [name, change] of Object.entries(changes)) {
    const other = structuredClone(level); change(other);
    assert.deepEqual(other.ropes, level.ropes, name + ': the same ropes');
    const r = resumeOnto(other);
    assert.equal(r.resumed, false, name); assert.equal(r.taps, undefined, name);
    assert.deepEqual(r.notices, ['Updated. This level changed, so it starts over.'], name);
  }
});

test('a save from before the full key (the ropes alone) does not resume', () => {
  const r = resumeOnto(structuredClone(level), JSON.stringify(level.ropes));
  assert.equal(r.resumed, false);
});
