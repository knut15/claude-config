#!/bin/bash
# Regression tests for scripts/validate_plan.py. Runs in a throwaway copy of tests/fixture.
# Usage: bash ~/.claude/skills/plan-implementation/tests/run.sh   (exit 0 only when every case passes)
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
V="$HERE/../scripts/validate_plan.py"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
cp -R "$HERE/fixture" "$WORK/repo"; cd "$WORK/repo" || exit 1
H=$(shasum -a 256 docs/prd.md | cut -d' ' -f1); J=docs/plans/cart.tasks.json; MD=docs/plans/cart.md
base() { cat > $J <<EOF
{ "version": 3, "prd": { "path": "../prd.md", "sha256": "$H", "id_prefixes": ["REQ","AC"], "out_of_scope": ["REQ-004"] },
  "requirements": [ {"id":"REQ-001","acceptance_criteria":["AC-001","AC-002"]}, {"id":"REQ-002","acceptance_criteria":["AC-003"]}, {"id":"REQ-003","acceptance_criteria":["AC-004"]} ],
  "tasks": [
    {"id":"TASK-001","title":"장바구니 도메인 모델","requirements":["REQ-001"],"acceptance_criteria":["AC-001","AC-002"],"depends_on":[],"completion_criteria":["상품을 담으면 장바구니에 수량 1로 추가된다"],"verification":["npm test -- cart.domain 통과, 중복 담기 시 수량 증가 확인"],"checks":[{"label":"unit","command":"npm test -- cart.domain","require_output":"[1-9][0-9]* passed"},{"label":"lint","command":"npm run lint"}]},
    {"id":"TASK-002","title":"수량 변경 유스케이스","requirements":["REQ-002"],"acceptance_criteria":["AC-003"],"depends_on":["TASK-001"],"completion_criteria":["수량을 0으로 바꾸면 항목이 제거된다"],"verification":["npm test -- change-quantity 통과"],"checks":[{"label":"unit","command":"npm test -- change-quantity"}]},
    {"id":"TASK-003","title":"쿠폰 적용","requirements":["REQ-003"],"acceptance_criteria":["AC-004"],"depends_on":["TASK-001"],"completion_criteria":["유효한 쿠폰 적용 시 할인 금액이 표시된다"],"verification":["npm test -- coupon 통과, 만료 쿠폰 거부 확인"],"checks":[{"label":"unit","command":"npm test -- coupon","cwd":"packages/web","timeout":600}]} ],
  "blockers": [] }
EOF
printf '# 구현 계획 — 장바구니\n## 4. 태스크 상세\n### TASK-001 — 장바구니 도메인 모델\n- 관련: REQ-001, AC-001, AC-002\n- 선행: 없음\n### TASK-002 — 수량 변경 유스케이스\n- 관련: REQ-002 / AC-003\n- 선행: TASK-001\n### TASK-003 — 쿠폰 적용\n- 관련: REQ-003, AC-004\n- 선행: TASK-001\n## 5. 통합 검증\n- 전체 흐름 확인\n' > $MD; }
m() { python3 - "$1" <<'PY'
import json,sys; p='docs/plans/cart.tasks.json'; d=json.load(open(p)); exec(sys.argv[1]); json.dump(d,open(p,'w'),ensure_ascii=False)
PY
}
ok=0; bad=0; PLAN=$MD
t() { name=$1; expcode=$2; pat=$3; shift 3; out=$(python3 $V $J --plan "$PLAN" "$@" 2>&1); code=$?
  if [ $code = $expcode ] && echo "$out" | grep -Eq -- "$pat"; then r=OK; ok=$((ok+1)); else r=WRONG; bad=$((bad+1)); echo "$out" | head -12; fi; printf '%-5s %-42s exit=%s\n' $r "$name" $code; }
base; t "valid v3 plan" 0 '"valid": true'
base; m 'd["tasks"][2]["acceptance_criteria"]=[]'; t "uncovered AC" 1 'Uncovered acceptance criterion: REQ-003 / AC-004'
base; m 'd["tasks"][0]["depends_on"]=["TASK-003"]'; sed -i '' 's#- 선행: 없음#- 선행: TASK-003#' $MD; t "cycle" 1 'Dependency cycle'
base; m 'd["tasks"][0]["depends_on"]=["TASK-001"]'; t "self dependency reported with md error" 1 'Dependency cycle'
base; m 'd["tasks"][1]["depends_on"]=["TASK-009"]'; t "unknown dependency" 1 'unknown dependency'
base; m 'd["tasks"][1]["acceptance_criteria"]=["AC-004"]'; t "AC of other requirement" 1 'belongs to another requirement'
base; echo "추가" >> docs/prd.md; t "PRD changed" 1 'PRD hash mismatch'; sed -i '' '$d' docs/prd.md
base; m 'd["blockers"]=[{"id":"Q-1","question":"쿠폰 중복 적용 정책은?","tasks":["TASK-001"]}]'; t "blocker propagates" 0 '"TASK-003"'; t "require-unblocked" 2 'blocked_tasks' --require-unblocked
base; m 'd["tasks"][0]["owner"]="kim"'; t "unknown field" 1 'unknown fields: owner'
base; m 'd["tasks"][0]["verification"]=[]'; t "empty verification" 1 'verification must not be empty'
base; m 'd["requirements"]=d["requirements"][:2]; d["tasks"]=d["tasks"][:2]'; sed -i '' '/### TASK-003/,/선행: TASK-001$/d' $MD; t "REQ-003 dropped" 1 'PRD ID missing from plan.*: (AC-004|REQ-003)'
base; m 'd["requirements"].append({"id":"REQ-099","acceptance_criteria":["AC-099"]}); d["tasks"][0]["requirements"].append("REQ-099"); d["tasks"][0]["acceptance_criteria"].append("AC-099")'; sed -i '' 's#- 관련: REQ-001, AC-001, AC-002#- 관련: REQ-001, AC-001, AC-002, REQ-099, AC-099#' $MD; t "invented REQ-099" 1 'Planned ID not found in PRD: (AC|REQ)-099'
base; m 'd["prd"]["out_of_scope"]=[]'; t "out-of-scope not declared" 1 'PRD ID missing from plan.*REQ-004'
base; m 'd["prd"]["out_of_scope"]=["REQ-004","REQ-777"]'; t "out_of_scope not in PRD" 1 'out_of_scope ID not found in PRD: REQ-777'
base; m 'd["prd"]["out_of_scope"]=["REQ-004","REQ-003"]'; t "planned and out of scope" 1 'both planned and out of scope: REQ-003'
base; m 'd["prd"]["id_prefixes"]=["FR"]'; t "PRD has no such IDs" 1 'PRD contains no IDs with prefixes FR'
base; m 'd["prd"]["id_prefixes"]=[]; d["prd"]["out_of_scope"]=[]'; t "prefixes [] -> warning" 0 'not cross-checked'
base; m 'd["version"]=1; del d["prd"]["id_prefixes"]; del d["prd"]["out_of_scope"]; [t.pop("checks") for t in d["tasks"]]'; t "v1 still valid + warning" 0 'version 1 manifest'
base; m 'd["version"]=2; [t.pop("checks") for t in d["tasks"]]'; t "v2 valid + no-checks warning" 0 'version 2 manifest has no executable'
base; m 'del d["tasks"][0]["checks"]'; t "v3 task without checks" 1 'missing fields: checks'
base; m 'd["tasks"][0]["checks"]=[]'; t "empty checks" 1 'must be a non-empty array'
base; m 'd["tasks"][0]["checks"][0]["command"]="true"'; t "no-op command true" 1 'cannot fail or does not test anything: true'
base; m 'd["tasks"][0]["checks"][0]["command"]="echo passed"'; t "echo command" 1 'cannot fail'
base; m 'd["tasks"][0]["checks"][0]["command"]="npm test || true"'; t "|| true masks failure" 1 'hides failures'
base; m 'd["tasks"][0]["checks"][0]["command"]="npx jest --passWithNoTests"'; t "passWithNoTests" 1 'hides failures'
base; m 'd["tasks"][0]["checks"][0]["command"]="REPLACE_WITH_COMMAND"'; t "placeholder command" 1 'command is a placeholder'
base; m 'd["tasks"][0]["checks"][1]["label"]="unit"'; t "duplicate label" 1 'duplicate label: unit'
base; m 'd["tasks"][0]["checks"][0]["label"]="Unit Test"'; t "bad label" 1 'label must be lowercase'
base; m 'd["tasks"][0]["checks"][0]["owner"]="kim"'; t "unknown check field" 1 'unknown fields: owner'
base; m 'd["tasks"][0]["checks"][0]["cwd"]="../other"'; t "cwd escapes root" 1 'without'
base; m 'd["tasks"][0]["checks"][0]["timeout"]=0'; t "bad timeout" 1 'timeout must be an integer'
base; m 'd["tasks"][0]["checks"][0]["require_output"]="(["'; t "bad require_output regex" 1 'not a valid regex'
base; m 'd["prd"]["id_prefixes"]=["RE.Q"]'; t "invalid prefix" 1 'must be letters/digits'
base; m 'd["tasks"][0]["verification"]=["TODO: 나중에"]'; t "TODO verification" 1 'placeholder: TODO'
base; m 'd["tasks"][0]["completion_criteria"]=["done"]'; t "meaningless done" 1 'too vague to verify: done'
base; m 'd["tasks"][0]["verification"]=["테스트"]'; t "meaningless 테스트" 1 'too vague'
base; m 'd["tasks"][0]["title"]="Replace with a verifiable outcome"'; t "template text left" 1 'placeholder: Replace with'
base; m 'd["blockers"]=[{"id":"Q-1","question":"TBD","tasks":["TASK-002"]}]'; t "placeholder blocker question" 1 'question is a placeholder'
base; sed -i '' '/### TASK-003/,/선행: TASK-001$/d' $MD; t "md missing TASK-003" 1 'Task missing from plan Markdown: TASK-003'
base; printf '### TASK-009 — 유령 작업\n' >> $MD; t "md extra TASK-009" 1 'not in manifest: TASK-009'
base; sed -i '' 's#- 관련: REQ-002 / AC-003#- 관련: REQ-002#' $MD; t "section omits AC-003" 1 'TASK-002 section .* does not mention AC-003'
base; sed -i '' '/### TASK-003/,$ s#- 선행: TASK-001#- 선행: 없음#' $MD; t "section omits dependency" 1 'TASK-003 section .* does not mention TASK-001'
base; sed -i '' 's#- 관련: REQ-001, AC-001, AC-002#- 관련: REQ-001, AC-0010, AC-002#' $MD; t "AC-001 vs AC-0010 not confused" 1 'does not mention AC-001"'
base; PLAN=docs/plans/nope.md; t "missing md file" 1 'Cannot read plan Markdown'; PLAN=$MD
# touches / parallel_groups (team mode): TASK-002 and TASK-003 share depth 1 and no dependency path.
base; t "no touches -> no parallel groups" 0 '"parallel_groups": \[\]'
base; m 'd["tasks"][1]["touches"]=["src/cart/quantity.ts"]; d["tasks"][2]["touches"]=["src/coupon/**"]'; out=$(python3 $V $J --plan "$PLAN" | python3 -c 'import json,sys; print(json.load(sys.stdin)["parallel_groups"])'); if [ "$out" = "[['TASK-002', 'TASK-003']]" ]; then ok=$((ok+1)); r=OK; else bad=$((bad+1)); r=WRONG; echo "$out"; fi; printf '%-5s %-42s\n' $r "disjoint touches -> parallel group"
base; m 'd["tasks"][1]["touches"]=["src/cart/"]; d["tasks"][2]["touches"]=["src/cart/coupon.ts"]'; t "overlapping touches -> not parallel" 0 '"parallel_groups": \[\]'
for pair in '"./src/x"|"src/x"' '"src//x"|"src/x"' '"src/X"|"src/x"' '"."|"src/x"' '"./"|"src/x"' '"src/x/"|"src/x/a.ts"' '"./src/**"|"src/x"'; do
  base; m "d['tasks'][1]['touches']=[${pair%%|*}]; d['tasks'][2]['touches']=[${pair##*|}]"; t "same path spelled ${pair%%|*} vs ${pair##*|}" 0 '"parallel_groups": \[\]'
done
base; m 'd["tasks"][1]["touches"]=["src/a.ts"]'; t "only one side declares touches" 0 '"parallel_groups": \[\]'
base; m 'd["tasks"][0]["touches"]=["src/a.ts"]; d["tasks"][1]["touches"]=["src/b.ts"]'; t "dependent tasks never parallel" 0 '"parallel_groups": \[\]'
base; m 'd["tasks"][1]["touches"]=[]'; t "empty touches" 1 'touches must not be empty'
base; m 'd["tasks"][1]["touches"]=["../x"]'; t "touches escapes root" 1 'touches must be workspace-relative'
base; m 'd["version"]=2; [t.pop("checks") for t in d["tasks"]]; d["tasks"][1]["touches"]=["src/a.ts"]'; t "touches needs v3" 1 'unknown fields: touches'
base; m 'd["tasks"][1]["touches"]=["src/b.ts"]; d["tasks"][2]["touches"]=["src/c.ts"]; d["blockers"]=[{"id":"Q-1","question":"쿠폰 중복 적용 정책은?","tasks":["TASK-003"]}]'; t "blocked task not offered for parallel" 0 '"parallel_groups": \[\]'
# kind: how much a task must be verified. Only a screen/design-only ("ui") task may have no checks.
nt() { name=$1; pat=$2; out=$(python3 $V $J --plan "$PLAN" 2>&1); if echo "$out" | grep -Eq -- "$pat"; then r=WRONG; bad=$((bad+1)); echo "$out" | head -12; else r=OK; ok=$((ok+1)); fi; printf '%-5s %-42s\n' $r "$name"; }
base; m 'd["tasks"][1]["kind"]="ui"; d["tasks"][1]["checks"]=[]'; t "ui task may have no checks" 0 '"valid": true'
base; m 'd["tasks"][1]["kind"]="state"; d["tasks"][1]["checks"]=[]'; t "state task still needs checks" 1 'must be a non-empty array'
base; m 'd["tasks"][1]["kind"]="architecture"'; t "kind with checks" 0 '"valid": true'
base; m 'd["tasks"][1]["kind"]="visual"'; t "unknown kind" 1 'kind must be one of: ui, state, architecture'
base; m 'd["version"]=2; [t.pop("checks") for t in d["tasks"]]; d["tasks"][1]["kind"]="ui"'; t "kind needs v3" 1 'unknown fields: kind'
# grade: which model grade the coordinator gives the task
base; m 'd["tasks"][0]["grade"]="A"; d["tasks"][1]["grade"]="C"'; t "grade A-D accepted" 0 '"valid": true'
base; m 'd["tasks"][0]["grade"]="S"'; t "unknown grade" 1 'grade must be one of: A, B, C, D'
base; m 'd["version"]=2; [t.pop("checks") for t in d["tasks"]]; d["tasks"][1]["grade"]="B"'; t "grade needs v3" 1 'unknown fields: grade'
# warnings that keep re-verification small
base; t "missing touches -> warning (not for last tasks)" 0 'no touches, so evidence goes stale[^"]*: TASK-001"'
base; m 'd["tasks"][0]["touches"]=["src/a/**"]'; nt "only last tasks lack touches -> no warning" 'no touches'
base; m 'd["tasks"][1]["kind"]="ui"; d["tasks"][1]["checks"]=[]; d["tasks"].append(dict(d["tasks"][2], id="TASK-004", depends_on=["TASK-002"])); d["tasks"][3]["touches"]=["src/d/**"]'; printf '### TASK-004 — 쿠폰 적용 확인\n- 관련: REQ-003, AC-004\n- 선행: TASK-002\n' >> $MD; t "task without checks is not reminded" 0 'no touches, so evidence goes stale[^"]*: TASK-001"'
base; m 'd["tasks"][0]["touches"]=["src/a/**"]; d["tasks"][1]["touches"]=["src/b/**"]; d["tasks"][2]["touches"]=["src/c/**"]'; nt "all tasks scoped -> no touches warning" 'no touches'
base; m 'd["tasks"][0]["checks"][0]["require_output"]="Tests:\\s+228 passed, 228 total"'; t "pinned test count -> warning" 0 'pins an exact count'
base; nt "non-zero count pattern -> no pin warning" 'pins an exact count'
echo "== OK=$ok WRONG=$bad"
[ "$bad" = 0 ]
