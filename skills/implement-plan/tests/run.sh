#!/bin/bash
# Regression tests for scripts/execution.py. Runs in a throwaway git copy of tests/fixture.
# Usage: bash ~/.claude/skills/implement-plan/tests/run.sh   (exit 0 only when every case passes)
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
TOOL="$HERE/../scripts/execution.py"
GUARD="$HOME/.claude/hooks/clean-architecture-guard.sh"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
export TMPDIR="$WORK/tmp"; mkdir -p "$TMPDIR"     # keep the guardrail registry isolated
export PYTHONDONTWRITEBYTECODE=1
cp -R "$HERE/fixture" "$WORK/repo"; cd "$WORK/repo" || exit 1
git init -q && git add -A && git -c user.email=t@t -c user.name=t commit -qm fixture
X() { python3 "$TOOL" "$@"; }
E=docs/plans/cart.execution.json
ok=0; bad=0
t() { local name=$1 expcode=$2 pat=$3; shift 3; local out code
  out=$("$@" 2>&1); code=$?
  if [ "$code" = "$expcode" ] && printf '%s' "$out" | grep -Eq -- "$pat"; then ok=$((ok+1)); printf 'OK    %s\n' "$name"
  else bad=$((bad+1)); printf 'WRONG %s (exit=%s, want %s /%s/)\n' "$name" "$code" "$expcode" "$pat"; printf '%s\n' "$out" | tail -6 | sed 's/^/      /'; fi; }
edit_plan() { python3 - "$1" <<'PY'
import json, sys
p = 'docs/plans/cart.tasks.json'; d = json.load(open(p)); T = {t["id"]: t for t in d["tasks"]}
exec(sys.argv[1]); json.dump(d, open(p, 'w'), ensure_ascii=False, indent=1)
PY
}

# --- basics: checks and commands come from the plan
t "init"                                   0 'Initialized .* 3 tasks'               X init $E --manifest docs/plans/cart.tasks.json
t "init twice refused"                     1 'already exists'                        X init $E --manifest docs/plans/cart.tasks.json
t "check: next = TASK-001"                 0 '"TASK-001"'                            X check $E
t "verified without evidence refused"      1 "missing required check 'unit'"         X status $E TASK-001 verified
t "run with ad-hoc command refused"        1 'run takes no command'                  X run $E TASK-001 --label unit -- true
t "require removed (plan owns checks)"     1 'require was removed'                   X require $E TASK-001 --labels lint
t "unknown label refused"                  1 'Unknown check label: other'            X run $E TASK-001 --label other
t "ambiguous run without label refused"    1 'Unknown check label: None'             X run $E TASK-001
t "run planned unit check"                 0 'PASS'                                  X run $E TASK-001 --label unit
t "unit only -> verified refused (lint)"   1 "missing required check 'lint'"         X status $E TASK-001 verified
t "run planned lint check"                 0 'PASS'                                  X run $E TASK-001 --label lint
t "all planned checks -> verified"         0 'TASK-001 -> verified'                  X status $E TASK-001 verified
t "failing check records FAIL"             1 'FAIL \(exit 1\)'                       X run $E TASK-003 --label unit
t "verified after failed run refused"      1 "latest 'unit' run failed"              X status $E TASK-003 verified
t "single-check task runs without label"   0 'PASS'                                  X run $E TASK-002
t "TASK-002 verified (dep verified)"       0 'TASK-002 -> verified'                  X status $E TASK-002 verified

# --- freshness: summaries are auto-excluded, code is not
echo "# note" >> docs/plans/cart.execution.md; echo "# r" >> docs/plans/cart.review.md; echo "# w" >> docs/plans/cart.workflow.md
t "summary md edits keep evidence fresh"   0 '"stale_verified_tasks": \[\]'          X check $E --strict-fresh
echo "# tweak" >> src/cart.py
t "code change -> warning (default)"       0 'is stale'                              X check $E
t "code change -> error (strict-fresh)"    1 "TASK-001 'lint' evidence is stale"     X check $E --strict-fresh
t "verified refused on stale evidence"     1 'evidence is stale'                     X status $E TASK-001 verified
X run $E TASK-001 --label unit >/dev/null; X run $E TASK-001 --label lint >/dev/null
t "still stale: TASK-002 not rerun"        1 "TASK-002 'unit' evidence is stale"     X check $E --strict-fresh
X run $E TASK-002 >/dev/null
t "all fresh after reruns"                 0 '"valid": true'                         X check $E --strict-fresh
echo "x=1" > src/new_untracked.py
t "untracked file -> stale"                1 'is stale'                              X check $E --strict-fresh
rm src/new_untracked.py
t "removing it -> fresh again"             0 '"valid": true'                         X check $E --strict-fresh
t "check lists excluded paths"             0 'cart.execution.md'                     X check $E

# --- failures are recorded, never hidden
echo "raise RuntimeError('broken')" >> src/cart.py
t "failure after verified -> FAIL"         1 'FAIL'                                  X run $E TASK-001 --label unit
t "...auto downgraded to needs_fix"        1 'TASK-001 is needs_fix'                 X check $E --final
t "...dependent TASK-002 flagged"          1 'TASK-002 depends on TASK-001 which is not verified' X check $E
git checkout -q -- src/cart.py
t "require_output catches 0 tests"         1 'required output not found'            X run $E TASK-003 --label zero
t "plan timeout recorded as failure"       1 'timeout after 1s'                      X run $E TASK-003 --label slow
t "pipe cannot hide failure (pipefail)"    1 'FAIL \(exit 1\)'                       X run $E TASK-003 --label pipe
t "missing command recorded as failure"    1 'FAIL \(exit 127\)'                     X run $E TASK-003 --label nocmd
t "blocked needs a note"                   1 'blocked needs --note'                  X status $E TASK-003 blocked
t "blocked with note ok"                   0 'TASK-003 -> blocked'                   X status $E TASK-003 blocked --note '쿠폰 정책 결정 필요: 기획 확인'
python3 -c "import json;p='$E';d=json.load(open(p));d['tasks']['TASK-003']['status']='verified';json.dump(d,open(p,'w'))"
t "hand-edited verified caught by check"   1 'TASK-003 latest .* run failed'         X check $E
python3 -c "import json;p='$E';d=json.load(open(p));d['tasks']['TASK-003']['status']='blocked';json.dump(d,open(p,'w'))"
X run $E TASK-001 --label unit >/dev/null; X run $E TASK-001 --label lint >/dev/null; X status $E TASK-001 verified >/dev/null

# --- weakening checks requires a plan change that passes the validator
cp docs/plans/cart.tasks.json "$WORK/plan.bak"
edit_plan 'T["TASK-001"]["checks"][0]["command"] = "true"'
t "plan changed -> check error"            1 'Plan manifest changed'                 X check $E
t "sync refuses no-op command"             1 'cannot fail or does not test anything' X sync $E
edit_plan 'T["TASK-001"]["checks"][0]["command"] = "python3 -m unittest tests.test_cart || true"'
t "sync refuses failure-masking command"   1 'hides failures'                        X sync $E
edit_plan 'T["TASK-001"]["checks"] = []'
t "sync refuses empty checks"              1 'must be a non-empty array'             X sync $E
cp "$WORK/plan.bak" docs/plans/cart.tasks.json
edit_plan 'T["TASK-002"]["completion_criteria"] = ["수량 0 이하이면 항목을 제거한다"]'
t "valid plan change syncs"                0 'changed TASK-002'                      X sync $E
t "...TASK-002 needs_reverification"       0 '"needs_reverification": 1'            X check $E
t "...old evidence cannot re-verify"       1 'task definition changed'               X status $E TASK-002 verified
X run $E TASK-002 >/dev/null
t "...rerun then verified"                 0 'TASK-002 -> verified'                  X status $E TASK-002 verified
t "final with blocked task fails"          1 'TASK-003 is blocked, not verified'     X check $E --final
t "final scoped to done tasks passes"      0 '"valid": true'                         X check $E --final --scope TASK-001 TASK-002

# --- exclusions are exact files only
t "--exclude directory refused"            1 'exact files only'                      X init docs/plans/x.execution.json --manifest docs/plans/cart.tasks.json --exclude src
t "--exclude trailing slash refused"       1 'exact files only'                      X init docs/plans/x.execution.json --manifest docs/plans/cart.tasks.json --exclude reports/
t "--exclude exact file accepted"          0 'Initialized'                           X init docs/plans/x.execution.json --manifest docs/plans/cart.tasks.json --exclude docs/notes.txt
t "...and listed by check"                 0 'docs/notes.txt'                        X check docs/plans/x.execution.json

# --- invalid or legacy plans
cp docs/plans/cart.tasks.json "$WORK/v3.json"
edit_plan 'T["TASK-001"]["checks"][0]["command"] = "echo ok"'
t "init refuses invalid plan"              1 'Plan is invalid'                       X init docs/plans/y.execution.json --manifest docs/plans/cart.tasks.json
cp "$WORK/v3.json" docs/plans/cart.tasks.json
python3 -c "import json;p='docs/plans/cart.tasks.json';d=json.load(open(p));d['version']=2;[t.pop('checks') for t in d['tasks']];json.dump(d,open('docs/plans/v2.tasks.json','w'),ensure_ascii=False)"
t "v2 plan: init warns about checks"       0 'no tasks\[\]\.checks'                  X init docs/plans/v2.execution.json --manifest docs/plans/v2.tasks.json
t "v2 plan: run refused"                   1 'no executable checks in the plan'      X run docs/plans/v2.execution.json TASK-001
t "v2 plan: verified refused"              1 'no executable checks in the plan'      X status docs/plans/v2.execution.json TASK-001 verified
python3 -c "import json;p='$E';d=json.load(open(p));d['workspace']['exclusion_policy']='explicit-files-v2';d['tasks']['TASK-001']['required_labels']=['lint'];json.dump(d,open(p,'w'))"
t "legacy record: sync migrates"           0 'migrated exclusions'                   X sync $E
t "...verified tasks need reverification" 0 '"needs_reverification": 2'             X check $E

# --- Stop guardrail integration
X run $E TASK-001 --label unit >/dev/null; X run $E TASK-001 --label lint >/dev/null; X status $E TASK-001 verified >/dev/null
echo "# tweak" >> src/cart.py
t "Stop hook blocks on stale evidence"     0 '"decision": "block"'                   sh -c "printf '{\"session_id\":\"t1\",\"cwd\":\"%s\"}' '$PWD' | sh '$GUARD' stop"
git checkout -q -- src/cart.py
t "Stop hook allows fresh evidence"        0 '^clean$'                               sh -c "out=\$(printf '{\"session_id\":\"t2\",\"cwd\":\"%s\"}' '$PWD' | sh '$GUARD' stop); [ -z \"\$out\" ] && echo clean || echo \"\$out\""

# --- a v3 record (same stored exclusions) stays valid under v4; sync only relabels it
python3 - "$E" <<'PY'
import json, sys; p = sys.argv[1]; d = json.load(open(p)); d["workspace"]["exclusion_policy"] = "explicit-files-v3"; json.dump(d, open(p, "w"), indent=1)
PY
t "v3 record stays fresh (no forced rerun)" 0 '"stale_verified_tasks": \[\]'           X check $E --strict-fresh
counts() { X check $E | python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin)["status_counts"], sort_keys=True))'; }
BEFORE=$(counts)
t "v3 sync relabels and keeps evidence"     0 'compatible; evidence kept'              X sync $E
t "...statuses unchanged by relabel"        0 'same'                                   sh -c "[ '$BEFORE' = \"\$(python3 '$TOOL' check $E | python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin)[\"status_counts\"], sort_keys=True))')\" ] && echo same || echo changed"
t "...still fresh after relabel"            0 '"stale_verified_tasks": \[\]'           X check $E --strict-fresh

# --- two workflows in one repo must not stale each other (sibling records are excluded by content, not by name)
E2=docs/plans/second.execution.json
t "second record init (same plan)"        0 'Initialized'                            X init $E2 --manifest docs/plans/cart.tasks.json
t "second record run writes its JSON/logs" 0 'PASS'                                  X run $E2 TASK-001 --label unit
echo "# s" >> docs/plans/second.execution.md
t "first record stays fresh"              0 '"stale_verified_tasks": \[\]'           X check $E --strict-fresh
t "check lists sibling record paths"      0 'second.execution.json'                  X check $E
mkdir -p src/data && echo '{"name": "not a record"}' > src/data/fake.execution.json
t "look-alike product file still counts"  1 'stale'                                  X check $E --strict-fresh
rm -rf src/data

# --- committing unchanged content keeps evidence fresh (fingerprint is content, not the commit id)
git add -A && git -c user.email=t@t -c user.name=t commit -qm "task done"
t "commit without content change -> fresh" 0 '"stale_verified_tasks": \[\]'           X check $E --strict-fresh
echo "# after commit" >> src/cart.py
t "edit after commit -> stale"            1 'is stale'                               X check $E --strict-fresh
git checkout -q -- src/cart.py
t "revert edit -> fresh again"            0 '"valid": true'                          X check $E --strict-fresh

# --- Stop hook is strict only for the current feature; other finished records only warn (daily sweep re-verifies them)
X run $E TASK-001 --label unit >/dev/null; X run $E TASK-001 --label lint >/dev/null; X status $E TASK-001 verified >/dev/null
X run $E TASK-002 >/dev/null; X status $E TASK-002 verified >/dev/null   # E is a finished feature (TASK-003 never started)
X run $E2 TASK-001 --label unit >/dev/null; X run $E2 TASK-001 --label lint >/dev/null; X status $E2 TASK-001 verified >/dev/null
echo "# other feature change" >> src/cart.py
X run $E2 TASK-001 --label unit >/dev/null; X run $E2 TASK-001 --label lint >/dev/null   # the current feature re-runs its own checks
t "stale finished record (not current) -> warning, no block" 0 'systemMessage.*sweep' sh -c "printf '{\"session_id\":\"t3\",\"cwd\":\"%s\"}' '$PWD' | sh '$GUARD' stop | grep -v decision"
X run $E TASK-002 >/dev/null
t "record with the latest run is current -> block" 0 '"decision": "block"'       sh -c "printf '{\"session_id\":\"t4\",\"cwd\":\"%s\"}' '$PWD' | sh '$GUARD' stop"
sleep 1; git add -A && git -c user.email=t@t -c user.name=t commit -qm "small fix after feature"; echo "# small fix" >> src/cart.py
t "latest run older than HEAD commit -> finished, warning only" 0 'systemMessage.*sweep' sh -c "printf '{\"session_id\":\"t6\",\"cwd\":\"%s\"}' '$PWD' | sh '$GUARD' stop | grep -v decision"
git checkout -q -- src/cart.py

# --- sweep: daily re-verification of every record; identical command on identical content runs once
t "sweep reruns verified tasks (TASK-003 pending -> not final)" 1 'distinct commands run' X sweep
t "...sweep reused results across records" 0 'reused'                             sh -c "grep -o reused_from $E2 | head -1"
t "...first record fresh after sweep"      0 '"stale_verified_tasks": \[\]'      X check $E --strict-fresh
t "...second record fresh after sweep"     0 '"valid": true'                      X check $E2 --strict-fresh
t "...stop hook clean after sweep"         0 '^clean$'                             sh -c "out=\$(printf '{\"session_id\":\"t5\",\"cwd\":\"%s\"}' '$PWD' | sh '$GUARD' stop); [ -z \"\$out\" ] && echo clean || echo \"\$out\""

# --- run cache: a command that already passed on byte-identical content is not run again (failures always rerun)
E3=docs/plans/cache.execution.json
X init $E3 --manifest docs/plans/cart.tasks.json >/dev/null
t "run reuses a pass from a sibling record" 0 'PASS \(reused: (cart|second)\.execution\.json, ran 20[0-9-]+T' X run $E3 TASK-001 --label lint
t "--no-cache runs the command"            0 'PASS$'                                X run $E3 TASK-001 --label lint --no-cache
t "...the next run reuses its own pass"    0 'PASS \(reused: cache\.execution\.json, ran 20[0-9-]+T' X run $E3 TASK-001 --label lint
t "...the reuse keeps the real run's log and time" 0 '^cache.execution.json 0002-TASK-001.log True$' python3 -c "import json,os; d=json.load(open('$E3')); e=[x for x in d['evidence'] if (x['task'],x['label'])==('TASK-001','lint')][0]; print(e['reused_from'], os.path.basename(e['log']), e['ran_at'] <= e['finished_at'])"
echo "# cache tweak" >> src/cart.py
t "content change -> runs again"           0 'PASS$'                                X run $E3 TASK-001 --label lint
t "a failure is never reused (first)"      1 'FAIL \(exit 1\)'                      X run $E3 TASK-003 --label unit
t "a failure is never reused (again)"      1 'FAIL \(exit 1\)'                      X run $E3 TASK-003 --label unit
git checkout -q -- src/cart.py
# --- records stay small: one evidence per (task, label); older runs survive as counters; their logs are removed
ev() { python3 -c "import json,sys; d=json.load(open('$E3')); e=[x for x in d['evidence'] if (x['task'],x['label'])==(sys.argv[1],sys.argv[2])]; print(len(e), e[0]['id'], e[0].get('runs'), e[0].get('failed_runs'))" "$@"; }
t "one evidence per check, real runs counted" 0 '^1 4 2 0$'                         ev TASK-001 lint
t "failed runs are counted, not hidden"    0 '^1 6 2 2$'                            ev TASK-003 unit
t "logs of dropped evidence are removed"   0 '^0004-TASK-001.log 0006-TASK-003.log$' sh -c "ls docs/plans/cache.execution.logs | tr '\n' ' ' | sed 's/ $//'"
t "ids keep counting after dropping"       0 'evidence #7 '                         X run $E3 TASK-001 --label unit
# a pass is not reused once the same command failed on the same content: the hash does not see the environment
mkdir -p "$WORK/fakepy" && printf 'import sys\nprint("environment broken")\nsys.exit(1)\n' > "$WORK/fakepy/unittest.py"
t "environment failure on unchanged content" 1 'FAIL \(exit 1'                      env PYTHONPATH="$WORK/fakepy" python3 "$TOOL" run $E3 TASK-001 --label unit --no-cache
t "...then a pass on that content is not reused" 0 'PASS$'                          X run $E3 TASK-001 --label unit
t "...reuse resumes once it passed again"  0 'PASS \(reused: '                      X run $E3 TASK-001 --label unit

# --- scope: a task with `touches` goes stale only when those files change; a kind "ui" task needs no checks;
#     a last task (no task with checks depends on it: full suite and build) goes stale on any change, whatever
#     its touches; a screen-only task hung after it does not take that role away
python3 - <<'PY'
import json
d = json.load(open('docs/plans/cart.tasks.json')); T = {t["id"]: t for t in d["tasks"]}
T["TASK-001"]["touches"] = ["src/cart.py", "tests/test_cart.py"]
T["TASK-002"]["touches"] = ["./tests/Test_Qty.py", "src/qty/**"]
T["TASK-003"].update(kind="ui", checks=[], touches=["src/ui/**"])
d["tasks"].append({"id": "TASK-004", "title": "전체 테스트 실행", "requirements": ["REQ-001"], "acceptance_criteria": ["AC-001"],
                   "depends_on": ["TASK-002"], "completion_criteria": ["전체 테스트가 모두 통과"],
                   "verification": ["장바구니와 수량 테스트 전체 통과"], "touches": ["src/cart.py"],
                   "checks": [{"label": "full", "command": "python3 -m unittest tests.test_cart tests.test_qty",
                               "require_output": "Ran [1-9][0-9]* tests?"}]})
d["tasks"].append({"id": "TASK-005", "title": "결과 화면 다듬기", "requirements": ["REQ-001"], "acceptance_criteria": [],
                   "depends_on": ["TASK-004"], "completion_criteria": ["결과 화면 여백이 맞다"],
                   "verification": ["화면만 바뀌어 검증하지 않음"], "kind": "ui", "touches": ["src/ui2/**"], "checks": []})
json.dump(d, open('docs/plans/scoped.tasks.json', 'w'), ensure_ascii=False, indent=1)
PY
E4=docs/plans/scoped.execution.json
t "init: plan with touches, ui and last task" 0 'Initialized .* 5 tasks \(all pending\)\.$' X init $E4 --manifest docs/plans/scoped.tasks.json
X run $E4 TASK-001 --label unit >/dev/null; X run $E4 TASK-001 --label lint >/dev/null
t "scoped task verified"                   0 'TASK-001 -> verified'                 X status $E4 TASK-001 verified
X run $E4 TASK-002 >/dev/null; X status $E4 TASK-002 verified >/dev/null
mkdir -p src/ui && echo "x = 1" > src/ui/banner.py && echo "# unrelated" >> docs/prd-notes.md
t "edit outside touches keeps evidence fresh" 0 '"stale_verified_tasks": \[\]'      X check $E4 --strict-fresh
t "ui task has nothing to run"             1 'nothing to run'                       X run $E4 TASK-003
t "ui task verified without evidence"      0 'TASK-003 -> verified'                 X status $E4 TASK-003 verified
X run $E4 TASK-004 >/dev/null
t "last task verified"                     0 'TASK-004 -> verified'                 X status $E4 TASK-004 verified
t "screen-only task after the last task"   0 'TASK-005 -> verified'                 X status $E4 TASK-005 verified
t "final passes with a ui task"            0 '"valid": true'                        X check $E4 --final
echo "# scoped tweak" >> tests/test_qty.py
t "edit inside touches -> that task is stale" 1 "TASK-002 'unit' evidence is stale: files in its touches" X check $E4 --strict-fresh
t "...and the last task, not the others"   0 "^\['TASK-002', 'TASK-004'\]$"         sh -c "python3 '$TOOL' check $E4 | python3 -c 'import json,sys; print(json.load(sys.stdin)[\"stale_verified_tasks\"])'"
t "last task: change outside its touches -> final fails" 1 "TASK-004 'full' evidence is stale: workspace changed" X check $E4 --final
t "dependent of a fresh task still verifies" 0 'TASK-003 -> verified'               X status $E4 TASK-003 verified
X run $E4 TASK-002 >/dev/null; X run $E4 TASK-004 >/dev/null
t "rerunning that task and the last -> all fresh" 0 '"valid": true'                 X check $E4 --strict-fresh
python3 - <<'PY'
import json
p = 'docs/plans/scoped.tasks.json'; d = json.load(open(p)); T = {t["id"]: t for t in d["tasks"]}
T["TASK-003"].pop("kind"); json.dump(d, open(p, 'w'), ensure_ascii=False, indent=1)
PY
t "dropping kind ui without checks is refused" 1 'must be a non-empty array'        X sync $E4
git checkout -q -- tests/test_qty.py; rm -rf src/ui docs/prd-notes.md

# --- a reuse never points at evidence that is gone: it records the holding record and when the command really ran
python3 - <<'PY'
import json
d = json.load(open('docs/plans/cart.tasks.json')); T = {t["id"]: t for t in d["tasks"]}
lint = {"label": "lint", "command": "python3 -m py_compile src/cart.py src/__init__.py"}  # a command no other record runs
for tid in T:
    T[tid]["checks"] = [dict(lint)]
json.dump(d, open('docs/plans/chain.tasks.json', 'w'), ensure_ascii=False, indent=1)
PY
E5=docs/plans/chain.execution.json
X init $E5 --manifest docs/plans/chain.tasks.json >/dev/null
X run $E5 TASK-001 --no-cache >/dev/null                      # the real run
X run $E5 TASK-002 >/dev/null                                 # reused from TASK-001
echo "# chain tweak" >> src/cart.py; X run $E5 TASK-001 >/dev/null; git checkout -q -- src/cart.py   # TASK-001's evidence moves on
t "reuse through a reused result"          0 'PASS \(reused: chain\.execution\.json, ran 20' X run $E5 TASK-003
t "...names no evidence id, keeps the real run time" 0 '^True True True$' python3 -c "
import json; d = json.load(open('$E5')); E = {e['task']: e for e in d['evidence']}
two, three = E['TASK-002'], E['TASK-003']
print(all('#' not in e['reused_from'] for e in (two, three)), two['ran_at'] == three['ran_at'], two['ran_at'] <= two['finished_at'])"

# --- changing a task's grade (which model does it) does not touch its evidence
X run $E5 TASK-001 >/dev/null
t "chain task verified before the grade change" 0 'TASK-001 -> verified'            X status $E5 TASK-001 verified
python3 - <<'PY'
import json
p = 'docs/plans/chain.tasks.json'; d = json.load(open(p)); d["tasks"][0]["grade"] = "A"; json.dump(d, open(p, 'w'), ensure_ascii=False, indent=1)
PY
t "grade change syncs without task changes" 0 'Synced with plan: no task changes'    X sync $E5
t "...and the task stays verified and fresh" 0 "^1 \[\]$"                          sh -c "python3 '$TOOL' check $E5 --strict-fresh | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d[\"status_counts\"][\"verified\"], d[\"stale_verified_tasks\"])'"

echo "== OK=$ok WRONG=$bad"
[ "$bad" = 0 ]
