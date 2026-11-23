#!/bin/bash
# Regression tests for scripts/coordinator.py (grade table and Codex runner). A fake `codex` stands in for the CLI.
# Usage: bash ~/.claude/skills/coordinator/tests/run.sh   (exit 0 only when every case passes)
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
TOOL="$HERE/../scripts/coordinator.py"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
export PYTHONDONTWRITEBYTECODE=1
X() { python3 "$TOOL" "$@"; }
ok=0; bad=0
t() { local name=$1 expcode=$2 pat=$3; shift 3; local out code
  out=$("$@" 2>&1); code=$?
  if [ "$code" = "$expcode" ] && printf '%s' "$out" | grep -Eq -- "$pat"; then ok=$((ok+1)); printf 'OK    %s\n' "$name"
  else bad=$((bad+1)); printf 'WRONG %s (exit=%s, want %s /%s/)\n' "$name" "$code" "$expcode" "$pat"; printf '%s\n' "$out" | tail -6 | sed 's/^/      /'; fi; }

# A Codex home whose model cache lists the models the shipped table names.
export CODEX_HOME="$WORK/codex-home"; mkdir -p "$CODEX_HOME"
cat > "$CODEX_HOME/models_cache.json" <<'JSON'
{"models": [
 {"slug": "gpt-6.2-astra", "supported_reasoning_levels": [{"effort": "low"}, {"effort": "medium"}, {"effort": "high"}, {"effort": "xhigh"}, {"effort": "max"}]},
 {"slug": "gpt-6.2-sol", "supported_reasoning_levels": [{"effort": "low"}, {"effort": "medium"}, {"effort": "high"}]},
 {"slug": "gpt-6-luna", "supported_reasoning_levels": [{"effort": "medium"}, {"effort": "high"}]}]}
JSON

# A fake codex: records what it was given, writes the report, and edits a file when allowed to write.
FAKE="$WORK/fake-bin"; mkdir -p "$FAKE"; export FAKE_DIR="$WORK/fake-out"; mkdir -p "$FAKE_DIR"
cat > "$FAKE/codex" <<'SH'
#!/bin/bash
printf '%s\n' "$@" > "$FAKE_DIR/argv"; cat > "$FAKE_DIR/stdin"
out=""; dir=""; mode=""
while [ $# -gt 0 ]; do case "$1" in -o) out=$2; shift;; -C) dir=$2; shift;; -s) mode=$2; shift;; esac; shift; done
[ -n "${FAKE_SLEEP-}" ] && sleep "$FAKE_SLEEP"
[ "${FAKE_NO_REPORT-}" = 1 ] || echo "report from fake codex" > "$out"
if [ "$mode" = workspace-write ]; then mkdir -p "$dir/src" && echo "export const coupon = 1" > "$dir/src/coupon.ts"; fi
exit "${FAKE_EXIT-0}"
SH
chmod +x "$FAKE/codex"
WITH_CODEX="$FAKE:/usr/bin:/bin"; NO_CODEX="/usr/bin:/bin"
C() { PATH="$WITH_CODEX" python3 "$TOOL" "$@"; }

R="$WORK/repo"; mkdir -p "$R/src"; echo "export const cart = 1" > "$R/src/cart.ts"; printf '.claude/worktrees/\n' > "$R/.gitignore"
git -C "$R" init -q && git -C "$R" add -A && git -C "$R" -c user.email=t@t -c user.name=t commit -qm "chore: init"
git -C "$R" config user.email t@t; git -C "$R" config user.name t
echo "TASK-003 쿠폰 할인을 구현한다. touches: src/coupon.ts" > "$WORK/brief.md"

# --- the grade table
t "shipped table is valid"                 0 '"valid": true'                         X check
t "table prints every grade"               0 '^D  '                                  X table
t "grade A default"                        0 '"engine": "claude", "model": "fable", "effort": "xhigh", "grade": "A"' X pick --grade A
t "grade C for codex"                      0 '"model": "gpt-6.2-sol", "effort": "high"' X pick --grade C --engine codex
t "grade C for claude is its first claude candidate" 0 '"model": "opus", "effort": "high"' X pick --grade C --engine claude
t "work kind resolves to its grade"        0 '"effort": "high", "grade": "B"'        X pick --work review
t "grade D for codex"                      0 '"model": "gpt-6-luna"'                 X pick --grade D --engine codex
t "unknown grade refused"                  1 'Grade must be one of'                  X pick --grade Z
t "unknown work refused"                   1 'Unknown kind of work'                  X pick --work nope
mkdir -p "$R/.claude"
edit() { python3 - "$1" "$R/.claude/grades.json" "$HERE/../grades.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[3])); G = d["grades"]; exec(sys.argv[1]); json.dump(d, open(sys.argv[2], "w"), ensure_ascii=False)
PY
}
edit 'G["C"]["candidates"].reverse()'
t "project table overrides the shared one" 0 '"model": "sonnet"'                     X pick --grade C --root "$R"
t "...and is the one reported"             0 'repo/.claude/grades.json'              X check --root "$R"
edit 'G["C"]["candidates"][0]["engine"] = "gemini"'
t "unknown engine rejected"                1 'engine must be claude or codex'        X check --root "$R"
edit 'G["A"]["candidates"][0]["model"] = "claude-fable-5-2"'
t "claude model must be an alias"          1 'must be an alias'                      X check --root "$R"
edit 'G["B"]["candidates"][2]["model"] = "gpt-9"'
t "unknown codex model rejected"           1 'Codex has no model gpt-9'              X check --root "$R"
edit 'G["C"]["candidates"][1]["effort"] = "max"'
t "effort the codex model lacks rejected"  1 'gpt-6.2-sol does not support effort max' X check --root "$R"
edit 'G["A"]["candidates"][0]["effort"] = "ultra"'
t "effort unknown to claude rejected"      1 'effort ultra is not one of'            X check --root "$R"
edit 'del G["D"]'
t "missing grade rejected"                 1 'grade D needs at least one candidate'  X check --root "$R"
t "pick refuses an invalid table"          1 'The grade table is invalid'            X pick --grade A --root "$R"
rm "$R/.claude/grades.json"
t "without the model cache -> warning only" 0 'Codex model names were not checked'   env CODEX_HOME="$WORK/none" python3 "$TOOL" check

# --- Codex, read mode: in the repository, read-only sandbox, brief on stdin
t "read: runs and reports"                 0 '"ok": true'                            C codex --mode read --work review --repo "$R" --brief "$WORK/brief.md" --out "$WORK/out/review.md"
t "read: model and effort from the grade"  0 '^-m gpt-6.2-astra -c model_reasoning_effort="high" -s read-only ' sh -c "tr '\n' ' ' < '$FAKE_DIR/argv' | sed 's/^exec //'"
t "read: works in the repository itself"   0 "^$(cd "$R" && pwd -P)\$"               sh -c "awk 'p{print; exit} \$0==\"-C\"{p=1}' '$FAKE_DIR/argv'"
t "read: the brief goes in on stdin"       0 'TASK-003 쿠폰 할인'                     cat "$FAKE_DIR/stdin"
t "read: no worktree is made"              0 '^0$'                                   sh -c "git -C '$R' worktree list | grep -c codex || true"
t "read: report file written"              0 'report from fake codex'                cat "$WORK/out/review.md"

# --- Codex, write mode: fresh worktree, workspace-write sandbox, result committed on its own branch
OUT=$(C codex --mode write --grade C --task TASK-003 --repo "$R" --brief "$WORK/brief.md" --out "$WORK/out/task3.md" --commit-message "feat: coupon TASK-003 정률 할인")
J() { printf '%s' "$OUT" | python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }
t "write: ok with a commit"                0 '^True [0-9a-f]{7,}$'                   J 'd["ok"], d["commit"]'
t "write: changed files listed"            0 "^\['src/coupon.ts'\]$"                 J 'd["changed"]'
t "write: its own worktree and branch"     0 '/\.claude/worktrees/codex-task-003-[0-9]+ worktree-codex-task-003-[0-9]+$' J 'd["worktree"], d["branch"]'
t "write: sandbox is workspace-write there" 0 '\.claude/worktrees/codex-task-003-'   sh -c "grep -A1 -x -- '-C' '$FAKE_DIR/argv' | tail -1; grep -x 'workspace-write' '$FAKE_DIR/argv' >/dev/null"
t "write: commit message is the given one" 0 '^feat: coupon TASK-003 정률 할인$'       git -C "$R" log -1 --format=%s "$(J 'd["branch"]')"
t "write: main checkout untouched"         0 '^clean$'                               sh -c "[ ! -e '$R/src/coupon.ts' ] && [ -z \"\$(git -C '$R' status --porcelain)\" ] && echo clean"
t "write: explicit model and effort"       0 '^-m gpt-6-luna -c model_reasoning_effort="medium" ' sh -c "PATH='$WITH_CODEX' python3 '$TOOL' codex --mode write --model gpt-6-luna --effort medium --task t --repo '$R' --brief '$WORK/brief.md' --out '$WORK/out/x.md' >/dev/null; tr '\n' ' ' < '$FAKE_DIR/argv' | sed 's/^exec //'"
t "write: prepare failure stops the run"   1 'prepare command failed'                C codex --mode write --grade C --task prep --repo "$R" --brief "$WORK/brief.md" --out "$WORK/out/p.md" --prepare "exit 7"
t "write: prepare runs in the worktree"    0 '"ok": true'                            C codex --mode write --grade C --task prep2 --repo "$R" --brief "$WORK/brief.md" --out "$WORK/out/p2.md" --prepare "test -f src/cart.ts && test ! -f src/coupon.ts"
mkdir -p "$WORK/plain"
t "write: needs a git repository"          1 'needs a git repository with at least one commit' C codex --mode write --grade C --repo "$WORK/plain" --brief "$WORK/brief.md" --out "$WORK/out/n.md"

# --- failures are reported as failures
t "codex missing -> exit 3, use Claude"    3 'Codex CLI not found'                   env PATH="$NO_CODEX" python3 "$TOOL" codex --mode read --grade B --repo "$R" --brief "$WORK/brief.md" --out "$WORK/out/m.md"
t "codex exit code is carried"             1 '"exit_code": 4'                        env FAKE_EXIT=4 PATH="$WITH_CODEX" python3 "$TOOL" codex --mode read --grade B --repo "$R" --brief "$WORK/brief.md" --out "$WORK/out/e.md"
t "no report -> not ok"                    1 'finished without writing its report'   env FAKE_NO_REPORT=1 PATH="$WITH_CODEX" python3 "$TOOL" codex --mode read --grade B --repo "$R" --brief "$WORK/brief.md" --out "$WORK/out/r.md"
echo "old report" > "$WORK/out/stale.md"
t "an earlier report does not count"       1 'finished without writing its report'   env FAKE_NO_REPORT=1 PATH="$WITH_CODEX" python3 "$TOOL" codex --mode read --grade B --repo "$R" --brief "$WORK/brief.md" --out "$WORK/out/stale.md"
t "timeout is a failure"                   1 '"timed_out": true'                     env FAKE_SLEEP=3 PATH="$WITH_CODEX" python3 "$TOOL" codex --mode read --grade B --repo "$R" --brief "$WORK/brief.md" --out "$WORK/out/t.md" --timeout 1
: > "$WORK/empty.md"
t "empty brief refused"                    1 'The brief is empty'                    C codex --mode read --grade B --repo "$R" --brief "$WORK/empty.md" --out "$WORK/out/b.md"
t "model without effort refused"           1 'go together'                           C codex --mode read --model gpt-6-luna --repo "$R" --brief "$WORK/brief.md" --out "$WORK/out/g.md"
t "a grade with no codex candidate"        1 'has no codex candidate'                sh -c "mkdir -p '$R/.claude' && python3 -c \"import json; d=json.load(open('$HERE/../grades.json')); d['grades']['D']['candidates']=[c for c in d['grades']['D']['candidates'] if c['engine']=='claude']; json.dump(d, open('$R/.claude/grades.json','w'))\" && PATH='$WITH_CODEX' python3 '$TOOL' codex --mode read --grade D --repo '$R' --brief '$WORK/brief.md' --out '$WORK/out/d.md'"

echo "== OK=$ok WRONG=$bad"
[ "$bad" = 0 ]
