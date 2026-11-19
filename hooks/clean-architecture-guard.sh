#!/bin/sh
# Architecture and design guardrail.
#   post: after Edit/Write, run the project's checks and feed violations back to Claude.
#   stop: before Claude finishes, re-check what was edited this session; block while it fails.
# Architecture: projects with architecture.config.cjs and scripts/check-architecture.mjs (whole-project check).
# Design: projects with design.config.cjs; the edited file is linted with eslint.design.mjs / stylelint.design.cjs only.
# Sentry (post only): projects whose package.json depends on @sentry/*; the edited file is checked by
# sentry-observability/scripts/check-sentry-setup.mjs.
# Execution (stop only): implement-plan execution records under the current directory, touched in the last 24h.
# The current feature (unfinished task, or the latest check run) must not keep verified tasks on missing, failed,
# or stale evidence (execution.py check --strict-fresh). Other finished records only warn; `execution.py sweep`
# re-verifies them once a day.
set -u

mode="${1:-}"
input="$(cat 2>/dev/null || true)"
field() { printf '%s' "$input" | jq -r "$1 // empty" 2>/dev/null; }

session="$(field .session_id)"
state_dir="${TMPDIR:-/tmp}/claude-clean-architecture"
mkdir -p "$state_dir" 2>/dev/null || exit 0
projects="$state_dir/${session:-unknown}.projects"
design_files="$state_dir/${session:-unknown}.design-files"
blocks="$state_dir/${session:-unknown}.blocks"
max_blocks=3

root_with() { # $1 path, $2.. marker files that must all exist; prints nearest matching ancestor
  d="$1"; shift; [ -d "$d" ] || d="$(dirname "$d")"
  while [ -n "$d" ] && [ "$d" != "/" ]; do
    all=1; for m in "$@"; do [ -f "$d/$m" ] || all=0; done
    if [ "$all" = 1 ]; then printf '%s' "$d"; return 0; fi
    d="$(dirname "$d")"
  done
  return 1
}

check_arch() { # $1 project root
  result="$(cd "$1" && node scripts/check-architecture.mjs 2>&1)"; status=$?
  printf '%s\n' "$result" | head -40
  return "$status"
}

check_design() { # $1 edited file; prints failures, returns nonzero on violation
  root="$(root_with "$1" design.config.cjs)" || return 0
  [ -f "$1" ] || return 0
  case "$1" in
    *.ts|*.tsx|*.mts|*.cts|*.js|*.jsx|*.mjs|*.cjs)
      [ -f "$root/eslint.design.mjs" ] || return 0
      [ -x "$root/node_modules/.bin/eslint" ] || { echo "design.config.cjs exists but local eslint is not installed in $root"; return 1; }
      result="$(cd "$root" && node_modules/.bin/eslint --config eslint.design.mjs --no-warn-ignored "$1" 2>&1)"; status=$? ;;
    *.css|*.scss|*.less)
      [ -f "$root/stylelint.design.cjs" ] || return 0
      [ -x "$root/node_modules/.bin/stylelint" ] || { echo "stylelint.design.cjs exists but local stylelint is not installed in $root"; return 1; }
      result="$(cd "$root" && node_modules/.bin/stylelint --config stylelint.design.cjs "$1" 2>&1)"; status=$? ;;
    *) return 0 ;;
  esac
  printf '%s\n' "$result" | head -40
  return "$status"
}

block() { # $1 reason
  jq -n --arg r "$1" '{decision: "block", reason: $r}'
  exit 0
}

case "$mode" in
  post)
    file="$(field .tool_input.file_path)"
    [ -n "$file" ] || exit 0
    case "$file" in
      *.ts|*.tsx|*.mts|*.cts|*.js|*.jsx|*.mjs|*.cjs|*.vue|*.svelte|*.json|*.css|*.scss|*.less) ;;
      *) exit 0 ;;
    esac
    failed=""
    if root="$(root_with "$file" architecture.config.cjs scripts/check-architecture.mjs)"; then
      grep -qxF "$root" "$projects" 2>/dev/null || printf '%s\n' "$root" >> "$projects"
      out="$(check_arch "$root")" || failed="Clean Architecture check failed in $root. Fix ownership/ports/dependency direction:
$out"
    fi
    if root_with "$file" design.config.cjs >/dev/null; then
      grep -qxF "$file" "$design_files" 2>/dev/null || printf '%s\n' "$file" >> "$design_files"
      out="$(check_design "$file")" || failed="$failed
Design check failed for $file. Use the project's tokens and shared components (see design.config.cjs):
$out"
    fi
    # Sentry: projects that depend on @sentry/* get the sentry-observability guard on the edited file.
    case "$file" in *.ts|*.tsx|*.mts|*.cts|*.js|*.jsx|*.mjs|*.cjs)
      sentry_check="$HOME/.claude/skills/sentry-observability/scripts/check-sentry-setup.mjs"
      if root="$(root_with "$file" package.json)" && grep -q '"@sentry/' "$root/package.json" 2>/dev/null && [ -f "$sentry_check" ]; then
        out="$(node "$sentry_check" --root "$root" "$file" 2>&1)" || failed="$failed
Sentry guard failed for $file (keep DSN/tokens in env, sendDefaultPii false, beforeSend scrubber, SDK only in adapters/entry files):
$(printf '%s\n' "$out" | head -20)"
      fi ;;
    esac
    [ -z "$failed" ] && exit 0
    block "After editing $file (do not weaken the rules; fix the code):
$failed"
    ;;
  stop)
    failed=""
    if [ -s "$projects" ]; then
      while IFS= read -r root; do
        [ -d "$root" ] || continue
        out="$(check_arch "$root")" || failed="$failed
== architecture: $root
$out"
      done < "$projects"
    fi
    if [ -s "$design_files" ]; then
      while IFS= read -r f; do
        out="$(check_design "$f")" || failed="$failed
== design: $f
$out"
      done < "$design_files"
    fi
    # implement-plan execution records touched in the last 24h under the current directory.
    # Strict (blocking) only for the feature being worked on: a record with an unfinished task, or the record
    # with the most recent check run when that run is newer than the HEAD commit (finished work is committed). Other finished records that went stale because later features changed
    # code are reported as a warning; they are re-verified once a day with `execution.py sweep`.
    cwd="$(field .cwd)"; [ -n "$cwd" ] || cwd="$PWD"
    cwd="$(cd "$cwd" 2>/dev/null && pwd -P || printf '%s' "$cwd")"  # records store resolved paths (/var -> /private/var)
    executor="$HOME/.claude/skills/implement-plan/scripts/execution.py"
    registry="$state_dir/executions.list"
    stale_others=""
    if [ -s "$registry" ] && [ -f "$executor" ]; then
      recent=""
      while IFS= read -r rec; do
        case "$rec" in "$cwd"/*) ;; *) continue ;; esac
        [ -f "$rec" ] || continue
        [ -n "$(find "$rec" -mmin -1440 2>/dev/null)" ] || continue
        recent="$recent
$rec"
      done < "$registry"
      # 커밋된 뒤 다시 검사하지 않은 기록은 끝난 기능이다(태스크마다 커밋하는 흐름). HEAD 커밋 시각보다 최근 검사가 있는 기록만 진행 중으로 본다
      head_ts="$(git -C "$cwd" log -1 --format=%ct 2>/dev/null || echo 0)"
      active="$(printf '%s\n' "$recent" | HEAD_TS="${head_ts:-0}" python3 -c '
import json, os, sys
recs = sorted(set(l.strip() for l in sys.stdin if l.strip()))
latest, latest_at, active = None, ("", 0.0), set()
for r in recs:
    try:
        d = json.load(open(r))
    except Exception:
        active.add(r); continue
    if any(t.get("status") in ("in_progress", "needs_fix", "needs_reverification") for t in d.get("tasks", {}).values()):
        active.add(r)
    ev = d.get("evidence") or []
    # finished_at has one-second resolution; the record file mtime breaks ties between records run in the same second
    at = (max((e.get("finished_at") or "" for e in ev), default=""), os.path.getmtime(r))
    if latest is None or at > latest_at:
        latest, latest_at = r, at
from datetime import datetime
head = float(os.environ.get("HEAD_TS") or 0)
def ts(v):
    try:
        return datetime.fromisoformat(v.replace("Z", "+00:00")).timestamp()
    except Exception:
        return 0.0
if latest and ts(latest_at[0]) >= head:
    active.add(latest)
print("\n".join(sorted(active)))
' 2>/dev/null)"
      while IFS= read -r rec; do
        [ -n "$rec" ] || continue
        out="$(python3 "$executor" check "$rec" --strict-fresh 2>&1)" && continue
        if printf '%s\n' "$active" | grep -qxF "$rec"; then
          failed="$failed
== execution record: $rec (current feature: rerun its checks with execution.py run, or mark stale tasks needs_reverification)
$(printf '%s\n' "$out" | jq -r '.errors[]?' 2>/dev/null | head -20)"
        else
          stale_others="$stale_others $(basename "$rec" .execution.json)"
        fi
      done <<EOF_RECS
$(printf '%s\n' "$recent" | sort -u)
EOF_RECS
    fi
    if [ -n "$stale_others" ] && [ -z "$failed" ]; then
      rm -f "$blocks"
      jq -n --arg m "Finished features with stale evidence (re-verify at the end of the day: python3 ~/.claude/skills/implement-plan/scripts/execution.py sweep):$stale_others" '{systemMessage: $m}'
      exit 0
    fi
    if [ -z "$failed" ]; then rm -f "$blocks"; exit 0; fi
    n="$(cat "$blocks" 2>/dev/null || echo 0)"; n=$((n + 1))
    if [ "$n" -gt "$max_blocks" ]; then
      rm -f "$blocks"
      jq -n --arg m "Architecture/design/execution violations remain after $max_blocks attempts; stopping so you can decide.$failed" '{systemMessage: $m}'
      exit 0
    fi
    printf '%s' "$n" > "$blocks"
    block "Architecture/design/execution checks still fail (attempt $n/$max_blocks). Repair the violations and re-run verification before finishing; if they predate this task or need a user decision, say so explicitly in the final report.$failed"
    ;;
esac
exit 0
