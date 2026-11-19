#!/bin/bash
# Regression tests for ~/.claude/hooks/clean-architecture-reminder.sh (UserPromptSubmit). Exit 0 only when all pass.
set -u
HOOK="$HOME/.claude/hooks/clean-architecture-reminder.sh"
WORK="$(mktemp -d "$HOME/.reminder-test.XXXXXX")"; trap 'rm -rf "$WORK"' EXIT
ok=0; bad=0
t() { local name=$1 want=$2 cwd=$3 out
  out=$(printf '{"cwd":"%s","prompt":"x"}' "$cwd" | sh "$HOOK")
  if { [ "$want" = none ] && [ -z "$out" ]; } || { [ "$want" != none ] && printf '%s' "$out" | grep -q "$want"; }
  then ok=$((ok+1)); echo "OK    $name"; else bad=$((bad+1)); echo "WRONG $name -> ${out:-<none>}" | cut -c1-200; fi; }

mkdir -p "$WORK/empty" "$WORK/gitonly/.git" "$WORK/app/src" "$WORK/full"
printf '{}' > "$WORK/app/package.json"
for i in 1 2 3 4 5 6; do touch "$WORK/full/f$i.txt"; done
for i in 1 2 3; do touch "$WORK/empty-ish-$i"; done

t "empty folder -> new project"           'Possible new project' "$WORK/empty"
t "git-only folder -> new project"        'Possible new project' "$WORK/gitonly"
t "app repo -> app reminder"              'Application repository detected' "$WORK/app"
t "app subfolder -> app reminder"         'Application repository detected' "$WORK/app/src"
t "busy folder without manifest -> none"  none "$WORK/full"
mkdir -p "$WORK/projects/a" "$WORK/projects/b/.git"; printf '{}' > "$WORK/projects/a/package.json"
t "folder of projects -> none"            none "$WORK/projects"
mkdir -p "$WORK/repos/b/.git"
t "folder of git repos -> none"           none "$WORK/repos"
t "home -> none"                          none "$HOME"
t "~/.claude -> none"                     none "$HOME/.claude"
t "outside home -> none"                  none "/tmp"
t "missing folder -> none"                none "$WORK/nope"

echo "== OK=$ok WRONG=$bad"; [ "$bad" -eq 0 ]
