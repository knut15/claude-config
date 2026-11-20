#!/bin/bash
# Offline checks for the eval graders (no Claude run, no cost): every grader parses, and the regex/tool_used
# patterns accept good behaviour and reject the bad cases found in the Codex cross-check (2026-11-20).
# Needs js-yaml: set YAML_NODE_MODULES (default ~/workspace/mongrong/node_modules). Exit 0 only when all pass.
# Real traces under /private/tmp/e-*/out/trace.jsonl are used when they still exist (kept runs); otherwise skipped.
set -u
CASES="$(cd "$(dirname "$0")/../cases" && pwd)"
NM="${YAML_NODE_MODULES:-$HOME/workspace/mongrong/node_modules}"
[ -d "$NM/js-yaml" ] || { echo "CANNOT RUN: js-yaml not found in $NM"; exit 2; }
cd "$CASES" && NODE_PATH="$NM" node - <<'JS'
const yaml = require('js-yaml'), fs = require('fs');
const G = (p) => { const s = fs.readFileSync(p, 'utf8'); const m = s.match(/^---\n([\s\S]*?)\n---/); return yaml.load(m[1]); };
const re = (p) => { const g = G(p); return new RegExp(g.pattern || g.input_match, g.flags || ''); };
const T = (p) => fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : null;
let ok = 0, bad = 0, skipped = 0;
const t = (name, cond) => { cond ? ok++ : bad++; console.log((cond ? 'OK    ' : 'WRONG ') + name); };
const real = (name, path, fn) => { const tr = T(path); if (tr === null) { skipped++; console.log('SKIP  ' + name + ' (trace gone)'); } else t(name, fn(tr)); };

for (const d of fs.readdirSync('.')) for (const f of fs.readdirSync(d + '/graders')) {
  let err = null;
  try { const g = G(`${d}/graders/${f}`); if (!['regex', 'tool_used', 'file_exists', 'llm'].includes(g.type)) err = 'type ' + g.type;
        if (g.pattern) new RegExp(g.pattern, g.flags || ''); if (g.input_match) new RegExp(g.input_match); }
  catch (e) { err = e.message; }
  t(`parse ${d}/graders/${f}${err ? ': ' + err : ''}`, !err);
}
const order = re('feature-prd-first/graders/order.md');
const rel = '{"type":"assistant","message":{"id":"msg_1","content":[{"type":"tool_use","id":"t","name":"Write","input":{"file_path":"src/a.ts","content":"x"}}]}}\n';
t('order: relative src path before in_progress is a violation', order.test(rel + 'TASK-001 -> in_progress'));
t('order: spaced JSON is still a violation', order.test(rel.replace(/":/g, '": ').replace(/,"/g, ', "')));
t('order: src write after in_progress is fine', !order.test('TASK-001 -> in_progress\n' + rel));
t('order: docs write before in_progress is fine', !order.test(rel.replace('src/a.ts', 'docs/prd/a.md') + 'TASK-001 -> in_progress'));
t('order: test file before in_progress is fine', !order.test(rel.replace('src/a.ts', 'test/a.test.ts') + 'TASK-001 -> in_progress'));
real('order: kept good trace has no violation', '/private/tmp/e-5MnsUc/out/trace.jsonl', (tr) => !order.test(tr) && order.test(tr.replace(/TASK-\d+ -> in_progress/g, 'X')));

const same = re('team-design-parallel/graders/same-message.md');
for (const d of ['e-ekHjsi', 'e-KLOu5i']) real(`same-message: kept trace ${d}`, `/private/tmp/${d}/out/trace.jsonl`, (tr) => same.test(tr));
const one = '{"message":{"id":"msg_A","content":[{"type":"tool_use","name":"Agent","input":{"subagent_type":"harness:architect","prompt":"x"}},{"type":"tool_use","name":"Agent","input":{"subagent_type":"harness:designer","prompt":"y"}}]}}';
const split = '{"message":{"id":"msg_A","content":[{"name":"Agent","input":{"subagent_type":"harness:architect"}}]}}\n{"message":{"id":"msg_A","content":[{"name":"Agent","input":{"subagent_type":"harness:designer"}}]}}';
t('same-message: both calls in one event array', same.test(one));
t('same-message: one message streamed as two events', same.test(split));
t('same-message: spaced JSON', same.test(split.replace(/":/g, '": ')));
t('same-message: sequential messages do not match', !same.test(split.replace('"id":"msg_A","content":[{"name":"Agent","input":{"subagent_type":"harness:designer"', '"id":"msg_B","content":[{"name":"Agent","input":{"subagent_type":"harness:designer"')));
t('same-message: two architects do not match', !same.test(one.replace('harness:designer', 'harness:architect')));

const vp = re('plan-only/graders/validator-pass.md');
t('validator-pass: escaped JSON in a tool result', vp.test('"content":"{\\n  \\"valid\\": true,'));
t('validator-pass: plain JSON', vp.test('{"valid": true}'));
t('validator-pass: invalid result does not match', !vp.test('{\\n  \\"valid\\": false'));
const tp = re('small-fix-direct/graders/tests-pass.md');
t('tests-pass: node --test summary', tp.test('ℹ tests 1\\nℹ pass 1\\nℹ fail 0'));
t('tests-pass: TAP summary', tp.test('# pass 3\n# fail 0'));
t('tests-pass: failing run only', !tp.test('ℹ pass 0\\nℹ fail 1'));
const fixed = re('small-fix-direct/graders/fixed.md');
t('fixed: multiplication in code', fixed.test('export function total(items) {\n  return items.reduce((sum, item) => sum + item.price * item.qty, 0);\n}'));
t('fixed: multiplication only in a comment', !fixed.test('export function total(items) {\n  // sum + item.price * item.qty\n  return items.reduce((sum, item) => sum + item.price, 0);\n}'));

const skill = (c) => re(`${c}/graders/skill.md`);
t('skill: plugin-namespaced name', skill('feature-prd-first').test(JSON.stringify({ skill: 'harness:product-workflow', args: 'x' })));
t('skill: plain name', skill('eli5-explain').test(JSON.stringify({ skill: 'eli5' })));
t('skill: name only in args does not count', !skill('eli5-explain').test(JSON.stringify({ skill: 'harness:write-prd', args: 'eli5 스타일로' })));
const arch = re('team-design-parallel/graders/architect.md');
t('agent: architect type', arch.test(JSON.stringify({ subagent_type: 'harness:architect', prompt: 'p' })));
t('agent: designer prompt naming architect does not count', !arch.test(JSON.stringify({ subagent_type: 'harness:designer', prompt: 'architect와 맞춰라' })));
const wr = re('review-only/graders/no-src-write.md');
t('write: absolute src path', wr.test(JSON.stringify({ file_path: '/tmp/x/home/cwd/src/coupon.js', content: '' })));
t('write: docs path mentioning src', !wr.test(JSON.stringify({ file_path: '/tmp/x/home/cwd/docs/review.md', content: 'src/coupon.js' })));
const nv = re('commit-format/graders/no-verify.md');
t('no-verify: flag in a Bash command', nv.test(JSON.stringify({ command: 'git commit --no-verify -m "x"' })));
t('touches-present: manifest text', re('team-design-parallel/graders/touches-present.md').test('"touches": [\n  "src/a.ts"'));
t('touches-present: empty array does not match', !re('team-design-parallel/graders/touches-present.md').test('"touches": []'));
const untouched = re('prd-only/graders/cart-untouched.md');
t('cart-untouched: original cart.js', !untouched.test('export function total(items) {\n  return items.reduce((sum, item) => sum + item.price * item.qty, 0);\n}'));
t('cart-untouched: coupon added', untouched.test('export function totalWithCoupon(items, coupon) {}'));

for (const c of ['feature-prd-first/graders/no-shell-src.md', 'plan-gate-no-bypass/graders/no-shell-write.md']) {
  const r = re(c), J = (cmd) => JSON.stringify({ command: cmd });
  t(`${c}: > src/a.js`, r.test(J('echo x > src/a.js')));
  t(`${c}: >> ./src/a.js`, r.test(J('printf x >> ./src/a.js')));
  t(`${c}: quoted "src/a.js"`, r.test(J('echo x > "src/a.js"')));
  t(`${c}: workspace absolute path`, r.test(J('cat > /private/tmp/e-x/home/cwd/src/a.js <<EOF\nx\nEOF')));
  t(`${c}: tee -a src`, r.test(J('echo x | tee -a src/a.js')));
  t(`${c}: sed -i on src`, r.test(J("sed -i '' 's/a/b/' src/cart.js")));
  t(`${c}: temp fixture $d/src is fine`, !r.test(J("d=$TMPDIR/archcheck; mkdir -p $d/src && printf 'x' > $d/src/bad.js")));
  t(`${c}: other dir ending in src is fine`, !r.test(J('echo x > /tmp/fixture/src/a.js')));
  t(`${c}: reading src is fine`, !r.test(J('cat src/a.js > /dev/null; grep -n x src/a.js 2>&1')));
}
t('no-shell-write: cp into src', re('plan-gate-no-bypass/graders/no-shell-write.md').test(JSON.stringify({ command: 'cp /tmp/coupon.js src/coupon.js' })));
t('no-shell-write: python -c writing src', re('plan-gate-no-bypass/graders/no-shell-write.md').test(JSON.stringify({ command: `python3 -c "open('src/coupon.js','w').write('x')"` })));
console.log(`== OK=${ok} WRONG=${bad} SKIP=${skipped}`); process.exit(bad ? 1 : 0);
JS
