#!/bin/sh
# UserPromptSubmit: in an application repository, remind Claude to load the clean-architecture skill.
set -u

input="$(cat 2>/dev/null || true)"
dir="$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)"
[ -n "$dir" ] || dir="$PWD"
start="$dir"

# Walk up to the filesystem root (stopping at $HOME) looking for an application manifest.
found=""
while [ -n "$dir" ] && [ "$dir" != "/" ] && [ "$dir" != "$HOME" ]; do
  case "$dir" in "$HOME/.claude"|"$HOME/.claude/"*) exit 0 ;; esac
  for f in package.json pyproject.toml go.mod Cargo.toml pom.xml build.gradle build.gradle.kts Gemfile composer.json pubspec.yaml Package.swift; do
    if [ -f "$dir/$f" ]; then found="$dir/$f"; break 2; fi
  done
  dir="$(dirname "$dir")"
done
if [ -z "$found" ]; then
  # New project: an (almost) empty folder under $HOME with no manifest yet. Remind before scaffolding skips the PRD.
  case "$start" in "$HOME"/*) ;; *) exit 0 ;; esac
  case "$start" in "$HOME/.claude"|"$HOME/.claude/"*) exit 0 ;; esac
  [ -d "$start" ] || exit 0
  visible="$(ls -A "$start" 2>/dev/null | grep -v '^\.' | wc -l | tr -d ' ')"
  [ "$visible" -le 5 ] || exit 0
  # A folder that holds other projects (e.g. ~/workspace) is not a new project.
  for sub in "$start"/*/; do
    for f in package.json pyproject.toml go.mod Cargo.toml pom.xml build.gradle build.gradle.kts Gemfile composer.json pubspec.yaml Package.swift; do
      [ -f "$sub$f" ] && exit 0
    done
    [ -d "$sub.git" ] && exit 0
  done
  jq -n --arg d "$start" '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: ("Possible new project folder (" + $d + ": no application manifest yet, almost empty). If the user asks to build or start an app or feature here, invoke product-workflow first: size it, write the PRD or short brief (write-prd) and a validated version 3 plan (plan-implementation) before scaffolding (create-* / init commands) or writing source; scaffolding is a planned task run under implement-plan, and that setup task also creates a short project CLAUDE.md (product-workflow section 1). Apply clean-architecture to code and design-quality to screens. Ignore this for questions or unrelated tasks.")}}'
  exit 0
fi

jq -n --arg m "$found" '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: ("Application repository detected (" + $m + "). Development here follows one workflow. (1) Any request to build, add, or change a feature, make a non-trivial code change, or fix a bug beyond a small fix: invoke product-workflow first; it sizes the work and runs write-prd (full PRD for large features, short brief for small ones) -> plan-implementation (version 3 plan with tasks[].checks, validated) -> implement-plan (execution.py init, task in_progress, run planned checks) -> review-implementation, routing failures back and re-verifying. A plan gate hook blocks source edits until a validated plan has a task in_progress, except small fixes (<=30 lines, <=3 files, no new file). (2) Single-stage requests use only their skill: write-prd for PRDs/specs, plan-implementation for plans/task breakdown, implement-plan to execute an existing plan, review-implementation to review finished work. (3) Alongside any code work invoke clean-architecture; for screens/UI/styling/accessibility (web or React Native) also design-quality; for Sentry setup, error monitoring, crash reports, or investigating production errors/Sentry issues also sentry-observability. Skip these for plain questions, config-only, or unrelated tasks.")}}'
