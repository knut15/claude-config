#!/usr/bin/env node
// Static guard for Sentry usage in a JS/TS project (Node standard library only).
//   node check-sentry-setup.mjs [--root DIR] [file ...]
// Without files: scans the source roots and git-tracked secret files. With files: checks only those files.
// Rules (errors fail with exit 1):
//   dsn-literal       a Sentry DSN is hard-coded in source (read it from env/config instead)
//   token-literal     a Sentry auth token (sntrys_/sntryu_) or a literal authToken value is in source
//   pii-default       sendDefaultPii: true
//   init-before-send  Sentry.init(...) without a beforeSend scrubber in the same file
//   sdk-boundary      an @sentry/* import outside the allowed adapter/bootstrap files (Clean Architecture)
//   tracked-secret    .env*, .sentryclirc or sentry.properties with a token is tracked by git
// Warnings: full-sample-rate (tracesSampleRate/profiles…/replaysSession… set to literal 1 or 1.0 unconditionally).
// Optional sentry.guard.json at the root: { "sourceRoots": ["src", "app"], "allowedSdkPaths": ["regex", ...] }
import { execFileSync } from "node:child_process";
import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import { extname, join, relative, resolve } from "node:path";

const args = process.argv.slice(2);
let root = process.cwd();
const files = [];
for (let i = 0; i < args.length; i++) {
  if (args[i] === "--root") root = resolve(args[++i]);
  else files.push(resolve(args[i]));
}
const configPath = join(root, "sentry.guard.json");
const config = existsSync(configPath) ? JSON.parse(readFileSync(configPath, "utf8")) : {};
const SOURCE_EXT = new Set([".ts", ".tsx", ".mts", ".cts", ".js", ".jsx", ".mjs", ".cjs"]);
const SKIP = new Set(["node_modules", ".git", "dist", "build", ".next", ".expo", "ios", "android", "coverage", ".turbo"]);
const DEFAULT_ALLOWED = [
  "(^|/)(instrument|instrumentation|instrumentation-client)\\.[cm]?[jt]sx?$",
  "(^|/)sentry\\.(server|edge|client)\\.config\\.[cm]?[jt]sx?$",
  "(^|/)(next|metro)\\.config\\.[cm]?[jt]sx?$",
  "(^|/)app\\.config\\.[cm]?[jt]sx?$",
  "(^|/)app/(_layout|global-error)\\.[jt]sx?$",
  "(^|/)(infrastructure|adapters?)/.*",
];
const allowed = (config.allowedSdkPaths ?? DEFAULT_ALLOWED).map((p) => new RegExp(p));
const roots = (config.sourceRoots ?? ["."]).map((r) => join(root, r));

const DSN = /https?:\/\/[0-9a-f]{16,}(:[0-9a-f]+)?@[^\s"'`]*?(ingest\.[^\s"'`]*sentry\.io|sentry\.[^\s"'`/]+)\/\d+/i;
const TOKEN = /\bsntry[su]_[A-Za-z0-9+/=_-]{20,}/;
const AUTH_LITERAL = /authToken\s*:\s*["'`][^"'`$]{8,}["'`]/;
const PII = /sendDefaultPii\s*:\s*true\b/;
const INIT = /\bSentry\.init\s*\(|\binit\s*\(\s*\{[^}]*\bdsn\b/s;
const BEFORE_SEND = /\bbeforeSend\s*[:(]/;
const SDK_IMPORT = /(from\s+["']@sentry\/[^"']+["']|require\(\s*["']@sentry\/[^"']+["']\s*\)|import\(\s*["']@sentry\/[^"']+["']\s*\))/;
const FULL_RATE = /\b(tracesSampleRate|profilesSampleRate|profileSessionSampleRate|replaysSessionSampleRate)\s*:\s*1(\.0+)?\s*[,}\n]/;

const errors = [];
const warnings = [];
const seen = new Set();

function walk(dir, depthLimit = 12) {
  if (!existsSync(dir) || depthLimit < 0) return;
  for (const name of readdirSync(dir)) {
    if (SKIP.has(name)) continue;
    const full = join(dir, name);
    const st = statSync(full);
    if (st.isDirectory()) {
      walk(full, depthLimit - 1);
    } else if (SOURCE_EXT.has(extname(name)) && !seen.has(full)) {
      seen.add(full);
      checkFile(full);
    }
  }
}

function checkFile(file) {
  const rel = relative(root, file).split("\\").join("/");
  if (!SOURCE_EXT.has(extname(file)) || rel.split("/").some((p) => SKIP.has(p))) return;
  let text;
  try { text = readFileSync(file, "utf8"); } catch { return; }
  const lineOf = (re) => { const m = re.exec(text); return m ? text.slice(0, m.index).split("\n").length : 0; };
  const add = (list, rule, re, msg) => list.push(`${rel}:${lineOf(re)} ${rule}: ${msg}`);
  if (DSN.test(text)) add(errors, "dsn-literal", DSN, "hard-coded Sentry DSN; read it from an env var or app config (e.g. process.env.SENTRY_DSN / EXPO_PUBLIC_SENTRY_DSN / NEXT_PUBLIC_SENTRY_DSN)");
  if (TOKEN.test(text)) add(errors, "token-literal", TOKEN, "Sentry auth token in source; use the SENTRY_AUTH_TOKEN env var");
  if (AUTH_LITERAL.test(text)) add(errors, "token-literal", AUTH_LITERAL, "literal authToken; use process.env.SENTRY_AUTH_TOKEN");
  if (PII.test(text)) add(errors, "pii-default", PII, "sendDefaultPii: true sends IPs, cookies and user data; set it to false and attach only scrubbed fields");
  if (INIT.test(text) && !BEFORE_SEND.test(text)) add(errors, "init-before-send", INIT, "Sentry.init without beforeSend; pass the project's scrubber (see references/privacy.md)");
  if (SDK_IMPORT.test(text) && !allowed.some((re) => re.test(rel))) add(errors, "sdk-boundary", SDK_IMPORT, "@sentry/* imported outside adapter/bootstrap files; depend on the ErrorReporter port instead");
  if (FULL_RATE.test(text)) add(warnings, "full-sample-rate", FULL_RATE, "sample rate 1.0 in all environments; use a lower production rate or an env-based value");
}

function trackedSecrets() {
  let tracked = [];
  try {
    tracked = execFileSync("git", ["-C", root, "ls-files", "-z"], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }).split("\0");
  } catch { return; }
  for (const rel of tracked) {
    if (!/(^|\/)(\.env(\.[\w.-]+)?|\.sentryclirc|sentry\.properties)$/.test(rel) || /\.example$|\.sample$|\.template$/.test(rel)) continue;
    let text = "";
    try { text = readFileSync(join(root, rel), "utf8"); } catch { continue; }
    if (TOKEN.test(text) || /^\s*(SENTRY_AUTH_TOKEN|auth\.token|token)\s*[=:]\s*\S{8,}/m.test(text)) {
      errors.push(`${rel}:1 tracked-secret: a Sentry token is committed; remove it from git, rotate the token, and add the file to .gitignore`);
    }
  }
}

if (files.length) files.forEach(checkFile);
else { roots.forEach((r) => walk(r)); trackedSecrets(); }

for (const w of warnings) console.log("warning " + w);
for (const e of errors) console.log("error   " + e);
console.log(errors.length ? `Sentry guard: ${errors.length} error(s)` : `Sentry guard: OK (${files.length || seen.size} file(s) checked)`);
process.exit(errors.length ? 1 : 0);
