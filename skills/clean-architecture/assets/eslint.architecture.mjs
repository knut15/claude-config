import tsParser from '@typescript-eslint/parser';
import arch from './architecture.config.cjs';

// The rules live in a local plugin ("architecture/*") instead of ESLint's shared no-restricted-syntax /
// no-restricted-globals / no-restricted-properties. In flat config a later entry that sets the same rule replaces
// the earlier options for overlapping files, so a design or project config using those core rules silently
// dropped these checks. Plugin rule names cannot collide, so this array can be spread into any flat config.

const extensions = '{js,jsx,mjs,cjs,ts,tsx,mts,cts}';
const sources = arch.sourceRoots.map(root => `${root}/**/*.${extensions}`);
const core = arch.coreLayers.flatMap(layer => arch.layers[layer].paths.map(path => `${path}/**/*.${extensions}`));

const staticImports = [
  { selector: 'ImportExpression[source.type!="Literal"]', message: 'Use a statically analyzable literal import so architecture boundaries can be verified.' },
  { selector: 'CallExpression[callee.name="require"][arguments.0.type!="Literal"]', message: 'Use a literal require so architecture boundaries can be verified.' },
];
const coreSyntax = [
  ...staticImports,
  { selector: 'NewExpression[callee.name="Date"][arguments.length=0]', message: 'Inject a clock; explicit Date values are allowed.' },
  { selector: 'CallExpression[callee.name="Date"]', message: 'Inject a clock through an inward-owned port.' },
  { selector: 'MemberExpression[object.name="Date"][property.name="now"]', message: 'Inject a clock through an inward-owned port.' },
  { selector: 'MemberExpression[object.name="Math"][property.name="random"]', message: 'Inject an ID/random source through an inward-owned port.' },
];
const hostGlobals = ['fetch', 'window', 'document', 'navigator', 'location', 'history',
  'localStorage', 'sessionStorage', 'indexedDB', 'caches', 'process', 'console', 'globalThis', 'self', 'global',
  'crypto', 'performance', 'Buffer', 'setTimeout', 'setInterval', 'setImmediate', 'queueMicrotask',
  'requestAnimationFrame', 'WebSocket', 'XMLHttpRequest', 'EventSource', 'Worker'];

const selectorRule = description => ({
  meta: { type: 'problem', docs: { description }, schema: [{ type: 'array' }] },
  create(context) {
    const handlers = {};
    for (const { selector, message } of context.options[0] ?? []) {
      const previous = handlers[selector];
      handlers[selector] = node => { previous?.(node); context.report({ node, message }); };
    }
    return handlers;
  },
});

const plugin = {
  meta: { name: 'architecture' },
  rules: {
    'static-imports': selectorRule('Module loading must be statically analyzable.'),
    'core-syntax': selectorRule('Domain/application code must not create time, randomness or dynamic imports.'),
    'core-globals': {
      meta: { type: 'problem', docs: { description: 'Domain/application code must not reach host globals.' }, schema: [{ type: 'array' }] },
      create(context) {
        const names = new Set(context.options[0] ?? []);
        return {
          'Program:exit'(node) {
            // Unresolved references, plus references to globals declared by config (e.g. eslint-config-expo
            // declares fetch/console): those resolve to a global-scope variable with no definition in the code.
            const scope = context.sourceCode.getScope(node);
            const refs = new Set(scope.through);
            for (const variable of scope.variables) {
              if (names.has(variable.name) && variable.defs.length === 0) variable.references.forEach(ref => refs.add(ref));
            }
            for (const ref of refs) {
              if (names.has(ref.identifier.name)) {
                context.report({ node: ref.identifier, message: `'${ref.identifier.name}' is a host global; inject it through an inward-owned port.` });
              }
            }
          },
        };
      },
    },
  },
};

export default [
  {
    files: sources,
    languageOptions: { parser: tsParser, parserOptions: { ecmaFeatures: { jsx: true } } },
    plugins: { architecture: plugin },
    rules: { 'architecture/static-imports': ['error', staticImports] },
  },
  {
    files: core,
    plugins: { architecture: plugin },
    rules: {
      'architecture/core-syntax': ['error', coreSyntax],
      'architecture/core-globals': ['error', hostGlobals],
    },
  },
];
