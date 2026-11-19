// Generated from architecture.config.cjs; change layers there, not here.
const arch = require('./architecture.config.cjs');

const escape = text => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const under = layer => `^(${arch.layers[layer].paths.map(escape).join('|')})/`;
const publicApi = layer => `^(${arch.layers[layer].paths.map(escape).join('|')})/index\\.[cm]?[jt]sx?$`;
const runtimePackages = ['npm', 'npm-optional', 'npm-peer'];
const ambient = '\\.d\\.[cm]?ts$';
const testPath = '(^|/)(tests|__tests__)/|\\.(test|spec)\\.[cm]?[jt]sx?$';
// Matches the package itself and its DefinitelyTyped package (@scope/pkg -> @types/scope__pkg).
const packagePath = names => `(^|/)node_modules/(${names
  .flatMap(name => [name, `@types/${name.replace(/^@/, '').replace('/', '__')}`])
  .map(escape).join('|')})/`;

function external(layer) {
  const { packages, node } = arch.layers[layer];
  const rules = [];
  if (packages === '*') {
    rules.push({ from: { path: under(layer) }, to: { dependencyTypes: runtimePackages } });
    // Ambient declarations (e.g. vite-env.d.ts -> vite/client) may reference dev-only type packages.
    rules.push({ from: { path: `${under(layer)}.*${ambient}` }, to: { dependencyTypes: ['npm-dev'] } });
  }
  else if (packages.length) rules.push({ from: { path: under(layer) }, to: { dependencyTypes: runtimePackages, path: packagePath(packages) } });
  if (node) rules.push({ from: { path: under(layer) }, to: { dependencyTypes: ['core'] } });
  return rules;
}

module.exports = {
  allowedSeverity: 'error',
  allowed: Object.entries(arch.layers).flatMap(([layer, { dependsOn }]) => [
    { from: { path: under(layer) }, to: { path: under(layer) } },
    ...dependsOn.map(target => ({ from: { path: under(layer) }, to: { path: publicApi(target) } })),
    ...external(layer),
  ]),
  forbidden: [
    { name: 'no-cycles', severity: 'error', from: {}, to: { circular: true } },
    { name: 'no-unresolved', severity: 'error', from: {}, to: { couldNotResolve: true } },
    {
      name: 'no-production-to-tests', severity: 'error',
      from: { pathNot: testPath },
      to: { path: testPath },
    },
    {
      // Ambient declaration files emit no runtime code, so they may reference dev-only type packages.
      name: 'no-production-to-dev-only-packages', severity: 'error',
      from: { pathNot: ambient },
      to: { dependencyTypes: ['npm-dev'], dependencyTypesNot: runtimePackages },
    },
  ],
  options: {
    doNotFollow: { path: '(^|/)node_modules/' },
    tsPreCompilationDeps: true,
    tsConfig: { fileName: arch.tsConfig },
  },
};
