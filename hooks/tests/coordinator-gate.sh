#!/bin/bash
# Regression tests for ~/.claude/hooks/coordinator_gate.py (PreToolUse on Agent). Exit 0 only when all pass.
set -u
GATE="$HOME/.claude/hooks/coordinator_gate.py"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
export TMPDIR="$WORK/tmp"; mkdir -p "$TMPDIR"; export PYTHONDONTWRITEBYTECODE=1
ok=0; bad=0
# transcript <file> <row>...   rows: skill | table | text | old-table | sub-table
transcript() { python3 - "$@" <<'PY'
import json, sys
out, rows = sys.argv[1], sys.argv[2:]
table = "가벼운 차선: 파일 2개와 테스트.\n\n| 작업 | 등급 | 맡는 쪽 | 모델·추론 강도 | 기본값과 다르면 이유 |\n| --- | --- | --- | --- | --- |\n| TASK-001 | C | implementer | Sonnet · high | |\n"
make = {
    "skill": lambda n: {"type": "user", "uuid": "u%d" % n, "message": {"role": "user", "content": [{"type": "text", "text": "Base directory for this skill: /Users/x/.claude/skills/coordinator\n\n# 코디네이터\n"}]}},
    "other-skill": lambda n: {"type": "user", "uuid": "u%d" % n, "message": {"role": "user", "content": "Base directory for this skill: /Users/x/.claude/skills/product-workflow\n\n# PRD\n"}},
    "table": lambda n: {"type": "assistant", "uuid": "a%d" % n, "message": {"role": "assistant", "content": [{"type": "text", "text": table}]}},
    "text": lambda n: {"type": "assistant", "uuid": "a%d" % n, "message": {"role": "assistant", "content": [{"type": "text", "text": "가벼운 차선으로 진행합니다. 등급은 C입니다."}]}},
    "sub-table": lambda n: {"type": "assistant", "uuid": "s%d" % n, "isSidechain": True, "message": {"role": "assistant", "content": [{"type": "text", "text": table}]}},
}
with open(out, "w", encoding="utf-8") as f:
    f.write("not json\n")
    for n, kind in enumerate(rows):
        f.write(json.dumps(make[kind](n), ensure_ascii=False) + "\n")
PY
}
call() { # session transcript subagent_type [extra json fields]
  python3 -c 'import json,sys; d={"tool_name":"Agent","session_id":sys.argv[1],"transcript_path":sys.argv[2],"tool_input":{"subagent_type":sys.argv[3],"description":"x"}}; d.update(json.loads(sys.argv[4]) if len(sys.argv)>4 else {}); print(json.dumps(d))' "$@" | python3 "$GATE"; }
t() { local name=$1 want=$2; shift 2; local out; out=$(call "$@")
  if { [ "$want" = allow ] && ! printf '%s' "$out" | grep -q '"deny"'; } || { [ "$want" != allow ] && printf '%s' "$out" | grep -q '"deny"' && printf '%s' "$out" | grep -q -- "$want"; }
  then ok=$((ok+1)); echo "OK    $name"; else bad=$((bad+1)); echo "WRONG $name -> ${out:-<allow>}" | cut -c1-260; fi; }
T="$WORK/t.jsonl"

transcript "$T" text
t "no coordinator in the session"          allow s1 "$T" implementer
transcript "$T" skill text
t "coordinator, no table -> reminder"      '배정표\|assignment table' s2 "$T" implementer
t "...the reminder names the columns"      allow s2 "$T" implementer
t "...and it is given only once"           allow s2 "$T" architect
transcript "$T" skill text
t "the reminder text"                      '작업 | 등급 | 맡는 쪽' s2b "$T" reviewer
transcript "$T" skill text table
t "table shown after the invocation"       allow s3 "$T" implementer
transcript "$T" table skill text
t "a table from before the request does not count" 'once per request' s4 "$T" designer
transcript "$T" skill sub-table
t "a worker's own table does not count"    'assignment table' s5 "$T" implementer
transcript "$T" skill text
t "a sentence that mentions 등급 is not a table" 'assignment table' s6 "$T" implementer
transcript "$T" skill table skill text
t "a later request needs its own table"    'assignment table' s7 "$T" implementer
transcript "$T" other-skill text
t "another skill is not the coordinator"   allow s8 "$T" implementer
transcript "$T" skill text
t "other agents are not gated"             allow s9 "$T" Explore
t "plugin-scoped worker name is gated"     'assignment table' s10 "$T" harness:implementer
t "a worker's nested call is not gated"    allow s11 "$T" implementer '{"agent_id":"abc"}'
t "missing transcript -> allow"            allow s12 "$WORK/none.jsonl" implementer
out=$(printf '{"tool_name":"Bash","tool_input":{"command":"ls"},"session_id":"s13","transcript_path":"%s"}' "$T" | python3 "$GATE")
if [ -z "$out" ]; then ok=$((ok+1)); echo "OK    other tools pass through"; else bad=$((bad+1)); echo "WRONG other tools -> $out"; fi
out=$(printf 'not json' | python3 "$GATE"; echo "exit=$?")
case "$out" in *exit=0*) ok=$((ok+1)); echo "OK    malformed input does not crash";; *) bad=$((bad+1)); echo "WRONG malformed -> $out";; esac

# --- entry guard (--entry): product-workflow and workers need the coordinator first
ecall() { # session transcript Skill|Agent name [extra json]
  python3 -c 'import json,sys; s,t,tool,name=sys.argv[1:5]; d={"tool_name":tool,"session_id":s,"transcript_path":t,"tool_input":({"skill":name} if tool=="Skill" else {"subagent_type":name,"description":"x"})}; d.update(json.loads(sys.argv[5]) if len(sys.argv)>5 else {}); print(json.dumps(d))' "$@" | python3 "$GATE" --entry; }
e() { local name=$1 want=$2; shift 2; local out; out=$(ecall "$@")
  if { [ "$want" = allow ] && ! printf '%s' "$out" | grep -q '"deny"'; } || { [ "$want" != allow ] && printf '%s' "$out" | grep -q '"deny"' && printf '%s' "$out" | grep -q -- "$want"; }
  then ok=$((ok+1)); echo "OK    $name"; else bad=$((bad+1)); echo "WRONG $name -> ${out:-<allow>}" | cut -c1-260; fi; }
transcript "$T" text
e "product-workflow before the coordinator" 'starts with the coordinator skill' e1 "$T" Skill product-workflow
e "...the reason says how to proceed"       'Invoke the coordinator skill now' e1 "$T" Skill product-workflow
e "plugin-scoped product-workflow too"      'product-workflow was invoked directly' e2 "$T" Skill harness:product-workflow
e "a worker before the coordinator"         'implementer worker was started without it' e3 "$T" Agent implementer
e "the coordinator skill itself"            allow e4 "$T" Skill coordinator
e "single-stage skills are not gated"       allow e4 "$T" Skill write-prd
e "other agents are not gated"              allow e4 "$T" Agent Explore
e "a worker's own call is not gated"        allow e5 "$T" Skill product-workflow '{"agent_type":"implementer"}'
e "missing transcript -> allow"             allow e6 "$WORK/none.jsonl" Skill product-workflow
transcript "$T" skill text
e "product-workflow after the coordinator"  allow e7 "$T" Skill product-workflow
e "a worker after the coordinator"          allow e7 "$T" Agent architect
transcript "$T" text
e "denial 1 of 3"                           'coordinator skill' e8 "$T" Skill product-workflow
e "denial 2 of 3"                           'coordinator skill' e8 "$T" Agent reviewer
e "denial 3 of 3"                           'coordinator skill' e8 "$T" Skill product-workflow
e "then it lets go (cannot lock a session)" allow e8 "$T" Skill product-workflow
mkdir -p "$WORK/home/.claude" && : > "$WORK/home/.claude/coordinator-gate.off"
out=$(HOME="$WORK/home" ecall e9 "$T" Skill product-workflow)
if printf '%s' "$out" | grep -q '"deny"'; then bad=$((bad+1)); echo "WRONG user's off switch -> $out" | cut -c1-200; else ok=$((ok+1)); echo "OK    user's off switch turns the entry guard off"; fi
out=$(ecall e10 "$T" Bash ls); if [ -z "$out" ]; then ok=$((ok+1)); echo "OK    entry guard ignores other tools"; else bad=$((bad+1)); echo "WRONG entry other tools -> $out"; fi

chmod 500 "$TMPDIR/claude-clean-architecture"; out=$(call s14 "$T" implementer); chmod 700 "$TMPDIR/claude-clean-architecture"
if printf '%s' "$out" | grep -q '"deny"'; then bad=$((bad+1)); echo "WRONG unwritable state must not deny"; else ok=$((ok+1)); echo "OK    cannot record the reminder -> allow"; fi
echo "== OK=$ok WRONG=$bad"
[ "$bad" = 0 ]
