# 팀 모드

메인 세션이 **팀장(lead)**이 되어 product-workflow 단계를 그대로 밟는다. 서로 충돌하지 않는 일만 작업자 에이전트에게 병렬로 맡긴다. 단계, 통과 조건, plan gate, 근거 규칙은 바뀌지 않는다. 바뀌는 것은 "누가 동시에 하느냐"뿐이다.

## 켜는 조건

- 코디네이터(`coordinator` 스킬)로 들어온 기능·큰 수정은 항상 이 절차로 실행한다. 코디네이터가 팀장이다.
- 코디네이터의 가벼운 차선은 이 절차에서 준비, 구현(4), 리뷰(5), 최종 판정(6)만 쓴다. 설계(2)와 통합(3)은 코디네이터가 직접 하고, 리뷰는 한 건만 한다(`coordinator` 스킬 1절).
- 작업자는 코디네이터를 부른 세션에서만 띄울 수 있다. 훅(`~/.claude/hooks/coordinator_gate.py --entry`)이 그 전의 작업자 호출을 거부한다. 사용자가 "팀 모드로", "병렬로", "팀으로 진행"처럼 요청하면 코디네이터를 불러 전체 절차로 진행한다.
- 사용자가 "코디네이터 없이 직접"을 고른 요청에는 이 절차를 쓰지 않는다. 세션 모델이 혼자 순서대로 한다.
- 작은 수정(plan gate 기준)에는 쓰지 않는다. 계획과 태스크가 없어 나눌 일이 없기 때문이다. 팀 모드로 요청받았더라도 그 이유를 알리고 바로 고친다.
- 기능·큰 수정은 사용자가 팀 모드를 명시적으로 요청했으면 크기와 관계없이 따른다. 병렬로 할 일이 없는 단계만 단일로 진행하고, 그 사실을 보고한다.
  - 설계: 화면이 없으면 architect만 띄운다.
  - 구현: 검증기의 `parallel_groups`가 비어 있으면 implementer를 한 번에 하나씩 순서대로 띄운다.
  - 리뷰: `state`·`architecture` 태스크가 있으면 독립 reviewer를 쓴다. 구현자가 아닌 눈으로 보는 것이 팀 모드의 핵심 이득이다. `ui` 태스크만 있는 기능은 리뷰하지 않는다.
- `team-mode: 사용` 기록만 있고 이번 요청에 명시가 없으면, 태스크가 3개 이하이거나 `parallel_groups`가 비었을 때 단일 모드를 권한다. 그때도 `state`·`architecture` 태스크가 있으면 독립 리뷰는 한다.
- 작업자 정의는 `~/.claude/agents/`의 architect, designer, implementer, reviewer다. 하나라도 없으면 단일 모드로 진행하고 그 사실을 보고한다.

## 역할

| 역할 | 누가 | 하는 일 | 쓰는 파일 |
| --- | --- | --- | --- |
| 팀장 | 메인 세션 | 규모 판단, 도구 인터뷰와 PRD 질문, PRD 작성, 작업자 지시, 결과 통합·검증, `execution.py` 기록, 병합, 최종 판정, 사용자 보고 | 전부(실행 기록은 팀장만) |
| architect | 서브에이전트 | 계획 Markdown + v3 tasks.json(`checks`, `touches`), 계층 매핑, 검증기 실행 | `docs/plans/<feature>.*`, 아키텍처 문서 |
| designer | 서브에이전트 | 디자인 계약 보완, 화면·상태 명세, 디자인 케이스 ID | `docs/design/<feature>.md`, `docs/design-contract.md` |
| implementer | 서브에이전트(worktree 격리) | 태스크 하나 구현 + 테스트 + worktree 브랜치 커밋 | 그 태스크의 `touches`만 |
| reviewer | 서브에이전트(읽기 전용) | 관점 하나로 독립 리뷰 | 없음 |

- 서브에이전트는 AskUserQuestion을 쓸 수 없다. 사용자 질문은 모두 팀장이 한다.
- 작업자의 질문과 결정 필요 사항은 보고로 돌아온다. 팀장이 사용자에게 묻거나 기존 결정으로 답한다.
- 작업자 보고는 요약이므로 그대로 믿지 않는다. 팀장이 만든 파일·diff·검사 결과를 직접 확인한다.

## 준비(저장소당 한 번, 소스 작업 전)

1. git 저장소에 커밋이 하나 이상 있어야 한다. 서브에이전트 worktree는 커밋된 파일만 체크아웃한다.
2. 프로젝트 `.claude/settings.json`에 `"worktree": {"baseRef": "head"}`를 넣는다. 기본값 `fresh`는 원격 기본 브랜치에서 갈라지므로, push하지 않은 PRD·계획·이전 태스크 커밋이 worktree에 없다.
3. `.gitignore`에 `.claude/worktrees/`를 넣는다. `execution.py` 지문은 이 폴더를 무시하지만, `git status`가 지저분해지는 것을 막는다.
4. 프로젝트 `CLAUDE.md`의 `## 0`에 `coordinator: 사용 — worktree.baseRef head`를 기록한다(가벼운 차선으로 시작했으면 `coordinator: 가볍게 — worktree.baseRef head`).
5. 이 설정 변경은 문서·설정 변경으로 커밋한다. 커밋 메시지 규칙이 있으면 따른다.
6. worktree에는 gitignore된 파일이 없다(`node_modules`, 빌드 산출물, `.env.local` 등). implementer는 검사를 돌리기 전에 worktree에서 lockfile 고정 설치(`pnpm install --frozen-lockfile`, `npm ci` 등)를 실행한다. 검사에 꼭 필요한 로컬 설정 파일은 저장소 루트의 `.worktreeinclude`에 적으면 worktree로 복사된다(gitignore 문법이고, gitignore된 파일만 대상이다). 비밀값이 든 파일을 넣을 때는 사용자 확인을 받는다.

## 흐름

### 1. PRD — 팀장 혼자
규모 판단, 도구 인터뷰, PRD 질문, write-prd는 단일 모드와 같다. 사용자와 주고받아야 하므로 맡기지 않는다. PRD 검토까지 끝나면 PRD를 커밋한다.

### 2. 설계 ∥ 디자인 — architect와 designer 동시
- PRD에 화면이 있으면 **한 메시지에서** architect와 designer를 함께 띄운다. 화면이 없으면 architect만 띄운다.
- 지시에 넣을 것:
  - PRD 경로와 feature slug
  - 프로젝트 `CLAUDE.md`의 `## 0` 결정
  - 쓸 파일 범위(위 표)
  - 상대 작업자가 쓰는 파일 경로(서로 참조하도록)
  - "질문은 보고로 돌려줄 것"
- 두 작업자는 다른 파일만 쓰므로 충돌하지 않는다.

### 3. 통합 — 팀장
1. 두 보고와 실제 파일을 읽는다. 화면·상태·컴포넌트 이름이 계획과 디자인 명세에서 같은지 맞춘다.
2. 화면·디자인만 바꾸는 태스크가 `kind: ui`이고 `checks`가 비어 있는지 확인한다. 디자인 검사(명세의 케이스 ID와 실제 명령)는 사용자가 화면 확인을 요청한 경우에만 넣는다.
3. 모든 태스크에 `touches`가 있는지, 공용 파일(라우터, 의존성 조립, 공용 타입, 설정, lockfile)이 빠지지 않았는지 확인한다. 의심스러우면 넓게 고친다. 넓을수록 병렬은 줄지만 안전하다.
4. `validate_plan.py … --plan … --require-unblocked`를 실행하고, 의미 검토를 직접 한다. 작업자의 "검증 통과" 보고로 대신하지 않는다.
5. 작업자 질문은 사용자에게 묻거나 기존 결정으로 답한다. 계획·디자인 문서를 고쳤으면 다시 검증한다.
6. 계획·디자인 문서를 커밋한다. 그다음 `execution.py init`을 실행한다.

### 4. 구현 — implementer가 하고, 팀장은 합치고 검증한다
1. `execution.py check`의 `next_available_tasks`와 검증기 출력의 `parallel_groups`의 교집합으로 이번 묶음을 정한다. 한 번에 최대 3개다. 묶음이 1개짜리여도 implementer 하나에 맡긴다. 구현은 팀장 모델(Fable)이 아니라 implementer 모델로 하기 위해서다.
2. 묶음의 태스크를 모두 메인 체크아웃에서 `execution.py status <기록> <TASK> in_progress`로 바꾼다. worktree 안의 편집은 plan gate가 메인 체크아웃 기록을 보고 허용한다.
3. **한 메시지에서** 태스크마다 implementer를 하나씩 띄운다. 지시에 넣을 것:
   - TASK ID
   - 계획·tasks.json·디자인 명세의 메인 체크아웃 절대 경로
   - 그 태스크의 `touches`와 `checks`
   - 커밋 메시지 규칙
   모델과 추론 강도는 `coordinator` 스킬 3절의 배정 규칙대로 Agent 호출에 지정한다. Codex에 맡기는 태스크는 같은 스킬 5절의 명령으로 실행한다.
4. 돌아오면 작업자마다 병합 전에 다음을 확인한다.
   - 보고한 브랜치가 실제로 있는지(`git worktree list`, `git branch`).
   - `git diff --name-status --no-renames HEAD...<branch>`에 나온 모든 경로가 그 태스크의 `touches` 안에 있는지. `--no-renames`를 빼면 이름을 바꾼 파일의 원래 경로(삭제)가 목록에서 빠진다.
   - 범위 밖 파일이 있으면 implementer의 "범위 밖 변경" 기록(파일, 이유, 영향 판단)이 있는지. 기록이 없으면 병합하지 않고 `needs_fix`로 돌린다.
5. 의존 순서대로 하나씩 합친다. 병합 커밋 메시지는 git 기본값(`Merge branch …`)을 그대로 둔다. 커밋 메시지 검사기는 `Merge …`만 예외로 두므로, `merge: …`처럼 바꾸면 거부된다.
   - **범위 안 변경만 있는 브랜치**: `git merge --no-ff --no-edit <branch>`.
   - **범위 밖 변경이 있는 브랜치**: `git merge --no-ff --no-commit <branch>`로 시험 병합한 뒤 팀장이 직접 영향을 판단한다.
     - 그 파일을 쓰는 다른 기능·화면을 찾는다(import·호출처, 라우트, 화면 컴포넌트).
     - 같은 묶음의 다른 태스크 `touches`와 겹치는지 본다. 겹치면 영향이 있는 것으로 본다.
     - 영향받는 기능의 테스트와 화면 케이스를 **시험 병합한 상태에서** 돌린다. 병합 전 메인 작업 공간에는 그 변경이 없어서, 거기서 돌리면 깨지는 것을 볼 수 없다. 확인용이라 근거로는 쓰지 않는다.
     - **다른 기능·화면에 영향이 없다고 판단했을 때만** `git commit --no-edit`로 병합을 확정한다. 이어서 그 태스크의 `touches`에 파일을 추가하고 이유를 계획 Markdown에 적는다. `validate_plan.py`로 다시 검증하고 `execution.py sync`를 실행한다. `<feature>.execution.md`의 "계획과 달라진 점"에 파일·이유·영향 판단을 남긴다.
     - 영향이 있거나 판단할 수 없으면 `git merge --abort`로 취소한다. 범위 밖 변경을 별도 태스크로 계획에 넣는다(의존 관계와 `checks` 포함, 재검증·`sync`). 그 뒤 순서대로 진행하고, 사용자 결정이 필요하면 묻는다.
   - **충돌이 나면** 병렬 전제가 깨진 것이다. `git merge --abort`로 취소하고, 계획의 `touches`를 고쳐 다시 검증한 뒤 `sync`한다. 남은 태스크는 순서대로 진행한다.
6. 묶음을 다 합친 뒤 **메인 작업 공간에서** 공식 검사를 `execution.py run`으로 실행한다. worktree에서 작업자가 돌린 결과는 근거가 아니다.
   - 병합으로 바뀐 파일이 이미 `verified`인 태스크의 `touches` 안에 있으면 그 태스크의 근거가 낡는다. `execution.py check`로 낡은 태스크를 확인하고, 그 태스크의 `checks`만 의존 순서대로 다시 실행한다. 선행 근거가 낡은 채로는 묶음 태스크를 `verified`로 바꿀 수 없다.
   - 그다음 묶음에 든 각 태스크의 `checks`를 실행한다. 실패하면 단일 모드의 수정 루프를 따른다. 팀장이 직접 고치거나, implementer를 다시 띄운다.
   - 모두 통과하면 의존 순서로 `verified` 처리한다. 전체 테스트는 기능의 마지막 태스크에서 한 번만 돌린다.
7. 합친 worktree와 브랜치를 지운다: `git worktree remove <path>`, `git branch -d <branch>`. 변경이 남은 worktree는 지우지 않고 보고한다.

### 5. 리뷰 — reviewer 둘 동시
- 리뷰 대상은 `state`·`architecture` 태스크다. `ui` 태스크만 있는 기능은 이 단계를 건너뛰고 그 사실을 보고한다.
- **한 메시지에서** reviewer 두 개를 띄운다. 하나는 `requirements`, 하나는 `quality` 관점이다. 구현에 참여하지 않은 작업자라서 "자기 코드 자기 리뷰" 문제를 피한다. 이것을 독립 리뷰로 기록할 수 있다.
- 코디네이터로 진행하고 Codex를 쓸 수 있으면 `quality` 관점은 Codex에 읽기 전용으로 맡긴다(`coordinator` 스킬 5절). `requirements` 관점은 reviewer가 본다. 둘을 같은 메시지에서 시작한다.
- reviewer를 띄우기 전에 변경을 모두 커밋하고 `git status --porcelain` 출력을 적어 둔다. reviewer가 끝나면 다시 실행해 같은지 본다. 달라졌으면 reviewer가 파일을 만들거나 고친 것이다. 어떤 파일인지 확인해 reviewer가 만든 변경만 되돌리고, 그 사실을 보고에 적는다.
- 팀장은 각 결함을 코드에서 직접 확인한다. 확인된 범위 내 결함만 `<feature>.review.md`에 기록하고, 해당 TASK를 `needs_fix`로 바꾼다.
- 수정은 4단계와 같은 방식으로 한다. 팀장이 직접 하거나, `touches`가 겹치지 않으면 implementer를 병렬로 띄운다. 그 뒤 메인에서 재검증한다.
- 재리뷰는 바뀐 범위를 새 reviewer에게 맡긴다. 이전 리뷰 결과를 재사용하지 않는다.

### 6. 최종 판정 — 팀장
단일 모드와 같다. 계획 검증, `execution.py check --final`, REQ/AC와 코드·근거 대조, 사용자가 요청한 확인을 모두 통과해야 한다. 보고에 어떤 태스크를 병렬로 했는지, 독립 리뷰를 했는지 적는다.

## 금지와 한계

- 작업자에게 `execution.py` 기록, 병합, 사용자 질문, 외부 동작(push, PR, 배포)을 맡기지 않는다.
- 같은 파일을 두 작업자가 쓰게 하지 않는다. `touches`가 없거나 겹치는 태스크는 병렬로 하지 않는다.
- 범위 밖 변경을 기록·이유·영향 판단 없이 병합하지 않는다. 판단 근거는 실행 요약에 남긴다.
- reviewer의 읽기 전용은 세 겹으로 지킨다: Write·Edit 도구 없음, Bash 훅(`~/.claude/hooks/reviewer_bash_guard.py`)이 쓰기 형태의 명령을 거부, 리뷰 전후 `git status` 비교. 훅은 명령 문자열을 거르는 장치이지 샌드박스가 아니다. 테스트가 만드는 산출물이나 인터프리터 안에서의 쓰기까지 막지는 못하므로 전후 비교를 생략하지 않는다.
- 작업자 보고의 "통과"를 근거로 쓰지 않는다. 공식 근거는 메인 작업 공간의 `execution.py run`뿐이다.
- 병렬 묶음을 합치면 작업 공간 지문이 바뀐다. 그래서 묶음의 검사는 반드시 병합 **뒤에** 돌린다.
- 비용이 단일 모드보다 크다. 작업자마다 스킬 문서를 다시 읽기 때문이다. 묶음 크기는 3 이하로 둔다.
- 모델과 추론 강도는 코디네이터가 등급표(`~/.claude/skills/coordinator/grades.json`)로 정해 호출할 때 지정한다. `~/.claude/agents/*.md`의 `model`·`effort`는 지정이 없을 때의 기본값이다(architect는 A, designer·reviewer는 B, implementer는 C 등급에 맞춰져 있다).
- 실험 기능인 agent teams(`CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS`)는 쓰지 않는다. 작업자끼리 대화할 필요가 없고, 일반 서브에이전트로 충분하다.
