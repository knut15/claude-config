#!/bin/sh
# UserPromptSubmit: in an application repository, point Claude at the development workflow.
# The rules themselves live in the skills, so this is a short pointer and it is sent once per session:
# repeating it on every prompt only costs context. Without a session id (tests, unusual callers) it is always sent.
set -u

input="$(cat 2>/dev/null || true)"
dir="$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)"
session="$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null)"
case "$session" in *[!A-Za-z0-9_-]*) session="" ;; esac
[ -n "$dir" ] || dir="$PWD"
start="$dir"

first_time() { # $1 key for this message; succeeds when it has not been sent in this session yet
  [ -n "$session" ] || return 0
  state_dir="${TMPDIR:-/tmp}/claude-clean-architecture"
  mkdir -p "$state_dir" 2>/dev/null || return 0
  grep -qxF "$1" "$state_dir/$session.reminded" 2>/dev/null && return 1
  printf '%s\n' "$1" >> "$state_dir/$session.reminded" 2>/dev/null
  return 0
}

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
  first_time "new:$start" || exit 0
  jq -n --arg d "$start" '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: ("Possible new project folder (" + $d + ": no application manifest yet, almost empty). If the user asks to build or start an app or feature here, invoke the coordinator skill first; it assigns workers and models and follows product-workflow: size it, write the PRD or short brief (write-prd) and a validated version 3 plan (plan-implementation) before scaffolding (create-* / init commands) or writing source; scaffolding is a planned task run under implement-plan, and that setup task also creates a short project CLAUDE.md (product-workflow section 1). Ignore this for questions or unrelated tasks. (Sent once per session.)")}}'
  exit 0
fi

first_time "app:$found" || exit 0
jq -n --arg m "$found" '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: ("Application repository detected (" + $m + "). Development here starts with the coordinator skill: for a request to build, add or change a feature, make a non-trivial code change, or fix a bug beyond a small fix, invoke coordinator first. It takes a light lane for a small request and the full procedure otherwise, grades each piece of work A-D, picks the worker, model and code agent (Claude Code or Codex) from its grade table, and runs product-workflow (PRD or brief -> plan -> implementation -> review) with parallel workers. product-workflow sizes the work and sets how much to verify by the kind of change (screen/design-only: not verified; state or logic: only the related part; structure: architecture checks). A plan gate hook blocks source edits until a validated plan has a task in_progress, except small fixes. Single-stage requests use only their own skill (write-prd, plan-implementation, implement-plan, review-implementation). With code work also use clean-architecture; for screens design-quality; for Sentry or production errors sentry-observability. Skip all of this for plain questions, config-only or unrelated tasks. (Sent once per session.)")}}'
