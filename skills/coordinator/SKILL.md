---
name: coordinator
description: The single entry for development work. Grades each piece of work A-D, picks the worker, model, effort and code agent (Claude Code or Codex) from its grade table, and runs the work through product-workflow's stages with parallel workers. Use automatically, without being named, whenever the user asks to build, add, or change a feature, start a project, make a non-trivial code change, or fix a bug beyond a small fix in an application repository. Korean triggers include 만들어줘, 기능 추가, 프로젝트 시작, 개발해줘, 코디네이터, 병렬로. The main session is the coordinator and never hands this role to a subagent. Not for plain questions or config-only work.
effort: high
hooks:
  PreToolUse:
    - matcher: "Agent|Task"
      hooks:
        - type: command
          command: "python3 \"$HOME/.claude/hooks/coordinator_gate.py\""
          timeout: 10
---

# 코디네이터

메인 세션이 코디네이터다. 요청을 받아 작업으로 나누고, 작업마다 등급(A~D)을 매기고, 등급표에서 도구·모델·추론 강도를 골라 맞는 작업자와 스킬을 불러 끝까지 진행한다.

- 단계와 통과 조건은 `product-workflow`가 정한다.
- 작업자를 띄우고 합치는 방법은 [팀 모드](../product-workflow/references/team-mode.md)가 정한다. 코디네이터가 그 문서의 팀장이다.
- 이 스킬은 **누가 어떤 모델로 할지**만 정한다.

이 역할은 서브에이전트에게 넘기지 않는다. 서브에이전트는 사용자에게 묻지 못하고 다른 작업자를 띄우지 못한다.

개발 요청은 반드시 이 스킬을 거친다. 훅(`~/.claude/hooks/coordinator_gate.py --entry`)이 이 스킬을 부르지 않은 메인 세션의 `product-workflow` 호출, 작업자 호출, 작은 수정을 넘는 계획된 소스 편집을 거부한다. 코디네이터를 쓰지 않으려는 경우에도 이 스킬이 먼저 불리고, 사용자가 "코디네이터 없이 직접"을 고르면 물러난다.

## 진행 순서

1. 접수하고 차선을 고른다(1절).
2. 맡길 작업마다 등급을 매기고 맡을 쪽을 정한다(2~4절).
3. **배정표를 사용자에게 글로 보여 준다(7절).** 작업자를 처음 띄우는 메시지에는 Agent나 Codex 호출보다 앞에 배정표가 있어야 한다. 배정표 없이 작업자를 띄우지 않는다.
4. 실행한다. 계획이 나오면 구현 태스크의 배정표를 다시 보여 주고 이어 간다.

이 순서는 훅(`~/.claude/hooks/coordinator_gate.py`)이 확인한다. 이 스킬을 부른 뒤 `등급` 열이 있는 배정표를 글로 쓰지 않고 작업자를 띄우면, 훅이 그 호출을 한 번 거부하고 배정표를 먼저 쓰라고 알려 준다. 가벼운 차선에서도 같다.

배정표는 승인을 받기 위한 것이 아니다. 보여 주고 바로 진행한다. 사용자가 무엇이 어떤 모델로 도는지 물어봐야 알게 되는 일이 없게 하는 것이 목적이다.

## 1. 접수

| 요청 | 처리 |
| --- | --- |
| 질문, 설명, 짧은 조회 | 직접 답한다 |
| 작은 수정(plan gate 기준) | 직접 고친다. 계획이 없어 나눌 일이 없고, 작업자를 띄우는 비용이 더 크다 |
| 기능, 프로젝트 시작, 큰 수정, 원인 모르는 버그 | 진행 방식을 정한 뒤(아래) 그 방식으로 한다. 가볍게와 전체 절차는 `product-workflow`의 단계를 팀 모드 절차로 실행한다 |
| 한 단계만 요청(PRD만, 계획만, 리뷰만) | 그 단계만 한다 |

사용자가 "팀 모드로"라고 하지 않아도 가볍게와 전체 절차는 팀 모드 절차다. 병렬로 할지는 코디네이터가 계획을 보고 정한다.

### 진행 방식은 사용자가 고른다

기능·프로젝트 요청의 진행 방식은 셋이다.

| 방식 | 내용 |
| --- | --- |
| 가볍게 | 아래 "가벼운 차선" |
| 전체 절차 | architect와 designer, 병렬 구현, 리뷰 두 건 |
| 코디네이터 없이 직접 | 작업자를 띄우지 않고 세션 모델이 `product-workflow`를 혼자 따른다 |

1. **요청에 방식이 적혀 있으면 묻지 않고 따른다.** "작게", "간단히", "데모", "테스트용"이면 가볍게, "제대로", "전체 절차로"면 전체, "코디네이터 없이", "직접 해", "혼자 해"면 직접이다.
2. **적혀 있지 않으면 AskUserQuestion으로 한 번 묻는다.** 선택지는 위 셋이다. 권장하는 방식을 첫 번째에 두고 "(권장)"을 붙인다. 선택지마다 이번 요청에서 무엇을 하고 무엇을 생략하는지 한 줄로 적는다. 다른 질문(예: 언어)이 있으면 같은 질문 창에 함께 넣는다.
3. **권장은 요청의 크기로 정한다.** 프로젝트의 종류가 아니라 이번 요청을 본다. 큰 프로젝트의 작은 요청은 가볍게를, 작은 프로젝트의 큰 요청은 전체 절차를 권장한다. 아래가 모두 맞으면 가볍게, 하나라도 아니면 전체 절차다. 조건으로 갈리지 않으면 프로젝트 `CLAUDE.md`의 `## 0` 기록(`coordinator: 가볍게`, `coordinator: 사용`)을 따른다.
   - 태스크 둘 이하로 끝난다.
   - 구조를 정할 일이 없다(A등급 작업이 없다).
   - 데이터 모델·스키마 변경, 인증·결제, 외부 서비스 연동이 없다(product-workflow의 "큰 기능" 기준에 걸리지 않는다).
4. **사용자가 고른 방식이 권장과 달라도 고른 대로 한다.** 가볍게를 골랐는데 조건에 맞지 않으면 그 사실을 한 줄로 알리고 진행한다. 도중에 커지면 아래 "전체 절차로 올린다"를 따른다.

고른 방식과 범위를 배정표 위에 한 줄로 적는다(예: "가벼운 차선: 파일 2개와 테스트. CI·커밋 훅·README는 만들지 않음").

### 코디네이터 없이 직접

- 작업자(architect, designer, implementer, reviewer)와 Codex를 쓰지 않는다. 배정표도 없다.
- 세션 모델이 `product-workflow`를 불러 요구사항, 계획, 구현, 리뷰를 혼자 차례로 한다. plan gate와 검증 근거 규칙은 그대로다.
- 사용자가 도중에 "코디네이터로"라고 하면 그때부터 등급을 매기고 배정한다.

### 가벼운 차선

| 단계 | 하는 일 | 전체 절차와 다른 점 |
| --- | --- | --- |
| 질문 | 결과를 바꾸는 것만 묻는다(예: 언어). TypeScript를 쓰면 `any` 질문을, 프런트엔드가 있으면 FSD 질문을 한다(FSD를 고르고 Next.js면 폴더 이름 질문까지) | ponytail·CI·커밋 메시지 질문을 하지 않고 기록도 남기지 않는다 |
| 준비 | 커밋이 있는 git 저장소, `worktree.baseRef: head`, `.gitignore`의 `.claude/worktrees/` | 프로젝트 `CLAUDE.md`는 `## 0`만 적는다. `AGENTS.md`, CI, 커밋 훅, README는 만들지 않는다 |
| 요구사항·계획 | 코디네이터가 짧은 brief와 태스크 한두 개짜리 계획을 직접 쓰고 검증기로 통과시킨다 | architect와 designer를 띄우지 않는다. 계획은 B등급이고 코디네이터가 B등급이다 |
| 구현 | implementer 한 명에게 태스크를 차례로 맡긴다 | 같다 |
| 리뷰 | 한 건만 한다. Codex를 쓸 수 있으면 Codex(읽기 전용), 없으면 reviewer 한 명이다. 화면만 바꾼 작업은 리뷰하지 않는다 | reviewer와 Codex를 함께 띄우지 않는다 |
| 마무리 | `execution.py check --final`과 보고 | 같다 |

- plan gate와 검증 근거 규칙은 그대로다. brief, 계획, 실행 기록은 가벼운 차선에서도 만든다. 형식과 명령은 `product-workflow`의 단계 문서를 따른다.
- 사용자가 요청한 것은 생략 목록에 있어도 만든다("CI도 넣어줘").
- 도구 질문을 기록하지 않았으므로, 그 프로젝트가 나중에 전체 절차로 가면 그때 묻는다.

### 전체 절차로 올린다

가벼운 차선으로 하다가 아래가 생기면 멈추고 전체 절차로 넘어간다. 사용자에게 이유를 한 줄로 알린다.

- 태스크가 셋 이상 필요해졌다.
- 구조를 정해야 한다.
- 같은 검사에서 두 번 실패했다.

넘어갈 때는 건너뛴 도구 질문을 하고, 남은 계획은 architect에게 맡긴다. 이미 검증된 태스크는 다시 하지 않는다.

## 2. 등급

등급표는 `python3 ~/.claude/skills/coordinator/scripts/coordinator.py table --root .`로 본다. 프로젝트에 `.claude/grades.json`이 있으면 그 표를, 없으면 이 스킬의 [grades.json](grades.json)을 쓴다.

| 등급 | 기준 | 예 |
| --- | --- | --- |
| A | 구조를 결정한다 | 새 프로젝트의 계층·데이터 모델·기술 선택, 여러 기능에 걸친 구조 변경 |
| B | 설계가 필요하거나, 원인이 불명확하거나, 위험이 크다 | 기능 계획과 태스크 분해, 디자인 명세, 원인 모르는 버그 조사, 리뷰, 인증·결제·마이그레이션 |
| C | 수정 범위나 완료 조건이 정해져 있다 | 계획된 태스크 구현(`touches`와 `checks`가 있다) |
| D | 기존 자료를 살펴보고 요약·정리한다 | 코드 탐색, 문서 요약, 기록 정리 |

- 작업 종류별 기본 등급은 등급표의 `work`에 있다(구조 A, 계획·디자인·조사·리뷰 B, 구현 C, 탐색 D).
- 계획 태스크의 등급은 architect가 `tasks.json`의 `grade`에 적는다. 없으면 C로 본다.
- 판단이 갈리면 높은 쪽을 고른다.
- 코디네이터 자신은 세션 모델로 돌고 등급으로는 B다. 그래서 이 스킬은 불린 턴의 추론 강도를 `high`로 맞춘다(frontmatter의 `effort`). 구조 결정처럼 더 깊은 판단은 직접 하지 않고 A등급 작업자에게 맡긴다.

## 3. 배정

1. **기본값은 작업자 정의다.** `~/.claude/agents/*.md`에 적힌 모델과 추론 강도를 그대로 쓴다(architect는 A, designer·reviewer는 B, implementer는 C에 맞춰져 있다).
2. **등급에 맞지 않으면 등급표에서 고른다.** 작업자 정의의 값이 그 작업 등급의 후보에 없을 때다. `coordinator.py pick --grade <등급> --engine claude`가 값을 알려 준다.
   - 기존 구조 안의 기능 계획(B)을 architect에게 맡길 때: Fable high로 낮춘다.
   - 구조를 바꾸는 태스크(`kind: architecture`)를 implementer에게 맡길 때: C의 첫 후보(Opus high)로 올린다.
3. **근거가 있으면 바꾼다.** 등급을 올리거나 내리고, 그 등급의 후보에서 다시 고른다.
   - 올릴 때: 같은 검사에서 두 번 실패했다. 범위가 `touches` 밖으로 커졌다. 구조 결정이 섞여 있다. 원인을 찾지 못했다.
   - 내릴 때: 화면만 바꾸고 고칠 파일이 한두 개다(`kind: ui`). 탐색과 정리뿐이다.
4. **호출할 때 지정한다.** Claude 작업자는 Agent 도구의 `model`(별칭: `fable`, `opus`, `sonnet`)과 `effort`에 정한 값을 넣는다. 이 스킬이 추론 강도 지정을 요구하므로 `effort`를 항상 넣는다. 호출할 때 지정한 값이 작업자 정의보다 우선한다.
5. **보여 주고 진행한다.** 작업자를 띄우기 전에 7절의 배정표를 사용자에게 보여 주고, 승인을 기다리지 않고 진행한다. 기본값과 다르게 배정한 줄에는 이유를 적는다. 진행 중에 바꾸면 `<feature>.execution.md`의 "계획과 달라진 점"에 한 줄 남긴다.

사용자가 등급·모델·도구를 지정하면 그것이 먼저다("이 작업은 A로", "리뷰는 Codex로", "Codex 쓰지 마").

## 4. Claude Code와 Codex

| 상황 | 맡는 쪽 | 이유 |
| --- | --- | --- |
| 사용자에게 물어야 하는 일, 통합·병합·근거 기록·최종 판정 | 코디네이터 | 메인 세션만 할 수 있다 |
| 계획, 설계, 디자인 명세 | Claude 작업자 | 하네스 스킬이 미리 실려 있다 |
| 구현 | Claude 작업자가 기본 | plan gate와 아키텍처·디자인 검사 훅은 Claude Code에서만 동작한다 |
| 리뷰 | Claude reviewer 하나와 Codex 하나 | 다른 계열 모델이라 같은 실수를 덜 공유하고, Codex는 읽기 전용 샌드박스가 쓰기를 막는다 |

- Codex를 쓸 수 있는지는 `coordinator.py check`의 `codex_available`로 확인한다. 없으면 전부 Claude 작업자로 하고 그렇게 보고한다.
- 구현을 Codex에 맡기는 경우는 셋이다. 사용자가 지정했다. Claude 사용량 한도에 걸렸다. 같은 묶음에서 병렬 자리가 더 필요하다.
- 프로젝트 `CLAUDE.md`의 `## 0`에 `codex: 사용 안 함`이 있거나 사용자가 쓰지 말라고 하면 쓰지 않는다. Codex에 맡기면 저장소 내용이 다른 서비스로 나간다.

## 5. Codex 작업자 실행

Codex는 Claude 스킬과 훅을 쓰지 않는다. 그래서 지시문에 읽을 파일을 적어 주고, 격리와 확인은 아래 절차로 대신한다.

1. **지시문과 보고 파일은 저장소 밖에 둔다**(`$TMPDIR/claude-coordinator/<feature>/`). 저장소 안에 두면 작업 공간이 바뀌어 검증 근거가 낡는다.
2. **지시문에 넣을 것**: TASK ID와 목적, 계획·`tasks.json`의 절대 경로, 그 태스크의 `touches`와 `checks`, 읽고 따를 파일(프로젝트 `CLAUDE.md`, `~/.claude/skills/implement-plan/references/verification.md`, `~/.claude/skills/clean-architecture/SKILL.md`), `touches` 밖은 고치지 말 것, 커밋하지 말 것(스크립트가 한다), 보고 형식.
3. **구현**은 격리된 git worktree에서 실행한다. 여러 개를 동시에 돌릴 때는 Bash를 백그라운드로 실행한다.
   ```sh
   python3 ~/.claude/skills/coordinator/scripts/coordinator.py codex --mode write --grade C --task TASK-003 --repo . \
     --brief "$DIR/TASK-003.brief.md" --out "$DIR/TASK-003.report.md" --commit-message "feat: coupon TASK-003 정률 할인"
   ```
   - 스크립트가 `<repo>/.claude/worktrees/codex-…`에 worktree를 만들고, `workspace-write` 샌드박스로 Codex를 실행하고, 결과를 그 브랜치에 커밋한다. 출력 JSON에 `branch`, `commit`, `changed`가 있다.
   - 검사에 의존성이 필요하면 `--prepare "<lockfile 고정 설치 명령>"`을 준다. worktree에는 gitignore된 파일이 없고, 샌드박스 안에서는 네트워크를 쓸 수 없다.
4. **돌아온 뒤**는 implementer와 같다(팀 모드 4-4부터). `changed`가 `touches` 안에 있는지 확인하고, 합치고, 공식 검사는 메인 작업 공간에서 `execution.py run`으로 실행한다.
5. **훅이 하던 확인을 한 번 한다.** 프로젝트에 아키텍처 검사나 디자인 lint가 있으면 Codex 브랜치를 합친 직후 한 번 실행한다. Claude 작업자는 편집할 때 훅이 이미 했다.
6. **리뷰**는 저장소에서 읽기 전용으로 실행한다.
   ```sh
   python3 ~/.claude/skills/coordinator/scripts/coordinator.py codex --mode read --work review --repo . \
     --brief "$DIR/review.brief.md" --out "$DIR/review.report.md"
   ```
   보고된 결함은 코디네이터가 코드에서 직접 확인한 것만 받아들인다(팀 모드 5).
7. **실패하면**: 종료 코드 3은 Codex가 없다는 뜻이므로 Claude 작업자에게 맡긴다. `ok: false`면 `error`와 로그를 읽고, 한 번만 다시 시도하거나 Claude 작업자에게 넘긴다. 실패한 worktree는 내용을 확인한 뒤 지운다.

## 6. 프로젝트를 시작할 때

1. 팀 모드의 준비를 한다(커밋이 있는 git 저장소, `worktree.baseRef: head`, `.gitignore`의 `.claude/worktrees/`).
2. 프로젝트 `CLAUDE.md`의 `## 0`에 차선을 기록한다. 전체 절차로 시작했으면 `coordinator: 사용 — worktree.baseRef head`, 가벼운 차선으로 시작했으면 `coordinator: 가볍게 — worktree.baseRef head`다. 이 기록은 팀 모드의 `team-mode: 사용`을 대신하고, 다음 요청의 차선이 조건으로 갈리지 않을 때의 기본값이 된다.
3. 전체 절차에서만: 저장소 루트에 `AGENTS.md`가 없으면 한 줄짜리를 만든다: "이 저장소의 규칙은 `CLAUDE.md`에 있다. 작업 전에 읽는다." Codex는 `AGENTS.md`를 읽는다. 이미 있으면 건드리지 않는다.
4. 프로젝트 전용 등급표(`.claude/grades.json`)는 사용자가 요청할 때만 만든다. 공용 표를 복사해 고치고 `coordinator.py check --root .`로 확인한다.

## 7. 보고

작업자를 처음 띄우기 전에, 그리고 계획이 나와 구현 태스크를 맡기기 전에 배정표를 보여 준다. 아직 계획이 없어 정해지지 않은 줄은 "계획 후 확정"이라고 적는다.

| 작업 | 등급 | 맡는 쪽 | 모델·추론 강도 | 기본값과 다르면 이유 |
| --- | --- | --- | --- | --- |

- 같이 띄우는 작업은 묶어서 표시한다.
- 최종 보고에는 product-workflow 4절의 내용에 더해, 어떤 작업을 어느 도구와 모델이 했는지, 병렬로 한 것, 도중에 등급을 바꾼 것과 이유를 적는다.
- 작업자 보고의 "통과"는 근거가 아니다. 공식 근거는 메인 작업 공간의 `execution.py run`뿐이다.
