/* global MFGame, MFMoonBit */
'use strict';
importScripts('random.js', 'levels.js', 'mechanics.js', 'hex/engine.js', 'hex/mechanics.js', 'dependency-metrics.js', 'grid-generator.js', 'grid-journey.js', 'game-engine.js', 'moonbit/web/generator.js');
// Boards come from the MoonBit generator (same boards, several times faster),
// loaded only by workers that weave, or grid-generator.js if it cannot run.
onmessage = async ({ data }) => {
  try { postMessage(data.type === 'features' ? { features: MFGame.reachableFeatures(data.level, data.paths, data.budget) } : data.type === 'guide' ? { solution: MFGame.guide(data.level, data.paths, data.budget, data.prefer) } : { level: await MFMoonBit.generate(data, MFGame.generate) }); }
  catch (error) { postMessage({ error: error.message }); }
};
