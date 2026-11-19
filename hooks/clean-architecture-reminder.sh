#!/bin/sh
# UserPromptSubmit: in an application repository, remind Claude to load the clean-architecture skill.
set -u

input="$(cat 2>/dev/null || true)"
dir="$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)"
[ -n "$dir" ] || dir="$PWD"

# Walk up to the filesystem root (stopping at $HOME) looking for an application manifest.
found=""
while [ -n "$dir" ] && [ "$dir" != "/" ] && [ "$dir" != "$HOME" ]; do
  case "$dir" in "$HOME/.claude"|"$HOME/.claude/"*) exit 0 ;; esac
  for f in package.json pyproject.toml go.mod Cargo.toml pom.xml build.gradle build.gradle.kts Gemfile composer.json pubspec.yaml Package.swift; do
    if [ -f "$dir/$f" ]; then found="$dir/$f"; break 2; fi
  done
  dir="$(dirname "$dir")"
done
[ -n "$found" ] || exit 0

jq -n --arg m "$found" '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: ("Application repository detected (" + $m + "). Development here follows one workflow. (1) Any request to build, add, or change a feature, make a non-trivial code change, or fix a bug beyond a small fix: invoke product-workflow first; it sizes the work and runs write-prd (full PRD for large features, short brief for small ones) -> plan-implementation (version 3 plan with tasks[].checks, validated) -> implement-plan (execution.py init, task in_progress, run planned checks) -> review-implementation, routing failures back and re-verifying. A plan gate hook blocks source edits until a validated plan has a task in_progress, except small fixes (<=30 lines, <=3 files, no new file). (2) Single-stage requests use only their skill: write-prd for PRDs/specs, plan-implementation for plans/task breakdown, implement-plan to execute an existing plan, review-implementation to review finished work. (3) Alongside any code work invoke clean-architecture; for screens/UI/styling/accessibility (web or React Native) also design-quality; for Sentry setup, error monitoring, crash reports, or investigating production errors/Sentry issues also sentry-observability. Skip these for plain questions, config-only, or unrelated tasks.")}}'
