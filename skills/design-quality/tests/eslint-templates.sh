#!/bin/bash
# Regression tests for the ESLint templates of design-quality and clean-architecture used TOGETHER.
# Both used to set ESLint's shared no-restricted-* rules, so merging them (or a project's own config) silently
# dropped checks. Needs eslint 9 and @typescript-eslint/parser: set ESLINT_NODE_MODULES to a node_modules that has
# them (default: ~/workspace/mongrong/node_modules). Exit 0 only when every case passes; exit 2 when it cannot run.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
DQ="$HERE/../assets"; CA="$HERE/../../clean-architecture/assets"
NM="${ESLINT_NODE_MODULES:-$HOME/workspace/mongrong/node_modules}"
[ -f "$NM/eslint/bin/eslint.js" ] && [ -d "$NM/@typescript-eslint/parser" ] || { echo "CANNOT RUN: eslint/@typescript-eslint/parser not found in $NM"; exit 2; }
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
cd "$WORK" || exit 2
ln -s "$NM" node_modules
cp "$DQ/eslint.design.mjs" "$CA/eslint.architecture.mjs" .
cat > architecture.config.cjs <<'JS'
module.exports = { sourceRoots: ['src'], tsConfig: 'tsconfig.json', coreLayers: ['domain'],
  layers: { domain: { paths: ['src/domain'], dependsOn: [], packages: [], node: false },
            presentation: { paths: ['src/presentation'], dependsOn: ['domain'], packages: '*', node: false } } };
JS
cat > design.config.cjs <<'JS'
module.exports = { platform: 'react-native',
  tokens: { sources: ['src/presentation/theme/**'], protectedProperties: ['color', 'padding*'], allowedLiterals: [0], forbidArbitraryUtilities: false },
  components: { library: ['src/presentation/components/**'],
    restrictedImports: [{ name: 'react-native', importNames: ['TouchableOpacity'], message: 'Use components/Button.' }] },
  reactNative: { cases: [{ id: 'x', states: ['a'] }] } };
JS
# A project config that ALSO uses the shared rules (like a real Expo app) plus both templates.
cat > eslint.config.mjs <<'JS'
import architecture from './eslint.architecture.mjs';
import design from './eslint.design.mjs';
export default [
  // Like eslint-config-expo, the project declares host globals; core-globals must still catch them.
  { files: ['src/**/*.{ts,tsx}'], languageOptions: { globals: { fetch: 'readonly', console: 'readonly' } }, rules: {
      'no-restricted-syntax': ['error', { selector: 'JSXAttribute[name.name="inputAccessoryViewID"]', message: 'project rule: no inputAccessoryViewID' }],
      'no-restricted-imports': ['error', { paths: [{ name: 'lodash', message: 'project rule: no lodash' }] }] } },
  ...architecture,
  ...design,
];
JS
mkdir -p src/domain src/presentation/theme src/presentation/components
w() { printf '%s\n' "$2" > "src/$1"; }
lint() { node node_modules/eslint/bin/eslint.js "$@" 2>&1; }
ok=0; bad=0
t() { local name=$1 expcode=$2 pat=$3; shift 3; local out code; out=$("$@"); code=$?
  if [ "$code" = "$expcode" ] && printf '%s' "$out" | grep -Eq -- "$pat"; then ok=$((ok+1)); echo "OK    $name"
  else bad=$((bad+1)); echo "WRONG $name (exit=$code)"; printf '%s\n' "$out" | tail -6 | sed 's/^/      /'; fi; }
clean() { local name=$1; shift; local out code; out=$("$@"); code=$?
  if [ "$code" = 0 ] && [ -z "$out" ]; then ok=$((ok+1)); echo "OK    $name"
  else bad=$((bad+1)); echo "WRONG $name (exit=$code)"; printf '%s\n' "$out" | tail -6 | sed 's/^/      /'; fi; }

w domain/a.ts 'export const year = (): number => new Date().getFullYear();'
t "core: new Date() still blocked next to project rules" 1 'core-syntax'          lint src/domain/a.ts
w domain/b.ts 'export const t = (): number => Date.now() + Math.random();'
t "core: Date.now and Math.random blocked"               1 'Inject a clock.*|Inject an ID' lint src/domain/b.ts
w domain/c.ts 'export const f = (): Promise<unknown> => fetch("x");'
t "core: host global fetch blocked (declared by config)"  1 "'fetch' is a host global" lint src/domain/c.ts
w domain/e.ts 'export const log = (m: string): void => console.log(m);'
t "core: console blocked (declared by config)"           1 "'console' is a host global" lint src/domain/e.ts
w domain/d.ts 'const fetch = (x: string): string => x; export const g = (): string => fetch("ok") + new Date(0).toISOString();'
clean "core: local binding and explicit Date allowed" lint src/domain/d.ts
w presentation/Title.tsx 'import { Text } from "react-native"; export const T = () => <Text style={{ color: "#f00", paddingTop: 13 }}>x</Text>;'
t "design: literal color/padding blocked"                1 'token-literals'         lint src/presentation/Title.tsx
w presentation/theme/tokens.ts 'export const color = { ink: "#fff" } as const;'
clean "design: token file allowed" lint src/presentation/theme/tokens.ts
clean "design file alone parses token file (hook path)" lint --config eslint.design.mjs --no-warn-ignored src/presentation/theme/tokens.ts
w presentation/Btn.tsx 'import { TouchableOpacity } from "react-native"; export const B = TouchableOpacity;'
t "design: restricted primitive import blocked"          1 "'TouchableOpacity' import from 'react-native' is restricted" lint src/presentation/Btn.tsx
w presentation/components/Button.tsx 'import { TouchableOpacity } from "react-native"; export const B = TouchableOpacity;'
clean "design: component library may use primitive" lint src/presentation/components/Button.tsx
w presentation/Kb.tsx 'import { TextInput } from "react-native"; export const K = () => <TextInput inputAccessoryViewID="a" />;'
t "project no-restricted-syntax still works"             1 'project rule: no inputAccessoryViewID' lint src/presentation/Kb.tsx
w presentation/L.ts 'import _ from "lodash"; export const L = _;'
t "project no-restricted-imports still works"            1 'project rule: no lodash' lint src/presentation/L.ts
w presentation/Dyn.ts 'export const load = (m: string) => import(m);'
t "static imports enforced outside core"                 1 'static-imports'         lint src/presentation/Dyn.ts
echo "== OK=$ok WRONG=$bad"
[ "$bad" = 0 ]
