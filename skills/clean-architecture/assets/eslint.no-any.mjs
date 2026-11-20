import tsParser from '@typescript-eslint/parser';

// Blocks TypeScript `any` as a lint ERROR. Spread into the project's flat config: `...noAny`.
// Rules live in a local plugin ("no-any/*") so a project or shared config that turns
// @typescript-eslint/no-explicit-any off cannot silently drop this check (plugin rule names cannot collide).
// Pair it with `"strict": true` (or at least `"noImplicitAny": true`) in the app tsconfig: implicit any is a tsc error.

const files = ['**/*.{ts,tsx,mts,cts}'];
const suppress = /@ts-(ignore|nocheck)\b/;

const plugin = {
  meta: { name: 'no-any' },
  rules: {
    'no-explicit-any': {
      meta: { type: 'problem', docs: { description: 'Disallow the any type (annotations, assertions, generics, arrays).' }, schema: [] },
      create(context) {
        return {
          TSAnyKeyword(node) {
            context.report({ node, message: 'Do not use `any`. Use a precise type, a generic, or `unknown` with a type guard at the boundary.' });
          },
        };
      },
    },
    'no-ts-suppress': {
      meta: { type: 'problem', docs: { description: 'Disallow @ts-ignore / @ts-nocheck, which hide type errors (including implicit any).' }, schema: [] },
      create(context) {
        return {
          Program() {
            for (const comment of context.sourceCode.getAllComments()) {
              const found = suppress.exec(comment.value);
              if (found) context.report({ loc: comment.loc, message: `Do not use @ts-${found[1]}. Fix the type error; use @ts-expect-error with a reason only in tests.` });
            }
          },
        };
      },
    },
  },
};

export default [
  {
    files,
    languageOptions: { parser: tsParser, parserOptions: { ecmaFeatures: { jsx: true } } },
    plugins: { 'no-any': plugin },
    rules: { 'no-any/no-explicit-any': 'error', 'no-any/no-ts-suppress': 'error' },
  },
];
