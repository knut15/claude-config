import { spawnSync } from 'node:child_process';
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, join, resolve } from 'node:path';

const root = process.cwd();
const require = createRequire(join(root, 'package.json'));
const sourceExtension = /\.(?:[cm]?[jt]sx?|vue|svelte)$/;
const errors = [];
let count = 0;

let arch;
try {
  arch = require('./architecture.config.cjs');
} catch (error) {
  console.error(`Cannot load architecture.config.cjs: ${error.message}`);
  process.exit(1);
}

// Validate the single source of truth before trusting it.
const layers = Object.entries(arch.layers ?? {});
const names = new Set(layers.map(([name]) => name));
const roots = Array.isArray(arch.sourceRoots) ? arch.sourceRoots : [];
if (!layers.length) errors.push('architecture.config.cjs defines no layers.');
if (!roots.length) errors.push('architecture.config.cjs defines no sourceRoots.');
const owners = [];
for (const [name, layer] of layers) {
  if (!Array.isArray(layer.paths) || !layer.paths.length) errors.push(`Layer ${name} has no paths.`);
  for (const target of layer.dependsOn ?? []) if (!names.has(target)) errors.push(`Layer ${name} depends on unknown layer ${target}.`);
  if (layer.packages !== '*' && !(Array.isArray(layer.packages) && layer.packages.every(p => typeof p === 'string' && p !== '*'))) {
    errors.push(`Layer ${name} packages must be [], '*', or exact package names.`);
  }
  for (const path of layer.paths ?? []) {
    if (!roots.some(r => path === r || path.startsWith(`${r}/`))) errors.push(`Layer ${name} path ${path} is outside sourceRoots.`);
    for (const other of owners) {
      if (path === other.path || path.startsWith(`${other.path}/`) || other.path.startsWith(`${path}/`)) {
        errors.push(`Layer paths overlap: ${other.name}:${other.path} and ${name}:${path}`);
      }
    }
    owners.push({ name, path });
  }
}
for (const layer of arch.coreLayers ?? []) if (!names.has(layer)) errors.push(`Unknown core layer: ${layer}`);

// tsconfig.core.json cannot import the config, so verify it matches.
try {
  const core = JSON.parse(readFileSync(join(root, 'tsconfig.core.json'), 'utf8'));
  const expectedInclude = (arch.coreLayers ?? []).flatMap(l => (arch.layers[l]?.paths ?? []).map(p => `${p}/**/*`));
  if (core.extends !== `./${arch.tsConfig}`) errors.push(`tsconfig.core.json must extend ./${arch.tsConfig}`);
  if (JSON.stringify([...(core.include ?? [])].sort()) !== JSON.stringify([...expectedInclude].sort())) {
    errors.push(`tsconfig.core.json include must be ${JSON.stringify(expectedInclude)}`);
  }
} catch (error) {
  errors.push(`Cannot verify tsconfig.core.json (keep it plain JSON): ${error.message}`);
}

const ownerOf = path => owners.filter(o => path.startsWith(`${o.path}/`));

function walk(directory, visit) {
  for (const entry of readdirSync(directory, { withFileTypes: true })) {
    const path = join(directory, entry.name).replaceAll('\\', '/');
    if (entry.isSymbolicLink()) errors.push(`Source symlink requires an explicit resolver/coverage decision: ${path}`);
    else if (entry.isDirectory()) walk(path, visit);
    else if (sourceExtension.test(path)) visit(path);
  }
}

const sources = [];
for (const sourceRoot of roots) {
  try {
    walk(sourceRoot, path => {
      count++;
      sources.push(path);
      if (ownerOf(path).length !== 1) errors.push(`Unmapped source: ${path}`);
      if (/\.(vue|svelte)$/.test(path)) errors.push(`Configure and test parser coverage before accepting: ${path}`);
    });
  } catch (error) {
    errors.push(`Cannot inspect ${sourceRoot}: ${error.message}`);
  }
}
if (count === 0) errors.push('No source files checked; configure the actual sourceRoots.');

// Run the project-local analyzer through Node so it works without PATH or shell (including Windows).
function findAnalyzer() {
  for (let dir = root; ; dir = dirname(dir)) {
    const manifest = join(dir, 'node_modules', 'dependency-cruiser', 'package.json');
    if (existsSync(manifest)) {
      const bin = JSON.parse(readFileSync(manifest, 'utf8')).bin?.depcruise;
      return bin ? resolve(dirname(manifest), bin) : undefined;
    }
    if (dirname(dir) === dir) return undefined;
  }
}

const analyzer = findAnalyzer();
let result = {};
if (!analyzer) {
  errors.push('Cannot find a local dependency-cruiser installation.');
} else if (roots.length) {
  result = spawnSync(process.execPath, [analyzer, ...roots, '--config', '.dependency-cruiser.cjs', '--output-type', 'json'], {
    encoding: 'utf8', maxBuffer: 64 * 1024 * 1024,
  });
  if (result.error) errors.push(`Cannot run local dependency-cruiser: ${result.error.message}`);
  if (result.stderr?.trim()) process.stderr.write(result.stderr);

  try {
    const report = JSON.parse(result.stdout || '');
    if (!Array.isArray(report.modules) || !Array.isArray(report.summary?.violations)) {
      throw new Error('Unexpected analyzer output');
    }
    for (const violation of report.summary.violations) {
      errors.push(`${violation.rule.name}: ${violation.from} -> ${violation.to}`);
    }
    // Reject an empty or partial graph even when the analyzer returns success.
    const analyzed = new Set(report.modules.map(module => module.source));
    for (const path of sources) if (!analyzed.has(path)) errors.push(`Not analyzed: ${path}`);
  } catch (error) {
    errors.push(`Architecture analysis incomplete: ${error.message}`);
  }
}

if (result.status && errors.length === 0) errors.push(`Analyzer failed: ${result.status}`);
if (result.signal && errors.length === 0) errors.push(`Analyzer stopped: ${result.signal}`);
if (errors.length) {
  for (const error of errors) console.error(error);
  process.exitCode = 1;
} else {
  console.log(`Architecture passed: ${count} source files checked.`);
}
