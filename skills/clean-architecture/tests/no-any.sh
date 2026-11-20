#!/bin/bash
# Regression tests for clean-architecture/assets/eslint.no-any.mjs (TypeScript any blocked as a lint error).
# Needs eslint 9 and @typescript-eslint/parser: set ESLINT_NODE_MODULES to a node_modules that has them
# (default: ~/workspace/mongrong/node_modules). Exit 0 only when every case passes; exit 2 when it cannot run.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; CA="$HERE/../assets"
NM="${ESLINT_NODE_MODULES:-$HOME/workspace/mongrong/node_modules}"
[ -f "$NM/eslint/bin/eslint.js" ] && [ -d "$NM/@typescript-eslint/parser" ] || { echo "CANNOT RUN: eslint/@typescript-eslint/parser not found in $NM"; exit 2; }
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
cd "$WORK" || exit 2
ln -s "$NM" node_modules
cp "$CA/eslint.no-any.mjs" .
# The project ALSO tries to switch the shared rule off; the local plugin must still report.
cat > eslint.config.mjs <<'JS'
import noAny from './eslint.no-any.mjs';
export default [
  ...noAny,
  { files: ['**/*.{ts,tsx}'], rules: { '@typescript-eslint/no-explicit-any': 'off' } },
];
JS
mkdir -p src
w() { printf '%s\n' "$2" > "src/$1"; }
lint() { node node_modules/eslint/bin/eslint.js "$@" 2>&1; }
ok=0; bad=0
t() { local name=$1 expcode=$2 pat=$3; shift 3; local out code; out=$("$@"); code=$?
  if [ "$code" = "$expcode" ] && printf '%s' "$out" | grep -Eq -- "$pat"; then ok=$((ok+1)); echo "OK    $name"
  else bad=$((bad+1)); echo "WRONG $name (exit=$code)"; printf '%s\n' "$out" | tail -6 | sed 's/^/      /'; fi; }
clean() { local name=$1; shift; local out code; out=$("$@"); code=$?
  if [ "$code" = 0 ] && [ -z "$out" ]; then ok=$((ok+1)); echo "OK    $name"
  else bad=$((bad+1)); echo "WRONG $name (exit=$code)"; printf '%s\n' "$out" | tail -6 | sed 's/^/      /'; fi; }

w a.ts 'export const f = (x: any): number => x;'
t "annotation any is an error"          1 'no-any/no-explicit-any' lint src/a.ts
w b.ts 'export const g = (x: unknown): number => (x as any).n;'
t "as any is an error"                  1 'no-any/no-explicit-any' lint src/b.ts
w c.ts 'export const xs: Array<any> = []; export const ys: any[] = [];'
t "generic and array any are errors"    1 '2 problems' lint src/c.ts
w d.tsx 'export const C = ({ p }: { p: any }) => <div>{String(p)}</div>;'
t "tsx props any is an error"           1 'no-any/no-explicit-any' lint src/d.tsx
w e.ts '// @ts-ignore
export const h: number = "x";'
t "@ts-ignore is an error"              1 'no-any/no-ts-suppress' lint src/e.ts
w f.ts '// @ts-nocheck
export const i = 1;'
t "@ts-nocheck is an error"             1 'no-any/no-ts-suppress' lint src/f.ts
w g.ts 'export const parse = (x: unknown): number => (typeof x === "number" ? x : 0); export const company = "anyware";'
clean "unknown and the word any in names are fine" lint src/g.ts
w types.d.ts 'declare module "legacy" { const v: any; export default v; }'
t "any in project .d.ts is an error too" 1 'no-any/no-explicit-any' lint src/types.d.ts

echo "== OK=$ok WRONG=$bad"; [ "$bad" -eq 0 ]
