#!/bin/bash
# Static checks for product-workflow/assets/ci/github-verify.yml. Needs js-yaml: set YAML_NODE_MODULES
# (default: ~/workspace/mongrong/node_modules). Exit 0 only when every check passes; exit 2 when it cannot run.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; TPL="$HERE/../assets/ci/github-verify.yml"
NM="${YAML_NODE_MODULES:-$HOME/workspace/mongrong/node_modules}"
[ -d "$NM/js-yaml" ] || { echo "CANNOT RUN: js-yaml not found in $NM"; exit 2; }
NODE_PATH="$NM" node - "$TPL" <<'JS'
const yaml = require('js-yaml'); const fs = require('fs');
const src = fs.readFileSync(process.argv[2], 'utf8');
let ok = 0, bad = 0;
const t = (name, cond) => { if (cond) { ok++; console.log('OK    ' + name); } else { bad++; console.log('WRONG ' + name); } };
let doc; try { doc = yaml.load(src); } catch (e) { console.log('WRONG YAML parse: ' + e.message); process.exit(1); }
t('YAML parses', !!doc);
const on = doc.on || doc[true];
t('runs on push to main and on pull_request', on && on.push && (on.push.branches || []).includes('main') && 'pull_request' in on);
t('read-only token permissions', doc.permissions && doc.permissions.contents === 'read');
const steps = (doc.jobs && doc.jobs.verify && doc.jobs.verify.steps) || [];
const runs = steps.map(s => s.run).filter(Boolean);
t('uses checkout and setup-node', steps.some(s => /^actions\/checkout@v\d+$/.test(s.uses || '')) && steps.some(s => /^actions\/setup-node@v\d+$/.test(s.uses || '')));
t('installs from the lockfile', runs.some(r => /--frozen-lockfile|npm ci|--immutable/.test(r)));
t('last step runs the verify entry point', /\bverify$/.test(runs[runs.length - 1] || ''));
t('no continue-on-error anywhere', !/continue-on-error/.test(src.replace(/^\s*#.*$/gm, '')));
t('no failure-swallowing `|| true`', !runs.some(r => /\|\|\s*true/.test(r)));
t('job has a timeout', Number.isInteger(doc.jobs.verify['timeout-minutes']));
console.log(`== OK=${ok} WRONG=${bad}`); process.exit(bad ? 1 : 0);
JS
