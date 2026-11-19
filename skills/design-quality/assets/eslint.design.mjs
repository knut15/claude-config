// Token and component rules generated from design.config.cjs. Merge into the project's flat config array.
// Covers style objects in JS/TS: React Native StyleSheet.create, style={{...}}, and CSS-in-JS objects,
// plus Tailwind-style arbitrary values in className strings. Tagged-template CSS (styled`...`) is NOT covered;
// check it with a parser that understands that syntax.
//
// The rules live in a local plugin ("design/*") instead of ESLint's shared no-restricted-syntax and
// no-restricted-imports. In flat config a later entry that sets the same rule replaces the earlier options for
// overlapping files, so merging this file with the architecture template or a project's own config silently
// dropped checks. Plugin rule names cannot collide.
import tsParser from '@typescript-eslint/parser';
import design from './design.config.cjs';

const extensions = '{js,jsx,mjs,cjs,ts,tsx,mts,cts}';
const escape = text => text.replace(/[.*+?^${}()|[\]\\/]/g, '\\$&');
const props = design.tokens.protectedProperties.map(p => escape(p).replace(/\\\*/g, '[A-Za-z]*')).join('|');
const key = `[key.name=/^(${props})$/]`;
const allowed = design.tokens.allowedLiterals
  .map(v => `:not([value.value=${typeof v === 'number' ? v : JSON.stringify(v)}])`).join('');
const message = 'Use a design token for this property (see design.config.cjs tokens).';

const literalStyles = [
  { selector: `Property${key}[value.type="Literal"]${allowed}`, message },
  { selector: `Property${key} > UnaryExpression[argument.type="Literal"]`, message },
  { selector: `Property${key} > TemplateLiteral[expressions.length=0]`, message },
];
if (design.tokens.forbidArbitraryUtilities) {
  literalStyles.push({
    selector: 'JSXAttribute[name.name=/^(className|class)$/] Literal[value=/(^|\\s)[^\\s]*-\\[[^\\]]+\\]/]',
    message: 'Arbitrary utility values bypass the token scale; use a configured utility.',
  });
}

const selectorRule = {
  meta: { type: 'problem', docs: { description: 'Protected style properties must use design tokens.' }, schema: [{ type: 'array' }] },
  create(context) {
    const handlers = {};
    for (const { selector, message: text } of context.options[0] ?? []) {
      const previous = handlers[selector];
      handlers[selector] = node => { previous?.(node); context.report({ node, message: text }); };
    }
    return handlers;
  },
};

// Same option shape as ESLint's no-restricted-imports `paths`: { name, importNames?, message }.
const restrictedImports = {
  meta: { type: 'problem', docs: { description: 'Screens use the shared component library instead of raw primitives.' }, schema: [{ type: 'array' }] },
  create(context) {
    const rules = context.options[0] ?? [];
    const check = (node, source, names) => {
      for (const rule of rules.filter(r => r.name === source)) {
        const hits = rule.importNames ? names.filter(n => rule.importNames.includes(n)) : [source];
        for (const hit of hits) context.report({ node, message: `'${hit}' import from '${source}' is restricted. ${rule.message ?? ''}`.trim() });
      }
    };
    return {
      ImportDeclaration(node) {
        check(node, node.source.value, node.specifiers.map(s => (s.type === 'ImportSpecifier' ? s.imported.name ?? s.imported.value : s.type === 'ImportDefaultSpecifier' ? 'default' : '*')));
      },
      ExportNamedDeclaration(node) {
        if (node.source) check(node, node.source.value, node.specifiers.map(s => s.local.name ?? s.local.value));
      },
      ExportAllDeclaration(node) { check(node, node.source.value, ['*']); },
    };
  },
};

const plugin = { meta: { name: 'design' }, rules: { 'token-literals': selectorRule, 'restricted-imports': restrictedImports } };
const sources = [`src/**/*.${extensions}`];

export default [
  // Parse every source file (token files included) as TS/JSX. Without this, a tool that lints with this file alone
  // reads the excluded token files with the default parser and fails on `as const`.
  { files: sources, languageOptions: { parser: tsParser, parserOptions: { ecmaFeatures: { jsx: true } } }, plugins: { design: plugin } },
  { files: sources, ignores: design.tokens.sources, rules: { 'design/token-literals': ['error', literalStyles] } },
  ...(design.components.restrictedImports.length ? [{
    files: sources,
    ignores: design.components.library,
    rules: { 'design/restricted-imports': ['error', design.components.restrictedImports] },
  }] : []),
];
