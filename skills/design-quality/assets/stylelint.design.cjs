// CSS/SCSS token rule generated from design.config.cjs. Requires stylelint and
// stylelint-declaration-strict-value as devDependencies. Merge into the project's stylelint config.
const design = require('./design.config.cjs');

// camelCase style names -> CSS property patterns (marginTop -> margin-top, margin* -> /^margin/).
const kebab = name => name.replace(/[A-Z]/g, c => `-${c.toLowerCase()}`);
const properties = design.tokens.protectedProperties
  .filter(p => !['shadowColor'].includes(p)) // React Native only
  .map(p => (p.endsWith('*') ? `/^${kebab(p.slice(0, -1))}/` : kebab(p)));

module.exports = {
  plugins: ['stylelint-declaration-strict-value'],
  ignoreFiles: design.tokens.sources,
  rules: {
    'scale-unlimited/declaration-strict-value': [properties, {
      // Values that reference a token (var(--x), calc(var(--x) * 2)) pass; rgb(), calc(13px), raw units do not.
      ignoreValues: [...design.tokens.allowedLiterals.map(String), '/var\\(--/'],
      ignoreFunctions: false,
      message: 'Use a design token (var(--...)) for "${property}" instead of "${value}".',
    }],
  },
};
