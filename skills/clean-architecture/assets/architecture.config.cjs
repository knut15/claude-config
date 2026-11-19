// Single source of truth for layer paths and allowed dependencies. Copy to the project root.
// .dependency-cruiser.cjs and the ESLint config read it; scripts/check-architecture.mjs validates it
// and verifies that tsconfig.core.json matches coreLayers and tsConfig.
//
// paths:     directories (relative to the project root) owned by the layer; its public API is <path>/index.*
// dependsOn: inner layers this layer may import through their public API
// packages:  [] (none), '*' (any declared runtime dependency), or exact package names
// node:      whether Node built-in modules (node:fs, path, ...) are allowed
const all = ['domain', 'application', 'adapters', 'infrastructure', 'presentation'];

module.exports = {
  sourceRoots: ['src'],
  tsConfig: 'tsconfig.json',
  coreLayers: ['domain', 'application'],
  layers: {
    domain: { paths: ['src/domain'], dependsOn: [], packages: [], node: false },
    application: { paths: ['src/application'], dependsOn: ['domain'], packages: [], node: false },
    adapters: { paths: ['src/adapters'], dependsOn: ['domain', 'application'], packages: [], node: false },
    infrastructure: { paths: ['src/infrastructure'], dependsOn: ['domain', 'application', 'adapters'], packages: '*', node: true },
    presentation: { paths: ['src/presentation'], dependsOn: ['domain', 'application', 'adapters'], packages: '*', node: false },
    bootstrap: { paths: ['src/bootstrap'], dependsOn: all, packages: '*', node: true },
  },
};
