#!/bin/bash
# Run the harness behaviour evals (claude plugin eval) against a fresh plugin build of ~/.claude.
#   evals/run.sh                 all cases, 3 runs each (default)
#   evals/run.sh --case <name>   one case;  any other `claude plugin eval` flag passes through
# Cost: every run is a full Claude session on your account (the whole suite at 3 runs was about $10–15).
# Results: evals/build/harness/evals/results/<timestamp>/ (report.html) and evals/last-run.json.
# team-design-parallel failed only under -j 4 (cause unconfirmed); confirm it alone with --case team-design-parallel -j 1.
# Limits of the sandbox: no AskUserQuestion (questions appear in the reply), git is blocked for Claude's Bash on
# macOS (xcrun), and project CLAUDE.md is not auto-loaded. Cases are written around these limits.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
"$HERE/build.sh" >/dev/null
exec claude plugin eval "$HERE/build/harness" --scaffold --trust-plugin --no-publish \
  --allow-tools Bash Write Edit Agent -j 4 --ablation none --json "$HERE/last-run.json" "$@"
