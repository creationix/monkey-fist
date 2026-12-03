/* global MFEncantis */
'use strict';
importScripts('random.js', 'hex/engine.js', 'grid-journey.js', 'game-engine.js', 'encantis/web/generator.js');
// Boards, routes and the features in reach all come from the Encantis core.
onmessage = async ({ data }) => {
  try {
    const R = (await MFEncantis.core()).rules;
    postMessage(data.type === 'features' ? { features: R.reachableFeatures(data.level, data.paths, data.budget) } : data.type === 'guide' ? { solution: R.guide(data.level, data.paths, data.prefer) } : { level: await MFEncantis.generate(data) });
  }
  catch (error) { postMessage({ error: error.message }); }
};
