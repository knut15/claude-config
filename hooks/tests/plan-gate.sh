#!/bin/bash
# Regression tests for ~/.claude/hooks/plan_gate.py (PreToolUse plan gate). Exit 0 only when all pass.
set -u
GATE="$HOME/.claude/hooks/plan_gate.py"
EXEC="$HOME/.claude/skills/implement-plan/scripts/execution.py"
FIX="$HOME/.claude/skills/implement-plan/tests/fixture"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
export TMPDIR="$WORK/tmp"; mkdir -p "$TMPDIR"; export PYTHONDONTWRITEBYTECODE=1
R="$WORK/app"; cp -R "$FIX" "$R"; printf '{"name":"app"}\n' > "$R/package.json"
for i in 1 2 3 4; do printf 'export const v%s = 1\n' $i > "$R/src/m$i.ts"; done
git -C "$R" init -q && git -C "$R" add -A && git -C "$R" -c user.email=t@t -c user.name=t commit -qm init
ok=0; bad=0
lines() { python3 -c "print('\n'.join('line %d' % i for i in range($1)))"; }
payload() { # tool file old new  -> JSON
  python3 -c 'import json,sys; t,f,o,n=sys.argv[1:5]; i={"file_path":f}
if t=="Write": i["content"]=n
elif t=="MultiEdit": i["edits"]=[{"old_string":o,"new_string":n},{"old_string":o,"new_string":n}]
else: i.update(old_string=o,new_string=n)
print(json.dumps({"tool_name":t,"tool_input":i,"cwd":sys.argv[5]}))' "$@"; }
t() { local name=$1 want=$2; shift 2; local out; out=$(payload "$@" "$R" | python3 "$GATE")
  if { [ "$want" = allow ] && ! printf '%s' "$out" | grep -q '"deny"'; } || { [ "$want" != allow ] && printf '%s' "$out" | grep -q '"deny"' && printf '%s' "$out" | grep -Eq -- "$want"; }
  then ok=$((ok+1)); echo "OK    $name"; else bad=$((bad+1)); echo "WRONG $name -> ${out:-<allow>}" | cut -c1-300; fi; }

t "outside app repo"                 allow Edit "$WORK/notes.ts" a "$(lines 80)"
t "docs file in app repo"            allow Write "$R/docs/plans/x.md" "" "$(lines 200)"
t "node_modules file"                allow Edit "$R/node_modules/x/index.js" a "$(lines 80)"
t "~/.claude file"                   allow Edit "$HOME/.claude/hooks/x.py" a "$(lines 80)"
t "small fix on tracked file"        allow Edit "$R/src/cart.py" "    return cart" "    return dict(cart)"
t "large edit without plan"          'needs an active plan' Edit "$R/src/cart.py" "    return cart" "$(lines 40)"
t "new source file without plan"     'new/untracked file' Write "$R/src/new_feature.ts" "" "export const x = 1"
t "MultiEdit sums both edits"        'needs an active plan' MultiEdit "$R/src/cart.py" "a" "$(lines 16)"
lines 25 >> "$R/src/m1.ts"
t "accumulated changes over limit"   'needs an active plan' Edit "$R/src/cart.py" "a" "$(lines 8)"
git -C "$R" checkout -q -- src/m1.ts
echo "x" >> "$R/src/m1.ts"; echo "x" >> "$R/src/m2.ts"; echo "x" >> "$R/src/m3.ts"
t "fourth changed file over limit"   'across 4 source files' Edit "$R/src/m4.ts" "v4" "v5"
git -C "$R" checkout -q -- src
t "user switch file is protected"    'user.s switch' Write "$R/.claude/plan-gate.off" "" "off"
mkdir -p "$R/.claude"; touch "$R/.claude/plan-gate.off"
t "user switched gate off"           allow Edit "$R/src/cart.py" "    return cart" "$(lines 40)"
rm "$R/.claude/plan-gate.off"
( cd "$R" && python3 "$EXEC" init docs/plans/cart.execution.json --manifest docs/plans/cart.tasks.json >/dev/null )
t "record without in_progress task"  'no task is in_progress' Edit "$R/src/cart.py" "    return cart" "$(lines 40)"
( cd "$R" && python3 "$EXEC" status docs/plans/cart.execution.json TASK-001 in_progress >/dev/null )
t "active plan allows large edit"    allow Edit "$R/src/cart.py" "    return cart" "$(lines 40)"
t "active plan allows new file"      allow Write "$R/src/new_feature.ts" "" "export const x = 1"
# Planned work in the main session goes through the coordinator skill (coordinator_gate.py reads the transcript).
NOCO="$WORK/no-coordinator.jsonl"; WITHCO="$WORK/with-coordinator.jsonl"
printf '%s\n' '{"type":"user","uuid":"u1","message":{"role":"user","content":"장바구니 기능 추가해줘"}}' > "$NOCO"
printf '%s\n' '{"type":"user","uuid":"u1","message":{"role":"user","content":[{"type":"text","text":"Base directory for this skill: /Users/x/.claude/skills/coordinator\n\n# 코디네이터\n"}]}}' > "$WITHCO"
tx() { # like t, with session and transcript (and optional extra hook-input fields) added to the hook input
  local name=$1 want=$2 sid=$3 tr=$4 extra=$5; shift 5; local out
  out=$(payload "$@" "$R" | python3 -c 'import json,sys; d=json.load(sys.stdin); d.update(session_id=sys.argv[1], transcript_path=sys.argv[2]); d.update(json.loads(sys.argv[3])); print(json.dumps(d))' "$sid" "$tr" "$extra" | python3 "$GATE")
  if { [ "$want" = allow ] && ! printf '%s' "$out" | grep -q '"deny"'; } || { [ "$want" != allow ] && printf '%s' "$out" | grep -q '"deny"' && printf '%s' "$out" | grep -Eq -- "$want"; }
  then ok=$((ok+1)); echo "OK    $name"; else bad=$((bad+1)); echo "WRONG $name -> ${out:-<allow>}" | cut -c1-300; fi; }
tx "planned edit without the coordinator"   'starts with the coordinator skill' pg1 "$NOCO" '{}' Edit "$R/src/cart.py" "    return cart" "$(lines 40)"
tx "planned edit after the coordinator"     allow pg2 "$WITHCO" '{}' Edit "$R/src/cart.py" "    return cart" "$(lines 40)"
tx "a worker's planned edit is not asked"   allow pg3 "$NOCO" '{"agent_id":"a1","agent_type":"implementer"}' Edit "$R/src/cart.py" "    return cart" "$(lines 40)"
tx "small fix needs no coordinator"         allow pg4 "$NOCO" '{}' Edit "$R/src/cart.py" "    return cart" "    return dict(cart)"
tx "docs need no coordinator"               allow pg4 "$NOCO" '{}' Write "$R/docs/plans/x.md" "" "$(lines 200)"
tx "coordinator-gate.off is the user's too" 'user.s switch' pg5 "$NOCO" '{}' Write "$HOME/.claude/coordinator-gate.off" "" "off"
echo " " >> "$R/docs/plans/cart.tasks.json"
t "changed plan blocks until sync"   'plan changed since last sync' Edit "$R/src/cart.py" "    return cart" "$(lines 40)"
git -C "$R" checkout -q -- docs/plans/cart.tasks.json
# Team mode: an implementer subagent edits inside <repo>/.claude/worktrees/<id>; records stay in the main checkout.
fp() { python3 -c 'import importlib.util,sys; s=importlib.util.spec_from_file_location("e",sys.argv[1]); m=importlib.util.module_from_spec(s); s.loader.exec_module(m); print(m.fingerprint(sys.argv[2], []))' "$EXEC" "$R"; }
before=$(fp)
W="$R/.claude/worktrees/agent-test"; git -C "$R" worktree add -q "$W" -b worktree-agent-test
echo 'export const w = 1' > "$W/src/wt_only.ts"
after=$(fp)
if [ "$before" = "$after" ]; then ok=$((ok+1)); echo "OK    worktree files do not change main fingerprint"; else bad=$((bad+1)); echo "WRONG worktree changed main fingerprint"; fi
R_SAVE=$R; R=$W
t "worktree edit uses main in_progress"  allow Write "$W/src/new_in_worktree.ts" "" "export const y = 1"
tx "worktree edit is a worker's: no coordinator question" allow pg6 "$NOCO" '{}' Write "$W/src/new_in_worktree.ts" "" "export const y = 1"
( cd "$R_SAVE" && python3 "$EXEC" status docs/plans/cart.execution.json TASK-001 needs_fix >/dev/null )
t "worktree edit blocked without main task" 'main checkout .*no task is in_progress' Write "$W/src/new_in_worktree.ts" "" "export const y = 1"
# A stale copy of an active record inside a sibling worktree must not open the gate (records live in the main checkout).
B="$R_SAVE/.claude/worktrees/agent-b"; git -C "$R_SAVE" worktree add -q "$B" -b worktree-agent-b
( cd "$R_SAVE" && python3 "$EXEC" status docs/plans/cart.execution.json TASK-001 in_progress >/dev/null )
cp "$R_SAVE/docs/plans/cart.execution.json" "$B/docs/plans/cart.execution.json"
( cd "$R_SAVE" && python3 "$EXEC" status docs/plans/cart.execution.json TASK-001 needs_fix >/dev/null )
t "sibling worktree record does not count" 'no task is in_progress' Write "$W/src/new_in_worktree.ts" "" "export const y = 1"
R=$R_SAVE
t "main edit ignores worktree records"     'no task is in_progress' Write "$R/src/new_feature2.ts" "" "export const z = 1"
R=$W
git -C "$R_SAVE" worktree remove --force "$B"
R=$R_SAVE; git -C "$R" worktree remove --force "$W"
N="$WORK/nogit"; mkdir -p "$N/src"; echo '{}' > "$N/package.json"; echo 'a' > "$N/src/a.ts"
out=$(payload Edit "$N/src/a.ts" a b "$N" | python3 "$GATE")
if printf '%s' "$out" | grep -q 'not a git repository'; then ok=$((ok+1)); echo "OK    non-git repo needs plan"; else bad=$((bad+1)); echo "WRONG non-git repo needs plan -> $out"; fi
out=$(printf '{"tool_name":"Edit","tool_input":{"file_path":"%s/src/cart.py"},"cwd":"%s"}' "$R" "$R" | sed 's/{"file_path"/{"bogus":1,"file_path"/' | python3 "$GATE"; echo "exit=$?")
case "$out" in *exit=0*) ok=$((ok+1)); echo "OK    malformed input does not crash";; *) bad=$((bad+1)); echo "WRONG malformed -> $out";; esac
echo "== OK=$ok WRONG=$bad"
[ "$bad" = 0 ]
