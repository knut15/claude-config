// Expands design.config.cjs into the exact list of required test cases.
// The web spec, the React Native test, and check-design-report.mjs all use this list,
// so a case that is configured but never executed (or skipped) fails the check.
const path = require('node:path');

function loadConfig(root = process.cwd()) {
  return require(path.join(root, 'design.config.cjs'));
}

function fail(message) {
  throw new Error(`design.config.cjs: ${message}`);
}

function expandCases(config) {
  const seen = new Set();
  const unique = id => {
    if (typeof id !== 'string' || !/^[a-z0-9][a-z0-9-]*$/.test(id)) fail(`invalid case id ${JSON.stringify(id)} (use kebab-case)`);
    if (seen.has(id)) fail(`duplicate case id ${id}`);
    seen.add(id);
  };
  const cases = [];

  if (config.platform === 'web') {
    const { viewports = {}, themes = [], cases: defs = [] } = config.web ?? {};
    for (const def of defs) {
      unique(def.id);
      if (typeof def.url !== 'string') fail(`${def.id} needs a url`);
      if (typeof def.ready !== 'string') fail(`${def.id} needs a ready selector (never a fixed wait)`);
      const vps = def.viewports ?? Object.keys(viewports);
      const ths = def.themes ?? themes;
      if (!vps.length || !ths.length) fail(`${def.id} has no viewports or themes`);
      for (const vp of vps) {
        if (!viewports[vp]) fail(`${def.id} uses unknown viewport ${vp}`);
        for (const theme of ths) {
          if (!themes.includes(theme)) fail(`${def.id} uses unknown theme ${theme}`);
          const key = `${def.id}--${vp}--${theme}`;
          cases.push({ ...def, key, viewportName: vp, viewport: viewports[vp], theme, title: `[design:${key}]` });
        }
      }
    }
  } else if (config.platform === 'react-native') {
    for (const def of config.reactNative?.cases ?? []) {
      unique(def.id);
      if (!Array.isArray(def.states) || !def.states.length) fail(`${def.id} needs states`);
      for (const state of def.states) {
        const key = `${def.id}--${state}`;
        cases.push({ ...def, key, state, title: `[design:${key}]` });
      }
    }
  } else {
    fail(`platform must be 'web' or 'react-native', got ${JSON.stringify(config.platform)}`);
  }

  if (!cases.length) fail('no design cases configured; an empty matrix cannot pass');
  return cases;
}

module.exports = { loadConfig, expandCases };
