// Usage: node scripts/check-design-report.mjs <report.json>
// Verifies a Playwright JSON report or a Jest --json report against design.config.cjs:
// every required case ran exactly once and passed on the first attempt. Missing, skipped,
// failed, flaky (passed only on retry), duplicated, or zero executed cases all fail.
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { join } from 'node:path';

const require = createRequire(join(process.cwd(), 'package.json'));
const errors = [];
const reportPath = process.argv[2];

let expected = [];
try {
  const { loadConfig, expandCases } = require('./design-cases.cjs');
  expected = expandCases(loadConfig()).map(c => c.title);
} catch (error) {
  errors.push(error.message);
}

const tag = /\[design:[^\]]+\]/;
const results = []; // { title, status }

function playwright(suites) {
  for (const suite of suites ?? []) {
    for (const spec of suite.specs ?? []) {
      for (const test of spec.tests ?? []) {
        const attempts = test.results ?? [];
        const firstPassed = attempts.length === 1 && attempts[0].status === 'passed';
        // Playwright marks a test that passed only after retry as "flaky".
        const status = test.status === 'expected' && firstPassed ? 'passed' : (test.status === 'flaky' ? 'flaky' : attempts.at(-1)?.status ?? test.status);
        results.push({ title: spec.title, status });
      }
    }
    playwright(suite.suites);
  }
}

if (!reportPath) {
  errors.push('Pass the test report path: node scripts/check-design-report.mjs <report.json>');
} else {
  try {
    const report = JSON.parse(readFileSync(reportPath, 'utf8'));
    if (Array.isArray(report.suites)) playwright(report.suites);
    else if (Array.isArray(report.testResults)) {
      for (const file of report.testResults) {
        if (file.status === 'failed' && !(file.assertionResults ?? []).length) errors.push(`Test file failed to run: ${file.name}: ${file.message ?? ''}`.trim());
        for (const a of file.assertionResults ?? []) results.push({ title: a.fullName ?? a.title, status: a.status });
      }
    } else throw new Error('Unknown report format (expected Playwright JSON or jest --json)');
  } catch (error) {
    errors.push(`Cannot read report ${reportPath}: ${error.message}`);
  }
}

const byCase = new Map();
for (const r of results) {
  const id = r.title?.match(tag)?.[0];
  if (!id) continue;
  byCase.set(id, [...(byCase.get(id) ?? []), r.status]);
}
for (const id of expected) {
  const statuses = byCase.get(id);
  if (!statuses) errors.push(`Missing required design case: ${id}`);
  else if (statuses.length > 1) errors.push(`Design case ran ${statuses.length} times: ${id}`);
  else if (statuses[0] !== 'passed') errors.push(`Design case ${statuses[0]}: ${id}`);
}
for (const id of byCase.keys()) if (!expected.includes(id)) errors.push(`Unconfigured design case in report: ${id}`);
if (results.length === 0 && reportPath) errors.push('Report contains zero executed tests.');

if (errors.length) {
  for (const e of errors) console.error(e);
  process.exitCode = 1;
} else {
  console.log(`Design report passed: ${expected.length} required cases.`);
}
