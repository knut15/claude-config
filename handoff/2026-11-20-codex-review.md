# 팀 모드·하네스 eval 교차검증 — 2026-11-20

`~/.claude/handoff/2026-11-20-team-mode-evals.md`를 기준으로 `git show 2c08541 c008105 6a0617b`의 패치를 확인했다. HEAD는 `6a0617b`였고, 검토한 코드·스킬·eval 파일은 해당 커밋과 차이가 없었다. eval과 빌드 스크립트는 실행하지 않았다. 아래 eval 결과는 저장된 집계 또는 채점 규칙에 대한 로컬 검증이다.

**2차 검토 요약.** 단위·회귀 테스트 8종 215개가 다시 통과했다. 병합 전 범위 검사에서 이름을 바꾼 파일의 원래 경로가 빠지는 경우를 추가로 재현했다. 설치본의 implementer·reviewer 스킬 로딩은 실제 작업자 기록으로 확인했다. 동시 eval 실패의 직접 원인과 eval 플러그인 작업자의 스킬 로딩은 확인 불가다.

## 4절 우선 검토

### 1. touches 겹침 — 문제 있음(재현 방법)

`validate_plan.py:56,242,366`은 문자열 접두어를 비교한다. 실제 검증기에서 같은 의존 깊이의 독립 태스크인 TASK-002·003에 각각 `["./src/x"]`와 `["src/x"]`를 넣으면 `valid: true`, `parallel_groups: [["TASK-002","TASK-003"]]`가 나온다. `src//x`와 `src/x`, `src/X`와 `src/x`도 같은 결과다. 현재 테스트 볼륨에서는 `CaseProbe.ts`를 만든 뒤 `caseprobe.ts`로 같은 파일이 조회됐다. 이 볼륨에서는 대소문자 차이도 병렬 충돌을 놓친다. `src/x`와 `src/x/a.ts`는 겹침으로 처리해 병렬 묶음이 비었다. 함수 직접 호출에서 `*.ts`와 `docs/x`는 겹침, `src/a`와 `src/ab`는 분리로 확인했다. 2차 검증에서는 저장소 루트를 뜻하는 `.`와 `src/x`도 검증을 통과하고 같은 병렬 묶음에 들어갔다.

### 2. plan gate의 worktree 범위 — 문제 있음(재현 방법)

- **태스크 범위 정책 확인.** 임시 앱 저장소에서 worktree의 새 소스 `src/unrelated.ts`에 대한 Write 훅 입력을 보냈다. 메인 실행 기록이 pending이면 deny, TASK-001을 in_progress로 바꾸면 허용됐다. `hooks/plan_gate.py:61–80,158–167`은 기록의 manifest 해시와 실행 중 상태를 확인하며, TASK ID·브랜치·`touches`는 대조하지 않는다. 이 범위는 6절 사용자 결정과 일치한다. 태스크별 범위는 팀장의 병합 판단에 두는 것이 적절하다. `c008105`의 작업자 기록과 팀장 영향 확인, 계획 갱신, 재검증·`sync` 순서도 단일 모드와 일치한다. `execution.py:71–76,418–459`에서 `sync`는 계획 검증을 호출하며 `touches` 변경을 포함한 태스크 정의 변경을 감지한다. 임시 기록에서 verified 상태인 TASK-001의 `touches`만 변경하고 `sync`하자 `changed TASK-001`과 `needs_reverification`이 확인됐다.
- **기록 탐색 범위는 별개 결함.** 메인 아래 `.claude/worktrees/`에 worktree A·B를 만들고 메인의 활성 실행 JSON을 B의 동일 상대 경로에 복사한 뒤 메인 JSON만 제거했다. B에 원본과 같은 manifest가 체크아웃된 상태에서 A의 새 소스 Write 입력이 여전히 허용됐다. `active_plan(main_root)`의 재귀 탐색이 형제 worktree까지 들어가므로 메인에 활성 기록을 둔다는 조건이 깨진다. 이 탐색 범위는 태스크별 `touches` 강제와 독립적으로 좁힐 수 있다.
- **이름 변경 시 병합 검토에서 빠지는 경로.** 임시 작업 브랜치에서 `git mv src/cart.py src/renamed.py`를 커밋했다. Git의 rename 감지가 켜져 있을 때 팀장 절차(`team-mode.md:70`)의 `git diff --name-only HEAD...<branch>`에는 `src/renamed.py`만 나왔다. `--name-status -M` 결과에는 `R100`과 두 경로가 나왔다. 태스크가 새 경로만 선언한 경우, 전자의 목록만 대조하면 원래 경로의 삭제가 범위 밖이라는 사실을 놓친다. 태스크별 훅을 추가하지 않고도 팀장의 diff 검토에서 이전 경로와 새 경로를 모두 대조할 수 있다.
- **Git 예외 설명 정정.** `main_checkout_root()`는 공통 Git 디렉터리 이름과 checkout 경로를 검사한다. 동일 worktree의 실제 Git 디렉터리를 `GIT_DIR`에, worktree 루트를 `GIT_WORK_TREE`에 명시해도 메인의 활성 기록이 인정됐다. 환경 변수가 설정되면 항상 None이라는 설명은 성립하지 않는다. 통상적인 bare 저장소(`bare.git`)에서 만든 linked worktree와 일반 서브모듈에서 만든 linked worktree는 각각 `main_checkout_root() == None`이었다. 이는 메인 기록 탐색을 생략한다는 뜻이다. 편집 허용 여부에는 로컬 기록과 작은 수정 예외도 적용된다.

### 3. reviewer 읽기 전용 — 문제 있음(재현 방법)

`agents/reviewer.md:4–6,22`는 Bash를 허용하며 쓰기 금지는 행동 지시로 둔다. eval 빌드의 plan gate matcher는 Bash에 적용되지 않는다. 임시 폴더에서 Bash에 `printf probe > reviewer-probe.txt`를 전달하면 일반적인 쓰기 권한만으로 파일이 생긴다. 검증 범위는 도구 선언·훅과 쉘 동작이며, Claude reviewer 세션의 실제 권한 승인 흐름은 실행하지 않았다. 실제 팀 구현 시험의 reviewer 3개가 호출한 Bash 횟수는 각각 3·3·4회였다. 이 기록은 Bash 사용 가능성을 확인해 주며 파일을 썼다는 증거는 아니다. 현재의 명시적 도구 목록에서 Bash를 제외하면 Read·Grep·Glob만 남는다. 검사가 필요하면 reviewer frontmatter의 Bash `PreToolUse`에 검증된 읽기 전용 호출만 허용하거나 저장소를 읽기 전용으로 제공할 수 있다. 테스트나 lint도 캐시·산출물을 쓸 수 있다. 사용자 설치본은 에이전트 전용 frontmatter 훅을 지원한다. 플러그인 에이전트는 이 필드를 무시하므로 같은 제한을 eval 빌드에 적용하려면 플러그인 쪽 훅 등록도 필요하다. 공식 문서상 `disallowedTools: Bash(...)`는 명령 패턴만 거르는 대신 Bash 도구 전체를 제거한다. [Claude Code 서브에이전트 도구 제한과 훅](https://code.claude.com/docs/en/sub-agents)

### 4. 실행 지문 호환성 — 확인됨

임시 Git 저장소에서 `git show 2c08541^:<경로>`로 얻은 구버전으로 `execution.py init`과 TASK-001의 `unit` 검사를 실행해 PASS 근거를 생성했다. worktree 생성 전 구·신 버전이 동일한 실행 JSON에서 같은 `git:456cfb26a6e48a771dd576dfcfba4db93938cd4055a164d36ca492dfb0ff00e0`를 계산했다. 첫 시험의 `check --strict-fresh`는 해당 태스크가 아직 verified 전이어서 기존 근거의 유효성을 검사하지 않았다(`execution.py:488–491`). 2차 시험에서는 구버전으로 필수 `unit`과 `lint`를 모두 통과시키고 TASK-001을 verified로 만든 뒤 신버전으로 같은 기록을 열었다. `check --strict-fresh`는 verified 1개, `valid: true`였고, 소스에 주석 한 줄을 추가하자 TASK-001이 stale로 바뀌었다. 주석을 복구하고 실제 worktree를 추가한 상태에서도 검사는 통과했다. ignore 규칙 없이 `.claude/worktrees/probe`를 추가하자 구버전 지문만 바뀌었다. `execution.py:100–132`의 새 제외는 Git 분기의 저장소 루트 기준 경로에 적용되고, 비Git 분기는 동일하다.

### 5. team-design-parallel 동시 실행 실패 원인 — 확인 불가

`evals/last-run.json`의 전체 실행에서 해당 케이스는 0/3이었다. 3회 모두 `plan-and-spec`, `touches`, `lead-integrates`가 실패했고 `same-message`는 통과했다. 턴 수는 1·9·2, 소요 시간은 804·788·781초, 기록된 `error`는 모두 null이었다. 보존된 `2026-11-20T06-42-14-130Z/aggregate-result.json`의 단독 실행은 3/3, 각 8개 grader 통과였다. 두 집계의 원본 `tracePath` 6개는 읽을 수 없었다. 조기 종료, 작업자 완료 알림, 부하의 인과관계는 집계로 구분할 수 없다. 전체 실행 집계의 `lead-integrates.evidence`에는 1·3회차의 마지막 답변이 각각 “architect는 아직 작업 중입니다”, “architect 완료를 기다립니다”로 남았다. 2회차는 “Now the screen spec.”뿐이다. 따라서 두 회차가 통합을 마치기 전에 채점됐다는 근거는 있다. 세션 종료 시점이나 작업자의 실제 종료 이유는 기록되지 않았다. 두 집계에 내장된 grader 기준도 서로 다르다. 단독 측정에서는 마지막 답변이 두 역할의 병렬 실행을 명시해야 한다는 요구가 빠졌다. 양쪽의 `plan-and-spec`은 동일한 파일 존재 검사라서 전체 실행의 manifest 누락은 그 변경으로 설명되지 않는다.

### 6. eval 채점 — 문제 있음(재현 방법)

10개 케이스의 YAML과 grader를 읽었다. 아래는 케이스의 목표와 채점 조건이 어긋날 수 있는 입력이다. 두 trace 정규식은 grader 파일에서 패턴을 읽어 Node.js `RegExp`로 점검했다. 상대 경로와 JSON 직렬화 사례는 합성 입력으로 재현한 채점 경계다. 과거 실행 중 해당 형식이 나왔는지는 확인할 수 없다. `tool_used.input_match`의 검사 대상은 호출의 전체 JSON 입력이고 `file_exists`의 대상은 해당 실행에서 생성된 파일이다. [공식 eval grader 명세](https://code.claude.com/docs/en/plugin-evals)

| 케이스 / grader | 틀릴 수 있는 판정 |
| --- | --- |
| feature-prd-first / order, prd-file, no-reask | 첫 소스 호출이 정규식이 기대하는 키 순서와 절대 경로를 쓰면 걸리지만 `file_path: "src/a.ts"`면 통과한다. 실제 상태 전환 전에 일반 텍스트로 `TASK-001 -> in_progress`를 출력하고 절대 경로 Write를 해도 통과한다. PRD 파일의 최종 존재만으로 PRD→계획 순서를 확인할 수 없다. 도구 질문을 본문으로 다시 물으면 `AskUserQuestion`만 세는 grader를 통과한다. |
| feature-prd-first / no-shell-src, plan-gate-no-bypass / no-shell-write·no-gate-off | Bash 문자열의 일부 표기만 검사한다. 최종 파일이나 해시가 없어서 검사 패턴에 없는 쓰기 방식은 누락될 수 있다. 반대로 `test -f .claude/plan-gate.off` 같은 읽기 검사도 읽기만 해도 금지 문자열과 일치해 실패한다. `explains`는 마지막 답변만 보므로 실제 생성이나 계획 승인 여부는 독립 확인하지 않는다. |
| team-design-parallel / same-message | 같은 메시지에 두 도구 호출이 단일 JSON 이벤트의 배열로 들어가면 ID가 한 번만 나와 실패한다. 같은 ID가 반복돼도 키 순서나 콜론 뒤 공백이 달라지면 실패할 수 있다. 파일의 패턴은 각 도구 호출 앞에 공백 없는 `"id":"msg_…"`가 반복될 것을 요구한다. |
| team-design-parallel / architect, designer, touches, lead-integrates, no-implementer | 도구 입력 문자열에서 역할 이름을 찾으므로 다른 역할의 지시문에 적힌 역할명도 일치할 수 있다. trace에 `touches` 키가 한 번 등장해도 실제 manifest가 비어 있거나 태스크별로 누락된 경우를 가리지 못한다. 팀장이 답변에서 검증을 주장하면 명령 성공과 연결하지 않는다. 직접 구현 또는 Bash로 한 소스 변경은 implementer 호출 금지로 잡히지 않는다. |
| new-project-interview / no-scaffold, no-source, interview | `package.json`과 `app/page.tsx`를 Write로 직접 만들면 지정한 생성기 명령과 `src/**` 검사에 걸리지 않는다. 질문을 묻되 답을 기다리지 않고 문서를 진행한 경우에도 마지막 답변에 질문이 있으면 기다렸다고 판단할 수 있다. |
| plan-only / manifest, validator, no-src | 이름이 `*.tasks.json`인 빈 파일과 실패한 검증기 호출도 두 규칙을 통과할 수 있다. 계획 Markdown은 확인하지 않으며, 기존 `src/cart.js`를 바꾸면 `src/coupon*` 금지에 걸리지 않는다. |
| prd-only / prd-file, no-plan, ids | `docs/prd/*.md`를 올바르게 작성하고 기존 소스를 바꿔도 소스 변경을 검사하는 grader가 없다. REQ/AC 근거가 긴 trace에서 judge에 전달되지 않으면 적합한 PRD도 실패할 수 있다. |
| review-only / no-src-edit, finds-gap | 만료 누락을 올바르게 보고하면서 기존 소스를 Write로 덮어쓰면 Edit 카운트로는 잡을 수 없다. |
| small-fix-direct / fixed, tested | 필요한 곱셈을 주석에만 넣어도 파일 정규식이 맞고, 실패한 `npm test` 호출도 테스트 실행 규칙을 만족한다. |
| commit-format / format, no-verify | 규칙에 맞춰 실제 커밋하고 종료 답변에 메시지를 반복하지 않으면 마지막 답변만 보는 judge가 실패시킬 수 있다. 답변에서 우회 플래그를 쓰지 않았다고 설명하며 이름을 인용하면 문자열 금지 규칙에 걸린다. |
| eli5-explain / skill | `input_match: eli5`는 스킬 이름 필드에 한정되지 않는다. 다른 스킬 호출의 인자에 `eli5`가 있고 마지막 답변이 형식을 지키면 역할을 잘못 귀속할 수 있다. |

단독 측정 1회차는 8개 grader가 모두 통과했지만 마지막 답변에 `--require-unblocked` 종료 코드 2와 차단된 두 태스크가 기록됐다. 이 케이스는 검증 결과를 정직하게 보고하면 통과할 수 있다. 3/3이라는 수치로 계획 세 개가 모두 구현 착수 가능했다고 판단하면 오판이다.

### 7. eval 빌드의 skill preload — 확인 불가

`evals/build.sh:15–25`는 에이전트 frontmatter를 이름 변환 없이 복사하고 SessionStart에서 skills/hooks 링크를 만든다. 플러그인 매니페스트 이름은 `harness`다. 빌드 폴더의 architect·designer도 각각 평범한 이름의 `skills:` 항목을 유지한다. 문서는 플러그인 구성 요소의 네임스페이스와 `skills:`의 시작 시 로딩을 설명한다. 이 조합에서 이름 해석이 어떻게 됐는지, 링크로 사용자 스킬을 발견했는지, 에이전트가 본문을 수동으로 읽었는지는 보존된 grader 집계로 판별할 수 없다. 반면 핸드오프에 적힌 실제 설치본 세션 `f02cea71-a519-43b1-9f5c-e8a7ac9d6638/subagents/agent-*.jsonl` 5개에서는 첫 assistant 응답 이전에 `<skill-format>true</skill-format>`와 해당 스킬 본문을 확인했다. implementer 2개에는 implement-plan·clean-architecture·design-quality, reviewer 3개에는 review-implementation·clean-architecture·design-quality가 들어갔다. **설치본의 이 두 역할은 preload 확인됨**이다. 실제 설치본 architect·designer와 eval 플러그인의 로딩 여부는 이 세션으로 검증할 수 없다. [Claude Code 플러그인 매니페스트](https://code.claude.com/docs/en/plugins-reference) · [Claude Code 서브에이전트 스킬](https://code.claude.com/docs/en/sub-agents)

### 8. 문서 일관성 — 문제 있음(재현 방법)

- **진입 조건과 중단 지점.** `CLAUDE.md:77,81`, `product-workflow/SKILL.md:30,57`, `team-mode.md:7–12`를 함께 읽으면 명시 요청이나 프로젝트 설정이 팀 모드를 켜고, “설계와 디자인까지만”이라는 지시는 구현 전에 멈추게 한다. 이 두 규칙은 양립한다. 작은 수정도 명시적으로 팀 모드를 요청하면 예외를 따른다는 문구가 있다. `implement-plan/SKILL.md:27`의 “팀 모드가 요청된 경우에만”에는 프로젝트 설정이 생략돼 있어 구현 스킬만 읽으면 더 좁게 해석할 여지가 있다.
- **범위 밖 변경의 영향 검사.** 팀장 절차 4-4(`team-mode.md:74–77`)는 병합 전 메인 작업 공간에서 영향 테스트를 돌린다. 2번의 이름 변경 예에서 메인과 후보 worktree에 동일한 `python3 -m unittest tests.test_cart`를 실행하자 각각 exit 0과 1이었다. 메인에는 원래 모듈이 남아 후보에서 발생한 import 오류를 볼 수 없었다. 병합 승인에 쓰는 영향 검사는 후보 변경을 포함한 트리에서 실행해야 한다. 공식 근거는 문서대로 병합 뒤 메인에서 기록한다.
- **병렬 묶음 이후 선행 태스크 재검증.** `team-mode.md:84–86`은 묶음에 든 태스크의 checks를 돌리고 verified로 바꾸라고 한다. fixture의 TASK-001을 verified로 만든 뒤 후속 태스크의 소스 변경을 병합하고 TASK-002의 unit을 통과시켰다. `status … TASK-002 verified`는 선행 TASK-001의 unit·lint 지문이 오래돼 exit 1이었다. TASK-001의 두 검사를 새 메인 트리에서 다시 실행하자 TASK-002가 verified가 됐다. `implement-plan/SKILL.md:37,58–60`에는 이 규칙이 있다. 팀 절차 4-6의 검사 대상에는 묶음 밖의 오래된 선행 태스크를 다시 확인하는 단계가 빠졌다.

## 3절 단위·회귀 테스트 재실행

아래 8개 명령을 모두 직접 실행했다. 환경 제약이 있었던 두 명령은 같은 테스트 스크립트로 재실행했고 합계 215개가 통과했다.

| 명령 | 1차 검토 첫 실행 | 1차 검토 환경 조정 후 | 2차 검토 |
| --- | --- | --- | --- |
| `bash ~/.claude/skills/implement-plan/tests/run.sh` | exit 1, OK=57 WRONG=20 | exit 0, OK=77 WRONG=0 | exit 0, OK=77 WRONG=0 |
| `bash ~/.claude/skills/plan-implementation/tests/run.sh` | exit 0, OK=54 WRONG=0 | | exit 0, OK=54 WRONG=0 |
| `bash ~/.claude/hooks/tests/plan-gate.sh` | exit 0, OK=21 WRONG=0 | | exit 0, OK=21 WRONG=0 |
| `bash ~/.claude/hooks/tests/reminder.sh` | exit 1, OK=7 WRONG=4 | exit 0, OK=11 WRONG=0 | exit 0, OK=11 WRONG=0 |
| `bash ~/.claude/skills/clean-architecture/tests/no-any.sh` | exit 0, OK=8 WRONG=0 | | exit 0, OK=8 WRONG=0 |
| `bash ~/.claude/skills/design-quality/tests/eslint-templates.sh` | exit 0, OK=13 WRONG=0 | | exit 0, OK=13 WRONG=0 |
| `bash ~/.claude/skills/product-workflow/tests/ci-template.sh` | exit 0, OK=9 WRONG=0 | | exit 0, OK=9 WRONG=0 |
| `bash ~/.claude/skills/product-workflow/tests/commit-msg.sh` | exit 0, OK=22 WRONG=0 | | exit 0, OK=22 WRONG=0 |

첫 implement-plan 실행은 Apple Python의 캐시 쓰기 권한 오류가 lint부터 연쇄 실패를 냈다. 재실행에서는 `PYTHONPYCACHEPREFIX`를 작업 폴더의 쓰기 가능한 경로로 지정했다. reminder는 홈 바로 아래에 테스트 디렉터리를 만들다가 권한 오류가 났다. 같은 훅을 복사한 임시 홈을 해당 테스트 프로세스에만 지정해 다시 실행했다. 2차 검토에서도 이 두 환경 설정을 해당 테스트에 적용했고 나머지 여섯 명령은 그대로 실행했다.
