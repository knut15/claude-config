#!/bin/bash
# Regression tests for product-workflow/assets/commit-msg/commit-msg, run through REAL `git commit`
# in a temporary repository with core.hooksPath. Exit 0 only when every case passes.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; HOOK="$HERE/../assets/commit-msg/commit-msg"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
R="$WORK/repo"; mkdir -p "$R/.githooks"; cp "$HOOK" "$R/.githooks/commit-msg"
g() { git -C "$R" -c user.email=t@t -c user.name=t "$@"; }
g init -q && g config core.hooksPath .githooks
ok=0; bad=0; n=0
try() { # name, expect(ok|reject), message, [error pattern]
  local name=$1 want=$2 msg=$3 pat=${4:-} out code; n=$((n+1)); echo "$n" > "$R/f.txt"; g add f.txt
  out=$(g commit -q -F - <<<"$msg" 2>&1); code=$?
  if { [ "$want" = ok ] && [ $code -eq 0 ]; } || { [ "$want" = reject ] && [ $code -ne 0 ] && { [ -z "$pat" ] || grep -q -- "$pat" <<<"$out"; }; }
  then ok=$((ok+1)); echo "OK    $name"
  else bad=$((bad+1)); echo "WRONG $name (exit=$code) -> ${out:-<no output>}" | head -3; g reset -q; fi; }

try "feat 허용"                     ok     "feat: 로그인 기능 추가"
try "fix 허용"                      ok     "fix: 로그인 오류 수정"
try "docs·style·refactor·test·chore 허용" ok "chore: 빌드 설정 정리"
try "본문·꼬리말 허용(빈 줄 있음)"   ok     $'refactor: 회원 인증 로직 개선\n\n세션 검사를 한 곳으로 모았다.\n\nCo-Authored-By: A <a@example.com>'
try "영문 설명 허용"                ok     "test: add login validation cases"
try "update code 거부"              reject "update code"            '형식이'
try "fix bug 거부(콜론 없음)"       reject "fix bug"                '형식이'
try "모호한 설명 거부"              reject "fix: 버그 수정"         '모호합니다'
try "모호한 영문 설명 거부"         reject "feat: update"           '모호합니다'
try "없는 타입 거부"                reject "feature: 로그인 추가"   '허용되지 않은 타입'
try "scope 거부"                    reject "feat(auth): 로그인 추가" 'scope는'
try "콜론 뒤 공백 없음 거부"        reject "feat:로그인 추가"       '형식이'
try "대문자 타입 거부"              reject "Feat: 로그인 추가"      '허용되지 않은 타입'
try "설명 없음 거부"                reject "feat: "                 '형식이'
try "빈 줄 없는 본문 거부"          reject $'feat: 로그인 추가\n본문'  '빈 줄'
try "주석 줄은 무시"                ok     $'# 템플릿 안내\ndocs: 설치 가이드 문서 추가'
try "git Revert 메시지 허용"        ok     $'Revert "feat: 로그인 기능 추가"\n\nThis reverts commit abc.'
try "fixup! 허용"                   ok     "fixup! feat: 로그인 기능 추가"
echo msg > "$R/f.txt"; g add f.txt; out=$(g commit -q -F - <<<"fix bug" 2>&1)
grep -q '예:   feat: 로그인 기능 추가' <<<"$out" && grep -q '받은 제목: fix bug' <<<"$out" \
  && { ok=$((ok+1)); echo "OK    오류 메시지에 받은 제목과 예시 포함"; } || { bad=$((bad+1)); echo "WRONG 오류 메시지 형식 -> $out"; }
g reset -q
# CI mode: a range with one bad commit fails and names it.
base=$(g rev-parse HEAD); echo x > "$R/f.txt"; g add f.txt; g commit -q --no-verify -m "update code"; bad_sha=$(g rev-parse --short HEAD)
out=$(cd "$R" && .githooks/commit-msg --range "$base..HEAD" 2>&1); code=$?
[ $code -ne 0 ] && grep -q "$bad_sha" <<<"$out" && { ok=$((ok+1)); echo "OK    --range가 --no-verify 커밋을 잡음"; } || { bad=$((bad+1)); echo "WRONG --range (exit=$code) -> $out"; }
out=$(cd "$R" && .githooks/commit-msg --range "$base~1..$base" 2>&1); code=$?
[ $code -eq 0 ] && { ok=$((ok+1)); echo "OK    --range 정상 커밋 통과"; } || { bad=$((bad+1)); echo "WRONG --range 정상 (exit=$code) -> $out"; }

out=$(cd "$R" && .githooks/commit-msg --range "nope..HEAD" 2>&1); code=$?
[ $code -ne 0 ] && grep -q '범위를 읽을 수 없습니다' <<<"$out" && { ok=$((ok+1)); echo "OK    잘못된 범위는 통과가 아니라 실패"; } || { bad=$((bad+1)); echo "WRONG 잘못된 범위 (exit=$code) -> $out"; }

echo "== OK=$ok WRONG=$bad"; [ "$bad" -eq 0 ]
