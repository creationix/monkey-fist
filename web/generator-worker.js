/* global MFGame, MFEncantis */
'use strict';
importScripts('random.js', 'levels.js', 'mechanics.js', 'hex/engine.js', 'hex/mechanics.js', 'dependency-metrics.js', 'grid-generator.js', 'grid-journey.js', 'game-engine.js', 'encantis/web/generator.js');
// Boards come from the Encantis generator (many times faster), loaded only by
// workers that weave, or grid-generator.js if it cannot run.
onmessage = async ({ data }) => {
  try { postMessage(data.type === 'features' ? { features: MFGame.reachableFeatures(data.level, data.paths, data.budget) } : data.type === 'guide' ? { solution: MFGame.guide(data.level, data.paths, data.budget, data.prefer) } : { level: await MFEncantis.generate(data, MFGame.generate) }); }
  catch (error) { postMessage({ error: error.message }); }
};
